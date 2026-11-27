//===- StoreBuiltins.cpp - Builtins that touch the store / file system ----===//

#include "Composite/Mutable.h"
#include "Nix/Prefetch.h"
#include "Nix/Eval.h"
#include "Nix/Numbers.h"
#include <string.h>
#include <dirent.h>
#include <sys/stat.h>
#include <unistd.h>

namespace nixev {

using A = Value **;

/// A program's arguments, each piece of any kind (a literal, a view, a Text that is only lent) copied into a Text of its own: runProgram takes
/// a series of Texts, and a braced list cannot copy a Text out.
template <class... P> static composite::MutableSeries<composite::Text> progArgs(const P &...words) {
  composite::MutableSeries<composite::Text> a;
  (a.append(composite::cat(words)), ...);
  return a;
}

static bool isDrvPath(std::string_view p) { return p.size() > 4 && p.substr(p.size() - 4) == ".drv"; }

// derivationStrict's text algebra, lowered/nixeval/DrvStrictOps.mlir (its header has each entry's contract): the words, the messages as
// template pieces, the outputs' set check, the context elements sorted, made unique and split, the __structuredAttrs object.  The forcing,
// the store calls and the throws stay here.
struct DsWin { const char *p; int64_t n; };
extern "C" int64_t nixev_ts_drv_word(const char *p, int64_t n, int64_t lo, int64_t hi);
extern "C" int64_t nixev_ts_drv_msg(int64_t code, const char *a, int64_t an, const char *b, int64_t bn, char *into, int64_t cap);
extern "C" int64_t nixev_ts_drv_outputs(const DsWin *w, int64_t n, int64_t *order);
extern "C" int64_t nixev_ts_drv_ctx(const DsWin *w, int64_t n, int64_t *recs);
extern "C" int64_t nixev_ts_drv_jsonobj(const char *p, const int64_t *ends, int64_t k, char *into, int64_t cap);
enum DsMsg { DM_NAME, DM_DYN, DM_GIT, DM_MODE, DM_DUP, DM_DRVPATH, DM_NOOUT, DM_ALGO, DM_CA, DM_IMPURE, DM_BUILDER, DM_SYSTEM, DM_DOTDRV,
             DM_MULTI, DM_NONAME, DM_INSET, DM_NAMEATTR, DM_ATTR, DM_DRV, DM_LEGACY, DM_JSON, DM_OUTCTX, DM_DRVCTX };
static composite::Text drvMsg(int64_t c, std::string_view a = {}, std::string_view b = {}) {
  char room[512]; // the context elements ("!out!drv", "=drv") come on every derivation: no heap room, no zero fill; a longer message asks again
  int64_t n = nixev_ts_drv_msg(c, a.data(), int64_t(a.size()), b.data(), int64_t(b.size()), room, int64_t(sizeof room));
  if (n <= int64_t(sizeof room)) return composite::Text(room, size_t(n));
  composite::Text m;
  m.resize(size_t(n));
  nixev_ts_drv_msg(c, a.data(), int64_t(a.size()), b.data(), int64_t(b.size()), m.begin(), n);
  return m;
}

static void addOutputsToResult(EvalState &st, EvalState::BindingsBuilder &bb, std::string_view drvPath,
                               const nixstore::Derivation &drv) {
  for (auto &[name, o] : drv.outputs) {
    composite::Text p = o.kind == nixstore::DerivationOutput::CAFixed && o.path.empty()
                            ? o.fixedPath(st.store->storeDir(), drv.name, name) : o.path.clone();
    st.mkString(bb.alloc(name), p, NixStringContext{st.copyString(drvMsg(DM_OUTCTX, name, drvPath))});
  }
}

static void derivationStrict(EvalState &st, A args, Value &v, PosPtr pos) {
  st.forceAttrs(*args[0], pos, "while evaluating the argument passed to builtins.derivationStrict");
  Bindings *attrs = args[0]->attrs;
  const Attr *nameAttr = attrs->get(st.s.name);
  if (!nameAttr) throw EvalError(drvMsg(DM_NONAME), pos).addTrace(pos, drvMsg(DM_INSET));
  composite::Text drvName;
  try {
    drvName = composite::Text(st.forceStringNoCtx(*nameAttr->value, pos, "while evaluating the `name` attribute passed to builtins.derivationStrict"));
  } catch (EvalError &e) {
    e.addTrace(st.positionOf(*nameAttr), drvMsg(DM_NAMEATTR));
    throw;
  }
  auto fail = [&](int64_t c, std::string_view a = {}) { return EvalError(drvMsg(c, a), pos); };
  try {
    try {
      nixstore::checkName(drvName);
    } catch (nixstore::Error &e) {
      throw fail(DM_NAME, e.what());
    }

    bool structured = false;
    if (const Attr *a = attrs->get(st.s.structuredAttrs))
      structured = st.forceBool(*a->value, pos, "while evaluating the `__structuredAttrs` attribute passed to builtins.derivationStrict");
    bool ignoreNulls = false;
    if (const Attr *a = attrs->get(st.s.ignoreNulls))
      ignoreNulls = st.forceBool(*a->value, pos, "while evaluating the `__ignoreNulls` attribute passed to builtins.derivationStrict");

    nixstore::Derivation drv;
    drv.name = drvName.clone();
    nixstore::DrvInputs moduloInputs; // the input derivations as the output paths' hash saw them, for the derivation's modulo hash
    NixStringContext context;                         // what coercions make: paths copied to the store, and the rarer attributes
    composite::MutableSeries<const StringContext *> owns; // each string attribute's own context, interned: its elements are not copied
    composite::Text coerced;
    composite::Maybe<composite::Text> outputHash;
    composite::Maybe<nixstore::HashAlgo> outputHashAlgo;
    composite::Maybe<nixstore::FileIngestionMethod> ingestionMethod;
    nixstore::SortedSet outputs; // the output names: rows kept sorted, in the order the derivation lists them
    outputs.insert("out");
    JsonOut json;                         // __structuredAttrs: each attribute's "key":value, one after the other
    composite::MutableSeries<int64_t> jsonEnds; // where each ends

    auto handleHashMode = [&](std::string_view s) {
      int64_t w = nixev_ts_drv_word(s.data(), int64_t(s.size()), 0, 5); // recursive nar flat text git
      if (w < 0) throw fail(DM_MODE, s);
      if (w >= 3) throw fail(w == 3 ? DM_DYN : DM_GIT);
      ingestionMethod = w == 2 ? nixstore::FileIngestionMethod::Flat : nixstore::FileIngestionMethod::NixArchive;
    };
    auto handleOutputs = [&](const composite::MutableSeries<composite::Text> &ss) {
      composite::MutableSeries<DsWin> w;
      composite::MutableSeries<int64_t> order;
      for (auto &j : ss) w.append(DsWin{j.data(), int64_t(j.size())}), order.append(0);
      if (int64_t r = nixev_ts_drv_outputs(w.data(), int64_t(w.size()), order.data())) throw fail(DM_DUP - 1 + (r & 3), (r & 3) == 1 ? std::string_view(ss[uint32_t(r >> 2)]) : "");
      outputs = nixstore::SortedSet();
      for (int64_t k : order) outputs.rows.append(ss[uint32_t(k)].clone()); // sorted and unique already
    };
    auto parseAlgo = [&](std::string_view s) -> composite::Maybe<nixstore::HashAlgo> {
      if (s.empty()) return nullptr;
      auto a = nixstore::parseHashAlgo(s);
      if (!a) throw fail(DM_ALGO, s);
      return a;
    };

    for (const Attr *i : attrs->lexicographicOrder(st.symbols)) {
      if (i->name == st.s.ignoreNulls) continue;
      composite::Text key(st.symbols[i->name]);
      try {
        if (ignoreNulls) {
          st.forceValue(*i->value, pos);
          if (i->value->type == VType::Null) continue;
        }
        if (i->name == st.s.contentAddressed) {
          if (st.forceBool(*i->value, pos, "")) throw fail(DM_CA);
        } else if (i->name == st.s.impure) {
          if (st.forceBool(*i->value, pos, "")) throw fail(DM_IMPURE);
        } else if (i->name == st.s.args) {
          st.forceList(*i->value, pos, "");
          for (size_t k = 0; k < i->value->listSize(); k++)
            drv.args.append(st.coerceToString(*i->value->list.elems[k], context, true, true, pos,
                                                 "while evaluating an element of the argument list"));
        } else if (structured) {
          if (i->name == st.s.structuredAttrs) continue;
          json.putString(key);
          json.put(':');
          st.printValueAsJSON(json, *i->value, true, context, true, pos);
          jsonEnds.append(int64_t(json.bytes.size()));
          if (i->name == st.s.builder) drv.builder = composite::Text(st.forceString(*i->value, context, pos));
          else if (i->name == st.s.system) drv.platform = composite::Text(st.forceStringNoCtx(*i->value, pos));
          else if (i->name == st.s.outputHash) outputHash = composite::Text(st.forceStringNoCtx(*i->value, pos));
          else if (i->name == st.s.outputHashAlgo) outputHashAlgo = parseAlgo(st.forceStringNoCtx(*i->value, pos));
          else if (i->name == st.s.outputHashMode) handleHashMode(st.forceStringNoCtx(*i->value, pos));
          else if (i->name == st.s.outputs) {
            st.forceList(*i->value, pos, "");
            auto strs = i->value->values() |cp::α| [&](Value &e) { return composite::Text(st.forceStringNoCtx(e, pos)); };
            composite::MutableSeries<composite::Text> ss;
            for (uint32_t k = 0, n = strs.size(); k < n; k++) ss.append(strs[k]);
            handleOutputs(ss);
          }
          if (nixev_ts_drv_word(key.data(), int64_t(key.size()), 5, 11) >= 0) st.warn(drvMsg(DM_LEGACY, drvName, key)); // structuredAttrs disables it
        } else {
          const StringContext *own = nullptr;
          composite::Text s(composite::view(st.coerceToWindow(*i->value, context, true, true, pos, "", coerced, true, &own)));
          if (own) owns.append(own);
          if (i->name == st.s.json) {
            st.warn(drvMsg(DM_JSON, drvName));
            drv.structuredAttrs = composite::mv(s);
          } else {
            if (i->name == st.s.builder) drv.builder = s.clone();
            else if (i->name == st.s.system) drv.platform = s.clone();
            else if (i->name == st.s.outputHash) outputHash = s.clone();
            else if (i->name == st.s.outputHashAlgo) outputHashAlgo = parseAlgo(s);
            else if (i->name == st.s.outputHashMode) handleHashMode(s);
            else if (i->name == st.s.outputs) {
              composite::MutableSeries<composite::Text> ss; // the names are the words of the string
              composite::eachWord(s.data(), uint32_t(s.size()), [&](const char *p, uint32_t n) { ss.append(composite::Text(p, n)); });
              handleOutputs(ss);
            }
            // Last, once nothing above can throw: the attributes come in name order, the map's own, so the key and the value move in at the
            // end with no search and no copy (a build script was copied twice here).
            drv.env.emplace_hint(drv.env.end(), std::move(key), std::move(s));
          }
        }
      } catch (EvalError &e) {
        e.addTrace(st.positionOf(*i), drvMsg(DM_ATTR, key, drvName));
        throw;
      }
    }
    if (structured) {
      composite::Text t;
      t.resize(json.bytes.size() + jsonEnds.size() + 2);
      t.truncate(size_t(nixev_ts_drv_jsonobj(json.bytes.data(), jsonEnds.data(), int64_t(jsonEnds.size()), t.begin(), int64_t(t.size()))));
      drv.structuredAttrs = composite::mv(t);
    }

    // The derivation's context: the string attributes' own (arena C strings, read where they lie) and what coercions made, sorted and made
    // unique once (DrvStrictOps), in the order the set gave them; each record {row, kind, a, b} names its windows in the element.
    composite::MutableSeries<DsWin> elems;
    for (const StringContext *c : owns)
      for (size_t k = 0; k < c->n; k++) elems.append(DsWin{c->elems[k], int64_t(__builtin_strlen(c->elems[k]))});
    for (const char *c : context) elems.append(DsWin{c, int64_t(__builtin_strlen(c))});
    composite::MutableSeries<int64_t> recs;
    for (size_t k = 0; k < 6 * elems.size(); k++) recs.append(0);
    for (int64_t r = 0, nr = nixev_ts_drv_ctx(elems.data(), int64_t(elems.size()), recs.data()); r < nr; r++) {
      const int64_t *q = &recs[uint32_t(6 * r)];
      const char *c = elems[uint32_t(q[0])].p;
      std::string_view a(c + q[2], size_t(q[3]));
      if (q[1] == 0) {
        auto refs = st.store->computeFSClosure(nixstore::SortedSet::of(a));
        for (auto &j : refs) {
          drv.inputSrcs.insert(j);
          if (isDrvPath(j)) {
            const auto &dd = st.store->readDerivation(j);
            for (auto &[n, o] : dd.outputs) drv.inputDrvs[j].insert(n);
          }
        }
      } else if (q[1] == 1) drv.inputDrvs[a].insert(std::string_view(c + q[4], size_t(q[5])));
      else drv.inputSrcs.insert(a);
    }

    if (drv.builder.empty()) throw fail(DM_BUILDER);
    if (drv.platform.empty()) throw fail(DM_SYSTEM);
    if (isDrvPath(drvName)) throw fail(DM_DOTDRV);

    if (outputHash) {
      if (outputs.size() != 1 || *outputs.begin() != "out") throw fail(DM_MULTI);
      composite::Text warning;
      nixstore::Hash h;
      try {
        h = nixstore::parseHashAllowEmpty(*outputHash, outputHashAlgo, &warning);
      } catch (nixstore::Error &e) {
        throw EvalError(e.what(), pos);
      }
      if (!warning.empty()) st.warn(warning);
      nixstore::DerivationOutput o;
      o.kind = nixstore::DerivationOutput::CAFixed;
      o.method = ingestionMethod.value_or(nixstore::FileIngestionMethod::Flat);
      o.hash = h;
      o.hashAlgo = h.algo;
      try {
        o.path = o.fixedPath(st.store->storeDir(), drvName, "out");
      } catch (nixstore::Error &e) {
        throw EvalError(e.what(), pos);
      }
      drv.env["out"] = o.path.clone();
      drv.outputs["out"] = o;
    } else {
      for (auto &o : outputs) {
        drv.env[o] = "";
        drv.outputs[o] = nixstore::DerivationOutput{};
      }
    }

    // A derivation made before with this content has its paths already, and neither hash below is made again: 37% of a NixOS
    // evaluation's derivations and 44% of nixpkgs-73's are made again by another call with equal attributes.
    composite::Text drvPath;
    uint64_t fingerprint;
    if (const composite::Text *same = st.store->sameDerivation(drv, fingerprint)) {
      drvPath = same->clone();
    } else {
      try {
        if (!outputHash) st.store->fillInOutputPaths(drv, &moduloInputs);
        drvPath = st.store->writeDerivation(std::move(drv));
        st.store->rememberDerivation(fingerprint, drvPath);
        if (!outputHash) st.store->hashLater(drvPath, std::move(moduloInputs)); // its modulo hash, for its dependents, made off this thread
      } catch (nixstore::Error &e) {
        throw EvalError(e.what(), pos);
      }
    }
    EvalState::BindingsBuilder bb(st);
    st.mkString(bb.alloc(st.s.drvPath), drvPath, NixStringContext{st.copyString(drvMsg(DM_DRVCTX, drvPath))});
    addOutputsToResult(st, bb, drvPath, st.store->readDerivation(drvPath)); // the derivation as the store keeps it, not a copy
    st.mkAttrs(v, bb.finish());
  } catch (EvalError &e) {
    e.addTrace(nullptr, drvMsg(DM_DRV, drvName, st.showPos(st.positionOf(*nameAttr))));
    throw;
  }
}

static std::string_view fileTypeOf(std::string_view path) {
  struct stat st;
  if (lstat(nixsys::CStr(path), &st) != 0) return "";
  if (S_ISREG(st.st_mode)) return "regular";
  if (S_ISDIR(st.st_mode)) return "directory";
  if (S_ISLNK(st.st_mode)) return "symlink";
  return "unknown";
}

/// The type of a directory entry: the file system already told `readdir` (d_type), so no stat;
/// DT_UNKNOWN (some file systems) falls back to lstat, as upstream does.
static const char *dirEntryType(std::string_view dir, const dirent &e) {
  switch (e.d_type) {
  case DT_REG: return "regular";
  case DT_DIR: return "directory";
  case DT_LNK: return "symlink";
  case DT_UNKNOWN: {
    std::string_view t = fileTypeOf(composite::cat(dir, '/', e.d_name));
    return t == "regular" ? "regular" : t == "directory" ? "directory" : t == "symlink" ? "symlink" : t.empty() ? "" : "unknown";
  }
  default: return "unknown";
  }
}

/// Shared implementation of builtins.path and builtins.filterSource.
static void addPath(EvalState &st, PosPtr pos, std::string_view name, std::string_view path, Value *filterFun,
                    nixstore::FileIngestionMethod method, composite::Maybe<nixstore::Hash> expected, Value &v,
                    const NixStringContext &ctx) {
  st.realiseContext(ctx, pos);
  composite::Text real = st.realisePath(path, pos);
  if (!nixstore::pathExists(real)) throw EvalError(composite::cat("path '", path, "' does not exist"), pos);
  // The Nix filter, as the store's walk asks it: named here, so the PathFilter that lends it to the walk refers to a live callable.
  auto askFilter = [&](std::string_view p, std::string_view type) {
    // Map physical path back to the logical one.
    composite::Text logical = composite::cat(path, p.substr(real.size()));
    Value *arg1 = st.newString(logical);
    Value *arg2 = st.newString(type.empty() ? fileTypeOf(p) : type); // a prehashed tree's walk knows the type
    Value *fargs[2] = {arg1, arg2};
    Value r;
    st.callFunction(*filterFun, 2, fargs, r, pos);
    return st.forceBool(r, pos, "while evaluating the return value of the path filter function");
  };
  nixstore::PathFilter filter;
  if (filterFun) filter = askFilter;
  try {
    nixstore::checkName(name);
  } catch (nixstore::Error &e) {
    throw EvalError(composite::cat("invalid store path name: ", e.what()), pos);
  }
  composite::Text dst;
  try {
    if (expected && !filterFun) {
      composite::Text exp = nixstore::makeFixedOutputPath(st.store->storeDir(), name, method, *expected);
      if (st.store->isValidPath(exp)) dst = composite::mv(exp);
    }
    if (dst.empty())
      dst = st.store->addToStore(name, real, method,
                                 expected ? expected->algo : nixstore::HashAlgo::SHA256, filter, {}, expected);
  } catch (nixstore::Error &e) {
    throw EvalError(e.what(), pos);
  }
  st.mkStoreString(v, dst);
}

static composite::Text downloadToTemp(std::string_view url, PosPtr pos) {
  char tmpl[] = "/tmp/mlnix-dl-XXXXXX";
  int fd = mkstemp(tmpl);
  if (fd < 0) throw EvalError("cannot create temporary file", pos);
  close(fd);
  composite::Text out;
  int rc;
  if (url.rfind("file://", 0) == 0) {
    rc = nixstore::runProgram("cp", progArgs(url.substr(7), tmpl), &out);
  } else {
    rc = nixstore::runProgram("curl", progArgs("-fsSL", "--retry", "3", "-o", tmpl, url), &out);
  }
  if (rc != 0) {
    unlink(tmpl);
    throw EvalError(composite::cat("unable to download '", url, "': HTTP error (curl exit code ", rc, ")"), pos);
  }
  return composite::Text(tmpl);
}

static composite::Text urlBaseName(std::string_view url) {
  std::string_view u = url;
  auto q = u.find_first_of("?#");
  if (q != std::string_view::npos) u = u.substr(0, q);
  auto s = u.rfind('/');
  return composite::Text(s == std::string_view::npos ? u : u.substr(s + 1));
}

static void fetchImpl(EvalState &st, A args, Value &v, PosPtr pos, bool unpack, const char *who) {
  composite::Text url, name;
  composite::Maybe<nixstore::Hash> expected;
  st.forceValue(*args[0], pos);
  if (args[0]->type == VType::Attrs) {
    for (auto &a : *args[0]->attrs) {
      auto n = st.symbols[a.name];
      if (n == "url") url = composite::Text(st.forceStringNoCtx(*a.value, pos));
      else if (n == "sha256") {
        auto h = st.forceStringNoCtx(*a.value, pos);
        try {
          expected = nixstore::parseHash(h, nixstore::HashAlgo::SHA256);
        } catch (nixstore::Error &e) {
          throw EvalError(e.what(), pos);
        }
      } else if (n == "hash") {
        auto h = st.forceStringNoCtx(*a.value, pos);
        try {
          expected = nixstore::parseHash(h, nullptr);
        } catch (nixstore::Error &e) {
          throw EvalError(e.what(), pos);
        }
      } else if (n == "name") name = composite::Text(st.forceStringNoCtx(*a.value, pos));
      else throw EvalError(composite::cat("unsupported argument '", n, "' to '", who, "'"), pos);
    }
    if (url.empty()) throw EvalError("'url' argument required", pos);
  } else {
    url = composite::Text(st.forceStringNoCtx(*args[0], pos));
  }
  if (name.empty()) name = unpack ? "source" : urlBaseName(url);
  if (st.settings.pureEval && !expected)
    throw EvalError(composite::cat("in pure evaluation mode, '", who, "' requires a 'sha256' argument"), pos);
  auto method = unpack ? nixstore::FileIngestionMethod::NixArchive : nixstore::FileIngestionMethod::Flat;
  if (expected) {
    composite::Text exp = nixstore::makeFixedOutputPath(st.store->storeDir(), name, method, *expected);
    if (st.store->isValidPath(exp)) {
      st.mkStoreString(v, exp);
      return;
    }
  }
  composite::Text file = downloadToTemp(url, pos);
  composite::Text dst;
  nixstore::Store::FetchWrites writes(*st.store);
  try {
    if (unpack) {
      char dtmpl[] = "/tmp/mlnix-unpack-XXXXXX";
      if (!mkdtemp(dtmpl)) throw EvalError("cannot create temporary directory", pos);
      composite::Text out;
      int rc = nixstore::runProgram("tar", progArgs("xf", file, "-C", dtmpl), &out);
      unlink(file.c_str());
      if (rc != 0) {
        nixstore::deletePathRecursive(dtmpl);
        throw EvalError(composite::cat("failed to unpack '", url, "'"), pos);
      }
      // Use the single top-level directory if there is one.
      composite::MutableSeries<composite::Text> entries;
      if (DIR *d = opendir(dtmpl)) {
        while (auto *e = readdir(d)) {
          std::string_view n = e->d_name;
          if (n != "." && n != "..") entries.append(composite::Text(n));
        }
        closedir(d);
      }
      composite::Text root(dtmpl);
      if (entries.size() == 1 && fileTypeOf(composite::cat(root, '/', entries[0])) == "directory") root.put('/').put(entries[0]);
      dst = st.store->addToStore(name, root, method, nixstore::HashAlgo::SHA256, nullptr, {}, expected);
      nixstore::deletePathRecursive(dtmpl);
    } else {
      dst = st.store->addToStore(name, file, method, expected ? expected->algo : nixstore::HashAlgo::SHA256, nullptr, {},
                                 expected);
      unlink(file.c_str());
    }
  } catch (nixstore::Error &e) {
    throw EvalError(e.what(), pos);
  }
  st.mkStoreString(v, dst);
}

/// Call attribute ATTR of the embedded <nix/flake.nix> on the primop's argument.
static void corepkgCall(EvalState &st, const char *attr, A args, Value &v, PosPtr pos) {
  Value *lib = st.evalFile("/__corepkgs__/flake.nix");
  st.forceAttrs(*lib, pos);
  const Attr *a = lib->attrs->get(st.symbols.create(attr));
  if (!a) throw EvalError(composite::cat("<nix/flake.nix> has no '", attr, "'"), pos);
  Value *callArgs[1] = {args[0]};
  st.callFunction(*a->value, 1, callArgs, v, pos);
}

static void fetchGit(EvalState &st, A args, Value &v, PosPtr pos) {
  composite::Text url, ref, rev, name("source");
  bool submodules = false, shallow = false, allRefs = false;
  st.forceValue(*args[0], pos);
  if (args[0]->type == VType::Attrs) {
    for (auto &a : *args[0]->attrs) {
      auto n = st.symbols[a.name];
      if (n == "url") {
        NixStringContext ctx;
        url = st.coerceToString(*a.value, ctx, false, false, pos);
      } else if (n == "ref") ref = composite::Text(st.forceStringNoCtx(*a.value, pos));
      else if (n == "rev") rev = composite::Text(st.forceStringNoCtx(*a.value, pos));
      else if (n == "name") name = composite::Text(st.forceStringNoCtx(*a.value, pos));
      else if (n == "submodules") submodules = st.forceBool(*a.value, pos);
      else if (n == "shallow") shallow = st.forceBool(*a.value, pos);
      else if (n == "allRefs") allRefs = st.forceBool(*a.value, pos);
      else if (n == "narHash" || n == "lastModified" || n == "revCount" || n == "exportIgnore") {
      } else throw EvalError(composite::cat("unsupported argument '", n, "' to 'fetchGit'"), pos);
    }
  } else {
    NixStringContext ctx;
    url = st.coerceToString(*args[0], ctx, false, false, pos);
  }
  (void)allRefs;
  if (st.settings.pureEval && rev.empty())
    throw EvalError("in pure evaluation mode, 'fetchGit' requires a Git revision", pos);
  char tmpl[] = "/tmp/mlnix-git-XXXXXX";
  if (!mkdtemp(tmpl)) throw EvalError("cannot create temporary directory", pos);
  composite::Text dir = composite::cat(tmpl, "/checkout");
  composite::Text out;
  composite::MutableSeries<composite::Text> cloneArgs = {"clone", "--quiet"};
  if (shallow && rev.empty()) cloneArgs.append("--depth=1");
  if (!ref.empty() && rev.empty()) {
    cloneArgs.append("--branch");
    cloneArgs.append(ref.rfind("refs/heads/", 0) == 0 ? composite::Text(ref.substr(11)) : ref.clone());
  }
  cloneArgs.append(url.clone());
  cloneArgs.append(dir.clone());
  if (nixstore::runProgram("git", cloneArgs, &out) != 0) {
    nixstore::deletePathRecursive(tmpl);
    throw EvalError(composite::cat("failed to clone '", url, "'"), pos);
  }
  if (!rev.empty() && nixstore::runProgram("git", progArgs("-C", dir, "checkout", "--quiet", rev), &out) != 0) {
    nixstore::deletePathRecursive(tmpl);
    throw EvalError(composite::cat("cannot find Git revision '", rev, "' in '", url, "'"), pos);
  }
  if (submodules) nixstore::runProgram("git", progArgs("-C", dir, "submodule", "update", "--init", "--recursive", "--quiet"), &out);
  composite::Text headRev;
  nixstore::runProgram("git", progArgs("-C", dir, "rev-parse", "HEAD"), &headRev);
  while (!headRev.empty() && isspace((unsigned char)headRev.back())) headRev.pop_back();
  composite::Text countS, timeS;
  nixstore::runProgram("git", progArgs("-C", dir, "rev-list", "--count", "HEAD"), &countS);
  nixstore::runProgram("git", progArgs("-C", dir, "log", "-1", "--format=%ct", "HEAD"), &timeS);
  // Export the tree without .git.
  nixstore::deletePathRecursive(composite::cat(dir, "/.git"));
  composite::Text dst;
  nixstore::Store::FetchWrites writes(*st.store);
  try {
    dst = st.store->addToStore(name, dir);
  } catch (nixstore::Error &e) {
    nixstore::deletePathRecursive(tmpl);
    throw EvalError(e.what(), pos);
  }
  auto [narHash, narSize] = nixstore::hashPath(st.store->toReal(dst));
  nixstore::deletePathRecursive(tmpl);
  EvalState::BindingsBuilder bb(st);
  st.mkStoreString(bb.alloc(st.s.outPath), dst);
  st.mkString(bb.alloc(st.s.rev), headRev);
  st.mkString(bb.alloc(st.s.shortRev), headRev.substr(0, 7));
  int64_t lm = (int64_t)nixsys::readSigned(timeS).value;
  st.mkInt(bb.alloc(st.s.revCount), (int64_t)nixsys::readSigned(countS).value);
  st.mkInt(bb.alloc(st.s.lastModified), lm);
  char buf[32];
  time_t t = lm;
  struct tm tmv;
  gmtime_r(&t, &tmv);
  strftime(buf, sizeof buf, "%Y%m%d%H%M%S", &tmv);
  st.mkString(bb.alloc(st.s.lastModifiedDate), buf);
  st.mkString(bb.alloc(st.s.narHash), narHash.to_string(nixstore::HashFormat::SRI, true));
  st.mkBool(bb.alloc(st.s.submodules), submodules);
  st.mkAttrs(v, bb.finish());
}

static void registerBoundary(EvalState &S);

void registerStoreBuiltins(EvalState &state) {
  auto &S = state;
  S.addPrimOp("derivationStrict", derivationStrict);
  S.addPrimOp("placeholder", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto o = st.forceStringNoCtx(*args[0], pos, "while evaluating the first argument passed to builtins.placeholder");
    st.mkString(v, nixstore::hashPlaceholder(o));
  });
  S.addPrimOp("__toFile", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto name = st.forceStringNoCtx(*args[0], pos, "while evaluating the first argument passed to builtins.toFile");
    NixStringContext ctx;
    auto contents = st.forceString(*args[1], ctx, pos, "while evaluating the second argument passed to builtins.toFile");
    nixstore::SortedSet refs;
    for (auto &c : ctx) {
      if (c[0] == '=' || c[0] == '!')
        throw EvalError(composite::cat("files created by builtins.toFile may not reference derivations, but ", name,
                                       " references ", c),
                        pos);
      refs.insert(c);
    }
    composite::Text p;
    try {
      p = st.store->addTextToStore(name, contents, refs);
    } catch (nixstore::Error &e) {
      throw EvalError(e.what(), pos);
    }
    st.mkStoreString(v, p);
  });
  S.addPrimOp("__storePath", [](EvalState &st, A args, Value &v, PosPtr pos) {
    if (st.settings.pureEval) throw EvalError("'builtins.storePath' is not allowed in pure evaluation mode", pos);
    NixStringContext ctx;
    composite::Text p = st.coerceToPath(*args[0], ctx, pos, "while evaluating the first argument passed to 'builtins.storePath'");
    if (!nixstore::isInStore(st.store->storeDir(), p))
      throw EvalError(composite::cat("path '", p, "' is not in the Nix store"), pos);
    composite::Text sp = nixstore::toStorePath(st.store->storeDir(), p);
    if (!st.store->isValidPath(sp)) st.store->ensurePath(sp);
    ctx.insert(st.copyString(sp));
    st.mkString(v, p, ctx);
  });
  S.addPrimOp("__toPath", [](EvalState &st, A args, Value &v, PosPtr pos) {
    NixStringContext ctx;
    composite::Text p = st.coerceToPath(*args[0], ctx, pos, "while evaluating the first argument passed to builtins.toPath");
    st.mkString(v, nixfe::canonPath(p), ctx);
  });
  S.addPrimOp("__pathExists", [](EvalState &st, A args, Value &v, PosPtr pos) {
    st.forceValue(*args[0], pos);
    NixStringContext ctx;
    bool mustBeDir = false;
    if (args[0]->type == VType::String) {
      auto sv = args[0]->sv();
      mustBeDir = (sv.size() >= 1 && sv.back() == '/') || (sv.size() >= 2 && sv.substr(sv.size() - 2) == "/.");
    }
    composite::Text p = st.coerceToPath(*args[0], ctx, pos, "while realising the context of a path");
    try {
      st.realiseContext(ctx, pos);
    } catch (EvalError &) {
      st.mkBool(v, false);
      return;
    }
    composite::Text real = st.realisePath(nixfe::canonPath(p), pos);
    struct stat sb;
    nixprefetch::note('S', real.c_str());
    bool ok = mustBeDir ? (stat(real.c_str(), &sb) == 0 && S_ISDIR(sb.st_mode)) : (stat(real.c_str(), &sb) == 0 || nixstore::pathExists(real));
    st.mkBool(v, ok);
  });
  S.addPrimOp("__readFile", [](EvalState &st, A args, Value &v, PosPtr pos) {
    NixStringContext ctx;
    composite::Text p = st.coerceToPath(*args[0], ctx, pos, "while evaluating the first argument passed to builtins.readFile");
    st.realiseContext(ctx, pos);
    composite::Text real = st.realisePath(p, pos);
    composite::Text s;
    try {
      s = nixstore::readFile(real);
    } catch (nixstore::Error &e) {
      throw EvalError(e.what(), pos);
    }
    if (s.find('\0') != composite::npos)
      throw EvalError(composite::cat("the contents of the file '", p, "' cannot be represented as a Nix string"), pos);
    NixStringContext refs;
    if (nixstore::isInStore(st.store->storeDir(), p)) {
      composite::Text sp = nixstore::toStorePath(st.store->storeDir(), p);
      if (auto info = st.store->queryPathInfo(sp))
        for (auto &r : info->references) refs.insert(st.copyString(r));
    }
    st.mkString(v, s, refs);
  });
  S.addPrimOp("__readDir", [](EvalState &st, A args, Value &v, PosPtr pos) {
    NixStringContext ctx;
    composite::Text p = st.coerceToPath(*args[0], ctx, pos, "while evaluating the first argument passed to builtins.readDir");
    st.realiseContext(ctx, pos);
    composite::Text real = st.realisePath(p, pos);
    nixprefetch::note('D', real.c_str());
    DIR *d = opendir(real.c_str());
    if (!d) throw EvalError(composite::cat("cannot read directory '", p, "': ", strerror(errno)), pos);
    // The entries first, then the set at their count, written where it lives; a type is a window on its literal, not a copy.
    struct Entry { Symbol name; const char *type; };
    composite::MutableSeries<Entry> entries;
    while (auto *e = readdir(d)) {
      std::string_view n = e->d_name;
      if (n == "." || n == "..") continue;
      entries.append({st.symbols.create(n), dirEntryType(real, *e)});
    }
    closedir(d);
    EvalState::BindingsBuilder bb(st, entries.size());
    for (const Entry &e : entries) st.mkStringWindow(bb.alloc(e.name), e.type);
    st.mkAttrs(v, bb.finish());
  });
  S.addPrimOp("__readFileType", [](EvalState &st, A args, Value &v, PosPtr pos) {
    NixStringContext ctx;
    composite::Text p = st.coerceToPath(*args[0], ctx, pos, "while evaluating the first argument passed to builtins.readFileType");
    st.realiseContext(ctx, pos);
    std::string_view t = fileTypeOf(st.realisePath(p, pos));
    if (t.empty()) throw EvalError(composite::cat("getting status of '", p, "': No such file or directory"), pos);
    st.mkString(v, t);
  });
  S.addPrimOp("__hashFile", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto algoS = st.forceStringNoCtx(*args[0], pos, "while evaluating the first argument passed to builtins.hashFile");
    auto algo = nixstore::parseHashAlgo(algoS);
    if (!algo) throw EvalError(composite::cat("unknown hash algorithm '", algoS, "', expect 'blake3', 'md5', 'sha1', 'sha256', or 'sha512'"), pos);
    NixStringContext ctx;
    composite::Text p = st.coerceToPath(*args[1], ctx, pos, "while evaluating the second argument passed to builtins.hashFile");
    st.realiseContext(ctx, pos);
    try {
      st.mkString(v, nixstore::hashFile(*algo, st.realisePath(p, pos)).to_string(nixstore::HashFormat::Base16, false));
    } catch (nixstore::Error &e) {
      throw EvalError(e.what(), pos);
    }
  });
  S.addPrimOp("__hashString", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto algoS = st.forceStringNoCtx(*args[0], pos, "while evaluating the first argument passed to builtins.hashString");
    auto algo = nixstore::parseHashAlgo(algoS);
    if (!algo) throw EvalError(composite::cat("unknown hash algorithm '", algoS, "', expect 'blake3', 'md5', 'sha1', 'sha256', or 'sha512'"), pos);
    NixStringContext ctx;
    auto s = st.forceString(*args[1], ctx, pos, "while evaluating the second argument passed to builtins.hashString");
    st.mkString(v, nixstore::hashString(*algo, s).to_string(nixstore::HashFormat::Base16, false));
  });
  S.addPrimOp("__convertHash", [](EvalState &st, A args, Value &v, PosPtr pos) {
    st.forceAttrs(*args[0], pos, "while evaluating the first argument passed to builtins.convertHash");
    const Attr *h = args[0]->attrs->get(st.symbols.create("hash"));
    if (!h) throw EvalError("attribute 'hash' missing", pos);
    auto hs = st.forceStringNoCtx(*h->value, pos, "while evaluating the attribute 'hash'");
    composite::Maybe<nixstore::HashAlgo> algo;
    if (const Attr *a = args[0]->attrs->get(st.symbols.create("hashAlgo"))) {
      auto as = st.forceStringNoCtx(*a->value, pos, "while evaluating the attribute 'hashAlgo'");
      algo = nixstore::parseHashAlgo(as);
      if (!algo) throw EvalError(composite::cat("unknown hash algorithm '", as, "', expect 'blake3', 'md5', 'sha1', 'sha256', or 'sha512'"), pos);
    }
    const Attr *f = args[0]->attrs->get(st.symbols.create("toHashFormat"));
    if (!f) throw EvalError("attribute 'toHashFormat' missing", pos);
    auto fs = st.forceStringNoCtx(*f->value, pos, "while evaluating the attribute 'toHashFormat'");
    nixstore::HashFormat fmt;
    if (fs == "base16") fmt = nixstore::HashFormat::Base16;
    else if (fs == "nix32" || fs == "base32") fmt = nixstore::HashFormat::Nix32;
    else if (fs == "base64") fmt = nixstore::HashFormat::Base64;
    else if (fs == "sri") fmt = nixstore::HashFormat::SRI;
    else throw EvalError(composite::cat("unknown hash format '", fs, "', expect 'base16', 'base32', 'base64', or 'sri'"), pos);
    try {
      nixstore::Hash hash = nixstore::parseHash(hs, algo);
      st.mkString(v, hash.to_string(fmt, fmt == nixstore::HashFormat::SRI));
    } catch (nixstore::Error &e) {
      throw EvalError(e.what(), pos);
    }
  });
  S.addPrimOp("__path", [](EvalState &st, A args, Value &v, PosPtr pos) {
    st.forceAttrs(*args[0], pos, "while evaluating the argument passed to 'builtins.path'");
    composite::Text path, name;
    Value *filter = nullptr;
    auto method = nixstore::FileIngestionMethod::NixArchive;
    composite::Maybe<nixstore::Hash> expected;
    NixStringContext ctx;
    for (auto &a : *args[0]->attrs) {
      auto n = st.symbols[a.name];
      if (n == "path") path = st.coerceToPath(*a.value, ctx, pos, "while evaluating the 'path' attribute passed to 'builtins.path'");
      else if (n == "name") name = composite::Text(st.forceStringNoCtx(*a.value, pos));
      else if (n == "filter") { st.forceFunction(*a.value, pos); filter = a.value; }
      else if (n == "recursive") method = st.forceBool(*a.value, pos) ? nixstore::FileIngestionMethod::NixArchive : nixstore::FileIngestionMethod::Flat;
      else if (n == "sha256") {
        try {
          expected = nixstore::parseHash(st.forceStringNoCtx(*a.value, pos), nixstore::HashAlgo::SHA256);
        } catch (nixstore::Error &e) {
          throw EvalError(e.what(), pos);
        }
      } else throw EvalError(composite::cat("unsupported argument '", n, "' to 'builtins.path'"), pos);
    }
    if (path.empty()) throw EvalError("missing required 'path' attribute in the first argument to 'builtins.path'", pos);
    if (name.empty()) name = nixstore::baseNameOf(path);
    addPath(st, pos, name, path, filter, method, expected, v, ctx);
  });
  S.addPrimOp("__filterSource", [](EvalState &st, A args, Value &v, PosPtr pos) {
    NixStringContext ctx;
    composite::Text path = st.coerceToPath(*args[1], ctx, pos, "while evaluating the second argument (the path to filter) passed to 'builtins.filterSource'");
    st.forceFunction(*args[0], pos);
    addPath(st, pos, nixstore::baseNameOf(path), path, args[0], nixstore::FileIngestionMethod::NixArchive,
            nullptr, v, ctx);
  });
  S.addPrimOp("__fetchurl", [](EvalState &st, A args, Value &v, PosPtr pos) { fetchImpl(st, args, v, pos, false, "fetchurl"); });
  S.addPrimOp("fetchTarball", [](EvalState &st, A args, Value &v, PosPtr pos) { fetchImpl(st, args, v, pos, true, "fetchTarball"); });
  S.addPrimOp("fetchGit", fetchGit);
  // Flakes are Nix (lib/Corepkgs/flake.nix); the host supplies the fetchers it calls.
  S.addPrimOp("fetchTree", [](EvalState &st, A args, Value &v, PosPtr pos) { corepkgCall(st, "fetchTree", args, v, pos); });
  S.addPrimOp("getFlake", [](EvalState &st, A args, Value &v, PosPtr pos) { corepkgCall(st, "getFlake", args, v, pos); });
  S.addPrimOp("fetchMercurial", [](EvalState &st, A args, Value &v, PosPtr pos) {
    throw EvalError("fetchMercurial is not supported by mlnix", pos);
  });
  registerBoundary(S);
}


//===----------------------------------------------------------------------===//
// The process and file-system boundary: the effects lib/Corepkgs/cli.nix needs, and no more.  Each takes one
// value (a string, or a set of named arguments) and returns null, or the set of what the process printed.
//===----------------------------------------------------------------------===//

static Value *namedArg(EvalState &st, Value &set, const char *name, PosPtr pos) {
  st.forceAttrs(set, pos);
  const Attr *a = set.attrs->get(st.symbols.create(name));
  if (!a) throw EvalError(composite::cat("attribute '", name, "' missing"), pos);
  return a->value;
}

static composite::Text pathArg(EvalState &st, Value &set, const char *name, PosPtr pos) {
  return composite::Text(st.forceStringNoCtx(*namedArg(st, set, name, pos), pos));
}

static composite::MutableSeries<composite::Text> wordsOf(EvalState &st, Value &list, PosPtr pos) {
  st.forceList(list, pos);
  composite::MutableSeries<composite::Text> words;
  for (size_t i = 0; i < list.listSize(); i++) words.append(composite::Text(st.forceStringNoCtx(*list.list.elems[i], pos)));
  return words;
}

static void fsEffect(EvalState &st, Value &v, PosPtr pos, const char *what, int rc, std::string_view path) {
  if (rc != 0) throw EvalError(composite::cat("cannot ", what, " '", path, "': ", strerror(errno)), pos);
  st.mkNull(v);
}

static void registerBoundary(EvalState &S) {
  S.addPrimOp("fsMkdir", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text path(st.forceStringNoCtx(*args[0], pos));
    int rc = mkdir(path.c_str(), 0755);
    if (rc != 0 && errno == EEXIST) rc = 0;
    fsEffect(st, v, pos, "create directory", rc, path);
  });
  S.addPrimOp("fsSymlink", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text target = pathArg(st, *args[0], "target", pos), link = pathArg(st, *args[0], "link", pos);
    fsEffect(st, v, pos, "link", symlink(target.c_str(), link.c_str()), link);
  });
  S.addPrimOp("fsRename", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text from = pathArg(st, *args[0], "from", pos), to = pathArg(st, *args[0], "to", pos);
    fsEffect(st, v, pos, "rename", rename(from.c_str(), to.c_str()), from);
  });
  S.addPrimOp("fsWrite", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text path = pathArg(st, *args[0], "path", pos), text = pathArg(st, *args[0], "text", pos);
    try {
      nixstore::writeFile(path, text);
    } catch (nixstore::Error &e) {
      throw EvalError(e.what(), pos);
    }
    st.mkNull(v);
  });
  S.addPrimOp("fsUnlink", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text path(st.forceStringNoCtx(*args[0], pos));
    unlink(path.c_str());
    st.mkNull(v);
  });
  S.addPrimOp("storeValid", [](EvalState &st, A args, Value &v, PosPtr pos) {
    st.mkBool(v, st.store->isValidPath(st.forceStringNoCtx(*args[0], pos)));
  });
  // storeImportNar { path; nar; narHash; references; deriver; ca; }: restore the NAR file `nar` as store path `path`, check it
  // against `narHash`, and register it with its references (what a binary cache's narinfo says).
  S.addPrimOp("storeImportNar", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text path = pathArg(st, *args[0], "path", pos), nar = pathArg(st, *args[0], "nar", pos);
    nixstore::PathInfo info;
    info.path = path.clone();
    info.deriver = pathArg(st, *args[0], "deriver", pos);
    info.ca = pathArg(st, *args[0], "ca", pos);
    for (auto &r : wordsOf(st, *namedArg(st, *args[0], "references", pos), pos)) info.references.insert(r);
    nixstore::Store::FetchWrites writes(*st.store);
    composite::Text real = st.store->toReal(path);
    try {
      nixstore::Hash want = nixstore::parseHash(pathArg(st, *args[0], "narHash", pos), nullptr);
      nixstore::createDirs(nixstore::dirOf(real));
      if (nixstore::pathExists(real)) nixstore::deletePathRecursive(real);
      nixstore::restorePath(real, nixstore::readFile(nar));
      auto [got, size] = nixstore::hashPath(real);
      if (!(got == want)) {
        nixstore::deletePathRecursive(real);
        throw EvalError(composite::cat("hash mismatch in the NAR of '", path, "': wanted ", want.to_string(nixstore::HashFormat::SRI, true), ", got ",
                                       got.to_string(nixstore::HashFormat::SRI, true)), pos);
      }
      info.narHash = got;
      info.narSize = size;
      st.store->registerValidPath(info);
    } catch (nixstore::Error &e) {
      throw EvalError(e.what(), pos);
    }
    st.mkNull(v);
  });
  // cryptoVerify { sig; message; key; }: an Ed25519 signature (base64) over `message` by a public key (base64).
  S.addPrimOp("cryptoVerify", [](EvalState &st, A args, Value &v, PosPtr pos) {
    st.mkBool(v, nixstore::ed25519VerifyBase64(pathArg(st, *args[0], "sig", pos), pathArg(st, *args[0], "message", pos), pathArg(st, *args[0], "key", pos)));
  });
  // storeDerivation DRVPATH: the derivation as `nix derivation show` prints it (JSON), from this evaluation's own record of it.
  S.addPrimOp("storeDerivation", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text drvPath(st.forceStringNoCtx(*args[0], pos));
    try {
      st.mkString(v, nixstore::derivationToJSON(st.store->storeDir(), drvPath, st.store->readDerivation(drvPath)));
    } catch (nixstore::Error &e) {
      throw EvalError(e.what(), pos);
    }
  });
  S.addPrimOp("fsReadLink", [](EvalState &st, A args, Value &v, PosPtr pos) { // the link's target, or null when it is not a link
    composite::Text path(st.forceStringNoCtx(*args[0], pos));
    char buf[4096];
    ssize_t n = readlink(path.c_str(), buf, sizeof buf);
    if (n < 0) st.mkNull(v);
    else st.mkString(v, std::string_view(buf, size_t(n)));
  });
  // A store path where it lies on disk: itself, or inside the chroot store when the store directory is not there.
  S.addPrimOp("storeReal", [](EvalState &st, A args, Value &v, PosPtr pos) {
    st.mkString(v, st.store->toReal(st.forceStringNoCtx(*args[0], pos)));
  });
  S.addPrimOp("procSelf", [](EvalState &st, A args, Value &v, PosPtr pos) { st.mkString(v, nixsys::executablePath()); });
  // procRun { prog; args; }: run it, standard error shared, and answer { status; stdout; }.
  S.addPrimOp("procRun", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text prog = pathArg(st, *args[0], "prog", pos);
    composite::Text out;
    int rc = nixstore::runProgram(prog, wordsOf(st, *namedArg(st, *args[0], "args", pos), pos), &out);
    EvalState::BindingsBuilder bb(st);
    st.mkInt(bb.alloc(st.symbols.create("status")), rc);
    st.mkString(bb.alloc(st.symbols.create("stdout")), out);
    st.mkAttrs(v, bb.finish());
  });
  // procExec { prog; args; }: become it (this process ends there).
  S.addPrimOp("procExec", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text prog = pathArg(st, *args[0], "prog", pos);
    composite::MutableSeries<composite::Text> words = wordsOf(st, *namedArg(st, *args[0], "args", pos), pos);
    composite::MutableSeries<char *> argv;
    argv.append(const_cast<char *>(prog.c_str()));
    for (auto &w : words) argv.append(const_cast<char *>(w.c_str()));
    argv.append(nullptr);
    fflush(stdout);
    execvp(prog.c_str(), argv.data());
    throw EvalError(composite::cat("cannot execute '", prog, "': ", strerror(errno)), pos);
  });
}

} // namespace nixev

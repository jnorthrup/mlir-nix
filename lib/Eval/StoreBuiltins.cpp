//===- StoreBuiltins.cpp - Builtins that touch the store / file system ----===//

#include "Composite/Mutable.h"
#include "Nix/Prefetch.h"
#include "Nix/Eval.h"
#include "Nix/Numbers.h"
#include "llvm/ADT/StringSet.h"
#include <string.h>
#include <dirent.h>
#include <sys/stat.h>
#include <unistd.h>

extern char **environ;
extern "C" int64_t mlnix_ed25519_sign_b64(char *out, const char *msg, int64_t mlen, const char *key, int64_t keylen); // Ed25519.mlir
extern "C" int mlnix_ed25519_verify_b64(const char *sig, size_t siglen, const char *msg, size_t mlen, const char *key, size_t keylen);
extern "C" int64_t nixstore_ts_argv(const char *, const void *, int64_t, char **);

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
  for (auto &[name, o] : drv.outputs)
    st.mkString(bb.alloc(name), o.pathIn(st.store->storeDir(), drv.name, name), NixStringContext{st.copyString(drvMsg(DM_OUTCTX, name, drvPath))});
}

/// `import` of a valid store derivation: <nix/imported-drv-to-derivation.nix> on its path; false for any other path.
bool importDerivation(EvalState &st, std::string_view path, Value &v, PosPtr pos) {
  if (!path.ends_with(".drv") || !nixstore::isInStore(st.store->storeDir(), path) || !st.store->isValidPath(path)) return false;
  Value *p = st.allocValue();
  st.mkString(*p, path);
  st.callFunction(*st.evalFile("/__corepkgs__/imported-drv-to-derivation.nix"), *p, v, pos);
  return st.forceAttrs(v, pos, "while calling imported-drv-to-derivation.nix.gen.hh"), true;
}

static composite::MutableSeries<composite::Text> wordsOf(EvalState &st, Value &list, PosPtr pos);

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
          else if (i->name == st.s.outputs) handleOutputs(wordsOf(st, *i->value, pos));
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
            else if (i->name == st.s.outputs) handleOutputs(nixstore::wordsIn(s)); // the names are the words of the string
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
    if (structured)
      drv.structuredAttrs = composite::written(json.bytes.size() + jsonEnds.size() + 2, [&](char *p, size_t n) {
        return nixev_ts_drv_jsonobj(json.bytes.data(), jsonEnds.data(), int64_t(jsonEnds.size()), p, int64_t(n)); });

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
      nixstore::Hash h = nixstore::parseHashAllowEmpty(*outputHash, outputHashAlgo, &warning);
      if (!warning.empty()) st.warn(warning);
      nixstore::DerivationOutput o;
      o.kind = nixstore::DerivationOutput::CAFixed;
      o.method = ingestionMethod.value_or(nixstore::FileIngestionMethod::Flat);
      o.hash = h;
      o.hashAlgo = h.algo;
      o.path = o.fixedPath(st.store->storeDir(), drvName, "out");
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
      if (!outputHash) st.store->fillInOutputPaths(drv, &moduloInputs);
      drvPath = st.store->writeDerivation(std::move(drv));
      st.store->rememberDerivation(fingerprint, drvPath);
      if (!outputHash) st.store->hashLater(drvPath, std::move(moduloInputs)); // its modulo hash, for its dependents, made off this thread
    }
    EvalState::BindingsBuilder bb(st);
    st.mkString(bb.alloc(st.s.drvPath), drvPath, NixStringContext{st.copyString(drvMsg(DM_DRVCTX, drvPath))});
    addOutputsToResult(st, bb, drvPath, st.store->readDerivation(drvPath)); // the derivation as the store keeps it, not a copy
    st.mkAttrs(v, bb.finish());
  } catch (EvalError &e) {
    e.addTrace(nullptr, drvMsg(DM_DRV, drvName, st.showPos(st.positionOf(*nameAttr))));
    throw;
  } catch (nixstore::Error &se) { // a store's error (a hash, a path, the derivation's write): an evaluation error at the call, framed
    EvalError e(se.what(), pos);
    e.addTrace(nullptr, drvMsg(DM_DRV, drvName, st.showPos(st.positionOf(*nameAttr))));
    throw e;
  }
}

/// The type of a directory entry: the file system already told `readdir` (d_type), so no stat;
/// DT_UNKNOWN (some file systems) falls back to lstat, as upstream does.
static std::string_view dirEntryType(std::string_view dir, const dirent &e) {
  return nixstore::typeName(e.d_type == DT_UNKNOWN ? nixstore::typeOf(composite::cat(dir, '/', e.d_name))
                            : e.d_type == DT_REG ? 'r' : e.d_type == DT_DIR ? 'd' : e.d_type == DT_LNK ? 's' : 'u');
}

/// Shared implementation of builtins.path and builtins.filterSource: Nix's addPath, whose every error, a store's too, is
/// framed "while adding path".  The name is checked where the store makes the path, after the filter's walk (as Nix's).
static void addPath(EvalState &st, PosPtr pos, std::string_view name, std::string_view path, Value *filterFun,
                    nixstore::FileIngestionMethod method, composite::Maybe<nixstore::Hash> expected, Value &v,
                    const NixStringContext &ctx) try {
  st.realiseContext(ctx, pos);
  // Nix's addPath adds path.resolveSymlinks(): a link's target, as the filter sees it too (the name stays the link's)
  composite::Text from = followLinks(composite::Text(path), false), real = st.realisePath(from, pos);
  if (!nixstore::pathExists(real)) throw EvalError(composite::cat("path '", from, "' does not exist"), pos);
  // The Nix filter, as the store's walk asks it: named here, so the PathFilter that lends it to the walk refers to a live callable.
  auto askFilter = [&](std::string_view p, std::string_view type) {
    // Map physical path back to the logical one.
    composite::Text logical = composite::cat(from, p.substr(real.size()));
    Value *arg1 = st.newString(logical);
    Value *arg2 = st.newString(type.empty() ? nixstore::typeName(nixstore::typeOf(p)) : type); // a prehashed tree's walk knows the type
    Value *fargs[2] = {arg1, arg2};
    Value r;
    st.callFunction(*filterFun, 2, fargs, r, pos);
    return st.forceBool(r, pos, "while evaluating the return value of the path filter function");
  };
  nixstore::PathFilter filter;
  if (filterFun) filter = askFilter;
  composite::Text dst;
  if (expected && !filterFun) {
    composite::Text exp = nixstore::makeFixedOutputPath(st.store->storeDir(), name, method, *expected);
    if (st.store->isValidPath(exp)) dst = composite::mv(exp);
  }
  if (dst.empty())
    dst = st.store->addToStore(name, real, method,
                               expected ? expected->algo : nixstore::HashAlgo::SHA256, filter, {}, expected);
  st.mkStoreString(v, dst);
} catch (EvalError &e) {
  e.addTrace(nullptr, composite::cat("while adding path '", path, "'"));
  throw;
} catch (nixstore::Error &se) {
  throw EvalError(se.what()).addTrace(nullptr, composite::cat("while adding path '", path, "'"));
}

/// A fetch's temporary file or tree, deleted however the fetch ends (a store's error, a hash that does not match).
struct Gone { const char *d; ~Gone() { nixstore::deletePathRecursive(d); } };

/// Nix's fetch into the store: the URL's bytes into a fresh temporary directory (as Nix's prefetchFile names it,
/// $TMPDIR/nix-PID-N/tmp), made executable or unpacked (an archive's one top-level entry, else all of it: `one` says
/// whether a single entry is taken when it is not a directory), its hash in algo (its NAR's when recursive) refused
/// unless it is `expected` (the store's words), added under name.  The hash is put in *got.  Temporaries go however it ends.
static composite::Text fetchIntoStore(EvalState &st, std::string_view url, std::string_view name, nixstore::HashAlgo algo, bool recursive,
                                      bool unpack, bool executable, bool one, composite::Maybe<nixstore::Hash> expected, PosPtr pos,
                                      nixstore::Hash *got = nullptr) {
  try { nixstore::checkName(name); } catch (nixstore::Error &e) { throw EvalError(e.what(), pos); }
  auto method = recursive ? nixstore::FileIngestionMethod::NixArchive : nixstore::FileIngestionMethod::Flat;
  if (composite::Text p = expected ? nixstore::makeFixedOutputPath(st.store->storeDir(), name, method, *expected) : composite::Text(); !p.empty() && st.store->isValidPath(p)) {
    if (got) *got = *expected; // a path already there under the expected hash, taken as it is
    return p;
  }
  composite::Text dir = nixsys::tempDir(composite::cat("nix-", getpid()).c_str()), src = dir + "/tmp", tree = dir + "/unpacked", out;
  if (dir.empty()) throw EvalError(composite::cat("creating temporary directory: ", strerror(errno)), pos);
  Gone gone{dir.c_str()};
  try { nixstore::download(url, src); } catch (nixstore::Error &e) { throw EvalError(e.what(), pos); }
  if (executable) chmod(src.c_str(), 0700);
  if (unpack) {
    mkdir(tree.c_str(), 0700);
    if (nixstore::runProgram("tar", progArgs("xf", src, "-C", tree), &out) != 0) throw EvalError(composite::cat("failed to unpack '", url, "'"), pos);
    auto entries = nixstore::dirNames(tree);
    if (entries.empty() && one) throw EvalError(composite::cat("archive '", url, "' is empty"), pos);
    src = entries.size() == 1 && (one || nixstore::typeOf(composite::cat(tree, '/', entries[0])) == 'd') ? composite::cat(tree, '/', entries[0]) : composite::mv(tree);
  }
  if (got) *got = recursive ? nixstore::hashPath(src, nullptr, algo).a : nixstore::hashFile(algo, src);
  if (got && expected && !(*got == *expected)) throw EvalError(composite::cat("hash mismatch for '", src, "'"), pos); // prefetchFile's words
  nixstore::Store::FetchWrites writes(*st.store);
  return st.store->addToStore(name, src, method, algo, nullptr, {}, expected);
}

// Nix 2.35.4's fetch (primops/fetchTree.cc): url, sha256 and name, each forced at its attribute; the name (else the URL's
// base name, trailing slashes dropped) is checked before anything is fetched, with a hint for how the call gave it.
static void fetchImpl(EvalState &st, A args, Value &v, PosPtr pos, bool unpack, const char *who) {
  composite::Text url, name(unpack ? "source" : "");
  composite::Maybe<nixstore::Hash> expected;
  st.forceValue(*args[0], pos);
  bool attrs = args[0]->type == VType::Attrs, named = false, hasUrl = !attrs;
  if (attrs) {
    for (auto &a : *args[0]->attrs) {
      auto n = st.symbols[a.name];
      if (n == "url") url = composite::Text(st.forceStringNoCtx(*a.value, st.positionOf(a), "while evaluating the url we should fetch")), hasUrl = true;
      else if (n == "sha256")
        expected = nixstore::parseHash(st.forceStringNoCtx(*a.value, st.positionOf(a), "while evaluating the sha256 of the content we should fetch"), nixstore::HashAlgo::SHA256);
      else if (n == "name") name = composite::Text(st.forceStringNoCtx(*a.value, st.positionOf(a), "while evaluating the name of the content we should fetch")), named = true;
      else throw EvalError(composite::cat("unsupported argument '", n, "' to '", who, "'"), pos);
    }
    if (!hasUrl) throw EvalError("'url' argument required", pos);
  } else url = composite::Text(st.forceStringNoCtx(*args[0], pos, "while evaluating the url we should fetch"));
  size_t keep = url.size();
  while (keep > 1 && url[keep - 1] == '/') --keep;
  if (name.empty()) name = nixstore::baseNameOf({url.data(), keep});
  try {
    nixstore::checkName(name);
  } catch (nixstore::Error &e) {
    throw EvalError(composite::cat("invalid store path name when fetching URL '", url, "': ", e.what(), ". Please ",
                                   named ? "change the value for the 'name' attribute passed to '"
                                   : attrs ? "add a valid 'name' attribute to the argument for '"
                                           : "pass an attribute set with 'url' and 'name' attributes to '",
                                   who, attrs ? "', so" : "',  so", " that it can create a valid store path."), pos);
  }
  if (st.settings.pureEval && !expected)
    throw EvalError(composite::cat("in pure evaluation mode, '", who, "' requires a 'sha256' argument"), pos);
  st.mkStoreString(v, fetchIntoStore(st, url, name, expected && !unpack ? expected->algo : nixstore::HashAlgo::SHA256, unpack, unpack, false, false, expected, pos));
}

// Nix's fetchTree checks before it fetches (primops/fetchTree.cc, fetchers/tarball.cc), which lib/Corepkgs/flake.nix then
// does: a set's `type`, each other attribute a string, path, Boolean or non-negative integer; a tarball's `file:` path absolute
static void fetchTreeArgs(EvalState &st, Value &arg, PosPtr pos) {
  st.forceValue(arg, pos);
  if (arg.type == VType::String && arg.sv().starts_with("file:")) {
    static const char *const archives[] = {".zip", ".tar", ".tgz", ".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst"}; // hasTarballExtension
    std::string_view u = arg.sv(), p = u.substr(5), at = p.starts_with("//") ? p.substr(cp::min(p.size(), p.find('/', 2))) : p;
    bool tarball = false;
    for (const char *x : archives) tarball |= u.ends_with(x);
    if (tarball && !at.starts_with('/'))
      throw EvalError(cp::cat("tarball '", u, "' must use an absolute path. The 'file' scheme does not support relative paths.")).addTrace(nullptr, cp::cat("while fetching the input '", u, "'"));
  }
  if (arg.type != VType::Attrs) return;
  const Attr *t = arg.attrs->get(st.s.type);
  if (!t) throw EvalError("argument 'type' is missing in call to 'fetchTree'", pos);
  st.forceStringNoCtx(*t->value, st.positionOf(*t), "while evaluating the `type` argument passed to 'fetchTree'");
  for (const Attr &a : *arg.attrs) {
    if (&a == t || (st.forceValue(*a.value, st.positionOf(a)), a.value->type == VType::String || a.value->type == VType::Path || a.value->type == VType::Bool)) continue;
    if (a.value->type == VType::Int && a.value->integer < 0)
      throw EvalError(cp::cat("negative value given for 'fetchTree' argument '", st.symbols[a.name], "': ", a.value->integer), pos);
    if (a.value->type != VType::Int && st.symbols[a.name] != "publicKeys")
      throw TypeError(cp::cat("argument '", st.symbols[a.name], "' to 'fetchTree' is ", EvalState::showType(*a.value), " while a string, Boolean or integer is expected"));
  }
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
  bool submodules = false, shallow = false;
  auto urlOf = [&](Value &x) { NixStringContext ctx; return st.coerceToString(x, ctx, false, false, pos); };
  st.forceValue(*args[0], pos);
  if (args[0]->type == VType::Attrs) {
    for (auto &a : *args[0]->attrs) {
      auto n = st.symbols[a.name];
      if (n == "url") url = urlOf(*a.value);
      else if (n == "ref") ref = composite::Text(st.forceStringNoCtx(*a.value, pos));
      else if (n == "rev") rev = composite::Text(st.forceStringNoCtx(*a.value, pos));
      else if (n == "name") name = composite::Text(st.forceStringNoCtx(*a.value, pos));
      else if (n == "submodules") submodules = st.forceBool(*a.value, pos);
      else if (n == "shallow") shallow = st.forceBool(*a.value, pos);
      else if (n == "allRefs") st.forceBool(*a.value, pos); // every ref is fetched anyway
      else if (n == "narHash" || n == "lastModified" || n == "revCount" || n == "exportIgnore") {
      } else throw EvalError(composite::cat("unsupported argument '", n, "' to 'fetchGit'"), pos);
    }
  } else url = urlOf(*args[0]);
  if (st.settings.pureEval && rev.empty())
    throw EvalError("in pure evaluation mode, 'fetchGit' requires a Git revision", pos);
  // what `git -C repo ...` prints, without its last newline
  auto git = [](std::string_view repo, auto... words) {
    composite::Text o;
    nixstore::runProgram("git", progArgs("-C", repo, words...), &o);
    while (!o.empty() && isspace((unsigned char)o.back())) o.pop_back();
    return o;
  };
  // A checkout on this machine with changes that are not committed, when no commit is asked for: as Nix, its tracked files as
  // they are, under no revision but that of the commit they were changed from.
  composite::Text from(url.rfind("file://", 0) == 0 ? url.substr(7) : std::string_view(url)), dst, headRev, dirtyRev, countS, timeS;
  bool dirty = ref.empty() && rev.empty() && from[0] == '/' && nixstore::typeOf(composite::cat(from, "/.git")) &&
               !git(from, "status", "--porcelain", "--untracked-files=no").empty();
  nixstore::Store::FetchWrites writes(*st.store);
  if (dirty) {
    llvm::StringSet<> kept; // the files and the directories they are in, from the checkout's root
    composite::Text list = submodules ? git(from, "ls-files", "-z", "--recurse-submodules") : git(from, "ls-files", "-z");
    for (llvm::StringRef rest(list.data(), list.size()), f; !rest.empty();) {
      std::tie(f, rest) = rest.split('\0');
      if (nixstore::typeOf(composite::cat(from, "/", std::string_view(f.data(), f.size()))) == 'd') continue; // a submodule that was not asked for
      kept.insert(f);
      while (f.contains('/') && kept.insert(f = f.rsplit('/').first).second) {}
    }
    nixsys::lineToStderr(composite::cat("warning: Git tree '", from, "' is dirty"));
    try {
      dst = st.store->addToStore(name, from, nixstore::FileIngestionMethod::NixArchive, nixstore::HashAlgo::SHA256, [&](std::string_view path, std::string_view) {
        return kept.contains(llvm::StringRef(path.data(), path.size()).drop_front(from.size() + 1));
      });
    } catch (nixstore::Error &e) { throw EvalError(e.what(), pos); }
    dirtyRev = git(from, "rev-parse", "HEAD");
    timeS = git(from, "log", "-1", "--format=%ct", "HEAD");
    headRev = composite::Text("0000000000000000000000000000000000000000");
  } else {
    composite::Text tmp = nixsys::tempDir("mlnix-git");
    if (tmp.empty()) throw EvalError("cannot create temporary directory", pos);
    Gone gone{tmp.c_str()}; // the checkout, however this ends
    composite::Text dir = composite::cat(tmp, "/checkout"), out;
    composite::MutableSeries<composite::Text> cloneArgs = {"clone", "--quiet"};
    if (shallow && rev.empty()) cloneArgs.append("--depth=1");
    if (!ref.empty() && ref != "HEAD" && rev.empty()) {
      cloneArgs.append("--branch");
      cloneArgs.append(ref.rfind("refs/heads/", 0) == 0 ? composite::Text(ref.substr(11)) : ref.clone());
    }
    cloneArgs.append(url.clone());
    cloneArgs.append(dir.clone());
    if (nixstore::runProgram("git", cloneArgs, &out) != 0) throw EvalError(composite::cat("failed to clone '", url, "'"), pos);
    if (!rev.empty() && nixstore::runProgram("git", progArgs("-C", dir, "checkout", "--quiet", rev), &out) != 0)
      throw EvalError(composite::cat("cannot find Git revision '", rev, "' in '", url, "'"), pos);
    if (submodules) nixstore::runProgram("git", progArgs("-C", dir, "submodule", "update", "--init", "--recursive", "--quiet"), &out);
    headRev = git(dir, "rev-parse", "HEAD");
    countS = git(dir, "rev-list", "--count", "HEAD");
    timeS = git(dir, "log", "-1", "--format=%ct", "HEAD");
    // Export the tree without .git.
    nixstore::deletePathRecursive(composite::cat(dir, "/.git"));
    try { dst = st.store->addToStore(name, dir); } catch (nixstore::Error &e) { throw EvalError(e.what(), pos); }
  }
  auto [narHash, narSize] = nixstore::hashPath(st.store->toReal(dst));
  EvalState::BindingsBuilder bb(st);
  st.mkStoreString(bb.alloc(st.s.outPath), dst);
  st.mkString(bb.alloc(st.s.rev), headRev);
  st.mkString(bb.alloc(st.s.shortRev), headRev.substr(0, 7));
  if (!dirtyRev.empty()) {
    st.mkString(bb.alloc(st.symbols.create("dirtyRev")), composite::cat(dirtyRev, "-dirty"));
    st.mkString(bb.alloc(st.symbols.create("dirtyShortRev")), composite::cat(dirtyRev.substr(0, 7), "-dirty"));
  }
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

/// Nix's parseHashAlgo: the algorithm, or its error (Nix throws it as a usage error).
static nixstore::HashAlgo hashAlgo(llvm::StringRef s) {
  if (auto a = nixstore::parseHashAlgo(s)) return *a;
  throw UsageError(composite::cat("unknown hash algorithm '", s, "', expect 'blake3', 'md5', 'sha1', 'sha256', or 'sha512'"));
}

/// A file as Nix's source accessor reads one for a builtin: its links followed, refused when it is not a regular file.
static composite::Text regularFile(composite::Text real) {
  real = followLinks(composite::mv(real), false);
  if (char t = nixstore::typeOf(real); t && t != 'r') throw EvalError(composite::cat("file '", real, "' is not a regular file"));
  return real;
}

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
    composite::Text p = st.store->addTextToStore(name, contents, refs);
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
    bool mustBeDir = false;
    if (args[0]->type == VType::String) {
      auto sv = args[0]->sv();
      mustBeDir = (sv.size() >= 1 && sv.back() == '/') || (sv.size() >= 2 && sv.substr(sv.size() - 2) == "/.");
    }
    composite::Text p = st.realisedPath(*args[0], pos); // its errors propagate, as Nix's (it catches a restricted path alone)
    composite::Text real;
    try { real = st.realisePath(nixfe::canonPath(p), pos); } catch (RestrictedPathError &) { return st.mkBool(v, false); } // Nix's: false
    struct stat sb;
    nixprefetch::note('S', real.c_str());
    bool ok = mustBeDir ? (stat(real.c_str(), &sb) == 0 && S_ISDIR(sb.st_mode)) : (stat(real.c_str(), &sb) == 0 || nixstore::pathExists(real));
    st.mkBool(v, ok);
  });
  S.addPrimOp("__readFile", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text p = st.realisedPath(*args[0], pos);
    // a corepkg (<nix/get-env.sh>) is read from the binary as import reads it; any other path from its file
    composite::Text s = p.starts_with("/__corepkgs__/") ? readSource(p) : nixstore::readFile(regularFile(st.realisePath(p, pos)));
    if (s.find('\0') != composite::npos)
      throw EvalError(composite::cat("the contents of the file '", p, "' cannot be represented as a Nix string"), pos);
    NixStringContext refs; // a store file's: its path's references
    if (auto info = nixstore::isInStore(st.store->storeDir(), p) ? st.store->queryPathInfo(nixstore::toStorePath(st.store->storeDir(), p)) : composite::Maybe<nixstore::PathInfo>())
      for (auto &r : info->references) refs.insert(st.copyString(r));
    st.mkString(v, s, refs);
  });
  S.addPrimOp("__readDir", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text real = followLinks(st.realisePath(st.realisedPath(*args[0], pos), pos), false); // Nix's realisePath: its symlinks followed
    nixprefetch::note('D', real.c_str());
    DIR *d = opendir(real.c_str()); // Nix's readDirectory's messages
    if (!d) throw EvalError(errno == ENOENT ? composite::cat("path '", real, "' does not exist") : errno == ENOTDIR ? composite::cat("'", real, "' is not a directory") : composite::cat("opening directory '", real, "': ", strerror(errno)), pos);
    // The entries first, then the set at their count, written where it lives; a type is a window on its literal, not a copy.
    struct Entry { Symbol name; std::string_view type; };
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
    composite::Text p = st.realisedPath(*args[0], pos);
    std::string_view t = nixstore::typeName(nixstore::typeOf(st.realisePath(p, pos)));
    if (t.empty()) throw EvalError(composite::cat("getting status of '", p, "': No such file or directory"), pos);
    st.mkString(v, t);
  });
  S.addPrimOp("__hashFile", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto algo = hashAlgo(st.forceStringNoCtx(*args[0], pos, "while evaluating the first argument passed to builtins.hashFile"));
    st.mkString(v, nixstore::hashFile(algo, regularFile(st.realisePath(st.realisedPath(*args[1], pos), pos))).to_string(nixstore::HashFormat::Base16, false));
  });
  S.addPrimOp("__hashString", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto algo = hashAlgo(st.forceStringNoCtx(*args[0], pos, "while evaluating the first argument passed to builtins.hashString"));
    NixStringContext ctx;
    auto s = st.forceString(*args[1], ctx, pos, "while evaluating the second argument passed to builtins.hashString");
    st.mkString(v, nixstore::hashString(algo, s).to_string(nixstore::HashFormat::Base16, false));
  });
  S.addPrimOp("__convertHash", [](EvalState &st, A args, Value &v, PosPtr pos) {
    st.forceAttrs(*args[0], pos, "while evaluating the first argument passed to builtins.convertHash");
    const Attr *h = st.getAttr(args[0]->attrs, st.symbols.create("hash"), "while locating the attribute 'hash'");
    auto hs = st.forceStringNoCtx(*h->value, pos, "while evaluating the attribute 'hash'");
    composite::Maybe<nixstore::HashAlgo> algo;
    if (const Attr *a = args[0]->attrs->get(st.symbols.create("hashAlgo")))
      algo = hashAlgo(st.forceStringNoCtx(*a->value, pos, "while evaluating the attribute 'hashAlgo'"));
    const Attr *f = st.getAttr(args[0]->attrs, st.symbols.create("toHashFormat"), "while locating the attribute 'toHashFormat'");
    auto fs = st.forceStringNoCtx(*f->value, pos, "while evaluating the attribute 'toHashFormat'");
    nixstore::HashFormat fmt;
    if (fs == "base16") fmt = nixstore::HashFormat::Base16;
    else if (fs == "nix32" || fs == "base32") { fmt = nixstore::HashFormat::Nix32; if (fs[0] == 'b') st.warn("\"base32\" is a deprecated alias for hash format \"nix32\"."); } // Nix's parseHashFormatOpt
    else if (fs == "base64") fmt = nixstore::HashFormat::Base64;
    else if (fs == "sri") fmt = nixstore::HashFormat::SRI;
    else throw UsageError(composite::cat("unknown hash format '", fs, "', expect 'base16', 'base32', 'base64', or 'sri'"), pos); // Nix's parseHashFormat
    nixstore::Hash hash = nixstore::parseHash(hs, algo);
    st.mkString(v, hash.to_string(fmt, fmt == nixstore::HashFormat::SRI));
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
      if (n == "path") path = st.coerceToPath(*a.value, ctx, st.positionOf(a), "while evaluating the 'path' attribute passed to 'builtins.path'");
      else if (n == "name") name = composite::Text(st.forceStringNoCtx(*a.value, st.positionOf(a), "while evaluating the `name` attribute passed to builtins.path"));
      else if (n == "filter") { st.forceFunction(*a.value, st.positionOf(a), "while evaluating the `filter` parameter passed to builtins.path"); filter = a.value; }
      else if (n == "recursive") method = st.forceBool(*a.value, st.positionOf(a), "while evaluating the `recursive` attribute passed to builtins.path") ? nixstore::FileIngestionMethod::NixArchive : nixstore::FileIngestionMethod::Flat;
      else if (n == "sha256") expected = nixstore::parseHash(st.forceStringNoCtx(*a.value, st.positionOf(a), "while evaluating the `sha256` attribute passed to builtins.path"), nixstore::HashAlgo::SHA256);
      else throw EvalError(composite::cat("unsupported argument '", n, "' to 'builtins.path'"), st.positionOf(a));
    }
    if (path.empty()) throw EvalError("missing required 'path' attribute in the first argument to 'builtins.path'", pos);
    if (name.empty()) name = nixstore::baseNameOf(path, "source");
    addPath(st, pos, name, path, filter, method, expected, v, ctx);
  });
  S.addPrimOp("__filterSource", [](EvalState &st, A args, Value &v, PosPtr pos) {
    NixStringContext ctx;
    composite::Text path = st.coerceToPath(*args[1], ctx, pos, "while evaluating the second argument (the path to filter) passed to 'builtins.filterSource'");
    st.forceFunction(*args[0], pos, "while evaluating the first argument passed to builtins.filterSource");
    addPath(st, pos, nixstore::baseNameOf(path, "source"), path, args[0], nixstore::FileIngestionMethod::NixArchive,
            nullptr, v, ctx);
  });
  S.addPrimOp("__fetchurl", [](EvalState &st, A args, Value &v, PosPtr pos) { fetchImpl(st, args, v, pos, false, "fetchurl"); });
  S.addPrimOp("fetchTarball", [](EvalState &st, A args, Value &v, PosPtr pos) { fetchImpl(st, args, v, pos, true, "fetchTarball"); });
  S.addPrimOp("fetchGit", fetchGit);
  // Flakes are Nix (lib/Corepkgs/flake.nix); the host supplies the fetchers it calls.
  S.addPrimOp("fetchTree", [](EvalState &st, A args, Value &v, PosPtr pos) { fetchTreeArgs(st, *args[0], pos); corepkgCall(st, "fetchTree", args, v, pos); });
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
  return st.getAttr(set.attrs, st.symbols.create(name), "")->value;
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
static nixstore::SortedSet setOf(EvalState &st, Value &set, const char *name, PosPtr pos) { auto w = wordsOf(st, *namedArg(st, set, name, pos), pos); return {w.begin(), w.end()}; }

static void fsEffect(EvalState &st, Value &v, PosPtr pos, const char *what, int rc, std::string_view path) {
  if (rc != 0) throw EvalError(composite::cat("cannot ", what, " '", path, "': ", strerror(errno)), pos);
  st.mkNull(v);
}

static void registerBoundary(EvalState &S) {
  S.addPrimOp("fsMkdir", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text path(st.forceStringNoCtx(*args[0], pos));
    fsEffect(st, v, pos, "create directory", mkdir(path.c_str(), 0755) != 0 && errno != EEXIST, path); // one already there is fine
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
    nixstore::writeFile(pathArg(st, *args[0], "path", pos), pathArg(st, *args[0], "text", pos)), st.mkNull(v);
  });
  S.addPrimOp("fsUnlink", [](EvalState &st, A args, Value &v, PosPtr pos) { // a file, or a tree and all in it
    nixstore::deletePathRecursive(st.forceStringNoCtx(*args[0], pos)), st.mkNull(v);
  });
  // storePrefetch { url; name; algo; recursive; unpack; executable; expected (SRI or null); }: Nix's prefetchFile,
  // { path; hash (SRI); }
  S.addPrimOp("storePrefetch", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto flag = [&](const char *n) { return st.forceBool(*namedArg(st, *args[0], n, pos), pos); };
    auto algo = nixstore::parseHashAlgo(pathArg(st, *args[0], "algo", pos)).value_or(nixstore::HashAlgo::SHA256);
    Value *want = namedArg(st, *args[0], "expected", pos);
    composite::Maybe<nixstore::Hash> expected;
    if (st.forceValue(*want, pos), want->type != VType::Null) expected = nixstore::parseHash(st.forceStringNoCtx(*want, pos), algo);
    nixstore::Hash h;
    composite::Text path = fetchIntoStore(st, pathArg(st, *args[0], "url", pos), pathArg(st, *args[0], "name", pos), algo, flag("recursive"),
                                          flag("unpack"), flag("executable"), true, expected, pos, &h);
    EvalState::BindingsBuilder bb(st);
    st.mkString(bb.alloc(st.symbols.create("path")), path);
    st.mkString(bb.alloc(st.symbols.create("hash")), h.to_string(nixstore::HashFormat::SRI, true));
    st.mkAttrs(v, bb.finish());
  });
  // storeAddTree { name; path; references; }: a tree added as Nix adds a profile version (its NAR's SHA-256, referring
  // to those paths and never to itself); its store path
  S.addPrimOp("storeAddTree", [](EvalState &st, A args, Value &v, PosPtr pos) {
    nixstore::Store::FetchWrites writes(*st.store);
    st.mkString(v, st.store->addToStore(pathArg(st, *args[0], "name", pos), pathArg(st, *args[0], "path", pos), nixstore::FileIngestionMethod::NixArchive, nixstore::HashAlgo::SHA256, nullptr, setOf(st, *args[0], "references", pos)));
  });
  // storeImportNar { path; nar; narHash; references; deriver; ca; sigs; }: restore the NAR file `nar` as store path `path`,
  // check it against `narHash`, and register it with its references and signatures (what a binary cache's narinfo says).
  S.addPrimOp("storeImportNar", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text path = pathArg(st, *args[0], "path", pos), nar = pathArg(st, *args[0], "nar", pos);
    nixstore::PathInfo info;
    info.path = path.clone(), info.deriver = pathArg(st, *args[0], "deriver", pos), info.ca = pathArg(st, *args[0], "ca", pos);
    info.references = setOf(st, *args[0], "references", pos), info.sigs = setOf(st, *args[0], "sigs", pos);
    for (auto &r : info.references) // registered only with its closure there (Nix's registerValidPaths)
      if (r != path && !st.store->isValidPath(r)) throw EvalError(composite::cat("path '", r, "' is not valid"), pos);
    nixstore::Store::FetchWrites writes(*st.store);
    composite::Text real = st.store->toReal(path);
    nixstore::Hash want = nixstore::parseHash(pathArg(st, *args[0], "narHash", pos), nullptr);
    nixstore::createDirs(nixstore::dirOf(real)), nixstore::deletePathRecursive(real), nixstore::restorePath(real, nixstore::readFile(nar));
    auto [got, size] = nixstore::hashPath(real);
    if (!(got == want)) {
      nixstore::deletePathRecursive(real);
      throw EvalError(composite::cat("hash mismatch in the NAR of '", path, "': wanted ", want.to_string(nixstore::HashFormat::SRI, true), ", got ",
                                     got.to_string(nixstore::HashFormat::SRI, true)), pos);
    }
    info.narHash = got, info.narSize = size;
    st.store->registerValidPath(info), st.mkNull(v);
  });
  // storeAddSignatures { path; sigs; }: the signatures the valid path lacks added to its info (Nix's addSignatures); how
  // many were new
  S.addPrimOp("storeAddSignatures", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text path = pathArg(st, *args[0], "path", pos);
    auto info = st.store->queryPathInfo(path);
    if (!info) throw EvalError(composite::cat("path '", path, "' is not valid"), pos);
    size_t had = info->sigs.size();
    for (auto &s : setOf(st, *args[0], "sigs", pos)) info->sigs.insert(s);
    st.store->registerValidPath(*info), st.mkInt(v, int64_t(info->sigs.size() - had));
  });
  // cryptoVerify { sig; message; key; }: an Ed25519 signature (base64) over `message` by a public key (base64).
  S.addPrimOp("cryptoVerify", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text sig = pathArg(st, *args[0], "sig", pos), msg = pathArg(st, *args[0], "message", pos), key = pathArg(st, *args[0], "key", pos);
    st.mkBool(v, mlnix_ed25519_verify_b64(sig.data(), sig.size(), msg.data(), msg.size(), key.data(), key.size()) != 0);
  });
  // cryptoSign { key; message; }: by a secret key (base64; libsodium's 64 bytes, seed and public key) the signature of
  // `message`, or for "" the public key; base64, "" for a key that is not 64 bytes (Ed25519.mlir's sign_b64)
  S.addPrimOp("cryptoSign", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text key = pathArg(st, *args[0], "key", pos), msg = pathArg(st, *args[0], "message", pos);
    char out[64]; int64_t n = mlnix_ed25519_sign_b64(out, msg.data(), int64_t(msg.size()), key.data(), int64_t(key.size())); // a signature (64) or a public key (32)
    st.mkString(v, n ? nixstore::base64Encode(std::string_view(out, size_t(n))) : composite::Text());
  });
  // storeDerivation DRVPATH: the derivation's record as JSON (the pre-2.33 `nix derivation show` format: <nix/derivation-show.nix>
  // reshapes it to 2.35's), from this evaluation's own record of it.
  S.addPrimOp("storeDerivation", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text drvPath(st.forceStringNoCtx(*args[0], pos));
    st.mkString(v, nixstore::derivationToJSON(st.store->storeDir(), drvPath, st.store->readDerivation(drvPath)));
  });
  // storeEnvDerivation { drv; script; json? }: Nix's getDerivationEnvironment (nix develop's): DRV with SCRIPT (get-env.sh,
  // in the store) its one argument and an input, its reference checks dropped (structured attributes: JSON, the text
  // without outputChecks), named NAME-env, each input-addressed or fixed output deferred and filled in again; written
  S.addPrimOp("storeEnvDerivation", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text script = pathArg(st, *args[0], "script", pos);
    nixstore::Derivation drv = st.store->readDerivation(pathArg(st, *args[0], "drv", pos));
    drv.args = {}, drv.args.append(script.clone()), drv.inputSrcs.insert(script);
    if (args[0]->attrs->get(st.symbols.create("json"))) drv.structuredAttrs = pathArg(st, *args[0], "json", pos);
    for (const char *k : {"allowedReferences", "allowedRequisites", "disallowedReferences", "disallowedRequisites"}) drv.env.erase(k);
    drv.name = composite::cat(drv.name, "-env"), drv.env["name"] = drv.name.clone();
    for (auto &[n, o] : drv.outputs)
      if (o.kind == nixstore::DerivationOutput::InputAddressed || o.kind == nixstore::DerivationOutput::CAFixed) o = {}, drv.env[n] = "";
    st.store->fillInOutputPaths(drv);
    st.mkString(v, st.store->writeDerivation(std::move(drv)));
  });
  // fsLstat PATH: null where nothing is, else { type ("regular", "directory", "symlink" or "unknown"); size; executable; target
  // (a symlink's, else null); mtime; }
  S.addPrimOp("fsLstat", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text path(st.forceStringNoCtx(*args[0], pos));
    struct stat sb;
    if (lstat(path.c_str(), &sb) != 0) return st.mkNull(v);
    EvalState::BindingsBuilder bb(st);
    st.mkString(bb.alloc(st.symbols.create("type")), S_ISREG(sb.st_mode) ? "regular" : S_ISDIR(sb.st_mode) ? "directory" : S_ISLNK(sb.st_mode) ? "symlink" : "unknown");
    st.mkInt(bb.alloc(st.symbols.create("size")), S_ISREG(sb.st_mode) ? int64_t(sb.st_size) : 0);
    st.mkInt(bb.alloc(st.symbols.create("mtime")), int64_t(sb.st_mtime));
    st.mkBool(bb.alloc(st.symbols.create("executable")), S_ISREG(sb.st_mode) && (sb.st_mode & S_IXUSR));
    if (!S_ISLNK(sb.st_mode)) st.mkNull(bb.alloc(st.symbols.create("target"))); else st.mkString(bb.alloc(st.symbols.create("target")), nixsys::readLink(path));
    st.mkAttrs(v, bb.finish());
  });
  // fsNarHash { path; algo; }: its NAR serialisation's hash in that algorithm, in SRI (a path fetch's narHash: no store)
  S.addPrimOp("fsNarHash", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto algo = nixstore::parseHashAlgo(pathArg(st, *args[0], "algo", pos));
    st.mkString(v, nixstore::hashPath(pathArg(st, *args[0], "path", pos), nullptr, algo ? *algo : nixstore::HashAlgo::SHA256).a.to_string(nixstore::HashFormat::SRI, true));
  });
  // utcOffset T: the host's offset from UTC at time T, in seconds east (localtime's tm_gmtoff: what %F %T in local time needs)
  S.addPrimOp("utcOffset", [](EvalState &st, A args, Value &v, PosPtr pos) {
    time_t t = time_t(st.forceInt(*args[0], pos));
    struct tm tmv;
    st.mkInt(v, localtime_r(&t, &tmv) ? int64_t(tmv.tm_gmtoff) : 0);
  });
  // storeInfo PATH: null unless valid, else its info { narHash (SRI); narSize; references; deriver; ca; registrationTime;
  // signatures; ultimate; }
  S.addPrimOp("storeInfo", [](EvalState &st, A args, Value &v, PosPtr pos) {
    NixStringContext ctx; // a store path's own context is no reason to refuse it
    std::string_view p = st.forceString(*args[0], ctx, pos);
    auto info = st.store->queryPathInfo(p);
    if (!info) return st.mkNull(v);
    struct stat sb; EvalState::BindingsBuilder bb(st); // registered when its info was written
    st.mkString(bb.alloc(st.symbols.create("narHash")), info->narHash.to_string(nixstore::HashFormat::SRI, true));
    st.mkInt(bb.alloc(st.symbols.create("narSize")), int64_t(info->narSize));
    auto list = [&](const char *k, const nixstore::SortedSet &xs) { Value &l = bb.alloc(st.symbols.create(k)); st.mkList(l, xs.size()); for (size_t i = 0; i < xs.size(); i++) st.mkString(*(l.list.elems[i] = st.allocValue()), xs.rows[uint32_t(i)]); };
    list("references", info->references), list("signatures", info->sigs), st.mkBool(bb.alloc(st.symbols.create("ultimate")), info->ultimate);
    for (auto [k, s] : {std::pair{"deriver", &info->deriver}, std::pair{"ca", &info->ca}})
      if (s->empty()) st.mkNull(bb.alloc(st.symbols.create(k))); else st.mkString(bb.alloc(st.symbols.create(k)), *s);
    st.mkInt(bb.alloc(st.symbols.create("registrationTime")), stat(st.store->infoFile(p).c_str(), &sb) == 0 ? int64_t(sb.st_mtime) : 0);
    st.mkAttrs(v, bb.finish());
  });
  // A store path where it lies on disk: itself, or inside the chroot store when the store directory is not there.
  S.addPrimOp("storeReal", [](EvalState &st, A args, Value &v, PosPtr pos) { st.mkString(v, st.store->toReal(st.forceStringNoCtx(*args[0], pos))); });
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
  // procIsatty FD: whether this process's descriptor FD is a terminal (nix-shell's interactive test)
  S.addPrimOp("procIsatty", [](EvalState &st, A args, Value &v, PosPtr pos) { st.mkBool(v, isatty(int(st.forceInt(*args[0], pos)))); });
  // storeAttrsFiles { json; outputs; }: a structured derivation's .attrs.json and .attrs.sh as nix-shell writes them (each
  // output its placeholder, nothing rewritten): [ JSON SH ]
  S.addPrimOp("storeAttrsFiles", [](EvalState &st, A args, Value &v, PosPtr pos) {
    nixstore::SortedMap<composite::Text> outs;
    for (auto &n : wordsOf(st, *namedArg(st, *args[0], "outputs", pos), pos)) outs[n] = nixstore::hashPlaceholder(n);
    auto [json, sh] = nixstore::structuredAttrsFiles(pathArg(st, *args[0], "json", pos), outs, {});
    st.mkList(v, 2), st.mkString(*(v.list.elems[0] = st.allocValue()), json), st.mkString(*(v.list.elems[1] = st.allocValue()), sh);
  });
  // procEnviron null: this process's environment, NAME = VALUE.
  S.addPrimOp("procEnviron", [](EvalState &st, A args, Value &v, PosPtr pos) {
    EvalState::BindingsBuilder bb(st);
    for (char **e = environ; *e; e++) if (const char *eq = strchr(*e, '=')) st.mkString(bb.alloc(st.symbols.create(std::string_view(*e, size_t(eq - *e)))), eq + 1);
    st.mkAttrs(v, bb.finish());
  });
  // procExec { prog; args; env ? (this one's); }: become it (this process ends there); a prog without a slash is looked
  // up in env's PATH.  Its failure in Nix's words (execProgramInStore's), status 1.
  S.addPrimOp("procExec", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text prog = pathArg(st, *args[0], "prog", pos);
    composite::MutableSeries<composite::Text> words = wordsOf(st, *namedArg(st, *args[0], "args", pos), pos), envs;
    composite::MutableSeries<char *> argv(words.size() + 2), envp;
    nixstore_ts_argv(prog.c_str(), words.data(), int64_t(words.size()), argv.data());
    if (const Attr *e = args[0]->attrs->get(st.symbols.create("env"))) { // execvp looks prog up in its PATH (no execvpe on macOS)
      for (auto &a : *(st.forceAttrs(*e->value, pos), e->value->attrs)) envs.append(composite::cat(st.symbols[a.name], "=", st.forceStringNoCtx(*a.value, pos)));
      envp.resize(envs.size() + 2), nixstore_ts_argv(nullptr, envs.data(), int64_t(envs.size()), envp.data()), environ = envp.data() + 1;
    }
    fflush(stdout);
    execvp(prog.c_str(), argv.data());
    nixsys::lineToStderr(composite::cat("error: unable to execute '", prog, "': ", strerror(errno))), exit(1);
  });
}

} // namespace nixev

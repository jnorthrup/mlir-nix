//===- LocalStore.cpp - A local Nix store with a builder ------------------===//
//
// Layout
//   <realRoot><storeDir>/<hash>-<name>     store objects
//   <stateDir>/info/<hash>-<name>          path metadata (valid paths)
//   <stateDir>/gcroots/                    GC roots (symlinks)
//
// `realRoot` allows a "chroot store" (like Nix's `--store local?root=...`):
// evaluation, instantiation and copying of sources work with the canonical
// /nix/store hashes even where /nix/store itself is not writable.  Building
// requires the logical store directory to be physically accessible, i.e.
// realRoot == "" (use --store-dir to pick a writable store directory).
//
//===----------------------------------------------------------------------===//

#include "Composite/Mutable.h"
#include "Composite/Text.h"
#include "Nix/Numbers.h"
#include "Nix/Os.h"
#include "Nix/Store.h"
#include <errno.h>
#include <limits.h>
#include <string.h>
#include <sys/stat.h>
#include <exception>
#include <unistd.h>
#include <sched.h>     // unshare and mount: enterStore, Linux's
#include <sys/mount.h>

namespace nixstore {

// The store's graph and content algorithms are lowered/nixstore/StoreGraph.mlir (built into NixStore by lib/CMakeLists.txt): the set
// algebra, computeFSClosure's worklist, collectGarbage's rounds, contentFingerprint (xxh3 too) and sameContent, and
// queryPathInfo's lines; the builder's are BuilderOps.mlir, the index of the info files StoreIndex.mlir.  What stays here hands the sorted sets over as windows and answers the callbacks, which read and write the store.
namespace {
struct GWin { const char *p; int64_t n; };
template <class C> composite::MutableSeries<GWin> wins(const C &texts) {
  composite::MutableSeries<GWin> w;
  for (const composite::Text &t : texts) w.append({t.data(), int64_t(t.size())});
  return w;
}
/// Nix's BuildError text: "Cannot build 'D'.", the reason, the output paths (in path order) under it.
composite::Text cannotBuild(std::string_view drvPath, const SortedMap<composite::Text> &outputs, std::string_view reason) {
  composite::Text t = composite::cat("Cannot build '", drvPath, "'.\n       Reason: ", reason, ".\n       Output paths:");
  SortedSet paths;
  for (auto &[n, p] : outputs) paths.insert(p);
  for (auto &p : paths) t.put("\n         ").put(p);
  return t;
}
#ifdef __linux__
/// A builder of a chroot store sees it at the logical store directory, as Nix's sandbox does: a user namespace (this
/// user mapped to itself, so the outputs are its) and a mount namespace in which `real` is bound over `logical`.
bool enterStore(const composite::Text &real, const composite::Text &logical) {
  uid_t uid = getuid(); gid_t gid = getgid();
  if (unshare(CLONE_NEWUSER | CLONE_NEWNS) != 0) return false;
  auto put = [](const char *f, std::string_view s) { int fd = open(f, O_WRONLY); bool ok = fd >= 0 && write(fd, s.data(), s.size()) == ssize_t(s.size()); if (fd >= 0) close(fd); return ok; };
  return put("/proc/self/setgroups", "deny") && put("/proc/self/uid_map", composite::cat(uid, ' ', uid, " 1")) &&
         put("/proc/self/gid_map", composite::cat(gid, ' ', gid, " 1")) && mount(nullptr, "/", nullptr, MS_REC | MS_PRIVATE, nullptr) == 0 &&
         mount(real.c_str(), logical.c_str(), nullptr, MS_BIND | MS_REC, nullptr) == 0;
}
#endif
} // namespace

/// A store path's info as its tree on disk gives it (the path, its NAR's SHA-256 and size), with its references and
/// content address (the rest is the caller's).
static PathInfo infoOf(std::string_view path, const composite::Text &real, SortedSet refs = {}, composite::Text ca = {}) {
  PathInfo info;
  auto [nh, ns] = hashPath(real);
  info.path = composite::Text(path), info.narHash = nh, info.narSize = ns, info.references = composite::mv(refs), info.ca = composite::mv(ca);
  return info;
}
/// Nix's content address of a path added by its contents: fixed:r: (a NAR's hash), text: or fixed: (a file's), the hash
static composite::Text caOf(FileIngestionMethod m, const Hash &h) {
  return composite::cat(m == FileIngestionMethod::NixArchive ? "fixed:r:" : m == FileIngestionMethod::Text ? "text:" : "fixed:", h.to_string(HashFormat::Nix32, true));
}

Store::Store(StoreSettings s) : settings(std::move(s)) {
  if (settings.stateDir.empty())
    settings.stateDir = settings.realRoot.empty() ? composite::cat(nixsys::home(), "/.local/state/mlnix") : settings.realRoot + "/nix/var/mlnix";
  if (!settings.cores) settings.cores = nixsys::processors();
  log = [](std::string_view m) { nixsys::lineToStderr(m.data(), m.size()); };
  try {
    createDirs(toReal(settings.storeDir));
  } catch (Error &) {
    // Not creatable (e.g. /nix/store on a read-only root): fine for evaluation.
  }
}

composite::Text Store::toReal(std::string_view logical) const {
  return settings.realRoot + logical;
}

composite::Text Store::infoFile(std::string_view path) const {
  return settings.stateDir + "/info/" + baseNameOf(path);
}

/// A derivation's build log, where Nix keeps it (LOGDIR/drvs/XX/REST; a chroot store's LOGDIR is Nix's own, so either reads
/// the other's: Nix reads an uncompressed log as well as its .bz2).
composite::Text Store::logFile(std::string_view drvPath) const {
  composite::Text b = baseNameOf(drvPath);
  return composite::cat(settings.realRoot.empty() ? settings.stateDir + "/log" : settings.realRoot + "/nix/var/log/nix", "/drvs/", b.substr(0, 2), "/", b.substr(2));
}

Store::DrvRecord *Store::drvAt(std::string_view path) {
  DrvRecord **r = drvs.find(path.data(), uint32_t(path.size()));
  return r ? *r : nullptr;
}

Store::DrvRecord &Store::keepDerivation(std::string_view path, Derivation &&drv, bool replace) {
  if (DrvRecord *r = drvAt(path)) {
    if (replace) r->drv = std::move(drv);
    return *r;
  }
  auto *r = new DrvRecord{composite::Text(path), std::move(drv)};
  drvs.set(r->path.data(), uint32_t(r->path.size()), r, [r] { return r->path.c_str(); }); // the key is the record's own path
  return *r;
}

bool Store::isValidPath(std::string_view path) {
  if (drvAt(path)) return true;
  return pathExists(infoFile(path)) && pathExists(toReal(path));
}

// The store's index is lowered/nixstore/StoreIndex.mlir: `<stateDir>/info.trie`, the info directory's entries as a trie keyed by the hash
// part (and the references as a second relation, by the reference), derived from the info files, which stay as they are and are what an
// older mlnix reads and writes.  Its calls take a path's info file; it answers only for the directory as it is when asked.
extern "C" int64_t nixstore_ts_infolines(const char *p, int64_t n, int64_t *recs); // {key 0-4, value offset, value length}, in line order
extern "C" int64_t nixsi_info(const char *infoFile, const char **text); // the path's info text as the index holds it, or -1: the file is read
extern "C" int64_t nixsi_register(const char *infoFile, const char *text, int64_t n); // the file written through `infoFile.tmp`: 0, 1 not made, 2 not written
extern "C" void nixsi_unlink(const char *infoFile);
/// Every entry's name in byte order, or (referring) those whose info may refer to the path, each given to nixsi_name.
extern "C" void nixsi_names(const char *infoFile, int64_t referring, Store *st, composite::MutableSeries<composite::Text> *res);
extern "C" void nixsi_name(Store *st, composite::MutableSeries<composite::Text> *res, const char *p, int64_t n) { // a valid path when its store object is there
  if (composite::Text path = st->settings.storeDir + "/" + std::string_view(p, size_t(n)); pathExists(st->toReal(path))) res->append(composite::mv(path));
}
composite::Maybe<PathInfo> Store::queryPathInfo(std::string_view path) {
  composite::Text f = infoFile(path), text;
  const char *tp = nullptr;
  int64_t tn = nixsi_info(f.c_str(), &tp);
  if ((tn < 0 && !pathExists(f)) || !pathExists(toReal(path))) return nullptr;
  if (tn < 0) text = readFile(f), tp = text.data(), tn = text.size();
  PathInfo info;
  info.path = composite::Text(path);
  composite::MutableSeries<int64_t> r(3 * (size_t(tn) / 2 + 2));
  for (uint32_t i = 0, k = uint32_t(nixstore_ts_infolines(tp, tn, r.data())); i < k; i++) {
    std::string_view v(tp + r[3 * i + 1], size_t(r[3 * i + 2]));
    if (r[3 * i] == 0) info.narHash = parseHash(v, nullptr);
    else if (r[3 * i] == 1) info.narSize = nixsys::stoValue("stoull", nixsys::readUnsigned(v));
    else if (r[3 * i] == 2) info.references.insert(v);
    else if (r[3 * i] == 3) info.deriver = composite::Text(v);
    else if (r[3 * i] == 4) info.ca = composite::Text(v);
    else if (r[3 * i] == 5) info.sigs.insert(v); else info.ultimate = true;
  }
  return info;
}

// The info file's lines (BuilderOps.mlir, one combine drained once); the room is the Text's.
extern "C" char *nixbo_room(composite::Text *t, uint64_t n) { t->resize(n); return t->begin(); }
extern "C" int64_t nixstore_ts_infotext(composite::Text *t, const char *, int64_t, const char *, int64_t, uint64_t narSize,
                                        const composite::Text *refs, int64_t, const char *, int64_t, const char *, int64_t);
void Store::registerValidPath(const PathInfo &info) {
  createDirs(settings.stateDir + "/info");
  composite::Text s, h = info.narHash.to_string(HashFormat::Nix32, true);
  nixstore_ts_infotext(&s, info.path.data(), info.path.size(), h.data(), h.size(), info.narSize, info.references.begin(),
                       info.references.size(), info.deriver.data(), info.deriver.size(), info.ca.data(), info.ca.size());
  for (auto &g : info.sigs) s.put("sig: ").put(g).put("\n"); // then its signatures, and whether it was built here
  if (info.ultimate) s.put("ultimate: 1\n");
  composite::Text f = infoFile(info.path); // written through `f.tmp` and renamed, and the index told (StoreIndex.mlir)
  if (int64_t rc = nixsi_register(f.c_str(), s.data(), s.size()))
    throw Error(composite::cat(rc == 1 ? "creating" : "writing", " file '", f, ".tmp': ", strerror(errno)));
}

composite::MutableSeries<composite::Text> Store::allValidPaths(std::string_view referringTo) {
  composite::MutableSeries<composite::Text> res;
  nixsi_names(infoFile(referringTo).c_str(), !referringTo.empty(), this, &res);
  return res;
}

SortedSet Store::queryReferrers(std::string_view path) {
  SortedSet res;
  for (auto &p : allValidPaths(path))
    if (auto info = queryPathInfo(p))
      if (info->references.count(path)) res.insert(p);
  return res;
}

<<<<<<< HEAD
// The build and add path is lowered/nixstore (StoreAdd.mlir: the paths added and the derivations realised; StoreRun.mlir: the builders;
// StoreWalks.mlir: the trees; their messages StoreWords.mlir, the system's words StoreBuildDarwin.mlir.in / StoreBuildLinux.mlir.in).  A
// lowered entry returns 1 with its error kept here, and what calls it throws it, once: no exception crosses the entry's frames, which hold
// rooms of their own, so the store's callbacks keep what they catch too.
namespace {
struct Sb {
  Store *st = nullptr;
  const PathFilter *filter = nullptr;
  composite::Text block[2];            // the rooms of a builder's environment and arguments (BuilderOps.mlir's cstrs)
  SortedSet set[3];                    // realise's inputs, their closure with the outputs, an output's references
  SortedMap<composite::Text> rewrites; // the outputs' placeholders and the paths they stand for
  composite::MutableSeries<composite::Text> texts; // what a callback made and the entry still reads
  composite::MutableSeries<SortedMap<composite::Text>> maps; // the outputs of the input derivations realised
  composite::Text file;                // the file read last
  std::exception_ptr err;
  explicit Sb(Store *s = nullptr, const PathFilter *f = nullptr) : st(s), filter(f) {}
  template <class F> int64_t guard(F f) { try { f(); return 0; } catch (...) { err = std::current_exception(); return 1; } }
  void done(int64_t failed) { if (failed) std::rethrow_exception(err); }
  const char *keep(composite::Text t, int64_t *len) { // kept as long as the call
    composite::Text &k = texts[texts.append(composite::mv(t))];
    *len = k.size();
    return k.data();
  }
};
} // namespace
static_assert(offsetof(Sb, block) == 16 && offsetof(Sb, set) == 48 && offsetof(Sb, texts) == 112 && sizeof(SortedSet) == 16 && offsetof(Store, settings) == 16 && offsetof(StoreSettings, realRoot) == 16 &&
                  offsetof(StoreSettings, stateDir) == 32 && offsetof(StoreSettings, readOnly) == 48 && offsetof(StoreSettings, cores) == 52 &&
                  offsetof(StoreSettings, keepFailed) == 56 && sizeof(composite::MutableSeries<composite::Text>) == 16 && sizeof(SortedMap<composite::Text>::Row) == 32 &&
                  offsetof(Derivation, outputs) == 16 && offsetof(Derivation, inputDrvs) == 32 && offsetof(Derivation, inputSrcs) == 48 && sizeof(DrvInputs::Row) == 32 &&
                  sizeof(SortedMap<DerivationOutput>::Row) == 120 && offsetof(DerivationOutput, kind) == 0 && offsetof(DerivationOutput, path) == 8 &&
                  offsetof(DerivationOutput, method) == 24 && offsetof(DerivationOutput, hash) == 32 && sizeof(Hash) <= 72 && offsetof(Derivation, builder) == 80 &&
                  offsetof(Derivation, args) == 96 && offsetof(Derivation, env) == 112 && offsetof(Derivation, structuredAttrs) == 128 &&
                  offsetof(composite::Maybe<composite::Text>, v) == 8,
              "the places a lowered entry reads");
extern "C" {
int64_t nixsb_add(Sb *c, const char *name, int64_t nn, const char *src, int64_t sn, int64_t method, int64_t algo, int64_t filtered, const SortedSet *refs, const Hash *expected,
                  composite::Text *dst);
int64_t nixsb_root(Sb *c, const char *storePath, int64_t sn, const char *link, int64_t ln);
int64_t nixsb_realise(Sb *c, const char *drvPath, int64_t dn, SortedSet *visiting, SortedMap<composite::Text> *outputs);
void nixsb_roots(const StoreSettings *s, SortedSet *roots);
int64_t nixsb_run(Sb *c, const char *prog, int64_t pn, const composite::Text *args, int64_t na, composite::Text *out, const composite::Text *input, const char *cwd, int64_t cn);
void nixsb_fail(Sb *c, int64_t kind, const char *m, int64_t n) { // kind 1: SortedMap::at's
  composite::Text t(m, size_t(n));
  c->err = kind ? std::make_exception_ptr(std::out_of_range(t.c_str())) : std::make_exception_ptr(Error(t));
||||||| feaae5d
/// Make a freshly created store object read-only with mtime 1, as Nix does.
static void canonicalisePathMetaData(const composite::Text &path) {
  struct stat st;
  if (lstat(path.c_str(), &st) != 0) throw Error(composite::cat("getting attributes of '", path, "'"));
  if (S_ISDIR(st.st_mode)) {
    for (auto &n : dirNames(path)) canonicalisePathMetaData(path + "/" + n);
  }
  if (!S_ISLNK(st.st_mode)) {
    mode_t mode = (st.st_mode & S_IXUSR) || S_ISDIR(st.st_mode) ? 0555 : 0444;
    chmod(path.c_str(), mode);
  }
  struct timeval times[2] = {{1, 0}, {1, 0}};
  lutimes(path.c_str(), times);
=======
/// Make a freshly created store object read-only with mtime 1, as Nix does.
static void canonicalisePathMetaData(const composite::Text &path) {
  struct stat st;
  if (lstat(path.c_str(), &st) != 0) throw Error(composite::cat("getting attributes of '", path, "'"));
  if (S_ISDIR(st.st_mode)) for (auto &n : dirNames(path)) canonicalisePathMetaData(path + "/" + n);
  if (!S_ISLNK(st.st_mode)) {
    mode_t mode = (st.st_mode & S_IXUSR) || S_ISDIR(st.st_mode) ? 0555 : 0444;
    chmod(path.c_str(), mode);
  }
  struct timeval times[2] = {{1, 0}, {1, 0}};
  lutimes(path.c_str(), times);
>>>>>>> e9dcb6ab75af2ca74bc01a217cc80bbd19e9cc7b
}
void nixsb_log(Sb *c, const char *m, int64_t n) { c->st->log(std::string_view(m, size_t(n))); }
int64_t nixsb_copyfile(Sb *c, const char *f, int64_t fn, const char *t, int64_t tn, int64_t mode) {
  return c->guard([&] { writeFile(std::string_view(t, size_t(tn)), readFile(std::string_view(f, size_t(fn))), mode_t(mode)); });
}
int64_t nixsb_keep(Sb *c, const char *p, int64_t n) { // 1 kept, 0 not, -1 the filter threw
  int64_t k = -1;
  c->guard([&] { k = (*c->filter)(std::string_view(p, size_t(n)), {}); });
  return k;
}
const char *nixsb_read(Sb *c, const char *p, int64_t n, int64_t *len) {
  *len = c->guard([&] { c->file = readFile(std::string_view(p, size_t(n))); }) ? -1 : int64_t(c->file.size());
  return c->file.data();
}
int64_t nixsb_set(SortedSet *s, int64_t op, const char *p, int64_t n) { // 0 put in: whether it was new; 3 put in; 1 taken out; 2 emptied
  std::string_view k(p, size_t(n));
  if (op == 2) return s->rows.clear(), 0;
  if (op == 1) return s->erase(k);
  return s->insert(k) && op == 0;
}
int64_t nixsb_exists(const char *p, int64_t n) { return pathExists(std::string_view(p, size_t(n))); }
void nixsb_put(composite::Text *t, const char *p, int64_t n) { t->put(p, size_t(n)); }
void nixsb_placeholder(Sb *c, const char *o, int64_t on, const char *p, int64_t pn) {
  c->rewrites[hashPlaceholder(std::string_view(o, size_t(on)))] = composite::Text(p, size_t(pn));
}
const char *nixsb_rewrite(Sb *c, const char *p, int64_t n, int64_t *len) { return c->keep(rewritePlaceholders(std::string_view(p, size_t(n)), c->rewrites), len); }
int64_t nixsb_sattrs(Sb *c, const char *j, int64_t jn, const SortedMap<composite::Text> *outputs, int64_t *w) { // .attrs.json, .attrs.sh: bytes and count each
  return c->guard([&] {
    auto [json, sh] = structuredAttrsFiles(std::string_view(j, size_t(jn)), *outputs, c->rewrites);
    w[0] = int64_t(intptr_t(c->keep(composite::mv(json), w + 1))), w[2] = int64_t(intptr_t(c->keep(composite::mv(sh), w + 3)));
  });
}
int64_t nixsb_write(Sb *c, const char *p, int64_t n, const char *d, int64_t dn, int64_t mode) {
  return c->guard([&] { writeFile(std::string_view(p, size_t(n)), std::string_view(d, size_t(dn)), mode_t(mode)); });
}
int64_t nixsb_delete(Sb *c, const char *p, int64_t n) { return c->guard([&] { deletePathRecursive(std::string_view(p, size_t(n))); }); }
int64_t nixsb_mkdirs(Sb *c, const char *p, int64_t n) { return c->guard([&] { createDirs(std::string_view(p, size_t(n))); }); }
int64_t nixsb_restore(Sb *c, const char *p, int64_t n, const char *nar, int64_t nn) {
  return c->guard([&] { restorePath(std::string_view(p, size_t(n)), std::string_view(nar, size_t(nn))); });
}
/// how 0: a file's hash; 1: a tree's NAR's, under the call's filter; 2: a file's bytes', as text (SHA-256); 3: these bytes'; 4: a tree's NAR's.
int64_t nixsb_hash(Sb *c, int64_t how, int64_t algo, const char *p, int64_t n, Hash *h, uint64_t *size) {
  return c->guard([&] {
    std::string_view v(p, size_t(n));
    if (how == 0) *h = hashFile(HashAlgo(algo), v);
    else if (how == 2) *h = hashString(HashAlgo::SHA256, readFile(v));
    else if (how == 3) *h = hashString(HashAlgo(algo), v);
    else {
      auto r = how == 1 ? hashPath(v, *c->filter, HashAlgo(algo)) : hashPath(v, nullptr, HashAlgo(algo));
      *h = r.a, *size = r.b;
    }
<<<<<<< HEAD
  });
}
const char *nixsb_hashtext(Sb *c, const Hash *h, int64_t format, int64_t withAlgo, int64_t *len) { return c->keep(h->to_string(HashFormat(format), withAlgo), len); }
const char *nixsb_fixedpath(Sb *c, const char *name, int64_t nn, int64_t method, const Hash *h, const SortedSet *refs, int64_t *len) { // no bytes and -1: the error is kept
  const char *p = nullptr;
  *len = -1;
  c->guard([&] {
    p = c->keep(makeFixedOutputPath(c->st->settings.storeDir, std::string_view(name, size_t(nn)), FileIngestionMethod(method), *h, refs ? *refs : SortedSet()), len);
  });
  return p;
}
int64_t nixsb_valid(Sb *c, const char *p, int64_t n) { return c->st->isValidPath(std::string_view(p, size_t(n))); }
int64_t nixsb_register(Sb *c, const char *p, int64_t pn, const Hash *narHash, uint64_t narSize, const SortedSet *refs, const char *d, int64_t dn, const char *ca, int64_t cn) {
  return c->guard([&] {
    PathInfo info;
    info.path = composite::Text(p, size_t(pn)), info.narHash = *narHash, info.narSize = narSize;
    if (refs) info.references = *refs;
    info.deriver = composite::Text(d, size_t(dn)), info.ca = composite::Text(ca, size_t(cn));
    c->st->registerValidPath(info);
  });
}
const Derivation *nixsb_drv(Sb *c, const char *p, int64_t n) { // null: the error is kept
  const Derivation *d = nullptr;
  c->guard([&] { d = &c->st->readDerivation(std::string_view(p, size_t(n))); });
  return d;
}
void nixsb_setout(SortedMap<composite::Text> *m, const char *k, int64_t kn, const char *v, int64_t vn) { (*m)[std::string_view(k, size_t(kn))] = composite::Text(v, size_t(vn)); }
const SortedMap<composite::Text> *nixsb_input(Sb *c, const char *p, int64_t n, SortedSet *visiting) { // an input's outputs, read before the next is realised
  const SortedMap<composite::Text> *r = nullptr;
  c->guard([&] { r = &c->maps[c->maps.append(c->st->realise(std::string_view(p, size_t(n)), *visiting))]; });
  return r;
}
int64_t nixsb_ensure(Sb *c, const char *p, int64_t n) { return c->guard([&] { c->st->ensurePath(std::string_view(p, size_t(n))); }); }
int64_t nixsb_closure(Sb *c, const SortedSet *in, SortedSet *out) { return c->guard([&] { *out = c->st->computeFSClosure(*in); }); }
||||||| feaae5d
  } else if (S_ISLNK(st.st_mode)) {
    char buf[PATH_MAX + 1];
    ssize_t n = readlink(from.c_str(), buf, PATH_MAX);
    if (n < 0) throw Error(composite::cat("reading symlink '", from, "'"));
    if (symlink(composite::Text(buf, size_t(n)).c_str(), to.c_str()) != 0)
      throw Error(composite::cat("creating symlink '", to, "': ", strerror(errno)));
  } else {
    throw Error(composite::cat("file '", from, "' has an unsupported type"));
  }
  (void)top;
=======
  } else if (S_ISLNK(st.st_mode)) {
    composite::Text tgt = nixsys::readLink(from);
    if (tgt.empty()) throw Error(composite::cat("reading symlink '", from, "'"));
    if (symlink(tgt.c_str(), to.c_str()) != 0) throw Error(composite::cat("creating symlink '", to, "': ", strerror(errno)));
  } else {
    throw Error(composite::cat("file '", from, "' has an unsupported type"));
  }
  (void)top;
>>>>>>> e9dcb6ab75af2ca74bc01a217cc80bbd19e9cc7b
}

int runProgram(std::string_view prog, const composite::MutableSeries<composite::Text> &args, composite::Text *out, const composite::Text *input,
               std::string_view cwd) {
  Sb c;
  int64_t rc = nixsb_run(&c, prog.data(), prog.size(), args.data(), args.size(), out, input, cwd.data(), cwd.size());
  c.done(rc < 0);
  return int(rc);
}

<<<<<<< HEAD
composite::Text Store::addToStore(std::string_view name, std::string_view srcPath, FileIngestionMethod method, HashAlgo algo, const PathFilter &filter,
                                  const SortedSet &refs, composite::Maybe<Hash> expected) {
  Sb c(this, &filter);
  composite::Text dst;
  c.done(nixsb_add(&c, name.data(), name.size(), srcPath.data(), srcPath.size(), int64_t(method), int64_t(algo), bool(filter), &refs, expected ? &*expected : nullptr, &dst));
||||||| feaae5d
composite::Text Store::addToStore(std::string_view name, std::string_view srcPath, FileIngestionMethod method,
                                 HashAlgo algo, const PathFilter &filter,
                                 const SortedSet &refs, composite::Maybe<Hash> expected) {
  Hash h;
  if (method == FileIngestionMethod::NixArchive) h = hashPath(srcPath, filter, algo).a;
  else if (method == FileIngestionMethod::Text) h = hashString(HashAlgo::SHA256, readFile(srcPath));
  else h = hashFile(algo, srcPath);
  if (expected && !(*expected == h))
    throw Error(composite::cat("hash mismatch importing path '", srcPath, "';\n  specified: ",
                               expected->to_string(HashFormat::SRI, true), "\n  got:       ",
                               h.to_string(HashFormat::SRI, true)));
  composite::Text dst = makeFixedOutputPath(settings.storeDir, name, method, h, refs);
  if (settings.readOnly || isValidPath(dst)) return dst;
  composite::Text real = toReal(dst);
  createDirs(toReal(settings.storeDir));
  if (pathExists(real)) deletePathRecursive(real);
  if (method == FileIngestionMethod::NixArchive) copyRecursive(composite::Text(srcPath), real, filter);
  else {
    struct stat st;
    stat(nixsys::CStr(srcPath), &st);
    writeFile(real, readFile(srcPath), (st.st_mode & S_IXUSR) ? 0755 : 0644);
  }
  canonicalisePathMetaData(real);
  PathInfo info;
  info.path = dst.clone();
  auto [nh, ns] = hashPath(real);
  info.narHash = nh;
  info.narSize = ns;
  info.references = refs;
  info.ca = composite::cat(method == FileIngestionMethod::NixArchive ? "fixed:r:" : method == FileIngestionMethod::Text ? "text:" : "fixed:",
                           h.to_string(HashFormat::Nix32, true));
  registerValidPath(info);
=======
composite::Text Store::addToStore(std::string_view name, std::string_view srcPath, FileIngestionMethod method,
                                 HashAlgo algo, const PathFilter &filter,
                                 const SortedSet &refs, composite::Maybe<Hash> expected) {
  Hash h;
  if (method == FileIngestionMethod::NixArchive) h = hashPath(srcPath, filter, algo).a;
  else if (method == FileIngestionMethod::Text) h = hashString(HashAlgo::SHA256, readFile(srcPath));
  else h = hashFile(algo, srcPath);
  if (expected && !(*expected == h))
    throw Error(composite::cat("hash mismatch importing path '", srcPath, "';\n  specified: ",
                               expected->to_string(HashFormat::SRI, true), "\n  got:       ",
                               h.to_string(HashFormat::SRI, true)));
  composite::Text dst = makeFixedOutputPath(settings.storeDir, name, method, h, refs);
  if (settings.readOnly || isValidPath(dst)) return dst;
  composite::Text real = toReal(dst);
  createDirs(toReal(settings.storeDir));
  if (pathExists(real)) deletePathRecursive(real);
  if (method == FileIngestionMethod::NixArchive) copyRecursive(composite::Text(srcPath), real, filter);
  else {
    struct stat st;
    stat(nixsys::CStr(srcPath), &st);
    writeFile(real, readFile(srcPath), (st.st_mode & S_IXUSR) ? 0755 : 0644);
  }
  canonicalisePathMetaData(real);
  registerValidPath(infoOf(dst, real, refs, caOf(method, h)));
>>>>>>> e9dcb6ab75af2ca74bc01a217cc80bbd19e9cc7b
  return dst;
}

<<<<<<< HEAD
composite::Text Store::addTextToStore(std::string_view name, std::string_view text, const SortedSet &refs) {
  Sb c(this);
  composite::Text dst;
  c.done(nixsb_add(&c, name.data(), name.size(), text.data(), text.size(), 3, 0, 0, &refs, nullptr, &dst)); // 3: the text itself
||||||| feaae5d
composite::Text Store::addTextToStore(std::string_view name, std::string_view text,
                                      const SortedSet &refs) {
  Hash h = hashString(HashAlgo::SHA256, text);
  composite::Text dst = makeTextPath(settings.storeDir, name, h, refs);
  if (settings.readOnly || isValidPath(dst)) return dst;
  createDirs(toReal(settings.storeDir));
  composite::Text real = toReal(dst);
  if (pathExists(real)) deletePathRecursive(real);
  writeFile(real, text, 0644);
  canonicalisePathMetaData(real);
  PathInfo info;
  info.path = dst.clone();
  auto [nh, ns] = hashPath(real);
  info.narHash = nh;
  info.narSize = ns;
  info.references = refs;
  info.ca = composite::cat("text:", h.to_string(HashFormat::Nix32, true));
  registerValidPath(info);
=======
composite::Text Store::addTextToStore(std::string_view name, std::string_view text,
                                      const SortedSet &refs) {
  Hash h = hashString(HashAlgo::SHA256, text);
  composite::Text dst = makeTextPath(settings.storeDir, name, h, refs);
  if (settings.readOnly || isValidPath(dst)) return dst;
  createDirs(toReal(settings.storeDir));
  composite::Text real = toReal(dst);
  if (pathExists(real)) deletePathRecursive(real);
  writeFile(real, text, 0644);
  canonicalisePathMetaData(real);
  registerValidPath(infoOf(dst, real, refs, caOf(FileIngestionMethod::Text, h)));
>>>>>>> e9dcb6ab75af2ca74bc01a217cc80bbd19e9cc7b
  return dst;
}
//===----------------------------------------------------------------------===//
// Derivations in the store
//===----------------------------------------------------------------------===//

extern "C" int64_t nixstore_ts_union(const GWin *a, int64_t na, const GWin *b, int64_t nb, GWin *out);
/// A derivation's references: its input sources and input derivations, both sorted, merged (a path in both once).
static composite::MutableSeries<GWin> drvRefs(const Derivation &drv) {
  composite::MutableSeries<GWin> srcs = wins(drv.inputSrcs), ins, out(srcs.size() + drv.inputDrvs.size());
  for (auto &[p, o] : drv.inputDrvs) ins.append({p.data(), int64_t(p.size())});
  out.resize(size_t(nixstore_ts_union(srcs.data(), srcs.size(), ins.data(), ins.size(), out.data())));
  return out;
}
static SortedSet drvReferences(const Derivation &drv) {
  SortedSet refs;
  for (GWin r : drvRefs(drv)) refs.rows.append(composite::Text(r.p, size_t(r.n)));
  return refs;
}

composite::Text Store::writeDerivation(Derivation &&drv) {
  // The text's hash names the path; a store that writes keeps the text too, made once, and a read-only one only feeds the hash with it.
  composite::Text text = settings.readOnly ? composite::Text() : drv.unparse(false);
  // The path's type is `text` and its references (drvRefs' windows), as makeTextPath would join drvReferences' set, without building the set.
  composite::Text type = "text";
  for (GWin r : drvRefs(drv)) type.put(':').put(r.p, size_t(r.n));
  composite::Text path = makeStorePath(settings.storeDir, type, settings.readOnly ? drv.hashUnparsed(false) : hashString(HashAlgo::SHA256, text),
                                       drv.name + ".drv");
  // The text first: a kept derivation's path is valid (isValidPath), and addTextToStore writes no valid path.
  if (!settings.readOnly) addTextToStore(drv.name + ".drv", text, drvReferences(drv));
  keepDerivation(path, std::move(drv), false); // a path names its text: the first is kept, never rewritten
  return path;
}

/// A derivation as tokens {tag, a, b} in contentFingerprint's order, which StoreGraph.mlir folds into the fingerprint (each string through
/// xxh3, with the counts that delimit its lists) and walks in step with another's for sameContent: whether `c`, a derivation as
/// writeDerivation keeps it, is `n` with its output paths filled in (an input-addressed output's path and its env entry, empty in n).
/// Tags: 0 word, 1 string, 2 word not fingerprinted, 3 Hash*, 4 an output's kind, 5 an env value, 6 an output's path, 7 the outputs' count.
namespace {
struct GTok { int64_t tag, a, b; };
}
extern "C" uint64_t nixstore_ts_fingerprint(const GTok *t, int64_t n);
extern "C" int64_t nixstore_ts_samecontent(const GTok *n, int64_t nn, const GTok *c, int64_t nc);
extern "C" int64_t nixsb_tokcount(const Derivation *d);
extern "C" int64_t nixsb_tokens(const Derivation *d, GTok *room, int64_t n);
static composite::MutableSeries<GTok> drvTokens(const Derivation &d) { // lowered/nixstore/StoreModulo.mlir: the room sized ahead, then filled once
  composite::MutableSeries<GTok> t(size_t(nixsb_tokcount(&d)));
  nixsb_tokens(&d, t.data(), t.size());
  return t;
}
const composite::Text *Store::sameDerivation(const Derivation &drv, uint64_t &fingerprint) const {
  composite::MutableSeries<GTok> t = drvTokens(drv);
  fingerprint = nixstore_ts_fingerprint(t.data(), t.size());
  const ContentRow *r = drvByContent.get(ContentRow{fingerprint, nullptr});
  if (!r) return nullptr;
  composite::MutableSeries<GTok> c = drvTokens(r->rec->drv);
  return nixstore_ts_samecontent(t.data(), t.size(), c.data(), c.size()) ? &r->rec->path : nullptr;
}

void Store::rememberDerivation(uint64_t fingerprint, std::string_view drvPath) {
  if (DrvRecord *rec = drvAt(drvPath)) drvByContent.put(ContentRow{fingerprint, rec}); // a fingerprint's first derivation stays
}

const Derivation &Store::readDerivation(std::string_view drvPath) {
  if (DrvRecord *rec = drvAt(drvPath)) return rec->drv;
  composite::Text name = storePathName(drvPath);
  if (name.size() < 4 || name.substr(name.size() - 4) != ".drv")
    throw Error(composite::cat("store path '", baseNameOf(drvPath), "' is not a valid derivation path"));
  composite::Text real = toReal(drvPath);
  if (!pathExists(real)) throw Error(composite::cat("path '", drvPath, "' is not valid"));
  return keepDerivation(drvPath, parseDerivation(readFile(real), composite::Text(name.substr(0, name.size() - 4))), true).drv;
}

struct Store::LaterHashes {
  struct Answer { bool done = false, taken = false; Hash hash; std::exception_ptr error; };
  struct Job { Answer *answer; const Derivation *drv; DrvInputs inputs; };
  nixsys::Lock m;
  nixsys::Signal cv; // a job queued (the hasher waits for one) or an answer made (a dependent waits for it)
  composite::MutableSeries<Job> queue;
  uint32_t head = 0, pending = 0; // pending: queued or being hashed (a store torn down waits for none, as the jobs read its cache)
  /// By path, the derivation record's own bytes (they never move): queued, then done, then taken by the dependent that asks first.  The
  /// trie is the evaluator's alone (under the lock); the hasher writes an answer through its job.  Never freed, as the store's thread may
  /// still wait on them when the process ends.
  composite::Patricia<Answer *> answers;
};

Store::~Store() {
  if (later) {
    nixsys::Held lk(later->m);
    later->cv.waitFor(later->m, [&] { return later->pending == 0; });
  }
  drvs.prefix("", 0, [](const composite::Patricia<DrvRecord *>::Row &r) { delete r.v; }); // no job of the hasher reads one now
}

void Store::hashLater(std::string_view drvPath, DrvInputs &&inputs) {
  if (DrvRecord *rec = drvAt(drvPath); rec && rec->hasModulo) return;
  if (!later) {
    later = new LaterHashes();
    nixsys::Thread::start([L = later] {
      for (;;) {
        LaterHashes::Job job;
        {
          nixsys::Held lk(L->m);
          L->cv.waitFor(L->m, [&] { return L->head < L->queue.size(); });
          job = std::move(L->queue[L->head++]);
          if (L->head == L->queue.size()) { L->queue.clear(); L->head = 0; }
        }
        Hash h;
        std::exception_ptr error;
        try {
          h = job.drv->hashUnparsed(false, &job.inputs);
        } catch (...) {
          error = std::current_exception();
        }
        {
          nixsys::Held lk(L->m);
          job.answer->hash = h;
          job.answer->error = error;
          job.answer->done = true;
          --L->pending;
        }
        L->cv.notifyAll();
      }
    }).detach();
  }
  DrvRecord *rec = drvAt(drvPath); // written just before
  {
    nixsys::Held lk(later->m);
    if (later->answers.find(drvPath.data(), uint32_t(drvPath.size()))) return; // queued already
    auto *a = new LaterHashes::Answer();
    later->answers.set(rec->path.data(), uint32_t(rec->path.size()), a, [rec] { return rec->path.c_str(); });
    later->queue.append({a, &rec->drv, std::move(inputs)});
    ++later->pending;
  }
  later->cv.notifyAll();
}

// hashDerivationModulo is lowered/nixstore/StoreModulo.mlir's nixsb_modulo: a fixed-output derivation's text composed and hashed there, any
// other's input derivations folded into the inputs its text is hashed with.  What stays here is the records' and the maps' own.
static_assert(offsetof(Store::DrvRecord, modulo) == 176 && offsetof(Store::DrvModulo, hex) == 16 && sizeof(SortedMap<Hash>::Row) == 88 &&
                  offsetof(SortedMap<Hash>::Row, second) == 16 && offsetof(Hash, bytes) == 4 && sizeof(GTok) == 24 && offsetof(Derivation, platform) == 64,
              "the places StoreModulo.mlir reads");
extern "C" {
int64_t nixsb_modulo(Sb *c, const Derivation *drv, int64_t mask, DrvInputs *inputs, SortedMap<Hash> *res);
/// The record of an input derivation with its modulo hashes: the hasher's answer, or made here; kept, with the one hash's base 16, for every
/// later dependent.  Null: the error is kept.
Store::DrvRecord *nixsb_modrec(Sb *c, const char *p, int64_t n) {
  Store::DrvRecord *made = nullptr;
  c->guard([&] {
    std::string_view drvPath(p, size_t(n));
    Store::DrvRecord *rec = c->st->drvAt(drvPath);
    if (!rec || !rec->hasModulo) {
      Store::DrvModulo m;
      if (!c->st->takeLater(drvPath, m.hashes)) m.hashes = c->st->hashDerivationModulo(c->st->readDerivation(drvPath), false);
      if (auto e = m.hashes.find(""); e != m.hashes.end()) m.hex = e->second.to_string(HashFormat::Base16, false);
      rec = c->st->drvAt(drvPath); // the record of a derivation written here, or the one read just above
      rec->modulo = std::move(m);
      rec->hasModulo = true;
    }
    made = rec;
  });
  return made;
}
void nixsb_merge(DrvInputs *in, const char *hex, int64_t hn, const SortedSet *outs) { // no set: the one output "out"
  SortedSet &s = (*in)[std::string_view(hex, size_t(hn))];
  if (outs) s.insert(outs->begin(), outs->end());
  else s.insert("out");
}
void nixsb_sethash(SortedMap<Hash> *m, const char *k, int64_t kn, const Hash *h) { (*m)[std::string_view(k, size_t(kn))] = *h; }
int64_t nixsb_hashdrv(Sb *c, const Derivation *d, int64_t mask, const DrvInputs *in, SortedMap<Hash> *res) {
  return c->guard([&] { (*res)[""] = d->hashUnparsed(mask, in); });
}
}
SortedMap<Hash> Store::hashDerivationModulo(const Derivation &drv, bool maskOutputs, DrvInputs *inputsOut) {
  Sb c(this);
  SortedMap<Hash> res;
  DrvInputs inputs;
  int64_t s = nixsb_modulo(&c, &drv, maskOutputs, &inputs, &res); // 2: a fixed-output derivation, which has no inputs to give
  c.done(s == 1);
  if (inputsOut && s == 0) *inputsOut = std::move(inputs);
  return res;
}
/// The hasher's answer for `drvPath`, if it was asked for one: waited for when it is not made yet, and taken out (a path's hash is asked
/// for once; drvHashes keeps it from then on).
bool Store::takeLater(std::string_view drvPath, SortedMap<Hash> &out) {
  if (!later) return false;
  std::exception_ptr error;
  {
    nixsys::Held lk(later->m);
    LaterHashes::Answer **found = later->answers.find(drvPath.data(), uint32_t(drvPath.size()));
    if (!found || (*found)->taken) return false;
    LaterHashes::Answer *a = *found;
    later->cv.waitFor(later->m, [&] { return a->done; });
    if (a->error) error = a->error;
    else {
      out = SortedMap<Hash>();
      out[""] = a->hash;
    }
    a->taken = true;
  }
  if (error) std::rethrow_exception(error);
  return true;
}

void Store::fillInOutputPaths(Derivation &drv, DrvInputs *inputsOut) {
  auto h = hashDerivationModulo(drv, true, inputsOut);
  for (auto &[name, o] : drv.outputs) {
    if (o.kind != DerivationOutput::Deferred) continue;
    composite::Text p = makeOutputPath(settings.storeDir, name, h.at(""), drv.name);
    o.kind = DerivationOutput::InputAddressed;
    o.path = p.clone();
    auto e = drv.env.find(name);
    if (e == drv.env.end() || e->second.empty()) drv.env[name] = composite::mv(p);
  }
}

// computeFSClosure's walk is nixstore_ts_closure (the worklist and the visited set, room 0, sorted), collectGarbage's past the roots
// nixstore_ts_gc (the dead paths deleted in referrer-safe rounds).  The callbacks read a path's references or a derivation's valid
// outputs, kept here as long as the walk, and delete a path.
namespace {
struct Walk {
  Store *st;
  composite::MutableSeries<GWin> room[2]; // the visited windows, the walk's frames
  composite::MutableSeries<SortedSet> sets;
  composite::MutableSeries<composite::MutableSeries<GWin>> got;
  bool dryRun = false;
  composite::MutableSeries<composite::Text> *deleted = nullptr;
  uint64_t freed = 0; // the sweep's bytes, as Nix counts them (deletePathRecursive)
};
} // namespace
extern "C" {
int64_t nixstore_ts_closure(Walk *c, const GWin *seeds, int64_t n, int64_t includeOutputs);
int64_t nixstore_ts_gc(Walk *c, const GWin *valid, int64_t nv, const GWin *live, int64_t nl);
GWin *nixstore_walk_room(Walk *c, int64_t which, int64_t need) {
  if (c->room[which].size() < need) c->room[which].resize(size_t(need) * 2);
  return c->room[which].data();
}
/// which 0: the path's info's references, else a cached derivation's; 1: a derivation's valid outputs; 2: the info's references;
/// 4: the path's deriver, where it is valid.
const GWin *nixstore_walk_next(Walk *c, const char *p, int64_t n, int64_t which, int64_t *count) {
  std::string_view path(p, size_t(n));
  composite::MutableSeries<GWin> &w = c->got[c->got.append(composite::MutableSeries<GWin>())];
  composite::Maybe<PathInfo> info; // which 3 (gc_fast's first pass): a read that fails is count -1, and the GC then keeps the rounds that read on demand
  if (which != 1) try { info = c->st->queryPathInfo(path); } catch (...) { if (which != 3) throw; *count = -1; return nullptr; }
  if (which == 4) {
    if (info && !info->deriver.empty() && c->st->isValidPath(info->deriver)) w = wins(c->sets[c->sets.append(SortedSet::of(info->deriver))]);
  } else if (which == 1) {
    try { // a derivation that cannot be read has no outputs to walk
      for (auto &[name, o] : c->st->readDerivation(path).outputs)
        if (!o.path.empty() && c->st->isValidPath(o.path)) w.append({o.path.data(), int64_t(o.path.size())});
    } catch (Error &) {}
  } else if (info) {
    w = wins(c->sets[c->sets.append(composite::mv(info->references))]);
  } else if (Store::DrvRecord *rec = which == 0 ? c->st->drvAt(path) : nullptr) {
    w = drvRefs(rec->drv);
  }
  *count = w.size();
  return w.data();
}
void nixstore_walk_gone(Walk *c, const char *p, int64_t n) {
  std::string_view path(p, size_t(n));
  if (!c->dryRun) c->st->log(composite::cat("deleting '", path, "'")); // as Nix's deleteFromStore, before it deletes
  if (!c->dryRun) deletePathRecursive(c->st->toReal(path), &c->freed), unlink(c->st->infoFile(path).c_str());
  c->deleted->append(composite::Text(path));
}
}

SortedSet Store::computeFSClosure(const SortedSet &paths, bool includeOutputs, bool includeDerivers) {
  Walk c{this};
  int64_t n = nixstore_ts_closure(&c, wins(paths).data(), paths.size(), int64_t(includeOutputs) | int64_t(includeDerivers) << 1);
  SortedSet res;
  for (uint32_t i = 0; i < n; i++) res.rows.append(composite::Text(c.room[0][i].p, size_t(c.room[0][i].n)));
  return res;
}

//===----------------------------------------------------------------------===//
// Building
//===----------------------------------------------------------------------===//

<<<<<<< HEAD
||||||| feaae5d
// The scan of an output's bytes for its references is BuilderOps.mlir's: the candidates' hash parts sorted once (refindex),
// then each file's 32-digit nix32 windows bisected into them (refscan).  The walk and the reads stay here.
extern "C" int64_t nixstore_ts_refindex(const GWin *w, int64_t n, int64_t *order);
extern "C" int64_t nixstore_ts_refscan(const char *p, int64_t n, const GWin *w, const int64_t *order, int64_t nu, uint8_t *found);
static SortedSet scanForReferences(const composite::Text &path, const SortedSet &candidates) {
  composite::MutableSeries<composite::Text> hashes; // each candidate's hash part, in the candidates' order
  for (auto &c : candidates) hashes.append(storePathHashPart(c));
  composite::MutableSeries<GWin> w = wins(hashes);
  composite::MutableSeries<int64_t> order(w.size());
  composite::MutableSeries<uint8_t> found(w.size(), 0);
  int64_t nu = nixstore_ts_refindex(w.data(), w.size(), order.data());
  auto scan = [&](auto &self, const composite::Text &p) -> void { // a walk that calls itself: no std::function to hold it
    struct stat st;
    if (lstat(p.c_str(), &st) != 0) return;
    composite::Text data;
    if (S_ISREG(st.st_mode)) data = readFile(p);
    else if (S_ISLNK(st.st_mode)) {
      char buf[PATH_MAX + 1];
      ssize_t n = readlink(p.c_str(), buf, PATH_MAX);
      if (n > 0) data.assign(buf, n);
    } else if (S_ISDIR(st.st_mode)) {
      for (auto &n : dirNames(p)) self(self, p + "/" + n);
      return;
    }
    nixstore_ts_refscan(data.data(), data.size(), w.data(), order.data(), nu, found.data());
  };
  scan(scan, path);
  SortedSet refs; // the candidates are sorted, so the found ones are appended in order
  for (uint32_t i = 0; i < found.size(); i++)
    if (found[i]) refs.rows.append(candidates.rows[i].clone());
  return refs;
}
=======
// The scan of an output's bytes for its references is BuilderOps.mlir's: the candidates' hash parts sorted once (refindex),
// then each file's 32-digit nix32 windows bisected into them (refscan).  The walk and the reads stay here.
extern "C" int64_t nixstore_ts_refindex(const GWin *w, int64_t n, int64_t *order);
extern "C" int64_t nixstore_ts_refscan(const char *p, int64_t n, const GWin *w, const int64_t *order, int64_t nu, uint8_t *found);
static SortedSet scanForReferences(const composite::Text &path, const SortedSet &candidates) {
  composite::MutableSeries<composite::Text> hashes; // each candidate's hash part, in the candidates' order
  for (auto &c : candidates) hashes.append(storePathHashPart(c));
  composite::MutableSeries<GWin> w = wins(hashes);
  composite::MutableSeries<int64_t> order(w.size());
  composite::MutableSeries<uint8_t> found(w.size(), 0);
  int64_t nu = nixstore_ts_refindex(w.data(), w.size(), order.data());
  auto scan = [&](auto &self, const composite::Text &p) -> void { // a walk that calls itself: no std::function to hold it
    struct stat st;
    if (lstat(p.c_str(), &st) != 0) return;
    composite::Text data;
    if (S_ISREG(st.st_mode)) data = readFile(p);
    else if (S_ISLNK(st.st_mode)) data = nixsys::readLink(p);
    else if (S_ISDIR(st.st_mode)) {
      for (auto &n : dirNames(p)) self(self, p + "/" + n);
      return;
    }
    nixstore_ts_refscan(data.data(), data.size(), w.data(), order.data(), nu, found.data());
  };
  scan(scan, path);
  SortedSet refs; // the candidates are sorted, so the found ones are appended in order
  for (uint32_t i = 0; i < found.size(); i++)
    if (found[i]) refs.rows.append(candidates.rows[i].clone());
  return refs;
}
>>>>>>> e9dcb6ab75af2ca74bc01a217cc80bbd19e9cc7b

void Store::ensurePath(std::string_view path) {
  if (isValidPath(path)) return;
  throw Error(composite::cat("path '", path, "' is not valid and cannot be substituted (no binary caches)"));
}

SortedMap<composite::Text> Store::buildDerivation(std::string_view drvPath) { SortedSet visiting; return realise(drvPath, visiting); }

void Store::buildPaths(const composite::MutableSeries<composite::Text> &drvs, bool dryRun) {
  SortedSet will, seen; // Nix's queryMissing: a derivation with an output not valid is built, and so its inputs alike
  auto need = [&](auto &self, std::string_view d) -> void {
    if (!seen.insert(d)) return;
    const Derivation &drv = readDerivation(d);
    if (!composite::anyOf(drv.outputs.rows, [&](auto &r) { return !isValidPath(r.second.pathIn(settings.storeDir, drv.name, r.first)); })) return;
    will.insert(d);
    for (auto &[in, outs] : drv.inputDrvs) self(self, in);
  };
  for (auto &d : drvs) need(need, d);
  composite::MutableSeries<composite::Text> order; // printMissing's (topoSortPaths reversed): depth first from each one in
  SortedSet done;                                  // path order, a derivation after those of its inputs to be built
  auto visit = [&](auto &self, const composite::Text &d) -> void {
    if (!done.insert(d)) return;
    for (auto &[in, outs] : readDerivation(d).inputDrvs) if (will.count(in)) self(self, in);
    order.append(d.clone());
  };
  for (auto &d : will) visit(visit, d);
  if (!order.empty() && !settings.quietMissing) log(order.size() == 1 ? composite::Text("this derivation will be built:") : composite::cat("these ", order.size(), " derivations will be built:"));
  for (auto &d : order) if (!settings.quietMissing) log(composite::cat("  ", d));
  if (!dryRun) for (auto &d : drvs) buildDerivation(d);
}

// realise is lowered/nixstore/StoreAdd.mlir's nixsb_realise; an input derivation is realised through this name (nixsb_input).
SortedMap<composite::Text> Store::realise(std::string_view drvPath, SortedSet &visiting) {
  Sb c(this);
  SortedMap<composite::Text> outputs;
<<<<<<< HEAD
  c.done(nixsb_realise(&c, drvPath.data(), drvPath.size(), &visiting, &outputs));
||||||| feaae5d
  for (auto &[name, o] : drv.outputs) {
    if (o.kind == DerivationOutput::InputAddressed || o.kind == DerivationOutput::CAFixed)
      outputs[name] = o.kind == DerivationOutput::CAFixed && o.path.empty()
                          ? o.fixedPath(settings.storeDir, drv.name, name) : o.path.clone();
    else
      throw Error(composite::cat("cannot build derivation '", drvPath, "': content-addressed/impure outputs are not supported"));
  }
  bool allValid = true;
  for (auto &[n, p] : outputs) allValid &= isValidPath(p);
  if (allValid) {
    visiting.erase(drvPath);
    return outputs;
  }
  if (settings.readOnly) throw Error(composite::cat("cannot build '", drvPath, "' in read-only mode"));
  if (!settings.realRoot.empty())
    throw Error(composite::cat("cannot build '", drvPath, "': the store directory '", settings.storeDir,
                               "' is not physically accessible (chroot store at '", settings.realRoot,
                               "'); use --store-dir with a writable directory to build"));
  for (auto &[inDrv, outs] : drv.inputDrvs) {
    auto res = realise(inDrv, visiting);
    for (auto &o : outs)
      if (!res.count(o)) throw Error(composite::cat("derivation '", inDrv, "' does not have output '", o, "'"));
  }
  for (auto &src : drv.inputSrcs) ensurePath(src);

  log(composite::cat("building '", drvPath, "'..."));
  if (drv.builder == "builtin:fetchurl") builtinFetchurl(drv, outputs);
  else runBuilder(drvPath, drv, outputs);

  // Post-process outputs.
  SortedSet candidates;
  {
    SortedSet inputs(drv.inputSrcs.begin(), drv.inputSrcs.end());
    for (auto &[inDrv, outs] : drv.inputDrvs) {
      Derivation d = readDerivation(inDrv);
      for (auto &o : outs) {
        auto &out = d.outputs.at(o);
        inputs.insert(out.kind == DerivationOutput::CAFixed && out.path.empty()
                          ? out.fixedPath(settings.storeDir, d.name, o) : out.path.clone());
      }
    }
    candidates = computeFSClosure(inputs);
    for (auto &[n, p] : outputs) candidates.insert(p);
  }
  for (auto &[name, path] : outputs) {
    composite::Text real = toReal(path);
    if (!pathExists(real))
      throw Error(composite::cat("builder for '", drvPath, "' failed to produce output path for output '", name,
                                 "' at '", path, "'"));
    canonicalisePathMetaData(real);
    auto &o = drv.outputs.at(name);
    if (o.kind == DerivationOutput::CAFixed) {
      Hash got = o.method == FileIngestionMethod::NixArchive ? hashPath(real, nullptr, o.hash.algo).a
                                                             : hashFile(o.hash.algo, real);
      if (!(got == o.hash)) {
        deletePathRecursive(real);
        throw Error(composite::cat("hash mismatch in fixed-output derivation '", drvPath, "':\n         specified: ",
                                   o.hash.to_string(HashFormat::SRI, true), "\n            got:    ",
                                   got.to_string(HashFormat::SRI, true)));
      }
    }
    PathInfo info;
    info.path = path.clone();
    auto [nh, ns] = hashPath(real);
    info.narHash = nh;
    info.narSize = ns;
    info.references = o.kind == DerivationOutput::CAFixed ? SortedSet{}
                                                         : scanForReferences(real, candidates);
    info.deriver = composite::Text(drvPath);
    if (o.kind == DerivationOutput::CAFixed)
      info.ca = composite::cat(o.method == FileIngestionMethod::NixArchive ? "fixed:r:" : "fixed:",
                               o.hash.to_string(HashFormat::Nix32, true));
    registerValidPath(info);
  }
  visiting.erase(drvPath);
=======
  for (auto &[name, o] : drv.outputs) {
    if (o.kind != DerivationOutput::InputAddressed && o.kind != DerivationOutput::CAFixed)
      throw Error(composite::cat("cannot build derivation '", drvPath, "': content-addressed/impure outputs are not supported"));
    outputs[name] = o.pathIn(settings.storeDir, drv.name, name);
  }
  if (!composite::anyOf(outputs.rows, [&](auto &r) { return !isValidPath(r.second); })) return visiting.erase(drvPath), composite::mv(outputs);
  if (settings.readOnly) throw Error(composite::cat("cannot build '", drvPath, "' in read-only mode"));
#ifndef __linux__ // Linux builds into a chroot store as Nix does, its store mounted at the logical directory (enterStore)
  if (!settings.realRoot.empty())
    throw Error(composite::cat("cannot build '", drvPath, "': the store directory '", settings.storeDir,
                               "' is not physically accessible (chroot store at '", settings.realRoot,
                               "'); use --store-dir with a writable directory to build"));
#endif
  for (auto &[inDrv, outs] : drv.inputDrvs) {
    SortedMap<composite::Text> res;
    try { res = realise(inDrv, visiting); } catch (BuildError &e) { e.more.append(cannotBuild(drvPath, outputs, "1 dependency failed")); throw; }
    for (auto &o : outs)
      if (!res.count(o)) throw Error(composite::cat("derivation '", inDrv, "' does not have output '", o, "'"));
  }
  for (auto &src : drv.inputSrcs) ensurePath(src);

  log(composite::cat("building '", drvPath, "'..."));
  if (drv.builder == "builtin:fetchurl") builtinFetchurl(drv, outputs);
  else runBuilder(drvPath, drv, outputs);

  // Post-process outputs.
  SortedSet candidates;
  {
    SortedSet inputs(drv.inputSrcs.begin(), drv.inputSrcs.end());
    for (auto &[inDrv, outs] : drv.inputDrvs) {
      const Derivation &d = readDerivation(inDrv);
      for (auto &o : outs) inputs.insert(d.outputs.at(o).pathIn(settings.storeDir, d.name, o));
    }
    candidates = computeFSClosure(inputs);
    for (auto &[n, p] : outputs) candidates.insert(p);
  }
  for (auto &[name, path] : outputs) {
    composite::Text real = toReal(path);
    if (!pathExists(real)) // Nix's own place for it: its chroot under the store, when the store is a chroot store
      throw Error(composite::cat("builder for '", drvPath, "' failed to produce output path for output '", name, "' at \"",
                                 settings.realRoot.empty() ? path.clone() : composite::cat(settings.realRoot, drvPath, ".chroot/root", path), "\""));
    canonicalisePathMetaData(real);
    auto &o = drv.outputs.at(name);
    if (o.kind == DerivationOutput::CAFixed) {
      Hash got = o.method == FileIngestionMethod::NixArchive ? hashPath(real, nullptr, o.hash.algo).a
                                                             : hashFile(o.hash.algo, real);
      if (!(got == o.hash)) {
        deletePathRecursive(real);
        throw Error(composite::cat("hash mismatch in fixed-output derivation '", drvPath, "':\n         specified: ",
                                   o.hash.to_string(HashFormat::SRI, true), "\n            got:    ",
                                   got.to_string(HashFormat::SRI, true)));
      }
    }
    bool fixed = o.kind == DerivationOutput::CAFixed;
    PathInfo info = infoOf(path, real, fixed ? SortedSet{} : scanForReferences(real, candidates), fixed ? caOf(o.method, o.hash) : composite::Text());
    info.deriver = composite::Text(drvPath), info.ultimate = true; // built here: trusted as Nix's ultimate paths are
    registerValidPath(info);
  }
  visiting.erase(drvPath);
>>>>>>> e9dcb6ab75af2ca74bc01a217cc80bbd19e9cc7b
  return outputs;
}

<<<<<<< HEAD
||||||| feaae5d

extern "C" int64_t nixstore_ts_cstrs(composite::Text *t, const void *rows, int64_t n, int64_t pairs, char **ptrs);
void Store::runBuilder(std::string_view drvPath, const Derivation &drv,
                       const SortedMap<composite::Text> &outputs) {
  const char *tmp = getenv("TMPDIR");
  composite::Text tmpBase = tmp && *tmp ? tmp : "/tmp";
  composite::Text tmpl = tmpBase + "/nix-build-" + drv.name + "-XXXXXX";
  composite::MutableSeries<char> buf;
  for (char ch : tmpl) buf.append(ch);
  buf.append('\0');
  if (!mkdtemp(buf.data())) throw Error(composite::cat("creating build directory: ", strerror(errno)));
  composite::Text top = buf.data();

  SortedMap<composite::Text> env;
  env["PATH"] = "/path-not-set";
  env["HOME"] = "/homeless-shelter";
  env["NIX_STORE"] = settings.storeDir.clone();
  env["NIX_BUILD_CORES"] = composite::str(settings.cores);
  env["NIX_BUILD_TOP"] = top.clone();
  env["TMPDIR"] = top.clone();
  env["TEMPDIR"] = top.clone();
  env["TMP"] = top.clone();
  env["TEMP"] = top.clone();
  env["PWD"] = top.clone();
  env["NIX_LOG_FD"] = "2";
  env["TERM"] = "xterm-256color";
  // In a chroot on a Mac with SIP on, dyld has no shared cache in the shared region (the kernel maps only SIP-protected
  // cache files, and a chroot's is a copy), so each process maps the copy itself, which DYLD_SHARED_REGION=private asks
  // for (utils/mlnixos-darwin/mlnixos-chroot.c).  A builder without it could not load libSystem.
  if (const char *dsr = getenv("DYLD_SHARED_REGION")) env["DYLD_SHARED_REGION"] = dsr;
  bool fixed = drv.isFixed();
  if (fixed) {
    auto it = drv.env.find("impureEnvVars");
    if (it != drv.env.end()) {
      composite::eachWord(it->second.data(), uint32_t(it->second.size()), [&](const char *p, uint32_t n) {
        composite::Text v(p, n);
        if (const char *val = getenv(v.c_str())) env[v] = val;
      });
    }
  }
  // Output placeholders (builtins.placeholder) are rewritten to the real
  // output paths in the environment, arguments and structured attributes.
  SortedMap<composite::Text> rewrites;
  for (auto &[n, p] : outputs) rewrites[hashPlaceholder(n)] = p.clone();
  for (auto &[k, v] : drv.env) env[k] = rewritePlaceholders(v, rewrites);
  if (drv.structuredAttrs) {
    auto [json, sh] = structuredAttrsFiles(*drv.structuredAttrs, outputs, rewrites);
    writeFile(top + "/.attrs.json", json);
    writeFile(top + "/.attrs.sh", sh);
    env["NIX_ATTRS_JSON_FILE"] = top + "/.attrs.json";
    env["NIX_ATTRS_SH_FILE"] = top + "/.attrs.sh";
  }

  composite::MutableSeries<composite::Text> args; // argv: the builder's base name, then the arguments, rewritten
  args.append(baseNameOf(drv.builder));
  for (auto &a : drv.args) args.append(rewritePlaceholders(a, rewrites));
  composite::Text envBlock, argBlock; // the strings, `k=v` and the arguments, each NUL-ended in one room (BuilderOps.mlir)
  composite::MutableSeries<char *> envp(env.size() + 1), argv(args.size() + 1);
  nixstore_ts_cstrs(&envBlock, env.rows.data(), env.size(), 1, envp.data());
  nixstore_ts_cstrs(&argBlock, args.data(), args.size(), 0, argv.data());

  pid_t pid = fork();
  if (pid < 0) throw Error("fork failed");
  if (pid == 0) {
    if (chdir(top.c_str()) != 0) _exit(127);
    int nul = open("/dev/null", O_RDONLY);
    dup2(nul, 0);
    dup2(2, 1);
    setsid();
    execve(drv.builder.c_str(), argv.data(), envp.data());
    fprintf(stderr, "error: executing '%s': %s\n", drv.builder.c_str(), strerror(errno));
    _exit(127);
  }
  int status;
  while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
  }
  bool ok = WIFEXITED(status) && WEXITSTATUS(status) == 0;
  if (!ok) {
    for (auto &[n, p] : outputs)
      if (pathExists(toReal(p))) deletePathRecursive(toReal(p));
    composite::Text why = WIFEXITED(status) ? composite::cat("failed with exit code ", WEXITSTATUS(status))
                                            : composite::cat("was killed by signal ", WTERMSIG(status));
    if (settings.keepFailed) log(composite::cat("note: keeping build directory '", top, "'"));
    else deletePathRecursive(top);
    throw Error(composite::cat("builder for '", drvPath, "' ", why));
  }
  deletePathRecursive(top);
}

void Store::builtinFetchurl(const Derivation &drv, const SortedMap<composite::Text> &outputs) {
  auto get = [&](std::string_view k) {
    auto it = drv.env.find(k);
    return it == drv.env.end() ? std::string_view() : std::string_view(it->second);
  };
  composite::Text url(get("url"));
  if (url.empty()) {
    std::string_view urls = get("urls");
    composite::eachWord(urls.data(), uint32_t(urls.size()), [&](const char *p, uint32_t n) { // the first
      if (url.empty()) url.assign(p, n);
    });
  }
  if (url.empty()) throw Error("builtin:fetchurl: no URL specified");
  const composite::Text &out = outputs.at("out");
  composite::Text real = toReal(out);
  createDirs(toReal(settings.storeDir));
  composite::Text tmp = real + ".tmp";
  composite::Text curlOut;
  int rc = runProgram("curl", {"-fsSL", "--retry", "3", "-o", tmp.clone(), url.clone()}, &curlOut);
  if (rc != 0) {
    unlink(tmp.c_str());
    throw Error(composite::cat("unable to download '", url, "': curl exited with code ", rc));
  }
  if (get("unpack") == "1") {
    composite::Text nar = readFile(tmp);
    unlink(tmp.c_str());
    restorePath(real, nar);
  } else {
    rename(tmp.c_str(), real.c_str());
    if (get("executable") == "1") chmod(real.c_str(), 0755);
  }
}

=======

extern "C" int64_t nixstore_ts_cstrs(composite::Text *t, const void *rows, int64_t n, int64_t pairs, char **ptrs);
void Store::runBuilder(std::string_view drvPath, const Derivation &drv,
                       const SortedMap<composite::Text> &outputs) {
  // the build directory: Nix 2.35's (its build-dir default, /nix/var/nix/builds/nix-PID-N) for a store at /nix/store where
  // that can be made, else a temporary directory
  static uint32_t serial = uint32_t(nixsys::monotonicNs());
  composite::Text top;
  if (settings.realRoot.empty() && settings.storeDir == "/nix/store") try {
      createDirs("/nix/var/nix/builds");
      for (int i = 0; i < 100 && top.empty(); i++)
        if (composite::Text t = composite::cat("/nix/var/nix/builds/nix-", getpid(), "-", serial++); mkdir(t.c_str(), 0700) == 0) top = composite::mv(t);
    } catch (Error &) {}
  if (top.empty()) top = nixsys::tempDir(composite::cat("nix-build-", drv.name).c_str());
  if (top.empty()) throw Error(composite::cat("creating build directory: ", strerror(errno)));

  SortedMap<composite::Text> env;
  env["PATH"] = "/path-not-set";
  env["HOME"] = "/homeless-shelter";
  env["NIX_STORE"] = settings.storeDir.clone();
  env["NIX_BUILD_CORES"] = composite::str(settings.cores);
  env["NIX_BUILD_TOP"] = top.clone();
  env["TMPDIR"] = top.clone();
  env["TEMPDIR"] = top.clone();
  env["TMP"] = top.clone();
  env["TEMP"] = top.clone();
  env["PWD"] = top.clone();
  env["NIX_LOG_FD"] = "2";
  env["TERM"] = "xterm-256color";
  // In a chroot on a Mac with SIP on, dyld has no shared cache in the shared region (the kernel maps only SIP-protected
  // cache files, and a chroot's is a copy), so each process maps the copy itself, which DYLD_SHARED_REGION=private asks
  // for (utils/mlnixos-darwin/mlnixos-chroot.c).  A builder without it could not load libSystem.
  if (const char *dsr = getenv("DYLD_SHARED_REGION")) env["DYLD_SHARED_REGION"] = dsr;
  bool fixed = drv.isFixed();
  if (fixed) {
    auto it = drv.env.find("impureEnvVars");
    if (it != drv.env.end()) {
      composite::eachWord(it->second.data(), uint32_t(it->second.size()), [&](const char *p, uint32_t n) {
        composite::Text v(p, n);
        if (const char *val = getenv(v.c_str())) env[v] = val;
      });
    }
  }
  // Output placeholders (builtins.placeholder) are rewritten to the real
  // output paths in the environment, arguments and structured attributes.
  SortedMap<composite::Text> rewrites;
  for (auto &[n, p] : outputs) rewrites[hashPlaceholder(n)] = p.clone();
  if (!drv.structuredAttrs) for (auto &[k, v] : drv.env) env[k] = rewritePlaceholders(v, rewrites); // (else .attrs.*, Nix's initEnv)
  if (drv.structuredAttrs) {
    auto [json, sh] = structuredAttrsFiles(*drv.structuredAttrs, outputs, rewrites);
    writeFile(top + "/.attrs.json", json);
    writeFile(top + "/.attrs.sh", sh);
    env["NIX_ATTRS_JSON_FILE"] = top + "/.attrs.json";
    env["NIX_ATTRS_SH_FILE"] = top + "/.attrs.sh";
  }

  // argv: the builder's base name, then the arguments, rewritten.  builtin:buildenv (Nix's user environment builder) is
  // mlnix's own, cli.nix's: this program run as `nix __buildenv` with the derivation's environment
  bool own = drv.builder == "builtin:buildenv";
  composite::Text prog = own ? nixsys::executablePath() : drv.builder.clone();
  composite::MutableSeries<composite::Text> args;
  args.append(own ? composite::Text("nix") : baseNameOf(drv.builder));
  if (own) args.append(composite::Text("__buildenv"));
  for (auto &a : drv.args) args.append(rewritePlaceholders(a, rewrites));
  composite::Text envBlock, argBlock; // the strings, `k=v` and the arguments, each NUL-ended in one room (BuilderOps.mlir)
  composite::MutableSeries<char *> envp(env.size() + 1), argv(args.size() + 1);
  nixstore_ts_cstrs(&envBlock, env.rows.data(), env.size(), 1, envp.data());
  nixstore_ts_cstrs(&argBlock, args.data(), args.size(), 0, argv.data());

  int pipeFds[2]; // the builder's stdout and stderr, read here: passed on to stderr, its last 25 lines kept for the report
  if (pipe(pipeFds) != 0) throw Error("creating a pipe for the builder's log failed");
  pid_t pid = fork();
  if (pid < 0) throw Error("fork failed");
  if (pid == 0) {
#ifdef __linux__
    if (!settings.realRoot.empty() && !enterStore(settings.realRoot + settings.storeDir, settings.storeDir))
      fprintf(stderr, "error: cannot see the chroot store '%s' at '%s' (a user and mount namespace): %s\n", settings.realRoot.c_str(), settings.storeDir.c_str(), strerror(errno)), _exit(127);
#endif
    if (chdir(top.c_str()) != 0) _exit(127);
    dup2(open("/dev/null", O_RDONLY), 0); // nothing to read; its output and errors into the pipe
    dup2(pipeFds[1], 1), dup2(pipeFds[1], 2), close(pipeFds[0]), close(pipeFds[1]);
    setsid(), umask(0022); // as Nix's builder: a session of its own, a predictable umask (outputs not group-writable)
    execve(prog.c_str(), argv.data(), envp.data());
    fprintf(stderr, "error: executing '%s': %s\n", drv.builder.c_str(), strerror(errno));
    _exit(127);
  }
  close(pipeFds[1]);
  composite::Text logged, logPath = logFile(drvPath); // what the builder wrote: passed on as it comes, kept whole in its log
  createDirs(dirOf(logPath));                         // file (Nix's place, uncompressed), its last MiB for the report's tail
  int logFd = open(logPath.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
  char chunk[4096];
  for (ssize_t n; (n = read(pipeFds[0], chunk, sizeof chunk)) != 0;) {
    if (n < 0) { if (errno == EINTR) continue; break; }
    if (!settings.quietBuilds) nixsys::toStderr(chunk, size_t(n)); // nix-build's (the nix command shows the tail at a failure)
    if (logFd >= 0 && write(logFd, chunk, size_t(n)) != n) close(logFd), logFd = -1;
    logged.put(std::string_view(chunk, size_t(n)));
    if (logged.size() > (1u << 20)) logged = composite::Text(logged.substr(logged.size() - (1u << 19)));
  }
  close(pipeFds[0]);
  if (logFd >= 0) close(logFd);
  int status;
  while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
  bool ok = WIFEXITED(status) && WEXITSTATUS(status) == 0;
  if (!ok) {
    for (auto &[n, p] : outputs)
      if (pathExists(toReal(p))) deletePathRecursive(toReal(p));
    if (settings.keepFailed) log(composite::cat("note: keeping build directory '", top, "'"));
    else deletePathRecursive(top);
    if (!WIFEXITED(status)) throw Error(composite::cat("builder for '", drvPath, "' was killed by signal ", WTERMSIG(status)));
    BuildError e(cannotBuild(drvPath, outputs, composite::cat("builder failed with exit code ", WEXITSTATUS(status))));
    composite::MutableSeries<composite::Text> lines; // Nix's "Last N log lines": up to 25, a last line without its newline too
    composite::eachLine(logged.data(), uint32_t(logged.size()), [&](const char *p, uint32_t n) { lines.append(composite::Text(p, n)); });
    for (size_t i = lines.size() > 25 ? lines.size() - 25 : 0; i < lines.size(); i++) e.log.append(composite::mv(lines[i]));
    e.drvPath = composite::Text(drvPath);
    throw e;
  }
  deletePathRecursive(top);
}

void Store::builtinFetchurl(const Derivation &drv, const SortedMap<composite::Text> &outputs) {
  auto get = [&](std::string_view k) {
    auto it = drv.env.find(k);
    return it == drv.env.end() ? std::string_view() : std::string_view(it->second);
  };
  composite::Text url(get("url"));
  if (url.empty()) {
    std::string_view urls = get("urls");
    composite::eachWord(urls.data(), uint32_t(urls.size()), [&](const char *p, uint32_t n) { // the first
      if (url.empty()) url.assign(p, n);
    });
  }
  if (url.empty()) throw Error("builtin:fetchurl: no URL specified");
  const composite::Text &out = outputs.at("out");
  composite::Text real = toReal(out);
  createDirs(toReal(settings.storeDir));
  composite::Text tmp = real + ".tmp";
  download(url, tmp);
  if (get("unpack") == "1") {
    composite::Text nar = readFile(tmp);
    unlink(tmp.c_str());
    restorePath(real, nar);
  } else {
    rename(tmp.c_str(), real.c_str());
    if (get("executable") == "1") chmod(real.c_str(), 0755);
  }
}

>>>>>>> e9dcb6ab75af2ca74bc01a217cc80bbd19e9cc7b
void Store::addPermRoot(std::string_view storePath, std::string_view link) {
<<<<<<< HEAD
  Sb c(this);
  c.done(nixsb_root(&c, storePath.data(), storePath.size(), link.data(), link.size()));
||||||| feaae5d
  nixsys::CStr linkC(link);
  unlink(linkC);
  if (symlink(toReal(storePath).c_str(), linkC) != 0)
    throw Error(composite::cat("creating symlink '", link, "': ", strerror(errno)));
  composite::Text rootDir = settings.stateDir + "/gcroots/auto";
  createDirs(rootDir);
  composite::Text abs = link.starts_with('/') ? composite::Text(link) : composite::cat(nixsys::cwd(), "/", link);
  composite::Text rootLink = rootDir + "/" + hashString(HashAlgo::SHA256, abs).to_string(HashFormat::Nix32, false).substr(0, 32);
  unlink(rootLink.c_str());
  symlink(abs.c_str(), rootLink.c_str());
=======
  nixsys::CStr linkC(link);
  unlink(linkC);
  if (symlink(nixsys::CStr(storePath), linkC) != 0) // the store path itself, as Nix links it (a chroot store's too)
    throw Error(composite::cat("creating symlink '", link, "': ", strerror(errno)));
  composite::Text rootDir = settings.stateDir + "/gcroots/auto";
  createDirs(rootDir);
  composite::Text abs = link.starts_with('/') ? composite::Text(link) : composite::cat(nixsys::cwd(), "/", link);
  composite::Text rootLink = rootDir + "/" + hashString(HashAlgo::SHA256, abs).to_string(HashFormat::Nix32, false).substr(0, 32);
  unlink(rootLink.c_str());
  symlink(abs.c_str(), rootLink.c_str());
>>>>>>> e9dcb6ab75af2ca74bc01a217cc80bbd19e9cc7b
}
<<<<<<< HEAD
bool Store::deletePath(std::string_view path) {
  if (!queryReferrers(path).empty()) return false;
  deletePathRecursive(toReal(path));
  nixsi_unlink(infoFile(path).c_str());
  return true;
}

bool Store::collectGarbage(bool dryRun, composite::MutableSeries<composite::Text> &deleted) {
  SortedSet roots; // the store paths the links under <stateDir>/gcroots lead to (StoreWalks.mlir)
  nixsb_roots(&settings, &roots);
||||||| feaae5d

bool Store::deletePath(std::string_view path) {
  if (!queryReferrers(path).empty()) return false;
  deletePathRecursive(toReal(path));
  nixsi_unlink(infoFile(path).c_str());
  return true;
}

bool Store::collectGarbage(bool dryRun, composite::MutableSeries<composite::Text> &deleted) {
  SortedSet roots;
  auto scanRoots = [&](auto &self, const composite::Text &dir) -> void {
    for (auto &n : dirNames(dir)) {
      composite::Text p = dir + "/" + n;
      struct stat st;
      if (lstat(p.c_str(), &st) != 0) continue;
      if (S_ISDIR(st.st_mode)) { self(self, p); continue; }
      if (!S_ISLNK(st.st_mode)) continue;
      char buf[PATH_MAX + 1];
      ssize_t len = readlink(p.c_str(), buf, PATH_MAX);
      if (len <= 0) continue;
      composite::Text target(buf, size_t(len));
      // Indirect root: a symlink to a symlink into the store.
      char buf2[PATH_MAX + 1];
      ssize_t len2 = readlink(target.c_str(), buf2, PATH_MAX);
      if (len2 > 0) target.assign(buf2, len2);
      const composite::Text &real = settings.realRoot;
      if (!real.empty() && target.rfind(real, 0) == 0) target = composite::Text(target.substr(real.size()));
      if (isInStore(settings.storeDir, target)) roots.insert(toStorePath(settings.storeDir, target));
      else if (len2 <= 0 && !pathExists(target)) unlink(p.c_str());
    }
  };
  scanRoots(scanRoots, settings.stateDir + "/gcroots");
=======

/// Nix's collectGarbage: the roots' closure is live (derivers kept, outputs not: Nix's defaults); with `only` the
/// sweep is gcDeleteSpecific's, those paths alone, each refused unless dead ("still alive"), else every dead path.
bool Store::collectGarbage(bool dryRun, composite::MutableSeries<composite::Text> &deleted, uint64_t *freed, const SortedSet *only) {
  SortedSet roots;
  auto scanRoots = [&](auto &self, const composite::Text &dir) -> void {
    for (auto &n : dirNames(dir)) {
      composite::Text p = dir + "/" + n;
      struct stat st;
      if (lstat(p.c_str(), &st) != 0) continue;
      if (S_ISDIR(st.st_mode)) { self(self, p); continue; }
      if (!S_ISLNK(st.st_mode)) continue;
      composite::Text target = nixsys::readLink(p), t2 = target.empty() ? composite::Text() : nixsys::readLink(target);
      if (target.empty()) continue;
      bool indirect = !t2.empty(); // a link to a link into the store
      if (indirect) target = composite::mv(t2);
      if (target = toLogical(target); isInStore(settings.storeDir, target)) roots.insert(toStorePath(settings.storeDir, target));
      else if (!indirect && !pathExists(target)) unlink(p.c_str());
    }
  };
  scanRoots(scanRoots, settings.stateDir + "/gcroots");
>>>>>>> e9dcb6ab75af2ca74bc01a217cc80bbd19e9cc7b
  composite::MutableSeries<composite::Text> valid = allValidPaths(); // before the closure: the list makes the index hold the directory, and the closure's infos are read from it
  // Live: the roots' closure with Nix's defaults, gc-keep-derivations (a live path's deriver is live) and not gc-keep-outputs.
  SortedSet live = computeFSClosure(roots, false, true);
  Walk g{this, {}, {}, {}, dryRun, &deleted};
  if (!only) nixstore_ts_gc(&g, wins(valid).data(), valid.size(), wins(live).data(), live.size());
  for (auto &p : only ? *only : SortedSet()) { // Nix's deleteReferrersClosure: p goes with the paths that refer to it,
    SortedSet group, gone(deleted.begin(), deleted.end()); // all named and none live, or not at all (a derivation's
    bool ok = true;                                         // outputs are not its referrers: they stay)
    auto visit = [&](auto &self, const composite::Text &q) -> void {
      if (!ok || group.count(q) || gone.count(q)) return;
      if (live.count(q) || !only->count(q)) { ok = false; return; }
      group.insert(q.clone());
      if (isValidPath(q)) for (auto &r : queryReferrers(q)) self(self, r);
    };
    visit(visit, p);
    if (!ok) throw Error(composite::cat("Cannot delete path '", p, "' since it is still alive. To find out why, use: nix-store --query --roots and nix-store --query --referrers"));
    nixstore_ts_gc(&g, wins(group).data(), group.size(), nullptr, 0); // the group's deletions in referrer-safe order
  }
  if (freed) *freed = g.freed;
  return true;
}

} // namespace nixstore

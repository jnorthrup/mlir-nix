//===- Store.h - Nix store primitives -------------------------*- C++ -*-===//
//
// Hashes and their encodings, NAR serialisation, store path computation,
// ATerm derivations (with hashDerivationModulo), and a local store with a
// builder.  All algorithms follow upstream Nix bit-for-bit so that store paths
// and .drv files are identical to those produced by Nix itself.
//
//===----------------------------------------------------------------------===//
#ifndef NIX_STORE_H
#define NIX_STORE_H

#include <stdint.h>

#include "Composite/Funnel.h"
#include "Composite/Mutable.h"
#include "Composite/Patricia.h"
#include "Composite/Text.h"
#include "Composite/Vocab.h"
#include <stdexcept>
#include <string_view>

namespace nixstore {

struct Error : std::runtime_error {
  using std::runtime_error::runtime_error;
  /// A message built as text: the exception keeps a copy of its own.
  explicit Error(const composite::Text &m) : std::runtime_error(m.c_str()) {}
  template <class V> requires(composite::ByteView<V> && !composite::same<V, composite::Text>) explicit Error(const V &m) : std::runtime_error(composite::Text(m).c_str()) {}
};
/// A build that failed (Nix's "Cannot build '...'" with its reason and output paths), then each dependent's that failed by
/// it ("1 dependency failed"), as Nix reports each; the commands exit 100 for it, as Nix's do.
struct BuildError : Error {
  using Error::Error;
  composite::MutableSeries<composite::Text> more; // each dependent that failed by it, its own "Cannot build"
  composite::MutableSeries<composite::Text> log;  // the failed builder's last lines (up to 25), the nix command's report
  composite::Text drvPath;                        // whose log they are
};

/// A copy of a value, said out loud: a Text is cloned, anything else is copied.
template <class T> T copyOf(const T &v) {
  if constexpr (requires { v.clone(); }) return v.clone();
  else return v;
}

//===----------------------------------------------------------------------===//
// Sorted rows: the store's sets and maps by string
//===----------------------------------------------------------------------===//

// The rows' search and moves are lowered/nixstore/SortedRows.mlir: rowfind gives the key's row or -(where it sorts) - 1; rowrotate turns
// rows [a, b) left by s, each row its bytes (a row starts with its key, a Text; the values are Texts, Hashes, outputs and sets, none of
// which points into itself).
extern "C" int64_t nixstore_ts_rowfind(const void *rows, int64_t n, int64_t stride, const char *k, int64_t kn);
extern "C" void nixstore_ts_rowrotate(void *rows, int64_t a, int64_t b, int64_t s, int64_t stride);
/// The words of s, as a stream's >> splits them (a derivation's outputs, passAsFile, impureEnvVars, ...).
inline composite::MutableSeries<composite::Text> wordsIn(std::string_view s) { composite::MutableSeries<composite::Text> w; composite::eachWord(s.data(), uint32_t(s.size()), [&](const char *p, uint32_t n) { w.append(composite::Text(p, n)); }); return w; }
/// The two moves of a set's and a map's rows: r (whose key rowfind did not find: i is -(where it sorts) - 1) appended and turned to
/// its place; row i (when one was found) turned to the end and dropped.
template <class R> R *settleRow(composite::MutableSeries<R> &rows, int64_t i, R &&r) {
  rows.append(static_cast<R &&>(r)), nixstore_ts_rowrotate(rows.data(), -i - 1, rows.size(), rows.size() + i, sizeof(R));
  return rows.begin() + (-i - 1);
}
template <class R> bool dropRow(composite::MutableSeries<R> &rows, int64_t i) {
  if (i < 0) return false;
  nixstore_ts_rowrotate(rows.data(), i, rows.size(), 1, sizeof(R)), rows.pop();
  return true;
}

/// A set of strings kept as one series sorted in byte order (std::set's): no node per entry.  An insert in order is an append, which is how a
/// derivation's inputs arrive (from a sorted context) and how its text is parsed (sorted).
struct SortedSet {
  composite::MutableSeries<composite::Text> rows;
  SortedSet() = default;
  SortedSet(SortedSet &&) = default;
  SortedSet &operator=(SortedSet &&) = default;
  SortedSet(const SortedSet &o) { rows.reserve(o.rows.size()); for (const composite::Text &r : o.rows) rows.append(r.clone()); }
  SortedSet &operator=(const SortedSet &o) { if (this != &o) { SortedSet t(o); *this = std::move(t); } return *this; }
  template <class It> SortedSet(It b, It e) { insert(b, e); }
  /// The set of one string.
  static SortedSet of(std::string_view one) {
    SortedSet s;
    s.insert(one);
    return s;
  }
  const composite::Text *begin() const { return rows.begin(); }
  const composite::Text *end() const { return rows.end(); }
  size_t size() const { return rows.size(); }
  bool empty() const { return rows.empty(); }
  int64_t row(std::string_view k) const { return nixstore_ts_rowfind(rows.data(), rows.size(), sizeof(composite::Text), k.data(), k.size()); }
  size_t count(std::string_view k) const { return row(k) >= 0; }
  bool insert(std::string_view k) {
    if (rows.empty() || rows.back() < k) { rows.append(composite::Text(k)); return true; }
    int64_t i = row(k);
    return i < 0 && settleRow(rows, i, composite::Text(k));
  }
  template <class It> void insert(It b, It e) { for (; b != e; ++b) insert(std::string_view(*b)); }
  bool contains(std::string_view k) const { return count(k) != 0; }
  /// Drops k; false when it was not there.  The rows after it move down one.
  bool erase(std::string_view k) { return dropRow(rows, row(k)); }
  bool operator==(const SortedSet &o) const { return rows == o.rows; }
};

/// A map from strings kept as rows sorted in byte order (std::map's) in one series: no node per entry.  Lookups bisect; an entry added in key
/// order is an append, which is how a derivation's environment arrives (its attributes are visited by name) and how its text is parsed.
template <class V> struct SortedMap {
  struct Row {
    composite::Text first;
    V second;
  };
  composite::MutableSeries<Row> rows;
  SortedMap() = default;
  SortedMap(SortedMap &&) = default;
  SortedMap &operator=(SortedMap &&) = default;
  SortedMap(const SortedMap &o) { rows.reserve(o.rows.size()); for (const Row &r : o.rows) rows.append(Row{r.first.clone(), copyOf(r.second)}); }
  SortedMap &operator=(const SortedMap &o) { if (this != &o) { SortedMap t(o); *this = std::move(t); } return *this; }
  Row *begin() { return rows.begin(); }
  Row *end() { return rows.end(); }
  const Row *begin() const { return rows.begin(); }
  const Row *end() const { return rows.end(); }
  size_t size() const { return rows.size(); }
  bool empty() const { return rows.empty(); }
  int64_t row(std::string_view k) const { return nixstore_ts_rowfind(rows.data(), rows.size(), sizeof(Row), k.data(), k.size()); }
  Row *find(std::string_view k) { int64_t i = row(k); return i >= 0 ? begin() + i : end(); }
  const Row *find(std::string_view k) const { int64_t i = row(k); return i >= 0 ? begin() + i : end(); }
  size_t count(std::string_view k) const { return find(k) != end(); }
  /// The row for k, made (with V()) where k sorts when there is none.
  Row *place(std::string_view k) {
    if (rows.empty() || rows.back().first < k) { rows.append(Row{composite::Text(k), V()}); return end() - 1; }
    int64_t i = row(k);
    return i >= 0 ? begin() + i : settleRow(rows, i, Row{composite::Text(k), V()});
  }
  V &operator[](std::string_view k) { return place(k)->second; }
  bool erase(std::string_view k) { return dropRow(rows, row(k)); } // (SortedSet's)
  V &at(std::string_view k) { Row *r = find(k); if (r == end()) throw std::out_of_range(composite::cat("no entry '", k, "'").c_str()); return r->second; }
  const V &at(std::string_view k) const { const Row *r = find(k); if (r == end()) throw std::out_of_range(composite::cat("no entry '", k, "'").c_str()); return r->second; }
  /// An entry, moved in: at the end when it sorts there (the hint is the end), else where it sorts; an existing key keeps its value.
  Row *emplace_hint(Row *, composite::Text k, V v) {
    if (rows.empty() || rows.back().first < k) { rows.append(Row{std::move(k), std::move(v)}); return end() - 1; }
    int64_t i = row(k);
    return i >= 0 ? begin() + i : settleRow(rows, i, Row{std::move(k), std::move(v)});
  }
};

//===----------------------------------------------------------------------===//
// Hashes
//===----------------------------------------------------------------------===//

enum class HashAlgo { MD5, SHA1, SHA256, SHA512 };
enum class HashFormat { Base16, Nix32, Base64, SRI };

size_t hashSize(HashAlgo a);
std::string_view algoName(HashAlgo a);
composite::Maybe<HashAlgo> parseHashAlgo(std::string_view s);

struct Hash {
  HashAlgo algo = HashAlgo::SHA256;
  uint8_t bytes[64] = {0};
  size_t size() const { return hashSize(algo); }
  composite::Text to_string(HashFormat f, bool includeAlgo) const;
  bool operator==(const Hash &o) const;
  bool operator<(const Hash &o) const;
};

struct HashSink {
  explicit HashSink(HashAlgo a);
  HashSink(const HashSink &) = delete;
  void update(std::string_view data);
  Hash finish();
  uint64_t bytes() const { return total; }

  HashAlgo algo;
  alignas(16) unsigned char impl[320]; // the algorithm's context, made in place: a sink allocates nothing (Hash.cpp checks each fits)
  uint64_t total = 0;
};

Hash hashString(HashAlgo a, std::string_view s);
Hash hashFile(HashAlgo a, std::string_view path);
/// Parse a hash in any supported encoding; `algo` is required when the string
/// carries no algorithm prefix.  Throws Error.
Hash parseHash(std::string_view s, composite::Maybe<HashAlgo> algo);
/// Like parseHash, but the empty string yields an all-zero hash (with a warning
/// returned via `warning`).
Hash parseHashAllowEmpty(std::string_view s, composite::Maybe<HashAlgo> algo,
                         composite::Text *warning);
Hash compressHash(const Hash &h, size_t newSize);

/// Base 16 and Nix's base 32 of n bytes, appended to `out` where it is built: a path or a fingerprint is one string, not a
/// string per piece.
void appendBase16(composite::Text &out, const uint8_t *d, size_t n);
void appendNix32(composite::Text &out, const uint8_t *d, size_t n);
composite::Text base64Encode(std::string_view s);
composite::Maybe<composite::Text> base64Decode(std::string_view s);
composite::Maybe<composite::Text> nix32Decode(std::string_view s, size_t size);
extern const char nix32Chars[33];

//===----------------------------------------------------------------------===//
// NAR
//===----------------------------------------------------------------------===//

/// Whether an entry of a tree is kept: called with the entry's path and, when the caller knows it, its type as builtins.path's filter is
/// told it ("regular", "directory", "symlink", "unknown"); empty when it does not.
using PathFilter = composite::Fn<bool(std::string_view path, std::string_view type)>;
using Sink = composite::Fn<void(std::string_view)>;


/// Serialise `path` as a Nix ARchive.  Throws Error on I/O failure.
void dumpPath(std::string_view path, const Sink &sink,
              const PathFilter &filter = nullptr);
/// Restore a NAR into `path` (which must not exist).
void restorePath(std::string_view path, std::string_view nar);
/// sha256 of the NAR serialisation, and the NAR size.
composite::Join<Hash, uint64_t> hashPath(std::string_view path,
                                   const PathFilter &filter = nullptr,
                                   HashAlgo algo = HashAlgo::SHA256);
/// Source trees hashed ahead.  The NAR hashes a recorded run made (nixprefetch::replayHashes) are made again by a helper thread at start-up,
/// reading the files as they are then, and hashPath takes a tree's answer instead of walking, reading and hashing it on the evaluator's
/// thread: a filtered tree's when the filter, asked about the entries the helper saw in the order a walk asks, keeps what the recorded
/// run's kept.  MLNIX_PRELOWER starts it, on prelowering's terms: a file is read once, early in the run.
void startPrehash();

//===----------------------------------------------------------------------===//
// Store paths
//===----------------------------------------------------------------------===//

enum class FileIngestionMethod { Flat, NixArchive, Text };

/// Throws Error with upstream's message on invalid names.
void checkName(std::string_view name, std::string_view path = {}); // path: the store path's base name, when it is made
composite::Text makeStorePath(std::string_view storeDir, std::string_view type,
                              const Hash &hash, std::string_view name);
composite::Text makeType(std::string_view storeDir, std::string_view type,
                         const SortedSet &refs, bool hasSelfRef);
composite::Text makeTextPath(std::string_view storeDir, std::string_view name,
                             const Hash &hash, const SortedSet &refs);
composite::Text makeFixedOutputPath(std::string_view storeDir, std::string_view name,
                                    FileIngestionMethod method, const Hash &hash,
                                    const SortedSet &refs = {});
composite::Text makeOutputPath(std::string_view storeDir, std::string_view output,
                               const Hash &drvHash, std::string_view drvName);
composite::Text outputPathName(std::string_view drvName, std::string_view output);
/// "/<nix32 sha256("nix-output:" + output)>"
composite::Text hashPlaceholder(std::string_view output);

bool isInStore(std::string_view storeDir, std::string_view path);
/// The store path prefix of a path inside the store (strips sub paths).
composite::Text toStorePath(std::string_view storeDir, std::string_view path);
bool isStorePath(std::string_view storeDir, std::string_view path);
composite::Text storePathName(std::string_view storePath);
composite::Text storePathHashPart(std::string_view storePath);

//===----------------------------------------------------------------------===//
// Derivations
//===----------------------------------------------------------------------===//

using DrvInputs = SortedMap<SortedSet>;

struct DerivationOutput {
  enum Kind { InputAddressed, CAFixed, CAFloating, Deferred, Impure } kind = Deferred;
  composite::Text path;             // InputAddressed
  FileIngestionMethod method = FileIngestionMethod::NixArchive;
  HashAlgo hashAlgo = HashAlgo::SHA256;
  Hash hash;                        // CAFixed
  DerivationOutput() = default;
  DerivationOutput(DerivationOutput &&) = default;
  DerivationOutput &operator=(DerivationOutput &&) = default;
  DerivationOutput(const DerivationOutput &o) : kind(o.kind), path(o.path.clone()), method(o.method), hashAlgo(o.hashAlgo), hash(o.hash) {}
  DerivationOutput &operator=(const DerivationOutput &o) {
    if (this != &o) { DerivationOutput t(o); *this = static_cast<DerivationOutput &&>(t); }
    return *this;
  }
  composite::Text methodAlgo() const;   // "r:sha256", "sha256", "text:sha256"
  composite::Text fixedPath(std::string_view storeDir, std::string_view drvName,
                            std::string_view output) const;
  /// Its store path: the one recorded, else (a fixed output written without it) the one its hash makes.
  composite::Text pathIn(std::string_view storeDir, std::string_view drvName, std::string_view output) const {
    return kind == CAFixed && path.empty() ? fixedPath(storeDir, drvName, output) : path.clone();
  }
};

struct Derivation {
  composite::Text name;
  SortedMap<DerivationOutput> outputs;
  DrvInputs inputDrvs;
  SortedSet inputSrcs;
  composite::Text platform, builder;
  composite::MutableSeries<composite::Text> args;
  SortedMap<composite::Text> env;
  composite::Maybe<composite::Text> structuredAttrs; // JSON text (env "__json")

  Derivation() = default;
  Derivation(Derivation &&) = default;
  Derivation &operator=(Derivation &&) = default;
  /// A derivation is cached and read back by value, so a copy is part of its meaning; the arguments are copied cell by cell, spelled out.
  Derivation(const Derivation &o)
      : name(o.name.clone()), outputs(o.outputs), inputDrvs(o.inputDrvs), inputSrcs(o.inputSrcs), platform(o.platform.clone()), builder(o.builder.clone()),
        env(o.env), structuredAttrs(o.structuredAttrs ? composite::Maybe<composite::Text>(o.structuredAttrs->clone()) : composite::Maybe<composite::Text>()) {
    for (const composite::Text &a : o.args) args.append(a.clone());
  }
  Derivation &operator=(const Derivation &o) {
    if (this != &o) { Derivation t(o); *this = static_cast<Derivation &&>(t); }
    return *this;
  }

  bool isFixed() const;
  composite::Text unparse(bool maskOutputs, const DrvInputs *actualInputs = nullptr) const;
  /// SHA-256 of unparse(...): the ATerm text composed once in DrvUnparse.mlir and drained into a Text, then hashed.
  Hash hashUnparsed(bool maskOutputs, const DrvInputs *actualInputs = nullptr) const;
};

Derivation parseDerivation(std::string_view text, composite::Text name);

/// JSON rendering of a derivation in the format of `nix derivation show`.
composite::Text derivationToJSON(std::string_view storeDir, std::string_view drvPath,
                                 const Derivation &drv);

//===----------------------------------------------------------------------===//
// Local store
//===----------------------------------------------------------------------===//

struct PathInfo {
  composite::Text path;
  Hash narHash;
  uint64_t narSize = 0;
  SortedSet references;
  composite::Text deriver;
  composite::Text ca;
  SortedSet sigs; bool ultimate = false; // its signatures (NAME:BASE64); built here (Nix's ultimate trust)
  PathInfo() = default;
  PathInfo(PathInfo &&) = default;
  PathInfo &operator=(PathInfo &&) = default;
  PathInfo(const PathInfo &o) : path(o.path.clone()), narHash(o.narHash), narSize(o.narSize), references(o.references), deriver(o.deriver.clone()), ca(o.ca.clone()), sigs(o.sigs), ultimate(o.ultimate) {}
  PathInfo &operator=(const PathInfo &o) {
    if (this != &o) { PathInfo t(o); *this = static_cast<PathInfo &&>(t); }
    return *this;
  }
};

struct StoreSettings {
  composite::Text storeDir = "/nix/store";   // logical store directory
  composite::Text realRoot;                  // physical prefix ("" = none)
  composite::Text stateDir;                  // metadata
  bool readOnly = false;                 // compute paths only: dummy://, --readonly-mode, an evaluation that only evaluates
  bool dummy = false;                    // dummy://: nothing is ever written, not even by a fetcher
  unsigned cores = 0;
  bool keepFailed = false;
  bool quietBuilds = false;              // a builder's output kept for its failure's report, not shown as it comes (nix build's)
  bool quietMissing = false;             // buildPaths without printMissing's lines first (nix-env's createUserEnv builds)
  composite::Text system;
  StoreSettings() = default;
  StoreSettings(StoreSettings &&) = default;
  StoreSettings &operator=(StoreSettings &&) = default;
  StoreSettings(const StoreSettings &o)
      : storeDir(o.storeDir.clone()), realRoot(o.realRoot.clone()), stateDir(o.stateDir.clone()), readOnly(o.readOnly), dummy(o.dummy), cores(o.cores),
        keepFailed(o.keepFailed), quietBuilds(o.quietBuilds), quietMissing(o.quietMissing), system(o.system.clone()) {}
  StoreSettings &operator=(const StoreSettings &o) {
    if (this != &o) { StoreSettings t(o); *this = static_cast<StoreSettings &&>(t); }
    return *this;
  }
};

struct Store {
  explicit Store(StoreSettings s);
  ~Store(); // waits for the hasher's jobs, which read the derivation cache
  const composite::Text &storeDir() const { return settings.storeDir; }
  const StoreSettings &config() const { return settings; }
  /// Writes while a fetcher stores its download: Nix's fetchers write even under --readonly-mode, only dummy:// refuses.
  struct FetchWrites {
    Store &s;
    bool was;
    explicit FetchWrites(Store &st) : s(st), was(st.settings.readOnly) { s.settings.readOnly = s.settings.dummy; }
    ~FetchWrites() { s.settings.readOnly = was; }
  };

  /// Physical location of a logical store path, and back: a path under a chroot store's root without the root.
  composite::Text toReal(std::string_view logical) const;
  composite::Text toLogical(std::string_view real) const {
    const composite::Text &r = settings.realRoot;
    return composite::Text(!r.empty() && real.starts_with(std::string_view(r)) ? real.substr(r.size()) : real);
  }

  bool isValidPath(std::string_view path);
  composite::Maybe<PathInfo> queryPathInfo(std::string_view path);
  void registerValidPath(const PathInfo &info);
  SortedSet queryReferrers(std::string_view path);
  /// Every valid path, in byte order; or, given a path, only those whose info may refer to it (the index's answer: queryReferrers reads each).
  composite::MutableSeries<composite::Text> allValidPaths(std::string_view referringTo = {});

  /// Copy a file system object into the store (content-addressed).
  composite::Text addToStore(std::string_view name, std::string_view srcPath,
                         FileIngestionMethod method = FileIngestionMethod::NixArchive,
                         HashAlgo algo = HashAlgo::SHA256,
                         const PathFilter &filter = nullptr,
                         const SortedSet &refs = {},
                         composite::Maybe<Hash> expected = nullptr);
  composite::Text addTextToStore(std::string_view name, std::string_view text,
                             const SortedSet &refs);

  /// The derivation's path; the derivation moves into the cache (readDerivation hands it back by reference).
  composite::Text writeDerivation(Derivation &&drv);
  /// The cached derivation, read from the store the first time: by reference, kept as long as the store.
  const Derivation &readDerivation(std::string_view drvPath);

  /// hashDerivationModulo; returns per-output hashes for fixed outputs (key
  /// "out") or a single drv hash (key "").  `inputsOut`, when given, receives the input derivations as the hash saw them (their own
  /// modulo hashes), for the derivation's next hash (hashLater).
  SortedMap<Hash> hashDerivationModulo(const Derivation &drv, bool maskOutputs, DrvInputs *inputsOut = nullptr);
  void fillInOutputPaths(Derivation &drv, DrvInputs *inputsOut = nullptr);
  /// The modulo hash of a derivation this evaluation wrote (its third hash, after the masked one that names its outputs and the one that
  /// names its path), made off the evaluator's thread from the cached derivation and the inputs its first hash saw, and collected when a
  /// dependent's hash asks for it.  The cached derivation is never written again (writeDerivation keeps the first of a path).
  void hashLater(std::string_view drvPath, DrvInputs &&inputs);
  struct LaterHashes;
  bool takeLater(std::string_view drvPath, SortedMap<Hash> &out);
  LaterHashes *later = nullptr; // the hasher thread's too: never freed, as the thread may still wait on it when the process ends

  /// The paths and everything they refer to; with includeOutputs a derivation's valid outputs too, with includeDerivers
  /// a path's deriver where it is valid (Nix's computeFSClosure flags; the GC uses Nix's defaults: derivers, not outputs).
  SortedSet computeFSClosure(const SortedSet &paths, bool includeOutputs = false, bool includeDerivers = false);

  /// Realise derivation outputs (building as necessary).  Returns the output
  /// paths by name.
  SortedMap<composite::Text> buildDerivation(std::string_view drvPath);
  /// Nix's buildPaths, keep-going off: the derivations these need built (each with an output not valid, and so on through
  /// its inputs) listed in printMissing's words and order (each after what it needs, from the paths in order), then built
  /// in the order given; dryRun lists them alone.
  void buildPaths(const composite::MutableSeries<composite::Text> &drvs, bool dryRun = false);
  void ensurePath(std::string_view path);

  /// Add a symlink GC root.
  void addPermRoot(std::string_view storePath, std::string_view link);

  /// Nix's GC (see LocalStore.cpp); `only`: nix-store --delete's paths alone.  A deleted path is logged as it goes.
  bool collectGarbage(bool dryRun, composite::MutableSeries<composite::Text> &deleted, uint64_t *freed = nullptr, const SortedSet *only = nullptr);

  void (*log)(std::string_view) = nullptr;

  StoreSettings settings;
  /// A derivation's modulo hashes as its dependents read them: hashDerivationModulo's answer, and for an input-addressed derivation (one
  /// hash, key "") that hash in base 16 already, as a dependent's text names the input.
  struct DrvModulo {
    SortedMap<Hash> hashes;
    composite::Text hex;
  };
  /// A derivation the store made or read, by its path: the derivation, and its modulo hashes once a dependent's hash asked for them.  A
  /// record never moves and lives as long as the store (the hasher reads its derivation where it lies); its path is its key in `drvs`, a
  /// crit-bit trie (Composite/Patricia.h): the paths share their store directory and a dependent looks its inputs up by path.
  struct DrvRecord {
    composite::Text path;
    Derivation drv;
    bool hasModulo = false;
    DrvModulo modulo;
  };
  composite::Patricia<DrvRecord *> drvs;
  DrvRecord *drvAt(std::string_view path);
  /// The record of `path`, made with `drv`; one there already keeps its derivation unless `replace`.
  DrvRecord &keepDerivation(std::string_view path, Derivation &&drv, bool replace);
  /// A content fingerprint's first derivation, its record, in Krapivin's table (Composite/Funnel.h): the keys are
  /// already 64-bit hashes.
  struct ContentRow {
    uint64_t k;
    const DrvRecord *rec;
    friend constexpr bool operator<(const ContentRow &a, const ContentRow &b) { return a.k < b.k; }
    friend constexpr bool operator==(const ContentRow &a, const ContentRow &b) { return a.k == b.k; }
  };
  struct ContentHash {
    constexpr uint64_t operator()(const ContentRow &r) const { return r.k; }
  };
  composite::GrowFunnel<ContentRow, 15, 8, 5, ContentHash> drvByContent;
  /// The path of a derivation this evaluation made before with the same content, or null.  `drv` is as derivationStrict has it before its
  /// output paths are filled in.  Some 40% of the derivations an evaluation makes are made again, by another call with equal attributes (a
  /// bootstrap stage's fetchurl, a package called twice); one found by a fingerprint of its strings and a compare skips both SHA-256 passes.
  /// `fingerprint` receives the fingerprint, for rememberDerivation when there is no such derivation.
  const composite::Text *sameDerivation(const Derivation &drv, uint64_t &fingerprint) const;
  void rememberDerivation(uint64_t fingerprint, std::string_view drvPath);
  composite::Text infoFile(std::string_view path) const;
  composite::Text logFile(std::string_view drvPath) const;
  SortedMap<composite::Text> realise(std::string_view drvPath,
                                             SortedSet &visiting);
  void runBuilder(std::string_view drvPath, const Derivation &drv, const SortedSet &inputs,
                  const SortedMap<composite::Text> &outputs);
  void builtinFetchurl(const Derivation &drv, const SortedMap<composite::Text> &outputs);
};

/// (.attrs.json, .attrs.sh) contents for a structured-attrs derivation.
/// exportReferencesGraph of structured attributes (Nix's derivationOptionsFromStructuredAttrs): each name's paths into graph;
/// 0, or 3 when the member is no object (Nix warns and ignores it), 4 when a value is neither a string nor an array of them.
int32_t structuredGraph(std::string_view json, SortedMap<SortedSet> &graph);
composite::Join<composite::Text, composite::Text> structuredAttrsFiles(std::string_view json,
                                                         const SortedMap<composite::Text> &outputs,
                                                         const SortedMap<composite::Text> &rewrites);
/// s with every placeholder of `rewrites` (placeholder -> path, each in turn) replaced, left to right without overlap.
composite::Text rewritePlaceholders(std::string_view s, const SortedMap<composite::Text> &rewrites);

/// Helpers.
composite::Text readFile(std::string_view path);
/// A file's bytes a buffer at a time (readFile's and hashFile's one reader), with Nix's words for a missing file.
void readChunks(std::string_view path, Sink each);
void writeFile(std::string_view path, std::string_view data, mode_t mode = 0644);
bool pathExists(std::string_view path);
/// The names in a directory, without "." and "..", in readdir's order; `ok` false (when given) when it cannot be opened.
composite::MutableSeries<composite::Text> dirNames(std::string_view path, bool *ok = nullptr);
/// A path's type by lstat: 'r', 'd', 's', 'u' (anything else), 0 when it does not exist; and Nix's name of it
/// ("regular", "directory", "symlink", "unknown"; empty for 0).
char typeOf(std::string_view path);
std::string_view typeName(char t);
void createDirs(std::string_view path);
void deletePathRecursive(std::string_view path, uint64_t *freed = nullptr); // the bytes freed added to *freed, as Nix counts them
/// The last component, one trailing slash stripped (Nix's legacyBaseNameOf); `none` when there is none: a source path's
/// name passes "source", as Nix's SourcePath::baseName names the root.
composite::Text baseNameOf(std::string_view p, std::string_view none = "");
composite::Text dirOf(std::string_view p);
/// Number formatting as done by nlohmann::json for doubles.
composite::Text jsonFloat(double d);
/// Run a program, capturing stdout. Returns exit status.
int runProgram(std::string_view prog, const composite::MutableSeries<composite::Text> &args,
               composite::Text *out, const composite::Text *input = nullptr,
               std::string_view cwd = "");
/// url's bytes into the file dest (curl; file:// too); a failure throws Error in Nix's words (StorePaths.cpp)
void download(std::string_view url, std::string_view dest);

} // namespace nixstore

#endif

<<<<<<< HEAD
||||||| 1b96b68
//===- Hash.cpp - Hashes and encodings (bit-compatible with Nix) ----------===//
//
// The bodies are lowered/nixstore/HashOps.mlir: a sink's dispatch to the digests' modules (Md5, Sha1, Sha256, Sha512),
// hashString and hashFile, a hash's text (the digits Encoders.mlir's), parseHash's wording over HashParse.mlir's
// parser; nixstore::hashSize is defined there under its own name, Hash::operator== in HashEq.mlir.  What is here is
// a forward where a C++ type crosses: a string_view in, a Text or a Hash out, the message of a failure thrown.
//
//===----------------------------------------------------------------------===//

=======
//===- Hash.cpp - Hashes and encodings (bit-compatible with Nix) ----------===//
//
// The bodies are lowered/nixstore/HashOps.mlir: a sink's dispatch to the digests' modules (Md5, Sha1, Sha256, Sha512),
// hashString and hashFile, a hash's text (the digits Encoders.mlir's), parseHash's wording over HashParse.mlir's
// parser; nixstore::hashSize is defined there under its own name, Hash::operator== in HashEq.mlir.  What is here is
// a forward where a C++ type crosses: a string_view in, a Text or a Hash out, the message of a failure thrown.
//
//===----------------------------------------------------------------------===//

>>>>>>> 5114b727d49412cbe0908781c2b22360541a1f7d
#include "Nix/Os.h"
#include "Nix/Store.h"

<<<<<<< HEAD
<<<<<<< HEAD
<<<<<<< HEAD
#include "llvm/ADT/ArrayRef.h"
#include "llvm/Support/MD5.h"
#include "llvm/Support/SHA1.h"
// SHA-256 is where the hashing of a run goes (53 MB of a run of nixos-toplevel), so it is not LLVM's portable C: libcrypto where there
// is one (it picks the SHA extensions or the AVX2 code of the CPU; it is what Nix hashes with), CommonCrypto on macOS.  lib/CMakeLists.txt.
#if defined(MLNIX_SHA256_OPENSSL)
#define OPENSSL_SUPPRESS_DEPRECATED // the low-level SHA256_* calls: no provider lookup per hash
#include <openssl/sha.h>
#elif defined(__APPLE__) && !defined(MLNIX_SHA256_LLVM)
#include <CommonCrypto/CommonDigest.h>
#else
#include "llvm/Support/SHA256.h"
#endif

#include <string.h>
#include <fcntl.h>
#include <unistd.h>

||||||| 1b96b68
#include "llvm/ADT/ArrayRef.h"
||||||| fc2924b
#include "llvm/ADT/ArrayRef.h"
=======
>>>>>>> c13b7d4c4475f3d8b498b9b4d4293a5e3ab11d6a
#if defined(MLNIX_SHA256_OPENSSL)
#define OPENSSL_SUPPRESS_DEPRECATED // the low-level SHA256_* calls: no provider lookup per hash
#include <openssl/sha.h>
#endif

#include <string.h>
#include <fcntl.h>
#include <unistd.h>

=======
>>>>>>> 5114b727d49412cbe0908781c2b22360541a1f7d
||||||| 1b96b68
#include "llvm/ADT/ArrayRef.h"
#if defined(MLNIX_SHA256_OPENSSL)
#define OPENSSL_SUPPRESS_DEPRECATED // the low-level SHA256_* calls: no provider lookup per hash
#include <openssl/sha.h>
#endif

#include <string.h>
#include <fcntl.h>
#include <unistd.h>

=======
>>>>>>> 9dafbf31a29ff8041c7cd027ebb48f808120f26f
namespace nixstore {

<<<<<<< HEAD
<<<<<<< HEAD
const char nix32Chars[33] = "0123456789abcdfghijklmnpqrsvwxyz";
static const char *const algoNames[] = {"md5", "sha1", "sha256", "sha512"}; // HashAlgo's order

size_t hashSize(HashAlgo a) {
  static const uint8_t sizes[] = {16, 20, 32, 64};
  return sizes[int(a)];
}

std::string_view algoName(HashAlgo a) { return algoNames[int(a)]; }

composite::Maybe<HashAlgo> parseHashAlgo(std::string_view s) {
  for (int i = 0; i < 4; i++)
    if (s == algoNames[i]) return HashAlgo(i);
  return nullptr;
}

// The digests are hollowed out to MLIR, built into NixStore by lib/CMakeLists.txt; a context is plain state in HashSink::impl.
// SHA-512: lowered/nixstore/Sha512.mlir (the compression, update's buffering, final's padding; h[8], buf[128], bufLen,
// totalLen).  MD5 and SHA-1: Md5.mlir, Sha1.mlir (the same pattern: 112-byte contexts, h words @0, buf[64] @32, bufLen @96,
// totalLen @104).  SHA-256, where the hashing of a run goes (store paths, derivations, NARs): Sha256.mlir, the rounds of a
// block the CPU's SHA-2 instructions where it has them (Sha256Arm64.mlir, Sha256X86.mlir), else portable; 176 bytes,
// 16-aligned, h[8] @0, bufLen @32, totalLen @40, buf[128] @48.
// SHA-512 is hollowed out to MLIR: lowered/nixstore/Sha512.mlir (the compression, update's buffering, final's padding),
// built into NixStore by lib/CMakeLists.txt.  Its context is plain state in HashSink::impl: h[8], buf[128], bufLen, totalLen.
// The four digests are lowered MLIR: lowered/nixstore/{Md5,Sha1,Sha256,Sha512}.mlir, built into NixStore by lib/CMakeLists.txt.
// Each context is plain state in HashSink::impl (112 bytes for the first three, 208 for SHA-512, the old struct's layout).

||||||| 1b96b68
const char nix32Chars[33] = "0123456789abcdfghijklmnpqrsvwxyz";

size_t hashSize(HashAlgo a) {
  switch (a) {
  case HashAlgo::MD5: return 16;
  case HashAlgo::SHA1: return 20;
  case HashAlgo::SHA256: return 32;
  case HashAlgo::SHA512: return 64;
  }
  return 0;
}

std::string_view algoName(HashAlgo a) {
  switch (a) {
  case HashAlgo::MD5: return "md5";
  case HashAlgo::SHA1: return "sha1";
  case HashAlgo::SHA256: return "sha256";
  case HashAlgo::SHA512: return "sha512";
  }
  return "?";
}

composite::Maybe<HashAlgo> parseHashAlgo(std::string_view s) {
  if (s == "md5") return HashAlgo::MD5;
  if (s == "sha1") return HashAlgo::SHA1;
  if (s == "sha256") return HashAlgo::SHA256;
  if (s == "sha512") return HashAlgo::SHA512;
  return nullptr;
}

// The digests are hollowed out to MLIR, built into NixStore by lib/CMakeLists.txt; a context is plain state in HashSink::impl.
// SHA-512: lowered/nixstore/Sha512.mlir (the compression, update's buffering, final's padding; h[8], buf[128], bufLen,
// totalLen).  MD5 and SHA-1: Md5.mlir, Sha1.mlir (the same pattern: 112-byte contexts, h words @0, buf[64] @32, bufLen @96,
// totalLen @104).  SHA-256, where the hashing of a run goes (store paths, derivations, NARs): Sha256.mlir, the rounds of a
// block the CPU's SHA-2 instructions where it has them (Sha256Arm64.mlir, Sha256X86.mlir), else portable; 176 bytes,
// 16-aligned, h[8] @0, bufLen @32, totalLen @40, buf[128] @48.
=======
>>>>>>> 5114b727d49412cbe0908781c2b22360541a1f7d
||||||| 1b96b68
const char nix32Chars[33] = "0123456789abcdfghijklmnpqrsvwxyz";

size_t hashSize(HashAlgo a) {
  switch (a) {
  case HashAlgo::MD5: return 16;
  case HashAlgo::SHA1: return 20;
  case HashAlgo::SHA256: return 32;
  case HashAlgo::SHA512: return 64;
  }
  return 0;
}

std::string_view algoName(HashAlgo a) {
  switch (a) {
  case HashAlgo::MD5: return "md5";
  case HashAlgo::SHA1: return "sha1";
  case HashAlgo::SHA256: return "sha256";
  case HashAlgo::SHA512: return "sha512";
  }
  return "?";
}

composite::Maybe<HashAlgo> parseHashAlgo(std::string_view s) {
  if (s == "md5") return HashAlgo::MD5;
  if (s == "sha1") return HashAlgo::SHA1;
  if (s == "sha256") return HashAlgo::SHA256;
  if (s == "sha512") return HashAlgo::SHA512;
  return nullptr;
}

// The digests are hollowed out to MLIR, built into NixStore by lib/CMakeLists.txt; a context is plain state in HashSink::impl.
// SHA-512: lowered/nixstore/Sha512.mlir (the compression, update's buffering, final's padding; h[8], buf[128], bufLen,
// totalLen).  MD5 and SHA-1: Md5.mlir, Sha1.mlir (the same pattern: 112-byte contexts, h words @0, buf[64] @32, bufLen @96,
// totalLen @104).  SHA-256, where the hashing of a run goes (store paths, derivations, NARs): Sha256.mlir, the rounds of a
// block the CPU's SHA-2 instructions where it has them (Sha256Arm64.mlir, Sha256X86.mlir), else portable; 176 bytes,
// 16-aligned, h[8] @0, bufLen @32, totalLen @40, buf[128] @48.
=======
>>>>>>> 9dafbf31a29ff8041c7cd027ebb48f808120f26f
extern "C" {
<<<<<<< HEAD
<<<<<<< HEAD
void mlnix_md5_init(void *ctx);
void mlnix_md5_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_md5_final(void *ctx, uint8_t *out);
void mlnix_sha1_init(void *ctx);
void mlnix_sha1_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_sha1_final(void *ctx, uint8_t *out);
void mlnix_sha256_init(void *ctx);
void mlnix_sha256_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_sha256_final(void *ctx, uint8_t *out);
void mlnix_sha512_init(void *ctx);
void mlnix_sha512_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_sha512_final(void *ctx, uint8_t *out);
}

constexpr size_t md5CtxSize = 112, sha1CtxSize = 112, sha512CtxSize = 208;
#if defined(MLNIX_SHA256_OPENSSL)
// x86_64 with libcrypto (lib/CMakeLists.txt): a CPU without SHA-NI runs the portable rounds, at about half the rate of
// OpenSSL's AVX2 code (230 against 485 MB/s on a Skylake), so there the library stays.
static void mlnix_sha256_init(void *c) { SHA256_Init((SHA256_CTX *)c); }
static void mlnix_sha256_update(void *c, const uint8_t *p, size_t n) { SHA256_Update((SHA256_CTX *)c, p, n); }
static void mlnix_sha256_final(void *c, uint8_t *out) { SHA256_Final(out, (SHA256_CTX *)c); }
constexpr size_t sha256CtxSize = sizeof(SHA256_CTX);
#else
extern "C" {
void mlnix_sha256_init(void *ctx);
void mlnix_sha256_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_sha256_final(void *ctx, uint8_t *out);
}
constexpr size_t sha256CtxSize = 176;
#endif

static_assert(md5CtxSize <= sizeof(HashSink::impl) && sha1CtxSize <= sizeof(HashSink::impl) &&
                  sha256CtxSize <= sizeof(HashSink::impl) && sha512CtxSize <= sizeof(HashSink::impl),
              "a hash context fits in its sink");
||||||| 1b96b68
void mlnix_md5_init(void *ctx);
void mlnix_md5_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_md5_final(void *ctx, uint8_t *out);
void mlnix_sha1_init(void *ctx);
void mlnix_sha1_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_sha1_final(void *ctx, uint8_t *out);
void mlnix_sha512_init(void *ctx);
void mlnix_sha512_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_sha512_final(void *ctx, uint8_t *out);
}
constexpr size_t md5CtxSize = 112, sha1CtxSize = 112, sha512CtxSize = 208;
#if defined(MLNIX_SHA256_OPENSSL)
// x86_64 with libcrypto (lib/CMakeLists.txt): a CPU without SHA-NI runs the portable rounds, at about half the rate of
// OpenSSL's AVX2 code (230 against 485 MB/s on a Skylake), so there the library stays.
static void mlnix_sha256_init(void *c) { SHA256_Init((SHA256_CTX *)c); }
static void mlnix_sha256_update(void *c, const uint8_t *p, size_t n) { SHA256_Update((SHA256_CTX *)c, p, n); }
static void mlnix_sha256_final(void *c, uint8_t *out) { SHA256_Final(out, (SHA256_CTX *)c); }
constexpr size_t sha256CtxSize = sizeof(SHA256_CTX);
#else
extern "C" {
void mlnix_sha256_init(void *ctx);
void mlnix_sha256_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_sha256_final(void *ctx, uint8_t *out);
}
constexpr size_t sha256CtxSize = 176;
#endif

static_assert(md5CtxSize <= sizeof(HashSink::impl) && sha1CtxSize <= sizeof(HashSink::impl) &&
                  sha256CtxSize <= sizeof(HashSink::impl) && sha512CtxSize <= sizeof(HashSink::impl),
              "a hash context fits in its sink");
static_assert(alignof(HashSink) >= 16 && offsetof(HashSink, impl) % 16 == 0, "Sha256.mlir reads the state as two aligned vectors");

<<<<<<< HEAD
HashSink::HashSink(HashAlgo a) : algo(a) {
  switch (a) {
  case HashAlgo::MD5: mlnix_md5_init(impl); break;
  case HashAlgo::SHA1: mlnix_sha1_init(impl); break;
  case HashAlgo::SHA256: mlnix_sha256_init(impl); break;
  case HashAlgo::SHA512: mlnix_sha512_init(impl); break;
  }
||||||| 1b96b68
void mlnix_md5_init(void *ctx);
void mlnix_md5_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_md5_final(void *ctx, uint8_t *out);
void mlnix_sha1_init(void *ctx);
void mlnix_sha1_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_sha1_final(void *ctx, uint8_t *out);
void mlnix_sha512_init(void *ctx);
void mlnix_sha512_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_sha512_final(void *ctx, uint8_t *out);
}
constexpr size_t md5CtxSize = 112, sha1CtxSize = 112, sha512CtxSize = 208;
#if defined(MLNIX_SHA256_OPENSSL)
// x86_64 with libcrypto (lib/CMakeLists.txt): a CPU without SHA-NI runs the portable rounds, at about half the rate of
// OpenSSL's AVX2 code (230 against 485 MB/s on a Skylake), so there the library stays.
static void mlnix_sha256_init(void *c) { SHA256_Init((SHA256_CTX *)c); }
static void mlnix_sha256_update(void *c, const uint8_t *p, size_t n) { SHA256_Update((SHA256_CTX *)c, p, n); }
static void mlnix_sha256_final(void *c, uint8_t *out) { SHA256_Final(out, (SHA256_CTX *)c); }
constexpr size_t sha256CtxSize = sizeof(SHA256_CTX);
#else
||||||| fc2924b
HashSink::HashSink(HashAlgo a) : algo(a) {
  switch (a) {
  case HashAlgo::MD5: mlnix_md5_init(impl); break;
  case HashAlgo::SHA1: mlnix_sha1_init(impl); break;
  case HashAlgo::SHA256: mlnix_sha256_init(impl); break;
  case HashAlgo::SHA512: mlnix_sha512_init(impl); break;
  }
}

HashSink::~HashSink() = default;

void HashSink::update(std::string_view data) {
  total += data.size();
  llvm::ArrayRef<uint8_t> a((const uint8_t *)data.data(), data.size());
  switch (algo) {
  case HashAlgo::MD5: mlnix_md5_update(impl, a.data(), a.size()); break;
  case HashAlgo::SHA1: mlnix_sha1_update(impl, a.data(), a.size()); break;
  case HashAlgo::SHA256: mlnix_sha256_update(impl, a.data(), a.size()); break;
  case HashAlgo::SHA512: mlnix_sha512_update(impl, a.data(), a.size()); break;
  }
}

Hash HashSink::finish() {
  Hash h;
  h.algo = algo;
  switch (algo) {
  case HashAlgo::MD5: mlnix_md5_final(impl, h.bytes); break;
  case HashAlgo::SHA1: mlnix_sha1_final(impl, h.bytes); break;
  case HashAlgo::SHA256: mlnix_sha256_final(impl, h.bytes); break;
  case HashAlgo::SHA512: mlnix_sha512_final(impl, h.bytes); break;
  }
  return h;
}

Hash hashString(HashAlgo a, std::string_view s) {
  HashSink sink(a);
  sink.update(s);
  return sink.finish();
}

Hash hashFile(HashAlgo a, std::string_view path) {
  HashSink sink(a);
  nixsys::CStr file(path);
  nixprefetch::note('F', file);
  int fd = open(file, O_RDONLY | O_CLOEXEC);
  if (fd < 0) throw Error(composite::cat("opening file '", path, "': ", strerror(errno)));
  char buf[65536];
  while (true) {
    ssize_t n = read(fd, buf, sizeof buf);
    if (n < 0) { close(fd); throw Error(composite::cat("reading file '", path, "'")); }
    if (n == 0) break;
    sink.update(std::string_view(buf, n));
  }
  close(fd);
  return sink.finish();
}

// The byte encoders are hollowed out to the TrikeShed dialect: lowered/nixstore/Encoders.mlir, built into NixStore by
// lib/CMakeLists.txt.  The bridges only size the Text and call the compiled entries; the encoding algebra (series /
// at / alpha / drain over the byte series) is in the .mlir.  The entries write into the Text's own buffer, so the
// output is built where it is appended, as before.
=======
// Each digest's entries, in HashAlgo's order.
static const struct Digest {
  void (*init)(void *);
  void (*update)(void *, const uint8_t *, size_t);
  void (*final)(void *, uint8_t *);
} digests[] = {{mlnix_md5_init, mlnix_md5_update, mlnix_md5_final}, {mlnix_sha1_init, mlnix_sha1_update, mlnix_sha1_final},
               {mlnix_sha256_init, mlnix_sha256_update, mlnix_sha256_final}, {mlnix_sha512_init, mlnix_sha512_update, mlnix_sha512_final}};

HashSink::HashSink(HashAlgo a) : algo(a) { digests[int(a)].init(impl); }

HashSink::~HashSink() = default;

void HashSink::update(std::string_view data) {
  total += data.size();
  digests[int(algo)].update(impl, (const uint8_t *)data.data(), data.size());
}

Hash HashSink::finish() {
  Hash h;
  h.algo = algo;
  digests[int(algo)].final(impl, h.bytes);
  return h;
}

Hash hashString(HashAlgo a, std::string_view s) {
  HashSink sink(a);
  sink.update(s);
  return sink.finish();
}

Hash hashFile(HashAlgo a, std::string_view path) {
  HashSink sink(a);
  readChunks(path, [&](auto b) { sink.update(b); });
  return sink.finish();
}

// The byte encoders are hollowed out to the TrikeShed dialect: lowered/nixstore/Encoders.mlir, built into NixStore by
// lib/CMakeLists.txt.  The bridges only size the Text and call the compiled entries; the encoding algebra (series /
// at / alpha / drain over the byte series) is in the .mlir.  The entries write into the Text's own buffer, so the
// output is built where it is appended, as before.
>>>>>>> c13b7d4c4475f3d8b498b9b4d4293a5e3ab11d6a
extern "C" {
void mlnix_sha256_init(void *ctx);
void mlnix_sha256_update(void *ctx, const uint8_t *p, size_t n);
void mlnix_sha256_final(void *ctx, uint8_t *out);
}
constexpr size_t sha256CtxSize = 176;
#endif

<<<<<<< HEAD
static_assert(md5CtxSize <= sizeof(HashSink::impl) && sha1CtxSize <= sizeof(HashSink::impl) &&
                  sha256CtxSize <= sizeof(HashSink::impl) && sha512CtxSize <= sizeof(HashSink::impl),
              "a hash context fits in its sink");
static_assert(alignof(HashSink) >= 16 && offsetof(HashSink, impl) % 16 == 0, "Sha256.mlir reads the state as two aligned vectors");
||||||| fc2924b
void appendBase16(composite::Text &out, const uint8_t *d, size_t n) {
  if (!n) return;
  size_t at = out.size();
  out.resize(at + n * 2);
  mlnix_base16_encode(d, n, out.begin() + at);
}
=======
void appendBase16(composite::Text &out, const uint8_t *d, size_t n) {
  composite::writeAt(out, out.size(), 2 * n, [&](char *p, size_t) { return mlnix_base16_encode(d, n, p); });
}
>>>>>>> c13b7d4c4475f3d8b498b9b4d4293a5e3ab11d6a

<<<<<<< HEAD
HashSink::HashSink(HashAlgo a) : algo(a) {
  switch (a) {
  case HashAlgo::MD5: mlnix_md5_init(impl); break;
  case HashAlgo::SHA1: mlnix_sha1_init(impl); break;
  case HashAlgo::SHA256: mlnix_sha256_init(impl); break;
  case HashAlgo::SHA512: mlnix_sha512_init(impl); break;
  }
=======
const char *nixstore_ts_algoname(int64_t algo);
int64_t nixstore_ts_algoof(const char *p, int64_t n);
void nixstore_hs_init(HashSink *s);
void nixstore_hs_update(HashSink *s, const char *p, int64_t n);
void nixstore_hs_finish(HashSink *s, Hash *h);
void nixstore_ts_hashstring(int64_t algo, const char *p, int64_t n, Hash *h);
int64_t nixstore_ts_hashfile(int64_t algo, const char *path, int64_t n, Hash *h, composite::Text *err);
void nixstore_ts_hashtext(const Hash *h, int64_t format, int64_t includeAlgo, composite::Text *out);
int64_t nixstore_ts_hashparse(const char *p, int64_t n, int64_t known, Hash *h, composite::Text *err);
int64_t nixstore_ts_hashparse0(const char *p, int64_t n, int64_t known, Hash *h, composite::Text *warning, composite::Text *err);
void nixstore_ts_compress(const uint8_t *in, int64_t n, int64_t newSize, uint8_t *out);
>>>>>>> 9dafbf31a29ff8041c7cd027ebb48f808120f26f
||||||| fc2924b
void appendNix32(composite::Text &out, const uint8_t *d, size_t n) {
  if (!n) return;
  size_t at = out.size();
  out.resize(at + (n * 8 + 4) / 5); // ceil(8n/5), the old (8n-1)/5+1 for n > 0
  mlnix_nix32_encode(d, n, out.begin() + at);
}

composite::Text base64Encode(std::string_view s) {
  composite::Text res;
  size_t n = s.size();
  if (!n) return res;
  res.resize(((n + 2) / 3) * 4);
  mlnix_base64_encode(s.data(), n, res.begin());
  return res;
}

composite::Text Hash::to_string(HashFormat f, bool includeAlgo) const {
  composite::Text s;
  if (f == HashFormat::SRI || includeAlgo) {
    s += algoName(algo);
    s += f == HashFormat::SRI ? '-' : ':';
  }
  switch (f) {
  case HashFormat::Base16: appendBase16(s, bytes, size()); break;
  case HashFormat::Nix32: appendNix32(s, bytes, size()); break;
  case HashFormat::Base64:
  case HashFormat::SRI:
    s += base64Encode(std::string_view((const char *)bytes, size()));
    break;
  }
  return s;
=======
void appendNix32(composite::Text &out, const uint8_t *d, size_t n) { // ceil(8n/5) chars
  composite::writeAt(out, out.size(), (n * 8 + 4) / 5, [&](char *p, size_t) { return mlnix_nix32_encode(d, n, p); });
}

composite::Text base64Encode(std::string_view s) {
  return composite::written((s.size() + 2) / 3 * 4, [&](char *p, size_t) { return mlnix_base64_encode(s.data(), s.size(), p); });
}

composite::Text Hash::to_string(HashFormat f, bool includeAlgo) const {
  composite::Text s;
  if (f == HashFormat::SRI || includeAlgo) s.put(algoName(algo)).put(f == HashFormat::SRI ? '-' : ':');
  if (f == HashFormat::Base16) appendBase16(s, bytes, size());
  else if (f == HashFormat::Nix32) appendNix32(s, bytes, size());
  else s += base64Encode(std::string_view((const char *)bytes, size())); // Base64, SRI
  return s;
>>>>>>> c13b7d4c4475f3d8b498b9b4d4293a5e3ab11d6a
}
static_assert(sizeof(Hash) == 68 && __builtin_offsetof(Hash, bytes) == 4 && sizeof(HashSink) == 352 && alignof(HashSink) >= 16 &&
                  __builtin_offsetof(HashSink, impl) == 16 && __builtin_offsetof(HashSink, total) == 336,
              "HashOps.mlir's Hash and HashSink: a digest's context (208 bytes at most; SHA-256's is read as two aligned vectors) lies in impl");

<<<<<<< HEAD
std::string_view algoName(HashAlgo a) { return nixstore_ts_algoname(int64_t(a)); }
composite::Maybe<HashAlgo> parseHashAlgo(std::string_view s) { int64_t a = nixstore_ts_algoof(s.data(), s.size()); return a < 0 ? composite::Maybe<HashAlgo>() : composite::Maybe<HashAlgo>(HashAlgo(a)); }
HashSink::HashSink(HashAlgo a) : algo(a) { nixstore_hs_init(this); }
HashSink::~HashSink() = default;
void HashSink::update(std::string_view data) { nixstore_hs_update(this, data.data(), data.size()); }
Hash HashSink::finish() { Hash h; nixstore_hs_finish(this, &h); return h; }
Hash hashString(HashAlgo a, std::string_view s) { Hash h; nixstore_ts_hashstring(int64_t(a), s.data(), s.size(), &h); return h; }
Hash hashFile(HashAlgo a, std::string_view path) { Hash h; composite::Text e; if (nixstore_ts_hashfile(int64_t(a), nixsys::CStr(path), path.size(), &h, &e)) throw Error(e); return h; }
composite::Text Hash::to_string(HashFormat f, bool includeAlgo) const { composite::Text s; nixstore_ts_hashtext(this, int64_t(f), includeAlgo, &s); return s; }
Hash parseHash(std::string_view s, composite::Maybe<HashAlgo> algo) { Hash h; composite::Text e; if (nixstore_ts_hashparse(s.data(), s.size(), algo ? int64_t(*algo) : -1, &h, &e)) throw Error(e); return h; }
Hash parseHashAllowEmpty(std::string_view s, composite::Maybe<HashAlgo> algo, composite::Text *warning) { Hash h; composite::Text e; if (nixstore_ts_hashparse0(s.data(), s.size(), algo ? int64_t(*algo) : -1, &h, warning, &e)) throw Error(e); return h; }
Hash compressHash(const Hash &h, size_t newSize) { Hash r; r.algo = h.algo; nixstore_ts_compress(h.bytes, int64_t(h.size()), int64_t(newSize), r.bytes); return r; }
||||||| fc2924b
// Hash::operator== is hollowed out to MLIR: lowered/nixstore/HashEq.mlir, built into NixStore by lib/CMakeLists.txt.
bool Hash::operator<(const Hash &o) const {
  if (algo != o.algo) return algo < o.algo;
  return memcmp(bytes, o.bytes, size()) < 0;
}

// parseRest and parseHash are lowered/nixstore/HashParse.mlir (the prefixes, the type checks, the length dispatch and the
// digest).  The bridge sizes the scratch for the base64 decoder and throws the error wording: the code and the algorithm
// come back from the entry (info[0] = algorithm, info[1] = the colon's index for an unknown algorithm name).
extern "C" int64_t nixstore_ts_parsehash(const char *p, int64_t n, int64_t known, uint8_t *out, uint8_t *scratch,
                                         int64_t *info);
Hash parseHash(std::string_view s, composite::Maybe<HashAlgo> algo) {
  Hash h;
  composite::Text scratch;
  scratch.resize(s.size());
  int64_t info[3] = {0, 0, 0};
  int64_t known = !algo ? -1 : int64_t(*algo);
  int64_t code = nixstore_ts_parsehash(s.data(), int64_t(s.size()), known, h.bytes, (uint8_t *)scratch.begin(), info);
  std::string_view orig = s;
  switch (code) {
  case 0: h.algo = HashAlgo(info[0]); return h;
  case 1: throw Error(composite::cat("unknown hash algorithm '", s.substr(0, size_t(info[1])), "', expect 'blake3', 'md5', 'sha1', 'sha256', or 'sha512'"));
  case 2: throw Error(composite::cat("hash '", orig, "' should have type '", algoName(*algo), "'"));
  case 3: throw Error(composite::cat("hash '", orig, "' does not include a type, nor is the type otherwise known from context"));
  case 4: throw Error(composite::cat("hash '", orig, "' has wrong length for hash algorithm '", algoName(HashAlgo(info[0])), "'"));
  case 5: throw Error(composite::cat("invalid base-16 hash '", orig, "'"));
  case 6: throw Error(composite::cat("invalid nix32 hash '", orig, "'"));
  default: throw Error(composite::cat("invalid SRI hash '", orig, "'"));
  }
}

Hash parseHashAllowEmpty(std::string_view s, composite::Maybe<HashAlgo> algo, composite::Text *warning) {
  if (s.empty()) {
    if (!algo) throw Error("empty hash requires explicit hash algorithm");
    Hash h;
    h.algo = *algo;
    if (warning) *warning = composite::cat("found empty hash, assuming '", h.to_string(HashFormat::SRI, true), "'");
    return h;
  }
  return parseHash(s, algo);
}

// compressHash is lowered/nixstore/HashParse.mlir's nixstore_ts_compress (the XOR fold; r.bytes is zeroed there).
extern "C" void nixstore_ts_compress(const uint8_t *in, int64_t n, int64_t newSize, uint8_t *out);
Hash compressHash(const Hash &h, size_t newSize) {
  Hash r;
  r.algo = h.algo;
  nixstore_ts_compress(h.bytes, int64_t(h.size()), int64_t(newSize), r.bytes);
  return r;
}
=======
// Hash::operator== is hollowed out to MLIR: lowered/nixstore/HashEq.mlir, built into NixStore by lib/CMakeLists.txt.
bool Hash::operator<(const Hash &o) const {
  if (algo != o.algo) return algo < o.algo;
  return memcmp(bytes, o.bytes, size()) < 0;
}

// parseRest and parseHash are lowered/nixstore/HashParse.mlir (the prefixes, the type checks, the length dispatch and the
// digest).  The bridge sizes the scratch for the base64 decoder and throws the error wording: the code and the algorithm
// come back from the entry (info[0] = algorithm, info[1] = the colon's index for an unknown algorithm name).
extern "C" int64_t nixstore_ts_parsehash(const char *p, int64_t n, int64_t known, uint8_t *out, uint8_t *scratch,
                                         int64_t *info);
Hash parseHash(std::string_view s, composite::Maybe<HashAlgo> algo) {
  Hash h;
  composite::Text scratch;
  scratch.resize(s.size());
  int64_t info[3] = {0, 0, 0};
  int64_t known = !algo ? -1 : int64_t(*algo);
  int64_t code = nixstore_ts_parsehash(s.data(), int64_t(s.size()), known, h.bytes, (uint8_t *)scratch.begin(), info);
  // Nix's messages name the digest after its `algo:` or `algo-` prefix, and a digest that does not decode to the
  // algorithm's size says what it did decode to (info[2], base64's count: 0 when a character is not base64; base-16 and
  // nix32 none: parseLowLevel drops the decoder's error and reports the empty result)
  size_t colon = s.find(':'), dash = s.find('-'), want = hashSize(HashAlgo(info[0]));
  std::string_view rest = s.substr(colon != composite::npos ? colon + 1 : dash != composite::npos && code >= 4 ? dash + 1 : 0);
  auto invalid = [&](const char *enc, int64_t got) { return Error(composite::cat("invalid ", enc, " hash '", rest, "', length ", got, " != expected length ", want)); };
  switch (code) {
  case 0: h.algo = HashAlgo(info[0]); return h;
  case 1: throw Error(composite::cat("unknown hash algorithm '", s.substr(0, size_t(info[1])), "', expect 'blake3', 'md5', 'sha1', 'sha256', or 'sha512'"));
  case 2: throw Error(composite::cat("hash '", s, "' should have type '", algoName(*algo), "'"));
  case 3: throw Error(composite::cat("hash '", s, "' does not include a type, nor is the type otherwise known from context"));
  case 4:
    if (rest.size() == (4 * want / 3 + 3) / 4 * 4) throw invalid("Base64", info[2]); // its length is base64's
    throw Error(composite::cat("hash '", rest, "' has wrong length for hash algorithm '", algoName(HashAlgo(info[0])), "'"));
  case 5: throw invalid("base16", 0);
  case 6: throw invalid("nix32", 0);
  default: throw invalid("SRI", info[2]);
  }
}

Hash parseHashAllowEmpty(std::string_view s, composite::Maybe<HashAlgo> algo, composite::Text *warning) {
  if (s.empty()) {
    if (!algo) throw Error("empty hash requires explicit hash algorithm");
    Hash h;
    h.algo = *algo;
    if (warning) *warning = composite::cat("found empty hash, assuming '", h.to_string(HashFormat::SRI, true), "'");
    return h;
  }
  return parseHash(s, algo);
}

// compressHash is lowered/nixstore/HashParse.mlir's nixstore_ts_compress (the XOR fold; r.bytes is zeroed there).
extern "C" void nixstore_ts_compress(const uint8_t *in, int64_t n, int64_t newSize, uint8_t *out);
Hash compressHash(const Hash &h, size_t newSize) {
  Hash r;
  r.algo = h.algo;
  nixstore_ts_compress(h.bytes, int64_t(h.size()), int64_t(newSize), r.bytes);
  return r;
}
>>>>>>> c13b7d4c4475f3d8b498b9b4d4293a5e3ab11d6a

} // namespace nixstore
=======
const char *nixstore_ts_algoname(int64_t algo);
int64_t nixstore_ts_algoof(const char *p, int64_t n);
void nixstore_hs_init(HashSink *s);
void nixstore_hs_update(HashSink *s, const char *p, int64_t n);
void nixstore_hs_finish(HashSink *s, Hash *h);
void nixstore_ts_hashstring(int64_t algo, const char *p, int64_t n, Hash *h);
int64_t nixstore_ts_hashfile(int64_t algo, const char *path, int64_t n, Hash *h, composite::Text *err);
void nixstore_ts_hashtext(const Hash *h, int64_t format, int64_t includeAlgo, composite::Text *out);
int64_t nixstore_ts_hashparse(const char *p, int64_t n, int64_t known, Hash *h, composite::Text *err);
int64_t nixstore_ts_hashparse0(const char *p, int64_t n, int64_t known, Hash *h, composite::Text *warning, composite::Text *err);
void nixstore_ts_compress(const uint8_t *in, int64_t n, int64_t newSize, uint8_t *out);
}
static_assert(sizeof(Hash) == 68 && __builtin_offsetof(Hash, bytes) == 4 && sizeof(HashSink) == 352 && alignof(HashSink) >= 16 &&
                  __builtin_offsetof(HashSink, impl) == 16 && __builtin_offsetof(HashSink, total) == 336,
              "HashOps.mlir's Hash and HashSink: a digest's context (208 bytes at most; SHA-256's is read as two aligned vectors) lies in impl");

std::string_view algoName(HashAlgo a) { return nixstore_ts_algoname(int64_t(a)); }
composite::Maybe<HashAlgo> parseHashAlgo(std::string_view s) { int64_t a = nixstore_ts_algoof(s.data(), s.size()); return a < 0 ? composite::Maybe<HashAlgo>() : composite::Maybe<HashAlgo>(HashAlgo(a)); }
HashSink::HashSink(HashAlgo a) : algo(a) { nixstore_hs_init(this); }
HashSink::~HashSink() = default;
void HashSink::update(std::string_view data) { nixstore_hs_update(this, data.data(), data.size()); }
Hash HashSink::finish() { Hash h; nixstore_hs_finish(this, &h); return h; }
Hash hashString(HashAlgo a, std::string_view s) { Hash h; nixstore_ts_hashstring(int64_t(a), s.data(), s.size(), &h); return h; }
Hash hashFile(HashAlgo a, std::string_view path) { Hash h; composite::Text e; if (nixstore_ts_hashfile(int64_t(a), nixsys::CStr(path), path.size(), &h, &e)) throw Error(e); return h; }
composite::Text Hash::to_string(HashFormat f, bool includeAlgo) const { composite::Text s; nixstore_ts_hashtext(this, int64_t(f), includeAlgo, &s); return s; }
Hash parseHash(std::string_view s, composite::Maybe<HashAlgo> algo) { Hash h; composite::Text e; if (nixstore_ts_hashparse(s.data(), s.size(), algo ? int64_t(*algo) : -1, &h, &e)) throw Error(e); return h; }
Hash parseHashAllowEmpty(std::string_view s, composite::Maybe<HashAlgo> algo, composite::Text *warning) { Hash h; composite::Text e; if (nixstore_ts_hashparse0(s.data(), s.size(), algo ? int64_t(*algo) : -1, &h, warning, &e)) throw Error(e); return h; }
Hash compressHash(const Hash &h, size_t newSize) { Hash r; r.algo = h.algo; nixstore_ts_compress(h.bytes, int64_t(h.size()), int64_t(newSize), r.bytes); return r; }

} // namespace nixstore
>>>>>>> 5114b727d49412cbe0908781c2b22360541a1f7d

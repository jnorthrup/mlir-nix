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

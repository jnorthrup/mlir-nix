#include "Nix/Os.h"
#include "Nix/Prefetch.h"
#include "Nix/Store.h"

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

namespace nixstore {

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

extern "C" {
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

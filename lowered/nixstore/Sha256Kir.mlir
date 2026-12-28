// A HashSink's SHA-256 (lowered/nixstore/HashOps.mlir calls nixstore_s256_*) in Kotlin: TrikeShed's class Sha256, whose kir is
// lowered/kir/Sha256Pure.mlir.  The build puts the two in one module (lib/CMakeLists.txt, MLNIX_SHA256=kir), --kir-to-std
// lowers the Kotlin beside these functions, and these three are all that the object has to show.  So the store paths that
// this mlnix names are hashed by Kotlin that mlnix-opt compiled.
//
// The context (HashSink::impl) is the address of the Sha256.  It and its three arrays are made by init and given back by
// final, with the digest; the rounds make nothing.  A ByteArray is lowered/kir/CcekRuntime.mlir's: its class id, i32 length at
// 4, its bytes from 8.

// the Kotlin that is called from here, under names of this file's own
kir.func @"nixstore.s256_open()" () -> !kir.type<"borg.trikeshed.job.Sha256"> {
  %s = kir.call "borg.trikeshed.job.Sha256.<init>()"() : () -> !kir.type<"borg.trikeshed.job.Sha256">
  kir.return %s : !kir.type<"borg.trikeshed.job.Sha256">
}
kir.func @"nixstore.s256_take()" (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {
^bb0(%s: !kir.type<"borg.trikeshed.job.Sha256">, %bytes: !kir.type<"kotlin.ByteArray">, %n: !kir.type<"kotlin.Int">):
  %zero = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
  %same = kir.call "borg.trikeshed.job.Sha256.update(kotlin.ByteArray,kotlin.Int,kotlin.Int)"(%s, %bytes, %zero, %n) : (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"borg.trikeshed.job.Sha256">
  %unit = kir.const unit -> !kir.type<"kotlin.Unit">
  kir.return %unit : !kir.type<"kotlin.Unit">
}
kir.func @"nixstore.s256_digest()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {
^bb0(%s: !kir.type<"borg.trikeshed.job.Sha256">):
  %d = kir.call "borg.trikeshed.job.Sha256.digest()"(%s) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray">
  kir.return %d : !kir.type<"kotlin.ByteArray">
}
kir.func @"nixstore.s256_h()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {
^bb0(%s: !kir.type<"borg.trikeshed.job.Sha256">):
  %a = kir.call "borg.trikeshed.job.Sha256.<get-h>()"(%s) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray">
  kir.return %a : !kir.type<"kotlin.IntArray">
}
kir.func @"nixstore.s256_w()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {
^bb0(%s: !kir.type<"borg.trikeshed.job.Sha256">):
  %a = kir.call "borg.trikeshed.job.Sha256.<get-w>()"(%s) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray">
  kir.return %a : !kir.type<"kotlin.IntArray">
}
kir.func @"nixstore.s256_block()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {
^bb0(%s: !kir.type<"borg.trikeshed.job.Sha256">):
  %a = kir.call "borg.trikeshed.job.Sha256.<get-block>()"(%s) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray">
  kir.return %a : !kir.type<"kotlin.ByteArray">
}
func.func private @s256_open() -> !llvm.ptr
func.func private @s256_take(!llvm.ptr, !llvm.ptr, i32)
func.func private @s256_digest(!llvm.ptr) -> !llvm.ptr
func.func private @s256_h(!llvm.ptr) -> !llvm.ptr
func.func private @s256_w(!llvm.ptr) -> !llvm.ptr
func.func private @s256_block(!llvm.ptr) -> !llvm.ptr
func.func private @free(!llvm.ptr)

func.func @nixstore_s256_init(%ctx: !llvm.ptr) {
  %s = func.call @s256_open() : () -> !llvm.ptr
  llvm.store %s, %ctx : !llvm.ptr, !llvm.ptr
  return
}

// the n bytes at p, a page at a time in a ByteArray of this frame
func.func @nixstore_s256_update(%ctx: !llvm.ptr, %p: !llvm.ptr, %n: i64) {
  %id = arith.constant 1073742624 : i32
  %page = arith.constant 4096 : i64
  %page32 = arith.constant 4096 : i32
  %room = arith.constant 513 : i64
  %c0 = arith.constant 0 : i64
  %s = llvm.load %ctx : !llvm.ptr -> !llvm.ptr
  %bytes = llvm.alloca %room x i64 : (i64) -> !llvm.ptr
  %lp = llvm.getelementptr %bytes[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %first = llvm.getelementptr %bytes[8] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %id, %bytes : i32, !llvm.ptr
  llvm.store %page32, %lp : i32, !llvm.ptr
  scf.for %i = %c0 to %n step %page : i64 {
    %rest = arith.subi %n, %i : i64
    %k = arith.minsi %rest, %page : i64
    %k32 = arith.trunci %k : i64 to i32
    %from = llvm.getelementptr %p[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    "llvm.intr.memcpy"(%first, %from, %k) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
    func.call @s256_take(%s, %bytes, %k32) : (!llvm.ptr, !llvm.ptr, i32) -> ()
  }
  return
}

func.func @nixstore_s256_final(%ctx: !llvm.ptr, %out: !llvm.ptr) {
  %c32 = arith.constant 32 : i64
  %s = llvm.load %ctx : !llvm.ptr -> !llvm.ptr
  %d = func.call @s256_digest(%s) : (!llvm.ptr) -> !llvm.ptr
  %first = llvm.getelementptr %d[8] : (!llvm.ptr) -> !llvm.ptr, i8
  "llvm.intr.memcpy"(%out, %first, %c32) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
  %h = func.call @s256_h(%s) : (!llvm.ptr) -> !llvm.ptr
  %w = func.call @s256_w(%s) : (!llvm.ptr) -> !llvm.ptr
  %block = func.call @s256_block(%s) : (!llvm.ptr) -> !llvm.ptr
  func.call @free(%d) : (!llvm.ptr) -> ()
  func.call @free(%h) : (!llvm.ptr) -> ()
  func.call @free(%w) : (!llvm.ptr) -> ()
  func.call @free(%block) : (!llvm.ptr) -> ()
  func.call @free(%s) : (!llvm.ptr) -> ()
  return
}

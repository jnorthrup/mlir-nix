// TomlError.mlir's error path reads no byte outside its buffers (docs/GAPS.md B71).  The module keeps a copy of the text
// at the start of its own arena (a memref.alloc, malloc), and te_take read the byte before a line that begins the text:
// arena[-1], almost always a harmless byte of the heap and a bus error when the arena began a mapping (1 run in ~300 of
// a TOML probe on the Mac; every run under Guard Malloc).  This module defines malloc and free for the lowered module it
// is linked with: every allocation is the start of a page whose predecessor is PROT_NONE, and nothing is freed, so any
// read before a buffer faults.  An error on the first line, within 30 bytes of its start, is the case.
//
// RUN: mlir-translate --mlir-to-llvmir %s | llvm-link - build/lib/lowered/TomlError.ll -S | lli

llvm.func @getpagesize() -> i32
llvm.func @posix_memalign(!llvm.ptr, i64, i64) -> i32
llvm.func @mprotect(!llvm.ptr, i64, i32) -> i32
llvm.func @nixev_te_error(!llvm.ptr, i64, !llvm.ptr, i64) -> i64

// n bytes at the start of a page after a PROT_NONE page (null when that cannot be had)
llvm.func @malloc(%n: i64) -> !llvm.ptr {
  %c1 = llvm.mlir.constant(1 : i64) : i64
  %none = llvm.mlir.constant(0 : i32) : i32
  %null = llvm.mlir.zero : !llvm.ptr
  %pg32 = llvm.call @getpagesize() : () -> i32
  %pg = llvm.zext %pg32 : i32 to i64
  %pgm1 = llvm.sub %pg, %c1 : i64
  %up = llvm.add %n, %pgm1 : i64
  %zero = llvm.mlir.constant(0 : i64) : i64
  %all = llvm.sub %zero, %pg : i64
  %rounded = llvm.and %up, %all : i64
  %size = llvm.add %rounded, %pg : i64
  %slot = llvm.alloca %c1 x !llvm.ptr : (i64) -> !llvm.ptr
  %rc = llvm.call @posix_memalign(%slot, %pg, %size) : (!llvm.ptr, i64, i64) -> i32
  %base = llvm.load %slot : !llvm.ptr -> !llvm.ptr
  %guard = llvm.call @mprotect(%base, %pg, %none) : (!llvm.ptr, i64, i32) -> i32
  %bad0 = llvm.icmp "ne" %rc, %none : i32
  %bad1 = llvm.icmp "ne" %guard, %none : i32
  %bad = llvm.or %bad0, %bad1 : i1
  %p = llvm.getelementptr %base[%pg] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %r = llvm.select %bad, %null, %p : i1, !llvm.ptr
  llvm.return %r : !llvm.ptr
}
llvm.func @free(%p: !llvm.ptr) {
  llvm.return
}

llvm.mlir.global internal constant @text("mixed-case = valid = False\0A") {addr_space = 0 : i32}

// 0 when the words of the error come back the same for the sizing call and the writing one (and nothing faulted)
llvm.func @main() -> i32 {
  %c0 = llvm.mlir.constant(0 : i64) : i64
  %n = llvm.mlir.constant(27 : i64) : i64
  %cap = llvm.mlir.constant(4096 : i64) : i64
  %ok32 = llvm.mlir.constant(0 : i32) : i32
  %fail = llvm.mlir.constant(1 : i32) : i32
  %null = llvm.mlir.zero : !llvm.ptr
  %text = llvm.call @malloc(%n) : (i64) -> !llvm.ptr
  %src = llvm.mlir.addressof @text : !llvm.ptr
  "llvm.intr.memcpy"(%text, %src, %n) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
  %need = llvm.call @nixev_te_error(%text, %n, %null, %c0) : (!llvm.ptr, i64, !llvm.ptr, i64) -> i64
  %buf = llvm.call @malloc(%cap) : (i64) -> !llvm.ptr
  %got = llvm.call @nixev_te_error(%text, %n, %buf, %cap) : (!llvm.ptr, i64, !llvm.ptr, i64) -> i64
  %some = llvm.icmp "sgt" %got, %c0 : i64
  %same = llvm.icmp "eq" %got, %need : i64
  %ok = llvm.and %some, %same : i1
  %r = llvm.select %ok, %ok32, %fail : i1, i32
  llvm.return %r : i32
}

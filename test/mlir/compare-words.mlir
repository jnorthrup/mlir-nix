// trikeshed.compare of two byte series (unsigned, unit stride): the lowering skips eight bytes at a time while the words
// agree, then walks the bytes.  Views of two buffers at offsets 0 and 3 (the descriptor's offset is part of the address),
// every length 0..40 against every length 0..40 over the same bytes, and every byte position 0..39 of a copy changed up
// and down: each answer against the reference three-way order (the first differing byte, else the shorter is less).
// Prints the count of wrong answers, which must be 0, and how many were compared.
//
// RUN: mlnix-opt %s --trikeshed-lower-cursors | mlir-opt --ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=void -shared-libs=$(ls $(dirname $(which mlir-runner))/../lib/libmlir_c_runner_utils.* | head -1) | FileCheck %s
// CHECK: wrong 0 of 3442

!s = !trikeshed.series<i8>
!m = memref<?xi8, strided<[1], offset: ?>>

func.func private @printI64(i64)
func.func private @printNewline()
func.func private @printString(!llvm.ptr)
llvm.mlir.global internal constant @s_wrong("wrong \00") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_of(" of \00") {addr_space = 0 : i32}

// the reference order of a[af, af + na) and b[bf, bf + nb): the first differing byte decides (unsigned), else the lengths
func.func @ref(%a: memref<48xi8>, %af: index, %na: index, %b: memref<48xi8>, %bf: index, %nb: index) -> i32 {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %m = arith.minui %na, %nb : index
  %r = scf.while (%i = %c0) : (index) -> index {
    %in = arith.cmpi ult, %i, %m : index
    %go = scf.if %in -> i1 {
      %ia = arith.addi %i, %af : index
      %ib = arith.addi %i, %bf : index
      %x = memref.load %a[%ia] : memref<48xi8>
      %y = memref.load %b[%ib] : memref<48xi8>
      %e = arith.cmpi eq, %x, %y : i8
      scf.yield %e : i1
    } else {
      %f = arith.constant false
      scf.yield %f : i1
    }
    scf.condition(%go) %i : index
  } do {
  ^bb0(%i: index):
    %n = arith.addi %i, %c1 : index
    scf.yield %n : index
  }
  %m1 = arith.constant -1 : i32
  %p1 = arith.constant 1 : i32
  %z = arith.constant 0 : i32
  %in = arith.cmpi ult, %r, %m : index
  %res = scf.if %in -> i32 {
    %ia = arith.addi %r, %af : index
    %ib = arith.addi %r, %bf : index
    %x = memref.load %a[%ia] : memref<48xi8>
    %y = memref.load %b[%ib] : memref<48xi8>
    %lt = arith.cmpi ult, %x, %y : i8
    %o = arith.select %lt, %m1, %p1 : i32
    scf.yield %o : i32
  } else {
    %lt = arith.cmpi ult, %na, %nb : index
    %gt = arith.cmpi ugt, %na, %nb : index
    %o1 = arith.select %gt, %p1, %z : i32
    %o = arith.select %lt, %m1, %o1 : i32
    scf.yield %o : i32
  }
  return %res : i32
}

// trikeshed.compare of the same two windows, as views of the buffers (a strided memref cast to a series, as the lowered
// modules view a window)
func.func @cmp(%a: memref<48xi8>, %af: index, %na: index, %b: memref<48xi8>, %bf: index, %nb: index) -> i32 {
  %va = memref.subview %a[%af] [%na] [1] : memref<48xi8> to !m
  %vb = memref.subview %b[%bf] [%nb] [1] : memref<48xi8> to !m
  %ma = builtin.unrealized_conversion_cast %va : !m to !s
  %mb = builtin.unrealized_conversion_cast %vb : !m to !s
  %c = trikeshed.compare %ma, %mb unsigned : !s, !s
  return %c : i32
}

// 1 when ref and cmp disagree on the windows
func.func @wrong(%a: memref<48xi8>, %af: index, %na: index, %b: memref<48xi8>, %bf: index, %nb: index) -> i64 {
  %r = func.call @ref(%a, %af, %na, %b, %bf, %nb) : (memref<48xi8>, index, index, memref<48xi8>, index, index) -> i32
  %c = func.call @cmp(%a, %af, %na, %b, %bf, %nb) : (memref<48xi8>, index, index, memref<48xi8>, index, index) -> i32
  %bad = arith.cmpi ne, %r, %c : i32
  %b64 = arith.extui %bad : i1 to i64
  return %b64 : i64
}

func.func @main() {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c3 = arith.constant 3 : index
  %c40 = arith.constant 40 : index
  %c41 = arith.constant 41 : index
  %c44 = arith.constant 44 : index
  %a = memref.alloc() : memref<48xi8>
  %b = memref.alloc() : memref<48xi8>
  // the same bytes in both, so that a window at 0 of one equals a window at 0 of the other, and at 3 likewise
  scf.for %i = %c0 to %c44 step %c1 {
    %i64 = arith.index_cast %i : index to i64
    %k = arith.constant 37 : i64
    %v0 = arith.muli %i64, %k : i64
    %v = arith.trunci %v0 : i64 to i8
    memref.store %v, %a[%i] : memref<48xi8>
    memref.store %v, %b[%i] : memref<48xi8>
  }
  %z = arith.constant 0 : i64
  %two = arith.constant 2 : i64
  // every pair of lengths over the same bytes, at offset 0 and at offset 3
  %w1:2 = scf.for %na = %c0 to %c41 step %c1 iter_args(%wr = %z, %n = %z) -> (i64, i64) {
    %w2:2 = scf.for %nb = %c0 to %c41 step %c1 iter_args(%wr2 = %wr, %n2 = %n) -> (i64, i64) {
      %e0 = func.call @wrong(%a, %c0, %na, %b, %c0, %nb) : (memref<48xi8>, index, index, memref<48xi8>, index, index) -> i64
      %e3 = func.call @wrong(%a, %c3, %na, %b, %c3, %nb) : (memref<48xi8>, index, index, memref<48xi8>, index, index) -> i64
      %e = arith.addi %e0, %e3 : i64
      %wr3 = arith.addi %wr2, %e : i64
      %n3 = arith.addi %n2, %two : i64
      scf.yield %wr3, %n3 : i64, i64
    }
    scf.yield %w2#0, %w2#1 : i64, i64
  }
  // one byte of b changed up then down at each position of a 40-byte window at 0
  %w3:2 = scf.for %p = %c0 to %c40 step %c1 iter_args(%wr = %w1#0, %n = %w1#1) -> (i64, i64) {
    %old = memref.load %b[%p] : memref<48xi8>
    %d = arith.constant 1 : i8
    %up = arith.addi %old, %d : i8
    memref.store %up, %b[%p] : memref<48xi8>
    %e1 = func.call @wrong(%a, %c0, %c40, %b, %c0, %c40) : (memref<48xi8>, index, index, memref<48xi8>, index, index) -> i64
    %dn = arith.subi %old, %d : i8
    memref.store %dn, %b[%p] : memref<48xi8>
    %e2 = func.call @wrong(%a, %c0, %c40, %b, %c0, %c40) : (memref<48xi8>, index, index, memref<48xi8>, index, index) -> i64
    memref.store %old, %b[%p] : memref<48xi8>
    %s = arith.addi %e1, %e2 : i64
    %wr2 = arith.addi %wr, %s : i64
    %n2 = arith.addi %n, %two : i64
    scf.yield %wr2, %n2 : i64, i64
  }
  %sw = llvm.mlir.addressof @s_wrong : !llvm.ptr
  %so = llvm.mlir.addressof @s_of : !llvm.ptr
  func.call @printString(%sw) : (!llvm.ptr) -> ()
  func.call @printI64(%w3#0) : (i64) -> ()
  func.call @printString(%so) : (!llvm.ptr) -> ()
  func.call @printI64(%w3#1) : (i64) -> ()
  func.call @printNewline() : () -> ()
  return
}

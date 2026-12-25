// A ring's rows leased and a value lent (include/NixDialect/UringLease.td), run: lowered by linear-to-trikeshed to the
// trikeshed ops that keep their laws, and executed.  The answers were worked by hand first.  Row k is (k, 10 k):
//   rows 1 2 3 in a ring of four         @dot: 1*10 + 2*20 + 3*30 = 140, and 3 went;  size 0, drained 3
//   rows 4 5 6 7, across the ring's end  @dot: 160 + 250 + 360 + 490 = 1260, and 4 went;  size 0, drained 7
//   rows 8 9                             @total, a fold: 80 + 90 = 170, and 2 went;  drained 9
//   none                                 @dot: 0, and 0 went
//   @count(100, 5), a loan written in a loop: 100 + 0 + 1 + 2 + 3 + 4 = 110, and the value lent is still 100
//   @each, a loan begun anew each time round: (0 + 10) + (1 + 10) + (2 + 10) = 33
//   @swap(8, 9), two loans at once: 9 8
//
// @dot reads its window by `at` and `size`: the rows where they lie, no buffer.  @total folds it, and a fold takes a
// series, which is filled once from the ring.
//
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s --check-prefix=ROUND
// RUN: mlnix-opt %s --linear-to-trikeshed | FileCheck %s --check-prefix=RINGS
// RUN: mlnix-opt %s --linear-to-trikeshed --trikeshed-lower-cursors | FileCheck %s --check-prefix=LOWERED
// RUN: mlnix-opt %s --linear-to-trikeshed --trikeshed-lower-cursors | mlir-opt --ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=void -shared-libs=$(ls $(dirname $(which mlir-runner))/../lib/libmlir_runner_utils.* | head -1) | FileCheck %s

// ROUND: uring.acquire %{{.*}} : !trikeshed.lane<ring 4, i32, i64> -> <ring 4, i32, i64>
// ROUND: uring.window %{{.*}} : <ring 4, i32, i64> -> !trikeshed.series<i32>, !trikeshed.series<i64>
// ROUND: uring.release %{{.*}} : <ring 4, i32, i64> -> index
// ROUND: mvs.borrow %{{.*}} : i64 -> <i64>
// ROUND: mvs.read %{{.*}} : <i64> -> i64
// ROUND: mvs.write %{{.*}}, %{{.*}} : <i64>, i64
// ROUND: mvs.end %{{.*}} : <i64> -> i64

// RINGS-LABEL: func.func private @dot(
// RINGS-NOT: trikeshed.series
// RINGS: trikeshed.at %{{.*}}[%{{.*}}] : !trikeshed.lane<ring 4, i32>, index -> i32
// RINGS: trikeshed.drain %{{.*}} : !trikeshed.lane<ring 4, i32, i64> -> index
// RINGS-LABEL: func.func private @total(
// RINGS: trikeshed.series %{{.*}} : <i64>
// RINGS-NOT: uring.
// RINGS-NOT: mvs.

// LOWERED-LABEL: func.func private @dot(
// LOWERED-NOT: memref.alloc(
// LOWERED-LABEL: func.func private @total(
// LOWERED: memref.alloc(
// LOWERED-NOT: trikeshed.

// CHECK: [140,  3,  0,  3,  1260,  4,  0,  7,  170,  2,  9,  0,  0,  110,  100,  33,  9,  8]

!ring = !trikeshed.lane<ring 4, i32, i64>
!lease = !uring.lease<ring 4, i32, i64>
!cells = !trikeshed.lane<i64>

func.func private @fill(%r: !ring, %from: index, %to: index) {
  %c1 = arith.constant 1 : index
  %ten = arith.constant 10 : i64
  scf.for %k = %from to %to step %c1 {
    %a = arith.index_cast %k : index to i32
    %k64 = arith.index_cast %k : index to i64
    %b = arith.muli %k64, %ten : i64
    %row = trikeshed.append %r, %a, %b : !ring, i32, i64 -> index
  }
  return
}

func.func private @dot(%r: !ring) -> (i64, index) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %zero = arith.constant 0 : i64
  %lease = uring.acquire %r : !ring -> !lease
  %a, %b = uring.window %lease : !lease -> !trikeshed.series<i32>, !trikeshed.series<i64>
  %n = trikeshed.size %a : !trikeshed.series<i32>
  %sum = scf.for %k = %c0 to %n step %c1 iter_args(%acc = %zero) -> (i64) {
    %x = trikeshed.at %a[%k] : !trikeshed.series<i32>, index -> i32
    %y = trikeshed.at %b[%k] : !trikeshed.series<i64>, index -> i64
    %x64 = arith.extsi %x : i32 to i64
    %xy = arith.muli %x64, %y : i64
    %next = arith.addi %acc, %xy : i64
    scf.yield %next : i64
  }
  %went = uring.release %lease : !lease -> index
  return %sum, %went : i64, index
}

func.func private @total(%r: !ring) -> (i64, index) {
  %zero = arith.constant 0 : i64
  %lease = uring.acquire %r : !ring -> !lease
  %a, %b = uring.window %lease : !lease -> !trikeshed.series<i32>, !trikeshed.series<i64>
  %sum = trikeshed.fold %b, %zero : !trikeshed.series<i64>, i64 -> i64 {
  ^bb0(%acc: i64, %y: i64):
    %next = arith.addi %acc, %y : i64
    trikeshed.yield %next : i64
  }
  %went = uring.release %lease : !lease -> index
  return %sum, %went : i64, index
}

func.func private @count(%x: i64, %n: index) -> (i64, i64) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %loan = mvs.borrow %x : i64 -> !mvs.borrow<i64>
  scf.for %k = %c0 to %n step %c1 {
    %now = mvs.read %loan : !mvs.borrow<i64> -> i64
    %k64 = arith.index_cast %k : index to i64
    %next = arith.addi %now, %k64 : i64
    mvs.write %loan, %next : !mvs.borrow<i64>, i64
  }
  %back = mvs.end %loan : !mvs.borrow<i64> -> i64
  return %back, %x : i64, i64
}

func.func private @each() -> i64 {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c3 = arith.constant 3 : index
  %zero = arith.constant 0 : i64
  %ten = arith.constant 10 : i64
  %sum = scf.for %k = %c0 to %c3 step %c1 iter_args(%acc = %zero) -> (i64) {
    %k64 = arith.index_cast %k : index to i64
    %loan = mvs.borrow %k64 : i64 -> !mvs.borrow<i64>
    %now = mvs.read %loan : !mvs.borrow<i64> -> i64
    %more = arith.addi %now, %ten : i64
    mvs.write %loan, %more : !mvs.borrow<i64>, i64
    %back = mvs.end %loan : !mvs.borrow<i64> -> i64
    %next = arith.addi %acc, %back : i64
    scf.yield %next : i64
  }
  return %sum : i64
}

func.func private @swap(%x: i64, %y: i64) -> (i64, i64) {
  %a = mvs.borrow %x : i64 -> !mvs.borrow<i64>
  %b = mvs.borrow %y : i64 -> !mvs.borrow<i64>
  %of_a = mvs.read %a : !mvs.borrow<i64> -> i64
  %of_b = mvs.read %b : !mvs.borrow<i64> -> i64
  mvs.write %a, %of_b : !mvs.borrow<i64>, i64
  mvs.write %b, %of_a : !mvs.borrow<i64>, i64
  %first = mvs.end %a : !mvs.borrow<i64> -> i64
  %second = mvs.end %b : !mvs.borrow<i64> -> i64
  return %first, %second : i64, i64
}

func.func private @note(%out: !cells, %v: i64, %n: index) {
  %row = trikeshed.append %out, %v : !cells, i64 -> index
  %n64 = arith.index_cast %n : index to i64
  %row2 = trikeshed.append %out, %n64 : !cells, i64 -> index
  return
}

func.func private @printMemrefI64(memref<*xi64>) attributes {llvm.emit_c_interface}

func.func @main() {
  %out = trikeshed.lane : !cells
  %r = trikeshed.lane : !ring
  %c1 = arith.constant 1 : index
  %c4 = arith.constant 4 : index
  %c5 = arith.constant 5 : index
  %c8 = arith.constant 8 : index
  %c10 = arith.constant 10 : index

  func.call @fill(%r, %c1, %c4) : (!ring, index, index) -> ()
  %d1:2 = func.call @dot(%r) : (!ring) -> (i64, index)
  func.call @note(%out, %d1#0, %d1#1) : (!cells, i64, index) -> ()
  %s1 = trikeshed.size %r : !ring
  %s1_64 = arith.index_cast %s1 : index to i64
  %g1 = trikeshed.drained %r : !ring
  func.call @note(%out, %s1_64, %g1) : (!cells, i64, index) -> ()

  func.call @fill(%r, %c4, %c8) : (!ring, index, index) -> ()
  %d2:2 = func.call @dot(%r) : (!ring) -> (i64, index)
  func.call @note(%out, %d2#0, %d2#1) : (!cells, i64, index) -> ()
  %s2 = trikeshed.size %r : !ring
  %s2_64 = arith.index_cast %s2 : index to i64
  %g2 = trikeshed.drained %r : !ring
  func.call @note(%out, %s2_64, %g2) : (!cells, i64, index) -> ()

  func.call @fill(%r, %c8, %c10) : (!ring, index, index) -> ()
  %t:2 = func.call @total(%r) : (!ring) -> (i64, index)
  func.call @note(%out, %t#0, %t#1) : (!cells, i64, index) -> ()
  %g3 = trikeshed.drained %r : !ring
  %g3_64 = arith.index_cast %g3 : index to i64
  %row = trikeshed.append %out, %g3_64 : !cells, i64 -> index
  %d3:2 = func.call @dot(%r) : (!ring) -> (i64, index)
  func.call @note(%out, %d3#0, %d3#1) : (!cells, i64, index) -> ()

  %hundred = arith.constant 100 : i64
  %count:2 = func.call @count(%hundred, %c5) : (i64, index) -> (i64, i64)
  %still = arith.index_cast %count#1 : i64 to index
  func.call @note(%out, %count#0, %still) : (!cells, i64, index) -> ()
  %each = func.call @each() : () -> i64
  %row2 = trikeshed.append %out, %each : !cells, i64 -> index
  %eight = arith.constant 8 : i64
  %nine = arith.constant 9 : i64
  %swap:2 = func.call @swap(%eight, %nine) : (i64, i64) -> (i64, i64)
  %second = arith.index_cast %swap#1 : i64 to index
  func.call @note(%out, %swap#0, %second) : (!cells, i64, index) -> ()

  %n = trikeshed.size %out : !cells
  %shown = memref.alloc(%n) : memref<?xi64>
  %end = trikeshed.drain %out, %shown : !cells, memref<?xi64> -> index
  %unranked = memref.cast %shown : memref<?xi64> to memref<*xi64>
  func.call @printMemrefI64(%unranked) : (memref<*xi64>) -> ()
  return
}

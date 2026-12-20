// A ring, run: a lane kept as collections/RingSeries.kt keeps a MutableSeries (room for a power of two of rows, a head
// and a count), lowered by trikeshed-lower-cursors and executed.  Its fill and its drain go round, and it is held to the
// laws of TrikeShedCore.td (!trikeshed.lane, "The ring"):
//   append gives the row's index and size is the rows held; at(r, i) is row i of them, the oldest first;
//   an append to a full ring displaces the oldest row (the append drains it to nowhere): the size stays, the new row is
//   the last, and row 0 is the one that was second;
//   drain to nowhere gives how many rows went and leaves the ring empty; the next fill begins at index 0 again, wherever
//   the head has come to (the second fill here lies across the end of the ring's four rows);
//   take is one column over the same head and count;
//   drained is every row the ring has let go, by a drain or under an append to a full ring, and with size it is the rows
//   ever appended.
// The ring is its maker's frame and nothing else: @fill, handed the ring, allocates nothing.
//
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s --check-prefix=ROUND
// RUN: mlnix-opt %s --trikeshed-lower-cursors | FileCheck %s --check-prefix=LOWERED
// RUN: mlnix-opt %s --trikeshed-lower-cursors | mlir-opt --ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=void -shared-libs=$(ls $(dirname $(which mlir-runner))/../lib/libmlir_runner_utils.* | head -1) | FileCheck %s

// ROUND: trikeshed.append %{{.*}}, %{{.*}} : <ring 4, i64>, i64 -> index
// ROUND: trikeshed.lane : <ring 4, i64>
// ROUND: trikeshed.lane : <ring 2, i32, i64>
// ROUND: trikeshed.at %{{.*}}[%{{.*}}] : !trikeshed.lane<ring 4, i64>, index -> i64
// ROUND: trikeshed.drain %{{.*}} : !trikeshed.lane<ring 4, i64> -> index
// ROUND: trikeshed.take %{{.*}}[%{{.*}}] : !trikeshed.lane<ring 2, i32, i64> -> !trikeshed.lane<ring 2, i32>
// ROUND: trikeshed.drained %{{.*}} : <ring 2, i32, i64>

// The count and the head in one cell of two, a column's rows in one of its room; a row's place is the head and its
// index under a mask, and a full ring's append moves the head by a select.  Nothing is opened and nothing given back.
// LOWERED-LABEL: func.func private @fill(%{{.*}}: memref<2xindex>, %{{.*}}: memref<4xi64>,
// LOWERED-NOT: memref.alloc(
// LOWERED: arith.andi
// LOWERED: arith.select
// LOWERED-LABEL: func.func private @note(
// LOWERED-LABEL: func.func @main(
// LOWERED: memref.alloca() : memref<2xindex>
// LOWERED: memref.alloca() : memref<4xi64>
// LOWERED-NOT: trikeshed.

// CHECK: [0,  2,  3,  10,  12,  3,  4,  3,  4,  11,  14,  12,  2,  4,  6,  0,  1,  2,  20,  21,  4,  21,  24,  4,  11,  2,  2,  300,  2,  3]

!ring = !trikeshed.lane<ring 4, i64>
!pairs = !trikeshed.lane<ring 2, i32, i64>
!cells = !trikeshed.lane<i64>

// n rows appended, first, first + 1, ...: the index of the last
func.func private @fill(%r: !ring, %first: i64, %n: index) -> index {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %none = arith.constant 0 : index
  %last = scf.for %k = %c0 to %n step %c1 iter_args(%was = %none) -> (index) {
    %k64 = arith.index_cast %k : index to i64
    %v = arith.addi %first, %k64 : i64
    %row = trikeshed.append %r, %v : !ring, i64 -> index
    scf.yield %row : index
  }
  return %last : index
}

func.func private @note(%out: !cells, %v: index) {
  %v64 = arith.index_cast %v : index to i64
  %row = trikeshed.append %out, %v64 : !cells, i64 -> index
  return
}

func.func private @printMemrefI64(memref<*xi64>) attributes {llvm.emit_c_interface}

func.func @main() {
  %out = trikeshed.lane : !cells
  %r = trikeshed.lane : !ring
  %p = trikeshed.lane : !pairs
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c2 = arith.constant 2 : index
  %c3 = arith.constant 3 : index

  // empty; three rows
  %s0 = trikeshed.size %r : !ring
  func.call @note(%out, %s0) : (!cells, index) -> ()
  %ten = arith.constant 10 : i64
  %i3 = func.call @fill(%r, %ten, %c3) : (!ring, i64, index) -> index
  func.call @note(%out, %i3) : (!cells, index) -> ()
  %s3 = trikeshed.size %r : !ring
  func.call @note(%out, %s3) : (!cells, index) -> ()
  %a0 = trikeshed.at %r[%c0] : !ring, index -> i64
  %a2 = trikeshed.at %r[%c2] : !ring, index -> i64
  %ra0 = trikeshed.append %out, %a0 : !cells, i64 -> index
  %ra2 = trikeshed.append %out, %a2 : !cells, i64 -> index

  // the fourth fills it
  %thirteen = arith.constant 13 : i64
  %i4 = trikeshed.append %r, %thirteen : !ring, i64 -> index
  func.call @note(%out, %i4) : (!cells, index) -> ()
  %s4 = trikeshed.size %r : !ring
  func.call @note(%out, %s4) : (!cells, index) -> ()

  // the fifth displaces the oldest
  %fourteen = arith.constant 14 : i64
  %i5 = trikeshed.append %r, %fourteen : !ring, i64 -> index
  func.call @note(%out, %i5) : (!cells, index) -> ()
  %s5 = trikeshed.size %r : !ring
  func.call @note(%out, %s5) : (!cells, index) -> ()
  %b0 = trikeshed.at %r[%c0] : !ring, index -> i64
  %b3 = trikeshed.at %r[%c3] : !ring, index -> i64
  %rb0 = trikeshed.append %out, %b0 : !cells, i64 -> index
  %rb3 = trikeshed.append %out, %b3 : !cells, i64 -> index
  %fifteen = arith.constant 15 : i64
  %i6 = trikeshed.append %r, %fifteen : !ring, i64 -> index
  %d0 = trikeshed.at %r[%c0] : !ring, index -> i64
  %rd0 = trikeshed.append %out, %d0 : !cells, i64 -> index
  %displaced = trikeshed.drained %r : !ring
  func.call @note(%out, %displaced) : (!cells, index) -> ()

  // the drain to nowhere, and the ring empty
  %went = trikeshed.drain %r : !ring -> index
  func.call @note(%out, %went) : (!cells, index) -> ()
  %gone = trikeshed.drained %r : !ring
  func.call @note(%out, %gone) : (!cells, index) -> ()
  %s6 = trikeshed.size %r : !ring
  func.call @note(%out, %s6) : (!cells, index) -> ()

  // the next fill, from index 0, across the end of the rows
  %twenty = arith.constant 20 : i64
  %j1 = func.call @fill(%r, %twenty, %c2) : (!ring, i64, index) -> index
  func.call @note(%out, %j1) : (!cells, index) -> ()
  %s7 = trikeshed.size %r : !ring
  func.call @note(%out, %s7) : (!cells, index) -> ()
  %e0 = trikeshed.at %r[%c0] : !ring, index -> i64
  %e1 = trikeshed.at %r[%c1] : !ring, index -> i64
  %re0 = trikeshed.append %out, %e0 : !cells, i64 -> index
  %re1 = trikeshed.append %out, %e1 : !cells, i64 -> index
  %twentytwo = arith.constant 22 : i64
  %j2 = func.call @fill(%r, %twentytwo, %c3) : (!ring, i64, index) -> index
  %s8 = trikeshed.size %r : !ring
  func.call @note(%out, %s8) : (!cells, index) -> ()
  %f0 = trikeshed.at %r[%c0] : !ring, index -> i64
  %f3 = trikeshed.at %r[%c3] : !ring, index -> i64
  %rf0 = trikeshed.append %out, %f0 : !cells, i64 -> index
  %rf3 = trikeshed.append %out, %f3 : !cells, i64 -> index
  %went2 = trikeshed.drain %r : !ring -> index
  func.call @note(%out, %went2) : (!cells, index) -> ()
  %gone2 = trikeshed.drained %r : !ring
  func.call @note(%out, %gone2) : (!cells, index) -> ()

  // a ring of two columns: three rows into room for two
  %one32 = arith.constant 1 : i32
  %two32 = arith.constant 2 : i32
  %three32 = arith.constant 3 : i32
  %h100 = arith.constant 100 : i64
  %h200 = arith.constant 200 : i64
  %h300 = arith.constant 300 : i64
  %p1 = trikeshed.append %p, %one32, %h100 : !pairs, i32, i64 -> index
  %p2 = trikeshed.append %p, %two32, %h200 : !pairs, i32, i64 -> index
  %p3 = trikeshed.append %p, %three32, %h300 : !pairs, i32, i64 -> index
  %ps = trikeshed.size %p : !pairs
  func.call @note(%out, %ps) : (!cells, index) -> ()
  %left = trikeshed.take %p[%c0] : !pairs -> !trikeshed.lane<ring 2, i32>
  %right = trikeshed.take %p[%c1] : !pairs -> !trikeshed.lane<ring 2, i64>
  %l0 = trikeshed.at %left[%c0] : !trikeshed.lane<ring 2, i32>, index -> i32
  %r1 = trikeshed.at %right[%c1] : !trikeshed.lane<ring 2, i64>, index -> i64
  %l064 = arith.extsi %l0 : i32 to i64
  %rl0 = trikeshed.append %out, %l064 : !cells, i64 -> index
  %rr1 = trikeshed.append %out, %r1 : !cells, i64 -> index
  %pwent = trikeshed.drain %p : !pairs -> index
  func.call @note(%out, %pwent) : (!cells, index) -> ()
  %pgone = trikeshed.drained %p : !pairs
  func.call @note(%out, %pgone) : (!cells, index) -> ()

  %n = trikeshed.size %out : !cells
  %shown = memref.alloc(%n) : memref<?xi64>
  %end = trikeshed.drain %out, %shown : !cells, memref<?xi64> -> index
  %unranked = memref.cast %shown : memref<?xi64> to memref<*xi64>
  func.call @printMemrefI64(%unranked) : (memref<*xi64>) -> ()
  return
}

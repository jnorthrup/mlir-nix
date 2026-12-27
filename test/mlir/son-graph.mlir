// The sea of nodes as TrikeShed's cursor and graph projections: son.graph projects a son.fun into a cursor of its
// nodes (SonNodeCol: kind, inputs, users) and the graph's edges (from, to), and the stable trikeshed ops project
// them: trikeshed.column reads a column, trikeshed.adjacency each node's successors.  Lowered in
// trikeshed-lower-cursors through CursorLoweringInterface, then run.
//
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s --check-prefix=ROUND
// RUN: mlnix-opt %s --trikeshed-lower-cursors --symbol-dce | FileCheck %s --check-prefix=LOWERED
// RUN: mlnix-opt %s --trikeshed-lower-cursors --symbol-dce | mlir-opt --ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=i32 -shared-libs=$(ls $(dirname $(which mlir-runner))/../lib/libmlir_runner_utils.* | head -1) | FileCheck %s
//
// @sum is the squares? no: the sum of i below 3: 0 + 1 + 2 = 3, a son.fun whose graph has 12 nodes:
//   0 start                         1..3 constants 3, 0, 1       4 loop (operands %s, %body)
//   5 phi i (loop, 0, i1)          6 phi acc (loop, 0, acc1)      7 cmpi slt i 3
//   8 if (loop, more)              9 acc1 = acc + i                10 i1 = i + 1           11 return (exit, acc)
// Its node kinds (SonNodeCol::Kind): start 0, data 7, loop 4, phi 5, if 2, return 6
// Its inputs (operand counts): [0, 0, 0, 0, 2, 3, 3, 2, 2, 2, 2, 2]
// Its users (edges leaving):   [1, 1, 2, 1, 3, 3, 2, 1, 2, 1, 1, 0]
// Its edges (from -> to): 0->4 8->4 4->5 2->5 10->5 4->6 2->6 9->6 5->7 1->7 4->8 7->8 6->9 5->9 5->10 3->10 8->11 6->11
// so the ends of adjacency, node by node, are:
//   [4 | 7 | 5, 6 | 10 | 5, 6, 8 | 7, 9, 10 | 9, 11 | 8 | 4, 11 | 6 | 5 | none]
//
// ROUND: son.fun @sum
// ROUND: son.graph @sum : -> !trikeshed.cursor<"SonNode", [i32, i32, i32]>, !trikeshed.series<i32>, !trikeshed.series<i32>
// LOWERED-DAG: memref.global "private" constant @son_graph_kind_0 : memref<12xi32> = dense<[0, 7, 7, 7, 4, 5, 5, 7, 2, 7, 7, 6]>
// LOWERED-DAG: memref.global "private" constant @son_graph_inputs_0 : memref<12xi32> = dense<[0, 0, 0, 0, 2, 3, 3, 2, 2, 2, 2, 2]>
// LOWERED-DAG: memref.global "private" constant @son_graph_users_0 : memref<12xi32> = dense<[1, 1, 2, 1, 3, 3, 2, 1, 2, 1, 1, 0]>
// LOWERED-DAG: memref.global "private" constant @son_graph_from_0 : memref<18xi32> = dense<[0, 8, 4, 2, 10, 4, 2, 9, 5, 1, 4, 7, 6, 5, 5, 3, 8, 6]>
// LOWERED-DAG: memref.global "private" constant @son_graph_to_0 : memref<18xi32> = dense<[4, 4, 5, 5, 5, 6, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11]>
// CHECK: [0,  7,  7,  7,  4,  5,  5,  7,  2,  7,  7,  6]
// CHECK: [0,  0,  0,  0,  2,  3,  3,  2,  2,  2,  2,  2]
// CHECK: [1,  1,  2,  1,  3,  3,  2,  1,  2,  1,  1,  0]
// CHECK: [4,  7,  5,  6,  10,  5,  6,  8,  7,  9,  10,  9,  11,  8,  4,  11,  6,  5]
// CHECK: 0
module {
  son.fun @sum : () -> i64 attributes {sym_visibility = "private"} {
    %s = son.start
    %n = arith.constant 3 : i64
    %c0 = arith.constant 0 : i64
    %c1 = arith.constant 1 : i64
    %l = son.loop %s, %body
    %i = son.phi %l, %c0, %i1 : i64
    %acc = son.phi %l, %c0, %acc1 : i64
    %more = arith.cmpi slt, %i, %n : i64
    %body, %exit = son.if %l, %more
    %acc1 = arith.addi %acc, %i : i64
    %i1 = arith.addi %i, %c1 : i64
    son.return %exit, %acc : i64
  }
  func.func private @printMemrefI32(memref<*xi32>) attributes {llvm.emit_c_interface}
  func.func private @show(%xs: !trikeshed.series<i32>) {
    %n = trikeshed.size %xs : !trikeshed.series<i32>
    %out = memref.alloc(%n) : memref<?xi32>
    %end = trikeshed.drain %xs, %out : !trikeshed.series<i32>, memref<?xi32> -> index
    %u = memref.cast %out : memref<?xi32> to memref<*xi32>
    func.call @printMemrefI32(%u) : (memref<*xi32>) -> ()
    return
  }
  func.func @main() -> i32 {
    %nodes, %from, %to = son.graph @sum : -> !trikeshed.cursor<"SonNode", [i32, i32, i32]>, !trikeshed.series<i32>, !trikeshed.series<i32>
    %k0 = trikeshed.key 0 : !trikeshed.colkey<"SonNode">
    %k1 = trikeshed.key 1 : !trikeshed.colkey<"SonNode">
    %k2 = trikeshed.key 2 : !trikeshed.colkey<"SonNode">
    %kinds = trikeshed.column %nodes[%k0] : !trikeshed.cursor<"SonNode", [i32, i32, i32]>, !trikeshed.colkey<"SonNode"> -> !trikeshed.series<i32>
    %inputs = trikeshed.column %nodes[%k1] : !trikeshed.cursor<"SonNode", [i32, i32, i32]>, !trikeshed.colkey<"SonNode"> -> !trikeshed.series<i32>
    %users = trikeshed.column %nodes[%k2] : !trikeshed.cursor<"SonNode", [i32, i32, i32]>, !trikeshed.colkey<"SonNode"> -> !trikeshed.series<i32>
    func.call @show(%kinds) : (!trikeshed.series<i32>) -> ()
    func.call @show(%inputs) : (!trikeshed.series<i32>) -> ()
    func.call @show(%users) : (!trikeshed.series<i32>) -> ()
    %n = arith.constant 12 : index
    %index, %ends = trikeshed.adjacency %from, %to over %n : !trikeshed.series<i32>, !trikeshed.series<i32> -> !trikeshed.series<!trikeshed.twinpacked<i32>>, !trikeshed.series<i32>
    func.call @show(%ends) : (!trikeshed.series<i32>) -> ()
    %zero = arith.constant 0 : i32
    return %zero : i32
  }
}

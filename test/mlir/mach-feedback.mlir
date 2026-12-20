// A loop of two seats, run: a path that feeds back, crossing a turn (include/NixDialect/Mach.td).  @here answers each
// number it is handed with the next one, to @there; @there answers each with the next one, back to @here.  A wiring
// in which each could fire the other has no end and is refused (mach-invalid.mlir), so the way back is a send right
// with no subscriber: @there only appends to @here's port, and the port's allocator fires it, a turn later, through
// the wired right it kept.
//
// @here's port has room for two rows and @there's for one, so in every turn @here's second send finds @there's port
// full and fires it: @there runs from inside @here's fire and sends back to the very port that is firing.  A fire takes
// the port's rows out before its subscriber runs (the slab), so that row lands in the emptied port and is there for
// the next turn; it is not drained with the rows that were being handed.
//
// The kernel seeds @here's port with 0 and 10 and takes three turns, each a flush of @here's port and then of
// @there's.  @here notes each number it is handed, @there the negative of each.  Then the kernel notes the two numbers
// left in @here's port for a fourth turn, and how many rows each port has let go (mach.seqno): six and six.
//
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s --check-prefix=ROUND
// RUN: mlnix-opt %s --mach-to-trikeshed --trikeshed-lower-cursors | mlir-opt --ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=void -shared-libs=$(ls $(dirname $(which mlir-runner))/../lib/libmlir_runner_utils.* | head -1) | FileCheck %s

// ROUND: mach.make_send %{{.*}} : <2, [i64]> -> <2, [i64]>
// ROUND: mach.make_send %{{.*}}(%{{.*}}, %{{.*}} : !mach.send<2, [i64]>, !trikeshed.lane<i64>) : <1, [i64]> -> <1, [i64], @there>

// CHECK: [0,  10,  -1,  -11,  2,  12,  -3,  -13,  4,  14,  -5,  -15,  2,  6,  16,  6,  6]

!cells = !trikeshed.lane<i64>
!here_port = !mach.receive<2, [i64]>
!there_port = !mach.receive<1, [i64]>
!back = !mach.send<2, [i64]>
!there = !mach.send<1, [i64], @there>
!here = !mach.send<2, [i64], @here>

func.func private @there(%port: !there_port, %back: !back, %out: !cells) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %zero = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %held = mach.msgcount %port : !there_port
  scf.for %k = %c0 to %held step %c1 {
    %v = mach.msg_receive %port[%k] : !there_port -> i64
    %negative = arith.subi %zero, %v : i64
    %a = trikeshed.append %out, %negative : !cells, i64 -> index
    %next = arith.addi %v, %one : i64
    %row = mach.msg_send %back, %next : !back, i64
  }
  return
}

func.func private @here(%port: !here_port, %there: !there, %out: !cells) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %one = arith.constant 1 : i64
  %held = mach.msgcount %port : !here_port
  scf.for %k = %c0 to %held step %c1 {
    %v = mach.msg_receive %port[%k] : !here_port -> i64
    %a = trikeshed.append %out, %v : !cells, i64 -> index
    %next = arith.addi %v, %one : i64
    %row = mach.msg_send %there, %next : !there, i64
  }
  return
}

func.func private @kernel(%out: !cells) {
  %here_port = mach.port_allocate : !here_port
  %there_port = mach.port_allocate : !there_port
  %back = mach.make_send %here_port : !here_port -> !back
  %there = mach.make_send %there_port(%back, %out : !back, !cells) : !there_port -> !there
  %here = mach.make_send %here_port(%there, %out : !there, !cells) : !here_port -> !here
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c3 = arith.constant 3 : index
  %zero = arith.constant 0 : i64
  %ten = arith.constant 10 : i64
  %s0 = mach.msg_send %here, %zero : !here, i64
  %s1 = mach.msg_send %here, %ten : !here, i64
  scf.for %turn = %c0 to %c3 step %c1 {
    %a = mach.flush %here : !here
    %b = mach.flush %there : !there
  }
  %left = mach.msgcount %here_port : !here_port
  %left64 = arith.index_cast %left : index to i64
  %r0 = trikeshed.append %out, %left64 : !cells, i64 -> index
  scf.for %k = %c0 to %left step %c1 {
    %v = mach.msg_receive %here_port[%k] : !here_port -> i64
    %r1 = trikeshed.append %out, %v : !cells, i64 -> index
  }
  %here_gone = mach.seqno %here_port : !here_port
  %here_gone64 = arith.index_cast %here_gone : index to i64
  %r2 = trikeshed.append %out, %here_gone64 : !cells, i64 -> index
  %there_gone = mach.seqno %there_port : !there_port
  %there_gone64 = arith.index_cast %there_gone : index to i64
  %r3 = trikeshed.append %out, %there_gone64 : !cells, i64 -> index
  return
}

func.func private @printMemrefI64(memref<*xi64>) attributes {llvm.emit_c_interface}

func.func @main() {
  %out = trikeshed.lane : !cells
  func.call @kernel(%out) : (!cells) -> ()
  %n = trikeshed.size %out : !cells
  %shown = memref.alloc(%n) : memref<?xi64>
  %end = trikeshed.drain %out, %shown : !cells, memref<?xi64> -> index
  %unranked = memref.cast %shown : memref<?xi64> to memref<*xi64>
  func.call @printMemrefI64(%unranked) : (memref<*xi64>) -> ()
  return
}

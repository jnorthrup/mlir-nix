// A CCEK Key's effects in the graph (include/NixDialect/Son.td, lib/Dialect/SonGraph.cpp).  `!son.token<"demo.Ring.Key">` is the
// Key's one token: a son.effect takes it and gives the next, so the effects on one Element are in order and those on two float
// past each other.  A function is handed its tokens and gives them back, and no op makes one.  A gate stands in front as what it
// is, a pure test: the effect is given no control, and happens where its token is taken, on the side the gate lets through.
//
//   @main      four submissions to a ring, each behind the gate, in a loop that carries the ring's token round; and two to a log,
//              the first of which the graph names before the loop.  Submission i is of 2048 i bytes and at most 4096 pass, so
//              0, 1 and 2 go to the ring and come back as ten times their number, and 3 is refused with -13, which the ring
//              never sees.  The log's first floats to where its token is taken, after the loop; its second says the sum, 17
//   @in_order  three submissions to one ring, named in the order 3, 1, 2
//   @flight    a ring's in-flight count, read before a submit and after it: 0 and 1, told as 10 * after + before = 10.  The
//              reads are effects of the ring's Key as the submit is, so cse leaves them apart
//   @admitted, @refused   the gate on a submission of constant size is a constant: what it admits has no test left in front,
//              and what it refuses is no effect at all
//   @two_of_three  the same submit on two of three paths.  Shared, it would stand above all three and run on the third
//
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s --check-prefix=ROUND
// RUN: mlnix-opt %s --son-schedule | FileCheck %s --check-prefix=PLACED
// RUN: mlnix-opt %s --canonicalize | FileCheck %s --check-prefix=FOLDED
// RUN: mlnix-opt %s --cse --son-schedule | FileCheck %s --check-prefix=APART
// RUN: mlnix-opt %s --son-schedule --trikeshed-lower-cursors | mlir-opt --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=void -shared-libs=$(ls $(dirname $(which mlir-runner))/../lib/libmlir_c_runner_utils.* | head -1) | FileCheck %s
// RUN: mlnix-opt %s --cse --canonicalize --son-schedule --trikeshed-lower-cursors | mlir-opt --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=void -shared-libs=$(ls $(dirname $(which mlir-runner))/../lib/libmlir_c_runner_utils.* | head -1) | FileCheck %s
// RUN: mlnix-opt %s --cse --son-schedule --trikeshed-lower-cursors | mlir-opt --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts | mlir-runner -e flight -entry-point-result=i64 -shared-libs=$(ls $(dirname $(which mlir-runner))/../lib/libmlir_c_runner_utils.* | head -1) | FileCheck %s --check-prefix=FLIGHT

// ROUND: son.fun @main : (!son.token<"demo.Ring.Key">, !son.token<"demo.Log.Key">) -> (!son.token<"demo.Ring.Key">, !son.token<"demo.Log.Key">) {
// ROUND: %{{.*}} = son.phi %{{.*}}, %{{.*}}, %{{.*}} : !son.token<"demo.Ring.Key">
// ROUND: %[[NEXT:.*]], %{{.*}} = son.effect %{{.*}} : <"demo.Ring.Key"> -> i64 {
// ROUND: trikeshed.yield %{{.*}} : i64
// ROUND: %{{.*}} = son.effect %{{.*}} : <"demo.Log.Key"> {
// ROUND-NOT: trikeshed.yield
// ROUND: }

// The tokens are gone.  The log's two, in their order, stand where the loop has ended; and in the loop the gate, then the
// ring's submit on the one side it lets through, then what follows both.
// PLACED-LABEL: func.func @main() {
// PLACED-NOT: call @submit
// PLACED: cf.br ^[[LOOP:.*]](
// PLACED: ^[[LOOP]](%[[I:.*]]: i64, %[[SUM:.*]]: i64):
// PLACED: cf.cond_br %{{.*}}, ^[[GATE:.*]], ^[[DONE:.*]]
// PLACED: ^[[DONE]]:
// PLACED: call @submit(%[[L:.*]], %[[NINE:.*]])
// PLACED-NEXT: call @submit(%[[L]], %[[SUM]])
// PLACED-NEXT: return
// PLACED: ^[[GATE]]:
// PLACED-NOT: call @submit
// PLACED: %[[VERDICT:.*]] = arith.select
// PLACED: cf.cond_br %{{.*}}, ^[[GO:.*]], ^[[REFUSED:.*]]
// PLACED: ^[[REFUSED]]:
// PLACED-NEXT: cf.br ^[[AFTER:.*]](%[[VERDICT]] : i64)
// PLACED: ^[[GO]]:
// PLACED-NEXT: %[[TEN:.*]] = call @submit(%{{.*}}, %[[I]])
// PLACED-NEXT: cf.br ^[[AFTER]](%[[TEN]] : i64)
// PLACED: ^[[AFTER]](
// PLACED-NOT: call @submit
// PLACED-LABEL: func.func @in_order() {
// PLACED-DAG: %[[ONE:.*]] = arith.constant 1 : i64
// PLACED-DAG: %[[TWO:.*]] = arith.constant 2 : i64
// PLACED-DAG: %[[THREE:.*]] = arith.constant 3 : i64
// PLACED: call @submit(%{{.*}}, %[[ONE]])
// PLACED: call @submit(%{{.*}}, %[[TWO]])
// PLACED: call @submit(%{{.*}}, %[[THREE]])

// FOLDED-LABEL: son.fun @admitted
// FOLDED-NOT: son.if
// FOLDED: %[[AT:.*]] = son.start
// FOLDED: %[[NEXT:.*]], %[[DONE:.*]] = son.effect %arg0
// FOLDED-NOT: son.phi
// FOLDED: son.return %[[AT]], %[[NEXT]], %[[DONE]] :
// FOLDED-LABEL: son.fun @refused
// FOLDED-NOT: son.if
// FOLDED-NOT: son.effect
// FOLDED: %[[NO:.*]] = arith.constant -13 : i64
// FOLDED-NEXT: %[[AT:.*]] = son.start
// FOLDED-NEXT: son.return %[[AT]], %arg0, %[[NO]] :

// APART-LABEL: func.func @flight() -> i64 {
// APART: trikeshed.size
// APART: trikeshed.append
// APART: trikeshed.size
// APART-LABEL: func.func @two_of_three(%arg0: i1, %arg1: i1) {
// APART-NOT: call @submit
// APART: cf.cond_br %arg0, ^[[A:.*]], ^[[ELSE:.*]]
// APART-NEXT: ^[[ELSE]]:
// APART-NEXT: cf.cond_br %arg1, ^[[B:.*]], ^[[C:.*]]
// APART-NEXT: ^[[C]]:
// APART-NEXT: cf.br ^[[END:.*]]
// APART-NEXT: ^[[B]]:
// APART-NEXT: call @submit
// APART-NEXT: cf.br ^[[END]]
// APART-NEXT: ^[[A]]:
// APART-NEXT: call @submit
// APART-NEXT: cf.br ^[[END]]

// CHECK: r0
// CHECK-NEXT: r1
// CHECK-NEXT: r2
// CHECK-NEXT: l9
// CHECK-NEXT: l17
// CHECK-NOT: {{.}}
// FLIGHT: 10

!ring = !son.token<"demo.Ring.Key">
!log = !son.token<"demo.Log.Key">

llvm.func @putchar(i32) -> i32
func.func private @printI64(i64)
func.func private @printNewline()

// What a submission does here: its Element's letter and its number on a line, and ten times the number for its completion.
func.func @submit(%element: i32, %n: i64) -> i64 {
  %c = llvm.call @putchar(%element) : (i32) -> i32
  call @printI64(%n) : (i64) -> ()
  call @printNewline() : () -> ()
  %ten = arith.constant 10 : i64
  %done = arith.muli %n, %ten : i64
  return %done : i64
}

son.fun @main : (!ring, !log) -> (!ring, !log) {
^bb0(%ring0: !ring, %log0: !log):
  %s = son.start
  %r = arith.constant 114 : i32
  %l = arith.constant 108 : i32
  %log1 = son.effect %log0 : !log {
    %u = func.call @submit(%l, %nine) : (i32, i64) -> i64
  }
  %nine = arith.constant 9 : i64
  %zero = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %four = arith.constant 4 : i64
  %loop = son.loop %s, %after
  %i = son.phi %loop, %zero, %i1 : i64
  %sum = son.phi %loop, %zero, %sum1 : i64
  %ring = son.phi %loop, %ring0, %ring2 : !ring
  %more = arith.cmpi slt, %i, %four : i64
  %body, %exit = son.if %loop, %more

  %block = arith.constant 2048 : i64
  %most = arith.constant 4096 : i64
  %refuse = arith.constant -13 : i64
  %len = arith.muli %i, %block : i64
  %fits = arith.cmpi ule, %len, %most : i64
  %verdict = arith.select %fits, %zero, %refuse : i64
  %admits = arith.cmpi sge, %verdict, %zero : i64
  %go, %refused = son.if %body, %admits
  %ring1, %done = son.effect %ring : !ring -> i64 {
    %x = func.call @submit(%r, %i) : (i32, i64) -> i64
    trikeshed.yield %x : i64
  }
  %after = son.region %go, %refused
  %ring2 = son.phi %after, %ring1, %ring : !ring
  %result = son.phi %after, %done, %verdict : i64
  %sum1 = arith.addi %sum, %result : i64
  %i1 = arith.addi %i, %one : i64

  %log2 = son.effect %log1 : !log {
    %u = func.call @submit(%l, %sum) : (i32, i64) -> i64
  }
  son.return %exit, %ring, %log2 : !ring, !log
}

son.fun @in_order : (!ring) -> !ring {
^bb0(%ring0: !ring):
  %s = son.start
  %r = arith.constant 114 : i32
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %three = arith.constant 3 : i64
  %ring3 = son.effect %ring2 : !ring {
    %u = func.call @submit(%r, %three) : (i32, i64) -> i64
  }
  %ring1 = son.effect %ring0 : !ring {
    %u = func.call @submit(%r, %one) : (i32, i64) -> i64
  }
  %ring2 = son.effect %ring1 : !ring {
    %u = func.call @submit(%r, %two) : (i32, i64) -> i64
  }
  son.return %s, %ring3 : !ring
}

son.fun @admitted : (!ring) -> (!ring, i64) {
^bb0(%ring0: !ring):
  %s = son.start
  %r = arith.constant 114 : i32
  %zero = arith.constant 0 : i64
  %len = arith.constant 4096 : i64
  %most = arith.constant 4096 : i64
  %refuse = arith.constant -13 : i64
  %fits = arith.cmpi ule, %len, %most : i64
  %verdict = arith.select %fits, %zero, %refuse : i64
  %admits = arith.cmpi sge, %verdict, %zero : i64
  %go, %refused = son.if %s, %admits
  %ring1, %done = son.effect %ring0 : !ring -> i64 {
    %x = func.call @submit(%r, %len) : (i32, i64) -> i64
    trikeshed.yield %x : i64
  }
  %after = son.region %go, %refused
  %ring2 = son.phi %after, %ring1, %ring0 : !ring
  %result = son.phi %after, %done, %verdict : i64
  son.return %after, %ring2, %result : !ring, i64
}

son.fun @refused : (!ring) -> (!ring, i64) {
^bb0(%ring0: !ring):
  %s = son.start
  %r = arith.constant 114 : i32
  %zero = arith.constant 0 : i64
  %len = arith.constant 8192 : i64
  %most = arith.constant 4096 : i64
  %refuse = arith.constant -13 : i64
  %fits = arith.cmpi ule, %len, %most : i64
  %verdict = arith.select %fits, %zero, %refuse : i64
  %admits = arith.cmpi sge, %verdict, %zero : i64
  %go, %refused = son.if %s, %admits
  %ring1, %done = son.effect %ring0 : !ring -> i64 {
    %x = func.call @submit(%r, %len) : (i32, i64) -> i64
    trikeshed.yield %x : i64
  }
  %after = son.region %go, %refused
  %ring2 = son.phi %after, %ring1, %ring0 : !ring
  %result = son.phi %after, %done, %verdict : i64
  son.return %after, %ring2, %result : !ring, i64
}

son.fun @flight : (!ring) -> (!ring, i64) {
^bb0(%ring0: !ring):
  %s = son.start
  %seven = arith.constant 7 : i64
  %ten = arith.constant 10 : i64
  %ring1, %rows = son.effect %ring0 : !ring -> !trikeshed.lane<ring 4, i64> {
    %q = trikeshed.lane : !trikeshed.lane<ring 4, i64>
    trikeshed.yield %q : !trikeshed.lane<ring 4, i64>
  }
  %ring2, %before = son.effect %ring1 : !ring -> index {
    %n = trikeshed.size %rows : !trikeshed.lane<ring 4, i64>
    trikeshed.yield %n : index
  }
  %ring3 = son.effect %ring2 : !ring {
    %row = trikeshed.append %rows, %seven : !trikeshed.lane<ring 4, i64>, i64 -> index
  }
  %ring4, %after = son.effect %ring3 : !ring -> index {
    %n = trikeshed.size %rows : !trikeshed.lane<ring 4, i64>
    trikeshed.yield %n : index
  }
  %b = arith.index_cast %before : index to i64
  %a = arith.index_cast %after : index to i64
  %tens = arith.muli %a, %ten : i64
  %told = arith.addi %tens, %b : i64
  son.return %s, %ring4, %told : !ring, i64
}

son.fun @two_of_three : (!ring, i1, i1) -> !ring {
^bb0(%ring0: !ring, %p: i1, %q: i1):
  %s = son.start
  %r = arith.constant 114 : i32
  %five = arith.constant 5 : i64
  %a, %else = son.if %s, %p
  %b, %c = son.if %else, %q
  %ringa = son.effect %ring0 : !ring {
    %u = func.call @submit(%r, %five) : (i32, i64) -> i64
  }
  %ringb = son.effect %ring0 : !ring {
    %u = func.call @submit(%r, %five) : (i32, i64) -> i64
  }
  %end = son.region %a, %b, %c
  %ring1 = son.phi %end, %ringa, %ringb, %ring0 : !ring
  son.return %end, %ring1 : !ring
}

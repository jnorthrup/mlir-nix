// The sea of nodes arrives at TrikeShed: a loop of the graph (include/NixDialect/Son.td, lib/Dialect/SonGraph.cpp) that
// counts from 0 by 1 while it is below a bound, and carries one value round, is the fold of a range.  The peephole on
// son.loop says so: the counter is the series `n j { k -> k }`, its index coerced to the counter's type; the carried value
// is the fold's accumulator; the nodes that make its next value are the combiner, and what they read from outside the loop
// they still read there.  The branch then never comes round and the older peepholes take the loop away, so what reaches
// the schedule holds no control but the start and the return.
//
//   @main      the squares below 10, each times 3, summed: 855.  The bound and the 3 are constants of the graph
//   @below     the same over a bound that is a parameter: a signed bound below 0 is a range of none
//   @unsigned  an unsigned bound is the range's size as it is
//   @by_two    counts by 2: not this idiom, and it stays a loop
//   @over      a loop over the indices of a series, reading it at each: the range it is raised to is read only to index
//              that series, over the whole of it, so trikeshed.fold's own law makes it the fold of the series, and no
//              index is left.  The squares below 5, summed: 30
//
// son-schedule then places the series and the fold as it places any data node, with what their regions read, and
// trikeshed-lower-cursors reads the series where the fold is: one loop, and no buffer between them.
//
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s --check-prefix=ROUND
// RUN: mlnix-opt %s --canonicalize | FileCheck %s --check-prefix=RAISED
// RUN: mlnix-opt %s --canonicalize --son-schedule --trikeshed-lower-cursors | FileCheck %s --check-prefix=LOWERED
// RUN: mlnix-opt %s --canonicalize --son-schedule --trikeshed-lower-cursors | mlir-opt --convert-scf-to-cf --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=i64 | FileCheck %s
// RUN: mlnix-opt %s --canonicalize --son-schedule --trikeshed-lower-cursors | mlir-opt --convert-scf-to-cf --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts | mlir-runner -e over -entry-point-result=i64 | FileCheck %s --check-prefix=OVER

// ROUND: son.loop
// ROUND: son.phi

// RAISED-LABEL: son.fun @main
// RAISED-NOT: son.loop
// RAISED-NOT: son.phi
// RAISED-NOT: son.if
// RAISED: %[[START:.*]] = son.start
// RAISED: %[[RANGE:.*]] = trikeshed.series %{{.*}} : <i64> {
// RAISED: ^bb0(%[[K:.*]]: index):
// RAISED: %[[AT:.*]] = arith.index_cast %[[K]] : index to i64
// RAISED: trikeshed.yield %[[AT]] : i64
// RAISED: %[[SUM:.*]] = trikeshed.fold %[[RANGE]], %{{.*}} : <i64>, i64 -> i64 {
// RAISED: ^bb0(%[[ACC:.*]]: i64, %[[I:.*]]: i64):
// RAISED: %[[SQ:.*]] = arith.muli %[[I]], %[[I]] : i64
// RAISED: %[[TERM:.*]] = arith.muli %[[SQ]], %{{.*}} : i64
// RAISED: %[[NEXT:.*]] = arith.addi %[[ACC]], %[[TERM]] : i64
// RAISED: trikeshed.yield %[[NEXT]] : i64
// RAISED: son.return %[[START]], %[[SUM]] : i64

// RAISED-LABEL: son.fun @below
// RAISED-NOT: son.loop
// RAISED: %[[COUNT:.*]] = arith.maxsi %{{.*}}, %{{.*}} : i64
// RAISED: %[[SIZE:.*]] = arith.index_cast %[[COUNT]] : i64 to index
// RAISED: trikeshed.series %[[SIZE]] : <i64> {
// RAISED: trikeshed.fold

// RAISED-LABEL: son.fun @unsigned
// RAISED-NOT: son.loop
// RAISED: %[[SIZE:.*]] = arith.index_castui %{{.*}} : i64 to index
// RAISED: trikeshed.series %[[SIZE]] : <i64> {
// RAISED: trikeshed.fold

// RAISED-LABEL: son.fun @by_two
// RAISED: son.loop
// RAISED-NOT: trikeshed.

// RAISED-LABEL: son.fun @over
// RAISED-NOT: son.loop
// RAISED: %[[XS:.*]] = trikeshed.series %{{.*}} : <i64> {
// RAISED-NOT: trikeshed.series
// RAISED: %[[SUM:.*]] = trikeshed.fold %[[XS]], %{{.*}} : <i64>, i64 -> i64 {
// RAISED: ^bb0(%[[ACC:.*]]: i64, %[[X:.*]]: i64):
// RAISED-NOT: trikeshed.at
// RAISED: %[[NEXT:.*]] = arith.addi %[[ACC]], %[[X]] : i64
// RAISED: trikeshed.yield %[[NEXT]] : i64
// RAISED: son.return %{{.*}}, %[[SUM]] : i64

// LOWERED-LABEL: func.func @main() -> i64 {
// LOWERED-NOT: memref.alloc
// LOWERED: %[[SUM:.*]] = scf.for %[[K:.*]] = %{{.*}} to %{{.*}} step %{{.*}} iter_args(%[[ACC:.*]] = %{{.*}}) -> (i64) {
// LOWERED: %[[I:.*]] = arith.index_cast %[[K]] : index to i64
// LOWERED: scf.yield %{{.*}} : i64
// LOWERED: return %[[SUM]] : i64
// LOWERED-NOT: trikeshed.

// CHECK: 855
// OVER: 30

son.fun @main : () -> i64 {
  %s = son.start
  %n = arith.constant 10 : i64
  %three = arith.constant 3 : i64
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %l = son.loop %s, %body
  %i = son.phi %l, %c0, %i1 : i64
  %acc = son.phi %l, %c0, %acc1 : i64
  %more = arith.cmpi slt, %i, %n : i64
  %body, %exit = son.if %l, %more
  %sq = arith.muli %i, %i : i64
  %term = arith.muli %sq, %three : i64
  %acc1 = arith.addi %acc, %term : i64
  %i1 = arith.addi %i, %c1 : i64
  son.return %exit, %acc : i64
}

son.fun @below : (i64, i64) -> i64 {
^bb0(%n: i64, %m: i64):
  %s = son.start
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %l = son.loop %s, %body
  %i = son.phi %l, %c0, %i1 : i64
  %acc = son.phi %l, %m, %acc1 : i64
  %more = arith.cmpi slt, %i, %n : i64
  %body, %exit = son.if %l, %more
  %term = arith.muli %i, %m : i64
  %acc1 = arith.addi %acc, %term : i64
  %i1 = arith.addi %c1, %i : i64
  son.return %exit, %acc : i64
}

son.fun @unsigned : (i64) -> i64 {
^bb0(%n: i64):
  %s = son.start
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %l = son.loop %s, %body
  %i = son.phi %l, %c0, %i1 : i64
  %acc = son.phi %l, %c0, %acc1 : i64
  %more = arith.cmpi ult, %i, %n : i64
  %body, %exit = son.if %l, %more
  %acc1 = arith.xori %acc, %i : i64
  %i1 = arith.addi %i, %c1 : i64
  son.return %exit, %acc : i64
}

son.fun @by_two : (i64) -> i64 {
^bb0(%n: i64):
  %s = son.start
  %c0 = arith.constant 0 : i64
  %c2 = arith.constant 2 : i64
  %l = son.loop %s, %body
  %i = son.phi %l, %c0, %i1 : i64
  %acc = son.phi %l, %c0, %acc1 : i64
  %more = arith.cmpi slt, %i, %n : i64
  %body, %exit = son.if %l, %more
  %acc1 = arith.addi %acc, %i : i64
  %i1 = arith.addi %i, %c2 : i64
  son.return %exit, %acc : i64
}

son.fun @over : () -> i64 {
  %s = son.start
  %five = arith.constant 5 : index
  %xs = trikeshed.series %five : !trikeshed.series<i64> {
  ^bb0(%k: index):
    %k64 = arith.index_cast %k : index to i64
    %sq = arith.muli %k64, %k64 : i64
    trikeshed.yield %sq : i64
  }
  %n = trikeshed.size %xs : !trikeshed.series<i64>
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %zero = arith.constant 0 : i64
  %l = son.loop %s, %body
  %i = son.phi %l, %c0, %i1 : index
  %acc = son.phi %l, %zero, %acc1 : i64
  %more = arith.cmpi ult, %i, %n : index
  %body, %exit = son.if %l, %more
  %x = trikeshed.at %xs[%i] : !trikeshed.series<i64>, index -> i64
  %acc1 = arith.addi %acc, %x : i64
  %i1 = arith.addi %i, %c1 : index
  son.return %exit, %acc : i64
}

// The deontic dialect round-trips: a seat is given its element, holds the cap of it in one scope, hands that down to the
// function whose gate acts by it, and folds the outcome: the size of the frame that was admitted, or which refusal it was.
//
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s
// RUN: mlnix-opt --help | FileCheck %s --check-prefix=HELP

// HELP: deontic
// HELP: mvs
// HELP: uring

!seat = !kir.type<"borg.trikeshed.userspace.FunctionalUringFacade">
!cap = !deontic.cap<!seat>
!frame = !trikeshed.series<i8>
!sent = !deontic.outcome<!frame, !deontic.failure>

// CHECK: deontic.policy @ring1_net "<PolicySet/>"
deontic.policy @ring1_net "<PolicySet/>"

// CHECK-LABEL: func.func @send(
// CHECK: deontic.gate %{{.*}}, %{{.*}}, %{{.*}} by @ring1_net else drop : <!kir.type<"borg.trikeshed.userspace.FunctionalUringFacade">>, !trikeshed.series<i8> -> <!trikeshed.series<i8>, !deontic.failure>
func.func @send(%cap: !cap, %frame: !frame, %credit: index) -> !sent {
  %gate = deontic.gate %cap, %frame, %credit by @ring1_net else drop : !cap, !frame -> !sent
  return %gate : !sent
}

// CHECK-LABEL: func.func @seat(
// CHECK: deontic.with_layer %{{.*}} : !kir.type<"borg.trikeshed.userspace.FunctionalUringFacade"> -> index {
// CHECK: ^bb0(%[[CAP:.*]]: !deontic.cap<!kir.type<"borg.trikeshed.userspace.FunctionalUringFacade">>):
// CHECK: func.call @send(%[[CAP]],
// CHECK: deontic.outcomeFold %{{.*}} : <!trikeshed.series<i8>, !deontic.failure> -> index {
// CHECK: deontic.yield %{{.*}} : index
// CHECK: deontic.failure_kind %{{.*}} : !deontic.failure -> index
func.func @seat(%facade: !seat, %frame: !frame, %credit: index) -> index {
  %n = deontic.with_layer %facade : !seat -> index {
  ^bb0(%cap: !cap):
    %sent = func.call @send(%cap, %frame, %credit) : (!cap, !frame, index) -> !sent
    %k = deontic.outcomeFold %sent : !sent -> index {
    ^bb0(%ok: !frame):
      %size = trikeshed.size %ok : !frame
      deontic.yield %size : index
    }, {
    ^bb0(%refused: !deontic.failure):
      %kind = deontic.failure_kind %refused : !deontic.failure -> index
      deontic.yield %kind : index
    }
    deontic.yield %k : index
  }
  return %n : index
}

// A gate in the scope itself, and a scope that gives nothing.
// CHECK-LABEL: func.func @quiet(
// CHECK: deontic.with_layer %{{.*}} : !kir.type<"borg.trikeshed.userspace.FunctionalUringFacade"> {
// CHECK: deontic.gate %{{.*}} by @ring1_net else escalate_to_pony
func.func @quiet(%facade: !seat, %frame: !frame, %credit: index) {
  deontic.with_layer %facade : !seat {
  ^bb0(%cap: !cap):
    %gate = deontic.gate %cap, %frame, %credit by @ring1_net else escalate_to_pony : !cap, !frame -> !sent
  }
  return
}

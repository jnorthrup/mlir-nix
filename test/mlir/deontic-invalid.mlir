// What the deontic dialect refuses (include/NixDialect/DeonticOps.td), each at the op that breaks its law.  A gate acts by
// a cap that its scope holds, under a policy of its module, and admits the value it was given.
//
// RUN: mlnix-opt %s --split-input-file --verify-diagnostics

!cap = !deontic.cap<i1>
!sent = !deontic.outcome<i8, !deontic.failure>
deontic.policy @p "<PolicySet/>"
func.func @a_forged_cap(%word: i64, %frame: i8, %credit: index) {
  %cap = builtin.unrealized_conversion_cast %word : i64 to !cap
  // expected-error @+1 {{acts by a cap that a deontic.with_layer gave or its function was handed, not one that an op made}}
  %gate = deontic.gate %cap, %frame, %credit by @p else drop : !cap, i8 -> !sent
  return
}

// -----

!cap = !deontic.cap<i1>
!sent = !deontic.outcome<i8, !deontic.failure>
deontic.policy @p "<PolicySet/>"
func.func @a_cap_chosen_as_it_runs(%a: !cap, %b: !cap, %c: i1, %frame: i8, %credit: index) {
  cf.cond_br %c, ^bb1(%a : !cap), ^bb1(%b : !cap)
^bb1(%cap: !cap):
  // expected-error @+1 {{acts by a cap that a deontic.with_layer gave or its function was handed, not one that an op made}}
  %gate = deontic.gate %cap, %frame, %credit by @p else drop : !cap, i8 -> !sent
  return
}

// -----

!cap = !deontic.cap<i1>
!sent = !deontic.outcome<i8, !deontic.failure>
func.func @no_such_policy(%cap: !cap, %frame: i8, %credit: index) {
  // expected-error @+1 {{is decided by @p, which is no deontic.policy of this module}}
  %gate = deontic.gate %cap, %frame, %credit by @p else drop : !cap, i8 -> !sent
  return
}

// -----

!cap = !deontic.cap<i1>
!sent = !deontic.outcome<i8, !deontic.failure>
deontic.policy @p "<PolicySet/>"
func.func @a_denial_called_full(%cap: !cap, %frame: i8, %credit: index) {
  // expected-error @+1 {{refuses with drop or escalate_to_pony: channel_full is the want of credit}}
  %gate = deontic.gate %cap, %frame, %credit by @p else channel_full : !cap, i8 -> !sent
  return
}

// -----

!cap = !deontic.cap<i1>
deontic.policy @p "<PolicySet/>"
func.func @another_value_admitted(%cap: !cap, %frame: i8, %credit: index) {
  // expected-error @+1 {{what is admitted is the value}}
  %gate = deontic.gate %cap, %frame, %credit by @p else drop : !cap, i8 -> !deontic.outcome<i16, !deontic.failure>
  return
}

// -----

// expected-error @+1 {{an outcome that is no Ok is a !deontic.failure, not 'i32'}}
func.func private @an_errno(!deontic.outcome<i8, i32>)

// -----

// expected-error @+1 {{an outcome admits a value, not the authority '!deontic.cap<i1>'}}
func.func private @authority_admitted(!deontic.outcome<!deontic.cap<i1>, !deontic.failure>)

// -----

!cap = !deontic.cap<i1>
func.func @a_cap_let_out(%element: i1) {
  // expected-error @+1 {{keeps its cap: what a scope holds does not leave it}}
  %out = deontic.with_layer %element : i1 -> !cap {
  ^bb0(%cap: !cap):
    deontic.yield %cap : !cap
  }
  return
}

// -----

func.func @the_cap_of_another(%element: i1) {
  // expected-error @+1 {{has a region that takes '!deontic.cap<i1>'}}
  deontic.with_layer %element : i1 {
  ^bb0(%cap: !deontic.cap<i2>):
  }
  return
}

// -----

func.func @a_refusal_taken_for_a_value(%sent: !deontic.outcome<i8, !deontic.failure>) {
  // expected-error @+1 {{has a region that takes '!deontic.failure'}}
  deontic.outcomeFold %sent : !deontic.outcome<i8, !deontic.failure> {
  ^bb0(%ok: i8):
  }, {
  ^bb0(%refused: i8):
  }
  return
}

// -----

func.func @a_side_that_gives_nothing(%sent: !deontic.outcome<i8, !deontic.failure>) -> i8 {
  // expected-error @+1 {{gives what its regions yield}}
  %x = deontic.outcomeFold %sent : !deontic.outcome<i8, !deontic.failure> -> i8 {
  ^bb0(%ok: i8):
    deontic.yield %ok : i8
  }, {
  ^bb0(%refused: !deontic.failure):
  }
  return %x : i8
}

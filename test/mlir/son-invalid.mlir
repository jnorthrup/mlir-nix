// A defer binds as many captures as its body takes, and names a body.  A graph's node reads itself through a phi alone.
// RUN: mlnix-opt %s --son-schedule --split-input-file --verify-diagnostics

son.pool @bodies {
  son.body @row0 captures 1 lambda {arg_name = "x"} {
  ^bb0(%k: !nix.value, %x: !nix.value):
    nix.return %x
  }
}
nix.expr @a {
  %k = nix.int 1
  // expected-error @+1 {{binds 2 captures, the body takes 1}}
  %f = son.defer @bodies::@row0(%k, %k)
  nix.return %f : (!nix.value) -> !nix.value
}

// -----

nix.expr @b {
  %k = nix.int 1
  // expected-error @+1 {{which is no son.body}}
  %f = son.defer @bodies::@nowhere(%k)
  nix.return %f : (!nix.value) -> !nix.value
}

// -----

son.pool @bodies {
  // expected-error @+1 {{takes its captures and then the lambda's argument: 2 block arguments}}
  son.body @row0 captures 1 lambda {arg_name = "x"} {
  ^bb0(%x: !nix.value):
    nix.return %x
  }
}

// -----

son.fun @graph_fun : () -> i64 {
  %s = son.start
  %c = arith.constant 1 : i64
  son.return %s, %c : i64
}
func.func @graph_no_fun() {
  // expected-error @+1 {{projects a son.fun: @nowhere is no son.fun of this module}}
  %nodes, %from, %to = son.graph @nowhere : -> !trikeshed.cursor<"SonNode", [i32, i32, i32]>, !trikeshed.series<i32>, !trikeshed.series<i32>
  return
}

// -----

son.fun @graph_fun : () -> i64 {
  %s = son.start
  %c = arith.constant 1 : i64
  son.return %s, %c : i64
}
func.func @graph_bad_schema() {
  // expected-error @+1 {{gives the nodes as !trikeshed.cursor<"SonNode", [i32, i32, i32]>}}
  %nodes, %from, %to = son.graph @graph_fun : -> !trikeshed.cursor<"Other", [i32]>, !trikeshed.series<i32>, !trikeshed.series<i32>
  return
}

// -----

son.fun @round : (i64) -> i64 {
^bb0(%n: i64):
  %s = son.start
  // expected-error @+1 {{reads itself without a phi between}}
  %a = arith.addi %b, %n : i64
  %b = arith.addi %a, %n : i64
  son.return %s, %a : i64
}

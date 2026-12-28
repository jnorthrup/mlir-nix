// What a Key's token refuses (include/NixDialect/Son.td, son.fun and son.effect).  Without the token there is no effect: the
// verifier says so of each op that has one, and of whatever would make a token.  With it, on a path it is taken once and no
// effect is lost: where the paths are known, son-schedule says so.
//
// RUN: mlnix-opt %s --son-schedule --split-input-file --verify-diagnostics

func.func private @submit(i64) -> i64
son.fun @no_token : (i64) -> i64 {
^bb0(%n: i64):
  %s = son.start
  // expected-error @+1 {{has an effect and takes no token}}
  %x = func.call @submit(%n) : (i64) -> i64
  son.return %s, %n : i64
}

// -----

// A read of what a submit changes is no less an effect.
son.fun @read : (!son.token<"demo.Ring.Key">, !trikeshed.lane<ring 4, i64>) -> (!son.token<"demo.Ring.Key">, index) {
^bb0(%t: !son.token<"demo.Ring.Key">, %ring: !trikeshed.lane<ring 4, i64>):
  %s = son.start
  // expected-error @+1 {{has an effect and takes no token}}
  %n = trikeshed.size %ring : !trikeshed.lane<ring 4, i64>
  son.return %s, %t, %n : !son.token<"demo.Ring.Key">, index
}

// -----

// Nor does it hide in the region of an op that has none.
func.func private @submit(i64) -> i64
son.fun @inside : (index) -> i64 {
^bb0(%n: index):
  %s = son.start
  %zero = arith.constant 0 : i64
  %xs = trikeshed.series %n : !trikeshed.series<i64> {
  ^bb0(%k: index):
    %k64 = arith.index_cast %k : index to i64
    // expected-error @+1 {{has an effect and takes no token}}
    %x = func.call @submit(%k64) : (i64) -> i64
    trikeshed.yield %x : i64
  }
  %sum = trikeshed.fold %xs, %zero : !trikeshed.series<i64>, i64 -> i64 {
  ^bb0(%acc: i64, %x: i64):
    %next = arith.addi %acc, %x : i64
    trikeshed.yield %next : i64
  }
  son.return %s, %sum : i64
}

// -----

func.func private @submit(i64) -> i64
son.fun @made : (i64) -> i64 {
^bb0(%n: i64):
  %s = son.start
  // expected-error @+1 {{takes or gives a token: a son.fun is handed a Key's first}}
  %t = builtin.unrealized_conversion_cast %n : i64 to !son.token<"demo.Ring.Key">
  %u, %x = son.effect %t : !son.token<"demo.Ring.Key"> -> i64 {
    %y = func.call @submit(%n) : (i64) -> i64
    trikeshed.yield %y : i64
  }
  %v = son.effect %u : !son.token<"demo.Ring.Key"> {
  }
  son.return %s, %x : i64
}

// -----

func.func private @keep(!son.token<"demo.Ring.Key">)
son.fun @let_out : (!son.token<"demo.Ring.Key">) -> !son.token<"demo.Ring.Key"> {
^bb0(%t: !son.token<"demo.Ring.Key">):
  %s = son.start
  %u = son.effect %t : !son.token<"demo.Ring.Key"> {
    // expected-error @+1 {{takes or gives a token}}
    func.call @keep(%t) : (!son.token<"demo.Ring.Key">) -> ()
  }
  son.return %s, %u : !son.token<"demo.Ring.Key">
}

// -----

// expected-error @+1 {{is handed one token a Key and gives each back}}
son.fun @two_of_a_key : (!son.token<"demo.Ring.Key">, !son.token<"demo.Ring.Key">) -> (!son.token<"demo.Ring.Key">, !son.token<"demo.Ring.Key">) {
^bb0(%t: !son.token<"demo.Ring.Key">, %u: !son.token<"demo.Ring.Key">):
  %s = son.start
  son.return %s, %t, %u : !son.token<"demo.Ring.Key">, !son.token<"demo.Ring.Key">
}

// -----

// expected-error @+1 {{is handed one token a Key and gives each back}}
son.fun @kept : (!son.token<"demo.Ring.Key">) -> () {
^bb0(%t: !son.token<"demo.Ring.Key">):
  %s = son.start
  son.return %s
}

// -----

func.func private @submit(i64) -> i64
son.fun @dropped : (!son.token<"demo.Ring.Key">, i64) -> !son.token<"demo.Ring.Key"> {
^bb0(%t: !son.token<"demo.Ring.Key">, %n: i64):
  %s = son.start
  // expected-error @+1 {{gives a token that nothing takes: the effect would be lost}}
  %u = son.effect %t : !son.token<"demo.Ring.Key"> {
    %x = func.call @submit(%n) : (i64) -> i64
  }
  son.return %s, %t : !son.token<"demo.Ring.Key">
}

// -----

func.func private @submit(i64) -> i64
son.fun @yields : (!son.token<"demo.Ring.Key">, i64) -> (!son.token<"demo.Ring.Key">, i32) {
^bb0(%t: !son.token<"demo.Ring.Key">, %n: i64):
  %s = son.start
  // expected-error @+1 {{yields ('i64'), and gives ('i32') after its token}}
  %u, %x = son.effect %t : !son.token<"demo.Ring.Key"> -> i32 {
    %y = func.call @submit(%n) : (i64) -> i64
    trikeshed.yield %y : i64
  }
  son.return %s, %u, %x : !son.token<"demo.Ring.Key">, i32
}

// -----

// A token stays its Key's.
son.fun @another_key : (!son.token<"demo.Ring.Key">) -> !son.token<"demo.Ring.Key"> {
^bb0(%t: !son.token<"demo.Ring.Key">):
  %s = son.start
  // expected-error @+1 {{failed to verify that all of {token, next} have same type}}
  %u = "son.effect"(%t) ({
    "trikeshed.yield"() : () -> ()
  }) : (!son.token<"demo.Ring.Key">) -> !son.token<"demo.Log.Key">
  son.return %s, %t : !son.token<"demo.Ring.Key">
}

// -----

// Two sides of a branch may each take the token, but these two are read before it: both would run, in no order.
func.func private @submit(i64) -> i64
son.fun @taken_twice : (!son.token<"demo.Ring.Key">, i64) -> !son.token<"demo.Ring.Key"> {
^bb0(%t: !son.token<"demo.Ring.Key">, %n: i64):
  %s = son.start
  %u, %x = son.effect %t : !son.token<"demo.Ring.Key"> -> i64 {
    %z = func.call @submit(%n) : (i64) -> i64
    trikeshed.yield %z : i64
  }
  // expected-error @+1 {{is given a token that is taken already}}
  %v, %y = son.effect %t : !son.token<"demo.Ring.Key"> -> i64 {
    %z = func.call @submit(%n) : (i64) -> i64
    trikeshed.yield %z : i64
  }
  %less = arith.cmpi slt, %x, %y : i64
  %a, %b = son.if %s, %less
  %r = son.region %a, %b
  %w = son.phi %r, %u, %v : !son.token<"demo.Ring.Key">
  son.return %r, %w : !son.token<"demo.Ring.Key">
}

// -----

// One effect for two of three paths stands above all three, and the third brings the token it has taken.
func.func private @submit(i64) -> i64
son.fun @two_of_three : (!son.token<"demo.Ring.Key">, i64, i1, i1) -> !son.token<"demo.Ring.Key"> {
^bb0(%t: !son.token<"demo.Ring.Key">, %n: i64, %p: i1, %q: i1):
  %s = son.start
  %a, %else = son.if %s, %p
  %b, %c = son.if %else, %q
  %u = son.effect %t : !son.token<"demo.Ring.Key"> {
    %x = func.call @submit(%n) : (i64) -> i64
  }
  // expected-error @+1 {{is given a token that is taken already}}
  %r = son.region %a, %b, %c
  %w = son.phi %r, %u, %u, %t : !son.token<"demo.Ring.Key">
  son.return %r, %w : !son.token<"demo.Ring.Key">
}

// -----

// The effect's value is read, and the return gives back the token from before it.
func.func private @submit(i64) -> i64
son.fun @old_token : (!son.token<"demo.Ring.Key">, i64, i1) -> (!son.token<"demo.Ring.Key">, i64) {
^bb0(%t: !son.token<"demo.Ring.Key">, %n: i64, %p: i1):
  %s = son.start
  %u, %x = son.effect %t : !son.token<"demo.Ring.Key"> -> i64 {
    %y = func.call @submit(%n) : (i64) -> i64
    trikeshed.yield %y : i64
  }
  %a, %b = son.if %s, %p
  %r = son.region %a, %b
  %unread = son.phi %r, %u, %t : !son.token<"demo.Ring.Key">
  // expected-error @+1 {{is given a token that is taken already}}
  son.return %r, %t, %x : !son.token<"demo.Ring.Key">, i64
}

// -----

// The loop carries the token round, and the return gives back the one from before the loop.
func.func private @submit(i64) -> i64
son.fun @lost_in_a_loop : (!son.token<"demo.Ring.Key">, i64) -> !son.token<"demo.Ring.Key"> {
^bb0(%t: !son.token<"demo.Ring.Key">, %n: i64):
  %s = son.start
  %zero = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %l = son.loop %s, %body
  %i = son.phi %l, %zero, %i1 : i64
  %u = son.phi %l, %t, %v : !son.token<"demo.Ring.Key">
  %more = arith.cmpi slt, %i, %n : i64
  %body, %exit = son.if %l, %more
  // expected-error @+1 {{would be lost: its token comes to no son.return that control reaches}}
  %v = son.effect %u : !son.token<"demo.Ring.Key"> {
    %x = func.call @submit(%i) : (i64) -> i64
  }
  %i1 = arith.addi %i, %one : i64
  son.return %exit, %t : !son.token<"demo.Ring.Key">
}

// -----

// A phi of nothing but itself is no token of the Key's.
func.func private @submit(i64) -> i64
son.fun @from_nowhere : (!son.token<"demo.Ring.Key">, i64) -> !son.token<"demo.Ring.Key"> {
^bb0(%t: !son.token<"demo.Ring.Key">, %n: i64):
  %s = son.start
  %zero = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  // expected-error @+1 {{is given a token that is taken already}}
  %l = son.loop %s, %body
  %i = son.phi %l, %zero, %i1 : i64
  %u = son.phi %l, %u, %v : !son.token<"demo.Ring.Key">
  %more = arith.cmpi slt, %i, %n : i64
  %body, %exit = son.if %l, %more
  %v = son.effect %u : !son.token<"demo.Ring.Key"> {
    %x = func.call @submit(%i) : (i64) -> i64
  }
  %i1 = arith.addi %i, %one : i64
  son.return %exit, %u : !son.token<"demo.Ring.Key">
}

// -----

// Nor is one that an effect gives to itself.
func.func private @submit(i64) -> i64
son.fun @from_itself : (!son.token<"demo.Ring.Key">, i64) -> !son.token<"demo.Ring.Key"> {
^bb0(%t: !son.token<"demo.Ring.Key">, %n: i64):
  %s = son.start
  // expected-error @+1 {{reads itself without a phi between}}
  %u = son.effect %u : !son.token<"demo.Ring.Key"> {
    %x = func.call @submit(%n) : (i64) -> i64
  }
  son.return %s, %u : !son.token<"demo.Ring.Key">
}

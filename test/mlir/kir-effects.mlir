// kir effects: an op that can end or throw is not dead because its value is unused.  A generic pass (canonicalize here, and
// the dce, cse and licm the schedule runs) reads `Pure` as "removable when unused" and "movable", so
//  - a kir.return is no Pure op: a `when` used as a statement whose branch returns early must keep that return, and
//  - a kir.type_op that checks (CAST, IMPLICIT_CAST, IMPLICIT_NOTNULL) is no Pure op: its ClassCastException or
//    NullPointerException is an effect, and only the ops that cannot throw (INSTANCEOF, SAFE_CAST, ...) are pure;
//  - a kir.object is no Pure op: the first one runs the object's initializer;
//  - a kir.branch and a kir.catch are parts of their kir.when and kir.try, not dead for having no result: without its `else`
//    a `when` has no value, and without its catch a `try` lets the exception go; and
//  - a kir.while that only reads is a wait.
// cse reads `Pure` as "two that look the same are one", so
//  - what reads state (kir.get_field, kir.cell_get, kir.catch_param) is a read: one before a write or a call and one after are
//    two, and with nothing between them they are one;
//  - what makes a thing of its own (kir.cell, kir.vararg) makes one each time, and
//  - a kir.string_concat calls the toString of its parts, and is no purer than a kir.call.
// RUN: mlnix-opt %s -canonicalize | FileCheck %s
// RUN: mlnix-opt %s -cse | FileCheck %s --check-prefix=CSE

// CHECK-LABEL: kir.func @early
// CHECK: kir.when
// CHECK: kir.return %{{.*}} : !kir.type<"kotlin.Int">
// CHECK: kir.return %{{.*}} : !kir.type<"kotlin.Int">
kir.func @early (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Int"> {
^bb0(%c: !kir.type<"kotlin.Boolean">):
  %w = kir.when : !kir.type<"kotlin.Unit"> {
    kir.branch cond {
      kir.yield %c : !kir.type<"kotlin.Boolean">
    } then {
      %one = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      kir.return %one : !kir.type<"kotlin.Int">
    }
  }
  %two = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
  kir.return %two : !kir.type<"kotlin.Int">
}

// CHECK-LABEL: kir.func @cast
// CHECK: kir.type_op "CAST"
kir.func @cast (!kir.type<"kotlin.Any">) -> !kir.type<"kotlin.Int"> {
^bb0(%a: !kir.type<"kotlin.Any">):
  %s = kir.type_op "CAST" %a : !kir.type<"kotlin.Any"> to "kotlin.String" -> !kir.type<"kotlin.String">
  %two = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
  kir.return %two : !kir.type<"kotlin.Int">
}

// CHECK-LABEL: kir.func @notnull
// CHECK: kir.type_op "IMPLICIT_NOTNULL"
kir.func @notnull (!kir.type<"kotlin.String?">) -> !kir.type<"kotlin.Int"> {
^bb0(%a: !kir.type<"kotlin.String?">):
  %s = kir.type_op "IMPLICIT_NOTNULL" %a : !kir.type<"kotlin.String?"> to "kotlin.String" -> !kir.type<"kotlin.String">
  %two = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
  kir.return %two : !kir.type<"kotlin.Int">
}

// CHECK-LABEL: kir.func @instanceof
// CHECK-NOT: kir.type_op
// CHECK: kir.return
kir.func @instanceof (!kir.type<"kotlin.Any">) -> !kir.type<"kotlin.Int"> {
^bb0(%a: !kir.type<"kotlin.Any">):
  %b = kir.type_op "INSTANCEOF" %a : !kir.type<"kotlin.Any"> to "kotlin.String" -> !kir.type<"kotlin.Boolean">
  %two = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
  kir.return %two : !kir.type<"kotlin.Int">
}

// The initializer runs though nothing reads the object.
// CHECK-LABEL: kir.func @started
// CHECK: kir.object "demo.Registry"
kir.func @started () -> !kir.type<"kotlin.Unit"> {
  %o = kir.object "demo.Registry" : !kir.type<"demo.Registry">
  %u = kir.const unit -> !kir.type<"kotlin.Unit">
  kir.return %u : !kir.type<"kotlin.Unit">
}

// A ring's in-flight count, read before a submit and after it, and once more with nothing between.
// CSE-LABEL: kir.func @in_flight
// CSE: %[[BEFORE:.*]] = kir.get_field "demo.Ring.inFlight"
// CSE: kir.call "demo.Ring.submit()"
// CSE: %[[AFTER:.*]] = kir.get_field "demo.Ring.inFlight"
// CSE-NOT: kir.get_field
// CSE: kir.call "demo.three(kotlin.Int,kotlin.Int,kotlin.Int)"(%[[BEFORE]], %[[AFTER]], %[[AFTER]])
kir.func @in_flight (!kir.type<"demo.Ring">) -> !kir.type<"kotlin.Int"> {
^bb0(%q: !kir.type<"demo.Ring">):
  %a = kir.get_field "demo.Ring.inFlight" %q : !kir.type<"demo.Ring"> -> !kir.type<"kotlin.Int">
  %u = kir.call "demo.Ring.submit()"(%q) : (!kir.type<"demo.Ring">) -> !kir.type<"kotlin.Unit">
  %b = kir.get_field "demo.Ring.inFlight" %q : !kir.type<"demo.Ring"> -> !kir.type<"kotlin.Int">
  %c = kir.get_field "demo.Ring.inFlight" %q : !kir.type<"demo.Ring"> -> !kir.type<"kotlin.Int">
  %r = kir.call "demo.three(kotlin.Int,kotlin.Int,kotlin.Int)"(%a, %b, %c) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
  kir.return %r : !kir.type<"kotlin.Int">
}

// Two vars that begin with one value: a write to the first is not read from the second, nor from before it.
// CSE-LABEL: kir.func @cells
// CSE: %[[X:.*]] = kir.cell %arg0
// CSE: %[[Y:.*]] = kir.cell %arg0
// CSE: %[[OLD:.*]] = kir.cell_get %[[X]]
// CSE: kir.cell_set %[[X]]
// CSE: %[[NEW:.*]] = kir.cell_get %[[X]]
// CSE: %[[OTHER:.*]] = kir.cell_get %[[Y]]
// CSE: kir.call "demo.three(kotlin.Int,kotlin.Int,kotlin.Int)"(%[[OLD]], %[[NEW]], %[[OTHER]])
kir.func @cells (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
^bb0(%n: !kir.type<"kotlin.Int">):
  %x = kir.cell %n : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
  %y = kir.cell %n : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
  %a = kir.cell_get %x : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
  %two = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
  kir.cell_set %x, %two : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
  %b = kir.cell_get %x : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
  %c = kir.cell_get %y : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
  %r = kir.call "demo.three(kotlin.Int,kotlin.Int,kotlin.Int)"(%a, %b, %c) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
  kir.return %r : !kir.type<"kotlin.Int">
}

// CSE-LABEL: kir.func @arrays
// CSE-COUNT-2: kir.vararg
kir.func @arrays (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {
^bb0(%n: !kir.type<"kotlin.Int">):
  %a = kir.vararg %n : !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.IntArray">
  %b = kir.vararg %n : !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.IntArray">
  %r = kir.call "kotlin.internal.ir.EQEQEQ(kotlin.Any?,kotlin.Any?)"(%a, %b) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Boolean">
  kir.return %r : !kir.type<"kotlin.Boolean">
}

// CSE-LABEL: kir.func @text
// CSE: kir.string_concat
// CSE: kir.call "demo.Ring.submit()"
// CSE: kir.string_concat
kir.func @text (!kir.type<"demo.Ring">) -> !kir.type<"kotlin.Boolean"> {
^bb0(%q: !kir.type<"demo.Ring">):
  %a = kir.string_concat %q : !kir.type<"demo.Ring"> -> !kir.type<"kotlin.String">
  %u = kir.call "demo.Ring.submit()"(%q) : (!kir.type<"demo.Ring">) -> !kir.type<"kotlin.Unit">
  %b = kir.string_concat %q : !kir.type<"demo.Ring"> -> !kir.type<"kotlin.String">
  %r = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%a, %b) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Boolean">
  kir.return %r : !kir.type<"kotlin.Boolean">
}

// A catch inside a catch has an exception of its own.
// CSE-LABEL: kir.func @caught
// CSE: %[[OUTER:.*]] = kir.catch_param
// CSE: kir.call "demo.told(java.lang.Exception)"(%[[OUTER]])
// CSE: %[[INNER:.*]] = kir.catch_param
// CSE: kir.call "demo.told(java.lang.Exception)"(%[[INNER]])
kir.func @caught () -> !kir.type<"kotlin.Unit"> {
  %t = kir.try : !kir.type<"kotlin.Unit"> {
    %x = kir.call "demo.submit()"() : () -> !kir.type<"kotlin.Unit">
    kir.yield %x : !kir.type<"kotlin.Unit">
  } {
    kir.catch "java.lang.Exception" {
      %e = kir.catch_param : !kir.type<"java.lang.Exception">
      %p = kir.call "demo.told(java.lang.Exception)"(%e) : (!kir.type<"java.lang.Exception">) -> !kir.type<"kotlin.Unit">
      %i = kir.try : !kir.type<"kotlin.Unit"> {
        %x = kir.call "demo.submit()"() : () -> !kir.type<"kotlin.Unit">
        kir.yield %x : !kir.type<"kotlin.Unit">
      } {
        kir.catch "java.lang.Exception" {
          %f = kir.catch_param : !kir.type<"java.lang.Exception">
          %q = kir.call "demo.told(java.lang.Exception)"(%f) : (!kir.type<"java.lang.Exception">) -> !kir.type<"kotlin.Unit">
          kir.yield %q : !kir.type<"kotlin.Unit">
        }
      }
      kir.yield %i : !kir.type<"kotlin.Unit">
    }
  }
  kir.return %t : !kir.type<"kotlin.Unit">
}

// The branch and the catch that only give a value.
// CHECK-LABEL: kir.func @parts
// CHECK: kir.when
// CHECK-COUNT-2: kir.branch
// CHECK: kir.catch "java.lang.Exception"
// CSE-LABEL: kir.func @parts
// CSE: kir.when
// CSE-COUNT-2: kir.branch
// CSE: kir.catch "java.lang.Exception"
kir.func @parts (!kir.type<"kotlin.Boolean">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
^bb0(%c: !kir.type<"kotlin.Boolean">, %n: !kir.type<"kotlin.Int">):
  %w = kir.when : !kir.type<"kotlin.Int"> {
    kir.branch cond {
      kir.yield %c : !kir.type<"kotlin.Boolean">
    } then {
      %x = kir.call "demo.submit()"() : () -> !kir.type<"kotlin.Int">
      kir.yield %x : !kir.type<"kotlin.Int">
    }
    kir.branch cond {
      %true = kir.const true -> !kir.type<"kotlin.Boolean">
      kir.yield %true : !kir.type<"kotlin.Boolean">
    } then {
      kir.yield %n : !kir.type<"kotlin.Int">
    }
  }
  %t = kir.try : !kir.type<"kotlin.Int"> {
    %y = kir.call "demo.submit()"() : () -> !kir.type<"kotlin.Int">
    kir.yield %y : !kir.type<"kotlin.Int">
  } {
    kir.catch "java.lang.Exception" {
      kir.yield %w : !kir.type<"kotlin.Int">
    }
  }
  kir.return %t : !kir.type<"kotlin.Int">
}

// CHECK-LABEL: kir.func @wait
// CHECK: kir.while
kir.func @wait (!kir.type<"demo.Ring">) -> !kir.type<"kotlin.Unit"> {
^bb0(%q: !kir.type<"demo.Ring">):
  %l = kir.while : !kir.type<"kotlin.Unit"> cond {
    %b = kir.get_field "demo.Ring.busy" %q : !kir.type<"demo.Ring"> -> !kir.type<"kotlin.Boolean">
    kir.yield %b : !kir.type<"kotlin.Boolean">
  } body {
    %u = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.yield %u : !kir.type<"kotlin.Unit">
  }
  %u = kir.const unit -> !kir.type<"kotlin.Unit">
  kir.return %u : !kir.type<"kotlin.Unit">
}

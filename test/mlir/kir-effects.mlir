// kir effects: an op that can end or throw is not dead because its value is unused.  A generic pass (canonicalize here, and
// the dce, cse and licm the schedule runs) reads `Pure` as "removable when unused" and "movable", so
//  - a kir.return is no Pure op: a `when` used as a statement whose branch returns early must keep that return, and
//  - a kir.type_op that checks (CAST, IMPLICIT_CAST, IMPLICIT_NOTNULL) is no Pure op: its ClassCastException or
//    NullPointerException is an effect, and only the ops that cannot throw (INSTANCEOF, SAFE_CAST, ...) are pure.
// RUN: mlnix-opt %s -canonicalize | FileCheck %s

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

// RUN: mlnix-opt %s --kir-peephole | FileCheck %s

// kir's sea of nodes, stage 3 (peepholes): a cell read right after its write takes the value written, and a conversion of
// a value to its own type is the value.  A read after something else (here a call) stays a read.
//   fun f(a: Int): Int { var s = a; s = a + 1; val t = s; g(); return t + s.toInt() }
// CHECK-LABEL: kir.func @"t.f(kotlin.Int)"
// CHECK: %[[P:.*]] = kir.call "kotlin.Int.plus(kotlin.Int)"
// CHECK-NEXT: kir.cell_set %{{.*}}, %[[P]]
// CHECK-NEXT: kir.call "t.g()"
// CHECK-NEXT: %[[R:.*]] = kir.cell_get
// CHECK-NOT: kotlin.Int.toInt()
// CHECK: kir.call "kotlin.Int.plus(kotlin.Int)"(%[[P]], %[[R]])
module {
  kir.func @"t.f(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%a: !kir.type<"kotlin.Int">):
    %s = kir.cell %a : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %one = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %p = kir.call "kotlin.Int.plus(kotlin.Int)"(%a, %one) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.cell_set %s, %p : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %t = kir.cell_get %s : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %u = kir.call "t.g()"() : () -> !kir.type<"kotlin.Unit">
    %r = kir.cell_get %s : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %i = kir.call "kotlin.Int.toInt()"(%r) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %q = kir.call "kotlin.Int.plus(kotlin.Int)"(%t, %i) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %q : !kir.type<"kotlin.Int">
  }
}

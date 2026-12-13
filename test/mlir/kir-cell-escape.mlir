// RUN: mlnix-opt %s --kir-defer --kir-cell-escape | FileCheck %s
// RUN: mlnix-opt %s > %t.a && mlnix-opt %s --kir-defer --kir-cell-escape --son-mint > %t.b && diff %t.a %t.b

// kir's sea of nodes, stage 2 (escape analysis): a cell read and written only by its own frame stays a local; one a lambda
// captures (a son.defer operand once deferred) escapes.  Two sibling loops reuse the printer's names; each cell is decided
// by its own uses, never by a name.
//   fun f(n: Int): Int { var s = 0; var k = 0; val g = { k }; while (s < n) s += 1; return s + g() }
// CHECK-LABEL: kir.func @"t.f(kotlin.Int)"
// CHECK: kir.cell %{{.*}} : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int"> {escapes = false}
// CHECK: kir.cell %{{.*}} : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int"> {escapes = true}
module {
  kir.func @"t.f(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%n: !kir.type<"kotlin.Int">):
    %z = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %s = kir.cell %z : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %k = kir.cell %z : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %g = kir.lambda () -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function0<kotlin.Int>"> {
      %kv = kir.cell_get %k : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      kir.return %kv : !kir.type<"kotlin.Int">
    }
    %w = kir.while : !kir.type<"kotlin.Unit"> cond {
      %a = kir.cell_get %s : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %c = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%a, %n) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean">
      kir.yield %c : !kir.type<"kotlin.Boolean">
    } body {
      %b = kir.cell_get %s : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %one = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %p = kir.call "kotlin.Int.plus(kotlin.Int)"(%b, %one) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      kir.cell_set %s, %p : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    }
    %r = kir.cell_get %s : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %gv = kir.call "kotlin.Function0.invoke()"(%g) : (!kir.type<"kotlin.Function0<kotlin.Int>">) -> !kir.type<"kotlin.Int">
    %t = kir.call "kotlin.Int.plus(kotlin.Int)"(%r, %gv) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %t : !kir.type<"kotlin.Int">
  }
}

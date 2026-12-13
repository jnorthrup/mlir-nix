// RUN: mlnix-opt %s --kir-suspend-live | FileCheck %s
// RUN: mlnix-opt %s > %t.a && mlnix-opt %s --kir-suspend-live --son-mint > %t.b && diff %t.a %t.b

// kir's sea of nodes, stage 1 (lifecycle and async): before each suspending call, the values the coroutine reads after it
// resumes.  %x is read after the first yield, %n by the loop's next iteration; %t (the first yield's argument, read
// nowhere after) and %u (defined after) are not kept.
//   sequence { var i = 0; val x = 7; while (i < n) { yield(i); i += x }; yield(-1) }
// CHECK-LABEL: kir.func @"t.f(kotlin.Int,S)"
// CHECK: son.live(%arg0, %arg1, %{{.*}}, %{{.*}} :
// CHECK-NEXT: kir.call "s.yield(kotlin.Int)"
// CHECK: son.live()
// CHECK-NEXT: kir.call "s.yield(kotlin.Int)"
module {
  kir.func @"t.f(kotlin.Int,S)" (!kir.type<"kotlin.Int">, !kir.type<"S">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%n: !kir.type<"kotlin.Int">, %s: !kir.type<"S">):
    %z = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %i = kir.cell %z : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %x = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    %w = kir.while : !kir.type<"kotlin.Unit"> cond {
      %a = kir.cell_get %i : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %c = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%a, %n) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean">
      kir.yield %c : !kir.type<"kotlin.Boolean">
    } body {
      %t = kir.cell_get %i : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %y = kir.call "s.yield(kotlin.Int)"(%s, %t) : (!kir.type<"S">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {suspend}
      %b = kir.cell_get %i : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %p = kir.call "kotlin.Int.plus(kotlin.Int)"(%b, %x) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      kir.cell_set %i, %p : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    }
    %m = kir.const -1 : i32 -> !kir.type<"kotlin.Int">
    %y2 = kir.call "s.yield(kotlin.Int)"(%s, %m) : (!kir.type<"S">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {suspend}
    %u = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %u : !kir.type<"kotlin.Unit">
  }
}

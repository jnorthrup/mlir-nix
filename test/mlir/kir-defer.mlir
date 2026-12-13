// RUN: mlnix-opt %s --kir-defer | FileCheck %s
// RUN: mlnix-opt %s --kir-defer --son-mint | FileCheck %s --check-prefix=MINT
// RUN: mlnix-opt %s > %t.a && mlnix-opt %s --kir-defer --son-mint > %t.b && diff %t.a %t.b

// kir's sea of nodes, Stage 0: the identity schedule.  kir-defer makes each kir.lambda body a son.pool row closed over what
// it reads of the enclosing function (here the parameter %v0), and the lambda a son.defer; son-mint puts it back, exactly.
//   fun f(a: Int): Int { val g = { y: Int -> y + a }; return g(1) }
// CHECK-LABEL: kir.func @"t.f(kotlin.Int)"
// CHECK: %[[D:.*]] = son.defer @bodies::@row0(%arg0 : !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">
// CHECK: kir.call "kotlin.Function1.invoke(P1 of kotlin.Function1)"(%[[D]],
// CHECK: son.pool @bodies
// CHECK: son.body @row0 captures 1 lambda {function_type = (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">} attributes {origin = "kir.lambda"}
// CHECK: ^bb0(%arg0: !kir.type<"kotlin.Int">, %arg1: !kir.type<"kotlin.Int">):
// CHECK: kir.call "kotlin.Int.plus(kotlin.Int)"(%arg1, %arg0)
// MINT-NOT: son.
// MINT: kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as
module {
  kir.func @"t.f(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v2 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
    ^bb0(%v3: !kir.type<"kotlin.Int">):
      %v4 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v3, %v0) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      kir.return %v4 : !kir.type<"kotlin.Int">
    }
    %v5 = kir.const 1 -> !kir.type<"kotlin.Int">
    %v6 = kir.call "kotlin.Function1.invoke(P1 of kotlin.Function1)"(%v2, %v5) : (!kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %v6 : !kir.type<"kotlin.Int">
  }
}

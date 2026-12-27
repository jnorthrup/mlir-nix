// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// Lambdas as values: each `kir.lambda` is lifted to a function taking its closure pointer first (class id at 0, captures
// from byte 16) and its parameters after, and `Function1.invoke` dispatches on the closure's class id.  The kir is
// the importer's, with no change to the Kotlin.
//
//   package demo
//   fun main() {
//       val inc: (Int) -> Int = { x -> x + 1 }
//       println(inc(41))
//       val twice: (Int) -> Int = { x: Int -> x * 2 }
//       println(twice(21))
//   }
//
// The JVM run prints: 42, 42
//
// CHECK: module attributes {kir.to_std = "1 written, 0 kept as kir"}
// CHECK-LABEL: func.func @main()
// CHECK: call @__kir_lambda_0(%{{.*}}, %{{.*}}) : (!llvm.ptr, i32) -> i32
// CHECK: call @__kir_dispatch_0(%{{.*}}, %{{.*}}) : (!llvm.ptr, i32) -> i32
// CHECK-LABEL: func.func @__kir_lambda_0(%{{.*}}: !llvm.ptr, %{{.*}}: i32) -> i32
// CHECK-LABEL: func.func @__kir_lambda_1(%{{.*}}: !llvm.ptr, %{{.*}}: i32) -> i32
// CHECK-LABEL: func.func @__kir_dispatch_0(%{{.*}}: !llvm.ptr, %{{.*}}: i32) -> i32
// CHECK: arith.constant 2 : i32
// CHECK: call @__kir_lambda_0(%{{.*}}, %{{.*}}) : (!llvm.ptr, i32) -> i32
// CHECK: arith.constant 3 : i32
// CHECK: call @__kir_lambda_1(%{{.*}}, %{{.*}}) : (!llvm.ptr, i32) -> i32
// CHECK: llvm.unreachable
// OUT: 42
// OUT-NEXT: 42
module {
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo9Kt"} {
  ^bb0:
    %v0 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
    ^bb0(%v1: !kir.type<"kotlin.Int">):
      %v2 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v3 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v1, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      kir.return %v3 : !kir.type<"kotlin.Int">
    }
    %v4 = kir.const 41 : i32 -> !kir.type<"kotlin.Int">
    %v5 = kir.call "kotlin.Function1.invoke(P1 of kotlin.Function1)"(%v0, %v4) : (!kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "INVOKE"}
    %v6 = kir.call "kotlin.io.println(kotlin.Int)"(%v5) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v7 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
    ^bb0(%v8: !kir.type<"kotlin.Int">):
      %v9 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v10 = kir.call "kotlin.Int.times(kotlin.Int)"(%v8, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
      kir.return %v10 : !kir.type<"kotlin.Int">
    }
    %v11 = kir.const 21 : i32 -> !kir.type<"kotlin.Int">
    %v12 = kir.call "kotlin.Function1.invoke(P1 of kotlin.Function1)"(%v7, %v11) : (!kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "INVOKE"}
    %v13 = kir.call "kotlin.io.println(kotlin.Int)"(%v12) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v14 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v14 : !kir.type<"kotlin.Unit">
  }
}

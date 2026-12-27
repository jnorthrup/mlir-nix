// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts > $d/run.mlir && { mlir-runner -O2 $d/run.mlir -e main -entry-point-result=void > $d/out.txt; code=$?; } && test $code = 1 && FileCheck %s --check-prefix=OUT < $d/out.txt

// Exceptions: a Kotlin program as TrikeShed's kir plugin imports it, with no change to the Kotlin.  `guarded` throws
// IllegalArgumentException inside a try and catches it; `checked` calls kotlin.check with a lazy message; main calls
// checked(0), whose exception is not caught.  The pending exception is @__kir_exception: after every call a lowered
// function checks it, and either goes to the catch block of the try it is in or leaves the function (main prints the
// uncaught exception and exits with status 1, as the JVM does).
//
//   package demo
//   fun guarded(x: Int): String {
//       try {
//           if (x < 0) throw IllegalArgumentException("negative")
//           return "ok"
//       } catch (e: IllegalArgumentException) {
//           return "caught"
//       }
//   }
//   fun checked(x: Int): String {
//       check(x > 0) { "x must be positive" }
//       return "fine"
//   }
//   fun main() {
//       println(guarded(1))
//       println(guarded(-1))
//       println(checked(2))
//       println(checked(0))
//       println("not reached")
//   }
//
// The JVM run prints: ok, caught, fine, then "Exception in thread \"main\" java.lang.IllegalStateException: x must be
// positive" and exits 1.
//
// CHECK: module attributes {kir.to_std = "3 written, 0 kept as kir"}
// CHECK-LABEL: func.func @guarded(%{{.*}}: i32) -> !llvm.ptr
// CHECK-DAG: call @__kir_make_exception(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK-DAG: call @__kir_exception_matches(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> i1
// CHECK-LABEL: func.func @checked(%{{.*}}: i32) -> !llvm.ptr
// CHECK: call @__kir_lambda_0(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_to_str(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_make_exception(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK-LABEL: func.func @main()
// CHECK: call @__kir_uncaught() : () -> ()
// OUT: ok
// OUT-NEXT: caught
// OUT-NEXT: fine
// OUT-NEXT: Exception in thread "main" java.lang.IllegalStateException: x must be positive
module {
  kir.func @"demo.guarded(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> attributes {facade = "demo/Demo13Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.try : !kir.type<"kotlin.Nothing"> {
      %v2 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v3 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
          %v4 = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%v0, %v3) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LT"}
          kir.yield %v4 : !kir.type<"kotlin.Boolean">
        } then {
          %v5 = kir.const "negative" -> !kir.type<"kotlin.String">
          %v6 = kir.call "java.lang.IllegalArgumentException.<init>(@[FlexibleNullability] kotlin.String?)"(%v5) : (!kir.type<"kotlin.String">) -> !kir.type<"java.lang.IllegalArgumentException">
          kir.throw %v6 : !kir.type<"java.lang.IllegalArgumentException">
        }
      }
      %v7 = kir.const "ok" -> !kir.type<"kotlin.String">
      kir.return %v7 : !kir.type<"kotlin.String">
    } {
      kir.catch "java.lang.IllegalArgumentException" {
        %v8 = kir.catch_param : !kir.type<"java.lang.IllegalArgumentException">
        %v9 = kir.const "caught" -> !kir.type<"kotlin.String">
        kir.return %v9 : !kir.type<"kotlin.String">
      }
    }
    kir.unreachable
  }
  kir.func @"demo.checked(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> attributes {facade = "demo/Demo13Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v0, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
    %v3 = kir.lambda () -> !kir.type<"kotlin.Any"> as !kir.type<"kotlin.Function0<kotlin.Any>"> {
    ^bb0:
      %v4 = kir.const "x must be positive" -> !kir.type<"kotlin.String">
      kir.return %v4 : !kir.type<"kotlin.String">
    }
    %v5 = kir.call "kotlin.check(kotlin.Boolean,kotlin.Function0<kotlin.Any>)"(%v2, %v3) : (!kir.type<"kotlin.Boolean">, !kir.type<"kotlin.Function0<kotlin.Any>">) -> !kir.type<"kotlin.Unit">
    %v6 = kir.const "fine" -> !kir.type<"kotlin.String">
    kir.return %v6 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo13Kt"} {
  ^bb0:
    %v0 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.call "demo.guarded(kotlin.Int)"(%v0) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v2 = kir.call "kotlin.io.println(kotlin.Any?)"(%v1) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v3 = kir.const -1 : i32 -> !kir.type<"kotlin.Int">
    %v4 = kir.call "demo.guarded(kotlin.Int)"(%v3) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v5 = kir.call "kotlin.io.println(kotlin.Any?)"(%v4) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v6 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v7 = kir.call "demo.checked(kotlin.Int)"(%v6) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v8 = kir.call "kotlin.io.println(kotlin.Any?)"(%v7) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v9 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v10 = kir.call "demo.checked(kotlin.Int)"(%v9) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v11 = kir.call "kotlin.io.println(kotlin.Any?)"(%v10) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v12 = kir.const "not reached" -> !kir.type<"kotlin.String">
    %v13 = kir.call "kotlin.io.println(kotlin.Any?)"(%v12) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v14 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v14 : !kir.type<"kotlin.Unit">
  }
}

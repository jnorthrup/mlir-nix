// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts > $d/run.mlir && { mlir-runner -O2 $d/run.mlir -e main -entry-point-result=void > $d/out.txt; code=$?; } && test $code = 1 && FileCheck %s --check-prefix=OUT < $d/out.txt

// Kotlin's inline scopes and guards: let, also, apply, with, takeIf, takeUnless, requireNotNull (with a lazy
// message), as TrikeShed's kir plugin imports them, with no change to the Kotlin.  Each lambda is lifted to a
// closure and called directly; requireNotNull of null makes an IllegalArgumentException, which the last call
// lets reach main (exit status 1, as the JVM).
//
//   package demo
//   class Bag(var n: Int)
//   fun check(x: Int?): Int {
//       val y = requireNotNull(x) { "x is null" }
//       val z = y.let { it + 1 }
//       z.also { println(it) }
//       val w = z.let { a -> a * 2 }
//       return w
//   }
//   fun main() {
//       println(check(4))
//       val kept = 10.takeIf { it > 5 }; println(kept)
//       val dropped = 3.takeUnless { it > 5 }; println(dropped)
//       val bag = Bag(1).apply { n = n + 5 }; println(bag.n)
//       val read = with(bag) { n }; println(read)
//       println("x".let { it + "!" })
//       println(check(null))
//       println("unreached")
//   }
//
// The JVM run prints: 5, 10, 10, 3, 6, 6, x!, then
// "Exception in thread \"main\" java.lang.IllegalArgumentException: x is null" and exits 1.
//
// CHECK: module attributes {kir.to_std = "5 written, 0 kept as kir"}
// CHECK-LABEL: func.func @check(%{{.*}}: !llvm.ptr) -> i32
// CHECK: call @__kir_lambda_{{[0-9]+}}(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK-LABEL: func.func @main()
// CHECK-LABEL: func.func @__kir_lambda_{{[0-9]+}}(%{{.*}}: !llvm.ptr, %{{.*}}: i32) -> i32
// OUT: 5
// OUT-NEXT: 10
// OUT-NEXT: 10
// OUT-NEXT: 3
// OUT-NEXT: 6
// OUT-NEXT: 6
// OUT-NEXT: x!
// OUT-NEXT: Exception in thread "main" java.lang.IllegalArgumentException: x is null
module {
  kir.class @"demo.Bag" ["kotlin.Any"] {
  kir.func @"demo.Bag.<init>(kotlin.Int)" (!kir.type<"demo.Bag">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Bag">, %v1: !kir.type<"kotlin.Int">):
    %v2 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Bag.n" %v0, %v1 : !kir.type<"demo.Bag">, !kir.type<"kotlin.Int">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v4 : !kir.type<"kotlin.Unit">
  }
    kir.field "n" : !kir.type<"kotlin.Int">
  kir.func @"demo.Bag.<get-n>()" (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Bag">):
    %v1 = kir.get_field "demo.Bag.n" %v0 : !kir.type<"demo.Bag"> -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.Bag.<set-n>(kotlin.Int)" (!kir.type<"demo.Bag">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Bag">, %v1: !kir.type<"kotlin.Int">):
    kir.set_field "demo.Bag.n" %v0, %v1 : !kir.type<"demo.Bag">, !kir.type<"kotlin.Int">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  } {kind = "CLASS", superclass = "kotlin.Any"}
  kir.func @"demo.check(kotlin.Int?)" (!kir.type<"kotlin.Int?">) -> !kir.type<"kotlin.Int"> attributes {facade = "demo/Demo29Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int?">):
    %v1 = kir.lambda () -> !kir.type<"kotlin.Any"> as !kir.type<"kotlin.Function0<kotlin.Any>"> {
    ^bb0:
      %v2 = kir.const "x is null" -> !kir.type<"kotlin.String">
      kir.return %v2 : !kir.type<"kotlin.String">
    }
    %v3 = kir.call "kotlin.requireNotNull(T of kotlin.requireNotNull?,kotlin.Function0<kotlin.Any>)"(%v0, %v1) : (!kir.type<"kotlin.Int?">, !kir.type<"kotlin.Function0<kotlin.Any>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.Int"]}
    %v4 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
    ^bb0(%v5: !kir.type<"kotlin.Int">):
      %v6 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v7 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v5, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      kir.return %v7 : !kir.type<"kotlin.Int">
    }
    %v8 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v3, %v4) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.Int", "kotlin.Int"]}
    %v9 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>"> {
    ^bb0(%v10: !kir.type<"kotlin.Int">):
      %v11 = kir.call "kotlin.io.println(kotlin.Int)"(%v10) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v12 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v12 : !kir.type<"kotlin.Unit">
    }
    %v13 = kir.call "kotlin.also(T of kotlin.also,kotlin.Function1<T of kotlin.also, kotlin.Unit>)"(%v8, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.Int"]}
    %v14 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v13 : !kir.type<"kotlin.Int"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v15 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
    ^bb0(%v16: !kir.type<"kotlin.Int">):
      %v17 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v18 = kir.call "kotlin.Int.times(kotlin.Int)"(%v16, %v17) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
      kir.return %v18 : !kir.type<"kotlin.Int">
    }
    %v19 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v8, %v15) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.Int", "kotlin.Int"]}
    kir.return %v19 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo29Kt"} {
  ^bb0:
    %v0 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.call "demo.check(kotlin.Int?)"(%v0) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v2 = kir.call "kotlin.io.println(kotlin.Int)"(%v1) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v3 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
    %v4 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Boolean>"> {
    ^bb0(%v5: !kir.type<"kotlin.Int">):
      %v6 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
      %v7 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v5, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
      kir.return %v7 : !kir.type<"kotlin.Boolean">
    }
    %v8 = kir.call "kotlin.takeIf(T of kotlin.takeIf,kotlin.Function1<T of kotlin.takeIf, kotlin.Boolean>)"(%v3, %v4) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Boolean>">) -> !kir.type<"kotlin.Int?"> {type_args = ["kotlin.Int"]}
    %v9 = kir.call "kotlin.io.println(kotlin.Any?)"(%v8) : (!kir.type<"kotlin.Int?">) -> !kir.type<"kotlin.Unit">
    %v10 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v11 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Boolean>"> {
    ^bb0(%v12: !kir.type<"kotlin.Int">):
      %v13 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
      %v14 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v12, %v13) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
      kir.return %v14 : !kir.type<"kotlin.Boolean">
    }
    %v15 = kir.call "kotlin.takeUnless(T of kotlin.takeUnless,kotlin.Function1<T of kotlin.takeUnless, kotlin.Boolean>)"(%v10, %v11) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Boolean>">) -> !kir.type<"kotlin.Int?"> {type_args = ["kotlin.Int"]}
    %v16 = kir.call "kotlin.io.println(kotlin.Any?)"(%v15) : (!kir.type<"kotlin.Int?">) -> !kir.type<"kotlin.Unit">
    %v17 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v18 = kir.call "demo.Bag.<init>(kotlin.Int)"(%v17) : (!kir.type<"kotlin.Int">) -> !kir.type<"demo.Bag">
    %v19 = kir.lambda (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Unit"> as !kir.type<"@[ExtensionFunctionType] kotlin.Function1<demo.Bag, kotlin.Unit>"> {
    ^bb0(%v20: !kir.type<"demo.Bag">):
      %v21 = kir.call "demo.Bag.<get-n>()"(%v20) : (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
      %v22 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
      %v23 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v21, %v22) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v24 = kir.call "demo.Bag.<set-n>(kotlin.Int)"(%v20, %v23) : (!kir.type<"demo.Bag">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    %v25 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v25 : !kir.type<"kotlin.Unit">
    }
    %v26 = kir.call "kotlin.apply(T of kotlin.apply,@[ExtensionFunctionType] kotlin.Function1<T of kotlin.apply, kotlin.Unit>)"(%v18, %v19) : (!kir.type<"demo.Bag">, !kir.type<"@[ExtensionFunctionType] kotlin.Function1<demo.Bag, kotlin.Unit>">) -> !kir.type<"demo.Bag"> {type_args = ["demo.Bag"]}
    %v27 = kir.call "demo.Bag.<get-n>()"(%v26) : (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v28 = kir.call "kotlin.io.println(kotlin.Int)"(%v27) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v29 = kir.lambda (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> as !kir.type<"@[ExtensionFunctionType] kotlin.Function1<demo.Bag, kotlin.Int>"> {
    ^bb0(%v30: !kir.type<"demo.Bag">):
      %v31 = kir.call "demo.Bag.<get-n>()"(%v30) : (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
      kir.return %v31 : !kir.type<"kotlin.Int">
    }
    %v32 = kir.call "kotlin.with(T of kotlin.with,@[ExtensionFunctionType] kotlin.Function1<T of kotlin.with, R of kotlin.with>)"(%v26, %v29) : (!kir.type<"demo.Bag">, !kir.type<"@[ExtensionFunctionType] kotlin.Function1<demo.Bag, kotlin.Int>">) -> !kir.type<"kotlin.Int"> {type_args = ["demo.Bag", "kotlin.Int"]}
    %v33 = kir.call "kotlin.io.println(kotlin.Int)"(%v32) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v34 = kir.const "x" -> !kir.type<"kotlin.String">
    %v35 = kir.lambda (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> as !kir.type<"kotlin.Function1<kotlin.String, kotlin.String>"> {
    ^bb0(%v36: !kir.type<"kotlin.String">):
      %v37 = kir.const "!" -> !kir.type<"kotlin.String">
      %v38 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v36, %v37) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      kir.return %v38 : !kir.type<"kotlin.String">
    }
    %v39 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v34, %v35) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Function1<kotlin.String, kotlin.String>">) -> !kir.type<"kotlin.String"> {type_args = ["kotlin.String", "kotlin.String"]}
    %v40 = kir.call "kotlin.io.println(kotlin.Any?)"(%v39) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v41 = kir.const unit -> !kir.type<"kotlin.Nothing?">
    %v42 = kir.call "demo.check(kotlin.Int?)"(%v41) : (!kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Int">
    %v43 = kir.call "kotlin.io.println(kotlin.Int)"(%v42) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v44 = kir.const "unreached" -> !kir.type<"kotlin.String">
    %v45 = kir.call "kotlin.io.println(kotlin.Any?)"(%v44) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v46 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v46 : !kir.type<"kotlin.Unit">
  }
}

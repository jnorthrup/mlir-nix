// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/CoroutineRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/CoroutineRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// A suspend function returning a primitive: a Kotlin program as TrikeShed's kir plugin imports it, with no change
// to the Kotlin.  `ask` returns an Int from suspendCoroutine (the continuation is resumed with a boxed Int); the
// suspend call's result is unboxed where it is used.
//
//   package demo
//   import kotlin.coroutines.*
//   suspend fun ask(): Int = suspendCoroutine { c -> c.resume(7) }
//   suspend fun twice(f: Int): Int = f * 2
//   fun main() {
//       var answer: Int = 0
//       val block: suspend () -> Unit = { answer = twice(ask()) }
//       block.startCoroutine(object : Continuation<Unit> {
//           override val context: CoroutineContext = EmptyCoroutineContext
//           override fun resumeWith(result: Result<Unit>) {}
//       })
//       println(answer)
//   }
//
// The JVM run prints: 14
//
// CHECK: module attributes {kir.to_std = "6 written, 0 kept as kir"}
// CHECK-LABEL: func.func @ask(%{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_box_int(%{{.*}}) : (i32) -> !llvm.ptr
// CHECK-LABEL: func.func @twice(%{{.*}}: i32) -> i32
// CHECK-LABEL: func.func @__kir_block_0(
// CHECK: call @ask(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_unbox_int(%{{.*}}) : (!llvm.ptr) -> i32
// CHECK: call @twice(%{{.*}}) : (i32) -> i32
// OUT: 14
module {

  kir.func @"demo.ask()" () -> !kir.type<"kotlin.Int"> attributes {suspend, facade = "demo/Demo21Kt"} {
  ^bb0:
    %v0 = kir.lambda (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.coroutines.Continuation<kotlin.Int>, kotlin.Unit>"> {
    ^bb0(%v1: !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">):
      %v2 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
      %v3 = kir.call "kotlin.coroutines.resume(kotlin.coroutines.Continuation<T of kotlin.coroutines.resume>,T of kotlin.coroutines.resume)"(%v1, %v2) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Int"]}
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v4 : !kir.type<"kotlin.Unit">
    }
    %v5 = kir.call "kotlin.coroutines.suspendCoroutine(kotlin.Function1<kotlin.coroutines.Continuation<T of kotlin.coroutines.suspendCoroutine>, kotlin.Unit>)"(%v0) : (!kir.type<"kotlin.Function1<kotlin.coroutines.Continuation<kotlin.Int>, kotlin.Unit>">) -> !kir.type<"kotlin.Int"> {suspend, type_args = ["kotlin.Int"]}
    kir.return %v5 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.twice(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> attributes {suspend, facade = "demo/Demo21Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.call "kotlin.Int.times(kotlin.Int)"(%v0, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
    kir.return %v2 : !kir.type<"kotlin.Int">
  }
  kir.class @"demo.Demo21Kt$main$1" ["kotlin.coroutines.Continuation<kotlin.Unit>"] {
  kir.func @"demo.Demo21Kt$main$1.<init>()" (!kir.type<"demo.Demo21Kt$main$1">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Demo21Kt$main$1">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Demo21Kt$main$1">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.object "kotlin.coroutines.EmptyCoroutineContext" : !kir.type<"kotlin.coroutines.EmptyCoroutineContext">
    kir.set_field "demo.Demo21Kt$main$1.context" %v0, %v2 : !kir.type<"demo.Demo21Kt$main$1">, !kir.type<"kotlin.coroutines.EmptyCoroutineContext">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v4 : !kir.type<"kotlin.Unit">
  }
    kir.field "context" : !kir.type<"kotlin.coroutines.CoroutineContext"> {final}
  kir.func @"demo.Demo21Kt$main$1.<get-context>()" (!kir.type<"demo.Demo21Kt$main$1">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> attributes {default_accessor, open, overrides = ["kotlin.coroutines.Continuation.<get-context>()"]} {
  ^bb0(%v0: !kir.type<"demo.Demo21Kt$main$1">):
    %v1 = kir.get_field "demo.Demo21Kt$main$1.context" %v0 : !kir.type<"demo.Demo21Kt$main$1"> -> !kir.type<"kotlin.coroutines.CoroutineContext">
    kir.return %v1 : !kir.type<"kotlin.coroutines.CoroutineContext">
  }
  kir.func @"demo.Demo21Kt$main$1.resumeWith(kotlin.Result<kotlin.Unit>)" (!kir.type<"demo.Demo21Kt$main$1">, !kir.type<"kotlin.Result<kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> attributes {open, overrides = ["kotlin.coroutines.Continuation.resumeWith(kotlin.Result<T of kotlin.coroutines.Continuation>)"]} {
  ^bb0(%v0: !kir.type<"demo.Demo21Kt$main$1">, %v1: !kir.type<"kotlin.Result<kotlin.Unit>">):
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
  } {kind = "CLASS", access = "local"}
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo21Kt"} {
  ^bb0:
    %v0 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.cell %v0 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v2 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Unit>"> {
    ^bb0:
      %v3 = kir.call "demo.ask()"() : () -> !kir.type<"kotlin.Int"> {suspend}
      %v4 = kir.call "demo.twice(kotlin.Int)"(%v3) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {suspend}
      kir.cell_set %v1, %v4 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
    }
    %v6 = kir.call "demo.Demo21Kt$main$1.<init>()"() : () -> !kir.type<"demo.Demo21Kt$main$1">
    %v7 = kir.call "kotlin.coroutines.startCoroutine(kotlin.coroutines.SuspendFunction0<T of kotlin.coroutines.startCoroutine>,kotlin.coroutines.Continuation<T of kotlin.coroutines.startCoroutine>)"(%v2, %v6) : (!kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Unit>">, !kir.type<"demo.Demo21Kt$main$1">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Unit"]}
    %v8 = kir.cell_get %v1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v9 = kir.call "kotlin.io.println(kotlin.Int)"(%v8) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v10 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v10 : !kir.type<"kotlin.Unit">
  }

}

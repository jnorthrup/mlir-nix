// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/CoroutineRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/CoroutineRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// A suspension point taken and resumed: a Kotlin program as TrikeShed's kir compiler plugin imports it, with no
// change to the Kotlin.  `ask` suspends through kotlin.coroutines.suspendCoroutine and hands its continuation to a
// Gate; `main` starts a suspend block with startCoroutine, prints "started", resumes the continuation with "ring0",
// and prints "done".  The block prints the value it was resumed with.
//
//   package demo
//   import kotlin.coroutines.*
//   class Gate : AbstractCoroutineContextElement(Key) {
//       companion object Key : CoroutineContext.Key<Gate>
//       var slot: Continuation<String>? = null
//   }
//   suspend fun ask(gate: Gate): String = suspendCoroutine { c -> gate.slot = c }
//   fun main() {
//       val gate = Gate()
//       var answer = "unset"
//       val block: suspend () -> Unit = { answer = ask(gate); println(answer) }
//       block.startCoroutine(object : Continuation<Unit> {
//           override val context: CoroutineContext get() = EmptyCoroutineContext
//           override fun resumeWith(result: Result<Unit>) {}
//       })
//       println("started")
//       gate.slot!!.resume("ring0")
//       println("done")
//   }
//
// The JVM run prints: started, ring0, done.  The runtime is lowered/kir/CcekRuntime.mlir and CoroutineRuntime.mlir.
//
// CHECK: module attributes {kir.to_std = "9 written, 0 kept as kir"}
// CHECK-LABEL: func.func @ask(%{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr) -> !llvm.ptr
// CHECK: llvm.intr.coro.id
// CHECK-DAG: call @__kir_cont_new(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK-DAG: llvm.intr.coro.suspend
// CHECK-DAG: llvm.intr.coro.end
// CHECK-LABEL: func.func @main()
// CHECK: call @__kir_block_0(%{{.*}}, %{{.*}}, %{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_cont_resume(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> ()
// CHECK-LABEL: func.func @__kir_block_0(%{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr) -> !llvm.ptr
// CHECK: llvm.intr.coro.id
// CHECK-DAG: call @ask(%{{.*}}, %{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK-DAG: llvm.intr.coro.suspend
// CHECK-DAG: llvm.intr.coro.end
// OUT: started
// OUT-NEXT: ring0
// OUT-NEXT: done
module {
  kir.class @"demo.Gate" ["kotlin.coroutines.AbstractCoroutineContextElement"] {
  kir.func @"demo.Gate.<init>()" (!kir.type<"demo.Gate">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Gate">):
    %v1 = kir.object "demo.Gate.Key" : !kir.type<"demo.Gate.Key">
    %v2 = kir.call "kotlin.coroutines.AbstractCoroutineContextElement.<init>(kotlin.coroutines.CoroutineContext.Key<*>)"(%v0, %v1) : (!kir.type<"demo.Gate">, !kir.type<"demo.Gate.Key">) -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Nothing?">
    kir.set_field "demo.Gate.slot" %v0, %v3 : !kir.type<"demo.Gate">, !kir.type<"kotlin.Nothing?">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
  }
  kir.class @"demo.Gate.Key" ["kotlin.coroutines.CoroutineContext.Key<demo.Gate>"] {
  kir.func @"demo.Gate.Key.<init>()" (!kir.type<"demo.Gate.Key">) -> !kir.type<"kotlin.Unit"> attributes {access = "private"} {
  ^bb0(%v0: !kir.type<"demo.Gate.Key">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Gate.Key">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  } {kind = "OBJECT", companion}
    kir.field "slot" : !kir.type<"kotlin.coroutines.Continuation<kotlin.String>?">
  kir.func @"demo.Gate.<get-slot>()" (!kir.type<"demo.Gate">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.String>?"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Gate">):
    %v1 = kir.get_field "demo.Gate.slot" %v0 : !kir.type<"demo.Gate"> -> !kir.type<"kotlin.coroutines.Continuation<kotlin.String>?">
    kir.return %v1 : !kir.type<"kotlin.coroutines.Continuation<kotlin.String>?">
  }
  kir.func @"demo.Gate.<set-slot>(kotlin.coroutines.Continuation<kotlin.String>?)" (!kir.type<"demo.Gate">, !kir.type<"kotlin.coroutines.Continuation<kotlin.String>?">) -> !kir.type<"kotlin.Unit"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Gate">, %v1: !kir.type<"kotlin.coroutines.Continuation<kotlin.String>?">):
    kir.set_field "demo.Gate.slot" %v0, %v1 : !kir.type<"demo.Gate">, !kir.type<"kotlin.coroutines.Continuation<kotlin.String>?">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  } {kind = "CLASS", superclass = "kotlin.coroutines.AbstractCoroutineContextElement"}
  kir.func @"demo.ask(demo.Gate)" (!kir.type<"demo.Gate">) -> !kir.type<"kotlin.String"> attributes {suspend, facade = "demo/Demo5Kt"} {
  ^bb0(%v0: !kir.type<"demo.Gate">):
    %v1 = kir.lambda (!kir.type<"kotlin.coroutines.Continuation<kotlin.String>">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.coroutines.Continuation<kotlin.String>, kotlin.Unit>"> {
    ^bb0(%v2: !kir.type<"kotlin.coroutines.Continuation<kotlin.String>">):
      %v3 = kir.call "demo.Gate.<set-slot>(kotlin.coroutines.Continuation<kotlin.String>?)"(%v0, %v2) : (!kir.type<"demo.Gate">, !kir.type<"kotlin.coroutines.Continuation<kotlin.String>">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v4 : !kir.type<"kotlin.Unit">
    }
    %v5 = kir.call "kotlin.coroutines.suspendCoroutine(kotlin.Function1<kotlin.coroutines.Continuation<T of kotlin.coroutines.suspendCoroutine>, kotlin.Unit>)"(%v1) : (!kir.type<"kotlin.Function1<kotlin.coroutines.Continuation<kotlin.String>, kotlin.Unit>">) -> !kir.type<"kotlin.String"> {suspend, type_args = ["kotlin.String"]}
    kir.return %v5 : !kir.type<"kotlin.String">
  }
  kir.class @"demo.Demo5Kt$main$1" ["kotlin.coroutines.Continuation<kotlin.Unit>"] {
  kir.func @"demo.Demo5Kt$main$1.<init>()" (!kir.type<"demo.Demo5Kt$main$1">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Demo5Kt$main$1">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Demo5Kt$main$1">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.Demo5Kt$main$1.<get-context>()" (!kir.type<"demo.Demo5Kt$main$1">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> attributes {open, overrides = ["kotlin.coroutines.Continuation.<get-context>()"]} {
  ^bb0(%v0: !kir.type<"demo.Demo5Kt$main$1">):
    %v1 = kir.object "kotlin.coroutines.EmptyCoroutineContext" : !kir.type<"kotlin.coroutines.EmptyCoroutineContext">
    kir.return %v1 : !kir.type<"kotlin.coroutines.EmptyCoroutineContext">
  }
  kir.func @"demo.Demo5Kt$main$1.resumeWith(kotlin.Result<kotlin.Unit>)" (!kir.type<"demo.Demo5Kt$main$1">, !kir.type<"kotlin.Result<kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> attributes {open, overrides = ["kotlin.coroutines.Continuation.resumeWith(kotlin.Result<T of kotlin.coroutines.Continuation>)"]} {
  ^bb0(%v0: !kir.type<"demo.Demo5Kt$main$1">, %v1: !kir.type<"kotlin.Result<kotlin.Unit>">):
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
  } {kind = "CLASS", access = "local"}
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo5Kt"} {
  ^bb0:
    %v0 = kir.call "demo.Gate.<init>()"() : () -> !kir.type<"demo.Gate">
    %v1 = kir.const "unset" -> !kir.type<"kotlin.String">
    %v2 = kir.cell %v1 : !kir.type<"kotlin.String"> -> !kir.cell<"kotlin.String">
    %v3 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Unit>"> {
    ^bb0:
      %v4 = kir.call "demo.ask(demo.Gate)"(%v0) : (!kir.type<"demo.Gate">) -> !kir.type<"kotlin.String"> {suspend}
      kir.cell_set %v2, %v4 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
      %v5 = kir.cell_get %v2 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
      %v6 = kir.call "kotlin.io.println(kotlin.Any?)"(%v5) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v7 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v7 : !kir.type<"kotlin.Unit">
    }
    %v8 = kir.call "demo.Demo5Kt$main$1.<init>()"() : () -> !kir.type<"demo.Demo5Kt$main$1">
    %v9 = kir.call "kotlin.coroutines.startCoroutine(kotlin.coroutines.SuspendFunction0<T of kotlin.coroutines.startCoroutine>,kotlin.coroutines.Continuation<T of kotlin.coroutines.startCoroutine>)"(%v3, %v8) : (!kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Unit>">, !kir.type<"demo.Demo5Kt$main$1">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Unit"]}
    %v10 = kir.const "started" -> !kir.type<"kotlin.String">
    %v11 = kir.call "kotlin.io.println(kotlin.Any?)"(%v10) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v12 = kir.call "demo.Gate.<get-slot>()"(%v0) : (!kir.type<"demo.Gate">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.String>?"> {origin = "GET_PROPERTY"}
    %v13 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v12) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.String>?">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.String>"> {origin = "EXCLEXCL", type_args = ["kotlin.coroutines.Continuation<kotlin.String>"]}
    %v14 = kir.const "ring0" -> !kir.type<"kotlin.String">
    %v15 = kir.call "kotlin.coroutines.resume(kotlin.coroutines.Continuation<T of kotlin.coroutines.resume>,T of kotlin.coroutines.resume)"(%v13, %v14) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.String>">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.String"]}
    %v16 = kir.const "done" -> !kir.type<"kotlin.String">
    %v17 = kir.call "kotlin.io.println(kotlin.Any?)"(%v16) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v18 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v18 : !kir.type<"kotlin.Unit">
  }
}

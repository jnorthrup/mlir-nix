// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/CoroutineRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/CoroutineRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// The CCEK context carried by a coroutine, across a suspension: a Kotlin program as TrikeShed's kir compiler plugin
// imports it, with no change to the Kotlin.  The suspend function `seatName` suspends through suspendCoroutine, and
// after it is resumed reads kotlinx.coroutines.currentCoroutineContext(), its coroutine's CoroutineContext, and finds
// a Seat in it by Seat.Key.  startCoroutine takes its context from the completion object's `context`.
//
//   package demo
//   import kotlin.coroutines.*
//   import kotlinx.coroutines.currentCoroutineContext
//   class Seat(val name: String) : AbstractCoroutineContextElement(Key) {
//       companion object Key : CoroutineContext.Key<Seat>
//   }
//   class Gate : AbstractCoroutineContextElement(Key) {
//       companion object Key : CoroutineContext.Key<Gate>
//       var slot: Continuation<String>? = null
//   }
//   suspend fun yieldValue(gate: Gate): String = suspendCoroutine { c -> gate.slot = c }
//   suspend fun seatName(gate: Gate): String {
//       val value = yieldValue(gate)
//       val seat = currentCoroutineContext()[Seat]
//       return when {
//           seat == null -> "no seat"
//           value == "left" -> seat.name
//           else -> "other"
//       }
//   }
//   fun main() {
//       val gate = Gate()
//       var answer = "unset"
//       val block: suspend () -> Unit = { answer = seatName(gate) }
//       block.startCoroutine(object : Continuation<Unit> {
//           override val context: CoroutineContext = EmptyCoroutineContext + Seat("ring0")
//           override fun resumeWith(result: Result<Unit>) {}
//       })
//       println("started")
//       gate.slot!!.resume("left")
//       println(answer)
//   }
//
// The JVM run (with kotlinx-coroutines-core on the classpath) prints: started, ring0.
// CHECK: module attributes {kir.to_std = "13 written, 0 kept as kir"}
// CHECK-LABEL: func.func @yieldValue(%{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_cont_new(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK-LABEL: func.func @seatName(%{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr) -> !llvm.ptr
// CHECK: call @yieldValue(%{{.*}}, %{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_ctx_get(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_eq(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> i1
// CHECK: call @__kir_eq(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> i1
// CHECK: call @Seat__get_name_(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK-LABEL: func.func @main()
// CHECK: call @Demo7Kt_main_1__get_context_(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_block_0(%{{.*}}, %{{.*}}, %{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_cont_resume(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> ()
// OUT: started
// OUT-NEXT: ring0
module {
  kir.class @"demo.Seat" ["kotlin.coroutines.AbstractCoroutineContextElement"] {
  kir.func @"demo.Seat.<init>(kotlin.String)" (!kir.type<"demo.Seat">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Seat">, %v1: !kir.type<"kotlin.String">):
    %v2 = kir.object "demo.Seat.Key" : !kir.type<"demo.Seat.Key">
    %v3 = kir.call "kotlin.coroutines.AbstractCoroutineContextElement.<init>(kotlin.coroutines.CoroutineContext.Key<*>)"(%v0, %v2) : (!kir.type<"demo.Seat">, !kir.type<"demo.Seat.Key">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Seat.name" %v0, %v1 : !kir.type<"demo.Seat">, !kir.type<"kotlin.String">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
  }
    kir.field "name" : !kir.type<"kotlin.String"> {final}
  kir.func @"demo.Seat.<get-name>()" (!kir.type<"demo.Seat">) -> !kir.type<"kotlin.String"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Seat">):
    %v1 = kir.get_field "demo.Seat.name" %v0 : !kir.type<"demo.Seat"> -> !kir.type<"kotlin.String">
    kir.return %v1 : !kir.type<"kotlin.String">
  }
  kir.class @"demo.Seat.Key" ["kotlin.coroutines.CoroutineContext.Key<demo.Seat>"] {
  kir.func @"demo.Seat.Key.<init>()" (!kir.type<"demo.Seat.Key">) -> !kir.type<"kotlin.Unit"> attributes {access = "private"} {
  ^bb0(%v0: !kir.type<"demo.Seat.Key">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Seat.Key">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  } {kind = "OBJECT", companion}
  } {kind = "CLASS", superclass = "kotlin.coroutines.AbstractCoroutineContextElement"}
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
  kir.func @"demo.yieldValue(demo.Gate)" (!kir.type<"demo.Gate">) -> !kir.type<"kotlin.String"> attributes {suspend, facade = "demo/Demo7Kt"} {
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
  kir.func @"demo.seatName(demo.Gate)" (!kir.type<"demo.Gate">) -> !kir.type<"kotlin.String"> attributes {suspend, facade = "demo/Demo7Kt"} {
  ^bb0(%v0: !kir.type<"demo.Gate">):
    %v1 = kir.call "demo.yieldValue(demo.Gate)"(%v0) : (!kir.type<"demo.Gate">) -> !kir.type<"kotlin.String"> {suspend}
    %v2 = kir.call "kotlinx.coroutines.currentCoroutineContext()"() : () -> !kir.type<"kotlin.coroutines.CoroutineContext"> {suspend}
    %v3 = kir.object "demo.Seat.Key" : !kir.type<"demo.Seat.Key">
    %v4 = kir.call "kotlin.coroutines.CoroutineContext.get(kotlin.coroutines.CoroutineContext.Key<E of kotlin.coroutines.CoroutineContext.get>)"(%v2, %v3) : (!kir.type<"kotlin.coroutines.CoroutineContext">, !kir.type<"demo.Seat.Key">) -> !kir.type<"demo.Seat?"> {origin = "GET_ARRAY_ELEMENT", type_args = ["demo.Seat"]}
    %v5 = kir.when {origin = "WHEN"} : !kir.type<"kotlin.String"> {
      kir.branch cond {
        %v6 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v7 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v4, %v6) : (!kir.type<"demo.Seat?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v7 : !kir.type<"kotlin.Boolean">
      } then {
        %v8 = kir.const "no seat" -> !kir.type<"kotlin.String">
        kir.yield %v8 : !kir.type<"kotlin.String">
      }
      kir.branch cond {
        %v9 = kir.const "left" -> !kir.type<"kotlin.String">
        %v10 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v1, %v9) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v10 : !kir.type<"kotlin.Boolean">
      } then {
        %v11 = kir.type_op "IMPLICIT_CAST" %v4 : !kir.type<"demo.Seat?"> to "demo.Seat" -> !kir.type<"demo.Seat">
        %v12 = kir.call "demo.Seat.<get-name>()"(%v11) : (!kir.type<"demo.Seat">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
        kir.yield %v12 : !kir.type<"kotlin.String">
      }
      kir.branch cond {
        %v13 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v13 : !kir.type<"kotlin.Boolean">
      } then {
        %v14 = kir.const "other" -> !kir.type<"kotlin.String">
        kir.yield %v14 : !kir.type<"kotlin.String">
      }
    }
    kir.return %v5 : !kir.type<"kotlin.String">
  }
  kir.class @"demo.Demo7Kt$main$1" ["kotlin.coroutines.Continuation<kotlin.Unit>"] {
  kir.func @"demo.Demo7Kt$main$1.<init>()" (!kir.type<"demo.Demo7Kt$main$1">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Demo7Kt$main$1">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Demo7Kt$main$1">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.object "kotlin.coroutines.EmptyCoroutineContext" : !kir.type<"kotlin.coroutines.EmptyCoroutineContext">
    %v3 = kir.const "ring0" -> !kir.type<"kotlin.String">
    %v4 = kir.call "demo.Seat.<init>(kotlin.String)"(%v3) : (!kir.type<"kotlin.String">) -> !kir.type<"demo.Seat">
    %v5 = kir.call "kotlin.coroutines.EmptyCoroutineContext.plus(kotlin.coroutines.CoroutineContext)"(%v2, %v4) : (!kir.type<"kotlin.coroutines.EmptyCoroutineContext">, !kir.type<"demo.Seat">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> {origin = "PLUS"}
    kir.set_field "demo.Demo7Kt$main$1.context" %v0, %v5 : !kir.type<"demo.Demo7Kt$main$1">, !kir.type<"kotlin.coroutines.CoroutineContext">
    %v6 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v7 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v7 : !kir.type<"kotlin.Unit">
  }
    kir.field "context" : !kir.type<"kotlin.coroutines.CoroutineContext"> {final}
  kir.func @"demo.Demo7Kt$main$1.<get-context>()" (!kir.type<"demo.Demo7Kt$main$1">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> attributes {default_accessor, open, overrides = ["kotlin.coroutines.Continuation.<get-context>()"]} {
  ^bb0(%v0: !kir.type<"demo.Demo7Kt$main$1">):
    %v1 = kir.get_field "demo.Demo7Kt$main$1.context" %v0 : !kir.type<"demo.Demo7Kt$main$1"> -> !kir.type<"kotlin.coroutines.CoroutineContext">
    kir.return %v1 : !kir.type<"kotlin.coroutines.CoroutineContext">
  }
  kir.func @"demo.Demo7Kt$main$1.resumeWith(kotlin.Result<kotlin.Unit>)" (!kir.type<"demo.Demo7Kt$main$1">, !kir.type<"kotlin.Result<kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> attributes {open, overrides = ["kotlin.coroutines.Continuation.resumeWith(kotlin.Result<T of kotlin.coroutines.Continuation>)"]} {
  ^bb0(%v0: !kir.type<"demo.Demo7Kt$main$1">, %v1: !kir.type<"kotlin.Result<kotlin.Unit>">):
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
  } {kind = "CLASS", access = "local"}
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo7Kt"} {
  ^bb0:
    %v0 = kir.call "demo.Gate.<init>()"() : () -> !kir.type<"demo.Gate">
    %v1 = kir.const "unset" -> !kir.type<"kotlin.String">
    %v2 = kir.cell %v1 : !kir.type<"kotlin.String"> -> !kir.cell<"kotlin.String">
    %v3 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Unit>"> {
    ^bb0:
      %v4 = kir.call "demo.seatName(demo.Gate)"(%v0) : (!kir.type<"demo.Gate">) -> !kir.type<"kotlin.String"> {suspend}
      kir.cell_set %v2, %v4 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
    }
    %v6 = kir.call "demo.Demo7Kt$main$1.<init>()"() : () -> !kir.type<"demo.Demo7Kt$main$1">
    %v7 = kir.call "kotlin.coroutines.startCoroutine(kotlin.coroutines.SuspendFunction0<T of kotlin.coroutines.startCoroutine>,kotlin.coroutines.Continuation<T of kotlin.coroutines.startCoroutine>)"(%v3, %v6) : (!kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Unit>">, !kir.type<"demo.Demo7Kt$main$1">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Unit"]}
    %v8 = kir.const "started" -> !kir.type<"kotlin.String">
    %v9 = kir.call "kotlin.io.println(kotlin.Any?)"(%v8) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v10 = kir.call "demo.Gate.<get-slot>()"(%v0) : (!kir.type<"demo.Gate">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.String>?"> {origin = "GET_PROPERTY"}
    %v11 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v10) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.String>?">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.String>"> {origin = "EXCLEXCL", type_args = ["kotlin.coroutines.Continuation<kotlin.String>"]}
    %v12 = kir.const "left" -> !kir.type<"kotlin.String">
    %v13 = kir.call "kotlin.coroutines.resume(kotlin.coroutines.Continuation<T of kotlin.coroutines.resume>,T of kotlin.coroutines.resume)"(%v11, %v12) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.String>">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.String"]}
    %v14 = kir.cell_get %v2 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
    %v15 = kir.call "kotlin.io.println(kotlin.Any?)"(%v14) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v16 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v16 : !kir.type<"kotlin.Unit">
  }
}

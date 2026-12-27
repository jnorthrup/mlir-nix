// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-arith-to-llvm --convert-cf-to-llvm --convert-func-to-llvm='use-bare-ptr-memref-call-conv=1' --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// CCEK carried through kir: a Kotlin program, as TrikeShed's kir compiler plugin imports it, with no change to the
// Kotlin.  It makes an Element (a class whose companion object is its Key, as CoroutineContext's Elements and Keys
// are), adds it to the empty context, finds it by its Key in a suspend function, and starts that function through
// kotlin.coroutines.startCoroutine.
//
//   package demo
//   import kotlin.coroutines.*
//   class Seat(val name: String) : AbstractCoroutineContextElement(Key) {
//       companion object Key : CoroutineContext.Key<Seat>
//   }
//   suspend fun seatName(ctx: CoroutineContext): String = ctx[Seat]?.name ?: "no seat"
//   fun main() {
//       val ctx: CoroutineContext = EmptyCoroutineContext + Seat("ring0")
//       var answer: String = "unset"
//       val block: suspend () -> Unit = { answer = seatName(ctx) }
//       block.startCoroutine(object : Continuation<Unit> {
//           override val context: CoroutineContext get() = EmptyCoroutineContext
//           override fun resumeWith(result: Result<Unit>) {}
//       })
//       println(answer)
//   }
//
// The runtime the pass calls for Kotlin's CoroutineContext is lowered/kir/CcekRuntime.mlir.  The program prints the
// same thing on the JVM (`kotlinc Demo.kt; java`): ring0.
//
// CHECK: module attributes {kir.to_std = "8 written, 0 kept as kir"}
// CHECK: llvm.mlir.global internal @__kir_object_slot_demo_Seat_Key() {addr_space = 0 : i32} : !llvm.ptr
// CHECK-LABEL: func.func @__kir_object_demo_Seat_Key() -> !llvm.ptr
// CHECK: call @Key__init_(%{{.*}}) : (!llvm.ptr) -> ()
// CHECK-DAG: llvm.mlir.global internal constant @__kir_str_0(" \00\00@\07\00\00\00no seat\00")
// CHECK-DAG: llvm.mlir.global internal constant @__kir_str_1(" \00\00@\05\00\00\00ring0\00")
// CHECK-DAG: llvm.mlir.global internal constant @__kir_str_2(" \00\00@\05\00\00\00unset\00")
// CHECK-LABEL: func.func @seatName(%{{.*}}: !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_object_demo_Seat_Key() : () -> !llvm.ptr
// CHECK: call @__kir_ctx_get(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @Seat__get_name_(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK-LABEL: func.func @main()
// CHECK: llvm.mlir.addressof @__kir_str_1 : !llvm.ptr
// CHECK: call @Seat__init_(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> ()
// CHECK: call @__kir_ctx_plus(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @Demo3Kt_main_1__init_(%{{.*}}) : (!llvm.ptr) -> ()
// CHECK: call @seatName(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_print_any(%{{.*}}) : (!llvm.ptr) -> ()
// CHECK-LABEL: func.func @Seat__get_name_(%{{.*}}: !llvm.ptr) -> !llvm.ptr
// CHECK: llvm.getelementptr %{{.*}}[16] : (!llvm.ptr) -> !llvm.ptr, i8
// OUT: ring0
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
  kir.func @"demo.seatName(kotlin.coroutines.CoroutineContext)" (!kir.type<"kotlin.coroutines.CoroutineContext">) -> !kir.type<"kotlin.String"> attributes {suspend, facade = "demo/Demo3Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.coroutines.CoroutineContext">):
    %v1 = kir.object "demo.Seat.Key" : !kir.type<"demo.Seat.Key">
    %v2 = kir.call "kotlin.coroutines.CoroutineContext.get(kotlin.coroutines.CoroutineContext.Key<E of kotlin.coroutines.CoroutineContext.get>)"(%v0, %v1) : (!kir.type<"kotlin.coroutines.CoroutineContext">, !kir.type<"demo.Seat.Key">) -> !kir.type<"demo.Seat?"> {origin = "GET_ARRAY_ELEMENT", type_args = ["demo.Seat"]}
    %v3 = kir.when : !kir.type<"kotlin.String?"> {
      kir.branch cond {
        %v4 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v5 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v2, %v4) : (!kir.type<"demo.Seat?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v5 : !kir.type<"kotlin.Boolean">
      } then {
        %v6 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        kir.yield %v6 : !kir.type<"kotlin.Nothing?">
      }
      kir.branch cond {
        %v7 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v7 : !kir.type<"kotlin.Boolean">
      } then {
        %v8 = kir.type_op "IMPLICIT_CAST" %v2 : !kir.type<"demo.Seat?"> to "demo.Seat" -> !kir.type<"demo.Seat">
        %v9 = kir.call "demo.Seat.<get-name>()"(%v8) : (!kir.type<"demo.Seat">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
        kir.yield %v9 : !kir.type<"kotlin.String">
      }
    }
    %v10 = kir.when : !kir.type<"kotlin.String"> {
      kir.branch cond {
        %v11 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v12 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v3, %v11) : (!kir.type<"kotlin.String?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v12 : !kir.type<"kotlin.Boolean">
      } then {
        %v13 = kir.const "no seat" -> !kir.type<"kotlin.String">
        kir.yield %v13 : !kir.type<"kotlin.String">
      }
      kir.branch cond {
        %v14 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v14 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v3 : !kir.type<"kotlin.String?">
      }
    }
    kir.return %v10 : !kir.type<"kotlin.String">
  }
  kir.class @"demo.Demo3Kt$main$1" ["kotlin.coroutines.Continuation<kotlin.Unit>"] {
  kir.func @"demo.Demo3Kt$main$1.<init>()" (!kir.type<"demo.Demo3Kt$main$1">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Demo3Kt$main$1">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Demo3Kt$main$1">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.Demo3Kt$main$1.<get-context>()" (!kir.type<"demo.Demo3Kt$main$1">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> attributes {open, overrides = ["kotlin.coroutines.Continuation.<get-context>()"]} {
  ^bb0(%v0: !kir.type<"demo.Demo3Kt$main$1">):
    %v1 = kir.object "kotlin.coroutines.EmptyCoroutineContext" : !kir.type<"kotlin.coroutines.EmptyCoroutineContext">
    kir.return %v1 : !kir.type<"kotlin.coroutines.EmptyCoroutineContext">
  }
  kir.func @"demo.Demo3Kt$main$1.resumeWith(kotlin.Result<kotlin.Unit>)" (!kir.type<"demo.Demo3Kt$main$1">, !kir.type<"kotlin.Result<kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> attributes {open, overrides = ["kotlin.coroutines.Continuation.resumeWith(kotlin.Result<T of kotlin.coroutines.Continuation>)"]} {
  ^bb0(%v0: !kir.type<"demo.Demo3Kt$main$1">, %v1: !kir.type<"kotlin.Result<kotlin.Unit>">):
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
  } {kind = "CLASS", access = "local"}
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo3Kt"} {
  ^bb0:
    %v0 = kir.object "kotlin.coroutines.EmptyCoroutineContext" : !kir.type<"kotlin.coroutines.EmptyCoroutineContext">
    %v1 = kir.const "ring0" -> !kir.type<"kotlin.String">
    %v2 = kir.call "demo.Seat.<init>(kotlin.String)"(%v1) : (!kir.type<"kotlin.String">) -> !kir.type<"demo.Seat">
    %v3 = kir.call "kotlin.coroutines.EmptyCoroutineContext.plus(kotlin.coroutines.CoroutineContext)"(%v0, %v2) : (!kir.type<"kotlin.coroutines.EmptyCoroutineContext">, !kir.type<"demo.Seat">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> {origin = "PLUS"}
    %v4 = kir.const "unset" -> !kir.type<"kotlin.String">
    %v5 = kir.cell %v4 : !kir.type<"kotlin.String"> -> !kir.cell<"kotlin.String">
    %v6 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Unit>"> {
    ^bb0:
      %v7 = kir.call "demo.seatName(kotlin.coroutines.CoroutineContext)"(%v3) : (!kir.type<"kotlin.coroutines.CoroutineContext">) -> !kir.type<"kotlin.String"> {suspend}
      kir.cell_set %v5, %v7 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
    %v8 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v8 : !kir.type<"kotlin.Unit">
    }
    %v9 = kir.call "demo.Demo3Kt$main$1.<init>()"() : () -> !kir.type<"demo.Demo3Kt$main$1">
    %v10 = kir.call "kotlin.coroutines.startCoroutine(kotlin.coroutines.SuspendFunction0<T of kotlin.coroutines.startCoroutine>,kotlin.coroutines.Continuation<T of kotlin.coroutines.startCoroutine>)"(%v6, %v9) : (!kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Unit>">, !kir.type<"demo.Demo3Kt$main$1">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Unit"]}
    %v11 = kir.cell_get %v5 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
    %v12 = kir.call "kotlin.io.println(kotlin.Any?)"(%v11) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v13 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v13 : !kir.type<"kotlin.Unit">
  }
}

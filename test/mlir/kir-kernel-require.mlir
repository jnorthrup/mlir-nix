// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/CoroutineRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/CoroutineRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// TrikeShed's own kernel code through mlnix: KernelTaxonomy.kt's KernelExecution, KernelId, KernelCapability and
// the suspend function KernelExecution.Key.require(KernelCapability), as TrikeShed's kir compiler plugin imports
// them, with a demo main.  require reads the KernelExecution from currentCoroutineContext() by its Key, checks the
// capability against the seat's, and calls kotlin.check with a lazy message.  An admitted seat prints "admitted"; a
// refused one makes its IllegalStateException, which startCoroutine hands to the completion (the JVM run prints
// "admitted" and exits 0).
//
//   package demo
//   import borg.trikeshed.kernel.*
//   import kotlin.coroutines.*
//   fun main() {
//       val execution = KernelExecution(KernelId("kernel"), null, KernelId("seat"), KernelCapability.MODEL)
//       val block: suspend () -> Unit = {
//           KernelExecution.Key.require(KernelCapability.MODEL)
//           println("admitted")
//           KernelExecution.Key.require(KernelCapability.COMPUTE)
//           println("not reached")
//       }
//       block.startCoroutine(object : Continuation<Unit> {
//           override val context: CoroutineContext = EmptyCoroutineContext + execution
//           override fun resumeWith(result: Result<Unit>) {}
//       })
//   }
//
// CHECK: module attributes {kir.to_std = "50 written, 10 kept as kir"}
// CHECK-LABEL: func.func @main()
// CHECK: call @__kir_block_{{[0-9]+}}(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK-LABEL: func.func @require(%{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr, %{{.*}}: !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_object_borg_trikeshed_kernel_KernelExecution_Key() : () -> !llvm.ptr
// CHECK: call @__kir_ctx_get(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @KernelExecution__get_capability_(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @KernelExecution__get_parent_(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_clinit_borg_trikeshed_kernel_KernelCapability() : () -> ()
// CHECK: call @__kir_lambda_{{.*}}(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_to_str(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_make_exception(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// OUT: admitted
module {
  kir.class @"demo.Demo16Kt$main$1" ["kotlin.coroutines.Continuation<kotlin.Unit>"] {
  kir.func @"demo.Demo16Kt$main$1.<init>()" (!kir.type<"demo.Demo16Kt$main$1">, !kir.type<"borg.trikeshed.kernel.KernelExecution">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Demo16Kt$main$1">, %v1: !kir.type<"borg.trikeshed.kernel.KernelExecution">):
    %v2 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Demo16Kt$main$1">) -> !kir.type<"kotlin.Unit">
    %v3 = kir.object "kotlin.coroutines.EmptyCoroutineContext" : !kir.type<"kotlin.coroutines.EmptyCoroutineContext">
    %v4 = kir.call "kotlin.coroutines.EmptyCoroutineContext.plus(kotlin.coroutines.CoroutineContext)"(%v3, %v1) : (!kir.type<"kotlin.coroutines.EmptyCoroutineContext">, !kir.type<"borg.trikeshed.kernel.KernelExecution">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> {origin = "PLUS"}
    kir.set_field "demo.Demo16Kt$main$1.context" %v0, %v4 : !kir.type<"demo.Demo16Kt$main$1">, !kir.type<"kotlin.coroutines.CoroutineContext">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v6 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v6 : !kir.type<"kotlin.Unit">
  }
    kir.field "context" : !kir.type<"kotlin.coroutines.CoroutineContext"> {final}
  kir.func @"demo.Demo16Kt$main$1.<get-context>()" (!kir.type<"demo.Demo16Kt$main$1">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> attributes {default_accessor, open, overrides = ["kotlin.coroutines.Continuation.<get-context>()"]} {
  ^bb0(%v0: !kir.type<"demo.Demo16Kt$main$1">):
    %v1 = kir.get_field "demo.Demo16Kt$main$1.context" %v0 : !kir.type<"demo.Demo16Kt$main$1"> -> !kir.type<"kotlin.coroutines.CoroutineContext">
    kir.return %v1 : !kir.type<"kotlin.coroutines.CoroutineContext">
  }
  kir.func @"demo.Demo16Kt$main$1.resumeWith(kotlin.Result<kotlin.Unit>)" (!kir.type<"demo.Demo16Kt$main$1">, !kir.type<"kotlin.Result<kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> attributes {open, overrides = ["kotlin.coroutines.Continuation.resumeWith(kotlin.Result<T of kotlin.coroutines.Continuation>)"]} {
  ^bb0(%v0: !kir.type<"demo.Demo16Kt$main$1">, %v1: !kir.type<"kotlin.Result<kotlin.Unit>">):
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
  } {kind = "CLASS", access = "local"}
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo16Kt"} {
  ^bb0:
    %v0 = kir.const "kernel" -> !kir.type<"kotlin.String">
    %v1 = kir.call "borg.trikeshed.kernel.KernelId.<init>(kotlin.String)"(%v0) : (!kir.type<"kotlin.String">) -> !kir.type<"borg.trikeshed.kernel.KernelId">
    %v2 = kir.const unit -> !kir.type<"kotlin.Nothing?">
    %v3 = kir.const "seat" -> !kir.type<"kotlin.String">
    %v4 = kir.call "borg.trikeshed.kernel.KernelId.<init>(kotlin.String)"(%v3) : (!kir.type<"kotlin.String">) -> !kir.type<"borg.trikeshed.kernel.KernelId">
    %v5 = kir.get_static "borg.trikeshed.kernel.KernelCapability.MODEL" : !kir.type<"borg.trikeshed.kernel.KernelCapability">
    %v6 = kir.call "borg.trikeshed.kernel.KernelExecution.<init>(borg.trikeshed.kernel.KernelId,borg.trikeshed.kernel.KernelId?,borg.trikeshed.kernel.KernelId,borg.trikeshed.kernel.KernelCapability)"(%v1, %v2, %v4, %v5) : (!kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.Nothing?">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"borg.trikeshed.kernel.KernelExecution">
    %v7 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Unit>"> {
    ^bb0:
      %v8 = kir.object "borg.trikeshed.kernel.KernelExecution.Key" : !kir.type<"borg.trikeshed.kernel.KernelExecution.Key">
      %v9 = kir.get_static "borg.trikeshed.kernel.KernelCapability.MODEL" : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v10 = kir.call "borg.trikeshed.kernel.KernelExecution.Key.require(borg.trikeshed.kernel.KernelCapability)"(%v8, %v9) : (!kir.type<"borg.trikeshed.kernel.KernelExecution.Key">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"kotlin.Unit"> {suspend}
      %v11 = kir.const "admitted" -> !kir.type<"kotlin.String">
      %v12 = kir.call "kotlin.io.println(kotlin.Any?)"(%v11) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
      %v13 = kir.object "borg.trikeshed.kernel.KernelExecution.Key" : !kir.type<"borg.trikeshed.kernel.KernelExecution.Key">
      %v14 = kir.get_static "borg.trikeshed.kernel.KernelCapability.COMPUTE" : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v15 = kir.call "borg.trikeshed.kernel.KernelExecution.Key.require(borg.trikeshed.kernel.KernelCapability)"(%v13, %v14) : (!kir.type<"borg.trikeshed.kernel.KernelExecution.Key">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"kotlin.Unit"> {suspend}
      %v16 = kir.const "not reached" -> !kir.type<"kotlin.String">
      %v17 = kir.call "kotlin.io.println(kotlin.Any?)"(%v16) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v18 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v18 : !kir.type<"kotlin.Unit">
    }
    %v19 = kir.call "demo.Demo16Kt$main$1.<init>()"(%v6) : (!kir.type<"borg.trikeshed.kernel.KernelExecution">) -> !kir.type<"demo.Demo16Kt$main$1">
    %v20 = kir.call "kotlin.coroutines.startCoroutine(kotlin.coroutines.SuspendFunction0<T of kotlin.coroutines.startCoroutine>,kotlin.coroutines.Continuation<T of kotlin.coroutines.startCoroutine>)"(%v7, %v19) : (!kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Unit>">, !kir.type<"demo.Demo16Kt$main$1">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Unit"]}
    %v21 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v21 : !kir.type<"kotlin.Unit">
  }
  kir.class @"borg.trikeshed.kernel.KernelId" ["kotlin.Any"] {
  kir.func @"borg.trikeshed.kernel.KernelId.<init>(kotlin.String)" (!kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelId">, %v1: !kir.type<"kotlin.String">):
    %v2 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.Unit">
    kir.set_field "borg.trikeshed.kernel.KernelId.value" %v0, %v1 : !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.String">
    %v3 = kir.when {origin = "ANDAND"} : !kir.type<"kotlin.Boolean"> {
      kir.branch cond {
        %v4 = kir.call "borg.trikeshed.kernel.KernelId.<get-value>()"(%v0) : (!kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
        %v5 = kir.call "kotlin.text.isNotBlank(kotlin.CharSequence)"(%v4) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Boolean">
        kir.yield %v5 : !kir.type<"kotlin.Boolean">
      } then {
        %v6 = kir.call "borg.trikeshed.kernel.KernelId.<get-value>()"(%v0) : (!kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
        %v7 = kir.call "kotlin.String.<get-length>()"(%v6) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v8 = kir.const 128 : i32 -> !kir.type<"kotlin.Int">
        %v9 = kir.call "kotlin.internal.ir.lessOrEqual(kotlin.Int,kotlin.Int)"(%v7, %v8) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LTEQ"}
        kir.yield %v9 : !kir.type<"kotlin.Boolean">
      }
      kir.branch cond {
        %v10 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v10 : !kir.type<"kotlin.Boolean">
      } then {
        %v11 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.yield %v11 : !kir.type<"kotlin.Boolean">
      }
    }
    %v12 = kir.call "kotlin.require(kotlin.Boolean)"(%v3) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    %v13 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v14 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v14 : !kir.type<"kotlin.Unit">
  }
    kir.field "value" : !kir.type<"kotlin.String"> {final}
  kir.func @"borg.trikeshed.kernel.KernelId.<get-value>()" (!kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.String"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelId">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelId.value" %v0 : !kir.type<"borg.trikeshed.kernel.KernelId"> -> !kir.type<"kotlin.String">
    kir.return %v1 : !kir.type<"kotlin.String">
  }
  kir.func @"borg.trikeshed.kernel.KernelId.toString()" (!kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.String"> attributes {open, overrides = ["kotlin.Any.toString()"]} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelId">):
    %v1 = kir.const "KernelId(" -> !kir.type<"kotlin.String">
    %v2 = kir.const "value=" -> !kir.type<"kotlin.String">
    %v3 = kir.get_field "borg.trikeshed.kernel.KernelId.value" %v0 : !kir.type<"borg.trikeshed.kernel.KernelId"> -> !kir.type<"kotlin.String">
    %v4 = kir.const ")" -> !kir.type<"kotlin.String">
    %v5 = kir.string_concat %v1, %v2, %v3, %v4 : !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String"> -> !kir.type<"kotlin.String">
    kir.return %v5 : !kir.type<"kotlin.String">
  }
  kir.func @"borg.trikeshed.kernel.KernelId.hashCode()" (!kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.Int"> attributes {open, overrides = ["kotlin.Any.hashCode()"]} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelId">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelId.value" %v0 : !kir.type<"borg.trikeshed.kernel.KernelId"> -> !kir.type<"kotlin.String">
    %v2 = kir.call "kotlin.String.hashCode()"(%v1) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int">
    kir.return %v2 : !kir.type<"kotlin.Int">
  }
  kir.func @"borg.trikeshed.kernel.KernelId.equals(kotlin.Any?)" (!kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Boolean"> attributes {open, overrides = ["kotlin.Any.equals(kotlin.Any?)"]} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelId">, %v1: !kir.type<"kotlin.Any?">):
    %v2 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v3 = kir.type_op "NOT_INSTANCEOF" %v1 : !kir.type<"kotlin.Any?"> to "borg.trikeshed.kernel.KernelId" -> !kir.type<"kotlin.Boolean">
        kir.yield %v3 : !kir.type<"kotlin.Boolean">
      } then {
        %v4 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v4 : !kir.type<"kotlin.Boolean">
      }
    }
    %v5 = kir.type_op "IMPLICIT_CAST" %v1 : !kir.type<"kotlin.Any?"> to "borg.trikeshed.kernel.KernelId" -> !kir.type<"borg.trikeshed.kernel.KernelId">
    %v6 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v7 = kir.get_field "borg.trikeshed.kernel.KernelId.value" %v0 : !kir.type<"borg.trikeshed.kernel.KernelId"> -> !kir.type<"kotlin.String">
        %v8 = kir.get_field "borg.trikeshed.kernel.KernelId.value" %v5 : !kir.type<"borg.trikeshed.kernel.KernelId"> -> !kir.type<"kotlin.String">
        %v9 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v7, %v8) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v10 = kir.call "kotlin.Boolean.not()"(%v9) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v10 : !kir.type<"kotlin.Boolean">
      } then {
        %v11 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v11 : !kir.type<"kotlin.Boolean">
      }
    }
    %v12 = kir.const true -> !kir.type<"kotlin.Boolean">
    kir.return %v12 : !kir.type<"kotlin.Boolean">
  }
  } {kind = "CLASS", superclass = "kotlin.Any", value}
  kir.class @"borg.trikeshed.kernel.KernelCapability" ["kotlin.Enum<borg.trikeshed.kernel.KernelCapability>"] {
    kir.field "COMPUTE" : !kir.type<"borg.trikeshed.kernel.KernelCapability"> static {enum_entry, final}
    kir.field "MODEL" : !kir.type<"borg.trikeshed.kernel.KernelCapability"> static {enum_entry, final}
    kir.field "EVALUATION" : !kir.type<"borg.trikeshed.kernel.KernelCapability"> static {enum_entry, final}
    kir.field "PYTHON" : !kir.type<"borg.trikeshed.kernel.KernelCapability"> static {enum_entry, final}
    kir.field "REPL" : !kir.type<"borg.trikeshed.kernel.KernelCapability"> static {enum_entry, final}
    kir.field "$VALUES" : !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>"> static {final}
    kir.field "$ENTRIES" : !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelCapability>"> static {final}
    kir.func @"borg.trikeshed.kernel.KernelCapability.<clinit>()" () -> !kir.type<"kotlin.Unit"> attributes {static_init, static_member} {
      %v0 = kir.const "COMPUTE" -> !kir.type<"kotlin.String">
      %v1 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
      %v2 = kir.call "borg.trikeshed.kernel.KernelCapability.<init>()"(%v0, %v1) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
      kir.set_static "borg.trikeshed.kernel.KernelCapability.COMPUTE" %v2 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v3 = kir.const "MODEL" -> !kir.type<"kotlin.String">
      %v4 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v5 = kir.call "borg.trikeshed.kernel.KernelCapability.<init>()"(%v3, %v4) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
      kir.set_static "borg.trikeshed.kernel.KernelCapability.MODEL" %v5 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v6 = kir.const "EVALUATION" -> !kir.type<"kotlin.String">
      %v7 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v8 = kir.call "borg.trikeshed.kernel.KernelCapability.<init>()"(%v6, %v7) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
      kir.set_static "borg.trikeshed.kernel.KernelCapability.EVALUATION" %v8 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v9 = kir.const "PYTHON" -> !kir.type<"kotlin.String">
      %v10 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
      %v11 = kir.call "borg.trikeshed.kernel.KernelCapability.<init>()"(%v9, %v10) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
      kir.set_static "borg.trikeshed.kernel.KernelCapability.PYTHON" %v11 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v12 = kir.const "REPL" -> !kir.type<"kotlin.String">
      %v13 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
      %v14 = kir.call "borg.trikeshed.kernel.KernelCapability.<init>()"(%v12, %v13) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
      kir.set_static "borg.trikeshed.kernel.KernelCapability.REPL" %v14 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v15 = kir.call "borg.trikeshed.kernel.KernelCapability.$values()"() : () -> !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>">
      kir.set_static "borg.trikeshed.kernel.KernelCapability.$VALUES" %v15 : !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>">
      %v16 = kir.call "kotlin.enums.enumEntries(kotlin.Array<E of kotlin.enums.enumEntries>)"(%v15) : (!kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>">) -> !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelCapability>">
      kir.set_static "borg.trikeshed.kernel.KernelCapability.$ENTRIES" %v16 : !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelCapability>">
      %v17 = kir.const unit -> !kir.type<"kotlin.Unit">
      kir.return %v17 : !kir.type<"kotlin.Unit">
    }
    kir.func @"borg.trikeshed.kernel.KernelCapability.$values()" () -> !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>"> attributes {access = "private", static_member} {
      %v0 = kir.get_static "borg.trikeshed.kernel.KernelCapability.COMPUTE" : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v1 = kir.get_static "borg.trikeshed.kernel.KernelCapability.MODEL" : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v2 = kir.get_static "borg.trikeshed.kernel.KernelCapability.EVALUATION" : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v3 = kir.get_static "borg.trikeshed.kernel.KernelCapability.PYTHON" : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v4 = kir.get_static "borg.trikeshed.kernel.KernelCapability.REPL" : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      %v5 = kir.vararg %v0, %v1, %v2, %v3, %v4 : !kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"borg.trikeshed.kernel.KernelCapability"> -> !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>">
      kir.return %v5 : !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>">
    }
  kir.func @"borg.trikeshed.kernel.KernelCapability.<init>()" (!kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> attributes {access = "private"} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelCapability">, %v1: !kir.type<"kotlin.String">, %v2: !kir.type<"kotlin.Int">):
    %v3 = kir.call "kotlin.Enum.<init>(kotlin.String,kotlin.Int)"(%v0, %v1, %v2) : (!kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Enum<borg.trikeshed.kernel.KernelCapability>">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
  }
  kir.func @"borg.trikeshed.kernel.KernelCapability.values()" () -> !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>"> attributes {static_member} {
    %v0 = kir.get_static "borg.trikeshed.kernel.KernelCapability.$VALUES" : !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>">
    %v1 = kir.call "kotlin.Array.clone()"(%v0) : (!kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>">) -> !kir.type<"kotlin.Any">
    %v2 = kir.type_op "CAST" %v1 : !kir.type<"kotlin.Any"> to "kotlin.Array<borg.trikeshed.kernel.KernelCapability>" -> !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>">
    kir.return %v2 : !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelCapability>">
  }
  kir.func @"borg.trikeshed.kernel.KernelCapability.valueOf(kotlin.String)" (!kir.type<"kotlin.String">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability"> attributes {static_member} {
  ^bb0(%v0: !kir.type<"kotlin.String">):
    %v1 = kir.call "kotlin.enumValueOf(kotlin.String)"(%v0) : (!kir.type<"kotlin.String">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
  }
  kir.func @"borg.trikeshed.kernel.KernelCapability.<get-entries>()" () -> !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelCapability>"> attributes {static_member} {
    %v0 = kir.get_static "borg.trikeshed.kernel.KernelCapability.$ENTRIES" : !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelCapability>">
    kir.return %v0 : !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelCapability>">
  }
  } {kind = "ENUM_CLASS", superclass = "kotlin.Enum"}
  kir.class @"borg.trikeshed.kernel.KernelOutcome" ["kotlin.Enum<borg.trikeshed.kernel.KernelOutcome>"] {
    kir.field "SUCCESS" : !kir.type<"borg.trikeshed.kernel.KernelOutcome"> static {enum_entry, final}
    kir.field "FAILURE" : !kir.type<"borg.trikeshed.kernel.KernelOutcome"> static {enum_entry, final}
    kir.field "$VALUES" : !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>"> static {final}
    kir.field "$ENTRIES" : !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelOutcome>"> static {final}
    kir.func @"borg.trikeshed.kernel.KernelOutcome.<clinit>()" () -> !kir.type<"kotlin.Unit"> attributes {static_init, static_member} {
      %v0 = kir.const "SUCCESS" -> !kir.type<"kotlin.String">
      %v1 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
      %v2 = kir.call "borg.trikeshed.kernel.KernelOutcome.<init>()"(%v0, %v1) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"borg.trikeshed.kernel.KernelOutcome">
      kir.set_static "borg.trikeshed.kernel.KernelOutcome.SUCCESS" %v2 : !kir.type<"borg.trikeshed.kernel.KernelOutcome">
      %v3 = kir.const "FAILURE" -> !kir.type<"kotlin.String">
      %v4 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v5 = kir.call "borg.trikeshed.kernel.KernelOutcome.<init>()"(%v3, %v4) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"borg.trikeshed.kernel.KernelOutcome">
      kir.set_static "borg.trikeshed.kernel.KernelOutcome.FAILURE" %v5 : !kir.type<"borg.trikeshed.kernel.KernelOutcome">
      %v6 = kir.call "borg.trikeshed.kernel.KernelOutcome.$values()"() : () -> !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>">
      kir.set_static "borg.trikeshed.kernel.KernelOutcome.$VALUES" %v6 : !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>">
      %v7 = kir.call "kotlin.enums.enumEntries(kotlin.Array<E of kotlin.enums.enumEntries>)"(%v6) : (!kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>">) -> !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelOutcome>">
      kir.set_static "borg.trikeshed.kernel.KernelOutcome.$ENTRIES" %v7 : !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelOutcome>">
      %v8 = kir.const unit -> !kir.type<"kotlin.Unit">
      kir.return %v8 : !kir.type<"kotlin.Unit">
    }
    kir.func @"borg.trikeshed.kernel.KernelOutcome.$values()" () -> !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>"> attributes {access = "private", static_member} {
      %v0 = kir.get_static "borg.trikeshed.kernel.KernelOutcome.SUCCESS" : !kir.type<"borg.trikeshed.kernel.KernelOutcome">
      %v1 = kir.get_static "borg.trikeshed.kernel.KernelOutcome.FAILURE" : !kir.type<"borg.trikeshed.kernel.KernelOutcome">
      %v2 = kir.vararg %v0, %v1 : !kir.type<"borg.trikeshed.kernel.KernelOutcome">, !kir.type<"borg.trikeshed.kernel.KernelOutcome"> -> !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>">
      kir.return %v2 : !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>">
    }
  kir.func @"borg.trikeshed.kernel.KernelOutcome.<init>()" (!kir.type<"borg.trikeshed.kernel.KernelOutcome">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> attributes {access = "private"} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelOutcome">, %v1: !kir.type<"kotlin.String">, %v2: !kir.type<"kotlin.Int">):
    %v3 = kir.call "kotlin.Enum.<init>(kotlin.String,kotlin.Int)"(%v0, %v1, %v2) : (!kir.type<"borg.trikeshed.kernel.KernelOutcome">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Enum<borg.trikeshed.kernel.KernelOutcome>">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
  }
  kir.func @"borg.trikeshed.kernel.KernelOutcome.values()" () -> !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>"> attributes {static_member} {
    %v0 = kir.get_static "borg.trikeshed.kernel.KernelOutcome.$VALUES" : !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>">
    %v1 = kir.call "kotlin.Array.clone()"(%v0) : (!kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>">) -> !kir.type<"kotlin.Any">
    %v2 = kir.type_op "CAST" %v1 : !kir.type<"kotlin.Any"> to "kotlin.Array<borg.trikeshed.kernel.KernelOutcome>" -> !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>">
    kir.return %v2 : !kir.type<"kotlin.Array<borg.trikeshed.kernel.KernelOutcome>">
  }
  kir.func @"borg.trikeshed.kernel.KernelOutcome.valueOf(kotlin.String)" (!kir.type<"kotlin.String">) -> !kir.type<"borg.trikeshed.kernel.KernelOutcome"> attributes {static_member} {
  ^bb0(%v0: !kir.type<"kotlin.String">):
    %v1 = kir.call "kotlin.enumValueOf(kotlin.String)"(%v0) : (!kir.type<"kotlin.String">) -> !kir.type<"borg.trikeshed.kernel.KernelOutcome">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelOutcome">
  }
  kir.func @"borg.trikeshed.kernel.KernelOutcome.<get-entries>()" () -> !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelOutcome>"> attributes {static_member} {
    %v0 = kir.get_static "borg.trikeshed.kernel.KernelOutcome.$ENTRIES" : !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelOutcome>">
    kir.return %v0 : !kir.type<"kotlin.enums.EnumEntries<borg.trikeshed.kernel.KernelOutcome>">
  }
  } {kind = "ENUM_CLASS", superclass = "kotlin.Enum"}
  kir.class @"borg.trikeshed.kernel.KernelTurn" ["kotlin.Any"] {
  kir.func @"borg.trikeshed.kernel.KernelTurn.<init>(borg.trikeshed.kernel.KernelId,borg.trikeshed.kernel.KernelId?,borg.trikeshed.kernel.KernelId,kotlin.Long,kotlin.String,borg.trikeshed.kernel.KernelCapability)" (!kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"borg.trikeshed.kernel.KernelId?">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">, %v1: !kir.type<"borg.trikeshed.kernel.KernelId">, %v2: !kir.type<"borg.trikeshed.kernel.KernelId?">, %v3: !kir.type<"borg.trikeshed.kernel.KernelId">, %v4: !kir.type<"kotlin.Long">, %v5: !kir.type<"kotlin.String">, %v6: !kir.type<"borg.trikeshed.kernel.KernelCapability">):
    %v7 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"kotlin.Unit">
    kir.set_field "borg.trikeshed.kernel.KernelTurn.kernel" %v0, %v1 : !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelId">
    kir.set_field "borg.trikeshed.kernel.KernelTurn.parent" %v0, %v2 : !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelId?">
    kir.set_field "borg.trikeshed.kernel.KernelTurn.seat" %v0, %v3 : !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelId">
    kir.set_field "borg.trikeshed.kernel.KernelTurn.sequence" %v0, %v4 : !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"kotlin.Long">
    kir.set_field "borg.trikeshed.kernel.KernelTurn.name" %v0, %v5 : !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"kotlin.String">
    kir.set_field "borg.trikeshed.kernel.KernelTurn.capability" %v0, %v6 : !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelCapability">
    %v8 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v9 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v9 : !kir.type<"kotlin.Unit">
  }
    kir.field "kernel" : !kir.type<"borg.trikeshed.kernel.KernelId"> {carrier = !kir.type<"kotlin.String">, final}
  kir.func @"borg.trikeshed.kernel.KernelTurn.<get-kernel>()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"borg.trikeshed.kernel.KernelId"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.kernel" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelId">
  }
    kir.field "parent" : !kir.type<"borg.trikeshed.kernel.KernelId?"> {final}
  kir.func @"borg.trikeshed.kernel.KernelTurn.<get-parent>()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"borg.trikeshed.kernel.KernelId?"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.parent" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId?">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelId?">
  }
    kir.field "seat" : !kir.type<"borg.trikeshed.kernel.KernelId"> {carrier = !kir.type<"kotlin.String">, final}
  kir.func @"borg.trikeshed.kernel.KernelTurn.<get-seat>()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"borg.trikeshed.kernel.KernelId"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.seat" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelId">
  }
    kir.field "sequence" : !kir.type<"kotlin.Long"> {final}
  kir.func @"borg.trikeshed.kernel.KernelTurn.<get-sequence>()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"kotlin.Long"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.sequence" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.Long">
    kir.return %v1 : !kir.type<"kotlin.Long">
  }
    kir.field "name" : !kir.type<"kotlin.String"> {final}
  kir.func @"borg.trikeshed.kernel.KernelTurn.<get-name>()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"kotlin.String"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.name" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.String">
    kir.return %v1 : !kir.type<"kotlin.String">
  }
    kir.field "capability" : !kir.type<"borg.trikeshed.kernel.KernelCapability"> {final}
  kir.func @"borg.trikeshed.kernel.KernelTurn.<get-capability>()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.capability" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.component1()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"borg.trikeshed.kernel.KernelId"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.kernel" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelId">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.component2()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"borg.trikeshed.kernel.KernelId?"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.parent" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId?">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelId?">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.component3()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"borg.trikeshed.kernel.KernelId"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.seat" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelId">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.component4()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"kotlin.Long"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.sequence" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.Long">
    kir.return %v1 : !kir.type<"kotlin.Long">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.component5()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"kotlin.String"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.name" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.String">
    kir.return %v1 : !kir.type<"kotlin.String">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.component6()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.capability" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.copy(borg.trikeshed.kernel.KernelId,borg.trikeshed.kernel.KernelId?,borg.trikeshed.kernel.KernelId,kotlin.Long,kotlin.String,borg.trikeshed.kernel.KernelCapability)" (!kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"borg.trikeshed.kernel.KernelId?">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"borg.trikeshed.kernel.KernelTurn"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">, %v1: !kir.type<"borg.trikeshed.kernel.KernelId">, %v2: !kir.type<"borg.trikeshed.kernel.KernelId?">, %v3: !kir.type<"borg.trikeshed.kernel.KernelId">, %v4: !kir.type<"kotlin.Long">, %v5: !kir.type<"kotlin.String">, %v6: !kir.type<"borg.trikeshed.kernel.KernelCapability">):
    %v7 = kir.call "borg.trikeshed.kernel.KernelTurn.<init>(borg.trikeshed.kernel.KernelId,borg.trikeshed.kernel.KernelId?,borg.trikeshed.kernel.KernelId,kotlin.Long,kotlin.String,borg.trikeshed.kernel.KernelCapability)"(%v1, %v2, %v3, %v4, %v5, %v6) : (!kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"borg.trikeshed.kernel.KernelId?">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"borg.trikeshed.kernel.KernelTurn">
    kir.return %v7 : !kir.type<"borg.trikeshed.kernel.KernelTurn">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.copy$default(borg.trikeshed.kernel.KernelTurn,borg.trikeshed.kernel.KernelId,borg.trikeshed.kernel.KernelId?,borg.trikeshed.kernel.KernelId,kotlin.Long,kotlin.String,borg.trikeshed.kernel.KernelCapability,kotlin.Int,kotlin.Any?)" (!kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"borg.trikeshed.kernel.KernelId?">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Any?">) -> !kir.type<"borg.trikeshed.kernel.KernelTurn"> attributes {default_stub, static_stub} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">, %v1: !kir.type<"borg.trikeshed.kernel.KernelId">, %v2: !kir.type<"borg.trikeshed.kernel.KernelId?">, %v3: !kir.type<"borg.trikeshed.kernel.KernelId">, %v4: !kir.type<"kotlin.Long">, %v5: !kir.type<"kotlin.String">, %v6: !kir.type<"borg.trikeshed.kernel.KernelCapability">, %v7: !kir.type<"kotlin.Int">, %v8: !kir.type<"kotlin.Any?">):
    %v9 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v10 = kir.call "kotlin.Int.and(kotlin.Int)"(%v7, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v11 = kir.when : !kir.type<"borg.trikeshed.kernel.KernelId"> {
      kir.branch cond {
        %v12 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v13 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v10, %v12) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v13 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v1 : !kir.type<"borg.trikeshed.kernel.KernelId">
      }
      kir.branch cond {
        %v14 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v14 : !kir.type<"kotlin.Boolean">
      } then {
        %v15 = kir.get_field "borg.trikeshed.kernel.KernelTurn.kernel" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
        kir.yield %v15 : !kir.type<"borg.trikeshed.kernel.KernelId">
      }
    }
    %v16 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v17 = kir.call "kotlin.Int.and(kotlin.Int)"(%v7, %v16) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v18 = kir.when : !kir.type<"borg.trikeshed.kernel.KernelId?"> {
      kir.branch cond {
        %v19 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v20 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v17, %v19) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v20 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v2 : !kir.type<"borg.trikeshed.kernel.KernelId?">
      }
      kir.branch cond {
        %v21 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v21 : !kir.type<"kotlin.Boolean">
      } then {
        %v22 = kir.get_field "borg.trikeshed.kernel.KernelTurn.parent" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId?">
        kir.yield %v22 : !kir.type<"borg.trikeshed.kernel.KernelId?">
      }
    }
    %v23 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v24 = kir.call "kotlin.Int.and(kotlin.Int)"(%v7, %v23) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v25 = kir.when : !kir.type<"borg.trikeshed.kernel.KernelId"> {
      kir.branch cond {
        %v26 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v27 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v24, %v26) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v27 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v3 : !kir.type<"borg.trikeshed.kernel.KernelId">
      }
      kir.branch cond {
        %v28 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v28 : !kir.type<"kotlin.Boolean">
      } then {
        %v29 = kir.get_field "borg.trikeshed.kernel.KernelTurn.seat" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
        kir.yield %v29 : !kir.type<"borg.trikeshed.kernel.KernelId">
      }
    }
    %v30 = kir.const 8 : i32 -> !kir.type<"kotlin.Int">
    %v31 = kir.call "kotlin.Int.and(kotlin.Int)"(%v7, %v30) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v32 = kir.when : !kir.type<"kotlin.Long"> {
      kir.branch cond {
        %v33 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v34 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v31, %v33) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v34 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v4 : !kir.type<"kotlin.Long">
      }
      kir.branch cond {
        %v35 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v35 : !kir.type<"kotlin.Boolean">
      } then {
        %v36 = kir.get_field "borg.trikeshed.kernel.KernelTurn.sequence" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.Long">
        kir.yield %v36 : !kir.type<"kotlin.Long">
      }
    }
    %v37 = kir.const 16 : i32 -> !kir.type<"kotlin.Int">
    %v38 = kir.call "kotlin.Int.and(kotlin.Int)"(%v7, %v37) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v39 = kir.when : !kir.type<"kotlin.String"> {
      kir.branch cond {
        %v40 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v41 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v38, %v40) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v41 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v5 : !kir.type<"kotlin.String">
      }
      kir.branch cond {
        %v42 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v42 : !kir.type<"kotlin.Boolean">
      } then {
        %v43 = kir.get_field "borg.trikeshed.kernel.KernelTurn.name" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.String">
        kir.yield %v43 : !kir.type<"kotlin.String">
      }
    }
    %v44 = kir.const 32 : i32 -> !kir.type<"kotlin.Int">
    %v45 = kir.call "kotlin.Int.and(kotlin.Int)"(%v7, %v44) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v46 = kir.when : !kir.type<"borg.trikeshed.kernel.KernelCapability"> {
      kir.branch cond {
        %v47 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v48 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v45, %v47) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v48 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v6 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      }
      kir.branch cond {
        %v49 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v49 : !kir.type<"kotlin.Boolean">
      } then {
        %v50 = kir.get_field "borg.trikeshed.kernel.KernelTurn.capability" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
        kir.yield %v50 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
      }
    }
    %v51 = kir.call "borg.trikeshed.kernel.KernelTurn.copy(borg.trikeshed.kernel.KernelId,borg.trikeshed.kernel.KernelId?,borg.trikeshed.kernel.KernelId,kotlin.Long,kotlin.String,borg.trikeshed.kernel.KernelCapability)"(%v0, %v11, %v18, %v25, %v32, %v39, %v46) : (!kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"borg.trikeshed.kernel.KernelId?">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"borg.trikeshed.kernel.KernelTurn">
    kir.return %v51 : !kir.type<"borg.trikeshed.kernel.KernelTurn">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.toString()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"kotlin.String"> attributes {open, overrides = ["kotlin.Any.toString()"]} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.const "KernelTurn(" -> !kir.type<"kotlin.String">
    %v2 = kir.const "kernel=" -> !kir.type<"kotlin.String">
    %v3 = kir.get_field "borg.trikeshed.kernel.KernelTurn.kernel" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
    %v4 = kir.const ", " -> !kir.type<"kotlin.String">
    %v5 = kir.const "parent=" -> !kir.type<"kotlin.String">
    %v6 = kir.get_field "borg.trikeshed.kernel.KernelTurn.parent" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId?">
    %v7 = kir.const ", " -> !kir.type<"kotlin.String">
    %v8 = kir.const "seat=" -> !kir.type<"kotlin.String">
    %v9 = kir.get_field "borg.trikeshed.kernel.KernelTurn.seat" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
    %v10 = kir.const ", " -> !kir.type<"kotlin.String">
    %v11 = kir.const "sequence=" -> !kir.type<"kotlin.String">
    %v12 = kir.get_field "borg.trikeshed.kernel.KernelTurn.sequence" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.Long">
    %v13 = kir.const ", " -> !kir.type<"kotlin.String">
    %v14 = kir.const "name=" -> !kir.type<"kotlin.String">
    %v15 = kir.get_field "borg.trikeshed.kernel.KernelTurn.name" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.String">
    %v16 = kir.const ", " -> !kir.type<"kotlin.String">
    %v17 = kir.const "capability=" -> !kir.type<"kotlin.String">
    %v18 = kir.get_field "borg.trikeshed.kernel.KernelTurn.capability" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
    %v19 = kir.const ")" -> !kir.type<"kotlin.String">
    %v20 = kir.string_concat %v1, %v2, %v3, %v4, %v5, %v6, %v7, %v8, %v9, %v10, %v11, %v12, %v13, %v14, %v15, %v16, %v17, %v18, %v19 : !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelId?">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"kotlin.String"> -> !kir.type<"kotlin.String">
    kir.return %v20 : !kir.type<"kotlin.String">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.hashCode()" (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"kotlin.Int"> attributes {open, overrides = ["kotlin.Any.hashCode()"]} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelTurn.kernel" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
    %v2 = kir.call "borg.trikeshed.kernel.KernelId.hashCode()"(%v1) : (!kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.Int">
    %v3 = kir.cell %v2 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v4 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v5 = kir.const 31 : i32 -> !kir.type<"kotlin.Int">
    %v6 = kir.call "kotlin.Int.times(kotlin.Int)"(%v4, %v5) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v7 = kir.when : !kir.type<"kotlin.Int"> {
      kir.branch cond {
        %v8 = kir.get_field "borg.trikeshed.kernel.KernelTurn.parent" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId?">
        %v9 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v10 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v8, %v9) : (!kir.type<"borg.trikeshed.kernel.KernelId?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v10 : !kir.type<"kotlin.Boolean">
      } then {
        %v11 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        kir.yield %v11 : !kir.type<"kotlin.Int">
      }
      kir.branch cond {
        %v12 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v12 : !kir.type<"kotlin.Boolean">
      } then {
        %v13 = kir.get_field "borg.trikeshed.kernel.KernelTurn.parent" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId?">
        %v14 = kir.call "borg.trikeshed.kernel.KernelId.hashCode()"(%v13) : (!kir.type<"borg.trikeshed.kernel.KernelId?">) -> !kir.type<"kotlin.Int">
        kir.yield %v14 : !kir.type<"kotlin.Int">
      }
    }
    %v15 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v6, %v7) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.cell_set %v3, %v15 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v16 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v17 = kir.const 31 : i32 -> !kir.type<"kotlin.Int">
    %v18 = kir.call "kotlin.Int.times(kotlin.Int)"(%v16, %v17) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v19 = kir.get_field "borg.trikeshed.kernel.KernelTurn.seat" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
    %v20 = kir.call "borg.trikeshed.kernel.KernelId.hashCode()"(%v19) : (!kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.Int">
    %v21 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v18, %v20) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.cell_set %v3, %v21 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v22 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v23 = kir.const 31 : i32 -> !kir.type<"kotlin.Int">
    %v24 = kir.call "kotlin.Int.times(kotlin.Int)"(%v22, %v23) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v25 = kir.get_field "borg.trikeshed.kernel.KernelTurn.sequence" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.Long">
    %v26 = kir.call "kotlin.Long.hashCode()"(%v25) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v27 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v24, %v26) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.cell_set %v3, %v27 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v28 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v29 = kir.const 31 : i32 -> !kir.type<"kotlin.Int">
    %v30 = kir.call "kotlin.Int.times(kotlin.Int)"(%v28, %v29) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v31 = kir.get_field "borg.trikeshed.kernel.KernelTurn.name" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.String">
    %v32 = kir.call "kotlin.String.hashCode()"(%v31) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int">
    %v33 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v30, %v32) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.cell_set %v3, %v33 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v34 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v35 = kir.const 31 : i32 -> !kir.type<"kotlin.Int">
    %v36 = kir.call "kotlin.Int.times(kotlin.Int)"(%v34, %v35) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v37 = kir.get_field "borg.trikeshed.kernel.KernelTurn.capability" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
    %v38 = kir.call "kotlin.Enum.hashCode()"(%v37) : (!kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"kotlin.Int">
    %v39 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v36, %v38) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.cell_set %v3, %v39 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v40 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    kir.return %v40 : !kir.type<"kotlin.Int">
  }
  kir.func @"borg.trikeshed.kernel.KernelTurn.equals(kotlin.Any?)" (!kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Boolean"> attributes {open, overrides = ["kotlin.Any.equals(kotlin.Any?)"]} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelTurn">, %v1: !kir.type<"kotlin.Any?">):
    %v2 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v3 = kir.call "kotlin.internal.ir.EQEQEQ(kotlin.Any?,kotlin.Any?)"(%v0, %v1) : (!kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQEQ"}
        kir.yield %v3 : !kir.type<"kotlin.Boolean">
      } then {
        %v4 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.return %v4 : !kir.type<"kotlin.Boolean">
      }
    }
    %v5 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v6 = kir.type_op "NOT_INSTANCEOF" %v1 : !kir.type<"kotlin.Any?"> to "borg.trikeshed.kernel.KernelTurn" -> !kir.type<"kotlin.Boolean">
        kir.yield %v6 : !kir.type<"kotlin.Boolean">
      } then {
        %v7 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v7 : !kir.type<"kotlin.Boolean">
      }
    }
    %v8 = kir.type_op "IMPLICIT_CAST" %v1 : !kir.type<"kotlin.Any?"> to "borg.trikeshed.kernel.KernelTurn" -> !kir.type<"borg.trikeshed.kernel.KernelTurn">
    %v9 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v10 = kir.get_field "borg.trikeshed.kernel.KernelTurn.kernel" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
        %v11 = kir.get_field "borg.trikeshed.kernel.KernelTurn.kernel" %v8 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
        %v12 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v10, %v11) : (!kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v13 = kir.call "kotlin.Boolean.not()"(%v12) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v13 : !kir.type<"kotlin.Boolean">
      } then {
        %v14 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v14 : !kir.type<"kotlin.Boolean">
      }
    }
    %v15 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v16 = kir.get_field "borg.trikeshed.kernel.KernelTurn.parent" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId?">
        %v17 = kir.get_field "borg.trikeshed.kernel.KernelTurn.parent" %v8 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId?">
        %v18 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v16, %v17) : (!kir.type<"borg.trikeshed.kernel.KernelId?">, !kir.type<"borg.trikeshed.kernel.KernelId?">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v19 = kir.call "kotlin.Boolean.not()"(%v18) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v19 : !kir.type<"kotlin.Boolean">
      } then {
        %v20 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v20 : !kir.type<"kotlin.Boolean">
      }
    }
    %v21 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v22 = kir.get_field "borg.trikeshed.kernel.KernelTurn.seat" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
        %v23 = kir.get_field "borg.trikeshed.kernel.KernelTurn.seat" %v8 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
        %v24 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v22, %v23) : (!kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v25 = kir.call "kotlin.Boolean.not()"(%v24) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v25 : !kir.type<"kotlin.Boolean">
      } then {
        %v26 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v26 : !kir.type<"kotlin.Boolean">
      }
    }
    %v27 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v28 = kir.get_field "borg.trikeshed.kernel.KernelTurn.sequence" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.Long">
        %v29 = kir.get_field "borg.trikeshed.kernel.KernelTurn.sequence" %v8 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.Long">
        %v30 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v28, %v29) : (!kir.type<"kotlin.Long">, !kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v31 = kir.call "kotlin.Boolean.not()"(%v30) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v31 : !kir.type<"kotlin.Boolean">
      } then {
        %v32 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v32 : !kir.type<"kotlin.Boolean">
      }
    }
    %v33 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v34 = kir.get_field "borg.trikeshed.kernel.KernelTurn.name" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.String">
        %v35 = kir.get_field "borg.trikeshed.kernel.KernelTurn.name" %v8 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"kotlin.String">
        %v36 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v34, %v35) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v37 = kir.call "kotlin.Boolean.not()"(%v36) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v37 : !kir.type<"kotlin.Boolean">
      } then {
        %v38 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v38 : !kir.type<"kotlin.Boolean">
      }
    }
    %v39 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v40 = kir.get_field "borg.trikeshed.kernel.KernelTurn.capability" %v0 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
        %v41 = kir.get_field "borg.trikeshed.kernel.KernelTurn.capability" %v8 : !kir.type<"borg.trikeshed.kernel.KernelTurn"> -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
        %v42 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v40, %v41) : (!kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v43 = kir.call "kotlin.Boolean.not()"(%v42) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v43 : !kir.type<"kotlin.Boolean">
      } then {
        %v44 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v44 : !kir.type<"kotlin.Boolean">
      }
    }
    %v45 = kir.const true -> !kir.type<"kotlin.Boolean">
    kir.return %v45 : !kir.type<"kotlin.Boolean">
  }
  } {kind = "CLASS", superclass = "kotlin.Any"}
  kir.class @"borg.trikeshed.kernel.KernelReceipt" ["kotlin.Any"] {
  kir.func @"borg.trikeshed.kernel.KernelReceipt.<init>(borg.trikeshed.kernel.KernelTurn,borg.trikeshed.kernel.KernelOutcome,kotlin.Long,kotlin.String?)" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">, !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelOutcome">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String?">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">, %v1: !kir.type<"borg.trikeshed.kernel.KernelTurn">, %v2: !kir.type<"borg.trikeshed.kernel.KernelOutcome">, %v3: !kir.type<"kotlin.Long">, %v4: !kir.type<"kotlin.String?">):
    %v5 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"kotlin.Unit">
    kir.set_field "borg.trikeshed.kernel.KernelReceipt.turn" %v0, %v1 : !kir.type<"borg.trikeshed.kernel.KernelReceipt">, !kir.type<"borg.trikeshed.kernel.KernelTurn">
    kir.set_field "borg.trikeshed.kernel.KernelReceipt.outcome" %v0, %v2 : !kir.type<"borg.trikeshed.kernel.KernelReceipt">, !kir.type<"borg.trikeshed.kernel.KernelOutcome">
    kir.set_field "borg.trikeshed.kernel.KernelReceipt.elapsedMillis" %v0, %v3 : !kir.type<"borg.trikeshed.kernel.KernelReceipt">, !kir.type<"kotlin.Long">
    kir.set_field "borg.trikeshed.kernel.KernelReceipt.failure" %v0, %v4 : !kir.type<"borg.trikeshed.kernel.KernelReceipt">, !kir.type<"kotlin.String?">
    %v6 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v7 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v7 : !kir.type<"kotlin.Unit">
  }
    kir.field "turn" : !kir.type<"borg.trikeshed.kernel.KernelTurn"> {final}
  kir.func @"borg.trikeshed.kernel.KernelReceipt.<get-turn>()" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"borg.trikeshed.kernel.KernelTurn"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.turn" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelTurn">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelTurn">
  }
    kir.field "outcome" : !kir.type<"borg.trikeshed.kernel.KernelOutcome"> {final}
  kir.func @"borg.trikeshed.kernel.KernelReceipt.<get-outcome>()" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"borg.trikeshed.kernel.KernelOutcome"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.outcome" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelOutcome">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelOutcome">
  }
    kir.field "elapsedMillis" : !kir.type<"kotlin.Long"> {final}
  kir.func @"borg.trikeshed.kernel.KernelReceipt.<get-elapsedMillis>()" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"kotlin.Long"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.elapsedMillis" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.Long">
    kir.return %v1 : !kir.type<"kotlin.Long">
  }
    kir.field "failure" : !kir.type<"kotlin.String?"> {final}
  kir.func @"borg.trikeshed.kernel.KernelReceipt.<get-failure>()" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"kotlin.String?"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.failure" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.String?">
    kir.return %v1 : !kir.type<"kotlin.String?">
  }
  kir.func @"borg.trikeshed.kernel.KernelReceipt.component1()" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"borg.trikeshed.kernel.KernelTurn"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.turn" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelTurn">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelTurn">
  }
  kir.func @"borg.trikeshed.kernel.KernelReceipt.component2()" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"borg.trikeshed.kernel.KernelOutcome"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.outcome" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelOutcome">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelOutcome">
  }
  kir.func @"borg.trikeshed.kernel.KernelReceipt.component3()" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"kotlin.Long"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.elapsedMillis" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.Long">
    kir.return %v1 : !kir.type<"kotlin.Long">
  }
  kir.func @"borg.trikeshed.kernel.KernelReceipt.component4()" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"kotlin.String?"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.failure" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.String?">
    kir.return %v1 : !kir.type<"kotlin.String?">
  }
  kir.func @"borg.trikeshed.kernel.KernelReceipt.copy(borg.trikeshed.kernel.KernelTurn,borg.trikeshed.kernel.KernelOutcome,kotlin.Long,kotlin.String?)" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">, !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelOutcome">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String?">) -> !kir.type<"borg.trikeshed.kernel.KernelReceipt"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">, %v1: !kir.type<"borg.trikeshed.kernel.KernelTurn">, %v2: !kir.type<"borg.trikeshed.kernel.KernelOutcome">, %v3: !kir.type<"kotlin.Long">, %v4: !kir.type<"kotlin.String?">):
    %v5 = kir.call "borg.trikeshed.kernel.KernelReceipt.<init>(borg.trikeshed.kernel.KernelTurn,borg.trikeshed.kernel.KernelOutcome,kotlin.Long,kotlin.String?)"(%v1, %v2, %v3, %v4) : (!kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelOutcome">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String?">) -> !kir.type<"borg.trikeshed.kernel.KernelReceipt">
    kir.return %v5 : !kir.type<"borg.trikeshed.kernel.KernelReceipt">
  }
  kir.func @"borg.trikeshed.kernel.KernelReceipt.copy$default(borg.trikeshed.kernel.KernelReceipt,borg.trikeshed.kernel.KernelTurn,borg.trikeshed.kernel.KernelOutcome,kotlin.Long,kotlin.String?,kotlin.Int,kotlin.Any?)" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">, !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelOutcome">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String?">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Any?">) -> !kir.type<"borg.trikeshed.kernel.KernelReceipt"> attributes {default_stub, static_stub} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">, %v1: !kir.type<"borg.trikeshed.kernel.KernelTurn">, %v2: !kir.type<"borg.trikeshed.kernel.KernelOutcome">, %v3: !kir.type<"kotlin.Long">, %v4: !kir.type<"kotlin.String?">, %v5: !kir.type<"kotlin.Int">, %v6: !kir.type<"kotlin.Any?">):
    %v7 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v8 = kir.call "kotlin.Int.and(kotlin.Int)"(%v5, %v7) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v9 = kir.when : !kir.type<"borg.trikeshed.kernel.KernelTurn"> {
      kir.branch cond {
        %v10 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v11 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v8, %v10) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v11 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v1 : !kir.type<"borg.trikeshed.kernel.KernelTurn">
      }
      kir.branch cond {
        %v12 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v12 : !kir.type<"kotlin.Boolean">
      } then {
        %v13 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.turn" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelTurn">
        kir.yield %v13 : !kir.type<"borg.trikeshed.kernel.KernelTurn">
      }
    }
    %v14 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v15 = kir.call "kotlin.Int.and(kotlin.Int)"(%v5, %v14) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v16 = kir.when : !kir.type<"borg.trikeshed.kernel.KernelOutcome"> {
      kir.branch cond {
        %v17 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v18 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v15, %v17) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v18 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v2 : !kir.type<"borg.trikeshed.kernel.KernelOutcome">
      }
      kir.branch cond {
        %v19 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v19 : !kir.type<"kotlin.Boolean">
      } then {
        %v20 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.outcome" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelOutcome">
        kir.yield %v20 : !kir.type<"borg.trikeshed.kernel.KernelOutcome">
      }
    }
    %v21 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v22 = kir.call "kotlin.Int.and(kotlin.Int)"(%v5, %v21) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v23 = kir.when : !kir.type<"kotlin.Long"> {
      kir.branch cond {
        %v24 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v25 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v22, %v24) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v25 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v3 : !kir.type<"kotlin.Long">
      }
      kir.branch cond {
        %v26 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v26 : !kir.type<"kotlin.Boolean">
      } then {
        %v27 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.elapsedMillis" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.Long">
        kir.yield %v27 : !kir.type<"kotlin.Long">
      }
    }
    %v28 = kir.const 8 : i32 -> !kir.type<"kotlin.Int">
    %v29 = kir.call "kotlin.Int.and(kotlin.Int)"(%v5, %v28) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v30 = kir.when : !kir.type<"kotlin.String?"> {
      kir.branch cond {
        %v31 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v32 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v29, %v31) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v32 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v4 : !kir.type<"kotlin.String?">
      }
      kir.branch cond {
        %v33 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v33 : !kir.type<"kotlin.Boolean">
      } then {
        %v34 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.failure" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.String?">
        kir.yield %v34 : !kir.type<"kotlin.String?">
      }
    }
    %v35 = kir.call "borg.trikeshed.kernel.KernelReceipt.copy(borg.trikeshed.kernel.KernelTurn,borg.trikeshed.kernel.KernelOutcome,kotlin.Long,kotlin.String?)"(%v0, %v9, %v16, %v23, %v30) : (!kir.type<"borg.trikeshed.kernel.KernelReceipt">, !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelOutcome">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String?">) -> !kir.type<"borg.trikeshed.kernel.KernelReceipt">
    kir.return %v35 : !kir.type<"borg.trikeshed.kernel.KernelReceipt">
  }
  kir.func @"borg.trikeshed.kernel.KernelReceipt.toString()" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"kotlin.String"> attributes {open, overrides = ["kotlin.Any.toString()"]} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">):
    %v1 = kir.const "KernelReceipt(" -> !kir.type<"kotlin.String">
    %v2 = kir.const "turn=" -> !kir.type<"kotlin.String">
    %v3 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.turn" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelTurn">
    %v4 = kir.const ", " -> !kir.type<"kotlin.String">
    %v5 = kir.const "outcome=" -> !kir.type<"kotlin.String">
    %v6 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.outcome" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelOutcome">
    %v7 = kir.const ", " -> !kir.type<"kotlin.String">
    %v8 = kir.const "elapsedMillis=" -> !kir.type<"kotlin.String">
    %v9 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.elapsedMillis" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.Long">
    %v10 = kir.const ", " -> !kir.type<"kotlin.String">
    %v11 = kir.const "failure=" -> !kir.type<"kotlin.String">
    %v12 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.failure" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.String?">
    %v13 = kir.const ")" -> !kir.type<"kotlin.String">
    %v14 = kir.string_concat %v1, %v2, %v3, %v4, %v5, %v6, %v7, %v8, %v9, %v10, %v11, %v12, %v13 : !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelOutcome">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String?">, !kir.type<"kotlin.String"> -> !kir.type<"kotlin.String">
    kir.return %v14 : !kir.type<"kotlin.String">
  }
  kir.func @"borg.trikeshed.kernel.KernelReceipt.hashCode()" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"kotlin.Int"> attributes {open, overrides = ["kotlin.Any.hashCode()"]} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.turn" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelTurn">
    %v2 = kir.call "borg.trikeshed.kernel.KernelTurn.hashCode()"(%v1) : (!kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"kotlin.Int">
    %v3 = kir.cell %v2 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v4 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v5 = kir.const 31 : i32 -> !kir.type<"kotlin.Int">
    %v6 = kir.call "kotlin.Int.times(kotlin.Int)"(%v4, %v5) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v7 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.outcome" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelOutcome">
    %v8 = kir.call "kotlin.Enum.hashCode()"(%v7) : (!kir.type<"borg.trikeshed.kernel.KernelOutcome">) -> !kir.type<"kotlin.Int">
    %v9 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v6, %v8) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.cell_set %v3, %v9 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v10 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v11 = kir.const 31 : i32 -> !kir.type<"kotlin.Int">
    %v12 = kir.call "kotlin.Int.times(kotlin.Int)"(%v10, %v11) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v13 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.elapsedMillis" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.Long">
    %v14 = kir.call "kotlin.Long.hashCode()"(%v13) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v15 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v12, %v14) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.cell_set %v3, %v15 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v16 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v17 = kir.const 31 : i32 -> !kir.type<"kotlin.Int">
    %v18 = kir.call "kotlin.Int.times(kotlin.Int)"(%v16, %v17) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v19 = kir.when : !kir.type<"kotlin.Int"> {
      kir.branch cond {
        %v20 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.failure" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.String?">
        %v21 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v22 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v20, %v21) : (!kir.type<"kotlin.String?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v22 : !kir.type<"kotlin.Boolean">
      } then {
        %v23 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        kir.yield %v23 : !kir.type<"kotlin.Int">
      }
      kir.branch cond {
        %v24 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v24 : !kir.type<"kotlin.Boolean">
      } then {
        %v25 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.failure" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.String?">
        %v26 = kir.call "kotlin.String.hashCode()"(%v25) : (!kir.type<"kotlin.String?">) -> !kir.type<"kotlin.Int">
        kir.yield %v26 : !kir.type<"kotlin.Int">
      }
    }
    %v27 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v18, %v19) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.cell_set %v3, %v27 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v28 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    kir.return %v28 : !kir.type<"kotlin.Int">
  }
  kir.func @"borg.trikeshed.kernel.KernelReceipt.equals(kotlin.Any?)" (!kir.type<"borg.trikeshed.kernel.KernelReceipt">, !kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Boolean"> attributes {open, overrides = ["kotlin.Any.equals(kotlin.Any?)"]} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelReceipt">, %v1: !kir.type<"kotlin.Any?">):
    %v2 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v3 = kir.call "kotlin.internal.ir.EQEQEQ(kotlin.Any?,kotlin.Any?)"(%v0, %v1) : (!kir.type<"borg.trikeshed.kernel.KernelReceipt">, !kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQEQ"}
        kir.yield %v3 : !kir.type<"kotlin.Boolean">
      } then {
        %v4 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.return %v4 : !kir.type<"kotlin.Boolean">
      }
    }
    %v5 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v6 = kir.type_op "NOT_INSTANCEOF" %v1 : !kir.type<"kotlin.Any?"> to "borg.trikeshed.kernel.KernelReceipt" -> !kir.type<"kotlin.Boolean">
        kir.yield %v6 : !kir.type<"kotlin.Boolean">
      } then {
        %v7 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v7 : !kir.type<"kotlin.Boolean">
      }
    }
    %v8 = kir.type_op "IMPLICIT_CAST" %v1 : !kir.type<"kotlin.Any?"> to "borg.trikeshed.kernel.KernelReceipt" -> !kir.type<"borg.trikeshed.kernel.KernelReceipt">
    %v9 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v10 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.turn" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelTurn">
        %v11 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.turn" %v8 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelTurn">
        %v12 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v10, %v11) : (!kir.type<"borg.trikeshed.kernel.KernelTurn">, !kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v13 = kir.call "kotlin.Boolean.not()"(%v12) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v13 : !kir.type<"kotlin.Boolean">
      } then {
        %v14 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v14 : !kir.type<"kotlin.Boolean">
      }
    }
    %v15 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v16 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.outcome" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelOutcome">
        %v17 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.outcome" %v8 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"borg.trikeshed.kernel.KernelOutcome">
        %v18 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v16, %v17) : (!kir.type<"borg.trikeshed.kernel.KernelOutcome">, !kir.type<"borg.trikeshed.kernel.KernelOutcome">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v19 = kir.call "kotlin.Boolean.not()"(%v18) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v19 : !kir.type<"kotlin.Boolean">
      } then {
        %v20 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v20 : !kir.type<"kotlin.Boolean">
      }
    }
    %v21 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v22 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.elapsedMillis" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.Long">
        %v23 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.elapsedMillis" %v8 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.Long">
        %v24 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v22, %v23) : (!kir.type<"kotlin.Long">, !kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v25 = kir.call "kotlin.Boolean.not()"(%v24) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v25 : !kir.type<"kotlin.Boolean">
      } then {
        %v26 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v26 : !kir.type<"kotlin.Boolean">
      }
    }
    %v27 = kir.when : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v28 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.failure" %v0 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.String?">
        %v29 = kir.get_field "borg.trikeshed.kernel.KernelReceipt.failure" %v8 : !kir.type<"borg.trikeshed.kernel.KernelReceipt"> -> !kir.type<"kotlin.String?">
        %v30 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v28, %v29) : (!kir.type<"kotlin.String?">, !kir.type<"kotlin.String?">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        %v31 = kir.call "kotlin.Boolean.not()"(%v30) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
        kir.yield %v31 : !kir.type<"kotlin.Boolean">
      } then {
        %v32 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.return %v32 : !kir.type<"kotlin.Boolean">
      }
    }
    %v33 = kir.const true -> !kir.type<"kotlin.Boolean">
    kir.return %v33 : !kir.type<"kotlin.Boolean">
  }
  } {kind = "CLASS", superclass = "kotlin.Any"}
  kir.class @"borg.trikeshed.kernel.KernelPointcut" ["java.lang.AutoCloseable"] {
  kir.func @"borg.trikeshed.kernel.KernelPointcut.dispatch(borg.trikeshed.kernel.KernelTurn)" (!kir.type<"borg.trikeshed.kernel.KernelPointcut">, !kir.type<"borg.trikeshed.kernel.KernelTurn">) -> !kir.type<"kotlin.Unit"> attributes {abstract} {
  }
  kir.func @"borg.trikeshed.kernel.KernelPointcut.complete(borg.trikeshed.kernel.KernelReceipt)" (!kir.type<"borg.trikeshed.kernel.KernelPointcut">, !kir.type<"borg.trikeshed.kernel.KernelReceipt">) -> !kir.type<"kotlin.Unit"> attributes {abstract} {
  }
  } {kind = "INTERFACE", abstract}
  kir.class @"borg.trikeshed.kernel.KernelExecution" ["kotlin.coroutines.AbstractCoroutineContextElement"] {
  kir.func @"borg.trikeshed.kernel.KernelExecution.<init>(borg.trikeshed.kernel.KernelId,borg.trikeshed.kernel.KernelId?,borg.trikeshed.kernel.KernelId,borg.trikeshed.kernel.KernelCapability)" (!kir.type<"borg.trikeshed.kernel.KernelExecution">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"borg.trikeshed.kernel.KernelId?">, !kir.type<"borg.trikeshed.kernel.KernelId">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelExecution">, %v1: !kir.type<"borg.trikeshed.kernel.KernelId">, %v2: !kir.type<"borg.trikeshed.kernel.KernelId?">, %v3: !kir.type<"borg.trikeshed.kernel.KernelId">, %v4: !kir.type<"borg.trikeshed.kernel.KernelCapability">):
    %v5 = kir.object "borg.trikeshed.kernel.KernelExecution.Key" : !kir.type<"borg.trikeshed.kernel.KernelExecution.Key">
    %v6 = kir.call "kotlin.coroutines.AbstractCoroutineContextElement.<init>(kotlin.coroutines.CoroutineContext.Key<*>)"(%v0, %v5) : (!kir.type<"borg.trikeshed.kernel.KernelExecution">, !kir.type<"borg.trikeshed.kernel.KernelExecution.Key">) -> !kir.type<"kotlin.Unit">
    kir.set_field "borg.trikeshed.kernel.KernelExecution.kernel" %v0, %v1 : !kir.type<"borg.trikeshed.kernel.KernelExecution">, !kir.type<"borg.trikeshed.kernel.KernelId">
    kir.set_field "borg.trikeshed.kernel.KernelExecution.parent" %v0, %v2 : !kir.type<"borg.trikeshed.kernel.KernelExecution">, !kir.type<"borg.trikeshed.kernel.KernelId?">
    kir.set_field "borg.trikeshed.kernel.KernelExecution.seat" %v0, %v3 : !kir.type<"borg.trikeshed.kernel.KernelExecution">, !kir.type<"borg.trikeshed.kernel.KernelId">
    kir.set_field "borg.trikeshed.kernel.KernelExecution.capability" %v0, %v4 : !kir.type<"borg.trikeshed.kernel.KernelExecution">, !kir.type<"borg.trikeshed.kernel.KernelCapability">
    %v7 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v8 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v8 : !kir.type<"kotlin.Unit">
  }
    kir.field "kernel" : !kir.type<"borg.trikeshed.kernel.KernelId"> {carrier = !kir.type<"kotlin.String">, final}
  kir.func @"borg.trikeshed.kernel.KernelExecution.<get-kernel>()" (!kir.type<"borg.trikeshed.kernel.KernelExecution">) -> !kir.type<"borg.trikeshed.kernel.KernelId"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelExecution">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelExecution.kernel" %v0 : !kir.type<"borg.trikeshed.kernel.KernelExecution"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelId">
  }
    kir.field "parent" : !kir.type<"borg.trikeshed.kernel.KernelId?"> {final}
  kir.func @"borg.trikeshed.kernel.KernelExecution.<get-parent>()" (!kir.type<"borg.trikeshed.kernel.KernelExecution">) -> !kir.type<"borg.trikeshed.kernel.KernelId?"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelExecution">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelExecution.parent" %v0 : !kir.type<"borg.trikeshed.kernel.KernelExecution"> -> !kir.type<"borg.trikeshed.kernel.KernelId?">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelId?">
  }
    kir.field "seat" : !kir.type<"borg.trikeshed.kernel.KernelId"> {carrier = !kir.type<"kotlin.String">, final}
  kir.func @"borg.trikeshed.kernel.KernelExecution.<get-seat>()" (!kir.type<"borg.trikeshed.kernel.KernelExecution">) -> !kir.type<"borg.trikeshed.kernel.KernelId"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelExecution">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelExecution.seat" %v0 : !kir.type<"borg.trikeshed.kernel.KernelExecution"> -> !kir.type<"borg.trikeshed.kernel.KernelId">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelId">
  }
    kir.field "capability" : !kir.type<"borg.trikeshed.kernel.KernelCapability"> {final}
  kir.func @"borg.trikeshed.kernel.KernelExecution.<get-capability>()" (!kir.type<"borg.trikeshed.kernel.KernelExecution">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelExecution">):
    %v1 = kir.get_field "borg.trikeshed.kernel.KernelExecution.capability" %v0 : !kir.type<"borg.trikeshed.kernel.KernelExecution"> -> !kir.type<"borg.trikeshed.kernel.KernelCapability">
    kir.return %v1 : !kir.type<"borg.trikeshed.kernel.KernelCapability">
  }
  kir.class @"borg.trikeshed.kernel.KernelExecution.Key" ["kotlin.coroutines.CoroutineContext.Key<borg.trikeshed.kernel.KernelExecution>"] {
  kir.func @"borg.trikeshed.kernel.KernelExecution.Key.<init>()" (!kir.type<"borg.trikeshed.kernel.KernelExecution.Key">) -> !kir.type<"kotlin.Unit"> attributes {access = "private"} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelExecution.Key">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"borg.trikeshed.kernel.KernelExecution.Key">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  kir.func @"borg.trikeshed.kernel.KernelExecution.Key.require(borg.trikeshed.kernel.KernelCapability)" (!kir.type<"borg.trikeshed.kernel.KernelExecution.Key">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"kotlin.Unit"> attributes {suspend} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.kernel.KernelExecution.Key">, %v1: !kir.type<"borg.trikeshed.kernel.KernelCapability">):
    %v2 = kir.call "kotlinx.coroutines.currentCoroutineContext()"() : () -> !kir.type<"kotlin.coroutines.CoroutineContext"> {suspend}
    %v3 = kir.object "borg.trikeshed.kernel.KernelExecution.Key" : !kir.type<"borg.trikeshed.kernel.KernelExecution.Key">
    %v4 = kir.call "kotlin.coroutines.CoroutineContext.get(kotlin.coroutines.CoroutineContext.Key<E of kotlin.coroutines.CoroutineContext.get>)"(%v2, %v3) : (!kir.type<"kotlin.coroutines.CoroutineContext">, !kir.type<"borg.trikeshed.kernel.KernelExecution.Key">) -> !kir.type<"borg.trikeshed.kernel.KernelExecution?"> {origin = "GET_ARRAY_ELEMENT", type_args = ["borg.trikeshed.kernel.KernelExecution"]}
    %v5 = kir.when : !kir.type<"borg.trikeshed.kernel.KernelExecution"> {
      kir.branch cond {
        %v6 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v7 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v4, %v6) : (!kir.type<"borg.trikeshed.kernel.KernelExecution?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v7 : !kir.type<"kotlin.Boolean">
      } then {
        %v8 = kir.const unit -> !kir.type<"kotlin.Unit">
        kir.return %v8 : !kir.type<"kotlin.Unit">
      }
      kir.branch cond {
        %v9 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v9 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v4 : !kir.type<"borg.trikeshed.kernel.KernelExecution?">
      }
    }
    %v10 = kir.when {origin = "ANDAND"} : !kir.type<"kotlin.Boolean"> {
      kir.branch cond {
        %v11 = kir.call "borg.trikeshed.kernel.KernelExecution.<get-capability>()"(%v5) : (!kir.type<"borg.trikeshed.kernel.KernelExecution">) -> !kir.type<"borg.trikeshed.kernel.KernelCapability"> {origin = "GET_PROPERTY"}
        %v12 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v11, %v1) : (!kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v12 : !kir.type<"kotlin.Boolean">
      } then {
        %v13 = kir.when {origin = "OROR"} : !kir.type<"kotlin.Boolean"> {
          kir.branch cond {
            %v14 = kir.call "borg.trikeshed.kernel.KernelExecution.<get-parent>()"(%v5) : (!kir.type<"borg.trikeshed.kernel.KernelExecution">) -> !kir.type<"borg.trikeshed.kernel.KernelId?"> {origin = "GET_PROPERTY"}
            %v15 = kir.const unit -> !kir.type<"kotlin.Nothing?">
            %v16 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v14, %v15) : (!kir.type<"borg.trikeshed.kernel.KernelId?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
            kir.yield %v16 : !kir.type<"kotlin.Boolean">
          } then {
            %v17 = kir.const true -> !kir.type<"kotlin.Boolean">
            kir.yield %v17 : !kir.type<"kotlin.Boolean">
          }
          kir.branch cond {
            %v18 = kir.const true -> !kir.type<"kotlin.Boolean">
            kir.yield %v18 : !kir.type<"kotlin.Boolean">
          } then {
            %v19 = kir.get_static "borg.trikeshed.kernel.KernelCapability.COMPUTE" : !kir.type<"borg.trikeshed.kernel.KernelCapability">
            %v20 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v1, %v19) : (!kir.type<"borg.trikeshed.kernel.KernelCapability">, !kir.type<"borg.trikeshed.kernel.KernelCapability">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
            kir.yield %v20 : !kir.type<"kotlin.Boolean">
          }
        }
        kir.yield %v13 : !kir.type<"kotlin.Boolean">
      }
      kir.branch cond {
        %v21 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v21 : !kir.type<"kotlin.Boolean">
      } then {
        %v22 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.yield %v22 : !kir.type<"kotlin.Boolean">
      }
    }
    %v23 = kir.lambda () -> !kir.type<"kotlin.Any"> as !kir.type<"kotlin.Function0<kotlin.Any>"> {
    ^bb0:
      %v24 = kir.const "Kernel seat " -> !kir.type<"kotlin.String">
      %v25 = kir.call "borg.trikeshed.kernel.KernelExecution.<get-seat>()"(%v5) : (!kir.type<"borg.trikeshed.kernel.KernelExecution">) -> !kir.type<"borg.trikeshed.kernel.KernelId"> {origin = "GET_PROPERTY"}
      %v26 = kir.call "borg.trikeshed.kernel.KernelId.<get-value>()"(%v25) : (!kir.type<"borg.trikeshed.kernel.KernelId">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
      %v27 = kir.const " does not admit " -> !kir.type<"kotlin.String">
      %v28 = kir.string_concat %v24, %v26, %v27, %v1 : !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"borg.trikeshed.kernel.KernelCapability"> -> !kir.type<"kotlin.String">
      kir.return %v28 : !kir.type<"kotlin.String">
    }
    %v29 = kir.call "kotlin.check(kotlin.Boolean,kotlin.Function0<kotlin.Any>)"(%v10, %v23) : (!kir.type<"kotlin.Boolean">, !kir.type<"kotlin.Function0<kotlin.Any>">) -> !kir.type<"kotlin.Unit">
    %v30 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v30 : !kir.type<"kotlin.Unit">
  }
  } {kind = "OBJECT", companion}
  } {kind = "CLASS", superclass = "kotlin.coroutines.AbstractCoroutineContextElement"}
  kir.class @"borg.trikeshed.kernel.KernelLifecycle" ["kotlin.Any"] {
  kir.func @"borg.trikeshed.kernel.KernelLifecycle.<get-id>()" (!kir.type<"borg.trikeshed.kernel.KernelLifecycle">) -> !kir.type<"borg.trikeshed.kernel.KernelId"> attributes {abstract, default_accessor} {
  }
  kir.func @"borg.trikeshed.kernel.KernelLifecycle.drain()" (!kir.type<"borg.trikeshed.kernel.KernelLifecycle">) -> !kir.type<"kotlin.Unit"> attributes {abstract, suspend} {
  }
  } {kind = "INTERFACE", superclass = "kotlin.Any", abstract}
}

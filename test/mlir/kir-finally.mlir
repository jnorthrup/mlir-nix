// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts > $d/run.mlir && { mlir-runner -O2 $d/run.mlir -e main -entry-point-result=void > $d/out.txt; code=$?; } && test $code = 1 && FileCheck %s --check-prefix=OUT < $d/out.txt

// try/finally and try/catch/finally: a Kotlin program as TrikeShed's kir plugin imports it, with no change to the
// Kotlin.  The pending exception is stashed while the finally region runs, then restored and propagated; a throw in
// finally replaces it.  `run` exercises the normal and caught paths; `probe` has no catch, so its finally runs on a
// pending exception too, and the last probe(-1) leaves an uncaught IllegalArgumentException to @main (exit status 1,
// as the JVM).
//
//   package demo
//   fun run(x: Int): String {
//       var log = ""
//       try {
//           log = "body"
//           if (x < 0) throw IllegalArgumentException("neg")
//           log = log + "+ok"
//       } catch (e: IllegalArgumentException) {
//           log = log + "+caught"
//       } finally {
//           log = log + "+finally"
//       }
//       return log
//   }
//   fun probe(x: Int): String {
//       var log = ""
//       try {
//           log = "probe"
//           if (x < 0) throw IllegalArgumentException("boom")
//           log = log + "+ok"
//       } finally {
//           println(log + "+finally")
//       }
//       return log
//   }
//   fun main() {
//       println(run(1)); println(run(-1)); println(probe(1)); println(probe(-1)); println("unreached")
//   }
//
// The JVM run prints: body+ok+finally, body+caught+finally, probe+ok+finally, probe+ok, probe+finally, then
// "Exception in thread \"main\" java.lang.IllegalArgumentException: boom" and exits 1.
//
// CHECK: module attributes {kir.to_std = "3 written, 0 kept as kir"}
// CHECK-LABEL: func.func @run(%{{.*}}: i32) -> !llvm.ptr
// CHECK: call @__kir_exception_matches(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> i1
// CHECK-LABEL: func.func @probe(%{{.*}}: i32) -> !llvm.ptr
// OUT: body+ok+finally
// OUT-NEXT: body+caught+finally
// OUT-NEXT: probe+ok+finally
// OUT-NEXT: probe+ok
// OUT-NEXT: probe+finally
// OUT-NEXT: Exception in thread "main" java.lang.IllegalArgumentException: boom
module {

  kir.func @"demo.run(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> attributes {facade = "demo/Demo22Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.const "" -> !kir.type<"kotlin.String">
    %v2 = kir.cell %v1 : !kir.type<"kotlin.String"> -> !kir.cell<"kotlin.String">
    %v3 = kir.try : !kir.type<"kotlin.Unit"> {
      %v4 = kir.const "body" -> !kir.type<"kotlin.String">
      kir.cell_set %v2, %v4 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
      %v5 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v6 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
          %v7 = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%v0, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LT"}
          kir.yield %v7 : !kir.type<"kotlin.Boolean">
        } then {
          %v8 = kir.const "neg" -> !kir.type<"kotlin.String">
          %v9 = kir.call "java.lang.IllegalArgumentException.<init>(@[FlexibleNullability] kotlin.String?)"(%v8) : (!kir.type<"kotlin.String">) -> !kir.type<"java.lang.IllegalArgumentException">
          kir.throw %v9 : !kir.type<"java.lang.IllegalArgumentException">
        }
      }
      %v10 = kir.cell_get %v2 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
      %v11 = kir.const "+ok" -> !kir.type<"kotlin.String">
      %v12 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v10, %v11) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      kir.cell_set %v2, %v12 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
      %v13 = kir.const unit -> !kir.type<"kotlin.Unit">
      kir.yield %v13 : !kir.type<"kotlin.Unit">
    } {
      kir.catch "java.lang.IllegalArgumentException" {
        %v14 = kir.catch_param : !kir.type<"java.lang.IllegalArgumentException">
        %v15 = kir.cell_get %v2 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
        %v16 = kir.const "+caught" -> !kir.type<"kotlin.String">
        %v17 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v15, %v16) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        kir.cell_set %v2, %v17 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
        %v18 = kir.const unit -> !kir.type<"kotlin.Unit">
        kir.yield %v18 : !kir.type<"kotlin.Unit">
      }
    }
    {
      %v19 = kir.cell_get %v2 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
      %v20 = kir.const "+finally" -> !kir.type<"kotlin.String">
      %v21 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v19, %v20) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      kir.cell_set %v2, %v21 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
      %v22 = kir.const unit -> !kir.type<"kotlin.Unit">
      kir.yield %v22 : !kir.type<"kotlin.Unit">
    }
    %v23 = kir.cell_get %v2 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
    kir.return %v23 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.probe(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> attributes {facade = "demo/Demo22Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.const "" -> !kir.type<"kotlin.String">
    %v2 = kir.cell %v1 : !kir.type<"kotlin.String"> -> !kir.cell<"kotlin.String">
    %v3 = kir.try : !kir.type<"kotlin.Unit"> {
      %v4 = kir.const "probe" -> !kir.type<"kotlin.String">
      kir.cell_set %v2, %v4 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
      %v5 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v6 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
          %v7 = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%v0, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LT"}
          kir.yield %v7 : !kir.type<"kotlin.Boolean">
        } then {
          %v8 = kir.const "boom" -> !kir.type<"kotlin.String">
          %v9 = kir.call "java.lang.IllegalArgumentException.<init>(@[FlexibleNullability] kotlin.String?)"(%v8) : (!kir.type<"kotlin.String">) -> !kir.type<"java.lang.IllegalArgumentException">
          kir.throw %v9 : !kir.type<"java.lang.IllegalArgumentException">
        }
      }
      %v10 = kir.cell_get %v2 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
      %v11 = kir.const "+ok" -> !kir.type<"kotlin.String">
      %v12 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v10, %v11) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      kir.cell_set %v2, %v12 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
      %v13 = kir.const unit -> !kir.type<"kotlin.Unit">
      kir.yield %v13 : !kir.type<"kotlin.Unit">
    } {
    }
    {
      %v14 = kir.cell_get %v2 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
      %v15 = kir.const "+finally" -> !kir.type<"kotlin.String">
      %v16 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v14, %v15) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      %v17 = kir.call "kotlin.io.println(kotlin.Any?)"(%v16) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
      kir.yield %v17 : !kir.type<"kotlin.Unit">
    }
    %v18 = kir.cell_get %v2 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
    kir.return %v18 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo22Kt"} {
  ^bb0:
    %v0 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.call "demo.run(kotlin.Int)"(%v0) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v2 = kir.call "kotlin.io.println(kotlin.Any?)"(%v1) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v3 = kir.const -1 : i32 -> !kir.type<"kotlin.Int">
    %v4 = kir.call "demo.run(kotlin.Int)"(%v3) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v5 = kir.call "kotlin.io.println(kotlin.Any?)"(%v4) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v6 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v7 = kir.call "demo.probe(kotlin.Int)"(%v6) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v8 = kir.call "kotlin.io.println(kotlin.Any?)"(%v7) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v9 = kir.const -1 : i32 -> !kir.type<"kotlin.Int">
    %v10 = kir.call "demo.probe(kotlin.Int)"(%v9) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v11 = kir.call "kotlin.io.println(kotlin.Any?)"(%v10) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v12 = kir.const "unreached" -> !kir.type<"kotlin.String">
    %v13 = kir.call "kotlin.io.println(kotlin.Any?)"(%v12) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v14 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v14 : !kir.type<"kotlin.Unit">
  }

}

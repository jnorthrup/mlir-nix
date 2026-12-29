// RUN: (echo 'module {'; cat %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') | mlnix-opt --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s

// More made than a machine holds: 200000 strings, of which every thousandth is kept in a chain that one reference leads to.
// On the metal utils/mach/runtime.mlir's heap is 4 MiB, so it is collected many times under way, and the chain is there at
// the end: scripts/kir-boot.sh aarch64 test/mlir/kir-heap.mlir (and riscv64).  The hosted run, libc's malloc, says what the
// boot must.
//
//   package demo
//   class Node(val name: String, val next: Node?)
//   fun main() {
//       var kept: Node? = null
//       var n = 0
//       while (n < 200000) {
//           val name = "node " + n
//           if (n % 1000 == 0) kept = Node(name, kept)
//           n++
//       }
//       var count = 0
//       var length = 0
//       var at = kept
//       while (at != null) { count++; length += at.name.length; at = at.next }
//       println(kept!!.name)
//       println(count)
//       println(length)
//   }
//
// CHECK: node 199000
// CHECK-NEXT: 200
// CHECK-NEXT: 2087
module {
  kir.class @"demo.Node" ["kotlin.Any"] {
  kir.func @"demo.Node.<init>(kotlin.String,demo.Node?)" (!kir.type<"demo.Node">, !kir.type<"kotlin.String">, !kir.type<"demo.Node?">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Node">, %v1: !kir.type<"kotlin.String">, %v2: !kir.type<"demo.Node?">):
    %v3 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Node">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Node.name" %v0, %v1 : !kir.type<"demo.Node">, !kir.type<"kotlin.String">
    kir.set_field "demo.Node.next" %v0, %v2 : !kir.type<"demo.Node">, !kir.type<"demo.Node?">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
  }
    kir.field "name" : !kir.type<"kotlin.String"> {final}
  kir.func @"demo.Node.<get-name>()" (!kir.type<"demo.Node">) -> !kir.type<"kotlin.String"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Node">):
    %v1 = kir.get_field "demo.Node.name" %v0 : !kir.type<"demo.Node"> -> !kir.type<"kotlin.String">
    kir.return %v1 : !kir.type<"kotlin.String">
  }
    kir.field "next" : !kir.type<"demo.Node?"> {final}
  kir.func @"demo.Node.<get-next>()" (!kir.type<"demo.Node">) -> !kir.type<"demo.Node?"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Node">):
    %v1 = kir.get_field "demo.Node.next" %v0 : !kir.type<"demo.Node"> -> !kir.type<"demo.Node?">
    kir.return %v1 : !kir.type<"demo.Node?">
  }
  } {kind = "CLASS", superclass = "kotlin.Any"}
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/HeapKt"} {
  ^bb0:
    %v0 = kir.const unit -> !kir.type<"kotlin.Nothing?">
    %v1 = kir.cell %v0 : !kir.type<"kotlin.Nothing?"> -> !kir.cell<"demo.Node?">
    %v2 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v3 = kir.cell %v2 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v4 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v5 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v6 = kir.const 200000 : i32 -> !kir.type<"kotlin.Int">
      %v7 = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%v5, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LT"}
      kir.yield %v7 : !kir.type<"kotlin.Boolean">
    } body {
      %v8 = kir.const "node " -> !kir.type<"kotlin.String">
      %v9 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v10 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v8, %v9) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      %v11 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v12 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
          %v13 = kir.const 1000 : i32 -> !kir.type<"kotlin.Int">
          %v14 = kir.call "kotlin.Int.rem(kotlin.Int)"(%v12, %v13) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PERC"}
          %v15 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
          %v16 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v14, %v15) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
          kir.yield %v16 : !kir.type<"kotlin.Boolean">
        } then {
          %v17 = kir.cell_get %v1 : !kir.cell<"demo.Node?"> -> !kir.type<"demo.Node?">
          %v18 = kir.call "demo.Node.<init>(kotlin.String,demo.Node?)"(%v10, %v17) : (!kir.type<"kotlin.String">, !kir.type<"demo.Node?">) -> !kir.type<"demo.Node">
          kir.cell_set %v1, %v18 : !kir.cell<"demo.Node?">, !kir.type<"demo.Node">
          %v19 = kir.const unit -> !kir.type<"kotlin.Unit">
          kir.yield %v19 : !kir.type<"kotlin.Unit">
        }
      }
      %v20 = kir.cell_get %v3 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v21 = kir.call "kotlin.Int.inc()"(%v20) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "POSTFIX_INCR"}
      kir.cell_set %v3, %v21 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v22 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v20 : !kir.type<"kotlin.Int"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    }
    %v23 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v24 = kir.cell %v23 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v25 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v26 = kir.cell %v25 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v27 = kir.cell_get %v1 : !kir.cell<"demo.Node?"> -> !kir.type<"demo.Node?">
    %v28 = kir.cell %v27 : !kir.type<"demo.Node?"> -> !kir.cell<"demo.Node?">
    %v29 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v30 = kir.cell_get %v28 : !kir.cell<"demo.Node?"> -> !kir.type<"demo.Node?">
      %v31 = kir.const unit -> !kir.type<"kotlin.Nothing?">
      %v32 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v30, %v31) : (!kir.type<"demo.Node?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
      %v33 = kir.call "kotlin.Boolean.not()"(%v32) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Boolean"> {origin = "EXCLEQ"}
      kir.yield %v33 : !kir.type<"kotlin.Boolean">
    } body {
      %v34 = kir.cell_get %v24 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v35 = kir.call "kotlin.Int.inc()"(%v34) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "POSTFIX_INCR"}
      kir.cell_set %v24, %v35 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v36 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v34 : !kir.type<"kotlin.Int"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
      %v37 = kir.cell_get %v26 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v38 = kir.cell_get %v28 : !kir.cell<"demo.Node?"> -> !kir.type<"demo.Node?">
      %v39 = kir.type_op "IMPLICIT_CAST" %v38 : !kir.type<"demo.Node?"> to "demo.Node" -> !kir.type<"demo.Node">
      %v40 = kir.call "demo.Node.<get-name>()"(%v39) : (!kir.type<"demo.Node">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
      %v41 = kir.call "kotlin.String.<get-length>()"(%v40) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
      %v42 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v37, %v41) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v26, %v42 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v43 = kir.cell_get %v28 : !kir.cell<"demo.Node?"> -> !kir.type<"demo.Node?">
      %v44 = kir.type_op "IMPLICIT_CAST" %v43 : !kir.type<"demo.Node?"> to "demo.Node" -> !kir.type<"demo.Node">
      %v45 = kir.call "demo.Node.<get-next>()"(%v44) : (!kir.type<"demo.Node">) -> !kir.type<"demo.Node?"> {origin = "GET_PROPERTY"}
      kir.cell_set %v28, %v45 : !kir.cell<"demo.Node?">, !kir.type<"demo.Node?">
    }
    %v46 = kir.cell_get %v1 : !kir.cell<"demo.Node?"> -> !kir.type<"demo.Node?">
    %v47 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v46) : (!kir.type<"demo.Node?">) -> !kir.type<"demo.Node"> {origin = "EXCLEXCL", type_args = ["demo.Node"]}
    %v48 = kir.call "demo.Node.<get-name>()"(%v47) : (!kir.type<"demo.Node">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
    %v49 = kir.call "kotlin.io.println(kotlin.Any?)"(%v48) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v50 = kir.cell_get %v24 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v51 = kir.call "kotlin.io.println(kotlin.Int)"(%v50) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v52 = kir.cell_get %v26 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v53 = kir.call "kotlin.io.println(kotlin.Int)"(%v52) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v54 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v54 : !kir.type<"kotlin.Unit">
  }
}

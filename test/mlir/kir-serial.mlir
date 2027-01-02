// RUN: (echo 'module {'; cat %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') | mlnix-opt --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: (echo 'module {'; cat %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') | mlnix-opt --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts > ${TMPDIR:-/tmp}/kir-serial.$$.mlir; printf 'legion 1\n' | mlir-runner -O2 ${TMPDIR:-/tmp}/kir-serial.$$.mlir -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT; r=$?; rm ${TMPDIR:-/tmp}/kir-serial.$$.mlir; exit $r

// The serial line read by lowered Kotlin: `external fun serial_poll(): Int` is a byte that has been received, or -1 while
// there is none, and the reader sleeps until there is one (serial_await).  In the image utils/mach/runtime.mlir defines
// both, over the machine's UART or its virtio console; on a hosted run lowered/kir/HostRuntime.mlir's is standard input,
// whose end is Ctrl-D (4).
//
//   package demo
//   external fun serial_poll(): Int
//   external fun serial_await()
//   fun main() {
//       var n = 0
//       while (true) {
//           val c = serial_poll()
//           if (c < 0) serial_await()
//           else if (c == 4) break
//           else { n++; print((if (c >= 97 && c <= 122) c - 32 else c).toChar()) }
//       }
//       println(n)
//   }
//
// The boot, on a line whose text ends in Ctrl-D: INPUT=file scripts/kir-boot.sh aarch64 test/mlir/kir-serial.mlir, and
// with CONSOLE=virtio the same over the virtio console.
//
// CHECK: module attributes {kir.to_std = "1 written, 0 kept as kir"}
// CHECK: call @serial_poll() : () -> i32
// CHECK: call @serial_await() : () -> ()
// OUT: LEGION 1
// OUT-NEXT: 9
module {
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/SerialKt"} {
  ^bb0:
    %v0 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.cell %v0 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v2 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v3 = kir.const true -> !kir.type<"kotlin.Boolean">
      kir.yield %v3 : !kir.type<"kotlin.Boolean">
    } body {
      %v4 = kir.call "demo.serial_poll()"() : () -> !kir.type<"kotlin.Int">
      %v5 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v6 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
          %v7 = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%v4, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LT"}
          kir.yield %v7 : !kir.type<"kotlin.Boolean">
        } then {
          %v8 = kir.call "demo.serial_await()"() : () -> !kir.type<"kotlin.Unit">
          kir.yield %v8 : !kir.type<"kotlin.Unit">
        }
        kir.branch cond {
          %v9 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
          %v10 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v4, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
          kir.yield %v10 : !kir.type<"kotlin.Boolean">
        } then {
          kir.break
        }
        kir.branch cond {
          %v11 = kir.const true -> !kir.type<"kotlin.Boolean">
          kir.yield %v11 : !kir.type<"kotlin.Boolean">
        } then {
          %v12 = kir.cell_get %v1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
          %v13 = kir.call "kotlin.Int.inc()"(%v12) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "POSTFIX_INCR"}
          kir.cell_set %v1, %v13 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
          %v14 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v12 : !kir.type<"kotlin.Int"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
          %v15 = kir.when {origin = "IF"} : !kir.type<"kotlin.Int"> {
            kir.branch cond {
              %v16 = kir.when {origin = "ANDAND"} : !kir.type<"kotlin.Boolean"> {
                kir.branch cond {
                  %v17 = kir.const 97 : i32 -> !kir.type<"kotlin.Int">
                  %v18 = kir.call "kotlin.internal.ir.greaterOrEqual(kotlin.Int,kotlin.Int)"(%v4, %v17) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GTEQ"}
                  kir.yield %v18 : !kir.type<"kotlin.Boolean">
                } then {
                  %v19 = kir.const 122 : i32 -> !kir.type<"kotlin.Int">
                  %v20 = kir.call "kotlin.internal.ir.lessOrEqual(kotlin.Int,kotlin.Int)"(%v4, %v19) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LTEQ"}
                  kir.yield %v20 : !kir.type<"kotlin.Boolean">
                }
                kir.branch cond {
                  %v21 = kir.const true -> !kir.type<"kotlin.Boolean">
                  kir.yield %v21 : !kir.type<"kotlin.Boolean">
                } then {
                  %v22 = kir.const false -> !kir.type<"kotlin.Boolean">
                  kir.yield %v22 : !kir.type<"kotlin.Boolean">
                }
              }
              kir.yield %v16 : !kir.type<"kotlin.Boolean">
            } then {
              %v23 = kir.const 32 : i32 -> !kir.type<"kotlin.Int">
              %v24 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v4, %v23) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
              kir.yield %v24 : !kir.type<"kotlin.Int">
            }
            kir.branch cond {
              %v25 = kir.const true -> !kir.type<"kotlin.Boolean">
              kir.yield %v25 : !kir.type<"kotlin.Boolean">
            } then {
              kir.yield %v4 : !kir.type<"kotlin.Int">
            }
          }
          %v26 = kir.call "kotlin.Int.toChar()"(%v15) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Char">
          %v27 = kir.call "kotlin.io.print(kotlin.Char)"(%v26) : (!kir.type<"kotlin.Char">) -> !kir.type<"kotlin.Unit">
          kir.yield %v27 : !kir.type<"kotlin.Unit">
        }
      }
    }
    %v28 = kir.cell_get %v1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v29 = kir.call "kotlin.io.println(kotlin.Int)"(%v28) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v30 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v30 : !kir.type<"kotlin.Unit">
  }
}

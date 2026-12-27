// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// An external function of the kernel runtime, called from Kotlin: `external fun await(): Long` is @await.  In the
// image utils/mach/runtime.mlir defines it: the first call starts the machine's timer and its interrupt
// (utils/mach/aarch64/machine.mlir: GIC, timer 30, start.S's vector table), sleeps until the timer fires, and returns
// 1.  A second call takes a second interrupt.  On a hosted run lowered/kir/HostRuntime.mlir answers 1 each time.
//
//   package demo
//   external fun await(): Long
//   fun main() {
//       println("arming")
//       val one = await()
//       println(one)
//       val two = await()
//       println(one + two)
//   }
//
// The hosted run (and the boot, with two timer interrupts) prints: arming, 1, 2
// scripts/kir-boot.sh aarch64 test/mlir/kir-await.mlir irq checks the interrupts.
//
// CHECK: module attributes {kir.to_std = "1 written, 0 kept as kir"}
// CHECK-LABEL: func.func @main()
// CHECK: call @await() : () -> i64
// CHECK: call @await() : () -> i64
// OUT: arming
// OUT-NEXT: 1
// OUT-NEXT: 2
module {
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo18Kt"} {
  ^bb0:
    %v0 = kir.const "arming" -> !kir.type<"kotlin.String">
    %v1 = kir.call "kotlin.io.println(kotlin.Any?)"(%v0) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.call "demo.await()"() : () -> !kir.type<"kotlin.Long">
    %v3 = kir.call "kotlin.io.println(kotlin.Long)"(%v2) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Unit">
    %v4 = kir.call "demo.await()"() : () -> !kir.type<"kotlin.Long">
    %v5 = kir.call "kotlin.Long.plus(kotlin.Long)"(%v2, %v4) : (!kir.type<"kotlin.Long">, !kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Long"> {origin = "PLUS"}
    %v6 = kir.call "kotlin.io.println(kotlin.Long)"(%v5) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Unit">
    %v7 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v7 : !kir.type<"kotlin.Unit">
  }
}

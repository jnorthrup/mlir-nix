// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// A device beyond the serial line and the timer: the virtio-net MAC, read by lowered Kotlin.  `external fun
// nic_mac(i: Int): Int` is @nic_mac of utils/mach/virtio-net.mlir (probes the virtio-mmio transports, resets the
// device, negotiates MAC and ANY_LAYOUT, and reads byte i of the MAC from its configuration space).  On QEMU the
// device is added by the caller:
//   QEMU_OPTIONS="-netdev user,id=n0 -device virtio-net-device,netdev=n0,mac=52:54:00:12:34:56" scripts/kir-boot.sh aarch64 test/mlir/kir-virtio.mlir
// and the six bytes 52:54:00:12:34:56 print as 82, 84, 0, 18, 52, 86 (the scripted MAC of HostRuntime.mlir and of
// test/mlir/nos.mlir).  With no device the driver answers 0 for every byte.
//
//   package demo
//   external fun nic_mac(i: Int): Int
//   fun main() { println(nic_mac(0)); println(nic_mac(1)); println(nic_mac(2)); println(nic_mac(3)); println(nic_mac(4)); println(nic_mac(5)) }
//
// CHECK: module attributes {kir.to_std = "1 written, 0 kept as kir"}
// CHECK-LABEL: func.func @main()
// CHECK: call @nic_mac(%{{.*}}) : (i32) -> i32
// CHECK: call @nic_mac(%{{.*}}) : (i32) -> i32
// CHECK: call @nic_mac(%{{.*}}) : (i32) -> i32
// OUT: 82
// OUT-NEXT: 84
// OUT-NEXT: 0
// OUT-NEXT: 18
// OUT-NEXT: 52
// OUT-NEXT: 86
module {
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo23Kt"} {
  ^bb0:
    %v0 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.call "demo.nic_mac(kotlin.Int)"(%v0) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v2 = kir.call "kotlin.io.println(kotlin.Int)"(%v1) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v3 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v4 = kir.call "demo.nic_mac(kotlin.Int)"(%v3) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v5 = kir.call "kotlin.io.println(kotlin.Int)"(%v4) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v6 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v7 = kir.call "demo.nic_mac(kotlin.Int)"(%v6) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v8 = kir.call "kotlin.io.println(kotlin.Int)"(%v7) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v9 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v10 = kir.call "demo.nic_mac(kotlin.Int)"(%v9) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v11 = kir.call "kotlin.io.println(kotlin.Int)"(%v10) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v12 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v13 = kir.call "demo.nic_mac(kotlin.Int)"(%v12) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v14 = kir.call "kotlin.io.println(kotlin.Int)"(%v13) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v15 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v16 = kir.call "demo.nic_mac(kotlin.Int)"(%v15) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v17 = kir.call "kotlin.io.println(kotlin.Int)"(%v16) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v18 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v18 : !kir.type<"kotlin.Unit">
  }
}

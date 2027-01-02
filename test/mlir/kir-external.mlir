// RUN: (echo 'module {'; cat %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') | mlnix-opt --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: (echo 'module {'; cat %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') | mlnix-opt --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts > ${TMPDIR:-/tmp}/kir-external.$$.mlir; mlir-runner -O2 ${TMPDIR:-/tmp}/kir-external.$$.mlir -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT; r=$?; rm ${TMPDIR:-/tmp}/kir-external.$$.mlir; exit $r

// A module that holds kir beside functions of its own.  A call of an `external fun` is a call of the func.func of its name
// (as legion/virtio's are of utils/mach/darwin/hypervisor.mlir's).  A Kotlin function whose name the module has given to
// another, here a member called read beside libc's, is written under one that is free; and @main is the top-level main(),
// not the member that stands before it.
//
//   package demo
//   external fun twice(x: Int): Int
//   class Line {
//       fun main(x: Int): Int = read(x)
//       fun read(x: Int): Int = twice(x).countTrailingZeroBits()
//   }
//   fun main() {
//       println(Line().main(20))
//       println(0.countTrailingZeroBits())
//   }

// CHECK: module attributes {kir.to_std = "4 written, 0 kept as kir"}
// CHECK-DAG: llvm.func @read(i32, !llvm.ptr, i64) -> i64
// CHECK-DAG: func.func @main() attributes {kir.facade = "demo/ExternalKt"
// CHECK-DAG: func.func @main_1({{.*}}kir.name = "demo.Line.main(kotlin.Int)"
// CHECK-DAG: func.func @read_1({{.*}}kir.name = "demo.Line.read(kotlin.Int)"
// CHECK-DAG: call @twice(%{{.*}}) : (i32) -> i32
// OUT: 3
// OUT-NEXT: 32

module {
  llvm.func @read(i32, !llvm.ptr, i64) -> i64
  func.func @twice(%x: i32) -> i32 {
    %sum = arith.addi %x, %x : i32
    return %sum : i32
  }
  kir.class @"demo.Line" ["kotlin.Any"] {
  kir.func @"demo.Line.<init>()" (!kir.type<"demo.Line">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Line">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Line">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.Line.main(kotlin.Int)" (!kir.type<"demo.Line">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%v0: !kir.type<"demo.Line">, %v1: !kir.type<"kotlin.Int">):
    %v2 = kir.call "demo.Line.read(kotlin.Int)"(%v0, %v1) : (!kir.type<"demo.Line">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %v2 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.Line.read(kotlin.Int)" (!kir.type<"demo.Line">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%v0: !kir.type<"demo.Line">, %v1: !kir.type<"kotlin.Int">):
    %v2 = kir.call "demo.twice(kotlin.Int)"(%v1) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v3 = kir.call "kotlin.countTrailingZeroBits(kotlin.Int)"(%v2) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %v3 : !kir.type<"kotlin.Int">
  }
  } {kind = "CLASS", superclass = "kotlin.Any"}
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/ExternalKt"} {
  ^bb0:
    %v0 = kir.call "demo.Line.<init>()"() : () -> !kir.type<"demo.Line">
    %v1 = kir.const 20 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.call "demo.Line.main(kotlin.Int)"(%v0, %v1) : (!kir.type<"demo.Line">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v3 = kir.call "kotlin.io.println(kotlin.Int)"(%v2) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v4 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v5 = kir.call "kotlin.countTrailingZeroBits(kotlin.Int)"(%v4) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v6 = kir.call "kotlin.io.println(kotlin.Int)"(%v5) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v7 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v7 : !kir.type<"kotlin.Unit">
  }
}

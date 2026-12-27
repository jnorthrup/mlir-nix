// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" --mach-to-trikeshed --trikeshed-lower-cursors 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir %S/../../lowered/kir/HostRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" --mach-to-trikeshed --trikeshed-lower-cursors | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// A mach port ring firing a subscriber written in Kotlin: a mixed MLIR/kir module.  The hand-written kernel
// allocates a port of 4 rows of i64, wires it to @deliver, sends 7 and 42 and flushes it.  @deliver (MLIR) reads the
// rows the port held and calls @handle, which is the kir-lowered Kotlin function
//   package demo
//   fun handle(value: Long) { println(value) }
// The module declares `func.func private @handle(i64)` for the wrapper's call; kir-to-std defines @handle and
// erases the declaration.  mach-to-trikeshed and trikeshed-lower-cursors then turn the port and its fire into
// TrikeShed rings and a call of @deliver over the slab.  On QEMU the same image links utils/mach/runtime.mlir and
// machine.mlir (scripts/kir-boot.sh runs the mach passes when the module has mach ops).
//
// CHECK: module attributes {kir.to_std = "1 written, 0 kept as kir"}
// CHECK-LABEL: func.func @handle(%{{.*}}: i64)
// CHECK: call @__kir_print_long(%{{.*}}) : (i64) -> ()
// CHECK-LABEL: func.func private @deliver(%{{.*}}: memref<2xindex>, %{{.*}}: memref<4xi64>)
// CHECK: scf.for
// CHECK: call @handle(%{{.*}}) : (i64) -> ()
// CHECK-LABEL: func.func @main()
// CHECK-NOT: mach.
// CHECK-NOT: trikeshed.
// CHECK: call @deliver.fire(
// OUT: 7
// OUT-NEXT: 42
module {
  kir.func @"demo.handle(kotlin.Long)" (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo26Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.Long">):
    %v1 = kir.call "kotlin.io.println(kotlin.Long)"(%v0) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
  // the mach ring: a port of 4 rows of i64, wired to @deliver, which reads the rows it holds and calls Kotlin's @handle
  func.func private @handle(i64)
  func.func private @deliver(%port: !mach.receive<4, [i64]>) {
    %count = mach.msgcount %port : !mach.receive<4, [i64]>
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    scf.for %i = %c0 to %count step %c1 {
      %v = mach.msg_receive %port[%i] : !mach.receive<4, [i64]> -> i64
      func.call @handle(%v) : (i64) -> ()
    }
    return
  }
  func.func @main() {
    %port = mach.port_allocate : !mach.receive<4, [i64]>
    %right = mach.make_send %port : !mach.receive<4, [i64]> -> !mach.send<4, [i64], @deliver>
    %c7 = arith.constant 7 : i64
    %c42 = arith.constant 42 : i64
    %r1 = mach.msg_send %right, %c7 : !mach.send<4, [i64], @deliver>, i64
    %r2 = mach.msg_send %right, %c42 : !mach.send<4, [i64], @deliver>, i64
    %went = mach.flush %right : !mach.send<4, [i64], @deliver>
    return
  }
}

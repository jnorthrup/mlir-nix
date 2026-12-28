// RUN: mlnix-opt %s --kir-to-std | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s

// The cstr projection of a String (lowered/kir/CcekRuntime.mlir):
//   a String is [i32 class id 0x40000020][i32 length][characters][NUL]
//   __kir_to_cstr(null) is the empty C string (null projects as the empty series)
//   __kir_to_cstr(s) is the address of the characters at byte 8, already NUL-terminated: no copy
// The module calls the runtime itself: it declares what it calls, and --kir-to-std gives it the definitions.
// The expected lines, worked by hand: "A", 1 (the null projection begins with its NUL), "A" + "B" = "AB".
//
// CHECK: A
// CHECK-NEXT: 1
// CHECK-NEXT: AB
module {
  llvm.mlir.global internal constant @s("\20\00\00\40\01\00\00\00A\00") : !llvm.array<10 x i8>
  llvm.mlir.global internal constant @t("\20\00\00\40\01\00\00\00B\00") : !llvm.array<10 x i8>
  func.func private @puts(!llvm.ptr) -> i32
  func.func private @__kir_to_cstr(!llvm.ptr) -> !llvm.ptr
  func.func private @__kir_str_concat(!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  func.func private @__kir_int_to_str(i32) -> !llvm.ptr
  func.func private @__kir_print_any(!llvm.ptr)
  func.func @main() {
    %s = llvm.mlir.addressof @s : !llvm.ptr
    %c = func.call @__kir_to_cstr(%s) : (!llvm.ptr) -> !llvm.ptr
    %p = func.call @puts(%c) : (!llvm.ptr) -> i32
    %null = llvm.mlir.zero : !llvm.ptr
    %c2 = func.call @__kir_to_cstr(%null) : (!llvm.ptr) -> !llvm.ptr
    %first = llvm.load %c2 : !llvm.ptr -> i8
    %nul = arith.constant 0 : i8
    %is = arith.cmpi eq, %first, %nul : i8
    %one = arith.constant 1 : i32
    %zero = arith.constant 0 : i32
    %n = arith.select %is, %one, %zero : i32
    %ns = func.call @__kir_int_to_str(%n) : (i32) -> !llvm.ptr
    func.call @__kir_print_any(%ns) : (!llvm.ptr) -> ()
    %t = llvm.mlir.addressof @t : !llvm.ptr
    %j = func.call @__kir_str_concat(%s, %t) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
    %c3 = func.call @__kir_to_cstr(%j) : (!llvm.ptr) -> !llvm.ptr
    %q = func.call @puts(%c3) : (!llvm.ptr) -> i32
    return
  }
}

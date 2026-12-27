// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s

// The cstr projection of a String (lowered/kir/CcekRuntime.mlir):
//   a String is [i32 class id 0x40000020][i32 length][characters][NUL]
//   __kir_to_cstr(null) is the empty C string (null projects as the empty series), the address of @__kir_empty_cstr
//   __kir_to_cstr(s) is the address of the characters at byte 8, already NUL-terminated: no copy
// The expected lines, worked by hand: "A", 1 (the null projection is @__kir_empty_cstr), "A" + "B" = "AB".
//
// CHECK: A
// CHECK-NEXT: 1
// CHECK-NEXT: AB
module {
  llvm.mlir.global internal constant @s("\20\00\00\40\01\00\00\00A\00") : !llvm.array<10 x i8>
  llvm.mlir.global internal constant @t("\20\00\00\40\01\00\00\00B\00") : !llvm.array<10 x i8>
  func.func @main() {
    %s = llvm.mlir.addressof @s : !llvm.ptr
    %c = func.call @__kir_to_cstr(%s) : (!llvm.ptr) -> !llvm.ptr
    func.call @puts(%c) : (!llvm.ptr) -> ()
    %null = llvm.mlir.zero : !llvm.ptr
    %c2 = func.call @__kir_to_cstr(%null) : (!llvm.ptr) -> !llvm.ptr
    %empty = llvm.mlir.addressof @__kir_empty_cstr : !llvm.ptr
    %is = llvm.icmp "eq" %c2, %empty : !llvm.ptr
    %one = arith.constant 1 : i32
    %zero = arith.constant 0 : i32
    %n = arith.select %is, %one, %zero : i32
    func.call @__kir_print_int(%n) : (i32) -> ()
    %t = llvm.mlir.addressof @t : !llvm.ptr
    %j = func.call @__kir_str_concat(%s, %t) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
    %c3 = func.call @__kir_to_cstr(%j) : (!llvm.ptr) -> !llvm.ptr
    func.call @puts(%c3) : (!llvm.ptr) -> ()
    return
  }
}

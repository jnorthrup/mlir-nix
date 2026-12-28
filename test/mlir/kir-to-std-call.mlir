// RUN: mlnix-opt %s --kir-to-std 2>&1 | FileCheck %s

// Calls between converted functions are func.call; a function calling one that stays kir stays kir in turn.  Integer
// division as the JVM's idiv: a zero divisor throws an ArithmeticException, a -1 divisor is a negation (MIN / -1 wraps).
//   fun q(a: Int, b: Int): Int = a / b      fun r(a: Int): Int = q(a, 7) % 3      fun s(x: String): Int = x.trim().length
//   fun u(a: Int): Int = s2(a)  (s2 calls a String's length: stays kir, so u does)
// CHECK: u(kotlin.Int) stays kir: a call of t.s2(kotlin.Int)
// CHECK-LABEL: func.func @q
// CHECK: call @__kir_throw(%{{.*}}, %{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
// CHECK: arith.cmpi eq, %{{.*}}, %c-1_i32
// CHECK: arith.divsi
// CHECK: arith.select
// CHECK-LABEL: func.func @r
// CHECK: call @q(%{{.*}}, %{{.*}}) : (i32, i32) -> i32
// CHECK: arith.remsi
// CHECK: kir.func @"t.u(kotlin.Int)"
module {
  kir.func @"t.q(kotlin.Int,kotlin.Int)" (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%a: !kir.type<"kotlin.Int">, %b: !kir.type<"kotlin.Int">):
    %d = kir.call "kotlin.Int.div(kotlin.Int)"(%a, %b) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %d : !kir.type<"kotlin.Int">
  }
  kir.func @"t.r(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%a: !kir.type<"kotlin.Int">):
    %seven = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    %x = kir.call "t.q(kotlin.Int,kotlin.Int)"(%a, %seven) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %three = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %m = kir.call "kotlin.Int.rem(kotlin.Int)"(%x, %three) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %m : !kir.type<"kotlin.Int">
  }
  kir.func @"t.s2(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%a: !kir.type<"kotlin.Int">):
    %s = kir.const "x" -> !kir.type<"kotlin.String">
    %l = kir.call "kotlin.String.trim()"(%s) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.String">
    %n = kir.call "kotlin.String.<get-length>()"(%l) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int">
    kir.return %n : !kir.type<"kotlin.Int">
  }
  kir.func @"t.u(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%a: !kir.type<"kotlin.Int">):
    %x = kir.call "t.s2(kotlin.Int)"(%a) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %x : !kir.type<"kotlin.Int">
  }
}

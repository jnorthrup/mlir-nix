// RUN: mlnix-opt %s --kir-to-std 2>&1 | FileCheck %s

// kir's integer core in the shared dialects, as the JVM computes it: a shift count is masked to the width (ishl), a Char
// widens by zero and a Short by sign, a Char parameter crosses the C ABI zero-extended.
//   fun mix(c: Char, s: Short, n: Long, k: Int): Long = (n shl k) or (c.code.toLong() + s.toLong())
// CHECK-LABEL: func.func @mix(%{{.*}}: i16 {llvm.zeroext}, %{{.*}}: i16 {llvm.signext}, %{{.*}}: i64, %{{.*}}: i32) -> i64
// CHECK: %[[M:.*]] = arith.constant 63 : i32
// CHECK: %[[K:.*]] = arith.andi %{{.*}}, %[[M]] : i32
// CHECK: %[[W:.*]] = arith.extui %[[K]] : i32 to i64
// CHECK: arith.shli %{{.*}}, %[[W]] : i64
// CHECK: arith.extui %{{.*}} : i16 to i32
// CHECK: arith.extsi %{{.*}} : i32 to i64
// CHECK: arith.extsi %{{.*}} : i16 to i64
// CHECK: arith.addi
// CHECK: arith.ori
module {
  kir.func @"t.mix(kotlin.Char,kotlin.Short,kotlin.Long,kotlin.Int)" (!kir.type<"kotlin.Char">, !kir.type<"kotlin.Short">, !kir.type<"kotlin.Long">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Long"> {
  ^bb0(%c: !kir.type<"kotlin.Char">, %s: !kir.type<"kotlin.Short">, %n: !kir.type<"kotlin.Long">, %k: !kir.type<"kotlin.Int">):
    %a = kir.call "kotlin.Long.shl(kotlin.Int)"(%n, %k) : (!kir.type<"kotlin.Long">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Long">
    %code = kir.call "kotlin.<get-code>(kotlin.Char)"(%c) : (!kir.type<"kotlin.Char">) -> !kir.type<"kotlin.Int">
    %cl = kir.call "kotlin.Int.toLong()"(%code) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Long">
    %sl = kir.call "kotlin.Short.toLong()"(%s) : (!kir.type<"kotlin.Short">) -> !kir.type<"kotlin.Long">
    %p = kir.call "kotlin.Long.plus(kotlin.Long)"(%cl, %sl) : (!kir.type<"kotlin.Long">, !kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Long">
    %r = kir.call "kotlin.Long.or(kotlin.Long)"(%a, %p) : (!kir.type<"kotlin.Long">, !kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Long">
    kir.return %r : !kir.type<"kotlin.Long">
  }
}

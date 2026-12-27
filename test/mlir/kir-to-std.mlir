// RUN: mlnix-opt %s --kir-to-std 2>&1 | FileCheck %s

// kir's numeric core in MLIR's shared dialects: an f64 function with a var, a loop and a conditional is a func.func in
// func, cf, arith and memref; one that reaches outside the core (here a call of a String's trim) stays kir, named.
//   fun sum(n: Double): Double { var s = 0.0; var i = 0.0; while (i < n) { s += if (i > 2.0) i else -i; i += 1.0 }; return s }
// CHECK: stays kir: a call of kotlin.String.trim()
// CHECK-LABEL: func.func @sum(%{{.*}}: f64) -> f64
// CHECK: memref.alloca() : memref<f64>
// CHECK: arith.cmpf olt
// CHECK: cf.cond_br
// CHECK: return %{{.*}} : f64
// CHECK: arith.negf
// CHECK: arith.addf
// CHECK: kir.func @"t.len(kotlin.String)"
// CHECK-NOT: kir.func @"t.sum
module {
  kir.func @"t.sum(kotlin.Double)" (!kir.type<"kotlin.Double">) -> !kir.type<"kotlin.Double"> {
  ^bb0(%n: !kir.type<"kotlin.Double">):
    %z = kir.const 0.000000e+00 : f64 -> !kir.type<"kotlin.Double">
    %s = kir.cell %z : !kir.type<"kotlin.Double"> -> !kir.cell<"kotlin.Double">
    %i = kir.cell %z : !kir.type<"kotlin.Double"> -> !kir.cell<"kotlin.Double">
    %w = kir.while : !kir.type<"kotlin.Unit"> cond {
      %a = kir.cell_get %i : !kir.cell<"kotlin.Double"> -> !kir.type<"kotlin.Double">
      %c = kir.call "kotlin.internal.ir.less(kotlin.Double,kotlin.Double)"(%a, %n) : (!kir.type<"kotlin.Double">, !kir.type<"kotlin.Double">) -> !kir.type<"kotlin.Boolean">
      kir.yield %c : !kir.type<"kotlin.Boolean">
    } body {
      %a = kir.cell_get %i : !kir.cell<"kotlin.Double"> -> !kir.type<"kotlin.Double">
      %v = kir.when : !kir.type<"kotlin.Double"> {
        kir.branch cond {
          %two = kir.const 2.000000e+00 : f64 -> !kir.type<"kotlin.Double">
          %g = kir.call "kotlin.internal.ir.greater(kotlin.Double,kotlin.Double)"(%a, %two) : (!kir.type<"kotlin.Double">, !kir.type<"kotlin.Double">) -> !kir.type<"kotlin.Boolean">
          kir.yield %g : !kir.type<"kotlin.Boolean">
        } then {
          kir.yield %a : !kir.type<"kotlin.Double">
        }
        kir.branch cond {
          %t = kir.const true -> !kir.type<"kotlin.Boolean">
          kir.yield %t : !kir.type<"kotlin.Boolean">
        } then {
          %m = kir.call "kotlin.Double.unaryMinus()"(%a) : (!kir.type<"kotlin.Double">) -> !kir.type<"kotlin.Double">
          kir.yield %m : !kir.type<"kotlin.Double">
        }
      }
      %b = kir.cell_get %s : !kir.cell<"kotlin.Double"> -> !kir.type<"kotlin.Double">
      %p = kir.call "kotlin.Double.plus(kotlin.Double)"(%b, %v) : (!kir.type<"kotlin.Double">, !kir.type<"kotlin.Double">) -> !kir.type<"kotlin.Double">
      kir.cell_set %s, %p : !kir.cell<"kotlin.Double">, !kir.type<"kotlin.Double">
      %one = kir.const 1.000000e+00 : f64 -> !kir.type<"kotlin.Double">
      %q = kir.call "kotlin.Double.plus(kotlin.Double)"(%a, %one) : (!kir.type<"kotlin.Double">, !kir.type<"kotlin.Double">) -> !kir.type<"kotlin.Double">
      kir.cell_set %i, %q : !kir.cell<"kotlin.Double">, !kir.type<"kotlin.Double">
    }
    %r = kir.cell_get %s : !kir.cell<"kotlin.Double"> -> !kir.type<"kotlin.Double">
    kir.return %r : !kir.type<"kotlin.Double">
  }
  kir.func @"t.len(kotlin.String)" (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Double"> {
  ^bb0(%x: !kir.type<"kotlin.String">):
    %n = kir.call "kotlin.String.trim()"(%x) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.String">
    %f = kir.call "kotlin.String.<get-length>()"(%n) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int">
    %d = kir.call "kotlin.Int.toDouble()"(%f) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Double">
    kir.return %d : !kir.type<"kotlin.Double">
  }
}

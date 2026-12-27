// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// `is` checks, equals() and toString() on classes: a Kotlin program as TrikeShed's kir plugin imports it, with no
// change to the Kotlin.  kir.type_op INSTANCEOF tests the receiver's class id against the target class (or its module
// subclasses; a primitive target is the box's id).  `==` on references dispatches on the left's class id to its
// equals(kotlin.Any?) where the module lowers one; Point.toString() is what String + Point and println(Point) call.
// describe(42) boxes the Int for the Any parameter and finds the box's class id.
//
//   package demo
//   class Point(val x: Int, val y: Int) {
//       override fun equals(other: Any?): Boolean = other is Point && other.x == x && other.y == y
//       override fun toString(): String = "Point($x, $y)"
//   }
//   fun describe(x: Any): String = when (x) {
//       is Point -> "point"
//       is Int -> "int"
//       else -> "other"
//   }
//   fun same(a: Any, b: Any): Boolean = a == b
//   fun main() {
//       val a = Point(1, 2)
//       val b = Point(1, 2)
//       println(a == b)
//       println(a == Point(3, 4))
//       println(a is Point)
//       println(describe(a))
//       println(describe(42))
//       println(same(a, b))
//       println(same(a, "x"))
//       println("point is " + a)
//   }
//
// The JVM run prints: true, false, true, point, int, true, false, point is Point(1, 2)
//
// CHECK: module attributes {kir.to_std = "8 written, 0 kept as kir"}
// CHECK-LABEL: func.func @main()
// CHECK: call @__kir_equals_{{[0-9]+}}(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> i1
// CHECK-LABEL: func.func @equals(
// CHECK: llvm.load %{{.*}} : !llvm.ptr -> i32
// CHECK: llvm.icmp "eq" %{{.*}}, %{{.*}} : i32
// CHECK-LABEL: func.func @toString(
// CHECK: call @__kir_int_to_str(%{{.*}}) : (i32) -> !llvm.ptr
// CHECK: call @__kir_str_concat(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK-LABEL: func.func @__kir_equals_{{[0-9]+}}(
// CHECK: llvm.icmp "eq" %{{.*}}, %{{.*}} : !llvm.ptr
// CHECK: call @equals(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> i1
// CHECK: call @__kir_eq(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> i1
// OUT: true
// OUT-NEXT: false
// OUT-NEXT: true
// OUT-NEXT: point
// OUT-NEXT: int
// OUT-NEXT: true
// OUT-NEXT: false
// OUT-NEXT: point is Point(1, 2)
module {
  kir.class @"demo.Point" ["kotlin.Any"] {
  kir.func @"demo.Point.<init>(kotlin.Int,kotlin.Int)" (!kir.type<"demo.Point">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Point">, %v1: !kir.type<"kotlin.Int">, %v2: !kir.type<"kotlin.Int">):
    %v3 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Point.x" %v0, %v1 : !kir.type<"demo.Point">, !kir.type<"kotlin.Int">
    kir.set_field "demo.Point.y" %v0, %v2 : !kir.type<"demo.Point">, !kir.type<"kotlin.Int">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
  }
    kir.field "x" : !kir.type<"kotlin.Int"> {final}
  kir.func @"demo.Point.<get-x>()" (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Int"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Point">):
    %v1 = kir.get_field "demo.Point.x" %v0 : !kir.type<"demo.Point"> -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
    kir.field "y" : !kir.type<"kotlin.Int"> {final}
  kir.func @"demo.Point.<get-y>()" (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Int"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Point">):
    %v1 = kir.get_field "demo.Point.y" %v0 : !kir.type<"demo.Point"> -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.Point.equals(kotlin.Any?)" (!kir.type<"demo.Point">, !kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Boolean"> attributes {open, overrides = ["kotlin.Any.equals(kotlin.Any?)"]} {
  ^bb0(%v0: !kir.type<"demo.Point">, %v1: !kir.type<"kotlin.Any?">):
    %v2 = kir.when {origin = "ANDAND"} : !kir.type<"kotlin.Boolean"> {
      kir.branch cond {
        %v3 = kir.when {origin = "ANDAND"} : !kir.type<"kotlin.Boolean"> {
          kir.branch cond {
            %v4 = kir.type_op "INSTANCEOF" %v1 : !kir.type<"kotlin.Any?"> to "demo.Point" -> !kir.type<"kotlin.Boolean">
            kir.yield %v4 : !kir.type<"kotlin.Boolean">
          } then {
            %v5 = kir.type_op "IMPLICIT_CAST" %v1 : !kir.type<"kotlin.Any?"> to "demo.Point" -> !kir.type<"demo.Point">
            %v6 = kir.call "demo.Point.<get-x>()"(%v5) : (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
            %v7 = kir.call "demo.Point.<get-x>()"(%v0) : (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
            %v8 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v6, %v7) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
            kir.yield %v8 : !kir.type<"kotlin.Boolean">
          }
          kir.branch cond {
            %v9 = kir.const true -> !kir.type<"kotlin.Boolean">
            kir.yield %v9 : !kir.type<"kotlin.Boolean">
          } then {
            %v10 = kir.const false -> !kir.type<"kotlin.Boolean">
            kir.yield %v10 : !kir.type<"kotlin.Boolean">
          }
        }
        kir.yield %v3 : !kir.type<"kotlin.Boolean">
      } then {
        %v11 = kir.type_op "IMPLICIT_CAST" %v1 : !kir.type<"kotlin.Any?"> to "demo.Point" -> !kir.type<"demo.Point">
        %v12 = kir.call "demo.Point.<get-y>()"(%v11) : (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v13 = kir.call "demo.Point.<get-y>()"(%v0) : (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v14 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v12, %v13) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v14 : !kir.type<"kotlin.Boolean">
      }
      kir.branch cond {
        %v15 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v15 : !kir.type<"kotlin.Boolean">
      } then {
        %v16 = kir.const false -> !kir.type<"kotlin.Boolean">
        kir.yield %v16 : !kir.type<"kotlin.Boolean">
      }
    }
    kir.return %v2 : !kir.type<"kotlin.Boolean">
  }
  kir.func @"demo.Point.toString()" (!kir.type<"demo.Point">) -> !kir.type<"kotlin.String"> attributes {open, overrides = ["kotlin.Any.toString()"]} {
  ^bb0(%v0: !kir.type<"demo.Point">):
    %v1 = kir.const "Point(" -> !kir.type<"kotlin.String">
    %v2 = kir.call "demo.Point.<get-x>()"(%v0) : (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v3 = kir.const ", " -> !kir.type<"kotlin.String">
    %v4 = kir.call "demo.Point.<get-y>()"(%v0) : (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v5 = kir.const ")" -> !kir.type<"kotlin.String">
    %v6 = kir.string_concat %v1, %v2, %v3, %v4, %v5 : !kir.type<"kotlin.String">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.String"> -> !kir.type<"kotlin.String">
    kir.return %v6 : !kir.type<"kotlin.String">
  }
  } {kind = "CLASS", superclass = "kotlin.Any"}
  kir.func @"demo.describe(kotlin.Any)" (!kir.type<"kotlin.Any">) -> !kir.type<"kotlin.String"> attributes {facade = "demo/Demo17Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.Any">):
    %v1 = kir.when {origin = "WHEN"} : !kir.type<"kotlin.String"> {
      kir.branch cond {
        %v2 = kir.type_op "INSTANCEOF" %v0 : !kir.type<"kotlin.Any"> to "demo.Point" -> !kir.type<"kotlin.Boolean">
        kir.yield %v2 : !kir.type<"kotlin.Boolean">
      } then {
        %v3 = kir.const "point" -> !kir.type<"kotlin.String">
        kir.yield %v3 : !kir.type<"kotlin.String">
      }
      kir.branch cond {
        %v4 = kir.type_op "INSTANCEOF" %v0 : !kir.type<"kotlin.Any"> to "kotlin.Int" -> !kir.type<"kotlin.Boolean">
        kir.yield %v4 : !kir.type<"kotlin.Boolean">
      } then {
        %v5 = kir.const "int" -> !kir.type<"kotlin.String">
        kir.yield %v5 : !kir.type<"kotlin.String">
      }
      kir.branch cond {
        %v6 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v6 : !kir.type<"kotlin.Boolean">
      } then {
        %v7 = kir.const "other" -> !kir.type<"kotlin.String">
        kir.yield %v7 : !kir.type<"kotlin.String">
      }
    }
    kir.return %v1 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.same(kotlin.Any,kotlin.Any)" (!kir.type<"kotlin.Any">, !kir.type<"kotlin.Any">) -> !kir.type<"kotlin.Boolean"> attributes {facade = "demo/Demo17Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.Any">, %v1: !kir.type<"kotlin.Any">):
    %v2 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v0, %v1) : (!kir.type<"kotlin.Any">, !kir.type<"kotlin.Any">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
    kir.return %v2 : !kir.type<"kotlin.Boolean">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo17Kt"} {
  ^bb0:
    %v0 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.call "demo.Point.<init>(kotlin.Int,kotlin.Int)"(%v0, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"demo.Point">
    %v3 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v4 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v5 = kir.call "demo.Point.<init>(kotlin.Int,kotlin.Int)"(%v3, %v4) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"demo.Point">
    %v6 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v2, %v5) : (!kir.type<"demo.Point">, !kir.type<"demo.Point">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
    %v7 = kir.call "kotlin.io.println(kotlin.Boolean)"(%v6) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    %v8 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v9 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v10 = kir.call "demo.Point.<init>(kotlin.Int,kotlin.Int)"(%v8, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"demo.Point">
    %v11 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v2, %v10) : (!kir.type<"demo.Point">, !kir.type<"demo.Point">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
    %v12 = kir.call "kotlin.io.println(kotlin.Boolean)"(%v11) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    %v13 = kir.type_op "INSTANCEOF" %v2 : !kir.type<"demo.Point"> to "demo.Point" -> !kir.type<"kotlin.Boolean">
    %v14 = kir.call "kotlin.io.println(kotlin.Boolean)"(%v13) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    %v15 = kir.call "demo.describe(kotlin.Any)"(%v2) : (!kir.type<"demo.Point">) -> !kir.type<"kotlin.String">
    %v16 = kir.call "kotlin.io.println(kotlin.Any?)"(%v15) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v17 = kir.const 42 : i32 -> !kir.type<"kotlin.Int">
    %v18 = kir.call "demo.describe(kotlin.Any)"(%v17) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v19 = kir.call "kotlin.io.println(kotlin.Any?)"(%v18) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v20 = kir.call "demo.same(kotlin.Any,kotlin.Any)"(%v2, %v5) : (!kir.type<"demo.Point">, !kir.type<"demo.Point">) -> !kir.type<"kotlin.Boolean">
    %v21 = kir.call "kotlin.io.println(kotlin.Boolean)"(%v20) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    %v22 = kir.const "x" -> !kir.type<"kotlin.String">
    %v23 = kir.call "demo.same(kotlin.Any,kotlin.Any)"(%v2, %v22) : (!kir.type<"demo.Point">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Boolean">
    %v24 = kir.call "kotlin.io.println(kotlin.Boolean)"(%v23) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    %v25 = kir.const "point is " -> !kir.type<"kotlin.String">
    %v26 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v25, %v2) : (!kir.type<"kotlin.String">, !kir.type<"demo.Point">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    %v27 = kir.call "kotlin.io.println(kotlin.Any?)"(%v26) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v28 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v28 : !kir.type<"kotlin.Unit">
  }
}

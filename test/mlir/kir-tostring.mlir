// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// toString() through an Any static type: the
// pass generates a dispatcher keyed on the receiver's class id, which calls the class's own toString(), an enum's name,
// or the runtime's __kir_to_str (Strings and boxes).  A null projects to the string "null".
//
//   package demo
//   class Point(val x: Int, val y: Int) {
//       override fun equals(other: Any?): Boolean = other is Point && other.x == x && other.y == y
//       override fun toString(): String = "Point($x, $y)"
//   }
//   fun show(v: Any?) { println(v) }
//   fun main() {
//       show(Point(1, 2))
//       show("text")
//       show(42)
//       val v: Any = Point(3, 4)
//       println("v=" + v)
//       println(v)
//   }
//
// The JVM run prints: Point(1, 2), text, 42, v=Point(3, 4), Point(3, 4)
//
// CHECK: module attributes {kir.to_std = "7 written, 0 kept as kir"}
// CHECK-LABEL: func.func @show(%{{.*}}: !llvm.ptr)
// CHECK: call @__kir_tostring_{{.*}}(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_print_any(%{{.*}}) : (!llvm.ptr) -> ()
// CHECK-LABEL: func.func @__kir_tostring_{{[0-9]+}}(%{{.*}}: !llvm.ptr) -> !llvm.ptr
// CHECK: llvm.icmp "eq" %{{.*}}, %{{.*}} : !llvm.ptr
// CHECK: llvm.load %{{.*}} : !llvm.ptr -> i32
// CHECK: call @toString(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_to_str(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// OUT: Point(1, 2)
// OUT-NEXT: text
// OUT-NEXT: 42
// OUT-NEXT: v=Point(3, 4)
// OUT-NEXT: Point(3, 4)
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
  kir.func @"demo.show(kotlin.Any?)" (!kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo24Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.Any?">):
    %v1 = kir.call "kotlin.io.println(kotlin.Any?)"(%v0) : (!kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo24Kt"} {
  ^bb0:
    %v0 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.call "demo.Point.<init>(kotlin.Int,kotlin.Int)"(%v0, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"demo.Point">
    %v3 = kir.call "demo.show(kotlin.Any?)"(%v2) : (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Unit">
    %v4 = kir.const "text" -> !kir.type<"kotlin.String">
    %v5 = kir.call "demo.show(kotlin.Any?)"(%v4) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v6 = kir.const 42 : i32 -> !kir.type<"kotlin.Int">
    %v7 = kir.call "demo.show(kotlin.Any?)"(%v6) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v8 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v9 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v10 = kir.call "demo.Point.<init>(kotlin.Int,kotlin.Int)"(%v8, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"demo.Point">
    %v11 = kir.const "v=" -> !kir.type<"kotlin.String">
    %v12 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v11, %v10) : (!kir.type<"kotlin.String">, !kir.type<"demo.Point">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    %v13 = kir.call "kotlin.io.println(kotlin.Any?)"(%v12) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v14 = kir.call "kotlin.io.println(kotlin.Any?)"(%v10) : (!kir.type<"demo.Point">) -> !kir.type<"kotlin.Unit">
    %v15 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v15 : !kir.type<"kotlin.Unit">
  }
}

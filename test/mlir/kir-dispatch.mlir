// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// Virtual dispatch: an interface with two implementations, called through the interface.  The kir is the
// importer's, with no change to the Kotlin.  `areaOf` calls `demo.Shape.area()`, which the interface does not
// implement: the pass makes a dispatch function on the receiver's class id (Rect is class 2, Square is 4).
//
//   package demo
//   interface Shape { fun area(): Int }
//   class Square(val side: Int) : Shape { override fun area(): Int = side * side }
//   class Rect(val w: Int, val h: Int) : Shape { override fun area(): Int = w * h }
//   fun areaOf(s: Shape): Int = s.area()
//   fun main() { val a: Shape = Square(3); val b: Shape = Rect(2, 5); println(areaOf(a)); println(areaOf(b)) }
//
// The JVM run prints: 9, 10
//
// CHECK: module attributes {kir.to_std = "9 written, 0 kept as kir"}
// CHECK-LABEL: func.func @areaOf(%{{.*}}: !llvm.ptr) -> i32
// CHECK: call @__kir_dispatch_0(%{{.*}}) : (!llvm.ptr) -> i32
// CHECK-LABEL: func.func @__kir_dispatch_0(%{{.*}}: !llvm.ptr) -> i32
// CHECK: llvm.load %{{.*}} : !llvm.ptr -> i32
// CHECK: arith.constant 2 : i32
// CHECK: call @area_1(%{{.*}}) : (!llvm.ptr) -> i32
// CHECK: arith.constant 4 : i32
// CHECK: call @area(%{{.*}}) : (!llvm.ptr) -> i32
// CHECK: llvm.unreachable
// OUT: 9
// OUT-NEXT: 10
module {
  kir.class @"demo.Shape" ["kotlin.Any"] {
  kir.func @"demo.Shape.area()" (!kir.type<"demo.Shape">) -> !kir.type<"kotlin.Int"> attributes {abstract} {
  }
  } {kind = "INTERFACE", superclass = "kotlin.Any", abstract}
  kir.class @"demo.Square" ["demo.Shape"] {
  kir.func @"demo.Square.<init>(kotlin.Int)" (!kir.type<"demo.Square">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Square">, %v1: !kir.type<"kotlin.Int">):
    %v2 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Square">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Square.side" %v0, %v1 : !kir.type<"demo.Square">, !kir.type<"kotlin.Int">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v4 : !kir.type<"kotlin.Unit">
  }
    kir.field "side" : !kir.type<"kotlin.Int"> {final}
  kir.func @"demo.Square.<get-side>()" (!kir.type<"demo.Square">) -> !kir.type<"kotlin.Int"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Square">):
    %v1 = kir.get_field "demo.Square.side" %v0 : !kir.type<"demo.Square"> -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.Square.area()" (!kir.type<"demo.Square">) -> !kir.type<"kotlin.Int"> attributes {open, overrides = ["demo.Shape.area()"]} {
  ^bb0(%v0: !kir.type<"demo.Square">):
    %v1 = kir.call "demo.Square.<get-side>()"(%v0) : (!kir.type<"demo.Square">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v2 = kir.call "demo.Square.<get-side>()"(%v0) : (!kir.type<"demo.Square">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v3 = kir.call "kotlin.Int.times(kotlin.Int)"(%v1, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
    kir.return %v3 : !kir.type<"kotlin.Int">
  }
  } {kind = "CLASS"}
  kir.class @"demo.Rect" ["demo.Shape"] {
  kir.func @"demo.Rect.<init>(kotlin.Int,kotlin.Int)" (!kir.type<"demo.Rect">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Rect">, %v1: !kir.type<"kotlin.Int">, %v2: !kir.type<"kotlin.Int">):
    %v3 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Rect">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Rect.w" %v0, %v1 : !kir.type<"demo.Rect">, !kir.type<"kotlin.Int">
    kir.set_field "demo.Rect.h" %v0, %v2 : !kir.type<"demo.Rect">, !kir.type<"kotlin.Int">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
  }
    kir.field "w" : !kir.type<"kotlin.Int"> {final}
  kir.func @"demo.Rect.<get-w>()" (!kir.type<"demo.Rect">) -> !kir.type<"kotlin.Int"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Rect">):
    %v1 = kir.get_field "demo.Rect.w" %v0 : !kir.type<"demo.Rect"> -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
    kir.field "h" : !kir.type<"kotlin.Int"> {final}
  kir.func @"demo.Rect.<get-h>()" (!kir.type<"demo.Rect">) -> !kir.type<"kotlin.Int"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Rect">):
    %v1 = kir.get_field "demo.Rect.h" %v0 : !kir.type<"demo.Rect"> -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.Rect.area()" (!kir.type<"demo.Rect">) -> !kir.type<"kotlin.Int"> attributes {open, overrides = ["demo.Shape.area()"]} {
  ^bb0(%v0: !kir.type<"demo.Rect">):
    %v1 = kir.call "demo.Rect.<get-w>()"(%v0) : (!kir.type<"demo.Rect">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v2 = kir.call "demo.Rect.<get-h>()"(%v0) : (!kir.type<"demo.Rect">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v3 = kir.call "kotlin.Int.times(kotlin.Int)"(%v1, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
    kir.return %v3 : !kir.type<"kotlin.Int">
  }
  } {kind = "CLASS"}
  kir.func @"demo.areaOf(demo.Shape)" (!kir.type<"demo.Shape">) -> !kir.type<"kotlin.Int"> attributes {facade = "demo/Demo8Kt"} {
  ^bb0(%v0: !kir.type<"demo.Shape">):
    %v1 = kir.call "demo.Shape.area()"(%v0) : (!kir.type<"demo.Shape">) -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo8Kt"} {
  ^bb0:
    %v0 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.call "demo.Square.<init>(kotlin.Int)"(%v0) : (!kir.type<"kotlin.Int">) -> !kir.type<"demo.Square">
    %v2 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v3 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v4 = kir.call "demo.Rect.<init>(kotlin.Int,kotlin.Int)"(%v2, %v3) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"demo.Rect">
    %v5 = kir.call "demo.areaOf(demo.Shape)"(%v1) : (!kir.type<"demo.Square">) -> !kir.type<"kotlin.Int">
    %v6 = kir.call "kotlin.io.println(kotlin.Int)"(%v5) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v7 = kir.call "demo.areaOf(demo.Shape)"(%v4) : (!kir.type<"demo.Rect">) -> !kir.type<"kotlin.Int">
    %v8 = kir.call "kotlin.io.println(kotlin.Int)"(%v7) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v9 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v9 : !kir.type<"kotlin.Unit">
  }
}

// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// Static fields and enum entries: a Kotlin program as TrikeShed's kir plugin imports it, with no change to the Kotlin.
// `Mode` is an enum with a property; `counter` is a top-level mutable property, `LIMIT` a constant.  Each class's <clinit>
// runs once behind its guard on the first read or write of a static; an enum's entries are its static fields, made by
// its <clinit> through $values (kir.vararg) and enumEntries.
//
//   package demo
//   enum class Mode(val code: Int) { FAST(1), SLOW(2) }
//   var counter: Int = 0
//   const val LIMIT: Int = 7
//   fun bump(): Int { counter = counter + 1; return counter }
//   fun main() {
//       println(Mode.FAST.code)
//       println(Mode.SLOW.code)
//       println(bump())
//       println(bump())
//       println(counter)
//       println(LIMIT)
//   }
//
// The JVM run prints: 1, 2, 1, 2, 2, 7
//
// CHECK: module attributes {kir.to_std = "10 written, 2 kept as kir"}
// CHECK-DAG: llvm.mlir.global internal @__kir_clinit_done_demo_Demo10Kt(0 : i8)
// CHECK-DAG: llvm.mlir.global internal @__kir_clinit_done_demo_Mode(0 : i8)
// CHECK-DAG: func.func @__kir_clinit_demo_Demo10Kt()
// CHECK-DAG: func.func @__kir_clinit_demo_Mode()
// CHECK-DAG: llvm.mlir.global internal @__kir_static_demo_Mode_FAST(#llvm.zero) {addr_space = 0 : i32} : !llvm.ptr
// CHECK-DAG: llvm.mlir.global internal @__kir_static_demo_Mode_SLOW(#llvm.zero) {addr_space = 0 : i32} : !llvm.ptr
// CHECK-DAG: llvm.mlir.global internal @__kir_static_demo_counter(0 : i32) {addr_space = 0 : i32} : i32
// CHECK-DAG: llvm.mlir.global internal @__kir_static_demo_LIMIT(0 : i32) {addr_space = 0 : i32} : i32
// CHECK-LABEL: func.func @___get_counter_() -> i32
// CHECK: call @__kir_clinit_demo_Demo10Kt() : () -> ()
// CHECK-LABEL: func.func @main()
// CHECK: call @__kir_clinit_demo_Mode() : () -> ()
// CHECK: call @Mode__get_code_(%{{.*}}) : (!llvm.ptr) -> i32
// CHECK: call @Mode__get_code_(%{{.*}}) : (!llvm.ptr) -> i32
// CHECK: call @bump() : () -> i32
// CHECK: call @bump() : () -> i32
// CHECK-LABEL: func.func @Mode__clinit_()
// CHECK: call @Mode__init_(%{{.*}}, %{{.*}}, %{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr, i32, i32) -> ()
// CHECK: call @Mode__values() : () -> !llvm.ptr
// OUT: 1
// OUT-NEXT: 2
// OUT-NEXT: 1
// OUT-NEXT: 2
// OUT-NEXT: 2
// OUT-NEXT: 7
module {
  kir.class @"demo.Mode" ["kotlin.Enum<demo.Mode>"] {
    kir.field "FAST" : !kir.type<"demo.Mode"> static {enum_entry, final}
    kir.field "SLOW" : !kir.type<"demo.Mode"> static {enum_entry, final}
    kir.field "$VALUES" : !kir.type<"kotlin.Array<demo.Mode>"> static {final}
    kir.field "$ENTRIES" : !kir.type<"kotlin.enums.EnumEntries<demo.Mode>"> static {final}
    kir.func @"demo.Mode.<clinit>()" () -> !kir.type<"kotlin.Unit"> attributes {static_init, static_member} {
      %v0 = kir.const "FAST" -> !kir.type<"kotlin.String">
      %v1 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
      %v2 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v3 = kir.call "demo.Mode.<init>(kotlin.Int)"(%v0, %v1, %v2) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"demo.Mode">
      kir.set_static "demo.Mode.FAST" %v3 : !kir.type<"demo.Mode">
      %v4 = kir.const "SLOW" -> !kir.type<"kotlin.String">
      %v5 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v6 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v7 = kir.call "demo.Mode.<init>(kotlin.Int)"(%v4, %v5, %v6) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"demo.Mode">
      kir.set_static "demo.Mode.SLOW" %v7 : !kir.type<"demo.Mode">
      %v8 = kir.call "demo.Mode.$values()"() : () -> !kir.type<"kotlin.Array<demo.Mode>">
      kir.set_static "demo.Mode.$VALUES" %v8 : !kir.type<"kotlin.Array<demo.Mode>">
      %v9 = kir.call "kotlin.enums.enumEntries(kotlin.Array<E of kotlin.enums.enumEntries>)"(%v8) : (!kir.type<"kotlin.Array<demo.Mode>">) -> !kir.type<"kotlin.enums.EnumEntries<demo.Mode>">
      kir.set_static "demo.Mode.$ENTRIES" %v9 : !kir.type<"kotlin.enums.EnumEntries<demo.Mode>">
      %v10 = kir.const unit -> !kir.type<"kotlin.Unit">
      kir.return %v10 : !kir.type<"kotlin.Unit">
    }
    kir.func @"demo.Mode.$values()" () -> !kir.type<"kotlin.Array<demo.Mode>"> attributes {access = "private", static_member} {
      %v0 = kir.get_static "demo.Mode.FAST" : !kir.type<"demo.Mode">
      %v1 = kir.get_static "demo.Mode.SLOW" : !kir.type<"demo.Mode">
      %v2 = kir.vararg %v0, %v1 : !kir.type<"demo.Mode">, !kir.type<"demo.Mode"> -> !kir.type<"kotlin.Array<demo.Mode>">
      kir.return %v2 : !kir.type<"kotlin.Array<demo.Mode>">
    }
  kir.func @"demo.Mode.<init>(kotlin.Int)" (!kir.type<"demo.Mode">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> attributes {access = "private"} {
  ^bb0(%v0: !kir.type<"demo.Mode">, %v2: !kir.type<"kotlin.String">, %v3: !kir.type<"kotlin.Int">, %v1: !kir.type<"kotlin.Int">):
    %v4 = kir.call "kotlin.Enum.<init>(kotlin.String,kotlin.Int)"(%v0, %v2, %v3) : (!kir.type<"demo.Mode">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Enum<demo.Mode>">
    kir.set_field "demo.Mode.code" %v0, %v1 : !kir.type<"demo.Mode">, !kir.type<"kotlin.Int">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v6 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v6 : !kir.type<"kotlin.Unit">
  }
    kir.field "code" : !kir.type<"kotlin.Int"> {final}
  kir.func @"demo.Mode.<get-code>()" (!kir.type<"demo.Mode">) -> !kir.type<"kotlin.Int"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Mode">):
    %v1 = kir.get_field "demo.Mode.code" %v0 : !kir.type<"demo.Mode"> -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.Mode.values()" () -> !kir.type<"kotlin.Array<demo.Mode>"> attributes {static_member} {
    %v0 = kir.get_static "demo.Mode.$VALUES" : !kir.type<"kotlin.Array<demo.Mode>">
    %v1 = kir.call "kotlin.Array.clone()"(%v0) : (!kir.type<"kotlin.Array<demo.Mode>">) -> !kir.type<"kotlin.Any">
    %v2 = kir.type_op "CAST" %v1 : !kir.type<"kotlin.Any"> to "kotlin.Array<demo.Mode>" -> !kir.type<"kotlin.Array<demo.Mode>">
    kir.return %v2 : !kir.type<"kotlin.Array<demo.Mode>">
  }
  kir.func @"demo.Mode.valueOf(kotlin.String)" (!kir.type<"kotlin.String">) -> !kir.type<"demo.Mode"> attributes {static_member} {
  ^bb0(%v0: !kir.type<"kotlin.String">):
    %v1 = kir.call "kotlin.enumValueOf(kotlin.String)"(%v0) : (!kir.type<"kotlin.String">) -> !kir.type<"demo.Mode">
    kir.return %v1 : !kir.type<"demo.Mode">
  }
  kir.func @"demo.Mode.<get-entries>()" () -> !kir.type<"kotlin.enums.EnumEntries<demo.Mode>"> attributes {static_member} {
    %v0 = kir.get_static "demo.Mode.$ENTRIES" : !kir.type<"kotlin.enums.EnumEntries<demo.Mode>">
    kir.return %v0 : !kir.type<"kotlin.enums.EnumEntries<demo.Mode>">
  }
  } {kind = "ENUM_CLASS", superclass = "kotlin.Enum"}
  kir.func @"demo.<get-counter>()" () -> !kir.type<"kotlin.Int"> attributes {facade = "demo/Demo10Kt", default_accessor} {
  ^bb0:
    %v0 = kir.get_static "demo.counter" : !kir.type<"kotlin.Int">
    kir.return %v0 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.<set-counter>(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo10Kt", default_accessor} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    kir.set_static "demo.counter" %v0 : !kir.type<"kotlin.Int">
    %v1 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.bump()" () -> !kir.type<"kotlin.Int"> attributes {facade = "demo/Demo10Kt"} {
  ^bb0:
    %v0 = kir.call "demo.<get-counter>()"() : () -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v1 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v0, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
    %v3 = kir.call "demo.<set-counter>(kotlin.Int)"(%v2) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    %v4 = kir.call "demo.<get-counter>()"() : () -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    kir.return %v4 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo10Kt"} {
  ^bb0:
    %v0 = kir.get_static "demo.Mode.FAST" : !kir.type<"demo.Mode">
    %v1 = kir.call "demo.Mode.<get-code>()"(%v0) : (!kir.type<"demo.Mode">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v2 = kir.call "kotlin.io.println(kotlin.Int)"(%v1) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v3 = kir.get_static "demo.Mode.SLOW" : !kir.type<"demo.Mode">
    %v4 = kir.call "demo.Mode.<get-code>()"(%v3) : (!kir.type<"demo.Mode">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v5 = kir.call "kotlin.io.println(kotlin.Int)"(%v4) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v6 = kir.call "demo.bump()"() : () -> !kir.type<"kotlin.Int">
    %v7 = kir.call "kotlin.io.println(kotlin.Int)"(%v6) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v8 = kir.call "demo.bump()"() : () -> !kir.type<"kotlin.Int">
    %v9 = kir.call "kotlin.io.println(kotlin.Int)"(%v8) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v10 = kir.call "demo.<get-counter>()"() : () -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v11 = kir.call "kotlin.io.println(kotlin.Int)"(%v10) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v12 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    %v13 = kir.call "kotlin.io.println(kotlin.Int)"(%v12) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v14 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v14 : !kir.type<"kotlin.Unit">
  }
  kir.static "demo.counter" : !kir.type<"kotlin.Int"> {facade = "demo/Demo10Kt", access = "private"}
  kir.static "demo.LIMIT" : !kir.type<"kotlin.Int"> {facade = "demo/Demo10Kt", final, constant}
  kir.func @"demo.Demo10Kt.<clinit>()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo10Kt", static_init} {
  ^bb0():
    %v0 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    kir.set_static "demo.counter" %v0 : !kir.type<"kotlin.Int">
    %v1 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    kir.set_static "demo.LIMIT" %v1 : !kir.type<"kotlin.Int">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
}

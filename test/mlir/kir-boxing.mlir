// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// Boxing and strings: a Kotlin program as TrikeShed's kir plugin imports it, with no change to the Kotlin.  A value
// crossing into an Any? or generic slot is boxed by the pass (a Box<T> keeps an Int as a box) and taken out of its
// box on return; == on boxes compares their values.  String + Any? and string templates turn each part into text:
// Int, Boolean and an enum (its name at byte 8); a box turns into its text at run time.
//
//   package demo
//   class Box<T>(val value: T)
//   enum class Mode(val code: Int) { FAST(1), SLOW(2) }
//   fun main() {
//       val a: Any = 42
//       println(a)
//       val b = Box(7)
//       println(b.value)
//       val c: Any = "text"
//       println(c)
//       println("x" + 1)
//       println("y" + Mode.FAST)
//       println("n=" + 3 + "!")
//   }
//
// The JVM run prints: 42, 7, text, x1, yFAST, n=3!
//
// CHECK: module attributes {kir.to_std = "8 written, 2 kept as kir"}
// CHECK-LABEL: func.func @main()
// CHECK: call @__kir_print_int(%c42_i32) : (i32) -> ()
// CHECK: call @__kir_box_int(%c7_i32) : (i32) -> !llvm.ptr
// CHECK: call @Box__init_(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> ()
// CHECK: call @Box__get_value_(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_unbox_int(%{{.*}}) : (!llvm.ptr) -> i32
// CHECK: call @__kir_print_any(%{{.*}}) : (!llvm.ptr) -> ()
// CHECK: call @__kir_int_to_str(%c1_i32) : (i32) -> !llvm.ptr
// CHECK: call @__kir_str_concat(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_clinit_demo_Mode() : () -> ()
// CHECK: call @__kir_enum_name(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_str_concat(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_int_to_str(%c3_i32) : (i32) -> !llvm.ptr
// CHECK: call @__kir_to_str(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// OUT: 42
// OUT-NEXT: 7
// OUT-NEXT: text
// OUT-NEXT: x1
// OUT-NEXT: yFAST
// OUT-NEXT: n=3!
module {
  kir.class @"demo.Box" ["kotlin.Any"] {
  kir.func @"demo.Box.<init>(T of demo.Box)" (!kir.type<"demo.Box<T of demo.Box>">, !kir.type<"T of demo.Box">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Box<T of demo.Box>">, %v1: !kir.type<"T of demo.Box">):
    %v2 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Box<T of demo.Box>">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Box.value" %v0, %v1 : !kir.type<"demo.Box<T of demo.Box>">, !kir.type<"T of demo.Box">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v4 : !kir.type<"kotlin.Unit">
  }
    kir.field "value" : !kir.type<"T of demo.Box"> {final}
  kir.func @"demo.Box.<get-value>()" (!kir.type<"demo.Box<T of demo.Box>">) -> !kir.type<"T of demo.Box"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Box<T of demo.Box>">):
    %v1 = kir.get_field "demo.Box.value" %v0 : !kir.type<"demo.Box<T of demo.Box>"> -> !kir.type<"T of demo.Box">
    kir.return %v1 : !kir.type<"T of demo.Box">
  }
  } {kind = "CLASS", superclass = "kotlin.Any"}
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
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo11Kt"} {
  ^bb0:
    %v0 = kir.const 42 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.call "kotlin.io.println(kotlin.Any?)"(%v0) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    %v3 = kir.call "demo.Box.<init>(T of demo.Box)"(%v2) : (!kir.type<"kotlin.Int">) -> !kir.type<"demo.Box<kotlin.Int>">
    %v4 = kir.call "demo.Box.<get-value>()"(%v3) : (!kir.type<"demo.Box<kotlin.Int>">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v5 = kir.call "kotlin.io.println(kotlin.Int)"(%v4) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v6 = kir.const "text" -> !kir.type<"kotlin.String">
    %v7 = kir.call "kotlin.io.println(kotlin.Any?)"(%v6) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v8 = kir.const "x" -> !kir.type<"kotlin.String">
    %v9 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v10 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v8, %v9) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    %v11 = kir.call "kotlin.io.println(kotlin.Any?)"(%v10) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v12 = kir.const "y" -> !kir.type<"kotlin.String">
    %v13 = kir.get_static "demo.Mode.FAST" : !kir.type<"demo.Mode">
    %v14 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v12, %v13) : (!kir.type<"kotlin.String">, !kir.type<"demo.Mode">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    %v15 = kir.call "kotlin.io.println(kotlin.Any?)"(%v14) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v16 = kir.const "n=" -> !kir.type<"kotlin.String">
    %v17 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v18 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v16, %v17) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    %v19 = kir.const "!" -> !kir.type<"kotlin.String">
    %v20 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v18, %v19) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    %v21 = kir.call "kotlin.io.println(kotlin.Any?)"(%v20) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v22 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v22 : !kir.type<"kotlin.Unit">
  }
}

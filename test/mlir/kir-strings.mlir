// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// String operations: a Kotlin program as TrikeShed's kir plugin imports it, with no change to the Kotlin.  The
// runtime reads a String's window (class id 0x40000020, i32 length at 4, characters at 8) and implements the JVM's
// String.hashCode, isEmpty, startsWith/endsWith/contains (the $default wrappers of K2 with ignoreCase false), indexOf,
// substring (one or two bounds), get (a Char, its code), and trim; Int.hashCode and Enum.hashCode too.
//
//   package demo
//   class Id(val value: String) {
//       override fun hashCode(): Int = value.hashCode()
//       override fun toString(): String = value + ":" + 7.hashCode()
//   }
//   fun main() {
//       val s = "hello world"
//       println(s.startsWith("hello"))
//       println(s.endsWith("world"))
//       println(s.contains("lo w"))
//       println(s.isEmpty())
//       println(s.substring(6))
//       println(s.substring(0, 5))
//       println(s.indexOf("world"))
//       println(s.length)
//       println(s[0].code)
//       println(s.trim())
//       println(Id("x").hashCode())
//   }
//
// The JVM run prints: true, true, true, false, world, hello, 6, 11, 104, hello world, 120
//
// CHECK: module attributes {kir.to_std = "5 written, 0 kept as kir"}
// CHECK-LABEL: func.func @main()
// CHECK: call @__kir_str_starts_with(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> i1
// CHECK: call @__kir_str_ends_with(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> i1
// CHECK: call @__kir_str_contains(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> i1
// CHECK: call @__kir_str_is_empty(%{{.*}}) : (!llvm.ptr) -> i1
// CHECK: call @__kir_str_substring(%{{.*}}, %{{.*}}, %{{.*}}) : (!llvm.ptr, i32, i32) -> !llvm.ptr
// CHECK: call @__kir_str_substring(%{{.*}}, %{{.*}}, %{{.*}}) : (!llvm.ptr, i32, i32) -> !llvm.ptr
// CHECK: call @__kir_str_index_of(%{{.*}}, %{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr, i32) -> i32
// CHECK: call @__kir_str_len(%{{.*}}) : (!llvm.ptr) -> i32
// CHECK: call @__kir_str_char_at(%{{.*}}, %{{.*}}) : (!llvm.ptr, i32) -> i16
// CHECK: call @__kir_str_trim(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_str_hash(%{{.*}}) : (!llvm.ptr) -> i32
// OUT: true
// OUT-NEXT: true
// OUT-NEXT: true
// OUT-NEXT: false
// OUT-NEXT: world
// OUT-NEXT: hello
// OUT-NEXT: 6
// OUT-NEXT: 11
// OUT-NEXT: 104
// OUT-NEXT: hello world
// OUT-NEXT: 120
module {
  kir.class @"demo.Id" ["kotlin.Any"] {
  kir.func @"demo.Id.<init>(kotlin.String)" (!kir.type<"demo.Id">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Id">, %v1: !kir.type<"kotlin.String">):
    %v2 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Id">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Id.value" %v0, %v1 : !kir.type<"demo.Id">, !kir.type<"kotlin.String">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v4 : !kir.type<"kotlin.Unit">
  }
    kir.field "value" : !kir.type<"kotlin.String"> {final}
  kir.func @"demo.Id.<get-value>()" (!kir.type<"demo.Id">) -> !kir.type<"kotlin.String"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Id">):
    %v1 = kir.get_field "demo.Id.value" %v0 : !kir.type<"demo.Id"> -> !kir.type<"kotlin.String">
    kir.return %v1 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.Id.hashCode()" (!kir.type<"demo.Id">) -> !kir.type<"kotlin.Int"> attributes {open, overrides = ["kotlin.Any.hashCode()"]} {
  ^bb0(%v0: !kir.type<"demo.Id">):
    %v1 = kir.call "demo.Id.<get-value>()"(%v0) : (!kir.type<"demo.Id">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
    %v2 = kir.call "kotlin.String.hashCode()"(%v1) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int">
    kir.return %v2 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.Id.toString()" (!kir.type<"demo.Id">) -> !kir.type<"kotlin.String"> attributes {open, overrides = ["kotlin.Any.toString()"]} {
  ^bb0(%v0: !kir.type<"demo.Id">):
    %v1 = kir.call "demo.Id.<get-value>()"(%v0) : (!kir.type<"demo.Id">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
    %v2 = kir.const ":" -> !kir.type<"kotlin.String">
    %v3 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v1, %v2) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    %v4 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    %v5 = kir.call "kotlin.Int.hashCode()"(%v4) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v6 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v3, %v5) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    kir.return %v6 : !kir.type<"kotlin.String">
  }
  } {kind = "CLASS", superclass = "kotlin.Any"}
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo25Kt"} {
  ^bb0:
    %v0 = kir.const "hello world" -> !kir.type<"kotlin.String">
    %v1 = kir.const "hello" -> !kir.type<"kotlin.String">
    %v2 = kir.const false -> !kir.type<"kotlin.Boolean">
    %v3 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v4 = kir.const unit -> !kir.type<"kotlin.Any?">
    %v5 = kir.call "kotlin.text.startsWith$default(kotlin.String,kotlin.String,kotlin.Boolean,kotlin.Int,kotlin.Any?)"(%v0, %v1, %v2, %v3, %v4) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Boolean">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Boolean">
    %v6 = kir.call "kotlin.io.println(kotlin.Boolean)"(%v5) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    %v7 = kir.const "world" -> !kir.type<"kotlin.String">
    %v8 = kir.const false -> !kir.type<"kotlin.Boolean">
    %v9 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v10 = kir.const unit -> !kir.type<"kotlin.Any?">
    %v11 = kir.call "kotlin.text.endsWith$default(kotlin.String,kotlin.String,kotlin.Boolean,kotlin.Int,kotlin.Any?)"(%v0, %v7, %v8, %v9, %v10) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Boolean">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Boolean">
    %v12 = kir.call "kotlin.io.println(kotlin.Boolean)"(%v11) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    %v13 = kir.const "lo w" -> !kir.type<"kotlin.String">
    %v14 = kir.const false -> !kir.type<"kotlin.Boolean">
    %v15 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v16 = kir.const unit -> !kir.type<"kotlin.Any?">
    %v17 = kir.call "kotlin.text.contains$default(kotlin.CharSequence,kotlin.CharSequence,kotlin.Boolean,kotlin.Int,kotlin.Any?)"(%v0, %v13, %v14, %v15, %v16) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Boolean">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Boolean">
    %v18 = kir.call "kotlin.io.println(kotlin.Boolean)"(%v17) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    %v19 = kir.call "kotlin.text.isEmpty(kotlin.CharSequence)"(%v0) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Boolean">
    %v20 = kir.call "kotlin.io.println(kotlin.Boolean)"(%v19) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    %v21 = kir.const 6 : i32 -> !kir.type<"kotlin.Int">
    %v22 = kir.call "kotlin.text.substring(kotlin.String,kotlin.Int)"(%v0, %v21) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v23 = kir.call "kotlin.io.println(kotlin.Any?)"(%v22) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v24 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v25 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v26 = kir.call "kotlin.text.substring(kotlin.String,kotlin.Int,kotlin.Int)"(%v0, %v24, %v25) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v27 = kir.call "kotlin.io.println(kotlin.Any?)"(%v26) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v28 = kir.const "world" -> !kir.type<"kotlin.String">
    %v29 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v30 = kir.const false -> !kir.type<"kotlin.Boolean">
    %v31 = kir.const 6 : i32 -> !kir.type<"kotlin.Int">
    %v32 = kir.const unit -> !kir.type<"kotlin.Any?">
    %v33 = kir.call "kotlin.text.indexOf$default(kotlin.CharSequence,kotlin.String,kotlin.Int,kotlin.Boolean,kotlin.Int,kotlin.Any?)"(%v0, %v28, %v29, %v30, %v31, %v32) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Boolean">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Any?">) -> !kir.type<"kotlin.Int">
    %v34 = kir.call "kotlin.io.println(kotlin.Int)"(%v33) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v35 = kir.call "kotlin.String.<get-length>()"(%v0) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v36 = kir.call "kotlin.io.println(kotlin.Int)"(%v35) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v37 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v38 = kir.call "kotlin.String.get(kotlin.Int)"(%v0, %v37) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Char"> {origin = "GET_ARRAY_ELEMENT"}
    %v39 = kir.call "kotlin.<get-code>(kotlin.Char)"(%v38) : (!kir.type<"kotlin.Char">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v40 = kir.call "kotlin.io.println(kotlin.Int)"(%v39) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v41 = kir.call "kotlin.text.trim(kotlin.String)"(%v0) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.String">
    %v42 = kir.call "kotlin.io.println(kotlin.Any?)"(%v41) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v43 = kir.const "x" -> !kir.type<"kotlin.String">
    %v44 = kir.call "demo.Id.<init>(kotlin.String)"(%v43) : (!kir.type<"kotlin.String">) -> !kir.type<"demo.Id">
    %v45 = kir.call "demo.Id.hashCode()"(%v44) : (!kir.type<"demo.Id">) -> !kir.type<"kotlin.Int">
    %v46 = kir.call "kotlin.io.println(kotlin.Int)"(%v45) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v47 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v47 : !kir.type<"kotlin.Unit">
  }
}

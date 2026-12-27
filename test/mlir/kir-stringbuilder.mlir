// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// StringBuilder: a Kotlin program as TrikeShed's kir plugin imports it, with no change to the Kotlin.
// A StringBuilder is [i32 class id 0x40000040][i32 length at 4][i32 capacity at 8][4 bytes][ptr data at 16],
// with a growable heap buffer; append(String?, Int, Long, Boolean, Char) answers the builder itself, so chained
// appends work; toString makes a String object; length reads the count.
//
//   package demo
//   fun main() {
//       val sb = StringBuilder()
//       sb.append("hello"); sb.append(" "); sb.append(42); sb.append('!'); sb.append(true)
//       println(sb.toString())
//       val sb2 = StringBuilder()
//       sb2.append("a").append(1).append("b")
//       println(sb2.toString())
//       println("n=" + sb2.length)
//   }
//
// The JVM run prints: hello 42!true, a1b, n=3
//
// CHECK: module attributes {kir.to_std = "1 written, 0 kept as kir"}
// CHECK-LABEL: func.func @main()
// CHECK: call @__kir_sb_new() : () -> !llvm.ptr
// CHECK: call @__kir_sb_append_str(%{{.*}}, %{{.*}}) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_sb_append_int(%{{.*}}, %{{.*}}) : (!llvm.ptr, i32) -> !llvm.ptr
// CHECK: call @__kir_sb_append_char(%{{.*}}, %{{.*}}) : (!llvm.ptr, i16) -> !llvm.ptr
// CHECK: call @__kir_sb_append_bool(%{{.*}}, %{{.*}}) : (!llvm.ptr, i1) -> !llvm.ptr
// CHECK: call @__kir_sb_to_string(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// CHECK: call @__kir_sb_length(%{{.*}}) : (!llvm.ptr) -> i32
// OUT: hello 42!true
// OUT-NEXT: a1b
// OUT-NEXT: n=3
module {
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo30Kt"} {
  ^bb0:
    %v0 = kir.call "java.lang.StringBuilder.<init>()"() : () -> !kir.type<"java.lang.StringBuilder">
    %v1 = kir.const "hello" -> !kir.type<"kotlin.String">
    %v2 = kir.call "java.lang.StringBuilder.append(@[FlexibleNullability] kotlin.String?)"(%v0, %v1) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.String">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
    %v3 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v2 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v4 = kir.const " " -> !kir.type<"kotlin.String">
    %v5 = kir.call "java.lang.StringBuilder.append(@[FlexibleNullability] kotlin.String?)"(%v0, %v4) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.String">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
    %v6 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v5 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v7 = kir.const 42 : i32 -> !kir.type<"kotlin.Int">
    %v8 = kir.call "java.lang.StringBuilder.append(kotlin.Int)"(%v0, %v7) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.Int">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
    %v9 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v8 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v10 = kir.const 33 : i32 -> !kir.type<"kotlin.Char">
    %v11 = kir.call "java.lang.StringBuilder.append(kotlin.Char)"(%v0, %v10) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.Char">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
    %v12 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v11 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v13 = kir.const true -> !kir.type<"kotlin.Boolean">
    %v14 = kir.call "java.lang.StringBuilder.append(kotlin.Boolean)"(%v0, %v13) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.Boolean">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
    %v15 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v14 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v16 = kir.call "java.lang.StringBuilder.toString()"(%v0) : (!kir.type<"java.lang.StringBuilder">) -> !kir.type<"@[EnhancedNullability] kotlin.String">
    %v17 = kir.call "kotlin.io.println(kotlin.Any?)"(%v16) : (!kir.type<"@[EnhancedNullability] kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v18 = kir.call "java.lang.StringBuilder.<init>()"() : () -> !kir.type<"java.lang.StringBuilder">
    %v19 = kir.const "a" -> !kir.type<"kotlin.String">
    %v20 = kir.call "java.lang.StringBuilder.append(@[FlexibleNullability] kotlin.String?)"(%v18, %v19) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.String">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
    %v21 = kir.type_op "IMPLICIT_NOTNULL" %v20 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "java.lang.StringBuilder" -> !kir.type<"java.lang.StringBuilder">
    %v22 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v23 = kir.call "java.lang.StringBuilder.append(kotlin.Int)"(%v21, %v22) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.Int">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
    %v24 = kir.type_op "IMPLICIT_NOTNULL" %v23 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "java.lang.StringBuilder" -> !kir.type<"java.lang.StringBuilder">
    %v25 = kir.const "b" -> !kir.type<"kotlin.String">
    %v26 = kir.call "java.lang.StringBuilder.append(@[FlexibleNullability] kotlin.String?)"(%v24, %v25) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.String">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
    %v27 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v26 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v28 = kir.call "java.lang.StringBuilder.toString()"(%v18) : (!kir.type<"java.lang.StringBuilder">) -> !kir.type<"@[EnhancedNullability] kotlin.String">
    %v29 = kir.call "kotlin.io.println(kotlin.Any?)"(%v28) : (!kir.type<"@[EnhancedNullability] kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v30 = kir.const "n=" -> !kir.type<"kotlin.String">
    %v31 = kir.call "java.lang.StringBuilder.<get-length>()"(%v18) : (!kir.type<"java.lang.StringBuilder">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v32 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v30, %v31) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    %v33 = kir.call "kotlin.io.println(kotlin.Any?)"(%v32) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v34 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v34 : !kir.type<"kotlin.Unit">
  }
}

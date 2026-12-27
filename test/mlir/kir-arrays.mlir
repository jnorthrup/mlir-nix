// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: d=$(mktemp -d) && (echo 'module {'; cat %S/../../lowered/kir/CcekRuntime.mlir; sed -n '/^module {$/,/^}$/p' %s | sed '1d;$d'; echo '}') > $d/t.mlir && mlnix-opt $d/t.mlir --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// Arrays: a Kotlin program as TrikeShed's kir plugin imports it, with no change to the Kotlin.  An array is an object
// [i32 class id 0x40000030][i32 length at byte 4][elements from byte 8, 8 bytes each].  kir.vararg makes it (with
// intArrayOf/arrayOf as identity), IntArray.<get-size>/get/set read and write it, ByteArray(n) allocates it through
// __kir_new_array, and Array.clone copies it through __kir_array_clone.
//
//   package demo
//   fun sum(xs: IntArray): Int {
//       var total = 0
//       var i = 0
//       while (i < xs.size) { total += xs[i]; i += 1 }
//       return total
//   }
//   fun main() {
//       val xs = intArrayOf(1, 2, 3)
//       println(xs.size); println(xs[0]); xs[1] = 20; println(xs[1]); println(sum(xs))
//       val ys = arrayOf("a", "b"); println(ys.size); println(ys[0])
//       val bs = ByteArray(4); bs[2] = 7; println(bs[2].toInt())
//       val zs = xs.clone(); zs[0] = 99; println(zs[0]); println(xs[0])
//   }
//
// The JVM run prints: 3, 1, 20, 24, 2, a, 7, 99, 1
//
// CHECK: module attributes {kir.to_std = "2 written, 0 kept as kir"}
// CHECK-LABEL: func.func @sum(%{{.*}}: !llvm.ptr) -> i32
// CHECK: llvm.load %{{.*}} : !llvm.ptr -> i32
// CHECK-LABEL: func.func @main()
// CHECK: call @__kir_new_array(%{{.*}}) : (i32) -> !llvm.ptr
// CHECK: call @__kir_array_clone(%{{.*}}) : (!llvm.ptr) -> !llvm.ptr
// OUT: 3
// OUT-NEXT: 1
// OUT-NEXT: 20
// OUT-NEXT: 24
// OUT-NEXT: 2
// OUT-NEXT: a
// OUT-NEXT: 7
// OUT-NEXT: 99
// OUT-NEXT: 1
module {
  kir.func @"demo.sum(kotlin.IntArray)" (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Int"> attributes {facade = "demo/Demo27Kt"} {
  ^bb0(%v0: !kir.type<"kotlin.IntArray">):
    %v1 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.cell %v1 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v3 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v4 = kir.cell %v3 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v5 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v6 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v7 = kir.call "kotlin.IntArray.<get-size>()"(%v0) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
      %v8 = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%v6, %v7) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LT"}
      kir.yield %v8 : !kir.type<"kotlin.Boolean">
    } body {
      %v9 = kir.cell_get %v2 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v10 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v11 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v0, %v10) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v12 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v9, %v11) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v2, %v12 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v13 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v14 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v15 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v13, %v14) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v4, %v15 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    }
    %v16 = kir.cell_get %v2 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    kir.return %v16 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/Demo27Kt"} {
  ^bb0:
    %v0 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v3 = kir.vararg %v0, %v1, %v2 : !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.IntArray">
    %v4 = kir.call "kotlin.intArrayOf(kotlin.IntArray)"(%v3) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.IntArray">
    %v5 = kir.call "kotlin.IntArray.<get-size>()"(%v4) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v6 = kir.call "kotlin.io.println(kotlin.Int)"(%v5) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v7 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v8 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v4, %v7) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v9 = kir.call "kotlin.io.println(kotlin.Int)"(%v8) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v10 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v11 = kir.const 20 : i32 -> !kir.type<"kotlin.Int">
    %v12 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v4, %v10, %v11) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    %v13 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v14 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v4, %v13) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v15 = kir.call "kotlin.io.println(kotlin.Int)"(%v14) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v16 = kir.call "demo.sum(kotlin.IntArray)"(%v4) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Int">
    %v17 = kir.call "kotlin.io.println(kotlin.Int)"(%v16) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v18 = kir.const "a" -> !kir.type<"kotlin.String">
    %v19 = kir.const "b" -> !kir.type<"kotlin.String">
    %v20 = kir.vararg %v18, %v19 : !kir.type<"kotlin.String">, !kir.type<"kotlin.String"> -> !kir.type<"kotlin.Array<out kotlin.String>">
    %v21 = kir.call "kotlin.arrayOf(kotlin.Array<out T of kotlin.arrayOf>)"(%v20) : (!kir.type<"kotlin.Array<out kotlin.String>">) -> !kir.type<"kotlin.Array<kotlin.String>"> {type_args = ["kotlin.String"]}
    %v22 = kir.call "kotlin.Array.<get-size>()"(%v21) : (!kir.type<"kotlin.Array<kotlin.String>">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v23 = kir.call "kotlin.io.println(kotlin.Int)"(%v22) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v24 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v25 = kir.call "kotlin.Array.get(kotlin.Int)"(%v21, %v24) : (!kir.type<"kotlin.Array<kotlin.String>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "GET_ARRAY_ELEMENT"}
    %v26 = kir.call "kotlin.io.println(kotlin.Any?)"(%v25) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v27 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v28 = kir.call "kotlin.ByteArray.<init>(kotlin.Int)"(%v27) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ByteArray">
    %v29 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v30 = kir.const 7 : i8 -> !kir.type<"kotlin.Byte">
    %v31 = kir.call "kotlin.ByteArray.set(kotlin.Int,kotlin.Byte)"(%v28, %v29, %v30) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Byte">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    %v32 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v33 = kir.call "kotlin.ByteArray.get(kotlin.Int)"(%v28, %v32) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Byte"> {origin = "GET_ARRAY_ELEMENT"}
    %v34 = kir.call "kotlin.Byte.toInt()"(%v33) : (!kir.type<"kotlin.Byte">) -> !kir.type<"kotlin.Int">
    %v35 = kir.call "kotlin.io.println(kotlin.Int)"(%v34) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v36 = kir.call "kotlin.IntArray.clone()"(%v4) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.IntArray">
    %v37 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v38 = kir.const 99 : i32 -> !kir.type<"kotlin.Int">
    %v39 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v36, %v37, %v38) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    %v40 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v41 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v36, %v40) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v42 = kir.call "kotlin.io.println(kotlin.Int)"(%v41) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v43 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v44 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v4, %v43) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v45 = kir.call "kotlin.io.println(kotlin.Int)"(%v44) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v46 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v46 : !kir.type<"kotlin.Unit">
  }
}

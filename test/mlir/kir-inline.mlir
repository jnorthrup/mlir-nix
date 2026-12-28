// RUN: mlnix-opt %s --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: mlnix-opt %s --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// Kotlin's inline functions on a lambda, lowered in place, and the jumps that takes: a Kotlin program as TrikeShed's kir
// plugin imports it, with no change to the Kotlin.  let, run, with, also, apply, takeIf, takeUnless, require, check, repeat,
// buildString and an array made by a lambda run its body where they are called, so it returns from the function around it,
// breaks a loop around it and writes a var of it with nothing between.  A break or a continue says how many loops are inside
// the one it is of (`depth`).
//
//   package demo
//   class Bag(var n: Int) { fun add(k: Int) { n += k } }
//   fun outer(): String { val sb = StringBuilder()
//       a@ for (i in 0..5) { b@ for (j in 0..5) { for (k in 0..2) { if (k == 1) continue@b; if (i == 1) continue@a; if (i == 3) break@a; if (j == 4) break@b; sb.append(i * 100 + j * 10 + k); sb.append(' ') } } }
//       var x = 0; w@ while (true) { while (true) { x += 1; if (x % 2 == 0) break; if (x > 6) break@w } }; sb.append(x); return sb.toString() }
//   fun fromLet(s: String?): Int { s?.let { if (it.isEmpty()) return -1; return it.length }; return -2 }
//   fun nested(x: Int): String { val r = x.let { a -> (a + 1).let b@{ b -> if (b > 5) return@b "big"; if (b < 0) return "neg"; "mid" + b } }; return "r=" + r }
//   fun inFinally(x: Int): Int { try { x.also { if (it > 2) return it * 2 } } finally { println("f" + x) }; return 0 }
//   fun loopLet(xs: IntArray): Int { var t = 0; for (x in xs) { x.let { if (it == 2) continue; if (it == 5) break; t += it } }; return t }
//   fun checks(n: Int): String { require(n >= 0) { "n is " + n }; check(n < 10) { val m = n * 2; "twice " + m }; val s: String? = if (n == 5) null else "s" + n; return requireNotNull(s) { "null at $n" } }
//   fun tryIt(n: Int) = try { checks(n) } catch (e: IllegalArgumentException) { "IAE " + e.message } catch (e: IllegalStateException) { "ISE " + e.message }
//   fun throwsIn(): String = try { require(false) { throw UnsupportedOperationException("in message") }; "no" } catch (e: UnsupportedOperationException) { "UOE " + e.message }
//   fun captured(): Int { var c = 0; repeat(4) { c += it; if (it == 1) return@repeat; c += 10 }; val f = { c += 1; c }; f(); return f() + c }
//   fun arrays(): String { val a = IntArray(5) { it * it }; val b = Array(3) { i -> if (i == 1) return@Array "one"; "s" + i }; val c = ByteArray(3) { (it - 1).toByte() }; val d = BooleanArray(2) { it == 1 }; val g = Array(2) { IntArray(2) { j -> j + it } }
//       var s = ""; for (x in a) s += x; for (x in b) s += x; for (x in c) s += x.toInt(); for (x in d) s += x; for (x in g) for (y in x) s += y; return s }
//   fun early(n: Int): IntArray? { val a = IntArray(4) { if (it == n) return null; it }; return a }
//   fun rec(n: Int): Int = if (n == 0) 0 else n.let { rec(it - 1) + it }
//   fun main() {
//       println(outer()); println(fromLet(null)); println(fromLet("")); println(fromLet("abc")); println(nested(2)); println(nested(7)); println(nested(-9)); println(inFinally(1)); println(inFinally(3)); println(loopLet(intArrayOf(1, 2, 3, 5, 7)))
//       for (n in intArrayOf(3, -1, 12, 5)) println(tryIt(n)); println(throwsIn()); println(captured()); println(arrays()); println(early(9)?.size); println(early(2)?.size); println(rec(10))
//       println(buildString { append("a"); append(1); for (i in 0..2) append(i) }); println(Bag(1).apply { add(4); n *= 2 }.n); println(with(Bag(3)) { add(1); n }); println(5.takeIf { it > 9 }); println(5.takeUnless { it > 9 }); println(run { 7 }); println("x".run { length }); val u = 3.also { }; println(u); println(4.let { }); try { IntArray(-1) { it } } catch (e: NegativeArraySizeException) { println("NASE " + e.message) }
//       val h: (Int) -> String = { "h" + it }; println(3.let(h)); println(3.also { h(it) })
//   }
//
// The OUT lines are the JVM run's.
//
// CHECK: module attributes {kir.to_std = "17 written, 0 kept as kir"}
// CHECK-LABEL: func.func @fromLet(%{{.*}}: !llvm.ptr) -> i32
// CHECK-NOT: __kir_instance
// CHECK-LABEL: func.func @nested(
// OUT: 0 10 20 30 200 210 220 230 7
// OUT-NEXT: -2
// OUT-NEXT: -1
// OUT-NEXT: 3
// OUT-NEXT: r=mid3
// OUT-NEXT: r=big
// OUT-NEXT: neg
// OUT-NEXT: f1
// OUT-NEXT: 0
// OUT-NEXT: f3
// OUT-NEXT: 6
// OUT-NEXT: 4
// OUT-NEXT: s3
// OUT-NEXT: IAE n is -1
// OUT-NEXT: ISE twice 24
// OUT-NEXT: IAE null at 5
// OUT-NEXT: UOE in message
// OUT-NEXT: 76
// OUT-NEXT: 014916s0ones2-101falsetrue0112
// OUT-NEXT: 4
// OUT-NEXT: null
// OUT-NEXT: 55
// OUT-NEXT: a1012
// OUT-NEXT: 10
// OUT-NEXT: 4
// OUT-NEXT: null
// OUT-NEXT: 5
// OUT-NEXT: 7
// OUT-NEXT: 1
// OUT-NEXT: 3
// OUT-NEXT: kotlin.Unit
// OUT-NEXT: NASE -1
// OUT-NEXT: h3
// OUT-NEXT: 3
module {
  kir.class @"demo.Bag" ["kotlin.Any"] {
  kir.func @"demo.Bag.<init>(kotlin.Int)" (!kir.type<"demo.Bag">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Bag">, %v1: !kir.type<"kotlin.Int">):
    %v2 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Bag.n" %v0, %v1 : !kir.type<"demo.Bag">, !kir.type<"kotlin.Int">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v4 : !kir.type<"kotlin.Unit">
  }
    kir.field "n" : !kir.type<"kotlin.Int">
  kir.func @"demo.Bag.<get-n>()" (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Bag">):
    %v1 = kir.get_field "demo.Bag.n" %v0 : !kir.type<"demo.Bag"> -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.Bag.<set-n>(kotlin.Int)" (!kir.type<"demo.Bag">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Bag">, %v1: !kir.type<"kotlin.Int">):
    kir.set_field "demo.Bag.n" %v0, %v1 : !kir.type<"demo.Bag">, !kir.type<"kotlin.Int">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.Bag.add(kotlin.Int)" (!kir.type<"demo.Bag">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Bag">, %v1: !kir.type<"kotlin.Int">):
    %v2 = kir.call "demo.Bag.<get-n>()"(%v0) : (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v3 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v2, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v4 = kir.call "demo.Bag.<set-n>(kotlin.Int)"(%v0, %v3) : (!kir.type<"demo.Bag">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
  }
  } {kind = "CLASS", superclass = "kotlin.Any"}
  kir.func @"demo.outer()" () -> !kir.type<"kotlin.String"> attributes {facade = "demo/ScopesKt"} {
  ^bb0:
    %v0 = kir.call "java.lang.StringBuilder.<init>()"() : () -> !kir.type<"java.lang.StringBuilder">
    %v1 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v3 = kir.call "kotlin.Int.rangeTo(kotlin.Int)"(%v1, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange"> {origin = "RANGE"}
    %v4 = kir.call "kotlin.ranges.IntRange.iterator()"(%v3) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v5 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v6 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v4) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v6 : !kir.type<"kotlin.Boolean">
    } body {
      %v7 = kir.call "kotlin.collections.IntIterator.next()"(%v4) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v8 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
      %v9 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
      %v10 = kir.call "kotlin.Int.rangeTo(kotlin.Int)"(%v8, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange"> {origin = "RANGE"}
      %v11 = kir.call "kotlin.ranges.IntRange.iterator()"(%v10) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
      %v12 = kir.while : !kir.type<"kotlin.Unit"> cond {
        %v13 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v11) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
        kir.yield %v13 : !kir.type<"kotlin.Boolean">
      } body {
        %v14 = kir.call "kotlin.collections.IntIterator.next()"(%v11) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
        %v15 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v16 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
        %v17 = kir.call "kotlin.Int.rangeTo(kotlin.Int)"(%v15, %v16) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange"> {origin = "RANGE"}
        %v18 = kir.call "kotlin.ranges.IntRange.iterator()"(%v17) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
        %v19 = kir.while : !kir.type<"kotlin.Unit"> cond {
          %v20 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v18) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
          kir.yield %v20 : !kir.type<"kotlin.Boolean">
        } body {
          %v21 = kir.call "kotlin.collections.IntIterator.next()"(%v18) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
          %v22 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
            kir.branch cond {
              %v23 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
              %v24 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v21, %v23) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
              kir.yield %v24 : !kir.type<"kotlin.Boolean">
            } then {
              kir.continue {depth = 1 : i32}
            }
          }
          %v25 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
            kir.branch cond {
              %v26 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
              %v27 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v7, %v26) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
              kir.yield %v27 : !kir.type<"kotlin.Boolean">
            } then {
              kir.continue {depth = 2 : i32}
            }
          }
          %v28 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
            kir.branch cond {
              %v29 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
              %v30 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v7, %v29) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
              kir.yield %v30 : !kir.type<"kotlin.Boolean">
            } then {
              kir.break {depth = 2 : i32}
            }
          }
          %v31 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
            kir.branch cond {
              %v32 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
              %v33 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v14, %v32) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
              kir.yield %v33 : !kir.type<"kotlin.Boolean">
            } then {
              kir.break {depth = 1 : i32}
            }
          }
          %v34 = kir.const 100 : i32 -> !kir.type<"kotlin.Int">
          %v35 = kir.call "kotlin.Int.times(kotlin.Int)"(%v7, %v34) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
          %v36 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
          %v37 = kir.call "kotlin.Int.times(kotlin.Int)"(%v14, %v36) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
          %v38 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v35, %v37) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
          %v39 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v38, %v21) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
          %v40 = kir.call "java.lang.StringBuilder.append(kotlin.Int)"(%v0, %v39) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.Int">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
          %v41 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v40 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
          %v42 = kir.const 32 : i32 -> !kir.type<"kotlin.Char">
          %v43 = kir.call "java.lang.StringBuilder.append(kotlin.Char)"(%v0, %v42) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.Char">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
          %v44 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v43 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
        }
      }
    }
    %v45 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v46 = kir.cell %v45 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v47 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v48 = kir.const true -> !kir.type<"kotlin.Boolean">
      kir.yield %v48 : !kir.type<"kotlin.Boolean">
    } body {
      %v49 = kir.while : !kir.type<"kotlin.Unit"> cond {
        %v50 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v50 : !kir.type<"kotlin.Boolean">
      } body {
        %v51 = kir.cell_get %v46 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
        %v52 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
        %v53 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v51, %v52) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
        kir.cell_set %v46, %v53 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
        %v54 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
          kir.branch cond {
            %v55 = kir.cell_get %v46 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
            %v56 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
            %v57 = kir.call "kotlin.Int.rem(kotlin.Int)"(%v55, %v56) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PERC"}
            %v58 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
            %v59 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v57, %v58) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
            kir.yield %v59 : !kir.type<"kotlin.Boolean">
          } then {
            kir.break
          }
        }
        %v60 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
          kir.branch cond {
            %v61 = kir.cell_get %v46 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
            %v62 = kir.const 6 : i32 -> !kir.type<"kotlin.Int">
            %v63 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v61, %v62) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
            kir.yield %v63 : !kir.type<"kotlin.Boolean">
          } then {
            kir.break {depth = 1 : i32}
          }
        }
      }
    }
    %v64 = kir.cell_get %v46 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v65 = kir.call "java.lang.StringBuilder.append(kotlin.Int)"(%v0, %v64) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.Int">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
    %v66 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v65 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v67 = kir.call "java.lang.StringBuilder.toString()"(%v0) : (!kir.type<"java.lang.StringBuilder">) -> !kir.type<"@[EnhancedNullability] kotlin.String">
    %v68 = kir.type_op "IMPLICIT_NOTNULL" %v67 : !kir.type<"@[EnhancedNullability] kotlin.String"> to "kotlin.String" -> !kir.type<"kotlin.String">
    kir.return %v68 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.fromLet(kotlin.String?)" (!kir.type<"kotlin.String?">) -> !kir.type<"kotlin.Int"> attributes {facade = "demo/ScopesKt"} {
  ^bb0(%v0: !kir.type<"kotlin.String?">):
    %v1 = kir.when : !kir.type<"kotlin.Nothing?"> {
      kir.branch cond {
        %v2 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v3 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v0, %v2) : (!kir.type<"kotlin.String?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v3 : !kir.type<"kotlin.Boolean">
      } then {
        %v4 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        kir.yield %v4 : !kir.type<"kotlin.Nothing?">
      }
      kir.branch cond {
        %v5 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v5 : !kir.type<"kotlin.Boolean">
      } then {
        %v6 = kir.type_op "IMPLICIT_CAST" %v0 : !kir.type<"kotlin.String?"> to "kotlin.String" -> !kir.type<"kotlin.String">
        %v7 = kir.lambda (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Nothing"> as !kir.type<"kotlin.Function1<kotlin.String, kotlin.Nothing>"> {
        ^bb0(%v8: !kir.type<"kotlin.String">):
          %v9 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
            kir.branch cond {
              %v10 = kir.call "kotlin.text.isEmpty(kotlin.CharSequence)"(%v8) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Boolean">
              kir.yield %v10 : !kir.type<"kotlin.Boolean">
            } then {
              %v11 = kir.const -1 : i32 -> !kir.type<"kotlin.Int">
              kir.return %v11 : !kir.type<"kotlin.Int"> {target = "demo.fromLet(kotlin.String?)"}
            }
          }
          %v12 = kir.call "kotlin.String.<get-length>()"(%v8) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
          kir.return %v12 : !kir.type<"kotlin.Int"> {target = "demo.fromLet(kotlin.String?)"}
        }
        %v13 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v6, %v7) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Function1<kotlin.String, kotlin.Nothing>">) -> !kir.type<"kotlin.Nothing"> {type_args = ["kotlin.String", "kotlin.Nothing"]}
        kir.yield %v13 : !kir.type<"kotlin.Nothing">
      }
    }
    %v14 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v1 : !kir.type<"kotlin.Nothing?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v15 = kir.const -2 : i32 -> !kir.type<"kotlin.Int">
    kir.return %v15 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.nested(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> attributes {facade = "demo/ScopesKt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.String>"> {
    ^bb0(%v2: !kir.type<"kotlin.Int">):
      %v3 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v4 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v2, %v3) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v5 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.String>"> {
      ^bb0(%v6: !kir.type<"kotlin.Int">):
        %v7 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
          kir.branch cond {
            %v8 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
            %v9 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v6, %v8) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
            kir.yield %v9 : !kir.type<"kotlin.Boolean">
          } then {
            %v10 = kir.const "big" -> !kir.type<"kotlin.String">
            kir.return %v10 : !kir.type<"kotlin.String">
          }
        }
        %v11 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
          kir.branch cond {
            %v12 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
            %v13 = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%v6, %v12) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LT"}
            kir.yield %v13 : !kir.type<"kotlin.Boolean">
          } then {
            %v14 = kir.const "neg" -> !kir.type<"kotlin.String">
            kir.return %v14 : !kir.type<"kotlin.String"> {target = "demo.nested(kotlin.Int)"}
          }
        }
        %v15 = kir.const "mid" -> !kir.type<"kotlin.String">
        %v16 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v15, %v6) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        kir.return %v16 : !kir.type<"kotlin.String">
      }
      %v17 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v4, %v5) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.String>">) -> !kir.type<"kotlin.String"> {type_args = ["kotlin.Int", "kotlin.String"]}
      kir.return %v17 : !kir.type<"kotlin.String">
    }
    %v18 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v0, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.String>">) -> !kir.type<"kotlin.String"> {type_args = ["kotlin.Int", "kotlin.String"]}
    %v19 = kir.const "r=" -> !kir.type<"kotlin.String">
    %v20 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v19, %v18) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    kir.return %v20 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.inFinally(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> attributes {facade = "demo/ScopesKt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.try : !kir.type<"kotlin.Int"> {
      %v2 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>"> {
      ^bb0(%v3: !kir.type<"kotlin.Int">):
        %v4 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
          kir.branch cond {
            %v5 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
            %v6 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v3, %v5) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
            kir.yield %v6 : !kir.type<"kotlin.Boolean">
          } then {
            %v7 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
            %v8 = kir.call "kotlin.Int.times(kotlin.Int)"(%v3, %v7) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
            kir.return %v8 : !kir.type<"kotlin.Int"> {target = "demo.inFinally(kotlin.Int)"}
          }
        }
    %v9 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v9 : !kir.type<"kotlin.Unit">
      }
      %v10 = kir.call "kotlin.also(T of kotlin.also,kotlin.Function1<T of kotlin.also, kotlin.Unit>)"(%v0, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.Int"]}
      kir.yield %v10 : !kir.type<"kotlin.Int">
    } {
    }
    {
      %v11 = kir.const "f" -> !kir.type<"kotlin.String">
      %v12 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v11, %v0) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      %v13 = kir.call "kotlin.io.println(kotlin.Any?)"(%v12) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
      kir.yield %v13 : !kir.type<"kotlin.Unit">
    }
    %v14 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v1 : !kir.type<"kotlin.Int"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v15 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    kir.return %v15 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.loopLet(kotlin.IntArray)" (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Int"> attributes {facade = "demo/ScopesKt"} {
  ^bb0(%v0: !kir.type<"kotlin.IntArray">):
    %v1 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.cell %v1 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v3 = kir.call "kotlin.IntArray.iterator()"(%v0) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v4 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v5 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v3) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v5 : !kir.type<"kotlin.Boolean">
    } body {
      %v6 = kir.call "kotlin.collections.IntIterator.next()"(%v3) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v7 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>"> {
      ^bb0(%v8: !kir.type<"kotlin.Int">):
        %v9 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
          kir.branch cond {
            %v10 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
            %v11 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v8, %v10) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
            kir.yield %v11 : !kir.type<"kotlin.Boolean">
          } then {
            kir.continue
          }
        }
        %v12 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
          kir.branch cond {
            %v13 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
            %v14 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v8, %v13) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
            kir.yield %v14 : !kir.type<"kotlin.Boolean">
          } then {
            kir.break
          }
        }
        %v15 = kir.cell_get %v2 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
        %v16 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v15, %v8) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
        kir.cell_set %v2, %v16 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v17 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v17 : !kir.type<"kotlin.Unit">
      }
      %v18 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v6, %v7) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Int", "kotlin.Unit"]}
    }
    %v19 = kir.cell_get %v2 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    kir.return %v19 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.checks(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> attributes {facade = "demo/ScopesKt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.call "kotlin.internal.ir.greaterOrEqual(kotlin.Int,kotlin.Int)"(%v0, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GTEQ"}
    %v3 = kir.lambda () -> !kir.type<"kotlin.Any"> as !kir.type<"kotlin.Function0<kotlin.Any>"> {
    ^bb0:
      %v4 = kir.const "n is " -> !kir.type<"kotlin.String">
      %v5 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v4, %v0) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      kir.return %v5 : !kir.type<"kotlin.String">
    }
    %v6 = kir.call "kotlin.require(kotlin.Boolean,kotlin.Function0<kotlin.Any>)"(%v2, %v3) : (!kir.type<"kotlin.Boolean">, !kir.type<"kotlin.Function0<kotlin.Any>">) -> !kir.type<"kotlin.Unit">
    %v7 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
    %v8 = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%v0, %v7) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LT"}
    %v9 = kir.lambda () -> !kir.type<"kotlin.Any"> as !kir.type<"kotlin.Function0<kotlin.Any>"> {
    ^bb0:
      %v10 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v11 = kir.call "kotlin.Int.times(kotlin.Int)"(%v0, %v10) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
      %v12 = kir.const "twice " -> !kir.type<"kotlin.String">
      %v13 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v12, %v11) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      kir.return %v13 : !kir.type<"kotlin.String">
    }
    %v14 = kir.call "kotlin.check(kotlin.Boolean,kotlin.Function0<kotlin.Any>)"(%v8, %v9) : (!kir.type<"kotlin.Boolean">, !kir.type<"kotlin.Function0<kotlin.Any>">) -> !kir.type<"kotlin.Unit">
    %v15 = kir.when {origin = "IF"} : !kir.type<"kotlin.String?"> {
      kir.branch cond {
        %v16 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
        %v17 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v0, %v16) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v17 : !kir.type<"kotlin.Boolean">
      } then {
        %v18 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        kir.yield %v18 : !kir.type<"kotlin.Nothing?">
      }
      kir.branch cond {
        %v19 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v19 : !kir.type<"kotlin.Boolean">
      } then {
        %v20 = kir.const "s" -> !kir.type<"kotlin.String">
        %v21 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v20, %v0) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        kir.yield %v21 : !kir.type<"kotlin.String">
      }
    }
    %v22 = kir.lambda () -> !kir.type<"kotlin.Any"> as !kir.type<"kotlin.Function0<kotlin.Any>"> {
    ^bb0:
      %v23 = kir.const "null at " -> !kir.type<"kotlin.String">
      %v24 = kir.string_concat %v23, %v0 : !kir.type<"kotlin.String">, !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.String">
      kir.return %v24 : !kir.type<"kotlin.String">
    }
    %v25 = kir.call "kotlin.requireNotNull(T of kotlin.requireNotNull?,kotlin.Function0<kotlin.Any>)"(%v15, %v22) : (!kir.type<"kotlin.String?">, !kir.type<"kotlin.Function0<kotlin.Any>">) -> !kir.type<"kotlin.String"> {type_args = ["kotlin.String"]}
    kir.return %v25 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.tryIt(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> attributes {facade = "demo/ScopesKt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.try : !kir.type<"kotlin.String"> {
      %v2 = kir.call "demo.checks(kotlin.Int)"(%v0) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
      kir.yield %v2 : !kir.type<"kotlin.String">
    } {
      kir.catch "java.lang.IllegalArgumentException" {
        %v3 = kir.catch_param : !kir.type<"java.lang.IllegalArgumentException">
        %v4 = kir.const "IAE " -> !kir.type<"kotlin.String">
        %v5 = kir.call "java.lang.IllegalArgumentException.<get-message>()"(%v3) : (!kir.type<"java.lang.IllegalArgumentException">) -> !kir.type<"kotlin.String?"> {origin = "GET_PROPERTY"}
        %v6 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v4, %v5) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String?">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        kir.yield %v6 : !kir.type<"kotlin.String">
      }
      kir.catch "java.lang.IllegalStateException" {
        %v7 = kir.catch_param : !kir.type<"java.lang.IllegalStateException">
        %v8 = kir.const "ISE " -> !kir.type<"kotlin.String">
        %v9 = kir.call "java.lang.IllegalStateException.<get-message>()"(%v7) : (!kir.type<"java.lang.IllegalStateException">) -> !kir.type<"kotlin.String?"> {origin = "GET_PROPERTY"}
        %v10 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v8, %v9) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String?">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        kir.yield %v10 : !kir.type<"kotlin.String">
      }
    }
    kir.return %v1 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.throwsIn()" () -> !kir.type<"kotlin.String"> attributes {facade = "demo/ScopesKt"} {
  ^bb0:
    %v0 = kir.try : !kir.type<"kotlin.String"> {
      %v1 = kir.const false -> !kir.type<"kotlin.Boolean">
      %v2 = kir.lambda () -> !kir.type<"kotlin.Any"> as !kir.type<"kotlin.Function0<kotlin.Any>"> {
      ^bb0:
        %v3 = kir.const "in message" -> !kir.type<"kotlin.String">
        %v4 = kir.call "java.lang.UnsupportedOperationException.<init>(@[FlexibleNullability] kotlin.String?)"(%v3) : (!kir.type<"kotlin.String">) -> !kir.type<"java.lang.UnsupportedOperationException">
        kir.throw %v4 : !kir.type<"java.lang.UnsupportedOperationException">
      }
      %v5 = kir.call "kotlin.require(kotlin.Boolean,kotlin.Function0<kotlin.Any>)"(%v1, %v2) : (!kir.type<"kotlin.Boolean">, !kir.type<"kotlin.Function0<kotlin.Any>">) -> !kir.type<"kotlin.Unit">
      %v6 = kir.const "no" -> !kir.type<"kotlin.String">
      kir.yield %v6 : !kir.type<"kotlin.String">
    } {
      kir.catch "java.lang.UnsupportedOperationException" {
        %v7 = kir.catch_param : !kir.type<"java.lang.UnsupportedOperationException">
        %v8 = kir.const "UOE " -> !kir.type<"kotlin.String">
        %v9 = kir.call "java.lang.UnsupportedOperationException.<get-message>()"(%v7) : (!kir.type<"java.lang.UnsupportedOperationException">) -> !kir.type<"kotlin.String?"> {origin = "GET_PROPERTY"}
        %v10 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v8, %v9) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String?">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        kir.yield %v10 : !kir.type<"kotlin.String">
      }
    }
    kir.return %v0 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.captured()" () -> !kir.type<"kotlin.Int"> attributes {facade = "demo/ScopesKt"} {
  ^bb0:
    %v0 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.cell %v0 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v2 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v3 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>"> {
    ^bb0(%v4: !kir.type<"kotlin.Int">):
      %v5 = kir.cell_get %v1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v6 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v5, %v4) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v1, %v6 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v7 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v8 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
          %v9 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v4, %v8) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
          kir.yield %v9 : !kir.type<"kotlin.Boolean">
        } then {
          %v10 = kir.const unit -> !kir.type<"kotlin.Unit">
          kir.return %v10 : !kir.type<"kotlin.Unit">
        }
      }
      %v11 = kir.cell_get %v1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v12 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
      %v13 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v11, %v12) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v1, %v13 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v14 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v14 : !kir.type<"kotlin.Unit">
    }
    %v15 = kir.call "kotlin.repeat(kotlin.Int,kotlin.Function1<kotlin.Int, kotlin.Unit>)"(%v2, %v3) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>">) -> !kir.type<"kotlin.Unit">
    %v16 = kir.lambda () -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function0<kotlin.Int>"> {
    ^bb0:
      %v17 = kir.cell_get %v1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v18 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v19 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v17, %v18) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v1, %v19 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v20 = kir.cell_get %v1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      kir.return %v20 : !kir.type<"kotlin.Int">
    }
    %v21 = kir.call "kotlin.Function0.invoke()"(%v16) : (!kir.type<"kotlin.Function0<kotlin.Int>">) -> !kir.type<"kotlin.Int"> {origin = "INVOKE"}
    %v22 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v21 : !kir.type<"kotlin.Int"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v23 = kir.call "kotlin.Function0.invoke()"(%v16) : (!kir.type<"kotlin.Function0<kotlin.Int>">) -> !kir.type<"kotlin.Int"> {origin = "INVOKE"}
    %v24 = kir.cell_get %v1 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v25 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v23, %v24) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
    kir.return %v25 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.arrays()" () -> !kir.type<"kotlin.String"> attributes {facade = "demo/ScopesKt"} {
  ^bb0:
    %v0 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
    ^bb0(%v2: !kir.type<"kotlin.Int">):
      %v3 = kir.call "kotlin.Int.times(kotlin.Int)"(%v2, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
      kir.return %v3 : !kir.type<"kotlin.Int">
    }
    %v4 = kir.call "kotlin.IntArray.<init>(kotlin.Int,kotlin.Function1<kotlin.Int, kotlin.Int>)"(%v0, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">) -> !kir.type<"kotlin.IntArray">
    %v5 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v6 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.String>"> {
    ^bb0(%v7: !kir.type<"kotlin.Int">):
      %v8 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v9 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
          %v10 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v7, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
          kir.yield %v10 : !kir.type<"kotlin.Boolean">
        } then {
          %v11 = kir.const "one" -> !kir.type<"kotlin.String">
          kir.return %v11 : !kir.type<"kotlin.String">
        }
      }
      %v12 = kir.const "s" -> !kir.type<"kotlin.String">
      %v13 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v12, %v7) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      kir.return %v13 : !kir.type<"kotlin.String">
    }
    %v14 = kir.call "kotlin.Array.<init>(kotlin.Int,kotlin.Function1<kotlin.Int, T of kotlin.Array>)"(%v5, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.String>">) -> !kir.type<"kotlin.Array<kotlin.String>">
    %v15 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v16 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Byte"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Byte>"> {
    ^bb0(%v17: !kir.type<"kotlin.Int">):
      %v18 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v19 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v17, %v18) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v20 = kir.call "kotlin.Int.toByte()"(%v19) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Byte">
      kir.return %v20 : !kir.type<"kotlin.Byte">
    }
    %v21 = kir.call "kotlin.ByteArray.<init>(kotlin.Int,kotlin.Function1<kotlin.Int, kotlin.Byte>)"(%v15, %v16) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Byte>">) -> !kir.type<"kotlin.ByteArray">
    %v22 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v23 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Boolean>"> {
    ^bb0(%v24: !kir.type<"kotlin.Int">):
      %v25 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v26 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v24, %v25) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
      kir.return %v26 : !kir.type<"kotlin.Boolean">
    }
    %v27 = kir.call "kotlin.BooleanArray.<init>(kotlin.Int,kotlin.Function1<kotlin.Int, kotlin.Boolean>)"(%v22, %v23) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Boolean>">) -> !kir.type<"kotlin.BooleanArray">
    %v28 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v29 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.IntArray"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.IntArray>"> {
    ^bb0(%v30: !kir.type<"kotlin.Int">):
      %v31 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v32 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
      ^bb0(%v33: !kir.type<"kotlin.Int">):
        %v34 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v33, %v30) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
        kir.return %v34 : !kir.type<"kotlin.Int">
      }
      %v35 = kir.call "kotlin.IntArray.<init>(kotlin.Int,kotlin.Function1<kotlin.Int, kotlin.Int>)"(%v31, %v32) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">) -> !kir.type<"kotlin.IntArray">
      kir.return %v35 : !kir.type<"kotlin.IntArray">
    }
    %v36 = kir.call "kotlin.Array.<init>(kotlin.Int,kotlin.Function1<kotlin.Int, T of kotlin.Array>)"(%v28, %v29) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.IntArray>">) -> !kir.type<"kotlin.Array<kotlin.IntArray>">
    %v37 = kir.const "" -> !kir.type<"kotlin.String">
    %v38 = kir.cell %v37 : !kir.type<"kotlin.String"> -> !kir.cell<"kotlin.String">
    %v39 = kir.call "kotlin.IntArray.iterator()"(%v4) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v40 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v41 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v39) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v41 : !kir.type<"kotlin.Boolean">
    } body {
      %v42 = kir.call "kotlin.collections.IntIterator.next()"(%v39) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v43 = kir.cell_get %v38 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
      %v44 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v43, %v42) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUSEQ"}
      kir.cell_set %v38, %v44 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
    }
    %v45 = kir.call "kotlin.Array.iterator()"(%v14) : (!kir.type<"kotlin.Array<kotlin.String>">) -> !kir.type<"kotlin.collections.Iterator<kotlin.String>"> {origin = "FOR_LOOP_ITERATOR"}
    %v46 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v47 = kir.call "kotlin.collections.Iterator.hasNext()"(%v45) : (!kir.type<"kotlin.collections.Iterator<kotlin.String>">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v47 : !kir.type<"kotlin.Boolean">
    } body {
      %v48 = kir.call "kotlin.collections.Iterator.next()"(%v45) : (!kir.type<"kotlin.collections.Iterator<kotlin.String>">) -> !kir.type<"kotlin.String"> {origin = "FOR_LOOP_NEXT"}
      %v49 = kir.cell_get %v38 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
      %v50 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v49, %v48) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUSEQ"}
      kir.cell_set %v38, %v50 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
    }
    %v51 = kir.call "kotlin.ByteArray.iterator()"(%v21) : (!kir.type<"kotlin.ByteArray">) -> !kir.type<"kotlin.collections.ByteIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v52 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v53 = kir.call "kotlin.collections.ByteIterator.hasNext()"(%v51) : (!kir.type<"kotlin.collections.ByteIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v53 : !kir.type<"kotlin.Boolean">
    } body {
      %v54 = kir.call "kotlin.collections.ByteIterator.next()"(%v51) : (!kir.type<"kotlin.collections.ByteIterator">) -> !kir.type<"kotlin.Byte"> {origin = "FOR_LOOP_NEXT"}
      %v55 = kir.cell_get %v38 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
      %v56 = kir.call "kotlin.Byte.toInt()"(%v54) : (!kir.type<"kotlin.Byte">) -> !kir.type<"kotlin.Int">
      %v57 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v55, %v56) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUSEQ"}
      kir.cell_set %v38, %v57 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
    }
    %v58 = kir.call "kotlin.BooleanArray.iterator()"(%v27) : (!kir.type<"kotlin.BooleanArray">) -> !kir.type<"kotlin.collections.BooleanIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v59 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v60 = kir.call "kotlin.collections.BooleanIterator.hasNext()"(%v58) : (!kir.type<"kotlin.collections.BooleanIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v60 : !kir.type<"kotlin.Boolean">
    } body {
      %v61 = kir.call "kotlin.collections.BooleanIterator.next()"(%v58) : (!kir.type<"kotlin.collections.BooleanIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_NEXT"}
      %v62 = kir.cell_get %v38 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
      %v63 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v62, %v61) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.String"> {origin = "PLUSEQ"}
      kir.cell_set %v38, %v63 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
    }
    %v64 = kir.call "kotlin.Array.iterator()"(%v36) : (!kir.type<"kotlin.Array<kotlin.IntArray>">) -> !kir.type<"kotlin.collections.Iterator<kotlin.IntArray>"> {origin = "FOR_LOOP_ITERATOR"}
    %v65 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v66 = kir.call "kotlin.collections.Iterator.hasNext()"(%v64) : (!kir.type<"kotlin.collections.Iterator<kotlin.IntArray>">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v66 : !kir.type<"kotlin.Boolean">
    } body {
      %v67 = kir.call "kotlin.collections.Iterator.next()"(%v64) : (!kir.type<"kotlin.collections.Iterator<kotlin.IntArray>">) -> !kir.type<"kotlin.IntArray"> {origin = "FOR_LOOP_NEXT"}
      %v68 = kir.call "kotlin.IntArray.iterator()"(%v67) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
      %v69 = kir.while : !kir.type<"kotlin.Unit"> cond {
        %v70 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v68) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
        kir.yield %v70 : !kir.type<"kotlin.Boolean">
      } body {
        %v71 = kir.call "kotlin.collections.IntIterator.next()"(%v68) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
        %v72 = kir.cell_get %v38 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
        %v73 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v72, %v71) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUSEQ"}
        kir.cell_set %v38, %v73 : !kir.cell<"kotlin.String">, !kir.type<"kotlin.String">
      }
    }
    %v74 = kir.cell_get %v38 : !kir.cell<"kotlin.String"> -> !kir.type<"kotlin.String">
    kir.return %v74 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.early(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.IntArray?"> attributes {facade = "demo/ScopesKt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
    ^bb0(%v3: !kir.type<"kotlin.Int">):
      %v4 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v5 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v3, %v0) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
          kir.yield %v5 : !kir.type<"kotlin.Boolean">
        } then {
          %v6 = kir.const unit -> !kir.type<"kotlin.Nothing?">
          kir.return %v6 : !kir.type<"kotlin.Nothing?"> {target = "demo.early(kotlin.Int)"}
        }
      }
      kir.return %v3 : !kir.type<"kotlin.Int">
    }
    %v7 = kir.call "kotlin.IntArray.<init>(kotlin.Int,kotlin.Function1<kotlin.Int, kotlin.Int>)"(%v1, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">) -> !kir.type<"kotlin.IntArray">
    kir.return %v7 : !kir.type<"kotlin.IntArray">
  }
  kir.func @"demo.rec(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> attributes {facade = "demo/ScopesKt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.when {origin = "IF"} : !kir.type<"kotlin.Int"> {
      kir.branch cond {
        %v2 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v3 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v0, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v3 : !kir.type<"kotlin.Boolean">
      } then {
        %v4 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        kir.yield %v4 : !kir.type<"kotlin.Int">
      }
      kir.branch cond {
        %v5 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v5 : !kir.type<"kotlin.Boolean">
      } then {
        %v6 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
        ^bb0(%v7: !kir.type<"kotlin.Int">):
          %v8 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
          %v9 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v7, %v8) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
          %v10 = kir.call "demo.rec(kotlin.Int)"(%v9) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
          %v11 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v10, %v7) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
          kir.return %v11 : !kir.type<"kotlin.Int">
        }
        %v12 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v0, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.Int", "kotlin.Int"]}
        kir.yield %v12 : !kir.type<"kotlin.Int">
      }
    }
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/ScopesKt"} {
  ^bb0:
    %v0 = kir.call "demo.outer()"() : () -> !kir.type<"kotlin.String">
    %v1 = kir.call "kotlin.io.println(kotlin.Any?)"(%v0) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Nothing?">
    %v3 = kir.call "demo.fromLet(kotlin.String?)"(%v2) : (!kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Int">
    %v4 = kir.call "kotlin.io.println(kotlin.Int)"(%v3) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v5 = kir.const "" -> !kir.type<"kotlin.String">
    %v6 = kir.call "demo.fromLet(kotlin.String?)"(%v5) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int">
    %v7 = kir.call "kotlin.io.println(kotlin.Int)"(%v6) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v8 = kir.const "abc" -> !kir.type<"kotlin.String">
    %v9 = kir.call "demo.fromLet(kotlin.String?)"(%v8) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int">
    %v10 = kir.call "kotlin.io.println(kotlin.Int)"(%v9) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v11 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v12 = kir.call "demo.nested(kotlin.Int)"(%v11) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v13 = kir.call "kotlin.io.println(kotlin.Any?)"(%v12) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v14 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    %v15 = kir.call "demo.nested(kotlin.Int)"(%v14) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v16 = kir.call "kotlin.io.println(kotlin.Any?)"(%v15) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v17 = kir.const -9 : i32 -> !kir.type<"kotlin.Int">
    %v18 = kir.call "demo.nested(kotlin.Int)"(%v17) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
    %v19 = kir.call "kotlin.io.println(kotlin.Any?)"(%v18) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v20 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v21 = kir.call "demo.inFinally(kotlin.Int)"(%v20) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v22 = kir.call "kotlin.io.println(kotlin.Int)"(%v21) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v23 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v24 = kir.call "demo.inFinally(kotlin.Int)"(%v23) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v25 = kir.call "kotlin.io.println(kotlin.Int)"(%v24) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v26 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v27 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v28 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v29 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v30 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    %v31 = kir.vararg %v26, %v27, %v28, %v29, %v30 : !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.IntArray">
    %v32 = kir.call "kotlin.intArrayOf(kotlin.IntArray)"(%v31) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.IntArray">
    %v33 = kir.call "demo.loopLet(kotlin.IntArray)"(%v32) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Int">
    %v34 = kir.call "kotlin.io.println(kotlin.Int)"(%v33) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v35 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v36 = kir.const -1 : i32 -> !kir.type<"kotlin.Int">
    %v37 = kir.const 12 : i32 -> !kir.type<"kotlin.Int">
    %v38 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v39 = kir.vararg %v35, %v36, %v37, %v38 : !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.IntArray">
    %v40 = kir.call "kotlin.intArrayOf(kotlin.IntArray)"(%v39) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.IntArray">
    %v41 = kir.call "kotlin.IntArray.iterator()"(%v40) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v42 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v43 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v41) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v43 : !kir.type<"kotlin.Boolean">
    } body {
      %v44 = kir.call "kotlin.collections.IntIterator.next()"(%v41) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v45 = kir.call "demo.tryIt(kotlin.Int)"(%v44) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String">
      %v46 = kir.call "kotlin.io.println(kotlin.Any?)"(%v45) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    }
    %v47 = kir.call "demo.throwsIn()"() : () -> !kir.type<"kotlin.String">
    %v48 = kir.call "kotlin.io.println(kotlin.Any?)"(%v47) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v49 = kir.call "demo.captured()"() : () -> !kir.type<"kotlin.Int">
    %v50 = kir.call "kotlin.io.println(kotlin.Int)"(%v49) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v51 = kir.call "demo.arrays()"() : () -> !kir.type<"kotlin.String">
    %v52 = kir.call "kotlin.io.println(kotlin.Any?)"(%v51) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v53 = kir.const 9 : i32 -> !kir.type<"kotlin.Int">
    %v54 = kir.call "demo.early(kotlin.Int)"(%v53) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.IntArray?">
    %v55 = kir.when : !kir.type<"kotlin.Int?"> {
      kir.branch cond {
        %v56 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v57 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v54, %v56) : (!kir.type<"kotlin.IntArray?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v57 : !kir.type<"kotlin.Boolean">
      } then {
        %v58 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        kir.yield %v58 : !kir.type<"kotlin.Nothing?">
      }
      kir.branch cond {
        %v59 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v59 : !kir.type<"kotlin.Boolean">
      } then {
        %v60 = kir.type_op "IMPLICIT_CAST" %v54 : !kir.type<"kotlin.IntArray?"> to "kotlin.IntArray" -> !kir.type<"kotlin.IntArray">
        %v61 = kir.call "kotlin.IntArray.<get-size>()"(%v60) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        kir.yield %v61 : !kir.type<"kotlin.Int">
      }
    }
    %v62 = kir.call "kotlin.io.println(kotlin.Any?)"(%v55) : (!kir.type<"kotlin.Int?">) -> !kir.type<"kotlin.Unit">
    %v63 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v64 = kir.call "demo.early(kotlin.Int)"(%v63) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.IntArray?">
    %v65 = kir.when : !kir.type<"kotlin.Int?"> {
      kir.branch cond {
        %v66 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v67 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v64, %v66) : (!kir.type<"kotlin.IntArray?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v67 : !kir.type<"kotlin.Boolean">
      } then {
        %v68 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        kir.yield %v68 : !kir.type<"kotlin.Nothing?">
      }
      kir.branch cond {
        %v69 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v69 : !kir.type<"kotlin.Boolean">
      } then {
        %v70 = kir.type_op "IMPLICIT_CAST" %v64 : !kir.type<"kotlin.IntArray?"> to "kotlin.IntArray" -> !kir.type<"kotlin.IntArray">
        %v71 = kir.call "kotlin.IntArray.<get-size>()"(%v70) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        kir.yield %v71 : !kir.type<"kotlin.Int">
      }
    }
    %v72 = kir.call "kotlin.io.println(kotlin.Any?)"(%v65) : (!kir.type<"kotlin.Int?">) -> !kir.type<"kotlin.Unit">
    %v73 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
    %v74 = kir.call "demo.rec(kotlin.Int)"(%v73) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v75 = kir.call "kotlin.io.println(kotlin.Int)"(%v74) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v76 = kir.lambda (!kir.type<"java.lang.StringBuilder">) -> !kir.type<"kotlin.Unit"> as !kir.type<"@[ExtensionFunctionType] kotlin.Function1<java.lang.StringBuilder, kotlin.Unit>"> {
    ^bb0(%v77: !kir.type<"java.lang.StringBuilder">):
      %v78 = kir.const "a" -> !kir.type<"kotlin.String">
      %v79 = kir.call "java.lang.StringBuilder.append(@[FlexibleNullability] kotlin.String?)"(%v77, %v78) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.String">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
      %v80 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v79 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
      %v81 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v82 = kir.call "java.lang.StringBuilder.append(kotlin.Int)"(%v77, %v81) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.Int">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
      %v83 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v82 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
      %v84 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
      %v85 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v86 = kir.call "kotlin.Int.rangeTo(kotlin.Int)"(%v84, %v85) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange"> {origin = "RANGE"}
      %v87 = kir.call "kotlin.ranges.IntRange.iterator()"(%v86) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
      %v88 = kir.while : !kir.type<"kotlin.Unit"> cond {
        %v89 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v87) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
        kir.yield %v89 : !kir.type<"kotlin.Boolean">
      } body {
        %v90 = kir.call "kotlin.collections.IntIterator.next()"(%v87) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
        %v91 = kir.call "java.lang.StringBuilder.append(kotlin.Int)"(%v77, %v90) : (!kir.type<"java.lang.StringBuilder">, !kir.type<"kotlin.Int">) -> !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?">
        %v92 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v91 : !kir.type<"@[FlexibleNullability] java.lang.StringBuilder?"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
      }
    %v93 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v93 : !kir.type<"kotlin.Unit">
    }
    %v94 = kir.call "kotlin.text.buildString(@[ExtensionFunctionType] kotlin.Function1<java.lang.StringBuilder, kotlin.Unit>)"(%v76) : (!kir.type<"@[ExtensionFunctionType] kotlin.Function1<java.lang.StringBuilder, kotlin.Unit>">) -> !kir.type<"kotlin.String">
    %v95 = kir.call "kotlin.io.println(kotlin.Any?)"(%v94) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v96 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v97 = kir.call "demo.Bag.<init>(kotlin.Int)"(%v96) : (!kir.type<"kotlin.Int">) -> !kir.type<"demo.Bag">
    %v98 = kir.lambda (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Unit"> as !kir.type<"@[ExtensionFunctionType] kotlin.Function1<demo.Bag, kotlin.Unit>"> {
    ^bb0(%v99: !kir.type<"demo.Bag">):
      %v100 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
      %v101 = kir.call "demo.Bag.add(kotlin.Int)"(%v99, %v100) : (!kir.type<"demo.Bag">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
      %v102 = kir.call "demo.Bag.<get-n>()"(%v99) : (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> {origin = "MULTEQ"}
      %v103 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v104 = kir.call "kotlin.Int.times(kotlin.Int)"(%v102, %v103) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MULTEQ"}
      %v105 = kir.call "demo.Bag.<set-n>(kotlin.Int)"(%v99, %v104) : (!kir.type<"demo.Bag">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "MULTEQ"}
    %v106 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v106 : !kir.type<"kotlin.Unit">
    }
    %v107 = kir.call "kotlin.apply(T of kotlin.apply,@[ExtensionFunctionType] kotlin.Function1<T of kotlin.apply, kotlin.Unit>)"(%v97, %v98) : (!kir.type<"demo.Bag">, !kir.type<"@[ExtensionFunctionType] kotlin.Function1<demo.Bag, kotlin.Unit>">) -> !kir.type<"demo.Bag"> {type_args = ["demo.Bag"]}
    %v108 = kir.call "demo.Bag.<get-n>()"(%v107) : (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v109 = kir.call "kotlin.io.println(kotlin.Int)"(%v108) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v110 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v111 = kir.call "demo.Bag.<init>(kotlin.Int)"(%v110) : (!kir.type<"kotlin.Int">) -> !kir.type<"demo.Bag">
    %v112 = kir.lambda (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> as !kir.type<"@[ExtensionFunctionType] kotlin.Function1<demo.Bag, kotlin.Int>"> {
    ^bb0(%v113: !kir.type<"demo.Bag">):
      %v114 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v115 = kir.call "demo.Bag.add(kotlin.Int)"(%v113, %v114) : (!kir.type<"demo.Bag">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
      %v116 = kir.call "demo.Bag.<get-n>()"(%v113) : (!kir.type<"demo.Bag">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
      kir.return %v116 : !kir.type<"kotlin.Int">
    }
    %v117 = kir.call "kotlin.with(T of kotlin.with,@[ExtensionFunctionType] kotlin.Function1<T of kotlin.with, R of kotlin.with>)"(%v111, %v112) : (!kir.type<"demo.Bag">, !kir.type<"@[ExtensionFunctionType] kotlin.Function1<demo.Bag, kotlin.Int>">) -> !kir.type<"kotlin.Int"> {type_args = ["demo.Bag", "kotlin.Int"]}
    %v118 = kir.call "kotlin.io.println(kotlin.Int)"(%v117) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v119 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v120 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Boolean>"> {
    ^bb0(%v121: !kir.type<"kotlin.Int">):
      %v122 = kir.const 9 : i32 -> !kir.type<"kotlin.Int">
      %v123 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v121, %v122) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
      kir.return %v123 : !kir.type<"kotlin.Boolean">
    }
    %v124 = kir.call "kotlin.takeIf(T of kotlin.takeIf,kotlin.Function1<T of kotlin.takeIf, kotlin.Boolean>)"(%v119, %v120) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Boolean>">) -> !kir.type<"kotlin.Int?"> {type_args = ["kotlin.Int"]}
    %v125 = kir.call "kotlin.io.println(kotlin.Any?)"(%v124) : (!kir.type<"kotlin.Int?">) -> !kir.type<"kotlin.Unit">
    %v126 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v127 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Boolean>"> {
    ^bb0(%v128: !kir.type<"kotlin.Int">):
      %v129 = kir.const 9 : i32 -> !kir.type<"kotlin.Int">
      %v130 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v128, %v129) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
      kir.return %v130 : !kir.type<"kotlin.Boolean">
    }
    %v131 = kir.call "kotlin.takeUnless(T of kotlin.takeUnless,kotlin.Function1<T of kotlin.takeUnless, kotlin.Boolean>)"(%v126, %v127) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Boolean>">) -> !kir.type<"kotlin.Int?"> {type_args = ["kotlin.Int"]}
    %v132 = kir.call "kotlin.io.println(kotlin.Any?)"(%v131) : (!kir.type<"kotlin.Int?">) -> !kir.type<"kotlin.Unit">
    %v133 = kir.lambda () -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function0<kotlin.Int>"> {
    ^bb0:
      %v134 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
      kir.return %v134 : !kir.type<"kotlin.Int">
    }
    %v135 = kir.call "kotlin.run(kotlin.Function0<R of kotlin.run>)"(%v133) : (!kir.type<"kotlin.Function0<kotlin.Int>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.Int"]}
    %v136 = kir.call "kotlin.io.println(kotlin.Int)"(%v135) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v137 = kir.const "x" -> !kir.type<"kotlin.String">
    %v138 = kir.lambda (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int"> as !kir.type<"@[ExtensionFunctionType] kotlin.Function1<kotlin.String, kotlin.Int>"> {
    ^bb0(%v139: !kir.type<"kotlin.String">):
      %v140 = kir.call "kotlin.String.<get-length>()"(%v139) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
      kir.return %v140 : !kir.type<"kotlin.Int">
    }
    %v141 = kir.call "kotlin.run(T of kotlin.run,@[ExtensionFunctionType] kotlin.Function1<T of kotlin.run, R of kotlin.run>)"(%v137, %v138) : (!kir.type<"kotlin.String">, !kir.type<"@[ExtensionFunctionType] kotlin.Function1<kotlin.String, kotlin.Int>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.String", "kotlin.Int"]}
    %v142 = kir.call "kotlin.io.println(kotlin.Int)"(%v141) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v143 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v144 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>"> {
    ^bb0(%v145: !kir.type<"kotlin.Int">):
      %v146 = kir.const unit -> !kir.type<"kotlin.Unit">
      kir.return %v146 : !kir.type<"kotlin.Unit">
    }
    %v147 = kir.call "kotlin.also(T of kotlin.also,kotlin.Function1<T of kotlin.also, kotlin.Unit>)"(%v143, %v144) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.Int"]}
    %v148 = kir.call "kotlin.io.println(kotlin.Int)"(%v147) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v149 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v150 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>"> {
    ^bb0(%v151: !kir.type<"kotlin.Int">):
      %v152 = kir.const unit -> !kir.type<"kotlin.Unit">
      kir.return %v152 : !kir.type<"kotlin.Unit">
    }
    %v153 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v149, %v150) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Int", "kotlin.Unit"]}
    %v154 = kir.call "kotlin.io.println(kotlin.Any?)"(%v153) : (!kir.type<"kotlin.Unit">) -> !kir.type<"kotlin.Unit">
    %v155 = kir.try : !kir.type<"kotlin.Any"> {
      %v156 = kir.const -1 : i32 -> !kir.type<"kotlin.Int">
      %v157 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
      ^bb0(%v158: !kir.type<"kotlin.Int">):
        kir.return %v158 : !kir.type<"kotlin.Int">
      }
      %v159 = kir.call "kotlin.IntArray.<init>(kotlin.Int,kotlin.Function1<kotlin.Int, kotlin.Int>)"(%v156, %v157) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">) -> !kir.type<"kotlin.IntArray">
      kir.yield %v159 : !kir.type<"kotlin.IntArray">
    } {
      kir.catch "java.lang.NegativeArraySizeException" {
        %v160 = kir.catch_param : !kir.type<"java.lang.NegativeArraySizeException">
        %v161 = kir.const "NASE " -> !kir.type<"kotlin.String">
        %v162 = kir.call "java.lang.NegativeArraySizeException.<get-message>()"(%v160) : (!kir.type<"java.lang.NegativeArraySizeException">) -> !kir.type<"kotlin.String?"> {origin = "GET_PROPERTY"}
        %v163 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v161, %v162) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String?">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        %v164 = kir.call "kotlin.io.println(kotlin.Any?)"(%v163) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
        kir.yield %v164 : !kir.type<"kotlin.Unit">
      }
    }
    %v165 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v155 : !kir.type<"kotlin.Any"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v166 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.String>"> {
    ^bb0(%v167: !kir.type<"kotlin.Int">):
      %v168 = kir.const "h" -> !kir.type<"kotlin.String">
      %v169 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v168, %v167) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      kir.return %v169 : !kir.type<"kotlin.String">
    }
    %v170 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v171 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v170, %v166) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.String>">) -> !kir.type<"kotlin.String"> {type_args = ["kotlin.Int", "kotlin.String"]}
    %v172 = kir.call "kotlin.io.println(kotlin.Any?)"(%v171) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v173 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v174 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>"> {
    ^bb0(%v175: !kir.type<"kotlin.Int">):
      %v176 = kir.call "kotlin.Function1.invoke(P1 of kotlin.Function1)"(%v166, %v175) : (!kir.type<"kotlin.Function1<kotlin.Int, kotlin.String>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "INVOKE"}
      %v177 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v176 : !kir.type<"kotlin.String"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v178 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v178 : !kir.type<"kotlin.Unit">
    }
    %v179 = kir.call "kotlin.also(T of kotlin.also,kotlin.Function1<T of kotlin.also, kotlin.Unit>)"(%v173, %v174) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.Int"]}
    %v180 = kir.call "kotlin.io.println(kotlin.Int)"(%v179) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v181 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v181 : !kir.type<"kotlin.Unit">
  }
}

// RUN: mlnix-opt %s --kir-to-std="drop-kept=true" 2>&1 | FileCheck %s
// RUN: mlnix-opt %s --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// Jumps out of lambdas, tail calls apart: a Kotlin program as TrikeShed's kir plugin imports it, with no change to the
// Kotlin.  A lambda that is given to a function of the module is a closure, so its return from the function around it is a
// jump: the record of it, in that function's frame, is the pending exception until that function's exit takes it back.  The
// finallies on its way run, no catch takes it, and each activation of a recursion has its own.  A lambda that another
// returns out of has a label.  The `for` loops over ranges and arrays are counters: no iterator is made.
//
//   package demo
//   inline fun <T> each(xs: IntArray, f: (Int) -> T) { for (x in xs) f(x) }
//   inline fun twice(f: () -> Unit) { try { f() } finally { println("twice done") }; f() }
//   fun find(xs: IntArray, y: Int): Int { each(xs) { if (it == y) return it * 10 }; return -1 }
//   fun early(s: String?): String { val t = s ?: return "none"; t.let { if (it.length > 3) return "long " + it }; return "short " + t }
//   fun unit(n: Int) { twice { if (n > 0) { println("leaving"); return } }; println("stayed " + n) }
//   fun caught(): Int { try { listOf1 { return 5 } } catch (e: Throwable) { println("never") } finally { println("fin") }; return 6 }
//   inline fun listOf1(f: () -> Unit) { f() }
//   fun deep(n: Int): Int { if (n == 0) return 100; listOf1 { val r = deep(n - 1); if (r > 100 + n - 2) return r + 1 }; return -n }
//   fun labelled(xs: IntArray): Int { var sum = 0; each(xs) outer@{ x -> listOf1 { if (x == 2) return@outer }; sum += x }; return sum }
//   fun both(xs: IntArray): String { each(xs) one@{ x -> listOf1 { listOf1 { if (x == 1) return@one; if (x == 3) return "three" } }; println("at " + x) }; return "end" }
//   fun late(): Int { val f: (Int) -> Int = l@{ x -> if (x > 1) return@l 7; x }; return f(1) + f(2) }
//   fun loops() {
//       for (i in 0 until 3) print(i); for (i in 3 downTo 1) print(i); for (i in 0..10 step 4) print(i); for (i in 10 downTo 0 step 3) print(i); println()
//       var n = 0; for (i in Int.MAX_VALUE - 2..Int.MAX_VALUE) n += 1; for (i in Int.MIN_VALUE until Int.MIN_VALUE) n += 100; for (i in 5 until 5) n += 1000; for (i in Int.MIN_VALUE + 1 downTo Int.MIN_VALUE) n += 10; println(n)
//       for (b in byteArrayOf(1, -2)) print(b.toInt()); for (c in charArrayOf('a', 'b')) print(c); for (l in longArrayOf(1L shl 40)) print(l); for (s in arrayOf("x", "y")) print(s); for (z in booleanArrayOf(true)) print(z); println()
//       val r = 2..4; for (i in r) for (j in r) if (j == 3) continue else if (i == 4) break else print(i * j); println(r.first + r.last)
//       val xs = intArrayOf(4, 5, 6); for (i in xs.indices) print(xs[i] + i); println(); val it = r.iterator(); while (it.hasNext()) print(it.next()); println()
//   }
//   fun main() {
//       val xs = intArrayOf(1, 2, 3)
//       println(find(xs, 2)); println(find(xs, 9)); println(early(null)); println(early("ab")); println(early("abcd"))
//       unit(1); unit(0); println(caught()); println(deep(5)); println(labelled(xs)); println(both(xs)); println(late()); loops()
//   }
//
// The OUT lines are the JVM run's.
//
// CHECK: module attributes {kir.to_std = "13 written, 0 kept as kir"}
// CHECK-LABEL: func.func @find(%{{.*}}: !llvm.ptr, %{{.*}}: i32) -> i32
// CHECK: llvm.alloca %{{.*}} x i64 : (i64) -> !llvm.ptr
// CHECK-LABEL: func.func @loops()
// CHECK-NOT: __kir_array_iterator
// OUT: 20
// OUT-NEXT: -1
// OUT-NEXT: none
// OUT-NEXT: short ab
// OUT-NEXT: long abcd
// OUT-NEXT: leaving
// OUT-NEXT: twice done
// OUT-NEXT: twice done
// OUT-NEXT: stayed 0
// OUT-NEXT: fin
// OUT-NEXT: 5
// OUT-NEXT: 105
// OUT-NEXT: 4
// OUT-NEXT: at 2
// OUT-NEXT: three
// OUT-NEXT: 8
// OUT-NEXT: 01232104810741
// OUT-NEXT: 23
// OUT-NEXT: 1-2ab1099511627776xytrue
// OUT-NEXT: 486126
// OUT-NEXT: 468
// OUT-NEXT: 234
module {
  kir.func @"demo.each(kotlin.IntArray,kotlin.Function1<kotlin.Int, T of demo.each>)" (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Function1<kotlin.Int, T of demo.each>">) -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/JumpsKt", inline_fun} {
  ^bb0(%v0: !kir.type<"kotlin.IntArray">, %v1: !kir.type<"kotlin.Function1<kotlin.Int, T of demo.each>">):
    %v2 = kir.call "kotlin.IntArray.iterator()"(%v0) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v3 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v4 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v2) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v4 : !kir.type<"kotlin.Boolean">
    } body {
      %v5 = kir.call "kotlin.collections.IntIterator.next()"(%v2) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v6 = kir.call "kotlin.Function1.invoke(P1 of kotlin.Function1)"(%v1, %v5) : (!kir.type<"kotlin.Function1<kotlin.Int, T of demo.each>">, !kir.type<"kotlin.Int">) -> !kir.type<"T of demo.each"> {origin = "INVOKE"}
      %v7 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v6 : !kir.type<"T of demo.each"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    }
    %v8 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v8 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.twice(kotlin.Function0<kotlin.Unit>)" (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/JumpsKt", inline_fun} {
  ^bb0(%v0: !kir.type<"kotlin.Function0<kotlin.Unit>">):
    %v1 = kir.try : !kir.type<"kotlin.Unit"> {
      %v2 = kir.call "kotlin.Function0.invoke()"(%v0) : (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> {origin = "INVOKE"}
      kir.yield %v2 : !kir.type<"kotlin.Unit">
    } {
    }
    {
      %v3 = kir.const "twice done" -> !kir.type<"kotlin.String">
      %v4 = kir.call "kotlin.io.println(kotlin.Any?)"(%v3) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
      kir.yield %v4 : !kir.type<"kotlin.Unit">
    }
    %v5 = kir.call "kotlin.Function0.invoke()"(%v0) : (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> {origin = "INVOKE"}
    %v6 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v6 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.find(kotlin.IntArray,kotlin.Int)" (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> attributes {facade = "demo/JumpsKt"} {
  ^bb0(%v0: !kir.type<"kotlin.IntArray">, %v1: !kir.type<"kotlin.Int">):
    %v2 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>"> {
    ^bb0(%v3: !kir.type<"kotlin.Int">):
      %v4 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v5 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v3, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
          kir.yield %v5 : !kir.type<"kotlin.Boolean">
        } then {
          %v6 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
          %v7 = kir.call "kotlin.Int.times(kotlin.Int)"(%v3, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
          kir.return %v7 : !kir.type<"kotlin.Int"> {target = "demo.find(kotlin.IntArray,kotlin.Int)"}
        }
      }
    %v8 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v8 : !kir.type<"kotlin.Unit">
    }
    %v9 = kir.call "demo.each(kotlin.IntArray,kotlin.Function1<kotlin.Int, T of demo.each>)"(%v0, %v2) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Unit"]}
    %v10 = kir.const -1 : i32 -> !kir.type<"kotlin.Int">
    kir.return %v10 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.early(kotlin.String?)" (!kir.type<"kotlin.String?">) -> !kir.type<"kotlin.String"> attributes {facade = "demo/JumpsKt"} {
  ^bb0(%v0: !kir.type<"kotlin.String?">):
    %v1 = kir.when : !kir.type<"kotlin.String"> {
      kir.branch cond {
        %v2 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v3 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v0, %v2) : (!kir.type<"kotlin.String?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v3 : !kir.type<"kotlin.Boolean">
      } then {
        %v4 = kir.const "none" -> !kir.type<"kotlin.String">
        kir.return %v4 : !kir.type<"kotlin.String">
      }
      kir.branch cond {
        %v5 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v5 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v0 : !kir.type<"kotlin.String?">
      }
    }
    %v6 = kir.lambda (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.String, kotlin.Unit>"> {
    ^bb0(%v7: !kir.type<"kotlin.String">):
      %v8 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v9 = kir.call "kotlin.String.<get-length>()"(%v7) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
          %v10 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
          %v11 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v9, %v10) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
          kir.yield %v11 : !kir.type<"kotlin.Boolean">
        } then {
          %v12 = kir.const "long " -> !kir.type<"kotlin.String">
          %v13 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v12, %v7) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
          kir.return %v13 : !kir.type<"kotlin.String"> {target = "demo.early(kotlin.String?)"}
        }
      }
    %v14 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v14 : !kir.type<"kotlin.Unit">
    }
    %v15 = kir.call "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)"(%v1, %v6) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Function1<kotlin.String, kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.String", "kotlin.Unit"]}
    %v16 = kir.const "short " -> !kir.type<"kotlin.String">
    %v17 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v16, %v1) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    kir.return %v17 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.unit(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/JumpsKt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function0<kotlin.Unit>"> {
    ^bb0:
      %v2 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v3 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
          %v4 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v0, %v3) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
          kir.yield %v4 : !kir.type<"kotlin.Boolean">
        } then {
          %v5 = kir.const "leaving" -> !kir.type<"kotlin.String">
          %v6 = kir.call "kotlin.io.println(kotlin.Any?)"(%v5) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
          %v7 = kir.const unit -> !kir.type<"kotlin.Unit">
          kir.return %v7 : !kir.type<"kotlin.Unit"> {target = "demo.unit(kotlin.Int)"}
        }
      }
    %v8 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v8 : !kir.type<"kotlin.Unit">
    }
    %v9 = kir.call "demo.twice(kotlin.Function0<kotlin.Unit>)"(%v1) : (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit">
    %v10 = kir.const "stayed " -> !kir.type<"kotlin.String">
    %v11 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v10, %v0) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    %v12 = kir.call "kotlin.io.println(kotlin.Any?)"(%v11) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v13 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v13 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.caught()" () -> !kir.type<"kotlin.Int"> attributes {facade = "demo/JumpsKt"} {
  ^bb0:
    %v0 = kir.try : !kir.type<"kotlin.Unit"> {
      %v1 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function0<kotlin.Unit>"> {
      ^bb0:
        %v2 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
        kir.return %v2 : !kir.type<"kotlin.Int"> {target = "demo.caught()"}
      }
      %v3 = kir.call "demo.listOf1(kotlin.Function0<kotlin.Unit>)"(%v1) : (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit">
      kir.yield %v3 : !kir.type<"kotlin.Unit">
    } {
      kir.catch "kotlin.Throwable" {
        %v4 = kir.catch_param : !kir.type<"kotlin.Throwable">
        %v5 = kir.const "never" -> !kir.type<"kotlin.String">
        %v6 = kir.call "kotlin.io.println(kotlin.Any?)"(%v5) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
        kir.yield %v6 : !kir.type<"kotlin.Unit">
      }
    }
    {
      %v7 = kir.const "fin" -> !kir.type<"kotlin.String">
      %v8 = kir.call "kotlin.io.println(kotlin.Any?)"(%v7) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
      kir.yield %v8 : !kir.type<"kotlin.Unit">
    }
    %v9 = kir.const 6 : i32 -> !kir.type<"kotlin.Int">
    kir.return %v9 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.listOf1(kotlin.Function0<kotlin.Unit>)" (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/JumpsKt", inline_fun} {
  ^bb0(%v0: !kir.type<"kotlin.Function0<kotlin.Unit>">):
    %v1 = kir.call "kotlin.Function0.invoke()"(%v0) : (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> {origin = "INVOKE"}
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.deep(kotlin.Int)" (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> attributes {facade = "demo/JumpsKt"} {
  ^bb0(%v0: !kir.type<"kotlin.Int">):
    %v1 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v2 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v3 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v0, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v3 : !kir.type<"kotlin.Boolean">
      } then {
        %v4 = kir.const 100 : i32 -> !kir.type<"kotlin.Int">
        kir.return %v4 : !kir.type<"kotlin.Int">
      }
    }
    %v5 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function0<kotlin.Unit>"> {
    ^bb0:
      %v6 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v7 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v0, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v8 = kir.call "demo.deep(kotlin.Int)"(%v7) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v9 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v10 = kir.const 100 : i32 -> !kir.type<"kotlin.Int">
          %v11 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v10, %v0) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
          %v12 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
          %v13 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v11, %v12) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
          %v14 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v8, %v13) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
          kir.yield %v14 : !kir.type<"kotlin.Boolean">
        } then {
          %v15 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
          %v16 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v8, %v15) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
          kir.return %v16 : !kir.type<"kotlin.Int"> {target = "demo.deep(kotlin.Int)"}
        }
      }
    %v17 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v17 : !kir.type<"kotlin.Unit">
    }
    %v18 = kir.call "demo.listOf1(kotlin.Function0<kotlin.Unit>)"(%v5) : (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit">
    %v19 = kir.call "kotlin.Int.unaryMinus()"(%v0) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %v19 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.labelled(kotlin.IntArray)" (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Int"> attributes {facade = "demo/JumpsKt"} {
  ^bb0(%v0: !kir.type<"kotlin.IntArray">):
    %v1 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.cell %v1 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v3 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>"> attributes {label = "demo.labelled.<anonymous>(kotlin.Int)#1"} {
    ^bb0(%v4: !kir.type<"kotlin.Int">):
      %v5 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function0<kotlin.Unit>"> {
      ^bb0:
        %v6 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
          kir.branch cond {
            %v7 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
            %v8 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v4, %v7) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
            kir.yield %v8 : !kir.type<"kotlin.Boolean">
          } then {
            %v9 = kir.const unit -> !kir.type<"kotlin.Unit">
            kir.return %v9 : !kir.type<"kotlin.Unit"> {target = "demo.labelled.<anonymous>(kotlin.Int)#1"}
          }
        }
    %v10 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v10 : !kir.type<"kotlin.Unit">
      }
      %v11 = kir.call "demo.listOf1(kotlin.Function0<kotlin.Unit>)"(%v5) : (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit">
      %v12 = kir.cell_get %v2 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v13 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v12, %v4) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v2, %v13 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %v14 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v14 : !kir.type<"kotlin.Unit">
    }
    %v15 = kir.call "demo.each(kotlin.IntArray,kotlin.Function1<kotlin.Int, T of demo.each>)"(%v0, %v3) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Unit"]}
    %v16 = kir.cell_get %v2 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    kir.return %v16 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.both(kotlin.IntArray)" (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.String"> attributes {facade = "demo/JumpsKt"} {
  ^bb0(%v0: !kir.type<"kotlin.IntArray">):
    %v1 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>"> attributes {label = "demo.both.<anonymous>(kotlin.Int)#1"} {
    ^bb0(%v2: !kir.type<"kotlin.Int">):
      %v3 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function0<kotlin.Unit>"> {
      ^bb0:
        %v4 = kir.lambda () -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function0<kotlin.Unit>"> {
        ^bb0:
          %v5 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
            kir.branch cond {
              %v6 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
              %v7 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v2, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
              kir.yield %v7 : !kir.type<"kotlin.Boolean">
            } then {
              %v8 = kir.const unit -> !kir.type<"kotlin.Unit">
              kir.return %v8 : !kir.type<"kotlin.Unit"> {target = "demo.both.<anonymous>(kotlin.Int)#1"}
            }
          }
          %v9 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
            kir.branch cond {
              %v10 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
              %v11 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v2, %v10) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
              kir.yield %v11 : !kir.type<"kotlin.Boolean">
            } then {
              %v12 = kir.const "three" -> !kir.type<"kotlin.String">
              kir.return %v12 : !kir.type<"kotlin.String"> {target = "demo.both(kotlin.IntArray)"}
            }
          }
    %v13 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v13 : !kir.type<"kotlin.Unit">
        }
        %v14 = kir.call "demo.listOf1(kotlin.Function0<kotlin.Unit>)"(%v4) : (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit">
    %v15 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v15 : !kir.type<"kotlin.Unit">
      }
      %v16 = kir.call "demo.listOf1(kotlin.Function0<kotlin.Unit>)"(%v3) : (!kir.type<"kotlin.Function0<kotlin.Unit>">) -> !kir.type<"kotlin.Unit">
      %v17 = kir.const "at " -> !kir.type<"kotlin.String">
      %v18 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v17, %v2) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      %v19 = kir.call "kotlin.io.println(kotlin.Any?)"(%v18) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v20 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v20 : !kir.type<"kotlin.Unit">
    }
    %v21 = kir.call "demo.each(kotlin.IntArray,kotlin.Function1<kotlin.Int, T of demo.each>)"(%v0, %v1) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Unit>">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Unit"]}
    %v22 = kir.const "end" -> !kir.type<"kotlin.String">
    kir.return %v22 : !kir.type<"kotlin.String">
  }
  kir.func @"demo.late()" () -> !kir.type<"kotlin.Int"> attributes {facade = "demo/JumpsKt"} {
  ^bb0:
    %v0 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
    ^bb0(%v1: !kir.type<"kotlin.Int">):
      %v2 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
        kir.branch cond {
          %v3 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
          %v4 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v1, %v3) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
          kir.yield %v4 : !kir.type<"kotlin.Boolean">
        } then {
          %v5 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
          kir.return %v5 : !kir.type<"kotlin.Int">
        }
      }
      kir.return %v1 : !kir.type<"kotlin.Int">
    }
    %v6 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v7 = kir.call "kotlin.Function1.invoke(P1 of kotlin.Function1)"(%v0, %v6) : (!kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "INVOKE"}
    %v8 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v9 = kir.call "kotlin.Function1.invoke(P1 of kotlin.Function1)"(%v0, %v8) : (!kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "INVOKE"}
    %v10 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v7, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
    kir.return %v10 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.loops()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/JumpsKt"} {
  ^bb0:
    %v0 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.call "kotlin.ranges.until(kotlin.Int,kotlin.Int)"(%v0, %v1) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange">
    %v3 = kir.call "kotlin.ranges.IntRange.iterator()"(%v2) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v4 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v5 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v3) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v5 : !kir.type<"kotlin.Boolean">
    } body {
      %v6 = kir.call "kotlin.collections.IntIterator.next()"(%v3) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v7 = kir.call "kotlin.io.print(kotlin.Int)"(%v6) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    }
    %v8 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v9 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v10 = kir.call "kotlin.ranges.downTo(kotlin.Int,kotlin.Int)"(%v8, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntProgression">
    %v11 = kir.call "kotlin.ranges.IntProgression.iterator()"(%v10) : (!kir.type<"kotlin.ranges.IntProgression">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v12 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v13 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v11) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v13 : !kir.type<"kotlin.Boolean">
    } body {
      %v14 = kir.call "kotlin.collections.IntIterator.next()"(%v11) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v15 = kir.call "kotlin.io.print(kotlin.Int)"(%v14) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    }
    %v16 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v17 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
    %v18 = kir.call "kotlin.Int.rangeTo(kotlin.Int)"(%v16, %v17) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange"> {origin = "RANGE"}
    %v19 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v20 = kir.call "kotlin.ranges.step(kotlin.ranges.IntProgression,kotlin.Int)"(%v18, %v19) : (!kir.type<"kotlin.ranges.IntRange">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntProgression">
    %v21 = kir.call "kotlin.ranges.IntProgression.iterator()"(%v20) : (!kir.type<"kotlin.ranges.IntProgression">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v22 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v23 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v21) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v23 : !kir.type<"kotlin.Boolean">
    } body {
      %v24 = kir.call "kotlin.collections.IntIterator.next()"(%v21) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v25 = kir.call "kotlin.io.print(kotlin.Int)"(%v24) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    }
    %v26 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
    %v27 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v28 = kir.call "kotlin.ranges.downTo(kotlin.Int,kotlin.Int)"(%v26, %v27) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntProgression">
    %v29 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v30 = kir.call "kotlin.ranges.step(kotlin.ranges.IntProgression,kotlin.Int)"(%v28, %v29) : (!kir.type<"kotlin.ranges.IntProgression">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntProgression">
    %v31 = kir.call "kotlin.ranges.IntProgression.iterator()"(%v30) : (!kir.type<"kotlin.ranges.IntProgression">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v32 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v33 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v31) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v33 : !kir.type<"kotlin.Boolean">
    } body {
      %v34 = kir.call "kotlin.collections.IntIterator.next()"(%v31) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v35 = kir.call "kotlin.io.print(kotlin.Int)"(%v34) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    }
    %v36 = kir.call "kotlin.io.println()"() : () -> !kir.type<"kotlin.Unit">
    %v37 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v38 = kir.cell %v37 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v39 = kir.const 2147483647 : i32 -> !kir.type<"kotlin.Int">
    %v40 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v41 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v39, %v40) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
    %v42 = kir.const 2147483647 : i32 -> !kir.type<"kotlin.Int">
    %v43 = kir.call "kotlin.Int.rangeTo(kotlin.Int)"(%v41, %v42) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange"> {origin = "RANGE"}
    %v44 = kir.call "kotlin.ranges.IntRange.iterator()"(%v43) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v45 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v46 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v44) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v46 : !kir.type<"kotlin.Boolean">
    } body {
      %v47 = kir.call "kotlin.collections.IntIterator.next()"(%v44) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v48 = kir.cell_get %v38 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v49 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v50 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v48, %v49) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v38, %v50 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    }
    %v51 = kir.const -2147483648 : i32 -> !kir.type<"kotlin.Int">
    %v52 = kir.const -2147483648 : i32 -> !kir.type<"kotlin.Int">
    %v53 = kir.call "kotlin.ranges.until(kotlin.Int,kotlin.Int)"(%v51, %v52) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange">
    %v54 = kir.call "kotlin.ranges.IntRange.iterator()"(%v53) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v55 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v56 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v54) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v56 : !kir.type<"kotlin.Boolean">
    } body {
      %v57 = kir.call "kotlin.collections.IntIterator.next()"(%v54) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v58 = kir.cell_get %v38 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v59 = kir.const 100 : i32 -> !kir.type<"kotlin.Int">
      %v60 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v58, %v59) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v38, %v60 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    }
    %v61 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v62 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v63 = kir.call "kotlin.ranges.until(kotlin.Int,kotlin.Int)"(%v61, %v62) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange">
    %v64 = kir.call "kotlin.ranges.IntRange.iterator()"(%v63) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v65 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v66 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v64) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v66 : !kir.type<"kotlin.Boolean">
    } body {
      %v67 = kir.call "kotlin.collections.IntIterator.next()"(%v64) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v68 = kir.cell_get %v38 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v69 = kir.const 1000 : i32 -> !kir.type<"kotlin.Int">
      %v70 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v68, %v69) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v38, %v70 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    }
    %v71 = kir.const -2147483648 : i32 -> !kir.type<"kotlin.Int">
    %v72 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v73 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v71, %v72) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
    %v74 = kir.const -2147483648 : i32 -> !kir.type<"kotlin.Int">
    %v75 = kir.call "kotlin.ranges.downTo(kotlin.Int,kotlin.Int)"(%v73, %v74) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntProgression">
    %v76 = kir.call "kotlin.ranges.IntProgression.iterator()"(%v75) : (!kir.type<"kotlin.ranges.IntProgression">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v77 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v78 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v76) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v78 : !kir.type<"kotlin.Boolean">
    } body {
      %v79 = kir.call "kotlin.collections.IntIterator.next()"(%v76) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v80 = kir.cell_get %v38 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v81 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
      %v82 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v80, %v81) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v38, %v82 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    }
    %v83 = kir.cell_get %v38 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v84 = kir.call "kotlin.io.println(kotlin.Int)"(%v83) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v85 = kir.const 1 : i8 -> !kir.type<"kotlin.Byte">
    %v86 = kir.const -2 : i8 -> !kir.type<"kotlin.Byte">
    %v87 = kir.vararg %v85, %v86 : !kir.type<"kotlin.Byte">, !kir.type<"kotlin.Byte"> -> !kir.type<"kotlin.ByteArray">
    %v88 = kir.call "kotlin.byteArrayOf(kotlin.ByteArray)"(%v87) : (!kir.type<"kotlin.ByteArray">) -> !kir.type<"kotlin.ByteArray">
    %v89 = kir.call "kotlin.ByteArray.iterator()"(%v88) : (!kir.type<"kotlin.ByteArray">) -> !kir.type<"kotlin.collections.ByteIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v90 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v91 = kir.call "kotlin.collections.ByteIterator.hasNext()"(%v89) : (!kir.type<"kotlin.collections.ByteIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v91 : !kir.type<"kotlin.Boolean">
    } body {
      %v92 = kir.call "kotlin.collections.ByteIterator.next()"(%v89) : (!kir.type<"kotlin.collections.ByteIterator">) -> !kir.type<"kotlin.Byte"> {origin = "FOR_LOOP_NEXT"}
      %v93 = kir.call "kotlin.Byte.toInt()"(%v92) : (!kir.type<"kotlin.Byte">) -> !kir.type<"kotlin.Int">
      %v94 = kir.call "kotlin.io.print(kotlin.Int)"(%v93) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    }
    %v95 = kir.const 97 : i32 -> !kir.type<"kotlin.Char">
    %v96 = kir.const 98 : i32 -> !kir.type<"kotlin.Char">
    %v97 = kir.vararg %v95, %v96 : !kir.type<"kotlin.Char">, !kir.type<"kotlin.Char"> -> !kir.type<"kotlin.CharArray">
    %v98 = kir.call "kotlin.charArrayOf(kotlin.CharArray)"(%v97) : (!kir.type<"kotlin.CharArray">) -> !kir.type<"kotlin.CharArray">
    %v99 = kir.call "kotlin.CharArray.iterator()"(%v98) : (!kir.type<"kotlin.CharArray">) -> !kir.type<"kotlin.collections.CharIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v100 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v101 = kir.call "kotlin.collections.CharIterator.hasNext()"(%v99) : (!kir.type<"kotlin.collections.CharIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v101 : !kir.type<"kotlin.Boolean">
    } body {
      %v102 = kir.call "kotlin.collections.CharIterator.next()"(%v99) : (!kir.type<"kotlin.collections.CharIterator">) -> !kir.type<"kotlin.Char"> {origin = "FOR_LOOP_NEXT"}
      %v103 = kir.call "kotlin.io.print(kotlin.Char)"(%v102) : (!kir.type<"kotlin.Char">) -> !kir.type<"kotlin.Unit">
    }
    %v104 = kir.const 1 : i64 -> !kir.type<"kotlin.Long">
    %v105 = kir.const 40 : i32 -> !kir.type<"kotlin.Int">
    %v106 = kir.call "kotlin.Long.shl(kotlin.Int)"(%v104, %v105) : (!kir.type<"kotlin.Long">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Long">
    %v107 = kir.vararg %v106 : !kir.type<"kotlin.Long"> -> !kir.type<"kotlin.LongArray">
    %v108 = kir.call "kotlin.longArrayOf(kotlin.LongArray)"(%v107) : (!kir.type<"kotlin.LongArray">) -> !kir.type<"kotlin.LongArray">
    %v109 = kir.call "kotlin.LongArray.iterator()"(%v108) : (!kir.type<"kotlin.LongArray">) -> !kir.type<"kotlin.collections.LongIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v110 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v111 = kir.call "kotlin.collections.LongIterator.hasNext()"(%v109) : (!kir.type<"kotlin.collections.LongIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v111 : !kir.type<"kotlin.Boolean">
    } body {
      %v112 = kir.call "kotlin.collections.LongIterator.next()"(%v109) : (!kir.type<"kotlin.collections.LongIterator">) -> !kir.type<"kotlin.Long"> {origin = "FOR_LOOP_NEXT"}
      %v113 = kir.call "kotlin.io.print(kotlin.Long)"(%v112) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Unit">
    }
    %v114 = kir.const "x" -> !kir.type<"kotlin.String">
    %v115 = kir.const "y" -> !kir.type<"kotlin.String">
    %v116 = kir.vararg %v114, %v115 : !kir.type<"kotlin.String">, !kir.type<"kotlin.String"> -> !kir.type<"kotlin.Array<out kotlin.String>">
    %v117 = kir.call "kotlin.arrayOf(kotlin.Array<out T of kotlin.arrayOf>)"(%v116) : (!kir.type<"kotlin.Array<out kotlin.String>">) -> !kir.type<"kotlin.Array<kotlin.String>"> {type_args = ["kotlin.String"]}
    %v118 = kir.call "kotlin.Array.iterator()"(%v117) : (!kir.type<"kotlin.Array<kotlin.String>">) -> !kir.type<"kotlin.collections.Iterator<kotlin.String>"> {origin = "FOR_LOOP_ITERATOR"}
    %v119 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v120 = kir.call "kotlin.collections.Iterator.hasNext()"(%v118) : (!kir.type<"kotlin.collections.Iterator<kotlin.String>">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v120 : !kir.type<"kotlin.Boolean">
    } body {
      %v121 = kir.call "kotlin.collections.Iterator.next()"(%v118) : (!kir.type<"kotlin.collections.Iterator<kotlin.String>">) -> !kir.type<"kotlin.String"> {origin = "FOR_LOOP_NEXT"}
      %v122 = kir.call "kotlin.io.print(kotlin.Any?)"(%v121) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    }
    %v123 = kir.const true -> !kir.type<"kotlin.Boolean">
    %v124 = kir.vararg %v123 : !kir.type<"kotlin.Boolean"> -> !kir.type<"kotlin.BooleanArray">
    %v125 = kir.call "kotlin.booleanArrayOf(kotlin.BooleanArray)"(%v124) : (!kir.type<"kotlin.BooleanArray">) -> !kir.type<"kotlin.BooleanArray">
    %v126 = kir.call "kotlin.BooleanArray.iterator()"(%v125) : (!kir.type<"kotlin.BooleanArray">) -> !kir.type<"kotlin.collections.BooleanIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v127 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v128 = kir.call "kotlin.collections.BooleanIterator.hasNext()"(%v126) : (!kir.type<"kotlin.collections.BooleanIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v128 : !kir.type<"kotlin.Boolean">
    } body {
      %v129 = kir.call "kotlin.collections.BooleanIterator.next()"(%v126) : (!kir.type<"kotlin.collections.BooleanIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_NEXT"}
      %v130 = kir.call "kotlin.io.print(kotlin.Boolean)"(%v129) : (!kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.Unit">
    }
    %v131 = kir.call "kotlin.io.println()"() : () -> !kir.type<"kotlin.Unit">
    %v132 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v133 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v134 = kir.call "kotlin.Int.rangeTo(kotlin.Int)"(%v132, %v133) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange"> {origin = "RANGE"}
    %v135 = kir.call "kotlin.ranges.IntRange.iterator()"(%v134) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v136 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v137 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v135) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v137 : !kir.type<"kotlin.Boolean">
    } body {
      %v138 = kir.call "kotlin.collections.IntIterator.next()"(%v135) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v139 = kir.call "kotlin.ranges.IntRange.iterator()"(%v134) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
      %v140 = kir.while : !kir.type<"kotlin.Unit"> cond {
        %v141 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v139) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
        kir.yield %v141 : !kir.type<"kotlin.Boolean">
      } body {
        %v142 = kir.call "kotlin.collections.IntIterator.next()"(%v139) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
        %v143 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
          kir.branch cond {
            %v144 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
            %v145 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v142, %v144) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
            kir.yield %v145 : !kir.type<"kotlin.Boolean">
          } then {
            kir.continue
          }
          kir.branch cond {
            %v146 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
            %v147 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v138, %v146) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
            kir.yield %v147 : !kir.type<"kotlin.Boolean">
          } then {
            kir.break
          }
          kir.branch cond {
            %v148 = kir.const true -> !kir.type<"kotlin.Boolean">
            kir.yield %v148 : !kir.type<"kotlin.Boolean">
          } then {
            %v149 = kir.call "kotlin.Int.times(kotlin.Int)"(%v138, %v142) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
            %v150 = kir.call "kotlin.io.print(kotlin.Int)"(%v149) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
            kir.yield %v150 : !kir.type<"kotlin.Unit">
          }
        }
      }
    }
    %v151 = kir.call "kotlin.ranges.IntRange.<get-first>()"(%v134) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v152 = kir.call "kotlin.ranges.IntRange.<get-last>()"(%v134) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v153 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v151, %v152) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
    %v154 = kir.call "kotlin.io.println(kotlin.Int)"(%v153) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v155 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v156 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v157 = kir.const 6 : i32 -> !kir.type<"kotlin.Int">
    %v158 = kir.vararg %v155, %v156, %v157 : !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.IntArray">
    %v159 = kir.call "kotlin.intArrayOf(kotlin.IntArray)"(%v158) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.IntArray">
    %v160 = kir.call "kotlin.collections.<get-indices>(kotlin.IntArray)"(%v159) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.ranges.IntRange"> {origin = "GET_PROPERTY"}
    %v161 = kir.call "kotlin.ranges.IntRange.iterator()"(%v160) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v162 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v163 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v161) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v163 : !kir.type<"kotlin.Boolean">
    } body {
      %v164 = kir.call "kotlin.collections.IntIterator.next()"(%v161) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v165 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v159, %v164) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v166 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v165, %v164) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v167 = kir.call "kotlin.io.print(kotlin.Int)"(%v166) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    }
    %v168 = kir.call "kotlin.io.println()"() : () -> !kir.type<"kotlin.Unit">
    %v169 = kir.call "kotlin.ranges.IntRange.iterator()"(%v134) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator">
    %v170 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v171 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v169) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean">
      kir.yield %v171 : !kir.type<"kotlin.Boolean">
    } body {
      %v172 = kir.call "kotlin.collections.IntIterator.next()"(%v169) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int">
      %v173 = kir.call "kotlin.io.print(kotlin.Int)"(%v172) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    }
    %v174 = kir.call "kotlin.io.println()"() : () -> !kir.type<"kotlin.Unit">
    %v175 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v175 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/JumpsKt"} {
  ^bb0:
    %v0 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v1 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v2 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v3 = kir.vararg %v0, %v1, %v2 : !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.IntArray">
    %v4 = kir.call "kotlin.intArrayOf(kotlin.IntArray)"(%v3) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.IntArray">
    %v5 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v6 = kir.call "demo.find(kotlin.IntArray,kotlin.Int)"(%v4, %v5) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v7 = kir.call "kotlin.io.println(kotlin.Int)"(%v6) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v8 = kir.const 9 : i32 -> !kir.type<"kotlin.Int">
    %v9 = kir.call "demo.find(kotlin.IntArray,kotlin.Int)"(%v4, %v8) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v10 = kir.call "kotlin.io.println(kotlin.Int)"(%v9) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v11 = kir.const unit -> !kir.type<"kotlin.Nothing?">
    %v12 = kir.call "demo.early(kotlin.String?)"(%v11) : (!kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.String">
    %v13 = kir.call "kotlin.io.println(kotlin.Any?)"(%v12) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v14 = kir.const "ab" -> !kir.type<"kotlin.String">
    %v15 = kir.call "demo.early(kotlin.String?)"(%v14) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.String">
    %v16 = kir.call "kotlin.io.println(kotlin.Any?)"(%v15) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v17 = kir.const "abcd" -> !kir.type<"kotlin.String">
    %v18 = kir.call "demo.early(kotlin.String?)"(%v17) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.String">
    %v19 = kir.call "kotlin.io.println(kotlin.Any?)"(%v18) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v20 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v21 = kir.call "demo.unit(kotlin.Int)"(%v20) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v22 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v23 = kir.call "demo.unit(kotlin.Int)"(%v22) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v24 = kir.call "demo.caught()"() : () -> !kir.type<"kotlin.Int">
    %v25 = kir.call "kotlin.io.println(kotlin.Int)"(%v24) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v26 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v27 = kir.call "demo.deep(kotlin.Int)"(%v26) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v28 = kir.call "kotlin.io.println(kotlin.Int)"(%v27) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v29 = kir.call "demo.labelled(kotlin.IntArray)"(%v4) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.Int">
    %v30 = kir.call "kotlin.io.println(kotlin.Int)"(%v29) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v31 = kir.call "demo.both(kotlin.IntArray)"(%v4) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.String">
    %v32 = kir.call "kotlin.io.println(kotlin.Any?)"(%v31) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v33 = kir.call "demo.late()"() : () -> !kir.type<"kotlin.Int">
    %v34 = kir.call "kotlin.io.println(kotlin.Int)"(%v33) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v35 = kir.call "demo.loops()"() : () -> !kir.type<"kotlin.Unit">
    %v36 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v36 : !kir.type<"kotlin.Unit">
  }
}

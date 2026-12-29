// RUN: mlnix-opt %s --kir-to-std="drop-kept=true" | mlir-opt --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts | mlir-runner -O2 -e main -entry-point-result=void | FileCheck %s --check-prefix=OUT

// Suspend lambdas as values, and what a coroutine that has suspended is resumed with: a value, or a failure, which it
// throws where it waited and hands to its completion when it does not catch it.  A receiver and an argument of a suspend
// lambda, a suspend member called through its interface that suspends in one class and not in another, and the context of a
// continuation.  A Kotlin program as TrikeShed's kir plugin imports it; the OUT lines are the JVM's.
//
//   package demo
//   import kotlin.coroutines.*
//   class Seat(val name: String) : AbstractCoroutineContextElement(Key) { companion object Key : CoroutineContext.Key<Seat> }
//   class End(override val context: CoroutineContext) : Continuation<Int> {
//       override fun resumeWith(result: Result<Int>) {
//           val e = result.exceptionOrNull()
//           if (e == null) println("end " + result.getOrThrow()) else println("failed " + e.message + (e is IllegalStateException) + (e is IllegalArgumentException))
//       }
//   }
//   var waiting: Continuation<Int>? = null
//   suspend fun ask(): Int = suspendCoroutine { c -> waiting = c; println("context " + (c.context[Seat]!!.name)) }
//   suspend fun guarded(): Int = try { ask() } catch (e: IllegalStateException) { println("caught " + e.message); -1 } finally { println("finally") }
//   suspend fun twice(block: suspend Seat.(Int) -> Int): Int { val s = coroutineContext[Seat]!!; return s.block(1) + s.block(2) }
//   fun begin(name: String, block: suspend () -> Int) { block.startCoroutine(End(Seat(name))); println("began " + name) }
//   interface Source { suspend fun next(): Int }
//   class Asks : Source { override suspend fun next(): Int = ask() }
//   class Fixed(val n: Int) : Source { override suspend fun next(): Int = n }
//   suspend fun sum(a: Source, b: Source): Int = a.next() + b.next()
//   fun main() {
//       begin("a") { ask() + 1 }
//       waiting!!.resume(6)
//       begin("b") { ask() }
//       waiting!!.resumeWithException(IllegalStateException("late"))
//       begin("c") { guarded() * 2 }
//       waiting!!.resumeWithException(IllegalStateException("inside"))
//       begin("d") { throw IllegalArgumentException("early") }
//       begin("e") { twice { n -> name.length + n + ask() } }
//       waiting!!.resume(10)
//       waiting!!.resumeWith(Result.success(20))
//       begin("f") { sum(Fixed(3), Asks()) }
//       waiting!!.resume(4)
//       val block: suspend End.() -> Int = { println(context[Seat]!!.name); 5 }
//       val end = End(Seat("g"))
//       block.startCoroutine(end, end)
//   }
//
// OUT: context a
// OUT-NEXT: began a
// OUT-NEXT: end 7
// OUT-NEXT: context b
// OUT-NEXT: began b
// OUT-NEXT: failed latetruefalse
// OUT-NEXT: context c
// OUT-NEXT: began c
// OUT-NEXT: caught inside
// OUT-NEXT: finally
// OUT-NEXT: end -2
// OUT-NEXT: failed earlyfalsetrue
// OUT-NEXT: began d
// OUT-NEXT: context e
// OUT-NEXT: began e
// OUT-NEXT: context e
// OUT-NEXT: end 35
// OUT-NEXT: context f
// OUT-NEXT: began f
// OUT-NEXT: end 7
// OUT-NEXT: g
// OUT-NEXT: end 5
module {
  kir.class @"demo.Seat" ["kotlin.coroutines.AbstractCoroutineContextElement"] {
  kir.func @"demo.Seat.<init>(kotlin.String)" (!kir.type<"demo.Seat">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Seat">, %v1: !kir.type<"kotlin.String">):
    %v2 = kir.object "demo.Seat.Key" : !kir.type<"demo.Seat.Key">
    %v3 = kir.call "kotlin.coroutines.AbstractCoroutineContextElement.<init>(kotlin.coroutines.CoroutineContext.Key<*>)"(%v0, %v2) : (!kir.type<"demo.Seat">, !kir.type<"demo.Seat.Key">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Seat.name" %v0, %v1 : !kir.type<"demo.Seat">, !kir.type<"kotlin.String">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v5 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v5 : !kir.type<"kotlin.Unit">
  }
    kir.field "name" : !kir.type<"kotlin.String"> {final}
  kir.func @"demo.Seat.<get-name>()" (!kir.type<"demo.Seat">) -> !kir.type<"kotlin.String"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Seat">):
    %v1 = kir.get_field "demo.Seat.name" %v0 : !kir.type<"demo.Seat"> -> !kir.type<"kotlin.String">
    kir.return %v1 : !kir.type<"kotlin.String">
  }
  kir.class @"demo.Seat.Key" ["kotlin.coroutines.CoroutineContext.Key<demo.Seat>"] {
  kir.func @"demo.Seat.Key.<init>()" (!kir.type<"demo.Seat.Key">) -> !kir.type<"kotlin.Unit"> attributes {access = "private"} {
  ^bb0(%v0: !kir.type<"demo.Seat.Key">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Seat.Key">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  } {kind = "OBJECT", companion}
  } {kind = "CLASS", superclass = "kotlin.coroutines.AbstractCoroutineContextElement"}
  kir.class @"demo.End" ["kotlin.coroutines.Continuation<kotlin.Int>"] {
  kir.func @"demo.End.<init>(kotlin.coroutines.CoroutineContext)" (!kir.type<"demo.End">, !kir.type<"kotlin.coroutines.CoroutineContext">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.End">, %v1: !kir.type<"kotlin.coroutines.CoroutineContext">):
    %v2 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.End">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.End.context" %v0, %v1 : !kir.type<"demo.End">, !kir.type<"kotlin.coroutines.CoroutineContext">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v4 : !kir.type<"kotlin.Unit">
  }
    kir.field "context" : !kir.type<"kotlin.coroutines.CoroutineContext"> {final}
  kir.func @"demo.End.<get-context>()" (!kir.type<"demo.End">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> attributes {default_accessor, open, overrides = ["kotlin.coroutines.Continuation.<get-context>()"]} {
  ^bb0(%v0: !kir.type<"demo.End">):
    %v1 = kir.get_field "demo.End.context" %v0 : !kir.type<"demo.End"> -> !kir.type<"kotlin.coroutines.CoroutineContext">
    kir.return %v1 : !kir.type<"kotlin.coroutines.CoroutineContext">
  }
  kir.func @"demo.End.resumeWith(kotlin.Result<kotlin.Int>)" (!kir.type<"demo.End">, !kir.type<"kotlin.Result<kotlin.Int>">) -> !kir.type<"kotlin.Unit"> attributes {open, overrides = ["kotlin.coroutines.Continuation.resumeWith(kotlin.Result<T of kotlin.coroutines.Continuation>)"]} {
  ^bb0(%v0: !kir.type<"demo.End">, %v1: !kir.type<"kotlin.Result<kotlin.Int>">):
    %v2 = kir.call "kotlin.Result.exceptionOrNull()"(%v1) : (!kir.type<"kotlin.Result<kotlin.Int>">) -> !kir.type<"kotlin.Throwable?">
    %v3 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v4 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v5 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v2, %v4) : (!kir.type<"kotlin.Throwable?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v5 : !kir.type<"kotlin.Boolean">
      } then {
        %v6 = kir.const "end " -> !kir.type<"kotlin.String">
        %v7 = kir.call "kotlin.getOrThrow(kotlin.Result<T of kotlin.getOrThrow>)"(%v1) : (!kir.type<"kotlin.Result<kotlin.Int>">) -> !kir.type<"kotlin.Int"> {type_args = ["kotlin.Int"]}
        %v8 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v6, %v7) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        %v9 = kir.call "kotlin.io.println(kotlin.Any?)"(%v8) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
        kir.yield %v9 : !kir.type<"kotlin.Unit">
      }
      kir.branch cond {
        %v10 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v10 : !kir.type<"kotlin.Boolean">
      } then {
        %v11 = kir.const "failed " -> !kir.type<"kotlin.String">
        %v12 = kir.type_op "IMPLICIT_CAST" %v2 : !kir.type<"kotlin.Throwable?"> to "kotlin.Throwable" -> !kir.type<"kotlin.Throwable">
        %v13 = kir.call "kotlin.Throwable.<get-message>()"(%v12) : (!kir.type<"kotlin.Throwable">) -> !kir.type<"kotlin.String?"> {origin = "GET_PROPERTY"}
        %v14 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v11, %v13) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String?">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        %v15 = kir.type_op "IMPLICIT_CAST" %v2 : !kir.type<"kotlin.Throwable?"> to "kotlin.Throwable" -> !kir.type<"kotlin.Throwable">
        %v16 = kir.type_op "INSTANCEOF" %v15 : !kir.type<"kotlin.Throwable"> to "java.lang.IllegalStateException" -> !kir.type<"kotlin.Boolean">
        %v17 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v14, %v16) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        %v18 = kir.type_op "IMPLICIT_CAST" %v2 : !kir.type<"kotlin.Throwable?"> to "kotlin.Throwable" -> !kir.type<"kotlin.Throwable">
        %v19 = kir.type_op "INSTANCEOF" %v18 : !kir.type<"kotlin.Throwable"> to "java.lang.IllegalArgumentException" -> !kir.type<"kotlin.Boolean">
        %v20 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v17, %v19) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.Boolean">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        %v21 = kir.call "kotlin.io.println(kotlin.Any?)"(%v20) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
        kir.yield %v21 : !kir.type<"kotlin.Unit">
      }
    }
    %v22 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v22 : !kir.type<"kotlin.Unit">
  }
  } {kind = "CLASS"}
  kir.func @"demo.<get-waiting>()" () -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?"> attributes {facade = "demo/CoKt", default_accessor} {
  ^bb0:
    %v0 = kir.get_static "demo.waiting" : !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">
    kir.return %v0 : !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">
  }
  kir.func @"demo.<set-waiting>(kotlin.coroutines.Continuation<kotlin.Int>?)" (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">) -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/CoKt", default_accessor} {
  ^bb0(%v0: !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">):
    kir.set_static "demo.waiting" %v0 : !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">
    %v1 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v2 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.ask()" () -> !kir.type<"kotlin.Int"> attributes {suspend, facade = "demo/CoKt"} {
  ^bb0:
    %v0 = kir.lambda (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">) -> !kir.type<"kotlin.Unit"> as !kir.type<"kotlin.Function1<kotlin.coroutines.Continuation<kotlin.Int>, kotlin.Unit>"> {
    ^bb0(%v1: !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">):
      %v2 = kir.call "demo.<set-waiting>(kotlin.coroutines.Continuation<kotlin.Int>?)"(%v1) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
      %v3 = kir.const "context " -> !kir.type<"kotlin.String">
      %v4 = kir.call "kotlin.coroutines.Continuation.<get-context>()"(%v1) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> {origin = "GET_PROPERTY"}
      %v5 = kir.object "demo.Seat.Key" : !kir.type<"demo.Seat.Key">
      %v6 = kir.call "kotlin.coroutines.CoroutineContext.get(kotlin.coroutines.CoroutineContext.Key<E of kotlin.coroutines.CoroutineContext.get>)"(%v4, %v5) : (!kir.type<"kotlin.coroutines.CoroutineContext">, !kir.type<"demo.Seat.Key">) -> !kir.type<"demo.Seat?"> {origin = "GET_ARRAY_ELEMENT", type_args = ["demo.Seat"]}
      %v7 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v6) : (!kir.type<"demo.Seat?">) -> !kir.type<"demo.Seat"> {origin = "EXCLEXCL", type_args = ["demo.Seat"]}
      %v8 = kir.call "demo.Seat.<get-name>()"(%v7) : (!kir.type<"demo.Seat">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
      %v9 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v3, %v8) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
      %v10 = kir.call "kotlin.io.println(kotlin.Any?)"(%v9) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v11 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v11 : !kir.type<"kotlin.Unit">
    }
    %v12 = kir.call "kotlin.coroutines.suspendCoroutine(kotlin.Function1<kotlin.coroutines.Continuation<T of kotlin.coroutines.suspendCoroutine>, kotlin.Unit>)"(%v0) : (!kir.type<"kotlin.Function1<kotlin.coroutines.Continuation<kotlin.Int>, kotlin.Unit>">) -> !kir.type<"kotlin.Int"> {suspend, type_args = ["kotlin.Int"]}
    kir.return %v12 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.guarded()" () -> !kir.type<"kotlin.Int"> attributes {suspend, facade = "demo/CoKt"} {
  ^bb0:
    %v0 = kir.try : !kir.type<"kotlin.Int"> {
      %v1 = kir.call "demo.ask()"() : () -> !kir.type<"kotlin.Int"> {suspend}
      kir.yield %v1 : !kir.type<"kotlin.Int">
    } {
      kir.catch "java.lang.IllegalStateException" {
        %v2 = kir.catch_param : !kir.type<"java.lang.IllegalStateException">
        %v3 = kir.const "caught " -> !kir.type<"kotlin.String">
        %v4 = kir.call "java.lang.IllegalStateException.<get-message>()"(%v2) : (!kir.type<"java.lang.IllegalStateException">) -> !kir.type<"kotlin.String?"> {origin = "GET_PROPERTY"}
        %v5 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v3, %v4) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String?">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
        %v6 = kir.call "kotlin.io.println(kotlin.Any?)"(%v5) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
        %v7 = kir.const -1 : i32 -> !kir.type<"kotlin.Int">
        kir.yield %v7 : !kir.type<"kotlin.Int">
      }
    }
    {
      %v8 = kir.const "finally" -> !kir.type<"kotlin.String">
      %v9 = kir.call "kotlin.io.println(kotlin.Any?)"(%v8) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
      kir.yield %v9 : !kir.type<"kotlin.Unit">
    }
    kir.return %v0 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.twice(@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction2<demo.Seat, kotlin.Int, kotlin.Int>)" (!kir.type<"@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction2<demo.Seat, kotlin.Int, kotlin.Int>">) -> !kir.type<"kotlin.Int"> attributes {suspend, facade = "demo/CoKt"} {
  ^bb0(%v0: !kir.type<"@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction2<demo.Seat, kotlin.Int, kotlin.Int>">):
    %v1 = kir.call "kotlin.coroutines.<get-coroutineContext>()"() : () -> !kir.type<"kotlin.coroutines.CoroutineContext"> {origin = "GET_PROPERTY"}
    %v2 = kir.object "demo.Seat.Key" : !kir.type<"demo.Seat.Key">
    %v3 = kir.call "kotlin.coroutines.CoroutineContext.get(kotlin.coroutines.CoroutineContext.Key<E of kotlin.coroutines.CoroutineContext.get>)"(%v1, %v2) : (!kir.type<"kotlin.coroutines.CoroutineContext">, !kir.type<"demo.Seat.Key">) -> !kir.type<"demo.Seat?"> {origin = "GET_ARRAY_ELEMENT", type_args = ["demo.Seat"]}
    %v4 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v3) : (!kir.type<"demo.Seat?">) -> !kir.type<"demo.Seat"> {origin = "EXCLEXCL", type_args = ["demo.Seat"]}
    %v5 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v6 = kir.call "kotlin.coroutines.SuspendFunction2.invoke(P1 of kotlin.coroutines.SuspendFunction2,P2 of kotlin.coroutines.SuspendFunction2)"(%v0, %v4, %v5) : (!kir.type<"@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction2<demo.Seat, kotlin.Int, kotlin.Int>">, !kir.type<"demo.Seat">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {suspend}
    %v7 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v8 = kir.call "kotlin.coroutines.SuspendFunction2.invoke(P1 of kotlin.coroutines.SuspendFunction2,P2 of kotlin.coroutines.SuspendFunction2)"(%v0, %v4, %v7) : (!kir.type<"@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction2<demo.Seat, kotlin.Int, kotlin.Int>">, !kir.type<"demo.Seat">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {suspend}
    %v9 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v6, %v8) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
    kir.return %v9 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.begin(kotlin.String,kotlin.coroutines.SuspendFunction0<kotlin.Int>)" (!kir.type<"kotlin.String">, !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>">) -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/CoKt"} {
  ^bb0(%v0: !kir.type<"kotlin.String">, %v1: !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>">):
    %v2 = kir.call "demo.Seat.<init>(kotlin.String)"(%v0) : (!kir.type<"kotlin.String">) -> !kir.type<"demo.Seat">
    %v3 = kir.call "demo.End.<init>(kotlin.coroutines.CoroutineContext)"(%v2) : (!kir.type<"demo.Seat">) -> !kir.type<"demo.End">
    %v4 = kir.call "kotlin.coroutines.startCoroutine(kotlin.coroutines.SuspendFunction0<T of kotlin.coroutines.startCoroutine>,kotlin.coroutines.Continuation<T of kotlin.coroutines.startCoroutine>)"(%v1, %v3) : (!kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>">, !kir.type<"demo.End">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Int"]}
    %v5 = kir.const "began " -> !kir.type<"kotlin.String">
    %v6 = kir.call "kotlin.String.plus(kotlin.Any?)"(%v5, %v0) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.String">) -> !kir.type<"kotlin.String"> {origin = "PLUS"}
    %v7 = kir.call "kotlin.io.println(kotlin.Any?)"(%v6) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
    %v8 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v8 : !kir.type<"kotlin.Unit">
  }
  kir.class @"demo.Source" ["kotlin.Any"] {
  kir.func @"demo.Source.next()" (!kir.type<"demo.Source">) -> !kir.type<"kotlin.Int"> attributes {abstract, suspend} {
  }
  } {kind = "INTERFACE", superclass = "kotlin.Any", abstract}
  kir.class @"demo.Asks" ["demo.Source"] {
  kir.func @"demo.Asks.<init>()" (!kir.type<"demo.Asks">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Asks">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Asks">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  kir.func @"demo.Asks.next()" (!kir.type<"demo.Asks">) -> !kir.type<"kotlin.Int"> attributes {suspend, open, overrides = ["demo.Source.next()"]} {
  ^bb0(%v0: !kir.type<"demo.Asks">):
    %v1 = kir.call "demo.ask()"() : () -> !kir.type<"kotlin.Int"> {suspend}
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  } {kind = "CLASS"}
  kir.class @"demo.Fixed" ["demo.Source"] {
  kir.func @"demo.Fixed.<init>(kotlin.Int)" (!kir.type<"demo.Fixed">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"demo.Fixed">, %v1: !kir.type<"kotlin.Int">):
    %v2 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"demo.Fixed">) -> !kir.type<"kotlin.Unit">
    kir.set_field "demo.Fixed.n" %v0, %v1 : !kir.type<"demo.Fixed">, !kir.type<"kotlin.Int">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v4 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v4 : !kir.type<"kotlin.Unit">
  }
    kir.field "n" : !kir.type<"kotlin.Int"> {final}
  kir.func @"demo.Fixed.<get-n>()" (!kir.type<"demo.Fixed">) -> !kir.type<"kotlin.Int"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"demo.Fixed">):
    %v1 = kir.get_field "demo.Fixed.n" %v0 : !kir.type<"demo.Fixed"> -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.Fixed.next()" (!kir.type<"demo.Fixed">) -> !kir.type<"kotlin.Int"> attributes {suspend, open, overrides = ["demo.Source.next()"]} {
  ^bb0(%v0: !kir.type<"demo.Fixed">):
    %v1 = kir.call "demo.Fixed.<get-n>()"(%v0) : (!kir.type<"demo.Fixed">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  } {kind = "CLASS"}
  kir.func @"demo.sum(demo.Source,demo.Source)" (!kir.type<"demo.Source">, !kir.type<"demo.Source">) -> !kir.type<"kotlin.Int"> attributes {suspend, facade = "demo/CoKt"} {
  ^bb0(%v0: !kir.type<"demo.Source">, %v1: !kir.type<"demo.Source">):
    %v2 = kir.call "demo.Source.next()"(%v0) : (!kir.type<"demo.Source">) -> !kir.type<"kotlin.Int"> {suspend}
    %v3 = kir.call "demo.Source.next()"(%v1) : (!kir.type<"demo.Source">) -> !kir.type<"kotlin.Int"> {suspend}
    %v4 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v2, %v3) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
    kir.return %v4 : !kir.type<"kotlin.Int">
  }
  kir.func @"demo.main()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/CoKt"} {
  ^bb0:
    %v0 = kir.const "a" -> !kir.type<"kotlin.String">
    %v1 = kir.lambda () -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>"> {
    ^bb0:
      %v2 = kir.call "demo.ask()"() : () -> !kir.type<"kotlin.Int"> {suspend}
      %v3 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v4 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v2, %v3) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      kir.return %v4 : !kir.type<"kotlin.Int">
    }
    %v5 = kir.call "demo.begin(kotlin.String,kotlin.coroutines.SuspendFunction0<kotlin.Int>)"(%v0, %v1) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>">) -> !kir.type<"kotlin.Unit">
    %v6 = kir.call "demo.<get-waiting>()"() : () -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?"> {origin = "GET_PROPERTY"}
    %v7 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v6) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>"> {origin = "EXCLEXCL", type_args = ["kotlin.coroutines.Continuation<kotlin.Int>"]}
    %v8 = kir.const 6 : i32 -> !kir.type<"kotlin.Int">
    %v9 = kir.call "kotlin.coroutines.resume(kotlin.coroutines.Continuation<T of kotlin.coroutines.resume>,T of kotlin.coroutines.resume)"(%v7, %v8) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Int"]}
    %v10 = kir.const "b" -> !kir.type<"kotlin.String">
    %v11 = kir.lambda () -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>"> {
    ^bb0:
      %v12 = kir.call "demo.ask()"() : () -> !kir.type<"kotlin.Int"> {suspend}
      kir.return %v12 : !kir.type<"kotlin.Int">
    }
    %v13 = kir.call "demo.begin(kotlin.String,kotlin.coroutines.SuspendFunction0<kotlin.Int>)"(%v10, %v11) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>">) -> !kir.type<"kotlin.Unit">
    %v14 = kir.call "demo.<get-waiting>()"() : () -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?"> {origin = "GET_PROPERTY"}
    %v15 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v14) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>"> {origin = "EXCLEXCL", type_args = ["kotlin.coroutines.Continuation<kotlin.Int>"]}
    %v16 = kir.const "late" -> !kir.type<"kotlin.String">
    %v17 = kir.call "java.lang.IllegalStateException.<init>(@[FlexibleNullability] kotlin.String?)"(%v16) : (!kir.type<"kotlin.String">) -> !kir.type<"java.lang.IllegalStateException">
    %v18 = kir.call "kotlin.coroutines.resumeWithException(kotlin.coroutines.Continuation<T of kotlin.coroutines.resumeWithException>,kotlin.Throwable)"(%v15, %v17) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">, !kir.type<"java.lang.IllegalStateException">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Int"]}
    %v19 = kir.const "c" -> !kir.type<"kotlin.String">
    %v20 = kir.lambda () -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>"> {
    ^bb0:
      %v21 = kir.call "demo.guarded()"() : () -> !kir.type<"kotlin.Int"> {suspend}
      %v22 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v23 = kir.call "kotlin.Int.times(kotlin.Int)"(%v21, %v22) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
      kir.return %v23 : !kir.type<"kotlin.Int">
    }
    %v24 = kir.call "demo.begin(kotlin.String,kotlin.coroutines.SuspendFunction0<kotlin.Int>)"(%v19, %v20) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>">) -> !kir.type<"kotlin.Unit">
    %v25 = kir.call "demo.<get-waiting>()"() : () -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?"> {origin = "GET_PROPERTY"}
    %v26 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v25) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>"> {origin = "EXCLEXCL", type_args = ["kotlin.coroutines.Continuation<kotlin.Int>"]}
    %v27 = kir.const "inside" -> !kir.type<"kotlin.String">
    %v28 = kir.call "java.lang.IllegalStateException.<init>(@[FlexibleNullability] kotlin.String?)"(%v27) : (!kir.type<"kotlin.String">) -> !kir.type<"java.lang.IllegalStateException">
    %v29 = kir.call "kotlin.coroutines.resumeWithException(kotlin.coroutines.Continuation<T of kotlin.coroutines.resumeWithException>,kotlin.Throwable)"(%v26, %v28) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">, !kir.type<"java.lang.IllegalStateException">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Int"]}
    %v30 = kir.const "d" -> !kir.type<"kotlin.String">
    %v31 = kir.lambda () -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>"> {
    ^bb0:
      %v32 = kir.const "early" -> !kir.type<"kotlin.String">
      %v33 = kir.call "java.lang.IllegalArgumentException.<init>(@[FlexibleNullability] kotlin.String?)"(%v32) : (!kir.type<"kotlin.String">) -> !kir.type<"java.lang.IllegalArgumentException">
      kir.throw %v33 : !kir.type<"java.lang.IllegalArgumentException">
    }
    %v34 = kir.call "demo.begin(kotlin.String,kotlin.coroutines.SuspendFunction0<kotlin.Int>)"(%v30, %v31) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>">) -> !kir.type<"kotlin.Unit">
    %v35 = kir.const "e" -> !kir.type<"kotlin.String">
    %v36 = kir.lambda () -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>"> {
    ^bb0:
      %v37 = kir.lambda (!kir.type<"demo.Seat">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction2<demo.Seat, kotlin.Int, kotlin.Int>"> {
      ^bb0(%v38: !kir.type<"demo.Seat">, %v39: !kir.type<"kotlin.Int">):
        %v40 = kir.call "demo.Seat.<get-name>()"(%v38) : (!kir.type<"demo.Seat">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
        %v41 = kir.call "kotlin.String.<get-length>()"(%v40) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v42 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v41, %v39) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
        %v43 = kir.call "demo.ask()"() : () -> !kir.type<"kotlin.Int"> {suspend}
        %v44 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v42, %v43) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
        kir.return %v44 : !kir.type<"kotlin.Int">
      }
      %v45 = kir.call "demo.twice(@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction2<demo.Seat, kotlin.Int, kotlin.Int>)"(%v37) : (!kir.type<"@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction2<demo.Seat, kotlin.Int, kotlin.Int>">) -> !kir.type<"kotlin.Int"> {suspend}
      kir.return %v45 : !kir.type<"kotlin.Int">
    }
    %v46 = kir.call "demo.begin(kotlin.String,kotlin.coroutines.SuspendFunction0<kotlin.Int>)"(%v35, %v36) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>">) -> !kir.type<"kotlin.Unit">
    %v47 = kir.call "demo.<get-waiting>()"() : () -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?"> {origin = "GET_PROPERTY"}
    %v48 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v47) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>"> {origin = "EXCLEXCL", type_args = ["kotlin.coroutines.Continuation<kotlin.Int>"]}
    %v49 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
    %v50 = kir.call "kotlin.coroutines.resume(kotlin.coroutines.Continuation<T of kotlin.coroutines.resume>,T of kotlin.coroutines.resume)"(%v48, %v49) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Int"]}
    %v51 = kir.call "demo.<get-waiting>()"() : () -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?"> {origin = "GET_PROPERTY"}
    %v52 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v51) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>"> {origin = "EXCLEXCL", type_args = ["kotlin.coroutines.Continuation<kotlin.Int>"]}
    %v53 = kir.object "kotlin.Result.Companion" : !kir.type<"kotlin.Result.Companion">
    %v54 = kir.const 20 : i32 -> !kir.type<"kotlin.Int">
    %v55 = kir.call "kotlin.Result.Companion.success(T of kotlin.Result.Companion.success)"(%v53, %v54) : (!kir.type<"kotlin.Result.Companion">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Result<kotlin.Int>"> {type_args = ["kotlin.Int"]}
    %v56 = kir.call "kotlin.coroutines.Continuation.resumeWith(kotlin.Result<T of kotlin.coroutines.Continuation>)"(%v52, %v55) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">, !kir.type<"kotlin.Result<kotlin.Int>">) -> !kir.type<"kotlin.Unit">
    %v57 = kir.const "f" -> !kir.type<"kotlin.String">
    %v58 = kir.lambda () -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>"> {
    ^bb0:
      %v59 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
      %v60 = kir.call "demo.Fixed.<init>(kotlin.Int)"(%v59) : (!kir.type<"kotlin.Int">) -> !kir.type<"demo.Fixed">
      %v61 = kir.call "demo.Asks.<init>()"() : () -> !kir.type<"demo.Asks">
      %v62 = kir.call "demo.sum(demo.Source,demo.Source)"(%v60, %v61) : (!kir.type<"demo.Fixed">, !kir.type<"demo.Asks">) -> !kir.type<"kotlin.Int"> {suspend}
      kir.return %v62 : !kir.type<"kotlin.Int">
    }
    %v63 = kir.call "demo.begin(kotlin.String,kotlin.coroutines.SuspendFunction0<kotlin.Int>)"(%v57, %v58) : (!kir.type<"kotlin.String">, !kir.type<"kotlin.coroutines.SuspendFunction0<kotlin.Int>">) -> !kir.type<"kotlin.Unit">
    %v64 = kir.call "demo.<get-waiting>()"() : () -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?"> {origin = "GET_PROPERTY"}
    %v65 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v64) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?">) -> !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>"> {origin = "EXCLEXCL", type_args = ["kotlin.coroutines.Continuation<kotlin.Int>"]}
    %v66 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v67 = kir.call "kotlin.coroutines.resume(kotlin.coroutines.Continuation<T of kotlin.coroutines.resume>,T of kotlin.coroutines.resume)"(%v65, %v66) : (!kir.type<"kotlin.coroutines.Continuation<kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {type_args = ["kotlin.Int"]}
    %v68 = kir.lambda (!kir.type<"demo.End">) -> !kir.type<"kotlin.Int"> as !kir.type<"@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction1<demo.End, kotlin.Int>"> {
    ^bb0(%v69: !kir.type<"demo.End">):
      %v70 = kir.call "demo.End.<get-context>()"(%v69) : (!kir.type<"demo.End">) -> !kir.type<"kotlin.coroutines.CoroutineContext"> {origin = "GET_PROPERTY"}
      %v71 = kir.object "demo.Seat.Key" : !kir.type<"demo.Seat.Key">
      %v72 = kir.call "kotlin.coroutines.CoroutineContext.get(kotlin.coroutines.CoroutineContext.Key<E of kotlin.coroutines.CoroutineContext.get>)"(%v70, %v71) : (!kir.type<"kotlin.coroutines.CoroutineContext">, !kir.type<"demo.Seat.Key">) -> !kir.type<"demo.Seat?"> {origin = "GET_ARRAY_ELEMENT", type_args = ["demo.Seat"]}
      %v73 = kir.call "kotlin.internal.ir.CHECK_NOT_NULL(T0 of kotlin.internal.ir.CHECK_NOT_NULL?)"(%v72) : (!kir.type<"demo.Seat?">) -> !kir.type<"demo.Seat"> {origin = "EXCLEXCL", type_args = ["demo.Seat"]}
      %v74 = kir.call "demo.Seat.<get-name>()"(%v73) : (!kir.type<"demo.Seat">) -> !kir.type<"kotlin.String"> {origin = "GET_PROPERTY"}
      %v75 = kir.call "kotlin.io.println(kotlin.Any?)"(%v74) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Unit">
      %v76 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
      kir.return %v76 : !kir.type<"kotlin.Int">
    }
    %v77 = kir.const "g" -> !kir.type<"kotlin.String">
    %v78 = kir.call "demo.Seat.<init>(kotlin.String)"(%v77) : (!kir.type<"kotlin.String">) -> !kir.type<"demo.Seat">
    %v79 = kir.call "demo.End.<init>(kotlin.coroutines.CoroutineContext)"(%v78) : (!kir.type<"demo.Seat">) -> !kir.type<"demo.End">
    %v80 = kir.call "kotlin.coroutines.startCoroutine(@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction1<R of kotlin.coroutines.startCoroutine, T of kotlin.coroutines.startCoroutine>,R of kotlin.coroutines.startCoroutine,kotlin.coroutines.Continuation<T of kotlin.coroutines.startCoroutine>)"(%v68, %v79, %v79) : (!kir.type<"@[ExtensionFunctionType] kotlin.coroutines.SuspendFunction1<demo.End, kotlin.Int>">, !kir.type<"demo.End">, !kir.type<"demo.End">) -> !kir.type<"kotlin.Unit"> {type_args = ["demo.End", "kotlin.Int"]}
    %v81 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v81 : !kir.type<"kotlin.Unit">
  }
  kir.static "demo.waiting" : !kir.type<"kotlin.coroutines.Continuation<kotlin.Int>?"> {facade = "demo/CoKt", access = "private"}
  kir.func @"demo.CoKt.<clinit>()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "demo/CoKt", static_init} {
  ^bb0():
    %v0 = kir.const unit -> !kir.type<"kotlin.Nothing?">
    kir.set_static "demo.waiting" %v0 : !kir.type<"kotlin.Nothing?">
    %v1 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v1 : !kir.type<"kotlin.Unit">
  }
}

// kir, the first slice: the IrModuleFragment of
//   package t
//   suspend fun delay1(x: Int): Int = x + 1
//   suspend fun h(): Int = delay1(2)
// as the compiler plugin hands it over after Fir2Ir (kotlin-compiler-embeddable 2.5.0, IrGenerationExtension), `origin` being
// the IrStatementOrigin the IR gave the call.  It must parse, verify, print and read back its own print.
// RUN: mlnix-opt %s | FileCheck %s
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s

// CHECK: kir.func @delay1 (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> attributes {suspend}
// CHECK: kir.const 1 : i32 -> !kir.type<"kotlin.Int">
// CHECK: kir.call "kotlin.Int.plus"(%arg0, %0) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
// CHECK: kir.return %1 : !kir.type<"kotlin.Int">
// CHECK: kir.func @h () -> !kir.type<"kotlin.Int"> attributes {suspend}
// CHECK: kir.call "t.delay1"(%0)

module {
  kir.func @delay1 (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> attributes {suspend} {
  ^bb0(%x: !kir.type<"kotlin.Int">):
    %one = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %r = kir.call "kotlin.Int.plus"(%x, %one) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
    kir.return %r : !kir.type<"kotlin.Int">
  }
  kir.func @h () -> !kir.type<"kotlin.Int"> attributes {suspend} {
  ^bb0:
    %a = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %r = kir.call "t.delay1"(%a) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %r : !kir.type<"kotlin.Int">
  }
}

// The rest is the same plugin's output for
//   fun f(a: Int, b: String?): Int { val g = { y: Int -> y + a }; return when { b == null -> g(1); else -> g(b.length) } }
// a lambda capturing a parameter, a when with a smart cast (an IMPLICIT_CAST), and the EQEQ builtin.
// CHECK-LABEL: kir.func @"t.f(kotlin.Int,kotlin.String?)"
// CHECK: kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">
// CHECK: kir.call "kotlin.Int.plus(kotlin.Int)"(%arg2, %arg0)
// CHECK: kir.when {origin = "WHEN"} : !kir.type<"kotlin.Int">
// CHECK: kir.branch cond {
// CHECK: kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%arg1,
// CHECK: kir.type_op "IMPLICIT_CAST" %arg1 : !kir.type<"kotlin.String?"> to "kotlin.String" -> !kir.type<"kotlin.String">
// CHECK: kir.return %1 : !kir.type<"kotlin.Int">
module {
  kir.func @"t.f(kotlin.Int,kotlin.String?)" (!kir.type<"kotlin.Int">, !kir.type<"kotlin.String?">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%v0: !kir.type<"kotlin.Int">, %v1: !kir.type<"kotlin.String?">):
    %v2 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>"> {
    ^bb0(%v3: !kir.type<"kotlin.Int">):
      %v4 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v3, %v0) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      kir.return %v4 : !kir.type<"kotlin.Int">
    }
    %v5 = kir.when {origin = "WHEN"} : !kir.type<"kotlin.Int"> {
      kir.branch cond {
        %v6 = kir.const unit -> !kir.type<"kotlin.Nothing?">
        %v7 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v1, %v6) : (!kir.type<"kotlin.String?">, !kir.type<"kotlin.Nothing?">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v7 : !kir.type<"kotlin.Boolean">
      } then {
        %v8 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
        %v9 = kir.call "kotlin.Function1.invoke(P1 of kotlin.Function1)"(%v2, %v8) : (!kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "INVOKE"}
        kir.yield %v9 : !kir.type<"kotlin.Int">
      }
      kir.branch cond {
        %v10 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v10 : !kir.type<"kotlin.Boolean">
      } then {
        %v11 = kir.type_op "IMPLICIT_CAST" %v1 : !kir.type<"kotlin.String?"> to "kotlin.String" -> !kir.type<"kotlin.String">
        %v12 = kir.call "kotlin.String.<get-length>()"(%v11) : (!kir.type<"kotlin.String">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v13 = kir.call "kotlin.Function1.invoke(P1 of kotlin.Function1)"(%v2, %v12) : (!kir.type<"kotlin.Function1<kotlin.Int, kotlin.Int>">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "INVOKE"}
        kir.yield %v13 : !kir.type<"kotlin.Int">
      }
    }
    kir.return %v5 : !kir.type<"kotlin.Int">
  }
}

// A `var` is a cell: its storage is a value of a cell type, reads and writes go through it, and a write is an effect.
// CHECK-LABEL: kir.func @counter
// CHECK: kir.cell %arg0 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
// CHECK: kir.cell_get %0 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
// CHECK: kir.cell_set %0, %1 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
// CHECK: kir.return %2 : !kir.type<"kotlin.Int">
module {
  kir.func @counter (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%n: !kir.type<"kotlin.Int">):
    %c = kir.cell %n : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v = kir.cell_get %c : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    kir.cell_set %c, %v : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    %w = kir.cell_get %c : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    kir.return %w : !kir.type<"kotlin.Int">
  }
}

// An instance field: a read names the field by owner and name and the receiver it is read from; a write is an effect.
// CHECK-LABEL: kir.func @fields
// CHECK: kir.get_field "t.Holder.n" %arg0 : !kir.type<"t.Holder"> -> !kir.type<"kotlin.Int">
// CHECK: kir.set_field "t.Holder.n" %arg0, %0 : !kir.type<"t.Holder">, !kir.type<"kotlin.Int">
module {
  kir.func @fields (!kir.type<"t.Holder">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%h: !kir.type<"t.Holder">):
    %n = kir.get_field "t.Holder.n" %h : !kir.type<"t.Holder"> -> !kir.type<"kotlin.Int">
    kir.set_field "t.Holder.n" %h, %n : !kir.type<"t.Holder">, !kir.type<"kotlin.Int">
    kir.return %n : !kir.type<"kotlin.Int">
  }
}

// An IrWhileLoop: the condition region yields its Boolean, the body runs while it holds, and the loop's value is Unit.
// CHECK-LABEL: kir.func @loop
// CHECK: kir.while : !kir.type<"kotlin.Unit"> cond {
// CHECK: kir.yield %{{[0-9]+}} : !kir.type<"kotlin.Boolean">
// CHECK: } body {
// CHECK: kir.cell_set
// CHECK: kir.continue
module {
  kir.func @loop (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%n: !kir.type<"kotlin.Int">):
    %c = kir.cell %n : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %u = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v = kir.cell_get %c : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %z = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
      %b = kir.call "kotlin.Int.greaterThan(kotlin.Int)"(%v, %z) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean">
      kir.yield %b : !kir.type<"kotlin.Boolean">
    } body {
      %v2 = kir.cell_get %c : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      kir.cell_set %c, %v2 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      kir.continue
    }
    kir.return %u : !kir.type<"kotlin.Unit">
  }
}

// An object's singleton instance: kir.object, named by its class.
// CHECK-LABEL: kir.func @obj
// CHECK: kir.object "t.Single" : !kir.type<"t.Single">
module {
  kir.func @obj () -> !kir.type<"t.Single"> {
  ^bb0:
    %o = kir.object "t.Single" : !kir.type<"t.Single">
    kir.return %o : !kir.type<"t.Single">
  }
}

// An IrThrow ends its block: the value is raised and nothing follows.
// CHECK-LABEL: kir.func @raises
// CHECK: kir.throw %arg0 : !kir.type<"kotlin.Throwable">
module {
  kir.func @raises (!kir.type<"kotlin.Throwable">) -> !kir.type<"kotlin.Nothing"> {
  ^bb0(%t: !kir.type<"kotlin.Throwable">):
    kir.throw %t : !kir.type<"kotlin.Throwable">
  }
}

// An IrStringConcatenation: the parts joined in order.
// CHECK-LABEL: kir.func @concat
// CHECK: kir.string_concat %arg0, %arg1 : !kir.type<"kotlin.String">, !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.String">
module {
  kir.func @concat (!kir.type<"kotlin.String">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.String"> {
  ^bb0(%s: !kir.type<"kotlin.String">, %n: !kir.type<"kotlin.Int">):
    %r = kir.string_concat %s, %n : !kir.type<"kotlin.String">, !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.String">
    kir.return %r : !kir.type<"kotlin.String">
  }
}

// A defaulted argument is marked, not filled: the callee supplies it.
// CHECK-LABEL: kir.func @calls
// CHECK: kir.default_arg : !kir.type<"kotlin.Int">
module {
  kir.func @calls (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%a: !kir.type<"kotlin.Int">):
    %d = kir.default_arg : !kir.type<"kotlin.Int">
    %r = kir.call "t.g"(%a, %d) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %r : !kir.type<"kotlin.Int">
  }
}

// A class is a symbol table: its field, function and nested class are members of it.
// CHECK-LABEL: kir.class @t.C ["kotlin.Any"]
// CHECK: kir.field "x" : !kir.type<"kotlin.Int">
// CHECK: kir.field "y" : !kir.type<"kotlin.Int"> {final}
// CHECK: kir.func @t.C.m
module {
  kir.class @"t.C" ["kotlin.Any"] {
    kir.field "x" : !kir.type<"kotlin.Int">
    kir.field "y" : !kir.type<"kotlin.Int"> {final}
    kir.func @"t.C.m" (!kir.type<"t.C">) -> !kir.type<"kotlin.Int"> {
    ^bb0(%c: !kir.type<"t.C">):
      %v = kir.get_field "t.C.x" %c : !kir.type<"t.C"> -> !kir.type<"kotlin.Int">
      kir.return %v : !kir.type<"kotlin.Int">
    }
    kir.class @"t.C.K" [] {
    }
  }
}

// A static field: no receiver.  The class declares it with `static`; a read and a write name it by owner and name.
// CHECK-LABEL: kir.class @t.S
// CHECK: kir.field "n" : !kir.type<"kotlin.Int"> static
// CHECK: kir.get_static "t.S.n" : !kir.type<"kotlin.Int">
// CHECK: kir.set_static "t.S.n" %0 : !kir.type<"kotlin.Int">
module {
  kir.class @"t.S" [] {
    kir.field "n" : !kir.type<"kotlin.Int"> static
    kir.func @statics () -> !kir.type<"kotlin.Int"> {
      %n = kir.get_static "t.S.n" : !kir.type<"kotlin.Int">
      kir.set_static "t.S.n" %n : !kir.type<"kotlin.Int">
      kir.return %n : !kir.type<"kotlin.Int">
    }
  }
}

// A class's kind and its superclass: the supertype that is a class, apart from the interfaces.
// CHECK-LABEL: kir.class @t.D
// CHECK: {kind = "CLASS", superclass = "t.B"}
module {
  kir.class @"t.D" ["t.B", "t.I"] {
  } {kind = "CLASS", superclass = "t.B"}
}

// A value-class field: its Kotlin type, and the carrier the JVM stores it as.
// CHECK-LABEL: kir.class @t.W
// CHECK: kir.field "w" : !kir.type<"t.TwInt"> {carrier = !kir.type<"kotlin.Long">}
module {
  kir.class @"t.W" [] {
    kir.field "w" : !kir.type<"t.TwInt"> {carrier = !kir.type<"kotlin.Long">}
  } {kind = "CLASS"}
}

// A top-level function names its file facade.
// CHECK: kir.func @"t.top()" () -> !kir.type<"kotlin.Int"> attributes {facade = "t/TopKt", tailrec}
module {
  kir.func @"t.top()" () -> !kir.type<"kotlin.Int"> attributes {facade = "t/TopKt", tailrec} {
    %0 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    kir.return %0 : !kir.type<"kotlin.Int">
  }
}

// An abstract member: no body; a bounded type parameter's erasure.
// CHECK-LABEL: kir.class @t.M
// CHECK: kir.func @"t.M.<get-mask>()" (!kir.type<"t.M">) -> !kir.type<"P of t.M"> attributes {abstract} {
// CHECK-NEXT: }
// CHECK: {bounds = ["P of t.M: kotlin.Comparable"], kind = "INTERFACE"}
module {
  kir.class @"t.M" [] {
    kir.func @"t.M.<get-mask>()" (!kir.type<"t.M">) -> !kir.type<"P of t.M"> attributes {abstract} {
    }
  } {kind = "INTERFACE", bounds = ["P of t.M: kotlin.Comparable"]}
}

// A companion object, and a value class.
// CHECK: {companion, kind = "OBJECT"}
// CHECK: {kind = "CLASS", value}
module {
  kir.class @"t.O.Key" [] {
  } {kind = "OBJECT", companion}
  kir.class @"t.V" [] {
  } {kind = "CLASS", value}
}

// Visibility, a compiler-written accessor, and what a function overrides.
// CHECK: attributes {access = "private", default_accessor, overrides = ["t.J.<get-a>()"]}
module {
  kir.class @"t.W" [] {
    kir.func @"t.W.<get-a>()" (!kir.type<"t.W">) -> !kir.type<"kotlin.Int"> attributes {access = "private", default_accessor, overrides = ["t.J.<get-a>()"]} {
    ^bb0(%v0: !kir.type<"t.W">):
      %v1 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      kir.return %v1 : !kir.type<"kotlin.Int">
    }
  } {kind = "CLASS"}
}

// An internal accessor of a @PublishedApi property.
// CHECK: attributes {access = "internal", default_accessor, published_api}
module {
  kir.class @"t.P" [] {
    kir.func @"t.P.<get-c>()" (!kir.type<"t.P">) -> !kir.type<"kotlin.Int"> attributes {access = "internal", default_accessor, published_api} {
    ^bb0(%v0: !kir.type<"t.P">):
      %v1 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      kir.return %v1 : !kir.type<"kotlin.Int">
    }
  } {kind = "CLASS"}
}

// Modality and visibility: an open class and function, an abstract (or sealed) class, a non-public class.
// CHECK-LABEL: kir.class @t.O []
// CHECK: kir.func @"t.O.f()"{{.*}}open
// CHECK: {abstract, access = "internal", kind = "CLASS", open}
module {
  kir.class @"t.O" [] {
    kir.func @"t.O.f()" (!kir.type<"t.O">) -> !kir.type<"kotlin.Int"> attributes {open} {
    ^bb0(%v0: !kir.type<"t.O">):
      %v1 = kir.const 1 -> !kir.type<"kotlin.Int">
      kir.return %v1 : !kir.type<"kotlin.Int">
    }
  } {kind = "CLASS", open, abstract, access = "internal"}
}

// A top-level property: its storage a static of the file class, set by the file's static initializer.
//   val n = 3   (in t/F.kt)
// CHECK-LABEL: kir.static "t.n" : !kir.type<"kotlin.Int"> {access = "private", facade = "t/FKt", final}
// CHECK: kir.func @"t.FKt.<clinit>()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "t/FKt", static_init}
// CHECK: kir.set_static "t.n" %0 : !kir.type<"kotlin.Int">
module {
  kir.static "t.n" : !kir.type<"kotlin.Int"> {facade = "t/FKt", final, access = "private"}
  kir.func @"t.FKt.<clinit>()" () -> !kir.type<"kotlin.Unit"> attributes {facade = "t/FKt", static_init} {
  ^bb0():
    %v0 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    kir.set_static "t.n" %v0 : !kir.type<"kotlin.Int">
    %v1 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v1 : !kir.type<"kotlin.Unit">
  }
}

// A local class's capture: a final field its constructor sets, package-private as K2 writes it.
// CHECK-LABEL: kir.class @t.FKt$f$1
// CHECK: kir.field "$n" : !kir.type<"kotlin.Int"> {capture, final}
module {
  kir.class @"t.FKt$f$1" ["kotlin.Any"] {
    kir.field "$n" : !kir.type<"kotlin.Int"> {capture, final}
  } {access = "local", kind = "CLASS"}
}

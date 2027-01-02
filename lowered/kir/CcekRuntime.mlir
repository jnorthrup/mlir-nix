// The runtime of the kir lowering (lib/Dialect/KirToStd.cpp).  mlnix-opt carries this file and CoroutineRuntime.mlir, and
// --kir-to-std links into a module what it calls of them and no more, each with internal linkage.
//
// A function's `kir.names` are the Kotlin functions it is, as kir names them: kir-to-std calls it for each of them, the
// arguments and the result boxed or unboxed to its types, and looks at the pending exception after it.  So a library
// function is added here, not in C++.
//
// It is freestanding: it writes through putchar, takes memory from malloc and leaves through exit, which are libc's in a
// hosted run and utils/mach's and MetalRuntime.mlir's on QEMU.  malloc's attributes say what it is, so an object that
// does not leave the function that made it (a range, its iterator, a box) is no allocation once LLVM has inlined that.
//
// Every object begins with its i32 class id.  A class of the module: its key at 8 (what an Element is found by), its
// fields from 16, 8 bytes each.  The runtime's:
//
//   1                    a node of a context: key at 8, element at 16, next at 24
//   0x40000001 to 8      a box of an Int, Long, Boolean, Byte, Short, Char, Float, Double: its bits at 16, as an i64
//   0x40000009           Unit, where a reference to it is wanted: the one object @__kir_unit
//   (a module's own exception, a class that extends Throwable, has such a record at 8 in place of a key)
//   0x40000011           a failure, of kotlin.Result: its exception at 8
//   0x40000010           an exception: its class's name at 8, its message (or null) at 16, at 24 its class and all it is a
//                        subclass of, each between colons
//   0x40000020           a String: i32 length at 4, its characters from 8 and a NUL.  They are bytes of UTF-8: a character
//                        past ASCII is more than one, so its length and its indices are not yet Kotlin's
//   0x40000040           a StringBuilder: i32 length at 4, i32 room at 8, its characters at 16
//   0x40000050, 51, 52   an Int progression (first 16, last 20, step 24), its iterator (next 16, last 20, step 24, i8
//                        whether there is a next 28), and an array's iterator (the array 8, next 16)
//   0x400003ks           an array of kind k (0 to 8: of references, Boolean, Byte, Char, Short, Int, Long, Float, Double),
//                        its elements 1 << s bytes each: i32 length at 4, the elements from 8, one after the other
//   a lambda's           its entry at 8, what it captured from 16.  The entry takes the closure and each argument as a
//                        reference and answers one, whatever types the lambda has

func.func private @malloc(i64) -> (!llvm.ptr {llvm.noalias}) attributes {
    llvm.passthrough = [["allockind", "9"], ["allocsize", "4294967295"], ["alloc-family", "malloc"], "nounwind"]}
func.func private @free(!llvm.ptr)
func.func private @putchar(i32) -> i32
func.func private @exit(i32)

// malloc(size + align - 1), rounded up to align
func.func private @aligned_alloc(%align: i64, %size: i64) -> !llvm.ptr {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %extra = arith.subi %align, %c1 : i64
  %total = arith.addi %size, %extra : i64
  %p = func.call @malloc(%total) : (i64) -> !llvm.ptr
  %addr = llvm.ptrtoint %p : !llvm.ptr to i64
  %up = arith.addi %addr, %extra : i64
  %neg = arith.subi %c0, %align : i64
  %aligned = arith.andi %up, %neg : i64
  %q = llvm.inttoptr %aligned : i64 to !llvm.ptr
  return %q : !llvm.ptr
}

// a new object of `size` bytes, its class id written
func.func private @__kir_new(%id: i32, %size: i64) -> !llvm.ptr {
  %p = func.call @malloc(%size) : (i64) -> !llvm.ptr
  llvm.store %id, %p : i32, !llvm.ptr
  return %p : !llvm.ptr
}

// a new instance of a class of the module: all zeros and nulls until its constructor writes them
func.func private @__kir_instance(%id: i32, %size: i64) -> !llvm.ptr {
  %c4 = arith.constant 4 : i64
  %zero = arith.constant 0 : i8
  %p = func.call @__kir_new(%id, %size) : (i32, i64) -> !llvm.ptr
  %rest = llvm.getelementptr %p[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %n = arith.subi %size, %c4 : i64
  "llvm.intr.memset"(%rest, %zero, %n) <{isVolatile = false}> : (!llvm.ptr, i8, i64) -> ()
  return %p : !llvm.ptr
}

// what is at 4: a String's or a StringBuilder's length, an array's size
func.func private @__kir_len(%p: !llvm.ptr) -> i32 attributes {kir.names = [
    "kotlin.String.<get-length>()", "java.lang.StringBuilder.<get-length>()", "kotlin.Array.<get-size>()",
    "kotlin.BooleanArray.<get-size>()", "kotlin.ByteArray.<get-size>()", "kotlin.CharArray.<get-size>()",
    "kotlin.ShortArray.<get-size>()", "kotlin.IntArray.<get-size>()", "kotlin.LongArray.<get-size>()",
    "kotlin.FloatArray.<get-size>()", "kotlin.DoubleArray.<get-size>()"]} {
  %lp = llvm.getelementptr %p[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %n = llvm.load %lp : !llvm.ptr -> i32
  return %n : i32
}

//===- the coroutine context (CCEK) -----------------------------------------===//
//
// A context is a pointer, null when empty: one element, or a chain of nodes.  `plus` puts the right's elements before the
// left's, `get` answers the element whose key it is or null, `minusKey` is the context without the elements of that key.

func.func private @__kir_ctx_node(%key: !llvm.ptr, %element: !llvm.ptr, %next: !llvm.ptr) -> !llvm.ptr {
  %c32 = arith.constant 32 : i64
  %one = arith.constant 1 : i32
  %p = func.call @__kir_new(%one, %c32) : (i32, i64) -> !llvm.ptr
  %kp = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %key, %kp : !llvm.ptr, !llvm.ptr
  %ep = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %element, %ep : !llvm.ptr, !llvm.ptr
  %np = llvm.getelementptr %p[24] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %next, %np : !llvm.ptr, !llvm.ptr
  return %p : !llvm.ptr
}

func.func private @__kir_ctx_plus(%left: !llvm.ptr, %right: !llvm.ptr) -> !llvm.ptr {
  %null = llvm.mlir.zero : !llvm.ptr
  %one = arith.constant 1 : i32
  // EmptyCoroutineContext + context is that context, as Kotlin's own plus has it
  %noLeft = llvm.icmp "eq" %left, %null : !llvm.ptr
  cf.cond_br %noLeft, ^bb2(%right : !llvm.ptr), ^bb0
^bb0:
  cf.br ^bb1(%right : !llvm.ptr)
^bb1(%cur: !llvm.ptr):
  %done = llvm.icmp "eq" %cur, %null : !llvm.ptr
  cf.cond_br %done, ^bb2(%left : !llvm.ptr), ^bb3
^bb3:
  %id = llvm.load %cur : !llvm.ptr -> i32
  %isnode = arith.cmpi eq, %id, %one : i32
  cf.cond_br %isnode, ^bb4, ^bb5
^bb5:
  %kp = llvm.getelementptr %cur[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %k = llvm.load %kp : !llvm.ptr -> !llvm.ptr
  %made = func.call @__kir_ctx_node(%k, %cur, %left) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> !llvm.ptr
  cf.br ^bb2(%made : !llvm.ptr)
^bb4:
  %kp2 = llvm.getelementptr %cur[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %k2 = llvm.load %kp2 : !llvm.ptr -> !llvm.ptr
  %ep2 = llvm.getelementptr %cur[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %e2 = llvm.load %ep2 : !llvm.ptr -> !llvm.ptr
  %np2 = llvm.getelementptr %cur[24] : (!llvm.ptr) -> !llvm.ptr, i8
  %next = llvm.load %np2 : !llvm.ptr -> !llvm.ptr
  %rest = func.call @__kir_ctx_plus(%left, %next) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %made2 = func.call @__kir_ctx_node(%k2, %e2, %rest) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> !llvm.ptr
  cf.br ^bb2(%made2 : !llvm.ptr)
^bb2(%result: !llvm.ptr):
  return %result : !llvm.ptr
}

func.func private @__kir_ctx_get(%ctx: !llvm.ptr, %key: !llvm.ptr) -> !llvm.ptr {
  %null = llvm.mlir.zero : !llvm.ptr
  %one = arith.constant 1 : i32
  cf.br ^bb1(%ctx : !llvm.ptr)
^bb1(%cur: !llvm.ptr):
  %done = llvm.icmp "eq" %cur, %null : !llvm.ptr
  cf.cond_br %done, ^bb2(%null : !llvm.ptr), ^bb3
^bb3:
  %id = llvm.load %cur : !llvm.ptr -> i32
  %isnode = arith.cmpi eq, %id, %one : i32
  %kp = llvm.getelementptr %cur[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %k = llvm.load %kp : !llvm.ptr -> !llvm.ptr
  %hit = llvm.icmp "eq" %k, %key : !llvm.ptr
  cf.cond_br %hit, ^bb4, ^bb5
^bb4:
  %ep = llvm.getelementptr %cur[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %e = llvm.load %ep : !llvm.ptr -> !llvm.ptr
  %answer = llvm.select %isnode, %e, %cur : i1, !llvm.ptr
  cf.br ^bb2(%answer : !llvm.ptr)
^bb5:
  cf.cond_br %isnode, ^bb6, ^bb2(%null : !llvm.ptr)
^bb6:
  %np = llvm.getelementptr %cur[24] : (!llvm.ptr) -> !llvm.ptr, i8
  %next = llvm.load %np : !llvm.ptr -> !llvm.ptr
  cf.br ^bb1(%next : !llvm.ptr)
^bb2(%result: !llvm.ptr):
  return %result : !llvm.ptr
}

func.func private @__kir_ctx_minus(%ctx: !llvm.ptr, %key: !llvm.ptr) -> !llvm.ptr {
  %null = llvm.mlir.zero : !llvm.ptr
  %one = arith.constant 1 : i32
  %empty = llvm.icmp "eq" %ctx, %null : !llvm.ptr
  cf.cond_br %empty, ^done(%null : !llvm.ptr), ^some
^some:
  %id = llvm.load %ctx : !llvm.ptr -> i32
  %isnode = arith.cmpi eq, %id, %one : i32
  %kp = llvm.getelementptr %ctx[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %k = llvm.load %kp : !llvm.ptr -> !llvm.ptr
  %hit = llvm.icmp "eq" %k, %key : !llvm.ptr
  cf.cond_br %isnode, ^node, ^alone
^alone:
  %left = llvm.select %hit, %null, %ctx : i1, !llvm.ptr
  cf.br ^done(%left : !llvm.ptr)
^node:
  %np = llvm.getelementptr %ctx[24] : (!llvm.ptr) -> !llvm.ptr, i8
  %next = llvm.load %np : !llvm.ptr -> !llvm.ptr
  %rest = func.call @__kir_ctx_minus(%next, %key) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  cf.cond_br %hit, ^done(%rest : !llvm.ptr), ^keep
^keep:
  %same = llvm.icmp "eq" %rest, %next : !llvm.ptr
  cf.cond_br %same, ^done(%ctx : !llvm.ptr), ^again
^again:
  %ep = llvm.getelementptr %ctx[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %e = llvm.load %ep : !llvm.ptr -> !llvm.ptr
  %made = func.call @__kir_ctx_node(%k, %e, %rest) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> !llvm.ptr
  cf.br ^done(%made : !llvm.ptr)
^done(%result: !llvm.ptr):
  return %result : !llvm.ptr
}

//===- exceptions -----------------------------------------------------------===//
//
// The pending exception is @__kir_exception, null when there is none.

llvm.mlir.global internal @__kir_exception(#llvm.zero) : !llvm.ptr

func.func private @__kir_make_exception(%name: !llvm.ptr, %message: !llvm.ptr, %classes: !llvm.ptr) -> !llvm.ptr {
  %c32 = arith.constant 32 : i64
  %id = arith.constant 1073741840 : i32
  %p = func.call @__kir_new(%id, %c32) : (i32, i64) -> !llvm.ptr
  %np = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %name, %np : !llvm.ptr, !llvm.ptr
  %mp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %message, %mp : !llvm.ptr, !llvm.ptr
  %cp = llvm.getelementptr %p[24] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %classes, %cp : !llvm.ptr, !llvm.ptr
  return %p : !llvm.ptr
}

// the record of an exception: a runtime one is its own, a module's (an instance of a class that extends Throwable) has it at 8
func.func private @__kir_exception_record(%e: !llvm.ptr) -> !llvm.ptr {
  %exception = arith.constant 1073741840 : i32
  %id = llvm.load %e : !llvm.ptr -> i32
  %own = arith.cmpi eq, %id, %exception : i32
  cf.cond_br %own, ^done(%e : !llvm.ptr), ^held
^held:
  %rp = llvm.getelementptr %e[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %r = llvm.load %rp : !llvm.ptr -> !llvm.ptr
  cf.br ^done(%r : !llvm.ptr)
^done(%x: !llvm.ptr):
  return %x : !llvm.ptr
}
func.func private @__kir_exception_str(%e: !llvm.ptr) -> !llvm.ptr attributes {kir.names = ["kotlin.Throwable.toString()"]} {
  %r = func.call @__kir_exception_record(%e) : (!llvm.ptr) -> !llvm.ptr
  %s = func.call @__kir_to_str(%r) : (!llvm.ptr) -> !llvm.ptr
  return %s : !llvm.ptr
}
func.func private @__kir_throw(%name: !llvm.ptr, %message: !llvm.ptr, %classes: !llvm.ptr) {
  %e = func.call @__kir_make_exception(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %pending = llvm.mlir.addressof @__kir_exception : !llvm.ptr
  llvm.store %e, %pending : !llvm.ptr, !llvm.ptr
  return
}

// whether a catch of ":class:" takes the exception: the class is among those the exception is
func.func private @__kir_exception_matches(%thrown: !llvm.ptr, %class: !llvm.ptr) -> i1 {
  %e = func.call @__kir_exception_record(%thrown) : (!llvm.ptr) -> !llvm.ptr
  %cp = llvm.getelementptr %e[24] : (!llvm.ptr) -> !llvm.ptr, i8
  %classes = llvm.load %cp : !llvm.ptr -> !llvm.ptr
  %false = arith.constant false
  %is = func.call @__kir_contains(%classes, %class, %false) : (!llvm.ptr, !llvm.ptr, i1) -> i1
  return %is : i1
}

func.func private @__kir_pending() -> i1 {
  %pending = llvm.mlir.addressof @__kir_exception : !llvm.ptr
  %e = llvm.load %pending : !llvm.ptr -> !llvm.ptr
  %null = llvm.mlir.zero : !llvm.ptr
  %is = llvm.icmp "ne" %e, %null : !llvm.ptr
  return %is : i1
}

func.func private @__kir_message(%e: !llvm.ptr) -> !llvm.ptr {
  %r = func.call @__kir_exception_record(%e) : (!llvm.ptr) -> !llvm.ptr
  %mp = llvm.getelementptr %r[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %m = llvm.load %mp : !llvm.ptr -> !llvm.ptr
  return %m : !llvm.ptr
}

// `x is E` of a class of exceptions, for a runtime one; a null is none
func.func private @__kir_is_exception(%x: !llvm.ptr, %class: !llvm.ptr) -> i1 {
  %null = llvm.mlir.zero : !llvm.ptr
  %false = arith.constant false
  %none = llvm.icmp "eq" %x, %null : !llvm.ptr
  cf.cond_br %none, ^done(%false : i1), ^some
^some:
  %id = llvm.load %x : !llvm.ptr -> i32
  %exception = arith.constant 1073741840 : i32
  %is = arith.cmpi eq, %id, %exception : i32
  cf.cond_br %is, ^look, ^done(%false : i1)
^look:
  %matches = func.call @__kir_exception_matches(%x, %class) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.br ^done(%matches : i1)
^done(%r: i1):
  return %r : i1
}

//===- kotlin.Result --------------------------------------------------------===//
//
// A Result is its value, or a failure (0x40000011) with the exception at 8.

func.func private @__kir_failure(%e: !llvm.ptr) -> !llvm.ptr {
  %c16 = arith.constant 16 : i64
  %id = arith.constant 1073741841 : i32
  %p = func.call @__kir_new(%id, %c16) : (i32, i64) -> !llvm.ptr
  %ep = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %e, %ep : !llvm.ptr, !llvm.ptr
  return %p : !llvm.ptr
}
func.func private @__kir_result_failure(%companion: !llvm.ptr, %e: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.Result.Companion.failure(kotlin.Throwable)"]} {
  %p = func.call @__kir_failure(%e) : (!llvm.ptr) -> !llvm.ptr
  return %p : !llvm.ptr
}
func.func private @__kir_result_success(%companion: !llvm.ptr, %x: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.Result.Companion.success(T of kotlin.Result.Companion.success)"]} {
  return %x : !llvm.ptr
}
// the exception of a failure, null of a success
func.func private @__kir_result_exception(%r: !llvm.ptr) -> !llvm.ptr attributes {kir.names = ["kotlin.Result.exceptionOrNull()"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %none = llvm.icmp "eq" %r, %null : !llvm.ptr
  cf.cond_br %none, ^done(%null : !llvm.ptr), ^some
^some:
  %id = llvm.load %r : !llvm.ptr -> i32
  %failure = arith.constant 1073741841 : i32
  %is = arith.cmpi eq, %id, %failure : i32
  cf.cond_br %is, ^held, ^done(%null : !llvm.ptr)
^held:
  %ep = llvm.getelementptr %r[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %e = llvm.load %ep : !llvm.ptr -> !llvm.ptr
  cf.br ^done(%e : !llvm.ptr)
^done(%x: !llvm.ptr):
  return %x : !llvm.ptr
}
func.func private @__kir_result_is_failure(%r: !llvm.ptr) -> i1 attributes {kir.names = ["kotlin.Result.<get-isFailure>()"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %e = func.call @__kir_result_exception(%r) : (!llvm.ptr) -> !llvm.ptr
  %is = llvm.icmp "ne" %e, %null : !llvm.ptr
  return %is : i1
}
func.func private @__kir_result_is_success(%r: !llvm.ptr) -> i1 attributes {kir.names = ["kotlin.Result.<get-isSuccess>()"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %e = func.call @__kir_result_exception(%r) : (!llvm.ptr) -> !llvm.ptr
  %is = llvm.icmp "eq" %e, %null : !llvm.ptr
  return %is : i1
}
func.func private @__kir_result_or_null(%r: !llvm.ptr) -> !llvm.ptr attributes {kir.names = ["kotlin.Result.getOrNull()"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %failed = func.call @__kir_result_is_failure(%r) : (!llvm.ptr) -> i1
  %x = llvm.select %failed, %null, %r : i1, !llvm.ptr
  return %x : !llvm.ptr
}
// the value, or the failure's exception thrown
func.func private @__kir_result_get(%r: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.getOrThrow(kotlin.Result<T of kotlin.getOrThrow>)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %e = func.call @__kir_result_exception(%r) : (!llvm.ptr) -> !llvm.ptr
  %fine = llvm.icmp "eq" %e, %null : !llvm.ptr
  cf.cond_br %fine, ^done(%r : !llvm.ptr), ^failed
^failed:
  %pending = llvm.mlir.addressof @__kir_exception : !llvm.ptr
  llvm.store %e, %pending : !llvm.ptr, !llvm.ptr
  cf.br ^done(%null : !llvm.ptr)
^done(%x: !llvm.ptr):
  return %x : !llvm.ptr
}
// what a call gave, as a Result: the pending exception, taken, or the value
func.func private @__kir_outcome(%x: !llvm.ptr) -> !llvm.ptr {
  %null = llvm.mlir.zero : !llvm.ptr
  %pending = llvm.mlir.addressof @__kir_exception : !llvm.ptr
  %e = llvm.load %pending : !llvm.ptr -> !llvm.ptr
  %fine = llvm.icmp "eq" %e, %null : !llvm.ptr
  cf.cond_br %fine, ^done(%x : !llvm.ptr), ^failed
^failed:
  llvm.store %null, %pending : !llvm.ptr, !llvm.ptr
  %f = func.call @__kir_failure(%e) : (!llvm.ptr) -> !llvm.ptr
  cf.br ^done(%f : !llvm.ptr)
^done(%r: !llvm.ptr):
  return %r : !llvm.ptr
}

// what @main does at its end with an exception that nothing caught: the JVM's line, without its stack trace
func.func private @__kir_uncaught() {
  %pending = llvm.mlir.addressof @__kir_exception : !llvm.ptr
  %e = llvm.load %pending : !llvm.ptr -> !llvm.ptr
  %null = llvm.mlir.zero : !llvm.ptr
  %none = llvm.icmp "eq" %e, %null : !llvm.ptr
  cf.cond_br %none, ^done, ^print
^print:
  %in = llvm.mlir.addressof @__kir_in_main : !llvm.ptr
  func.call @__kir_put_chars(%in) : (!llvm.ptr) -> ()
  llvm.store %null, %pending : !llvm.ptr, !llvm.ptr
  %r = func.call @__kir_exception_record(%e) : (!llvm.ptr) -> !llvm.ptr
  func.call @__kir_print_any(%r) : (!llvm.ptr) -> ()
  cf.br ^done
^done:
  return
}

// an index past an array's end or a String's, and what they say of it
func.func private @__kir_throw_index(%i: i32, %n: i32) {
  %name = llvm.mlir.addressof @__kir_x_index : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_index : !llvm.ptr
  func.call @__kir_throw_bounds(%i, %n, %name, %classes) : (i32, i32, !llvm.ptr, !llvm.ptr) -> ()
  return
}
func.func private @__kir_throw_bounds(%i: i32, %n: i32, %name: !llvm.ptr, %classes: !llvm.ptr) {
  %w0 = llvm.mlir.addressof @__kir_w_index : !llvm.ptr
  %w1 = llvm.mlir.addressof @__kir_w_out : !llvm.ptr
  %si = func.call @__kir_int_to_str(%i) : (i32) -> !llvm.ptr
  %sn = func.call @__kir_int_to_str(%n) : (i32) -> !llvm.ptr
  %a = func.call @__kir_str_concat(%w0, %si) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %b = func.call @__kir_str_concat(%a, %w1) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %message = func.call @__kir_str_concat(%b, %sn) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  return
}

llvm.mlir.global internal constant @__kir_null(" \00\00@\04\00\00\00null\00") {alignment = 8 : i64} : !llvm.array<13 x i8>
llvm.mlir.global internal constant @__kir_true(" \00\00@\04\00\00\00true\00") {alignment = 8 : i64} : !llvm.array<13 x i8>
llvm.mlir.global internal constant @__kir_false(" \00\00@\05\00\00\00false\00") {alignment = 8 : i64} : !llvm.array<14 x i8>
llvm.mlir.global internal constant @__kir_unit(1073741833 : i32) : i32
llvm.mlir.global internal constant @__kir_w_unit(" \00\00@\0B\00\00\00kotlin.Unit\00") {alignment = 8 : i64} : !llvm.array<20 x i8>
llvm.mlir.global internal constant @__kir_empty_cstr("\00") {alignment = 8 : i64} : !llvm.array<1 x i8>
llvm.mlir.global internal constant @__kir_in_main(" \00\00@\1B\00\00\00Exception in thread \22main\22 \00") {alignment = 8 : i64} : !llvm.array<36 x i8>
llvm.mlir.global internal constant @__kir_x_argument(" \00\00@\22\00\00\00java.lang.IllegalArgumentException\00") {alignment = 8 : i64} : !llvm.array<43 x i8>
llvm.mlir.global internal constant @__kir_xs_argument(" \00\00@x\00\00\00:java.lang.IllegalArgumentException:java.lang.RuntimeException:java.lang.Exception:java.lang.Throwable:kotlin.Throwable:\00") {alignment = 8 : i64} : !llvm.array<129 x i8>
llvm.mlir.global internal constant @__kir_x_state(" \00\00@\1F\00\00\00java.lang.IllegalStateException\00") {alignment = 8 : i64} : !llvm.array<40 x i8>
llvm.mlir.global internal constant @__kir_xs_state(" \00\00@u\00\00\00:java.lang.IllegalStateException:java.lang.RuntimeException:java.lang.Exception:java.lang.Throwable:kotlin.Throwable:\00") {alignment = 8 : i64} : !llvm.array<126 x i8>
llvm.mlir.global internal constant @__kir_x_index(" \00\00@(\00\00\00java.lang.ArrayIndexOutOfBoundsException\00") {alignment = 8 : i64} : !llvm.array<49 x i8>
llvm.mlir.global internal constant @__kir_xs_index(" \00\00@\A2\00\00\00:java.lang.ArrayIndexOutOfBoundsException:java.lang.IndexOutOfBoundsException:java.lang.RuntimeException:java.lang.Exception:java.lang.Throwable:kotlin.Throwable:\00") {alignment = 8 : i64} : !llvm.array<171 x i8>
llvm.mlir.global internal constant @__kir_x_text(" \00\00@)\00\00\00java.lang.StringIndexOutOfBoundsException\00") {alignment = 8 : i64} : !llvm.array<50 x i8>
llvm.mlir.global internal constant @__kir_xs_text(" \00\00@\A3\00\00\00:java.lang.StringIndexOutOfBoundsException:java.lang.IndexOutOfBoundsException:java.lang.RuntimeException:java.lang.Exception:java.lang.Throwable:kotlin.Throwable:\00") {alignment = 8 : i64} : !llvm.array<172 x i8>
llvm.mlir.global internal constant @__kir_x_size(" \00\00@$\00\00\00java.lang.NegativeArraySizeException\00") {alignment = 8 : i64} : !llvm.array<45 x i8>
llvm.mlir.global internal constant @__kir_xs_size(" \00\00@z\00\00\00:java.lang.NegativeArraySizeException:java.lang.RuntimeException:java.lang.Exception:java.lang.Throwable:kotlin.Throwable:\00") {alignment = 8 : i64} : !llvm.array<131 x i8>
llvm.mlir.global internal constant @__kir_x_element(" \00\00@ \00\00\00java.util.NoSuchElementException\00") {alignment = 8 : i64} : !llvm.array<41 x i8>
llvm.mlir.global internal constant @__kir_xs_element(" \00\00@v\00\00\00:java.util.NoSuchElementException:java.lang.RuntimeException:java.lang.Exception:java.lang.Throwable:kotlin.Throwable:\00") {alignment = 8 : i64} : !llvm.array<127 x i8>
llvm.mlir.global internal constant @__kir_x_todo(" \00\00@\1A\00\00\00kotlin.NotImplementedError\00") {alignment = 8 : i64} : !llvm.array<35 x i8>
llvm.mlir.global internal constant @__kir_xs_todo(" \00\00@Q\00\00\00:kotlin.NotImplementedError:java.lang.Error:java.lang.Throwable:kotlin.Throwable:\00") {alignment = 8 : i64} : !llvm.array<90 x i8>
llvm.mlir.global internal constant @__kir_w_colon(" \00\00@\02\00\00\00: \00") {alignment = 8 : i64} : !llvm.array<11 x i8>
llvm.mlir.global internal constant @__kir_w_line(" \00\00@\01\00\00\00\0A\00") {alignment = 8 : i64} : !llvm.array<10 x i8>
llvm.mlir.global internal constant @__kir_w_dot(" \00\00@\01\00\00\00.\00") {alignment = 8 : i64} : !llvm.array<10 x i8>
llvm.mlir.global internal constant @__kir_w_index(" \00\00@\06\00\00\00Index \00") {alignment = 8 : i64} : !llvm.array<15 x i8>
llvm.mlir.global internal constant @__kir_w_out(" \00\00@\1A\00\00\00 out of bounds for length \00") {alignment = 8 : i64} : !llvm.array<35 x i8>
llvm.mlir.global internal constant @__kir_w_begin(" \00\00@\06\00\00\00begin \00") {alignment = 8 : i64} : !llvm.array<15 x i8>
llvm.mlir.global internal constant @__kir_w_end(" \00\00@\06\00\00\00, end \00") {alignment = 8 : i64} : !llvm.array<15 x i8>
llvm.mlir.global internal constant @__kir_w_length(" \00\00@\09\00\00\00, length \00") {alignment = 8 : i64} : !llvm.array<18 x i8>
llvm.mlir.global internal constant @__kir_w_require(" \00\00@\13\00\00\00Failed requirement.\00") {alignment = 8 : i64} : !llvm.array<28 x i8>
llvm.mlir.global internal constant @__kir_w_check(" \00\00@\0D\00\00\00Check failed.\00") {alignment = 8 : i64} : !llvm.array<22 x i8>
llvm.mlir.global internal constant @__kir_w_null(" \00\00@\18\00\00\00Required value was null.\00") {alignment = 8 : i64} : !llvm.array<33 x i8>
llvm.mlir.global internal constant @__kir_w_todo(" \00\00@!\00\00\00An operation is not implemented: \00") {alignment = 8 : i64} : !llvm.array<42 x i8>
llvm.mlir.global internal constant @__kir_w_step(" \00\00@\1C\00\00\00Step must be positive, was: \00") {alignment = 8 : i64} : !llvm.array<37 x i8>
llvm.mlir.global internal constant @__kir_w_no_enum(" \00\00@\11\00\00\00No enum constant \00") {alignment = 8 : i64} : !llvm.array<26 x i8>

//===- text -----------------------------------------------------------------===//

func.func private @__kir_str_new(%n: i64) -> !llvm.ptr {
  %c9 = arith.constant 9 : i64
  %id = arith.constant 1073741856 : i32
  %size = arith.addi %n, %c9 : i64
  %s = func.call @__kir_new(%id, %size) : (i32, i64) -> !llvm.ptr
  %lp = llvm.getelementptr %s[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %n32 = arith.trunci %n : i64 to i32
  llvm.store %n32, %lp : i32, !llvm.ptr
  %text = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %end = llvm.getelementptr %text[%n] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %nul = arith.constant 0 : i8
  llvm.store %nul, %end : i8, !llvm.ptr
  return %s : !llvm.ptr
}

// a String of the n bytes at p
func.func private @__kir_str_of(%p: !llvm.ptr, %n: i64) -> !llvm.ptr {
  %s = func.call @__kir_str_new(%n) : (i64) -> !llvm.ptr
  %text = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  "llvm.intr.memmove"(%text, %p, %n) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
  return %s : !llvm.ptr
}

// a String as a C string: its characters where they lie, for a NUL ends them, and null as the empty one
func.func private @__kir_to_cstr(%p: !llvm.ptr) -> !llvm.ptr {
  %null = llvm.mlir.zero : !llvm.ptr
  %empty = llvm.mlir.addressof @__kir_empty_cstr : !llvm.ptr
  %isnull = llvm.icmp "eq" %p, %null : !llvm.ptr
  %text = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %r = llvm.select %isnull, %empty, %text : i1, !llvm.ptr
  return %r : !llvm.ptr
}

// a CharSequence as a String: a String is itself, a StringBuilder what it holds; one of the module's classes traps
func.func private @__kir_text(%p: !llvm.ptr) -> !llvm.ptr {
  %id = llvm.load %p : !llvm.ptr -> i32
  cf.switch %id : i32, [default: ^other, 1073741856: ^done(%p : !llvm.ptr), 1073741888: ^builder]
^builder:
  %s = func.call @__kir_sb_to_string(%p) : (!llvm.ptr) -> !llvm.ptr
  cf.br ^done(%s : !llvm.ptr)
^other:
  "llvm.intr.trap"() : () -> ()
  llvm.unreachable
^done(%r: !llvm.ptr):
  return %r : !llvm.ptr
}

func.func private @__kir_text_len(%p: !llvm.ptr) -> i32 attributes {kir.names = ["kotlin.CharSequence.<get-length>()"]} {
  %s = func.call @__kir_text(%p) : (!llvm.ptr) -> !llvm.ptr
  %n = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  return %n : i32
}

func.func private @__kir_put_chars(%s: !llvm.ptr) {
  %n = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %text = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %c0 = arith.constant 0 : i32
  %c1 = arith.constant 1 : i32
  cf.br ^next(%c0 : i32)
^next(%i: i32):
  %more = arith.cmpi slt, %i, %n : i32
  cf.cond_br %more, ^put, ^done
^put:
  %cp = llvm.getelementptr %text[%i] : (!llvm.ptr, i32) -> !llvm.ptr, i8
  %c = llvm.load %cp : !llvm.ptr -> i8
  %w = arith.extui %c : i8 to i32
  %r = func.call @putchar(%w) : (i32) -> i32
  %i1 = arith.addi %i, %c1 : i32
  cf.br ^next(%i1 : i32)
^done:
  return
}

func.func private @__kir_print_line() attributes {kir.names = ["kotlin.io.println()"]} {
  %nl = arith.constant 10 : i32
  %r = func.call @putchar(%nl) : (i32) -> i32
  return
}

// kotlin.io.println of a reference
func.func private @__kir_print_any(%p: !llvm.ptr) {
  %s = func.call @__kir_to_str(%p) : (!llvm.ptr) -> !llvm.ptr
  func.call @__kir_put_chars(%s) : (!llvm.ptr) -> ()
  func.call @__kir_print_line() : () -> ()
  return
}

// a Long's digits in a radix of 2 to 36, a minus before a negative one's: they are written from the end of a buffer with
// room for 64 of them and the minus
func.func private @__kir_digits(%x: i64, %radix: i64) -> !llvm.ptr {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c10 = arith.constant 10 : i64
  %c65 = arith.constant 65 : i64
  %zero = arith.constant 48 : i64
  %a = arith.constant 87 : i64
  %dash = arith.constant 45 : i8
  %buf = llvm.alloca %c65 x i8 : (i64) -> !llvm.ptr
  %neg = arith.cmpi slt, %x, %c0 : i64
  %negx = arith.subi %c0, %x : i64
  %mag = arith.select %neg, %negx, %x : i64
  cf.br ^digit(%mag, %c65 : i64, i64)
^digit(%v: i64, %end: i64):
  %at = arith.subi %end, %c1 : i64
  %d = arith.remui %v, %radix : i64
  %letter = arith.cmpi uge, %d, %c10 : i64
  %base = arith.select %letter, %a, %zero : i64
  %code = arith.addi %d, %base : i64
  %ch = arith.trunci %code : i64 to i8
  %dp = llvm.getelementptr %buf[%at] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %ch, %dp : i8, !llvm.ptr
  %q = arith.divui %v, %radix : i64
  %more = arith.cmpi ne, %q, %c0 : i64
  cf.cond_br %more, ^digit(%q, %at : i64, i64), ^sign
^sign:
  cf.cond_br %neg, ^minus, ^copy(%at : i64)
^minus:
  %m = arith.subi %at, %c1 : i64
  %mp = llvm.getelementptr %buf[%m] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %dash, %mp : i8, !llvm.ptr
  cf.br ^copy(%m : i64)
^copy(%start: i64):
  %n = arith.subi %c65, %start : i64
  %from = llvm.getelementptr %buf[%start] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %s = func.call @__kir_str_of(%from, %n) : (!llvm.ptr, i64) -> !llvm.ptr
  return %s : !llvm.ptr
}
func.func private @__kir_long_to_str(%x: i64) -> !llvm.ptr attributes {kir.names = ["kotlin.Long.toString()"]} {
  %c10 = arith.constant 10 : i64
  %s = func.call @__kir_digits(%x, %c10) : (i64, i64) -> !llvm.ptr
  return %s : !llvm.ptr
}
func.func private @__kir_int_to_str(%x: i32) -> !llvm.ptr attributes {kir.names = ["kotlin.Int.toString()"]} {
  %w = arith.extsi %x : i32 to i64
  %s = func.call @__kir_long_to_str(%w) : (i64) -> !llvm.ptr
  return %s : !llvm.ptr
}
func.func private @__kir_long_radix(%x: i64, %radix: i32) -> !llvm.ptr
    attributes {kir.names = ["kotlin.text.toString(kotlin.Long,kotlin.Int)"]} {
  %r = arith.extsi %radix : i32 to i64
  %s = func.call @__kir_digits(%x, %r) : (i64, i64) -> !llvm.ptr
  return %s : !llvm.ptr
}
func.func private @__kir_int_radix(%x: i32, %radix: i32) -> !llvm.ptr
    attributes {kir.names = ["kotlin.text.toString(kotlin.Int,kotlin.Int)"]} {
  %w = arith.extsi %x : i32 to i64
  %s = func.call @__kir_long_radix(%w, %radix) : (i64, i32) -> !llvm.ptr
  return %s : !llvm.ptr
}

func.func private @__kir_bool_to_str(%x: i1) -> !llvm.ptr attributes {kir.names = ["kotlin.Boolean.toString()"]} {
  %t = llvm.mlir.addressof @__kir_true : !llvm.ptr
  %f = llvm.mlir.addressof @__kir_false : !llvm.ptr
  %s = llvm.select %x, %t, %f : i1, !llvm.ptr
  return %s : !llvm.ptr
}

// a Char's UTF-8: one byte, two or three
func.func private @__kir_char_to_str(%x: i16) -> !llvm.ptr attributes {kir.names = ["kotlin.Char.toString()"]} {
  %c = arith.extui %x : i16 to i32
  %n1 = arith.constant 1 : i64
  %n2 = arith.constant 2 : i64
  %n3 = arith.constant 3 : i64
  %c6 = arith.constant 6 : i32
  %c12 = arith.constant 12 : i32
  %low6 = arith.constant 63 : i32
  %tail = arith.constant 128 : i32
  %lead2 = arith.constant 192 : i32
  %lead3 = arith.constant 224 : i32
  %max1 = arith.constant 128 : i32
  %max2 = arith.constant 2048 : i32
  %buf = llvm.alloca %n3 x i8 : (i64) -> !llvm.ptr
  %p1 = llvm.getelementptr %buf[1] : (!llvm.ptr) -> !llvm.ptr, i8
  %p2 = llvm.getelementptr %buf[2] : (!llvm.ptr) -> !llvm.ptr, i8
  %l0 = arith.andi %c, %low6 : i32
  %last = arith.ori %l0, %tail : i32
  %s6 = arith.shrui %c, %c6 : i32
  %one = arith.cmpi ult, %c, %max1 : i32
  cf.cond_br %one, ^first(%c, %n1 : i32, i64), ^long
^long:
  %two = arith.cmpi ult, %c, %max2 : i32
  cf.cond_br %two, ^of2, ^of3
^of2:
  %b2 = arith.trunci %last : i32 to i8
  llvm.store %b2, %p1 : i8, !llvm.ptr
  %h2 = arith.ori %s6, %lead2 : i32
  cf.br ^first(%h2, %n2 : i32, i64)
^of3:
  %b3 = arith.trunci %last : i32 to i8
  llvm.store %b3, %p2 : i8, !llvm.ptr
  %m0 = arith.andi %s6, %low6 : i32
  %m1 = arith.ori %m0, %tail : i32
  %mid = arith.trunci %m1 : i32 to i8
  llvm.store %mid, %p1 : i8, !llvm.ptr
  %s12 = arith.shrui %c, %c12 : i32
  %h3 = arith.ori %s12, %lead3 : i32
  cf.br ^first(%h3, %n3 : i32, i64)
^first(%head: i32, %n: i64):
  %b = arith.trunci %head : i32 to i8
  llvm.store %b, %buf : i8, !llvm.ptr
  %s = func.call @__kir_str_of(%buf, %n) : (!llvm.ptr, i64) -> !llvm.ptr
  return %s : !llvm.ptr
}

// a reference's toString() for what the runtime makes; a module's class has its own (KirToStd.cpp asString), and what is
// neither, or a number whose text is not written yet (a Float, a Double), traps
func.func private @__kir_to_str(%p: !llvm.ptr) -> !llvm.ptr {
  %null = llvm.mlir.zero : !llvm.ptr
  %none = llvm.mlir.addressof @__kir_null : !llvm.ptr
  %isnull = llvm.icmp "eq" %p, %null : !llvm.ptr
  cf.cond_br %isnull, ^done(%none : !llvm.ptr), ^some
^some:
  %id = llvm.load %p : !llvm.ptr -> i32
  %vp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  cf.switch %id : i32, [default: ^other, 1073741856: ^done(%p : !llvm.ptr), 1073741888: ^builder, 1073741840: ^exception,
    1073741825: ^integer, 1073741826: ^integer, 1073741828: ^integer, 1073741829: ^integer, 1073741827: ^boolean, 1073741830: ^char,
    1073741833: ^unit]
^integer:
  %x = llvm.load %vp : !llvm.ptr -> i64
  %xs = func.call @__kir_long_to_str(%x) : (i64) -> !llvm.ptr
  cf.br ^done(%xs : !llvm.ptr)
^unit:
  %us = llvm.mlir.addressof @__kir_w_unit : !llvm.ptr
  cf.br ^done(%us : !llvm.ptr)
^boolean:
  %b = llvm.load %vp : !llvm.ptr -> i1
  %bs = func.call @__kir_bool_to_str(%b) : (i1) -> !llvm.ptr
  cf.br ^done(%bs : !llvm.ptr)
^char:
  %c = llvm.load %vp : !llvm.ptr -> i16
  %cs = func.call @__kir_char_to_str(%c) : (i16) -> !llvm.ptr
  cf.br ^done(%cs : !llvm.ptr)
^builder:
  %held = func.call @__kir_sb_to_string(%p) : (!llvm.ptr) -> !llvm.ptr
  cf.br ^done(%held : !llvm.ptr)
^exception:
  %np = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %name = llvm.load %np : !llvm.ptr -> !llvm.ptr
  %message = func.call @__kir_message(%p) : (!llvm.ptr) -> !llvm.ptr
  %silent = llvm.icmp "eq" %message, %null : !llvm.ptr
  cf.cond_br %silent, ^done(%name : !llvm.ptr), ^said
^said:
  %colon = llvm.mlir.addressof @__kir_w_colon : !llvm.ptr
  %nc = func.call @__kir_str_concat(%name, %colon) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %ncm = func.call @__kir_str_concat(%nc, %message) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  cf.br ^done(%ncm : !llvm.ptr)
^other:
  "llvm.intr.trap"() : () -> ()
  llvm.unreachable
^done(%r: !llvm.ptr):
  return %r : !llvm.ptr
}

func.func private @__kir_str_concat(%a: !llvm.ptr, %b: !llvm.ptr) -> !llvm.ptr {
  %na = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %nb = func.call @__kir_len(%b) : (!llvm.ptr) -> i32
  %la = arith.extui %na : i32 to i64
  %lb = arith.extui %nb : i32 to i64
  %n = arith.addi %la, %lb : i64
  %s = func.call @__kir_str_new(%n) : (i64) -> !llvm.ptr
  %to = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %then = llvm.getelementptr %to[%la] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %ta = llvm.getelementptr %a[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %tb = llvm.getelementptr %b[8] : (!llvm.ptr) -> !llvm.ptr, i8
  "llvm.intr.memmove"(%to, %ta, %la) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
  "llvm.intr.memmove"(%then, %tb, %lb) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
  return %s : !llvm.ptr
}

// an ASCII letter in lower case; a byte past ASCII traps, for what its other case is is not known here
func.func private @__kir_lower(%c: i8) -> i8 {
  %c0 = arith.constant 0 : i8
  %a = arith.constant 65 : i8
  %n = arith.constant 26 : i8
  %d = arith.constant 32 : i8
  %past = arith.cmpi slt, %c, %c0 : i8
  cf.cond_br %past, ^trap, ^ascii
^trap:
  "llvm.intr.trap"() : () -> ()
  llvm.unreachable
^ascii:
  %i = arith.subi %c, %a : i8
  %upper = arith.cmpi ult, %i, %n : i8
  %l = arith.addi %c, %d : i8
  %r = arith.select %upper, %l, %c : i8
  return %r : i8
}

// whether the n bytes at a and at b are the same, an ASCII letter in either case the same when %either
func.func private @__kir_bytes_eq(%a: !llvm.ptr, %b: !llvm.ptr, %n: i64, %either: i1) -> i1 {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %true = arith.constant true
  %false = arith.constant false
  cf.br ^next(%c0 : i64)
^next(%i: i64):
  %more = arith.cmpi slt, %i, %n : i64
  cf.cond_br %more, ^look, ^done(%true : i1)
^look:
  %ap = llvm.getelementptr %a[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %bp = llvm.getelementptr %b[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %ca = llvm.load %ap : !llvm.ptr -> i8
  %cb = llvm.load %bp : !llvm.ptr -> i8
  %i1 = arith.addi %i, %c1 : i64
  %same = arith.cmpi eq, %ca, %cb : i8
  cf.cond_br %same, ^next(%i1 : i64), ^differ
^differ:
  cf.cond_br %either, ^fold, ^done(%false : i1)
^fold:
  %la = func.call @__kir_lower(%ca) : (i8) -> i8
  %lb = func.call @__kir_lower(%cb) : (i8) -> i8
  %folded = arith.cmpi eq, %la, %lb : i8
  cf.cond_br %folded, ^next(%i1 : i64), ^done(%false : i1)
^done(%r: i1):
  return %r : i1
}

// the first place of sub in s from `from` on, or -1
func.func private @__kir_find(%s: !llvm.ptr, %sub: !llvm.ptr, %from: i32, %either: i1) -> i32 {
  %sn32 = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %mn32 = func.call @__kir_len(%sub) : (!llvm.ptr) -> i32
  %sn = arith.extui %sn32 : i32 to i64
  %mn = arith.extui %mn32 : i32 to i64
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %none = arith.constant -1 : i64
  %f = arith.extsi %from : i32 to i64
  %start = arith.maxsi %f, %c0 : i64
  %text = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %part = llvm.getelementptr %sub[8] : (!llvm.ptr) -> !llvm.ptr, i8
  cf.br ^next(%start : i64)
^next(%i: i64):
  %end = arith.addi %i, %mn : i64
  %fits = arith.cmpi sle, %end, %sn : i64
  cf.cond_br %fits, ^look, ^done(%none : i64)
^look:
  %at = llvm.getelementptr %text[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %here = func.call @__kir_bytes_eq(%at, %part, %mn, %either) : (!llvm.ptr, !llvm.ptr, i64, i1) -> i1
  %i1 = arith.addi %i, %c1 : i64
  cf.cond_br %here, ^done(%i : i64), ^next(%i1 : i64)
^done(%r: i64):
  %r32 = arith.trunci %r : i64 to i32
  return %r32 : i32
}
func.func private @__kir_contains(%s: !llvm.ptr, %sub: !llvm.ptr, %either: i1) -> i1 {
  %c0 = arith.constant 0 : i32
  %at = func.call @__kir_find(%s, %sub, %c0, %either) : (!llvm.ptr, !llvm.ptr, i32, i1) -> i32
  %is = arith.cmpi sge, %at, %c0 : i32
  return %is : i1
}

// Kotlin's searches.  A `$default` form is given each default it left out as 0 or false, which here is the default.
func.func private @__kir_index_of(%s: !llvm.ptr, %sub: !llvm.ptr, %from: i32, %either: i1, %mask: i32, %marker: !llvm.ptr) -> i32
    attributes {kir.names = ["kotlin.text.indexOf$default(kotlin.CharSequence,kotlin.String,kotlin.Int,kotlin.Boolean,kotlin.Int,kotlin.Any?)"]} {
  %t = func.call @__kir_text(%s) : (!llvm.ptr) -> !llvm.ptr
  %r = func.call @__kir_find(%t, %sub, %from, %either) : (!llvm.ptr, !llvm.ptr, i32, i1) -> i32
  return %r : i32
}
func.func private @__kir_index_of_char(%s: !llvm.ptr, %c: i16, %from: i32, %either: i1, %mask: i32, %marker: !llvm.ptr) -> i32
    attributes {kir.names = ["kotlin.text.indexOf$default(kotlin.CharSequence,kotlin.Char,kotlin.Int,kotlin.Boolean,kotlin.Int,kotlin.Any?)"]} {
  %t = func.call @__kir_text(%s) : (!llvm.ptr) -> !llvm.ptr
  %sub = func.call @__kir_char_to_str(%c) : (i16) -> !llvm.ptr
  %r = func.call @__kir_find(%t, %sub, %from, %either) : (!llvm.ptr, !llvm.ptr, i32, i1) -> i32
  return %r : i32
}
func.func private @__kir_text_contains(%s: !llvm.ptr, %sub: !llvm.ptr, %either: i1) -> i1
    attributes {kir.names = ["kotlin.text.contains(kotlin.CharSequence,kotlin.CharSequence,kotlin.Boolean)"]} {
  %t = func.call @__kir_text(%s) : (!llvm.ptr) -> !llvm.ptr
  %u = func.call @__kir_text(%sub) : (!llvm.ptr) -> !llvm.ptr
  %r = func.call @__kir_contains(%t, %u, %either) : (!llvm.ptr, !llvm.ptr, i1) -> i1
  return %r : i1
}
func.func private @__kir_text_contains_default(%s: !llvm.ptr, %sub: !llvm.ptr, %either: i1, %mask: i32, %marker: !llvm.ptr) -> i1
    attributes {kir.names = ["kotlin.text.contains$default(kotlin.CharSequence,kotlin.CharSequence,kotlin.Boolean,kotlin.Int,kotlin.Any?)"]} {
  %r = func.call @__kir_text_contains(%s, %sub, %either) : (!llvm.ptr, !llvm.ptr, i1) -> i1
  return %r : i1
}
func.func private @__kir_text_contains_char(%s: !llvm.ptr, %c: i16, %either: i1, %mask: i32, %marker: !llvm.ptr) -> i1
    attributes {kir.names = ["kotlin.text.contains$default(kotlin.CharSequence,kotlin.Char,kotlin.Boolean,kotlin.Int,kotlin.Any?)"]} {
  %sub = func.call @__kir_char_to_str(%c) : (i16) -> !llvm.ptr
  %r = func.call @__kir_text_contains(%s, %sub, %either) : (!llvm.ptr, !llvm.ptr, i1) -> i1
  return %r : i1
}

// whether `part` stands in s at `at`
func.func private @__kir_stands(%s: !llvm.ptr, %part: !llvm.ptr, %at: i32, %either: i1) -> i1 {
  %sn = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %pn = func.call @__kir_len(%part) : (!llvm.ptr) -> i32
  %c0 = arith.constant 0 : i32
  %false = arith.constant false
  %rest = arith.subi %sn, %at : i32
  %after = arith.cmpi sge, %at, %c0 : i32
  %room = arith.cmpi sge, %rest, %pn : i32
  %fits = arith.andi %after, %room : i1
  cf.cond_br %fits, ^look, ^done(%false : i1)
^look:
  %text = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %sp = llvm.getelementptr %text[%at] : (!llvm.ptr, i32) -> !llvm.ptr, i8
  %pp = llvm.getelementptr %part[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %n = arith.extui %pn : i32 to i64
  %same = func.call @__kir_bytes_eq(%sp, %pp, %n, %either) : (!llvm.ptr, !llvm.ptr, i64, i1) -> i1
  cf.br ^done(%same : i1)
^done(%r: i1):
  return %r : i1
}
func.func private @__kir_starts_with(%s: !llvm.ptr, %part: !llvm.ptr, %either: i1, %mask: i32, %marker: !llvm.ptr) -> i1
    attributes {kir.names = ["kotlin.text.startsWith$default(kotlin.String,kotlin.String,kotlin.Boolean,kotlin.Int,kotlin.Any?)"]} {
  %c0 = arith.constant 0 : i32
  %r = func.call @__kir_stands(%s, %part, %c0, %either) : (!llvm.ptr, !llvm.ptr, i32, i1) -> i1
  return %r : i1
}
func.func private @__kir_starts_with_at(%s: !llvm.ptr, %part: !llvm.ptr, %at: i32, %either: i1, %mask: i32, %marker: !llvm.ptr) -> i1
    attributes {kir.names = ["kotlin.text.startsWith$default(kotlin.String,kotlin.String,kotlin.Int,kotlin.Boolean,kotlin.Int,kotlin.Any?)"]} {
  %r = func.call @__kir_stands(%s, %part, %at, %either) : (!llvm.ptr, !llvm.ptr, i32, i1) -> i1
  return %r : i1
}
func.func private @__kir_ends_with(%s: !llvm.ptr, %part: !llvm.ptr, %either: i1, %mask: i32, %marker: !llvm.ptr) -> i1
    attributes {kir.names = ["kotlin.text.endsWith$default(kotlin.String,kotlin.String,kotlin.Boolean,kotlin.Int,kotlin.Any?)"]} {
  %sn = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %pn = func.call @__kir_len(%part) : (!llvm.ptr) -> i32
  %at = arith.subi %sn, %pn : i32
  %r = func.call @__kir_stands(%s, %part, %at, %either) : (!llvm.ptr, !llvm.ptr, i32, i1) -> i1
  return %r : i1
}

func.func private @__kir_substring(%s: !llvm.ptr, %from: i32, %to: i32) -> !llvm.ptr
    attributes {kir.names = ["kotlin.text.substring(kotlin.String,kotlin.Int,kotlin.Int)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %c0 = arith.constant 0 : i32
  %len = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %a = arith.cmpi sge, %from, %c0 : i32
  %b = arith.cmpi sle, %from, %to : i32
  %c = arith.cmpi sle, %to, %len : i32
  %ab = arith.andi %a, %b : i1
  %in = arith.andi %ab, %c : i1
  cf.cond_br %in, ^cut, ^out
^out:
  %name = llvm.mlir.addressof @__kir_x_text : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_text : !llvm.ptr
  %w0 = llvm.mlir.addressof @__kir_w_begin : !llvm.ptr
  %w1 = llvm.mlir.addressof @__kir_w_end : !llvm.ptr
  %w2 = llvm.mlir.addressof @__kir_w_length : !llvm.ptr
  %sf = func.call @__kir_int_to_str(%from) : (i32) -> !llvm.ptr
  %st = func.call @__kir_int_to_str(%to) : (i32) -> !llvm.ptr
  %sl = func.call @__kir_int_to_str(%len) : (i32) -> !llvm.ptr
  %m0 = func.call @__kir_str_concat(%w0, %sf) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %m1 = func.call @__kir_str_concat(%m0, %w1) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %m2 = func.call @__kir_str_concat(%m1, %st) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %m3 = func.call @__kir_str_concat(%m2, %w2) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %message = func.call @__kir_str_concat(%m3, %sl) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done(%null : !llvm.ptr)
^cut:
  %text = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %p = llvm.getelementptr %text[%from] : (!llvm.ptr, i32) -> !llvm.ptr, i8
  %n32 = arith.subi %to, %from : i32
  %n = arith.extui %n32 : i32 to i64
  %r0 = func.call @__kir_str_of(%p, %n) : (!llvm.ptr, i64) -> !llvm.ptr
  cf.br ^done(%r0 : !llvm.ptr)
^done(%r: !llvm.ptr):
  return %r : !llvm.ptr
}
func.func private @__kir_substring_from(%s: !llvm.ptr, %from: i32) -> !llvm.ptr
    attributes {kir.names = ["kotlin.text.substring(kotlin.String,kotlin.Int)"]} {
  %to = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %r = func.call @__kir_substring(%s, %from, %to) : (!llvm.ptr, i32, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}

func.func private @__kir_char_at(%s: !llvm.ptr, %i: i32) -> i16 attributes {kir.names = ["kotlin.String.get(kotlin.Int)", "kotlin.CharSequence.get(kotlin.Int)"]} {
  %n = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %none = arith.constant 0 : i16
  %in = arith.cmpi ult, %i, %n : i32
  cf.cond_br %in, ^read, ^out
^out:
  %name = llvm.mlir.addressof @__kir_x_text : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_text : !llvm.ptr
  func.call @__kir_throw_bounds(%i, %n, %name, %classes) : (i32, i32, !llvm.ptr, !llvm.ptr) -> ()
  return %none : i16
^read:
  %text = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %p = llvm.getelementptr %text[%i] : (!llvm.ptr, i32) -> !llvm.ptr, i8
  %c = llvm.load %p : !llvm.ptr -> i8
  %w = arith.extui %c : i8 to i16
  return %w : i16
}

// Kotlin's whitespace within ASCII: 9 to 13 and 28 to 32
func.func private @__kir_blank(%c: i8) -> i1 {
  %c5 = arith.constant 5 : i8
  %c9 = arith.constant 9 : i8
  %c28 = arith.constant 28 : i8
  %a = arith.subi %c, %c9 : i8
  %b = arith.subi %c, %c28 : i8
  %ina = arith.cmpi ult, %a, %c5 : i8
  %inb = arith.cmpi ult, %b, %c5 : i8
  %r = arith.ori %ina, %inb : i1
  return %r : i1
}
// the first of s's characters from `at` on, by `step`, that is not whitespace; where there is none, `end`
func.func private @__kir_skip_blank(%s: !llvm.ptr, %at: i32, %end: i32, %step: i32) -> i32 {
  %text = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  cf.br ^next(%at : i32)
^next(%i: i32):
  %over = arith.cmpi eq, %i, %end : i32
  cf.cond_br %over, ^done, ^look
^look:
  %p = llvm.getelementptr %text[%i] : (!llvm.ptr, i32) -> !llvm.ptr, i8
  %c = llvm.load %p : !llvm.ptr -> i8
  %blank = func.call @__kir_blank(%c) : (i8) -> i1
  %j = arith.addi %i, %step : i32
  cf.cond_br %blank, ^next(%j : i32), ^done
^done:
  return %i : i32
}
func.func private @__kir_trim(%s: !llvm.ptr) -> !llvm.ptr attributes {kir.names = ["kotlin.text.trim(kotlin.String)"]} {
  %c0 = arith.constant 0 : i32
  %c1 = arith.constant 1 : i32
  %back = arith.constant -1 : i32
  %n = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %last = arith.subi %n, %c1 : i32
  %from = func.call @__kir_skip_blank(%s, %c0, %n, %c1) : (!llvm.ptr, i32, i32, i32) -> i32
  %before = arith.subi %from, %c1 : i32
  %to0 = func.call @__kir_skip_blank(%s, %last, %before, %back) : (!llvm.ptr, i32, i32, i32) -> i32
  %to = arith.addi %to0, %c1 : i32
  %r = func.call @__kir_substring(%s, %from, %to) : (!llvm.ptr, i32, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}
func.func private @__kir_is_blank(%p: !llvm.ptr) -> i1 attributes {kir.names = ["kotlin.text.isBlank(kotlin.CharSequence)"]} {
  %c0 = arith.constant 0 : i32
  %c1 = arith.constant 1 : i32
  %s = func.call @__kir_text(%p) : (!llvm.ptr) -> !llvm.ptr
  %n = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %at = func.call @__kir_skip_blank(%s, %c0, %n, %c1) : (!llvm.ptr, i32, i32, i32) -> i32
  %r = arith.cmpi eq, %at, %n : i32
  return %r : i1
}
func.func private @__kir_is_not_blank(%p: !llvm.ptr) -> i1 attributes {kir.names = ["kotlin.text.isNotBlank(kotlin.CharSequence)"]} {
  %true = arith.constant true
  %b = func.call @__kir_is_blank(%p) : (!llvm.ptr) -> i1
  %r = arith.xori %b, %true : i1
  return %r : i1
}
func.func private @__kir_is_empty(%p: !llvm.ptr) -> i1 attributes {kir.names = ["kotlin.text.isEmpty(kotlin.CharSequence)"]} {
  %c0 = arith.constant 0 : i32
  %n = func.call @__kir_text_len(%p) : (!llvm.ptr) -> i32
  %r = arith.cmpi eq, %n, %c0 : i32
  return %r : i1
}
func.func private @__kir_is_not_empty(%p: !llvm.ptr) -> i1 attributes {kir.names = ["kotlin.text.isNotEmpty(kotlin.CharSequence)"]} {
  %c0 = arith.constant 0 : i32
  %n = func.call @__kir_text_len(%p) : (!llvm.ptr) -> i32
  %r = arith.cmpi ne, %n, %c0 : i32
  return %r : i1
}

// String.compareTo(other): by unsigned byte (UTF-8 order), then by length
func.func private @__kir_str_compare(%a: !llvm.ptr, %b: !llvm.ptr) -> i32
    attributes {kir.names = ["kotlin.String.compareTo(kotlin.String)"]} {
  %c0 = arith.constant 0 : i32
  %c1 = arith.constant 1 : i32
  %m1 = arith.constant -1 : i32
  %la = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %lb = func.call @__kir_len(%b) : (!llvm.ptr) -> i32
  %alt = arith.cmpi slt, %la, %lb : i32
  %min = arith.select %alt, %la, %lb : i32
  cf.br ^loop(%c0 : i32)
^loop(%i: i32):
  %more = arith.cmpi slt, %i, %min : i32
  cf.cond_br %more, ^body, ^tail
^body:
  %i64 = arith.extsi %i : i32 to i64
  %pa = llvm.getelementptr %a[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %pb = llvm.getelementptr %b[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %qa = llvm.getelementptr %pa[%i64] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %qb = llvm.getelementptr %pb[%i64] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %ba = llvm.load %qa : !llvm.ptr -> i8
  %bb = llvm.load %qb : !llvm.ptr -> i8
  %ua = arith.extui %ba : i8 to i32
  %ub = arith.extui %bb : i8 to i32
  %lt = arith.cmpi ult, %ua, %ub : i32
  %gt = arith.cmpi ugt, %ua, %ub : i32
  cf.cond_br %lt, ^less, ^notlt
^less:
  return %m1 : i32
^notlt:
  cf.cond_br %gt, ^more, ^next
^more:
  return %c1 : i32
^next:
  %ni = arith.addi %i, %c1 : i32
  cf.br ^loop(%ni : i32)
^tail:
  %blt = arith.cmpi slt, %la, %lb : i32
  %bgt = arith.cmpi sgt, %la, %lb : i32
  cf.cond_br %blt, ^less, ^btail
^btail:
  cf.cond_br %bgt, ^more, ^eq
^eq:
  return %c0 : i32
}

func.func private @__kir_str_hash(%s: !llvm.ptr) -> i32 attributes {kir.names = ["kotlin.String.hashCode()"]} {
  %n = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %text = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %c0 = arith.constant 0 : i32
  %c1 = arith.constant 1 : i32
  %c31 = arith.constant 31 : i32
  cf.br ^next(%c0, %c0 : i32, i32)
^next(%i: i32, %h: i32):
  %more = arith.cmpi slt, %i, %n : i32
  cf.cond_br %more, ^add, ^done
^add:
  %p = llvm.getelementptr %text[%i] : (!llvm.ptr, i32) -> !llvm.ptr, i8
  %c8 = llvm.load %p : !llvm.ptr -> i8
  %c = arith.extui %c8 : i8 to i32
  %m = arith.muli %h, %c31 : i32
  %h1 = arith.addi %m, %c : i32
  %i1 = arith.addi %i, %c1 : i32
  cf.br ^next(%i1, %h1 : i32, i32)
^done:
  return %h : i32
}

//===- StringBuilder --------------------------------------------------------===//

func.func private @__kir_sb_room(%room: i32) -> !llvm.ptr attributes {kir.names = ["java.lang.StringBuilder.<init>(kotlin.Int)"]} {
  %c24 = arith.constant 24 : i64
  %c0 = arith.constant 0 : i32
  %c16 = arith.constant 16 : i32
  %id = arith.constant 1073741888 : i32
  %cap = arith.maxsi %room, %c16 : i32
  %n = arith.extui %cap : i32 to i64
  %sb = func.call @__kir_new(%id, %c24) : (i32, i64) -> !llvm.ptr
  %text = func.call @malloc(%n) : (i64) -> !llvm.ptr
  %lp = llvm.getelementptr %sb[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %rp = llvm.getelementptr %sb[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %tp = llvm.getelementptr %sb[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %c0, %lp : i32, !llvm.ptr
  llvm.store %cap, %rp : i32, !llvm.ptr
  llvm.store %text, %tp : !llvm.ptr, !llvm.ptr
  return %sb : !llvm.ptr
}
func.func private @__kir_sb_new() -> !llvm.ptr attributes {kir.names = ["java.lang.StringBuilder.<init>()"]} {
  %c16 = arith.constant 16 : i32
  %sb = func.call @__kir_sb_room(%c16) : (i32) -> !llvm.ptr
  return %sb : !llvm.ptr
}
func.func private @__kir_sb_of(%s: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["java.lang.StringBuilder.<init>(@[FlexibleNullability] kotlin.String?)"]} {
  %sb = func.call @__kir_sb_new() : () -> !llvm.ptr
  %r = func.call @__kir_sb_append(%sb, %s) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  return %r : !llvm.ptr
}
// append a String; the room is doubled until it fits
func.func private @__kir_sb_append(%sb: !llvm.ptr, %s: !llvm.ptr) -> !llvm.ptr {
  %c1 = arith.constant 1 : i32
  %lp = llvm.getelementptr %sb[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %rp = llvm.getelementptr %sb[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %tp = llvm.getelementptr %sb[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %len = llvm.load %lp : !llvm.ptr -> i32
  %room = llvm.load %rp : !llvm.ptr -> i32
  %n = func.call @__kir_len(%s) : (!llvm.ptr) -> i32
  %need = arith.addi %len, %n : i32
  %len64 = arith.extui %len : i32 to i64
  %n64 = arith.extui %n : i32 to i64
  %fits = arith.cmpi sle, %need, %room : i32
  cf.cond_br %fits, ^put, ^more(%room : i32)
^more(%r: i32):
  %r2 = arith.shli %r, %c1 : i32
  %enough = arith.cmpi sge, %r2, %need : i32
  cf.cond_br %enough, ^grow, ^more(%r2 : i32)
^grow:
  %was = llvm.load %tp : !llvm.ptr -> !llvm.ptr
  %size = arith.extui %r2 : i32 to i64
  %text = func.call @malloc(%size) : (i64) -> !llvm.ptr
  "llvm.intr.memmove"(%text, %was, %len64) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
  llvm.store %text, %tp : !llvm.ptr, !llvm.ptr
  llvm.store %r2, %rp : i32, !llvm.ptr
  cf.br ^put
^put:
  %held = llvm.load %tp : !llvm.ptr -> !llvm.ptr
  %to = llvm.getelementptr %held[%len64] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %from = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  "llvm.intr.memmove"(%to, %from, %n64) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
  llvm.store %need, %lp : i32, !llvm.ptr
  return %sb : !llvm.ptr
}
// StringBuilder.setLength(n): the length becomes n, the byte after it NUL
func.func private @__kir_sb_set_len(%sb: !llvm.ptr, %n: i32) -> !llvm.ptr
    attributes {kir.names = ["java.lang.StringBuilder.setLength(kotlin.Int)"]} {
  %lp = llvm.getelementptr %sb[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %tp = llvm.getelementptr %sb[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %held = llvm.load %tp : !llvm.ptr -> !llvm.ptr
  %n64 = arith.extui %n : i32 to i64
  %at = llvm.getelementptr %held[%n64] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %zero = arith.constant 0 : i8
  llvm.store %zero, %at : i8, !llvm.ptr
  llvm.store %n, %lp : i32, !llvm.ptr
  return %sb : !llvm.ptr
}
// StringBuilder.deleteCharAt(index): the bytes after it shift left one
func.func private @__kir_sb_delete(%sb: !llvm.ptr, %index: i32) -> !llvm.ptr
    attributes {kir.names = ["java.lang.StringBuilder.deleteCharAt(kotlin.Int)"]} {
  %lp = llvm.getelementptr %sb[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %tp = llvm.getelementptr %sb[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %len = llvm.load %lp : !llvm.ptr -> i32
  %c1 = arith.constant 1 : i32
  %held = llvm.load %tp : !llvm.ptr -> !llvm.ptr
  %i64 = arith.extui %index : i32 to i64
  %i1 = arith.addi %index, %c1 : i32
  %i164 = arith.extui %i1 : i32 to i64
  %from = llvm.getelementptr %held[%i164] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %to = llvm.getelementptr %held[%i64] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %lenm1 = arith.subi %len, %c1 : i32
  %cnt = arith.subi %lenm1, %index : i32
  %cnt64 = arith.extui %cnt : i32 to i64
  "llvm.intr.memmove"(%to, %from, %cnt64) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
  llvm.store %lenm1, %lp : i32, !llvm.ptr
  %end = llvm.getelementptr %to[%cnt64] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %zero = arith.constant 0 : i8
  llvm.store %zero, %end : i8, !llvm.ptr
  return %sb : !llvm.ptr
}

func.func private @__kir_sb_append_line(%sb: !llvm.ptr, %s: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.text.appendLine(java.lang.StringBuilder,kotlin.String?)"]} {
  %nl = llvm.mlir.addressof @__kir_w_line : !llvm.ptr
  %t = func.call @__kir_to_str(%s) : (!llvm.ptr) -> !llvm.ptr
  %a = func.call @__kir_sb_append(%sb, %t) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %r = func.call @__kir_sb_append(%a, %nl) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  return %r : !llvm.ptr
}
func.func private @__kir_sb_to_string(%sb: !llvm.ptr) -> !llvm.ptr attributes {kir.names = ["java.lang.StringBuilder.toString()"]} {
  %tp = llvm.getelementptr %sb[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %text = llvm.load %tp : !llvm.ptr -> !llvm.ptr
  %n32 = func.call @__kir_len(%sb) : (!llvm.ptr) -> i32
  %n = arith.extui %n32 : i32 to i64
  %s = func.call @__kir_str_of(%text, %n) : (!llvm.ptr, i64) -> !llvm.ptr
  return %s : !llvm.ptr
}
func.func private @__kir_build_string(%f: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.text.buildString(@[ExtensionFunctionType] kotlin.Function1<java.lang.StringBuilder, kotlin.Unit>)"]} {
  %sb = func.call @__kir_sb_new() : () -> !llvm.ptr
  %u = func.call @__kir_invoke1(%f, %sb) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %s = func.call @__kir_sb_to_string(%sb) : (!llvm.ptr) -> !llvm.ptr
  return %s : !llvm.ptr
}

//===- boxes and equality ---------------------------------------------------===//

// a box: its class id, and its value's bits, an integer's extended by its sign, a Char's and a Boolean's by zero
func.func private @__kir_box(%id: i32, %bits: i64) -> !llvm.ptr {
  %c24 = arith.constant 24 : i64
  %p = func.call @__kir_new(%id, %c24) : (i32, i64) -> !llvm.ptr
  %vp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %bits, %vp : i64, !llvm.ptr
  return %p : !llvm.ptr
}

// Kotlin's == on two references: the same object, two Strings of the same characters, two boxes of one kind and the
// same bits.  A class of the module that has an equals(Any?) is dispatched to it before this (KirToStd.cpp equalsCall).
func.func private @__kir_eq(%a: !llvm.ptr, %b: !llvm.ptr) -> i1 {
  %null = llvm.mlir.zero : !llvm.ptr
  %true = arith.constant true
  %false = arith.constant false
  %same = llvm.icmp "eq" %a, %b : !llvm.ptr
  cf.cond_br %same, ^done(%true : i1), ^two
^two:
  %an = llvm.icmp "eq" %a, %null : !llvm.ptr
  %bn = llvm.icmp "eq" %b, %null : !llvm.ptr
  %either = arith.ori %an, %bn : i1
  cf.cond_br %either, ^done(%false : i1), ^kinds
^kinds:
  %ia = llvm.load %a : !llvm.ptr -> i32
  %ib = llvm.load %b : !llvm.ptr -> i32
  %kind = arith.cmpi eq, %ia, %ib : i32
  cf.cond_br %kind, ^values, ^done(%false : i1)
^values:
  %boxes = arith.constant 1073741825 : i32
  %string = arith.constant 1073741856 : i32
  %c8 = arith.constant 8 : i32
  %k = arith.subi %ia, %boxes : i32
  %isbox = arith.cmpi ult, %k, %c8 : i32
  cf.cond_br %isbox, ^box, ^other
^box:
  %ap = llvm.getelementptr %a[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %bp = llvm.getelementptr %b[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %va = llvm.load %ap : !llvm.ptr -> i64
  %vb = llvm.load %bp : !llvm.ptr -> i64
  %equal = arith.cmpi eq, %va, %vb : i64
  cf.br ^done(%equal : i1)
^other:
  %isstr = arith.cmpi eq, %ia, %string : i32
  cf.cond_br %isstr, ^str, ^done(%false : i1)
^str:
  %na = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %nb = func.call @__kir_len(%b) : (!llvm.ptr) -> i32
  %long = arith.cmpi eq, %na, %nb : i32
  cf.cond_br %long, ^chars, ^done(%false : i1)
^chars:
  %n = arith.extui %na : i32 to i64
  %ta = llvm.getelementptr %a[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %tb = llvm.getelementptr %b[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %read = func.call @__kir_bytes_eq(%ta, %tb, %n, %false) : (!llvm.ptr, !llvm.ptr, i64, i1) -> i1
  cf.br ^done(%read : i1)
^done(%r: i1):
  return %r : i1
}

func.func private @__kir_int_hash(%x: i32) -> i32 attributes {kir.names = ["kotlin.Int.hashCode()"]} {
  return %x : i32
}
// the hash of an object whose static type is Any: a String by its bytes, a box by what it holds; a module object by its
// own hashCode() is dispatched apart (--kir-to-std's dispatcher), this is the rest and what has none
func.func private @__kir_any_hash_base(%p: !llvm.ptr) -> i32 {
  %c0b = arith.constant 0 : i32
  %c32_64 = arith.constant 32 : i64
  %zero32 = arith.constant 0 : i32
  %str = arith.constant 1073741856 : i32
  %id = llvm.load %p : !llvm.ptr -> i32
  %isstr = arith.cmpi eq, %id, %str : i32
  cf.cond_br %isstr, ^text, ^box
^text:
  %h = func.call @__kir_str_hash(%p) : (!llvm.ptr) -> i32
  return %h : i32
^box:
  %c1 = arith.constant 1073741825 : i32
  %c2 = arith.constant 1073741826 : i32
  %c3 = arith.constant 1073741827 : i32
  %c4 = arith.constant 1073741828 : i32
  %c5 = arith.constant 1073741829 : i32
  %c6 = arith.constant 1073741830 : i32
  %bits = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %whole = llvm.load %bits : !llvm.ptr -> i64
  %low = arith.trunci %whole : i64 to i32
  %hi = arith.shrui %whole, %c32_64 : i64
  %lx = arith.xori %whole, %hi : i64
  %longh = arith.trunci %lx : i64 to i32
  %isint = arith.cmpi eq, %id, %c1 : i32
  cf.cond_br %isint, ^int, ^more
^int:
  return %low : i32
^more:
  %islong = arith.cmpi eq, %id, %c2 : i32
  cf.cond_br %islong, ^long, ^more2
^long:
  return %longh : i32
^more2:
  %isbool = arith.cmpi eq, %id, %c3 : i32
  cf.cond_br %isbool, ^bool, ^more3
^bool:
  %tv = arith.constant 1231 : i32
  %fv = arith.constant 1237 : i32
  %b = arith.andi %low, %c1 : i32
  %nz = arith.cmpi ne, %b, %zero32 : i32
  %bh = arith.select %nz, %tv, %fv : i32
  return %bh : i32
^more3:
  %ischar = arith.cmpi eq, %id, %c6 : i32
  cf.cond_br %ischar, ^char, ^more4
^char:
  return %low : i32
^more4:
  %isbyte = arith.cmpi eq, %id, %c4 : i32
  %isshort = arith.cmpi eq, %id, %c5 : i32
  %small = arith.ori %isbyte, %isshort : i1
  cf.cond_br %small, ^small, ^none
^small:
  return %low : i32
^none:
  %z = arith.constant 0 : i32
  return %z : i32
}
func.func private @__kir_long_hash(%x: i64) -> i32 attributes {kir.names = ["kotlin.Long.hashCode()"]} {
  %c32 = arith.constant 32 : i64
  %hi = arith.shrui %x, %c32 : i64
  %m = arith.xori %x, %hi : i64
  %r = arith.trunci %m : i64 to i32
  return %r : i32
}
func.func private @__kir_bool_hash(%x: i1) -> i32 attributes {kir.names = ["kotlin.Boolean.hashCode()"]} {
  %t = arith.constant 1231 : i32
  %f = arith.constant 1237 : i32
  %r = arith.select %x, %t, %f : i32
  return %r : i32
}

//===- enums ----------------------------------------------------------------===//
//
// Enum.<init>(name, ordinal) keeps the name at 8 and the ordinal at 4.

func.func private @__kir_enum_init(%e: !llvm.ptr, %name: !llvm.ptr, %ordinal: i32)
    attributes {kir.names = ["kotlin.Enum.<init>(kotlin.String,kotlin.Int)"]} {
  %op = llvm.getelementptr %e[4] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %ordinal, %op : i32, !llvm.ptr
  %np = llvm.getelementptr %e[8] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %name, %np : !llvm.ptr, !llvm.ptr
  return
}
func.func private @__kir_enum_name(%e: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.Enum.<get-name>()", "kotlin.Enum.toString()"]} {
  %np = llvm.getelementptr %e[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %name = llvm.load %np : !llvm.ptr -> !llvm.ptr
  return %name : !llvm.ptr
}
func.func private @__kir_enum_ordinal(%e: !llvm.ptr) -> i32 attributes {kir.names = ["kotlin.Enum.<get-ordinal>()"]} {
  %n = func.call @__kir_len(%e) : (!llvm.ptr) -> i32
  return %n : i32
}
// an enum's hash is its identity's, as the JVM's
func.func private @__kir_identity(%e: !llvm.ptr) -> i32 attributes {kir.names = ["kotlin.Enum.hashCode()"]} {
  %p = llvm.ptrtoint %e : !llvm.ptr to i32
  return %p : i32
}
// enumValueOf: the entry of that name among an enum's `values`
func.func private @__kir_enum_value_of(%values: !llvm.ptr, %name: !llvm.ptr, %class: !llvm.ptr) -> !llvm.ptr {
  %null = llvm.mlir.zero : !llvm.ptr
  %c0 = arith.constant 0 : i32
  %c1 = arith.constant 1 : i32
  %n = func.call @__kir_len(%values) : (!llvm.ptr) -> i32
  %entries = llvm.getelementptr %values[8] : (!llvm.ptr) -> !llvm.ptr, i8
  cf.br ^next(%c0 : i32)
^next(%i: i32):
  %more = arith.cmpi slt, %i, %n : i32
  cf.cond_br %more, ^look, ^none
^look:
  %ep = llvm.getelementptr %entries[%i] : (!llvm.ptr, i32) -> !llvm.ptr, !llvm.ptr
  %e = llvm.load %ep : !llvm.ptr -> !llvm.ptr
  %named = func.call @__kir_enum_name(%e) : (!llvm.ptr) -> !llvm.ptr
  %is = func.call @__kir_eq(%named, %name) : (!llvm.ptr, !llvm.ptr) -> i1
  %i1 = arith.addi %i, %c1 : i32
  cf.cond_br %is, ^done(%e : !llvm.ptr), ^next(%i1 : i32)
^none:
  %w0 = llvm.mlir.addressof @__kir_w_no_enum : !llvm.ptr
  %x = llvm.mlir.addressof @__kir_x_argument : !llvm.ptr
  %xs = llvm.mlir.addressof @__kir_xs_argument : !llvm.ptr
  %m0 = func.call @__kir_str_concat(%w0, %class) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %message = func.call @__kir_str_concat(%m0, %name) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  func.call @__kir_throw(%x, %message, %xs) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done(%null : !llvm.ptr)
^done(%r: !llvm.ptr):
  return %r : !llvm.ptr
}

//===- calling a lambda, and Kotlin's functions that do ---------------------===//

func.func private @__kir_entry(%f: !llvm.ptr) -> !llvm.ptr {
  %ep = llvm.getelementptr %f[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %e = llvm.load %ep : !llvm.ptr -> !llvm.ptr
  return %e : !llvm.ptr
}
func.func private @__kir_invoke0(%f: !llvm.ptr) -> !llvm.ptr attributes {kir.names = ["kotlin.run(kotlin.Function0<R of kotlin.run>)"]} {
  %e = func.call @__kir_entry(%f) : (!llvm.ptr) -> !llvm.ptr
  %r = llvm.call %e(%f) : !llvm.ptr, (!llvm.ptr) -> !llvm.ptr
  return %r : !llvm.ptr
}
func.func private @__kir_invoke1(%f: !llvm.ptr, %x: !llvm.ptr) -> !llvm.ptr {
  %e = func.call @__kir_entry(%f) : (!llvm.ptr) -> !llvm.ptr
  %r = llvm.call %e(%f, %x) : !llvm.ptr, (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  return %r : !llvm.ptr
}
func.func private @__kir_let(%x: !llvm.ptr, %f: !llvm.ptr) -> !llvm.ptr attributes {kir.names = [
    "kotlin.let(T of kotlin.let,kotlin.Function1<T of kotlin.let, R of kotlin.let>)",
    "kotlin.run(T of kotlin.run,@[ExtensionFunctionType] kotlin.Function1<T of kotlin.run, R of kotlin.run>)",
    "kotlin.with(T of kotlin.with,@[ExtensionFunctionType] kotlin.Function1<T of kotlin.with, R of kotlin.with>)"]} {
  %r = func.call @__kir_invoke1(%f, %x) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  return %r : !llvm.ptr
}
func.func private @__kir_also(%x: !llvm.ptr, %f: !llvm.ptr) -> !llvm.ptr attributes {kir.names = [
    "kotlin.also(T of kotlin.also,kotlin.Function1<T of kotlin.also, kotlin.Unit>)",
    "kotlin.apply(T of kotlin.apply,@[ExtensionFunctionType] kotlin.Function1<T of kotlin.apply, kotlin.Unit>)"]} {
  %u = func.call @__kir_invoke1(%f, %x) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  return %x : !llvm.ptr
}
// a predicate's answer: false when it threw, for its box is then none
func.func private @__kir_holds(%f: !llvm.ptr, %x: !llvm.ptr) -> i1 {
  %false = arith.constant false
  %box = func.call @__kir_invoke1(%f, %x) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %threw = func.call @__kir_pending() : () -> i1
  cf.cond_br %threw, ^done(%false : i1), ^read
^read:
  %vp = llvm.getelementptr %box[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %b = llvm.load %vp : !llvm.ptr -> i1
  cf.br ^done(%b : i1)
^done(%r: i1):
  return %r : i1
}
func.func private @__kir_take_if(%x: !llvm.ptr, %f: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.takeIf(T of kotlin.takeIf,kotlin.Function1<T of kotlin.takeIf, kotlin.Boolean>)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %b = func.call @__kir_holds(%f, %x) : (!llvm.ptr, !llvm.ptr) -> i1
  %r = llvm.select %b, %x, %null : i1, !llvm.ptr
  return %r : !llvm.ptr
}
func.func private @__kir_take_unless(%x: !llvm.ptr, %f: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.takeUnless(T of kotlin.takeUnless,kotlin.Function1<T of kotlin.takeUnless, kotlin.Boolean>)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %b = func.call @__kir_holds(%f, %x) : (!llvm.ptr, !llvm.ptr) -> i1
  %r = llvm.select %b, %null, %x : i1, !llvm.ptr
  return %r : !llvm.ptr
}

// The guards: what does not hold throws, its message a constant or a lambda's answer, asked for only then.
func.func private @__kir_throw_lazy(%name: !llvm.ptr, %classes: !llvm.ptr, %f: !llvm.ptr) {
  %said = func.call @__kir_invoke0(%f) : (!llvm.ptr) -> !llvm.ptr
  %threw = func.call @__kir_pending() : () -> i1
  cf.cond_br %threw, ^done, ^throw
^throw:
  %message = func.call @__kir_to_str(%said) : (!llvm.ptr) -> !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done
^done:
  return
}
func.func private @__kir_require(%ok: i1) attributes {kir.names = ["kotlin.require(kotlin.Boolean)"]} {
  cf.cond_br %ok, ^done, ^throw
^throw:
  %name = llvm.mlir.addressof @__kir_x_argument : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_argument : !llvm.ptr
  %message = llvm.mlir.addressof @__kir_w_require : !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done
^done:
  return
}
func.func private @__kir_require_lazy(%ok: i1, %f: !llvm.ptr)
    attributes {kir.names = ["kotlin.require(kotlin.Boolean,kotlin.Function0<kotlin.Any>)"]} {
  cf.cond_br %ok, ^done, ^throw
^throw:
  %name = llvm.mlir.addressof @__kir_x_argument : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_argument : !llvm.ptr
  func.call @__kir_throw_lazy(%name, %classes, %f) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done
^done:
  return
}
func.func private @__kir_check(%ok: i1) attributes {kir.names = ["kotlin.check(kotlin.Boolean)"]} {
  cf.cond_br %ok, ^done, ^throw
^throw:
  %name = llvm.mlir.addressof @__kir_x_state : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_state : !llvm.ptr
  %message = llvm.mlir.addressof @__kir_w_check : !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done
^done:
  return
}
func.func private @__kir_check_lazy(%ok: i1, %f: !llvm.ptr)
    attributes {kir.names = ["kotlin.check(kotlin.Boolean,kotlin.Function0<kotlin.Any>)"]} {
  cf.cond_br %ok, ^done, ^throw
^throw:
  %name = llvm.mlir.addressof @__kir_x_state : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_state : !llvm.ptr
  func.call @__kir_throw_lazy(%name, %classes, %f) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done
^done:
  return
}
func.func private @__kir_require_not_null(%x: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.requireNotNull(T of kotlin.requireNotNull?)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %ok = llvm.icmp "ne" %x, %null : !llvm.ptr
  cf.cond_br %ok, ^done, ^throw
^throw:
  %name = llvm.mlir.addressof @__kir_x_argument : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_argument : !llvm.ptr
  %message = llvm.mlir.addressof @__kir_w_null : !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done
^done:
  return %x : !llvm.ptr
}
func.func private @__kir_require_not_null_lazy(%x: !llvm.ptr, %f: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.requireNotNull(T of kotlin.requireNotNull?,kotlin.Function0<kotlin.Any>)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %ok = llvm.icmp "ne" %x, %null : !llvm.ptr
  cf.cond_br %ok, ^done, ^throw
^throw:
  %name = llvm.mlir.addressof @__kir_x_argument : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_argument : !llvm.ptr
  func.call @__kir_throw_lazy(%name, %classes, %f) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done
^done:
  return %x : !llvm.ptr
}
func.func private @__kir_check_not_null(%x: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.checkNotNull(T of kotlin.checkNotNull?)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %ok = llvm.icmp "ne" %x, %null : !llvm.ptr
  cf.cond_br %ok, ^done, ^throw
^throw:
  %name = llvm.mlir.addressof @__kir_x_state : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_state : !llvm.ptr
  %message = llvm.mlir.addressof @__kir_w_null : !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done
^done:
  return %x : !llvm.ptr
}
func.func private @__kir_check_not_null_lazy(%x: !llvm.ptr, %f: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.checkNotNull(T of kotlin.checkNotNull?,kotlin.Function0<kotlin.Any>)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %ok = llvm.icmp "ne" %x, %null : !llvm.ptr
  cf.cond_br %ok, ^done, ^throw
^throw:
  %name = llvm.mlir.addressof @__kir_x_state : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_state : !llvm.ptr
  func.call @__kir_throw_lazy(%name, %classes, %f) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  cf.br ^done
^done:
  return %x : !llvm.ptr
}
func.func private @__kir_error(%said: !llvm.ptr) attributes {kir.names = ["kotlin.error(kotlin.Any)"]} {
  %name = llvm.mlir.addressof @__kir_x_state : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_state : !llvm.ptr
  %message = func.call @__kir_to_str(%said) : (!llvm.ptr) -> !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  return
}
func.func private @__kir_todo(%reason: !llvm.ptr) attributes {kir.names = ["kotlin.TODO(kotlin.String)"]} {
  %name = llvm.mlir.addressof @__kir_x_todo : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_todo : !llvm.ptr
  %w = llvm.mlir.addressof @__kir_w_todo : !llvm.ptr
  %message = func.call @__kir_str_concat(%w, %reason) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  return
}

//===- Int ranges and the loops over them -----------------------------------===//

func.func private @__kir_progression(%first: i32, %last: i32, %step: i32) -> !llvm.ptr {
  %c32 = arith.constant 32 : i64
  %id = arith.constant 1073741904 : i32
  %p = func.call @__kir_new(%id, %c32) : (i32, i64) -> !llvm.ptr
  %fp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %lp = llvm.getelementptr %p[20] : (!llvm.ptr) -> !llvm.ptr, i8
  %sp = llvm.getelementptr %p[24] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %first, %fp : i32, !llvm.ptr
  llvm.store %last, %lp : i32, !llvm.ptr
  llvm.store %step, %sp : i32, !llvm.ptr
  return %p : !llvm.ptr
}
func.func private @__kir_range_to(%a: i32, %b: i32) -> !llvm.ptr attributes {kir.names = ["kotlin.Int.rangeTo(kotlin.Int)"]} {
  %c1 = arith.constant 1 : i32
  %r = func.call @__kir_progression(%a, %b, %c1) : (i32, i32, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}

func.func private @__kir_char_range_to(%a: i16, %b: i16) -> !llvm.ptr attributes {kir.names = ["kotlin.Char.rangeTo(kotlin.Char)"]} {
  %a32 = arith.extui %a : i16 to i32
  %b32 = arith.extui %b : i16 to i32
  %r = func.call @__kir_range_to(%a32, %b32) : (i32, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}
// a until b is a..b-1, and 1..0 where b has none before it
func.func private @__kir_until(%a: i32, %b: i32) -> !llvm.ptr
    attributes {kir.names = ["kotlin.ranges.until(kotlin.Int,kotlin.Int)", "kotlin.Int.rangeUntil(kotlin.Int)"]} {
  %c0 = arith.constant 0 : i32
  %c1 = arith.constant 1 : i32
  %min = arith.constant -2147483648 : i32
  %none = arith.cmpi eq, %b, %min : i32
  %before = arith.subi %b, %c1 : i32
  %first = arith.select %none, %c1, %a : i32
  %last = arith.select %none, %c0, %before : i32
  %r = func.call @__kir_progression(%first, %last, %c1) : (i32, i32, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}
func.func private @__kir_down_to(%a: i32, %b: i32) -> !llvm.ptr attributes {kir.names = ["kotlin.ranges.downTo(kotlin.Int,kotlin.Int)"]} {
  %down = arith.constant -1 : i32
  %r = func.call @__kir_progression(%a, %b, %down) : (i32, i32, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}
func.func private @__kir_first(%p: !llvm.ptr) -> i32
    attributes {kir.names = ["kotlin.ranges.IntRange.<get-first>()", "kotlin.ranges.IntProgression.<get-first>()"]} {
  %fp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %x = llvm.load %fp : !llvm.ptr -> i32
  return %x : i32
}
func.func private @__kir_last(%p: !llvm.ptr) -> i32
    attributes {kir.names = ["kotlin.ranges.IntRange.<get-last>()", "kotlin.ranges.IntProgression.<get-last>()"]} {
  %lp = llvm.getelementptr %p[20] : (!llvm.ptr) -> !llvm.ptr, i8
  %x = llvm.load %lp : !llvm.ptr -> i32
  return %x : i32
}
func.func private @__kir_step_of(%p: !llvm.ptr) -> i32 attributes {kir.names = ["kotlin.ranges.IntProgression.<get-step>()"]} {
  %sp = llvm.getelementptr %p[24] : (!llvm.ptr) -> !llvm.ptr, i8
  %x = llvm.load %sp : !llvm.ptr -> i32
  return %x : i32
}
func.func private @__kir_range_empty(%p: !llvm.ptr) -> i1 attributes {kir.names = ["kotlin.ranges.IntRange.isEmpty()"]} {
  %a = func.call @__kir_first(%p) : (!llvm.ptr) -> i32
  %b = func.call @__kir_last(%p) : (!llvm.ptr) -> i32
  %r = arith.cmpi sgt, %a, %b : i32
  return %r : i1
}
func.func private @__kir_range_contains(%p: !llvm.ptr, %x: i32) -> i1
    attributes {kir.names = ["kotlin.ranges.IntRange.contains(kotlin.Int)"]} {
  %a = func.call @__kir_first(%p) : (!llvm.ptr) -> i32
  %b = func.call @__kir_last(%p) : (!llvm.ptr) -> i32
  %ge = arith.cmpi sge, %x, %a : i32
  %le = arith.cmpi sle, %x, %b : i32
  %r = arith.andi %ge, %le : i1
  return %r : i1
}
// p step n: the same first, by n in p's direction, to the last that is reached: in 64 bits, where no difference overflows
func.func private @__kir_step(%p: !llvm.ptr, %n: i32) -> !llvm.ptr
    attributes {kir.names = ["kotlin.ranges.step(kotlin.ranges.IntProgression,kotlin.Int)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %c0 = arith.constant 0 : i32
  %z = arith.constant 0 : i64
  %good = arith.cmpi sgt, %n, %c0 : i32
  cf.cond_br %good, ^step, ^bad
^bad:
  %name = llvm.mlir.addressof @__kir_x_argument : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_argument : !llvm.ptr
  %w0 = llvm.mlir.addressof @__kir_w_step : !llvm.ptr
  %w1 = llvm.mlir.addressof @__kir_w_dot : !llvm.ptr
  %sn = func.call @__kir_int_to_str(%n) : (i32) -> !llvm.ptr
  %m0 = func.call @__kir_str_concat(%w0, %sn) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %message = func.call @__kir_str_concat(%m0, %w1) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  return %null : !llvm.ptr
^step:
  %a32 = func.call @__kir_first(%p) : (!llvm.ptr) -> i32
  %b32 = func.call @__kir_last(%p) : (!llvm.ptr) -> i32
  %s = func.call @__kir_step_of(%p) : (!llvm.ptr) -> i32
  %a = arith.extsi %a32 : i32 to i64
  %b = arith.extsi %b32 : i32 to i64
  %by = arith.extsi %n : i32 to i64
  %up = arith.cmpi sgt, %s, %c0 : i32
  %d0 = arith.subi %b, %a : i64
  %d1 = arith.subi %a, %b : i64
  %d = arith.select %up, %d0, %d1 : i64
  %none = arith.cmpi slt, %d, %z : i64
  %over = arith.remsi %d, %by : i64
  %over32 = arith.trunci %over : i64 to i32
  %l0 = arith.subi %b32, %over32 : i32
  %l1 = arith.addi %b32, %over32 : i32
  %l = arith.select %up, %l0, %l1 : i32
  %last = arith.select %none, %b32, %l : i32
  %nn = arith.subi %c0, %n : i32
  %step = arith.select %up, %n, %nn : i32
  %r = func.call @__kir_progression(%a32, %last, %step) : (i32, i32, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}

func.func private @__kir_iterator(%p: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.ranges.IntRange.iterator()", "kotlin.ranges.IntProgression.iterator()"]} {
  %c32 = arith.constant 32 : i64
  %c0 = arith.constant 0 : i32
  %id = arith.constant 1073741905 : i32
  %a = func.call @__kir_first(%p) : (!llvm.ptr) -> i32
  %b = func.call @__kir_last(%p) : (!llvm.ptr) -> i32
  %s = func.call @__kir_step_of(%p) : (!llvm.ptr) -> i32
  %up = arith.cmpi sgt, %s, %c0 : i32
  %le = arith.cmpi sle, %a, %b : i32
  %ge = arith.cmpi sge, %a, %b : i32
  %has = arith.select %up, %le, %ge : i1
  %it = func.call @__kir_new(%id, %c32) : (i32, i64) -> !llvm.ptr
  %np = llvm.getelementptr %it[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %lp = llvm.getelementptr %it[20] : (!llvm.ptr) -> !llvm.ptr, i8
  %sp = llvm.getelementptr %it[24] : (!llvm.ptr) -> !llvm.ptr, i8
  %hp = llvm.getelementptr %it[28] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %a, %np : i32, !llvm.ptr
  llvm.store %b, %lp : i32, !llvm.ptr
  llvm.store %s, %sp : i32, !llvm.ptr
  llvm.store %has, %hp : i1, !llvm.ptr
  return %it : !llvm.ptr
}
func.func private @__kir_array_iterator(%a: !llvm.ptr) -> !llvm.ptr
    attributes {kir.names = ["kotlin.IntArray.iterator()", "kotlin.ByteArray.iterator()"]} {
  %c24 = arith.constant 24 : i64
  %c0 = arith.constant 0 : i32
  %id = arith.constant 1073741906 : i32
  %it = func.call @__kir_new(%id, %c24) : (i32, i64) -> !llvm.ptr
  %ap = llvm.getelementptr %it[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %np = llvm.getelementptr %it[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %a, %ap : !llvm.ptr, !llvm.ptr
  llvm.store %c0, %np : i32, !llvm.ptr
  return %it : !llvm.ptr
}
func.func private @__kir_has_next(%it: !llvm.ptr) -> i1
    attributes {kir.names = ["kotlin.collections.IntIterator.hasNext()", "kotlin.collections.ByteIterator.hasNext()"]} {
  %id = llvm.load %it : !llvm.ptr -> i32
  %np = llvm.getelementptr %it[16] : (!llvm.ptr) -> !llvm.ptr, i8
  cf.switch %id : i32, [default: ^other, 1073741905: ^range, 1073741906: ^array]
^range:
  %hp = llvm.getelementptr %it[28] : (!llvm.ptr) -> !llvm.ptr, i8
  %has = llvm.load %hp : !llvm.ptr -> i1
  return %has : i1
^array:
  %ap = llvm.getelementptr %it[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %a = llvm.load %ap : !llvm.ptr -> !llvm.ptr
  %n = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %i = llvm.load %np : !llvm.ptr -> i32
  %more = arith.cmpi slt, %i, %n : i32
  return %more : i1
^other:
  "llvm.intr.trap"() : () -> ()
  llvm.unreachable
}
func.func private @__kir_next_int(%it: !llvm.ptr) -> i32
    attributes {kir.names = ["kotlin.collections.IntIterator.next()", "kotlin.collections.IntIterator.nextInt()"]} {
  %c0 = arith.constant 0 : i32
  %false = arith.constant false
  %array = arith.constant 1073741906 : i32
  %has = func.call @__kir_has_next(%it) : (!llvm.ptr) -> i1
  %id = llvm.load %it : !llvm.ptr -> i32
  %isarray = arith.cmpi eq, %id, %array : i32
  cf.cond_br %has, ^some, ^none
^none:
  func.call @__kir_no_next() : () -> ()
  return %c0 : i32
^some:
  cf.cond_br %isarray, ^element, ^step
^element:
  %ep = func.call @__kir_advance(%it) : (!llvm.ptr) -> !llvm.ptr
  %x = llvm.load %ep : !llvm.ptr -> i32
  return %x : i32
^step:
  %np = llvm.getelementptr %it[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %lp = llvm.getelementptr %it[20] : (!llvm.ptr) -> !llvm.ptr, i8
  %v = llvm.load %np : !llvm.ptr -> i32
  %l = llvm.load %lp : !llvm.ptr -> i32
  %end = arith.cmpi eq, %v, %l : i32
  cf.cond_br %end, ^over, ^on
^over:
  %hp = llvm.getelementptr %it[28] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %false, %hp : i1, !llvm.ptr
  return %v : i32
^on:
  %sp = llvm.getelementptr %it[24] : (!llvm.ptr) -> !llvm.ptr, i8
  %s = llvm.load %sp : !llvm.ptr -> i32
  %w = arith.addi %v, %s : i32
  llvm.store %w, %np : i32, !llvm.ptr
  return %v : i32
}
func.func private @__kir_next_byte(%it: !llvm.ptr) -> i8 attributes {kir.names = ["kotlin.collections.ByteIterator.next()"]} {
  %c0 = arith.constant 0 : i8
  %has = func.call @__kir_has_next(%it) : (!llvm.ptr) -> i1
  cf.cond_br %has, ^some, ^none
^none:
  func.call @__kir_no_next() : () -> ()
  return %c0 : i8
^some:
  %ep = func.call @__kir_advance(%it) : (!llvm.ptr) -> !llvm.ptr
  %x = llvm.load %ep : !llvm.ptr -> i8
  return %x : i8
}
// an array's iterator moved past the element whose address this is
func.func private @__kir_advance(%it: !llvm.ptr) -> !llvm.ptr {
  %c1 = arith.constant 1 : i32
  %ap = llvm.getelementptr %it[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %np = llvm.getelementptr %it[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %a = llvm.load %ap : !llvm.ptr -> !llvm.ptr
  %i = llvm.load %np : !llvm.ptr -> i32
  %j = arith.addi %i, %c1 : i32
  llvm.store %j, %np : i32, !llvm.ptr
  %ep = func.call @__kir_element(%a, %i) : (!llvm.ptr, i32) -> !llvm.ptr
  return %ep : !llvm.ptr
}
func.func private @__kir_no_next() {
  %null = llvm.mlir.zero : !llvm.ptr
  %name = llvm.mlir.addressof @__kir_x_element : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_element : !llvm.ptr
  func.call @__kir_throw(%name, %null, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  return
}
func.func private @__kir_repeat(%n: i32, %f: !llvm.ptr)
    attributes {kir.names = ["kotlin.repeat(kotlin.Int,kotlin.Function1<kotlin.Int, kotlin.Unit>)"]} {
  %c0 = arith.constant 0 : i32
  %c1 = arith.constant 1 : i32
  %id = arith.constant 1073741825 : i32
  %e = func.call @__kir_entry(%f) : (!llvm.ptr) -> !llvm.ptr
  cf.br ^next(%c0 : i32)
^next(%i: i32):
  %more = arith.cmpi slt, %i, %n : i32
  cf.cond_br %more, ^call, ^done
^call:
  %bits = arith.extsi %i : i32 to i64
  %x = func.call @__kir_box(%id, %bits) : (i32, i64) -> !llvm.ptr
  %u = llvm.call %e(%f, %x) : !llvm.ptr, (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %threw = func.call @__kir_pending() : () -> i1
  %i1 = arith.addi %i, %c1 : i32
  cf.cond_br %threw, ^done, ^next(%i1 : i32)
^done:
  return
}

//===- arrays ---------------------------------------------------------------===//

// the log2 of an array's element's bytes: the last digit of its class id
func.func private @__kir_shift(%a: !llvm.ptr) -> i64 {
  %c15 = arith.constant 15 : i32
  %id = llvm.load %a : !llvm.ptr -> i32
  %s = arith.andi %id, %c15 : i32
  %r = arith.extui %s : i32 to i64
  return %r : i64
}
func.func private @__kir_element(%a: !llvm.ptr, %i: i32) -> !llvm.ptr {
  %s = func.call @__kir_shift(%a) : (!llvm.ptr) -> i64
  %w = arith.extsi %i : i32 to i64
  %at = arith.shli %w, %s : i64
  %first = llvm.getelementptr %a[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %p = llvm.getelementptr %first[%at] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  return %p : !llvm.ptr
}
// a new array of the class `id`, of n zeros or nulls
func.func private @__kir_new_array(%n: i32, %id: i32) -> !llvm.ptr {
  %null = llvm.mlir.zero : !llvm.ptr
  %c0 = arith.constant 0 : i32
  %c8 = arith.constant 8 : i64
  %c15 = arith.constant 15 : i32
  %zero = arith.constant 0 : i8
  %good = arith.cmpi sge, %n, %c0 : i32
  cf.cond_br %good, ^make, ^bad
^bad:
  %name = llvm.mlir.addressof @__kir_x_size : !llvm.ptr
  %classes = llvm.mlir.addressof @__kir_xs_size : !llvm.ptr
  %message = func.call @__kir_int_to_str(%n) : (i32) -> !llvm.ptr
  func.call @__kir_throw(%name, %message, %classes) : (!llvm.ptr, !llvm.ptr, !llvm.ptr) -> ()
  return %null : !llvm.ptr
^make:
  %s32 = arith.andi %id, %c15 : i32
  %s = arith.extui %s32 : i32 to i64
  %n64 = arith.extui %n : i32 to i64
  %bytes = arith.shli %n64, %s : i64
  %size = arith.addi %bytes, %c8 : i64
  %a = func.call @__kir_new(%id, %size) : (i32, i64) -> !llvm.ptr
  %lp = llvm.getelementptr %a[4] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %n, %lp : i32, !llvm.ptr
  %first = llvm.getelementptr %a[8] : (!llvm.ptr) -> !llvm.ptr, i8
  "llvm.intr.memset"(%first, %zero, %bytes) <{isVolatile = false}> : (!llvm.ptr, i8, i64) -> ()
  return %a : !llvm.ptr
}
func.func private @__kir_array_of_nulls(%n: i32) -> !llvm.ptr attributes {kir.names = ["kotlin.arrayOfNulls(kotlin.Int)"]} {
  %id = arith.constant 1073742595 : i32
  %a = func.call @__kir_new_array(%n, %id) : (i32, i32) -> !llvm.ptr
  return %a : !llvm.ptr
}
// Array(n) { init(it) } of the class `id`: a reference is kept, a primitive's bits are taken out of its box
func.func private @__kir_array_init(%n: i32, %f: !llvm.ptr, %id: i32) -> !llvm.ptr {
  %c0 = arith.constant 0 : i32
  %c1 = arith.constant 1 : i32
  %one = arith.constant 1 : i64
  %int = arith.constant 1073741825 : i32
  %refs = arith.constant 1073742595 : i32
  %isref = arith.cmpi eq, %id, %refs : i32
  %e = func.call @__kir_entry(%f) : (!llvm.ptr) -> !llvm.ptr
  %a = func.call @__kir_new_array(%n, %id) : (i32, i32) -> !llvm.ptr
  cf.br ^next(%c0 : i32)
^next(%i: i32):
  %more = arith.cmpi slt, %i, %n : i32
  cf.cond_br %more, ^call, ^done
^call:
  %bits = arith.extsi %i : i32 to i64
  %x = func.call @__kir_box(%int, %bits) : (i32, i64) -> !llvm.ptr
  %v = llvm.call %e(%f, %x) : !llvm.ptr, (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  %threw = func.call @__kir_pending() : () -> i1
  %i1 = arith.addi %i, %c1 : i32
  cf.cond_br %threw, ^done, ^keep
^keep:
  %ep = func.call @__kir_element(%a, %i) : (!llvm.ptr, i32) -> !llvm.ptr
  cf.cond_br %isref, ^ref, ^bits
^ref:
  llvm.store %v, %ep : !llvm.ptr, !llvm.ptr
  cf.br ^next(%i1 : i32)
^bits:
  %vp = llvm.getelementptr %v[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %s = func.call @__kir_shift(%a) : (!llvm.ptr) -> i64
  %width = arith.shli %one, %s : i64
  "llvm.intr.memmove"(%ep, %vp, %width) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
  cf.br ^next(%i1 : i32)
^done:
  return %a : !llvm.ptr
}

// whether from <= to within n, else the exception for the first of them that is not; what it says is this runtime's
func.func private @__kir_within(%from: i32, %to: i32, %n: i32) -> i1 {
  %c0 = arith.constant 0 : i32
  %a = arith.cmpi sge, %from, %c0 : i32
  %b = arith.cmpi sle, %from, %to : i32
  %c = arith.cmpi sle, %to, %n : i32
  %ab = arith.andi %a, %b : i1
  %in = arith.andi %ab, %c : i1
  cf.cond_br %in, ^done, ^out
^out:
  %at = arith.select %ab, %to, %from : i32
  func.call @__kir_throw_index(%at, %n) : (i32, i32) -> ()
  cf.br ^done
^done:
  return %in : i1
}
// the elements [from, to) of one array into another of its class, from `at` on; the two may be one
func.func private @__kir_copy_into(%a: !llvm.ptr, %b: !llvm.ptr, %at: i32, %from: i32, %to: i32) -> !llvm.ptr
    attributes {kir.names = [
    "kotlin.collections.copyInto(kotlin.Array<out T of kotlin.collections.copyInto>,kotlin.Array<T of kotlin.collections.copyInto>,kotlin.Int,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyInto(kotlin.BooleanArray,kotlin.BooleanArray,kotlin.Int,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyInto(kotlin.ByteArray,kotlin.ByteArray,kotlin.Int,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyInto(kotlin.CharArray,kotlin.CharArray,kotlin.Int,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyInto(kotlin.ShortArray,kotlin.ShortArray,kotlin.Int,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyInto(kotlin.IntArray,kotlin.IntArray,kotlin.Int,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyInto(kotlin.LongArray,kotlin.LongArray,kotlin.Int,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyInto(kotlin.FloatArray,kotlin.FloatArray,kotlin.Int,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyInto(kotlin.DoubleArray,kotlin.DoubleArray,kotlin.Int,kotlin.Int,kotlin.Int)"]} {
  %na = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %nb = func.call @__kir_len(%b) : (!llvm.ptr) -> i32
  %ina = func.call @__kir_within(%from, %to, %na) : (i32, i32, i32) -> i1
  cf.cond_br %ina, ^target, ^done
^target:
  %n = arith.subi %to, %from : i32
  %end = arith.addi %at, %n : i32
  %inb = func.call @__kir_within(%at, %end, %nb) : (i32, i32, i32) -> i1
  cf.cond_br %inb, ^copy, ^done
^copy:
  %ap = func.call @__kir_element(%a, %from) : (!llvm.ptr, i32) -> !llvm.ptr
  %bp = func.call @__kir_element(%b, %at) : (!llvm.ptr, i32) -> !llvm.ptr
  %s = func.call @__kir_shift(%a) : (!llvm.ptr) -> i64
  %n64 = arith.extui %n : i32 to i64
  %bytes = arith.shli %n64, %s : i64
  "llvm.intr.memmove"(%bp, %ap, %bytes) <{isVolatile = false}> : (!llvm.ptr, !llvm.ptr, i64) -> ()
  cf.br ^done
^done:
  return %b : !llvm.ptr
}
func.func private @__kir_copy_into_default(%a: !llvm.ptr, %b: !llvm.ptr, %at: i32, %from: i32, %to: i32, %mask: i32, %marker: !llvm.ptr)
    -> !llvm.ptr attributes {kir.names = [
    "kotlin.collections.copyInto$default(kotlin.Array<out T of kotlin.collections.copyInto>,kotlin.Array<T of kotlin.collections.copyInto>,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)",
    "kotlin.collections.copyInto$default(kotlin.BooleanArray,kotlin.BooleanArray,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)",
    "kotlin.collections.copyInto$default(kotlin.ByteArray,kotlin.ByteArray,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)",
    "kotlin.collections.copyInto$default(kotlin.CharArray,kotlin.CharArray,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)",
    "kotlin.collections.copyInto$default(kotlin.ShortArray,kotlin.ShortArray,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)",
    "kotlin.collections.copyInto$default(kotlin.IntArray,kotlin.IntArray,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)",
    "kotlin.collections.copyInto$default(kotlin.LongArray,kotlin.LongArray,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)",
    "kotlin.collections.copyInto$default(kotlin.FloatArray,kotlin.FloatArray,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)",
    "kotlin.collections.copyInto$default(kotlin.DoubleArray,kotlin.DoubleArray,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)"]} {
  %end = func.call @__kir_default_end(%a, %to, %mask) : (!llvm.ptr, i32, i32) -> i32
  %r = func.call @__kir_copy_into(%a, %b, %at, %from, %end) : (!llvm.ptr, !llvm.ptr, i32, i32, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}
// an end that was left out is the array's: the fourth of the function's parameters, bit 3 of its mask
func.func private @__kir_default_end(%a: !llvm.ptr, %to: i32, %mask: i32) -> i32 {
  %c0 = arith.constant 0 : i32
  %c8 = arith.constant 8 : i32
  %bit = arith.andi %mask, %c8 : i32
  %given = arith.cmpi eq, %bit, %c0 : i32
  %n = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %r = arith.select %given, %to, %n : i32
  return %r : i32
}
// a new array of a's class with n elements: a's from `from` on, as many as both have, then zeros or nulls
func.func private @__kir_copy_from(%a: !llvm.ptr, %from: i32, %n: i32) -> !llvm.ptr {
  %c0 = arith.constant 0 : i32
  %id = llvm.load %a : !llvm.ptr -> i32
  %b = func.call @__kir_new_array(%n, %id) : (i32, i32) -> !llvm.ptr
  %threw = func.call @__kir_pending() : () -> i1
  cf.cond_br %threw, ^done, ^copy
^copy:
  %na = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %end = arith.addi %from, %n : i32
  %to = arith.minsi %end, %na : i32
  %r = func.call @__kir_copy_into(%a, %b, %c0, %from, %to) : (!llvm.ptr, !llvm.ptr, i32, i32, i32) -> !llvm.ptr
  cf.br ^done
^done:
  return %b : !llvm.ptr
}
func.func private @__kir_array_clone(%a: !llvm.ptr) -> !llvm.ptr attributes {kir.names = [
    "kotlin.Array.clone()", "kotlin.BooleanArray.clone()", "kotlin.ByteArray.clone()", "kotlin.CharArray.clone()",
    "kotlin.ShortArray.clone()", "kotlin.IntArray.clone()", "kotlin.LongArray.clone()", "kotlin.FloatArray.clone()",
    "kotlin.DoubleArray.clone()", "kotlin.collections.copyOf(kotlin.Array<T of kotlin.collections.copyOf>)",
    "kotlin.collections.copyOf(kotlin.BooleanArray)", "kotlin.collections.copyOf(kotlin.ByteArray)",
    "kotlin.collections.copyOf(kotlin.CharArray)", "kotlin.collections.copyOf(kotlin.ShortArray)",
    "kotlin.collections.copyOf(kotlin.IntArray)", "kotlin.collections.copyOf(kotlin.LongArray)",
    "kotlin.collections.copyOf(kotlin.FloatArray)", "kotlin.collections.copyOf(kotlin.DoubleArray)"]} {
  %c0 = arith.constant 0 : i32
  %n = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %b = func.call @__kir_copy_from(%a, %c0, %n) : (!llvm.ptr, i32, i32) -> !llvm.ptr
  return %b : !llvm.ptr
}
func.func private @__kir_copy_of(%a: !llvm.ptr, %n: i32) -> !llvm.ptr attributes {kir.names = [
    "kotlin.collections.copyOf(kotlin.Array<T of kotlin.collections.copyOf>,kotlin.Int)",
    "kotlin.collections.copyOf(kotlin.BooleanArray,kotlin.Int)",
    "kotlin.collections.copyOf(kotlin.ByteArray,kotlin.Int)",
    "kotlin.collections.copyOf(kotlin.CharArray,kotlin.Int)",
    "kotlin.collections.copyOf(kotlin.ShortArray,kotlin.Int)",
    "kotlin.collections.copyOf(kotlin.IntArray,kotlin.Int)",
    "kotlin.collections.copyOf(kotlin.LongArray,kotlin.Int)",
    "kotlin.collections.copyOf(kotlin.FloatArray,kotlin.Int)",
    "kotlin.collections.copyOf(kotlin.DoubleArray,kotlin.Int)"]} {
  %c0 = arith.constant 0 : i32
  %b = func.call @__kir_copy_from(%a, %c0, %n) : (!llvm.ptr, i32, i32) -> !llvm.ptr
  return %b : !llvm.ptr
}
func.func private @__kir_copy_of_range(%a: !llvm.ptr, %from: i32, %to: i32) -> !llvm.ptr attributes {kir.names = [
    "kotlin.collections.copyOfRange(kotlin.Array<T of kotlin.collections.copyOfRange>,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyOfRange(kotlin.BooleanArray,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyOfRange(kotlin.ByteArray,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyOfRange(kotlin.CharArray,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyOfRange(kotlin.ShortArray,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyOfRange(kotlin.IntArray,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyOfRange(kotlin.LongArray,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyOfRange(kotlin.FloatArray,kotlin.Int,kotlin.Int)",
    "kotlin.collections.copyOfRange(kotlin.DoubleArray,kotlin.Int,kotlin.Int)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %na = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %in = func.call @__kir_within(%from, %to, %na) : (i32, i32, i32) -> i1
  cf.cond_br %in, ^copy, ^done(%null : !llvm.ptr)
^copy:
  %n = arith.subi %to, %from : i32
  %b = func.call @__kir_copy_from(%a, %from, %n) : (!llvm.ptr, i32, i32) -> !llvm.ptr
  cf.br ^done(%b : !llvm.ptr)
^done(%r: !llvm.ptr):
  return %r : !llvm.ptr
}
func.func private @__kir_fill_bytes(%a: !llvm.ptr, %x: i8, %from: i32, %to: i32)
    attributes {kir.names = ["kotlin.collections.fill(kotlin.ByteArray,kotlin.Byte,kotlin.Int,kotlin.Int)"]} {
  %n = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %in = func.call @__kir_within(%from, %to, %n) : (i32, i32, i32) -> i1
  cf.cond_br %in, ^fill, ^done
^fill:
  %p = func.call @__kir_element(%a, %from) : (!llvm.ptr, i32) -> !llvm.ptr
  %m = arith.subi %to, %from : i32
  %bytes = arith.extui %m : i32 to i64
  "llvm.intr.memset"(%p, %x, %bytes) <{isVolatile = false}> : (!llvm.ptr, i8, i64) -> ()
  cf.br ^done
^done:
  return
}
func.func private @__kir_fill_bytes_default(%a: !llvm.ptr, %x: i8, %from: i32, %to: i32, %mask: i32, %marker: !llvm.ptr) attributes {kir.names = [
    "kotlin.collections.fill$default(kotlin.ByteArray,kotlin.Byte,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)"]} {
  %c1 = arith.constant 1 : i32
  %bits = arith.shli %mask, %c1 : i32
  %end = func.call @__kir_default_end(%a, %to, %bits) : (!llvm.ptr, i32, i32) -> i32
  func.call @__kir_fill_bytes(%a, %x, %from, %end) : (!llvm.ptr, i8, i32, i32) -> ()
  return
}
// contentEquals of two arrays of Bytes, or two nulls
func.func private @__kir_same_bytes(%a: !llvm.ptr, %b: !llvm.ptr) -> i1
    attributes {kir.names = ["kotlin.collections.contentEquals(kotlin.ByteArray?,kotlin.ByteArray?)"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %false = arith.constant false
  %one = llvm.icmp "eq" %a, %b : !llvm.ptr
  cf.cond_br %one, ^done(%one : i1), ^two
^two:
  %an = llvm.icmp "eq" %a, %null : !llvm.ptr
  %bn = llvm.icmp "eq" %b, %null : !llvm.ptr
  %either = arith.ori %an, %bn : i1
  cf.cond_br %either, ^done(%false : i1), ^sizes
^sizes:
  %na = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %nb = func.call @__kir_len(%b) : (!llvm.ptr) -> i32
  %size = arith.cmpi eq, %na, %nb : i32
  cf.cond_br %size, ^bytes, ^done(%false : i1)
^bytes:
  %n = arith.extui %na : i32 to i64
  %ap = llvm.getelementptr %a[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %bp = llvm.getelementptr %b[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %same = func.call @__kir_bytes_eq(%ap, %bp, %n, %false) : (!llvm.ptr, !llvm.ptr, i64, i1) -> i1
  cf.br ^done(%same : i1)
^done(%r: i1):
  return %r : i1
}
func.func private @__kir_last_index(%a: !llvm.ptr) -> i32 attributes {kir.names = [
    "kotlin.collections.<get-lastIndex>(kotlin.Array<out T of kotlin.collections.<get-lastIndex>>)",
    "kotlin.collections.<get-lastIndex>(kotlin.BooleanArray)",
    "kotlin.collections.<get-lastIndex>(kotlin.ByteArray)", "kotlin.collections.<get-lastIndex>(kotlin.CharArray)",
    "kotlin.collections.<get-lastIndex>(kotlin.ShortArray)", "kotlin.collections.<get-lastIndex>(kotlin.IntArray)",
    "kotlin.collections.<get-lastIndex>(kotlin.LongArray)", "kotlin.collections.<get-lastIndex>(kotlin.FloatArray)",
    "kotlin.collections.<get-lastIndex>(kotlin.DoubleArray)"]} {
  %c1 = arith.constant 1 : i32
  %n = func.call @__kir_len(%a) : (!llvm.ptr) -> i32
  %r = arith.subi %n, %c1 : i32
  return %r : i32
}
func.func private @__kir_indices(%a: !llvm.ptr) -> !llvm.ptr attributes {kir.names = [
    "kotlin.collections.<get-indices>(kotlin.Array<out T of kotlin.collections.<get-indices>>)",
    "kotlin.collections.<get-indices>(kotlin.BooleanArray)", "kotlin.collections.<get-indices>(kotlin.ByteArray)",
    "kotlin.collections.<get-indices>(kotlin.CharArray)", "kotlin.collections.<get-indices>(kotlin.ShortArray)",
    "kotlin.collections.<get-indices>(kotlin.IntArray)", "kotlin.collections.<get-indices>(kotlin.LongArray)",
    "kotlin.collections.<get-indices>(kotlin.FloatArray)", "kotlin.collections.<get-indices>(kotlin.DoubleArray)"]} {
  %c0 = arith.constant 0 : i32
  %last = func.call @__kir_last_index(%a) : (!llvm.ptr) -> i32
  %r = func.call @__kir_range_to(%c0, %last) : (i32, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}

//===- numbers --------------------------------------------------------------===//

// 32 for 0, as the JVM's Integer.numberOfTrailingZeros
func.func private @__kir_trailing_zeros(%x: i32) -> i32 attributes {kir.names = ["kotlin.countTrailingZeroBits(kotlin.Int)"]} {
  %n = "llvm.intr.cttz"(%x) <{is_zero_poison = false}> : (i32) -> i32
  return %n : i32
}

func.func private @__kir_min_int(%a: i32, %b: i32) -> i32
    attributes {kir.names = [
    "kotlin.comparisons.minOf(kotlin.Int,kotlin.Int)", "kotlin.math.min(kotlin.Int,kotlin.Int)"]} {
  %r = arith.minsi %a, %b : i32
  return %r : i32
}
func.func private @__kir_min_long(%a: i64, %b: i64) -> i64
    attributes {kir.names = [
    "kotlin.comparisons.minOf(kotlin.Long,kotlin.Long)", "kotlin.math.min(kotlin.Long,kotlin.Long)"]} {
  %r = arith.minsi %a, %b : i64
  return %r : i64
}
func.func private @__kir_max_int(%a: i32, %b: i32) -> i32
    attributes {kir.names = [
    "kotlin.comparisons.maxOf(kotlin.Int,kotlin.Int)", "kotlin.math.max(kotlin.Int,kotlin.Int)"]} {
  %r = arith.maxsi %a, %b : i32
  return %r : i32
}
func.func private @__kir_max_long(%a: i64, %b: i64) -> i64
    attributes {kir.names = [
    "kotlin.comparisons.maxOf(kotlin.Long,kotlin.Long)", "kotlin.math.max(kotlin.Long,kotlin.Long)"]} {
  %r = arith.maxsi %a, %b : i64
  return %r : i64
}

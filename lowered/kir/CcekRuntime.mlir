// The runtime of the kir lowering's CCEK context (lib/Dialect/KirToStd.cpp): the Element a Key finds.
//
// A context is a pointer, null when empty.  Every object begins with its i32 class id and has its key in the
// pointer at byte 8.  A node of a context (class id 1) is 32 bytes: id, key at 8, element at 16, next at 24.
// `__kir_ctx_plus` adds a context's elements before another's (Kotlin's CoroutineContext.plus); `__kir_ctx_get`
// walks them and answers the element of the key, or null (CoroutineContext.get).
//
//   __kir_ctx_plus(left, right)   left, with right's elements in front (right may be one element or a context)
//   __kir_ctx_get(ctx, key)       the element whose key is `key`, else null
//   __kir_ctx_minus(ctx, key)     ctx without the element of `key` at its head, else ctx
//   __kir_print_any/print_int/print_long   kotlin.io.println for a String?, an Int, a Long
//   __kir_eq(a, b)                Kotlin's == on two references: the same object, or both null, or two strings of the
//                                  same bytes (until equals() is dispatched on a class)
//
// The runtime is freestanding: it writes through putchar (libc's in a hosted run, the machine's serial line on
// QEMU, utils/mach/<arch>/machine.mlir), and takes memory from malloc (libc's, or utils/mach/runtime.mlir's
// arena).  aligned_alloc is over malloc, rounding the address up.  puts is the C function's signature, for
// cf.assert's message.
//
// The continuation of a coroutine's suspension point is in CoroutineRuntime.mlir.

func.func private @malloc(i64) -> !llvm.ptr
func.func private @putchar(i32) -> i32

// malloc(size + align - 1), rounded up to align
func.func @aligned_alloc(%align: i64, %size: i64) -> !llvm.ptr {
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

// A NUL-ended run of bytes, from the pointer itself
func.func private @__kir_put_bytes(%p: !llvm.ptr) attributes {llvm.passthrough = ["noinline", "optnone"]} {
  %zero = arith.constant 0 : i8
  cf.br ^bb1(%p : !llvm.ptr)
^bb1(%cur: !llvm.ptr):
  %c = llvm.load %cur : !llvm.ptr -> i8
  %end = arith.cmpi eq, %c, %zero : i8
  cf.cond_br %end, ^bb2, ^bb3
^bb3:
  %w = arith.extui %c : i8 to i32
  %r = func.call @putchar(%w) : (i32) -> i32
  %next = llvm.getelementptr %cur[1] : (!llvm.ptr) -> !llvm.ptr, i8
  cf.br ^bb1(%next : !llvm.ptr)
^bb2:
  return
}

// A String: its bytes start at byte 8 of the object ([i32 class id 0x40000020][4 bytes][bytes...])
// A String is a window: [i32 class id 0x40000020][i32 length at 4][characters from byte 8], no terminator.
// Printing walks the window, length-delimited.
func.func private @__kir_put_chars(%p: !llvm.ptr) attributes {llvm.passthrough = ["noinline", "optnone"]} {
  %lenp = llvm.getelementptr %p[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %len32 = llvm.load %lenp : !llvm.ptr -> i32
  %len = arith.extui %len32 : i32 to i64
  %text = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  cf.br ^bb1(%c0 : i64)
^bb1(%i: i64):
  %more = arith.cmpi slt, %i, %len : i64
  cf.cond_br %more, ^bb2, ^bb3
^bb2:
  %cp = llvm.getelementptr %text[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %c = llvm.load %cp : !llvm.ptr -> i8
  %w = arith.extui %c : i8 to i32
  %r = func.call @putchar(%w) : (i32) -> i32
  %i1 = arith.addi %i, %c1 : i64
  cf.br ^bb1(%i1 : i64)
^bb3:
  return
}

// The worst-case conversion: a String copied into a NUL-terminated buffer of its own, for a C function.
// The cstr projection of a String: null projects as the empty series (the empty C string), any other String
// as the address of its characters at byte 8, already NUL-terminated.  No copy is made.
func.func private @__kir_to_cstr(%p: !llvm.ptr) -> !llvm.ptr {
  %null = llvm.mlir.zero : !llvm.ptr
  %isnull = llvm.icmp "eq" %p, %null : !llvm.ptr
  cf.cond_br %isnull, ^bb_null, ^bb_some
^bb_null:
  %empty = llvm.mlir.addressof @__kir_empty_cstr : !llvm.ptr
  cf.br ^bb_ret(%empty : !llvm.ptr)
^bb_some:
  %text = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  cf.br ^bb_ret(%text : !llvm.ptr)
^bb_ret(%r: !llvm.ptr):
  return %r : !llvm.ptr
}

// C's puts: the raw bytes, then a newline (for cf.assert's message, a bare string constant)
func.func @puts(%p: !llvm.ptr) {
  func.call @__kir_put_bytes(%p) : (!llvm.ptr) -> ()
  %nl = arith.constant 10 : i32
  %r = func.call @putchar(%nl) : (i32) -> i32
  return
}

llvm.mlir.global internal constant @__kir_empty_cstr("\00") : !llvm.array<1 x i8>
llvm.mlir.global internal constant @__kir_null("\20\00\00\40\04\00\00\00null\00") : !llvm.array<13 x i8>

func.func private @__kir_ctx_node(%key: !llvm.ptr, %element: !llvm.ptr, %next: !llvm.ptr) -> !llvm.ptr {
  %c32 = arith.constant 32 : i64
  %p = func.call @malloc(%c32) : (i64) -> !llvm.ptr
  %one = arith.constant 1 : i32
  llvm.store %one, %p : i32, !llvm.ptr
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
  %done = llvm.icmp "eq" %ctx, %null : !llvm.ptr
  cf.cond_br %done, ^bb2(%null : !llvm.ptr), ^bb3
^bb3:
  %id = llvm.load %ctx : !llvm.ptr -> i32
  %isnode = arith.cmpi eq, %id, %one : i32
  %kp = llvm.getelementptr %ctx[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %k = llvm.load %kp : !llvm.ptr -> !llvm.ptr
  %hit = llvm.icmp "eq" %k, %key : !llvm.ptr
  cf.cond_br %hit, ^bb4, ^bb2(%ctx : !llvm.ptr)
^bb4:
  %answer = scf.if %isnode -> (!llvm.ptr) {
    %np = llvm.getelementptr %ctx[24] : (!llvm.ptr) -> !llvm.ptr, i8
    %next = llvm.load %np : !llvm.ptr -> !llvm.ptr
    scf.yield %next : !llvm.ptr
  } else {
    scf.yield %null : !llvm.ptr
  }
  cf.br ^bb2(%answer : !llvm.ptr)
^bb2(%result: !llvm.ptr):
  return %result : !llvm.ptr
}

// Exceptions: an object of class id 0x40000010 with its class name at byte 8 and its message at byte 16.  The pending
// exception is the module's @__kir_exception (null when none: see KirToStd.cpp).  __kir_exception_is matches a catch
// type: the class name, or the catch-all names of Throwable, Exception and RuntimeException.
llvm.mlir.global internal @__kir_exception() : !llvm.ptr
llvm.mlir.global internal constant @__kir_exc_prefix("\20\00\00\40\1B\00\00\00Exception in thread \22main\22 \00") : !llvm.array<36 x i8>
llvm.mlir.global internal constant @__kir_exc_sep("\20\00\00\40\02\00\00\00: \00") : !llvm.array<11 x i8>
llvm.mlir.global internal constant @__kir_throwable_java("\20\00\00\40\13\00\00\00java.lang.Throwable\00") : !llvm.array<28 x i8>
llvm.mlir.global internal constant @__kir_throwable_kotlin("\20\00\00\40\10\00\00\00kotlin.Throwable\00") : !llvm.array<25 x i8>
llvm.mlir.global internal constant @__kir_exception_java("\20\00\00\40\13\00\00\00java.lang.Exception\00") : !llvm.array<28 x i8>
llvm.mlir.global internal constant @__kir_exception_kotlin("\20\00\00\40\10\00\00\00kotlin.Exception\00") : !llvm.array<25 x i8>
llvm.mlir.global internal constant @__kir_runtime_java("\20\00\00\40\1A\00\00\00java.lang.RuntimeException\00") : !llvm.array<35 x i8>
llvm.mlir.global internal constant @__kir_runtime_kotlin("\20\00\00\40\17\00\00\00kotlin.RuntimeException\00") : !llvm.array<32 x i8>

func.func private @__kir_make_exception(%name: !llvm.ptr, %message: !llvm.ptr) -> !llvm.ptr {
  %c24 = arith.constant 24 : i64
  %p = func.call @malloc(%c24) : (i64) -> !llvm.ptr
  %id = arith.constant 1073741840 : i32
  llvm.store %id, %p : i32, !llvm.ptr
  %np = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %name, %np : !llvm.ptr, !llvm.ptr
  %mp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %message, %mp : !llvm.ptr, !llvm.ptr
  return %p : !llvm.ptr
}

func.func private @__kir_exception_matches(%e: !llvm.ptr, %type: !llvm.ptr) -> i1 {
  %np = llvm.getelementptr %e[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %name = llvm.load %np : !llvm.ptr -> !llvm.ptr
  %same = func.call @__kir_eq(%name, %type) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %same, ^bb_yes, ^bb_1
^bb_yes:
  %true = arith.constant true
  return %true : i1
^bb_1:
  %a1 = llvm.mlir.addressof @__kir_throwable_java : !llvm.ptr
  %m1 = func.call @__kir_eq(%type, %a1) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %m1, ^bb_yes, ^bb_2
^bb_2:
  %a2 = llvm.mlir.addressof @__kir_throwable_kotlin : !llvm.ptr
  %m2 = func.call @__kir_eq(%type, %a2) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %m2, ^bb_yes, ^bb_3
^bb_3:
  %a3 = llvm.mlir.addressof @__kir_exception_java : !llvm.ptr
  %m3 = func.call @__kir_eq(%type, %a3) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %m3, ^bb_yes, ^bb_4
^bb_4:
  %a4 = llvm.mlir.addressof @__kir_exception_kotlin : !llvm.ptr
  %m4 = func.call @__kir_eq(%type, %a4) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %m4, ^bb_yes, ^bb_5
^bb_5:
  %a5 = llvm.mlir.addressof @__kir_runtime_java : !llvm.ptr
  %m5 = func.call @__kir_eq(%type, %a5) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %m5, ^bb_yes, ^bb_6
^bb_6:
  %a6 = llvm.mlir.addressof @__kir_runtime_kotlin : !llvm.ptr
  %m6 = func.call @__kir_eq(%type, %a6) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %m6, ^bb_yes, ^bb_no
^bb_no:
  %false = arith.constant false
  return %false : i1
}

// What @main does at its end when an exception was not caught: prints "Exception in thread \"main\" <class>: <message>"
// and exits with status 1.
func.func @__kir_uncaught() {
  %slot = llvm.mlir.addressof @__kir_exception : !llvm.ptr
  %e = llvm.load %slot : !llvm.ptr -> !llvm.ptr
  %null = llvm.mlir.zero : !llvm.ptr
  %none = llvm.icmp "eq" %e, %null : !llvm.ptr
  cf.cond_br %none, ^bb_done, ^bb_print
^bb_print:
  %prefix = llvm.mlir.addressof @__kir_exc_prefix : !llvm.ptr
  func.call @__kir_put_chars(%prefix) : (!llvm.ptr) -> ()
  %np = llvm.getelementptr %e[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %name = llvm.load %np : !llvm.ptr -> !llvm.ptr
  func.call @__kir_put_chars(%name) : (!llvm.ptr) -> ()
  %mp = llvm.getelementptr %e[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %msg = llvm.load %mp : !llvm.ptr -> !llvm.ptr
  %msgNone = llvm.icmp "eq" %msg, %null : !llvm.ptr
  cf.cond_br %msgNone, ^bb_nl, ^bb_msg
^bb_msg:
  %sep = llvm.mlir.addressof @__kir_exc_sep : !llvm.ptr
  func.call @__kir_put_chars(%sep) : (!llvm.ptr) -> ()
  func.call @__kir_print_any(%msg) : (!llvm.ptr) -> ()
  cf.br ^bb_clear
^bb_nl:
  %nl = arith.constant 10 : i32
  %r = func.call @putchar(%nl) : (i32) -> i32
  cf.br ^bb_clear
^bb_clear:
  llvm.store %null, %slot : !llvm.ptr, !llvm.ptr
  cf.br ^bb_done
^bb_done:
  return
}

// String operations over the window: the JVM's String.hashCode, isEmpty, startsWith, endsWith, contains, indexOf,
// substring and charAt, and trim over the ASCII whitespace.
func.func private @__kir_is_ws(%c: i8) -> i1 {
  %space = arith.constant 32 : i8
  %isSpace = arith.cmpi eq, %c, %space : i8
  %lo = arith.constant 9 : i8
  %hi = arith.constant 13 : i8
  %ge = arith.cmpi sge, %c, %lo : i8
  %le = arith.cmpi sle, %c, %hi : i8
  %ctl = arith.andi %ge, %le : i1
  %ws = arith.ori %isSpace, %ctl : i1
  return %ws : i1
}

func.func private @__kir_str_hash(%p: !llvm.ptr) -> i32 attributes {llvm.passthrough = ["noinline", "optnone"]} {
  %lenp = llvm.getelementptr %p[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %len32 = llvm.load %lenp : !llvm.ptr -> i32
  %len = arith.extui %len32 : i32 to i64
  %text = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %z32 = arith.constant 0 : i32
  cf.br ^bb1(%c0, %z32 : i64, i32)
^bb1(%i: i64, %h: i32):
  %more = arith.cmpi slt, %i, %len : i64
  cf.cond_br %more, ^bb2, ^bb3(%h : i32)
^bb2:
  %cp = llvm.getelementptr %text[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %c8 = llvm.load %cp : !llvm.ptr -> i8
  %c = arith.extui %c8 : i8 to i32
  %c31 = arith.constant 31 : i32
  %hm = arith.muli %h, %c31 : i32
  %h1 = arith.addi %hm, %c : i32
  %i1 = arith.addi %i, %c1 : i64
  cf.br ^bb1(%i1, %h1 : i64, i32)
^bb3(%r: i32):
  return %r : i32
}

func.func private @__kir_str_is_empty(%p: !llvm.ptr) -> i1 {
  %lenp = llvm.getelementptr %p[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %len32 = llvm.load %lenp : !llvm.ptr -> i32
  %zero = arith.constant 0 : i32
  %empty = arith.cmpi eq, %len32, %zero : i32
  return %empty : i1
}

// the first m bytes at a and b are equal
func.func private @__kir_bytes_eq(%a: !llvm.ptr, %b: !llvm.ptr, %m: i64) -> i1 attributes {llvm.passthrough = ["noinline", "optnone"]} {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  cf.br ^bb1(%c0 : i64)
^bb1(%i: i64):
  %more = arith.cmpi slt, %i, %m : i64
  cf.cond_br %more, ^bb2, ^bb5
^bb2:
  %ap = llvm.getelementptr %a[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %bp = llvm.getelementptr %b[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %ca = llvm.load %ap : !llvm.ptr -> i8
  %cb = llvm.load %bp : !llvm.ptr -> i8
  %neq = arith.cmpi ne, %ca, %cb : i8
  cf.cond_br %neq, ^bb4, ^bb3
^bb3:
  %i1 = arith.addi %i, %c1 : i64
  cf.br ^bb1(%i1 : i64)
^bb4:
  %false = arith.constant false
  return %false : i1
^bb5:
  %true = arith.constant true
  return %true : i1
}

func.func private @__kir_str_starts_with(%s: !llvm.ptr, %prefix: !llvm.ptr) -> i1 {
  %sn = func.call @__kir_str_len_bytes(%s) : (!llvm.ptr) -> i64
  %pn = func.call @__kir_str_len_bytes(%prefix) : (!llvm.ptr) -> i64
  %fits = arith.cmpi sle, %pn, %sn : i64
  cf.cond_br %fits, ^bb1, ^bb2
^bb1:
  %st = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %pt = llvm.getelementptr %prefix[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %ok = func.call @__kir_bytes_eq(%st, %pt, %pn) : (!llvm.ptr, !llvm.ptr, i64) -> i1
  return %ok : i1
^bb2:
  %false = arith.constant false
  return %false : i1
}

func.func private @__kir_str_ends_with(%s: !llvm.ptr, %suffix: !llvm.ptr) -> i1 {
  %sn = func.call @__kir_str_len_bytes(%s) : (!llvm.ptr) -> i64
  %pn = func.call @__kir_str_len_bytes(%suffix) : (!llvm.ptr) -> i64
  %fits = arith.cmpi sle, %pn, %sn : i64
  cf.cond_br %fits, ^bb1, ^bb2
^bb1:
  %at = arith.subi %sn, %pn : i64
  %st = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %sf = llvm.getelementptr %st[%at] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %pt = llvm.getelementptr %suffix[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %ok = func.call @__kir_bytes_eq(%sf, %pt, %pn) : (!llvm.ptr, !llvm.ptr, i64) -> i1
  return %ok : i1
^bb2:
  %false = arith.constant false
  return %false : i1
}

// indexOf(sub, start): the first index >= start of sub in s, or -1 (ignoring ignoreCase; see KirToStd.cpp)
func.func private @__kir_str_index_of(%s: !llvm.ptr, %sub: !llvm.ptr, %start: i32) -> i32 attributes {llvm.passthrough = ["noinline", "optnone"]} {
  %sn = func.call @__kir_str_len_bytes(%s) : (!llvm.ptr) -> i64
  %mn = func.call @__kir_str_len_bytes(%sub) : (!llvm.ptr) -> i64
  %st0 = arith.extsi %start : i32 to i64
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %st = arith.maxsi %st0, %c0 : i64
  %stext = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %subtext = llvm.getelementptr %sub[8] : (!llvm.ptr) -> !llvm.ptr, i8
  cf.br ^bb1(%st : i64)
^bb1(%i: i64):
  %end = arith.addi %i, %mn : i64
  %fits = arith.cmpi sle, %end, %sn : i64
  cf.cond_br %fits, ^bb2, ^bb4
^bb2:
  %at = llvm.getelementptr %stext[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %ok = func.call @__kir_bytes_eq(%at, %subtext, %mn) : (!llvm.ptr, !llvm.ptr, i64) -> i1
  cf.cond_br %ok, ^bb3(%i : i64), ^bb5
^bb5:
  %i1 = arith.addi %i, %c1 : i64
  cf.br ^bb1(%i1 : i64)
^bb3(%found: i64):
  %r = arith.trunci %found : i64 to i32
  return %r : i32
^bb4:
  %minus = arith.constant -1 : i32
  return %minus : i32
}

func.func private @__kir_str_contains(%s: !llvm.ptr, %sub: !llvm.ptr) -> i1 {
  %zero = arith.constant 0 : i32
  %at = func.call @__kir_str_index_of(%s, %sub, %zero) : (!llvm.ptr, !llvm.ptr, i32) -> i32
  %found = arith.cmpi sge, %at, %zero : i32
  return %found : i1
}

func.func private @__kir_str_substring(%s: !llvm.ptr, %from: i32, %to: i32) -> !llvm.ptr {
  %f = arith.extsi %from : i32 to i64
  %t = arith.extsi %to : i32 to i64
  %len = arith.subi %t, %f : i64
  %c1 = arith.constant 1 : i64
  %c8 = arith.constant 8 : i64
  %withNul = arith.addi %len, %c1 : i64
  %total = arith.addi %withNul, %c8 : i64
  %buf = func.call @malloc(%total) : (i64) -> !llvm.ptr
  %id = arith.constant 1073741856 : i32
  llvm.store %id, %buf : i32, !llvm.ptr
  %len32 = arith.trunci %len : i64 to i32
  %lenp = llvm.getelementptr %buf[4] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %len32, %lenp : i32, !llvm.ptr
  %dst = llvm.getelementptr %buf[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %stext = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %src = llvm.getelementptr %stext[%f] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %end = func.call @__kir_copy(%dst, %src, %len) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  %z = arith.constant 0 : i8
  llvm.store %z, %end : i8, !llvm.ptr
  return %buf : !llvm.ptr
}

func.func private @__kir_str_char_at(%s: !llvm.ptr, %i: i32) -> i16 {
  %stext = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %idx = arith.extsi %i : i32 to i64
  %at = llvm.getelementptr %stext[%idx] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %c = llvm.load %at : !llvm.ptr -> i8
  %w = arith.extui %c : i8 to i16
  return %w : i16
}

func.func private @__kir_str_trim(%s: !llvm.ptr) -> !llvm.ptr attributes {llvm.passthrough = ["noinline", "optnone"]} {
  %len = func.call @__kir_str_len_bytes(%s) : (!llvm.ptr) -> i64
  %text = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  cf.br ^bb1(%c0 : i64)
^bb1(%i: i64):
  %lt = arith.cmpi slt, %i, %len : i64
  cf.cond_br %lt, ^bb2, ^bb3(%i : i64)
^bb2:
  %cp = llvm.getelementptr %text[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %c = llvm.load %cp : !llvm.ptr -> i8
  %ws = func.call @__kir_is_ws(%c) : (i8) -> i1
  cf.cond_br %ws, ^bb4, ^bb3(%i : i64)
^bb4:
  %i1 = arith.addi %i, %c1 : i64
  cf.br ^bb1(%i1 : i64)
^bb3(%lo: i64):
  cf.br ^bb5(%len : i64)
^bb5(%j: i64):
  %gt = arith.cmpi sgt, %j, %lo : i64
  cf.cond_br %gt, ^bb6, ^bb7(%j, %lo : i64, i64)
^bb6:
  %jm1 = arith.subi %j, %c1 : i64
  %cp2 = llvm.getelementptr %text[%jm1] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %c2 = llvm.load %cp2 : !llvm.ptr -> i8
  %ws2 = func.call @__kir_is_ws(%c2) : (i8) -> i1
  cf.cond_br %ws2, ^bb8(%jm1 : i64), ^bb7(%j, %lo : i64, i64)
^bb8(%j1: i64):
  cf.br ^bb5(%j1 : i64)
^bb7(%hi: i64, %lo2: i64):
  %atStart = arith.cmpi eq, %lo2, %c0 : i64
  %atEnd = arith.cmpi eq, %hi, %len : i64
  %same = arith.andi %atStart, %atEnd : i1
  cf.cond_br %same, ^bbret(%s : !llvm.ptr), ^bbcopy
^bbcopy:
  %lo32 = arith.trunci %lo2 : i64 to i32
  %hi32 = arith.trunci %hi : i64 to i32
  %new = func.call @__kir_str_substring(%s, %lo32, %hi32) : (!llvm.ptr, i32, i32) -> !llvm.ptr
  cf.br ^bbret(%new : !llvm.ptr)
^bbret(%r: !llvm.ptr):
  return %r : !llvm.ptr
}

// StringBuilder: [i32 class id 0x40000040][i32 length at 4][i32 capacity at 8][4 bytes][ptr data at 16].
func.func private @__kir_sb_new() -> !llvm.ptr {
  %c24 = arith.constant 24 : i64
  %c64 = arith.constant 64 : i64
  %sb = func.call @malloc(%c24) : (i64) -> !llvm.ptr
  %id = arith.constant 1073741888 : i32
  llvm.store %id, %sb : i32, !llvm.ptr
  %z = arith.constant 0 : i32
  %lp = llvm.getelementptr %sb[4] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %z, %lp : i32, !llvm.ptr
  %cap = arith.constant 64 : i32
  %cp = llvm.getelementptr %sb[8] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %cap, %cp : i32, !llvm.ptr
  %data = func.call @malloc(%c64) : (i64) -> !llvm.ptr
  %dp = llvm.getelementptr %sb[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %data, %dp : !llvm.ptr, !llvm.ptr
  return %sb : !llvm.ptr
}

// grows the buffer until length + extra fits
func.func private @__kir_sb_ensure(%sb: !llvm.ptr, %extra: i32) {
  %lenp = llvm.getelementptr %sb[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %len = llvm.load %lenp : !llvm.ptr -> i32
  %need = arith.addi %len, %extra : i32
  %capp = llvm.getelementptr %sb[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %cap = llvm.load %capp : !llvm.ptr -> i32
  %fits = arith.cmpi sle, %need, %cap : i32
  cf.cond_br %fits, ^bb_done, ^bb_grow
^bb_grow:
  cf.br ^bb1(%cap : i32)
^bb1(%c: i32):
  %enough = arith.cmpi sge, %c, %need : i32
  cf.cond_br %enough, ^bb2(%c : i32), ^bb3
^bb3:
  %two = arith.constant 2 : i32
  %c2 = arith.muli %c, %two : i32
  cf.br ^bb1(%c2 : i32)
^bb2(%cap2: i32):
  %cap64 = arith.extsi %cap2 : i32 to i64
  %newdata = func.call @malloc(%cap64) : (i64) -> !llvm.ptr
  %oldp = llvm.getelementptr %sb[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %olddata = llvm.load %oldp : !llvm.ptr -> !llvm.ptr
  %len64 = arith.extsi %len : i32 to i64
  %end = func.call @__kir_copy(%newdata, %olddata, %len64) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  llvm.store %newdata, %oldp : !llvm.ptr, !llvm.ptr
  llvm.store %cap2, %capp : i32, !llvm.ptr
  cf.br ^bb_done
^bb_done:
  return
}

func.func private @__kir_sb_append_bytes(%sb: !llvm.ptr, %src: !llvm.ptr, %n: i32) -> !llvm.ptr {
  func.call @__kir_sb_ensure(%sb, %n) : (!llvm.ptr, i32) -> ()
  %lenp = llvm.getelementptr %sb[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %len = llvm.load %lenp : !llvm.ptr -> i32
  %dpp = llvm.getelementptr %sb[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %data = llvm.load %dpp : !llvm.ptr -> !llvm.ptr
  %len64 = arith.extsi %len : i32 to i64
  %dst = llvm.getelementptr %data[%len64] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %n64 = arith.extsi %n : i32 to i64
  %end = func.call @__kir_copy(%dst, %src, %n64) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  %newlen = arith.addi %len, %n : i32
  llvm.store %newlen, %lenp : i32, !llvm.ptr
  return %sb : !llvm.ptr
}

func.func private @__kir_sb_append_str(%sb: !llvm.ptr, %s: !llvm.ptr) -> !llvm.ptr {
  %n = func.call @__kir_str_len(%s) : (!llvm.ptr) -> i32
  %src = llvm.getelementptr %s[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %r = func.call @__kir_sb_append_bytes(%sb, %src, %n) : (!llvm.ptr, !llvm.ptr, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}

func.func private @__kir_sb_append_int(%sb: !llvm.ptr, %x: i32) -> !llvm.ptr {
  %s = func.call @__kir_int_to_str(%x) : (i32) -> !llvm.ptr
  %r = func.call @__kir_sb_append_str(%sb, %s) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  return %r : !llvm.ptr
}

func.func private @__kir_sb_append_long(%sb: !llvm.ptr, %x: i64) -> !llvm.ptr {
  %s = func.call @__kir_long_to_str(%x) : (i64) -> !llvm.ptr
  %r = func.call @__kir_sb_append_str(%sb, %s) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  return %r : !llvm.ptr
}

func.func private @__kir_sb_append_bool(%sb: !llvm.ptr, %x: i1) -> !llvm.ptr {
  %s = func.call @__kir_bool_to_str(%x) : (i1) -> !llvm.ptr
  %r = func.call @__kir_sb_append_str(%sb, %s) : (!llvm.ptr, !llvm.ptr) -> !llvm.ptr
  return %r : !llvm.ptr
}

func.func private @__kir_sb_append_char(%sb: !llvm.ptr, %x: i16) -> !llvm.ptr {
  %c1 = arith.constant 1 : i64
  %c1x = arith.constant 1 : i32
  %slot = llvm.alloca %c1 x i8 : (i64) -> !llvm.ptr
  %c = arith.trunci %x : i16 to i8
  llvm.store %c, %slot : i8, !llvm.ptr
  %r = func.call @__kir_sb_append_bytes(%sb, %slot, %c1x) : (!llvm.ptr, !llvm.ptr, i32) -> !llvm.ptr
  return %r : !llvm.ptr
}

func.func private @__kir_sb_to_string(%sb: !llvm.ptr) -> !llvm.ptr {
  %lenp = llvm.getelementptr %sb[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %len = llvm.load %lenp : !llvm.ptr -> i32
  %len64 = arith.extui %len : i32 to i64
  %c8 = arith.constant 8 : i64
  %c1 = arith.constant 1 : i64
  %plus1 = arith.addi %len64, %c1 : i64
  %total = arith.addi %plus1, %c8 : i64
  %out = func.call @malloc(%total) : (i64) -> !llvm.ptr
  %id = arith.constant 1073741856 : i32
  llvm.store %id, %out : i32, !llvm.ptr
  %newlenp = llvm.getelementptr %out[4] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %len, %newlenp : i32, !llvm.ptr
  %dst = llvm.getelementptr %out[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %dpp = llvm.getelementptr %sb[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %data = llvm.load %dpp : !llvm.ptr -> !llvm.ptr
  %end = func.call @__kir_copy(%dst, %data, %len64) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  %z = arith.constant 0 : i8
  llvm.store %z, %end : i8, !llvm.ptr
  return %out : !llvm.ptr
}

func.func private @__kir_sb_length(%sb: !llvm.ptr) -> i32 {
  %lenp = llvm.getelementptr %sb[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %len = llvm.load %lenp : !llvm.ptr -> i32
  return %len : i32
}

// Arrays: [i32 class id 0x40000030][i32 length at byte 4][elements from byte 8, 8 bytes each], zero-filled.
func.func private @__kir_new_array(%n: i32) -> !llvm.ptr attributes {llvm.passthrough = ["noinline", "optnone"]} {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c8 = arith.constant 8 : i64
  %n64 = arith.extui %n : i32 to i64
  %scaled = arith.muli %n64, %c8 : i64
  %total = arith.addi %scaled, %c8 : i64
  %p = func.call @malloc(%total) : (i64) -> !llvm.ptr
  %id = arith.constant 1073741872 : i32
  llvm.store %id, %p : i32, !llvm.ptr
  %lp = llvm.getelementptr %p[4] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %n, %lp : i32, !llvm.ptr
  %z = arith.constant 0 : i64
  cf.br ^bb1(%c0 : i64)
^bb1(%i: i64):
  %more = arith.cmpi slt, %i, %n64 : i64
  cf.cond_br %more, ^bb2, ^bb3
^bb2:
  %off = arith.muli %i, %c8 : i64
  %at = llvm.getelementptr %p[%off] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %at8 = llvm.getelementptr %at[8] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %z, %at8 : i64, !llvm.ptr
  %i1 = arith.addi %i, %c1 : i64
  cf.br ^bb1(%i1 : i64)
^bb3:
  return %p : !llvm.ptr
}

// a copy of an array, for Array.clone
func.func private @__kir_array_clone(%p: !llvm.ptr) -> !llvm.ptr {
  %c8 = arith.constant 8 : i64
  %lp = llvm.getelementptr %p[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %n = llvm.load %lp : !llvm.ptr -> i32
  %n64 = arith.extui %n : i32 to i64
  %scaled = arith.muli %n64, %c8 : i64
  %total = arith.addi %scaled, %c8 : i64
  %q = func.call @malloc(%total) : (i64) -> !llvm.ptr
  %end = func.call @__kir_copy(%q, %p, %total) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  return %q : !llvm.ptr
}

// Boxes: [i32 class id][4 bytes][8 bytes][value at 16].  Ids 0x40000001 Int, 0x40000002 Long, 0x40000003 Boolean.
llvm.mlir.global internal constant @__kir_true("\20\00\00\40\04\00\00\00true\00") : !llvm.array<13 x i8>
llvm.mlir.global internal constant @__kir_false("\20\00\00\40\05\00\00\00false\00") : !llvm.array<14 x i8>

func.func private @__kir_box_int(%x: i32) -> !llvm.ptr {
  %c24 = arith.constant 24 : i64
  %p = func.call @malloc(%c24) : (i64) -> !llvm.ptr
  %id = arith.constant 1073741825 : i32
  llvm.store %id, %p : i32, !llvm.ptr
  %vp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %x, %vp : i32, !llvm.ptr
  return %p : !llvm.ptr
}

func.func private @__kir_unbox_int(%p: !llvm.ptr) -> i32 {
  %vp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %x = llvm.load %vp : !llvm.ptr -> i32
  return %x : i32
}

func.func private @__kir_box_long(%x: i64) -> !llvm.ptr {
  %c24 = arith.constant 24 : i64
  %p = func.call @malloc(%c24) : (i64) -> !llvm.ptr
  %id = arith.constant 1073741826 : i32
  llvm.store %id, %p : i32, !llvm.ptr
  %vp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %x, %vp : i64, !llvm.ptr
  return %p : !llvm.ptr
}

func.func private @__kir_unbox_long(%p: !llvm.ptr) -> i64 {
  %vp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %x = llvm.load %vp : !llvm.ptr -> i64
  return %x : i64
}

func.func private @__kir_box_bool(%x: i1) -> !llvm.ptr {
  %c24 = arith.constant 24 : i64
  %p = func.call @malloc(%c24) : (i64) -> !llvm.ptr
  %id = arith.constant 1073741827 : i32
  llvm.store %id, %p : i32, !llvm.ptr
  %vp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %x, %vp : i1, !llvm.ptr
  return %p : !llvm.ptr
}

func.func private @__kir_unbox_bool(%p: !llvm.ptr) -> i1 {
  %vp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %x = llvm.load %vp : !llvm.ptr -> i1
  return %x : i1
}

// The bytes of a NUL-ended string, without the NUL.
// The length of a String's window, from byte 4.
func.func private @__kir_str_len_bytes(%p: !llvm.ptr) -> i64 {
  %lenp = llvm.getelementptr %p[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %len32 = llvm.load %lenp : !llvm.ptr -> i32
  %len = arith.extui %len32 : i32 to i64
  return %len : i64
}

// kotlin.String.length (Kotlin's length is in UTF-16 units; these strings are bytes)
// kotlin.String.length (Kotlin's length is in UTF-16 units; these strings are bytes)
func.func private @__kir_str_len(%p: !llvm.ptr) -> i32 {
  %lenp = llvm.getelementptr %p[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %len32 = llvm.load %lenp : !llvm.ptr -> i32
  return %len32 : i32
}

// n bytes from src to dst; the address after them
func.func private @__kir_copy(%dst: !llvm.ptr, %src: !llvm.ptr, %n: i64) -> !llvm.ptr attributes {llvm.passthrough = ["noinline", "optnone"]} {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  cf.br ^bb1(%c0 : i64)
^bb1(%i: i64):
  %more = arith.cmpi slt, %i, %n : i64
  cf.cond_br %more, ^bb2, ^bb3
^bb2:
  %sp = llvm.getelementptr %src[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %dp = llvm.getelementptr %dst[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %c = llvm.load %sp : !llvm.ptr -> i8
  llvm.store %c, %dp : i8, !llvm.ptr
  %i1 = arith.addi %i, %c1 : i64
  cf.br ^bb1(%i1 : i64)
^bb3:
  %end = llvm.getelementptr %dst[%n] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  return %end : !llvm.ptr
}

// A new String of a then b: [class id][4 bytes] then the bytes of a and b and a NUL
// A new String of a then b: [class id][length][the characters of a then b]
func.func private @__kir_str_concat(%a: !llvm.ptr, %b: !llvm.ptr) -> !llvm.ptr {
  %la = func.call @__kir_str_len_bytes(%a) : (!llvm.ptr) -> i64
  %lb = func.call @__kir_str_len_bytes(%b) : (!llvm.ptr) -> i64
  %sum = arith.addi %la, %lb : i64
  %c9 = arith.constant 9 : i64
  %total = arith.addi %sum, %c9 : i64
  %buf = func.call @malloc(%total) : (i64) -> !llvm.ptr
  %id = arith.constant 1073741856 : i32
  llvm.store %id, %buf : i32, !llvm.ptr
  %len32 = arith.trunci %sum : i64 to i32
  %lenp = llvm.getelementptr %buf[4] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %len32, %lenp : i32, !llvm.ptr
  %dst = llvm.getelementptr %buf[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %at = llvm.getelementptr %a[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %bt = llvm.getelementptr %b[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %m1 = func.call @__kir_copy(%dst, %at, %la) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  %m2 = func.call @__kir_copy(%m1, %bt, %lb) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  %z = arith.constant 0 : i8
  llvm.store %z, %m2 : i8, !llvm.ptr
  return %buf : !llvm.ptr
}

// kotlin.text.isNotBlank: some character that is not space or \\t \\n \\v \\f \\r (the ASCII whitespace)
// kotlin.text.isNotBlank: some character that is not space or \\t \\n \\v \\f \\r (the ASCII whitespace)
func.func private @__kir_str_not_blank(%p: !llvm.ptr) -> i1 {
  %lenp = llvm.getelementptr %p[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %len32 = llvm.load %lenp : !llvm.ptr -> i32
  %len = arith.extui %len32 : i32 to i64
  %text = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  cf.br ^bb1(%c0 : i64)
^bb1(%i: i64):
  %more = arith.cmpi slt, %i, %len : i64
  cf.cond_br %more, ^bb2, ^bb_no
^bb2:
  %cp = llvm.getelementptr %text[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %c = llvm.load %cp : !llvm.ptr -> i8
  %space = arith.constant 32 : i8
  %isSpace = arith.cmpi eq, %c, %space : i8
  %lo = arith.constant 9 : i8
  %hi = arith.constant 13 : i8
  %ge = arith.cmpi sge, %c, %lo : i8
  %le = arith.cmpi sle, %c, %hi : i8
  %ctl = arith.andi %ge, %le : i1
  %blank = arith.ori %isSpace, %ctl : i1
  cf.cond_br %blank, ^bb3, ^bb_yes
^bb3:
  %i1 = arith.addi %i, %c1 : i64
  cf.br ^bb1(%i1 : i64)
^bb_yes:
  %true = arith.constant true
  return %true : i1
^bb_no:
  %false = arith.constant false
  return %false : i1
}

// an enum instance's name, stored at byte 8 by Enum.<init>
func.func private @__kir_enum_name(%p: !llvm.ptr) -> !llvm.ptr {
  %np = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %name = llvm.load %np : !llvm.ptr -> !llvm.ptr
  return %name : !llvm.ptr
}

// An Int/Long as a String object: [class id][4 bytes] then its digits and a NUL.  The digits are written from
// the end of a 25-byte text and moved to its start.
// An Int/Long as a String: [class id][length] then its digits, written from the end of a 24-byte text area and
// moved to its start.
func.func private @__kir_long_to_str(%x: i64) -> !llvm.ptr {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c10 = arith.constant 10 : i64
  %c24 = arith.constant 24 : i64
  %c25 = arith.constant 25 : i64
  %c48 = arith.constant 48 : i8
  %c45 = arith.constant 45 : i8
  %base = func.call @malloc(%c25) : (i64) -> !llvm.ptr
  %id = arith.constant 1073741856 : i32
  llvm.store %id, %base : i32, !llvm.ptr
  %text = llvm.getelementptr %base[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %neg = arith.cmpi slt, %x, %c0 : i64
  %negx = arith.subi %c0, %x : i64
  %mag = arith.select %neg, %negx, %x : i64
  cf.br ^bb1(%mag, %c24 : i64, i64)
^bb1(%v: i64, %pos: i64):
  %d = arith.remui %v, %c10 : i64
  %d8 = arith.trunci %d : i64 to i8
  %ch = arith.addi %d8, %c48 : i8
  %pos1 = arith.subi %pos, %c1 : i64
  %dp = llvm.getelementptr %text[%pos1] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %ch, %dp : i8, !llvm.ptr
  %q = arith.divui %v, %c10 : i64
  %more = arith.cmpi ne, %q, %c0 : i64
  cf.cond_br %more, ^bb1(%q, %pos1 : i64, i64), ^bb2
^bb2:
  cf.cond_br %neg, ^bb3, ^bb4(%pos1 : i64)
^bb3:
  %pos2 = arith.subi %pos1, %c1 : i64
  %mp = llvm.getelementptr %text[%pos2] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %c45, %mp : i8, !llvm.ptr
  cf.br ^bb4(%pos2 : i64)
^bb4(%start: i64):
  %len = arith.subi %c24, %start : i64
  %src = llvm.getelementptr %text[%start] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %moved = func.call @__kir_copy(%text, %src, %len) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  %len32 = arith.trunci %len : i64 to i32
  %lenp = llvm.getelementptr %base[4] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %len32, %lenp : i32, !llvm.ptr
  %nulp = llvm.getelementptr %text[%len] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %z = arith.constant 0 : i8
  llvm.store %z, %nulp : i8, !llvm.ptr
  return %base : !llvm.ptr
}

func.func private @__kir_int_to_str(%x: i32) -> !llvm.ptr {
  %w = arith.extsi %x : i32 to i64
  %s = func.call @__kir_long_to_str(%w) : (i64) -> !llvm.ptr
  return %s : !llvm.ptr
}

func.func private @__kir_bool_to_str(%x: i1) -> !llvm.ptr {
  %t = llvm.mlir.addressof @__kir_true : !llvm.ptr
  %f = llvm.mlir.addressof @__kir_false : !llvm.ptr
  %s = llvm.select %x, %t, %f : i1, !llvm.ptr
  return %s : !llvm.ptr
}

// A reference as the text Kotlin's toString gives: null is "null", a box its value's digits, anything else its bytes
// (a String, or an enum's name once __kir_enum_name has been applied)
func.func private @__kir_to_str(%p: !llvm.ptr) -> !llvm.ptr {
  %null = llvm.mlir.zero : !llvm.ptr
  %isnull = llvm.icmp "eq" %p, %null : !llvm.ptr
  cf.cond_br %isnull, ^bb_null, ^bb_some
^bb_null:
  %ns = llvm.mlir.addressof @__kir_null : !llvm.ptr
  cf.br ^bb_ret(%ns : !llvm.ptr)
^bb_some:
  %id = llvm.load %p : !llvm.ptr -> i32
  %boxInt = arith.constant 1073741825 : i32
  %isInt = arith.cmpi eq, %id, %boxInt : i32
  cf.cond_br %isInt, ^bb_int, ^bb_notint
^bb_int:
  %x = func.call @__kir_unbox_int(%p) : (!llvm.ptr) -> i32
  %s = func.call @__kir_int_to_str(%x) : (i32) -> !llvm.ptr
  cf.br ^bb_ret(%s : !llvm.ptr)
^bb_notint:
  %boxLong = arith.constant 1073741826 : i32
  %isLong = arith.cmpi eq, %id, %boxLong : i32
  cf.cond_br %isLong, ^bb_long, ^bb_notlong
^bb_long:
  %x2 = func.call @__kir_unbox_long(%p) : (!llvm.ptr) -> i64
  %s2 = func.call @__kir_long_to_str(%x2) : (i64) -> !llvm.ptr
  cf.br ^bb_ret(%s2 : !llvm.ptr)
^bb_notlong:
  %boxBool = arith.constant 1073741827 : i32
  %isBool = arith.cmpi eq, %id, %boxBool : i32
  cf.cond_br %isBool, ^bb_bool, ^bb_plain
^bb_bool:
  %x3 = func.call @__kir_unbox_bool(%p) : (!llvm.ptr) -> i1
  %s3 = func.call @__kir_bool_to_str(%x3) : (i1) -> !llvm.ptr
  cf.br ^bb_ret(%s3 : !llvm.ptr)
^bb_plain:
  cf.br ^bb_ret(%p : !llvm.ptr)
^bb_ret(%r: !llvm.ptr):
  return %r : !llvm.ptr
}

// Kotlin's == on two references: the same object; two Strings (class id 0x40000020) with the same bytes; two boxes
// of one kind with equal values.  Other distinct objects are not equal here (equals() is not dispatched on a class yet).
func.func private @__kir_eq(%a: !llvm.ptr, %b: !llvm.ptr) -> i1 attributes {llvm.passthrough = ["noinline", "optnone"]} {
  %null = llvm.mlir.zero : !llvm.ptr
  %same = llvm.icmp "eq" %a, %b : !llvm.ptr
  cf.cond_br %same, ^yes, ^notsame
^yes:
  %true = arith.constant true
  cf.br ^ret(%true : i1)
^notsame:
  %an = llvm.icmp "eq" %a, %null : !llvm.ptr
  %bn = llvm.icmp "eq" %b, %null : !llvm.ptr
  %eitherNull = arith.ori %an, %bn : i1
  cf.cond_br %eitherNull, ^no, ^both
^both:
  %ida = llvm.load %a : !llvm.ptr -> i32
  %idb = llvm.load %b : !llvm.ptr -> i32
  %idsame = arith.cmpi eq, %ida, %idb : i32
  cf.cond_br %idsame, ^sameKind, ^no
^sameKind:
  %strId = arith.constant 1073741856 : i32
  %isStr = arith.cmpi eq, %ida, %strId : i32
  cf.cond_br %isStr, ^str, ^notStr
^str:
  %alenp = llvm.getelementptr %a[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %blenp = llvm.getelementptr %b[4] : (!llvm.ptr) -> !llvm.ptr, i8
  %alen = llvm.load %alenp : !llvm.ptr -> i32
  %blen = llvm.load %blenp : !llvm.ptr -> i32
  %lensame = arith.cmpi eq, %alen, %blen : i32
  cf.cond_br %lensame, ^strgo, ^no
^strgo:
  %ac = llvm.getelementptr %a[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %bc = llvm.getelementptr %b[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %alen64 = arith.extui %alen : i32 to i64
  %i0 = arith.constant 0 : i64
  cf.br ^loop(%ac, %bc, %i0 : !llvm.ptr, !llvm.ptr, i64)
^loop(%pa: !llvm.ptr, %pb: !llvm.ptr, %i: i64):
  %done = arith.cmpi eq, %i, %alen64 : i64
  cf.cond_br %done, ^yes, ^cont
^cont:
  %ca = llvm.load %pa : !llvm.ptr -> i8
  %cb = llvm.load %pb : !llvm.ptr -> i8
  %diff = arith.cmpi ne, %ca, %cb : i8
  cf.cond_br %diff, ^no, ^next
^next:
  %na = llvm.getelementptr %pa[1] : (!llvm.ptr) -> !llvm.ptr, i8
  %nb = llvm.getelementptr %pb[1] : (!llvm.ptr) -> !llvm.ptr, i8
  %ni = arith.addi %i, %i0 : i64
  %one = arith.constant 1 : i64
  %ni1 = arith.addi %ni, %one : i64
  cf.br ^loop(%na, %nb, %ni1 : !llvm.ptr, !llvm.ptr, i64)
^notStr:
  %boxInt = arith.constant 1073741825 : i32
  %isInt = arith.cmpi eq, %ida, %boxInt : i32
  cf.cond_br %isInt, ^intBox, ^notInt
^intBox:
  %ai = llvm.getelementptr %a[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %bi = llvm.getelementptr %b[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %va = llvm.load %ai : !llvm.ptr -> i32
  %vb = llvm.load %bi : !llvm.ptr -> i32
  %eqi = arith.cmpi eq, %va, %vb : i32
  cf.br ^ret(%eqi : i1)
^notInt:
  %boxLong = arith.constant 1073741826 : i32
  %isLong = arith.cmpi eq, %ida, %boxLong : i32
  cf.cond_br %isLong, ^longBox, ^notLong
^longBox:
  %al = llvm.getelementptr %a[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %bl = llvm.getelementptr %b[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %vla = llvm.load %al : !llvm.ptr -> i64
  %vlb = llvm.load %bl : !llvm.ptr -> i64
  %eql = arith.cmpi eq, %vla, %vlb : i64
  cf.br ^ret(%eql : i1)
^notLong:
  %boxBool = arith.constant 1073741827 : i32
  %isBool = arith.cmpi eq, %ida, %boxBool : i32
  cf.cond_br %isBool, ^boolBox, ^no
^boolBox:
  %ab = llvm.getelementptr %a[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %bb1 = llvm.getelementptr %b[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %vba = llvm.load %ab : !llvm.ptr -> i1
  %vbb = llvm.load %bb1 : !llvm.ptr -> i1
  %eqb = arith.cmpi eq, %vba, %vbb : i1
  cf.br ^ret(%eqb : i1)
^no:
  %false = arith.constant false
  cf.br ^ret(%false : i1)
^ret(%r: i1):
  return %r : i1
}

func.func private @__kir_print_any(%p: !llvm.ptr) {
  %null = llvm.mlir.zero : !llvm.ptr
  %isnull = llvm.icmp "eq" %p, %null : !llvm.ptr
  cf.cond_br %isnull, ^bb_null, ^bb_some
^bb_null:
  %s0 = llvm.mlir.addressof @__kir_null : !llvm.ptr
  cf.br ^bb_text(%s0 : !llvm.ptr)
^bb_some:
  %id = llvm.load %p : !llvm.ptr -> i32
  %boxInt = arith.constant 1073741825 : i32
  %isInt = arith.cmpi eq, %id, %boxInt : i32
  cf.cond_br %isInt, ^bb_int, ^bb_notint
^bb_int:
  %x = func.call @__kir_unbox_int(%p) : (!llvm.ptr) -> i32
  func.call @__kir_print_int(%x) : (i32) -> ()
  return
^bb_notint:
  %boxLong = arith.constant 1073741826 : i32
  %isLong = arith.cmpi eq, %id, %boxLong : i32
  cf.cond_br %isLong, ^bb_long, ^bb_notlong
^bb_long:
  %x2 = func.call @__kir_unbox_long(%p) : (!llvm.ptr) -> i64
  func.call @__kir_print_long(%x2) : (i64) -> ()
  return
^bb_notlong:
  %boxBool = arith.constant 1073741827 : i32
  %isBool = arith.cmpi eq, %id, %boxBool : i32
  cf.cond_br %isBool, ^bb_bool, ^bb_other
^bb_bool:
  %x3 = func.call @__kir_unbox_bool(%p) : (!llvm.ptr) -> i1
  %s3 = func.call @__kir_bool_to_str(%x3) : (i1) -> !llvm.ptr
  cf.br ^bb_text(%s3 : !llvm.ptr)
^bb_other:
  cf.br ^bb_text(%p : !llvm.ptr)
^bb_text(%s: !llvm.ptr):
  func.call @__kir_put_chars(%s) : (!llvm.ptr) -> ()
  %nl = arith.constant 10 : i32
  %r = func.call @putchar(%nl) : (i32) -> i32
  return
}

// An integer's digits in base 10 and a newline, written to a stack buffer back to front, then written out.
func.func private @__kir_print_int(%x: i32) {
  %w = arith.extsi %x : i32 to i64
  func.call @__kir_print_long(%w) : (i64) -> ()
  return
}

func.func private @__kir_print_long(%x: i64) {
  %null = llvm.mlir.zero : !llvm.ptr
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c10 = arith.constant 10 : i64
  %c23 = arith.constant 23 : i64
  %c24 = arith.constant 24 : i64
  %c25 = arith.constant 25 : i64
  %c48 = arith.constant 48 : i8
  %c45 = arith.constant 45 : i8
  %c10b = arith.constant 10 : i8
  %c0b = arith.constant 0 : i8
  %buf = llvm.alloca %c25 x i8 : (i64) -> !llvm.ptr
  %neg = arith.cmpi slt, %x, %c0 : i64
  %negx = arith.subi %c0, %x : i64
  %mag = arith.select %neg, %negx, %x : i64
  %nlp = llvm.getelementptr %buf[%c24] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %c10b, %nlp : i8, !llvm.ptr
  %nulp = llvm.getelementptr %buf[%c25] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %c0b, %nulp : i8, !llvm.ptr
  cf.br ^bb1(%mag, %c24 : i64, i64)
^bb1(%v: i64, %pos: i64):
  %d = arith.remui %v, %c10 : i64
  %d8 = arith.trunci %d : i64 to i8
  %ch = arith.addi %d8, %c48 : i8
  %pos1 = arith.subi %pos, %c1 : i64
  %dp = llvm.getelementptr %buf[%pos1] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %ch, %dp : i8, !llvm.ptr
  %q = arith.divui %v, %c10 : i64
  %more = arith.cmpi ne, %q, %c0 : i64
  cf.cond_br %more, ^bb1(%q, %pos1 : i64, i64), ^bb2
^bb2:
  cf.cond_br %neg, ^bb3, ^bb4(%pos1 : i64)
^bb3:
  %pos2 = arith.subi %pos1, %c1 : i64
  %mp = llvm.getelementptr %buf[%pos2] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %c45, %mp : i8, !llvm.ptr
  cf.br ^bb4(%pos2 : i64)
^bb4(%start: i64):
  %sp = llvm.getelementptr %buf[%start] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  func.call @__kir_put_bytes(%sp) : (!llvm.ptr) -> ()
  return
}

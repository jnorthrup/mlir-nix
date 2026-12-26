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

func.func private @__kir_put_chars(%p: !llvm.ptr) {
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

// C's puts: the bytes, then a newline
func.func @puts(%p: !llvm.ptr) {
  func.call @__kir_put_chars(%p) : (!llvm.ptr) -> ()
  %nl = arith.constant 10 : i32
  %r = func.call @putchar(%nl) : (i32) -> i32
  return
}

llvm.mlir.global internal constant @__kir_null("null\00") : !llvm.array<5 x i8>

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

// Kotlin's == on two references: the same object, or both null, or two strings with the same bytes.
func.func private @__kir_eq(%a: !llvm.ptr, %b: !llvm.ptr) -> i1 {
  %null = llvm.mlir.zero : !llvm.ptr
  %same = llvm.icmp "eq" %a, %b : !llvm.ptr
  cf.cond_br %same, ^bb1, ^bb2
^bb1:
  %true = arith.constant true
  cf.br ^bb6(%true : i1)
^bb2:
  %an = llvm.icmp "eq" %a, %null : !llvm.ptr
  %bn = llvm.icmp "eq" %b, %null : !llvm.ptr
  %eitherNull = arith.ori %an, %bn : i1
  cf.cond_br %eitherNull, ^bb5, ^bb3
^bb3:
  cf.br ^bb4(%a, %b : !llvm.ptr, !llvm.ptr)
^bb4(%pa: !llvm.ptr, %pb: !llvm.ptr):
  %ca = llvm.load %pa : !llvm.ptr -> i8
  %cb = llvm.load %pb : !llvm.ptr -> i8
  %diff = arith.cmpi ne, %ca, %cb : i8
  cf.cond_br %diff, ^bb5, ^bb7
^bb7:
  %zero = arith.constant 0 : i8
  %end = arith.cmpi eq, %ca, %zero : i8
  cf.cond_br %end, ^bb1, ^bb8
^bb8:
  %na = llvm.getelementptr %pa[1] : (!llvm.ptr) -> !llvm.ptr, i8
  %nb = llvm.getelementptr %pb[1] : (!llvm.ptr) -> !llvm.ptr, i8
  cf.br ^bb4(%na, %nb : !llvm.ptr, !llvm.ptr)
^bb5:
  %false = arith.constant false
  cf.br ^bb6(%false : i1)
^bb6(%r: i1):
  return %r : i1
}

func.func private @__kir_print_any(%p: !llvm.ptr) {
  %null = llvm.mlir.zero : !llvm.ptr
  %isnull = llvm.icmp "eq" %p, %null : !llvm.ptr
  %s = llvm.mlir.addressof @__kir_null : !llvm.ptr
  %shown = llvm.select %isnull, %s, %p : i1, !llvm.ptr
  func.call @__kir_put_chars(%shown) : (!llvm.ptr) -> ()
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
  func.call @__kir_put_chars(%sp) : (!llvm.ptr) -> ()
  return
}

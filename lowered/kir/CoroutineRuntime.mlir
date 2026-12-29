// The runtime of the kir lowering's coroutines (lib/Dialect/KirToStd.cpp): suspended coroutines resumed through
// their continuation.  It is linked with CcekRuntime.mlir, whose @malloc it uses, and only into a module that suspends:
// llvm.coro.resume in a module with no coroutine fails LLVM's codegen.

// COROUTINE_SUSPENDED: what a coroutine that has suspended returns, compared by address only
llvm.mlir.global internal constant @__kir_suspended("\00") : !llvm.array<1 x i8>

// A continuation of a coroutine's suspension point (40 bytes): [i32 kind = 1][i32 pad][ptr coroutine handle]
// [ptr result slot at 16][i8 resumed at 24][i8 armed at 25][ptr the coroutine's context at 32].
func.func private @__kir_cont_new(%hdl: !llvm.ptr, %slot: !llvm.ptr) -> !llvm.ptr {
  %c40 = arith.constant 40 : i64
  %p = func.call @malloc(%c40) : (i64) -> !llvm.ptr
  %one = arith.constant 1 : i32
  llvm.store %one, %p : i32, !llvm.ptr
  %hp = llvm.getelementptr %p[8] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %hdl, %hp : !llvm.ptr, !llvm.ptr
  %sp = llvm.getelementptr %p[16] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %slot, %sp : !llvm.ptr, !llvm.ptr
  %zero = arith.constant 0 : i8
  %rp = llvm.getelementptr %p[24] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %zero, %rp : i8, !llvm.ptr
  %ap = llvm.getelementptr %p[25] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %zero, %ap : i8, !llvm.ptr
  %null = llvm.mlir.zero : !llvm.ptr
  %xp = llvm.getelementptr %p[32] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %null, %xp : !llvm.ptr, !llvm.ptr
  return %p : !llvm.ptr
}

// Give a coroutine's frame back; its result is handed through, and LLVM must not see that it is the same (KirToStd.cpp's
// coroutineReturn says why).
func.func private @__kir_coro_done(%frame: !llvm.ptr, %result: !llvm.ptr) -> !llvm.ptr attributes {llvm.passthrough = ["noinline", "optnone"]} {
  func.call @free(%frame) : (!llvm.ptr) -> ()
  return %result : !llvm.ptr
}

func.func private @__kir_cont_context(%cont: !llvm.ptr) -> !llvm.ptr {
  %xp = llvm.getelementptr %cont[32] : (!llvm.ptr) -> !llvm.ptr, i8
  %x = llvm.load %xp : !llvm.ptr -> !llvm.ptr
  return %x : !llvm.ptr
}

// Resume a continuation with a value: the value goes in its result slot, and if the coroutine is suspended (armed),
// its llvm.coro.resume re-enters it.  Before it has suspended, only the slot is written (the coroutine then sees it
// resumed and goes on without suspending).
func.func private @__kir_cont_resume(%cont: !llvm.ptr, %value: !llvm.ptr) {
  %null = llvm.mlir.zero : !llvm.ptr
  %isnull = llvm.icmp "eq" %cont, %null : !llvm.ptr
  cf.cond_br %isnull, ^bb4, ^bb1
^bb1:
  %sp = llvm.getelementptr %cont[16] : (!llvm.ptr) -> !llvm.ptr, i8
  %slot = llvm.load %sp : !llvm.ptr -> !llvm.ptr
  llvm.store %value, %slot : !llvm.ptr, !llvm.ptr
  %one = arith.constant 1 : i8
  %rp = llvm.getelementptr %cont[24] : (!llvm.ptr) -> !llvm.ptr, i8
  llvm.store %one, %rp : i8, !llvm.ptr
  %ap = llvm.getelementptr %cont[25] : (!llvm.ptr) -> !llvm.ptr, i8
  %armed = llvm.load %ap : !llvm.ptr -> i8
  %zero = arith.constant 0 : i8
  %isArmed = llvm.icmp "ne" %armed, %zero : i8
  cf.cond_br %isArmed, ^bb2, ^bb4
^bb2:
  %hp = llvm.getelementptr %cont[8] : (!llvm.ptr) -> !llvm.ptr, i8
  %hdl = llvm.load %hp : !llvm.ptr -> !llvm.ptr
  "llvm.intr.coro.resume"(%hdl) : (!llvm.ptr) -> ()
  cf.br ^bb4
^bb4:
  return
}

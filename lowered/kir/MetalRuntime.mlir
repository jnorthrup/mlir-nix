// What a kir module takes from libc, for a run on QEMU's virt machine without one: exit, and the memory functions that
// LLVM's memset and memmove become where they are not inlined.  malloc and free are utils/mach/runtime.mlir's; putchar is
// utils/mach/<arch>/machine.mlir's; the rest of the kir runtime is CcekRuntime.mlir and CoroutineRuntime.mlir, which
// --kir-to-std links.

// exit(code): there is no process to leave: the trap turns the machine off (start.S's vector table)
func.func @exit(%code: i32) {
  "llvm.intr.trap"() : () -> ()
  return
}

func.func @memset(%p: !llvm.ptr, %x: i32, %n: i64) -> !llvm.ptr {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %b = arith.trunci %x : i32 to i8
  scf.for %i = %c0 to %n step %c1 : i64 {
    %at = llvm.getelementptr %p[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    llvm.store %b, %at : i8, !llvm.ptr
  }
  return %p : !llvm.ptr
}

// the bytes in the order that reads each before it is written over: the last first where the target is the higher
func.func @memmove(%to: !llvm.ptr, %from: !llvm.ptr, %n: i64) -> !llvm.ptr {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %last = arith.subi %n, %c1 : i64
  %up = llvm.icmp "ugt" %to, %from : !llvm.ptr
  scf.for %i = %c0 to %n step %c1 : i64 {
    %back = arith.subi %last, %i : i64
    %j = arith.select %up, %back, %i : i64
    %fp = llvm.getelementptr %from[%j] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %tp = llvm.getelementptr %to[%j] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %b = llvm.load %fp : !llvm.ptr -> i8
    llvm.store %b, %tp : i8, !llvm.ptr
  }
  return %to : !llvm.ptr
}
func.func @memcpy(%to: !llvm.ptr, %from: !llvm.ptr, %n: i64) -> !llvm.ptr {
  %r = func.call @memmove(%to, %from, %n) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  return %r : !llvm.ptr
}

// What the kernel's module takes from its host, on no host, and is the same on every machine: await, and the malloc
// and free a lane's later pages would ask for.  A hosted run gets malloc, free and putchar from libc and the module's
// own await.  Nothing in this file is the kernel: the kernel is the module (test/mlir/mach.mlir), the same one a hosted
// run executes.  What differs by machine is beside it, in <machine>/machine.mlir (putchar, irq, machine_start: the
// devices) and <machine>/start.S (the image's first words and the machine's registers).
//
//   await     the module's one way in: the next tick, and the machine asleep until it comes.  The first call starts the
//             machine's timer and its interrupt (machine_start).  Each call then hands on one tick that the machine's
//             irq has counted (tick), sleeping while there is none.  The check and the sleep are made with interrupts
//             masked (a pending one still ends the sleep), so a tick between them is not slept through.
//   tick      what an interrupt does to the kernel: one more is counted, and nothing else is touched.
//   malloc    a lane's pages past the first, which is in its frame.  Cut from one megabyte on 16 bytes and never given
//             back, null when it is spent; the kernel's fills never leave their first pages, so nothing calls it.
//   free      nothing: the arena is cut, not kept.

memref.global "private" @arena : memref<1048576xi8> = uninitialized
memref.global "private" @cut : memref<1xi64> = dense<[0]>
memref.global "private" @counted : memref<1xi64> = dense<[0]>
memref.global "private" @handed : memref<1xi64> = dense<[0]>
memref.global "private" @armed : memref<1xi64> = dense<[0]>

func.func private @sleep()
func.func private @irqs_off()
func.func private @irqs_on()
func.func private @machine_start()

// the ticks counted, read as an interrupt may have just changed them
func.func private @ticks() -> i64 {
  %counted = memref.get_global @counted : memref<1xi64>
  %address = memref.extract_aligned_pointer_as_index %counted : memref<1xi64> -> index
  %address64 = arith.index_cast %address : index to i64
  %cell = llvm.inttoptr %address64 : i64 to !llvm.ptr
  %n = llvm.load volatile %cell : !llvm.ptr -> i64
  return %n : i64
}

func.func @tick() {
  %c0 = arith.constant 0 : index
  %one = arith.constant 1 : i64
  %counted = memref.get_global @counted : memref<1xi64>
  %was = memref.load %counted[%c0] : memref<1xi64>
  %now = arith.addi %was, %one : i64
  memref.store %now, %counted[%c0] : memref<1xi64>
  return
}

func.func @await() -> i64 {
  %c0 = arith.constant 0 : index
  %one = arith.constant 1 : i64
  %zero = arith.constant 0 : i64
  %armed = memref.get_global @armed : memref<1xi64>
  %handed = memref.get_global @handed : memref<1xi64>
  %is_armed = memref.load %armed[%c0] : memref<1xi64>
  %first = arith.cmpi eq, %is_armed, %zero : i64
  scf.if %first {
    func.call @machine_start() : () -> ()
    memref.store %one, %armed[%c0] : memref<1xi64>
  }
  func.call @irqs_off() : () -> ()
  scf.while : () -> () {
    %counted = func.call @ticks() : () -> i64
    %given = memref.load %handed[%c0] : memref<1xi64>
    %none = arith.cmpi eq, %counted, %given : i64
    scf.condition(%none)
  } do {
    func.call @sleep() : () -> ()
    func.call @irqs_on() : () -> ()
    func.call @irqs_off() : () -> ()
    scf.yield
  }
  %given = memref.load %handed[%c0] : memref<1xi64>
  %next = arith.addi %given, %one : i64
  memref.store %next, %handed[%c0] : memref<1xi64>
  func.call @irqs_on() : () -> ()
  return %one : i64
}

func.func @malloc(%bytes: i64) -> !llvm.ptr {
  %c0 = arith.constant 0 : index
  %c15 = arith.constant 15 : i64
  %on16 = arith.constant -16 : i64
  %room = arith.constant 1048576 : i64
  %arena = memref.get_global @arena : memref<1048576xi8>
  %cut = memref.get_global @cut : memref<1xi64>
  %was = memref.load %cut[%c0] : memref<1xi64>
  %up = arith.addi %was, %c15 : i64
  %at = arith.andi %up, %on16 : i64
  %end = arith.addi %at, %bytes : i64
  %fits = arith.cmpi ule, %end, %room : i64
  %address = scf.if %fits -> (i64) {
    memref.store %end, %cut[%c0] : memref<1xi64>
    %base = memref.extract_aligned_pointer_as_index %arena : memref<1048576xi8> -> index
    %base64 = arith.index_cast %base : index to i64
    %here = arith.addi %base64, %at : i64
    scf.yield %here : i64
  } else {
    %null = arith.constant 0 : i64
    scf.yield %null : i64
  }
  %page = llvm.inttoptr %address : i64 to !llvm.ptr
  return %page : !llvm.ptr
}

func.func @free(%page: !llvm.ptr) {
  return
}

// The words a compiler writes for a copy: clang lowers llvm.memset/memcpy/memmove on a big object to libc's.  On no host
// these are the three loops, and exit returns (the image's @main going on to return is the machine's SYSTEM_OFF).
func.func @memset(%dst: !llvm.ptr, %byte: i32, %n: i64) -> !llvm.ptr {
  %zero = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %b = arith.trunci %byte : i32 to i8
  %done = scf.while (%i = %zero) : (i64) -> i64 {
    %more = arith.cmpi slt, %i, %n : i64
    scf.condition(%more) %i : i64
  } do {
  ^bb0(%i: i64):
    %p = llvm.getelementptr %dst[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    llvm.store %b, %p : i8, !llvm.ptr
    %next = arith.addi %i, %one : i64
    scf.yield %next : i64
  }
  return %dst : !llvm.ptr
}

func.func @memcpy(%dst: !llvm.ptr, %src: !llvm.ptr, %n: i64) -> !llvm.ptr {
  %zero = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %done = scf.while (%i = %zero) : (i64) -> i64 {
    %more = arith.cmpi slt, %i, %n : i64
    scf.condition(%more) %i : i64
  } do {
  ^bb0(%i: i64):
    %ps = llvm.getelementptr %src[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %b = llvm.load %ps : !llvm.ptr -> i8
    %pd = llvm.getelementptr %dst[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    llvm.store %b, %pd : i8, !llvm.ptr
    %next = arith.addi %i, %one : i64
    scf.yield %next : i64
  }
  return %dst : !llvm.ptr
}

func.func @memmove(%dst: !llvm.ptr, %src: !llvm.ptr, %n: i64) -> !llvm.ptr {
  %zero = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %di = llvm.ptrtoint %dst : !llvm.ptr to i64
  %si = llvm.ptrtoint %src : !llvm.ptr to i64
  %under = arith.cmpi slt, %di, %si : i64
  scf.if %under {
    %done = scf.while (%i = %zero) : (i64) -> i64 {
      %more = arith.cmpi slt, %i, %n : i64
      scf.condition(%more) %i : i64
    } do {
    ^bb0(%i: i64):
      %ps = llvm.getelementptr %src[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
      %b = llvm.load %ps : !llvm.ptr -> i8
      %pd = llvm.getelementptr %dst[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
      llvm.store %b, %pd : i8, !llvm.ptr
      %next = arith.addi %i, %one : i64
      scf.yield %next : i64
    }
  } else {
    %doneb = scf.while (%j = %n) : (i64) -> i64 {
      %moreb = arith.cmpi sgt, %j, %zero : i64
      scf.condition(%moreb) %j : i64
    } do {
    ^bb0(%j: i64):
      %k = arith.subi %j, %one : i64
      %psb = llvm.getelementptr %src[%k] : (!llvm.ptr, i64) -> !llvm.ptr, i8
      %bb = llvm.load %psb : !llvm.ptr -> i8
      %pdb = llvm.getelementptr %dst[%k] : (!llvm.ptr, i64) -> !llvm.ptr, i8
      llvm.store %bb, %pdb : i8, !llvm.ptr
      scf.yield %k : i64
    }
  }
  return %dst : !llvm.ptr
}

func.func @exit(%code: i32) {
  return
}

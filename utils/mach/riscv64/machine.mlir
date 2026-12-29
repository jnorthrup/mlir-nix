// The devices of QEMU's virt machine for riscv64, in machine mode, as the kernel's runtime needs them
// (../runtime.mlir): a 16550 for the serial line and the machine timer.  Device registers are read and written as
// volatile.
//
//   putchar        a byte to the 16550 at 0x1000_0000.  The line status register (5) says THRE, bit 5, when the
//                  holding register is empty; then the byte goes to it (0)
//   serial_poll    a byte the serial line has received, or -1 while there is none: DR, bit 0 of the line status register
//   timer_arm      the machine timer set to interrupt a hundredth of a second from now: the time at 0x0200_BFF8 and
//                  the time to interrupt at, at 0x0200_4000, both in ticks of 10 MHz.  Setting it takes the pending
//                  interrupt away
//   machine_start  the timer armed and its interrupt let through
//   irq            an interrupt, entered from start.S's trap with its cause: the machine timer's (interrupt 7) is
//                  counted (tick) and the timer armed again
//   virtio_mmio    where the virtio-mmio transports are, for ../virtio-net.mlir: 8 of 0x1000 bytes from 0x1000_1000
//                  (the device tree's virtio_mmio@10001000 to virtio_mmio@10008000), 0 past the last
//
// timer_irq_on is start.S's: which interrupts are let through is a register of the machine.

func.func private @tick()
func.func private @timer_irq_on()

func.func @putchar(%char: i32) -> i32 {
  %data_at = arith.constant 268435456 : i64
  %status_at = arith.constant 268435461 : i64
  %data = llvm.inttoptr %data_at : i64 to !llvm.ptr
  %status = llvm.inttoptr %status_at : i64 to !llvm.ptr
  %thre = arith.constant 32 : i8
  %none = arith.constant 0 : i8
  scf.while : () -> () {
    %now = llvm.load volatile %status : !llvm.ptr -> i8
    %empty = arith.andi %now, %thre : i8
    %wait = arith.cmpi eq, %empty, %none : i8
    scf.condition(%wait)
  } do {
    scf.yield
  }
  %byte = arith.trunci %char : i32 to i8
  llvm.store volatile %byte, %data : i8, !llvm.ptr
  return %char : i32
}

func.func @serial_poll() -> i32 {
  %data_at = arith.constant 268435456 : i64
  %status_at = arith.constant 268435461 : i64
  %data = llvm.inttoptr %data_at : i64 to !llvm.ptr
  %status = llvm.inttoptr %status_at : i64 to !llvm.ptr
  %dr = arith.constant 1 : i8
  %none = arith.constant 0 : i8
  %nothing = arith.constant -1 : i32
  %now = llvm.load volatile %status : !llvm.ptr -> i8
  %ready = arith.andi %now, %dr : i8
  %has = arith.cmpi ne, %ready, %none : i8
  %got = scf.if %has -> (i32) {
    %char = llvm.load volatile %data : !llvm.ptr -> i8
    %wide = arith.extui %char : i8 to i32
    scf.yield %wide : i32
  } else {
    scf.yield %nothing : i32
  }
  return %got : i32
}

func.func @timer_arm() {
  %time_at = arith.constant 33603576 : i64
  %compare_at = arith.constant 33570816 : i64
  %time = llvm.inttoptr %time_at : i64 to !llvm.ptr
  %compare = llvm.inttoptr %compare_at : i64 to !llvm.ptr
  %hundredth = arith.constant 100000 : i64
  %now = llvm.load volatile %time : !llvm.ptr -> i64
  %then = arith.addi %now, %hundredth : i64
  llvm.store volatile %then, %compare : i64, !llvm.ptr
  return
}

func.func @machine_start() {
  func.call @timer_arm() : () -> ()
  func.call @timer_irq_on() : () -> ()
  return
}

func.func @virtio_mmio(%slot: i32) -> i64 {
  %first = arith.constant 268439552 : i64
  %each = arith.constant 4096 : i64
  %transports = arith.constant 8 : i32
  %nowhere = arith.constant 0 : i64
  %n = arith.extui %slot : i32 to i64
  %offset = arith.muli %n, %each : i64
  %here = arith.addi %first, %offset : i64
  %has = arith.cmpi ult, %slot, %transports : i32
  %at = arith.select %has, %here, %nowhere : i64
  return %at : i64
}

func.func @irq(%cause: i64) {
  %machine_timer = arith.constant -9223372036854775801 : i64
  %is_tick = arith.cmpi eq, %cause, %machine_timer : i64
  scf.if %is_tick {
    func.call @tick() : () -> ()
    func.call @timer_arm() : () -> ()
  }
  return
}

// The devices of QEMU's virt machine for riscv64, in machine mode, as the kernel's runtime needs them
// (../runtime.mlir): a 16550 for the serial line, the machine timer, and the interrupt controller (the PLIC at
// 0x0c00_0000, whose context 0 is this hart's machine mode).  Device registers are read and written as volatile.
//
//   uart_put       a byte to the 16550 at 0x1000_0000.  The line status register (5) says THRE, bit 5, when the
//                  holding register is empty; then the byte goes to it (0)
//   uart_ready     whether the 16550 holds a received byte: DR, bit 0 of the line status register
//   uart_poll      the next of them, -1 while there is none
//   uart_listen    its receive interrupt (source 10; bit 0 of the interrupt enable register, 1) let through once
//   timer_arm      the machine timer set to interrupt a hundredth of a second from now: the time at 0x0200_BFF8 and
//                  the time to interrupt at, at 0x0200_4000, both in ticks of 10 MHz.  Setting it takes the pending
//                  interrupt away
//   machine_start  the timer armed and its interrupt let through
//   irq            an interrupt, entered from start.S's trap with its cause.  The machine timer's (interrupt 7) is
//                  counted (tick) and the timer armed again.  The PLIC's (interrupt 11) is claimed (0x20_0004): the
//                  16550's is masked, for it lasts as long as a byte is not read, and a virtio transport's is
//                  acknowledged there too.  Then it is completed
//   virtio_mmio    where the virtio-mmio transports are, for ../virtio-net.mlir and ../virtio-console.mlir: 8 of 0x1000
//                  bytes from 0x1000_1000 (the device tree's virtio_mmio@10001000 to virtio_mmio@10008000), 0 past the
//                  last
//   virtio_listen  a transport's interrupt (sources 1 to 8) let through.  Nobody lets the network device's through: its
//                  driver polls
//
// timer_irq_on and external_irq_on are start.S's: which interrupts are let through is a register of the machine.

func.func private @tick()
func.func private @timer_irq_on()
func.func private @external_irq_on()

func.func private @device_write(%at: i64, %v: i32) {
  %register = llvm.inttoptr %at : i64 to !llvm.ptr
  llvm.store volatile %v, %register : i32, !llvm.ptr
  return
}

func.func private @device_read(%at: i64) -> i32 {
  %register = llvm.inttoptr %at : i64 to !llvm.ptr
  %v = llvm.load volatile %register : !llvm.ptr -> i32
  return %v : i32
}

func.func @uart_put(%char: i32) {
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
  return
}

func.func @uart_ready() -> i1 {
  %status_at = arith.constant 268435461 : i64
  %status = llvm.inttoptr %status_at : i64 to !llvm.ptr
  %dr = arith.constant 1 : i8
  %none = arith.constant 0 : i8
  %now = llvm.load volatile %status : !llvm.ptr -> i8
  %ready = arith.andi %now, %dr : i8
  %has = arith.cmpi ne, %ready, %none : i8
  return %has : i1
}

func.func @uart_poll() -> i32 {
  %data_at = arith.constant 268435456 : i64
  %data = llvm.inttoptr %data_at : i64 to !llvm.ptr
  %nothing = arith.constant -1 : i32
  %has = func.call @uart_ready() : () -> i1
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

// the 16550's receive interrupt asked for (1) or not (0)
func.func private @uart_interrupt(%on: i8) {
  %enable_at = arith.constant 268435457 : i64
  %enable = llvm.inttoptr %enable_at : i64 to !llvm.ptr
  llvm.store volatile %on, %enable : i8, !llvm.ptr
  return
}

// one source of the PLIC let through: a priority above its threshold (0), a word a source, and its bit in the enable
// word of context 0 (0x2000)
func.func private @interrupt_on(%source: i32) {
  %priorities = arith.constant 201326592 : i64
  %enable = arith.constant 201334784 : i64
  %four = arith.constant 4 : i64
  %one = arith.constant 1 : i32
  %source64 = arith.extui %source : i32 to i64
  %offset = arith.muli %source64, %four : i64
  %priority = arith.addi %priorities, %offset : i64
  %bit = arith.shli %one, %source : i32
  %was = func.call @device_read(%enable) : (i64) -> i32
  %now = arith.ori %was, %bit : i32
  func.call @device_write(%priority, %one) : (i64, i32) -> ()
  func.call @device_write(%enable, %now) : (i64, i32) -> ()
  func.call @external_irq_on() : () -> ()
  return
}

func.func @uart_listen() {
  %uart = arith.constant 10 : i32
  %on = arith.constant 1 : i8
  func.call @interrupt_on(%uart) : (i32) -> ()
  func.call @uart_interrupt(%on) : (i8) -> ()
  return
}

func.func @virtio_listen(%slot: i32) {
  %one = arith.constant 1 : i32
  %source = arith.addi %slot, %one : i32
  func.call @interrupt_on(%source) : (i32) -> ()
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
  %machine_external = arith.constant -9223372036854775797 : i64
  %is_tick = arith.cmpi eq, %cause, %machine_timer : i64
  scf.if %is_tick {
    func.call @tick() : () -> ()
    func.call @timer_arm() : () -> ()
  }
  %is_external = arith.cmpi eq, %cause, %machine_external : i64
  scf.if %is_external {
    %claim = arith.constant 203423748 : i64
    %uart = arith.constant 10 : i32
    %one = arith.constant 1 : i32
    %nowhere = arith.constant 0 : i64
    %source = func.call @device_read(%claim) : (i64) -> i32
    %is_uart = arith.cmpi eq, %source, %uart : i32
    scf.if %is_uart {
      %off = arith.constant 0 : i8
      func.call @uart_interrupt(%off) : (i8) -> ()
    }
    %slot = arith.subi %source, %one : i32
    %transport = func.call @virtio_mmio(%slot) : (i32) -> i64
    %is_virtio = arith.cmpi ne, %transport, %nowhere : i64
    scf.if %is_virtio {
      %status = arith.constant 96 : i64
      %acknowledged = arith.constant 100 : i64
      %status_at = arith.addi %transport, %status : i64
      %acknowledged_at = arith.addi %transport, %acknowledged : i64
      %what = func.call @device_read(%status_at) : (i64) -> i32
      func.call @device_write(%acknowledged_at, %what) : (i64, i32) -> ()
    }
    func.call @device_write(%claim, %source) : (i64, i32) -> ()
  }
  return
}

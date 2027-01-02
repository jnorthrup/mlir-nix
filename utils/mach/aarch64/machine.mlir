// The devices of QEMU's virt machine for aarch64, as the kernel's runtime needs them (../runtime.mlir): a PL011 for the
// serial line, the interrupt controller (GIC version 2: the distributor at 0x0800_0000, the CPU interface at
// 0x0801_0000) and interrupt 30, the EL1 physical timer.  Device registers are read and written as volatile.
//
//   uart_put       a byte to the PL011 at 0x0900_0000.  The flag register (0x18) says TXFF, bit 5, while the transmit
//                  FIFO is full; then the byte goes to the data register (0x00)
//   uart_ready     whether the PL011 holds a received byte: RXFE, bit 4 of the flag register, says that it does not
//   uart_poll      the next of them, -1 while there is none
//   uart_listen    its receive interrupt (33; RXIM, bit 4 of the mask register, 0x38) let through once
//   machine_start  interrupt 30 let through and the timer armed
//   irq            an interrupt, entered from start.S's vector: acknowledged; the timer's is counted (tick) and the
//                  timer armed again; the PL011's is masked, for it lasts as long as a byte is not read; a virtio
//                  transport's is acknowledged there too.  Then its end is written
//   virtio_mmio    where the virtio-mmio transports are, for ../virtio-net.mlir and ../virtio-console.mlir: 32 of 0x200
//                  bytes from 0x0a00_0000 (the device tree's virtio_mmio@a000000 to virtio_mmio@a003e00), 0 past the
//                  last
//   virtio_listen  a transport's interrupt (48 to 79, the device tree's SPI 16 + slot) let through.  Nobody lets the
//                  network device's through: its driver polls
//
// timer_arm is start.S's: the timer is a system register.

func.func private @tick()
func.func private @timer_arm()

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
  %data = arith.constant 150994944 : i64
  %flags = arith.constant 150994968 : i64
  %txff = arith.constant 32 : i32
  %none = arith.constant 0 : i32
  scf.while : () -> () {
    %now = func.call @device_read(%flags) : (i64) -> i32
    %full = arith.andi %now, %txff : i32
    %wait = arith.cmpi ne, %full, %none : i32
    scf.condition(%wait)
  } do {
    scf.yield
  }
  func.call @device_write(%data, %char) : (i64, i32) -> ()
  return
}

func.func @uart_ready() -> i1 {
  %flags = arith.constant 150994968 : i64
  %rxfe = arith.constant 16 : i32
  %none = arith.constant 0 : i32
  %now = func.call @device_read(%flags) : (i64) -> i32
  %empty = arith.andi %now, %rxfe : i32
  %has = arith.cmpi eq, %empty, %none : i32
  return %has : i1
}

func.func @uart_poll() -> i32 {
  %data = arith.constant 150994944 : i64
  %nothing = arith.constant -1 : i32
  %byte = arith.constant 255 : i32
  %has = func.call @uart_ready() : () -> i1
  %got = scf.if %has -> (i32) {
    %word = func.call @device_read(%data) : (i64) -> i32
    %char = arith.andi %word, %byte : i32
    scf.yield %char : i32
  } else {
    scf.yield %nothing : i32
  }
  return %got : i32
}

// one interrupt let through: the distributor and the CPU interface on, every priority, and its bit in the distributor's
// set-enable registers (0x100, 32 to a register)
func.func private @interrupt_on(%id: i32) {
  %distributor = arith.constant 134217728 : i64
  %set_enable = arith.constant 134217984 : i64
  %interface = arith.constant 134283264 : i64
  %priority_mask = arith.constant 134283268 : i64
  %on = arith.constant 1 : i32
  %any_priority = arith.constant 255 : i32
  %five = arith.constant 5 : i32
  %four = arith.constant 4 : i64
  %within = arith.constant 31 : i32
  %which = arith.shrui %id, %five : i32
  %which64 = arith.extui %which : i32 to i64
  %offset = arith.muli %which64, %four : i64
  %at = arith.addi %set_enable, %offset : i64
  %place = arith.andi %id, %within : i32
  %bit = arith.shli %on, %place : i32
  func.call @device_write(%distributor, %on) : (i64, i32) -> ()
  func.call @device_write(%at, %bit) : (i64, i32) -> ()
  func.call @device_write(%priority_mask, %any_priority) : (i64, i32) -> ()
  func.call @device_write(%interface, %on) : (i64, i32) -> ()
  return
}

func.func @machine_start() {
  %timer = arith.constant 30 : i32
  func.call @interrupt_on(%timer) : (i32) -> ()
  func.call @timer_arm() : () -> ()
  return
}

func.func @uart_listen() {
  %mask = arith.constant 150995000 : i64
  %rxim = arith.constant 16 : i32
  %uart = arith.constant 33 : i32
  func.call @interrupt_on(%uart) : (i32) -> ()
  func.call @device_write(%mask, %rxim) : (i64, i32) -> ()
  return
}

func.func @virtio_listen(%slot: i32) {
  %first = arith.constant 48 : i32
  %id = arith.addi %first, %slot : i32
  func.call @interrupt_on(%id) : (i32) -> ()
  return
}

func.func @virtio_mmio(%slot: i32) -> i64 {
  %first = arith.constant 167772160 : i64
  %each = arith.constant 512 : i64
  %transports = arith.constant 32 : i32
  %nowhere = arith.constant 0 : i64
  %n = arith.extui %slot : i32 to i64
  %offset = arith.muli %n, %each : i64
  %here = arith.addi %first, %offset : i64
  %has = arith.cmpi ult, %slot, %transports : i32
  %at = arith.select %has, %here, %nowhere : i64
  return %at : i64
}

func.func @irq() {
  %acknowledge = arith.constant 134283276 : i64
  %end = arith.constant 134283280 : i64
  %id_bits = arith.constant 1023 : i32
  %timer = arith.constant 30 : i32
  %uart = arith.constant 33 : i32
  %first_transport = arith.constant 48 : i32
  %nowhere = arith.constant 0 : i64
  %spurious = arith.constant 1020 : i32
  %taken = func.call @device_read(%acknowledge) : (i64) -> i32
  %id = arith.andi %taken, %id_bits : i32
  %is_tick = arith.cmpi eq, %id, %timer : i32
  scf.if %is_tick {
    func.call @tick() : () -> ()
    func.call @timer_arm() : () -> ()
  }
  %is_uart = arith.cmpi eq, %id, %uart : i32
  scf.if %is_uart {
    %mask = arith.constant 150995000 : i64
    %none = arith.constant 0 : i32
    func.call @device_write(%mask, %none) : (i64, i32) -> ()
  }
  %slot = arith.subi %id, %first_transport : i32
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
  %real = arith.cmpi ult, %id, %spurious : i32
  scf.if %real {
    func.call @device_write(%end, %taken) : (i64, i32) -> ()
  }
  return
}

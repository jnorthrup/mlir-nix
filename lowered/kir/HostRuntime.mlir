// What a hosted run of a kir module that calls utils/mach/runtime.mlir's functions does: one tick, no machine.
// On QEMU the real utils/mach/runtime.mlir, utils/mach/<arch>/machine.mlir and start.S are linked instead (the
// timer interrupt, the fault handler, the serial line).  Splice this beside CcekRuntime.mlir for a hosted run.

func.func @await() -> i64 {
  %one = arith.constant 1 : i64
  return %one : i64
}

// the serial line is standard input, and its end is Ctrl-D: a line has no end of its own
func.func private @getchar() -> i32
func.func @serial_poll() -> i32 {
  %none = arith.constant 0 : i32
  %eot = arith.constant 4 : i32
  %c = func.call @getchar() : () -> i32
  %over = arith.cmpi slt, %c, %none : i32
  %r = arith.select %over, %eot, %c : i32
  return %r : i32
}

// serial_poll itself waits for standard input
func.func @serial_await() {
  return
}

func.func @machine_start() {
  return
}

func.func @tick() {
  return
}

func.func @ticks() -> i64 {
  %zero = arith.constant 0 : i64
  return %zero : i64
}

func.func @sleep() {
  return
}

func.func @irqs_off() {
  return
}

func.func @irqs_on() {
  return
}

func.func @virtio_mmio(%slot: i32) -> i64 {
  %zero = arith.constant 0 : i64
  return %zero : i64
}

// byte i of the network device's MAC: 52:54:00:12:34:56, the same bytes test/mlir/nos.mlir scripts
func.func @nic_mac(%i: i32) -> i32 {
  %mac = memref.get_global @host_mac : memref<6xi32>
  %at = arith.index_cast %i : i32 to index
  %byte = memref.load %mac[%at] : memref<6xi32>
  return %byte : i32
}
memref.global "private" constant @host_mac : memref<6xi32> = dense<[82, 84, 0, 18, 52, 86]>

func.func @nic_poll() -> i32 {
  %zero = arith.constant 0 : i32
  return %zero : i32
}

func.func @nic_byte(%i: i32) -> i32 {
  %zero = arith.constant 0 : i32
  return %zero : i32
}

func.func @nic_put(%byte: i32) {
  return
}

func.func @nic_commit() {
  return
}

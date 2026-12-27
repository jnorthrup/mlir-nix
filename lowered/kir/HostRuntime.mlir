// What a hosted run of a kir module that calls utils/mach/runtime.mlir's functions does: one tick, no machine.
// On QEMU the real utils/mach/runtime.mlir, utils/mach/<arch>/machine.mlir and start.S are linked instead (the
// timer interrupt, the fault handler, the serial line).  Splice this beside CcekRuntime.mlir for a hosted run.

func.func @await() -> i64 {
  %one = arith.constant 1 : i64
  return %one : i64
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

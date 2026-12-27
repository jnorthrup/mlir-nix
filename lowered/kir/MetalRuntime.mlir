// What a kir module takes from the metal when it runs on QEMU's virt machine without libc: abort, for a failed
// cf.assert (llvm.trap; start.S's vector table turns the machine off).  malloc and free are utils/mach/runtime.mlir's;
// putchar is utils/mach/<arch>/machine.mlir's; the rest of the kir runtime is CcekRuntime.mlir and CoroutineRuntime.mlir.

func.func @abort() {
  "llvm.intr.trap"() : () -> ()
  return
}

// exit(code): there is no process to leave: the trap turns the machine off (start.S's vector table)
func.func @exit(%code: i32) {
  "llvm.intr.trap"() : () -> ()
  return
}

/* QEMU's virt machine for riscv64 with no firmware: RAM from 0x8000_0000, and the image at its start, where the reset
   vector jumps in machine mode.  The link is an ELF only until llvm-objcopy takes the words out of it: what boots is
   those words, and the BSS and the stack are memory past them that the header's image size claims and start.S clears.
   A port costs its allocator's frame its room, and a lane a page a column, so the stack is a megabyte. */
ENTRY(_start)
SECTIONS {
  . = 0x80000000;
  .text : { *(.text.boot) *(.text*) }
  .rodata : { *(.rodata*) *(.srodata*) }
  . = ALIGN(8);
  .data : { data_start = .; *(.data*) *(.sdata*) }
  . = ALIGN(8);
  .bss : { bss_start = .; *(.bss*) *(.sbss*) *(COMMON) . = ALIGN(8); bss_end = .; }
  . = ALIGN(16);
  . += 0x100000;
  stack_top = .;
  image_size = stack_top - _start;
  /* nothing unwinds here; unnamed, the tables would go before .text, and start.S, where there is no .rodata to go after */
  /DISCARD/ : { *(.eh_frame*) }
}

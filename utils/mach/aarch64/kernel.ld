/* QEMU's virt machine: RAM from 0x4000_0000, and the image 2 MiB in, where a loader that reads start.S's header (a text
   offset of 0) puts it.  The link is an ELF only until llvm-objcopy takes the words out of it: what boots is those
   words, and the BSS and the stack are memory past them that the header's image size claims and start.S clears.
   A port costs its allocator's frame a page a column (trikeshed.lane), so the stack is a megabyte. */
ENTRY(_start)
SECTIONS {
  . = 0x40200000;
  .text : { *(.text.boot) *(.text*) }
  .rodata : { *(.rodata*) }
  . = ALIGN(8);
  .data : { data_start = .; *(.data*) }
  .bss : { bss_start = .; *(.bss*) *(COMMON) . = ALIGN(8); bss_end = .; }
  . = ALIGN(16);
  . += 0x100000;
  stack_top = .;
  image_size = stack_top - _start;
  /* nothing unwinds here; unnamed, the tables would go before .text, and start.S, where there is no .rodata to go after */
  /DISCARD/ : { *(.eh_frame*) }
}

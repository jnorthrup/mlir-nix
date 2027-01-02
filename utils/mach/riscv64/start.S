// The first words of the kernel's image and its first instructions on QEMU's virt machine for riscv64 with no firmware
// (-bios none): the reset vector jumps to the start of RAM in machine mode, interrupts off.
//
// The image is its words at an address, and it opens as the aarch64 one does (../aarch64/start.S, after VSTa's kernel):
// a jump over the words a loader reads, here riscv's own boot image header.  A loader needs no executable format to
// place it, and this file is the only one that knows a loader's words.
//
// Then: a stack, the trap vector, the BSS cleared (the image carries none and a loader leaves what the memory held), the
// module's @main, and the machine turned off when it returns or when anything faults.  There is no address translation
// to set up: machine mode reads RAM as it lies.
    .section .text.boot, "ax"
    .globl _start
    .option push
    .option norvc
_start:
    j       boot                        // code0
    .word   0                           // code1
    .dword  0                           // text_offset: the image sits at the start of RAM
    .dword  image_size                  // through the BSS and the stack: memory the loader keeps clear of its own
    .dword  0                           // flags: little endian
    .word   2                           // the header's version, 0.2
    .word   0
    .dword  0
    .ascii  "RISCV\0\0\0"               // magic
    .ascii  "RSC\x05"                   // magic2
    .word   0
    .option pop
boot:
    csrw    mie, zero
    la      sp, stack_top
    la      t0, trap
    csrw    mtvec, t0
    la      t0, bss_start
    la      t1, bss_end
1:  bgeu    t0, t1, 2f
    sd      zero, 0(t0)
    addi    t0, t0, 8
    j       1b
2:  call    main
machine_off:
off:
    li      t0, 0x100000                // the test device: 0x5555 turns the machine off
    li      t1, 0x5555
    sw      t1, 0(t0)
3:  wfi
    j       3b

// The machine's registers for ../runtime.mlir's turn and for machine.mlir: sleep until an interrupt is pending, mask and
// unmask interrupts, and the machine timer's interrupt and the interrupt controller's let through.
    .globl  sleep, irqs_off, irqs_on, timer_irq_on, external_irq_on, heap_collect, machine_off
sleep:
    wfi
    ret
irqs_off:
    csrci   mstatus, 8
    ret
irqs_on:
    csrsi   mstatus, 8
    ret
timer_irq_on:
    li      t0, 128                     // mie.MTIE
    csrs    mie, t0
    ret
external_irq_on:
    li      t0, 2048                    // mie.MEIE
    csrs    mie, t0
    ret

// ../runtime.mlir's collection reads the stack from here up.  What a caller holds in a register that a call keeps is put
// there first; what it holds in any other it has put there itself.
heap_collect:
    addi    sp, sp, -112
    sd      ra, 0(sp)
    sd      s0, 8(sp)
    sd      s1, 16(sp)
    sd      s2, 24(sp)
    sd      s3, 32(sp)
    sd      s4, 40(sp)
    sd      s5, 48(sp)
    sd      s6, 56(sp)
    sd      s7, 64(sp)
    sd      s8, 72(sp)
    sd      s9, 80(sp)
    sd      s10, 88(sp)
    sd      s11, 96(sp)
    mv      a0, sp
    call    heap_collect_from
    ld      ra, 0(sp)
    addi    sp, sp, 112
    ret

// A trap taken on this stack.  An interrupt: every register a call may change is kept, machine.mlir's irq runs on the
// cause, and the interrupted code goes on.  Anything else is a fault, and the machine goes off: what the serial line
// holds is all there is.
    .balign 4
trap:
    addi    sp, sp, -128
    sd      ra, 0(sp)
    sd      t0, 8(sp)
    sd      t1, 16(sp)
    sd      t2, 24(sp)
    sd      a0, 32(sp)
    sd      a1, 40(sp)
    sd      a2, 48(sp)
    sd      a3, 56(sp)
    sd      a4, 64(sp)
    sd      a5, 72(sp)
    sd      a6, 80(sp)
    sd      a7, 88(sp)
    sd      t3, 96(sp)
    sd      t4, 104(sp)
    sd      t5, 112(sp)
    sd      t6, 120(sp)
    csrr    a0, mcause
    bgez    a0, off
    call    irq
    ld      ra, 0(sp)
    ld      t0, 8(sp)
    ld      t1, 16(sp)
    ld      t2, 24(sp)
    ld      a0, 32(sp)
    ld      a1, 40(sp)
    ld      a2, 48(sp)
    ld      a3, 56(sp)
    ld      a4, 64(sp)
    ld      a5, 72(sp)
    ld      a6, 80(sp)
    ld      a7, 88(sp)
    ld      t3, 96(sp)
    ld      t4, 104(sp)
    ld      t5, 112(sp)
    ld      t6, 120(sp)
    addi    sp, sp, 128
    mret

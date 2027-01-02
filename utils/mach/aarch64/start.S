// The first words of the kernel's image and its first instructions on QEMU's virt machine (aarch64, entered at EL1 with
// the MMU off).
//
// The image is its words at an address, and it opens as VSTa's kernel does (os/mach/locore.s: `_start: jmp 1f`, then the
// Multiboot words for where the text starts, where the data ends, where the program ends and where to enter): a branch
// over the words a loader reads, here aarch64's own boot image header.  A loader needs no executable format to place
// it, and this file is the only one that knows a loader's words.
//
// Then: the BSS cleared (the image carries none and a loader leaves what the memory held), a stack, a vector table, an
// identity map so that RAM is ordinary memory (with the MMU off every data access is a device access, and an unaligned
// or a vector store faults), the vector registers the compiler may use, the module's @main, and PSCI's SYSTEM_OFF when
// it returns or when anything faults.
    .section .text.boot, "ax"
    .globl _start
_start:
    b       boot                        // code0
    .long   0                           // code1
    .quad   0                           // text_offset: the image sits at a 2 MiB boundary
    .quad   image_size                  // through the BSS and the stack: memory the loader keeps clear of its own
    .quad   0x2                         // flags: little endian, 4K pages, as near the base of RAM as it fits
    .quad   0, 0, 0
    .long   0x644d5241                  // magic: "ARM\x64"
    .long   0
boot:
    adrp    x0, bss_start
    add     x0, x0, :lo12:bss_start
    adrp    x1, bss_end
    add     x1, x1, :lo12:bss_end
1:  cmp     x0, x1
    b.hs    2f
    str     xzr, [x0], #8
    b       1b
2:
    adrp    x0, stack_top
    add     x0, x0, :lo12:stack_top
    mov     sp, x0
    adrp    x0, vectors
    add     x0, x0, :lo12:vectors
    msr     vbar_el1, x0

    // One level-1 table of 1 GiB blocks, each address its own: [0, 1G) the devices, [1G, 2G) the RAM.
    adrp    x0, translation
    add     x0, x0, :lo12:translation
    ldr     x1, =0x0060000000000405     // a block of attribute 1, accessed, never executed
    str     x1, [x0]
    ldr     x1, =0x0000000040000701     // a block at 1G of attribute 0, accessed, inner shareable
    str     x1, [x0, #8]
    msr     ttbr0_el1, x0
    mov     x1, #0x00ff                 // MAIR: attribute 0 normal write-back memory, attribute 1 device nGnRnE
    msr     mair_el1, x1
    ldr     x1, =0x0000000000803519     // TCR: T0SZ 25 (the walk starts at level 1), 4K granule, no TTBR1 walks
    msr     tcr_el1, x1
    tlbi    vmalle1
    dsb     nsh
    isb
    mrs     x1, sctlr_el1
    orr     x1, x1, #0x1                // M: the MMU
    orr     x1, x1, #0x4                // C: the data cache
    orr     x1, x1, #0x1000             // I: the instruction cache
    msr     sctlr_el1, x1
    isb

    mrs     x0, cpacr_el1
    orr     x0, x0, #(3 << 20)          // FPEN: no trap on the vector registers
    msr     cpacr_el1, x0
    isb
    mov     x0, #0x09000000             // the PL011: UARTCR = UARTEN | TXE | RXE.  UARTLCR_H is left as it is: a write
                                        // that turns the FIFOs on empties them, of what was typed before this too
    mov     w1, #0x301
    str     w1, [x0, #0x30]
    bl      main
machine_off:
off:
    movz    x0, #0x0008                 // PSCI SYSTEM_OFF, 0x84000008, by hvc: virt's conduit without EL2
    movk    x0, #0x8400, lsl #16
    hvc     #0
3:  wfi
    b       3b
    .ltorg

// The machine's registers for ../runtime.mlir's turn and for machine.mlir: sleep until an interrupt is pending, mask and
// unmask interrupts, and the virtual timer set to raise its interrupt a hundredth of a second from now (the one timer that
// QEMU and a hypervisor both give a machine at EL1).
    .globl  sleep, irqs_off, irqs_on, timer_arm, heap_collect, machine_off
sleep:
    wfi
    ret
irqs_off:
    msr     daifset, #2
    ret
irqs_on:
    msr     daifclr, #2
    ret
timer_arm:
    mrs     x0, cntfrq_el0
    mov     x1, #100
    udiv    x0, x0, x1
    msr     cntv_tval_el0, x0
    mov     x0, #1                      // ENABLE, not masked
    msr     cntv_ctl_el0, x0
    ret

// ../runtime.mlir's collection reads the stack from here up.  What a caller holds in a register that a call keeps is put
// there first; what it holds in any other it has put there itself.
heap_collect:
    sub     sp, sp, #160
    stp     x19, x20, [sp, #0]
    stp     x21, x22, [sp, #16]
    stp     x23, x24, [sp, #32]
    stp     x25, x26, [sp, #48]
    stp     x27, x28, [sp, #64]
    stp     x29, x30, [sp, #80]
    stp     d8, d9, [sp, #96]
    stp     d10, d11, [sp, #112]
    stp     d12, d13, [sp, #128]
    stp     d14, d15, [sp, #144]
    mov     x0, sp
    bl      heap_collect_from
    ldp     x29, x30, [sp, #80]
    add     sp, sp, #160
    ret

// An interrupt taken at this level, on this stack: every register a call may change is kept (x0 to x18, x29, x30, and
// the vector registers the compiler may use), machine.mlir's irq runs, and the interrupted code goes on.
    .macro  vector_registers pair
    \pair   q0, q1, [sp, #176]
    \pair   q2, q3, [sp, #208]
    \pair   q4, q5, [sp, #240]
    \pair   q6, q7, [sp, #272]
    \pair   q8, q9, [sp, #304]
    \pair   q10, q11, [sp, #336]
    \pair   q12, q13, [sp, #368]
    \pair   q14, q15, [sp, #400]
    \pair   q16, q17, [sp, #432]
    \pair   q18, q19, [sp, #464]
    \pair   q20, q21, [sp, #496]
    \pair   q22, q23, [sp, #528]
    \pair   q24, q25, [sp, #560]
    \pair   q26, q27, [sp, #592]
    \pair   q28, q29, [sp, #624]
    \pair   q30, q31, [sp, #656]
    .endm
irq_entry:
    sub     sp, sp, #688
    stp     x0, x1, [sp, #0]
    stp     x2, x3, [sp, #16]
    stp     x4, x5, [sp, #32]
    stp     x6, x7, [sp, #48]
    stp     x8, x9, [sp, #64]
    stp     x10, x11, [sp, #80]
    stp     x12, x13, [sp, #96]
    stp     x14, x15, [sp, #112]
    stp     x16, x17, [sp, #128]
    stp     x18, x29, [sp, #144]
    str     x30, [sp, #160]
    vector_registers stp
    bl      irq
    vector_registers ldp
    ldp     x0, x1, [sp, #0]
    ldp     x2, x3, [sp, #16]
    ldp     x4, x5, [sp, #32]
    ldp     x6, x7, [sp, #48]
    ldp     x8, x9, [sp, #64]
    ldp     x10, x11, [sp, #80]
    ldp     x12, x13, [sp, #96]
    ldp     x14, x15, [sp, #112]
    ldp     x16, x17, [sp, #128]
    ldp     x18, x29, [sp, #144]
    ldr     x30, [sp, #160]
    add     sp, sp, #688
    eret

// Sixteen vectors of 128 bytes.  An interrupt at this level on this stack is the timer's; whatever else is taken, the
// machine goes off, and what the serial line holds is all there is.
    .balign 2048
vectors:
    .rept   5
    .balign 128
    b       off
    .endr
    .balign 128
    b       irq_entry
    .rept   10
    .balign 128
    b       off
    .endr

    .bss
    .balign 4096
translation:
    .skip   4096

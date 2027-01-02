# The kernel of test/mlir/mach.mlir as a flat image with no libc and no host kernel, booted on QEMU's virt machine for
# ARCH (aarch64, riscv64).  The module is the one the hosted test runs: mach -> trikeshed (mlnix-opt) -> scf/arith/memref
# -> the LLVM dialect -> LLVM IR, compiled for the machine and linked with what it takes from a host, lowered the same
# way: runtime.mlir (await, the serial line, malloc, free: the same on every machine), virtio-net.mlir (a network device
# for a module that asks for one) and virtio-console.mlir (a console, which is the serial line of a machine that has
# one), the same on every machine too, and $(ARCH)/machine.mlir (the UART, the interrupt: the machine's devices).
# $(ARCH)/start.S is the one file that is not MLIR, the image's first words and the machine's registers, and the words are
# taken out of the link: no loader reads an executable format.
#   make          $(BUILD)/kernel.img
#   make boot     run it under QEMU: the serial line is the module's output
#   make check    the booted kernel's output against the same module run hosted by mlir-runner, and the interrupts the
#                 booted run took: its turns are the timer's, a hosted run's are its own clock's
ARCH ?= aarch64
MLIR_NIX ?= $(abspath $(dir $(lastword $(MAKEFILE_LIST)))../..)
MLNIX_OPT ?= $(MLIR_NIX)/build/bin/mlnix-opt
LLVM_BIN ?= /opt/homebrew/opt/llvm/bin
LLD ?= ld.lld
KERNEL ?= $(MLIR_NIX)/test/mlir/mach.mlir
BUILD ?= $(MLIR_NIX)/build/mach/$(ARCH)
HERE := $(dir $(lastword $(MAKEFILE_LIST)))
MACHINE := $(HERE)$(ARCH)/

# The compiler's target, the emulator, and how the emulator's log names an interrupt taken.
TARGET_aarch64 = --target=aarch64-none-elf
QEMU_aarch64 = qemu-system-aarch64 -M virt,gic-version=2 -cpu cortex-a57
TAKEN_aarch64 = IRQ
TARGET_riscv64 = --target=riscv64-none-elf -march=rv64imac_zicsr -mabi=lp64 -mcmodel=medany
QEMU_riscv64 = qemu-system-riscv64 -M virt -bios none
TAKEN_riscv64 = async:1
# What a caller adds to the machine: a network device, its back end and a capture, for a module that uses virtio-net.mlir.
QEMU_OPTIONS ?=
QEMU = $(QEMU_$(ARCH)) -m 64 -nographic -no-reboot $(QEMU_OPTIONS)

LOWER = --ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification \
  --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm \
  --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm \
  --convert-func-to-llvm=use-bare-ptr-memref-call-conv=1 --reconcile-unrealized-casts
# A lane's cells are buffers of fixed shape, so a call hands each as one pointer (the bare pointer convention), not as a
# descriptor of five words: a right that is wired deep is many cells.
CC = $(LLVM_BIN)/clang $(TARGET_$(ARCH)) -ffreestanding -fno-builtin -nostdlib -nostdinc -O2 -Wall -Wextra
OBJECTS = $(BUILD)/start.o $(BUILD)/kernel.o $(BUILD)/runtime.o $(BUILD)/machine.o $(BUILD)/virtio-net.o $(BUILD)/virtio-console.o

all: $(BUILD)/kernel.img

# What a caller adds to the link: TURNS=n, for a module that asks how many turns it takes through a weak @turns of its
# own (test/mlir/nos.mlir): one that answers n, lowered as the rest is, is linked in its place.
ifdef TURNS
OBJECTS += $(BUILD)/turns$(TURNS).o
$(BUILD)/turns$(TURNS).ll:
	mkdir -p $(BUILD)
	echo 'func.func @turns() -> i64 { %n = arith.constant $(TURNS) : i64  return %n : i64 }' \
	  | $(LLVM_BIN)/mlir-opt $(LOWER) -o $(BUILD)/turns$(TURNS).lowered.mlir
	$(LLVM_BIN)/mlir-translate --mlir-to-llvmir $(BUILD)/turns$(TURNS).lowered.mlir -o $@
endif

$(BUILD)/kernel.lowered.mlir: $(KERNEL) $(MLNIX_OPT)
	mkdir -p $(BUILD)
	$(MLNIX_OPT) $< --mach-to-trikeshed --trikeshed-lower-cursors > $@
	! grep -q -E '(mach|trikeshed)\.' $@

$(BUILD)/kernel.ll: $(BUILD)/kernel.lowered.mlir
	$(LLVM_BIN)/mlir-opt $< $(LOWER) -o $(@:.ll=.llvm.mlir)
	$(LLVM_BIN)/mlir-translate --mlir-to-llvmir $(@:.ll=.llvm.mlir) -o $@

$(BUILD)/runtime.ll $(BUILD)/virtio-net.ll $(BUILD)/virtio-console.ll: $(BUILD)/%.ll: $(HERE)%.mlir
	mkdir -p $(BUILD)
	$(LLVM_BIN)/mlir-opt $< $(LOWER) -o $(@:.ll=.llvm.mlir)
	$(LLVM_BIN)/mlir-translate --mlir-to-llvmir $(@:.ll=.llvm.mlir) -o $@

$(BUILD)/machine.ll: $(MACHINE)machine.mlir
	mkdir -p $(BUILD)
	$(LLVM_BIN)/mlir-opt $< $(LOWER) -o $(@:.ll=.llvm.mlir)
	$(LLVM_BIN)/mlir-translate --mlir-to-llvmir $(@:.ll=.llvm.mlir) -o $@

$(BUILD)/%.o: $(BUILD)/%.ll
	$(CC) -Wno-override-module -c $< -o $@

$(BUILD)/start.o: $(MACHINE)start.S
	mkdir -p $(BUILD)
	$(CC) -c $< -o $@

$(BUILD)/kernel.elf: $(OBJECTS) $(MACHINE)kernel.ld
	$(LLD) -static -T $(MACHINE)kernel.ld $(OBJECTS) -o $@

$(BUILD)/kernel.img: $(BUILD)/kernel.elf
	$(LLVM_BIN)/llvm-objcopy -O binary $< $@

boot: $(BUILD)/kernel.img
	$(QEMU) -kernel $<

check: $(BUILD)/kernel.img
	$(QEMU) -kernel $< -d int -D $(BUILD)/interrupts.txt > $(BUILD)/booted.txt
	$(LLVM_BIN)/mlir-opt $(BUILD)/kernel.lowered.mlir $(LOWER) \
	  | $(LLVM_BIN)/mlir-runner -e main -entry-point-result=void > $(BUILD)/hosted.txt
	test -s $(BUILD)/hosted.txt
	cmp $(BUILD)/booted.txt $(BUILD)/hosted.txt
	grep -q '$(TAKEN_$(ARCH))' $(BUILD)/interrupts.txt
	@echo "$(ARCH): booted = hosted: $$(wc -l < $(BUILD)/booted.txt | tr -d ' ') lines, $$(grep -c '$(TAKEN_$(ARCH))' $(BUILD)/interrupts.txt | tr -d ' ') interrupts"

.PHONY: all boot check

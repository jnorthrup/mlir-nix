#!/usr/bin/env bash
# Boot a kir module on QEMU's virt machine: a Kotlin program as TrikeShed's kir plugin imports it, lowered by
# mlnix-opt --kir-to-std, converted to LLVM dialect and LLVM IR, linked freestanding with utils/mach's start code,
# serial line and arena runtime, and run.  The serial line must equal the same module run hosted by mlir-runner.
#
#   scripts/kir-boot.sh [ARCH] [MODULE] [irq]
#     ARCH    aarch64 (default) or riscv64
#     MODULE  a test/mlir file holding a `module {` with kir and its runtime calls (default test/mlir/kir-ccek-context.mlir)
#     irq     require that the boot took at least one interrupt (the QEMU -d int log)
#     INPUT (environment)          a file that is the serial line's input, and the hosted run's standard input: it must end
#                                  the module (a boot's line has no end of its own); default none
#     QEMU_OPTIONS (environment)   extra QEMU arguments, e.g. a virtio-net device
#     CONSOLE=virtio (environment) the machine has a virtio console, which is then the serial line; default the UART
#
# --kir-to-std links the kir runtime itself.  What that takes from libc is spliced in on the metal: exit and the memory
# functions from lowered/kir/MetalRuntime.mlir; utils/mach/runtime.mlir gives malloc and free, utils/mach/<arch>/machine.mlir
# gives putchar and the interrupt, utils/mach/<arch>/start.S is the image's first words.  A hosted run splices
# lowered/kir/HostRuntime.mlir (one tick, no machine) instead of the mach runtime.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
ARCH=${1:-aarch64}
MODULE=${2:-$ROOT/test/mlir/kir-ccek-context.mlir}
WANT_IRQ=${3:-}
LLVM_BIN=${LLVM_BIN:-/opt/homebrew/opt/llvm/bin}
MLNIX_OPT=${MLNIX_OPT:-$ROOT/build/bin/mlnix-opt}
LLD=${LLD:-ld.lld}
MACH=$ROOT/utils/mach
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

case "$ARCH" in
  aarch64) TARGET="--target=aarch64-none-elf"; QEMU="qemu-system-aarch64 -M virt,gic-version=2 -cpu cortex-a57"; TAKEN="IRQ" ;;
  riscv64) TARGET="--target=riscv64-none-elf -march=rv64imac_zicsr -mabi=lp64 -mcmodel=medany"; QEMU="qemu-system-riscv64 -M virt -bios none"; TAKEN="async:1" ;;
  *) echo "unknown arch: $ARCH" >&2; exit 2 ;;
esac
case "${CONSOLE:-uart}" in
  uart) LINE="-nographic" ;;
  virtio) LINE="-display none -monitor none -serial none -device virtio-serial-device -device virtconsole,chardev=line -chardev stdio,id=line" ;;
  *) echo "unknown console: $CONSOLE" >&2; exit 2 ;;
esac
CC="$LLVM_BIN/clang $TARGET -ffreestanding -fno-builtin -nostdlib -nostdinc -O2 -Wall -Wextra -Wno-override-module"
LOWER="--ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification \
  --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm \
  --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm=use-bare-ptr-memref-call-conv=1 \
  --reconcile-unrealized-casts"

# lower <Metal|Host> <prefix>: the module with that side's runtime, from kir to the shared dialects in <prefix>.lowered.mlir
lower() {
  local side=$1 prefix=$2
  { echo 'module {'; cat "$ROOT/lowered/kir/${side}Runtime.mlir"; sed -n '/^module {$/,/^}$/p' "$MODULE" | sed '1d;$d'; echo '}'; } > "$prefix.mlir"
  $MLNIX_OPT "$prefix.mlir" --kir-to-std="drop-kept=true" -o "$prefix.lowered.mlir"
  if grep -q 'mach\.' "$prefix.lowered.mlir"; then
    $MLNIX_OPT "$prefix.lowered.mlir" --mach-to-trikeshed --trikeshed-lower-cursors -o "$prefix.lowered2.mlir"
    mv "$prefix.lowered2.mlir" "$prefix.lowered.mlir"
  fi
}
lower Metal "$WORK/kernel"
lower Host "$WORK/hosted"

# the shared dialects -> the llvm dialect -> LLVM IR
for side in kernel hosted; do
  $LLVM_BIN/mlir-opt "$WORK/$side.lowered.mlir" --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts -o "$WORK/$side.llvm.mlir"
done
$LLVM_BIN/mlir-translate --mlir-to-llvmir "$WORK/kernel.llvm.mlir" -o "$WORK/kernel.ll"
$CC -c "$WORK/kernel.ll" -o "$WORK/kernel.o"

# the machine's runtime and devices, as utils/mach/Makefile builds them (virtio-net included; QEMU is given a
# device by QEMU_OPTIONS, e.g. -netdev user,id=n0 -device virtio-net-device,netdev=n0)
for m in runtime machine virtio-net virtio-console; do
  src=$MACH/$m.mlir
  [ "$m" = machine ] && src=$MACH/$ARCH/machine.mlir
  $LLVM_BIN/mlir-opt "$src" $LOWER -o "$WORK/$m.llvm.mlir"
  $LLVM_BIN/mlir-translate --mlir-to-llvmir "$WORK/$m.llvm.mlir" -o "$WORK/$m.ll"
  $CC -c "$WORK/$m.ll" -o "$WORK/$m.o"
done
$CC -c "$MACH/$ARCH/start.S" -o "$WORK/start.o"
$LLD -static -T "$MACH/$ARCH/kernel.ld" "$WORK/start.o" "$WORK/kernel.o" "$WORK/runtime.o" "$WORK/machine.o" "$WORK/virtio-net.o" "$WORK/virtio-console.o" -o "$WORK/kernel.elf"
$LLVM_BIN/llvm-objcopy -O binary "$WORK/kernel.elf" "$WORK/kernel.img"

# the same module run hosted, with the libc-based runtime (a module that ends in an uncaught exception exits 1, as the
# JVM does: the code is reported, the output compared)
set +e
$LLVM_BIN/mlir-runner -O2 "$WORK/hosted.llvm.mlir" -e main -entry-point-result=void < "${INPUT:-/dev/null}" > "$WORK/hosted.txt"
hosted=$?
set -e

# the boot; start.S turns the machine off when @main returns
set +e
timeout 25 $QEMU -m 64 $LINE -no-reboot ${QEMU_OPTIONS:-} -d int -D "$WORK/interrupts.txt" -kernel "$WORK/kernel.img" < "${INPUT:-/dev/null}" > "$WORK/booted.txt" 2> "$WORK/qemu.err"
status=$?
set -e
if [ "$status" -ne 0 ]; then
  echo "$ARCH: QEMU did not shut down (exit $status)" >&2
  head -3 "$WORK/qemu.err" >&2
  exit 1
fi
if ! cmp -s "$WORK/booted.txt" "$WORK/hosted.txt"; then
  echo "$ARCH: the boot and the hosted run differ" >&2
  echo "--- booted:"; cat "$WORK/booted.txt"
  echo "--- hosted:"; cat "$WORK/hosted.txt"
  exit 1
fi
if [ ! -s "$WORK/booted.txt" ]; then
  echo "$ARCH: the boot printed nothing" >&2
  exit 1
fi
taken=$(grep -c "$TAKEN" "$WORK/interrupts.txt" 2>/dev/null || true)
if [ "$WANT_IRQ" = irq ] && [ "$taken" -eq 0 ]; then
  echo "$ARCH: no interrupt was taken" >&2
  exit 1
fi
echo "$ARCH: booted = hosted: $(wc -l < "$WORK/booted.txt" | tr -d ' ') lines, hosted exit $hosted, interrupts $taken"
cat "$WORK/booted.txt"

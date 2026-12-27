#!/usr/bin/env bash
# Boot a kir module on QEMU's virt machine: a Kotlin program as TrikeShed's kir plugin imports it, lowered by
# mlnix-opt --kir-to-std, converted to LLVM dialect and LLVM IR, linked freestanding with utils/mach's start code,
# serial line and arena runtime, and run.  The serial line must equal the same module run hosted by mlir-runner.
#
#   scripts/kir-boot.sh [ARCH] [MODULE]
#     ARCH    aarch64 (default) or riscv64
#     MODULE  a test/mlir file holding a `module {` with kir and its runtime calls (default test/mlir/kir-ccek-context.mlir)
#
# The module is put together with the kir runtime: lowered/kir/CcekRuntime.mlir, CoroutineRuntime.mlir and
# MetalRuntime.mlir.  utils/mach/runtime.mlir gives malloc and free, utils/mach/<arch>/machine.mlir gives putchar and
# the interrupt, utils/mach/<arch>/start.S is the image's first words.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
ARCH=${1:-aarch64}
MODULE=${2:-$ROOT/test/mlir/kir-ccek-context.mlir}
LLVM_BIN=${LLVM_BIN:-/opt/homebrew/opt/llvm/bin}
MLNIX_OPT=${MLNIX_OPT:-$ROOT/build/bin/mlnix-opt}
LLD=${LLD:-ld.lld}
MACH=$ROOT/utils/mach
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

case "$ARCH" in
  aarch64) TARGET="--target=aarch64-none-elf"; QEMU="qemu-system-aarch64 -M virt,gic-version=2 -cpu cortex-a57" ;;
  riscv64) TARGET="--target=riscv64-none-elf -march=rv64imac_zicsr -mabi=lp64 -mcmodel=medany"; QEMU="qemu-system-riscv64 -M virt -bios none" ;;
  *) echo "unknown arch: $ARCH" >&2; exit 2 ;;
esac
CC="$LLVM_BIN/clang $TARGET -ffreestanding -fno-builtin -nostdlib -nostdinc -O2 -Wall -Wextra -Wno-override-module"
LOWER="--ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification \
  --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm \
  --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm=use-bare-ptr-memref-call-conv=1 \
  --reconcile-unrealized-casts"

# the kir module with the kir runtime; CoroutineRuntime.mlir only when the lowering used a coroutine (a module with
# no coroutine and llvm.coro.resume fails LLVM's codegen)
compose() {
  {
    echo 'module {'
    cat "$ROOT/lowered/kir/CcekRuntime.mlir" "$ROOT/lowered/kir/MetalRuntime.mlir"
    [ "${1:-}" = coro ] && cat "$ROOT/lowered/kir/CoroutineRuntime.mlir"
    sed -n '/^module {$/,/^}$/p' "$MODULE" | sed '1d;$d'
    echo '}'
  }
}
compose > "$WORK/kir.mlir"

# kir -> the shared dialects -> the llvm dialect -> LLVM IR
$MLNIX_OPT "$WORK/kir.mlir" --kir-to-std="drop-kept=true" -o "$WORK/kernel.lowered.mlir"
if grep -q '__kir_cont_' "$WORK/kernel.lowered.mlir"; then
  compose coro > "$WORK/kir.mlir"
  $MLNIX_OPT "$WORK/kir.mlir" --kir-to-std="drop-kept=true" -o "$WORK/kernel.lowered.mlir"
fi
$LLVM_BIN/mlir-opt "$WORK/kernel.lowered.mlir" --convert-scf-to-cf --convert-to-llvm --reconcile-unrealized-casts -o "$WORK/kernel.llvm.mlir"
$LLVM_BIN/mlir-translate --mlir-to-llvmir "$WORK/kernel.llvm.mlir" -o "$WORK/kernel.ll"
$CC -c "$WORK/kernel.ll" -o "$WORK/kernel.o"

# the machine's runtime and devices, as utils/mach/Makefile builds them
for m in runtime machine; do
  src=$MACH/$m.mlir
  [ "$m" = machine ] && src=$MACH/$ARCH/machine.mlir
  $LLVM_BIN/mlir-opt "$src" $LOWER -o "$WORK/$m.llvm.mlir"
  $LLVM_BIN/mlir-translate --mlir-to-llvmir "$WORK/$m.llvm.mlir" -o "$WORK/$m.ll"
  $CC -c "$WORK/$m.ll" -o "$WORK/$m.o"
done
$CC -c "$MACH/$ARCH/start.S" -o "$WORK/start.o"
$LLD -static -T "$MACH/$ARCH/kernel.ld" "$WORK/start.o" "$WORK/kernel.o" "$WORK/runtime.o" "$WORK/machine.o" -o "$WORK/kernel.elf"
$LLVM_BIN/llvm-objcopy -O binary "$WORK/kernel.elf" "$WORK/kernel.img"

# the same module run hosted
$LLVM_BIN/mlir-runner -O2 "$WORK/kernel.llvm.mlir" -e main -entry-point-result=void > "$WORK/hosted.txt"

# the boot; start.S turns the machine off when @main returns
set +e
timeout 25 $QEMU -m 64 -nographic -no-reboot -kernel "$WORK/kernel.img" > "$WORK/booted.txt" 2> "$WORK/qemu.err"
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
echo "$ARCH: booted = hosted: $(wc -l < "$WORK/booted.txt" | tr -d ' ') lines"
cat "$WORK/booted.txt"

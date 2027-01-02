# The kernel of test/mlir/mach.mlir as a flat image for one machine (its words at an address, opened by that machine's
# start.S header), each step a derivation whose builder is the one tool that does it: no shell and no make.  The link
# is an ELF only between ld.lld and llvm-objcopy.  The Makefile beside this file is the same steps.  Beside the image,
# its boot and its check: `boot`, the serial line of the image run on QEMU (`boot.log`, the interrupts it took and the
# machine's shutdown request), and `check`, a build that fails unless that line is an expected text, the machine turned
# itself off and it took an interrupt.  The Makefile's check holds the line to the module run hosted by mlir-runner.
#   NIX_STORE_DIR=~/.mlnix/store build/bin/mlnix build utils/mach --no-out-link          (from the checkout's root)
#   NIX_STORE_DIR=~/.mlnix/store build/bin/mlnix build utils/mach --argstr arch riscv64 --no-out-link
#   NIX_STORE_DIR=~/.mlnix/store build/bin/mlnix build utils/mach -A check --no-out-link  (and --argstr arch riscv64)
#   NIX_STORE_DIR=~/.mlnix/store build/bin/mlnix build utils/mach -A boot --arg kernel ./test/mlir/nos.mlir \
#     --arg turns 200 --arg qemuOptions '[ "-netdev" "user,id=n0" "-device" "virtio-net-device,netdev=n0" ]' --no-out-link
# nos.mlir's CHECK lines are its scripted hosted run's, not a boot's: its -A check takes the same arguments and
# --arg expected, the text that many turns print.
{ arch ? "aarch64"                         # the machine: aarch64 or riscv64, QEMU's virt for each
, mlirNix ? ../..                          # a built mlir-nix checkout: its build/bin/mlnix-opt lowers the module, and
                                           # its build/bin/mlnix compares a boot with its text
, kernel ? ../../test/mlir/mach.mlir       # the module: its @main is what boots
, llvm ? "/opt/homebrew/opt/llvm/bin"      # mlir-opt, mlir-translate, clang, llvm-objcopy
, lld ? "/opt/homebrew/bin/ld.lld"
, turns ? null                             # the Makefile's TURNS: a count for a module's weak @turns
, qemu ? "/opt/homebrew/bin"               # qemu-system-aarch64, qemu-system-riscv64
, qemuOptions ? [ ]                        # the Makefile's QEMU_OPTIONS: what a caller adds to the machine
, expected ? null                          # the text a boot is held to; null: the module's CHECK lines
, kernelIr ? null                          # a module that is LLVM IR already, in the place of `kernel`
}:
let
  system = builtins.currentSystem;
  out = builtins.placeholder "out";
  step = name: builder: args: derivation { inherit name system builder args; };
  machine = ./. + "/${arch}";
  target = {
    aarch64 = [ "--target=aarch64-none-elf" ];
    riscv64 = [ "--target=riscv64-none-elf" "-march=rv64imac_zicsr" "-mabi=lp64" "-mcmodel=medany" ];
  }.${arch};

  # scf/arith/memref -> the LLVM dialect (buffers freed where they die, then the stock conversions; a buffer of fixed
  # shape crosses a call as one pointer) -> LLVM IR
  ir = name: mlir: step "${name}.ll" "${llvm}/mlir-translate" [
    "--mlir-to-llvmir"
    "${step "${name}.llvm.mlir" "${llvm}/mlir-opt" [
      "${mlir}"
      "--ownership-based-buffer-deallocation" "--canonicalize" "--buffer-deallocation-simplification"
      "--bufferization-lower-deallocations" "--convert-scf-to-cf" "--expand-strided-metadata" "--lower-affine"
      "--finalize-memref-to-llvm" "--convert-arith-to-llvm" "--convert-index-to-llvm" "--convert-cf-to-llvm"
      "--convert-func-to-llvm=use-bare-ptr-memref-call-conv=1" "--reconcile-unrealized-casts"
      "-o" out
    ]}"
    "-o" out
  ];
  object = name: source: step name "${llvm}/clang" (target ++ [
    "-ffreestanding" "-fno-builtin" "-nostdlib" "-nostdinc" "-O2" "-Wno-override-module"
    "-c" "${source}" "-o" out
  ]);

  # mach -> trikeshed -> scf/arith/memref.  mlnix-opt is the checkout's, named by its path: its hash makes another build of
  # it another derivation
  lanes = derivation {
    name = "mach-kernel.lowered.mlir";
    inherit system;
    builder = "${toString mlirNix}/build/bin/mlnix-opt";
    tool = builtins.hashFile "sha256" "${toString mlirNix}/build/bin/mlnix-opt";
    args = [ "${kernel}" "--mach-to-trikeshed" "--trikeshed-lower-cursors" "-o" out ];
  };

  # the Makefile's echo as a store file: one function that answers the count, lowered as the rest is and linked last,
  # in the place of the module's weak @turns
  turnsModule = builtins.toFile "turns${toString turns}.mlir"
    "func.func @turns() -> i64 { %n = arith.constant ${toString turns} : i64  return %n : i64 }\n";

  linked = step "mach-kernel-${arch}.elf" lld ([
    "-static" "-T" "${machine + "/kernel.ld"}"
    "${object "start.o" (machine + "/start.S")}"
    "${object "kernel.o" (if kernelIr != null then kernelIr else ir "mach-kernel" lanes)}"
    "${object "runtime.o" (ir "mach-runtime" ./runtime.mlir)}"
    "${object "machine.o" (ir "mach-machine" (machine + "/machine.mlir"))}"
    "${object "virtio-net.o" (ir "mach-virtio-net" ./virtio-net.mlir)}"
    "${object "virtio-console.o" (ir "mach-virtio-console" ./virtio-console.mlir)}"
  ] ++ (if turns == null then [ ]
        else [ "${object "turns${toString turns}.o" (ir "mach-turns${toString turns}" turnsModule)}" ])
    ++ [ "-o" out ]);

  image = step "mach-kernel-${arch}.img" "${llvm}/llvm-objcopy" [ "-O" "binary" "${linked}" out ];

  # the image on the Makefile's machine, the emulator the builder and the serial line its output.  Of -nographic only
  # its display half, -display none: the serial line goes to $out, and the monitor it would put on the builder's
  # standard input (/dev/null) is none.  The log, $log: the Makefile's -d int, and QEMU's trace of the shutdown request
  # a machine makes.  start.S turns the machine off when @main returns or anything faults, which ends the build;
  # nothing else does: mlnix waits on a builder with no timeout and starts it in a session of its own, so a kernel that
  # never returns holds the build until its QEMU is killed (killing mlnix leaves it running).  A killed QEMU exits 0 and
  # its line is stored as the boot; its log has no shutdown request, so the check refuses it
  log = builtins.placeholder "log";
  machineLine = {
    aarch64 = [ "-M" "virt,gic-version=2" "-cpu" "cortex-a57" ];
    riscv64 = [ "-M" "virt" "-bios" "none" ];
  }.${arch};
  boot = derivation {
    name = "mach-booted-${arch}.txt";
    inherit system;
    outputs = [ "out" "log" ];
    builder = "${qemu}/qemu-system-${arch}";
    args = machineLine ++ [
      "-m" "64" "-display" "none" "-monitor" "none" "-no-reboot" "-serial" "file:${out}"
      "-d" "int,trace:qemu_system_shutdown_request" "-D" log
    ] ++ qemuOptions ++ [ "-kernel" "${image}" ];
  };
  # how the log names an interrupt taken (the Makefile's TAKEN), and the request of a machine that turned itself off
  # (QEMU's SHUTDOWN_CAUSE_GUEST_SHUTDOWN)
  taken = { aarch64 = "IRQ"; riscv64 = "async:1"; }.${arch};
  shutdown = "qemu_system_shutdown_request reason=6";

  # the text a boot is held to: a caller's, or the module's CHECK lines, which are its hosted run's (the Makefile's
  # check compares the boot with that run; mlir-runner writes only to its standard output, so no one tool makes the run
  # a store path).  A line is compared whole: FileCheck's {{...}} is not read as a pattern.  An empty text is refused:
  # a kernel that faults before it prints would be held to nothing
  checkLines = builtins.filter (m: m != null) (map (builtins.match "// CHECK(-NEXT)?: (.*)")
    (builtins.filter builtins.isString (builtins.split "\n" (builtins.readFile kernel))));
  text = if expected != null then expected
    else builtins.concatStringsSep "" (map (m: builtins.elemAt m 1 + "\n") checkLines);
  expectedText = builtins.toFile "mach-expected.txt" (if text != "" then text
    else throw "${toString kernel} has no CHECK lines: pass --arg expected, the text its boot prints");

  # mlnix the builder: the comparison is a Nix expression, the output the boot's text when it holds, and when it does
  # not the first line that differs, as cmp names it, or what the log lacks
  check = step "mach-checked-${arch}.txt" "${toString mlirNix}/build/bin/mlnix" [
    "eval" "--readonly-mode" "-E"
    (builtins.concatStringsSep " " [
      "let b = builtins.readFile ${boot}; e = builtins.readFile ${expectedText}; g = builtins.readFile ${boot.log};"
      "lines = t: builtins.filter builtins.isString (builtins.split \"\\n\" t); bs = lines b; es = lines e;"
      "has = p: builtins.any (l: builtins.match p l != null) (lines g);"
      "line = l: i: if i < builtins.length l then builtins.elemAt l i else \"(the text has ended)\";"
      "n = builtins.length (if builtins.length bs > builtins.length es then bs else es);"
      "i = builtins.head (builtins.filter (i: line bs i != line es i) (builtins.genList (i: i) n));"
      "in if b != e then throw \"${boot} line \${toString (i + 1)}:\\n\${line bs i}\\nwhere ${expectedText} has:\\n\${line es i}\""
      "else if !(has \"${shutdown}\") then throw \"${boot.log} has no '${shutdown}': the machine did not turn itself off\""
      "else if !(has \".*${taken}.*\") then throw \"${boot.log} has no '${taken}': the boot took no interrupt\""
      "else builtins.fsWrite { path = \"${out}\"; text = b; }"
    ])
  ];
in
image // { inherit boot check; }

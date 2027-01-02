# Every piece of the bootable, each imported from the file that builds it and nothing copied by this one: the kernels
# from this directory's default.nix, and from a TrikeShed checkout named by a string, its utils/mlnix/kmp (the jvm
# target, the Oroboros runtime, the macOS host shell), its utils/mlnix/guest.nix (the Linux guest) and its legion.
# What those files take as given: guest.nix's vmlinuz and init (a copy of Gradle's linuxArm64 host) are files in
# TrikeShed's git-ignored build/guest/aarch64 that nothing here builds, and kmp builds trikeshed.jar and host.macos, and a
# tree trikeshed.classes takes, with /bin/sh -c (kmp/kotlin.nix:182,192, native.nix:25,46, generated.nix:86, sumo.nix:24),
# not one tool a step.  Cost: evaluating trikeshed.*, legion.*, oroboros.runtime or host.macos fetches GraalVM (kmp/jdk.nix,
# 352,858,128 B, 700M unpacked) into a store that lacks it, --readonly-mode or not, and building host.macos there fetches
# kotlin-native (1.0G) and its llvm (497M) too; the kernels and the guest take none of them.
# From this checkout's root, with the store named by environment:
#   NIX_STORE_DIR=~/.mlnix/store build/bin/mlnix build utils/mach/assembly.nix -A <name> --no-out-link
#   <name>:
#     kernel.aarch64.mach  kernel.aarch64.mach.boot  kernel.aarch64.mach.check    test/mlir/mach.mlir: image, boot, check
#     kernel.riscv64.mach  kernel.riscv64.mach.boot  kernel.riscv64.mach.check
#     kernel.aarch64.nos   kernel.aarch64.nos.boot   kernel.aarch64.nos.check     test/mlir/nos.mlir, 200 turns, virtio-net
#     kernel.riscv64.nos   kernel.riscv64.nos.boot   kernel.riscv64.nos.check
#     trikeshed.classes  trikeshed.jar     the jvm target
#     oroboros.runtime                     the jlink image Oroboros runs on
#     host.macos                           the host shell, macos_arm64: host.kexe
#     legion.host  legion.shell  legion.check    TrikeShed's shell as an aarch64 image, the program of this Mac's that
#                                          boots it on a virtio console, and a session typed at it
#     guest.kernel  guest.initramfs  guest.boot  guest.check     guest.boot runs keymux; guest.check runs an echo and
#                                          holds what init said
#   --argstr trikeshed DIR names another TrikeShed checkout.
# Not here, host.linuxArm64: mlnix builds no Linux target yet (kmp/native.nix takes only macos; the link needs the K/N
# sysroot, a linuxArm64 classpath in maven.lock.json and liburing.a, which is configure and make, not one tool).
{ trikeshed ? toString ../../../TrikeShed   # beside this checkout, as TrikeShed's build.gradle.kts finds ../mlir-nix
}:
let
  mlirNix = toString ../..;
  mach = import ./.;
  kmp = import (trikeshed + "/utils/mlnix/kmp") { root = trikeshed; };
  # nos.mlir's CHECK lines are its scripted hosted run's, not a boot's: its check is held to what 200 turns print, a
  # ping every fourth turn answered, then the counts
  nos = {
    kernel = ../../test/mlir/nos.mlir;
    turns = 200;
    qemuOptions = [ "-netdev" "user,id=n0" "-device" "virtio-net-device,netdev=n0" ];
    expected = builtins.concatStringsSep "" (builtins.genList (i: "pong ${toString (i + 1)}\n") 50 ++ map (l: l + "\n") [
      "frame 51 dropped 0" "arp 1 dropped 0" "ip 50 dropped 0" "icmp 50 dropped 0" "udp 0 dropped 0"
      "tcp 0" "tcp checksum 0" "tcp no connection 0" "tcp out of order 0" "tcp sent 0" "tcp retransmitted 0"
      "tcp opened 0" "tcp closed 0" "tcp reset 0" "ipout 50 dropped 0" "tx 51"
    ]);
  };
in
{
  kernel = {
    aarch64 = { mach = mach { }; nos = mach nos; };
    riscv64 = { mach = mach { arch = "riscv64"; }; nos = mach (nos // { arch = "riscv64"; }); };
  };
  trikeshed = { inherit (kmp) classes jar; };
  oroboros.runtime = kmp.oroboros.runtime;
  host.macos = kmp.macos.executables.host;
  legion = import (trikeshed + "/legion") { inherit mlirNix; };
  guest = let g = import (trikeshed + "/utils/mlnix/guest.nix"); in g { inherit mlirNix; } // {
    check = (g { inherit mlirNix; line = "echo hello from the guest"; expected = "hello from the guest\n"; }).check;
  };
}

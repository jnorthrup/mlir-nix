# mlnix as a derivation that mlnix builds: this checkout's tracked files, by the LLVM the checkout itself is built with, so that
# building it needs no nixpkgs (default.nix at the root is the package, against nixpkgs' LLVM).  The builder is cmake, on
# build.cmake: no shell.  Its SHA-256, the hash that names every store path, is TrikeShed's Kotlin as the mlnix-opt of the same
# build lowers it (MLNIX_SHA256=kir, lowered/nixstore/Sha256Kir.mlir).
#   NIX_STORE_DIR=~/.mlnix/store build/bin/mlnix build utils/self --no-out-link          (from the checkout's root)
# scripts/self-host.sh builds it, builds it again with what that made, and compares the two.
{ llvm ? "/opt/homebrew/opt/llvm"                         # LLVM and MLIR 23: its libraries, mlir-tblgen, mlir-opt, clang
, cmake ? "/opt/homebrew/bin/cmake"
, ninja ? "/opt/homebrew/bin/ninja"
, cc ? "/Library/Developer/CommandLineTools/usr/bin/cc"   # the compiler of the C++
, cxx ? "/Library/Developer/CommandLineTools/usr/bin/c++"
, sdk ? "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk"   # what that links against; nothing off macOS
, sha256 ? "kir"                                          # lib/CMakeLists.txt's MLNIX_SHA256
, src ? builtins.fetchGit { url = toString ../..; }
}:
derivation {
  name = "mlnix";
  system = builtins.currentSystem;
  builder = cmake;
  SDKROOT = sdk;
  PATH = "/usr/bin:/bin"; # what CMake asks of the system: sw_vers, ar, ranlib
  args = [
    "-DSRC=${src}" "-DLLVM=${llvm}" "-DNINJA=${ninja}" "-DCC=${cc}" "-DCXX=${cxx}" "-DSHA256=${sha256}"
    "-P" "${./build.cmake}"
  ];
}

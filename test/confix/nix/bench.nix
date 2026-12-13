# The benchmark entry point: scan a text once and print what the scan found.
#
#   time nix-instantiate --eval --strict --json test/confix/nix/bench.nix --argstr textFile PATH
#
# `time` around it is the outer-nix number; the inner-MLIR number is the same
# text through the confix dialect's lowering (mlnix-opt).  The two are compared
# as evaluations, not op by op: this Nix module is not a mapping of the MLIR.
{ textFile }:
let
  lib = import ./trikeshed.nix;
  scan = import ./scan.nix { inherit lib; };
in
scan.summary (builtins.readFile textFile)

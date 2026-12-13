# The benchmark entry point: scan a text once and print what the scan found.
#
#   time nix-instantiate --eval --strict --json test/confix/nix/bench.nix --argstr textFile PATH
#   time nix-instantiate --eval --strict --json test/confix/nix/bench.nix --arg corpusDir ./test/confix
#
# `time` around it is the outer-nix number; the inner-MLIR number is the same
# corpus through mlnix-parse's confix scan (scripts/confix-corpus.py prints
# both speeds).  The two are compared as evaluations of the same work, not op
# by op: this Nix module is not a mapping of the MLIR.
#
# A corpus file whose bytes Nix cannot hold as a string (some lexical hazards
# are not UTF-8) is left out, and `bytes` says how much was scanned.
{ textFile ? null, corpusDir ? null }:
let
  lib = import ./trikeshed.nix;
  scan = import ./scan.nix { inherit lib; };
  read = f:
    let r = builtins.tryEval (builtins.readFile f); in
    if r.success then r.value else "";
  corpus = dir:
    let entries = builtins.readDir dir; in
    builtins.concatStringsSep "" (map (n: read (toString dir + "/" + n))
      (builtins.filter (n: builtins.match ".*\\.nix" n != null) (builtins.attrNames entries)));
  text = if textFile != null then builtins.readFile textFile else corpus corpusDir;
in
scan.summary text // { bytes = builtins.stringLength text; }

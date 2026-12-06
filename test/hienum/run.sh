#!/usr/bin/env bash
# The SUMO hierarchical-enum unit test, end to end (test/hienum/README.md).
#
#   test/hienum/run.sh OUT [SUMO_DIR]
#
# For test/kif/taxonomy-a.kif and, when SUMO_DIR is given (a checkout of github.com/ontologyportal/sumo), for all of SUMO's *.kif:
#   1. KIF -> Nix       kif2nix.nix      writes OUT/<set>/taxonomy.nix
#   2. Nix -> lambdas   nix2lambdas.nix  writes OUT/<set>/enum.nix
#   3. lambdas -> MLIR  lambdas2mlir.nix writes OUT/<set>/enum.mlir, which hienum-opt folds and FileCheck checks against itself
# then unit.nix asserts BHE's queries on the generated enums.  Every step is evaluated by $NIX (default mlnix; NIX=nix runs the
# same with Nix).  hienum-opt and FileCheck are found on PATH (scripts/run-mlir-tests.py puts build/bin and LLVM's bin there).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
NIX=${NIX:-mlnix}
out=$1; sumo=${2:-}
ev() { "$NIX" eval --impure --raw --expr "$1"; }
steps() { # steps NAME KIF_DIR FILES_EXPR
  local d="$out/$1"; mkdir -p "$d"
  ev "import $here/kif2nix.nix { sumo = /. + \"$2\"; files = $3; }" > "$d/taxonomy.nix"
  ev "import $here/nix2lambdas.nix { taxonomy = /. + \"$d/taxonomy.nix\"; }" > "$d/enum.nix"
  ev "import $here/lambdas2mlir.nix { enum = /. + \"$d/enum.nix\"; }" > "$d/enum.mlir"
  hienum-opt "$d/enum.mlir" --hienum-evaluate --canonicalize | FileCheck "$d/enum.mlir"
  echo "hienum $1: $(sed -n 2p "$d/enum.mlir" | sed 's|^// ||; s|  Do not edit.||') FileCheck passed"
}
steps fixture "$here/../kif" '[ "taxonomy-a.kif" ]'
args="fixture = /. + \"$out/fixture\";"
if [ -n "$sumo" ]; then
  steps sumo "$sumo" null
  args="$args sumo = /. + \"$out/sumo\";"
fi
"$NIX" eval --json --impure --expr "import $here/unit.nix { $args }"
echo

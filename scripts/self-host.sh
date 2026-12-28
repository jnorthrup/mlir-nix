#!/usr/bin/env bash
# mlnix built by itself, to a fixed point.  utils/self is mlnix as a derivation, whose SHA-256 is TrikeShed's Kotlin lowered by
# the mlnix-opt of the same build; the hash names every store path, so from stage 1 on it is Kotlin that says what a build is.
#
#   stage 1   utils/self, built by this checkout's build/bin/mlnix (its SHA-256 is lowered/nixstore/Sha256.mlir)
#   stage 2   utils/self, built by stage 1's mlnix, in a new store at the same place: nothing is there already
#   stage 3   utils/self, built by stage 2's mlnix, likewise
#
# It holds when the three have the same store paths (the derivation's, the source's and the output's: the two SHA-256s agree on
# all of a build), and stages 1, 2 and 3 are the same to the byte.
#
#   scripts/self-host.sh [WORK]     WORK: a directory for the stores (default: a new one, removed at the end)
# The source is the checkout's tracked files as they are, committed or not.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ $# -gt 0 ]; then mkdir -p "$1"; WORK=$(cd "$1" && pwd -P); else WORK=$(cd "$(mktemp -d)" && pwd -P); trap 'chmod -R u+w "$WORK"; rm -rf "$WORK"' EXIT; fi
export NIX_STORE_DIR=$WORK/store MLNIX_STATE_DIR=$WORK/state
by=$PWD/build/bin/mlnix
# every file of a store by the system's own SHA-256, which are executable, and where each symlink points
manifest() (
  cd "$1"
  find . -type f -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256
  find . -type f -perm -100 | LC_ALL=C sort
  find . -type l | LC_ALL=C sort | while read -r l; do echo "$l -> $(readlink "$l")"; done
)
for n in 1 2 3; do
  [ ! -e "$WORK/stage$n" ] || { echo "$WORK/stage$n is there already" >&2; exit 2; }
  if ! out=$("$by" build utils/self --no-out-link 2> "$WORK/stage$n.log"); then tail -20 "$WORK/stage$n.log" >&2; exit 1; fi
  manifest "$NIX_STORE_DIR" > "$WORK/stage$n.manifest"
  mv "$NIX_STORE_DIR" "$WORK/stage$n"   # out of the way of the next stage, which has the same names
  rm -rf "$MLNIX_STATE_DIR"
  by=$WORK/stage$n/$(basename "$out")/bin/mlnix
  # what hashes in it is the Kotlin: its three entries, and no other SHA-256 of ours
  nm "$by" > "$WORK/stage$n.symbols"
  if ! grep -q 'nixstore_s256_update' "$WORK/stage$n.symbols" || grep -q 'mlnix_sha256_update' "$WORK/stage$n.symbols"; then
    echo "stage $n does not hash with the kir module" >&2; exit 1
  fi
  echo "stage $n: $(basename "$out"), $(cat "$WORK/stage$n/$(basename "$out")"/bin/* | shasum -a 256 | cut -c1-16)"
done
for n in 2 3; do
  diff "$WORK/stage1.manifest" "$WORK/stage$n.manifest" || { echo "stages 1 and $n differ" >&2; exit 1; }
done
echo "a fixed point: $(ls "$WORK/stage1" | wc -l | tr -d ' ') store paths, $(grep -c '^[0-9a-f]\{64\} ' "$WORK/stage1.manifest") files, the same names and the same bytes at every stage"

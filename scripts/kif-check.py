#!/usr/bin/env python3
"""kif: the KIF reasoner's eval suite as a test unit of mlnix, run by mlnix and by reference Nix beside it.

usage: kif-check.py [--kif DIR] [--mlnix PATH] [--ref PATH] [--nixpkgs PATH] [--case T]... [--list]

The kif unit is the suite of a KIF reasoner written in pure Nix (github.com/jnorthrup/sumo-nix; flake.nix's input `kif`).
Its cases are the `tests=( ... )` list of the reasoner's run-tests.sh (27 files), read from DIR, so they follow the
reasoner rather than a copy kept here. Each case is `import ./T` evaluated from DIR, as the D3M records have run it by
hand since 22 November:

  mlnix eval --read-write-mode --impure --expr 'import ./T'       (MLNIX_STORE_ROOT: a fresh store for each case)

A case passes when mlnix exits 0. With --ref, Nix runs the same expression (`nix eval --impure`, `--store local?root=`
a fresh store), and the case must also give the same exit status, stdout and stderr as Nix. Both stores keep the logical
directory /nix/store, so store paths (builtins.toFile, path imports) are compared as they are, hashes included; only the
two stores' physical roots and Nix's own `warning:` lines are left out of the comparison.

  --kif DIR       a checkout of the reasoner (default: .cache/kif). Its ontology directory (sumo.full) is Git LFS: a
                  pointer file there makes pins.nix fetch the pinned Merge.kif with builtins.fetchurl, and three cases read
                  the file directly, so give it the real files (flake.nix's checks.kif does: the pinned two, by hash).
  --mlnix PATH    default: build/bin/mlnix next to this repo
  --ref PATH      a reference `nix` (2.x with nix-command); without it only mlnix's own verdict is checked
  --nixpkgs PATH  <nixpkgs> for the five cases that import it (default: the NIX_PATH already set). mlnix with a chroot
                  store (MLNIX_STORE_ROOT) reads every /nix/store path from that root, where Nix reads one it does not
                  hold from the host; so a nixpkgs under /nix/store is linked into each case's mlnix root by its name.
  --case T        run only T (a path from the list, e.g. tests/unit/relax.nix); may be repeated
  --list          print the cases and stop
"""
import argparse, os, re, shutil, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TIMEOUT = 1800  # seconds a case may take on one evaluator
ONTOLOGY = ("Merge.kif", "Mid-level-ontology.kif")  # the two files the reasoner's pins.nix pins


def cases(src):
    """The tests=( ... ) array of the reasoner's run-tests.sh, in its order."""
    text = open(os.path.join(src, "run-tests.sh")).read()
    m = re.search(r"^tests=\(\n(.*?)^\)", text, re.S | re.M)
    if not m:
        sys.exit(f"kif-check: no tests=( ... ) array in {src}/run-tests.sh")
    found = [l.strip() for l in m.group(1).splitlines() if l.strip() and not l.strip().startswith("#")]
    missing = [t for t in found if not os.path.isfile(os.path.join(src, t))]
    if missing:
        sys.exit(f"kif-check: run-tests.sh names files that are not there: {' '.join(missing)}")
    return found


def lfs_pointers(src):
    out = []
    for name in ONTOLOGY:
        p = os.path.join(src, "sumo.full", name)
        if os.path.isfile(p):
            with open(p, "rb") as f:
                if f.read(40).startswith(b"version https://git-lfs"):
                    out.append(name)
    return out


def run(argv, cwd, env, root):
    try:
        p = subprocess.run(argv, cwd=cwd, env=env, capture_output=True, text=True, timeout=TIMEOUT)
        rc, out, err = p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        rc, out, err = "timeout", "", f"timed out after {TIMEOUT} s"
    norm = lambda s: s.replace(root, "<ROOT>").rstrip()
    err = "\n".join(l for l in norm(err).splitlines() if not l.startswith("warning:"))
    return rc, norm(out), err


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--kif", default=os.path.join(ROOT, ".cache", "kif"))
    ap.add_argument("--mlnix", default=os.path.join(ROOT, "build", "bin", "mlnix"))
    ap.add_argument("--ref")
    ap.add_argument("--nixpkgs")
    ap.add_argument("--case", action="append", default=[])
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()

    src = os.path.abspath(a.kif)
    if not os.path.isfile(os.path.join(src, "run-tests.sh")):
        sys.exit(f"kif-check: {src} is not a checkout of the reasoner "
                 f"(git clone https://github.com/jnorthrup/sumo-nix {src})")
    todo = cases(src)
    if a.list:
        print("\n".join(todo))
        return 0
    if a.case:
        unknown = [c for c in a.case if c not in todo]
        if unknown:
            sys.exit(f"kif-check: not in run-tests.sh: {' '.join(unknown)}")
        todo = [t for t in todo if t in a.case]
    for name in lfs_pointers(src):
        print(f"note: sumo.full/{name} is a Git LFS pointer; pins.nix will fetch it, and cases that read it directly fail",
              file=sys.stderr)

    work = tempfile.mkdtemp(prefix="kif-check.")
    base = dict(os.environ)
    nixpkgs = os.path.realpath(a.nixpkgs) if a.nixpkgs else None
    if nixpkgs:
        base["NIX_PATH"] = f"nixpkgs={nixpkgs}"
    # The reasoner's own tools/env.sh points NIX_STORE_DIR at its checkout's .nix-store, which rewrites store paths; the
    # stores here are fresh ones with the logical /nix/store, so that the two evaluators' paths can be compared.
    for k in ("NIX_STORE_DIR", "NIX_STORE", "NIX_STATE_DIR", "NIX_REMOTE", "MLNIX_STORE_ROOT", "MLNIX_STATE_DIR"):
        base.pop(k, None)

    bad = same = 0
    try:
        for i, t in enumerate(todo):
            expr = f"import ./{t}"
            root = os.path.join(work, str(i))
            os.makedirs(root)
            if nixpkgs and os.path.dirname(nixpkgs) == "/nix/store":
                os.makedirs(os.path.join(root, "mlnix", "nix", "store"))
                os.symlink(nixpkgs, os.path.join(root, "mlnix", "nix", "store", os.path.basename(nixpkgs)))
            env = dict(base, HOME=root, XDG_CACHE_HOME=os.path.join(root, "cache"),
                       MLNIX_STORE_ROOT=os.path.join(root, "mlnix"), MLNIX_STATE_DIR=os.path.join(root, "mlnix-state"))
            m = run([a.mlnix, "eval", "--read-write-mode", "--impure", "--expr", expr], src, env, root)
            r = None
            ok = m[0] == 0
            verdict = "pass" if ok else f"FAIL (exit {m[0]})"
            if a.ref:
                r = run([a.ref, "--extra-experimental-features", "nix-command", "eval", "--impure",
                         "--store", f"local?root={os.path.join(root, 'nix')}", "--expr", expr], src, env, root)
                if m == r:
                    same += 1
                    verdict += ", same as Nix"
                else:
                    ok = False
                    what = [n for n, x, y in zip(("exit", "stdout", "stderr"), m, r) if x != y]
                    verdict += f", DIFFERS from Nix in {', '.join(what)}"
            print(f"  {t:<36} {verdict}", flush=True)
            if not ok:
                bad += 1
                for label, res in (("mlnix", m), ("nix", r)):
                    if res is None:
                        continue
                    print(f"    {label}: exit {res[0]}")
                    for stream, s in (("stdout", res[1]), ("stderr", res[2])):
                        if s:
                            print(f"    {label} {stream}:\n" + "\n".join("      " + l for l in s.splitlines()[-20:]))
    finally:
        shutil.rmtree(work, ignore_errors=True)

    n = len(todo)
    line = f"kif: {n - bad}/{n} cases good under mlnix"
    if a.ref:
        line += f"; {same}/{n} the same as {os.path.basename(a.ref)}"
    print(line)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())

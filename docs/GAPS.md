# Gaps: the mlir-nix track's ledger

The standing goal (kanban t_8b40a108; `~/work/TrikeShed-goals/TRACKS.md`): test and improve mlir-nix against a recursive
gap analysis.  The track owns `~/work/mlir-nix`, and in TrikeShed only `utils/{mlnix,sumo-nix}`, `src/mlirMain`,
`borg/trikeshed/mlir` and the mlnix cinterop (worktree `~/work/TrikeShed-goals/gaps-mlnix`, branch
`goal/gaps-mlnix-20261127`).  A gap is a claim the repository makes or needs, the evidence that it does not hold yet, and
how a fix is measured.  Every number here was measured; a row closes only on a measurement.

Lens A, the C++ relegated to MLIR (the census `scripts/gap-census.py`, the gap tree G1-G8 and its ledger), is
[GAP-ANALYSIS.md](GAP-ANALYSIS.md); its rows below carry only their status, taken from it.  The other lenses are this
file's: parity with reference Nix, the tests and what runs them, the benchmarks, the docs' claims, and the TrikeShed side.

The checks, on the Mac (Homebrew LLVM 23), each from a worktree with its own build: `scripts/run-lang-tests.py` (eager and
`MLNIX_DEFER=1`), `run-mlir-tests.py`, `check-prims.py`, `fixbugs-check.py`, `native-check.py`, `difftest.py` (reference
Nix 2.35.4 in the container `nixref`), `confix-corpus.py`; on Linux (OrbStack `mlnix-os`, LLVM 22) the skill's
`build-test.sh` over `git archive` of the tree.  Reference Nix is the container `nixref` (`nixos/nix:2.35.4`): on the Mac,
`nix` and `nix-instantiate` on PATH are mlnix.

## Rows

| id | claim | evidence of the gap | measured by | status |
|---|---|---|---|---|
| B1 | mlnix is a drop-in for `nix-instantiate`, its output compared with Nix 2.35.4 (README); `run-lang-tests.py`'s *exact* is stderr too | at `eae7ad5`: exact 231/488 (semantic 488/488) on both schedules.  The expectations are 2.35.4's: Nix 2.35.4 in `nixref` meets 272 of the 273 eval-fail ones (the 273rd, eval-fail-infinite-recursion-lambda, overflows the container's stack).  Of the 257 misses, 141 differed in positions alone: 158 trace `at` lines indented 7 where Nix indents 9, and 220 positions printed where Nix prints none (a builtin's argument contexts and its own errors); throw and abort had no "while calling" frame | exact count, both schedules, semantic kept at 488/488, no exact case lost; full stderr of 145 failing expressions (gaps probe list) against Nix 2.35.4 | **closed** (pass 1): exact 342/488 |
| B1d | as B1 | after pass 1, 146 misses.  By the gaps scripts' classes (over 147: they compare bytes, and eval-fail-toJSON-non-utf-8's stderr differs from Nix's only in invalid UTF-8 that run-lang-tests' replacement decoding makes equal): 37 differ in positions only, 110 in frames or messages (assert's explanation of an `==`, about 15 tests; the order a builtin forces its arguments: all, any, concatMap; wording: elemAt, the division's operands; missing argument contexts: bitAnd, bitOr, bitXor; duplicate frames not folded) | as B1 | open |
| B1e | as B1, without `--show-trace` (what a user sees by default) | mlnix prints the bare message and no frame; Nix prints the frames until its count passes 3, then "(stack trace truncated; use '--show-trace' to show the full, detailed trace)".  145 probes without `--show-trace`, after pass 1: 4 identical to Nix 2.35.4 | the probe list's identical count with `--eval --strict` | open |
| B2 | the README's Tests list is how the suite is run | `native-check.py` (test/native, 141 cases), `fixbugs-check.py` (test/fixbugs, 27), `confix-corpus.py` (test/confix, 43 lexical hazards, plus the corpus) and the `scripts/*.cc` checks are in neither the README nor any harness of the repository (the gates live in the skill's mac-gates.sh); at `eae7ad5` they pass: 125 same / 16 refused / 0 wrong, 27/27, AGREE | each test directory under test/ named by a command in README's Tests | open |
| B3 | the README's benchmark block (mlnix demand ×0.57 of Nix's time on nixos-toplevel) | the newest generation is from 2026-10-30 (`ed817cba8`); the README says itself that the work merged since has not been through the host | a generation by `scripts/kali-gen.sh` | **blocked**: the host is Kali, off this machine, and TRACKS.md says nothing leaves the machine.  B3b, a same-machine Linux baseline (mlnix in mlnix-os against Nix 2.35.4 in nixref, both under OrbStack), is open |
| B4 | the dialect tests run | on the Mac 3 RUN lines are skipped: lean-checkers (nanoda_bin, con-leche, con-ron) and vampire are not installed here | `run-mlir-tests.py`'s skip count | **blocked**: the tools are on Kali (off machine); installing Lean's kernels and Vampire here is the maintainer's call |
| B5 | TrikeShed `mlirMain` (14975ac91, 2026-11-01): "a module on stdin prints as mlnix-opt prints it (byte-identical on five mlir-nix tests)" | not re-checked since; and a TrikeShed checkout without `../mlir-nix` beside it builds macosMain without the cinterop and without `src/mlirMain`, silently (`build.gradle.kts`: `if (mlirNixLib.exists())`) | link `mlirMain.kexe` with `-PmlirNix.dir`, then mlnix-opt's and mlirMain's output on the test/mlir modules byte for byte | open; the silent skip is in `build.gradle.kts`, the core track's (t_f4cb1c62) |
| B6 | `mlnix store --gc --print-live` prints the live paths, as `nix-store --gc --print-live` does | it prints the dead ones: tools/mlnix.cpp's flag scan reads `--print-live` as `--print-dead` (found by GAP-ANALYSIS's gc lane) | the roots' closure against the printed set on a synthetic store | open |
| B7 | the main checkout's tree is committed work | `graal/` holds uncommitted changes since 2026-11-26 10:23 (Main.kt, Prims.kt; Serve.kt and Teleports.kt new) over TrikeShed's `borg.trikeshed.vm` (SubVmProtocol, Teleported) | `git status` of the main checkout | open: not this track's to commit; left untouched, owner unknown |
| B8 | the Graal arm runs the language tests (`scripts/truffle-lang-tests.py`) | last counted 123/147 eval-okay at `3ab5025`; not counted at `eae7ad5` | its count | open |
| U0 | TRACKS.md: every path has an owner | `~/work/sumo-nix` and `~/work/mini-luci` are in no row; mlir-nix carries mini-luci as `utils/mlnixci`, and TrikeShed's `utils/sumo-nix/run.nix` pins sumo-nix `1e2fb138` | TRACKS.md's table | open: written to `~/work/TrikeShed-goals/UNOWNED.md` |
| G1 | GAP-ANALYSIS: MutableSeries in the dialect | lane `lanes`; C++ +174 at 803609f, its payoff 6 growth callbacks of 15 lines | GAP-ANALYSIS | open: the maintainer's decision 1 |
| G2 | fixed-width rows in a dialect form | `reify/take/splitSelect/row` used by no product module | GAP-ANALYSIS | open |
| G3 | the trie CAS | (a) Patricia.mlir: **closed** at 0db2780; (b) the store index as a HashTrie: lane `sidx`; (c) after G1 | GAP-ANALYSIS | (b) in progress |
| G4 | the heap store | (a) ClusterOps.mlir: **closed** at b77b980; (b) closed as not worth a change (SortedSet never rotates; SortedMap's rotations are about 0.1% of a run); (c) the sealed delta page, with G3b | GAP-ANALYSIS | (c) in progress |
| G5 | the CAS digests in MLIR | MD5, SHA-1: **closed** at 0db2780; SHA-256 in MLIR measured 10x slower than CommonCrypto's (branch digest-sha256-mlir) | GAP-ANALYSIS | lane `sha256hw` |
| G6 | the scanners as combinators | the four largest bypass rows | GAP-ANALYSIS | **blocked**: the maintainer's word (decision 2) |
| G7 | mini-luci's pre-dialect modules | query_run's fills moved at 0db2780; api, http, eval, corpus, confix, series left | GAP-ANALYSIS | open |
| G8 | the eval core | Eval.cpp's dispatch, forcing and calls | GAP-ANALYSIS | open |
| U1-5 | GAP-ANALYSIS's "decisions that are the user's" (G1's cost, the scanners, KIF's C++ scope, the boundary primops in every evaluation, the parser) | asked 2026-11-27 10:57, no answer | the maintainer's word | **blocked** |

## Passes

### Pass 1 (2026-11-27, from `eae7ad5`, branch `gaps/loop`)

Gap analysis: lens A was taken as written (GAP-ANALYSIS.md, newest on branch gap/wave1 at 32c108e), not redone.  The
other lenses, measured at `eae7ad5` on the Mac: lang 488/488 semantic, exact 231/488, the same on both schedules; mlir 53
passed, 0 failed, 3 RUN lines skipped; prims 121/121; fixbugs 27/27; native-check 125 same, 16 refused, 0 wrong;
difftest 74/74 identical to Nix 2.35.4; confix-corpus AGREE.  The largest measured gap was B1: 257 language tests whose
stderr is not Nix's.

Picked B1, by value per effort: 141 of its 257 misses differed only in where positions are printed, which three rules
of Nix's printer and call path explain.  Nix 2.35.4's source (primops.cc, eval.cc, error.cc at tag 2.35.4) says:
- a primop runs with `vCur.determinePos(noPos)`, the position of the function value, which a builtin does not have: its
  argument contexts ("… while evaluating the first argument passed to builtins.X") and its own errors carry no position,
  and the call's position goes on the "while calling the 'X' builtin" frame (eval.cc, callFunction);
- every builtin but `__addErrorContext` gets that frame, throw and abort included (`.addTrace = false` on that one alone);
- a trace's `at` is indented by `ellipsisIndent` ("  ") under the 7 of "error: "; the code lines and the caret are not.

The fix: `callPrimOp` hands the builtin no position (one argument); `tracePrimOp` exempts addErrorContext alone;
ErrorText.mlir's `[pos]` takes two more spaces for a trace (a 0- or 2-byte slice of the blob).  That made fromJSON's and
fromTOML's catch blocks dead (they set a missing position to the builtin's, now none); fromTOML's went, and fromJSON's
became Nix's "… while decoding a JSON string" on the parser's syntax errors alone (Nix catches JSONParseError only, so
the null-byte and range errors keep no frame: three tests said so), with `parseJSON` static in Formats.cpp.

Result (Mac): exact 231 -> 342 on both schedules, semantic 488/488, no exact case lost; 145 failing expressions
(scratch gaps/probes-errors.txt) through Nix 2.35.4 and mlnix with `--show-trace`, full stderr: 4 -> 87 identical, none
lost; mlir 53/0, prims 121/121, fixbugs 27/27, native-check 125/16/0, difftest 74/74, confix AGREE.  C++ 22,821 ->
22,811.  Linux (mlnix-os, LLVM 22, the tree staged by `git archive` of `git stash create`): built in 199 s; mlir 52 passed,
0 failed (7 RUN lines skipped: cse-dynamic-ops, lean-checkers, vampire); lang 488/488, exact 342/488 on both
schedules; prims 121/121; mlnixci 51 PASS.  The bench workloads (the skill's instr-ab.sh, 2 rounds alternating): outputs
unchanged (nixos-toplevel `24dbe2387115`, nixpkgs-73 `5e8fff662dff`), instructions retired within the rounds' own spread
(nixos-toplevel 20.07 G old, 19.70 G new; nixpkgs-73 16.64 G, 16.59 G).

Analysis of the analysis: lens A measured what the C++ and the MLIR are made of, not what mlnix answers, so the largest
gap a test already measured stayed out of every queue: the gates report semantic parity (488/488) and print exact
without a target.  Exact parity is a number every pass now tracks.  B1e was missed by the first look too: the language
tests all run with `--show-trace`, so the default output (no trace at all) is not measured by them; only probes against
reference Nix show it.

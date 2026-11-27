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
| B1d | as B1 | after pass 1, 146 misses; after pass 3, 131.  By the gaps scripts' classes (they compare bytes, and eval-fail-toJSON-non-utf-8's stderr differs from Nix's only in invalid UTF-8 that run-lang-tests' replacement decoding makes equal): at pass 1, 37 differed in positions only and 110 in frames or messages (the order a builtin forces its arguments: all, any, concatMap, groupBy, partition, zipAttrsWith, sort; wording: elemAt, the division's operands, compare's "values are" suffix; missing argument contexts: bitAnd, bitOr, bitXor, ceil, floor; readDir's errors; parse errors' expected-token lists).  B1f, B1g, B1h and B1i are split out of it; pass 3 closed 14 (match, split, head, tail, elemAt-1, storePath, substring ×2, ceil, floor, compareVersions ×2, splitVersion, sort-2) | as B1 | open |
| B1e | as B1, without `--show-trace` (what a user sees by default) | mlnix printed the bare message and no frame; Nix prints the frames until its count passes 3, then "(stack trace truncated; use '--show-trace' to show the full, detailed trace)", and addErrorContext's frames past that; mlnix had no `--no-show-trace`.  145 probes without `--show-trace`, after pass 1: 4 identical to Nix 2.35.4 | the probe list's identical count with `--eval --strict`; eval-fail-addErrorContext-example (`--no-show-trace`) | **closed** (pass 2): 87/145 identical, none lost; exact 343/488 |
| B1f | a lambda call's frames, as Nix prints them with `--show-trace` ("… from call site", "… while calling 'f'" or "anonymous lambda") | mlnix adds neither: 12 of the misses need them (eval-fail-mutual-recursion, duplicate-traces, scope-5, genList-3, foldlStrict-strict-op-application, ...) | as B1 | open |
| B1g | Nix folds repeated frames: a frame equal to one shown before (position and text) is held, and a run of more than 5 prints as "(N duplicate frames omitted)" | mlnix prints every frame: eval-fail-toJSON-stack-overflow prints 10,000 frames where Nix prints 3 and "(9997 duplicate frames omitted)" | as B1 | open |
| B1h | an `assert a == b` that fails says why, as Nix 2.35.4 does ("… while evaluating the condition of the assertion", "… while comparing attribute 'x'", the values that differ) | mlnix says "assertion '...' failed": 13 misses (eval-fail-assert-equal-*, assert-nested-bool) | as B1 | open |
| B1i | elemAt out of bounds says "'builtins.elemAt' called with index N on a list of size M", as Nix does | mlnix says "list index N is out of bounds", and so does the LLVM arm, which copies mlnix's wording (graal/src/main/kotlin/borg/trikeshed/nixtruffle/Native.kt, its two elemAt paths): the two must change together, and nix-truffle's rebuild is a Gradle job | eval-fail-elemAt-2, -3; native-check's elemAt-oob, elemAt-neg, elemAt-list-oob | open: waits for a Gradle slot (pass 3 found two other tracks' Gradle jobs running) |
| B2 | the README's Tests list is how the suite is run | `native-check.py` (test/native, 141 cases), `fixbugs-check.py` (test/fixbugs, 27), `confix-corpus.py` (test/confix, 43 lexical hazards, plus the corpus) and the `scripts/*.cc` checks are in neither the README nor any harness of the repository (the gates live in the skill's mac-gates.sh); at `eae7ad5` they pass: 125 same / 16 refused / 0 wrong, 27/27, AGREE | each test directory under test/ named by a command in README's Tests | open |
| B3 | the README's benchmark block (mlnix demand ×0.57 of Nix's time on nixos-toplevel) | the newest generation is from 2026-10-30 (`ed817cba8`); the README says itself that the work merged since has not been through the host | a generation by `scripts/kali-gen.sh` | **blocked**: the host is Kali, off this machine, and TRACKS.md says nothing leaves the machine.  B3b, a same-machine Linux baseline (mlnix in mlnix-os against Nix 2.35.4 in nixref, both under OrbStack), is open |
| B4 | the dialect tests run | on the Mac 3 RUN lines are skipped: lean-checkers (nanoda_bin, con-leche, con-ron) and vampire are not installed here | `run-mlir-tests.py`'s skip count | **blocked**: the tools are on Kali (off machine); installing Lean's kernels and Vampire here is the maintainer's call |
| B5 | TrikeShed `mlirMain` (14975ac91, 2026-11-01): "a module on stdin prints as mlnix-opt prints it (byte-identical on five mlir-nix tests)" | not re-checked since; and a TrikeShed checkout without `../mlir-nix` beside it built macosMain without the cinterop and without `src/mlirMain`, silently (`build.gradle.kts`: `if (mlirNixLib.exists())`) | link `mlirMain.kexe` with `-PmlirNix.dir`, then mlnix-opt's and mlirMain's output on the test/mlir modules byte for byte | open.  The silent skip went to its owner, the core track (t_f4cb1c62): on `goal/gaps-20261127` the configuration now says the cinterop, `src/mlirMain` and the executable are out of the build, and names `-PmlirNix.dir` (their row C04) |
| B6 | `mlnix store --gc --print-live` prints the live paths, as `nix-store --gc --print-live` does | it prints the dead ones: tools/mlnix.cpp's flag scan reads `--print-live` as `--print-dead` (found by GAP-ANALYSIS's gc lane) | the roots' closure against the printed set on a synthetic store | open |
| B7 | the main checkout's tree is committed work | `graal/` holds uncommitted changes since 2026-11-26 10:23 (Main.kt, Prims.kt; Serve.kt and Teleports.kt new) over TrikeShed's `borg.trikeshed.vm` (SubVmProtocol, Teleported) | `git status` of the main checkout | open: not this track's to commit; left untouched, owner unknown |
| B8 | the Graal arm runs the language tests (`scripts/truffle-lang-tests.py`) | counted at `f2737bf` (the main checkout's nix-truffle install, read only): 123/147 eval-okay identical, 13 not run (flags or postprocessing), as at `3ab5025`; of the 24 left, 21 are refusals of what the arm does not do yet (the builtins `__parseFlakeRef`, `__path`, `__findFile`, a path interpolated into a string, ...) and 3 print something else | its count | open |
| B9 | a nix-truffle install holds its own copy of TrikeShed-jvm (the skill: a link into `~/.m2` makes the next `installDist` truncate the `~/.m2` jar to 0 bytes, as on 2026-11-25) | the main checkout's `graal/build/install/nix-truffle/lib/TrikeShed-jvm-0.1.0-SNAPSHOT.jar` was such a link since 2026-11-26 09:06 | `ls -la` of the install's lib, `cmp` with `~/.m2`'s jar | **closed** (pass 2): the link renamed `...jar.link-20261127` (off the classpath) and the jar copied in, byte-identical (578,577,036 bytes) |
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

### Pass 2 (2026-11-27, from `f2737bf`)

Re-analysis on the new state: of the 146 misses left, the default output was the widest gap the first pass had not
measured (B1e: 4 of 145 probes identical without `--show-trace`, the output every user sees), and one test carried it
(eval-fail-addErrorContext-example, refused before evaluating: `--no-show-trace` was an unknown flag).  The rest split
into B1d, B1f (lambda call frames, 12), B1g (repeated frames, the stack overflows) and B1h (assert's explanation, 13).

Picked B1e.  Nix's rule (error.cc, showErrorInfo, at 2.35.4): traces print outermost first; a trace with no text never
prints; without `--show-trace`, once the count (one for each trace printed, one more for its position) has passed 3,
only a trace marked `TracePrint::Always` (addErrorContext's) prints, and the note "(stack trace truncated; ...)" follows.
mlnix printed no trace at all without `--show-trace`.

The fix puts the rule in ErrorText.mlir, not in C++: the bridge now hands every trace over (it handed none without
`--show-trace`), with a note record (kind 5) and a flags word per record (a trace's 1: it prints past the cut; the
header's 1: `--show-trace`).  One `trikeshed.fold` over the records carries the count and the first trace cut as a
`trikeshed.j` pair; each record of the combineAll reads its fate from those two (`et_shown`), the header prints when a
trace does, the note when one was cut, and the error after traces falls back to the bare form when none printed.
`Trace` gained `always` (addErrorContext's frames set it); `--no-show-trace` is parsed; errorText asks the composition
for its size instead of estimating it.  The C++ was paid for in tools/mlnix.cpp: the four copies of the command line's
error ladder (ParseError, EvalError, the store's Error) are one `reportError`.  C++ 22,811 -> 22,808.
native-check compared the first line of stderr, which is now the header "error:" when frames come first; it compares
the `error: ` line (the message) instead, which the native program prints as its first line.

Result (Mac): exact 342 -> 343 on both schedules (eval-fail-addErrorContext-example), none lost, semantic 488/488; the
145 probes without `--show-trace`: 4 -> 87 identical to Nix 2.35.4, none lost; with `--show-trace` 87, unchanged; mlir
53/0, prims 121/121, fixbugs 27/27, native-check 125/16/0 (it read 101/16/24 before its comparison moved to the message line), difftest 74/74, confix AGREE; the bench workloads' outputs unchanged (instr-ab.sh, 1 round: nixos-toplevel 19.57 / 19.77 G, nixpkgs-73 16.64 / 16.62 G old / new, inside the rounds' spread of pass 1).  Linux (mlnix-os, LLVM 22, src-wt26e234b): built in 161 s; mlir 52/0;
lang 488/488, exact 343/488 on both schedules; prims 121/121; mlnixci 51 PASS.

Also measured this pass: the Graal arm at `f2737bf`, 123/147 (B8, unchanged); and B9, a hazard closed outside git (the
nix-truffle install's TrikeShed jar was a link into `~/.m2`).

Analysis of the analysis: the first pass ranked B1e below B1's position classes because the language tests barely see
it (one test); the probes against reference Nix are the instrument that sizes it, so they now run without
`--show-trace` as well as with it.  Two of this pass's costs were found only by running everything: native-check's
reliance on the old first line (24 cases went wrong until it read the message line), and the C++ ratchet, which a
C++ implementation of the rule would have failed (+7 lines at its first cut); moving the rule into the MLIR and
deduplicating the error ladder paid for it.

### Pass 3 (2026-11-27, from `9f2a827`)

Re-analysis: B1d's 110 frame and message misses were read against Nix 2.35.4's primops.cc one by one.  Most are a
builtin forcing its arguments in another order, under another context, or saying its error in other words; each such
fix is a string or a reordering, so a C++ cut had to come from the same code.  It did: Nix forces a string for the
input of `match` and `split` (forceString), where mlnix coerced it (coerceToWindow into a scratch text).  With a
string's own bytes always the input, `pieceOf` and `kursiveGroups` lost their copy-or-window test and the scratch
parameter, and a path or a set is refused as Nix refuses it ("expected a string but found a set").

Picked the batch of B1d fixes that cost no C++: match and split (the forcing); head, tail, elemAt and storePath (the
quoted 'builtins.X' of Nix's contexts, and elemAt's index forced before its list, as Nix forces them); substring
("negative start position in 'substring'"); ceil, floor, compareVersions and splitVersion (their argument contexts);
sort ("the first argument passed to builtins.sort").  elemAt's bounds message ("'builtins.elemAt' called with index N on
a list of size M") was made and taken back: the LLVM arm prints mlnix's old message (graal/.../Native.kt), native-check
caught the 3 cases, and rebuilding nix-truffle needs a Gradle run while two other tracks' Gradle jobs hold the machine
(TRACKS.md: one at a time).  It waits as B1i with its two tests.  Left for later batches, with their C++ cost measured:
the function forced before the list in all, any, concatMap, groupBy, partition and zipAttrsWith (6 tests, a line each);
bitAnd, bitOr and bitXor's contexts (6 tests); compare's "values are" (7 tests).

Result (Mac): exact 343 -> 357 on both schedules (14 tests), none lost, semantic 488/488; the 145 probes against Nix
2.35.4, with and without `--show-trace`: 87 -> 97 identical, none lost; mlir 53/0, prims 121/121, fixbugs 27/27,
native-check 125/16/0 (122 in the full run, plus its 3 elemAt cases re-run once the message was taken back), difftest
74/74, confix AGREE.  C++ 22,808 -> 22,806.  Linux (mlnix-os, LLVM 22, src-wt3d5039d, the tree committed): built in
207 s; mlir 52/0; lang 488/488, exact 357/488 on both schedules; prims 121/121; mlnixci 51 PASS.  The bench workloads
(instr-ab.sh, 1 round): outputs unchanged; instructions nixos-toplevel 19.94 G before, 20.06 G after, nixpkgs-73 16.74 G,
16.73 G, inside the spread of 0.7 G that two rounds of one binary showed in pass 1.

Analysis of the analysis: the two earlier passes changed the printer and the call path, where one rule moved a hundred
tests; this one is the per-builtin tail, where each test is its own fix and the C++ ratchet, not the diagnosis, sets the
pace.  What paid for it was a place where mlnix did more than Nix (a coercion Nix does not do), which is where to look
for the next cuts: code that exists only because mlnix accepts more than Nix accepts.  The analysis also missed that a
message is shared with the LLVM arm, whose emitter copies mlnix's wording: every message change now runs native-check
before it is kept.

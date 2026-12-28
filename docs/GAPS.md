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
| B1d | as B1 | after pass 1, 146 misses; after pass 3, 131; after pass 14, 46; after pass 15, 34 (run-lang-tests' count).  By the gaps scripts' classes (they compare bytes, and eval-fail-toJSON-non-utf-8's stderr differs from Nix's only in invalid UTF-8 that run-lang-tests' replacement decoding makes equal): at pass 1, 37 differed in positions only and 110 in frames or messages (the order a builtin forces its arguments: all, any, concatMap, groupBy, partition, zipAttrsWith, sort; wording: elemAt, the division's operands, compare's "values are" suffix; missing argument contexts: bitAnd, bitOr, bitXor, ceil, floor; readDir's errors; parse errors' expected-token lists).  B1f, B1g, B1h and B1i are split out of it; pass 3 closed 14 (match, split, head, tail, elemAt-1, storePath, substring ×2, ceil, floor, compareVersions ×2, splitVersion, sort-2) | as B1 | **closed** (pass 39): 0 misses, exact 488/488 on both schedules, on the Mac and the Linux gate |
| B1e | as B1, without `--show-trace` (what a user sees by default) | mlnix printed the bare message and no frame; Nix prints the frames until its count passes 3, then "(stack trace truncated; use '--show-trace' to show the full, detailed trace)", and addErrorContext's frames past that; mlnix had no `--no-show-trace`.  145 probes without `--show-trace`, after pass 1: 4 identical to Nix 2.35.4 | the probe list's identical count with `--eval --strict`; eval-fail-addErrorContext-example (`--no-show-trace`) | **closed** (pass 2): 87/145 identical, none lost; exact 343/488 |
| B1f | a lambda call's frames, as Nix prints them with `--show-trace` ("… from call site", "… while calling 'f'" or "anonymous lambda") | mlnix added neither, and had a formals error's two positions swapped: 17 tests expect a lambda's frames, none was exact | as B1 | **partly closed** (pass 4): the frames, the formals errors and the lambda argument's force as Nix has them, at no cost to a call; the tests left need B1g (mutual-recursion, infinite-recursion-lambda), B14 (scope-5) or other frames; **closed** (pass 39): every one exact (488/488) |
| B1g | Nix folds repeated frames: a frame equal to one shown before (position and text) is held, and a run of more than 5 prints as "(N duplicate frames omitted)" | mlnix printed every frame: eval-fail-toJSON-stack-overflow printed 10,000 frames where Nix prints 3 and "(9997 duplicate frames omitted)"; 5 tests (deepseq-stack-overflow, derivation-structuredAttrs-stack-overflow, infinite-recursion-lambda, mutual-recursion, toJSON-stack-overflow) | as B1 | **closed** (pass 9) in ErrorText.mlir, with the call depth counted as Nix counts it; 4 of the 5 exact, deepseq-stack-overflow needs B22 |
| B1h | an `assert a == b` that fails says why, as Nix 2.35.4 does ("… while evaluating the condition of the assertion", "… while comparing attribute 'x'", the values that differ) | mlnix said "assertion '...' failed": 13 misses (eval-fail-assert-equal-*, assert-nested-bool) | as B1 | **closed** (pass 14): a second walk in CmpOps.mlir (@ceq_explain), run only when an `assert a == b` failed, goes down the difference the plain walk stopped at and uses the plain @ceq_eq for its sub-comparisons; the reason at the bottom (@ceq_why) follows Nix's assertEqValues' order and cases, and each step records itself on the way up (list element, a derivation's outPath, an attribute with both sides' positions).  The plain walk is unchanged (an `==`-heavy expression: even).  The C++ is the wording table and the throw.  All 13 exact |
| B1i | elemAt out of bounds says "'builtins.elemAt' called with index N on a list of size M", as Nix does | mlnix says "list index N is out of bounds", and so does the LLVM arm, which copies mlnix's wording (graal/src/main/kotlin/borg/trikeshed/nixtruffle/Native.kt, its two elemAt paths): the two must change together, and nix-truffle's rebuild is a Gradle job | eval-fail-elemAt-2, -3; native-check's elemAt-oob, elemAt-neg, elemAt-list-oob | **closed** (pass 22): Nix's words in the evaluator and in Native.kt, the worktree's own nix-truffle rebuilt; elemAt-2, -3 exact, native-check 125/16/0 (the row's status was found stale at pass 35) |
| B2 | the README's Tests list is how the suite is run | `native-check.py` (test/native, 141 cases), `fixbugs-check.py` (test/fixbugs, 27), `confix-corpus.py` (test/confix, 43 lexical hazards, plus the corpus) and the `scripts/*.cc` checks are in neither the README nor any harness of the repository (the gates live in the skill's mac-gates.sh); at `eae7ad5` they pass: 125 same / 16 refused / 0 wrong, 27/27, AGREE | each test directory under test/ named by a command in README's Tests | **closed** (pass 13): the three are in README's Tests with what each checks, and the `*-check.cc` programs are named there (each says at its top how it is built); every directory under test/ (confix, diff, fixbugs, kif, lang, mlir, native) is now reached by a command listed there (kif by the dialect tests) |
| B3 | the README's benchmark block (mlnix demand ×0.57 of Nix's time on nixos-toplevel) | the newest generation is from 2026-10-30 (`ed817cba8`); the README says itself that the work merged since has not been through the host | a generation by `scripts/kali-gen.sh` | **closed** (pass 51): generation 12 (`52fc03245`), Nix and Lix timed live in the same rounds on Kali (the maintainer's Linux and Docker host since 2026-12-01; the D3M of 2026-12-02 built and measured there too), rendered into the README: the headline is gone, mlnix demand / Nix 2.35.4 is ×0.90 on nixos-toplevel and ×0.97 on nixpkgs-73 by the median (×0.59 and ×0.53 at `ed817cba8`).  B69 is that cost |
| B4 | the dialect tests run | on the Mac 4 RUN lines are skipped: sumo, lean-checkers twice (nanoda_bin, con-leche, con-ron) and vampire are not installed here (measured 2026-12-13: 84 passed, 0 failed, 4 skipped) | `run-mlir-tests.py`'s skip count | **closed on Kali** (pass 60): Kali has them (elan's Lean 4.36 toolchain: nanoda_bin, con-leche, con-ron; ~/vampire-test/opt/vampire-5.1.0), and kali-gen.sh puts them on PATH (PROVERS): there 61 passed, 0 failed, only cse-dynamic-ops' 4 RUN lines skipped (LLVM 22).  On the Mac they stay skipped; installing them here is the maintainer's call |
| B5 | TrikeShed `mlirMain` (14975ac91, 2026-11-01): "a module on stdin prints as mlnix-opt prints it (byte-identical on five mlir-nix tests)" | not re-checked since; and a TrikeShed checkout without `../mlir-nix` beside it built macosMain without the cinterop and without `src/mlirMain`, silently (`build.gradle.kts`: `if (mlirNixLib.exists())`) | link `mlirMain.kexe` with `-PmlirNix.dir`, then mlnix-opt's and mlirMain's output on the test/mlir modules byte for byte | open.  The silent skip went to its owner, the core track (t_f4cb1c62): on `goal/gaps-20261127` the configuration now says the cinterop, `src/mlirMain` and the executable are out of the build, and names `-PmlirNix.dir` (their row C04) |
| B6 | `mlnix store --gc --print-live` prints the live paths, as `nix-store --gc --print-live` does | it printed the dead ones: tools/mlnix.cpp's flag scan read `--print-live` as `--print-dead` (found by GAP-ANALYSIS's gc lane); and a sweep's paths went to stdout, its count to stderr, where Nix 2.35.4 has them the other way round | Nix 2.35.4 on a throwaway chroot store (scratch gaps/gc-nix.sh); live and dead partition the valid paths of a 1,000-path synthetic store, and a real sweep deletes the dead ones (gaps/gc-partition.sh) | **closed** (pass 5) |
| B7 | the main checkout's tree is committed work | `graal/` holds uncommitted changes since 2026-11-26 10:23 (Main.kt, Prims.kt; Serve.kt and Teleports.kt new) over TrikeShed's `borg.trikeshed.vm` (SubVmProtocol, Teleported) | `git status` of the main checkout | open: not this track's to commit; left untouched, owner unknown |
| B8 | the Graal arm runs the language tests (`scripts/truffle-lang-tests.py`) | counted at `f2737bf` (the main checkout's nix-truffle install, read only): 123/147 eval-okay identical, 13 not run (flags or postprocessing), as at `3ab5025`; of the 24 left, 21 are refusals of what the arm does not do yet (the builtins `__parseFlakeRef`, `__path`, `__findFile`, a path interpolated into a string, ...) and 3 print something else | its count | open |
| B9 | a nix-truffle install holds its own copy of TrikeShed-jvm (the skill: a link into `~/.m2` makes the next `installDist` truncate the `~/.m2` jar to 0 bytes, as on 2026-11-25) | the main checkout's `graal/build/install/nix-truffle/lib/TrikeShed-jvm-0.1.0-SNAPSHOT.jar` was such a link since 2026-11-26 09:06 | `ls -la` of the install's lib, `cmp` with `~/.m2`'s jar | **closed** (pass 2): the link renamed `...jar.link-20261127` (off the classpath) and the jar copied in, byte-identical (578,577,036 bytes) |
| B10 | ceil and floor as Nix 2.35.4 has them | an integer a double cannot hold: Nix refuses it ("Due to a bug (see https://github.com/NixOS/nix/issues/12899) a loss of precision occurred ... 9007199254740993 was rounded to 9007199254740992"), mlnix returns it unchanged (`builtins.ceil 9007199254740993`) | the probes against nixref | **closed** (pass 33): an integer goes through Rounding.mlir's double as Nix's does, refused with Nix's two messages; probes-p33 15/15 |
| B11 | map, filter, all, any, concatMap, groupBy, partition and zipAttrsWith force their function as Nix does (primops.cc: first, or for map and filter once the list is not empty) | mlnix forced none: `builtins.length (map (throw "f") [1])` was 1 in mlnix and an error in Nix; 8 language tests | the tests, and such probes against nixref | **closed** (pass 7), paid for by the store-error ladders |
| B12 | fetchurl and fetchTarball refuse a bad store path name before fetching, in Nix's words ("invalid store path name when fetching URL '...': name '...' contains illegal character '~'. Please ...") | mlnix fetched first: the three eval-fail-fetchurl-baseName tests reached curl, so every run of the language suite sent 6 HTTPS requests to example.com (TRACKS.md: nothing leaves the machine) and its result hung on the network (a 404, curl exit 56); mlnix also took a `hash` attribute Nix 2.35.4 refuses, cut a URL's query and fragment from the name where Nix does not, and forced the arguments with no context | those tests, offline; probes against Nix 2.35.4 | **closed** (pass 15): Nix's fetch() order (each attribute forced at its position with Nix's context, `hash` an unsupported argument, the base name with trailing slashes dropped, the name checked with the hint for how it was given, before the pure-mode check and any download); the three tests exact and no request leaves the machine; C++ -1 |
| B13 | Nix's `--max-call-depth N` (a setting as a flag) | mlnix knew only `--option max-call-depth N`: "unrecognised flag" | eval-fail-infinite-recursion-lambda runs | **closed** (pass 5); the test needs B1g |
| B14 | `let { body = ...; }` fails with Nix's frame "… while evaluating the attribute 'body'" | not made by mlnix's lowering of the old let (eval-fail-remove, scope-5) | those tests | **closed** for eval-fail-remove (pass 21, B26's select frame); scope-5's difference is B25's (the row's status was found stale at pass 35) |
| B15 | docs/PRELOAD-DIALECTS.md, step 1: "every operand of the nix family, son.defer and the 105 primops takes either kind" | 121 primops are declared now (check-prims: 121/121); the sentence is in the present tense | the declaration's count | open: a doc line, to ride with a C++ cut |
| B16 | a GC keeps what Nix's GC keeps on a store both use | mlnix reads its roots from `<stateDir>/gcroots` (`nix/var/mlnix/gcroots`), Nix from `nix/var/nix/gcroots`: on a throwaway store, a path rooted where Nix roots it was deleted by `mlnix store --gc` | gaps/gc-mlnix.sh | **blocked**: whether mlnix's store is to share Nix's roots is the maintainer's decision (U6) |
| B17 | a sweep's last line as Nix's: "N store paths deleted, X KiB freed", with Nix's progress lines on stderr | mlnix counts no bytes and prints no progress lines | gaps/gc-nix.sh against gaps/gc-mlnix.sh | **closed** (pass 68): the sweep says "N store paths deleted, X freed" in Nix's renderSize (a file's bytes freed when its link count is 1 or 2, as Nix's _deletePath counts them) after Nix's progress lines ("finding garbage collector roots...", "deleting garbage..." or "determining live/dead paths...", "deleting unused links...", the hard-link note); on Kali against Nix 2.35.4, scratch gaps/p49/gc-ab2.sh (files of 0 B to 2 MB, a directory, three paths; --print-live, --print-dead, the sweep): 3/3 the same, the deletion order compared as a set (Nix's is its store directory's readdir order) |
| B18 | mlnix is faster than Nix (README) on throw-heavy code too | first read as "not": 2,000 tryEval failures, each thrown 50 calls deep, took 3.2-3.8 s of CPU in mlnix on the Mac against 1.6-2.1 s in Nix 2.35.4 in nixref.  That compared macOS with Linux.  On Linux both (mlnix-os, the 2f027ac tree: 546-775 ms wall; nixref: 1,154-1,292 ms) mlnix is about twice as fast.  What is left is the platform's: on macOS a throw costs 1.5 M instructions plus 330 K a Nix call it unwinds (scratch gaps/throw-scale.sh: N=1000 at depth 0, 10, 50, 100), about 5x Linux's time | the expression on both platforms | **closed** (pass 6): not a gap against Nix.  B18b (a throw's cost on macOS: fewer C++ frames or landing pads a Nix call, or errors not as C++ exceptions) is open, a design question |
| B19 | a strict primop's error while forcing an argument carries the argument's context, as Nix's does | the evaluator forces a strict primop's operands before it runs it (NixPrims' `nix.strict`), under the "while calling" frame but without the argument's context: `builtins.bitAnd (throw "x") 1` lacks "… while evaluating the first argument passed to builtins.bitAnd" | the probes | **closed** (pass 30): the primop is called on the failed cell, so its own context goes on (probe 17 of probes-p7) |
| B20 | readFile and hashFile of a missing path say Nix's "path '...' does not exist" | mlnix said the OS's "opening file '...': No such file or directory" | scratch gaps/probes-p7.txt, nixref | **closed** (pass 12): the store's readFile and hashFile say Nix's source accessor's message on ENOENT |
| B21 | convertHash's SRI error says Nix's "invalid SRI hash 'bad', length 2 != expected length 32" | mlnix says "invalid SRI hash 'sha256-bad'" | as B20 | **closed** (pass 28): every parseHash error as parseLowLevel words it (probes-p28 15/15) |
| B22 | a stack overflow in forceValueDeep carries the position of the value being forced, as Nix's (addCallDepth(v.determinePos(noPos)): a set's own position, a lambda's) | mlnix's walk threw with no position: eval-fail-deepseq-stack-overflow lacked the "at ...:5:28:" block | that test | **closed** (pass 13): the walk forces at determinePos (the position there is an application's function's, which mlnix keeps) |
| B27 | a builtin's application cell has Nix's position (determinePos goes through `App(App(f, name), x)` to f's: a lambda's when f was forced, none while it is a thunk) | mlnix evaluates a lambda literal at once (no thunk) and builds mapAttrs' and zipAttrsWith's cells as one AttrApp; Nix's mapAttrs leaves its function a thunk, zipAttrsWith forces it, so only zipAttrsWith's cell has the lambda's position in Nix: one rule for AttrApp gains eval-fail-zipAttrsWith-3 and loses mapAttrs-3 and -4 | those 3 tests | **closed** (pass 31): the mark is the high bit of the cell's `aux`, set by zipAttrsWith; determinePos goes through f for a marked cell |
| B25 | a value's position where Nix keeps one (Value::determinePos: a set's Bindings carry `pos`, a blackholed thunk is still its expression) | mlnix's Bindings have no position, and a cell marked Blackhole has lost its node: infinite recursion is reported at the forcing site (eval-fail-blackhole, eval-fail-recursion), a deep force's overflow at none (B22) | those 3 tests | open: a word of every Bindings, or the node kept beside the Blackhole tag; both are memory on every set or cell, to be measured.  eval-fail-recursion **closed** (pass 29): `//` forces each operand at its own getPos(), so the cycle closes at the variable's use, as in Nix.  Left: eval-fail-blackhole and -scope-5, where Nix's rec bindings share one cell (ExprVar::maybeThunk returns a sibling's value once it is set) and mlnix's are aliases through zero-argument applies.  **closed** (pass 39): a binding or a formal default that is a variable shares its cell as Nix's maybeThunk does: a sibling defined before it is the same SSA value (the parser's finalizeGroup), one defined after it a thunk at the reference; a formal whose default is an outer variable or a formal named before it is that cell when the argument lacks it (makeCell, sharedDefault).  The black hole is met where Nix meets it; exact 488/488 |
| B26 | a select whose attribute's value throws says "… while evaluating the attribute 'a.b'" at that attribute's position, as Nix's ExprSelect does (pos2: the last attribute found; the whole path shown, a dynamic name by its value; none inside derivation-internal.nix) | mlnix's evalSelect adds no frame: 5 misses lack it (eval-fail-assert, attr-name-type, blackhole, remove, scope-5; `let { body = ...; }` is a select of `body`) | those tests | **partly closed** (pass 19): evalSelect catches as Nix's ExprSelect (any error after an attribute was found: the walk, the default, the value forced at that attribute's position) and adds the frame (selectFrame, cold); eval-fail-assert exact.  Left: attr-name-type shows a computed name that throws as its expression (`"${key}"`), which the IR does not keep; remove needs B46, scope-5 a formal default's position, blackhole B25.  attr-name-type **closed** (pass 26: the select re-parsed at error time), remove (pass 21); scope-5 and blackhole are B25's |
| B23 | `derivation` and `<nix/fetchurl.nix>` are Nix's own text, as lib/Corepkgs files | they were C++ raw strings (Builtins.cpp, Eval.cpp), Nix's derivation.nix without its 28-line doc comment, so an error in them named lines 28 too early | eval-fail-derivation-structuredAttrs-stack-overflow; C++ lines | **closed** (pass 9): lib/Corepkgs/derivation-internal.nix and fetchurl.nix, byte-identical to Nix 2.35.4's, at Nix's line numbers; C++ -105 |
| B24 | the call depth is counted as Nix counts it (addCallDepth: compared before counted, in every callFunction, a builtin's too, and in forceValueDeep's and toJSON's walks) | mlnix compared one call early in callLambdaIn, counted no builtin, compared with >= in forceValueDeep: 3 of 8 depth probes (scratch gaps/probes-depth2.txt) gave Nix's least --max-call-depth | those probes against Nix 2.35.4 | **closed** (pass 9): 8 of 8 |
| B28 | a branch's passes reach master through the maintainer's D3M runs | local master took an unfinished D3M on 2026-11-30 (09:25-09:45): ten branches merged (gap/* lanes, digest-sha256-mlir), conflicts committed as carriers and never resolved (lib/Composite/CursorLowering.cpp: a block at 1303-1433 and a closing marker at 1487; lib/Store/StorePaths.cpp: a closing marker at 146), and +111 uncommitted lines in include/Composite/TrikeShed.td; no run record (docs/d3m, .git/d3m).  origin/master is still `fc2924b`, which gaps/loop merged at `ed8bf76`; gaps/loop was not among the ten | `git grep -c` of conflict markers at master; master built and its suite run | **closed** (pass 49): the D3M of 2026-12-02 resolved every carrier (`2257008`, no conflict markers), merged gaps/loop (`c13b7d4`, pass 48's tree) at `4dbdd9c` and recorded the run (docs/d3m/2026-12-02.md); gaps/loop continues from master `b63d8ca`, fast-forwarded |
| B29 | every pass is gated on Linux too (LLVM 22, OrbStack's mlnix-os, the skill's build-test.sh) | mlnix-os and its toolchain were gone on 2026-12-01; OrbStack holds only `nixref` | a Linux build of the pass's tree and its suites | **closed** (pass 15): the gate is nixref itself (scratch gaps/orb-linux-gate.sh, one OrbStack session): `nix build` of the pass's commit from the main checkout's git (`git+file:///work?ref=gaps/loop&rev=...`; Nix 2.35.4, aarch64-linux, nixpkgs `e513db7b`'s LLVM 23.1.3, fetched from cache.nixos.org once), then the language suite with the built mlnix on both schedules from the commit's own tree.  `d8cc963`: built in 313 s, 0 warnings; lang 488/488, exact 454/488 on both schedules, the Mac's numbers.  B29b is what it does not run.  Since 2026-12-01 OrbStack is retired by the maintainer's order (Docker and Linux work run on Kali); from pass 49 the Linux gate is Kali (x86_64, LLVM 22), where the D3M of 2026-12-02 built master and ran its suites |
| B29b | the Linux gate runs the dialect tests, prims and mlnixci as mlnix-os did | the package is mlnix and mlnix-opt alone (default.nix's ninjaFlags); the dialect tests want FileCheck and mlir-runner, mlnixci liburing | those suites in nixref | **closed** (pass 51): the Kali gate of `52fc03245` (scripts/kali-gen.sh's build, every target since that commit, and gates; then mlnixci's check): mlir 60 passed, 0 failed, 7 RUN lines skipped (cse-dynamic-ops, lean-checkers, Vampire); prims 121/121; lang 488/488 exact on both schedules; difftest 74/74 identical to Nix 2.35.4 (73/74 to Lix 2.91.3) on both; mlnixci 51 PASS and no C++ runtime library |
| B30 | a pass verified on the Mac is kept | pass 14 passed its Mac gates on 2026-11-27 at 19:20-19:31, uncommitted while it waited for the bench and the Linux gate; the session then ended (the provider's usage limit) and the scratch worktree was pruned after 24 h idle.  The tree survived only as a `git stash create` commit (`a9002bd`, for the Linux staging), found by `git fsck --dangling` | verified work outside a commit when a session ends | **closed** (pass 14): the tree recovered whole from `a9002bd` and re-gated; from this pass on, a pass is committed as soon as its Mac gates pass, and the bench and Linux numbers follow in the ledger |
| B31 | the frames of a builtin's argument checks, as Nix 2.35.4 names them | pass 14's misses: builtins.getAttr lacked getAttr's "… in the attribute set under consideration"; `++` said "in the left/right operand of the list concatenation operator" where Nix's concatLists says "while evaluating one of the elements to concatenate"; filterSource forced its function with no context; Nix's addPath frames every error of builtins.path and filterSource "while adding path '...'" (mlnix: none, and its own "invalid store path name: " before the walk); toString of a list put "one element of the list" on any error of an element where Nix puts the list's own context (the element's context is for its type error alone); addDrvOutputDependencies named the derivation's path where Nix names the output | eval-fail-getAttr-3, -list, -filterSource-3, -4, -5, -hashfile-missing, -addDrvOutputDependencies-wrong-element-kind; probes against Nix 2.35.4 | **closed** (pass 15): the 7 tests exact; one `EvalState::getAttr` (Nix's: the row, or the missing attribute with the context as its frame) for genericClosure, listToAttrs, getAttr, findFile and convertHash, which also took Nix's contexts and attribute positions (builtins.path, findFile, unsafeGetAttrPos, convertHash) |
| B32 | `a ++ b` as Nix's ExprOpConcatLists: both operands evaluated, then each checked as a list | mlnix evaluates and checks the left before it evaluates the right: `8 ++ (throw "b")` is the type error of 8 in mlnix, "b" in Nix (read off eval.cc; no test) | a probe against Nix 2.35.4 | **closed** (pass 28): both forced, then each checked (probe 29 of probes-p28json, 42 of probes-p15) |
| B33 | builtins.findFile (and `<x>`) as Nix's prim_findFile: every element of the search path forced and its path coerced and realised, then the name forced, then the lookup | mlnix forces the name first and stops at the first element that matches: an element after the match that throws is an error in Nix only (read off primops.cc; no test) | a probe against Nix 2.35.4 | **closed** (pass 28): elements first, then the name (probe 30 of probes-p28json, 26 of probes-p15) |
| B34 | a NUL byte in a TOML key or string says Nix's forceNoNullByte message ("while parsing TOML: error: input string 'a␀b' cannot be represented as Nix string because it contains null bytes") | TomlScan.mlir's own words ("key contains a NUL byte (line 1)") | eval-fail-fromTOML-keyWithNullByte, -valueWithNullByte | **closed** (pass 24): the scan hands over the key's or string's window; one `nixfe::nullByteMessage` for the lexer, fromJSON and fromTOML |
| B35 | fromTOML's integer range errors as toml11's (Nix 2.35.4 links toml11): the excerpt " --> fromTOML" with the line and "^-- must be < 2^63", and for underflow toml11's own "too large integer: current max digits = 2^63" | mlnix prints the first line alone, and "too small integer: current min digits = -2^63" for underflow | eval-fail-fromTOML-overflow, -underflow | **closed** (pass 27): the excerpt composed after the scan's message; the message ends inside HintFmt's colored argument (ErrorText keeps its last line) |
| B36 | an unknown hash algorithm (hashString, hashFile, convertHash's hashAlgo) is Nix's usage error: parseHashAlgo throws UsageError, and the command line adds "Try 'nix-instantiate --help' for more information." after it | mlnix's is an evaluation error and prints no such line | eval-fail-hashString-2 | **closed** (pass 23): `UsageError` (an EvalError kind, kept through a failed value's rethrow), thrown by hashAlgo; the command prints the line after it |
| B37 | `rec { __overrides = 1; }` fails as Nix's ExprAttrs does: "… while evaluating the `__overrides` attribute", no position | mlnix's parser lowers `__overrides` to a `//`, so the frame is the update's right operand, at the set | eval-fail-set-override | **closed** (pass 22): the update is marked nix.overrides and forced as the attribute |
| B38 | builtins.lessThan of two lists says "… while comparing two list elements" for each level of list it went down, as Nix's CompareValues | the comparison's Left (CmpOps.mlir) carries the two values and no depth | eval-fail-lessThan-3 | **closed** (pass 22): the Left's code counts the levels |
| B39 | a NUL byte in a string literal fails as Nix's lexer fails it (forceNoNullByte): "input string '...' cannot be represented as Nix string because it contains null bytes", the piece shown (a `"..."` piece unescaped, an indented one as written) with each NUL as U+2400 | mlnix said "input string contains NUL byte" | eval-fail-string-nul-1, -2 | **closed** (pass 15): LexScan.mlir hands the piece's span over with the error, Parser.cpp's lexError words it |
| B40 | a failed download says Nix's words ("unable to download '...': HTTP error 404", then the response body) and nothing else | mlnix says "HTTP error (curl exit code 56)", and curl's own line ("curl: (56) ...") reaches stderr | probe 12 of scratch gaps/probes-p15.txt, which reached example.com from both sides: Nix and mlnix both take a URL's query into the name ('?' and '=' are store path characters), so the name was valid and both fetched | **closed** (pass 62) for fetchurl, builtins.fetchurl and `<nix/fetchurl.nix>`: nixstore::download says filetransfer.cc's words (an HTTP status and its body, or libcurl's words, the code and curl's message), retries as Nix does (five attempts, warnings, random delays), and curl's own line never reaches stderr.  Local servers only on Kali (scratch gaps/p49/fetch-errors.sh: a 404 with a body and without, a 503, an empty reply, a partial body, a reset, a refused port, a missing file:// path): 10/11 the same as Nix 2.35.4 (retry delays and curl's "after N ms" masked), 1/11 before; probe 12 the same (p15 51/52).  Left: fetchTarball's failure, which Nix reports through libarchive and its git cache ("Failed to open archive (Source threw exception: ...)") |
| B41 | a store path refused by its name says Nix's StorePath words: "path '<hash>-<name>' is not a valid store path: name '...' contains illegal character '~'" (builtins.path, toFile, path interpolation) | mlnix checked the name before it made the path and said the reason alone | probes 7, 8, 12 of scratch gaps/probes-p16.txt against Nix 2.35.4 | **closed** (pass 16): makeStorePath makes the path first and checkName prefixes the reason with it |
| B42 | builtins.path and filterSource add a symlink's target, as Nix's addPath (`path.resolveSymlinks()`, SymlinkResolution::Full; path interpolation keeps the link, Ancestors) | mlnix added the link itself: another store path for `builtins.path { path = ./link; }`, and a dangling link stored where Nix says "path '.../nowhere' does not exist" | probes 1-3, 6, 13, 14, 19 of probes-p16 (a fixture /tmp/p16b made the same on the Mac and in nixref: a directory, a file, links to each, a dangling link, a link to a link) | **closed** (pass 16): the target followed (followLinks) before the walk; the filter sees the target's paths, the name stays the link's |
| B43 | a builtin's path argument is taken as Nix's EvalState::realisePath takes it (import, scopedImport, readFile, readDir, readFileType, hashFile, pathExists): coerced "while realising the context of a path", any error realising its context framed "while realising the context of path '...'" | mlnix coerced each under its own "while evaluating the first argument passed to builtins.X" (Nix 2.35.4 has none of those), realised the context unframed, and pathExists answered false when the context could not be realised, where Nix throws (it catches a restricted path alone) | probes 93, 128, 129, 137 of the 145; probe 5 and 20-38 of probes-p16 | **closed** on the Mac (pass 16): one `EvalState::realisedPath` for the seven; probes 20-38 the same as Nix 2.35.4 on Kali, live (pass 63: probes-p16 38/38) |
| B44 | an error's position where Nix uses an operand's own: Nix's Expr::getPos() (a literal, a `let` and an empty list have none, a variable its use, a list its first element's) for `!` and each side of `//`, the dynamic key of a select (getName), the `with` keyword for a with's scope, and the parser's recorded place of each part of `+` and of a string (the operand's first token, the `${`) | mlnix's ops carry one position, and an operand is an SSA value whose position is its definition's: `//`'s frames are at the operator, a with's at its scope expression, an interpolation's at the interpolated expression or where its variable was bound | eval-fail-bad-string-interpolation-1, -3, -4, -nested-list-items, -using-set-as-attr-name; probes 116, 117, 118, 119 of the 145 | **partly closed** (pass 18): concat_strings and interpolate carry `part_pos` (`+`'s operand's first token, an antiquotation's `${`), select and has_attr `dyn_pos` (a computed key's use), set by the parser and read on the error paths: the 5 tests and probes 118, 119.  Left: each side of `//` at its own getPos() (probe 116), a with's scope at the `with` keyword (probe 117); **closed** (pass 29): nix.update carries `lhs_pos`/`rhs_pos`, nix.with_var `with_pos` (probes 116, 117) |
| B45 | the rest of pass 16's probe differences that are one argument away from Nix | listToAttrs' name forced at the call (Nix: at the `name` attribute); toJSON of a function with no position (Nix: the function's, determinePos); scopedImport forced its scope before its path; unsafeDiscardStringContext and unsafeDiscardOutputDependency coerced with no context; addDrvOutputDependencies forced a string where Nix coerces; `!` of a literal at the literal's position (Nix's ExprInt has none) | eval-fail-listToAttrs-4; probes 55, 100, 114, 130, 140, 141 of the 145 | **closed** (pass 17) |
| B46 | "Did you mean ...?" after an error, as Nix's Suggestions (Levenshtein distance at most 2, at most 5, by distance then name) for a missing attribute of a select and an unexpected argument | mlnix makes no suggestions | eval-fail-undeclared-arg, -undeclared-arg-import; probes 105, 106 | **closed** (pass 21): lowered/nixeval/Suggest.mlir (distances, order, the line), ErrorText.mlir's record kind 6; the two tests and eval-fail-remove exact, probes 105, 106 and p19b's 7 identical |
| B47 | the deprecated hash format "base32" warns, as Nix's parseHashFormatOpt: `warning: "base32" is a deprecated alias for hash format "nix32".` | mlnix accepts it silently | eval-okay-convertHash (108 warnings) | **closed** (pass 23) |
| B48 | `or` used as an identifier in an application warns, as Nix 2.35.4's parser (the expression shown parenthesized, a link to the pull request) | mlnix's parser accepts it silently | eval-okay-deprecate-cursed-or | **closed** (pass 38): a cursed `or` (`f or`) as an application's argument, a list's element or a select's default warns as Nix's warnIfCursedOr (an application's head does not: resetCursedOr), worded by TextParts.mlir's nixfe_ts_cursed (getSnippetUpTo's line joining); the `or` variable at its select's position, as Nix's.  Not U5's decision: the hand-written parser stays and is held to bison's behaviour |
| B49 | a syntax error's expected tokens are bison's for that state | mlnix's hand-written parser lists other tokens in 4 cases | parse-fail-undef-var-2, -unexpected-ellipsis, -unexpected-float, -unexpected-int | **closed** (pass 38): bison's lists after a set's or a let's bindings (`'inherit'`, `'inherit' or '}'`, `'in' or 'inherit'`), an attrpath (`'.' or '='`), in formals (`'}' or ','`, `identifier or '...' or '}'`, `':' or '@'`), in an indented string's and a path's parts; `{ x }` is always formals; a byte the grammar does not use is `invalid token`; `./a//b` is a syntax error placed as Nix's lexer places its PATH_END.  The 4 tests exact, probes-parse 30/30 (10 before), probes-p38lex 216/219 |
| B50 | fromJSON's syntax errors in nlohmann's words (the token last read, its column, "while parsing object key") | JsonRead.mlir's codes map to fewer messages | probes 57, 59 of the 145; probes-p28json.txt (28 of nlohmann's messages: the context — value, object key, object separator, array —, the token — "unexpected end of input", "unexpected number literal", "unexpected ']'", "invalid literal", "invalid string: ...", "invalid number: ..." —, the "expected ..." clause, "last read: '...'" with control bytes as <U+000A>, line and column, "column 0" after a newline) | **closed** (pass 35): the words are nlohmann's own lexer and parser re-reading the text on the error path (lowered/nixeval/JsonError.mlir), and the reader refuses what nlohmann refuses, which it had accepted (`1.`, `-`, `01`, `1e`, a surrogate half alone, an ill-formed UTF-8 byte), and takes what it takes, which it had refused (a UTF-8 BOM).  probes-p28json 30/30 against Nix 2.35.4 with and without `--show-trace` (4 before); the 145 probes 144/145 (142); 211 texts against nlohmann 3.12 211/211 (22), and against Nix 2.35.4 itself 211/211 |
| B55 | fromTOML's syntax errors as toml11 4 words them (Nix 2.35.4): a title ("[error] toml::parse_key: ..."), the excerpt of one or more locations with carets ("^-- expected =", "^^^-- but value already exists"), hints ("Hint: invalid: _42, 1__000, 0123") | mlnix's TomlScan words are toml11 3's ("expected a value (line 1)") | probes-p28toml.txt: 25 expressions, none the same (pass 28) | **closed** (pass 48, re-measured at pass 49 on the D3M-merged master): lowered/nixeval/TomlError.mlir is toml11 4.4.0's grammar (syntax::'s combinators as a node table), its parse functions with their error list, and format_error, run on the error path alone; p28toml 25/25 (0), p36toml's 384 refusals 544/544 with the words, p48toml 88/88, p40prim 11,942/11,942 (6); toml-err-check (toml11 4.4.0 built with GCC's libstdc++, as Nix links it) finds 0 mismatches in 200,000 random documents and in toml-test's files mutated (pass 49's counts) |
| B59 | fromTOML takes and refuses what Nix 2.35.4's toml11 4 (TOML 1.0.0) takes and refuses | toml-test 1.5.0's TOML 1.0.0 files against a toml11 4.4.0 oracle (scratch b55/toml-oracle.cpp: Nix's fromTOML.cc parse and visit): 56 of the 371 invalid files were values in mlnix (control characters, DEL and lone CRs in comments and strings; ill-formed UTF-8; escapes of surrogates or past U+10FFFF; `03.14`, `.5`, `1.`, `1.e2`, `1e_2`, `1_e2`; a multi-line string as a key; a [header] over a table dotted keys made, dotted keys into a table a header made or implied) | the classes (both values, both errors, mlnix takes, mlnix refuses) over the 553 files; the 160 values compared as builtins.toJSON writes them | **closed** (pass 36): 0 taken, 0 refused, on the Mac and against Nix 2.35.4 itself (544 files, gaps/orb-p36); values 159/160, the one left is toJSON's printing of 5e+22 (B60), not the parse |
| B56 | the command line takes its argument forms as nix-instantiate does: `-E` with an expression that begins with '-' is an unrecognised flag to Nix ("error: unrecognised flag '-\"a\"'" and the usage hint), `<x>` file arguments (a corepkg among them), a directory, stdin | mlnix evaluates `-"a"`; `<nix/fetchurl.nix>` failed until pass 28 | probe 113 of the 145; a probe set of argument forms | **partly closed** (pass 34): an argument that begins with '-' is a flag, even after -E (Nix's: probe 113 the same), and a usage error points to the command's own --help (nix-instantiate's, nix-build's).  Left: a probe set of the other forms; **closed** (pass 66): 72 argument forms on Kali, 72/72 the same as Nix 2.35.4 (scratch gaps/p49/cli-forms.sh) |
| B51 | probe references survive the scratch directory | Nix 2.35.4's outputs for the 145 probes, probes-p7, probes-p15 and probes-p16 (saved by OrbStack sessions, compared on the Mac since pass 15) live in scratch, which prunes after 24 h idle | the files' home | **closed** (pass 17): one archive in the workspace skill's assets (probe-refs-nix-2.35.4.tgz, 1,255 files: the lists, the p16 fixture and every saved ref/) |
| B52 | an error thrown through selects costs what Nix's frames cost, not a rethrow per select | B26's frame is Nix's catch-and-rethrow per ExprSelect; on macOS each rethrow is a fresh two-phase raise: about 19,500 instructions a select (scratch gaps/select-ab.sh THROW: 2,000 tryEval failures through 20 selects, 4.06 -> 4.85 G, +19%; building the frames themselves ~25 M of that, measured by switching them off).  The plain path: +1.2% on a million nested selects (select-ab.sh HOT), the bench workloads unchanged | select-ab.sh, instr-ab.sh | open: B18b's design question (frames recorded by cleanups during one unwind instead of a catch per level) |
| B53 | kif-chase and its Lean certificates intern terms once | KifChase.cpp and KifLean.cpp each carried a copy of the same term table (~90 lines each: atoms, lists, values, ground, show) | C++ lines; mlnix-kif's outputs old vs new | **closed** (pass 19): lib/Dialect/KifTerms.h, shared; byte-identical outputs of 11 runs (scratch gaps/kif-ab.sh: the repo's chase, dump, Lean (1 and 5 per piece), NAF refusal, scenario, TPTP and taxonomy cases, and SUMO's Merge.kif as the ontology of the chase and the Lean run and as TPTP: 2,585,800 bytes) |
| B54 | the lambdas of `<nix/fetchurl.nix>` and the other corepkgs are shown as Nix shows them (`«lambda @ <nix/fetchurl.nix>:2:1»`) | mlnix names the embedded file `/__corepkgs__/fetchurl.nix` in positions and printed values | probe 15 of scratch gaps/probes-p19b.txt | **closed** (pass 32): a corepkg's origin is named `<nix/X>` (its path stays /__corepkgs__/X for imports); probes-p19b 34/34 |
| B57 | fromJSON's error costs about what reading the text costs | the words are nlohmann's state, which the reader keeps nowhere, so JsonError.mlir reads the whole text again, twice (once for the words' size, once to write them; the words can hold most of the text): a 43 MB text with an error at its end, 3.17 G instructions and 0.33 s before pass 35 (with the wrong words), 8.82 G and 0.59 s after | scratch gaps/p35/bench-bad.json: instructions and RSS against the reader alone | open: one read with a first room and a second only for long words (C++ in the bridge), or the model resumed at the fault's token from the reader's own state (lines counted in bulk, its stack of open containers) |
| B58 | every *-check.cc program's oracle is the reference, not the implementation it replaced | confix-check.cc's was the reader before JsonRead.mlir, copied: its 17 million cases certified that reader's leniency (B50) | each check's oracle named at its top | **closed** (pass 35): confix-check's oracle is nlohmann's sax_parse with Nix's JSONSax rules; the others are the C/C++ library for data structures and numbers (bodies, funnel, minmax, numbers, patricia, rows, vocab), TrikeShed's Kotlin specification (charseries) or std::regex (kursive: libc++'s on the Mac, where Nix on Linux links libstdc++'s) |
| B60 | builtins.toJSON (and `--json`, a structured-attrs derivation's __json) writes a float as Nix 2.35.4 does: nlohmann's dump, whose digits are grisu2's (not always the shortest: 5e22 is `4.9999999999999996e+22`, 1e23 `9.999999999999999e+22`) | lowered/nixstore/JsonFloat.mlir writes the shortest digits that read back (an snprintf "%.*e" and strtod per precision until one does): 540 of 80,919 short decimals m.0eK (m 1..999, K -40..40) and 459 of 99,999 random normal doubles differ from nlohmann 3.12's dump (scratch b60/short-dump.cpp, float-dump.cpp) | those lists' text against nlohmann's dump (compared as strings: awk compares number-looking fields as numbers and called every pair equal) | **closed** (pass 37): JsonFloat.mlir is grisu2 itself (compute_boundaries, the 79 cached powers, the rounded 64x64 product, digit generation, grisu2_round) before format_buffer's layout; the lists byte-identical to nlohmann's dump (80,919 decimals, 400,000 random doubles, 50,000 subnormal products), and confix-check holds it to nlohmann on 10 million random doubles and 639,639 decimals m e k; toJSON of 300,000 floats 15.1 -> 5.2 G instructions |
| B61 | every pure builtin answers as Nix 2.35.4 does on edge values (the value, or the error and its frames) | not measured as a whole before pass 40: the probe sets were each written for one error family.  probes-p40prim (scratch gaps/p40/gen.sh: each unary primop on 33 values, each binary one on 15 x 15, each ternary one on 6^3, then regex, hashes, versions, strings, numbers, sorting, printing; 11,942 expressions) against Nix 2.35.4: 126 differ (5 a value where Nix errs, 16 a different value or stderr with the same value, 105 the words) | that set's same count, by class (scratch gaps/batch-local.sh) | **closed** (pass 40) but for B62, B63 and B55: showType names a primop ("the built-in function 'add'", "the partially applied built-in function 'add'"), unsafeGetAttrPos of a «string» or «stdin» attribute is null, builtins.warn's text is indented and chomped as Nix's showErrorInfo does (an empty one prints an empty line), convertHash's unknown format is a usage error, the float multiplication's context, flakeRefToString's missing type, appendContext's errors at each attribute; 126 -> 26 |
| B62 | builtins.parseFlakeRef and flakeRefToString as Nix 2.35.4's (parseFlakeRefWithFragment: a flake id matches [a-zA-Z][a-zA-Z0-9_-]* with an optional /ref-or-rev, else a URL with a scheme, else an absolute path; each input scheme's own checks of its URL and attributes) | probes-p40flake (138 expressions, scratch gaps/p40/gen-flake.sh) against Nix 2.35.4: 67 differ, 52 of them a value where Nix errs (`a.b`, `_a`, `./a`, `a?b=c`, `a#b`, `x:y` are references to mlnix and errors to Nix; `github:a/b?x=1` takes an unknown parameter; flakeRefToString writes `{ type = "github"; }`), 12 other values (`https://h/a` is a tarball to Nix and a file to mlnix; `flake:a?ref=x` drops the ref) | that set's same count | **closed** (pass 46: 138/138; pass 44 flakeRefToString; pass 41 parseFlakeRef): parseFlakeRef is parseFlakeRefWithFragment with no base directory (FlakeRefOps.mlir: the flake-id form with its ref-or-rev, the indirect input's segments, rev and legal ref names (isLegalRefName's rules), a scheme ([a-zA-Z][a-zA-Z0-9+.-]*) and its input, github's query keys and duplicate rev/ref, an absolute path only, `#fragment` refused, Nix's words for each refusal); 67 -> 25 differ, the 25 flakeRefToString's: each scheme's inputFromAttrs (required and allowed attributes, the flake id, narHash's SRI, mercurial absent from Nix 2.35.4's build) and tarball/file URLs written without their `tarball+`/`file+` prefix; and one query (`%zz`, "invalid URI query").  The nix command now passes its working directory to cli.nix, which makes a path installable absolute there, as Nix's CLI gives the parser a base directory |
| B63 | an unforced lambda literal in a set prints as Nix prints it, «thunk» (Expr::maybeThunk makes a thunk of an ExprLambda) | mlnix makes a lambda literal's cell a Lambda at once, so a trace's printValueForTrace of `{ __toString = s: "ts"; }` shows «lambda __toString @ ...»: 15 of probes-p40prim (and 5 of probes-p43print: `--eval` prints such a lambda <CODE> in Nix, <LAMBDA> in mlnix) | those probes | **closed** (pass 45): a lambda reached lazily is a thunk whose force is its closure (the node table's Lambda entry); the bench workloads' instructions went down (toplevel 20.11 -> 19.71 G) |
| B64 | the operators and constructs answer as Nix 2.35.4 does on edge values | probes-p42ops (5,331 expressions, scratch gaps/p42/gen-ops.sh) against Nix 2.35.4: 104 differ (90 words, 14 values: the latter all the working directory or __nixPath) | that set's same count, by class | **closed** (pass 42): a dynamic attribute at its DynamicAttrDef pos, a list's getPos its first element's, the function types one in lessThan; 104 -> 31, the 31 the environment (24, 2) or B63 (5) |
| B65 | values print as Nix 2.35.4 prints them (lazy and strict --eval, --json, --xml / builtins.toXML) | probes-p43print (105 values x 4 flag sets) against Nix 2.35.4: --xml of a cyclic value crashed mlnix (a bus error: the walk had no call-depth limit), an error inside left the XML unclosed, a corepkg's position file was <nix/X> or «nix-internal»/X where Nix gives /X | that set's same count, per flag set | **closed** (pass 43): the walk takes Nix's call-depth level per value (max-call-depth, then the same error after the same 40,007 lines), the open elements are closed on an error, a corepkg's file is /X in data; xml 11 -> 1 (the working directory), the lazy 5 are B63 |
| B66 | a flake reference's tarball/file URL is written as Nix re-renders it (ParsedURL::to_string: the query decoded, sorted, re-encoded with unreserved and ":@/?" kept, an empty query dropped), and a fragment's malformed escape is the path step's percentDecode error | mlnix keeps the URL as written (`?b=c d`, `?b=%41`, `??`) and refuses `#%zz` as an unexpected fragment: 7 of probes-p46query (30) | that set's same count | **closed** (pass 47): p46query 30/30, and the new edge sets p47enc 14/14 and p47frag 17/17 |
| B67 | a directory walk names each entry as Nix's CanonPath does (the root's children `/x`) | probes-p43print, `--json` probe 33 (`/.`: toJSON copies the root into the store): mlnix's error names `//.file` (the first entry of the Mac's root it cannot read); Nix's names `/dev/full` (another machine's root, so another first entry; the doubled slash is mlnix's alone) | a walk of `/` that fails on its first entry, on both sides | **closed** (pass 61): NarFraming.mlir's path composer puts no separator after the root's own slash, and a source path with no component is named `source` (Nix's SourcePath::baseName), where mlnix's name was empty ("name must not be empty").  On Kali against Nix 2.35.4 (scratch gaps/p49/root-walk.sh: filterSource and builtins.path over `/`, filters that trace every path, keep nothing or keep /etc, --readonly-mode): stdout and stderr byte-identical 4/4, 0/4 before, the store path of the /etc walk the same.  Probe 33 itself stays machine-specific (each machine's own root) |
| B68 | a merge keeps the workloads' cost (README: mlnix is faster than Nix) | the D3M of 2026-12-02 measured on Kali (`MLNIX_DEFER=1`, three alternating rounds, the merged `2257008` against `a1dbd3a`): instructions +2.54% on nixos-toplevel (14.882 -> 15.260 G) and +2.00% on nixpkgs-73 (13.858 -> 14.135 G), outputs identical, not attributed to any of the 16 branches merged | instr-ab.sh of each merged branch's tip against `a1dbd3a`, then the commits of the one that costs | open (pass 49): the cost is gaps/loop's own parity passes (pass 49's table).  Pass 50 took back 0.6%: a source with no '\r' needs one memchr a line (pass 26 had made it two), and evalBool inlined into each operator (pass 11's helper cost about 20 instructions a condition) |
| B69 | mlnix is faster than Nix (README's benchmark headline, ×0.57-0.59 of Nix's time at `ed817cba8`, 30 October) | generation 12 (`52fc03245`, pass 51, live on Kali): mlnix demand min 3.92 s on nixos-toplevel (2.53 s at `ed817cba8`) and 3.80 s on nixpkgs-73 (2.14 s), Nix 2.35.4 4.01 s and 3.78 s (4.44 and 3.71 then); eager 4.39 and 4.27 s (2.89 and 2.50).  On the Mac (`MLNIX_DEFER=1`, minimum of 3): instructions +18.0% on nixos-toplevel (14.48 -> 17.08 G) and +35.1% on nixpkgs-73 (10.71 -> 14.47 G), wall +16% and +28%, outputs identical | the two workloads' instructions (Mac) and minimum wall time (Kali) along master's history from `ed817cba8` to the tip; then the commits of each step that costs | open (pass 51).  Pass 52: located at Nov 19's hollowing series (3042c94 +15.5%/+29.5%; e192f43, the ATerm writer, +13.4%/+26.7% alone); two causes fixed, a Text filled a byte at a time and a memmove call for every small drain: -7.8%/-14.0% against master, now +12.6%/+17.4% against `ed817cba8`.  Pass 53: the parser's types made once (-1.6%).  Pass 54: Linux's wall time was mostly not instructions: the confix scan allocated and freed 33 bytes a byte of the source per band a lazy parse met (glibc mmaps and munmaps such blocks): -29.7%/-25.4% wall on Kali.  Generation 13 (`5fb6591fe`, live): demand / Nix ×0.65 and ×0.69 by the median (×0.90 and ×0.97 at generation 12, ×0.59 and ×0.53 at `ed817cba8`) |
| B70 | the Nix package (default.nix) builds mlnix as kali-gen.sh does | pass 58: kali-gen.sh's builds link with ThinLTO across the C++ and the lowered modules (MLNIX_THINLTO=AUTO, on where clang matches the LLVM), default.nix passes `-DMLNIX_THINLTO=OFF` because that build has not been gated with it | `nix build` of default.nix with ThinLTO on, in nixref or Kali's Nix, then the language suite exact on both schedules with its binary | **closed** (pass 69) for x86_64-linux: default.nix leaves MLNIX_THINLTO at AUTO there (on: the stdenv's clang 23 is the modules' LLVM); built by Kali's Nix 2.35.4 in its sandbox, exact 488/488 both schedules, -6.71%/-6.04% instructions against the same package without it.  Other platforms keep OFF until a Nix build there is gated |
| B71 | the hollowed error paths read only their own buffers (TomlError.mlir, JsonError.mlir, FlakeRefOps.mlir: lowered from MLIR with no bounds checks of their own) | pass 57: one run in ~300 of probes-p36toml #37 died of SIGBUS (crash report: te_floc, a read at a region's first byte - 1).  Under Guard Malloc (each malloc at a page start, the page before it protected) every run of it died: te_take read the byte before a line that begins the text, arena[-1] (TomlError keeps its copy of the text at its arena's start), because te_at checked p < hi but not p >= 0 | the probe sets run under Guard Malloc (scratch gaps/p49/gm-sweep.sh) the same as without it; test/mlir/toml-error-guard.mlir (its own malloc puts every allocation after a PROT_NONE page) | **closed** (pass 57): te_at compares unsigned.  toml-error-guard.mlir dies of SIGBUS on the old module (3/3) and passes on the new; under Guard Malloc p36toml 544/544, p48toml 88/88, p35json 211/211, p28json 30/30, p40flake 138/138, p46query 30/30, p47enc 14/14, p47frag 17/17 |
| B72 | a GC keeps what Nix 2.35.4's keeps from the same roots: its defaults gc-keep-derivations (a live path's deriver is live) and not gc-keep-outputs (a rooted derivation keeps no output) | pass 67: collectGarbage took the roots' closure with includeOutputs and no derivers, the opposite of Nix's defaults: on Kali (scratch gaps/p49/gc-keep.sh, two derivations, one output rooted, one .drv rooted) Nix keeps A.drv, A.out, B.drv and calls B.out dead; mlnix called A.drv dead and kept B.out | gc-keep.sh, each side's `--gc --print-dead` | **closed** (pass 67): computeFSClosure takes includeDerivers (StoreGraph.mlir's closure walk pushes a path's valid deriver, nixstore_walk_next 4), and the GC's live set is the roots' closure with derivers and without outputs, as Nix's markAlive; 4/4 the same as Nix |
| B73 | nix-hash and `nix hash path|file` hash as Nix's: nix-hash's default algorithm MD5 (`nix hash`'s SHA-256, SRI), the fold of a long digest to 20 bytes, the last format flag winning, --to-* rewriting with --type, a dangling symlink hashed as a NAR symlink; usage errors and --version in each command's words | pass 70, Kali against Nix 2.35.4 (scratch gaps/p49/hash-forms.sh, 53 argument lists): 22/50 at the start: mlnix hashed with SHA-256 where nix-hash means MD5 (every default hash wrong), ignored the fold flag, took --nix32 (Nix refuses it), took an unknown flag as a file, said other words for missing files, --type nope and blake3; hash-new.sh (`nix hash`, 12): 4/12, plain base16 where Nix prints SRI | hash-forms.sh, hash-new.sh, version-forms.sh | **closed** (pass 70): 51/53 (left: --help, which Nix answers with man, and --version's "(mlnix)", by design), `nix hash` 11/12 (the --help hint names `nix`'s path), version-forms.sh 10/10 |
| B74 | `nix-store --delete` deletes only what Nix's would: a path no root keeps (Nix's gcDeleteSpecific), refused otherwise with Nix's words and report | pass 71, Kali against Nix 2.35.4 (scratch gaps/p49/store-forms.sh): mlnix's --delete removed a GC-rooted path (Nix: "Cannot delete path ... since it is still alive", rc 1); it checked referrers only, printed none of Nix's progress lines or its "N store paths deleted, X freed", and a derivation went without its outputs | store-forms.sh's delete forms (a rooted path, a referenced one, an output, a derivation with an output left, all named together, an invalid path, a path outside the store) | **closed** (pass 71): --delete is the GC restricted to the named paths: the roots' closure is live, each path goes with its referrers and a derivation with its outputs, all named and none live, or the command fails with Nix's message; the report as the GC's (after an error too) |
| B75 | mlnix builds into a chroot store (`--store ROOT`), as Nix does by building in a sandbox whose /nix/store is ROOT's | pass 71: `nix-store --store ROOT -r DRV` builds with Nix; mlnix refuses ("the store directory '/nix/store' is not physically accessible (chroot store ...)"): 7 of store-forms.sh's 37 forms (the queries of a built output, realise) differ for that alone | store-forms.sh with the build done on both sides | **closed** for Linux (pass 75): the builder enters a user and mount namespace with the chroot store bound at the logical directory; store-forms 37/37; macOS keeps the refusal (no mount namespaces) |
| B76 | `nix eval` (the new CLI, lib/Corepkgs/cli.nix) as Nix 2.35.4's: its printer, -f/--file, --apply, options before the command, pure --expr, and its usage errors | pass 72, Kali against Nix 2.35.4 with nix-command and flakes on (scratch gaps/p49/neweval-forms.sh, 50 forms): 24/50.  `-f`, `--apply` and `--extra-experimental-features` were refused ("unsupported option"), an option before the command was taken for the command, `path:./rel` was not resolved, the printer was nix-instantiate's (<LAMBDA>, a derivation as its attributes, a nested throw fatal where Nix prints «error: ...»), `--expr` ran impure, every error carried cli.nix's own frames | neweval-forms.sh | **closed** (pass 72): 54/59 (forms added for pure mode); left: --version's "(mlnix)" by design and B77's four |
| B77 | pure evaluation forbids what Nix's forbids: an absolute path outside the store read, imported or tested (`access to absolute path '...' is forbidden in pure evaluation mode`) | pass 72: under `nix eval --expr` (pure, as Nix's) mlnix reads /etc/hostname, imports ./f.nix, answers pathExists /etc true; Nix refuses the first two and answers false | neweval-forms.sh's pure forms (4) | **closed** (pass 73): realisePath refuses outside Nix's allowed set (corepkgs; a realised context's closure); pathExists false; neweval-forms 58/59 |
| B78 | `nix derivation show` prints Nix 2.35.4's derivation JSON (version 4) for the forms Nix takes (several paths, -r, an output by its deriver, an installable), with Nix's errors | pass 74, Kali against Nix 2.35.4 (scratch gaps/p49/drvshow-forms.sh, 8 derivations: input-addressed, multiple outputs with a source and a derivation input, fixed flat and recursive, structured attributes, passAsFile, every env value kind, an output dependency): 0/8.  mlnix printed the pre-2.33 format (paths as keys at the top, inputDrvs/inputSrcs, outputs with hashAlgo "r:sha256" and a hex hash, no version); it took no -r, no output path, no installable | drvshow-forms.sh | **closed** (pass 74): 8/8 byte-identical, the argument forms 6/7 (the seventh needs mlnix to build into a chroot store: B75; on a store mlnix can build into the output form equals the .drv form) |
| B79 | building reports as Nix 2.35.4's: what will be built (printMissing), each failure as "Cannot build ... Reason ... Output paths" with each dependent that failed by it, nix-build's status 100, the nix command's log tail; nix-build's and the nix command's links and output | pass 76, Kali against Nix 2.35.4 (scratch gaps/p49/build-forms.sh, 29 forms of nix-build, nix-store -r and nix build: plain, with an input, multiple outputs, -o, --no-out-link, --dry-run, a builder that fails, one with no output, a failing input, 25+ log lines, mixed stdout/stderr): 3/19 of the first 19.  mlnix listed nothing before building, said "builder for ... failed with exit code N", exited 1, linked a chroot store's results to its physical paths, printed `nix build`'s paths, named its links result-2 (Nix: result-1) and built a multi-output derivation's out alone | build-forms.sh | **closed** (pass 76): 28/29; the 29th is the order Nix builds two failing inputs of one derivation in (by its goal addresses, not by their names or paths: measured, so not reproducible by rule) |
| B80 | the nix command's store commands as Nix 2.35.4's: `nix store` and its sub-commands (path-info, ls, cat, dump-path, path-from-hash-part, info, verify, delete, gc, add, add-file, add-path, diff-closures), `nix path-info` (-r, -s, -S, -h, --json) and `nix log` (the build log, which mlnix now keeps where Nix keeps it) | pass 77, Kali against Nix 2.35.4 (scratch gaps/p49/nstore-forms.sh, 40 forms on chroot stores holding the same paths): every form refused ("no operation specified": cli.nix handed `nix store X` to nix-store), `nix path-info` and `nix log` "not a recognised command"; mlnix kept no build log at all | nstore-forms.sh | **closed** (pass 77): 40/40 |
| B81 | the programs and sub-commands left: nix-prefetch-url, nix-collect-garbage, `nix why-depends`, `nix flake metadata` and `nix flake show` (a flake in a local directory) as Nix 2.35.4's | pass 78, Kali against Nix 2.35.4 (scratch gaps/p49/misc-forms.sh: 39 forms on chroot stores holding the same paths, file:// URLs only): nix-prefetch-url and nix-collect-garbage ran mlnix's usage, why-depends and flake metadata/show were "not a recognised command" | misc-forms.sh | **closed** (pass 78): 39/39 but nix-prefetch-url --version's "(mlnix)", as every program's (B57) |
| B82 | `nix profile` as Nix 2.35.4's: a version is a store path (`profile`: Nix's buildProfile tree of links and manifest.json, referring to its packages) rooted by PROFILE-N-link, so a GC keeps what a profile holds; add (names, --priority, conflicts in Nix's words), list (--json), remove (names, store paths, --regex, --all), upgrade, history, diff-closures, rollback (--to, --dry-run), wipe-history (--older-than, --dry-run) | pass 79, Kali against Nix 2.35.4 (scratch gaps/p49/profile-forms.sh: each side in its own user and mount namespace with its own store at /nix, scratch HOME and profiles; 33 forms): 3/33 at 44c8b88 — mlnix wrote a profile as a plain directory of links outside the store, no GC root, so `nix-store --gc` deleted every installed package (the profile's links dangled); history, diff-closures, rollback, wipe-history and upgrade "not supported"; the manifest kept the installable's text, not its flake attribute and locked URL | profile-forms.sh | **closed** (pass 79): 33/33 |
| B83 | `nix shell` / `nix env shell` and `nix run` as Nix 2.35.4's: PATH, outputs, apps, arguments and the environment flags | pass 80, Kali against Nix 2.35.4 (scratch gaps/p49/shell-forms.sh, each side in its own namespace with its own /nix; 56 forms): 2/56 at b82867f — `nix shell` and `nix env` were "not a recognised command"; `nix run` ignored apps (type "app", program), its arguments, and refused -i/-k/-u/-s; an installable's `^OUTPUTS` was read as part of the attribute name; a plain flake installable built every output where Nix builds `out` (or meta.outputsToInstall); a directory without flake.nix was not searched up; an empty argument ended a child's argv (nixstore_ts_argv took an empty Text's null pointer for the end) | shell-forms.sh | **closed** (pass 80): 56/56 |
| B84 | `import` of a store derivation gives its outputs as Nix 2.35.4's derivationToValue does (imported-drv-to-derivation.nix) | pass 81, Kali against Nix 2.35.4 (scratch gaps/p49/import-drv.sh: 13 forms on twin chroot stores, nothing built): 1/13 at a475883 — mlnix parsed the .drv's ATerm as a Nix expression ("syntax error, unexpected ','"); found by pass 80's `nix run` of an app whose program has a derivation's context | import-drv.sh, test/mlir/flake.mlir IMPORTDRV | **closed** (pass 81): 13/13 |
| B85 | `nix nar` (pack, dump-path, cat, ls with -l -R -d --json) as Nix 2.35.4's | pass 82, Kali against Nix 2.35.4 (scratch gaps/p49/nar-forms.sh: 47 forms, no store): 0/47 at fea137e, `nix nar` was "not a recognised command"; found by listing Nix's commands against cli.nix's dispatch (pass 80's method) | nar-forms.sh, test/mlir/nix-nar.mlir | **closed** (pass 82): 47/47 |
| B86 | `nix copy` between local stores as Nix 2.35.4's: closures references first, its lines, -o, --no-recursive, its errors; a path is registered only with its references valid | pass 83, Kali against Nix 2.35.4 (scratch gaps/p49/copy-forms.sh: 15 forms, each side with its own pair of chroot stores, the destination's valid paths and files compared): 0/15 at 77e2d30, `nix copy` was "not a recognised command"; and storeImportNar registered a path whose references were missing, and `nix-store -q -R` of an invalid path answered it as its own closure | copy-forms.sh, test/mlir/nix-copy.mlir | **closed** (pass 83): 14/15; the one left: after refusing a path, Nix leaves its restored files and a .lock unregistered in the destination's store directory, mlnix checks first and writes nothing (kept: no store query sees them) |
| B87 | `nix edit` as Nix 2.35.4's: meta.position, $EDITOR (+LINE for emacs/nano/vim/kak), pure evaluation's refusal, its errors | pass 84, Kali against Nix 2.35.4 (scratch gaps/p49/edit-forms.sh: 25 forms, EDITOR a script that prints its arguments; evaluation only): 0/25 at dc9c9d9, `nix edit` was "not a recognised command" | edit-forms.sh, test/mlir/nix-edit.mlir | **closed** (pass 84): 25/25 |
| B88 | `nix registry` (add, remove, list, resolve, --registry FILE) as Nix 2.35.4's, and indirect flake references resolved through the user registry | pass 85, Kali against Nix 2.35.4 (scratch gaps/p49/registry-forms.sh: 22 forms, each side its own HOME and XDG_CONFIG_HOME, the global registry off by `flake-registry =`; the registry file's text compared too): 0/20 at dd19333 (the set then had 20 forms), `nix registry` was "not a recognised command" and `mine#attr` resolved only the built-in defaults | registry-forms.sh, test/mlir/nix-registry.mlir | **closed** (pass 85); `nix registry pin` left (it locks a flake: needs fetchTree's locking for every input type) |
| B89 | `nix search` as Nix 2.35.4's: the walk (packages, legacyPackages with recurseForDerivations, an attribute path, -f/--expr), POSIX extended case-insensitive regexes and -e, Nix's highlighting, --json, the "evaluating" lines; and `mlnix eval --apply` whose function keeps its argument | pass 86, Kali against Nix 2.35.4 (scratch gaps/p49/search-forms.sh: 26 forms; evaluation only): 0/26 at 069fb25, `nix search` was "not a recognised command"; the --apply bug (found by search's -f path: `--apply 'v: { s = v.a; }'` read v from the result being built, infinite recursion or a wrong attribute) is in HEAD's tools/mlnix.cpp | search-forms.sh, test/mlir/nix-search.mlir | **closed** (pass 86): 25/26; left: an invalid regex's message is boost's in Nix ("Unmatched marking parenthesis ( or \\(. ..."), mlnix's says "invalid regular expression" (kept: each engine words its own) |
| B90 | `nix key` (generate-secret, convert-secret-to-public) as Nix 2.35.4's, on Ed25519 signing in MLIR (TweetNaCl's crypto_sign, detached, and sk_to_pk beside the verification) | pass 87, Kali against Nix 2.35.4 (scratch gaps/p49/key-forms.sh: 22 forms; the conversion of fixed keys, RFC 8032's test keys as libsodium secret keys and broken ones, byte for byte; generated keys by shape and by each side's key converting identically on the other; the errors); RFC 8032 tests 1 and 2 (public keys, test 2's signature) and a cryptoVerify round trip (scratch gaps/p49/ed-sign-check.sh): 0/22 at 6a8bf1f, `nix key` was "not a recognised command" and mlnix could not sign | key-forms.sh, ed-sign-check.sh, test/mlir/nix-key.mlir | **closed** (pass 87): 22/22, the RFC vectors exact; `nix store sign` left (it needs signatures kept in the store's path info) |
| B91 | `nix flake` info, prefetch, archive, check, init, new and lock as Nix 2.35.4's (for flakes without inputs), `nix flake` alone and unknown sub-commands; flake metadata's Locked URL escaped as Nix's (`/` kept) | pass 88, Kali against Nix 2.35.4 (scratch gaps/p49/flake-forms.sh: 23 forms, each in a fresh copy of the fixtures, each side on its own chroot store; stdout, stderr, status and the files the form leaves compared): 0/22 at 0fe9782 (the set then had 22 forms) | flake-forms.sh, test/mlir/nix-flake-init.mlir | **partly closed** (pass 88): 16/23; left: the 7 forms of a flake with inputs (`nix flake lock`/`update`, `metadata`, `show`, `archive` and `nix eval` of a flake with a path input write flake.lock and print "warning: creating lock file ... • Added input" as Nix does: lock-file creation is not done yet), `nix flake clone`, `prefetch-inputs`, a failed check build's report |
| B92 | flake.lock as Nix 2.35.4's lockFlake writes it for local flakes: inputs locked (nested, flake = false, follows, overrides), the lock's JSON (node names and edges as toJSON's dumpNode, nlohmann's indentation), the "creating" / "updating lock file" warnings with LockFile::diff's Added / Removed / Updated inputs, `nix flake lock`, `nix flake update [INPUT...] --flake`, --no-write-lock-file; flake metadata's Inputs tree, archive's inputs, every command's local installable locked first | pass 89, Kali against Nix 2.35.4 (scratch gaps/p49/flake-forms.sh rewritten: 29 forms, the fixtures at the same absolute path for both sides so the lock files compare byte for byte): 17/29 at 96ecd2b (every form on a flake with inputs failed: no lock file was written) | flake-forms.sh, test/mlir/flake-lock.mlir | **closed** (pass 89): 29/29 |
| B93 | `nix registry pin`, `nix flake prefetch-inputs`, `nix flake clone` (a path flake), `nix fmt` / `nix formatter run` as Nix 2.35.4's; a builder's umask 0022 as Nix's | pass 90, Kali against Nix 2.35.4 (scratch gaps/p49/misc2-forms.sh: 14 forms, each in a fresh copy of the fixtures and a fresh HOME, the files left compared; a formatter built from a static busybox the flake carries): 0/14 at dd6decc | misc2-forms.sh | **closed** (pass 90): 14/14 |
| B94 | store path signatures as Nix 2.35.4's: `nix store sign -k KEY [-r]`, `nix store verify` with --sigs-needed, --trusted-public-keys, --no-trust, --no-contents (an ultimate or content-addressed path trusted as Nix's), `nix store copy-sigs -s STORE`, `nix path-info --sigs` and --json's signatures and ultimate; signatures kept in a path's info (sig: lines; ultimate: 1 for a path built here) and carried by substitution (a narinfo's Sig: lines) and `nix copy` | pass 91, Kali against Nix 2.35.4 (scratch gaps/p49/sigs-forms.sh: 19 forms, each on fresh chroot stores holding two added files and two built derivations; keys made by Nix): 4/19 at 4ad9383 | sigs-forms.sh | **closed** (pass 91): 19/19 |
| B95 | `nix-env`: the queries (-q/-qa with -f, -A, -P, selectors with Nix's "maybe you meant", --description, --system, --out-path, --drv-path, --no-name, -s, -c, --json, --meta, --xml, --system-filter, --arg/--argstr), --list-generations, --rollback, --switch-generation, --delete-generations (old, Nd, +N, numbers, --dry-run), --switch-profile and their usage errors, as Nix 2.35.4's, with its HOME effects (~/.nix-defexpr, ~/.nix-profile); installing, uninstalling, upgrading, --set-flag and --set (pass 93) | pass 92, Kali against Nix 2.35.4 (scratch gaps/p49/env-forms.sh: 51 forms, each on its own chroot store with a fresh HOME, the files left under HOME and the work directory compared; a fixture profile of three versions): 0/51 at 38d7aec (mlnix did not answer to the name) | env-forms.sh, env2-forms.sh | **closed** (pass 93): env-forms 51/51, env2-forms 25/25 (0/25 at 8ca1517: a user environment as Nix's buildenv.nix builds it, each version's links and manifest compared) |
| B96 | `nix print-dev-env` (its shell code and --json) and `nix develop` (-c, --phase and the phase flags, the environment flags, interactive) as Nix 2.35.4's: the derivation's environment as getDerivationEnvironment makes it (get-env.sh, Nix's own, the builder's one argument; reference checks and outputChecks dropped; NAME-env with its outputs deferred), built, and makeRcScript's code made of it (the outputs at ./outputs, structured attributes' .attrs files in a temporary directory); devShells.SYSTEM before packages | pass 94, Kali against Nix 2.35.4 (scratch gaps/p49/dev-forms.sh: 25 forms, each side in its own namespace store at /nix and a clean environment; the fixture flake's builder a static bash) | dev-forms.sh | **closed** (pass 94): 25/25 (0/25 at 7892314) |
| B97 | a builder's environment as Nix 2.35.4's DesugaredEnv makes it: passAsFile (each named variable in a file .attr-<nix32 SHA-256 of its name> in the build directory, NAMEPath its place, the variable itself gone) and exportReferencesGraph (each NAME a file in the build directory: the validity registration of the closure of its path, a derivation's outputs' closures with it; an odd token count, a bad file name and a path outside the input closure refused in Nix's words) | pass 95, Kali against Nix 2.35.4 (scratch gaps/p49/benv-forms.sh: 10 forms, each side in its own namespace store at /nix, a clean environment, a static bash and busybox as the builder) | benv-forms.sh | **partly closed** (pass 95): 9/10 (0/10 at 0ebd9e0); left: B97b |
| B97b | with structured attributes, exportReferencesGraph's closures are in .attrs.json (each NAME an array of {closureSize, narHash, narSize, references, path, valid}, Nix's pathInfoToJSON) | pass 95 (benv-forms' `sa` form: .attrs.json lacks the arrays) | benv-forms.sh | **closed** (pass 97): the lowered writer's graph mode reads the member (a non-object warned and ignored, a value neither a string nor an array refused in Nix's words), and the bridge splices the arrays into the root object's text before the writer sorts and rewrites it; 15/16 forms.  The one left: Nix warns on every parse of the .drv (3 warnings for one nix-build) where mlnix warns once, at the build's parse; both warn and ignore the member |
| B98 | the legacy `nix-shell` as Nix 2.35.4's (nix-build.cc's isNixShell half: shell.nix before default.nix, inNixShell, -p, --run/--command, --pure/--keep, the rc script, NIX_BUILD_SHELL or <nixpkgs>'s bashInteractive, passAsFile and structured attributes in the shell, the #! nix-shell interpreter) | pass 95's gap analysis: mlnix has no nix-shell at all (the program name falls through to the usage) | nixshell-forms.sh (28 forms, written; Nix's outputs taken with SHOW=1) | **closed** (pass 96): 28/28 (0/28 at ff61a12) |
| B99 | `nix-hash` and `nix hash path|file` as Nix 2.35.4's, written in Nix (cli.nix's nixHash; the C++ cmdHash gone), and `nix hash`'s dispatch: no sub-command (Nix's sub-command list), an unknown word and an unknown flag answered in Nix's words, the usage hint naming the program invoked; `mlnix hash` is the nix CLI's | pass 97, Kali against Nix 2.35.4: hash-forms 52/53, hash-new 12/13 (`nix hash path --nix32`'s hint said nix-hash) | hash-forms.sh, hash-new.sh | **closed** (pass 97): hash-forms 57/58 (the one left: --version's "(mlnix)", by design), hash-new 14/14 |
| B100 | `nix hash convert` and `nix hash to-base16|to-base32|to-base64|to-sri` as Nix 2.35.4's (CmdHashConvert: --from, --to, --hash-algo; CmdToBase's deprecation warning) | pass 97: Nix's own `nix hash` lists 7 sub-commands; mlnix answers "not a recognised command" to these 5 | hash-new.sh, extended | **closed** (pass 98): cli.nix's hashConvert and hashToBase, from Nix's CmdHashConvert, CmdToBase and Hash::parseAnyReturningFormat (the type from the prefix or the flag, SRI after '-', else the encoding the length names), with its errors, --from's format check and base32's warning; hash-new 61/61 (14/14 at 18f5f92) |
| B101 | `nix hash path --mode flat|nar|git` as Nix 2.35.4's (CmdHashBase's --mode), and `--flat` only where Nix has it (the legacy nix-hash) | pass 98: mlnix accepted `--flat` under `nix hash path|file` (Nix: unrecognised flag) and answered `--mode` with "unrecognised flag" | hash-new.sh | **closed** (pass 99): flat and nar set the ingestion mode, git is the disabled experimental feature's error, an unknown method and a missing argument in Nix's words; --mode outside path and --flat outside nix-hash are "unrecognised flag"; hash-new 72/72 |
| B102 | `nix repl` as Nix 2.35.4's piped REPL (the value printer of libexpr/print.cc, :?, :t, :p, :a, :l, :ll, :r, :te, :q, multi-line input, -f/--expr) | pass 99: `nix repl` was not a command (the next of Nix's src/nix commands a probe can measure offline) | repl-corpus.sh (97 piped sessions: stdout, stderr and exit code) against Nix 2.35.4 on Kali | **closed** (pass 100): 87/97; the 10 differences are recorded limits (2 error line numbers, :b :i :doc :log :e, 2 «repeated», 1 :ll order) |
| B103 | `nix config show [NAME]` as Nix 2.35.4's (CmdConfigShow), reading Nix's config sources (the system nix.conf, the XDG/user files in Nix's order, NIX_CONFIG, `include`/`!include`, `extra-nix-path`) and the settings it shows reaching the command | pass 100: `nix config` was not a command, and mlnix read no nix.conf at all (only a few NIX_* variables, in C++) | config-forms.sh against Nix 2.35.4 on Kali (67 comparisons: every setting mlnix has, defaults and overrides, the file order and includes, the value errors, Nix's settings mlnix has nothing behind, the command-line flags, and five effects on a command) | **partly closed** (pass 101): 66/67; pure-eval differs (B104), and `--json`, `config check`, Nix's other settings (the full listing is 14 lines against 133) and the settings flags cli.nix does not parse (B105) are not there |
| B104 | the `nix` command evaluates purely by default, as Nix's does (`--impure` turns it off) | Nix's `nix config show pure-eval` is true, mlnix's false (cli.nix passes `--pure-eval` only for -E expressions, exprArgs), and in pure eval `<foo>` differs: Nix "cannot look up '<foo>' in pure evaluation mode", mlnix "access to absolute path '...' is forbidden" | config-forms' pure-eval line; `nix eval --expr '<foo>'` against Nix 2.35.4 | open |
| B105 | a setting as a global flag on every `nix` subcommand (`--max-call-depth`, `--cores`, `-j`, `--trace-verbose`, `--abort-on-warn`, `--restrict-eval`, `--lint-*`, `--pure-eval`, `--no-show-trace`, `-K`) | `nix --max-call-depth 5 eval -E 1` is "'5' is not a recognised command" (Nix takes 5 as the flag's value); `nix --cores 4 config show cores` shows 0 (cli.nix consumes and drops --cores and -j); the rest are "unrecognised flag" | the same forms against Nix 2.35.4 | open |
| B106 | `builtins.fetchGit` of a checkout with changes that are not committed is its tracked files as they are, as Nix 2.35.4's (`dirtyRev`, `dirtyShortRev`, a `rev` of zeros; `fetchTree` has no `rev`), and `ref = "HEAD"` is a ref | mlnix cloned the last commit and said nothing, so a build or a flake of a changed checkout was of the old source (`scripts/self-host.sh` met it); `ref = "HEAD"` failed in `git clone --branch HEAD` | `nix-instantiate --eval --strict --json` of fetchGit and fetchTree on one repository, mlnix against Nix 2.35.4: a changed, an added, a deleted and an untracked file, a subdirectory, a symlink; then clean, by revision, and bare | **closed** (2026-12-28): the same JSON, store paths and NAR hashes in every case. Left: Nix says "Git tree '...' is dirty" once for a tree it has fetched already, mlnix each time |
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
| U6 | whether mlnix's store shares Nix's GC roots (B16) | `<stateDir>/gcroots` is `nix/var/mlnix/gcroots`; Nix's are `nix/var/nix/gcroots` | the maintainer's word | **blocked** |
| U7 | whether mlnix allows flakes without the `flakes` experimental feature, as now, or refuses them as a stock Nix 2.35.4 does ("experimental Nix feature 'flakes' is disabled; add '--extra-experimental-features flakes' to enable it") | pass 63, live on Kali: with no nix.conf, Nix refuses parseFlakeRef, flakeRefToString and the flake inputs of fetchTree (77 of probes-p40flake, 6 of p47enc, 2 of p40prim differ); with `experimental-features = nix-command flakes` (the nixos/nix image's, where every ref was made) all three sets are the same.  mlnix reads no nix.conf and takes only pipe-operators from --extra-experimental-features.  The Mac's `nix` is mlnix, with no nix.conf: refusing flakes by default would stop the user's own `nix eval .#x` | the maintainer's word (then: read experimental-features from nix.conf, NIX_CONFIG and the flags, and the flake builtins say Nix's words when it lacks flakes) | **blocked** |
| U8 | whether the package keeps the stdenv's default hardening (nixpkgs' bindnow format fortify fortify3 libcxxhardeningfast pic relro stackclashprotection stackprotector strictflexarrays1 strictoverflow zerocallusedregs) or trades some for speed | pass 69, Kali, default.nix's package (ThinLTO) against itself with hardeningDisable: all flags off -6.10%/-5.37% instructions on nixos-toplevel/nixpkgs-73; zerocallusedregs alone (a register zeroing before every return) -3.92%/-3.47%; outputs identical, exact 488/488 both schedules each.  kali-gen.sh's build (no hardening flags) is the benchmark's | the maintainer's word: hardening is a security policy, not a performance knob to turn here | **blocked** |
| U9 | gaps/loop's verified passes integrated into master (D3M, PRELOAD's integration rules) | 60 commits since the last integration (`b63d8ca`, D3M 2026-12-02), passes 49-97 (rows B67-B99), each gated on the Mac and on Kali; the card forbids this track to push or merge to master | `git log b63d8ca..gaps/loop` (60 at `18f5f92`), the D3M's own gates | **blocked**: a D3M run by its owner (the loop goes on on gaps/loop meanwhile) |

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

### Pass 4 (2026-11-27, from `c4a9fa7`): a lambda's errors and frames, as Nix's callFunction has them

Re-analysis (the 131 misses by the first message line that differs from Nix's: scratch gaps/miss-heads.sh): 33 differed in
positions alone, 22 had frames in Nix where mlnix had none (13 of them assert's explanation, B1h), and 17 tests expect a
lambda's frames, of which none was exact.  Read against eval.cc's callFunction and eval-inline.hh at 2.35.4:
- a formals error ("function 'f' called without required argument 'x'", "... with unexpected argument ...") is at the
  lambda, and the call site is its frame; mlnix had the two positions swapped;
- the argument of a formals lambda is forced at the lambda under "while evaluating the value passed for the lambda
  argument", with "from call site" above it; mlnix forced it at the call and named "while calling function 'f'" there;
- under `--show-trace` alone a call that fails gets "… while calling 'f'" (or "anonymous lambda") at the lambda and "…
  from call site" at the call;
- forceAttrs and forceList put the position on the context alone, the other forces on the error as well;
- div forces its divisor first, as a float, refuses a zero before it looks at the dividend, and says "operand".

The frames cost a design.  A test of `settings.showTrace` on every call measured +0.5% instructions on the bench workloads
(nixos-toplevel 19.83 -> 19.93 G, nixpkgs-73 16.62 -> 16.71 G, every paired round up), and the build showed why: the
call's body, a lambda with two call sites, was no longer inlined (`nm`: `callLambdaIn::$_2::operator()`), so every call
had one more native frame.  A catch in every call, testing the flag inside it, cost nothing on the workloads (19.97 ->
19.87 G, 16.68 -> 16.66 G: noise) but +76% on a tryEval-heavy expression (2,000 failures, each 50 calls deep: 36.2 ->
63.7 G), since every frame's catch rethrows.  What was kept costs neither: the depth check every call already makes
compares against `callLimit`, which is the depth limit, or 0 under `--show-trace`, so only then does a call take the
checked, framed path; the body is forced inline (`always_inline`).  Measured: the tryEval expression 36.2 -> 36.4 G
(+0.5%, the error path only); the bench workloads, 3 rounds alternating: nixos-toplevel 20.04 -> 19.84 G, nixpkgs-73 16.74 -> 16.72 G, inside the noise (paired rounds both ways), outputs unchanged.

C++: the unexpected-argument test reads the interned formals (one fold over formalSyms, where it re-read the op's
attribute and compared strings), `lambdaDesc` and the two throwers became `throwArgError`, and `__trace` and
`__traceVerbose` became one registration: lib/Eval -4, include +1 (callLimit).

### Pass 5 (2026-11-27): every line of a message under its lead; the GC's prints

Re-analysis after pass 4: 19 of the 33 positions-only misses were one rule.  Nix indents the whole text of an error
(error.cc, `indent()`): every line after the first gets the width of "error: ", and each line is chomped, so an empty one
stays empty.  ErrorText.mlir indented continuation lines for the error itself and not for a trace, so "… while evaluating
derivation 'foo'" lost the indent of its second line ("whose name attribute is located at ...").  The record's own indent
word is that width for every kind (7, or 9 for a "warning" parse error), so every kind now takes it, and a line that a
newline leaves empty takes none.  MLIR only.

B6 (`mlnix store --gc --print-live` printed the dead paths) was measured against Nix 2.35.4 on a throwaway chroot store
in nixref (`nix-store --store /tmp/gcs-test`, three paths, one rooted): `--print-live` and `--print-dead` print their
paths sorted on stdout; a sweep prints "deleting '...'" on stderr and "N store paths deleted, X KiB freed" on stdout.
mlnix printed the dead paths for both flags, a sweep's paths on stdout and its count on stderr.  Fixed in cmdStore alone
(LocalStore.cpp is the store lanes' file): the live paths are the valid ones the dry sweep would not delete.  Checked on
a synthetic store of 1,000 paths with a root every 7th (the skill's gen-store.py): 484 live and 516 dead, disjoint,
together every valid path, both sorted, and a real sweep deletes exactly the dead ones and leaves exactly the live ones.
The count line still lacks Nix's ", X KiB freed" (this store does not count bytes: B17).  `--max-call-depth N`, Nix's
spelling of the setting, is accepted (eval-fail-infinite-recursion-lambda passed it; it now runs, and needs B1g).
tools -1 (the count line).

Result of passes 4 and 5 (Mac): exact 357 -> 385 on both schedules (28 tests: div ×3, duplicate-traces, empty-formals,
foldlPrime-4, foldlStrict-strict-op-application, missing-arg, missing-arg-import, derivation-name and 18 derivationStrict),
none lost, semantic 488/488; mlir 53/0, prims 121/121, fixbugs 27/27, native-check 125/16/0, difftest 74/74, confix AGREE; the 145 probes against Nix 2.35.4, with and without `--show-trace`: 97 -> 100 identical, none lost.  C++ 22,806 -> 22,802.  Linux (mlnix-os, LLVM 22, src-wt3cd10d3, the tree committed): built in 192 s; mlir 52/0; lang 488/488, exact 385/488 on both schedules; prims 121/121; mlnixci 51 PASS.

Analysis of the analysis: the misses were sorted by what differs, which found the two rules behind 47 tests, but the cost
of the frames was found only by measuring the binary, twice: instructions on the workloads, and a throw-heavy expression
the workloads do not exercise.  The second is now a gap of its own (B18): mlnix spends 3.2-3.8 s of CPU on that
expression where Nix 2.35.4 takes 1.6-2.1 s of wall time, before any of this pass's changes.

### Pass 6 (2026-11-27, from `2f027ac`): the throw cost, measured on both platforms; the harness's show-trace

B18 was read from the first measurement as mlnix slower than Nix on throw-heavy code (2,000 tryEval failures, each 50
calls deep: 3.2-3.8 s of CPU on the Mac, Nix 2.35.4 1.6-2.1 s in nixref).  That compared macOS with Linux.  Measured on
Linux both (mlnix-os: 546-775 ms wall, the 2f027ac tree; nixref: 1,154-1,292 ms), mlnix is about twice as fast.  On
macOS a throw costs 1.5 M instructions plus 330 K a Nix call it unwinds (scratch gaps/throw-scale.sh: depth 0, 10, 50,
100 at N=1000), about five times Linux's time: the platform's unwinder (B18b).

run-lang-tests.py ran a test with a .flags file without `--show-trace`; Nix's lang.sh runs every case with it (its
common/init.sh writes `show-trace = true` into nix.conf, and a test's own `--no-show-trace` overrides it).  Two tests
have both a .flags file and frames (infinite-recursion-lambda, addErrorContext-example): the harness now passes
`--show-trace` before the file's flags, as Nix's configuration does.  No count moved (infinite-recursion-lambda needs B1g).

### Pass 7 (2026-11-27): the forces' contexts as Nix has them; one place for a store's error

Re-analysis of the 104 misses by their first differing line: 8 lacked a builtin's argument context because Nix's force
functions put it on any error the forcing throws (eval.cc: a try around forceValue in forceInt, forceFloat, forceBool,
forceFunction and forceString; eval-inline.hh: forceAttrs and forceList put it on their own type error alone), 8 had the
function forced after the list or not at all (B11), 7 lacked compare's values ("; values are 1 and \"a\"").

- `EvalState::forceIn` is that try, taken only when the value is a thunk and a context is given; forceInt, forceFloat,
  forceBool, forceFunction and forceString force through it.  forceStringNoCtx puts its context on its own error.
- bitAnd, bitOr and bitXor give their arguments Nix's contexts.
- map and filter force the function once the list is not empty, concatMap, any, all, partition, groupBy and
  zipAttrsWith before the list, as primops.cc does.
- a comparison's error names the two values, in Nix's two wordings (CompareValues).
- builtins.warn is EvalState::warn with Nix's "evaluation warning: " prefix.

The C++ was paid by a duplication the probes exposed: 11 builtins caught the store's error and threw it again as an
evaluation error, each by hand (a try and a catch around one call).  Since pass 1 a builtin has no position, so all 11
threw the same thing; `callPrimOp` now turns a store's error into an evaluation error once, framed as the builtin's own,
and the 11 ladders are gone (derivationStrict's 3 stay: they are inside its own "while evaluating derivation" frame).
A store error that escaped a builtin without a ladder now gets the builtin's frame too, as Nix's does.  tryEval catches
an assertion alone, so it catches no more than before.

Result (Mac): exact 385 -> 401 on both schedules (all, any, bitAnd ×2, bitOr ×2, bitXor ×2, concatMap-1, filter-2,
groupBy-1, lessThan ×2, map-2, partition-1, zipAttrsWith-1), none lost by run-lang-tests' rule (eval-fail-derivation-name
reads as lost in the gaps scripts alone: its .postprocess replaces digits and they do not run it the same way; it passes
in both schedules' logs), semantic 488/488; 25 new probes of the changed behaviour (scratch gaps/probes-p7.txt) against
Nix 2.35.4: 7 -> 18 identical, none lost; the throw microbenchmark 36.48 -> 36.74 G (+0.7%, the error path only).
Mac gates: mlir 53/0, prims 121/121, fixbugs 27/27, native-check 125/16/0, difftest 74/74, confix AGREE.  The 145
probes against Nix 2.35.4, with and without `--show-trace`: 100 -> 111 identical, none lost.  C++ 22,802 -> 22,778.
Linux (mlnix-os, LLVM 22, src-wt512ce71, the tree committed): built in 203 s; mlir 52/0; lang 488/488, exact 401/488 on
both schedules; prims 121/121; mlnixci 51 PASS.  The bench workloads (instr-ab.sh, 3 rounds alternating): outputs
unchanged; nixos-toplevel 19.97 -> 19.86 G, nixpkgs-73 16.56 -> 16.62 G (+0.4%, two of three paired rounds up), both
inside one binary's own spread (0.7 G).

OrbStack: the maintainer stopped it at about 13:30 (a load of ~100 was crashing workers); this track's `orb` calls
(the Linux gates at 14:23 and 15:04, then an `orb status`) started it again, unaware of the order, since any `orb` CLI
call starts it.  When the order arrived (15:20) it was stopped (`orbctl stop`; nothing else was using it).  The Linux
and reference numbers of passes 6 and 7 come from those runs.  From pass 8 on, a commit's Linux gate and its reference
runs are one job between `orbctl start` and `orbctl stop`, and the state is read with `test -S
~/.orbstack/run/docker.sock`, which starts nothing.

Left from these misses: B19, a strict primop's operands are forced before the primop runs (the evaluator's strict
path), so an error forcing them has the "while calling" frame but not the argument's context
(`builtins.bitAnd (throw "x") 1`).  Reading a missing file says the OS's words ("opening file '...': No such file or
directory") where Nix says "path '...' does not exist" (B20); a bad SRI hash in convertHash lacks Nix's length clause
(B21).

Analysis of the analysis: the probes were written for the messages, and they found the duplication; measuring what a
change removes, not only what it adds, is what kept the ratchet down through four passes of message work.

### Pass 8 (2026-11-27, from `1a2f8a5`): genericClosure as Nix's prim_genericClosure

Re-analysis (the 89 misses by first differing line): the largest group that one primop owns was genericClosure's, 9
tests.  Read against prim_genericClosure at 2.35.4: the start set is taken (getAttr: a missing attribute names the
attrset's context and no position), forced, returned as it is when empty, and only then the operator taken and forced
as a function; each element is forced as a set and its key taken under the frame "in genericClosure element E" (the
element printed, no position); a key that cannot be compared with a kept one gets "while comparing element E" and
"with element F" (F found by comparing again with each kept key); the operator's call, its result's forcing and every
returned element's forcing are under "while calling operator on genericClosure element E".  mlnix had none of these
frames, its own context for the element, and its attribute errors at the call's position.

The ladders: the store-error ladders that were left after pass 7 (realiseContext, scopedImport's read, addPath,
fetchurl's and fetchTarball's unpack and add, storeImportNar) are gone too; each is reached from a builtin alone, so
callPrimOp's translation is theirs.  derivationStrict's three stay inside its own frame.  genericClosure's two framing
catches are one lambda, `framed`.  C++ 22,778 -> 22,776.

Result (Mac): exact 401 -> 410 on both schedules (the 9 genericClosure tests), none lost, semantic 488/488; mlir 53/0,
prims 121/121, fixbugs 27/27, native-check 125/16/0, difftest 74/74, confix AGREE.  Linux (mlnix-os, LLVM 22,
src-wt283d1cf, the tree of pass 8, in the first batched OrbStack session): built in 1,418 s (the Mac at a load of 150);
mlir 52/0; lang 488/488, exact 410/488 on both schedules; prims 121/121; mlnixci 51 PASS.  The 145 probes against Nix
2.35.4, with and without `--show-trace`: 111 -> 112 identical, none lost.  Passes 8 and 9 are one commit.

### Pass 9 (2026-11-27, from pass 8): duplicate frames, Nix's own Nix sources, the call depth as Nix counts it

Re-analysis: after pass 8 the misses with the most frames were B1g's (5 tests: a run of equal frames that Nix folds),
and two of them also differed in line numbers inside «nix-internal»/derivation-internal.nix.

- B1g, in ErrorText.mlir alone (no C++).  Nix's showErrorInfo holds a trace equal (Trace's operator<=>: the position by
  value, then the text) to one it took before, and prints the held run before the next trace it takes (or at the end):
  each as itself when the run has 5 or fewer, else one line "(N duplicate frames omitted)"; its `tracesSeen` is never
  cleared for the caller (printSkippedTracesMaybe takes it by value), so a trace seen once stays seen.  The records with
  text are sorted by that key (trikeshed.sorted, ties by record index); a trace is held when the one before it in that
  order is equal (trikeshed.where, then project and sort back to record order).  The selection fold over the records
  (the --show-trace cut) now also carries the held run's length and positions, saturated and packed in its first half;
  each record finds its run, the held traces between the taken ones around it (trikeshed.where and three bisects), and
  prints as itself, as the run's one line (the run's first, when it has more than 5), or not at all.
- Nix's text, at Nix's lines.  `derivation` and `<nix/fetchurl.nix>` were C++ raw strings (Builtins.cpp, Eval.cpp),
  byte-identical to Nix 2.35.4's src/libexpr/primops/derivation.nix less its 28-line doc comment, and to
  src/libexpr/fetchurl.nix.  They are lib/Corepkgs/derivation-internal.nix and fetchurl.nix now, Nix's files as they
  are, embedded by Embed.cmake with the newline Nix's gen_header puts before each text (`echo 'R"__NIX_STR('`), so an
  error in them carries Nix's line (derivation-internal.nix:50:7, where mlnix said 22:7).  C++ -105.
- The call depth.  Nix's addCallDepth compares the depth before it counts the call, in every callFunction (a builtin's
  call too), in forceValueDeep's walk and in toJSON's.  mlnix compared after counting in callLambdaIn (one call early),
  counted no builtin call, and compared with >= in forceValueDeep.  8 probes of the least --max-call-depth that
  evaluates (scratch gaps/probes-depth2.txt: a top call, a lambda chain, nested builtins, toJSON and deepSeq walks with
  and without a call at a leaf, a recursion through `n - 1`), run against Nix 2.35.4 in one OrbStack session: 3 of 8 the
  same before, 8 of 8 after.  callLambdaIn's check moved by one (its fast-path limit with it, so every allowed call stays
  unchecked), callPrimOp compares and counts, forceValueDeep and toJSON's CallDepth compare before they count.
- Lambda names: Nix's ExprLambda::setName passes a binding's name down a curried chain (nixexpr.cc), so `f = a: b: ...`
  fails "while calling 'f'" in its inner lambda too; the parser names the chain when it names a lambda, and when a
  deferred body is minted (nameCurried).
- forceValueDeep gives a list element Nix's frame "while evaluating list element at index N".

Result (Mac): exact 410 -> 415 on both schedules (deepseq-list-attr, derivation-structuredAttrs-stack-overflow,
infinite-recursion-lambda, mutual-recursion, toJSON-stack-overflow), none lost, semantic 488/488.  The throw
microbenchmark 36.62 -> 36.59 G instructions; mlir 53/0, prims 121/121, fixbugs 27/27, native-check 125/16/0, confix AGREE.
C++ 22,776 -> 22,692.  Linux (mlnix-os, LLVM 22, src-wtb8a8626, the tree committed; one OrbStack session that also ran
the reference checks and stopped OrbStack after): built in 410 s; mlir 52/0; lang 488/488, exact 415/488 on both
schedules; prims 121/121; mlnixci 51 PASS; difftest 74/74; the 145 probes against Nix 2.35.4, with and without
`--show-trace`: 112 -> 115 identical, none lost.  The bench workloads (instr-ab.sh, 3 rounds alternating, against
pass 8): outputs unchanged; nixos-toplevel 19.78 -> 19.56 G, nixpkgs-73 16.50 -> 16.48 G, inside the spread.

Left: deepseq-stack-overflow: Nix's overflow there carries the position of the value it was forcing (its
determinePos: a set's own position), mlnix's forceValueDeep throws with none (B22).

Analysis of the analysis: the counting had been fixed by measuring tests one at a time (pass 5's note, pass 9's first
two tries), and each fix that matched one test moved another.  Eight small probes that each isolate one counting rule,
measured once against Nix, settled it in one step; reading Nix's code had given a model that was wrong in two places
(where the root is forced, and that `n - 1` is a call to __sub).

### Pass 10 (2026-11-27, from `97d4b09`): positions Nix does not print; master merged

- mapAttrs' result rows keep no position (Nix's `attrs.alloc(i.name)` gives none): an error under one prints "… while
  evaluating the attribute 'foo'" with no `at` (GroupOps.mlir: the row's first word keeps the name alone).
- "cannot coerce X to a string" carries its position on the context alone (Nix's `withTrace(pos, errorCtx)`).

Result (Mac): exact 415 -> 418 on both schedules (mapAttrs-2, -3, -4), none lost, semantic 488/488, fixbugs 27/27; C++
+0.  Then master (fc2924b: GAP-ANALYSIS wave 1, parts 6 and 7, SHA-256 in MLIR and the store index as a trie CAS) merged
into gaps/loop (no file in common); the merged tree's gates are in the merge commit's message.

### Pass 11 (2026-11-27, from the merge `ed8bf76`): Nix's evalBool, `//`'s order, determinePos

- Nix's evalBool and evalAttrs put their context on ANY error the operand throws (a try around the evaluation), not
  only on the type error: `!(throw "x")` says "… in the argument of the not operator" first, and so do `a <= b` and
  `a >= b`, which Nix desugars to `!(b < a)` and `!(a < b)`.  mlnix forced the operand and put the context on the type
  error alone.  One `evalBool` helper now serves if, assert, not, &&, || and ->; a not is at its operand's position, as
  Nix's ExprOpNot (its getPos()).
- `//` evaluates its right operand first (Nix's evalForUpdate), each side under the evalAttrs rule; the type error
  itself carries no position.
- `determinePos` (Nix's Value::determinePos, for what mlnix keeps: a lambda's own position, an application's function's,
  else the given one; a set keeps none in mlnix): concatMap forces the function's result at it.  Not reachable yet:
  infinite recursion at the blackholed cell's position (eval-fail-blackhole, eval-fail-recursion) and deepseq's
  overflow at the forced set's (B22), as a blackholed cell has lost its node and a set its position (B25).
- Paid for by derivationStrict's three store-error ladders (a hash, a fixed path, the write): one catch of a store's
  error at its end, framed as its evaluation errors are.

Result (Mac): exact 418 -> 423 on both schedules (concatMap-3, -4, not-throws, sort-5, -6), none lost, semantic 488/488,
fixbugs 27/27; C++ 22,530 -> 22,529.  The throw microbenchmark 36.75 -> 35.03 G instructions (-4.7%: a condition's
forceBool no longer wraps a try when it has no context of its own); mlir 55/0, prims 121/121, native-check 125/16/0,
confix AGREE.  The bench workloads (instr-ab.sh, 3 rounds alternating, against the merge): outputs unchanged;
nixos-toplevel 20.12 -> 19.98 G, nixpkgs-73 16.71 -> 16.73 G, inside the spread.  Linux (mlnix-os, LLVM 22,
src-wte736abd, the tree committed; one OrbStack session, stopped after): built in 174 s; mlir 54/0; lang 488/488, exact
423/488 on both schedules; prims 121/121; mlnixci 51 PASS; difftest 74/74; the 145 probes against Nix 2.35.4, with and
without `--show-trace`: 115 -> 118 identical, none lost.

### Pass 12 (2026-11-27, from `1d7f14e`): files as Nix's source accessor reports them

- readDir follows the path's symlinks before it opens it (Nix's realisePath resolves them: readDir of a link to a file
  names the file), and says Nix's readDirectory's messages: "path '...' does not exist", "'...' is not a directory".
  The symlink walk is resolveExprPath's, now `followLinks` (a missing path throws only where it must exist).
- readFile and hashFile of a missing path say "path '...' does not exist" (B20): the store's readFile and hashFile on
  ENOENT, as Nix's source accessor.
- Paid for by a duplicate: StoreBuiltins' fileTypeOf was StorePaths' typeOf + typeName again (lstat, three names), and
  dirEntryType mapped one onto the other's strings; the store's pair is exported and used for both.

Result (Mac): exact 423 -> 427 on both schedules (readDir-nonexistent-1, -2, not-a-directory-1, -2), none lost,
semantic 488/488, fixbugs 27/27; mlir 55/0, prims 121/121, native-check 125/16/0, confix AGREE; C++ +0 (22,529), which
the ratchet (`cxx-lines.py --ratchet`: the count must fall) refuses, as it refused pass 10's +0, which went unchecked;
pass 13 pays both back.  The
bench workloads (instr-ab.sh, 2 rounds alternating, against pass 11): outputs unchanged; nixos-toplevel 20.07 ->
19.84 G, nixpkgs-73 16.74 -> 16.73 G, inside the spread.  Linux: with pass 13, in one OrbStack session.

### Pass 13 (2026-11-27, from `27c5ab1`): the C++ paid back; determinePos where Nix forces at it

- One `dirNames(path, &ok)` in the store (StorePaths.cpp) for the six copies of the same listing loop (opendir, readdir
  without "." and "..", closedir): deletePathRecursive, canonicalisePathMetaData, copyRecursive, the reference scan, the
  GC roots' scan, fetchTarball's top-level entry.  The NAR writer keeps its own (its buffers are reused per depth).
  C++ -34, which pays back passes 10 and 12's +0.
- forceValueDeep forces a value at Nix's `v.determinePos(noPos)`: an application's call gets its function's position
  (eval-fail-genList-3's "from call site"), and the overflow of a deep force a position (eval-fail-deepseq-stack-overflow).
  An AttrApp (mlnix's one cell for Nix's `App(App(f, name), x)`) gives none: Nix's `f` there is the builtin's argument
  as passed, a thunk until forced, and mapAttrs never forces it (eval-fail-mapAttrs-3, -4 need no position);
  zipAttrsWith forces it first, so there Nix finds the lambda's position (eval-fail-zipAttrsWith-3, left: B27).

Result (Mac): exact 427 -> 429 on both schedules (deepseq-stack-overflow, genList-3), none lost, semantic 488/488,
fixbugs 27/27; mlir 55/0, prims 121/121, native-check 125/16/0, confix AGREE; C++ 22,529 -> 22,495.  The store paths
the helper now serves: gc-partition.sh at 1,000 paths (live and dead partition the valid paths, the sweep deletes the
dead and leaves the live) and the skill's gc-ab.sh at 1,000 and 5,000 against pass 12 (dry and real GC, outputs and
trees the same); its instruction counts compare a cold store with a warm one (the first run builds the store index):
on the warm store alternating, 0.62-0.63 G both.  The throw microbenchmark 34.95 G both; the bench workloads (2 rounds
alternating): outputs unchanged, nixos-toplevel 20.21 -> 20.04 G, nixpkgs-73 16.87 -> 16.75 G, inside the spread.
Linux (mlnix-os, LLVM 22, src-wte9962f7, the tree committed, passes 12 and 13 in one OrbStack session, stopped after):
built in 1,091 s (the Mac at a load of 65-85); mlir 54/0; lang 488/488, exact 429/488 on both schedules; prims
121/121; mlnixci 51 PASS; difftest 74/74; the 145 probes against Nix 2.35.4, with and without `--show-trace`: 118 both,
none lost (readFile's and hashFile's missing-path probes are in probes-p7.txt, not among the 145; checked by hand in
pass 12).

### Pass 14 (2026-11-27 and 2026-12-01, from `e8cd9d1`): B1h, an assertion's explanation as Nix's assertEqValues

- Picked: B1h, the largest cluster left (13 of the 59 misses).  Nix's ExprAssert, when `a == b` is false, walks the two
  values again with assertEqValues (eval.cc), which follows eqValues' steps and throws at the first difference.  mlnix
  does the same in lowered/nixeval/CmpOps.mlir: @ceq_explain, a second walk that goes down the difference the plain walk
  stopped at (a list's first unequal element, a derivation's outPath, a set's first row whose name or value differs),
  using the plain @ceq_eq for its sub-comparisons, to the reason at the bottom (@ceq_why, in Nix's order: numbers, other
  types, Booleans, strings, paths, list sizes, set sizes, a name in one set and not the other, functions); each step adds
  its traces as it comes back up (nixev_ceq_step: list element N, a derivation's outPath, an attribute with its two
  sides' positions).  The C++ is the wording (a table of three slots per reason) and the throw; Nix's ExprOpEq has no
  position (parser.y), so the steps carry none.
- The first cut threaded the explanation through the plain walk as an extra argument: +3.5% instructions on an
  `==`-heavy expression (scratch gaps/eq-ab.sh: 4,000 comparisons of two 9-deep trees), every use behind a null test,
  from one more live value in a recursive function (a stack spill per call; objdump: @ceq_eq 176 -> 256 instructions).
  As a second walk the plain functions are pass 13's to the instruction (176, 105, 44).
- The ratchet is paid by moving the lowerings' builder words (cIndex, cInt, load, store) into CursorLowering.h for Sumo
  and Confix, which kept copies, by one template for the five force-and-check functions (`forced<T>`), and by one walk
  over the pools in printStats for three.  printStats' output was compared with the previous build's on two inputs,
  time and memory masked: the same rows and counts; the lines that differ are ties of equal count in another order, as
  two runs of the previous build also give.
- The tree was verified on 2026-11-27 and lost with its worktree (B30); it was recovered from `a9002bd` on 2026-12-01,
  given no new `std::` (explainEq takes the condition's text as the llvm::StringRef the op holds, the wording table is
  `const char *`; what stays: `std::move` of the error, and the `std::string_view` context the force API already takes,
  in `forced<T>`'s parameter), and gated again.

Result (Mac, 2026-12-01, against a build of `e8cd9d1`): exact 429 -> 442 on both schedules (the 13 assert tests), none
lost, semantic 488/488; mlir 55/0 (3 RUN lines skipped: Lean's checkers, Vampire), prims 121/121, fixbugs 27/27,
native-check 125/16/0, confix AGREE.  C++ 22,495 -> 22,490.  The `==` expression 1.6764-1.6767 G -> 1.6758-1.6767 G
instructions (3 rounds alternating: even); the throw microbenchmark 34.77 -> 34.77 G; the bench workloads (instr-ab.sh,
3 rounds alternating): outputs unchanged, nixos-toplevel 19.55 -> 19.24 G, nixpkgs-73 16.33 -> 16.07 G (means; inside
one binary's spread).  Linux: B29.

Re-analysis on the new state: 46 misses by run-lang-tests (48 by the gaps scripts' byte compare).  By what differs:
positions alone 10 (bad-string-interpolation-1, -3, -4, eol-2, listToAttrs-4, nested-list-items, recursion,
toJSON-non-utf-8, using-set-as-attr-name, zipAttrsWith-3); NUL bytes in strings 4 (string-nul-1, -2, fromTOML's key and
value); parse errors' expected tokens 4; fetching before the name check 4 (B12's three, fetchTree-relative-path);
filterSource's frames 3; select's frame 3 (B26: assert, remove, scope-5); a suggestion list 2 (undeclared-arg,
-import); a warning on stderr 2 (convertHash's deprecated alias, deprecate-cursed-or); elemAt's wording 2 (B1i);
fromTOML's integer range 2; one each for the rest.  Besides the misses: local master holds an unfinished D3M (B28),
and the Linux gate lost its VM (B29).

Analysis of the analysis: the ledger listed what a pass changed but not where an unfinished pass lived.  Pass 14 sat in
a scratch worktree, uncommitted while it waited for its last measurements, and the scratch pruner removed the worktree
after the session ended; nothing in the loop had a step for a session that ends mid-pass.  The loop now commits a pass
when its Mac gates pass (B30).  Also missed until now: the state of master itself, which another session changed after
pass 13 (B28); each pass now starts by reading `git reflog` of master and grepping it for conflict markers.

### Pass 15 (2026-12-01, from `425c7e1`): a builtin's frames and words as Nix 2.35.4's; no request leaves the machine

State first (the rule of pass 14): local master unchanged since the unfinished D3M of 2026-11-30 (`96dd4a3`, B28);
origin/master `fc2924b`; OrbStack down; the Mac at load 3-9.

Re-analysis, by the misses' first differing line and what each costs: the 46 misses split into one-line wordings and
frames of single builtins, the parser's and TOML's NUL bytes, the TOML range errors, the fetchers, and the frames that
need new state (select, `__overrides`, list comparison depth, positions on values).  Read against primops.cc, eval.cc,
lexer.l and fetchTree.cc at 2.35.4, and taken where the fix is a wording, a frame, or Nix's order, and the C++ can pay:

- B12, the fetchers.  The three fetchurl-baseName tests ran curl: each run of the language suite sent 6 HTTPS requests to
  example.com.  fetchImpl is Nix's fetch() now (each attribute forced at its position with Nix's context; `hash` is an
  unsupported argument, as in Nix; the name, else the URL's base name with its trailing slashes dropped and its query
  kept, is checked before the pure-mode check and before anything is fetched, with Nix's three hints).
- B39, a NUL in a string literal: LexScan.mlir hands over the piece's span with the error, and the bridge says Nix's
  forceNoNullByte message over the piece (a `"..."` piece unescaped, an indented one as written, each NUL as U+2400).
- B31, the frames: `EvalState::getAttr` is Nix's getAttr (the row, or "attribute 'x' missing" with the context as its
  frame and no position), used by genericClosure (its own lambda gone), listToAttrs, findFile, convertHash and the
  boundary builtins' namedArg, with the context builtins.getAttr lacked; Nix's addPath frame ("while adding path '...'")
  on every error of builtins.path and filterSource, a store's error included, as a function-try-block; the name is
  checked where the store makes the path (makeStorePath), after the filter's walk as in Nix, not before with mlnix's own
  "invalid store path name: "; `++`'s context is concatLists'; toString of a list gives an element's coercion "one
  element of the list" and puts the list's own context on any error it throws, as Nix's coerceToString; filterSource's
  function, builtins.path's attributes (at their positions), findFile and unsafeGetAttrPos take Nix's contexts;
  addDrvOutputDependencies names the output.  The three copies of the unknown-hash-algorithm throw are one `hashAlgo`.

Result (Mac): exact 442 -> 454 on both schedules (string-nul-1, -2, fetchurl-baseName ×3, filterSource-3, -4, -5,
getAttr-3, list, hashfile-missing, addDrvOutputDependencies-wrong-element-kind), none lost (exact.sh over both
schedules' saved output: 437 byte hits each, every one of pass 14's kept), semantic 488/488; mlir 55/0 (3 RUN lines
skipped), prims 121/121, fixbugs 27/27, native-check 125/16/0, confix AGREE.  C++ 22,490 -> 22,483 (lib/Eval -12,
lib/Frontend +4, include +1); no new `std::` (the new parameters are llvm::StringRef).

Re-analysis on the new state: 34 misses by run-lang-tests.  Opened: B32 (`++`'s order), B33 (findFile's order), B34-B38
(TOML's NUL and range errors, the usage error's "Try ... --help" line, `__overrides`' frame, the list comparison's
frames), each with its test or its probe.

Analysis of the analysis: the misses were ranked by count, and the network was not a lens: a test that reaches the
network passed or failed by what example.com answered, and the suite broke the machine's rule on every run without any
gate seeing it.  A gate now has a question for it: does a step touch the network (`curl` in the evaluator's run, a
fetch in the probes)?  And the C++ came from the same reading that found the gaps: Nix's getAttr is one function where
mlnix had grown five hand copies.

Pass 15's measurements after its commit (`d8cc963`): the bench workloads (the skill's instr-ab.sh, 3 rounds alternating,
against pass 14): outputs unchanged (nixos-toplevel `24dbe2387115`, nixpkgs-73 `5e8fff662dff`), instructions
nixos-toplevel 19.84 -> 19.43 G, nixpkgs-73 16.57 -> 16.51 G, inside one binary's spread.  The 145 probes, compared on the
Mac with Nix 2.35.4's outputs saved by pass 14's OrbStack session (scratch gaps/probe-local.sh; Nix's output for an
expression does not change, so a pass needs OrbStack only for new probes): 118 -> 123 identical with and without
`--show-trace` (getAttr, unsafeGetAttrPos, `++`, fetchurl, filterSource), none lost; probes-p7 21, none lost.  One OrbStack
session (scratch gaps/orb-linux-gate.sh, 21:42-21:5x, stopped after): 52 probes of the pass's changes (scratch
gaps/probes-p15.txt) against Nix 2.35.4, 42 identical; of the 10 left, 7 are rows already open (B32, B33, B36 ×3, B37,
B38) and 3 opened rows (B40, B41, B42); difftest 74/74; the Linux gate (B29), closed: built in 313 s, lang 488/488, exact
454/488 on both schedules.

### Pass 16 (2026-12-01, from `d8cc963`): paths as Nix's addPath and realisePath take them

Re-analysis: pass 15's own probes found three gaps no language test reaches, all in how a path argument becomes a store
path or a file: a symlink (test/lang has none) is stored as the link where Nix stores its target, so
`builtins.path { path = ./link; }` names another store path (B42); a name the store refuses is said without the path Nix
names (B41); and a path argument's context is realised under contexts Nix 2.35.4 does not have, with pathExists
answering false where Nix throws (B43).  A fixture made the same on the Mac and in nixref (/tmp/p16b: a directory, a
file, a link to each, a dangling link, a link to a link) lets the probes compare store paths, not just messages
(scratch gaps/probes-p16.txt, Nix's outputs for its first 19 saved in pass 15's session).

- B42: addPath follows the path's links (followLinks, Nix's SymlinkResolution::Full) before it walks and hashes; the
  filter is handed the target's paths, the name stays the link's, and a dangling link is "path '.../nowhere' does not
  exist" under "while adding path '.../dangling'".  Path interpolation keeps the link (Nix's Ancestors), as before.
- B41: makeStorePath makes the path before checking the name, and checkName says "path '<hash>-<name>' is not a valid
  store path: " before the reason when it is given the path (the same lines: the prefix is one Text, each reason's
  lead the other).
- B43: `EvalState::realisedPath` is Nix's realisePath for a builtin's argument (coerced "while realising the context of
  a path", the context realised, its errors, a store's too, framed "while realising the context of path '...'"), for
  import, scopedImport (which also took its set's context), readFile, readDir, readFileType, hashFile and pathExists,
  whose catch that answered false is gone.

Result (Mac): lang 488/488, exact 454/488 on both schedules (no test reaches these), none lost; mlir 55/0, prims
121/121, fixbugs 27/27, native-check 125/16/0, confix AGREE.  The 145 probes against the saved refs: 123 -> 127 identical
with and without `--show-trace` (readFile 1, builtins.import 1, import 1, hashFile "sha256" 1), none lost; probes-p7 21,
none lost; probes-p16 1-19 against Nix 2.35.4: 8 -> 19 identical (the store paths of six symlink cases, the dangling
link, three refused names, the realised context's frame).  C++ 22,483 -> 22,475.  The bench workloads (instr-ab.sh, 3
rounds, against pass 15): outputs unchanged, nixos-toplevel 19.24 -> 19.08 G, nixpkgs-73 16.43 -> 16.25 G, inside the
spread.  probes-p16 20-38 (pathExists and the others over a path not in the store under --readonly-mode, coercion
errors, dangling links through each builtin) and the Linux gate wait for the next OrbStack session.

Analysis of the analysis: the gap list was drawn from the tests, and the tests are files that evaluate expressions:
they never put a symlink, a dangling link or a store path that is not valid in front of a builtin.  The probes written
to confirm a change are the instrument that reaches those, because they compare whole outputs (store paths included)
with Nix on the same inputs; a third of pass 15's found something its change had not touched.  The probe lists are now
the second source of the analysis, beside the tests, and each pass's list keeps its fixture with it.

### Pass 17 (2026-12-01, from `62339ac`): the probes' own differences, one argument each; one file reader

Re-analysis: the 145 probes, compared on the Mac with the saved references, had 18 differences left; read against
primops.cc, context.cc and value-to-json.cc they sort into one-argument fixes (B45), suggestions (B46), positions of
operands (B44: one design for five tests and four probes), the usage error's line (B36), fromJSON's words (B50), the
command line's reading of `-E -"a"` and elemAt's wording (B1i).  B45 was taken whole; B44 is the next design.

- B45: listToAttrs forces its `name` at that attribute's position; toJSON of a function names the function's position
  (determinePos); scopedImport takes its path before its scope, as Nix's import(); unsafeDiscardStringContext and
  unsafeDiscardOutputDependency coerce under Nix's contexts; addDrvOutputDependencies coerces as Nix does; `!` of a
  literal (int, float, string, path) has no position, as Nix's ExprOpNot over an operand whose getPos() is none.
- Paid for by one reader: readFile and hashFile each opened and read a file in its own loop; `readChunks` is the one
  (Nix's words for a missing file kept), and hashFile's read error now carries its reason, as readFile's did.

Result (Mac): exact 454 -> 455 on both schedules (listToAttrs-4), none lost, semantic 488/488; mlir 55/0, prims 121/121,
fixbugs 27/27, native-check 125/16/0, confix AGREE.  The 145 probes against the saved references: 127 -> 133 identical
with and without `--show-trace`, none lost; probes-p7 21, probes-p16 1-19 19, probes-p15 42 -> 43, none lost.  C++ 22,475 ->
22,465.

Analysis of the analysis: the saved references turned the probes into a test the Mac runs in seconds, and that changed
what a pass can see: 18 differences were known and unranked until they were read as one list.  The probes' misses
also say where the tests are thin: a builtin's own argument errors (one test each at most) and positions of operands
(variables, literals), which the tests touch only through string interpolation.

### Pass 18 (2026-12-01, from `25bf4ec`): where Nix's parser puts a part and a computed key

Re-analysis: B44's five tests and four probes are one gap: Nix reports a part of `+` or of a string, and a computed
attribute name, at a place its parser recorded (the operand's first token, the `${`, the key's own use), while mlnix's
operands are SSA values whose position is their definition's.  Read against parser.y (`state->at(@1)`, `@3`, `@2` of
DOLLAR_CURLY) and eval.cc (ExprConcatStrings::eval's `i_pos`, getName's `name.expr->getPos()`).

- The dialect carries the places: `part_pos` on nix.concat_strings and nix.interpolate, `dyn_pos` on nix.select and
  nix.has_attr (I64s properties, empty when absent, so textual IR and other builders are unchanged; son-export drops
  them with the other packed positions).  The parser sets them: an antiquotation's part at its `${`, each operand of
  `+` at its first token (parseOp passes the two places to lowerBin), a computed key at its expression's place.  The
  evaluator reads them where it reported the operand's own position: a part's forcing, coercion ("while evaluating a
  path segment"), "cannot add" and overflow; a key's "while evaluating an attribute name".
- Paid for by two duplicates: the parser's builtin() and baseRef() were one cache lookup and one insertion written
  twice (one function now), and the evaluator's two selectField overloads were the same walk (the one without a row
  guess calls the other with row 0).

Result (Mac): exact 455 -> 460 on both schedules (bad-string-interpolation-1, -3, -4, nested-list-items,
using-set-as-attr-name), none lost, semantic 488/488; mlir 55/0 (son-export's JSON unchanged: the new properties are
dropped with `pos`), prims 121/121, fixbugs 27/27, native-check 125/16/0, confix AGREE.  The 145 probes: 133 -> 135
identical (118, 119), none lost.  C++ 22,465 -> 22,462.  Left in B44: `//`'s sides (probe 116) and a with's scope
(117), which need the same kind of property on nix.update and nix.with_var.

Analysis of the analysis: pass 17 sized B44 as one design and pass 18 confirmed it, but the first build of it failed a
dialect test that compares son-export's JSON: a new property is visible to every consumer of the IR's properties, not
only to the evaluator.  Positions are now dropped by name in one place (son-export's field filter), which a third
position property must join.

### Pass 19 (2026-12-01, from `76b73dd`): a select's frame, as Nix's ExprSelect; the KIF term table once

Re-analysis: of the 28 misses, the largest group one change reaches is B26 (5 tests lack the select's frame; the B14
cases are selects of `body`), and it is also the frame a user sees most: any error under `pkgs.x.y` names the attribute
in Nix.  Its cost had stopped it before (about 17 C++ lines to pay for, and a catch on a hot path).

- evalSelect is Nix's ExprSelect::eval: one walk for both forms (selectField returns the row, or null for `or`'s default
  to take over; evalHasAttr shares it, keeping Nix's order of the set before the name), inside a try; any error after an
  attribute was found (the walk, the default, the value, which is now forced at that attribute's position as Nix's
  pos2) gets "while evaluating the attribute 'a.b'" at the attribute's position: the whole path, a computed name by its
  string value, none for a position in derivation-internal.nix.  The frame is built in a cold function.
- Paid for by B53: KifChase.cpp and KifLean.cpp each had the same term table; KifTerms.h holds it once (Lean's show
  through the chase's memoized one).  mlnix-kif's outputs are byte-identical on 11 runs, SUMO's Merge.kif among them.

Result (Mac): exact 460 -> 461 on both schedules (eval-fail-assert), none lost, semantic 488/488; mlir 55/0, prims 121/121,
fixbugs 27/27, native-check 125/16/0, confix AGREE.  The 145 probes 135, probes-p7 21, probes-p16 19, probes-p15 43: none
lost.  C++ 22,462 -> 22,396.  Cost, measured (B52): the bench workloads unchanged (instr-ab.sh against pass 18:
nixos-toplevel 19.65 -> 19.20 G, nixpkgs-73 16.32 -> 16.27 G, inside the spread; outputs identical); a million nested
selects +1.2%; 2,000 tryEval failures thrown through 20 selects +19%, nearly all of it the rethrow per select on macOS's
unwinder (switching the frame-building off left 99% of the cost).  The frames are Nix's; their price on macOS is B18b's.
probes-p19.txt (15 select cases) waits for the next OrbStack session: Nix's output for them is read off eval.cc, and
only eval-fail-assert confirms it so far.

Analysis of the analysis: B26 waited five passes for its C++ to be paid for while the payment sat in lib/Dialect: the
duplicate finders (dup2.sh, dup-windows.sh) were run on lib/Eval and lib/Store, where the work was, not on the whole
tree.  Run them on every C++ directory when a pass needs lines.

### Pass 20 (2026-12-01, from `fbb9f23`): what the OrbStack session of pass 19 found

One session (scratch gaps/orb-linux-gate.sh, 23:0x, stopped after): probes-p19b (pass 19's 15 select cases and
probes-p16's 19 path cases, the fixture made on both sides) against Nix 2.35.4: 27 of 34 identical; difftest 74/74; the
Linux gate of `fbb9f23` (B29): built in 181 s, lang 488/488, exact 461/488 on both schedules, the Mac's numbers.  12 of
the 15 select cases matched Nix as read off eval.cc; the 7 differences:

- a select frame names an attribute as Nix's SymbolStr prints it, quoted when it is not an identifier
  (`'"a.b"'`): selectFrame prints through nixfe::printIdentifier;
- a path with a trailing slash at the end of the input is refused at the last token's start, as Nix's lexer's location
  there (`<INPATH_SLASH><<EOF>>` keeps the PATH token's); with a character after the slash it stays that character's,
  as eval-fail-path-slash already had it (3 probes); the lexer remembers the last token's offset;
- readFile and hashFile of a link to a directory say "file '<target>' is not a regular file" (Nix's source accessor
  after realisePath's full resolution): a `regularFile` step (links followed, the type checked) for both;
- left open: "Did you mean b?" (B46), and `<nix/fetchurl.nix>`'s lambdas shown as `/__corepkgs__/fetchurl.nix` where Nix
  shows `<nix/fetchurl.nix>` (B54).

Paid for by one `nixfe::newOrigin(path, baseDir)` for the three places that made a file's origin field by field.

Result (Mac): exact 461 on both schedules, none lost; mlir 55/0, prims 121/121, fixbugs 27/27, native-check 125/16/0,
confix AGREE; the 145 probes 135, probes-p7 21, probes-p15 43, probes-p16 19, none lost; probes-p19b 27 -> 32 of 34.
C++ 22,396 -> 22,395.

### Pass 21 (2026-12-01, from `312dbce`): "Did you mean ...?" as Nix's Suggestions

Re-analysis: of the 25 misses left after pass 20, B46 is the one design that reaches the most: 3 tests (remove,
undeclared-arg, undeclared-arg-import), probes 105 and 106 of the 145, and probe 7 of p19b; every missing attribute a
user mistypes gets it in Nix.

- lowered/nixeval/Suggest.mlir is Nix's Suggestions::bestMatches(...).trim() and its line in showErrorInfo: the
  Levenshtein distance of the name asked for to each candidate (two rows, Nix's levenshteinDistance), the five least
  (distance, name) pairs within 2 edits in std::set<Suggestion>'s order (names as std::string compares them: bytes
  unsigned, a prefix first), and "Did you mean " + one name or "one of a, b or c" + "?", measured then written.  The
  candidates are symbols a stride apart, so a set's rows and a lambda's formals are read where they lie.
- ErrorText.mlir lays the line out as a record of its own (kind 6: the note's lead, no position, no trailer), after
  the error's position, as Nix's showErrorInfo; EvalError carries it (`hint`), set where Nix sets it: a select that
  misses an attribute (the set's names) and a call with an argument the formals refuse (the formals' names).
- Tested apart from the evaluator: scratch gaps/suggest-test.c links the build's lowered Suggest.o and checks 9 cases
  (one name, two, five of seven, none near, an empty name, no candidates, byte order across UTF-8): 9/9.  Two of its
  first expectations were mine and wrong (`fo` is one edit from `fox`; `e` sorts before `é`); the module was right.
- Paid for by: the parser's two `<|` chains made one (pipeFrom: behaviour checked on four pipe expressions against
  pass 19's binary), trikeshed.series' and alpha's lowerings made one fill (fillSeries; all 60 lowered modules of the
  build byte-identical before and after), the one-use thrower inlined and the hint in EvalError's constructor.

Result (Mac): exact 461 -> 464 on both schedules (remove, undeclared-arg, undeclared-arg-import), none lost, semantic
488/488; mlir 55/0, prims 121/121, fixbugs 27/27, native-check 125/16/0, confix AGREE.  The 145 probes 135 -> 137 (105,
106), probes-p19b 32 -> 33 (7), the others unchanged, none lost.  C++ 22,395 -> 22,389.  Cost: only error paths change,
and a missing attribute or a refused argument is not caught by tryEval (Nix catches throw and assert alone), so a
suggestion is made at most once per failed evaluation (scratch gaps/miss-ab.sh: 2,000 tryEval'd misses stop at the
first in both binaries, 240 M instructions each); the bench workloads (instr-ab.sh against pass 19): nixos-toplevel
19.61 -> 19.48 G, nixpkgs-73 16.27 -> 16.36 G, inside the spread, outputs identical.

Analysis of the analysis: the cost measurement planned for this pass assumed a missing attribute could be caught, which
Nix's tryEval does not do; the measurement that settled the cost was reading what tryEval catches.  A benchmark is
designed from the semantics it measures, not from the code that changed.

### Pass 22 (2026-12-01, from `498999d`): four of Nix's own frames and words; one fill-drain helper

Re-analysis: of the 24 misses, four were one Nix detail each, read off primops.cc and eval.cc: elemAt's wording (2
tests and probe 15 of the 145), CompareValues' frame per list level (lessThan-3), and `__overrides` forced as the rec
set's own attribute (set-override).

- elemAt says Nix's "'builtins.elemAt' called with index N on a list of size M" (B1i's part), in the evaluator and in the
  native arm (graal/.../Native.kt writes mlnix's messages into native programs; native-check caught the copy).
- A comparison that fails inside lists carries "while comparing two list elements" once per list level it came up
  through, as Nix's recursive CompareValues adds it in each catch: CmpOps.mlir counts the levels in the Left's code
  (ceq_deeper: +256 a level; the payload leaves eitherFold through a slot, as a fold yields no Either) and the one throw
  adds the frames.  sort with lessThan as its comparator adds Nix's "while evaluating the ordering function passed to
  builtins.sort" around it.
- `rec { __overrides = e; }` forces e as Nix's ExprAttrs::eval does: "while evaluating the `__overrides` attribute" on its
  type error alone, at the value's own position, no frame of `//` (the parser marks the update nix.overrides, the
  evaluator's node keeps it as a flag, read only when the right side is forced).
- Paid for by composite::drainInto / drainText (Composite/Text.h): the "measure, then write" call of an MLIR fill-drain
  entry, written out by hand six times (errorText, didYouMean, printValue's tsComp, toXML's drain, the prefetch trace's
  line and its save, which also loses an operator new/delete pair); and one optimize() for the two "build the pipeline
  once, run it" copies.

Result (Mac): exact 464 -> 468 on both schedules (elemAt-2, elemAt-3, lessThan-3, set-override), none lost, semantic
488/488; mlir 55/0, prims 121/121, fixbugs 27/27, native-check 125/16/0 with this worktree's own nix-truffle (built
from its graal/; with the main checkout's older one 3 elemAt cases read as wrong: the gate now prefers the worktree's),
confix AGREE.  The 145 probes 137 -> 138, probes-p7 21 -> 22, probes-p15 43 -> 45, others unchanged, none lost.  C++
22,389 -> 22,384.

Analysis of the analysis: the native arm keeps its own copy of the evaluator's messages, which no gap list named:
the lists were drawn from the evaluator's outputs.  A wording change is a change to two programs, and only the
native-check gate sees the second; it also showed the gate had been testing the main checkout's nix-truffle, not the
worktree's.

Pass 22's cost, measured after its commit (instr-ab.sh, 3 rounds, against pass 21): nixos-toplevel 19.51 -> 19.08 G,
nixpkgs-73 16.34 -> 16.28 G, inside the spread, outputs identical; a sort of 60,000 three-element lists with lessThan (the
list comparison CmpOps.mlir's ceq_deeper now passes through) 567 -> 563 M.

### Pass 23 (2026-12-01, from `c30e820`): Nix's usage error and a deprecation warning (B36, B47)

- An unknown hash algorithm is Nix's UsageError (parseHashAlgo): `UsageError`, an EvalError kind, thrown by the one
  hashAlgo; the command prints Nix's "Try 'nix-instantiate --help' for more information." after it.  A failed value's
  rethrow copies an error by its kind, so the kind is in that list too, and the copy now keeps pass 21's hint (a
  re-forced failed select had lost its "Did you mean").
- convertHash's toHashFormat "base32" warns as Nix's parseHashFormatOpt (`"base32" is a deprecated alias for hash format
  "nix32".`), at each parse, as Nix: eval-okay-convertHash's 108 warnings in order.
- Paid for by tools/mlnix.cpp's three argument loops made one `eachArg` (the common options taken first, as before;
  checked: --add-root, an unknown flag's usage line, store --query), and two of this session's own lines tightened.

Result (Mac): exact 468 -> 470 on both schedules (hashString-2, convertHash), none lost; eval-okay exact 160/161; mlir
55/0, prims 121/121, fixbugs 27/27, native-check 125/16/0, confix AGREE.  The 145 probes 138 -> 139, probes-p15 45 -> 48,
none lost.  C++ 22,384 -> 22,380.

The misses left (18): positions Nix keeps on values (B25: blackhole, recursion, scope-5; B27: zipAttrsWith-3, -4), the
parser's decisions (U5: B48 cursed-or, B49 four parse-fail expectation lists), fromTOML's toml11 wording (4), fetchTree
implemented in lib/Corepkgs (2: its frames are the Nix file's), eol-2 (a carriage return as a line end in positions),
toJSON-non-utf-8 (the code line printed with a byte Nix leaves alone), attr-name-type (a computed name shown as its
expression).

### Pass 24 (2026-12-02, from `bedec31`): Nix's forceNoNullByte message, once (B34); a second fill helper

- A NUL in a TOML key or string fails as Nix's (its forceNoNullByte message under toml's "while parsing TOML: error:"):
  TomlScan.mlir now hands over the key's or the string's window (tm_setw) when it fails for a NUL, and the message is
  one `nixfe::nullByteMessage`, which the lexer (B39) and fromJSON spelled out themselves before; fromJSON now decodes
  the string raw and leaves the U+2400 to it.  The scan's own words for those two codes ("key contains a NUL byte",
  "string contains a NUL byte") stay in its blob, unused.
- composite::writeAt / written (Composite/Text.h): "the room an entry may write, then keep what it wrote", spelled out
  at eleven sites (printLiteralString, the path literal's text and lint message, the indented string's pieces,
  baseNameOf, dirOf, jsonFloat, structuredAttrs' JSON, fromJSON's NUL message, fromTOML's messages, printValue's words).
  The prefetch trace of an evaluation is byte-identical between pass 22's binary and this one.

Result (Mac): exact 470 -> 472 on both schedules (fromTOML-keyWithNullByte, -valueWithNullByte), none lost; the string-nul
and fromJSON NUL tests still exact; mlir 55/0, prims 121/121, fixbugs 27/27, native-check 125/16/0, confix AGREE.
Probes unchanged, none lost.  C++ 22,380 -> 22,366.

### Pass 25 (2026-12-02, from `17163e7`): fetchTree's own argument checks; the KIF matching once

Re-analysis: two misses are Nix's fetchTree checks, which run in primops/fetchTree.cc before anything is fetched; mlnix
hands every argument to lib/Corepkgs/flake.nix, so its errors came from inside that file (frames of it, and for a
relative `file:` tarball curl's own "URL rejected" line on stderr).  The 17th miss exact.sh counted
(eval-fail-toJSON-non-utf-8) is not a gap: mlnix writes the raw 0xFF as Nix does, and the suite counts it exact; the
saved output (decoded with replacement by run-lang-tests.py --save) is what differs.

- fetchTreeArgs (StoreBuiltins.cpp), Nix's checks before the corepkg runs: a set's `type` (Nix 2.35.4's "argument
  'type' is missing in call to 'fetchTree'"), each other attribute a string, path, Boolean or integer (Nix's TypeError
  wording), no negative integer ("negative value given for 'fetchTree' argument 'owner': -1"); a string argument that is
  a `file:` tarball (Nix's hasTarballExtension list) with a relative path fails as fetchers/tarball.cc does, under "while
  fetching the input '...'".
- Paid for by KifChase.cpp and KifLean.cpp's second shared part: the matching (Bind, lookup, unify, subst) and the
  ontology's subclass edges (eachSubclass) now in KifTerms.h; mlnix-kif byte-identical on the 11 runs of kif-ab.sh (SUMO's
  Merge.kif among them).

Result (Mac): exact 472 -> 474 on both schedules (fetchTree-negative, fetchTree-relative-path), none lost; mlir 55/0,
prims 121/121, fixbugs 27/27, native-check 125/16/0, confix AGREE; probes unchanged, none lost.  C++ 22,366 -> 22,333.

### Pass 26 (2026-12-02, from `20ba8f7`): a lone CR ends a line; a computed name shown as Nix shows it

- Lines end where Nix 2.35.4's Pos::LinesIterator ends them: at '\n', at "\r\n" (once), and at a '\r' that no '\n'
  follows.  mlnix counted '\n' alone, so a position after a lone '\r' was a column of the line before
  (eval-fail-eol-2: 1:7 for Nix's 2:1) and its code line held the '\r'.  Two places: the lexer's posAt
  (Parser.cpp newlineFrom: one more memchr, over the line just found) and ErrorText.mlir's code lines (a lone '\r' is
  a line end of its `where`).  mlnix-parse over 40,366 files (nixpkgs and test/): output IDENTICAL to the pass-25
  build, best of 5 1.56 s before, 1.55 s after.
- The select frame's computed name: Nix's showAttrSelectionPath evaluates each name and, when that fails, prints the
  name's expression as its show does (`"${key}"`, `"${(f k)}"`, `"${(k)}"` for a quoted one).  mlnix printed
  `"${...}"` (the IR keeps no expression text) and did not evaluate a name the failing step had not reached.  Now the
  frame (a cold path) evaluates the name as getName does, its error dropped, and for one that is no string parses the
  select's source again from the select's position (nixfe::shownNames, Show mode): no cost on any path that does not
  fail.  `${toString 2}` before a failing name now prints as "2", as in Nix.
- Paid for by mlnix-parse's scan/lexer comparison written once (agree), its options made once, and composite::InRow:
  the reads (at, first, last, count) of the three bodies whose cells lie in a row, which each spelled out.

Result (Mac): exact 474 -> 476 on both schedules (eval-fail-eol-2, eval-fail-attr-name-type), none lost; mlir 55/0,
prims 121/121, fixbugs 27/27, native-check 125/16/0, confix AGREE; probes unchanged, none lost.  C++ 22,333 -> 22,331.
The 12 left: B25's three (the recursion's position: an SSA use has no position of its own), B27's two, B35's two
(toml11's excerpt), B48 and B49's five (the parser's decision, U5).

### Pass 27 (2026-12-02, from `4abd7c5`): an error's text chomped as Nix's; toml11's range error (B35); a Symbol quoted

- Nix prints an error as indent(chomp(text)): the whole text's trailing blanks dropped, every line chomped, and a line
  left empty gets no indent; the lead's own space goes with an empty first line ("error:", "…").  mlnix printed a
  message's trailing newline and blanks as they were (`throw "x\n"` printed an empty line after "error: x", as a
  `throw ''...''` message does) and kept "error: " before an empty message.  ErrorText.mlir now composes the message
  that way.  One exception, Nix's: an argument HintFmt colors ends with ANSI_NORMAL, which Nix filters out only after
  chomping, so a message that ends inside one keeps its tail and its last line's indent even when empty (fromTOML's
  "while parsing TOML: %s" over toml11's text, which ends in a newline).  mlnix marks such a message with a final ESC,
  which does not print.
- B35: toml11 4's error for an integer out of range, as Nix 2.35.4 prints it: "too large integer: current max digits =
  2^63" both ways, then its excerpt (" --> fromTOML", the line, a caret after the number "^-- must be < 2^63").
- A Symbol in a message is printed as Nix's SymbolStr prints one (printIdentifier: quoted when it is no identifier):
  `attribute '"2"' missing` (select, getAttr, the evaluator's getAttr).
- Paid for by LexRules.h's matchers over one `run` (the bytes a class accepts) and `segments` (a path's slashes and
  segments): mlnix-parse over 40,366 files IDENTICAL to the pass-25 build, best of 5 1.82 s before, 1.79 s after.

Probes against Nix 2.35.4 (nixref, one OrbStack session started and stopped for it): probes-p27.txt, 22 expressions
(chomping, empty messages, toml11's excerpt at lines 1, 4 and 10, computed names shown and evaluated, fetchTree's
checks, a NUL in a TOML key): 22/22 the same as Nix with and without --show-trace (19/22 before the empty-message
lead and the quoted Symbol were done).

Result (Mac): exact 476 -> 478 on both schedules (fromTOML-overflow, -underflow), none lost; mlir 55/0, prims 121/121,
fixbugs 27/27, native-check 125/16/0, confix AGREE; the older probe sets unchanged, none lost.  C++ 22,331 -> 22,294.

### Pass 28 (2026-12-02, from `25e18de`): hash messages (B21), `++`'s order (B32), findFile's order (B33)

Probes against Nix 2.35.4 (one OrbStack session, started and stopped for it): gaps/probes-p28.txt (15 hash strings),
probes-p28json.txt (28 fromJSON errors, `++`, findFile), probes-p28toml.txt (25 fromTOML errors).

- B21 and the rest of parseHash's errors as Nix's parseLowLevel words them: the digest named without its `algo:` or
  `algo-` prefix, and what it decoded to: "invalid SRI hash 'bad', length 2 != expected length 32", "invalid base16 hash
  '...', length 0 != ..." (Nix's decoder errors are dropped, so an invalid digit decodes to nothing), "invalid nix32 hash",
  "invalid Base64 hash" for a base64-length digest that is not base64, "hash 'REST' has wrong length".  Decoders.mlir's
  base64 decoder now reports 0 bytes for an invalid digest.  probes-p28: 15/15 as Nix (1/15 before).
- B32: `a ++ b` evaluates both operands, then checks each as a list (ExprOpConcatLists): `8 ++ (throw "b")` throws "b".
- B33: builtins.findFile forces every element and realises its path, then the name, then looks it up (prim_findFile).
- `mlnix instantiate --eval '<nix/fetchurl.nix>'` evaluates the embedded corepkg (it failed: "path '/__corepkgs__/...'
  does not exist", also at pass 22's binary); Nix prints <LAMBDA>, as mlnix now does.
- Paid for by Hash.cpp's digests as one table (HashSink's three switches, hashSize, algoName, parseHashAlgo): the four
  digests of "abc" unchanged, sha256 of 300 MB 0.16 s before and after.

New rows: B55 (fromTOML's syntax errors are toml11 4's, with excerpts and hints: 25 probes, none the same yet), B50
widened (fromJSON: 28 probes of nlohmann's messages, 4 the same).  Probe 27 of probes-p15.txt hashes /etc/hosts, which
differs between the Mac and the nixref container: not a gap.

Result (Mac): exact 478/488 on both schedules, none lost; mlir 55/0, prims 121/121, fixbugs 27/27, native-check
125/16/0, confix AGREE; probes-p7 24/25 (22 before), probes-p15 50/52 (48 before), none lost.  C++ 22,294 -> 22,272.

### Pass 29 (2026-12-02, from `177737b`): `//`'s and with's frames at Nix's places (B44, a third of B25)

- Nix's ExprOpUpdate frames each operand's error at that operand's Expr::getPos() (a variable's use; none for a
  literal), and evaluating it forces a variable there.  mlnix framed both at the `//` operator and forced with no
  position.  nix.update now carries `lhs_pos` and `rhs_pos` (the parser's nixPos of each operand, the rule ExprOpNot's
  position already used, now one helper), and the evaluator frames and forces each side there: eval-fail-recursion
  (`a = { } // a`) is exact — its infinite recursion is found at the use of `a`, as in Nix — and probe 116
  (`{ a = 1; } // 1`: a frame with no position) the same as Nix.
- A with's scope is framed at the `with` keyword (Nix's ExprWith::pos), not at the scope expression: nix.with_var
  carries `with_pos`, one per scope; the parser no longer positions a literal scope for it.  Probe 117 the same as Nix.
- Paid for by the hash encoders over composite::writeAt/written (appendBase16, appendNix32, base64Encode); md5 of "",
  sha256 and sha512 of "abc", nix32 and SRI conversions unchanged.

Result (Mac): exact 478 -> 479 on both schedules (eval-fail-recursion), none lost; mlir 55/0, prims 121/121, fixbugs
27/27, native-check 125/16/0, confix AGREE; the 145 probes 141/145 with and without --show-trace (139 before), the
other sets unchanged, none lost.  C++ 22,272 -> 22,266 (TableGen +2).
- Pass 29 follow-up: `//`'s and with's new position properties are read off the op only when an operand is not a set
  yet (forced there) or on the error path, so an evaluated operand costs what it cost before; `with s; a + b` and
  `({ y = 1; } // { x = i; }).x` folded 3,000,000 times: 0.26-0.30 s against 0.27 s for pass 28's binary.  Gates as
  pass 29 (exact 479/488, native-check 125/16/0, the 145 probes 141/145).  C++ 22,266 -> 22,265.

### Pass 30 (2026-12-02, from `6e6a96c`): a strict primop's argument context (B19)

- A primop whose first argument the evaluator forces before calling it (NixPrims' strict operand) lost the context the
  primop's own force puts on an error there: `builtins.bitAnd (throw "x") 1` lacked "… while evaluating the first
  argument passed to builtins.bitAnd".  Now, when that force fails, the evaluator calls the primop on the failed cell:
  its own force rethrows the stored error under its own context, and callPrimOp adds the "while calling" frame, so every
  strict primop says what Nix says without a table of contexts.  (Nix's forceList and forceAttrs put their context on
  the type error alone, so `builtins.length (throw "x")` has none in either.)  probes-p7 25/25 (24 before).
- callPrimOp makes a store error an evaluation error before the one frame is added (tracePrimOp folded in).

Result (Mac): exact 479/488 on both schedules, none lost; native-check 125/16/0; the 145 probes 141/145, p7 25/25,
p15 50/52, p28 15/15.  C++ 22,265 -> 22,258.

### The analysis of passes 24-30, analysed

What the gap lists before pass 24 missed, and why:
- A measurement artifact counted as a gap: exact.sh compared run-lang-tests.py --save's outputs, which decode stderr
  with replacement, so eval-fail-toJSON-non-utf-8 (a raw 0xFF in a code line) was a "miss" from pass 20 to 25 while
  the suite's own TOTAL counted it exact.  Lesson: the number reported is the suite's; a helper's count is checked
  against it before a miss becomes a row.
- A rule found by chasing a single test: Nix's indent(chomp(text)) of error text (every line chomped, the trailing
  blanks dropped, a HintFmt argument's tail kept) surfaced only through fromTOML's range test, yet it changes every
  `throw ''...''` message with a trailing newline.  Lesson: when a fix needs a formatting rule, read the rule whole in
  the reference (error.cc) and probe its other consumers, not only the test that led there.
- A rule found by a probe written for something else: a Symbol in a message prints through SymbolStr, i.e.
  printIdentifier (`attribute '"2"' missing`).  Lesson: probes with odd names (digits, dashes, quotes) belong in every
  message family's probe set.
- A tooling trap: probe-local.sh cd's to the main checkout, so a relative binary path ran that checkout's old mlnix;
  one comparison read 1/15 where the binary under test gave 15/15.  The script now makes the path absolute.
- An incidental find: `mlnix instantiate '<nix/fetchurl.nix>'` failed at least since pass 22; no test runs a corepkg
  from the command line.  Lesson: the CLI's file-argument forms (`<x>`, a directory, `-`, `--expr`) deserve probes of
  their own (new row B56).

Rows this analysis adds: B56 (the command line's argument forms against nix-instantiate's: `-E` with an expression
that begins with '-' is a flag to Nix (probe 113), `<x>`, a directory, stdin) — open.

### Pass 31 (2026-12-02, from `af5dd49`): zipAttrsWith's cells have their function's position (B27)

- Nix's zipAttrsWith forces its function and makes each attribute `App(App(f, name), values)`, whose determinePos is
  f's (a lambda's position); mapAttrs leaves its function a thunk, so its cells have none.  mlnix makes both one
  AttrApp cell and evaluates a lambda literal at once, so the two could not be told apart.  An AttrApp now carries the
  mark (the high bit of `aux`, which holds the name's symbol) when its builtin forced f, and determinePos goes through
  f for a marked cell only: eval-fail-zipAttrsWith-3 and -4 exact, mapAttrs-1..4 still exact.  No memory: the bit was
  free.
- Paid for by forceCell keeping an App or AttrApp cell whole while it is called (one copy put back if the call throws,
  instead of each field saved and restored); `map` over 3,000,000 elements folded: 0.26-0.27 s before and after.

Result (Mac): exact 479 -> 481 on both schedules (zipAttrsWith-3, -4), none lost; mlir 55/0, prims 121/121, fixbugs
27/27, native-check 125/16/0, confix AGREE; every probe set unchanged, none lost.  C++ 22,258 -> 22,254.  The 7 left:
B25's two (blackhole, scope-5) and the parser decision's five (U5: B48, B49).

### Pass 32 (2026-12-02, from `6fb0660`): corepkgs named as Nix names them (B54)

- Nix's corepkgs accessor shows its files as `<nix/fetchurl.nix>`: in a printed lambda («lambda @ <nix/fetchurl.nix>:2:1»)
  and in an error's position.  mlnix showed `/__corepkgs__/fetchurl.nix`.  The origin of a corepkg is now named so (its
  path, which relative imports read, stays); the code lines still print (the source is found by the origin's name).
  probes-p19b 34/34 (33 before).
- Paid for by `mlnix store --query`'s two copies of "its path info, or 'path ... is not valid'" made one.

Result (Mac): exact 481/488 on both schedules, none lost; mlir 55/0, prims 121/121, fixbugs 27/27, native-check
125/16/0, confix AGREE; the 145 probes 141/145, p7 25/25, p15 50/52, p19b 34/34.  C++ 22,254 -> 22,253.

### Pass 33 (2026-12-02, from `0158ea9`): ceil and floor of an integer (B10); Nix's stderr filter

Probes against Nix 2.35.4 (one OrbStack session, started and stopped for it): gaps/probes-p33.txt, 15 ceil/floor cases.
- B10: Nix 2.35.4 rounds an integer argument of ceil and floor through a double and refuses one that does not come back
  the same ("Due to a bug (see https://github.com/NixOS/nix/issues/12899) a loss of precision occurred in previous Nix
  versions because the NixInt argument 9007199254740993 was rounded to 9007199254740992.", and "... caused undefined
  behavior ..." for one out of range); mlnix returned the integer.  A float out of range is named as Nix's boost::format
  writes a double ("1e+30", not "1000000000000000019884624838656.000000").
- Nix's logger writes an error through filterANSIEscapes when stderr is no terminal: '\r' and '\a' dropped, and a tab
  out to the next multiple of 8 of the width written so far in the whole text (a newline counts 0: the two tabs of the
  probes became 6 and 3 spaces).  mlnix's errorText now does the same after ErrorText.mlir composes.  (An escape
  sequence a user's string carries is not filtered yet.)
- Paid for by the file-type names (typeName, readDir's entry types) as one rule and Hash::to_string without its switch.

Result (Mac): exact 481/488 on both schedules, none lost; mlir 55/0, prims 121/121, fixbugs 27/27, native-check
125/16/0, confix AGREE; probes-p33 15/15 both ways (5/15 before), every other set unchanged.  C++ 22,253 -> 22,246.

### Pass 34 (2026-12-02, from `8ae706f`): an argument that looks like a flag is one (B56, part)

- nix-instantiate takes every argument that begins with '-' as a flag, `-E` included (it takes no argument of its own):
  `nix-instantiate --eval -E '-"a"'` is "error: unrecognised flag '-"a"'" and "Try 'nix-instantiate --help' for more
  information.".  mlnix evaluated it.  Now the same, and a usage error names the command a subcommand stands for
  (nix-instantiate, nix-build) instead of mlnix.  The 145 probes 142/145 with and without --show-trace (141 before);
  the three left are B50's two and B55's one.
- An expression that begins with '-' is written in parentheses, as with Nix (`-E '(-1)'`).

Result (Mac): exact 481/488 on both schedules, none lost; fixbugs 27/27; probes-p15 50/52, p19b 34/34.  C++ 22,246 ->
22,245.

### Pass 35 (2026-12-02, from `2131b9c`): fromJSON refuses and words its errors as Nix 2.35.4's nlohmann does (B50)

Reproduced first with a corpus, not only the 28 probes: scratch gaps/b50/gen.sh writes 183 texts (literals, numbers, strings,
escapes, control bytes, UTF-8, a BOM, structures, line ends), and an oracle compiled against nlohmann 3.12 (b50/oracle.cpp,
Homebrew's header-only library; it agrees with Nix 2.35.4 on all 30 of probes-p28json) gives each its words.  Before:
22 of the 211 (183 + the 28) the same; 39 texts were a value in mlnix and an error in Nix, 2 the reverse.
- Nix's fromJSON is nlohmann's sax_parse with json-to-value.cc's handler.  mlnix's reader (JsonRead.mlir) took `-` and
  `-.` as 0, `1.`, `1e` and `01` as 1 (nlohmann reads `0`, then a second number), a surrogate half alone or a high half
  followed by another escape as three bytes, and an ill-formed UTF-8 byte as itself; it refused a UTF-8 BOM, which
  nlohmann skips.  It now refuses what nlohmann refuses: faults 17 (a number nlohmann's scan_number refuses) and 18 (an
  ill-formed UTF-8 byte, by scan_string's table), 12 widened to a half not in a pair, 16 (a float strtod makes infinite:
  out_of_range.406); the bridge skips a BOM.
- The words are nlohmann's state, which the reader keeps nowhere (the column as nlohmann counts it, the token string since
  the last string or number began, the parser's context and what it expected).  lowered/nixeval/JsonError.mlir is
  nlohmann's lexer and parser (lexer.hpp's get/unget, scan_string, scan_number; parser.hpp's sax_parse_internal and
  exception_message), run over the text on the error path only, once for the words' size and once to write them
  (composite::drainText: the words can hold most of the text, so their room is their size, not 8x the text).  A run of a
  string's plain bytes is read at once there (je_run).  nixev_json_what and its 14 fixed strings are gone.
- The reader's string loop reads a 256-byte table (js_plain) instead of four compares, and its UTF-8 check stays out of
  line (`llvm.no_inline`; `no_inline` alone does not survive convert-func-to-llvm, the `llvm.` prefix does): inlined, its
  constants were set up on every string's entry.  The checks cost +2.1% instructions on the benchmark below with the
  check inlined, +1.5% out of line, -0.2% with the table.
- scripts/confix-check.cc's oracle was the reader before this one, copied (B58): its 17 million cases held JsonRead.mlir
  to that reader's leniency.  The oracle is now nlohmann's sax_parse with Nix's JSONSax rules (an unsigned integer above
  INT64_MAX and a NUL in a string or a key are its errors, of equal keys the last kept), and the copied reader is
  deleted (C++ -112).  A text with a NUL byte is out of the domain (readFile refuses such a file; nlohmann takes a NUL
  as the end of the text).  test/mlir/confix-checked.mlir gains the faults 17, 12 (a low half alone) and 18.

Result (Mac): 211 texts against nlohmann 3.12, 211/211 (22 before); probes-p28json 30/30 against Nix 2.35.4 with and
without `--show-trace` (4 before); the 145 probes 144/145 both ways (142 before; the one left is B55's); confix-check
17,019,387 cases, 0 mismatches (803 s), and under AddressSanitizer and UBSan 1,612,027 cases, 0 mismatches; exact
481/488 on both schedules, none lost; mlir 55/0; prims 121/121; fixbugs 27/27; native-check 125/16/0; confix AGREE;
p7 25/25, p15 50/52, p19b 34/34.  C++ 22,245 -> 22,132.
Bench (scratch gaps/p35: a 43 MB text of 200,000 objects, `builtins.length (builtins.fromJSON (builtins.readFile ...))`,
mlnix.p31pre, whose reader is the one before, against this build, 7 alternations): 5.394 -> 5.381 G instructions
(-0.2%), 0.331 -> 0.330 s; a second series under load ~9, 5.440 -> 5.421 G.  The same text with `]` appended (an error
at its end): 3.17 -> 8.82 G instructions, 0.33 -> 0.59 s, RSS 472 -> 516 MB (B57); the old words were wrong ("syntax
error while parsing value - syntax error while parsing value - unexpected trailing content; ...").
OrbStack session (started and stopped for it, gaps/orb-p35b): the 211 texts against Nix 2.35.4 itself, full stderr,
stdout and status with `--show-trace`, 211/211 (refs archived as p35json); difftest 74/74; the Linux gate of `6099623`
(nix build in nixref: 81 s, 0 warnings) lang 488/488, exact 481/488 on both schedules.

What the gap list missed, and why: B50 was written at pass 28 as a wording gap, measured by 28 probes, and it hid 41
texts where one side gave a value and the other an error.  Four of the 28 were already such texts (`1.`, `-`, `01`,
`1e`: a value in mlnix), counted among the wording differences because the row's measure was "the same or not".  The
probes were taken from nlohmann's list of messages, so each was written to fail; few were neighbours of the grammar's
edge that might not fail.  And the one exhaustive check, confix-check, compared JsonRead.mlir with a copy of the
reader it replaced, so it certified that reader's leniency 17 million times.  Lessons: a differential check's oracle
is the reference, never the code it replaced (B58); a probe set for an error family holds texts on both sides of the
edge, valid and invalid neighbours; and a difference is classed (value vs error, error vs value, words) before it is
filed under a row.  New rows: B57 (the error path's two reads), B58.

### Pass 36 (2026-12-02, from `a4dbadf`): fromTOML takes and refuses what toml11 4 does (B59)

The lesson of pass 35 applied to fromTOML before its words (B55): a corpus on both sides of the grammar and the
reference library as the oracle.  toml-test 1.5.0's TOML 1.0.0 list (182 valid and 371 invalid files; 9 hold a NUL byte,
out of the domain: readFile refuses them on both sides) and an oracle built on toml11 4.4.0 (scratch b55/toml-oracle.cpp:
Nix 2.35.4's fromTOML.cc, `toml::parse(stream, "fromTOML", toml::spec::v(1, 0, 0))` and its visit, which refuses dates
and times and a NUL; the values dumped as Nix's toJSON dumps them).  Its words match Nix's on probe 1 of p28toml.
Before: 160 both values, 328 both errors, 56 values in mlnix that are errors in Nix, none the reverse.
- What a comment or a string holds as itself is toml11's: a tab, ' ' to '~' and well-formed UTF-8 of a scalar value
  (TomlScan.mlir's tm_char: 19 files with control characters, DEL or a lone CR, 6 with ill-formed UTF-8); new codes 33
  ("control character in string") and 34 ("invalid UTF-8"), 1 for a comment as before.
- A \u or \U escape is a scalar value (5 files: surrogates, past U+10FFFF).
- A float is TOML 1.0.0's grammar, checked on the token before strtod reads it (tm_floatok: 16 files: `03.14`, `.5`, `1.`,
  `1.e2`, `3.e+20`, `1e_23`, `1_e2`, `1.2_e2`, signed forms).
- A multi-line string is no key (2 files).
- Tables (TomlTables.mlir, 8 files): a table made by a dotted key is marked (defined 2), so a [header] naming it is
  refused (31) as one naming a [header]'s table is; and a dotted key enters only a table a dotted key made (toml11's
  "reopening a table using dotted keys": a table a header defined or implied, an inline table).  Eleven more cases
  written to probe the rule's edges agree with the oracle (a header may pass through a dotted table and add a new one
  under it; `a.b = 1` then `[a.c]`; an inline table closed to both).
- The checks cost: +25.8% instructions on a 4.5 MB TOML benchmark (20,000 tables, scratch gaps/p36/bench.toml) with a
  call per string byte, +2.2% with a table of the plain bytes (tm_text), and -0.4% once a run of plain bytes is passed
  (and copied) at once (tm_run): 0.815 -> 0.811 G instructions, 0.070 s both, the values byte-identical.
- Paid for by tomlFail folded into nixev_tt_fail, its one caller's wrapper (C++ -4).

Result (Mac): toml-test 1.0.0 classes 160 both values, 384 both errors, 0 taken, 0 refused; values 159/160 (the one
left: the oracle reads `5e+22` through libc++'s istream as 4.9999999999999996e+22, a Mac artifact; Nix on Linux reads it
with libstdc++, correctly rounded, as mlnix's strtod does: to confirm in the next session); exact 481/488 on both
schedules, none lost; mlir 55/0; prims 121/121; fixbugs 27/27; native-check 125/16/0; confix AGREE; the 145 probes
144/145; p28 15/15; p28toml 0/25 (B55, unchanged).  C++ 22,132 -> 22,128.
OrbStack session (gaps/orb-p36, started and stopped for it): the 544 files through Nix 2.35.4 itself (`builtins.toJSON
(builtins.fromTOML (builtins.readFile ...))`): by status 160 both values, 384 both errors, 0 taken, 0 refused; values
159/160, the same one, so the Mac-artifact reading above was wrong: Nix prints 4.9999999999999996e+22 too, and the
difference is not the parse at all.  The double is the same on both sides (`5.0e22 == 4.9999999999999996e+22` in mlnix);
nlohmann's dump writes it with grisu2, which is not always the shortest, and mlnix's toJSON writes the shortest digits
that read back (new row B60).  difftest 74/74; the Linux gate of `a7f53b6` built in 98 s, exact 481/488 both schedules.

What the gap list missed: B55 was filed as a wording row and its 25 probes all failed on both sides; the acceptance
classes had never been measured for fromTOML (pass 35's lesson, applied one pass later).  The oracle needs one more
caution than nlohmann's: toml11 reads floats and integers through C++ streams, so an oracle on the Mac (libc++) can
differ from Nix on Linux (libstdc++) in the last bit; a value difference is checked on Linux before it becomes a row.
(It was: on Linux the difference stayed, and its cause was the printing, B60.  Lesson: a difference in a value printed
through a second component is bisected (the value compared as a value, `==`, before its text) before a cause is named.)

### Pass 37 (2026-12-02, from `bbbe524`): toJSON's floats as nlohmann writes them (B60)

- Nix 2.35.4 writes every JSON float (builtins.toJSON, `--json`, a structured-attrs derivation's `__json`, so a .drv's
  bytes and its store path) with nlohmann's dump: grisu2's digits, then format_buffer.  mlnix's JsonFloat.mlir wrote the
  shortest digits that read back, by an snprintf "%.*e" and a strtod per precision (up to 17 of each).  grisu2 is not
  always the shortest: of the 80,919 short decimals m.0eK (m 1..999, K -40..40) 540 differed (5e22: Nix
  `4.9999999999999996e+22`, mlnix `5e+22`), and 459 of 99,999 random doubles.
- JsonFloat.mlir is now grisu2 itself (to_chars.hpp): compute_boundaries (m- and m+, the closer lower boundary at a
  power of two, normalized by llvm.intr.ctlz), the cached power for m+'s exponent (79 entries; k from 78913 / 2^18),
  diyfp::mul as the upper half of `arith.mului_extended` rounded half up (the low half's top bit), grisu2_digit_gen (the
  integral part's digits by powers of ten, then the fraction's, each stopping at the first remainder within delta) and
  grisu2_round; format_buffer's layout as before.  The digits are written at `into` + 40, so the bridge's snprintf
  callback and its scratch buffer are gone (jsonFloat is one line).
- scripts/confix-check.cc gains toJSON's float against nlohmann's dump (random bits: subnormals, extremes, NaN and the
  infinities; m e k for m to 999 and k from -330 to 310); numbers-check.cc's check of the old "%.*e" exponent parse
  goes with the code it checked.

Result (Mac): byte-identical to nlohmann 3.12's dump on 80,919 short decimals, 400,000 random doubles and 50,000
subnormal products (scratch b60); confix-check 14,445,507 cases (10,640,359 of them floats), 0 mismatches, and
2,098,055 under AddressSanitizer and UBSan, 0; numbers-check 30,617,661, 0; exact 481/488 on both schedules, none lost;
mlir 55/0; prims 121/121; fixbugs 27/27; native-check 125/16/0; confix AGREE.  toJSON of 300,000 floats (f2.nix):
15.11 -> 5.16 G instructions, 1.40 -> 0.54 s (the parse alone is 4.6 G).  C++ 22,128 -> 22,124.

What the gap list missed: the one value pass 36 left was blamed on the oracle's libc++ (a Mac artifact) without a
test; the session showed Nix printing the same digits as the oracle.  The lesson is in pass 36's note; and one more:
when a format is a library's (nlohmann's dump, toml11's words), the reference is that library's algorithm, read in its
source, not a property it seems to have ("the shortest round trip").
OrbStack session (gaps/orb-p37, started and stopped for it): probes-p37 7/7 the same as Nix 2.35.4 (the three lists of
200,000 floats through toJSON, a structured-attrs derivation's drvPath with floats in it, nested sets and lists, signed
zeros and subnormal products); difftest 74/74; the Linux gate of `75a87dc` built in 115 s, exact 481/488 both
schedules.

### Pass 38 (2026-12-02, from `75a87dc`): the parser's words as bison's (B49), the cursed `or` (B48)

A probe set of the lexer's and parser's edges (scratch gaps/probes-p38lex.txt: 219 expressions of numbers, identifiers,
paths, strings, comments, operators, bindings and formals) run through Nix 2.35.4 in one OrbStack session (gaps/orb-p38,
refs archived), then on the Mac: 210 the same, 9 not.  With probes-parse (30, from pass 26's set; 10 the same) and the
four parse-fail tests and eval-okay-deprecate-cursed-or (B48, B49), every difference was a rule of Nix's parser.y or
lexer.l that the hand-written parser had not followed; none needed U5's decision (replacing the parser):
- bison's expected lists: after a set's bindings `'inherit'` (`'inherit' or '}'` in a `rec` set; `'in' or 'inherit'`
  after a let's), after an attrpath `'.' or '='`, in formals `'}' or ','` and `identifier or '...' or '}'`, after
  formals `':' or '@'`, in an indented string `indented string or '${' or end of an indented string`.
- `{ x }` is formals whatever follows (bison commits there), so `{ x }` alone wants `':' or '@'`.
- a byte no rule of the grammar uses (`'a`, `~a`, `$`, `%`, ...) is `invalid token`, not the character.
- `./a//b`: the lexer reads `./a/` and then `/b` as a string part, and the grammar wants `${` between two texts: the
  error is placed where Nix's lexer stashed its PATH_END (at the path's start when it ends the input, else at its last
  text); a third text (`./a//b//c`) is refused at the second.
- the cursed `or` (B48): Nix's warnIfCursedOr for an argument, a list element or a select's default, worded in
  TextParts.mlir (nixfe_ts_cursed: the snippet with getSnippetUpTo's line joining); the `or` variable is placed at its
  select's start, as Nix's (`let a = 1; in a or`: 'or' undefined at 1:15).
Paid by folding fmtPos (2 uses), expectChar's branches and looksLikeFormals (whose deepest look is now 2 tokens) (C++
22,124 -> 22,120).

Result (Mac): exact 481 -> 486/488 on both schedules (eval-okay-deprecate-cursed-or, parse-fail-undef-var-2,
-unexpected-ellipsis, -unexpected-float, -unexpected-int; left: B25's blackhole and scope-5); probes-parse 10 -> 30/30;
probes-p38lex 210 -> 217/219 (the two left are the session's environment, not mlnix: `<.>` finds nixref's channel in
NIX_PATH, `1/2` is under /work there); the 145 probes 144/145; p7 25/25, p15 50/52, p19b 34/34; mlir 55/0; prims
121/121; fixbugs 27/27; native-check 125/16/0; confix AGREE.  The parse corpus (scripts/parse-corpus.py, old
mlnix-parse against new): nixpkgs' 39,646 files IDENTICAL, 1.83 -> 1.80 s; test/'s 720 files differ only in the
12 error messages above.

What the gap list missed: B48 and B49 were parked as "the parser's decision (U5)" since pass 18, as if matching bison's
words needed bison.  Each was one rule read in parser.y or lexer.l.  Lesson: a row parked on a design decision is
re-read against the reference's source before it stays parked; the decision is rarely what the difference needs.
OrbStack session (gaps/orb-p38b, started and stopped for it): probes-parse 30/30 against Nix 2.35.4 itself; difftest
74/74; the Linux gate of `0bb2974` built in 126 s, exact 486/488 on both schedules (the same two left: B25).

### Pass 39 (2026-12-02, from `841d6f2`): the language suite exact, 488/488 (B25's last two)

eval-fail-blackhole and eval-fail-scope-5 differed only in where `infinite recursion encountered` points.  Nix's
ExprVar::maybeThunk binds a binding (or a formal's default) that is a variable to the variable's own cell when that cell
already exists, so a cycle `x = y; y = x;` is one cell and the black hole is met at the first reference the evaluation
re-enters (`y` in `x = y`, 3:7); mlnix made every alias a zero-argument apply, a cell of its own, so the cycle closed at
the other binding (4:3).  Now:
- the parser's finalizeGroup visits a rec set's or let's members in source order (Nix's symbols, approximated: the
  order a file defines its names in): a member whose value is a sibling defined before it is that sibling's SSA value
  (one cell); one defined after it, or itself, gets the identity apply at the reference, not at the binding.
- a formal whose default is a variable bound before the formals are, or a formal named before it, is that cell when
  the argument lacks it (makeCell: the argument's attribute, or the default's cell; sharedDefault, read once per op).
  Its op is placed at the default's reference (`x ? y`: the `y`), where Nix's black hole points.
- Paid by the default system as a configure-time definition (tools/CMakeLists.txt, as Nix's SYSTEM; 15 lines of
  preprocessor branches gone), Pos's ordering for the parser's comparisons, and the remap loop folded (C++ 22,120 ->
  22,119).

Result (Mac): exact 486 -> 488/488 on both schedules; semantic 488/488; mlir 55/0; prims 121/121; fixbugs 27/27;
native-check 125/16/0; confix AGREE; the 145 probes 144/145; p7 25/25, p15 50/52, p19b 34/34, parse 30/30, p38lex
217/219; the parse corpus (40,366 files) IDENTICAL.  The two bench workloads (instructions retired, load ~25 from other
tracks, 2 x 3 alternations, outputs identical): nixos-toplevel 20.658 -> 20.648 G and 20.615 -> 20.648 G, nixpkgs-73
17.078 -> 17.063 G and 17.019 -> 17.022 G: within noise.  Semantics checked on 10 binding forms (forward and backward
siblings, chains of defaults, the @-argument, outer variables, a given argument over its default).

What the gap list missed: B25 was written at pass 20 as "a word of every Bindings, or the node kept beside the
Blackhole tag", a memory cost to measure, and so it waited.  The difference was neither: it was which cell a variable
binding is, and Nix's rule for that is six lines of ExprVar::maybeThunk.  The same lesson as pass 38: a row's proposed
fix is a hypothesis; the reference's source is read before the row waits on it.
OrbStack session (gaps/orb-p39, started and stopped for it): the 145 probes 144/145 against Nix 2.35.4 itself; difftest
74/74; the Linux gate of `be00843` built in 443 s (load ~25), exact 488/488 on both schedules.  (The gate script said
rc=1: its last line greps the misses and grep exits 1 when there is none; it now exits 0 unless the build fails.)

Re-analysis after pass 39 (the recursion step).  What is still measurably open, by evidence:
- B55, fromTOML's words: 384 invalid TOML files whose stderr Nix 2.35.4 gave (refs p36toml); toml11 4's parse
  errors come from 104 sites in parser.hpp with about 60 distinct titles, often two error blocks and carets of a
  location's width ("^^^^-- inserting this", "reached EOF").  The pass-35 recipe applies (the reference's parser on the
  error path only, as JsonError.mlir is nlohmann's); it is the largest open row by size.
- B8, the Graal arm: still 123/147 (eval-okay, unchanged since f2737bf).  Of the 24: 13 refusals of builtins it does not
  have (derivation 4, derivationStrict, toXML 2, convertHash, fromTOML, scopedImport, parseFlakeRef, flakeRefToString,
  path, findFile, a path in a string), and 11 wrong answers, the worse kind: positions (attrpos-routes,
  inherit-attr-pos, getattrpos, getattrpos-functionargs: unsafeGetAttrPos gives null), string context (context,
  jit-strings, jit-values, substring-context) and print.  A Kotlin pass in graal/.
- B57 (fromJSON's error path, 2.8x the reader on a 43 MB text), B52 (a throw through selects), B17 (the GC's last line),
  B40 (download words; the probe must stay on the machine), B56's other argument forms, B29b (the Linux gate's test
  scope).  p15's 2 left are B40's and a store path of /etc/hosts, whose bytes differ between the Mac and nixref.
- Stale rows found: B1d and B1f (the language suite's misses) are closed by pass 39's 488/488; B15's doc line waits for
  a commit that cuts C++.

### Pass 40 (2026-12-02, from `ba10346`): every pure builtin on edge values against Nix 2.35.4 (B61; B62, B63 found)

The probe sets so far were each written for one error family, and the language suite is exact, so this pass measured
the builtins as a whole: probes-p40prim (scratch gaps/p40/gen.sh, 11,942 expressions: each unary primop on 33 values,
each binary one on 15 x 15, each ternary one on 6^3, then regex, hashes, versions, strings, numbers, sorting and
printing), its references made inside nixref in one `docker exec` with 6 parallel loops (scratch gaps/batch-ref.sh,
orb-batch.sh: 216 s for the 11,942, where one exec a probe would take hours), compared on the Mac in parallel and
classed (gaps/batch-local.sh: value vs error, error vs value, wrong value, stdout, words).  126 differed.
- showType names a primop, as Nix's showType(Value) does: "the built-in function 'add'", "the partially applied
  built-in function 'map'" (ShowType.mlir walks a partial application to its primop; the words are made when the
  primop is registered).  40 of the 126; the Graal arm's showType (Values.kt) says the same, nix-truffle rebuilt.
- builtins.warn's text goes through Nix's showErrorInfo (indent(chomp(text)) after "evaluation warning: "; an empty
  text prints an empty line); unsafeGetAttrPos of an attribute in a «string» or «stdin» expression is null (Nix's
  mkPos: a source file's position only); convertHash's unknown format is a usage error (the "Try '... --help'" line);
  the float multiplication's first-operand context ("while evaluating the first of the multiplication", Nix's
  words); flakeRefToString's missing type is Input::fromAttrs's message; appendContext forces and fails at each
  attribute's own position with Nix's contexts.
- Paid by nixsys::cwd() for five hand-written getcwd buffers (Os.h) and cwdPath gone (C++ 22,119 -> 22,117).

Result (Mac): probes-p40prim 126 -> 26 differ (5 parseFlakeRef values where Nix errs: B62; 15 «thunk» printing: B63;
6 TOML words: B55); the 145 probes 144/145, p7 25/25, p15 50/52, p19b 34/34, parse 30/30, p38lex 217/219 (unchanged);
p36toml 181 -> 182/544 (B55's words); exact 488/488 on both schedules; mlir 55/0; prims 121/121; fixbugs 27/27;
native-check 125/16/0 with the worktree's nix-truffle rebuilt; truffle eval-okay 123/147 (B8, unchanged); confix AGREE.
New rows: B62 (probes-p40flake, 138 expressions with Nix 2.35.4's refs: 67 differ, 52 of them a flake reference
mlnix takes and Nix refuses), B63.

What the gap list missed: a whole class.  Every probe set before this one was written from a message or a test, so
it measured the errors someone had thought of; a generated cross product of every builtin and a fixed list of values
found 100 differences in an afternoon's probes, and the flake set built on it found 52 references that mlnix accepts
and Nix refuses.  Lesson: after a family is exact, sweep the neighbours mechanically (every builtin x every value
kind) before writing the next targeted set; references are cheap once the container runs the list itself.

### Pass 41 (2026-12-02, from `43afbd7`): parseFlakeRef as Nix's parseFlakeRefWithFragment (B62, part)

- builtins.parseFlakeRef took any text as a reference: `a.b`, `_a`, `a b` and `` as flake ids, `./a` and `.` as paths
  against the working directory, `x:y` as an id, `a?b=c` with a parameter, `a#b` dropping its fragment.  Nix's order
  is the flake-id form first ([a-zA-Z][a-zA-Z0-9_-]* and an optional /ref-or-rev, then a fragment), then a URL with a
  scheme, then a path, which with no base directory (builtins.parseFlakeRef gives none) must be absolute.  An input
  that refuses its URL throws BadURL, which the URL step catches, so the reference ends as "flake reference '...' is
  not an absolute path"; an indirect reference in the id form throws its own words ("in flake URL 'flake:a/b/c', 'c'
  is not a commit hash", "GitHub URL 'flake:...' is invalid").  FlakeRefOps.mlir now does each step: a 256-byte class
  table (fr_cls: the id's, the ref's, hex, the scheme's, the fragment's and git's forbidden bytes), the indirect
  input's segments with isLegalRefName's rules, github's query keys and its duplicate rev/ref, `hg` named `hg`, a
  plain http/https/file URL a tarball, and the refusals' words written by the entry (fr_err) for the bridge to throw.
- The working directory left parseFlakeRef (nixev_flake_canon, a C++ callback, is gone): the nix command's call of
  cli.nix now passes `cwd = ./.` (ToolOpts.mlir's word), and cli.nix makes a path installable absolute there, as Nix's
  CLI hands its parser a base directory.  `nix eval .#x`, `..#x`, an absolute path and `path:` checked by hand on a
  scratch flake (41, 42, 41, 42, 41 as before).

Result (Mac): probes-p40flake 67 -> 25 differ (all 25 flakeRefToString's inputFromAttrs checks, and `%zz` in a
query); probes-p40prim 26 -> 21 (15 B63, 6 B55); the 145 probes 144/145, p7 25/25, p15 50/52, p19b 34/34, parse 30/30;
exact 488/488 on both schedules; mlir 55/0; prims 121/121; fixbugs 27/27; native-check 125/16/0.  C++ 22,117 ->
22,112.

### Pass 42 (2026-12-02, from `fa97bc9`): the operators and constructs on edge values (B64)

The Linux gate of `fa97bc9` (OrbStack, gaps/orb-p41): built in 157 s, exact 488/488 both schedules, difftest 74/74,
probes-p40flake 113/138 against Nix itself (the Mac's 25).  Then pass 40's sweep for the language itself:
probes-p42ops (scratch gaps/p42/gen-ops.sh, 5,331 expressions: each binary operator on 17 x 17 values, each unary
construct (!, -, select, or-default, has-attr, interpolation, with, if, assert, a call, a pattern call, dynamic
attributes, inherit, rec) on 33, and 130 targeted ones), references in nixref (22 s).  104 differed (B64).
- A dynamic attribute's name is forced and refused at the attribute's own place (Nix's DynamicAttrDef pos, where its
  path begins), not at the name's expression: `positions` of nix.attrs now holds them after the names' (NixOps.td).
- A list operand's position is its first element's, or none for an empty list (ExprList::getPos): `[ ] // x` and
  `null // [ ]` print no "at" under the update's context, as Nix.
- lessThan compares Nix's value types: a lambda and a primop are both nFunction, so comparing them is "values of that
  type are incomparable", not "cannot compare ... with ..." (CmpOps.mlir folds the three function tags).
- Paid: the literal re-positioning of an interpolation's parts was dead (each part's errors use part_pos) and went;
  C++ 22,112 -> 22,108.

Result (Mac): probes-p42ops 104 -> 31 differ, none a semantic difference: 14 values and 10 words name the working
directory (nixref's /work against the Mac's) or __nixPath, 2 the first unreadable file of `/` (copying the root into the
store), 5 B63; probes-p40prim 21, p40flake 25, the 145 probes 144/145, p7 25/25, p15 50/52, p19b 34/34, parse 30/30,
p38lex 217/219 (all unchanged); exact 488/488 on both schedules; mlir 55/0; prims 121/121; fixbugs 27/27;
native-check 125/16/0; the parse corpus IDENTICAL.

B63 (an unforced lambda literal prints «thunk») is left for a run with a quiet machine: it defers a lambda cell on the
evaluator's hot path and is measured on the bench workloads first (load ~8-40 all day).
OrbStack session (gaps/orb-p42g, started and stopped for it): the Linux gate of `8712e7d` built in 85 s, exact 488/488
on both schedules; probes-parse 30/30 against Nix 2.35.4 itself; difftest 74/74.  Refs archived: p40prim, p40flake,
p42ops (the skill's probe-refs-nix-2.35.4.tgz, 57,467 entries).

### Pass 43 (2026-12-02, from `6a1c86d`): how values print, against Nix 2.35.4 (B65)

probes-p43print (scratch gaps/p43/gen-print.sh, 105 values: scalars, every escape, attribute names that need quoting,
nesting, sharing and cycles, errors inside, functions, derivations, corepkgs) under four flag sets (lazy --eval,
--strict, --json, --xml), references from one OrbStack session (gaps/p43/orb-print.sh).  Before: lazy 5, strict 1,
json 2, xml 11 differ (B65).
- `--xml` (and builtins.toXML) of a cyclic value crashed mlnix: the walk recursed on the machine stack until a bus
  error, where Nix stops at max-call-depth (its printValueAsXML takes a call-depth level per value) after 40,007 lines.
  XmlWalk.mlir now carries the room max-call-depth leaves (xw_value refuses at none, its children get one less), and
  the bridge closes the elements still open when an error unwinds, as Nix's XMLWriter does when it is destroyed: the
  same 40,007 lines and the same error.
- A corepkg's file is /X in data, as Nix's source accessor names it (<nix/X> and «nix-internal»/X are how errors show
  it): unsafeGetAttrPos, toXML's path= and __curPos (dataFile, Eval.cpp).
- Paid: the two marker passes (nix-inline-values, nix-promotions) are one template, nixsys::cwd() for two more getcwd
  buffers (LocalStore, Prefetch), nixev_xw_lambda writes its record directly; C++ 22,108 -> 22,105.

Result (Mac): print xml 11 -> 1, lazy 5 (B63: an unforced lambda literal is <CODE> in Nix), strict 1 and json 2 and
xml 1 (the working directory and `/`'s first unreadable file): none left that is mlnix's; probes-p42ops 31,
p40prim 21, p40flake 25, the 145 probes 144/145, p7 25/25, p15 50/52, p19b 34/34, parse 30/30 (unchanged); exact
488/488 on both schedules; mlir 55/0; prims 121/121; fixbugs 27/27; native-check 125/16/0.
OrbStack session (gaps/orb-p43g, started and stopped for it): the Linux gate of `2d987ac` built in 73 s, exact 488/488
on both schedules; probes-p43print (--strict) 104/105 against Nix 2.35.4 itself (`./a`: nixref's /work); difftest
74/74.  Refs archived: p43print (four flag sets).

### Pass 44 (2026-12-02, from `d1366bb`): flakeRefToString as Nix's Input::fromAttrs and toURL (B62, closed)

The 25 flake references left at pass 41 were flakeRefToString's, Nix's Input::fromAttrs, the scheme's inputFromAttrs
and its toURL.  FlakeRefOps.mlir's new fr_check runs their checks in Nix's order before the text is written: the first
attribute (in key order) the scheme's allowedAttrs lacks ("input attribute 'x' not supported by scheme 'indirect'"; the
table fr_aw/fr_am names each attribute and the schemes allowing it), a required one missing ("input attribute 'owner'
is missing", then repo; path, url, id), an indirect id that is no flake id, and toURL's narHash for github-like and
tarball/file ("hash 'x' is not SRI").  The messages are fr_msg's combine (blob words 75-80) drained at `into`.
- A tarball or file input writes its url alone (Nix's toURL is the url itself): no `tarball+`/`file+` prefix.
- `hg` is Nix's scheme name (mercurial's); `type = "mercurial"` is an unsupported scheme, whose refusal is Nix's
  "cannot show unsupported input '<the attributes' JSON>'" (the bridge writes the JSON with printValueAsJSON).
- Paid in Formats.cpp's two bridges (the row's initializer list, the recs' size, one throw on one line); C++ 22,105 ->
  22,103.

Result (Mac): probes-p40flake 113 -> 137/138 (the one left: `?b=%zz`, a malformed percent-escape that Nix's URL
parser refuses in a query: "invalid URI query 'b=%zz': leftover"); p40prim 21, p42ops 31, p43print (strict) 104/105,
the 145 probes 144/145 (unchanged); exact 488/488 on both schedules; mlir 55/0; prims 121/121; fixbugs 27/27;
native-check 125/16/0; the nix command's `.#x` still resolves.
OrbStack session (gaps/orb-p44, started and stopped for it): the Linux gate of `2591608` built in 80 s, exact 488/488
on both schedules; probes-p40flake 137/138 against Nix 2.35.4 itself (the Mac's one); difftest 74/74.

### Pass 45 (2026-12-02, from `e98f305`): a lambda literal reached lazily is a thunk (B63, closed)

Nix's Expr::maybeThunk makes a thunk of an ExprLambda as of any expression that is not a variable or a literal: a
lambda literal in a set, a list or a let binding is a thunk until something forces it, so a trace prints it «thunk» and
a lazy `--eval` prints it <CODE>.  mlnix made such a cell a closure at once.  Now lookupImpl makes a lambda's cell a
thunk when it is reached lazily (an attribute's value, a list element) and a closure when it is reached to be forced (a
call: the `forced` lookups), and the node table's Lambda entry is the closure (forcing the thunk makes it).
evalDefinition's lambda branch went: it is the table's entry now.  Measured before committing, as the cell is on the
evaluator's hot path: the bench workloads' instructions went DOWN, nixos-toplevel 20.11 -> 19.71 G and nixpkgs-73 16.49
-> 16.34 G (3 runs each, A/B alternating, outputs identical), wall times the same.

Result (Mac): every probe difference B63 held is gone: probes-p43print lazy 5 -> 1 (the working directory),
probes-p40prim 21 -> 6 (B55's), probes-p42ops 31 -> 26 (the environment's); p40flake 137/138, the 145 probes 144/145,
p7 25/25, p15 50/52, p19b 34/34, parse 30/30; exact 488/488 on both schedules; mlir 55/0; prims 121/121; fixbugs
27/27; native-check 125/16/0; C++ 22,103 -> 22,098.
OrbStack session (gaps/orb-p45, started and stopped for it): the Linux gate of `ff5f072` built in 102 s, exact 488/488
on both schedules; probes-p43print (--strict) 104/105 against Nix 2.35.4 itself (the working directory); difftest 74/74.

### Pass 46 (2026-12-02, from `836691a`): a flake reference's query as Nix's parseURL and decodeQuery take it (B62's last; B66)

The one probe left of p40flake (`https://h/a?b=%zz`): Nix's lenient parseURL refuses the URL (boost takes a query of
pchar, '/', '?', '[', ']' and the ' ' and '"' Nix encodes first; a '%' only before two hex digits), and the path step
every refused reference ends in decodes the query first: "invalid URI query 'b=%zz': leftover".  FlakeRefOps.mlir's
fr_qvalid is that test, made before the flake-id and URL steps (blob words 81, 82).  probes-p46query (30 queries and
fragments, scratch gaps/probes-p46query.txt; refs gaps/orb-p46) measured the edge on both sides: 23/30 the same, the
7 left a new row, B66: a tarball/file URL that Nix re-renders (ParsedURL::to_string: the query decoded, sorted by
key, its pairs split at '&' and re-encoded keeping only unreserved bytes and ":@/?", an empty one dropped; `%41` is
`A`, a space `%20`), and a fragment's malformed escape, which is the path step's percentDecode words ("invalid URI
parameter '%zz': bad hexdig in pct-encoding").  Paid: parseFlakeRef's bridge sets a record's value in one line;
C++ 22,098 -> 22,096.

Result (Mac): probes-p40flake 138/138 (137); p46query 23/30; p40prim 11,936/11,942 (6, B55's); exact 488/488 on both
schedules; mlir 55/0; prims 121/121; fixbugs 27/27; the nix command's `.#x` still resolves.
OrbStack session (gaps/orb-p46g, started and stopped for it): the Linux gate of `70da566` built in 220 s, exact 488/488
on both schedules; probes-p40flake 138/138 against Nix 2.35.4 itself; difftest 74/74.

### Pass 47 (2026-12-02, from `f394aaf`): a flake reference's URL as Nix re-renders it (B66, closed)

B66's 7 (probes-p46query) and two new edge sets against Nix 2.35.4 (refs gaps/orb-p47, orb-p47f): probes-p47enc (14:
flakeRefToString's query and segment encoding, parseFlakeRef's repeated and dubious parameters) and probes-p47frag (17:
a fragment's malformed escapes).
- A tarball/file URL's query is Nix's url.to_string(): decodeQuery's map (the first of each key, a part without '='
  skipped) re-encoded by encodeQuery, in key order (fr_http now writes it through fr_params' mode 1, as the git kinds
  do; fr_penc encodes).  encodeQuery keeps unreserved bytes and ":@/?" in a key and a value alike: fr_keep's bits 2 and
  4 for ':' '/' '?' '@' were narrower (this also corrects flakeRefToString's query).
- decodeQuery's warning for a part without '=' ("dubious URI query 'b' is missing equal sign '=', ignoring"): kind-3
  records whose name is the part's window in the reference, which the bridge warns of.
- An indirect reference's ref is a path segment of its own (encodeUrlPath: unreserved and ":@"): `b/c` is `b%2Fc`
  (fr_keep bit 8).
- A fragment's first malformed escape is the path step's percentDecode error, before anything else but the query's:
  "invalid URI parameter '%zz': bad hexdig in pct-encoding" (two bytes follow, not both hex) or "...: incomplete
  pct-encoding" (fewer follow) (fr_pctbad; blob words 83-85).
- Paid: parseFlakeRef's retry loop one statement; C++ 22,096 -> 22,094.

Result (Mac): probes-p46query 30/30 (23), p47enc 14/14, p47frag 17/17, p40flake 138/138; p40prim 6 (B55's), p42ops 26
and p43print 1 (the environment's), the 145 probes 144/145, p7 25/25, p15 50/52, p19b 34/34, parse 30/30; exact
488/488 on both schedules; mlir 55/0; prims 121/121; fixbugs 27/27; native-check 125/16/0; `nix eval .#x` resolves.
OrbStack session (gaps/orb-p47g, started and stopped for it): the Linux gate of `5a227d5` built in 149 s, exact 488/488
on both schedules; probes-p46query 30/30 against Nix 2.35.4 itself; difftest 74/74.  Refs archived: p46query, p47enc,
p47frag.

### Pass 48 (2026-12-02, from `955a8bf`): fromTOML's error words as toml11 4.4.0's (B55, closed; recorded at pass 49)

The session that did this pass ended at the provider's usage limit before its commit; the D3M of 2026-12-02 committed
the worktree as it found it (`c13b7d4`, "wip: worktree wt-gaps as found") and merged it into master (`4dbdd9c`).  This
record is written from the pass's own files (scratch gaps/p48: final.summary, the check logs) and re-measured at pass 49.
- lowered/nixeval/TomlError.mlir (3,828 lines) re-reads a text the scan refused with toml11 4.4.0's own grammar and
  parser: syntax::'s combinators (TOML 1.0.0) as a node table that scan and expected_chars walk, parser.hpp's and
  skip.hpp's parse functions with their error list (report_error, the errors skipped past), and format_error (take_line's
  30-byte windows, show_char, the underline).  The tables are generated (toml11-grammar.py, kept with the workspace
  skill, not in the repository) and committed, so the build needs no generator.
- The bridge (Formats.cpp parseTOML) asks it for the words with composite::drainText and keeps the scan's own when it
  gives none (Nix's own refusals: dates, a NUL).  tomlRange, B35's C++ excerpt of an integer out of range, went: those
  words are toml11's and TomlError.mlir's now.
- What the oracle's mutations found the scan took wrongly: a float past a double's range is refused (toml11 reads it with
  an istream, which libstdc++ fails on overflow), and a UTF-8 byte order mark at the start is skipped (toml11's
  parse_impl).
- toml-err-check.cc (kept with the skill and in the probe-refs archive): toml11 4.4.0 built with GCC 16's libstdc++ (as
  Nix links it on Linux) against nixev_te_error, on random documents from a TOML vocabulary and on toml-test's files
  each mutated (every byte deleted, every cut, every byte replaced by each of 32 bytes that matter).
Result (Mac, the pass's last build): probes-p36toml 544/544 (the 384 refusals with Nix 2.35.4's words), p28toml 25/25 (0
before), the new edge set p48toml (88: a BOM, DEL, a lone CR, a number past range, ...; refs gaps/orb-p48) 88/88,
p40prim 11,942/11,942 (6, all B55's), the 145 probes 145/145 with and without `--show-trace` (144); toml-err-check
20,000 random documents and, under ASan and UBSan, 492,600 cases of 369 files: 0 mismatches; exact 488/488 on both
schedules; mlir 55/0; native-check 125/16/0.

### Pass 49 (2026-12-03, from `b63d8ca`, master after the D3M of 2026-12-02): pass 48 re-measured; B68 attributed

The D3M merged 16 branches (gaps/loop among them, as `c13b7d4`) and resolved every carrier.  gaps/loop is fast-forwarded
to master and its worktree rebuilt there (scratch wt-gaps, 42 s).
- The merged tree (Mac): exact 488/488 on both schedules; mlir 61/0 (the merged lanes' tests are in); prims 121/121;
  fixbugs 27/27; confix AGREE; native-check 125/16/0 with the worktree's own nix-truffle; the 145 probes 145/145 with
  and without `--show-trace`; p7 25/25; p15 50/52; p19b 34/34; parse 30/30; p38lex 217/219; p28toml 25/25; p36toml
  544/544; p48toml 88/88; p40prim 11,942/11,942; p42ops 5,305/5,331 (the 26 the environment's); p40flake 138/138;
  p46query 30/30; p47enc 14/14; p47frag 17/17; p43print lazy 104/105, strict 104/105, json 103/105, xml 104/105 (the
  working directory, and B67); toml-err-check 200,000 random documents, 0 mismatches.
- A harness artifact, not a regression: pass 48's final.sh ran the p43print strict set through batch-local.sh's
  default flags, which add `--show-trace`, against references made without it, so probe 60 read as different (103/105).
  With the references' own flags it is the same.  B67 is the one real difference the sweep shows now: a walk of the root
  directory names its entries `//.file`.
- B68 (new): the D3M measured the merged tree 2.0-2.5% above `a1dbd3a` in instructions on Kali.  On the Mac
  (`MLNIX_DEFER=1`, the minimum of 5 alternating runs; scratch gaps/p49/minab.sh), against `a1dbd3a`: master +3.12% on
  nixos-toplevel and +2.81% on nixpkgs-73, gaps/loop's own tip `c13b7d4` +3.16% and +2.51%.  So the cost is this track's,
  not the other lanes'.  Along gaps/loop (the same measure, each commit built in one worktree, scratch gaps/p49/bisect.sh):
  pass 10 (`ed8bf76`) +0.49/+0.69%, pass 11 (`1d7f14e`, evalBool's context on any error) +1.23/+1.22%, pass 14 +1.28/
  +1.39%, pass 15 +1.27/+1.37%, pass 18 +1.69/+1.47%, pass 19 (select frames) +2.03/+1.80%, pass 22 +2.20/+1.95%, pass 25
  +2.14%, pass 26 (`4abd7c5`, lines ended by a lone CR too) +2.92/+2.47%, pass 31 +2.94/+2.74%, pass 48 +3.16/+2.51%.
  No one commit holds it; passes 11, 18-19 and 26 hold the steps.  The measure's own spread: an identical binary's runs
  differ by up to 5% (background threads: the source prehash, the derivation hasher; MLNIX_DEFER's prelowering), so a
  minimum of 5 is the figure and a difference under 0.3% is not one.  Each pass had compared itself with its parent
  (or not at all): +0.1 to +0.7% at a time was never above that spread.
- Boundary: nix-truffle's `installDist` failed on the Gradle journal lock (`~/.gradle/caches/journal-1`), held by the
  core track's daemon, PID 11070, which had been stopped (state T) since 2026-12-02 (the D3M hit the same lock).
  Commented on t_f4cb1c62; its owner resumed it at 00:08 and it exited.  This pass built nix-truffle with a separate
  GRADLE_USER_HOME (an APFS clone of the caches) meanwhile.
- OrbStack was found running idle (since 2026-12-02 11:33, nixref exited); stopped at 00:03 per the maintainer's order.

#### The analysis of passes 48-49, analysed
- A verified pass went uncommitted again (B30's rule broken): pass 48's gates were green at about 11:00, and the session
  ran its long probe sets before committing; the provider's usage limit then ended it, and the next 35 attempts were
  refused.  Only the D3M's checkpoint kept the work.  Rule kept from now: the commit follows the first green Mac gate,
  before any long set.
- A harness default hid itself as a regression: batch-local.sh adds `--show-trace` unless told otherwise, and the print
  sets' references were made without it.  The flags belong with the references: gate.sh (scratch gaps/p49) passes each
  set's own.
- Cost was never a gap until someone else measured it: forty passes changed the evaluator's hot paths for Nix's errors,
  and only passes 39 and 45 were measured, each against its parent, by a mean that the run-to-run spread (up to 5%)
  swamps.  What was missed: a fixed baseline across passes, and the minimum of several runs.  B68 is the row; every pass
  that touches lib/Eval now reports its instructions against master's.

### Pass 50 (2026-12-03, from `0b47ef3`): two of the parity passes' costs taken back (B68, part)

- Pass 26 made Lexer::newlineFrom look for a lone '\r' on every line, a second memchr a line, for every token's
  position.  A Source now says whether a '\r' is in its bytes at all (`lfOnly`, one memchr when the bytes are made, in
  Source.cpp's `made`), and only a source that has one looks on each line.  (Computing it per Lexer instead cost +11% and
  +31%: a Lexer is made for every body minted on demand, and each scanned the whole file.)
- Pass 11's evalBool, Nix's context on any error of a condition or a Boolean operand, is a try around the operand: out of
  line it cost about 20 instructions a condition (an `if`/`&&`/`||` microbenchmark of 2,000,000 iterations, 4.153 G
  before pass 11, 4.297 G after).  Inlined into each operator ([[gnu::always_inline]]) it is 4.062 G on master's
  measure (4.208 G).
- Paid: the reserved words printIdentifier quotes are the syntax's keywords but `or` (NixSyntax.td's Keyword, through
  symbolizeKeyword), not a second list in Source.cpp.  C++ 22,263 -> 22,261.
- Tried and not kept: always_inline on composite::InRow's reads (the binary came out identical: they were inlined
  already); dyn_pos read only for a select with computed keys (no difference on a select-heavy microbenchmark).
Result (Mac, `MLNIX_DEFER=1`, the minimum of 7 alternating runs against master `b63d8ca`): nixos-toplevel 17.165 ->
17.059 G (-0.62%), nixpkgs-73 14.542 -> 14.464 G (-0.54%), outputs identical.  Every gate as at pass 49: exact 488/488
on both schedules, mlir 61/0, prims 121/121, fixbugs 27/27, confix AGREE, native-check 125/16/0, and every probe set
the same (the 145 with and without `--show-trace`, p7, p15, p19b, parse, p38lex, p28toml, p36toml, p48toml, p40prim,
p42ops, p40flake, p43print in its four modes, p46query, p47enc, p47frag); the nixpkgs parse corpus (40,366 files)
IDENTICAL.

### Pass 51 (2026-12-03, from `7a4250d`): the Kali gate, and a benchmark generation after five weeks (B3, B29b closed; B69)

Kali is the maintainer's Linux and Docker host since 2026-12-01 (OrbStack is retired; the D3M of 2026-12-02 built and
measured there), and Kali has native Nix 2.35.4 and Lix 2.91.3 in /nix/store.  So B3, blocked since pass 1 on "nothing
leaves the machine", is this track's to run: the tree goes there as `git archive` (scratch gaps/p49/kali-gen-run.sh: a
detached kali-gen.sh in ~/gaps-mlnix/src-SHA, out to /tmp/kb/gen-SHA).
- The gate of `7a4250d` failed 6 dialect tests on Kali: kali-gen.sh built mlnix and mlnix-opt alone, and the kif and
  runtime tests need mlnix-kif and TrikeShedRuntime.  `52fc032`: the build stage builds every target.
- The bench stage reused the October records of Nix and Lix (`--reuse-refs --auto-pin`), whose own commit (cd60c69) says
  such ratios are not comparable across the host's clock states.  `BENCH_REFS=` now times them live in the same rounds.
- The first bench run stopped mlnix demand at its cap (1.5x the pinned 2.48 s: 3.72 s); with the cap at 3x it ran.
Result (Kali, `52fc03245`): build 2.5 min; lang 488/488 exact on both schedules; mlir 60/0, 7 RUN lines skipped; prims
121/121; difftest 74/74 identical to Nix 2.35.4 and 73/74 to Lix 2.91.3, eager and demand; mlnixci 51 PASS, no C++ runtime
library.  Generation 12, 5 interleaved rounds, outputs identical: nixos-toplevel Nix 4.01 s (median 4.46), Lix 4.65,
mlnix eager 4.39, demand 3.92 (4.01); nixpkgs-73 Nix 3.78 (4.22), Lix 4.41, eager 4.27, demand 3.80 (4.10).  demand / Nix
by the median: ×0.90 and ×0.97, where generation 11 (`ed817cba8`) had ×0.59 and ×0.53.  docs/bench/kali/12-52fc03245
holds the host's output, and the README's block is rendered from it (readme-bench.py --check: up to date); the README's
prose says the headline is gone.
- B69 (new): the month's cost.  Nix's own times are the same or lower than in October, so it is mlnix's: on the Mac
  `ed817cba8` against this tree (`MLNIX_DEFER=1`, the minimum of 3) is +18.0% instructions on nixos-toplevel and +35.1% on
  nixpkgs-73, wall +16% and +28%, outputs identical.  B68's 3% is a small part of it.  Kali's wall times grew more
  (+55%, +78%) than the Mac's (+16%, +28%): a share that is the platform's (x86_64 code, the allocator), or the host's
  own drift since October; the attribution runs on both.

#### The analysis of pass 51, analysed
- The largest gap of the repository sat in a row marked blocked for 50 passes: B3's block was a rule (nothing leaves the
  machine) that the maintainer's own later order (Linux work on Kali) had changed, and no pass re-read it.  A blocked row
  is re-read when the facts it rests on move: the ledger's blocked rows are re-checked every pass now, not only the open
  ones.
- The benchmark that would have caught B69 at once was never run because its script's defaults (two targets built, the
  references reused) made it fail or mislead quietly on a tree a month newer than its records.  A measuring tool's own
  defaults are part of the gap analysis.

### Pass 52 (2026-12-03, from `515697d`): B69 bisected; two of its causes fixed (-7.8% and -14.0% instructions)

- Bisect (scratch gaps/p49: bisect.sh builds each commit in one worktree; minab2.sh, `MLNIX_DEFER=1`, the minimum of 3-5
  runs against `ed817cba8`).  On master's first-parent line: 3ab5025 (Nov 8) +2.6/+3.2%, 3e54d52 +1.7/+1.6%, 2d8cd28
  (Nov 18) +0.2/+0.3%, 3042c94 (Nov 19's hollowing series) +15.5/+29.5%, later D3Ms and the lanes at about that level
  (a159391 +17.8/+31.5%, a1dbd3a +18.4/+32.8%).  Inside Nov 19: 70882f2 (list primops) +0.7/+0.7%, fa2d569 (checked
  arithmetic) +1.7/+4.5%, e61d896 +2.3/+4.8%, 8cb2bb7 +2.7/+5.6%, fe914b8 (lexer) +3.9/+6.9%, 8f5411c (eval-core
  comparison) +4.6/+7.2%, **e192f43 (the derivation ATerm writer into DrvUnparse.mlir) +13.4/+26.7%**, 3ff88db
  (DrvStrictOps) +16.6/+30.4%.  A microbenchmark of 2,000 derivations with 15 KB of strings each (gaps/p49/drv-bench.nix):
  0.88 G instructions at `ed817cba8`, 6.24 G at pass 50.
- Cause 1 (sample of that benchmark): composite::Text::put(n, c), which resize uses, filled a byte at a time, each byte a
  put(c) with its own room check; the unparse bridge's `drained` resizes a Text to the ATerm's worst-case bound (twice the
  strings' bytes) before every write.  Now one room() and one memset.
- Cause 2: a drain of a small block was a memmove call: each byte of an escaped string (one piece of the escape table a
  byte) and each 16-byte row of `//`'s union (Rows.mlir's union_into: 63 of the 172 memmove samples on nixpkgs-73).
  moveBlock (CursorLowering.cpp) now moves a block of at most 16 bytes as two loads and two stores of its two ends (8, 4,
  2 or 1 bytes wide; every load before any store, so overlap is still safe) and calls memmove past that.  With a constant
  length the chain folds to the loads and stores (drain-block.mlir's FOLDED lines now check that form).
- Tried and not kept: DrvUnparse's escape as runs between the escaped bytes (a fold, a where, and a part per run): 2.24
  G on the benchmark against 2.14 G for the per-byte form once cause 2 was fixed, and +0.8% on the workloads; a compare
  chain instead of the escape table (the vectorizer's cost model would not widen an i64 count of i8 compares): +17%.
- Paid: isSeriesOf once (TrikeShed.h) for the confix and kif verifiers; the parser's select and has-attr share their path
  IR (pathIR).  C++ 22,261 -> 22,260.
Result (Mac, against master `b63d8ca`, `MLNIX_DEFER=1`, minimum of 5): nixos-toplevel 17.293 -> 15.943 G (-7.81%, wall
1.39 -> 1.33 s), nixpkgs-73 14.630 -> 12.578 G (-14.03%, wall 1.15 -> 1.05 s), outputs identical.  Against `ed817cba8`
it is now +12.6% and +17.4% (+18.0% and +35.1% before): B69 stays open.  The benchmark: 6.24 -> 2.15 G.  Every gate as at
pass 49: exact 488/488 on both schedules, mlir 61/0, prims 121/121, fixbugs 27/27, confix AGREE, native-check 125/16/0,
every probe set the same; the nixpkgs parse corpus IDENTICAL (1.43 -> 1.35 s).
Kali (pass 53's measure, scripts kali-ab.sh: perf's user-space instructions, `MLNIX_DEFER=1`, 5 alternating runs; the
minimum and the median agree within 0.1% there): 52fc032 -> 7bffb49 nixos-toplevel 15.069 -> 13.737 G (-8.84%),
nixpkgs-73 14.053 -> 11.866 G (-15.56%), outputs identical; wall minimum 3,920 -> 3,812 ms and 3,729 -> 3,648 ms.  The
gate of 7bffb49 there: lang 488/488 exact both schedules, mlir 60/0, prims 121/121, difftest 74/74 (Nix) and 73/74 (Lix).

### Pass 53 (2026-12-03, from `7bffb49`): the parser's types made once a parse (B69, part)

- A sample of nixpkgs-73 at 7bffb49 put ~150 of ~2,700 main-thread samples in MLIR's parametric storage uniquer (a
  hashed, locked lookup): the parser asked `nd::stringType(ctx)` (four uniqued types: i8, a series of it, a series of
  that, their join) for every string literal and interpolation, `nd::fnType` for every lambda, and the list and
  attribute-set types for every list and set.  At `ed817cba8` every op made a !nix.value, a singleton.  The Parser now
  keeps each type once a parse (valTy, listTy, attrsTy, strTy, fnTy, made at first use).
- Paid: TrikeShedDialect.cpp's two `nodes` lambdas and SumoDialect.cpp's i32Series are isSeriesOf(t, 32) (pass 52's
  TrikeShed.h).  C++ 22,260 -> 22,252.
Result (Mac, `MLNIX_DEFER=1`, minimum of 5 against 7bffb49): nixos-toplevel 15.938 -> 15.676 G (-1.64%), nixpkgs-73 12.570
-> 12.364 G (-1.64%), outputs identical.  Every gate as at pass 52 (exact 488/488 both schedules, mlir 61/0, prims
121/121, fixbugs 27/27, confix AGREE, native-check 125/16/0, every probe set the same, the parse corpus IDENTICAL).

### Pass 54 (2026-12-03, from `bcc79bf`): the confix scan's stacks kept, not allocated per scan (B69: Linux's wall time)

- Kali, against `ed817cba8`, the same commit pair: user-space instructions +12.4% and +17.3% (perf stat, kali-ab.sh) but
  wall time +44% and +62% (2,642 -> 3,809 ms, 2,150 -> 3,493 ms).  So most of Kali's loss was not instructions.  perf
  stat of one nixpkgs-73 run: task-clock 2.39 -> 4.09 s, page faults 6,014 -> 48,934; strace -f -c: mmap 1,328 ->
  43,178 calls, munmap -> 41,858, madvise 322 -> 42,163.  The big ones (gdb on mmap): 18,492 each of 377 MB and 126 MB
  and 4,806 of 16 MB, every one malloc's mmap for confix_scan_nix's three stacks (memref.alloc of n + 1 state bytes,
  3 (n + 1) band words, n + 1 pending ends: 33 bytes a byte of the source).  A lazy parse rescans from each band it meets
  (Bands::need, rooted), so a 11 MB all-packages.nix paid ~500 MB of fresh, faulted, freed memory per band met.
  (glibc's malloc mmaps a block over its threshold and munmaps it on free; macOS's allocator keeps large blocks, so the
  Mac saw little of it.)
- The stacks are now the caller's: three more words in the scan record (Confix.td documents them as scratch), one block
  a thread in the bridge (Confix.cpp's runScan), grown to the largest source and kept; untouched pages past the deepest
  nesting are never faulted.  confix-bands.mlir gives its record the three arrays.
- Paid: isPairsOf (TrikeShed.h) for five verifiers' (start, length) / (first, count) series checks (parts, combineAll,
  adjacency, closure x2); the scan record's static asserts one; the adopted counts one statement.  C++ 22,252 -> 22,243.
Result: Kali (kali-ab.sh, 5 alternating runs, against bcc79bf) wall minimum nixos-toplevel 4,316 -> 3,035 ms (-29.7%),
nixpkgs-73 3,894 -> 2,904 ms (-25.4%); instructions -0.14% and -0.20%; outputs identical.  Mac (`MLNIX_DEFER=1`,
minimum of 5, against 7bffb49): 15.921 -> 15.509 G (-2.59%), 12.546 -> 12.235 G (-2.48%), wall -2.3% and -5.9%.  Every
gate as at pass 53, every probe set the same, the parse corpus IDENTICAL (1.42 -> 1.34 s).
Generation 13 (`5fb6591fe`, Kali, kali-gen.sh build, gates and bench, Nix and Lix live in the same 5 rounds; the host
busier than at generation 12, Nix's own minimum 4.60 s against 4.01): lang 488/488 exact both schedules, mlir 60/0,
prims 121/121, difftest 74/74 and 73/74; nixos-toplevel Nix 4.60 s (median 5.00), mlnix eager 3.67, demand 3.13 (3.26),
demand / Nix ×0.65 by the median; nixpkgs-73 Nix 4.54 (4.59), eager 3.33, demand 2.88 (3.18), ×0.69.  Rendered into the
README (readme-bench.py --check: up to date).

### Pass 55 (2026-12-03, from `3fc8eb1`): a set lookup reads O(log n) rows again (B69, part)

- perf's per-symbol difference on Kali (scripts kali-prof.sh, kali-prof-diff.sh: user instructions of one nixpkgs-73 run,
  `ed817cba8` against `5fb6591`) put set_intersect at +255 M: SetOps.mlir's intersectAttrs, like getAttr and hasAttr
  (set_find), gathered the probed set's symbols into a fresh buffer on every call before bisecting it, a malloc and n
  loads a lookup where `ed817cba8` bisected in place.  callPackage intersects a function's formals with all of nixpkgs (40k
  rows), so each call copied 320 KB.  The rows are now a series of u32 words over the set's own memory (set_words: a
  descriptor, four words a row), which trikeshed-lower-cursors' fuseSeriesReads bisects in place: its region holds only
  trikeshed.at, where the old one's llvm.load made it materialize.  (scratch gaps/p49/gather-check.sh lists lazy series
  with loads that a bisect, an at or a slice reads: none is left but GroupOps' listToAttrs rows, which force in order and
  are meant to be made once.)
- Paid: AdjacencyLowering's two edge loops one (eachEdge); every lowered module's cursors output is byte-identical before
  and after.  C++ 22,243 -> 22,235.
Result (Mac, `MLNIX_DEFER=1`, minimum of 5, against 5fb6591): nixos-toplevel 15.548 -> 15.436 G (-0.72%), nixpkgs-73
12.263 -> 12.023 G (-1.96%), outputs identical.  Every gate as at pass 54 (exact 488/488 both schedules, mlir 61/0, prims
121/121, fixbugs 27/27, confix AGREE, native-check 125/16/0, every probe set the same, the parse corpus IDENTICAL).

### Pass 56 (2026-12-03, from `0b571e8`): an ATerm string with nothing to escape is one block (B69, part)

- DrvUnparse.mlir's four string sites (output paths, inputs, sources, args and env values) drained every string a byte
  a part, each part one piece of the escape table.  Now a fold first asks whether any byte escapes (`" \ newline CR tab`,
  dr_esc's compares, which the loop vectorizer widens: 7 loops vectorized in the module); a string with none is one part,
  itself, one block move, and only a string with an escapable byte is drained a byte a part as before.
- Result (Mac, `MLNIX_DEFER=1`): the 2,000-derivation benchmark (gaps/p49/drv-bench.nix) 2.19 -> 1.49 G instructions
  (`ed817cba8`: 0.91 G); the workloads -0.13% and -0.31% (minimum of 5 against 0b571e8), outputs identical; the escape
  probe (gaps/p49/drv-esc.nix: every escaped byte at the start, middle and end of each field, drvPath and outPath of 16
  derivations) byte-identical.  Every gate as at pass 55, every probe set the same, the parse corpus IDENTICAL.  No C++.

### Pass 57 (2026-12-03, from `ef63a11`): a read before TomlError's arena (B71, closed)

- Pass 56's gate showed probes-p36toml at 543/544: #37 (toml-test's invalid/bool/mixed-case.toml) had exited 138, a
  bus error, where every earlier run and 300 runs after gave Nix's words.  The crash report: te_floc, a read of the byte
  just before a malloc region.  Under Guard Malloc (`MALLOC_PROTECT_BEFORE=1`, libgmalloc: every allocation at a page
  start, the page before it protected) the same probe died every time; lldb there: `ldrb [x8, x12]` with x12 = -1 and x8
  TomlError's arena (its copy of the text at the arena's start), then `ccmp w8, #0xa`: te_take's byte before a line that
  begins the text, read even though its value is not used there, because te_at checked p < hi and not p >= 0.
- te_at compares unsigned (a negative index is past the end).  test/mlir/toml-error-guard.mlir links TomlError.ll with a
  malloc of its own that puts every allocation right after a PROT_NONE page, and calls nixev_te_error on a first-line
  error: SIGBUS on the old module three times out of three, 0 on the new.
- A Guard Malloc sweep of the probe sets (scratch gaps/p49/gm-sweep.sh: batch-local.sh through a wrapper that runs mlnix
  under libgmalloc and drops its banner) on the new build: p36toml 544/544, p48toml 88/88, p35json 211/211, p28json
  30/30, p40flake 138/138, p46query 30/30, p47enc 14/14, p47frag 17/17, no crash.
Result: mlir 62/0 (the new test); every gate as at pass 56 (exact 488/488 both schedules, prims 121/121, fixbugs 27/27,
confix AGREE, native-check 125/16/0, every probe set the same, the parse corpus IDENTICAL).  No C++.

#### The analysis of pass 57, analysed
- The fault was in every run's semantics and hurt one run in ~300: a read whose value is thrown away, of the byte before
  a buffer, faults only when that buffer begins a mapping.  No gate saw it because no gate puts buffers there.  The
  sanitizer runs of pass 48 could not have: ASan instruments the C++ harness, not the lowered module's loads, and the
  module's arena is its own malloc.  Lesson: a lowered module is checked under an allocator that guards every buffer (Guard
  Malloc on the Mac; the same malloc-override as the test anywhere), and a probe whose result changes between runs is a
  finding, not noise: rerun it under the guard before calling it flaky.

### Pass 58 (2026-12-03, from `2a8f00b`): ThinLTO across the C++ and the lowered modules; Attr rows at a fixed width (B69, part)

- perf's per-symbol difference against `ed817cba8` on Kali still had the hollowed kernels' C ABI calls on the hot path:
  Bindings::get is a call into Rows.mlir's mlnix_rows_find (the C++ findRow was inline), `//` two calls (union size,
  union into), each of them generic in the row width.  Two changes:
  - Rows.mlir's three entries (find, union size, union into) ask whether the rows are 16 bytes (Attr: all their callers)
    and run the kernel with that width as a constant there; Rows.mlir is lowered with --inline, so that branch is the
    kernel with the width folded in.  Mac (`MLNIX_DEFER=1`, minimum of 5): -0.47% and -0.36% instructions.
  - ThinLTO across the two (top CMakeLists.txt, MLNIX_THINLTO=AUTO): where the C++ compiler is the clang of the LLVM the
    modules are lowered with and the toolchain links an IPO program (CheckIPOSupported), the C++ is compiled to bitcode
    and every lowered module gets a bitcode twin (`stem.lto.o`, lib/CMakeLists.txt's mlnix_lowered_object, which both
    lowering functions now share), so the linker inlines across the C ABI.  The native `stem.o` is still made for the
    checks in scripts/ that link it.  On Kali (clang 22 = LLVM 22) AUTO is on; on the Mac (Apple clang 17, Homebrew
    LLVM 23) it is off and the binary is byte-identical to before; default.nix passes OFF until the Nix build is gated
    with it (B70).  Kali, kali-ab.sh, against the same tree without it: -4.94% and -4.46% instructions.
- Kali gate of the tree (kali-gen.sh with ThinLTO: lang 488/488 exact both schedules, mlir 61/0, prims 121/121, difftest
  74/74 Nix, 73/74 Lix); the Mac gate of it (ThinLTO off): exact 488/488 both schedules, mlir 62/0, prims 121/121,
  fixbugs 27/27, confix AGREE, native-check 125/16/0, every probe set the same, the parse corpus IDENTICAL; Guard Malloc:
  p40prim 11,942/11,942 and the TOML, JSON and flake sets as at pass 57.
Result (Kali, kali-ab.sh, 5 alternating runs, user instructions; outputs identical): against generation 13 (`5fb6591`)
nixos-toplevel 13.550 -> 12.714 G (-6.17%), nixpkgs-73 11.727 -> 10.869 G (-7.32%), wall minimum 2,761 -> 2,621 ms and
2,476 -> 2,364 ms.  Against `ed817cba8` (30 October): +5.30% and +8.54% instructions, wall 2,446 -> 2,625 ms (+7.3%) and
2,210 -> 2,375 ms (+7.5%), where pass 51 found +12.4%/+17.3% instructions and +44%/+62% wall.  B69 stays open for
what is left.  No C++.  (Pass 57's Mac gate ran on a build that already held this pass's Rows.mlir and CMake changes;
the two are committed apart.)
Generation 14 (`59a791b8d`, this commit, Kali, kali-gen.sh with ThinLTO on, Nix and Lix live in the same 5 rounds): lang
488/488 exact both schedules, mlir 61/0 (toml-error-guard.mlir among them), prims 121/121, difftest 74/74 and 73/74;
nixos-toplevel Nix 3.92 s (median 4.22), mlnix eager 3.04, demand 2.74 (2.84), demand / Nix ×0.67 by the median;
nixpkgs-73 Nix 3.74 (3.91), eager 2.75, demand 2.37 (2.49), ×0.64.  Rendered into the README.

### Pass 59 (2026-12-03, from `3942c79`): a drained select is a branch (B69, part)

- perf's per-symbol difference on Kali with ThinLTO (scripts kali-prof.sh, kali-prof-diff.sh: `ed817cba8` 10,004 M against
  `59a791b` 10,881 M user instructions on nixpkgs-73) pairs most of what is left: the call machinery is now cheaper
  than October's (callFunction 584 M against 843 M for callFunction, callLambdaIn and its lambda), the lexer about even
  (1,182 against 1,152 M), the set primops and `//` +277 M, and the derivation writer +224 M (nixstore_ts_unparse 481 M
  against escapeInto, unparseTo and appendBase16's 257 M).
- The writer's escaped strings drained a byte a part, each part a slice of the escape table whose length (1 or 2) came
  from a second table: a block move of a dynamic length a byte, and a size pass of table loads.  drainAt
  (CursorLowering.cpp) now drains `arith.select` of two series as an scf.if, each side drained on its own, so a
  constant-length side folds to its loads and stores; and DrvUnparse.mlir's part a byte is the select of the table's two
  bytes (when dr_esc says the byte escapes) and the byte itself, a slice of the source of length 1.  The size of a part
  is then 1 + escapes, compares the loop vectorizer widens (11 vectorized loops in the module, 7 before); the esc_len
  table is gone.  ErrorText.mlir's selects of series drain the same way now (its cursors output changed; every error probe
  set the same).
Result (Mac, `MLNIX_DEFER=1`): the 2,000-derivation benchmark 1.52 -> 1.36 G instructions (`ed817cba8`: 0.91 G); the
workloads (minimum of 5 against pass 58's build) nixos-toplevel 15.356 -> 15.309 G (-0.31%), nixpkgs-73 11.893 -> 11.837 G
(-0.47%), outputs identical; the escape probe byte-identical.  Every gate as at pass 58 (exact 488/488 both schedules, mlir
62/0, prims 121/121, fixbugs 27/27, confix AGREE, native-check 125/16/0, every probe set the same, the parse corpus
IDENTICAL).  Paid: CursorLowering.cpp's nine hand-written loops (gathers, copies, fills, the adjacency's and closure's
walks, copyRows, a lane's runs, a series drained in place) are one forEach; every lowered module's cursors output is
byte-identical before and after it.  C++ 22,235 -> 22,218.  Under Guard Malloc (pass 57's sweep) the error sets that
exercise ErrorText's selects: errors 145/145, p7 25/25, p15 50/52, p19b 34/34, parse 30/30, as without it.
On Kali (kali-ab.sh with ThinLTO, against 59a791b): +0.09% and +0.23% instructions, and the derivation benchmark 3.594 ->
3.638 G: there the select's branch costs what the table's dynamic move saved on the Mac.  Kept for the C++ it paid and the
Mac's gain; pass 60 takes the writer's cost on both.

### Pass 60 (2026-12-03, from `cf7bdbf`): the derivation writer drains without sizing first (B69, part); B4 on Kali

- On Kali the derivation benchmark was 3.64 G at cf7bdbf against 3.06 G at `ed817cba8`; perf: 68% OpenSSL's
  sha256_block_data_order_avx2 (this Skylake has no SHA extensions) and 27% nixstore_ts_unparse, whose hottest loops were
  the size pass over each escaped string (a sum of 1 + escape in index, which SSE2 widens two bytes at a time) and then
  the drain.  The bridge gives a worst-case room, so the size is not needed: DrvUnparse.mlir's dr_worst computes the
  ATerm's worst case from the records (every byte escaped, every field's quotes, each element's parentheses, brackets
  and separators: a pass over records, not bytes) and a room at least that large is drained into directly; a smaller
  room still takes the sizing path and its -needed.  The bridge's bound now counts an input's output separator (3 bytes
  an output, not 2), so it is never below dr_worst.  test/mlir/drv-unparse-room.mlir writes a derivation with every
  escaped byte through both paths (the room that fits exactly, and a large one), prints both and checks the three answers.
- Text::extend: drainInto, writeAt and StorePaths' `drained` took their room by resize, which filled it with NULs that
  the entry then overwrote; extend grows a Text without writing it.
- attrNames and attrValues read each row's name prefix once into the sort's keys (SetOps.mlir's set_key_order), where
  set_name_order read the row and the symbol table's prefix on every comparison (Bindings::lexicographicOrder at
  `ed817cba8` read them once).  An attrNames/attrValues microbenchmark (300 x a 3,000-name set): 821.7 -> 798.1 M.
- kali-gen.sh puts the dialect tests' provers on PATH (PROVERS: elan's Lean 4.36 toolchain bin and the newest
  ~/vampire-test/opt/vampire-*), which Kali has: there 61 passed, 0 failed, only cse-dynamic-ops' 4 RUN lines skipped
  (B4 closed on Kali).
Result (Kali, kali-ab.sh, 5 alternating runs, ThinLTO; outputs identical): against cf7bdbf nixos-toplevel 12.734 ->
12.584 G (-1.18%), nixpkgs-73 10.893 -> 10.636 G (-2.36%); against `ed817cba8` now +4.15% and +6.29% instructions (pass
58: +5.30% and +8.54%), wall minimum 2,531 -> 2,619 ms and 2,166 -> 2,344 ms.  The derivation benchmark 3.64 -> 3.18 G
(Kali; `ed817cba8` 3.06 G) and 1.36 -> 1.03 G (Mac; 0.91 G).  The escape probe byte-identical.  Mac gate: exact 488/488
both schedules, mlir 63/0 (the new test), prims 121/121, fixbugs 27/27, confix AGREE, native-check 125/16/0, every probe
set the same, the parse corpus IDENTICAL.  C++ 22,218 -> 22,217.

### Pass 61 (2026-12-03, from `68e2026`): the root's walk as Nix's (B67, closed)

- Kali has a root to compare on the same machine (pass 49 could not: Nix's ref came from another machine's root).
  `builtins.filterSource (p: t: builtins.trace p false) /.` on Kali: Nix traces `/bin`, `/boot`, ... and answers
  `/nix/store/...-source`; mlnix traced `//bin`, ... and failed: "path '3b4r...-' is not a valid store path: name must
  not be empty".  Two causes.  NarFraming.mlir's narw_put appended "/" + name to the parent's path, and the root's path is
  "/" already: under the root it now adds no separator (CanonPath's "/" + "x" is "/x"), and answers the new length the
  two walks (dump, restore) take from it.  And a source path's name is Nix's SourcePath::baseName, which names a path
  with no component `source`: nixstore::baseNameOf takes that fallback (`none`, default empty: the builtin and a URL's
  name keep Nix's legacyBaseNameOf), and filterSource, builtins.path without a name and copyPathToStore pass "source".
- Measured (scratch gaps/p49/root-walk.sh on Kali: four walks of `/`, by filterSource and builtins.path, filters that
  trace every path and keep nothing or keep /etc, an empty `name`; --readonly-mode, so hashed and not copied): stdout and
  stderr byte-identical to Nix 2.35.4 in 4 of 4, 0 of 4 at 68e2026; the /etc walk's store path the same
  (`r81h9xqn...-source`).
- Paid: dirOf's bridge one statement.  C++ 22,217 -> 22,216.
Result (Mac): every gate as at pass 60 (exact 488/488 both schedules, mlir 63/0, prims 121/121, fixbugs 27/27, confix
AGREE, native-check 125/16/0, every probe set the same, the parse corpus IDENTICAL).

#### The analysis of passes 57-61, analysed
- Each of the three correctness gaps found in this run (B71's read before a buffer, B67's root) was outside every gate
  because every gate compares mlnix with a Nix that ran elsewhere or never: B71 needed an allocator that guards buffers,
  B67 needed Nix on the same machine as mlnix.  Kali has both Nix and Lix natively: a probe set whose answer depends on
  the machine (the root, the user's files, the environment) belongs there, run against them on the spot, not against
  archived refs.
- The cost row (B69) moved most when measured on the machine where it is reported (Kali): passes 52-55 found causes on
  the Mac that perf on Kali ranked lower than the platform's own (glibc's mmap per scan, pass 54, invisible on macOS).
  The order to take: perf's per-symbol difference on Kali first, then the Mac to iterate.

### Pass 62 (2026-12-03, from `125deb9`): a failed download in Nix's words (B40, closed but fetchTarball)

- B40 was marked open for 47 passes because its only probe reached example.com.  Kali gives a probe that stays on the
  machine: scratch gaps/p49/fetch-errors.sh serves 127.0.0.1 only (python3's http.server, and a raw listener whose paths
  answer a 503 with a body, a 404 without one, nothing, a partial body, or a reset), plus a refused port and a missing
  file:// path, and compares native Nix 2.35.4 (a chroot store under /tmp) with mlnix, stdout, stderr and status.  At
  125deb9: 1 of 11 the same.  mlnix ran `curl -fsSL --retry 3` and said "HTTP error (curl exit code N)", with curl's own
  "curl: (N) ..." on stderr; `<nix/fetchurl.nix>`'s builder said "curl exited with code N".
- nixstore::download (StorePaths.cpp) is the one fetch both use: curl with --stderr - and a -w line (the exit code and
  the HTTP status), so nothing of curl's reaches stderr; the error in filetransfer.cc's words ("HTTP error N", "(curl
  error: ...)" when the transfer failed too, the body after "response body:" when shorter than 1 KiB or HTML and the
  status not one Nix takes; else libcurl's words for the code, the code and curl's message); retried as Nix retries (all
  but a 4xx other than 408 and 429, a 501, 505, 511 and curl's hopeless codes; five attempts, each retry a warning and a
  random delay of up to 100 ms doubled each time, Nix's range measured on Kali: 0-99, 0-199, 0-399, 0-799 ms).
- Result: 10 of 11 the same (the retries' delays and curl's own "after N ms" masked: neither evaluator chooses them);
  probe 12 of p15 (example.com's 404) the same, so p15 is 51/52.  Left: fetchTarball, which Nix fetches through
  libarchive and its git cache ("unpacking ... into the Git cache...", "Failed to open archive (Source threw exception:
  ...)"): a different path, its own row when taken.
- Paid: Confix's index and columns lowerings take CursorLowering's forEach (now in CursorLowering.h; every lowered
  module's cursors output byte-identical), and mlnix-opt and the C surface register one dialect set (ToolDialects.h).
  C++ 22,216 -> 22,200 as recorded; wrong: 22,216 -> 22,218 (a new header left out of the count; see pass 65's erratum).
Result (Mac): exact 488/488 both schedules, mlir 63/0, prims 121/121, fixbugs 27/27, confix AGREE, native-check
125/16/0, p15 51/52, every other probe set the same, the parse corpus IDENTICAL.

### Pass 63 (2026-12-03, from `69f16d4`): every probe set against Nix 2.35.4 on the same machine

- Pass 61's lesson applied to all the sets: the Mac compares mlnix with refs made in another machine's container, so a
  probe whose answer depends on the machine (its root, /etc, the working directory, __nixPath) is a residual "differ"
  whatever mlnix does.  The Mac gate carries such residuals: p15 1, p38lex 2, p42ops 26 (12 words, 14 values), p43print
  1-2 per mode.  skill scripts/kali-live-probe.sh runs each set's expressions through Kali's native Nix 2.35.4 and through
  mlnix on Kali, in the staged tree's root, same flags, NIX_PATH empty, Nix called by its name (its usage hint prints
  argv[0]: called by its store path, 13 probes of p15 and p38lex differed by that path alone); fixtures made as on the
  Mac (scratch gaps/p49/kali-fixtures.sh: /tmp/tomltest, /tmp/b50gen, /tmp/p48toml, /tmp/p16b).
- Result at 69f16d4, byte-identical (stdout, stderr, status): the 145 with and without --show-trace, p7 25/25, p15 52/52,
  p16 38/38 (B43's probes 20-38, waiting since pass 16), p19b 34/34, parse 30/30, p38lex 219/219, p28toml 25/25,
  p28json 30/30, p35json 211/211, p36toml 544/544, p48toml 88/88, p42ops 5,331/5,331, p46query 30/30, p47frag 17/17,
  p43print 105/105 in each of its four modes; and p40prim 11,942/11,942, p40flake 138/138, p47enc 14/14 with Nix's
  flakes on as the refs' container had them (19,478 probes).  So every residual of the Mac gate is the environment's.
- What Kali's own default exposed: with no nix.conf, Nix 2.35.4 refuses the flake builtins (flakes is experimental),
  and mlnix allows them always: 77 of p40flake, 6 of p47enc, 2 of p40prim.  Whether mlnix should refuse them by default
  is the maintainer's: the Mac's `nix` is mlnix, with no nix.conf (U7, blocked).

### Pass 64 (2026-12-03, from `e968705`): a byte compare skips its common prefix a word at a time (B69, part)

- Which areas the month's cost is in, by perf on Kali (skill scripts/kali-prof-buckets.sh: each symbol's share of the
  event count, summed by area, so a cost moved between symbols by hollowing or ThinLTO stays in its area; nixpkgs-73,
  `MLNIX_DEFER=1`, `ed817cba8` against 69f16d4): store 2,011 -> 2,301 M instructions (+290 M), eval 3,534 -> 3,778 M
  (+244 M), libc 836 -> 947 M (+111 M), frontend 2,308 -> 2,356 M (+48 M), mlir 969 -> 915 M (-54 M); total 10,004 ->
  10,667 M (+6.6%).  The store's growth by symbol: nixstore_ts_unparse (the ATerm writer) 286 M where unparseTo,
  escapeInto, appendBase16 and the SortedMaps were 302 M, so the writer is paid; derivationStrict's lowered parts and
  sameDerivation's token walk (nixstore_ts_samecontent 64 M, drvTokens 32 M) are the new cost.
- trikeshed.compare walked its two series a byte at a time; the derivations' scripts and a set's names it compares share
  long prefixes.  Its lowering now first skips eight bytes at a time while two 64-bit loads agree (byte series in one
  buffer of unit stride each, read through the buffer's address and its descriptor's offset), then walks the bytes to
  the one that decides; one `skip` builder makes both walks.  test/mlir/compare-words.mlir: views at offsets 0 and 3,
  every length 0..40 against every length 0..40, and each of 40 positions changed up and down: 0 wrong of 3,442 against
  a reference order, as the byte-at-a-time lowering (0 of 3,442 too).
- Result (Kali, 5 alternating runs against 69f16d4, perf user instructions): nixos-toplevel 12.572 -> 12.502 G (-0.56%),
  nixpkgs-73 10.636 -> 10.553 G (-0.78%), outputs identical.  Mac gate: exact 488/488 both schedules, mlir 64/0 (the
  new test), prims 121/121, fixbugs 27/27, confix AGREE, native-check 125/16/0, every probe set as at pass 62, the
  parse corpus IDENTICAL.  Live on Kali against Nix 2.35.4: all 19,478 probes byte-identical again (flakes on).
- Harness: the live probe keeps a stdout as its sha256 and its first 64 KiB; two --xml probes of a cyclic value print
  800 MB each and had filled Kali's /tmp (a 7.8 GB tmpfs) mid-run, so that later sets read "same 0, differ 0".
- Paid: the compare's tail tightened (C++ 22,218 -> 22,217 for the whole pass, the new path and the moveBlock address
  helper it shares with block moves included).

### Pass 65 (2026-12-03, from `9560f47`): an erratum to pass 62, and the cluster kernel's C++ taken out

- Erratum.  Pass 62 recorded "C++ 22,216 -> 22,200" (its commit message too).  That was measured with
  include/NixDialect/ToolDialects.h untracked, and scripts/cxx-lines.py counts tracked files only: the header's 18 lines
  were left out.  Measured per commit with `cxx-lines.py --rev`: 68e2026 22,217; 125deb9 (pass 61) 22,216; 69f16d4
  (pass 62) 22,218; e968705 22,218; 9560f47 (pass 64) 22,217.  So pass 62 broke the ratchet (+2), and pass 64 did not
  bring the tree back under pass 61's.  Why it was missed: the ratchet was read before `git add` of a new file, and no
  `--rev` check ran on the commit itself.  The rule from here: measure the ratchet on the commit (`--rev HEAD` after
  committing, or with every new file added first).
- The pay.  lib/Composite/ClusterRuntime.cpp (13 lines) was the only C++ of the TrikeShedRuntime library: a shim from two
  memref descriptors to composite::clusterOrder, whose fill-then-drain was already ClusterOps.mlir's mmx_order.  Its
  C interface (`_mlir_ciface_trikeshed_cluster_order`) is now the end of ClusterOps.mlir: the descriptors' sizes and
  strides checked as before (at most 23 keys, equal lengths, unit strides, else false and nothing written), every key
  read into a (key, index) row before mmx_order drains, each row's index written by an llvm.func emit.  TrikeShedRuntime
  is the lowered object alone (LINKER_LANGUAGE C); docs/BTRFS-COMPRESSOR.md says so.
- Verified: test/mlir/cluster-order.mlir's EXEC line (the 8- and 23-key permutations against their expected orders, the
  empty run, keys and order the same buffer, 24 keys refused with the output untouched, unequal lengths refused) prints
  0 on the Mac and passes on Kali (mlir 63/0 there, 7 RUN lines skipped).  C++ 22,217 -> 22,204 (`--base HEAD`, every
  file tracked), so 22,216 -> 22,204 since pass 61.
- Committed as two: 9a9cab9 holds the removal of ClusterRuntime.cpp alone (a `git add` that named the removed path
  failed, and the other files stayed unstaged), so that commit by itself does not configure; c5524ae has the rest.  The
  history is kept as it is (no amend): build either the second or neither.

### Pass 66 (2026-12-03, from `149cdaf`): nix-instantiate's argument forms (B56 closed)

- B56 was left at "a probe set of the other forms" since pass 34.  scratch gaps/p49/cli-forms.sh: 72 argument lists of
  nix-instantiate (a file by relative, ./ and absolute path, a directory, `.`, no file, stdin with `-`, -A paths into
  sets and lists and missing ones, --arg and --argstr with good, bad and missing values, auto-call of a function file,
  -E twice, -E with a file, two files, a missing file, a parse error, a throw, -I forms and `<x>` lookups, --parse,
  --json, --xml, an unknown flag, every flag with its value missing, derivations with and without -A, and the builtins
  that report the command's settings), run on Kali by Nix 2.35.4 and mlnix in a fixture directory.  At 149cdaf: 64/72.
- The 8: a flag's missing value said "flag '--arg' requires an argument" where Nix's Args::processFlag says "requires 2
  argument(s), but only 1 were given" (and nix-instantiate's own -A, by getArg: "'-A' requires an argument"); -A's
  missing attribute had no "Did you mean d?" (Nix's findAlongAttrPath suggests, as a select does); and a derivation
  instantiated without --add-root did not print Nix's printGCWarning ("warning: you did not specify '--add-root'; the
  result might be removed by the garbage collector", once a process).  All three as Nix's now (--add-root, -o and --type
  say getArg's words too).  72/72.
- Paid: DrvInfo's attrPath and outputs, written and never read, and getDerivations' prefix that only fed attrPath, gone.
  C++ 22,204 -> 22,201.

### Pass 67 (2026-12-03, from `c057a4b`): what a GC keeps from its roots (B72), and the package with ThinLTO (B70)

- Found by a probe of what the two GCs keep (scratch gaps/p49/gc-keep.sh on Kali: two derivations built, A's output
  rooted by an out link, B's .drv rooted by `--add-root`; each side's `--gc --print-dead`).  Nix 2.35.4, with its
  defaults (gc-keep-derivations true, gc-keep-outputs false): A.drv kept (the live output's deriver), A.out kept, B.drv
  kept, B.out dead.  mlnix: A.drv dead, B.out kept, its live set being the roots' closure with a derivation's outputs and
  without derivers, the two settings the other way round.  Row B72.
- Fixed: computeFSClosure takes includeDerivers; StoreGraph.mlir's closure walk reads a flags word and, with bit 1,
  pushes a path's deriver where it is valid (nixstore_walk_next 4); collectGarbage's live set is the roots' closure
  with derivers and without outputs, as Nix's markAlive computes it.  `--query --requisites --include-outputs` still
  follows outputs (1 path -> 2 on a built derivation).  gc-keep.sh 4/4 the same as Nix; the store answers correctly
  after a sweep (no swept path listed or valid; a second sweep deletes 0: scratch gaps/p49/gc-index.sh).
- Paid: nixstore_walk_next reads a path's info once for every kind of walk (one try, rethrown but for the GC's first
  pass).  C++ 22,201 -> 22,200.  Mac gate unchanged (exact 488/488 both schedules, mlir 64/0, native-check 125/16/0,
  every probe set, the parse corpus IDENTICAL).
- B70: default.nix's package built by Kali's Nix 2.35.4 (sandboxed, the lock's nixpkgs, LLVM 23) with
  `-DMLNIX_THINLTO=OFF` removed: configure says "ThinLTO across the C++ and the lowered modules: YES", the build took
  441 s, and the package's own mlnix is exact 488/488 on both schedules.  But the package executes more than
  kali-gen.sh's build of the same tree (clang 22, ThinLTO): nixos-toplevel 12.504 -> 13.603 G (+8.79%), nixpkgs-73
  10.551 -> 11.412 G (+8.16%), outputs identical.  Which part is ThinLTO and which nixpkgs' toolchain (LLVM 23, the
  stdenv's hardening flags, MLIR as shared libraries) is measured next with the package built as committed (OFF).

### Pass 68 (2026-12-03, from `ad1047e`): a sweep's report as Nix's (B17 closed)

- Measured first (scratch gaps/p49/gc-ab.sh, gc-bytes.sh on Kali): Nix 2.35.4's sweep prints "finding garbage collector
  roots...", "deleting garbage...", each "deleting '...'", "deleting unused links...", "note: hard linking is currently
  saving 0.0 KiB" on stderr and "N store paths deleted, X freed" on stdout; --print-live/--print-dead print "finding
  garbage collector roots..." and "determining live/dead paths...".  X is renderSize (bytes / 1024, then / 1024 while
  above 1024, one decimal, KiB/MiB/...) of the bytes Nix's _deletePath counts: a regular file's st_size when its link
  count is 1 or 2, never a directory's or a symlink's (0 B -> 0.0 KiB, 1023 -> 1.0, 5000 -> 4.9, 2,000,000 -> 1.9 MiB; a
  directory of 10 B, 5,000 B and a symlink -> 4.9 KiB).  mlnix printed only the deletions and "N store paths deleted".
- Done: deletePathRecursive adds a file's bytes as Nix's does; collectGarbage returns the sweep's total; the store
  command prints Nix's progress lines and renderSize.  mlnix's store has no links directory, so its links line and note
  are Nix's for an empty one.  gc-ab2.sh (files of 0 B to 2 MB, a directory, three paths; each set added, one path
  rooted, --print-live, --print-dead, the sweep; hashes and roots masked): 3/3 byte-identical, the deletion lines
  compared as a set: Nix deletes in its store directory's readdir order, which neither store fixes.
- Paid by KifChase.cpp's and KifLean.cpp's includes that KifTerms.h already makes (15 lines).  C++ 22,200 -> 22,198.
  Mac gate unchanged (exact 488/488 both schedules, mlir 64/0, native-check 125/16/0, every probe set, the parse corpus
  IDENTICAL).

### Pass 69 (2026-12-03): the package's build (B70 closed for x86_64-linux; U8 opened)

- Pass 67 found default.nix's package, with ThinLTO, 8.8%/8.2% more instructions than kali-gen.sh's build of the same
  tree.  Taken apart on Kali with the package built four ways by Nix 2.35.4 (each exact 488/488 on both schedules with
  its own binary; outputs identical in every A/B):
  - ThinLTO: the package as committed (OFF) against ThinLTO on: -6.71% (nixos-toplevel), -6.04% (nixpkgs-73).
  - nixpkgs' default hardening (the stdenv's flags: bindnow format fortify fortify3 libcxxhardeningfast pic relro
    stackclashprotection stackprotector strictflexarrays1 strictoverflow zerocallusedregs), all off: -6.10%/-5.37%;
    zerocallusedregs alone (it zeroes the call-used registers before every return) -3.92%/-3.47%.
  - The rest, the package without hardening against kali-gen.sh's (clang 22 against nixpkgs' clang 23, MLIR's
    libraries as nixpkgs builds them): 12.775 against 12.504 G on nixos-toplevel (+2.2%).
- Decided: ThinLTO is a build choice with nothing to weigh but its gate, so default.nix leaves MLNIX_THINLTO at AUTO
  where it was gated (x86_64-linux) and keeps OFF elsewhere (B70 closed there).  Hardening is a security policy: it
  stays the stdenv's, with the numbers in U8 for the maintainer.

### Pass 70 (2026-12-03, from `f4bbe8c`): nix-hash and `nix hash` as Nix's (B73)

- Found by a probe set of nix-hash's forms against Kali's Nix 2.35.4 (scratch gaps/p49/hash-forms.sh: files of known
  bytes, a directory with a file, a symlink and an executable, a dangling symlink; 53 argument lists): 22/50 at
  f4bbe8c.  The largest: nix-hash's default algorithm is MD5 (Nix's compatNixHash), mlnix's was SHA-256, so every
  `nix-hash PATH` without --type printed another hash.  Also: the flag that folds a digest to 20 bytes was ignored,
  --nix32 taken (Nix refuses it), an unknown flag read as a file name, a missing file and `--flat DIR` in other words,
  --type nope without Nix's list and blake3 without its experimental-feature error, `--version` refused.  `nix hash
  path|file` (hash-new.sh, 12 forms): mlnix printed base16 where Nix prints SRI by default.
- Done: cmdHash as Nix's compatNixHash and `nix hash path|file`: the algorithm by --type else MD5 (nix-hash) or SHA-256
  (`nix hash`, the --to-* forms), the format the last of --base16/--base32/--base64/--sri (default base16, `nix hash`
  SRI), the fold flag's compressHash to 20 bytes, flags it does not know refused, a path lstat'ed first (a dangling
  symlink is a NAR symlink, as Nix hashes it), --flat read through readChunks with Nix's plain readFile's words
  (rawWords).  --type's algorithm (algoOf) is shared with nix-store --add-fixed.  The legacy commands answer --version
  as "NAME (mlnix) 2.35.4" (the parentheses are each implementation's own, as Lix's say Lix), and nix-store checks for
  an operation before it refuses a flag ("unknown flag"), as Nix's does; an operation mlnix lacks (--read-log,
  --dump-db) says so instead of "no operation specified".
- Measured: hash-forms.sh 51/53 (left: --help, which Nix answers by running man, and --version's name), hash-new.sh
  11/12 (the --help hint names Nix's binary path), version-forms.sh 10/10; gc-ab2.sh 3/3 and cli-forms.sh 72/72 still.
  An `access()` in place of the lstat was tried first and lost the dangling-symlink probe (Nix hashes the link); the
  probe set caught it.  Mac gate unchanged (exact 488/488 both schedules, mlir 64/0, native-check 125/16/0, every probe
  set, the parse corpus IDENTICAL).
- Paid: readChunks' error words by a flag instead of a second reader in cmdHash; includes that Kif.h, KifTerms.h and
  Sumo.h already make (mlnix-kif.cpp, KifChase.cpp, KifTrikeShed.cpp); NixDialect.cpp's operand-type parse shared by
  its three readers.  C++ 22,198 -> 22,197.

### Pass 71 (2026-12-03, from `635f25a`): nix-store --delete deleted a rooted path (B74); store forms

- Found by a probe set of nix-store's operations against Kali's Nix 2.35.4 (scratch gaps/p49/store-forms.sh: each on
  its own chroot store holding the same content, two paths added, a derivation with out and dev outputs and a source
  instantiated and built; queries, --dump, --verify-path, --add-fixed, realise, --delete, errors): 17/33 at 635f25a.
  The worst: `nix-store --delete P` deleted P though a GC root kept it (Nix: "Cannot delete path ... since it is still
  alive. To find out why, ...", rc 1, nothing deleted).  Store::deletePath checked only referrers.  Row B74.
- Fixed: Store::deletePath is gone; --delete is the GC restricted to the named paths (collectGarbage's `only`, as Nix's
  gcDeleteSpecific): the roots' closure is live (pass 67's), a named path goes with the paths that refer to it and a
  derivation with the outputs it derived, all of them named and none live, or the command fails with Nix's words; each
  deletion is logged as it happens (`deleting '...'`), and the report ("N store paths deleted, X freed") is printed
  after an error too, as Nix's PrintFreed does.  --gc shares it.
- Also, in Nix's words: a path outside the store (`path "/tmp" is not in the Nix store`), --add and --add-fixed of a
  missing file (`opening file "..."`), --add-fixed with no algorithm ("first argument must be hash algorithm"),
  --add-fixed --recursive (a NAR hash; mlnix hashed the directory as a file and failed), realise's --add-root warning.
- Measured: store-forms.sh 30/37 (the 4 forms added since cover realise and --add-fixed's errors).  The 7 left are one
  gap: mlnix cannot build into a chroot store (it refuses: "the store directory is not physically accessible"), so on
  its side the derivation's outputs never exist and the queries of them differ.  Row B75 (open: a build sandbox).
  gc-ab2.sh 3/3, gc-keep.sh 4/4, gc-index.sh, hash-forms.sh 51/53, version-forms.sh 10/10, cli-forms.sh 72/72 still.
  Mac gate unchanged.
- Paid: --gc and --delete one branch; the query branch's forms one statement each; --add and --add-fixed one loop;
  printGCWarning one function for nix-instantiate and realise.  C++ 22,197 -> 22,191.

### Pass 72 (2026-12-03, from `8ae576e`): the new CLI's `nix eval` as Nix's (B76); pure mode's paths (B77)

- Found by a probe set of `nix eval` against Kali's Nix 2.35.4 with nix-command and flakes on (scratch
  gaps/p49/neweval-forms.sh: a file of attributes, a function file, a path flake; 50 forms, now 59): 24/50 at 8ae576e.
  cli.nix refused -f/--file, --apply and the experimental-features options ("unsupported option '-f' for 'nix eval'"),
  took an option before the command for the command ("'nix --extra-experimental-features' is not supported"), passed
  `path:./flake` on unresolved, printed with nix-instantiate's printer (`<LAMBDA>`; a derivation as its attributes; a
  nested `throw` fatal), evaluated --expr impure (Nix 2.35's is pure: currentSystem missing, getEnv ""), and every error
  showed cli.nix's and installable.nix's frames, which in Nix are C++ and show nothing.
- Done: cli.nix parses options by Nix's arity anywhere on the line (before the command too), says Nix's usage words
  through `mlnix __usage` ("flag '-f' requires 1 argument(s), but only 0 were given", "unrecognised flag", "'bogus'
  is not a recognised command", "no subcommand specified", "unexpected argument"), takes -f/--file and --apply (the
  function applied to the result, as Nix's), resolves `path:REL` against the working directory, runs --expr pure
  unless --impure, and names the attribute candidates as Nix does ("'a', 'b' or 'c'").  `mlnix eval` (what `nix eval`
  runs) prints by Nix's ValuePrinter, the TracePrinter mlnix already had for traces, unelided and forcing as it goes
  (`«lambda f @ file:l:c»`, `«derivation /nix/store/...drv»`, `«error: x»` inside a value); --raw's coercion error
  carries Nix's "while generating the eval command output".  formatError drops the frames and the position of mlnix's
  own corepkgs (<nix/cli.nix>, installable.nix, flake.nix, substitute.nix), which stand for Nix's C++.
- Measured: neweval-forms.sh 54/59 (left: --version's "(mlnix)" by design; four of pure mode, B77: mlnix's
  --pure-eval does not refuse an absolute path outside the store, which Nix's does for readFile, import and
  pathExists).  The language suite exact 488/488 on both schedules (it runs `mlnix instantiate`, whose printer is
  unchanged); store-forms 30/37, gc-ab2 3/3, hash-forms 51/53, version-forms 10/10, cli-forms 72/72 still.  Mac gate
  unchanged.
- Paid: mlnix.cpp's realMain answers help, --version and `derivation` in one statement each, useHugePages' second-image
  branch one statement.  C++ 22,191 -> 22,190.

### Pass 73 (2026-12-03, from `36477f3`): pure evaluation refuses paths as Nix's (B77 closed)

- Done: EvalState::realisePath, the one place every path-reading builtin and import find a path's physical place, now
  refuses in pure evaluation a path outside the allowed set with Nix's RestrictedPathError ("access to absolute path
  '...' is forbidden in pure evaluation mode (use '--impure' to override)").  The set is Nix's: the corepkgs, and each
  store path a string context realised, with its closure (Nix's allowClosure: `readFile (toFile "t" "x")` reads).
  pathExists answers false to a restricted path, as Nix's catches RestrictedPathError alone; realisedPath's force of a
  thunk takes Nix's "while realising the context of a path" frame.  nix-instantiate --pure-eval of a file outside the
  store is refused as Nix's is.
- Measured: neweval-forms.sh 58/59 (was 54/59; left: --version's "(mlnix)", by design), including readFile, import
  ./f.nix, pathExists /etc (false), the store file read through its context, `-f` (impure, as Nix's), and a flake that
  reads its own source (its flake.nix's directory is a store path with context).  store-forms 30/37, gc-ab2 3/3,
  hash-forms 51/53, version-forms 10/10, cli-forms 72/72 still; the language suite exact 488/488 on both schedules (no
  test runs pure); Mac gate unchanged (the parse corpus IDENTICAL; its +9.5% time is the Mac's load, 7-8, not this
  change, which does not touch the parser).
- Paid: SonDialect's and KifLean's two JSON string escapes are llvm::json's (`os << json::Value(...)`): the son-export
  of every test/mlir/son-*.mlir byte-identical, the Lean export of test/kif's certify cases (66,297 bytes) and of a
  file with a control character and a quote byte-identical.  C++ 22,190 -> 22,179.

### Pass 74 (2026-12-03, from `1dba50b`): `nix derivation show` as Nix 2.35.4's (B78)

- Found by a probe set against Kali's Nix 2.35.4 (scratch gaps/p49/drvshow-forms.sh: the same 8 derivations
  instantiated by each into its own chroot store, the output compared byte for byte): 0/8.  Nix 2.33 changed the
  command's JSON (version 4: `{"derivations": {BASE.drv: ...}, "version": 4}`, store paths by base name, inputs as
  `{drvs, srcs}`, a fixed output's hash in SRI with its method `flat`/`nar`/`text`, structured attributes beside the
  environment); mlnix still printed the old one.  It also took no `-r`, no output path (Nix shows its deriver's
  derivation) and no installable.
- Done: `nix derivation show` is lib/Corepkgs/derivation-show.nix (new, embedded as <nix/derivation-show.nix>), run by
  cli.nix through `mlnix eval --raw` with the command's store options: each argument resolved as Nix's installable (a
  .drv; an output by `nix-store -q --deriver`, refused in Nix's words when it has none; a store path not there, "is not
  a valid store path"; a flake reference by installable.nix), `-r` the closure over inputs.drvs, the record of
  builtins.storeDerivation (mlnix's own, the old format, which substitute.nix also reads) reshaped and printed by
  builtins.toJSON (sorted keys, compact: Nix's nlohmann output).  convertHash gives the SRI hash.  tools/mlnix.cpp's
  cmdDerivationShow, the old printer, is gone; formatError hides the frames of every mlnix-own corepkg (not Nix's own
  fetchurl.nix and derivation-internal.nix), and cli.nix passes --store-dir through.
- Measured: drvshow-forms.sh 8/8 byte-identical; the argument forms 6/7 (several paths at once, -r, --recursive, a
  source with no deriver, a path not there, a .drv and -r mixed); the seventh, an output path, needs the output built
  on mlnix's chroot store, which is B75; on the Mac, where mlnix builds into a --store-dir, the output form prints
  exactly what the .drv form does.  neweval-forms 58/59, store-forms 30/37, gc-ab2 3/3, hash-forms 51/53,
  version-forms 10/10, cli-forms 72/72 still; the language suite exact 488/488 on both schedules, mlir 64/0; Mac gate
  unchanged.
- C++ 22,179 -> 22,159 (cmdDerivationShow gone).

### Pass 75 (2026-12-03, from `ae5f368`): building into a chroot store (B75 closed for Linux); --delete's groups; fetches' temporaries

- B75 done (Linux): Store::realise no longer refuses a chroot store (`--store ROOT`) there.  The builder's child enters
  a user namespace (this user mapped to itself, so the outputs are its) and a mount namespace in which ROOT/nix/store
  is bound over /nix/store (enterStore), so the builder sees its inputs and writes its outputs at their logical paths,
  as Nix's sandbox has it.  macOS keeps the refusal (no mount namespaces); there --store-dir builds.
- Measured: store-forms.sh 30/37 -> 37/37 (the queries of a built output, realise, and the deletions of built
  outputs, which the build now makes possible to compare).  It found one more difference: Nix 2.35's --delete does not
  take a derivation's outputs with it (pass 71 had grouped them): deleting V alone deletes V, and E alone E, their
  validity after as Nix's (measured on Nix itself: four orders of delete).  drvshow-forms.sh 8/8 and the argument forms
  7/7 (the output path form needs the build; the probe now builds on both sides).
- Fetches' temporaries: builtins.fetchurl's download and fetchTarball's unpacked tree were left in /tmp when the fetch
  failed after them (a hash that does not match: 2 left by the five cases of scratch gaps/p49/fetch-tmp.sh before,
  0 after).  A scope guard (Gone) deletes them however the fetch ends; fetchGit's checkout uses it too (it had four
  deletes by hand).
- Every other set unchanged (gc-ab2 3/3, gc-keep 4/4, hash-forms 51/53, version-forms 10/10, cli-forms 72/72,
  neweval-forms 58/59); the language suite exact 488/488 both schedules, mlir 64/0; the composite check programs
  (scripts/*-check.cc) all PASS under ASan and UBSan; Mac gate unchanged.
- C++ 22,159 -> 22,157 (the namespaces +12, paid by the guard's four deletes and two try blocks folded).

### Pass 76 (2026-12-03, from `87d8484`): building as Nix 2.35.4 reports it (B79)

- Found by a new probe set against Kali's Nix 2.35.4, now that mlnix builds into chroot stores (pass 75): scratch
  gaps/p49/build-forms.sh, each form in a fresh directory on its own chroot store, Nix's sandbox off and one job;
  stdout, stderr (the builders' own lines aside), status and the result links compared.  3/19 at first.
- Done:
  - Store::buildPaths (new): Nix's queryMissing (a derivation with an output not valid is built, and so its inputs
    alike) and printMissing ("this derivation will be built:" / "these N derivations will be built:", each after the
    inputs it waits for, from the paths in order), then the builds.  nix-build and nix-store -r (now with --dry-run)
    collect their derivations and build them together, as Nix's buildPaths, then link and print.
  - BuildError (new): Nix's "Cannot build 'D'.  Reason: builder failed with exit code N.  Output paths: ..." and each
    dependent that failed by it ("1 dependency failed."); nix-build and nix-store exit 100 for it, the nix command 1.
  - The builder's stdout and stderr go through a pipe: passed on as they come (nix-build's), the last 25 lines kept for
    the nix command's report ("Last N log lines:", "> ...", "For full logs, run: nix log D").  A builder that wrote
    nothing has no tail, as in Nix.
  - The nix command's build (`mlnix build --nix-cli` from cli.nix): Nix's queryOutputs (the output specified, else
    meta.outputsToInstall, else every output) each linked (result, result-dev), installables numbered from 0
    (result, result-1), nothing printed unless --print-out-paths.  A result link is the logical store path, a chroot
    store's too; the GC's root scan already reads such a link.
  - "failed to produce output path for output 'out' at" quotes the path, and on a chroot store names Nix's own place
    for it (ROOT/D.chroot/root/P).
- Measured: build-forms.sh 28/29; the one left is the order Nix 2.35.4 builds two failing inputs of one derivation in:
  it is neither the inputs' path order nor their names' (measured with three failing inputs named so the two orders
  differ), and mlnix's (the path order) is kept.  store-forms 37/37, drvshow-forms 8/8 and 7/7, gc-ab2 3/3,
  gc-keep 4/4, hash-forms 51/53, version-forms 10/10, cli-forms 72/72, neweval-forms 58/59 unchanged; the language
  suite exact 488/488 both schedules, mlir 64/0; Mac gate unchanged.
- Paid: DerivationOutput::pathIn (an output's recorded or computed path: four copies of the expression), marshalDrv's
  and parseDerivation's per-kind switches as the rules they are, printStats' three ranked tables as one rankedOut,
  parseCommon's two-line branches as the file's one-line chain.  The stats print the same rows (the count-1 ties of
  `top ops` vary from run to run in the old binary as in the new).  C++ 22,157 -> 22,155.

### Pass 77 (2026-12-03, from `0e0e4a9` merged with master `feaae5d`): the nix command's store commands (B80)

- Found by a new probe set: scratch gaps/p49/nstore-forms.sh, 40 forms of `nix store SUB`, `nix path-info` and
  `nix log` on Kali, Nix 2.35.4 and mlnix each on a chroot store made the same way (a file, a tree with a symlink and
  an executable, a built derivation with an input), `registrationTime` masked.  0/40: cli.nix passed `nix store X` to
  nix-store whole, and had no `path-info` or `log`.
- Done, in cli.nix (Nix, not C++): `storeCommand` answers each sub-command as Nix's: path-info (-r, -s, -S, -h in
  renderSize's words, --json with Nix's deprecation warning), ls (-l in Nix's "%s %20d %s", -R, --json), cat (Nix's
  "is not a regular file" naming the path inside its store path), dump-path, path-from-hash-part, info, verify (-r),
  delete, gc (--dry-run's count), add / add-file / add-path (--mode flat, -n), diff-closures (Nix's grouping by
  name and version, its arrows, ∅ and ε, and a size change from 8 KiB on in colour), the sub-command list when there
  is none.  The boundary cli.nix stands on gains `fsLstat` (type, size, executable, a link's target; `fsReadLink`
  folded into it) and `storeInfo` (a valid path's info: SRI hash, sizes, references, deriver, ca, registration time),
  both declared in NixPrims.irdl.mlir.  `__say STATUS ERR [OUT]` lets cli.nix write to stderr and exit with a status.
- Build logs: the builder's output, already passed through a pipe (pass 76), is now also written where Nix keeps
  logs (LOGDIR/drvs/XX/REST, uncompressed, which Nix reads too; a chroot store's LOGDIR is Nix's own place in it).
  nix-store --read-log / -l reads it (an output's by its deriver), as does `nix log` with Nix's "got build log" line.
- The nix command's own evaluation now takes --store and --store-dir, so storeInfo and storeReal see the store asked for.
- Measured: nstore-forms 40/40; build-forms 28/29, store-forms 37/37, drvshow-forms 8/8 and 7/7, gc 3/3 and 4/4,
  hash-forms 51/53, version-forms 10/10, cli-forms 72/72, neweval-forms 58/59 unchanged; the language suite exact
  488/488 both schedules, mlir 64/0, prims 122/122; Mac gate unchanged.
- Paid: TracePrinter::print's loops counted twice (`cur` beside `i`) and its one-statement branches; KursiveDialect's
  own copy of mlnix_kursive_walk's declaration (Composite/Kursive.h has it); finishOptions' two NIX_PATH loops as one;
  four empty catch blocks written as two lines.  C++ 22,155 -> 22,147.

### Pass 78 (2026-12-03): the programs and sub-commands left (B81)
- Found by a new probe set: scratch gaps/p49/misc-forms.sh, 39 forms on Kali, Nix 2.35.4 and mlnix each on a chroot
  store holding the same paths, file:// URLs only: nix-prefetch-url (flat, --type, --print-path, --name, --unpack of
  one directory, of two entries and of one file, --executable, md5, a URL ending in /, a bad name, a hash given right
  and wrong, a missing file, usage errors), nix-collect-garbage (--dry-run, --help), `nix why-depends` (one path,
  --all, none, --precise), `nix flake metadata` (text, --json, path:) and `nix flake show` of two local flakes.  Before:
  nix-prefetch-url and nix-collect-garbage ran mlnix's own usage; why-depends and flake were "not a recognised command".
- Done, in cli.nix (Nix, not C++), each as Nix's source does it:
  - nix-prefetch-url (prefetchFile): the argument forms, the name (--name, else the URL's last non-empty path
    segment, checked in Nix's words), a path already there under a given hash taken as it is, else the fetch;
    "path is" on stderr, the hash in nix32 (MD5's in base16), the path with --print-path or PRINT_PATH=1.
  - nix-collect-garbage (removeOldGenerations, deleteGenerationsOlderThan): -d and --delete-older-than Nd (Nix's
    parseOlderThanTimeSpec and its words; the newest generation older than the time kept) in the state profiles,
    $NIX_STATE_DIR/profiles and the default profile's directory, then the GC (--dry-run: the count of what would go).
  - nix why-depends: Nix's Dijkstra over the reversed references, the nearest edge first, --all, --precise's file
    excerpts with the hash in colour, "does not depend on".
  - nix flake metadata / show for a flake in a local directory: the locked URL (lastModified, narHash), Nix's
    fingerprint (sha256 of "path:NARHASH;;LOCKFILE;lastModified=N" with the lock file Nix writes for no inputs), the
    date in local time, --json; show's tree with Nix's hasContent and visit (packages, devShells, checks, formatter,
    overlays, nixosModules, nixosConfigurations, apps, templates, hydraJobs, legacyPackages; another system "omitted";
    ANSI as Nix's).  A flake with inputs or a lock file is refused as not supported yet.
- Fixed on the way: `builtins.getFlake`/fetchTree of a path read narHash from the store's info, which is null in a
  read-only evaluation and refused a store path's context; it is now the tree's own NAR hash (`fsNarHash`), as Nix's.
  lastModified is the newest mtime in the tree (Nix's dumpPathAndGetMtime).  nix-store -r takes --add-root (Nix's
  realisePath: each path's root, R-N from the second, -OUTPUT past out) and --indirect; nix-store -q refuses two query
  kinds ("conflicts with earlier flag"); --help of nix-store, nix-hash, nix-instantiate, nix-build runs man as Nix's.
- The boundary gains `storePrefetch` (Nix's prefetchFile: download into $TMPDIR/nix-PID-N, unpack, hash, add),
  `fsNarHash` and `utcOffset`, declared in NixPrims.irdl.mlir; builtins.fetchurl and fetchTarball share
  storePrefetch's one fetch (fetchIntoStore), whose temporaries now go under $TMPDIR as Nix's do.  `fsUnlink` removes
  a tree.  `__legacy PROG --help|--version` and `__usage MSG PROG` let cli.nix answer as a legacy program.
- Incident (see the board, task t_8b40a108): while testing, `nix-collect-garbage --delete-older-than 3x` without
  --store swept the Mac's default store (~/.local/share/mlnix/root, no gcroots: 341 paths, 432 MiB).  Cause: the
  argument check sat in a let binding that nothing forced.  Now every check is forced (`seq days`) before anything
  acts; GC and delete forms are tested only on a scratch --store with a scratch HOME (the workspace skill says so).
- Measured: misc-forms 38/39 (the one left: nix-prefetch-url --version's "(mlnix)", as every program's); cli-forms
  72/72, version-forms 10/10, hash-forms 52/53 (was 51: --help), store-forms 37/37, gc-ab2 3/3, gc-keep as Nix's;
  the language suite exact 488/488 both schedules, mlir 64/0, prims 125/125, fixbugs 27/27, confix AGREE,
  native-check 125/16/0; the Mac gate's probe sets unchanged; the nixpkgs parse corpus IDENTICAL; fetch-tmp: nothing
  left in /tmp or $TMPDIR after a good fetch, a wrong hash or an archive tar cannot read.
- Paid: nix-prefetch-url and nix-collect-garbage out of tools/mlnix.cpp (both now cli.nix); fetchImpl's download,
  unpack and add folded into fetchIntoStore (with the expected path's shortcut), which storePrefetch shares; three
  mkdtemp templates into nixsys::tempDir, seven readlink buffers into nixsys::readLink, three HOME fallbacks into
  nixsys::home; three chroot-root strips into
  Store::toLogical; nix-instantiate's and nix-store -r's --add-root naming into permRoot; nix-store -q's seven flags
  into one kind; version() and manPage() into about(); the parser's select and hasAttr into one walk; three includes
  tools/mlnix.cpp no longer needs; --print-count dropped (the dry run counts --print-dead).  C++ 22,147 -> 22,146,
  dialect declarations +33 (the three new primitives).

### Pass 79 (2026-12-03, from `44c8b88`): `nix profile` as Nix 2.35.4's (B82)
- Found by re-reading the open surface after B81: `nix profile` had add/list/remove only, and its profile was a plain
  directory of links outside the store.  Measured with a new probe set, scratch gaps/p49/profile-forms.sh: 33 forms,
  Nix 2.35.4 and mlnix each in its own user and mount namespace with its own store bound at /nix (a profile's links
  are logical store paths, so a chroot store cannot hold a working one), HOME and profiles in scratch directories, a
  local flake whose packages a static busybox it carries builds.  3/33 at 44c8b88.  The worst finding: no GC root,
  so `nix-store --gc` deleted every package a profile held and left its links dangling.
- Done, in cli.nix (Nix, not C++), from Nix's src/nix/profile.cc, libstore/profiles.cc and builtins/buildenv.cc:
  a version is the store path `profile` (Nix's buildProfile tree: packages by priority then path, a directory linked
  whole until a second package has it, of two files the lower priority's, propagated-user-env-packages after, the
  skipped names; and manifest.json version 3 with each element's flake attribute, original and locked URL), referring
  to its packages; PROFILE-N-link is a GC root (nix-store -r --add-root), PROFILE switched by a rename; a version
  equal to the newest is not made again.  add (an element's name by Nix's getNameFromURL, name-N on a clash,
  --priority, "is already added", the conflict report with its fixes), list (--json, ANSI as Nix's), remove (names,
  store paths, --regex, --all, Nix's matcher warnings and counts), upgrade (path flakes looked at again, locked refs
  and non-flake elements warned), history (Nix's printDiff, the current version green, the date of each link),
  diff-closures (the store's diff-closures between versions), rollback (--to, --dry-run, Nix's words), wipe-history
  (--older-than with Nix's time spec, --dry-run).  Multi-line errors in Nix's printError form (errorWords).
- Shared with pass 78's code rather than repeated: generationsOf, deleteGenerations and olderThan serve
  nix-collect-garbage too; diffClosuresWith serves `nix store diff-closures`; pathLock and civil serve flake metadata.
- The boundary gains `storeAddTree` (a tree added with references, as Nix adds a profile version); `storeValid` goes
  (`storeInfo P != null` says the same, for substitute.nix and derivation-show.nix).  installable.nix can return the
  attribute path it resolved (withPath), which a profile element records.
- Measured on Kali against Nix 2.35.4: profile-forms 33/33 (from 3/33); misc-forms 38/39, cli-forms 72/72,
  version-forms 10/10, hash-forms 52/53, store-forms 37/37, gc 3/3, build-forms 28/29, nstore-forms 40/40,
  drvshow-forms 7/7, neweval-forms 58/59, all as before.  On the Mac: the language suite exact 488/488 both
  schedules, mlir 64/0 (flake.mlir's nix-command cases among them), prims 125/125, fixbugs 27/27, native-check
  125/16/0, the gate's probe sets unchanged, the nixpkgs parse corpus IDENTICAL.
- Paid: storeValid's primop; the references loops of storeImportNar and storeAddTree as refsOf; fsWrite's and
  fsUnlink's bodies one statement each; storeImportNar's existence check before a removal that tolerates absence.
  C++ 22,146 -> 22,145.  docs/NIX-CLI.md updated (its parts table had storeValid and lacked passes 77-79).
- Probe environment: Kali gained busybox-static (sudo, as authorized) so the flake can carry a static builder.

### Pass 80 (2026-12-03, from `b82867f`): `nix shell` and `nix run` as Nix 2.35.4's (B83)
- Found by listing Nix 2.35.4's commands (`nix --help`) against cli.nix's dispatch: `nix shell` and `nix env` were
  missing, `nix run` handled only a package's bin/NAME.  Measured with a new probe set, scratch
  gaps/p49/shell-forms.sh: 56 forms, each side in its own user and mount namespace with its own store at /nix,
  scratch HOME, a local flake (packages with one and two outputs, one propagating another, one whose bin is a link,
  apps of type "app" and a bad one) built by a static busybox it carries.  2/56 at b82867f.
- Done, in cli.nix from Nix's src/nix/env.cc, run.cc, app.cc, libcmd/installables.cc, installable-flake.cc,
  outputs-spec.cc and flakeref.cc:
  - `nix shell` / `nix env shell`: the installables built one by one, each one's outputs in store path order (Nix's
    toStorePaths: a StorePathSet each, appended), PATH their bin directories (links followed, checked to be in the
    store) and those of propagated-user-env-packages breadth first, before the PATH there was; --command (all the
    rest), else $SHELL or bash; with -E or -f each attribute path is one installable.
  - `nix run`: apps first (apps.SYSTEM.NAME, then packages...), Nix's type check ("should have type 'app'"), an app's
    program context realised and its program checked to be in the store, a derivation's bin/mainProgram; the
    arguments after the installable (with or without --).
  - Nix's MixEnvironment for both: -i/--ignore-env, -k, -u, -s NAME VALUE, its five usage errors (the parse-time
    three, the two checked after the build), the environment handed to the program.
  - Installables: REF#ATTR^OUTPUTS (the last ^; * for all; an output the derivation lacks in Nix's words); a flake
    installable's default outputs are Nix's InstallableFlake rule (outputSpecified's name, else
    meta.outputsToInstall, else out) and `nix build` now builds just those; a path that is a flake.nix names its
    directory (warned) and a directory without one is searched up (notice; a .git or / ends the search, in Nix's
    words).  `nix env` and `nix profile` without a sub-command list theirs as Nix's usage error does.
  - A child command's failure is the command's: its own words already on stderr, its status returned (runSelf no
    longer throws "mlnix X failed").
- The boundary: `procEnviron` (this process's environment) is new; `procExec` takes an `env` and reports a failed exec
  in Nix's words ("unable to execute"), status 1.  nixstore_ts_argv (lowered, StorePathOps.mlir) now gives an empty
  argument as "" (an empty Text's pointer is null, which ended argv early: `procRun` lost every argument after an
  empty one too); procExec builds argv and envp with it.
- Measured on Kali against Nix 2.35.4: shell-forms 56/56 (from 2/56); profile-forms 33/33, misc-forms 38/39,
  cli-forms 72/72, version-forms 10/10, hash-forms 52/53, store-forms 37/37, gc 3/3, build-forms 28/29, nstore-forms
  40/40, drvshow-forms 7/7, neweval-forms 58/59, as before.  On the Mac: the language suite exact 488/488 both
  schedules, mlir 64/0, prims 126/126, the gate's sets unchanged, the parse corpus IDENTICAL.
- Paid: kif-chase and kif-lean resolved a theory's ontology with the same lines; now eachOntologyEdge in KifTerms.h
  (and KifLean's now redundant SymbolTable include); fsMkdir's EEXIST check folded into its call.  C++ 22,145 ->
  22,142.
- Found and left for its own pass: `import` of a .drv file (Nix gives the derivation's outputs) is not supported.

### Pass 81 (2026-12-03, from `a475883`): `import` of a store derivation (B84)
- Found in pass 80 (recorded there as left): realising an app's program context the way Nix's UnresolvedApp::build
  does needs the derivation's outputs, and `import /nix/store/X.drv`, Nix's way to get them, parsed the ATerm as Nix.
  Measured with a new probe set, scratch gaps/p49/import-drv.sh: 13 forms on twin chroot stores (attribute names, the
  first output in name order, every output's path and context, drvPath's deep context, the name, toString, a .drv
  outside the store, a missing one, `--raw`).  1/13 at a475883.
- Done: Nix's src/libexpr/imported-drv-to-derivation.nix as lib/Corepkgs/imported-drv-to-derivation.nix, with the
  part Nix does in C++ (derivationToValue: drvPath with the deep context, each output's path with its own, the output
  names, the env's name) written in Nix in front of it, from builtins.storeDerivation's record and appendContext.  The
  C++ import only recognises a valid store .drv and calls the file (importDerivation, 8 lines).
- Shared rather than repeated: derivationStrict's structured `outputs` list read through wordsOf; fetchGit's URL
  coercion once (and its unused allRefs flag forced, not stored).
- Measured on Kali against Nix 2.35.4: import-drv 13/13 (from 1/13); shell-forms 56/56, profile-forms 33/33,
  misc-forms 38/39, cli-forms 72/72, version-forms 10/10, hash-forms 52/53, store-forms 37/37, gc 3/3, build-forms
  28/29, nstore-forms 40/40, drvshow-forms 7/7, neweval-forms 58/59, as before.  On the Mac: the language suite exact
  488/488 both schedules, mlir 64/0 (flake.mlir gains SEARCHUP, OUTPUTS and IMPORTDRV for passes 80-81), prims
  126/126, the gate's sets unchanged, the parse corpus IDENTICAL, the derivation escape probe identical.
  C++ 22,142 -> 22,142.
- Seen, not changed: printing a derivation whose `outputs` repeat a name.  Nix 2.35.4 prints the lazy value without
  error (`{ ... outputName = "b"; ... }`), as HEAD does; pass 63's binary threw "duplicate derivation output".  Nix's
  is the reference, so nothing to do.

### Pass 82 (2026-12-03, from `fea137e`): `nix nar` (B85)
- The gap analysis after pass 81 listed Nix 2.35.4's commands against cli.nix's dispatch.  Still missing: nar, copy,
  develop, print-dev-env, search, repl, registry, config, key, edit, bundle, fmt/formatter, daemon, upgrade-nix, help,
  help-stores; and the legacy programs nix-env, nix-shell, nix-channel, nix-copy-closure.  `nix nar` was picked first:
  self-contained (no store, no network), with an existing NAR reader and writer underneath.  Measured with a new
  probe set, scratch gaps/p49/nar-forms.sh: 47 forms (pack of a tree, a file, a link, an empty directory, a missing
  path; cat of files, of a directory, a link, a missing name, a single-file NAR, a truncated NAR; ls of the root, a
  directory, a file, a link, with -l, -R, -lR, -d, -dl, -dR, --json, --json -R, the --json -d usage error; the
  sub-command errors).  0/47 at fea137e.
- Done, in cli.nix from Nix's src/nix/nar.cc, cat.cc, ls.cc and dump-path.cc: pack (and the deprecated dump-path,
  with Nix's warning) writes `nix-store --dump`; cat and ls restore the NAR into a scratch directory (removed after)
  and read it, MixLs's listText and listNar rules; ls --json's narOffset (where a regular file's contents start in
  the NAR) computed from the format's sizes.  Their errors in Nix's words; a truncated NAR's in Nix's
  ("unexpected end-of-file", where mlnix said "NAR truncated": nix-store --restore too).
- Measured on Kali against Nix 2.35.4: nar-forms 47/47 (from 0/47); every other probe set unchanged (import-drv 13/13,
  shell-forms 56/56, profile-forms 33/33, misc-forms 38/39, cli-forms 72/72, version-forms 10/10, hash-forms 52/53,
  store-forms 37/37, gc 3/3, build-forms 28/29, nstore-forms 40/40, drvshow-forms 7/7, neweval-forms 58/59).  On the
  Mac: the language suite exact 488/488 both schedules, mlir 65/0 (test/mlir/nix-nar.mlir new), prims 126/126, the
  gate's sets unchanged, the parse corpus IDENTICAL.  C++ 22,142 -> 22,142.
- Next by the same list: `nix copy` and `nix-copy-closure` (closures between stores; testable with two chroot stores),
  `nix registry` and `nix flake` commands that read the registry, `nix-env` (profiles, the largest).

### Pass 83 (2026-12-03, from `77e2d30`): `nix copy` (B86)
- Next by pass 82's list.  Measured with a new probe set, scratch gaps/p49/copy-forms.sh: 15 forms, each side with its
  own pair of chroot stores (a leaf, a path referring to it, an unrelated one): copies of one path, of a closure, of
  several, a second copy with nothing to do, --store as the source, no --from/--to, a missing path, no installable, a
  file as installable, -o, --no-recursive into an empty store.  After each the destination's valid paths
  (`nix-store -q -R`) and its store directory's files are compared too.  Nix copies unrelated paths on several
  threads, so its "copying path" lines are compared sorted.  0/15 at 77e2d30.
- Done, in cli.nix from Nix's src/nix/copy.cc and libstore's copyPaths: the paths (store paths, or installables built
  in the source store), their closures unless --no-recursive, those the destination lacks copied references first
  (each one's NAR dumped from the source, imported with its path info by storeImportNar), Nix's lines, -o links
  rooted in the destination, Nix's errors (no --from/--to, a path the source lacks).
- Found and fixed on the way, both mlnix bugs a copy exposed: storeImportNar registered a path whose references were
  not valid (Nix's registerValidPaths refuses it: "path '...' is not valid"; substitution never hit it since it imports
  references first), and `nix-store -q -R` of an invalid path answered the path itself as its closure (Nix's
  queryPathInfo refuses it).
- Kept: the one form left (14/15).  When Nix refuses a path (--no-recursive into a store without its reference), it
  has already restored the path's files and left them, with a .lock, unregistered in the destination's store
  directory; mlnix checks first and writes nothing.  No store query can see Nix's leftovers.
- Measured on Kali against Nix 2.35.4: copy-forms 14/15 (from 0/15); every other probe set unchanged (nar-forms
  47/47, import-drv 13/13, shell-forms 56/56, profile-forms 33/33, misc-forms 38/39, cli-forms 72/72, version-forms
  10/10, hash-forms 52/53, store-forms 37/37, gc 3/3, gc-keep, build-forms 28/29, nstore-forms 40/40, drvshow-forms
  7/7, neweval-forms 58/59).  On the Mac: the language suite exact 488/488 both schedules, mlir 66/0
  (test/mlir/nix-copy.mlir new), prims 126/126, the gate's sets unchanged, the parse corpus IDENTICAL.
  C++ 22,142 -> 22,142.
- Left from the list: `nix-copy-closure` (it copies over ssh only), `nix registry`, `nix-env`, `nix develop`/
  `print-dev-env`, `nix search`, `nix repl`, `nix config`, `nix key`, `nix edit`, `nix bundle`, `nix fmt`,
  `nix daemon`, `nix upgrade-nix`, `nix help`.

### Pass 84 (2026-12-03, from `dc9c9d9`): `nix edit` (B87)
- Next by the list of Nix's commands: `nix edit`, an evaluation and an editor, probeable without a terminal.
  Measured with a new probe set, scratch gaps/p49/edit-forms.sh: 25 forms (EDITOR a script that prints its
  arguments, named so that some get +LINE: show, vim-like, emacs, nano, kak; EDITOR with arguments, empty (cat), a
  missing editor, failing ones; positions in the flake's store copy and on disk, a directory, without a line, with a
  bad line, none, a non-attribute; -f, --expr, the search-up, two installables).  0/25 at dc9c9d9.
- Done, in cli.nix from Nix's src/nix/edit.cc, libexpr's findPackageFilename and libcmd's editorFor: meta.position
  read from the installable's value ("cannot find position information for '...", Nix's message with its missing
  quote, when there is none), split at its last ':'; in pure evaluation (an installable or --expr without --impure)
  a file outside the store refused in Nix's words; $EDITOR (cat when unset or empty) split at whitespace, +LINE for
  emacs, nano, vim and kak, run through sh so a failure is reported as runProgram2 does ("program \"X\" failed with
  exit code N"; a missing program's message as Nix's forked child writes it, its colours kept wherever stderr goes).
- Measured on Kali against Nix 2.35.4: edit-forms 25/25 (from 0/25); every other probe set unchanged.  On the Mac:
  the language suite exact 488/488 both schedules, mlir 67/0 (test/mlir/nix-edit.mlir new), prims 126/126, the
  gate's sets unchanged, the parse corpus IDENTICAL.  C++ 22,142 -> 22,142.

### Pass 85 (2026-12-03, from `dd19333`): `nix registry` and the user registry (B88)
- Next by the list of Nix's commands.  Measured with a new probe set, scratch gaps/p49/registry-forms.sh: 22 forms,
  each side with its own HOME and XDG_CONFIG_HOME, the global registry off (`flake-registry =` in NIX_CONFIG, so no
  network); after each form the registry file's text is compared too.  Forms: list empty, add, add twice (replaced),
  add with ?dir=, add then nix eval of `mine#attr` and `flake:mine#attr`, remove, resolve of one and several
  references, a missing one through resolve and through eval, --registry FILE, the argument errors, a bad reference,
  the sub-command errors, a github: and a `mine/ref` from, remove of the last entry then list/resolve/eval/add.
  0/20 at dd19333 (two forms added during the pass).
- Done, in cli.nix from Nix's src/nix/registry.cc and libfetchers/registry.cc: add replaces an entry with the same
  `from` and keeps a target's dir as the entry's extra attribute; remove; list (the user registry's entries, "user  "
  as Nix pads it); resolve through the registries; the file as Nix writes it (nlohmann's dump(2): keys sorted, two
  spaces, "flakes": null once its last entry is removed).  lib/Corepkgs/flake.nix's normalize reads the user registry
  ahead of its built-in defaults, matching on id, ref and rev as lookupInRegistries does.
- Also: the multi-commands' "requires a sub-command. Available sub-commands:" wraps before "sub-commands:" for the
  long names (registry, derivation) as Nix's does; `nix derivation` alone now gets that message (it said "'nix
  derivation' requires a sub-command: show").
- Found by the new regression test, not the probe: after `remove` empties the registry the file holds
  "flakes": null, which both readers then failed on ("expected a list but found null").  Fixed, and two forms that
  exercise it added to the probe set (each form starts from a fresh HOME, so a multi-step one is needed).
- Left: `nix registry pin` (it locks a flake through fetchTree; mlnix's fetchers do not produce locked references
  for every input type yet).
- Measured on Kali against Nix 2.35.4: registry-forms 22/22 (from 0/20); every other probe set unchanged.  On the Mac:
  the language suite exact 488/488 both schedules, mlir 68/0 (test/mlir/nix-registry.mlir new), prims 126/126, the
  gate's sets unchanged, the parse corpus IDENTICAL.  C++ 22,142 -> 22,142.

### Pass 86 (2026-12-03, from `069fb25`): `nix search` (B89), and `--apply` keeping its argument
- Next by the list of Nix's commands (after the review handoff was refused: U9 records the master integration as
  blocked, and the loop goes on).  Measured with a new probe set, scratch gaps/p49/search-forms.sh: 26 forms on a
  local flake (packages with descriptions, a two-line one, no description, a non-derivation; legacyPackages with a
  plain set, recurseForDerivations sets, a throw at the top and inside a recursed set), and -f/--expr: one and two
  regexes, case, -e/--exclude, alternation, anchors, an interval, a character class, an invalid regex, no regex, no
  result, --json (with and without results), an attribute path into packages and into legacyPackages, a missing
  one.  stdout compared with its ANSI escapes, stderr with Nix's "evaluating '...'..." lines.  0/26 at 069fb25.
- Done: lib/Corepkgs/search.nix, the walk as search.cc's visit (name order, depth-first; a derivation a candidate;
  sets entered at the top, at a root given with a path, and below legacyPackages where recurseForDerivations is true;
  a failure under legacyPackages skipped as Nix skips its EvalError); cli.nix's search: the roots (Nix's
  getActualAttrPaths candidates that exist, or -f's/--expr's value), the regexes (all must match the attribute path,
  the name or the description; any --exclude match hides a package), case-insensitivity by lowering the text and the
  regex (a backslash's character kept, [:upper:] as [:lower:]), libutil's hiliteMatches (sorted, touching matches
  merged, Nix's colours), --json's object, the errors.
- Found and fixed: `mlnix eval --apply F` stored F's argument in the stack slot that then received F's result, so a
  function keeping its argument (`v: { k = builtins.attrNames v; s = v.a; }`) read the result instead: "Did you mean
  one of k or s?", or an infinite recursion for `v: { value = v; }`.  The argument is on the heap now (no line added).
- Kept: the one form left (25/26).  An invalid regex's message is the engine's own: boost's in Nix ("Unmatched
  marking parenthesis ( or \(. ..."), std::regex's in mlnix ("invalid regular expression '(()'").
- Measured on Kali against Nix 2.35.4: search-forms 25/26 (from 0/26); every other probe set unchanged.  On the Mac:
  the language suite exact 488/488 both schedules, mlir 69/0 (test/mlir/nix-search.mlir new, with the --apply case),
  prims 126/126, the gate's sets unchanged, the parse corpus IDENTICAL.  C++ 22,142 -> 22,142.

### Pass 87 (2026-12-03, from `6a8bf1f`): `nix key` and Ed25519 signing (B90)
- Next by the list of Nix's commands.  Measured with a new probe set, scratch gaps/p49/key-forms.sh: 22 forms.
  convert-secret-to-public on fixed keys (RFC 8032's test keys 1 and 2 as libsodium's 64-byte secret keys, a name
  with a colon in it, surrounding spaces, a trailing newline, a key too short, no colon, an empty name or key, empty
  input, bytes outside base64, an extra argument) compared byte for byte; generate-secret by its shape (NAME:86
  base64 characters and "==", no newline) and by each side's generated key converting to the same public key on the
  other side; two generated keys differing; the errors.  0/22 at 6a8bf1f: `nix key` was not recognised and mlnix
  had no Ed25519 signing.
- Done: lowered/nixstore/Ed25519.mlir gains TweetNaCl's crypto_sign (detached) and sk_to_pk beside the verification,
  on the module's own field, point and scalar arithmetic (seed hash and clamp, r = H(prefix || m) mod L, R = [r]B,
  h = H(R || A || m) mod L, S = (r + h·a) mod L), with a base64 entry; the primop cryptoSign { key; message; } calls
  it ("" for the public key).  RFC 8032 tests 1 and 2 (public keys and test 2's signature) are exact
  (scratch gaps/p49/ed-sign-check.sh, on the Mac and on Kali), and a signature round-trips through cryptoVerify.
  cli.nix's nix key: generate-secret from 32 bytes of /dev/urandom, convert-secret-to-public as Nix's
  parseColonBase64 and base64::decode (the name up to the first ':', newlines skipped, '=' ends the data, "invalid
  character" with Nix's empty %c, "key is corrupt", "secret key is not valid"); neither output ends its line, as
  Nix's writeFull does not.  stdin is read by a shell that hands it back as an internal sub-command's argument
  (procRun's children read /dev/null; builtins.readFile refuses a pipe, as Nix's does).
- Also: lib/Store/Ed25519.cpp is gone: cryptoVerify calls the MLIR entry directly, as cryptoSign does, so the bridge,
  its header declaration and the file went.  C++ 22,142 -> 22,142 (the new primop paid by that and by joining the
  CLI's --help and --version lines).
- Found on the way, recorded for the tests: FileCheck's RUN substitution replaces `%s` everywhere in the line,
  printf's format too (a test's `printf '%s' "$k"` printed the test file's path); use echo -n there.
- Left: `nix store sign` and `nix store copy-sigs` (signatures need to be kept in the store's path info; mlnix's
  path info has no `sigs` yet).
- Measured on Kali against Nix 2.35.4: key-forms 22/22 (from 0/22); every other probe set unchanged.  On the Mac: the
  language suite exact 488/488 both schedules, mlir 70/0 (test/mlir/nix-key.mlir new), prims 127/127, the gate's sets
  unchanged, the parse corpus IDENTICAL.

### Pass 88 (2026-12-03, from `0fe9782`): `nix flake` info, prefetch, archive, check, init, new, lock (B91)
- Next by the list: the nix flake sub-commands mlnix lacked (it had metadata and show, for flakes without inputs).
  Measured with a new probe set, scratch gaps/p49/flake-forms.sh: 23 forms, each in a fresh copy of the fixtures (a
  flake with packages, checks and lib; one with a path input; a template flake with three templates, one with a
  Markdown welcomeText; a flake whose package is not a derivation), each side on its own chroot store with the
  sandbox off and the global registry off; stdout, stderr, status and the files left in the work directory
  compared.  0/22 at 0fe9782.
- Done, in cli.nix from Nix's src/nix/flake.cc: `nix flake` alone (Nix's sub-command list) and an unknown one;
  info (metadata with Nix's deprecation warning); prefetch (the locked reference without its NAR hash, as
  lazyFetch's, on stderr, or --json); archive (--json: the source and its inputs; --dry-run); lock of a flake with
  no inputs (nothing to write); check (CmdFlakeCheck: the outputs in Nix's symbol order, their first appearance in
  flake.nix; each kind checked as Nix's: derivations with their .drv, apps, overlays, NixOS modules, templates,
  formatter, legacyPackages' systems, deprecated outputs warned, community outputs unchecked, others "unknown flake
  output"; other systems omitted unless --all-systems; then the local system's checks not yet valid built
  ("running N flake checks"); the first error with Nix's trace frames, libutil's code frame: the line before, the
  line, the caret, the line after, the file as the store's real path); init and new (CmdFlakeInitCommon: the
  template by Nix's candidates, copied entry by entry with "wrote", "skipping identical file" and "refusing to
  overwrite" conflicts, git add -N in a git work tree, the welcomeText rendered as Nix renders Markdown to a
  terminal for headings, paragraphs, lists, emphasis, code and links).
- Fixed on the way: flake metadata's Locked URL escaped '/' in the NAR hash as %2F; Nix keeps it (its query
  encoding escapes '+' and '=' only); a flake whose hash had a '/' printed a different URL and fingerprint input.
- Checked and not a bug: a regex with `\]` outside a bracket (`\[([^]]*)\]`) is rejected by mlnix, and by Nix too
  (scratch gaps/p49/regex-brackets.sh: ten bracket forms, all the same on both).
- Left (7 of 23): every form on a flake with a path input, because Nix writes its flake.lock first ("warning:
  creating lock file", "• Added input") and mlnix does not create lock files yet; then `nix flake clone`,
  `prefetch-inputs`, and the report of a check whose build fails.
- Measured on Kali against Nix 2.35.4: flake-forms 16/23 (from 0/22); every other probe set unchanged.  On the Mac:
  the language suite exact 488/488 both schedules, mlir 71/0 (test/mlir/nix-flake-init.mlir new), prims 127/127, the
  gate's sets unchanged, the parse corpus IDENTICAL.  C++ 22,142 -> 22,142.

### Pass 89 (2026-12-03, from `96ecd2b`): flake.lock as Nix's (B92)
- Next: the gap pass 88 left, flakes with inputs, for which Nix writes flake.lock first.  Nix's rules read from
  libflake/flake.cc (lockFlake, computeLocks, the warnings) and lockfile.cc (toJSON's dumpNode, getAllInputs, diff),
  and its output recorded on Kali (scratch gaps/p49/lock-bytes.sh, lock-src.sh).  The probe set rewritten, scratch
  gaps/p49/flake-forms.sh: 29 forms; the fixtures now sit at the same absolute path for both sides, so lock files
  (which record absolute paths) compare byte for byte; a flake with a nested path input, a flake = false input and a
  follows; create, update all, update one input, lock twice (nothing the second time), --no-write-lock-file,
  metadata (text and --json), show and archive of it, nix eval of it, metadata of the inner flake (it gets its own
  lock).  17/29 at 96ecd2b.
- Done, in cli.nix: the lock as a tree of nodes (locked, original, flake, inputs: a node or a follows path); declared
  inputs parsed as Nix's parseFlakeInput (url or attributes, flake = false, follows relative to the declaring flake,
  inputs.X.inputs.Y overrides, an ancestor's winning); computeLocks' reuse of the old lock's node when its original
  is unchanged and the input is not being updated; the JSON as toJSON writes it (depth first in input order, a node
  named by the input that reaches it first, NAME_2 on a clash, nlohmann's two-space dump, a final newline);
  LockFile::diff (Added, Removed, Updated inputs in input-path order, each reference with its date); the warnings
  ("creating lock file \"PATH\": ", "updating lock file \"PATH\":", "not writing modified lock file of flake ...");
  `nix flake lock`; `nix flake update [INPUT...] --flake REF`; --no-write-lock-file; every command's local
  installable locked as it is resolved (installable's reference, the one place references are resolved, so a
  "searching up" notice is not repeated); flake metadata's Inputs tree (bold names, "follows input", each node's
  locked reference and its UTC time) and fingerprint over the real lock; archive --json with the inputs' sources.
  The flake's own source is taken before its lock is written, as Nix's lockFlake reads the tree first (its metadata
  shows the narHash without the new flake.lock: scratch gaps/p49/lock-src.sh).  flake.nix's lockless path follows a
  follows (an input "dep/sub" is that input of dep).
- Measured on Kali against Nix 2.35.4: flake-forms 29/29 (from 17/29 at 96ecd2b); every other probe set unchanged.
  On the Mac: the language suite exact 488/488 both schedules, mlir 72/0 (test/mlir/flake-lock.mlir new), prims
  127/127, the gate's sets unchanged, the parse corpus IDENTICAL.  C++ 22,142 -> 22,142.

### Pass 90 (2026-12-03, from `dd6decc`): registry pin, flake prefetch-inputs and clone, nix fmt (B93)
- Next by the list: the small sub-commands that sit on machinery now in place.  Measured with a new probe set, scratch
  gaps/p49/misc2-forms.sh: 14 forms, each in a fresh copy of the fixtures at one absolute path and with a fresh HOME
  (registry pin writes the user registry; Nix's fetcher cache under HOME left out), the files each form leaves
  compared.  0/14 at dd6decc.
- Done, in cli.nix: `nix registry pin URL [LOCKED]` (Nix's CmdRegistryPin: the reference resolved through the
  registries, fetched, its locked attributes written as URL's entry; a path flake "is not locked" as Nix warns; a
  relative path refused in Nix's words); `nix flake prefetch-inputs` (the lock made current, each locked input
  fetched once, "fetching 'REF'..."); `nix flake clone --dest` of a path flake (the tree copied; Nix's Input::clone);
  `nix fmt [-- ARGS]` and `nix formatter run` (CmdFormatterRun: the current directory's flake's formatter.SYSTEM
  built, its program run with the arguments and PRJ_ROOT); `nix formatter` alone.
- Also, in the builder: umask 0022 before the exec, as Nix's derivation builder sets it (it inherited the caller's:
  a 0002 umask made group-writable outputs where Nix's are not).  The line it shares paid for it: C++ +0.
- Found in the probe: `nix fmt -- ARGS --store S` passes `--store S` to the formatter (it follows `--`), so the form
  names its store before `--` (an exported STORE per side) for both to build into their chroot stores.
- Measured on Kali against Nix 2.35.4: misc2-forms 14/14 (from 0/14 at dd6decc); every other probe set unchanged.
  On the Mac: the language suite exact 488/488 both schedules, mlir 72/0, prims 127/127, the gate's sets unchanged,
  the parse corpus IDENTICAL.  C++ 22,142 -> 22,142.

### Pass 91 (2026-12-03, from `4ad9383`): store path signatures (B94)
- First by the list: `nix store sign` / `verify --sigs` / `copy-sigs`, which needed signatures in a path's info (mlnix's
  PathInfo had none).  Nix's rules from src/nix/sigs.cc, verify.cc, path-info.cc and libstore's path-info.cc
  (ValidPathInfo::fingerprint: `1;PATH;sha256:NIX32;NARSIZE;REFS`).  A new probe set, scratch
  gaps/p49/sigs-forms.sh: 19 forms, each on fresh chroot stores holding two added files and two built derivations,
  keys made by Nix's `nix key generate-secret`.  4/19 at 4ad9383 (the four that need no signature).
- Done: PathInfo carries `sigs` and `ultimate`; the info file gains `sig:` lines and `ultimate: 1` (a path built here,
  as Nix's ultimate trust), read through StoreGraph.mlir's key table (seven keys now); storeImportNar takes `sigs`
  (substitute.nix passes a narinfo's Sig: lines, `nix copy` the source's), storeInfo answers `signatures` and
  `ultimate`, a new primop storeAddSignatures (Nix's addSignatures: the new ones added, their count).  In cli.nix:
  `nix store sign -k KEY [-r]` (each path's fingerprint signed with cryptoSign; "added N signatures"), `nix store
  verify` (CmdVerify: an ultimate path trusted when no signatures are asked for, a content-addressed one always,
  else its valid signatures counted against --sigs-needed under --trusted-public-keys; "path '...' is untrusted",
  status 2; --no-trust, --no-contents), `nix store copy-sigs -s STORE` (the signatures of a path whose NAR hash, size
  and references agree; "imported N signatures"), `nix path-info --sigs` (the path padded to the longest, then
  "ultimate", "ca:CA" and the signatures) and --json's signatures and ultimate (from the info, no longer guessed from a
  deriver).  The value-taking options belong to their sub-command (sign's -k; copy-sigs' and verify's -s, verify's
  -n), since path-info's -s is --size and add's -n is --name: a first version that took -s everywhere failed
  nstore-forms' `nix path-info -s` (38/40), caught by the full set.
- C++: the new fields and primop paid by a helper the three registration sites share (a path's info from its tree:
  path, NAR hash and size) and by merging single statements: 22,142 -> 22,139.
- Found on the way: Kali's /tmp (a 7.8 GB tmpfs) was full of the chroot and namespace stores the probe harnesses
  leave (615 of them), and a full /tmp made sets fail where nothing had changed (shell 4/56, hash 20/53, import-drv
  "0 of 0").  Removed (scratch gaps/p49/kali-tmp-clean.sh: only jim's directories holding nix/store or nix/var, older
  than 15 minutes, unused), and each set now runs with ~/gaps-mlnix/clean-new-stores.sh after it.
- Measured on Kali against Nix 2.35.4: sigs-forms 19/19 (from 4/19); every other probe set at its recorded score.  On
  the Mac: the language suite exact 488/488 both schedules, mlir 72/0, prims 128/128, the gate's sets unchanged, the
  parse corpus IDENTICAL.

### Pass 92 (2026-12-03, from `38d7aec`): nix-env's queries and generations (B95)
- Next by the list: `nix-env`, the largest legacy CLI mlnix had none of (called by that name it answered "unknown
  command '-qa'").  Nix's rules from src/nix/nix-env/nix-env.cc (main_nix_env, opQuery, filterBySelector,
  pickNewestOnly, queryJSON, the generation operations), libexpr's get-drvs.cc (getDerivations, PackageInfo's queries,
  checkMeta), libstore's names.cc (DrvName), profiles.cc and libutil's table.cc (printTable).  A new probe set,
  scratch gaps/p49/env-forms.sh: 51 forms, each on its own chroot store with a fresh HOME (every nix-env run makes
  ~/.nix-defexpr and its channel links; an operation the default profile's ~/.nix-profile link), the files left
  compared (the work directory whole, so a removed profile version shows); a fixture expression with versions,
  multiple outputs, meta, a recursed and an unrecursed set and a foreign system, and a fixture profile of three
  versions.  0/51 at 38d7aec.
- Done: mlnix called as nix-env runs cli.nix with "__env" first (one condition in tools/mlnix.cpp's dispatch).  In
  cli.nix: Nix's argument handling (short flag groups split, one operation, its flags and their values, --arg and
  --argstr, --dry-run's note), the start-up effects, the profile (-p, $NIX_PROFILE, ~/.nix-profile made when missing);
  --query of the profile's manifest.nix or -a of -f FILE (a child evaluation of the new <nix/env.nix>: Nix's
  getDerivations walk, auto-called with the arguments, along -A, each element's columns forced only as asked), the
  selectors (DrvName: a regex name and a version; up to three suggestions), the name sort ignoring case, the columns
  through printTable's alignment, -s's IPS, -c's comparison, --json as nlohmann's dump(2), --xml as Nix's XMLWriter;
  --list-generations (local time), --rollback, --switch-generation, --delete-generations (old, Nd, +N, numbers, a
  dry run), --switch-profile, each with Nix's lock file made and removed.  The deletion lines are shared with
  nix-collect-garbage (removeVersions) and the local-time stamp with `nix flake metadata` (localStamp).
- Found while writing it: a set with an `outPath` attribute is that path to builtins.toJSON (Nix's rule, which mlnix
  follows), so the walk's records and options never use that name.
- Left: installing, uninstalling, upgrading, --set and --set-flag (a nix-env profile version is a user environment
  with manifest.nix, built by Nix's buildenv.nix); the channels directory as an expression (~/.nix-defexpr's
  _combineChannels) is read as empty; S of -s is never set (nothing substitutes in a query).
- Measured on Kali against Nix 2.35.4: env-forms 51/51 (from 0/51); every other probe set at its recorded score.  On
  the Mac: the language suite exact 488/488 both schedules, mlir 72/0, the gate's sets unchanged, the parse corpus
  IDENTICAL.  C++ 22,139 -> 22,139.

### Pass 93 (2026-12-03, from `8ca1517`): nix-env's installs, removals, upgrades and flags (B95)
- Next by the list: the half of B95 pass 92 left, nix-env's writes.  Nix's rules from src/nix/nix-env/nix-env.cc
  (queryInstSources, filterBySelector's newestOnly, installDerivations, upgradeDerivations, uninstallDerivations,
  opSetFlag, opSet), user-env.cc (createUserEnv), buildenv.nix and libstore's builtins/buildenv.cc (builtin:buildenv).
  A new probe set, scratch gaps/p49/env2-forms.sh: 25 forms (-i by selector, -A, -P, -r, --priority, --dry-run; -e by
  name, unmatched; -u, --always; --set-flag priority and active; --set; a file conflict; meta.keep; --rollback and
  queries after).  Each side runs in its own user and mount namespace with its own store bound at /nix (a chroot store
  cannot hold a working profile: its links name logical store paths) and the user's own uid again (a nested user
  namespace: as mapped root, Nix's nix-env takes root's profile directories); compared are the outputs, the profile
  links, HOME's new files, and each version's user environment: its tree of links and its manifest.nix's text, so
  the store paths of both (made by the derivation and by the manifest's text) must agree.  0/25 at 8ca1517.
- Done: Nix's buildenv.nix as <nix/buildenv.nix>, unedited; its builtin:buildenv run by mlnix's builder as this
  program (`nix __buildenv`: cli.nix's buildEnv, which links the packages with the profileTree `nix profile` uses).
  In cli.nix: the sources (selectors over -f's derivations with pickNewestOnly's choice by system, priority and
  version; -A attribute paths; -E functions; store paths; --from-profile), the installed elements from the manifest,
  the lines Nix prints (installing, replacing old, uninstalling as std::partition leaves them, upgrading and
  downgrading, setting flag, the unmatched selector's warning), printMissing, then createUserEnv: each element as
  Nix's pseudo-derivation (its installed outputs, valid meta), the list in printAmbiguous's form added as
  env-manifest.nix referring to those outputs, the environment built, and the profile's next version (a new link
  unless the newest one has that path already).  `nix-store --nix-env` is the store's buildPaths without
  printMissing's lines (Nix's createUserEnv calls buildPaths alone); its builds are taken by name, as Nix's worker
  orders its goals.  <nix/env.nix> takes several attribute paths and answers each element's installed outputs and
  valid meta for the manifest.  -p is canonical, as Nix's absPath makes it.
- Paid: the content address of an added path (fixed:r:, text:, fixed:) written once (caOf), with infoOf taking the
  references and the address: addToStore, addTextToStore and a build's registration share them.
- Measured on Kali against Nix 2.35.4: env2-forms 25/25 (from 0/25), env-forms 51/51; every other probe set at its
  recorded score.  On the Mac: the language suite exact 488/488 both schedules, mlir 72/0, the gate's sets unchanged,
  the parse corpus IDENTICAL.  C++ 22,139 -> 22,136.

### Pass 94 (2026-12-03, from `7892314` and the D3M wip `e9dcb6a`): nix develop and print-dev-env (B96)
- Next by the list: `nix develop` and `nix print-dev-env`.  Nix's rules from src/nix/develop.cc (getDerivationEnvironment,
  BuildEnvironment's JSON and toBash, makeRcScript, CmdDevelop::run, CmdPrintDevEnv) and src/nix/get-env.sh.  A new
  probe set, scratch gaps/p49/dev-forms.sh: 25 forms (print-dev-env of a dev shell, of one with two outputs, with
  reference checks, with structured attributes, of a package, of a derivation without an `outputs` attribute, of a
  non-bash builder, of a missing attribute and a missing flake, by devShell.SYSTEM; --json of each kind; develop -c
  with quoting, -c env, -i -k, -s, --build, --configure, --phase build, --phase with -c, -c alone, interactive on
  /dev/null).  Each side in its own user and mount namespace with its store at /nix (the env derivation's paths
  must be the logical ones) under the user's uid, in a clean environment (`env -i`: no login variable reaches a
  form's output); the fixture flake's builder is Debian's static bash (bash-static, installed on Kali for this).
  0/25 at 7892314.
- Done: Nix's get-env.sh embedded unedited as <nix/get-env.sh> (the corepkg table takes .sh files; builtins.readFile
  reads a corepkg from the binary as import does).  storeEnvDerivation, a store primop: the derivation remade as
  getDerivationEnvironment remakes it (get-env.sh its one argument and an input source; allowedReferences and the
  rest dropped; structured attributes given back without outputChecks; NAME-env; input-addressed and fixed outputs
  deferred and filled in again) and written.  In cli.nix: the env derivation built (`nix-store -r --nix-cli
  --nix-env`), the first non-empty output read, print-dev-env's --json (BuildEnvironment's variables and functions)
  or makeRcScript's code (PATH and XDG_DATA_DIRS kept, the variables Nix ignores left out, escapeShellArgAlways, the
  outputs' paths rewritten to ./outputs/NAME, structured attributes' .attrs files written to a temporary directory),
  develop's script (the phase run in the flake's directory, or -c's command, or the interactive prologue), the
  shell nixpkgs#bashInteractive when the registries give a nixpkgs (else `bash`, with Nix's ignored error), and
  -i/-k/-u/-s as `nix shell` takes them.  installable.nix takes `dev`: devShells.SYSTEM.default and devShell.SYSTEM
  first, devShells.SYSTEM. before packages.
- Two of Nix's builder rules found missing on the way: a structured-attributes derivation's environment is its
  .attrs files alone (Nix's initEnv puts drv.env in the environment only without them; mlnix added both), and Nix
  2.35 builds in /nix/var/nix/builds/nix-PID-N (its build-dir default) for a store at /nix/store, which the
  environment's NIX_BUILD_TOP shows; mlnix does the same there, else a temporary directory.
- Paid: SortedSet's and SortedMap's row moves (an insert's settle, an erase's rotate and pop) written once each
  (settleRow, dropRow), which gives SortedMap its erase; CursorLowering's cloneBody was cloneWith with one
  argument; addToStore and addTextToStore share makeNew (skip a valid path, clear, write, canonicalise, register).
  The lowered modules' IR is byte-identical with the old CursorLowering.cpp (scratch gaps/p49/lowered-ab.sh).
- Measured on Kali against Nix 2.35.4: dev-forms 25/25 (from 0/25); every other probe set at its recorded score.
  On the Mac: the language suite exact 488/488 both schedules, mlir 72/0, the gate's sets unchanged, the parse
  corpus IDENTICAL.  C++ 22,136 -> 22,133.

### Pass 95 (2026-12-03, from `0ebd9e0`): a builder's environment as Nix's (B97); nix-shell measured (B98)
- Gap analysis after pass 94: of Nix 2.35.4's commands, the legacy `nix-shell` is missing entirely (B98), and it needs
  a derivation's environment as Nix sets it up, which led to the builder's own: mlnix did not implement passAsFile or
  exportReferencesGraph at all (a passAsFile attribute reached the builder as a plain variable).  Missed until now
  because no probe set built a derivation with either attribute; benv-forms.sh does.
- B97: the builder's environment made as Nix's DesugaredEnv makes it (libstore/build/derivation-env-desugar.cc):
  passAsFile's variables in files .attr-<nix32 SHA-256 of the name> (NAMEPath), exportReferencesGraph's NAME PATH
  pairs each a file of the validity registration of PATH's closure, a derivation's outputs' closures with it
  (computeFSClosure with includeOutputs), the path required in the input closure (Nix's inputPaths, collected now in
  realise's loop over the inputs).  Nix's three errors in Nix's words; the two that Nix raises while parsing the
  derivation carry its "… while parsing derivation" frame.  benv-forms 9/10 (0/10 at 0ebd9e0).  Left: B97b, the
  structured-attributes form, which belongs in the lowered .attrs.json writer.
- B98: nix-shell probed, not done: scratch gaps/p49/nixshell-forms.sh (28 forms; a fake stdenv whose setup defines
  runHook and puts the inputs on PATH, a fake <nixpkgs> with runCommand, hello and bashInteractive, a shebang script),
  Nix's outputs recorded with SHOW=1.  mlnix has no nix-shell, so the set's score is 0 by construction until it exists.
- Paid: the store flags nix-instantiate, nix-build and nix-store all parse (--dry-run, --add-root, --indirect,
  --nix-cli) moved into parseCommon, the parser only they use; a string's words (wordsIn) shared by derivationStrict's
  outputs and the builder's word lists; copyRecursive's unused parameter dropped; readFile's references in one
  expression.
- Measured on Kali against Nix 2.35.4: benv-forms 9/10 (from 0/10); every other probe set at its recorded score.  On
  the Mac: the language suite exact 488/488 both schedules, mlir 72/0, the gate's sets unchanged, the parse corpus
  IDENTICAL; the composite checks (rows, patricia, minmax, funnel; plain and ASan+UBSan) pass.  C++ 22,133 -> 22,129.

### Pass 96 (2026-12-04, from `ff61a12`): nix-shell (B98)
- B98 done in lib/Corepkgs/cli.nix (nixShell), dispatched as nix-env is (`__shell`), on Nix's nix-build.cc rules:
  the arguments (a #! nix-shell script's lines split as Perl's shellwords, -i's interpreter running the script with its
  arguments), the expression (-p's runCommand over <nixpkgs>, -E, a directory's shell.nix before default.nix, a store
  derivation itself, a script's paths relative to it) evaluated by `mlnix instantiate --nix-shell`, which gives
  inNixShell = true to a function whose formals name it (Nix's takesNixShellAttr: the root's for its attribute paths,
  the value's for its derivations); the inputs built but those --exclude matches; the shell NIX_BUILD_SHELL, else
  <nixpkgs>'s bashInteractive (built with the inputs), else `bash` with Nix's ignored error; Nix's rc script, the
  derivation's environment (passAsFile's variables in .attr-N files, structured attributes' .attrs files and their
  shell code from the builder's own writer), --pure keeping Nix's variables (and --keep's), --run/--command; bash
  interactive only when stdin and stderr are terminals, as Nix decides.
- Two primops for it: procIsatty (the interactive test) and storeAttrsFiles (the .attrs files with each output its
  placeholder, as nix-shell writes them, by the lowered writer the builder uses).  `--nix-shell` is a flag of the
  parser nix-instantiate and nix-store share: the inNixShell rule, and no --add-root warning (Nix's nix-shell prints
  none).
- Paid: nix-instantiate, nix-build, nix-store and nix-hash dispatched as `mlnix X` (one table, not two); the
  experimental-features flag and the --option setting one handler (the setting's value now split into words, as the
  flag's was: `--option experimental-features pipe-operators` is unchanged, a word containing it no longer counts);
  finishOptions' store directory and store root defaults written once each.
- Measured on Kali against Nix 2.35.4: nixshell-forms 28/28 (0/28 at ff61a12); every other probe set at its recorded
  score.  On the Mac: the language suite exact 488/488 both schedules, mlir 72/0, the gate's sets unchanged, the parse
  corpus IDENTICAL, the composite checks pass (plain and ASan+UBSan).  C++ 22,129 -> 22,125.

### Pass 97 (2026-12-04, from `1161848`, commit `39f211d`): exportReferencesGraph in .attrs.json (B97b); nix-hash and nix hash in Nix (B99)
- Gap analysis after pass 96: the hash programs still had C++ behind them (tools/mlnix.cpp's cmdHash, and readChunks'
  rawWords wordings), and `nix hash`'s dispatch was a guess: `nix hash` with no sub-command, an unknown word or an
  unknown flag fell through to nix-hash's behaviour, and the usage hint said nix-hash under `nix hash`.  Nix 2.35.4's own
  `nix hash` lists 7 sub-commands, of which mlnix has 2: the other 5 (convert, to-base16/32/64/sri) are B100, open.
- B97b: the structured-attributes form of exportReferencesGraph (Nix's derivationOptionsFromStructuredAttrs and
  pathInfoToJSON).  The lowered writer has a graph mode (nx_sa_graph) that reads the member: absent, nothing; not an
  object, 3 (the bridge warns Nix's warning and ignores it); an object whose values are strings or nested arrays of them
  (Nix's flatten), each (name, path) pair to the bridge; anything else, 4 (the bridge's error, in Nix's words, with the
  "while parsing derivation" frame).  The bridge then makes each name's array of path infos ({ca}, closureSize,
  narHash, narSize, path, references, valid) and splices it into the root object's text, so the writer sorts it and it
  replaces a member of that name, as Nix's json[key] does.
- B99: cmdHash gone.  nix-hash and `nix hash path|file` are cli.nix's nixHash (the prior session's work, finished
  here); `nix hash`'s dispatch answers Nix's words for no sub-command (its list), an unknown word and an unknown flag;
  the usage hint names the program invoked; `mlnix hash` is the nix CLI's hash (it was a C++ command, and would have
  become "unknown command" silently).  readChunks' rawWords went with cmdHash, its wordings now coming from cli.nix.
- Missed until now, and why: hash-new.sh tested only the forms that existed (`path`, `file`), not Nix's sub-command
  list, so the 5 missing sub-commands and the bare dispatch were invisible; and it called Nix by store path, whose
  usage hint prints that path, so the hint's program name could never compare equal (the skill's rule: call Nix by its
  name on PATH).  It now does, and the set has the bare-word and flag forms (14/14).
- Measured on Kali against Nix 2.35.4, all 29 probe scripts: benv-forms 15/16 (9/10 at 1161848; the one left is Nix's
  warning count: it warns on every parse of the .drv, 3 times for one nix-build, mlnix once), hash-forms 57/58 (52/53;
  --version's "(mlnix)", by design), hash-new 14/14 (12/13), and every other set at its recorded score: build 28/29,
  cli 72/72, copy 14/15, dev 25/25, drvshow 8/8, edit 25/25, env 51/51, env2 25/25, flake 29/29, gc-ab2 3/3, gc-keep
  4/4, import-drv 13/13, key 22/22, misc 38/39, misc2 14/14, nar 47/47, neweval 58/59, nixshell 28/28, nstore 40/40,
  profile 33/33, registry 22/22, search 25/26, shell 56/56, sigs 19/19, store 37/37, version 10/10.
- On the Mac: the language suite exact 488/488 both schedules, mlir 72/0, prims 131/131, fixbugs 27/27, native-check
  125/16/0, every archived probe set unchanged, the parse corpus IDENTICAL.  C++ 22,125 -> 22,124.

### Pass 98 (2026-12-04, from `d7cac6d`, commit `0903ac3`): nix hash convert and to-base* (B100)
- Gap analysis after pass 97: B100 was the only open hash row.  The rest of Nix's command list is unchanged:
  `nix repl`, `nix config`, `nix bundle`, `nix help`, `nix upgrade-nix` (and `nix daemon`, `nix-copy-closure`,
  `nix-channel`) are still missing from cli.nix's dispatch.
- B100: cli.nix's hashConvert and hashToBase, from Nix 2.35.4's src/nix/hash.cc (CmdHashConvert, CmdToBase) and
  libutil/hash.cc (parseAnyHelper).  A hash's type is its prefix (`sha256:...` or `sha256-...`) or
  --hash-algo/--type; its format SRI after a '-', else the encoding its length names (base16, nix32, base64); the
  no-type, type-mismatch and wrong-length errors in Nix's words, --from's format check, base32's deprecation
  warning as the flag is read, --to's default SRI, CmdToBase's warning.  The conversion is builtins.convertHash.
- Also: __say wrote stderr before stdout, and stdout was flushed only at exit, so a command that printed some
  hashes and then failed on a later one showed the error first in a merged stream; Nix prints each result as it
  goes.  __say now writes stdout (flushed) before stderr; hash-new.sh's `to-base16 SRI HEX` form measures it.
- Missed until now, and why: hash-new.sh tested only `path|file`, so the 5 sub-commands, their flags and their
  errors were never exercised; and every form had at most one output, so a partial result's stream order could
  not show.
- Measured on Kali against Nix 2.35.4, all 30 probe scripts: hash-new 61/61 (14/14 at 18f5f92), and every other
  set at its recorded score: benv 15/16, build 28/29, cli 72/72, copy 14/15, dev 25/25, drvshow 8/8, edit 25/25,
  env 51/51, env2 25/25, flake 29/29, gc-ab2 3/3, gc-keep 4/4, hash 57/58, import-drv 13/13, key 22/22,
  misc 38/39, misc2 14/14, nar 47/47, neweval 58/59, nixshell 28/28, nstore 40/40, profile 33/33, registry 22/22,
  search 25/26, shell 56/56, sigs 19/19, store 37/37, version 10/10.
- On the Mac: the language suite exact 488/488 both schedules, mlir 72/0, prims 131/131, fixbugs 27/27,
  native-check 125/16/0, every archived probe set unchanged (p15 1, p38lex 2, p42ops 26, p43print 1-2), the parse
  corpus IDENTICAL.  C++ 22,124 -> 22,124.
- Next: `nix repl` (the first of the remaining commands).  `nix config show` cannot be compared byte for byte
  (its values embed the reference Nix's own store paths, e.g. build-hook), and `nix upgrade-nix` needs the
  network, so repl is the next gap; a probe with piped input measures it.

### Pass 99 (2026-12-04, from `60bde0e`, commit `edf2525`): nix hash path --mode (B101)
- Gap analysis after pass 98: Nix's CmdHashBase also carries `--mode` (flat, nar, git), and the new CLI has no
  `--flat` (that is the legacy nix-hash's flag).  mlnix had them the wrong way round: `--flat` accepted under
  `nix hash path|file`, `--mode` refused.
- B101: on `nix hash path`, --mode flat sets the flat ingestion, nar clears it, git prints the disabled
  experimental feature's error, an unknown method Nix's "Unknown file ingestion method ..." and a missing
  argument the flag's; --mode anywhere else, and --flat outside nix-hash, are "unrecognised flag".
- Missed until now, and why: the hash sets used only the output-format flags; --flat was exercised only through
  hash-forms, the legacy program, where it is legal.
- Measured on Kali against Nix 2.35.4, all 30 probe scripts: hash-new 72/72 (61 at 0903ac3), hash-forms 57/58,
  and every other set at its recorded score: benv 15/16, build 28/29, cli 72/72, copy 14/15, dev 25/25,
  drvshow 8/8, edit 25/25, env 51/51, env2 25/25, flake 29/29, gc-ab2 3/3, gc-keep 4/4, import-drv 13/13,
  key 22/22, misc 38/39, misc2 14/14, nar 47/47, neweval 58/59, nixshell 28/28, nstore 40/40, profile 33/33,
  registry 22/22, search 25/26, shell 56/56, sigs 19/19, store 37/37, version 10/10.
- On the Mac: the language suite exact 488/488 both schedules, mlir 72/0, prims 131/131, fixbugs 27/27,
  native-check 125/16/0, every archived probe set unchanged, the parse corpus IDENTICAL.  C++ 22,124 -> 22,124.

### Pass 100 (2026-12-04, from `556d567`, commit `c762a6b`): nix repl (B102)
- Gap analysis after pass 99: the `nix` command list against Nix's src/nix directory left `repl`, `config`, `bundle`,
  `help`, `upgrade-nix` (and `daemon`); `nix repl` is the one a probe can measure offline.
- B102: `nix repl` is cli.nix's (the C++ front end enters cli.nix only when argv[0] is `nix`, so a probe calls it
  through a symlink named nix, as the store probes do).  Values print as Nix's libexpr/print.cc prints them (colours
  always on, depth 1 at the prompt, full after :p, pretty-printed collections, «repeated»), on stdout; the header,
  notices and errors go to stderr; each processed line ends with the mainLoop newline; :?, :t, :p, :a, :l, :ll, :r,
  :te, :q are Nix's; a line that does not parse yet is read on; `-f FILE` and `--expr EXPR` load a starting scope.
- The printer is a corepkg of its own, lib/Corepkgs/repl-print.nix (`<nix/repl-print.nix>`), because the child that
  checks a line imports it too: mlnix's tryEval does not catch every error Nix's REPL catches (an arithmetic type
  error escapes it in both Nix and mlnix), so a line is evaluated in a child with the very printer before it runs
  in-process, and an error ends that child, not the session.
- A bound line is a layer of the scope: `let __lN = { <piece> }; in let x = __lN.x; in ...`, so `y = x + 1` sees x
  while `x = x + 1` still sees the old x (Nix's addVarToScope: a thunk reads the slots that existed when it was
  parsed), and the innermost binding wins in the re-exported set.
- Fixed while verifying the first cut (it scored 82/94 of the corpus, which is 87/97 now):
  - trim removed one whitespace character per kind, so `  :q` was read as an expression: it strips repeatedly now.
  - the line files sat under a mktemp directory, so `./foo` resolved against it and printed there: they are written
    in the working directory (in the temp dir only when it is not writable) under a session-unique prefix, removed
    at the end, so relative paths resolve as they do in Nix's «string» parse.
  - `:l ./missing.nix` lost the header and exited 1, and `:l` of a file that does not parse killed the session
    (mlnix's tryEval does not catch a parse error): the path is normalized (`/./` collapsed, as canonPath does), a
    missing path is Nix's message, and a child `instantiate --parse` checks the file before the import.
  - an error in a line that uses a bound name said "undefined variable": the message child now evaluates the scope
    chain followed by the line, so `x + "a"` gives Nix's "cannot add a string to an integer".
  - a binding line was evaluated eagerly (a printer pass forces one level), so `x = throw "t"` was rejected: a
    binding is only parsed now, as Nix adds it as a thunk.
- Limits, by design or not: value identity is not visible to Nix code, so «repeated» compares by equality (two
  equal but distinct sets print as repeats where Nix prints both); :ll lists names sorted, while Nix prints its
  symbol table's order (source order, for a loaded file); error positions count the scope chain's lines above the
  line (Nix numbers from 1), and a bound value's error shows the chain's frames; :b, :bl, :i, :u, :sh, :doc, :log
  and :e are not implemented ("unknown command"), while Nix reads a missing argument from the next line and then
  builds, shells or edits; a flake installable is refused ("not supported yet"); an interactive tty session
  (readline, the prompt) is not reproduced - piped input is; `nix repl --help` is "unrecognised flag", as
  `nix eval --help` already was.
- Measured on Kali against Nix 2.35.4:
  - repl-corpus (gaps/p49/repl-corpus.sh, 97 piped sessions; each form's stdout, stderr and exit code compared in
    the same fixture directory): 87/97.  The 10 differences are the limits above: 2 error line numbers, :b :i
    :doc :log :e, 2 «repeated», 1 :ll order.
  - the other probe sets at their recorded scores except copy 13/15, dev 24/25, edit 24/25, nstore 39/40 and shell
    55/56 (hash-new 72/72, gc-keep 4/4): the pass-99 build p99a gives the same five numbers in this sweep
    environment (Kali-side, one set at a time), so they are the environment's, not this pass's; the recorded
    14/15, 25/25, 25/25, 40/40 and 56/56 were measured another way.  benv 15/16, build 28/29, cli 72/72,
    drvshow 8/8, env 51/51, env2 25/25, flake 29/29, gc-ab2 3/3, hash 57/58, import-drv 13/13, key 22/22,
    misc 38/39, misc2 14/14, nar 47/47, neweval 58/59, nixshell 28/28, profile 33/33, registry 22/22,
    search 25/26, sigs 19/19, store 37/37, version 10/10.
- On the Mac: the language suite exact 488/488 both schedules, mlir 72/0, prims 131/131, fixbugs 27/27,
  native-check 125/16/0, every archived probe set unchanged (p15 1, p38lex 2, p42ops 26, p43print 1-2), the parse
  corpus IDENTICAL.  C++ 22,124 -> 22,124 (the REPL is Nix).
- Next: `nix config` (show is a table of settings; a byte comparison needs the reference's own values masked),
  then `nix bundle`, `nix help`.

### Pass 101 (2026-12-04, from `c61bf90`, commit `141f74d`): nix config show (B103)
- Gap analysis after pass 100: of Nix's src/nix commands, `config` is the next a probe can measure offline, and mlnix
  read no nix.conf at all (only a few NIX_* variables, in C++), so a user's settings were ignored, not just unshown.
- B103: `nix config show [NAME]` is cli.nix's (configCommand/configShow) over lib/Corepkgs/config.nix, a corepkg like
  repl-print.nix: Nix's sources in its order (the system nix.conf, the XDG/user files reversed, NIX_CONFIG), its line
  syntax (comments, `name = value`, `include`/`!include`, `extra-nix-path`), its value types (bool true/yes/1,
  unsigned 32-bit, lint levels) and their errors, its unknown-setting warning (Nix 2.35.4's 133 names are known even
  where mlnix has nothing behind them) and the `name = value` listing (sorted, one trailing blank line).
- The settings reach the command: withSettings puts the overridden settings' flags after the sub-command's name
  (tools/mlnix.cpp's parseCommon) at runSelf and the direct eval, build, derivation show and store calls, so a nix.conf
  changes the evaluator's behavior: max-call-depth, show-trace, system, nix-path and cores were each compared through a
  command's output.
- Found and fixed while verifying: a trailing newline's empty token was a syntax error; split's separator entries
  ([ ] for "a:b") were kept as paths; `~` is not expanded in an include path (Nix takes it as a directory name); Nix
  settings mlnix has nothing behind (sandbox, substituters...) warned as unknown, which broke every probe set that
  puts them in NIX_CONFIG.
- Limits: pure-eval shows false (B104: Nix's nix CLI is pure by default); the full listing is 14 lines against Nix's
  133; `--json` is refused and `config check` is not a command; the settings flags cli.nix's own parser drops or
  rejects do not reach the settings (B105); Nix gates the command behind the nix-command experimental feature, mlnix
  has all features always on.  A pitfall for the next worker: a statement whose parenthesized argument list breaks
  across lines with a string on the next one can end the statement scanner elsewhere ("internal error: the scan ends
  this statement elsewhere", cli.nix:2054 as first written); on one line it parses.
- Measured on Kali against Nix 2.35.4: config-forms 66/67 (only pure-eval differs); the whole sweep at its recorded
  scores (repl-corpus 87/97, hash-new 72/72, cli 72/72, ...), with copy 13/15, dev 24/25, edit 24/25, nstore 39/40 and
  shell 55/56 the five the sweep environment gives pass 99's build too (pass 100's record).
- On the Mac: the language suite exact 488/488 both schedules, mlir 72/0, prims 131/131, fixbugs 27/27, native-check
  125/16/0, every archived probe set unchanged, the parse corpus IDENTICAL.  C++ 22,124 -> 22,124 (the work is Nix).
- Next: B104 (the nix CLI's pure-eval default), B105 (settings as global flags), then `nix bundle`, `nix help`.

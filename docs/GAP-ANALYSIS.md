# Gap analysis: the C++ relegated to MLIR

Asked for as: "continuous recursive gap analysis on the c++ relegation to mlir source code replacements in this project
following PRELOAD.md trikeshed ethos and fill-drain metaphors, using TRIES for cas and the btrfs-compressed heap stores"
(2026-11-27).  The census is `scripts/gap-census.py`; the numbers below are its run at `a8d3ae3`, sealed as that
revision's snapshot.  After every merge: `scripts/gap-census.py --seal`, then `--diff <the previous seal>` shows what
moved, scale by scale.  A gap closes when its row moves; a conversion that moves no row has not closed one.

## The yardstick

1. TrikeShed's PRELOAD.md: Join, Series and Cursor are the algebra; lazy views first, materialisation later; projection
   over mutation; side effects at the boundary.  In MLIR that means trikeshed/confix/kursive ops, not llvm loops over a
   record's fields (the bypass).
2. Fill-drain: a lazy composition (`combine`, `combineAll`, `series`, `slice`) drained once into cells sized ahead.  The
   drain is where a composition stops and cells begin.  A MutableSeries fills by append and drains once.
3. The trie CAS (TrikeShed `cas/CursorTrie.kt`): `HashTrie` keys rows by a digest's leading 8 bytes, one byte of fan-out a
   level, an open leaf filled by append and sealed, sorted by the digest's tail, as one immutable 16 KiB page; `LaneTrie`
   keeps a relation's fixed-width rows in 16 KiB segments with one appender and a published count, so a row never moves
   and a reader takes no lock.  Byte strings with shared prefixes (paths) keep the crit-bit trie (`Composite/Patricia.h`).
4. The heap store (docs/BTRFS-COMPRESSOR.md): clusters (a min-max heap and its pegs) fill and drain in key order, a
   drained block is sorted and emits as deltas into a sealed, compressed page (`BtrfsMetadataCompression`'s envelope);
   the funnel table answers point lookups past a dense window; inside the window a cell is computed, never probed.
   "Anything keyed by a sorted fixed-width tuple (an LSM run, a Nix store index, a CAS page) takes the same layer."

## Scale 0: the repository (`a8d3ae3`)

| measure | value |
|---|---:|
| C++ code lines (`scripts/cxx-lines.py`) | 22,822 |
| product MLIR (lowered/, utils/mlnixci/src): modules, lines, ops | 75, 36,796, 26,511 |
| ops in trikeshed/confix/kursive | 12.8% |
| ops in llvm | 12.8% (the rest: arith, scf, cf, memref, func) |
| functions that drain a composition | 64, 15.6% of the lines |
| GitHub linguist, C++ / MLIR bytes | 1,326,787 (25.6%) / 2,244,918 (43.3%) |

The census counts ops, not types (`!llvm.ptr` is not an llvm op), and a fill-drain function as one holding both a drain
and a combine or combineAll; the skill's ts-census.py and filldrain-census.py count more widely (11.0% with types; 80
functions with returned views).  Compare a census only with itself.

## Scale 1: subsystems

| C++ | code lines | | MLIR | lines | dialect ops | llvm ops | fill-drain lines |
|---|---:|---|---|---:|---:|---:|---:|
| lib/Eval | 4,691 | | lowered/nixeval | 14,510 | 12.3% | 14.6% | 30.0% |
| lib/Store | 1,941 | | lowered/nixstore | 9,139 | 14.5% | 9.3% | 9.0% |
| lib/Frontend | 2,102 | | lowered/nixfrontend | 3,260 | 0.0% | 8.6% | 0.0% |
| | | | lowered/nixfe | 1,037 | 6.8% | 4.2% | 33.0% |
| include/Composite, lib/Composite | 1,926 + 1,502 | | lowered/composite | 1,346 | 6.0% | 13.9% | 0.0% |
| tools | 1,280 | | lowered/tools | 464 | 19.6% | 2.8% | 44.4% |
| (mini-luci's server) | 0 | | utils/mlnixci/src | 6,929 | 18.7% | 17.8% | 0.3% |
| lib/Dialect | 4,998 | | lowered/kursive | 111 | 100% | 0 | 0 |
| include/Nix | 1,851 | | | | | | |
| scripts (*.cc checks) | 2,303 | | | | | | |

The writers are where fill-drain lives (nixeval 30%, nixfe 33%, tools 44%).  The readers (nixfrontend's scanners), the
store's kernels and the Composite ports are not: lowered/composite has no drain at all and 6% dialect ops.

## Scale 2: the store shapes

Every keyed or ordered store of the C++, the shape the yardstick gives it, and where its algorithm lives.

| shape now | C++ sites | users | algorithm | dialect ops | TrikeShed's shape | gap |
|---|---:|---|---|---:|---|---|
| crit-bit trie (`Patricia<V>`) | 16 | srcToStore, fileEvalCache, autoArgs (Eval.h); the store's `drvs` and `answers` (LocalStore); `prehashes`, filterSource's kept/given (StorePaths); Prefetch's seen lines | lowered/nixstore/Patricia.mlir, 351 lines | 0.5% | crit-bit over lane rows (paths); nodes and rows as series read with `at`, keys compared `unsigned`, the set's plan one drain | the right shape, written as an llvm line-port |
| funnel of clusters (`GrowFunnel`, `MinMaxHeap`, `Pegs`) | 18 | `drvByContent` (Store.h: a derivation's first record by content fingerprint, the one product client); `trikeshed.cluster_order` (no product user) | lowered/composite/ClusterOps.mlir, 663 lines | 0.0% | the heap store: fold/argMin over a cluster's rows, the level walk a lazy series of buckets | the right shape, written as an llvm line-port; no sealed page and no delta emit anywhere |
| open addressing (`WordTable`, `TextTable`) | 45 | symbols and baseEnv by name; opIdx, attrPositionBases, dynamicPositions, primForOp, attrSymbols, OpCounts by an address; the printers' seen sets; KifTptp; fromTOML's tables | include/Composite/Table.h, 205 C++ lines | C++ | by name: TrikeShed interns through the funnel (AtomLexicon over FunnelHashMap); by an address: a dense row, minted when the op is (append's row, anchor's mint) | C++; the address-keyed tables wait on G1 |
| sorted rows (`SortedSet`, `SortedMap`, `sortRows`) | 139 | a derivation's inputs, outputs and env; references and closures; the attrs rows | SortedRows.mlir (168 lines, 20.4%), Rows.mlir (683 lines, 11.0%) | 11-20% | fill, then one sorted drain: `sorted` + `bisect` + `zipnext` over split rows | an insert out of order rotates the rows (O(n) each); rows are bytes at a stride, not a dialect type |
| files at the boundary | 20 | the store's index: `<stateDir>/info/<hash>-<name>`, one text file per valid path; the prefetch replay list (~/.cache/mlnix) | LocalStore.cpp, Prefetch.cpp | C++ | HashTrie by the path's hash part (log, sealed sorted pages, directory); referrers as sorted (ref, referrer) rows | `allValidPaths` is a readdir and a sort, `queryReferrers` reads every info file, `deletePath` asks it before each deletion |

## Scale 3: functions

The C++ left, by span (code lines): `registerBuiltins` 636 and `registerStoreBuiltins` 203 (the primop tables),
`mlnix-parse` main 209, `derivationStrict` 202, `printStats` 163, `cmdStore` 144, `runEvalCommandIn` 128, mlnix-kif main
118, `registerBoundary` 103, `Indexer::index` 96, `callFunction` 86, `parseCommon` 82, `fetchGit` 81, `createBaseEnv` 79,
`Store::realise` 79, `runBuilder` 78, `fetchImpl` 76, `marshalDrv` 72, `loadPrimDialects` 70, `splitSeries` 67,
`printValueAsJSON` 64.  Most are glue the recipe keeps (registration, process, I/O, MLIR's API); the composition in
`derivationStrict`, `printStats`, `cmdStore` and `printValueAsJSON` already went to MLIR, leaving forcing and throws.

The bypass, by the census's rule (a product function of 30 ops or more that loops and has under 10% dialect ops): 84
functions, 7,946 ops.  The largest: the scanners (`confix_scan_nix` 944, `lx_default` 482, `lx_ind` 184, `lx_string`
136, `nixev_ts_toml_scan` 204, `tm_number` 153, `tm_basic` 115, `confix_scan_checked` 125, `js_string` 104, `nx_word`
104), mini-luci's pre-dialect server (`query_run` 246, http `main` 171, `evaluate_with` 143, `serve` 108), `xw_value`
172, `nixfe_ts_strip` 160, `sg_xxh3` 157 and `sha512_compress` 154 (scalar cores), `mlnix_rows_sort_u32` 115 and
`mlnix_rows_sort` 109, `nixstore_ts_drvparse` 112, `ceq_attrs_eq` 103, `nixev_ts_replace` 97, `narr_node` 94.

## Scale 4: the roots

Declared with no lowering: `trikeshed.append`, `anchor`, `cell`, `resolve`, `reversed`, `contains`, `rows`,
`cursorSelect`, `cursorCombine`, `cursorJoins`, `pivot`, `tensor`.  Lowered but in no product module: `reify`, `take`,
`splitSelect`, `row`, `joins`, `select`, `domain`, `facet`, `adjacency`, `closure`, `cluster_order`, `eitherLeft`,
`eitherRight`; `confix.scan/size/row/kid/bands`; `kursive.pattern/rejected/bol/eol/empty`.

## The gap tree

Each gap names what it blocks and what closes it.  A child gap closes only after its root.

Status at fc2924b (2026-11-27 17:30; the ledger has each merge):
- 19:00: Anthropic's usage limit on claude-fable-5-2 ran out (it resets at 00:00 on 2026-12-03): lanes g1land, stb, stf
  and cxrt died mid-finish and kifc and kift before their first step.  Their heads are pushed as branches (gap/g1,
  gap/stb-wip, gap/stf-wip with the lead's checkpoint of f4's unbuilt work, gap/cxrt-wip, gap/cxrt-all-wip).  G1 is
  being gated by the lead on gap/wave1 (its proofs were done on its final tree); stb, stf and cxrt are being finished by
  Sonnet 5.5 lanes (brief scratch gap/finish-brief.md: the user's hierarchy, "Sonnet fixes"), kifc and kift restarted
  on Haiku 5.5 ("Haiku performs").
- G1: landed by lane g1land on branch gap/g1 inside the wave's ratchet (-24 since a8d3ae3 with the toJSON writer on a
  lane and swsi); fromJSON's 2.2-2.6% was attributed (the children phase: adjacency's node test) and fixed in the
  lowering (3cd96ea: 1.011-1.014 now); on gap/wave1 at 3cd96ea, gated next.
- G2's root closed (part 6: a drain of plain elements is one memmove, the sorts' row moves are drains at parity);
  `rows`/`cursorSelect` still do not lower.  G3a closed (Patricia, address arithmetic left), G3b closed (part 7, the
  store index), G3c open (after G1: the address-keyed tables are the evaluator's, another session's files now).
  G4a closed, G4b closed by measure, G4c closed (the store index's sealed pages are its first client).  G5 closed
  (SHA-256, SHA-1, MD5 in MLIR).  G6 the user's word.  G7 partly (ciq, swci; mini-luci links no C++).  G8 another
  session's files now (branch gaps/loop: Nix 2.35.4's forcing and error wording across lib/Eval, 811 lines changed).
- New:
  - **G9, the store's C++** (lib/Store 1,904 + its headers): lanes stb and stf hollow it to interfaces.
  - **G10, MLIR's API C++** (3,926).  The lowerings that build a fixed algorithm with the C++ builder go into calls of
    a runtime written in MLIR (cluster_order's pattern): lane cxrt on Confix's three (278 lines), then CursorLowering
    (1,205) after G1 lands.  The unused upstream dialects' reach, read off the code: PDL takes the laws of j
    (TrikeShedDialect's folds, TwinRouting's foldPairs: about 40 lines) and needs native constraints for the rest
    (ForwardUnobservableIdentity's one-use and dialect tests); devirtualizePrims runs at evaluation time and was moved
    off the pattern driver for 1.5% of the evaluator's cycles, so it stays a walk; eliminateDeadBindings and son's
    passes (MustForce, defer, mint, release, export) are analyses over graph regions, which PDL and the transform dialect
    do not express.  So G10's mass moves by the runtime method, not by PDL.
    Sized at 3cd96ea (CursorLowering.cpp 1,733 lines with G1's lane ops): the lowerings of region-free ops, whose
    algorithm is fixed, are the method's reach: adjacency 57 (users JsonRead, StoreGraph, StructuredAttrsOps: hot, the
    fromJSON children phase), closure 80 (tests and KIF's parked TptpClosure only), compare 38 (ten nixeval modules:
    hot, inlined today), parts 42 (seven modules and mini-luci), and the lane's page management (G1 assessed it: every
    lane op a call saves about 100 lines, but costs a JSON read 11-33% unless the runtime's IR is inlined).  About 300
    lines; the ops with a region (fold, where, sorted, bisect, anchor, drain) inline the caller's region and stay.  The
    method's price on a hot op is cxrt's measurement to come (its columns phase cost 20% more as a call before
    inlining).  A runtime that implements a trikeshed op cannot itself be written in that op: the census should report
    such kernels apart (as it does scalar cores), or they read as bypass rows (ClusterOps' mmx_sift is one today).
  - **G11, the store index's bypass**: nine StoreIndex functions loop outside the dialect (lane swsi).
  - **G12, KIF/SUMO's theory has four representations** (the user's scope decision 3 gates it): KifChase.cpp's
    `struct Terms` (interned ids), KifLean.cpp's own `struct Terms` (a second interner, with its own unify and subst to
    replay the chase's proofs) and KifTptp.cpp's Node tree, Names and SymSet; kif-to-trikeshed (KifTrikeShed.cpp) has a
    fourth, the KifTerm rows (tag, name, kids) that compiled queries read.  The root: the theory as rows once, one
    layout every pass reads; then each pass's algorithm moves whole into a kernel over the rows (the chase: a round a
    fold over the rules, its index sorted rows and bisect; Lean's replay over the same rows; the TPTP cache's closures
    as adjacency and closure, kift's first family).  Moved a piece at a time a pass costs C++ (kift's first family +24:
    the C++ cache's sets laid out as graphs and read back), and a kernel that brings its own interning is C in MLIR
    syntax (kifc's, rejected): measured 2026-11-27, decision 3 below.

- **G1, MutableSeries is not in the dialect** (root).  `append` and `anchor` have no lowering, and `append` has no count
  operand, so a growable series cannot be lowered without changing every cursor's ABI (the append lane, 2026-11-25).
  TrikeShed's answer is LaneTrie's: rows in fixed pages, a published count, a row that never moves; the fill is appends,
  the drain copies the pages into one buffer of the known count, and every series op reads the drained buffer.
  Blocks: the hand-spelled appends and anchors (43 and 10 in the 2026-11-22 audit), every grow callback a bridge keeps
  (JsonRead's stack, the room protocols), the LaneTrie and HashTrie leaves (G3), son's pool rows, and dense rows for the
  address-keyed tables.
- **G2, fixed-width rows have no dialect form in use** (root).  `reify`, `take`, `splitSelect` and `row` lower but no
  product module uses them, and `rows`/`cursorSelect` do not lower.  So Patricia's nodes, a cluster's rows, the Attr rows
  and the store's sorted rows are byte offsets in llvm.  Closes by reading such rows as series (`text` over the buffer,
  `at`, `compare unsigned`) and by lowering `rows`; the line-ports are the oracle.
- **G3, the trie CAS.**  (a) Patricia.mlir in dialect forms (after G2).  (b) The store's index as a HashTrie keyed by
  the path's hash part, with the referrers as sorted rows: today one text file per path, and the referrers of one path
  cost a read of every file (after G1).  (c) The address-keyed tables as dense rows (after G1).  The name tables
  (symbols, baseEnv) stay open addressing until a funnel measures faster: they are the evaluator's hottest lookups.
- **G4, the heap store.**  (a) ClusterOps.mlir in dialect forms (after G2).  (b) SortedSet and SortedMap built out of
  order fill and drain once (`sortRows` + `uniqueFirst`, both lowered) instead of rotating per insert.  (c) The sealed,
  delta-compressed page: not built in mlir-nix or in TrikeShed's CursorTrie (its pages are sorted, not compressed); the
  store index (G3b) is its first client.
- **G5, the CAS digests.**  SHA-512 is MLIR (Sha512.mlir); SHA-256 goes to CommonCrypto, OpenSSL or llvm::SHA256, SHA-1
  and MD5 to llvm::.  Closes by the same recipe as Sha512.mlir, if the time holds: SHA-256 is hot (drvByContent exists
  to skip it), and CommonCrypto may use the SHA instructions.
- **G6, the scanners** (ConfixScan, LexScan, TomlScan, JsonRead: 0-1% dialect ops, the four largest bypass rows).  The
  ruling: regex only as kursive combinators; another scanner already merged as a cf machine is redone only on the
  user's word.  kursive2's lexer as a kursive walk cut 152 C++ lines and cost 5-9% (held back, `2fffc12`).
- **G7, mini-luci's pre-dialect modules** (api, http, eval, corpus, confix, series: about 3,500 lines of llvm).
- **G8, the eval core** (Eval.cpp 2,459 lines: dispatch, forcing, calls).  Either is lowered now (`eitherLeft/Right/Fold`,
  CmpOps' error channel), so a module can return its error and the bridge throw once; the dispatch itself waits on son
  ops the evaluator runs.
- **What stays C++ by the recipe**: MLIR's API where it builds regions from an op's own region or analyses IR
  (passes, verifiers, the type conversions), the KIF tools (on the user's scope decision), registration tables, Nix's
  error wording (the evaluator's callbacks).  Retired from the list on 2026-11-27: process and file I/O (the store index
  and mini-luci call the C library from MLIR, with per-system words) and the lowering of a fixed algorithm (G10).

## The queue

Wave 1 (2026-11-27): G1 (lanes: append and anchor lowered with LaneTrie's shape, then their consumers), G3a (Patricia
in dialect forms), G4a (the clusters and the funnel in dialect forms), G5 (SHA-256, SHA-1, MD5 in MLIR, gated on time).
Wave 1b (same day, files no wave-1 lane touches): printValueAsJSON's composition as fill-drain (toJSON, `eval --json`,
structured attrs: the writer gap of lib/Eval/Formats.cpp), and G7's query path (utils/mlnixci/src/api.mlir: query_run's
hand-spelled fills, folds and offsets, then facet, page and report).
Wave 2, after G1: G3b with G4c (the store index as a HashTrie with sealed pages), G3c, G4b.  On the user's word: G6.
<<<<<<< HEAD
||||||| fc2924b
G3b and G4c started early (2026-11-27, lane `sidx` from b77b980): a HashTrie's leaves are fixed 16 KiB pages and its log
is a file, so the store index needs no growable series and does not wait on G1.  Lane `gc` (from 0db2780) takes the
quadratic referrer scan out of nixstore_ts_gc meanwhile, with trikeshed.adjacency's counts.
sidx's first pass (12:18, wip 9e3619b, C++ -1): `<stateDir>/info.trie`, an append-only mapped file derived from the info
files (still the truth), paths and references keyed by the hash part's first 64 bits, 256-way nodes over leaves sealed
as pages of sorted deltas with restarts every 16 rows and a RAW fallback (pages about 44% of their rows), records
holding the info text; staleness by the info directory's token and its entries' count and sum (old binaries take no
lock), flock between processes, another boot's index rebuilt.  Referrers at 20,000 paths 7.3 G -> 187 M instructions
(size-independent on an unchanged directory); 100 deletes at 5,000 paths 192.8 G -> 23.9 G (each still reads the
directory once).  594 + 1,742 store commands old/new identical.  Finishing: rebase onto eae7ad5, the GC interplay,
the gates on both platforms, the 5,000/20,000-path differential.
G2's lowering started too (lane `drain` from eae7ad5): a drain of plain elements as one llvm.intr.memmove (the value
semantics; the old element loop smears only under an overlap no product drain may have), constant counts kept constant,
then Rows' row moves as drains and ClusterOps without its loop-idiom flag, each within 2% by instructions retired.
G5's remainder runs as lane `sha256hw` (SHA-256 with the CPU's SHA-2 instructions; a platform switches within 5%).
Its first pass (13:25, wip ebc0236, C++ -25): Sha256.mlir (buffering, the portable rounds), Sha256Arm64.mlir and
Sha256X86.mlir (one block a call, the state as two vectors), the form chosen once per process (getauxval on Linux, always
on Apple, cpuid on x86).  The Mac's CommonCrypto (cycles a message 0.91-1.03x) and mlnix-os's OpenSSL (1.000-1.013x) give
way to it; Kali's x86 without SHA-NI keeps OpenSSL (the portable rounds run at half its AVX2 code's rate).  CommonCrypto
and llvm::SHA256 are deleted.  The SHA-NI form is verified under qemu-x86_64 -cpu max only.  Finishing: one commit, the
bench by instructions, the 1M-case harness on the Mac.

## Ledger

Each merge, `gap-census.py --seal` on the new master and `--diff` against the previous seal.

- `0db2780` (2026-11-27, wave 1 part 1: trie, digest, ciq; C++ 22,822 -> 22,815).  Patricia.mlir 0.5% -> 17.2% dialect
  ops, no llvm load, store or GEP left (318M sets old/new in lockstep).  MD5 and SHA-1 lowered (Md5.mlir, Sha1.mlir:
  1.07M inputs each against CommonCrypto and llvm::); SHA-256 stays on the platform code, the MLIR form measured 10x
  slower than CommonCrypto's SHA instructions (parked: branch digest-sha256-mlir).  query_run's counts, selections and
  offsets in trikeshed forms (mlnixci fill-drain lines 0.3% -> 4.3%; 2,173 replies identical).  Repository: fill-drain
  functions 64 -> 71 (15.6% -> 16.9% of the lines); bypass 60 -> 61 functions at 6,204 ops (Patricia's set left it;
  MD5's and SHA-1's update loops came in: they could buffer as Sha512.mlir does, with slices drained).
  Linux (mlnix-os, LLVM 22): mlir 52/0, lang 488/488 exact 231 on both schedules, prims 121, mlnixci 51 PASS, son wrong 0,
  the Composite checks plain and sanitized.  Held: the heap lane (inode-bench +6.2%: a row swap left out of line), the
  json lane (C++ +13, toJSON 1.18-1.43x on the microbenchmark).
- json, parked on branch gap/json-comp (f7c4ec1 + dda82d8; 24,472 runs identical, C++ -8 for the two).  Moving the
  JSON printer's stitching into one combineAll per set or list costs toJSON 1.2-1.9x, and moving the per-value dispatch
  in too costs 1.25-2.5x: a combineAll runs its region twice (size, then drain), and a recursive writer of many tiny
  pieces pays both passes at every level.  The sub-gap is G1's: a writer of that shape wants a single-pass fill (appends
  into a lane) and one drain, not a two-pass composition.  Re-measure it on the lanes lowering.
- wave 1 part 2 (2026-11-27, heap: 35e480c + 75a7fcb; C++ 22,815 -> 22,817, two static_asserts the trikeshed forms
  need: the index table bounds N <= 255 and N + P <= 256; wave 1 since a8d3ae3: 22,822 -> 22,817).  ClusterOps.mlir
  0.0% -> 6.5% dialect ops (row moves as drains, argMin and the drain's emits as folds over one index table, the
  funnel's levels as a slice of it); lowered/composite 6.0% -> 8.8% dialect, 13.9% -> 11.2% llvm; bypass 61 -> 60
  functions, 6,204 -> 6,173 ops.  Proof: 1.5M random sequences (1.43G comparator calls) against the a8d3ae3 object in
  lockstep, then 500k more (477M comparator calls) on the inlined form, 0 mismatches; minmax-check and funnel-check
  plain and sanitized on both platforms.  Time: the first form was 6.2% slower on inode-bench's cluster phase (an
  out-of-line row swap); with `--inline --symbol-dce` in ClusterOps' mlir-opt stage and the loop-idiom memcpy pass off
  for its clang steps, the 16-byte swap is register moves and the phase is 4.7% faster than the llvm port (min of 15
  interleaved runs; 12.7% fewer instructions retired).  Linux (LLVM 22, 5df9b19): mlir 52/0, lang 488/488 exact 231 on
  both schedules, prims 121, mlnixci 51 PASS, son wrong 0, the Composite checks plain and sanitized.
- wave 1 part 3 (2026-11-27, sweval 4677d80 + swstore 4964860; C++ +0).  The nixeval bypass walks (xw_value,
  ceq_attrs_eq, nixev_ts_replace, nixev_ts_concat_parts, nixev_ts_flake_unparse) read their records with trikeshed.at
  over word views made once per record (xw_value 33 -> 9 llvm ops, ceq_attrs_eq 29 -> 8, concat_parts 25 -> 1); MD5's
  and SHA-1's update read the context through one view and buffer as head / whole blocks / tail, as Sha512.mlir does;
  nixfe_ts_strip's measuring pass is one fold a literal part (it now counts as a scalar core; its second pass is still
  llvm).  Repository dialect ops 12.9% -> 13.2%, llvm 12.5% -> 12.0%; bypass 60 -> 54 functions, 6,173 -> 5,696 ops.
  Proof: object harnesses with recording stubs, each catching a seeded mutant (ceq 400k, XmlWalk 502k, replace 120k,
  concat 320k with 73k throws, flake 320k; MD5/SHA-1 2.2M with guard pages; strip 2.0M), 7,566 old/new mlnix probes,
  mlnix-parse over 39,646 nixpkgs files identical.  Time: instructions retired on the bench workloads -0.17%
  (nixos-toplevel) and -0.20% (nixpkgs-73), outputs identical (scripts/instr-ab.sh).  Left: narw_node and narr_node
  (they need a callback-order harness first) and nixstore_ts_samecontent (a walk that stops at its first mismatch).
- wave 1 part 4 (2026-11-27, swnar 54f4e5b + swci 3aa1447; C++ +0).  The NAR writer's 14 tokens are one constant blob
  of framed tokens (a token is a constant slice) and each node header ONE combine drained once (narw_node: 92 non-dialect
  ops -> 174 ops with 50 dialect, out of the bypass; four helpers deleted); Rows' sort reads its keys through a one-word
  view.  Dropped by measurement: the sorts' row moves as drains (2.9-3x the instructions of the llvm word moves, and
  --inline plus the loop-idiom flag did not recover it: G2's row form needs constant-count drains lowered to
  straight-line moves before row-moving kernels can use it).  Left: the NAR reader (already compare/fold/bounds; a framed
  compare would change which padding it accepts).  mini-luci's series.mlir and confix.mlir call reads.mlir/index.mlir/
  text.mlir's trikeshed readers by name (0% -> 7% dialect each).  Repository dialect ops 13.2% -> 13.4%, fill-drain
  lines 16.8% -> 17.2%; bypass 54 -> 53 functions, 5,696 -> 5,600 ops.  Proof: a NAR callback-order harness (2.76M
  runs, every callback with its arguments, and the writer against an independent serializer on 1,973 trees), a sort
  comparison-order harness (17,979 runs, 2,960 throwing), 834 old/new mlnix probes and restores, 5,861 mini-luci
  replies against the 0d02917 server, each with seeded mutants caught.  Time: instructions retired nixos-toplevel
  20.07 -> 19.72 G, nixpkgs-73 16.484 -> 16.484 G, `mlnix hash path` over .cache/nixpkgs level (26.98 / 27.00 G; a
  cold-cache first run read 32.9 G and is not counted).  Census rows of functions are keyed by name since this part, so
  an edit above a function no longer shows as a removal and an addition.
- wave 1 part 5 (2026-11-27, gc e8f2453 + 622b023; C++ 22,817 -> 22,821: a no-throw read of a path's info, which the
  fast pass needs to fall back to the old scan exactly; wave 1 since a8d3ae3: 22,822 -> 22,821).  nixstore_ts_gc reads
  each dead path's references once, counts referrers among the dead with trikeshed.adjacency (its first product use),
  and sweeps by the counts in the old visiting order; the old scan stays as the fallback for a malformed info file,
  where the order of reads decides what is deleted.  Proof: 44,000 random dead graphs (self references, cycles, failing
  reads, partial deletions before a throw) against the old module and a C++ model of it, four mutants caught; the
  lane's 27 synthetic stores and the lead's 3 (1,000-20,000 paths, a root every 7th path), dry and real --gc, stdout,
  stderr and the store's tree afterwards identical.  Time: a dry GC of 20,000 paths 7.1 s -> 0.6 s (53.8 -> 6.4 G
  instructions, no roots; 19.8 -> 8.0 G with roots); what is left is the read of every info file, G3b's.
- x86_64 (2026-11-27, Kali: clang-22, LLVM 22, OpenSSL; the skill's scripts/bless-kali.sh on 07bc10b, eae7ad5's code):
  wave 1's first gate off arm64.  mlir 52/0, lang 488/488 exact 231 on both schedules, prims 121, mlnixci 51 PASS with
  no C++ library linked, the seven Composite checks plain and sanitized with the same funnel statistics as on arm64.
  (The first run read PASS 0, FAIL 0 for mlnixci: build-test.sh named mlnix-os's nixpkgs lib, which Kali does not have,
  so the server exited at start; NIXPKGS_LIB is a setting now.)
- wave 1 part 6 (2026-11-27, gap/wave1 28b4a17: sha256 d51ee6d, the residue sweep 44cbcd8 + 3fdadec + 96320aa, drain
  debd0ef; C++ 22,821 -> 22,660, -161; wave 1 since a8d3ae3: 22,822 -> 22,660).  SHA-256 in MLIR with the CPU's SHA-2
  instructions (Sha256.mlir's buffering and portable rounds, Sha256Arm64.mlir / Sha256X86.mlir one block a call, the form
  chosen once per process); CommonCrypto and llvm::SHA256 deleted (C++ -25); the Mac and mlnix-os at their libraries'
  rate, Kali's x86 without SHA-NI on OpenSSL (the portable rounds at half its AVX2 rate); the SHA-NI form verified under
  qemu -cpu max only.  The census's llvm share rises with it: the hardware rounds are llvm-dialect intrinsics, by design.
  The residue a conversion leaves, swept for the first time (the skill's vocab-dead.py, cxx-dead.py, bridge-dead.py,
  mlir-stale-decls.py): header vocabulary no live code named (the Spill body, six CharSeries verbs, Text::putHex,
  Maybe::or_, iotaN; C++ -127, and -33 of the checks that tested only them), nixstore::jsonEscape and its lowered escape
  (C++ -9, MLIR -36), eleven mini-luci readers and helpers with ConfixScan's nx_a32 and their stale declarations (MLIR
  -118); the tools report nothing left at 28b4a17, and a clang -Wunused-* pass over all 37 product sources found nothing
  in the repository's own files (it cannot see headers or external linkage: hence the tools).  G2's root: a drain of
  plain elements is one llvm.intr.memmove (moveBlock, C++ +33, paid inside the part), so Rows' sort row moves are drains
  at parity (5.368 -> 5.369 G and 7.092 -> 7.087 G; as element loops they had measured 15.98 G and 20.47 G) and
  ClusterOps needs no clang flag (cluster phase -3.1%); an instrumented old lowering showed no product drain overlapping
  ahead of its cells (636 of 640 sites ran, 0 hits).  Gates at 28b4a17: mac-gates (lang 488/488 exact 231 on both
  schedules, mlir 55/0, prims 121, native-check 125/16/0), the seven Composite checks plain and sanitized on the Mac
  and on mlnix-os (its first run died with the VM, restarted by OrbStack at load ~200; the rerun passed), mlnix-os
  build-test (LLVM 22), mlnixci 51 PASS, son wrong 0, numbers-check 31,010,205 comparisons 0 mismatches.
- queued on top, gated next (2026-11-27): the store index, sidx 8fd7eef cherry-picked as 1b96b68 on branch
  gap/wave1-sidx (C++ 22,660 -> 22,659).  <stateDir>/info.trie: an append-only mapped file derived from the info files (still the truth, written as
  before, so older binaries share the store), paths and references keyed by the hash part's first 64 bits, 256-way
  nodes over leaves sealed as pages of sorted deltas (restarts every 16 rows, a RAW fallback), records holding the info
  text; staleness by the directory's token and its entries' count and sum, flock between processes, another boot's
  index rebuilt, untrusted file systems given a per-process index.  Its proofs found and fixed a stale name after a
  writer killed between a row and its count, and a GC that read every live info file before the index.  Instructions
  retired, eae7ad5 -> 1b96b68's tree: referrers at 20,000 paths 8.0-10.9 G -> 0.19 G once the index is built; 20
  deletes at 5,000 paths 38.4 G -> 4.4 G (a process each), 35.5 G -> 0.90 G (one process); a dry GC at 20,000 paths
  2.2 G after the first; the index is about twice the info files' bytes.  On the combined tree (drains as block moves:
  StoreIndex.mlir's 22 drains screened statically first, the skill's drain-chains.py, none can overlap): the
  store-index check (system words, 40,000 page row sets, index seeds with damage and killed writers, no-stamp,
  no-lock, orphan, uncounted: 0 failures), 594 + 1,244 store commands old/new identical (the --big stores to 20,000
  paths and a 12,000-referrer hub).  The census pays for it: dialect ops 13.5% -> 12.7% of the product MLIR, bypass
  53 -> 62 functions (nine StoreIndex functions loop outside the dialect: a sweep after the merge).

## Where the C++ left is, and who holds it (1b96b68: 22,659 code lines)

Wave 1 has cut 0.7% of the C++.  Of an earlier wave that cut 0.6%, the user said "that's adversarial sandbagging", and
their standing word is to hollow the C++ out to interfaces and constants, pushing it into the trikeshed dialect, new
dialects and the existing ones not yet used.  By role (scripts/gap-census.py scale 1), with what holds each:

| role | lines | held by |
|---|---|---|
| evaluator | 5,460 | another session, now (branch gaps/loop, worktree wt-gaps: Nix 2.35.4's forcing and error wording in lib/Eval/*, include/Nix/Eval.h, tools/mlnix.cpp); its biggest bodies: registerBuiltins 636, registerStoreBuiltins 203, derivationStrict 202, printStats 163, registerBoundary 103 (decision 4), Indexer::index 96, callFunction 86 |
| MLIR's API | 3,926 | free, with a design first: the dialects' hand-written C++ (NixDialect 580, SonDialect 490, ConfixDialect 483, KursiveDialect 448) and the lowering (CursorLowering about 1,200).  The repository already defines its 105 primops' 11 dialects in IRDL (include/NixDialect/NixPrims.irdl.mlir); IRDL for the rest and PDL for the rewrite patterns are the unused dialects the user means; the lowering itself would lower into calls of a runtime written in MLIR (cluster_order's pattern) |
| KIF/SUMO | 2,959 | decision 3 |
| store | 2,682 | free: lanes `stb` (the build and add path) and `stf` (files, paths, hashes, prefetch), hollowing lib/Store to interfaces; the growth callbacks are lane g1land's |
| checks | 2,270 | shrink with their subjects (the residue tools after each merge) |
| parser | 2,102 | decision 5 |
| vocabulary | 1,829 | shrinks with its users |
| tools | 1,122 | mlnix.cpp (821) with the evaluator's session; mlnix-parse.cpp's main 209, mlnix-kif.cpp's 118 (KIF) |

The old recipe kept "process and file I/O" in C++; the store index (libc from MLIR, with per-system words) and
mini-luci (liburing from MLIR) retired it.

## Divergences found on the way (reported, not fixed)

- `mlnix store --gc --print-live` prints the dead paths: tools/mlnix.cpp (cmdStore's flag scan, 0d02917 L581) reads
  `--print-live` as `--print-dead`.  Nix's `nix-store --gc --print-live` prints the live paths, the roots' closure.
  Found by the gc lane's store proof (2026-11-27).
- llvm::SHA256, master's SHA-256 on a non-Apple build without OpenSSL, gives a wrong digest for an input of 4 GiB or
  more (a 32-bit byte count); CommonCrypto, OpenSSL and the MLIR form agree.  Found by the sha256hw lane (2026-11-27),
  whose branch deletes the variant.

## Decisions that are the user's (with the numbers they turn on)

The gap analysis can measure these and a lane can carry them out, but each changes a standing rule or the project's
scope, so none is taken without the user's word.  Asked on 2026-11-27 at 10:57 (one form, all five); no answer before
the form timed out, so all five stand open.

1. **G1, MutableSeries in the dialect (lane `lanes`).**  `!trikeshed.lane` with append/anchor/size/at/take/drain lowered
   in LaneTrie's shape, and fromJSON's index on a lane (nixev_json_grow and JsonRec deleted), proven (3.6M old/new
   cases, the gates on both platforms at 2ed7fa0, deep recursion to 20,000 identical).  Cost: C++ +224 at 2ed7fa0, +174
   at 803609f after the lane removed duplication with the series patterns (the lowering is C++ on MLIR's API), against
   a wave that has cut 1.  It is the root of G3c and the single-pass writers (the parked
   JSON printer).  The lane is assessing a runtime written in MLIR with thin C++ rewrites (cluster_order's pattern).
   Its C++ payoff, measured (scratch gap/g1-payoff.py): the growth protocols the lowered MLIR calls back to make room in
   a C++ buffer are 6 callbacks of 15 code lines in all at eae7ad5 (nixstore_walk_room, nixev_str_room, nixbo_room,
   nixev_json_grow, nixsa_room, nixstore_nar_room; 11 call sites), so even retiring every one, with its bridge's sizing,
   pays back some 25-40 lines of the lowering's 174.  G1's value is the MLIR's (the audit's 57 hand-spelled appends and 16
   anchors, single-pass writers, dense rows for G3c), not a C++ cut.
   Finished (13:00): branch gap/lanes (05e5fb8 the lowering +205, 88a07e0 fromJSON on a lane -31; pushed, merges onto
   master cleanly).  The lowering by piece: maker 35, anchor 26, append 22, page open and directory doubling 19, type
   conversion 14, take 12, row placement 11, fill 11, constants 9, page runs 8, directory release 7, row copy 7, drain 7,
   the series patterns' growth 11, size/at's memory effect 6.  The runtime alternative (cluster_order's pattern),
   assessed, not built: cold paths as calls into an MLIR kernel save about 37 lines with no slowdown (+168), every lane
   op a call saves about 100 (+105) but costs a JSON read 11-33% without a splice-and-inline step.  Neither reaches
   zero; so G1 merges only on the user's word, or with cuts in its wave that pay for it.  Proof on the final tree:
   mac-gates, confix-check's 17,021,769 cases plain and sanitized, 3 x 300,000 + 3 x 400,000 old/new cases, every
   block freed once, LLVM 22's lane tests and 210,000 old/new cases, 3,657 fromJSON probes, 73 other modules lowered to
   the same bytes; 697 mutants, 667 killed, 11 not built, 19 survivors (18 equivalent and tabled, one an out-of-bounds
   write no answer showed, now killed by fencing each allocation); timing 0.94-0.98x of a8d3ae3 on five JSON workloads.
   Asked again with these numbers at 13:05 (one question); unanswered within the form's minute, so G1 stays parked on
   gap/lanes, the rule's default, until the user's word or cuts in its wave.
   The wave's cuts came (part 6: -161): with them, G1 on top would leave the wave at +11 since a8d3ae3.  Lane g1land
   (16:00, from 1b96b68; brief scratch gap/g1land-brief.md) rebases G1, moves the parked JSON printer onto lanes as a
   single-pass writer and retires the growth callbacks, so that the wave's net stays at or below zero; it stops and
   reports the numbers if that cannot be done honestly.
2. **The scanners (G6).**  ConfixScan, LexScan, TomlScan and the readers are the largest bypass rows (confix_scan_nix
   944 non-dialect ops, lx_default 482, the TOML scan 204 + 115 + 74).  The standing rule: a scanner already merged is
   redone only on the user's word; regex goes only to combinators.  kursive2's lexer as a kursive grammar is proven
   (152M text positions) and deletes 152 C++ lines, but costs 5-9% on both bench workloads (held back as 2fffc12).
3. **KIF/SUMO's C++ (2,959 code lines, 13.0%).**  KifTptp, KifLean, KifChase, KifTrikeShed and SumoDialect: whether
   they stay in mlir-nix as C++, move to MLIR, or move out (sumo-nix) is a scope decision.
4. **The boundary primops.**  fsMkdir, fsSymlink, fsRename, fsWrite, fsUnlink, fsReadLink, procSelf, procRun, procExec
   (StoreBuiltins.cpp registerBoundary, 103 code lines, for lib/Corepkgs/cli.nix) are global names in every
   evaluation, --pure-eval and --restrict-eval included; in Nix they are undefined variables.  Any expression mlnix
   evaluates can run programs and write files.  Gating them (to cli.nix's own evaluation) or removing them is the
   user's call; it was raised on 2026-11-25.
5. **The parser (2,102 code lines, 9.2%).**  It builds nix ops through MLIR's builder API; only a grammar in kursive
   combinators would move it, which is G6's question at the scale of the whole language.
=======
G3b and G4c started early (2026-11-27, lane `sidx` from b77b980): a HashTrie's leaves are fixed 16 KiB pages and its log
is a file, so the store index needs no growable series and does not wait on G1.  Lane `gc` (from 0db2780) takes the
quadratic referrer scan out of nixstore_ts_gc meanwhile, with trikeshed.adjacency's counts.
sidx's first pass (12:18, wip 9e3619b, C++ -1): `<stateDir>/info.trie`, an append-only mapped file derived from the info
files (still the truth), paths and references keyed by the hash part's first 64 bits, 256-way nodes over leaves sealed
as pages of sorted deltas with restarts every 16 rows and a RAW fallback (pages about 44% of their rows), records
holding the info text; staleness by the info directory's token and its entries' count and sum (old binaries take no
lock), flock between processes, another boot's index rebuilt.  Referrers at 20,000 paths 7.3 G -> 187 M instructions
(size-independent on an unchanged directory); 100 deletes at 5,000 paths 192.8 G -> 23.9 G (each still reads the
directory once).  594 + 1,742 store commands old/new identical.  Finishing: rebase onto eae7ad5, the GC interplay,
the gates on both platforms, the 5,000/20,000-path differential.
G2's lowering started too (lane `drain` from eae7ad5): a drain of plain elements as one llvm.intr.memmove (the value
semantics; the old element loop smears only under an overlap no product drain may have), constant counts kept constant,
then Rows' row moves as drains and ClusterOps without its loop-idiom flag, each within 2% by instructions retired.
G5's remainder runs as lane `sha256hw` (SHA-256 with the CPU's SHA-2 instructions; a platform switches within 5%).
Its first pass (13:25, wip ebc0236, C++ -25): Sha256.mlir (buffering, the portable rounds), Sha256Arm64.mlir and
Sha256X86.mlir (one block a call, the state as two vectors), the form chosen once per process (getauxval on Linux, always
on Apple, cpuid on x86).  The Mac's CommonCrypto (cycles a message 0.91-1.03x) and mlnix-os's OpenSSL (1.000-1.013x) give
way to it; Kali's x86 without SHA-NI keeps OpenSSL (the portable rounds run at half its AVX2 code's rate).  CommonCrypto
and llvm::SHA256 are deleted.  The SHA-NI form is verified under qemu-x86_64 -cpu max only.  Finishing: one commit, the
bench by instructions, the 1M-case harness on the Mac.

## Ledger

Each merge, `gap-census.py --seal` on the new master and `--diff` against the previous seal.

- `0db2780` (2026-11-27, wave 1 part 1: trie, digest, ciq; C++ 22,822 -> 22,815).  Patricia.mlir 0.5% -> 17.2% dialect
  ops, no llvm load, store or GEP left (318M sets old/new in lockstep).  MD5 and SHA-1 lowered (Md5.mlir, Sha1.mlir:
  1.07M inputs each against CommonCrypto and llvm::); SHA-256 stays on the platform code, the MLIR form measured 10x
  slower than CommonCrypto's SHA instructions (parked: branch digest-sha256-mlir).  query_run's counts, selections and
  offsets in trikeshed forms (mlnixci fill-drain lines 0.3% -> 4.3%; 2,173 replies identical).  Repository: fill-drain
  functions 64 -> 71 (15.6% -> 16.9% of the lines); bypass 60 -> 61 functions at 6,204 ops (Patricia's set left it;
  MD5's and SHA-1's update loops came in: they could buffer as Sha512.mlir does, with slices drained).
  Linux (mlnix-os, LLVM 22): mlir 52/0, lang 488/488 exact 231 on both schedules, prims 121, mlnixci 51 PASS, son wrong 0,
  the Composite checks plain and sanitized.  Held: the heap lane (inode-bench +6.2%: a row swap left out of line), the
  json lane (C++ +13, toJSON 1.18-1.43x on the microbenchmark).
- json, parked on branch gap/json-comp (f7c4ec1 + dda82d8; 24,472 runs identical, C++ -8 for the two).  Moving the
  JSON printer's stitching into one combineAll per set or list costs toJSON 1.2-1.9x, and moving the per-value dispatch
  in too costs 1.25-2.5x: a combineAll runs its region twice (size, then drain), and a recursive writer of many tiny
  pieces pays both passes at every level.  The sub-gap is G1's: a writer of that shape wants a single-pass fill (appends
  into a lane) and one drain, not a two-pass composition.  Re-measure it on the lanes lowering.
- wave 1 part 2 (2026-11-27, heap: 35e480c + 75a7fcb; C++ 22,815 -> 22,817, two static_asserts the trikeshed forms
  need: the index table bounds N <= 255 and N + P <= 256; wave 1 since a8d3ae3: 22,822 -> 22,817).  ClusterOps.mlir
  0.0% -> 6.5% dialect ops (row moves as drains, argMin and the drain's emits as folds over one index table, the
  funnel's levels as a slice of it); lowered/composite 6.0% -> 8.8% dialect, 13.9% -> 11.2% llvm; bypass 61 -> 60
  functions, 6,204 -> 6,173 ops.  Proof: 1.5M random sequences (1.43G comparator calls) against the a8d3ae3 object in
  lockstep, then 500k more (477M comparator calls) on the inlined form, 0 mismatches; minmax-check and funnel-check
  plain and sanitized on both platforms.  Time: the first form was 6.2% slower on inode-bench's cluster phase (an
  out-of-line row swap); with `--inline --symbol-dce` in ClusterOps' mlir-opt stage and the loop-idiom memcpy pass off
  for its clang steps, the 16-byte swap is register moves and the phase is 4.7% faster than the llvm port (min of 15
  interleaved runs; 12.7% fewer instructions retired).  Linux (LLVM 22, 5df9b19): mlir 52/0, lang 488/488 exact 231 on
  both schedules, prims 121, mlnixci 51 PASS, son wrong 0, the Composite checks plain and sanitized.
- wave 1 part 3 (2026-11-27, sweval 4677d80 + swstore 4964860; C++ +0).  The nixeval bypass walks (xw_value,
  ceq_attrs_eq, nixev_ts_replace, nixev_ts_concat_parts, nixev_ts_flake_unparse) read their records with trikeshed.at
  over word views made once per record (xw_value 33 -> 9 llvm ops, ceq_attrs_eq 29 -> 8, concat_parts 25 -> 1); MD5's
  and SHA-1's update read the context through one view and buffer as head / whole blocks / tail, as Sha512.mlir does;
  nixfe_ts_strip's measuring pass is one fold a literal part (it now counts as a scalar core; its second pass is still
  llvm).  Repository dialect ops 12.9% -> 13.2%, llvm 12.5% -> 12.0%; bypass 60 -> 54 functions, 6,173 -> 5,696 ops.
  Proof: object harnesses with recording stubs, each catching a seeded mutant (ceq 400k, XmlWalk 502k, replace 120k,
  concat 320k with 73k throws, flake 320k; MD5/SHA-1 2.2M with guard pages; strip 2.0M), 7,566 old/new mlnix probes,
  mlnix-parse over 39,646 nixpkgs files identical.  Time: instructions retired on the bench workloads -0.17%
  (nixos-toplevel) and -0.20% (nixpkgs-73), outputs identical (scripts/instr-ab.sh).  Left: narw_node and narr_node
  (they need a callback-order harness first) and nixstore_ts_samecontent (a walk that stops at its first mismatch).
- wave 1 part 4 (2026-11-27, swnar 54f4e5b + swci 3aa1447; C++ +0).  The NAR writer's 14 tokens are one constant blob
  of framed tokens (a token is a constant slice) and each node header ONE combine drained once (narw_node: 92 non-dialect
  ops -> 174 ops with 50 dialect, out of the bypass; four helpers deleted); Rows' sort reads its keys through a one-word
  view.  Dropped by measurement: the sorts' row moves as drains (2.9-3x the instructions of the llvm word moves, and
  --inline plus the loop-idiom flag did not recover it: G2's row form needs constant-count drains lowered to
  straight-line moves before row-moving kernels can use it).  Left: the NAR reader (already compare/fold/bounds; a framed
  compare would change which padding it accepts).  mini-luci's series.mlir and confix.mlir call reads.mlir/index.mlir/
  text.mlir's trikeshed readers by name (0% -> 7% dialect each).  Repository dialect ops 13.2% -> 13.4%, fill-drain
  lines 16.8% -> 17.2%; bypass 54 -> 53 functions, 5,696 -> 5,600 ops.  Proof: a NAR callback-order harness (2.76M
  runs, every callback with its arguments, and the writer against an independent serializer on 1,973 trees), a sort
  comparison-order harness (17,979 runs, 2,960 throwing), 834 old/new mlnix probes and restores, 5,861 mini-luci
  replies against the 0d02917 server, each with seeded mutants caught.  Time: instructions retired nixos-toplevel
  20.07 -> 19.72 G, nixpkgs-73 16.484 -> 16.484 G, `mlnix hash path` over .cache/nixpkgs level (26.98 / 27.00 G; a
  cold-cache first run read 32.9 G and is not counted).  Census rows of functions are keyed by name since this part, so
  an edit above a function no longer shows as a removal and an addition.
- wave 1 part 5 (2026-11-27, gc e8f2453 + 622b023; C++ 22,817 -> 22,821: a no-throw read of a path's info, which the
  fast pass needs to fall back to the old scan exactly; wave 1 since a8d3ae3: 22,822 -> 22,821).  nixstore_ts_gc reads
  each dead path's references once, counts referrers among the dead with trikeshed.adjacency (its first product use),
  and sweeps by the counts in the old visiting order; the old scan stays as the fallback for a malformed info file,
  where the order of reads decides what is deleted.  Proof: 44,000 random dead graphs (self references, cycles, failing
  reads, partial deletions before a throw) against the old module and a C++ model of it, four mutants caught; the
  lane's 27 synthetic stores and the lead's 3 (1,000-20,000 paths, a root every 7th path), dry and real --gc, stdout,
  stderr and the store's tree afterwards identical.  Time: a dry GC of 20,000 paths 7.1 s -> 0.6 s (53.8 -> 6.4 G
  instructions, no roots; 19.8 -> 8.0 G with roots); what is left is the read of every info file, G3b's.
- x86_64 (2026-11-27, Kali: clang-22, LLVM 22, OpenSSL; the skill's scripts/bless-kali.sh on 07bc10b, eae7ad5's code):
  wave 1's first gate off arm64.  mlir 52/0, lang 488/488 exact 231 on both schedules, prims 121, mlnixci 51 PASS with
  no C++ library linked, the seven Composite checks plain and sanitized with the same funnel statistics as on arm64.
  (The first run read PASS 0, FAIL 0 for mlnixci: build-test.sh named mlnix-os's nixpkgs lib, which Kali does not have,
  so the server exited at start; NIXPKGS_LIB is a setting now.)
- wave 1 part 6 (2026-11-27, gap/wave1 28b4a17: sha256 d51ee6d, the residue sweep 44cbcd8 + 3fdadec + 96320aa, drain
  debd0ef; C++ 22,821 -> 22,660, -161; wave 1 since a8d3ae3: 22,822 -> 22,660).  SHA-256 in MLIR with the CPU's SHA-2
  instructions (Sha256.mlir's buffering and portable rounds, Sha256Arm64.mlir / Sha256X86.mlir one block a call, the form
  chosen once per process); CommonCrypto and llvm::SHA256 deleted (C++ -25); the Mac and mlnix-os at their libraries'
  rate, Kali's x86 without SHA-NI on OpenSSL (the portable rounds at half its AVX2 rate); the SHA-NI form verified under
  qemu -cpu max only.  The census's llvm share rises with it: the hardware rounds are llvm-dialect intrinsics, by design.
  The residue a conversion leaves, swept for the first time (the skill's vocab-dead.py, cxx-dead.py, bridge-dead.py,
  mlir-stale-decls.py): header vocabulary no live code named (the Spill body, six CharSeries verbs, Text::putHex,
  Maybe::or_, iotaN; C++ -127, and -33 of the checks that tested only them), nixstore::jsonEscape and its lowered escape
  (C++ -9, MLIR -36), eleven mini-luci readers and helpers with ConfixScan's nx_a32 and their stale declarations (MLIR
  -118); the tools report nothing left at 28b4a17, and a clang -Wunused-* pass over all 37 product sources found nothing
  in the repository's own files (it cannot see headers or external linkage: hence the tools).  G2's root: a drain of
  plain elements is one llvm.intr.memmove (moveBlock, C++ +33, paid inside the part), so Rows' sort row moves are drains
  at parity (5.368 -> 5.369 G and 7.092 -> 7.087 G; as element loops they had measured 15.98 G and 20.47 G) and
  ClusterOps needs no clang flag (cluster phase -3.1%); an instrumented old lowering showed no product drain overlapping
  ahead of its cells (636 of 640 sites ran, 0 hits).  Gates at 28b4a17: mac-gates (lang 488/488 exact 231 on both
  schedules, mlir 55/0, prims 121, native-check 125/16/0), the seven Composite checks plain and sanitized on the Mac
  and on mlnix-os (its first run died with the VM, restarted by OrbStack at load ~200; the rerun passed), mlnix-os
  build-test (LLVM 22), mlnixci 51 PASS, son wrong 0, numbers-check 31,010,205 comparisons 0 mismatches.
- wave 1 part 7 (2026-11-27, merged as fc2924b): the store index, sidx 8fd7eef as a1dbd3a (C++ 22,660 -> 22,659; wave 1
  since a8d3ae3: 22,822 -> 22,659, -163).  <stateDir>/info.trie: an append-only mapped file derived from the info files (still the truth, written as
  before, so older binaries share the store), paths and references keyed by the hash part's first 64 bits, 256-way
  nodes over leaves sealed as pages of sorted deltas (restarts every 16 rows, a RAW fallback), records holding the info
  text; staleness by the directory's token and its entries' count and sum, flock between processes, another boot's
  index rebuilt, untrusted file systems given a per-process index.  Its proofs found and fixed a stale name after a
  writer killed between a row and its count, and a GC that read every live info file before the index.  Instructions
  retired, eae7ad5 -> 1b96b68's tree: referrers at 20,000 paths 8.0-10.9 G -> 0.19 G once the index is built; 20
  deletes at 5,000 paths 38.4 G -> 4.4 G (a process each), 35.5 G -> 0.90 G (one process); a dry GC at 20,000 paths
  2.2 G after the first; the index is about twice the info files' bytes.  On the combined tree (drains as block moves:
  StoreIndex.mlir's 22 drains screened statically first, the skill's drain-chains.py, none can overlap): the
  store-index check (system words, 40,000 page row sets, index seeds with damage and killed writers, no-stamp,
  no-lock, orphan, uncounted: 0 failures), 594 + 1,244 store commands old/new identical (the --big stores to 20,000
  paths and a 12,000-referrer hub).  The census pays for it: dialect ops 13.5% -> 12.7% of the product MLIR, bypass
  53 -> 62 functions (nine StoreIndex functions loop outside the dialect: lane swsi puts them in trikeshed forms).
  Gates at a1dbd3a: mac-gates (lang 488/488 exact 231 on both schedules, mlir 55/0, prims 121, native-check 125/16/0),
  the seven Composite checks plain and sanitized on the Mac, mlnix-os and Kali, build-test on mlnix-os and Kali (LLVM
  22), mlnixci 51 PASS on both, son wrong 0, and the store-index check on Kali (x86_64: its first run off arm64): the
  system words, pages, index seeds, no-stamp, no-lock, orphan, uncounted, kills, 594 store commands, 0 failures.
  Instructions retired against part 6's build, outputs identical: nixos-toplevel 19.891 -> 19.800 G, nixpkgs-73
  16.481 -> 16.489 G.

## Where the C++ left is, and who holds it (fc2924b: 22,659 code lines)

Wave 1 has cut 0.7% of the C++.  Of an earlier wave that cut 0.6%, the user said "that's adversarial sandbagging", and
their standing word is to hollow the C++ out to interfaces and constants, pushing it into the trikeshed dialect, new
dialects and the existing ones not yet used.  By role (scripts/gap-census.py scale 1), with what holds each:

| role | lines | held by |
|---|---|---|
| evaluator | 5,460 | another session, now (branch gaps/loop, worktree wt-gaps: Nix 2.35.4's forcing and error wording in lib/Eval/*, include/Nix/Eval.h, tools/mlnix.cpp); its biggest bodies: registerBuiltins 636, registerStoreBuiltins 203, derivationStrict 202, printStats 163, registerBoundary 103 (decision 4), Indexer::index 96, callFunction 86 |
| MLIR's API | 3,926 | free, with a design first.  By kind (scripts/mlirapi-kinds.py of the workspace skill, 3,999 lines with the dialect headers): lowering helpers and analyses 1,573, rewrite patterns 959, passes 435, verifiers 179, registration 147, parsers and printers 127, folders 88.  IRDL (as include/NixDialect/NixPrims.irdl.mlir already does for the 105 primops' 11 dialects) and PDL reach the verifiers, the assembly, the folders and the simplest patterns (about 400 lines); most of the rest builds a fixed algorithm with the C++ builder, which moves by lowering the op into calls of a runtime written in MLIR (cluster_order's pattern).  Lane `cxrt` (17:00, from fc2924b; brief scratch gap/cxrt-brief.md) does it for Confix's index, columns and unescape (278 lines) and writes the method down for CursorLowering (1,205 lines), which waits on lane g1land's files |
| KIF/SUMO | 2,959 | decision 3 |
| store | 2,682 | free: lanes `stb` (the build and add path) and `stf` (files, paths, hashes, prefetch), hollowing lib/Store to interfaces; the growth callbacks are lane g1land's |
| checks | 2,270 | shrink with their subjects (the residue tools after each merge) |
| parser | 2,102 | decision 5 |
| vocabulary | 1,829 | shrinks with its users |
| tools | 1,122 | mlnix.cpp (821) with the evaluator's session; mlnix-parse.cpp's main 209, mlnix-kif.cpp's 118 (KIF) |

The old recipe kept "process and file I/O" in C++; the store index (libc from MLIR, with per-system words) and
mini-luci (liburing from MLIR) retired it.

The account at fc2924b, all 22,659 lines:

| | lines | share |
|---|---|---|
| held by the user's decisions (KIF/SUMO 2,959, the parser 2,102; KIF's chase, Lean writer and TPTP translation, 2,130, prepared on parked branches by lanes kifc and kift) | 5,061 | 22% |
| in another session's files now (the evaluator 5,460, tools/mlnix.cpp 821) | 6,281 | 28% |
| in lanes (the store 2,682: stb, stf; Confix's lowerings 278: cxrt) | 2,960 | 13% |
| queued behind a lane (CursorLowering 1,205: cxrt's method after G1) | 1,205 | 5% |
| free, with only small levers (the rest of MLIR's API 2,443: passes and analyses; mlnix-parse, mlnix-opt and mlnix-c 301) | 2,744 | 12% |
| shrinking with their subjects (the checks 2,270, the vocabulary 1,829: the residue tools after each merge) | 4,099 | 18% |
| the rest (include/Nix's Arena, MLIRGen, Source, Confix and Name headers 303; tests 6) | 309 | 1% |

Half of the C++ waits on the user's word or on another session's files.  Of the rest, the lanes carry the mass that
moves; what is free beyond them is mostly passes and analyses on MLIR's API.

In flight, simulated at 17:55 (the workspace skill's scripts/integrate-sim.sh: the five lanes' heads stacked on fc2924b,
each with its own merge base, all clean): stb 9480191, stf 9fb2cf8, cxrt 6184558, g1 b22a5dd, swsi 77340ed together
take the C++ to 22,056 (-603 on master, -766 since a8d3ae3: 3.4% of the wave's base, against 0.7% merged so far).  The
census of the same tree finds the price: the bypass 62 -> 70 functions (6,304 -> 6,621 ops), the dialect share 12.7% ->
12.3% (lowered/nixstore 12.4% -> 11.2%).  Eleven new rows: StoreRun's nixsb_build 108 and sbr_args 40, StoreWalks'
sbw_copy 88, sbw_scan 62, sbw_canon 55 and sbw_roots 31 (stb); FileOps' nixstore_fs_read 93, fs_list 56 and
nixstore_fs_write 37, HashOps' nixstore_ts_hashfile 47 (stf); JsonWrite's jw_list 37 (g1).  Three rows left it
(JsonRead's confix_scan_checked and js_reify on the lane, StoreIndex's nxsi_index by swsi).  Both store lanes were
steered at 17:55 to put their scans, copies and record reads in trikeshed forms before they report (effectful loops stay
scf), each within 2% by instructions.  Against the other session's branch (gaps/loop at 27c5ab1), the stack conflicts in
lib/Eval/Formats.cpp (g1: the depth guard) and lib/Store/Hash.cpp and StorePaths.cpp (stf: gaps/loop's ENOENT wording
for readFile and hashFile, and typeOf/typeName moved and declared in Store.h); stf keeps each moved wording in one place
and names it in its commits.

Lane swsi finished at 18:00 and is queued on gap/wave1 (c058816 + 519e025, branch gap/swsi; C++ +0): nxsi_walk reads a
node's 256 child words through one view; nxsi_put, nxsi_sync and nxsi_pass read the header and slot words through one
view of the image; nxsi_index folds its bad-row scan and drains the record head in one fill, and leaves the bypass list
(62 -> 61 functions, 6,304 -> 6,160 ops; lowered/nixstore's dialect share 12.4% -> 12.5%).  The other four keep their
loops: nxsi_lock's flock retries, nixsi_register's write(2), nixsi_names' lock and state machine (ordered effects, their
one record already read through trikeshed.at), and nixsi_os_local, an llvm-dialect system-word module built by
mlnix_lower_interface, which has no trikeshed lowering.  Proof on the final tree: the store-index check (pages, index
seeds, no-stamp, no-lock, kills, orphan, uncounted, 594 store commands against eae7ad5: 0 failures), the --big
differential (1,244 commands, 0 differ), gc-ab at 1,000 / 5,000 / 20,000 (output, rc and tree the same), mac-gates;
gap/wave1's build of it is byte-identical to the lane's (StoreIndex.o, bin/mlnix).  The price: instructions retired,
medians of alternating rounds against 1b96b68: referrers at 20,000 paths +1.2%, a dry GC in steady state +1.3%, deletes
and the index build -0.3% to +0.5%, all within the 2% bar and small in absolute terms (referrers: 0.19 G a query).
Its open question is closed: a dry GC of the same unchanged 20,000-path store read 1.73 G or 3.01 G instructions, the
same binary either way, the old one too.  The extra 1.3 G is the kernel's: user time the same (0.18-0.19 s), sys time
0.20 -> 0.67 s and 0 -> 1,900 voluntary context switches, i.e. the name and vnode caches of a machine whose other
sessions churn them (macOS's "instructions retired" counts the kernel's instructions too).  Store commands that touch
every entry of a 20,000-path directory are bimodal by the kernel's cache; their A/B compares user time or medians of
many rounds, never one run.

## Divergences found on the way (reported, not fixed)

- `mlnix store --gc --print-live` prints the dead paths: tools/mlnix.cpp (cmdStore's flag scan, 0d02917 L581) reads
  `--print-live` as `--print-dead`.  Nix's `nix-store --gc --print-live` prints the live paths, the roots' closure.
  Found by the gc lane's store proof (2026-11-27).
- llvm::SHA256, master's SHA-256 on a non-Apple build without OpenSSL, gives a wrong digest for an input of 4 GiB or
  more (a 32-bit byte count); CommonCrypto, OpenSSL and the MLIR form agree.  Found by the sha256hw lane (2026-11-27),
  whose branch deletes the variant.

## Decisions that are the user's (with the numbers they turn on)

The gap analysis can measure these and a lane can carry them out, but each changes a standing rule or the project's
scope, so none is taken without the user's word.  Asked on 2026-11-27 at 10:57 (one form, all five); no answer before
the form timed out, so all five stand open.

1. **G1, MutableSeries in the dialect (lane `lanes`).**  `!trikeshed.lane` with append/anchor/size/at/take/drain lowered
   in LaneTrie's shape, and fromJSON's index on a lane (nixev_json_grow and JsonRec deleted), proven (3.6M old/new
   cases, the gates on both platforms at 2ed7fa0, deep recursion to 20,000 identical).  Cost: C++ +224 at 2ed7fa0, +174
   at 803609f after the lane removed duplication with the series patterns (the lowering is C++ on MLIR's API), against
   a wave that has cut 1.  It is the root of G3c and the single-pass writers (the parked
   JSON printer).  The lane is assessing a runtime written in MLIR with thin C++ rewrites (cluster_order's pattern).
   Its C++ payoff, measured (scratch gap/g1-payoff.py): the growth protocols the lowered MLIR calls back to make room in
   a C++ buffer are 6 callbacks of 15 code lines in all at eae7ad5 (nixstore_walk_room, nixev_str_room, nixbo_room,
   nixev_json_grow, nixsa_room, nixstore_nar_room; 11 call sites), so even retiring every one, with its bridge's sizing,
   pays back some 25-40 lines of the lowering's 174.  G1's value is the MLIR's (the audit's 57 hand-spelled appends and 16
   anchors, single-pass writers, dense rows for G3c), not a C++ cut.
   Finished (13:00): branch gap/lanes (05e5fb8 the lowering +205, 88a07e0 fromJSON on a lane -31; pushed, merges onto
   master cleanly).  The lowering by piece: maker 35, anchor 26, append 22, page open and directory doubling 19, type
   conversion 14, take 12, row placement 11, fill 11, constants 9, page runs 8, directory release 7, row copy 7, drain 7,
   the series patterns' growth 11, size/at's memory effect 6.  The runtime alternative (cluster_order's pattern),
   assessed, not built: cold paths as calls into an MLIR kernel save about 37 lines with no slowdown (+168), every lane
   op a call saves about 100 (+105) but costs a JSON read 11-33% without a splice-and-inline step.  Neither reaches
   zero; so G1 merges only on the user's word, or with cuts in its wave that pay for it.  Proof on the final tree:
   mac-gates, confix-check's 17,021,769 cases plain and sanitized, 3 x 300,000 + 3 x 400,000 old/new cases, every
   block freed once, LLVM 22's lane tests and 210,000 old/new cases, 3,657 fromJSON probes, 73 other modules lowered to
   the same bytes; 697 mutants, 667 killed, 11 not built, 19 survivors (18 equivalent and tabled, one an out-of-bounds
   write no answer showed, now killed by fencing each allocation); timing 0.94-0.98x of a8d3ae3 on five JSON workloads.
   Asked again with these numbers at 13:05 (one question); unanswered within the form's minute, so G1 stays parked on
   gap/lanes, the rule's default, until the user's word or cuts in its wave.
   The wave's cuts came (part 6: -161): with them, G1 on top would leave the wave at +11 since a8d3ae3.  Lane g1land
   (16:00, from 1b96b68; brief scratch gap/g1land-brief.md) rebases G1, moves the parked JSON printer onto lanes as a
   single-pass writer and retires the growth callbacks, so that the wave's net stays at or below zero; it stops and
   reports the numbers if that cannot be done honestly.
   Its first pass (17:15, branch gap/g1 645b557, wip): G1 rebased (copyRows over the drain lane's moveBlock: all 68
   lowered modules identical to 1b96b68's but the two readers) and builtins.toJSON as lowered/nixeval/JsonWrite.mlir,
   the whole walk in MLIR, pieces filled into a lane and drained once into room of the text's exact size
   (printValueAsJSON's recursion, JsonOut::putInt and the jsonFloat wrapper gone: C++ -30).  The wave's net with it:
   22,803, -19 since a8d3ae3: G1 paid inside its wave.  toJSON, instructions against 1b96b68: sets of 1e6 0.736, nested
   0.863, strings 0.868, records 0.896, wide sets 0.922, small 0.985, int lists 0.997, deep 1.006.  fromJSON on the lane:
   0.967 and 0.985 on two workloads, but 1.022 / 1.026 / 1.025 on lock files, a 300,000-member object and 2.4 M rows
   (peak RSS +12 and +30 MB on the big ones): past the 2% bar, being attributed.  The growth callbacks stay: four size
   once, and of the two that grow, nixstore_walk_room's lane prototype ran 1.027x on small graphs for a 2-line saving.
   Its depth guard needs care at the merge: branch gaps/loop (another session) changes the C++ CallDepth this branch
   deletes to Nix's addCallDepth (the depth compared before it counts); whoever merges second moves that rule into
   JsonWrite.mlir's guard.
2. **The scanners (G6).**  ConfixScan, LexScan, TomlScan and the readers are the largest bypass rows (confix_scan_nix
   944 non-dialect ops, lx_default 482, the TOML scan 204 + 115 + 74).  The standing rule: a scanner already merged is
   redone only on the user's word; regex goes only to combinators.  kursive2's lexer as a kursive grammar is proven
   (152M text positions) and deletes 152 C++ lines, but costs 5-9% on both bench workloads (held back as 2fffc12).
3. **KIF/SUMO's C++ (2,959 code lines, 13.0%).**  KifTptp, KifLean, KifChase, KifTrikeShed and SumoDialect: whether
   they stay in mlir-nix as C++, move to MLIR, or move out (sumo-nix) is a scope decision.
   Prepared, not taken (2026-11-27 18:30): the decision waited unanswered while 22% of the C++ sat behind it, so lanes
   `kifc` (KifChase 409 + KifLean 723: the chase and its Lean proofs) and `kift` (KifTptp 998: SigmaKEE's translation)
   move their algorithms into MLIR kernels on parked branches gap/kif-chase and gap/kif-tptp (brief scratch
   gap/kif-brief.md), proven old == new on sumo.full on Kali.  Nothing merges until the user says so: the answer
   "in scope" becomes a merge with its numbers, "out of scope" or "move it out" leaves master as it is.
   What the preparation found (19:55, both lanes on Haiku 5.5 after Fable's limit, both stopped at an execute_code
   approval nobody could answer): G12 below.  kift's first family, the KB cache's relation closures as
   trikeshed.adjacency + trikeshed.closure (lowered/kif/TptpClosure.mlir, 90 lines, every function in the dialect), is
   byte-identical on test/kif and on sumo.full on Kali (Merge.kif 2,585,800 bytes; the 78 PINS files 81,600,710 bytes;
   peak RSS 412 -> 431 MB) and passes the Mac gates, but costs C++ +24 (branch gap/kif-tptp 9ad7e11, on the store
   remote only): the C++ cache's sets have to be laid out as graphs for the kernel and read back.  kifc's kernel
   (2,305 lines) had no trikeshed op at all: the chase transliterated into arith/llvm/scf with its own interning,
   hash table and arena, 11 functions on the bypass list (scripts/census-fns.py); rejected unbuilt, kept on branch
   gap/kif-chase-c (store remote) for its notes and its oracle (mlnix-kif --chase matches datalog.nix at sumo-nix
   6fbf726 on test/kif: 65 facts, 42 derived; with the ontology 69 / 46).  So KIF/SUMO's C++ moves only as whole passes
   over one row layout of the theory, a multi-lane conversion: the preparation stops here until the user's word.
   Asked with these numbers at 20:00 (in scope as whole passes / out of scope / into sumo-nix): unanswered.
4. **The boundary primops.**  fsMkdir, fsSymlink, fsRename, fsWrite, fsUnlink, fsReadLink, procSelf, procRun, procExec
   (StoreBuiltins.cpp registerBoundary, 103 code lines, for lib/Corepkgs/cli.nix) are global names in every
   evaluation, --pure-eval and --restrict-eval included; in Nix they are undefined variables.  Any expression mlnix
   evaluates can run programs and write files.  Gating them (to cli.nix's own evaluation) or removing them is the
   user's call; it was raised on 2026-11-25.
5. **The parser (2,102 code lines, 9.2%).**  It builds nix ops through MLIR's builder API; only a grammar in kursive
   combinators would move it, which is G6's question at the scale of the whole language.
>>>>>>> d4c9b45f0e1006c58e54cd30b8d34ca9843dd136

# The dialects against PRELOAD.md

AGENTS.md: everything builds to TrikeShed's PRELOAD.md as MLIR.  In the IR that means every dialect is written in, or lowers to, the
`trikeshed` dialect (include/Composite/TrikeShed.td: join, twin, twinpacked, series, series2, cursor, either, layers; j, alpha, select,
combine, slice, project, where, fold, append, anchor, resolve, facet, ...).  Today none does.

Measured 2026-11-06 on the tree after 571b57d: no .td of include/NixDialect names a trikeshed type, and no pass lowers into trikeshed.
The passes are confix-to-llvm, kif-to-nix, nix-dce, nix-defer, nix-fold, nix-inline-values, nix-prims, nix-promotions, son-mint,
sumo-to-kif and trikeshed-lower-clusters (which starts in trikeshed).

| dialect | what it is | where it leaves the algebra | the PRELOAD form |
|---|---|---|---|
| nix (NixBase.td, NixOps.td) | the language, 29 ops | one opaque `!nix.value` for every value | attrs = `Join<CSeries<Symbol>, Series<Value>>` (sorted rows), list = `Series<Value>`, string = `Join<CharSeries, context>`, `//` = `!trikeshed.layers` + `trikeshed.resolve` |
| nix syntax (NixSyntax.td) | the parser's forms, 4 ops | spans held as attributes | a token's span is `!trikeshed.twinpacked` (TwInt), a source is a CharSeries |
| son (Son.td) | the demand schedule: pool, body, defer; and the sea of nodes' graph (fun, start, if, region, loop, phi, return), whose first idiom raises a counted loop to `trikeshed.fold` (step 11) | the pool is its own region kind; the graph's schedule writes `func` and `cf` | a row of the pool is `trikeshed.append`, its first force `trikeshed.anchor` (named in 1547e4a as not built; the two ops lower since 27 November, over `!trikeshed.lane`, and the pool does not write them yet) |
| confix (Confix.td) | TrikeShed's scanner over LLVM IR | lowers straight to LLVM; the index is a C struct (`confix.checked`'s is a `!trikeshed.lane` of rows (open, close, tag, up) since 27 November, its children by `trikeshed.adjacency`) | the index is PRELOAD's `JsElement = Join<Twin<Int>, Series<Int>>`: twin + series in, LLVM below trikeshed |
| kif (Kif.td) | terms and theories | `kif.list` is its own list | `Series<Term>`; a theory's facts are a Cursor |
| kif's relation ops (Kif.td; the sumo dialect until 6 December) | subclass, instance, domain, range, holds | `kif-relations-to-facts` makes them kif facts, then nix strings | each relation is a Cursor of rows (child, parent), (relation, position, class); kif-to-nix makes text the gate, not the carrier |
| mlnix (MlnixControl.td) | the run's settings | in order: its one enum (eager / demand) decides the domain outcome PRELOAD allows | stays a control surface |
| mach (Mach.td) | a kernel's channels: a port's receive and send rights, the send right wired to the port's subscriber; msg_send, flush, msg_receive, msgcount | nowhere: `mach-to-trikeshed` makes every right the lane it names | a port is a ring, `!trikeshed.lane<ring q, cells>`; a send right the ring and what its subscriber is bound; a send `trikeshed.size`, the subscriber's call and `trikeshed.drain` where the ring is full, then `trikeshed.append`; a receive `trikeshed.take` and `trikeshed.at`; the count `trikeshed.size` |

## Order

The pipeline: step 1 types the nix values, son is the one sea of nodes both backends read, and the fork comes after son.

```
nix ─step 1─▶ typed nix/trikeshed ──▶ son (typed sea of nodes, demand schedule)
                                        ├──▶ schedule into a CFG ──▶ LLVM lowering ──▶ LLVM opt
                                        └──▶ node-graph export ──▶ Truffle ──▶ Graal IR + GC
```

Rules that keep both arms open (the LLVM arm must not close the Graal one):
- every heap allocation is one typed call per site (one Java class and one `new` each);
- a packed address (`twinpacked`, int + address bits) lives only in SSA values and registers, never in a stored heap cell, or it stays
  a distinct type the export splits into a reference and an int;
- no free and no address arithmetic on heap references in the shared IR (interior pointers are a base plus an index);
- `Series` reaches LLVM as direct loads with its size known, never as an indirect call to its index function.

Steps:

1. nix values as trikeshed types: attrs, lists and strings typed in the IR; the evaluator's Bindings, list cells and Chars are their
   C++ form already.  Everything below reads these types.
   - Lists: done.  `nix.list` and `nix.concat_lists` make `!trikeshed.series<!nix.value>` (printed `!nix_list` by alias); every
     operand of the nix family, son.defer and the 105 primops takes either kind (`NixAny`; IRDL `any_of`, one constraint value per
     position, since IRDL binds every use of one value to one type).  An operand of a typed kind prints `%v : type` (the
     NixValue / NixValues directives): a graph region reads values before their definition, so the type cannot be looked up there.
     Checked: lang 487/487 both schedules, mlir 23/23, primops 105/105, JIT 652 exact, the three workloads' answers on both schedules,
     the AST of 40,196 files byte-identical, 3,260 nixpkgs files emit IR that mlnix-opt reads back to a fixed point and that equals the
     untyped build's IR once the 50,838 annotations are removed; nixpkgs-73 time and RSS unchanged.  Not run: Kali.
   - Attrs: done.  `nix.attrs` and `nix.update` make `!trikeshed.series2<i32, !nix.value>` (`!nix_attrs`); NixAny and the primops'
     any_of take it.  Checked the same way: lang 487/487 both schedules, mlir 23/23, primops 105/105, JIT 652 exact, the three
     workloads' answers on both schedules, AST corpus identical, the 3,260-file IR round trip a fixed point and equal to the untyped
     build's IR once its 111,681 annotations (60,843 of them attrs) are removed; nixpkgs-73 time and RSS unchanged.  Not run: Kali.
   - Strings: literals done.  `nix.str` makes `!trikeshed.join<!trikeshed.series<i8>, !trikeshed.series<!trikeshed.series<i8>>>`
     (`!nix_string`: the characters, and the context as a series of store paths).  A constant folded from an op of unfixed kind
     (`"a" + "b"`, a primop) keeps that op's type and prints `nix.str "ab" : !nix.value`: a materialized constant must have the type
     of the value it replaces.  The 3,260-file IR round trip: a fixed point, and equal to the untyped build's IR once its 258,264
     annotations (146,583 of them strings) are removed; AST corpus identical; mlir 23/23; lang 487/487 both schedules, primops
     105/105, JIT 652 exact, the three workloads' answers on both schedules; nixpkgs-73 time and RSS unchanged.  Not run: Kali.
   - Interpolation: done.  `"a${e}b"` is `nix.interpolate`, which always makes a `!nix_string`; `nix.concat_strings` is only `+`
     now (its `force_string` attribute is gone: the evaluator's node keeps kForceString, set by the op class).  test/mlir/kinds.mlir
     covers every kind, the round trip, folding (an interpolation folds to a string, `+` to `nix.str ... : !nix.value`) and a typed
     capture through nix-defer; it fails with the interpolation folder switched off.  The 3,260-file IR round trip: a fixed point, and
     equal to the old build's IR once annotations are stripped and the 6,335 interpolations are written back as
     `concat_strings {force_string}`.
   - Paths: done.  `nix.path` makes `!trikeshed.series<i8>`, a CharSeries with no context, printed `!char_series` (the alias is the
     CharSeries', since a string's characters are the same type: naming it `nix_path` printed strings as `join<!nix_path, ...>`).
     Checked: mlir 24/24 (kinds.mlir gains a path), lang 487/487 both schedules, primops 105/105, JIT 652 exact, the three workloads'
     answers on both schedules, AST corpus identical, the 3,260-file IR round trip a fixed point and equal to the old build's IR once
     normalized (1,292 path annotations).
   - Functions: done.  `nix.lambda` and `son.defer` (the lambda it stands for) make `(!nix.value) -> !nix.value`, the builtin
     function type (`!nix_fn`; IRDL `!builtin.function`); nix-defer gives the defer the lambda's type and son-mint gives it back.
     Checked: mlir 24/24 (kinds.mlir applies a function and checks the defer's type; son.mlir's apply check reads the typed callee),
     lang 487/487 both schedules, primops 105/105, JIT 652 exact, the three workloads' answers on both schedules, nixos-toplevel
     prelowered with two helpers (recorded run, then replayed) the same answer, AST corpus identical, the 3,260-file IR round trip a
     fixed point and equal to the old build's IR once normalized (26,855 function annotations; the unaliased form `%f : (!nix.value)
     -> !nix.value(%x)` that emit-mlir prints reads back).
   - Primop results: done for the 53 whose kind is fixed.  NixPrims.irdl.mlir constrains their result with `irdl.is` (13 lists,
     15 sets, 24 strings, `findFile` a path); the dialect records the type (PrimInfo::result), and nix-prims and the primop parser
     make the op with it.  Chosen where Nix fixes the kind and a census of every primop call (lang suite both schedules, the three
     workloads both schedules: 96 of the 105 primops called) saw that kind alone; `match`, `dirOf`, `unsafeGetAttrPos`, `fromJSON`
     and the control primops vary, and the 9 never called stay untyped.  MLNIX_CHECK_KINDS=1 makes a typed op that makes another kind
     an internal error: with it on, lang 487/487 both schedules and the three workloads both schedules, 0 errors; with `match`
     declared a list, it fails eval-okay-regex-match2 ("declared to make !trikeshed.series<!nix.value> but made a value of tag 8").
     The check sees only the calls nix-prims made into typed ops (a `builtins.match` reached through a variable stays an untyped
     `nix.apply`).  kinds.mlir checks a typed primop and a devirtualized call (fails when nix-prims keeps the call's type).
   - Not typed yet: `+` (int, float, path or string by its operands), and the scalars: int, float, bool and null are PRELOAD's
     plain elements (Kotlin Int, Double, Boolean) and have builtin types (`i64`, `f64`, `i1`, `none`); `nix.int`, `nix.float`,
     `nix.bool`, `nix.null` and the comparison / test primops (`nixty.is_*`, `less_than`, `length`, ...) would make them.
2. son typed: the pool's rows (`trikeshed.append`) and first forces (`trikeshed.anchor`) carry step 1's types, and the evaluator
   reads son IR (1547e4a: not built).
3. The fork.  LLVM: schedule son into blocks, lower with tag checks dropped where a type is known (first cut below).  Graal: export the node graph
   with the attributes and positions a node now reaches through its `def`.
   - Graal arm, first cut (done): `mlnix-opt --nix-defer --son-export` writes the son-form module as JSON (an op per object, values
     numbered, a primop's `prim_key`, no source positions; test/mlir/son-export.mlir).  `graal/` is a Kotlin Truffle interpreter
     (truffle-api 25.4.4.1.1, the installed Oracle GraalVM 25.4; Confix from TrikeShed-jvm reads the export; built with
     its Gradle wrapper, copied from TrikeShed: `cd graal && ./gradlew installDist`): a son.body or
     nix.expr is a RootNode, its ops its children, a call's values a frame of slots filled when first forced; son.defer is a
     Closure over the body's CallTarget; `import` exports the imported file through mlnix.  Every value is a JVM object and the
     collector frees them.  `scripts/truffle-lang-tests.py`: 122/146 eval-okay tests print exactly their .exp (13 with flags or
     postprocessing not run).  Not done: source positions (unsafeGetAttrPos, 3 tests), string context (4), derivations, the
     store, toXML, fromTOML, flake refs, scopedImport, findFile, convertHash (15), and «repeated» where Nix copies a value from
     one cell to another (eval-okay-print).  Graal compiles the bodies (both tiers; forcing a cell is a TruffleBoundary, else
     strict → force → strict inlines without end).  Speed at the first cut: a fib/foldl'/`//` mix ran ~75 ms per evaluation
     once compiled, mlnix ~40 ms for the whole process: apply a boundary (no callee inlining), each call allocating its
     frame, sets TreeMaps.  Since then: frames stay virtual where nothing escapes (625c9fb, docs/SEA-OF-NODES.md), the
     pool's bodies are appended rows whose bodies are anchors (930aa98), and a set is TrikeShed's row split in two
     (cursor/ReifiedSplitSeries2.kt): its sorted names, one array shared by every set a `{ ... }` makes (a cursor's metas),
     and its cells.  A select, a formal or a `with` keeps where its name lies in the names it met first (a Truffle inline
     cache) and searches any others; `//` merges the two sorted rows, keeping a side's names when the other's are a subset
     of them.  graal/bench/attrs.nix: 25.0 -> 22.9 ms with son, 28.1 -> 24.4 ms without, 23 MB a run less; the other six
     the same.  Next: a DirectCallNode inline cache in ApplyNode.
   - LLVM arm, first cut (done): `nix-truffle --emit-trikeshed F.nix` (graal/.../Native.kt) reads the same son-form export
     and writes F as an MLIR module in TrikeShed's ops; `mlnix-opt --trikeshed-lower-cursors` and the stock lowering mlnixci
     is built with take it to a native program that prints F's value (`scripts/nix-native.sh F OUT`).  No C++ is added: the
     emitter is Kotlin over the export, and the lowering is mlnixci's.
     - The forms: genList is `trikeshed.series n { i -> f i }` (Series.kt's `n j { ... }`), foldl' `trikeshed.fold`, length
       and elemAt `trikeshed.size` and `trikeshed.at`; an integer or a Boolean is PRELOAD's plain element (i64, i1), each
       operation checked as Nix checks it, with Nix's messages.  A closure is its row and its captures, known while writing,
       so an application is the body written in place; a body that calls itself is a func.func.
     - Laziness: a value is written where it is first needed, inside the region that needs it (an `if`'s branch, the right
       side of `&&`, `||` or `->`, a fold's step).  It is computed sooner only where son says it may be: a call's argument
       (son.body's arg_forced), a recursive body's captures (forced_captures), a fold's first accumulator that the step
       forces.  A series computes a list's elements when the list is made, so a list whose elements may fail is kept only
       where it is the printed value (`--strict` forces each in order) and refused under length, elemAt and foldl'.
     - A function made for a recursive body takes its captured integers as parameters; where the body names itself, it is
       the row over those parameters.  A closure it captures must capture only closures, all the way down (the function
       sees none of its caller's values).
     - Sets (PRELOAD's attrs, `Join<CSeries<Symbol>, Series<Value>>`): a set is its names joined to its cells, known while
       writing, as a closure is its row and captures; at run time only the values something reaches exist.  A select, `?`,
       `//`, `with` and a set pattern are settled while writing (the Graal arm's SelectNode, WithVarNode and Apply.one,
       in Nix's order), so a set made in one body and read in another (graal/bench/attrs.nix) costs only its values.  A
       failure known while writing (a missing attribute, a pattern's missing or unexpected argument, `undefined
       variable`) is written where it is forced; what it leaves is never reached.  Known integers and Booleans are folded
       while writing, and an `if` on a known condition is only its branch.
     - Printing is mlnix's `--strict`: everything forced first (forceValueDeep), then printed (printValue): names in byte
       order, quoted as Source.cpp's printIdentifier quotes them, «repeated» for a non-empty set met again or a non-empty
       list's cell met again (a select makes its own cell, a variable passes on the one it names).  mlnix forces a set's
       values in its symbols' order, which puts names it interned before reading the program (`type`, the builtins')
       first, so a printed set two of whose values may fail is refused: which error comes first is not the program's to
       say.
     - Refused, saying what it met: strings, floats, list literals, a set chosen at run time (an `if` of two sets), set
       equality, names computed at run time, recursion over Booleans or sets, and the cases test/native's `# refused:`
       files name.
     - `scripts/native-check.py`: 88 of test/native's 103 cases and graal/bench's seven print what mlnix prints (stdout,
       exit code, an error's first line); the other 15 are refused as their first line says.  Seven mutants fail it: an
       `if` computing both branches first, `+` unchecked, an `or` default computed first, a pattern's unexpected argument
       named before a missing one, `?` forcing its last attribute, no «repeated», `//` keeping the left value.  On Linux (mlnix-os, LLVM 22; the modules emitted on
       the Mac, lowered and compiled there) the 36 programs print what that build of mlnix prints.  The programs link the C
       library alone (libc; libSystem on the Mac): no libstdc++.
     - Speed on the Mac (hyperfine, 20+ runs; the Graal arm's warm runs from its 930aa98/1cbb492 bench, with son):

       | file | mlnix, process | Graal arm, process | Graal arm, warm run | native, process | compile |
       |---|---|---|---|---|---|
       | leaf | 39.2 ms | 369 ms | 18.0 ms | 1.5 ms | 0.43 s |
       | curried | 51.5 ms | 418 ms | 24.5 ms | 1.5 ms | 0.26 s |
       | prims | 40.1 ms | 383 ms | 17.7 ms | 1.5 ms | 0.27 s |
       | slots1 | 33.3 ms | 378 ms | 15.7 ms | 1.4 ms | 0.26 s |
       | slots9 | 44.4 ms | 385 ms | 19.8 ms | 1.4 ms | 0.27 s |
       | fib | 22.8 ms | 335 ms | 2.2 ms | 1.3 ms | 0.27 s |
       | attrs (sets) | 41.2 ms | 396 ms | 22.3 ms | 1.4 ms | 0.30 s |

       Most of a native run is the process: a program that only prints `<LAMBDA>` takes 1.2 ms.  Peak RSS: leaf 3.5 MB
       (mlnix 93 MB), fib 1.2 MB (44 MB), attrs 2.7 MB (99 MB).  These files are the best case (integer loops, no sets or strings), and the
       compile costs more than ten mlnix runs, so this pays where a program is compiled once and run many times.
     - Found on the way: the arms' export reader (Graph.kt) read every JSON number as a Double, so an integer past 2^53 lost
       its low bits (`9223372036854775800` read as Long.MAX_VALUE); and mlnix's `+` overflow error printed the wrapped sum
       for the left operand (the upstream test eval-fail-overflowing-add is now exact).
     - Next: strings as CharSeries, list literals, lazy elements (a series as a view) so length and elemAt need not
       refuse, and a set chosen at run time as `trikeshed.series2`.
4. `//` as `trikeshed.layers` for large bases: on nixpkgs-73 the ~800 merges with a side of 4096+ rows copy ~260 MB of the arena's
   311 MB of flat merges (b58d02c chose flat for speed: layering every merge read 2.5-7% slower).  The layer here is only for the
   package set.  Fix the stale `Bindings::Layer` reference in TS_LayersType's description in the same change.
5. confix's index as twin + series; its LLVM lowering moves below trikeshed.
   - Built (branch confix-trikeshed): `confix.index` scans a `!trikeshed.series<i8>` into ConfixIndexK's rows as a
     `!trikeshed.cursor<"ConfixIndex", [!trikeshed.twin<i32>, i8, !trikeshed.twinpacked<i32>]>` (Spans as (open, close), Tags,
     DirectChildren as (first, count) into the kid series it also makes), and `confix.columns` is the Columns facet: over a
     series of object rows, a cursor of one i32 column per member name, the value's row or -1.  Both lower in
     trikeshed-lower-cursors' conversion, through CursorLoweringInterface (include/Composite/CursorLowering.h).  The
     index's lowering is a call of its body, lowered/confix/ConfixIndex.mlir's confix_index, written once in MLIR
     and not built op by op in C++: confix.scan into a record sized for the text, then each column a series over
     confix.row and the kids a series over confix.kid.  The scan itself is lowered/confix/ConfixCore.mlir.  The columns' lowering is
     a call of confix_columns (one pass over the objects' members, the names data: one text and each name's start and
     length, bucketed by length) and, for each column, of confix_column (its cells of its own).  `confix.unescape` is a
     call of confix_unescape (one walk over the string: the bytes between two escapes drained into cells sized for the
     text, an escape's value written after them); the modules that call these three link the runtime's IR into their
     own and inline confix_unescape (utils/mlnixci/Makefile).
   - trikeshed-lower-cursors also lowers what the facets are read with: slice (a view: a series is now
     `memref<?xT, strided<[1], offset: ?>>`, the same descriptor, so a caller passing offset 0 sees no change), compare,
     sorted (stable) and bisect with a comparator region, and j/first/second on a pair of two equal halves, laid out by
     `!trikeshed.twin`'s width rule (two halves that fit a word are one integer, the first high: two i32 an i64, two f32
     their bits; wider halves lie apart, a series of them two columns). `trikeshed-route-twins` runs before it: the laws
     of j as folds, and a series of pairs read a half at a time made a column a half (test/mlir/twin-routing.mlir).
     test/mlir/confix-index.mlir checks every column, both facets, and a sort and a search of the text's strings against a
     separate reader of the text.
   - groupBy (GroupBy.kt's groupClusters: each element's group and each group's first element, first-appearance order or
     `ordered`) and keyedJoin (KeyedJoin.kt: each left element's (first, count) run among the equal elements of a right side
     sorted by the order, the shape adjacency makes) are series ops with an order region; trikeshed-lower-cursors rewrites
     them into sorted, where, project, bisect and series before its conversion (test/mlir/cursor-joins.mlir).  mlnixci's
     columns.mlir is written in them: col_code is a groupBy ordered, mark a keyedJoin, etc_join a keyedJoin each way.
   - Not done: Depths, KeyToChild for a key known only at run time, YAML (its retry on Room), pivot.
6. kif, with its relation ops, as series and cursors.
   - KIF lowered out of the Nix reader (started): `mlnix-kif` reads KIF files into a `kif.theory` (lib/Dialect/KifImport.cpp,
     sumo-nix/kif.nix's tokens and forms; equal terms one node across all the files of a bag; `file` on each fact and rule).
     sumo.full whole (78 files, 201,007 forms: 193,050 facts, 7,957 rules; 139,796 atoms, 3,352 variables, 251,454 lists, the
     counts of a separate Python reader, per file equal to kif.nix's) reads in 0.20 s at 170-182 MB peak; kif.nix on mlnix takes
     1.15 s and 820 MB (9.3 GB before `++` wrote into a buffer's room, ListExtent).
   - The inference as a pass: `kif-chase` (lib/Dialect/KifChase.cpp) is datalog.nix's forward chaining with its proofs, on
     interned term rows, each new fact a `kif.derived` with its rule and the facts it rests on; a theory's `ontology` gives
     `(instance X Class)` its subclass meaning.  `scripts/kif-oracle.py` runs datalog.nix and an engine on the same files and
     compares every fact and every proof: identical on the scenario (23 facts, with and without Merge.kif as the ontology),
     test/kif/chase-cases.kif (69 facts: instance through the ontology, several proofs of one fact, two rules in one round, a
     chain, not, equal, exists, a ground premise, a variable relation) and paperclip's first stratum (7,147 facts, 1,964 derived;
     0.05 s).  Mutants caught on the cases: no ancestors, the last solution kept, facts in file order, a round reading its own
     new facts, `not` and `equal` ignored (the byFirst index is an equivalent mutant: it narrows, in the same order).
   - The Graal analog: nix-truffle `--kif` reads the theory from son-export and makes each rule's antecedent a tree of Truffle
     nodes (and, not, equal, exists, instance, pattern) under a RootNode; identical to datalog.nix on the same three cases.
   - sumo-nix's tables over TrikeShed (built, branch confix-trikeshed).  `kif.terms`, `kif.facts` and `kif.rules` give a
     theory as TrikeShed forms: the terms a cursor (tag, name, kids) in the shape of Confix's index, with the kid series and
     the names text; the facts (term, file); the rules (antecedent, consequent, file); `kif.atom_row` an atom's row.
     `kif-to-trikeshed` lays the tables out as constant buffers seen as those series and cursors (an atom's row a constant)
     and removes the theory, so a query over it is trikeshed and kif ops that `trikeshed-lower-cursors` takes to loops.
     Each relation is a cursor of rows: `kif.relation` is SumoClassifier.kt's taxonomy projection (`subclassEdges`,
     `instanceEdges`, the domain slots) with sumo.nix's reading of an argument (anything but a list: SumoClassifier also
     drops variables, string literals and a position that is not an integer), lowered below TrikeShed through
     CursorLoweringInterface as confix's ops are.  `trikeshed.adjacency` is the counting sort of ClosureIndex.build and
     SumoClassifier.of (edges to each node's (first, count)), and `trikeshed.closure` ClosureIndex's ancestor sets in that
     DirectChildren shape.  test/mlir/kif-trikeshed.mlir is sumo.nix's `parents`, `ancestors`, `classOf` and `domains` in
     those ops, checked against sumo.nix's own evaluation of the same KIF (test/kif/taxonomy-oracle.nix through `mlnix
     eval`); test/mlir/closure.mlir checks adjacency and closure on a cycle and a self edge.  `scripts/kif-trikeshed.sh`
     runs the query, compiled, on sumo.full's 78 files (Kali, each step in a 4 GB cgroup without swap, load 6-8 on 8
     cores): identical to sumo.nix in 201,007 forms, 9,045 classes, 9,040 with a parent, 90,404 ancestor links, 21,691
     things, 1,765 relations, Human's 17 ancestors, and the ancestor count of each of the 9,040 classes in name order.
     | step | time | peak RSS |
     | sumo.nix on `mlnix eval` (kif.nix's parse, then the tables, forced) | 3.00 s | 902 MB |
     | mlnix-kif, the text into kif IR, printed (31 MB of MLIR) | 2.64 s | 249 MB |
     | mlnix-opt: that text parsed again, kif-to-trikeshed, trikeshed-lower-cursors | 3.96 s | 332 MB |
     | mlir-opt to the LLVM dialect; mlir-translate; clang -O2 | 0.52 + 1.59 + 2.20 s | 188-235 MB |
     | the compiled query (17 MB, the tables inside) | 0.07 s | 78 MB |
     (The first version, with the selections written by hand in trikeshed ops, ran in 0.09 s: it found each relation's
     atom by a scan of the terms.)  kif-to-nix does not track sumo.nix better: it lowers a theory to a nix.expr of its
     facts and rules, which is sumo.nix's input, so its tables would still be sumo.nix evaluated by Nix (the first row).
     Not done: the tables straight from mlnix-kif (most of the 10.9 s before the query runs is printing the theory as text
     and parsing it again); tq.nix's queries and SumoClassifier's other masks (instance types closed upward, disjointness)
     over the closure.
   - Memory, measured on Kali only (each case in a cgroup of 12 GB, no swap: an OOM kill is the result), sumo.full whole through
     kif.nix (78 files, 201,007 forms):
     | engine | result | time | peak RSS |
     | mlnix 571b57d (no ListExtent; std::string already gone), both schedules | OOM-killed at 12 GB | 5.9 s | 12.3 GB |
     | mlnix tree, `++` into a buffer's room (ListExtent), both schedules | ok | 1.4 s | 845 MB |
     | mlnix-kif, the text into kif IR | ok | 0.7 s | 201 MB |
     | nix-truffle, copying `++`, frames that kept their temporaries | Java OOM at 2 GB heap; ok at 4 GB | 25 s | 4.3 GB |
     | nix-truffle, `++` an immutable join flattened at first read, frames that keep only what pending cells read | ok down to -Xmx256m | 4.5 s | 502 MB (256 MB heap; 221-314 MB after a GC) |
     The join is the PRELOAD form of `++` (Join of two Series, nothing shared written): the Graal arm needs no mutation to stay
     small.  ListExtent writes a shared buffer's room in place (Nix breaking its own rule inside): an LLVM-arm lowering detail only.
   - sumo.full in memory (Kali, 12 GB cgroup, no swap): every file through kif.nix, then sumo.nix's ontology over all 201,007 forms,
     forced (9,045 classes, 90,404 ancestor links, 21,691 things, 1,765 relations: a separate Python reader's counts).  mlnix 995 MB
     -> 916 MB with `split`/`match`'s null and short strings in shared cells -> 901 MB with equal pieces of one call in one cell
     (1.7 s; parse alone 845 -> 756 MB); MLNIX_RECYCLE changes nothing here.  nix-truffle: ok at -Xmx384m (710 MB RSS; 561 MB with
     SerialGC and one compiler thread), out of heap at 256m: the live set is kif.nix's own (each form a genList of lazy elemAt over
     the unreversed list, so both stay) plus 32-byte NixLists.  A list's or a function's cell identity is observable (`[ s.f ] ==
     [ s.f ]` is false, `[ x x ]` prints «repeated», `[ s.l s.l ]` does not), so a select is not given its attribute's own cell.
   - Not done: the callers that build facts in Nix (sumo-nix's tq.nix, org/check.nix, paperclip's second stratum, the
     scenario's checks) still call datalog.nix.  Retiring it needs the chase as a primop over Nix values (the facts lowered into a
     theory, `ask`/`holds`/`why` on the closure), then each caller moved and compared.
   - Who checks and who searches (Lean's kernel, Vampire, these layers): REASONING-SPLIT.md, three tests on Kali with
     their tables in bench/kali/reasoning-20261117/.

7. kir: Kotlin's backend IR as a dialect, and its way into the shared dialects.
   - The dialect is the IrModuleFragment a compiler plugin hands over after Fir2Ir, imported 1:1 (`kir.func`, `const`,
     `call`, `lambda`, `return`, `throw`, try/catch, `when`, `while`, `branch`, `yield`, `continue`, `break`,
     `unreachable`, the `cell` of a mutable local with get/set, the class ops, `funcRef`, `stringConcat`,
     spread/vararg, `defaultArg`; include/NixDialect/Kir.td, lib/Dialect/KirDialect.cpp). Every op carries the origin
     the IR gave its node as an attribute, so an IR -> kir -> IR round trip keeps IrStatementOrigin; callees are
     IdSignature-like strings, not symbols; types are the IR's own (`!kir.type<"kotlin.Int">`, a mutable local
     `!kir.cell<"kotlin.Int">`).
   - Through Son: `--kir-defer` (a node's body as a region Son schedules), `--kir-cell-escape` (a cell that does not
     escape is SSA again), `--kir-peephole`, `--kir-suspend-live` (what a suspension point keeps alive).
   - To the shared dialects: `--kir-to-std` (lib/Dialect/KirToStd.cpp) lowers the numeric core and the object
     model to func/cf/arith/memref/llvm, and leaves an op that reaches outside the core as a named kir op. A reference
     type (a class, an interface, a String, an array, a type parameter, a nullable primitive) is `!llvm.ptr`; an
     instance is its i32 class id at byte 0, its key at byte 8, and its fields from 16, 8 bytes each. It lowers
     classes, fields, companion objects (one instance, made on first use), constructors, calls of the module's
     functions, `Unit` results, and the CCEK context: `CoroutineContext.get`, `.plus`, `.minusKey`,
     `AbstractCoroutineContextElement.<init>` and `kotlin.io.println` are calls to the runtime
     lowered/kir/CcekRuntime.mlir; `==` on two references is `__kir_eq` (the same object, two Strings with the same
     bytes, or two boxes of one kind with equal values). A String is a CharSeries window: an object with class id
     `0x40000020`, its length as an i32 at byte 4, and its characters from byte 8, not NUL-terminated. The runtime
     reads a String by its length. Every String carries a NUL after its window (captured in constants, written by the
     allocators), so `__kir_to_cstr` is the worst-case conversion to a C string as a projection: null projects as the
     empty C string, any other String as the address of its characters at byte 8, with no copy. The runtime is
     freestanding: it writes through `putchar` and allocates with `malloc`
     (`aligned_alloc` is over `malloc`), so it runs hosted and on bare metal. A suspend function whose body has no
     suspension point is lowered as a plain
     function. A suspend function that may suspend is lowered as an LLVM coroutine (`llvm.coro.id`, `coro.begin`,
     `coro.save`, `coro.suspend`, `coro.end`, its frame aligned_alloc'd); its completion is a trailing `!llvm.ptr`
     argument and its result is `!llvm.ptr`, the value or the address of `@__kir_suspended`. `suspendCoroutine` hands
     the block the continuation of its suspension point (32 bytes: kind, coroutine handle, result slot, resumed, armed,
     in lowered/kir/CoroutineRuntime.mlir with `__kir_cont_resume`), and a suspend block given to
     `kotlin.coroutines.startCoroutine` is lifted to its own coroutine function. A coroutine's
     CoroutineContext is a second trailing `!llvm.ptr` argument after its completion (a startCoroutine block's is
     its completion's `context`); inside a coroutine `kotlinx.coroutines.currentCoroutineContext()` answers that
     argument, so the context and its Elements travel across a suspension point. Static fields and top-level
     properties are private llvm.mlir.globals named `__kir_static_<name>`; the first read or write of a class's
     static calls its guard (`__kir_clinit_<class>`), which runs its `<clinit>` once. `kir.vararg` allocates an
     array of its elements, `kotlin.enums.enumEntries` is that array, and `kotlin.Enum.<init>` keeps the enum's name
     at byte 8. Boxing happens where a primitive crosses into a reference slot of a lowered function: `Int`, `Long`
     and `Boolean` are boxed on the way in and unboxed on the way out; `__kir_eq` compares two boxes of one kind by
     their values. Strings: `kir.string_concat` and `String.plus(Any?)` concatenate the parts as text (Int, Long,
     Boolean, String, an enum's name, or a box's text at run time), `String.<get-length>()` is the byte length and
     `kotlin.text.isNotBlank` reads the ASCII whitespace. Also lowered: String `hashCode`, `isEmpty`, `isNotEmpty`, `startsWith`, `endsWith`, `contains`, `indexOf` (the `$default` forms with ignoreCase false), `substring` (one or two bounds), `get` (a Char) and `trim`; Int and Enum `hashCode`. test/mlir/kir-strings.mlir runs them: `true`, `true`, `true`, `false`, `world`, `hello`, `6`, `11`, `104`, `hello world`, `120`, the JVM's. Arrays: an array object is `[i32 class id 0x40000030][i32 length at byte 4][elements from byte 8, 8 bytes each]`; `kir.vararg` makes one, `intArrayOf`/`arrayOf` are the identity on it, `IntArray.<get-size>`/`get`/`set` read and write elements, `ByteArray(n)` allocates through `__kir_new_array` (zeroed) and `Array.clone()` copies through `__kir_array_clone`. test/mlir/kir-arrays.mlir prints `3`, `1`, `20`, `24`, `2`, `a`, `7`, `99`, `1`, the JVM's. Inline stdlib scopes and guards are lowered too: `let`, `also`, `apply`, `run`, `with`, `takeIf`, `takeUnless`, `requireNotNull` and `checkNotNull` (with their lazy-message lambdas), `error`, and `kir.type_op "IMPLICIT_COERCION_TO_UNIT"`. test/mlir/kir-scopes.mlir runs them: `5`, `10`, `10`, `3`, `6`, `6`, `x!`, then the uncaught `IllegalArgumentException: x is null` from `requireNotNull(null)`, the JVM's output and exit status 1. StringBuilder: an object `[i32 class id 0x40000040][i32 length][i32 capacity][4 bytes][ptr data]` with a growable buffer; `append` of String, Int, Long, Boolean or Char answers the builder (chained appends work), `toString()` makes a String and `length` reads the count (__kir_sb_new/append_*/to_string/length). test/mlir/kir-stringbuilder.mlir prints `hello 42!true`, `a1b`, `n=3`, the JVM's.
   - Exceptions: the pending exception is the module's `@__kir_exception` (null when none).
Every lowered call is
     followed by a check; if one is pending, control goes to the catch block of the try it is in, or leaves the
     function (in `@main`, `__kir_uncaught` prints `Exception in thread "main" <class>: <message>` and `exit(1)` runs).
     An exception object is 24 bytes: class id `0x40000010`, class name at 8, message at 16.
`kir.throw` sets it.
     `kir.try` lowers its body with the catch blocks as the exception target; each `kir.catch` type is tested by
     `__kir_exception_matches` (the class name, or the catch-all names Throwable, Exception, RuntimeException),
     and a matching catch clears the exception and binds `kir.catch_param`.
`java.lang.*Exception.<init>` and
     `kotlin.*Exception.<init>` make an exception object (0 or 1 String argument), `Throwable.<get-message>()` reads
     byte 16, and `kotlin.check` / `kotlin.require` with an optional lazy-message lambda make an
     IllegalStateException / IllegalArgumentException.
A `finally` region runs after the body or a matching catch, and also when an exception is pending: the pending
     exception is stashed, the finally region runs with the outer exception target, then the stashed exception is
     restored and propagated (or replaced by what finally threw).
   - Run: test/mlir/kir-ccek.mlir takes a Kotlin program as TrikeShed's kir plugin imports it (a class with a
     companion Key, an Element added to the context, a suspend function that finds it by Key, started by
     `startCoroutine`) through the pass and `mlir-runner`, printing `ring0`, the same as the JVM.
     test/mlir/kir-ccek-suspend.mlir does the same for a suspension point: `suspendCoroutine` hands the
     continuation to a Gate, `main` resumes it, and the output `started`, `ring0`, `done` is the JVM's.
     test/mlir/kir-ccek-context.mlir suspends first and, after resuming, reads `currentCoroutineContext()`, the
     context it took from the completion's `context` (`EmptyCoroutineContext + Seat("ring0")`), finds the Seat by
     Seat.Key and prints `ring0`, the JVM's output. test/mlir/kir-statics.mlir has an enum with a property, a
     top-level var and a constant: its `<clinit>` runs once behind its guard, and the output `1`, `2`, `1`, `2`, `2`,
     `7` is the JVM's. test/mlir/kir-boxing.mlir boxes an Int in `Box<Int>`, unboxes it on return, prints boxed
     values, and concatenates strings with an Int, an enum and a Boolean: `42`, `7`, `text`, `x1`, `yFAST`, `n=3!`,
     the JVM's. test/mlir/kir-exceptions.mlir throws and catches an IllegalArgumentException, calls
     `check(x > 0) { ... }`, and lets the unchecked `checked(0)` exception reach `@main`: the output `ok`, `caught`,
     `fine`, `Exception in thread "main" java.lang.IllegalStateException: x must be positive` and exit status 1 are
     the JVM's. The other kir tests are round trip, defer, cell escape, peephole, suspend live, effects, invalid, and
     to-std for the core, an int and a call (31 tests).
     test/mlir/kir-finally.mlir runs the normal, caught and pending-exception paths of try/finally (the last one
     exits 1 with the uncaught IllegalArgumentException); test/mlir/kir-suspend-int.mlir returns an Int from a
     suspend function (boxed across the suspension, unboxed at the use), printing `14` as the JVM does.
     test/mlir/kir-kernel-require.mlir is TrikeShed's own KernelTaxonomy.kt imported with the plugin: KernelExecution,
     KernelId, KernelCapability and the suspend member function KernelExecution.Key.require(KernelCapability), which
     reads the execution from currentCoroutineContext() by its Key, checks the capability and calls
     `check { ... }`. An admitted seat prints `admitted`; a refused one makes an IllegalStateException, which
     startCoroutine hands to the completion (the JVM prints `admitted` and exits 0, and so does the lowered run).
   - Booted: `scripts/kir-boot.sh [aarch64|riscv64] [module]` lowers a kir test with the runtime
     (lowered/kir/CcekRuntime.mlir, CoroutineRuntime.mlir and MetalRuntime.mlir), converts to LLVM IR, links it
     freestanding with utils/mach's start.S, machine.mlir and runtime.mlir (malloc/free/putchar), boots it on
     QEMU's virt machine and compares the serial line with the hosted run. aarch64 and riscv64 both boot
     test/mlir/kir-ccek-context.mlir and print `started`, `ring0`, the same as hosted and the JVM.
   - The other end is TrikeShed's: its build imports K2's IR of a package to kir with the compiler plugin
     (src/kirPlugin), mlnix schedules it, and the kir JVM backend writes the classes; the TypeScript front end
     (src/tsKir, tsgo) imports to the same kir.
   - Virtual dispatch: a member call on an interface or supertype with more than one implementation in the module
     dispatches on the receiver's class id (`__kir_dispatch_N`, `llvm.unreachable` on an unknown id); with one
     implementation it is a direct call.  Lambdas as values: `kir.lambda` is lifted to a function taking its closure
     pointer first (class id at 0, captures from byte 16) and `FunctionN.invoke` dispatches on the closure's class
     id.  Run: test/mlir/kir-dispatch.mlir (Shape with Square and Rect, areaOf through the interface, 9 and 10) and
     test/mlir/kir-lambda.mlir (two `(Int) -> Int` lambdas, 42 and 42), both the JVM's answers.
   - Suspend member calls are lowered like top-level suspend calls (the receiver first, then the arguments, the
     continuation and the context).
   - `is` checks: `kir.type_op "INSTANCEOF"` (and `NOT_INSTANCEOF`) tests the receiver's class id against the target
     class and its module subclasses, or the box's class id for Int, Long, Boolean and String. `==` on references
     dispatches on the left operand's class id to the class's lowered `equals(kotlin.Any?)` (generated
     `__kir_equals_N`, falling back to `__kir_eq`), and a class's lowered `toString()` is called by string
     concatenation and `println` when the operand's static type has one. When the static type is
     `Any` or a supertype, a generated `__kir_tostring_N` dispatches on the receiver's class id to its `toString()`, an
     enum's name, or the runtime's `__kir_to_str` (Strings and boxes); null becomes `"null"`. Run: test/mlir/kir-equals.mlir (Point with
     equals and toString, `is Point`, `is Int` on a boxed Int, (Any) == Any and `"point is " + point`: `true`,
     `false`, `true`, `point`, `int`, `true`, `false`, `point is Point(1, 2)`, the JVM's).
   - Run: test/mlir/kir-cstr.mlir checks `__kir_to_cstr` on a constant, on null (the same address as
     `@__kir_empty_cstr`) and on a concatenated String.
   - Not done: a type_op for a type the IR computes at run time; boxing of Float, Double, Short, Byte and Char;
     `resumeWith` through a virtual interface (the startCoroutine completion's `resumeWith` is called directly);
     String operations beyond those lowered (no ignoreCase, no regex, no split, no StringBuilder); and
     suspension across threads (single-threaded synchronous resume only).
   - External kernel functions: a call to a function of the runtime by its last name is lowered to `func.call @name`
     and declared by the pass when the module does not already define it. The known names are `await`, `machine_start`,
     `tick`, `ticks`, `sleep`, `irqs_off`, `irqs_on`, `putchar`, `virtio_mmio`, `malloc`, `free`, `nic_mac`,
     `nic_poll`, `nic_byte`, `nic_put` and `nic_commit`. On QEMU `utils/mach/runtime.mlir`,
     `utils/mach/<arch>/machine.mlir` and `utils/mach/virtio-net.mlir` define them; a hosted run splices
     `lowered/kir/HostRuntime.mlir`. Run: test/mlir/kir-await.mlir (`external fun await(): Long`, `println("arming")`,
     two `await()` calls, `println(one + two)`): `arming`, `1`, `2`. `scripts/kir-boot.sh aarch64 test/mlir/kir-await.mlir irq`
     boots it and requires at least one interrupt in QEMU's `-d int` log; both aarch64 and riscv64 take two timer
     interrupts (the boot's summary says `interrupts 2`) and print the same three lines as hosted.
   - Mixed MLIR and kir modules: a `func.func` declaration of a function the kir lowering defines gives way to the
     definition. test/mlir/kir-mach.mlir is a mach kernel (a port of 4 rows of i64 wired to @deliver, sent 7 and 42 and
     flushed) whose subscriber calls @handle, the kir-lowered Kotlin `fun handle(value: Long) { println(value) }`.
     kir-to-std defines @handle and erases the declaration, mach-to-trikeshed and trikeshed-lower-cursors turn the port
     and its fire into TrikeShed rings, and the output is `7`, `42`, hosted and booted (aarch64 and riscv64).

   - A device: test/mlir/kir-virtio.mlir declares `external fun nic_mac(i: Int): Int` and prints the six bytes of a
     virtio-net device's MAC. Hosted they are the scripted MAC of `HostRuntime.mlir` (`52:54:00:12:34:56`). Booted
     with `QEMU_OPTIONS="-netdev user,id=n0 -device virtio-net-device,netdev=n0,mac=52:54:00:12:34:56"
     scripts/kir-boot.sh aarch64 test/mlir/kir-virtio.mlir` (and riscv64) the `utils/mach/virtio-net.mlir` driver
     probes the virtio-mmio transports, negotiates MAC and ANY_LAYOUT, and the Kotlin code prints the device's MAC
     bytes `82`, `84`, `0`, `18`, `52`, `86`; booted equals hosted.

8. kursive: regular expressions as TrikeShed's parser combinators.
   - The dialect is TrikeShed's parse/kursive (Jursive.kt, std.kt): a step matches a cursor with a checkpoint and a
     rewind, and the grammar is the combinators - `kursive.set` (a byte of a 256-bit set), `lit`, `then`, `or`
     (Kotlin's ordered choice, or with `longest` the POSIX alternation), `repeat` [min, max], `group` (a capture),
     `bol`, `eol`, `empty` (include/NixDialect/Kursive.td).
   - `--re2mlir` reads a POSIX extended regex (`kursive.pattern`, what builtins.match and builtins.split take) into
     them, accepting and rejecting what Kursive.h's compiler accepts and rejects (Invalid, Space).
     `--kursive-to-program` lowers each `kursive.regex` to the Step/Set Program that mlnix_kursive_walk
     (lowered/nixeval/KursiveOps.mlir) runs, as constant globals; the passes are in lib/Dialect/KursiveDialect.cpp.
   - Tests: test/mlir/kursive-import.mlir, kursive-program.mlir, kursive-run.mlir, kursive-invalid.mlir.

9. mlnix control: how the utility runs, as IR.
   - The Nix dialects say what a program is; this one says how mlnix runs it (include/NixDialect/MlnixControl.td):
     `mlnix.session` is one configured run - a symbol, isolated from above, whose body is settings and requests
     (`mlnix.schedule` eager or minted on demand, `pipeline`, `prelower`, `census`, `eval`). A setting names which
     C++ reads it: an EvalSettings field or the environment variable that fills it.
   - Not done: nothing in the evaluator emits or reads these ops yet; a reader (`mlnix --session FILE`, filling
     EvalSettings from a session) is the next step. Until it lands they are parsed, printed and verified by
     test/mlir/control.mlir and control-invalid.mlir.

10. mach: a kernel's channels, the first dialect that lowers into trikeshed whole.  (docs/SYNAPSE-KERNEL.md is the
    design it is being built to.)
   - The dialect (include/NixDialect/Mach.td, lib/Dialect/MachDialect.cpp) is a Tanenbaum kernel's one job with Mach's
     nouns: `!mach.receive<q, [T...]>` is a port with room for q messages, each MINIX's fixed row (the cells T...), and
     `!mach.send<q, [T...], @f>` a send right to it, wired to its subscriber @f; `mach.port_allocate`, `make_send`
     (which binds what the subscriber is handed), `msg_send`, `flush`, `msg_receive` and `msgcount`.  A task is a
     function and its port name space its arguments: a right is an SSA value, made by those two ops or handed down,
     never stored and never returned, so what a task can send to is what its caller gave it, and the verifier says so
     before anything runs.  After the lowering a right is pointers and one address space holds every task: the
     protection is the verified IR, not hardware.
   - A full port fires (18 December; it refused the send with MACH_SEND_TIMED_OUT).  What happens at a port is
     TrikeShed's synapse (cursor/SynapseRing.kt), not Mach's queue: a send to a full port first fires it, and goes on;
     `mach.flush` fires a port that holds rows, which is how a port's allocator ends a turn.  A fire is SynapseRing's
     flush: the port's rows are taken out into a slab and the port is empty before its subscriber runs over the slab,
     with what it was bound.  So the room is a threshold, the wiring is the schedule, nothing is refused and nothing
     asks for a message.  A fire is a call, so the wiring is a tree of calls: one that would fire a subscriber from
     inside its own fire is refused.
   - A send right with no subscriber only appends, and a full port then lets its oldest row go, as a ring's append
     does.  That is a journal: the newest rows of what passed, and `mach.seqno` (mps_seqno; `trikeshed.drained`, the
     ring's head) for how many went by, which is all that is kept of them.  It is also how a path that feeds back
     crosses a turn: the holder sends, and the port's allocator fires the port later through a wired right of its
     own.  test/mlir/mach-feedback.mlir is a loop of two seats in which a row is fed back to a port from inside that
     port's own fire, and is there for the next turn because the fire emptied the port first.
   - A port is a channel, not a mailbox (18 December): its type says the one kind of row it carries, so a message has no
     msgh_id, no receiver looks at a cell to decide what it was asked, and the k-th answer on the port made for answers
     is the answer to the k-th question.  The rights are wired where the ports are allocated, before anything runs.
   - A task is a function inside the function that allocated its ports, and that one inside its own caller: kernels
     nested by call, each holding only what it was handed.  That is onegood1's cellular rule (a ring 1 is a ring 0 with a
     parent; onegood1/CELLULAR_KERNEL.md) and the unit here, in place of a process with an image and an address space.
   - `mach-to-trikeshed` (lib/Dialect/MachToTrikeShed.cpp): a port is a ring (`!trikeshed.lane<ring q, ...>`, below),
     and a send right is that ring and then what its subscriber is bound, side by side: a function that takes a right
     takes those cells, and a call that hands one hands them.  A send is the size, the fire where the ring is full and
     the append; a receive is a column and a row.  The fire is a function of its own for each subscriber (`@f.fire`):
     the port's rows appended to a slab in its frame, the port drained to nowhere, the subscriber called over the slab.
     A port lives in its allocator's frame, as a lane does, and is gone when that function returns.  A right crosses a
     call as its rings' buffers, so a call that hands a deeply wired right is a wide one.  The buffers are of fixed
     shape, so utils/mach and the test lower functions with MLIR's bare pointer convention: a pointer a buffer, not a
     descriptor of five words (13,616 bytes of image without it, 11,584 with).  One pointer to a right's cells would
     be smaller still.
   - The ring is trikeshed's (include/Composite/TrikeShedCore.td, "The ring"; lib/Composite/CursorLowering.cpp): a lane
     kept as collections/RingSeries.kt keeps a MutableSeries, room for a power of two of rows, a head and a count, all
     in its maker's frame.  Its fill and its drain go round: append, size, at (the oldest first), take, a drain to
     nowhere that gives how many rows went, and `trikeshed.drained`, every row it has let go.  An append to a full
     ring displaces the oldest, as RingSeries's does.  test/mlir/lane-ring.mlir runs it across the end of its rows,
     and lane-ring-invalid.mlir is what it refuses (six cases).
   - Run and booted: test/mlir/mach.mlir is a kernel of three ports and their subscribers (a clock whose every tick
     is a lookup; a keyed store found by `trikeshed.bisect` over keys in key order; the seat that appends each answer
     to the round's cells), a journal port that each of them writes to when it runs, and the function that wires them
     and takes six turns.  The fifth tick's lookup fires the store; at the flush the store's first answer fires the
     answers from inside the store's fire; ten records pass through the journal's room for four.  Lowered and
     executed by mlir-runner: the 30 cells of a round, twice, every key answered in the order it was asked.  utils/mach
     builds the same module for a machine with that machine's start.S, machine.mlir and kernel.ld and the shared
     runtime.mlir, and llvm-objcopy takes the words out of the link: a flat image.  `make -C utils/mach check` boots it
     on QEMU's virt machine and compares the serial line with the hosted run: the same two lines.  `mlnix build
     utils/mach` (default.nix: sixteen derivations, each one tool, no shell) makes the same image as a store path,
     byte for byte.  test/mlir/mach-invalid.mlir is what the dialect refuses (fourteen cases).
   - Two machines boot it, aarch64 and riscv64 (`ARCH=`, `--argstr arch`), from one kernel module and one runtime.mlir
     (await, tick, malloc, free).  What a machine brings is two files: machine.mlir, its devices in SSA (`putchar`,
     `machine_start`, `irq`), and start.S, its first words and registers.  aarch64: 12,680 bytes, entered at EL1
     behind QEMU's loader, a PL011, GIC version 2 and the EL1 physical timer, an identity map with the MMU on.
     riscv64: 9,872 bytes, with no firmware (`-bios none`), entered in machine mode at the start of RAM, a 16550 and
     the machine timer (set by machine.mlir itself: it is two device registers), no address translation.  Each opens
     with its own boot image header, and each takes 12 timer interrupts for the two rounds and prints the hosted run's
     two lines.
   - A turn is a tick, and the booted kernel's ticks are its timer's.  The module waits for one with `await`, its one
     way in, sends it to the tick port and flushes that port.  The module's own `await` is weak, a hosted run's clock,
     which ticks whenever it is asked; the booted link takes runtime.mlir's in its place: the interrupt controller
     (GIC version 2) and the EL1 physical timer turned on at the first call, and then the machine asleep (`wfi`) until
     `irq` has counted a tick.  The check and the sleep are made with interrupts masked, so a tick between them is not
     slept through.  An interrupt touches nothing of the kernel's: start.S's entry keeps the registers a call may
     change, `irq` counts the tick and arms the timer again, and the count is all that passes into a turn.  QEMU's log
     of the booted run holds 12 interrupts, one a turn for two rounds, and the PSCI call that turns the machine off.
     Which ports a turn flushes is its author's choice: here the tick port every turn, and the store and answer ports
     once, at the end, so that they fire when full.
   - The console is a port (room for 64 bytes) with its subscriber, allocated by `@main`, so it outlives the rounds:
     a ring whose fill and drain go round more than once.  `@show` sends it the cells as a JSON array (a Confix text),
     a byte a message, and `putchar` under its subscriber is the module's one way out.
   - The bootable is SSA but for start.S (18 December; it had a C runtime): the image's first words, the interrupt
     entry and the machine's registers are assembly, and runtime.mlir is the rest (`putchar` on the PL011, `await` and
     `irq`, and the `malloc` and `free` a lane's later pages would ask for).  Every buffer of the module is a lane or
     a ring in a frame.  No fill leaves its first page: booted with a malloc that writes to the serial line whenever
     it is called, the line is unchanged.
   - What boots is no executable format, after VSTa (Valencia's Simple Tasker, 1.6.8).  Its kernel opens `_start: jmp
     1f` over Multiboot's words for where the text starts, the data ends, the program ends and where to enter
     (os/mach/locore.s), so a loader reads no a.out; its `exec` takes a port to the file and rows of address, offset,
     length and flags (sys/exec.h), filled from the a.out header by the C library; its boot servers are images beside
     the kernel that machine-dependent code alone turns into rows (sys/boot.h, os/mach/init.c).  Here the image opens
     with a branch over aarch64's boot image header (text offset 0, the image's size through the BSS and the stack,
     the magic), start.S is the one file that knows a loader's words, and the ELF is ld.lld's output and
     llvm-objcopy's input: nothing loads it.  QEMU reads the header: it puts the image at 0x40200000, and at
     0x40080000 once the magic is gone.
   - Mutants caught: a fired port that is not drained; a full port that does not fire; a port drained after its
     subscriber ran, not before (mach-feedback.mlir: the row fed back is lost); a start that does not clear the BSS,
     booted over memory that is not zero (other cells on the serial line; QEMU's own RAM starts zeroed and hides it).
   - Not sought: a task as a process (an image of its own beside the kernel, an exec, an address space each).  The unit
     is the nested kernel above, so VSTa's boot list and its exec are read, not copied.
   - Not done: an interrupt that appends to a port of its own (the timer's is only counted), and the serial line's
     input as one; a right handed across a call as one pointer to its cells; a ring's rows drained into cells; send-once rights,
     port sets, rights carried in a message, out-of-line memory; a page source with a life of its own (runtime.mlir's
     malloc is one arena under every task, cut and never given back); a block device (virtio or any other) and a
     filesystem server over it; a header for a loader that is neither aarch64's nor riscv's (Multiboot, UEFI's
     PE/COFF); an x86-64 start; riscv64 under firmware (supervisor mode behind OpenSBI); more than one core.

11. son: the graph, and the idioms by which it arrives at trikeshed.
   - The graph (include/NixDialect/Son.td, lib/Dialect/SonGraph.cpp) is Cliff Click's as the SeaOfNodes/Simple compiler
     builds it: a `son.fun` holds one graph region, control is a value (`son.start`, an `son.if`'s two projections,
     `son.region`, `son.loop`, `son.xctrl` where no path reaches), `son.phi` stands on a region or a loop, and data
     nodes are arith's.  The peepholes are the ops' canonicalizers, and `son-schedule` is global code motion into
     `func` and `cf`.  It is separate from the demand schedule (pool, body, defer) of step 2.
   - An idiom is a peephole that says a subgraph in TrikeShed's algebra, after which its control is gone (18 December).
     The first: a loop that counts from 0 by 1 while it is below a bound, and carries one value round, is
     `trikeshed.fold` over the range `n j { k -> k }`.  The counter's type and the series' index are coerced into each
     other; the nodes that make the carried value's next are cloned as the combiner, and read what does not vary with
     the loop where it stands; a signed bound below 0 is a range of none.  The loop's branch then never comes round,
     and the peepholes that were there take the loop away.
   - The second is trikeshed's own, a law of `trikeshed.fold` (include/Composite/TrikeShed.td) as its canonicalizer: a
     fold of a range that reads its counter only to index one series, over the whole of that series, is the fold of
     the series.  The two compose: a graph loop over the indices of a series, reading it at each, leaves the graph as
     `trikeshed.fold %xs` with no index in it (PRELOAD.md's recipe for `(0 until n).map { xs[it] }`, done by the
     compiler).
   - What reaches the schedule is then trikeshed's ops, so `son-schedule` places a pure data node that holds regions,
     with what its regions read from the graph, and `trikeshed-lower-cursors` reads a series where a fold of it is
     (lib/Composite/CursorLowering.cpp, fuseSeriesReads): one loop, no buffer between them.
   - Run: test/mlir/son-fold.mlir.  The squares below 10, each times 3, summed, is 855 from a graph that holds no loop
     after `--canonicalize`; a bound that is a parameter, an unsigned bound, and a loop that counts by 2 and stays a
     loop; and the squares below 5 summed over a series, 30, from a graph that holds neither a loop nor an index.
     lang 488/488 on both schedules after the changes to the lowering and to fold.
   - `son.graph @fun` (Son.td) projects the graph as TrikeShed's cursor and edge series: `nodes` is
     `!trikeshed.cursor<"SonNode", [i32, i32, i32]>` (TrikeShed.td's `SonNodeCol`: kind, inputs, users) and
     `from`, `to` are `!trikeshed.series<i32>` of node row indices.  The kinds are Son.td's `NodeKind` (start 0,
     xctrl 1, if 2, region 3, loop 4, phi 5, return 6, data 7).  It lowers in `trikeshed-lower-cursors` through
     CursorLoweringInterface (`SonDialect.cpp`) to private constant columns, so the stable trikeshed ops project it:
     `trikeshed.column` reads a column, `trikeshed.adjacency` each node's successors, `trikeshed.closure` its
     ancestors.  Run: test/mlir/son-graph.mlir prints the three columns and the adjacency ends; `son-invalid.mlir`
     holds the refusals (a graph of no `son.fun`, a cursor of another schema).
   - Not done: a loop that carries more than one value, or none; a counter that does not start at 0 or step by 1; a
     loop that reads memory (the graph has no memory edges: its data nodes are pure); a loop that appends (a lane's
     fill); a region's phi as an Either or a select; the same idioms over `scf` and `cf` that did not come through the
     graph; the front ends that would write the graph (kir and nix lower past it today).

12. uring and mvs: what is given back once.  (G0 of TrikeShed's docs/oasis.)
   - `uring` and `mvs` (include/NixDialect/UringLease.td, lib/Dialect/UringLeaseDialect.cpp) are linear values.
     `!uring.lease<ring q, T...>` is the one claim on the rows a ring holds: `uring.acquire`, `uring.window` (a read-only
     series a column) and `uring.release`, which lets them go and says how many.  `!mvs.borrow<T>` is an integer or a
     float lent to be changed: `mvs.borrow`, `read`, `write`, and `mvs.end`, which gives back what the loan made of it,
     for an SSA value does not change.
   - The law is an op trait, MustConsumeOnce (include/NixDialect/LinearTraits.h), checked before anything runs: consumed
     exactly once, in the block that made it, and nothing after that reads it or what a view of it gave, through however
     many slices and branches that went.  Between a lease and its release the ring is only read, by whatever column of it
     it is named: an append would displace a leased row, or be let go unread by the release.
   - `linear-to-trikeshed` lowers both whole.  An `at` of a window is an `at` of the ring, so a seat that reads its rows
     by index allocates nothing; what takes the window whole (a fold, a call) takes a series of its rows, filled once.
     A release is the ring's drain to nowhere.  A borrow is a ring with room for one row: a write is an append, which
     displaces the value before it.
   - Run: test/mlir/uring-lease.mlir (a ring leased four times, once across the end of its rows and once empty, and loans
     in a loop, written by a loop and two at once).  What they refuse is in uring-lease-invalid.mlir (nineteen cases).
   - Not done: a ring that a caller hands over under two names is two rings to the lease's law.
   - Taken out on 26 December 2026: `deontic`, which came in with these two (ce22cc7) and which nothing lowered.  Its cap,
     with_layer, outcome and credit were second names for CCEK's Element, withContext, completion and channel send
     (TrikeShed's PRELOAD.md).  The kernel takes those from the Kotlin as it is written, by way of kir (step 7); the
     lifetime they name is `life` (step 13).

13. life: lifetimes as IR.  (docs/LIFE.md.)
   - `life` (include/NixDialect/Life.td, lib/Dialect/LifeDialect.cpp, its own library MLIRLife, registered by mlnix-opt
     and not by the evaluator) is TrikeShed's lifecycle contract as IR: an element opened by its key (`life.key`,
     `life.opened`, `life.open`), the channels it admits through (`life.channel`, `life.send` answering i1, `life.close`,
     `life.for_each`), the jobs and resources its supervisors own (`life.supervise`, `life.launch`, `life.submit ... lent`,
     `life.join`, `life.acquire`, `life.before`, `life.fail`), and `life.drain`.  No state is named: an element exists
     only opened, and admission is the send.
   - The types: `!life.element<@K>`, `!life.chan<T>`, `!life.job<T>`, `!life.owned<T>`.  The op verifiers check the
     laws one op and its block decide (L1-L7 and L9 of docs/LIFE.md).
   - Run: test/mlir/life.mlir (mini-luci's server in the dialect); inputs/life-laws.mlir breaks each local law once.
   - Not built: `life-verify` (the laws over a whole function), the lowerings (`life-to-async`, `life-to-nix`) and
     their runtime.  Nothing emits or reads these ops yet.
   - History: written 2026-11-16 (3f185dd, its own library 89096cf), merged the 17th, taken out of master the 18th
     (c1d8509) after "we dont want to bifurcate the dialects ... until we know more through SON"; restored to master
     2026-12-26.

Each step: lang 487/487 on both schedules (229 exact), mlir tests, the three workloads' answers, and the Kali difftest.


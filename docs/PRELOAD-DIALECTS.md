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
   - To the shared dialects: `--kir-to-std` (lib/Dialect/KirToStd.cpp) writes each `kir.func` it can lower whole as a
     func.func in func/cf/arith/memref/llvm, and names each that stays kir with what stopped it. What needs the module is
     in the pass: its classes, lambdas, statics and text. What Kotlin's library does is not: lowered/kir/CcekRuntime.mlir
     holds it, each function under the Kotlin names it is (`kir.names`), so a library function is added there and not in
     C++. The pass carries that file and CoroutineRuntime.mlir and links into a module what it calls of them, with
     internal linkage. That file also says, once, how every object lies in memory: a class id at 0, a class's fields from
     16, a String's length and characters, an array's elements each its own size, a box, an exception, a closure. The
     runtime is freestanding (`putchar`, `malloc`, `free`, `exit`), so it runs hosted and on bare metal.
   - Strings: a String is a CharSeries window, its length and then its characters, with a NUL after them that no reader
     counts. So a C string is a projection and no copy: `__kir_to_cstr` is the address of the characters, and null is the
     empty one (test/mlir/kir-cstr.mlir). The characters are bytes of UTF-8.
   - Calls: a member of a class of the module that more than one class has is chosen by the receiver's class id, one
     dispatcher for each choice (`__kir_dispatch_N`; `equals` and `toString` fall back to the runtime's). A lambda is a
     closure with its entry in it, which takes and answers references whatever the lambda's types are, so whoever holds
     one can call it. Kotlin's inline functions on a lambda (let, run, with, also, apply, takeIf, takeUnless, require,
     check, repeat, buildString, an array of n made by one) run it where it stands: no closure, no box. A `for` over an
     Int range or an array is a counter, with no iterator. A `tailrec` function's call of itself is a jump.
   - Jumps: a `return` out of a lambda that is a closure is a record in the frame of the function it leaves, made the
     pending exception: the finallies on its way run, no catch takes it, and that function's exit takes it back.
     `kir.return` names the function, or the lambda by its `label`; `kir.break` and `kir.continue` say how many loops are
     inside the one they are of (`depth`), which both of kir's back ends read.
   - Exceptions: the pending exception is `@__kir_exception`, looked at after every call. It carries the names of its class
     and of every class above that, which is what a catch is matched with. An array's or a String's index, a zero divisor,
     a cast, a null and a negative size throw what the JVM throws. What reaches `@main` is printed as the JVM prints it, and
     the exit status is 1. A `finally` region is lowered where the try ends and again before each jump out of it.
   - CCEK and suspension: `CoroutineContext.get`, `plus` and `minusKey` are the runtime's, a context a chain of Elements by
     Key. A suspend function that can suspend is an LLVM coroutine: its completion and its context are its last two
     arguments, its result the value or `@__kir_suspended`; `currentCoroutineContext()` is that context, so the Elements go
     across a suspension point. `suspendCoroutine` hands its block the continuation (lowered/kir/CoroutineRuntime.mlir).
     What resumes it is a `Result`: a value, or a failure, which it throws where it waited. A suspend lambda is a closure
     whose entry takes a completion and a context too, so it can be stored, passed and started. A function that has no
     suspension point, and that nothing overrides, is a plain one. Run: test/mlir/kir-suspend-value.mlir.
   - An exception class of the module is one object wherever it is held: its name, message and classes are a record its
     constructor makes. Job, launch, join, runBlocking and a bounded Channel are not lowered here: they are Kotlin, in
     TrikeShed's src/kirStd/kotlinx, over `suspendCoroutine`.
   - Statics: a class's or a file's `<clinit>` runs once, behind the guard that the first use of one of them calls. Two files'
     private declarations of one name are two (the importer names each under its file's class).
   - The kernel: a call of `await`, `machine_start`, `tick`, `ticks`, `sleep`, `irqs_off`, `irqs_on`, `putchar`,
     `serial_poll`, `serial_await`, `virtio_mmio`, `malloc`, `free` or a `nic_*` that Kotlin declares `external` is a call
     of that function: utils/mach's on QEMU, lowered/kir/HostRuntime.mlir's in a hosted run. A module can be MLIR and kir
     at once: a func.func declaration gives way to the kir function of its name (test/mlir/kir-mach.mlir, a mach port
     whose subscriber is Kotlin; kir-virtio.mlir, a virtio-net device's MAC read by Kotlin), and an `external fun` is the
     func.func of its name that the module defines (kir-external.mlir).
   - Run: test/mlir/kir-*.mlir, each a Kotlin program as TrikeShed's plugin imports it, with the JVM's output of it as what
     is expected; kir-kernel-require.mlir is TrikeShed's own KernelTaxonomy.kt. `scripts/kir-boot.sh [aarch64|riscv64]
     MODULE [irq]` boots one on QEMU's virt machine without libc and compares the serial line with the hosted run;
     `INPUT=FILE` is what the line receives, and with `CONSOLE=virtio` the line is a virtio console.
   - Measured on 28 December 2026, over 13 packages of TrikeShed as its plugin imports them (lib, kernel, ccek, f2fs, nilfs2,
     jffs2, ubifs, reiser4, cas, host, context, userspace, btrfs): 9,843 of 16,209 functions are written and compile to
     native code (23 with the pass of ce22cc7, 26 December, which got through 8 of the 13). TrikeShed's `kirStdDiff` calls the top-level ones whose
     types it knows (primitives, Strings, arrays of primitives) beside K2's own on the JVM: 186 functions, 447,000 calls,
     the same results, the same writes into the arrays given and the same exceptions, and none that differs.
   - The other end is TrikeShed's: its build imports K2's IR of a package to kir with the compiler plugin
     (src/kirPlugin), mlnix schedules it, and the kir JVM backend writes the classes; the TypeScript front end
     (src/tsKir, tsgo) imports to the same kir.
   - mlnix built with it: `-DMLNIX_SHA256=kir` is an mlnix whose SHA-256 is TrikeShed's class Sha256 in Kotlin. Its kir
     (lowered/kir/Sha256Pure.mlir) and the three functions that a HashSink calls (lowered/nixstore/Sha256Kir.mlir) are one module
     that the mlnix-opt of the same build lowers. `scripts/self-host.sh` has mlnix build itself so (utils/self, mlnix as a
     derivation), that one build it again, and that one again: the same store paths, which from the first stage on are
     Kotlin's hashes, and the same bytes at every stage. That mlnix passes the language tests, 488/488 exact. It is not
     the default: it is the portable rounds, 364 MB/s against 3,055 with the CPU's SHA-2 instructions (M-series Mac).
   - Not done. Nothing frees what the Kotlin makes: there is no collector, so an object that LLVM does not remove lives as
     long as the process (Sha256Kir.mlir gives back its own). Not lowered yet: the collections (List, Map, their
     iterators), a reference (`::f`) to a suspend function, a Float's or a Double's text, the unsigned
     types, Long and Char ranges, Regex, `resumeWith` through a virtual interface, and suspension across threads. A
     String's length and indices are its bytes', which are Kotlin's for ASCII alone.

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
     utils/mach` (default.nix: nineteen derivations, each one tool, no shell) makes the same image as a store path,
     byte for byte.  test/mlir/mach-invalid.mlir is what the dialect refuses (fourteen cases).
   - Two machines boot it, aarch64 and riscv64 (`ARCH=`, `--argstr arch`), from one kernel module and one runtime.mlir
     (await, tick, the serial line, malloc, free).  What a machine brings is two files: machine.mlir, its devices in SSA
     (the UART, `machine_start`, `irq`), and start.S, its first words and registers.  aarch64: 15,088 bytes, entered at
     EL1 behind QEMU's loader, a PL011, GIC version 2 and the virtual timer, an identity map with the MMU on.
     riscv64: 11,831 bytes, with no firmware (`-bios none`), entered in machine mode at the start of RAM, a 16550 and
     the machine timer (set by machine.mlir itself: it is two device registers), no address translation.  Each opens
     with its own boot image header, and each takes 12 timer interrupts for the two rounds and prints the hosted run's
     two lines.
   - A Mac boots aarch64's images itself.  utils/mach/darwin/hypervisor.mlir is a machine of Hypervisor.framework's, with
     one processor and its memory, and this process's terminal, for a kir module it is spliced into: the module says what
     the machine finds at an address.  TrikeShed's legion/virtio is that module, in Kotlin: a virtio console, and as much
     of GIC version 2 as machine.mlir uses.  Its legion/default.nix has mlnix build the host, the legion shell's image and a
     session typed at it (`-A legion.check` of utils/mach/assembly.nix).
   - A turn is a tick, and the booted kernel's ticks are its timer's.  The module waits for one with `await`, its one
     way in, sends it to the tick port and flushes that port.  The module's own `await` is weak, a hosted run's clock,
     which ticks whenever it is asked; the booted link takes runtime.mlir's in its place: the interrupt controller
     (GIC version 2) and the virtual timer turned on at the first call, and then the machine asleep (`wfi`) until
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
     input as one (`serial_await` sleeps until the line, a UART or a virtio console, has a byte, and `serial_poll` takes
     it from the device); a right handed across a call as one pointer to its cells; a ring's rows drained into cells;
     send-once rights, port sets, rights carried in a message, out-of-line memory; a page source with a life of its own
     (runtime.mlir's heap is one under every task, 4 MiB, collected from the stack, the registers and the image's data); a
     block device (virtio or any other) and a filesystem server over it; a header for a loader that is neither aarch64's nor riscv's (Multiboot, UEFI's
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
   - Effects are a Key's token (Son.td: `!son.token<"X.Key">`, `son.effect`): a function is handed one token per Key
     whose Element it may touch and gives it back; an `son.effect` takes the token and gives the next, so two effects on
     one Element are in order and those on two float past each other.  No op makes a token, and an op of the graph
     that has an effect and takes none is a verifier error (`func.call`, a read of a lane's size, a write).  A gate
     gives no control to an effect: the effect stands where its token is taken, on the side the gate lets through, and a
     `son.phi` of tokens chooses after it.  `son-schedule` follows the tokens along each path (a token taken twice, or
     an effect whose token reaches no return, is refused) and writes no token: the order is in the blocks.  Run:
     test/mlir/son-effect.mlir, son-effect-invalid.mlir.
   - What makes a CSE pass sound on the way there is the kir ops' own traits (Kir.td): a `kir.object` is not Pure (its
     first use runs the class initializer), `kir.while`, `kir.branch` and `kir.catch` say nothing of their regions'
     effects (a loop that only waits is not dead), and what reads state (get_field, cell_get, catch_param) is a read:
     one before a write or a call and one after stay two, and two with nothing between merge.  `kir.cell` and
     `kir.vararg` make a thing of their own each time, and `kir.string_concat` is as effectful as a call.  Run:
     test/mlir/kir-effects.mlir.
   - Not done: a loop that carries more than one value, or none; a counter that does not start at 0 or step by 1; a
     region's phi as an Either or a select; the same idioms over `scf` and `cf` that did not come through the graph;
     the front ends that would write the graph (kir and nix lower past it today); handing a kir or nix function the
     tokens of the Keys it touches (the graph's laws hold; nothing yet wires CCEK Elements to them).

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


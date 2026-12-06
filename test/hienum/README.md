# SUMO as a hierarchical enum: KIF -> Nix -> Nix lambdas -> `hienum`

A unit test that makes all of SUMO (github.com/ontologyportal/sumo, its 78 `*.kif` files) into a hierarchical enum after
[Boost.HierarchicalEnum](https://github.com/0xCopy/Boost.HierarchicalEnum) (BHE), generated in three steps written only in the
Nix language, and checks it against a small MLIR dialect defined inline for the test.

| step | file | reads | writes |
|---|---|---|---|
| 1. KIF -> Nix | `kif2nix.nix` (reader: `kif.nix`) | the KIF files | `taxonomy.nix`: every top-level ground `subclass`, `instance`, `subrelation` and `subAttribute` fact as `[ relation child parent file ]` |
| 2. Nix -> lambdas | `nix2lambdas.nix` (lambdas: `hienum.nix`) | `taxonomy.nix` | `enum.nix`: `hienum.nix`'s lambdas spliced in as source and applied to the enum's tables, ascendants precomputed |
| 3. lambdas -> MLIR | `lambdas2mlir.nix` | `enum.nix` | `enum.mlir`: a `hienum.enum` of every enumerator, and one function per query with the lambdas' answer as its CHECK lines |

`hienum-opt.cpp` is the dialect, in one file with no TableGen: `hienum.enum` (a symbol table of enumerators), `hienum.value`
(an ordinal and its parents; parents must have lower ordinals, so the hierarchy is a DAG), `hienum.ordinal`, and BHE's queries
(`is_child_of`, `is_descendant_of`, `first_common_ascendant_of`, ... and counts over the enum).  `--hienum-evaluate` computes
the closure again in C++ from the parents alone and folds every query; FileCheck compares the result with the Nix answers.
`unit.nix` asserts BHE's README example, the fixture `test/kif/taxonomy-a.kif` and SUMO facts read independently of these
steps.

    test/hienum/run.sh OUT [SUMO_DIR]          # NIX=nix to evaluate with Nix instead of mlnix
    SUMO_DIR=~/src/sumo scripts/run-mlir-tests.py hienum

SUMO at 8ea895d (4 December 2026): 249,597 forms, 53,638 facts, 50,158 enumerators, 53,155 parent links, 480,145 ascendant
links, two roots (Entity, BacterialAgent), no cycle.  DAG note: where BHE's tree has one nearest common ascendant, a DAG can have
several; `firstCommonAscendantOf` takes the one with the highest ordinal, which no other common ascendant descends from.

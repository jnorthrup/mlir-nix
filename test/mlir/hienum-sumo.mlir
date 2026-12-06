// The SUMO hierarchical-enum unit test (test/hienum/README.md): KIF -> Nix -> Nix lambdas -> the inline `hienum` dialect.
// run.sh runs the three generation steps with mlnix, folds the generated module with hienum-opt and FileChecks it against the
// answers the Nix lambdas wrote into it, then asserts BHE's queries in Nix (unit.nix).  The first RUN line is the fixture
// (test/kif/taxonomy-a.kif); the second is all 78 files of SUMO, when SUMO_DIR names a checkout of
// github.com/ontologyportal/sumo.
//
// RUN: o=$(mktemp -d); test/hienum/run.sh $o | FileCheck %s --check-prefix=FIXTURE; rm -rf $o
// RUN: [sumo] o=$(mktemp -d); test/hienum/run.sh $o $SUMO_DIR | FileCheck %s --check-prefix=SUMO; rm -rf $o

// FIXTURE: hienum fixture: 14 enumerators, 69 queries. FileCheck passed
// FIXTURE: {"failed":[],"fixture":true,"passed":18,"sumo":false}

// SUMO: hienum fixture: 14 enumerators, 69 queries. FileCheck passed
// SUMO: hienum sumo: 50158 enumerators, 22827 queries. FileCheck passed
// SUMO: {"failed":[],"fixture":true,"passed":31,"sumo":true}

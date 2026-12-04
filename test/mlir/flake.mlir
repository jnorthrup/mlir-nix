// builtins.getFlake, builtins.fetchTree and <nix/installable.nix> (lib/Corepkgs): path flakes, a lock file's graph
// with `follows`, `dir`, non-flake inputs and the installables of `nix build REF#ATTR`.  The fixtures are copied
// to a scratch directory, where @DIR@ in them names that directory; nothing here uses the network.
//
// RUN: d=$(mktemp -d); cp -R %S/inputs/flake $d/f; find $d/f -type f | while read f; do sed -i.bak "s|@DIR@|$d/f|g" $f; done; env -u NIX_REMOTE MLNIX_STORE_ROOT=$d/root mlnix eval --read-write-mode -E 'let f = builtins.getFlake "path:'$d'/f/top"; in [ f.answer f.rawText f.inputNames f.type ]' | FileCheck %s --check-prefix=UNLOCKED
// UNLOCKED: [ 42 "raw\n" [ "dep" "raw" ] "flake" ]
//
// RUN: d=$(mktemp -d); cp -R %S/inputs/flake $d/f; find $d/f -type f | while read f; do sed -i.bak "s|@DIR@|$d/f|g" $f; done; env -u NIX_REMOTE MLNIX_STORE_ROOT=$d/root mlnix eval --read-write-mode -E '(builtins.getFlake "path:'$d'/f/locked").viaInner' | FileCheck %s --check-prefix=LOCKED
// LOCKED: "dep"
//
// RUN: d=$(mktemp -d); cp -R %S/inputs/flake $d/f; env -u NIX_REMOTE MLNIX_STORE_ROOT=$d/root mlnix eval --read-write-mode -E '(builtins.getFlake "path:'$d'/f/mono?dir=sub").where' | FileCheck %s --check-prefix=DIR
// DIR: "sub"
//
// RUN: d=$(mktemp -d); cp -R %S/inputs/flake $d/f; env -u NIX_REMOTE MLNIX_STORE_ROOT=$d/root mlnix eval --read-write-mode -E 'let i = a: (import <nix/installable.nix>) ({ ref = "path:'$d'/f/pk"; } // a); in map (a: (i a).name) [ { } { attr = "tool"; } { attr = "legacy"; } { attr = "legacy.sub.deep"; } ]' | FileCheck %s --check-prefix=INSTALLABLE
// INSTALLABLE: [ "dflt-1" "tool-2" "legacy-3" "deep-4" ]
//
// The `nix` command is lib/Corepkgs/cli.nix: mlnix run under the name nix evaluates an installable.
// RUN: d=$(mktemp -d); cp -R %S/inputs/flake $d/f; ln -s $(command -v mlnix) $d/nix; env -u NIX_REMOTE MLNIX_STORE_ROOT=$d/root $d/nix eval --raw 'path:'$d'/f/pk#legacy.sub.deep.name' | FileCheck %s --check-prefix=NIX
// NIX: deep-4
//
// RUN: d=$(mktemp -d); ln -s $(command -v mlnix) $d/nix; env -u NIX_REMOTE MLNIX_STORE_ROOT=$d/root $d/nix --version | FileCheck %s --check-prefix=NIXVERSION
// NIXVERSION: nix (mlnix)
//
// A directory without flake.nix is searched up from (Nix's notice on stderr), and an installable's ^OUTPUTS names
// outputs the derivation must have (Nix's words when it lacks one) -- no build: both are settled before it.
// RUN: d=$(cd $(mktemp -d) && pwd -P); cp -R %S/inputs/flake $d/f; mkdir -p $d/f/pk/sub; ln -s $(command -v mlnix) $d/nix; cd $d/f/pk/sub && env -u NIX_REMOTE MLNIX_STORE_ROOT=$d/root $d/nix eval --raw '.#tool.name' 2>&1 | sed "s|$d|D|g" | FileCheck %s --check-prefix=SEARCHUP
// SEARCHUP: path "D/f/pk/sub" does not contain a 'flake.nix', searching up
// SEARCHUP-NEXT: tool-2
// RUN: d=$(mktemp -d); mkdir -p $d/m; printf '{ outputs = { self }: { packages.${builtins.currentSystem}.default = derivation { name = "m"; system = "x"; builder = "/b"; outputs = [ "out" "doc" ]; }; }; }\n' > $d/m/flake.nix; ln -s $(command -v mlnix) $d/nix; (env -u NIX_REMOTE MLNIX_STORE_ROOT=$d/root $d/nix shell "path:$d/m^nope" -c true 2>&1; echo "status $?") | FileCheck %s --check-prefix=OUTPUTS
// OUTPUTS: error: derivation '{{.*}}-m.drv' does not have wanted outputs 'nope'
// OUTPUTS-NEXT: status 1
//
// import of a store derivation: its value as Nix's derivationToValue makes it (the first output in name order, every
// output an attribute, drvPath with the derivation's deep context, each outPath with its output's).
// RUN: d=$(mktemp -d); env -u NIX_REMOTE MLNIX_STORE_ROOT=$d/root mlnix instantiate -E 'derivation { name = "two-1.0"; system = "x"; builder = "/b"; outputs = [ "out" "doc" ]; }' > $d/drv; env -u NIX_REMOTE MLNIX_STORE_ROOT=$d/root mlnix eval --json -E "let d = import $(cat $d/drv); in { n = d.name; o = d.outputName; all = map (x: x.outputName) d.all; names = builtins.attrNames d; dc = builtins.attrValues (builtins.getContext d.drvPath); oc = builtins.attrValues (builtins.getContext d.out.outPath); }" | FileCheck %s --check-prefix=IMPORTDRV
// IMPORTDRV: {"all":["doc","out"],"dc":[{"allOutputs":true}],"n":"two-1.0","names":["all","doc","drvPath","name","out","outPath","outputName","type"],"o":"doc","oc":[{"outputs":["out"]}]}

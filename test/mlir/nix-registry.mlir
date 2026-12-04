// nix registry (lib/Corepkgs/cli.nix, as Nix 2.35.4's) and an indirect flake reference resolved through the user
// registry (lib/Corepkgs/flake.nix): add (a target's dir kept), list, resolve, remove, the file as Nix writes it.
//
// RUN: d=$(cd $(mktemp -d) && pwd -P); mkdir -p $d/fl/sub $d/c; echo '{ outputs = { self }: { where = "sub"; }; }' > $d/fl/sub/flake.nix; ln -s $(command -v mlnix) $d/nix; (export HOME=$d XDG_CONFIG_HOME=$d/c MLNIX_STORE_ROOT=$d/root; unset NIX_REMOTE; $d/nix registry add mine "path:$d/fl?dir=sub"; $d/nix registry list; $d/nix registry resolve mine; $d/nix eval --raw mine#where; echo; $d/nix registry remove mine; cat $d/c/nix/registry.json; echo; $d/nix registry resolve mine 2>&1; echo "status $?") | sed "s|$d|D|g" | FileCheck %s
// CHECK: user   flake:mine path:D/fl?dir=sub
// CHECK-NEXT: path:D/fl?dir=sub
// CHECK-NEXT: sub
// CHECK-NEXT: {
// CHECK-NEXT:   "flakes": null,
// CHECK-NEXT:   "version": 2
// CHECK-NEXT: }
// CHECK-NEXT: error: cannot find flake 'flake:mine' in the flake registries
// CHECK-NEXT: status 1

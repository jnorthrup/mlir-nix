// nix flake init / check (lib/Corepkgs/cli.nix, as Nix 2.35.4's): a template copied with its welcomeText rendered,
// an existing different file refused (a conflict), and check's lines and Nix's trace frames for a non-derivation.
//
// RUN: d=$(cd $(mktemp -d) && pwd -P); export MLNIX_STORE_ROOT=$d/root; unset NIX_REMOTE; ln -s $(command -v mlnix) $d/nix; mkdir -p $d/tpl/simple $d/bad $d/n1 $d/n2; printf 'hello\n' > $d/tpl/simple/README; printf '{ outputs = { self }: { templates.default = { path = ./simple; description = "s"; welcomeText = "# Welcome\\nto *the* template"; }; }; }\n' > $d/tpl/flake.nix; printf '{\n  outputs = { self }: { packages.${builtins.currentSystem}.default = 42; lib = 1; };\n}\n' > $d/bad/flake.nix; echo keep > $d/n2/README; cd $d && ((cd n1 && $d/nix flake init -t path:../tpl 2>&1; cat README); (cd n2 && $d/nix flake init -t path:../tpl 2>&1; echo "status $?"); $d/nix flake check --impure path:./bad --no-build 2>&1; echo "status $?") | sed -e "s|$d|D|g" -e "s|/nix/store/[a-z0-9]*-source|SRC|g" -e "s|$(mlnix eval --raw --expr builtins.currentSystem)|SYS|g" | FileCheck %s
// CHECK: wrote: "D/n1/README"
// CHECK-EMPTY:
// CHECK-EMPTY:
// CHECK-NEXT: Welcome
// CHECK-EMPTY:
// CHECK-NEXT: to the template
// CHECK-EMPTY:
// CHECK-NEXT: hello
// CHECK-NEXT: refusing to overwrite existing file "D/n2/README"
// CHECK-NEXT:  please merge it manually with 'D/root{{.*}}SRC/simple/README'
// CHECK: error: encountered 1 conflicts - see above
// CHECK-NEXT: status 1
// CHECK-NEXT: evaluating flake...
// CHECK-NEXT: checking flake output 'packages'...
// CHECK-NEXT: checking derivation packages.SYS.default...
// CHECK-NEXT: error:
// CHECK-NEXT:        … while checking flake output 'packages'
// CHECK-NEXT:          at D/root{{.*}}SRC/flake.nix:2:25:
// CHECK-NEXT:             1| {
// CHECK-NEXT:             2|   outputs = { self }: { packages.${builtins.currentSystem}.default = 42; lib = 1; };
// CHECK-NEXT:              |                         ^
// CHECK-NEXT:             3| }
// CHECK-EMPTY:
// CHECK-NEXT:        … while checking the derivation 'packages.SYS.default'
// CHECK:        error: flake attribute 'packages.SYS.default' is not a derivation
// CHECK-NEXT: status 1

// nix edit (lib/Corepkgs/cli.nix, as Nix 2.35.4's): a package's meta.position opened in $EDITOR, with +LINE for an
// editor whose name has vim in it; a position outside the store refused in pure evaluation; Nix's errors.
//
// RUN: d=$(cd $(mktemp -d) && pwd -P); mkdir -p $d/bin; echo 'for a; do echo "arg: $a"; done' > $d/bin/vimlike; chmod 755 $d/bin/vimlike; echo "{ p = { meta.position = \"$d/p.nix:4\"; }; q = { }; r = { meta.position = \"/x/y.nix\"; }; }" > $d/p.nix; ln -s $(command -v mlnix) $d/bin/nix; cd $d && (PATH=$d/bin:$PATH EDITOR=vimlike nix edit -f ./p.nix p; PATH=$d/bin:$PATH EDITOR= nix edit -f ./p.nix p 2>&1 | head -1; PATH=$d/bin:$PATH nix edit -f ./p.nix q 2>&1; PATH=$d/bin:$PATH nix edit -f ./p.nix r 2>&1; PATH=$d/bin:$PATH EDITOR=false nix edit -f ./p.nix p 2>&1; PATH=$d/bin:$PATH nix edit --expr '{ p = { meta.position = "/x/y.nix:3"; }; }' p 2>&1; echo "status $?") | sed "s|$d|D|g" | FileCheck %s
// CHECK: arg: +4
// CHECK-NEXT: arg: D/p.nix
// CHECK-NEXT: { p = { meta.position = "D/p.nix:4"; }; q = { }; r = { meta.position = "/x/y.nix"; }; }
// CHECK-NEXT: error: cannot find position information for 'q
// CHECK-NEXT: error: cannot parse 'meta.position' attribute '/x/y.nix'
// CHECK-NEXT: error: program "false" failed with exit code 1
// CHECK-NEXT: error: access to absolute path '/x/y.nix' is forbidden in pure evaluation mode (use '--impure' to override)
// CHECK-NEXT: status 1

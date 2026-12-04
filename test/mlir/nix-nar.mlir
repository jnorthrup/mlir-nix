// nix nar (lib/Corepkgs/cli.nix, as Nix 2.35.4's): pack a tree, then read it back with ls (the JSON listing's narOffset:
// where a file's contents start in the NAR, from the format's sizes) and cat.  No store is used.
//
// RUN: d=$(mktemp -d); mkdir -p $d/t/a; printf x > $d/t/a/f; ln -s ../f $d/t/a/l; ln -s $(command -v mlnix) $d/nix; $d/nix nar pack $d/t > $d/t.nar; $d/nix nar ls --json -R $d/t.nar / | FileCheck %s --check-prefix=JSON
// JSON: {"entries":{"a":{"entries":{"f":{"executable":false,"narOffset":368,"size":1,"type":"regular"},"l":{"target":"../f","type":"symlink"}},"type":"directory"}},"type":"directory"}
//
// RUN: d=$(mktemp -d); mkdir -p $d/t/a; printf x > $d/t/a/f; ln -s ../f $d/t/a/l; ln -s $(command -v mlnix) $d/nix; $d/nix nar pack $d/t > $d/t.nar; ($d/nix nar ls -dR $d/t.nar a; $d/nix nar cat $d/t.nar /a/f; echo; $d/nix nar cat $d/t.nar a/l 2>&1; echo "status $?") | FileCheck %s --check-prefix=TEXT
// TEXT: .
// TEXT-NEXT: ./f
// TEXT-NEXT: ./l
// TEXT-NEXT: x
// TEXT-NEXT: error: NAR does not contain regular file '/a/l'
// TEXT-NEXT: status 1

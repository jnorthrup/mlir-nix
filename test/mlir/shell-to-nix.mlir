// shell-to-nix lowers a plan to the nix expression NixStd writes as text: a word is a Nix value,
// shell.run is an application of shell.run to the record { argv = [...]; }, and the joins are
// applications of shell.pipe/and/or/seq.
// RUN: mlnix-opt --shell-to-nix %s | FileCheck %s

// CHECK-NOT: shell.
// CHECK: %[[E1:[0-9]+]] = nix.str "echo"
// CHECK: %[[E2:[0-9]+]] = nix.str "hi"
// CHECK: %[[PL:[0-9]+]] = nix.list[%[[E1]] : !nix_string, %[[E2]] : !nix_string]
// CHECK: %[[CC:[0-9]+]] = nix.builtin "shell.concat"
// CHECK: %[[CW:[0-9]+]] = nix.apply %[[CC]](%[[PL]] : !nix_list)
// CHECK: %[[L:[0-9]+]] = nix.list[%[[CW]]]
// CHECK: %[[A:[0-9]+]] = nix.attrs ["argv"](%[[L]] : !nix_list)
// CHECK: %[[RUN:[0-9]+]] = nix.builtin "shell.run"
// CHECK: %[[P0:[0-9]+]] = nix.apply %[[RUN]](%[[A]] : !nix_attrs)
// CHECK: %[[EV:[0-9]+]] = nix.builtin "shell.eval"
// CHECK: %[[DT:[0-9]+]] = nix.str "date"
// CHECK: %[[P1:[0-9]+]] = nix.apply %[[EV]](%[[DT]] : !nix_string)
// CHECK: %[[VR:[0-9]+]] = nix.builtin "shell.var"
// CHECK: %[[HM:[0-9]+]] = nix.str "HOME"
// CHECK: %[[P2:[0-9]+]] = nix.apply %[[VR]](%[[HM]] : !nix_string)
// CHECK: %[[PF:[0-9]+]] = nix.builtin "shell.pipe"
// CHECK: %[[P3:[0-9]+]] = nix.apply %[[PF]](%[[P0]], %[[P0]])
// CHECK: %[[NP:[0-9]+]] = nix.builtin "shell.noop"
// CHECK: %[[SQ:[0-9]+]] = nix.builtin "shell.seq"
// CHECK: %[[P4:[0-9]+]] = nix.apply %[[SQ]](%[[P3]], %[[NP]])
// CHECK: %[[PR:[0-9]+]] = nix.builtin "shell.print"
// CHECK: nix.apply %[[PR]](%[[P4]])
// CHECK: %[[OUT:[0-9]+]] = nix.str "out"
// CHECK: %[[RD:[0-9]+]] = nix.builtin "shell.redirect"
// CHECK: %[[P5:[0-9]+]] = nix.apply %[[RD]](%[[P4]], %[[OUT]] : !nix_string, %[[E1]] : !nix_string)
// CHECK: %[[PR2:[0-9]+]] = nix.builtin "shell.print"
// CHECK: nix.apply %[[PR2]](%[[P5]])

%a = shell.lit "echo" : !shell.word
%b = shell.lit "hi" : !shell.word
%c = shell.concat %a, %b : !shell.word
%r = shell.run %c : !shell.plan
%e = shell.eval "date" : !shell.word
%v = shell.var "HOME" : !shell.word
%p = shell.pipe %r, %r : !shell.plan
%n = shell.noop : !shell.plan
%s = shell.seq %p, %n : !shell.plan
shell.print %s
%d = shell.redirect %s 1 "out" %a : !shell.plan

// The same module as Nix text, which mlnix reads with the shell prims bound:
// RUN: mlnix-opt --shell-to-nix %s | mlnix-translate --mlir-to-nix | FileCheck %s --check-prefix=TEXT
// TEXT: let
// TEXT: v2 = [ v0 v1 ];
// TEXT: v4 = (v3 v2);
// TEXT: v6 = { argv = v5; };
// TEXT: v8 = (v7 v6);
// TEXT: v16 = (v15 v8 v8);
// TEXT: v19 = (v18 v16 v17);
// TEXT: v24 = (v23 v19 v22 v0);
// TEXT: in v26
shell.print %d

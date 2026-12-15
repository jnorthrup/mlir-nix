// The shell dialect is the plan a bash line becomes before anything runs
// (include/NixDialect/Shell.td): a word as a value, a command as its run, and the operators that
// join plans. This test gates it being registered, parsed, printed and verified, and the plan and
// word types with it.
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s
// RUN: mlnix-opt --help | FileCheck %s --check-prefix=HELP

// HELP: shell

// CHECK-LABEL: shell.lit
// CHECK-SAME: "echo"
// CHECK-SAME: !shell.word
%lit = shell.lit "echo" : !shell.word

// CHECK-LABEL: shell.var
// CHECK-SAME: "x"
%var = shell.var "x" : !shell.word

// CHECK-LABEL: shell.eval
// CHECK-SAME: "date"
%e = shell.eval "date" : !shell.word

// CHECK-LABEL: shell.concat
// CHECK-SAME: !shell.word
%w = shell.concat %lit, %var, %e : !shell.word

// CHECK-LABEL: shell.run
// CHECK-SAME: !shell.plan
%a = shell.run %w, %lit : !shell.plan

// CHECK-LABEL: shell.pipe
// CHECK-SAME: !shell.plan
%b = shell.pipe %a, %a : !shell.plan

// CHECK-LABEL: shell.and
%d = shell.and %b, %a : !shell.plan

// CHECK-LABEL: shell.or
%f = shell.or %d, %b : !shell.plan

// CHECK-LABEL: shell.seq
%g = shell.seq %f, %d : !shell.plan

// CHECK-LABEL: shell.noop
%i = shell.noop : !shell.plan

// CHECK-LABEL: shell.print
shell.print %g

// CHECK-LABEL: shell.redirect
// CHECK-SAME: 1 "out"
%rd = shell.redirect %g 1 "out" %lit : !shell.plan

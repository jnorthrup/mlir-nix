// The shell dialect's canonicalization: the empty plan is the identity of pipe and seq, so a
// join of it and a plan folds to that plan (include/NixDialect/Shell.td). shell.print keeps the
// plan alive, since a plan with no user is dead.
// RUN: mlnix-opt --canonicalize %s | FileCheck %s

// CHECK: %[[W:.*]] = shell.lit "echo" : !shell.word
// CHECK: %[[RUN:.*]] = shell.run %[[W]] : !shell.plan
// CHECK-NOT: shell.noop
// CHECK-NOT: shell.pipe
// CHECK-NOT: shell.seq
// CHECK: shell.print %[[RUN]]
// CHECK: shell.print %[[RUN]]
%w = shell.lit "echo" : !shell.word
%0 = shell.noop : !shell.plan
%1 = shell.run %w : !shell.plan
%2 = shell.pipe %0, %1 : !shell.plan
%3 = shell.seq %1, %0 : !shell.plan
shell.print %2
shell.print %3

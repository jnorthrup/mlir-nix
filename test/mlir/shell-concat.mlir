// The shell dialect's concat canonicalization: one piece is that piece, a nested concat is
// flattened into its user (include/NixDialect/Shell.td).
// RUN: mlnix-opt --canonicalize %s | FileCheck %s

// CHECK: %[[A:.*]] = shell.lit "a" : !shell.word
// CHECK: %[[B:.*]] = shell.lit "b" : !shell.word
// CHECK-NOT: shell.concat %{{.*}} : !shell.word
// CHECK: %[[FLAT:.*]] = shell.concat %[[A]], %[[B]], %[[A]] : !shell.word
// CHECK: %[[RUN:.*]] = shell.run %[[FLAT]] : !shell.plan
// CHECK: shell.print %[[RUN]]
%a = shell.lit "a" : !shell.word
%b = shell.lit "b" : !shell.word
%one = shell.concat %a : !shell.word
%inner = shell.concat %b, %a : !shell.word
%flat = shell.concat %one, %inner : !shell.word
%r = shell.run %flat : !shell.plan
shell.print %r

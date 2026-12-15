// The nix text translation prints the dialect's value ops as Nix text, not only the subset the
// shell lowering emits.
// RUN: mlnix-opt %s | mlnix-translate --mlir-to-nix | FileCheck %s

// CHECK: let
// CHECK: v0 = 1;
// CHECK: v1 = 2.5;
// CHECK: v2 = (v0 == v1);
// CHECK: v3 = (v2 && v2);
// CHECK: v4 = (! v3);
// CHECK: v5 = (if v4 then v0 else v1);
// CHECK: v6 = (v4 || v2);
// CHECK: v7 = (v0 != v1);
// CHECK: v8 = (v2 -> v3);
// CHECK: v9 = (v0 + v1);
// CHECK: v10 = (assert v4; v5);
// CHECK: v11 = (v0.a.${v1} or v1);
// CHECK: v12 = (v0 ? b);
// CHECK: v13 = "${v0}${v1}";
// CHECK: v14 = (with v0; with v1; x);
// CHECK: v15 = /abs/p;
// CHECK: v16 = { a = v0; ${v1} = v0; };
// CHECK: in v16

module {
  %0 = nix.int 1
  %1 = nix.float 2.5
  %2 = nix.eq %0, %1
  %3 = nix.and %2, %2
  %4 = nix.not %3
  %5 = nix.if %4 then %0 else %1
  %6 = nix.or %4, %2
  %7 = nix.neq %0, %1
  %8 = nix.impl %2, %3
  %9 = nix.concat_strings %0, %1
  %10 = nix.assert %4 in %5
  %11 = nix.select %0 ["a", %1] or %1
  %12 = nix.has_attr %0 ["b"]
  %13 = nix.interpolate %0, %1
  %14 = nix.with_var "x" in %1, %0
  %15 = nix.path "/abs/p"
  %16 = nix.attrs ["a"](%0) dynamic (%1) = (%0)
}

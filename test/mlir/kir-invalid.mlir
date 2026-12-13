// kir verifiers: a return takes as many values as its function returns, an entry block takes its function's arguments, and
// a branch's condition yields a kotlin.Boolean.
// RUN: mlnix-opt %s --split-input-file --verify-diagnostics

kir.func @f () -> !kir.type<"kotlin.Int"> {
^bb0:
  // expected-error @below {{returns 0 values, its function returns 1}}
  kir.return
}

// -----

// expected-error @below {{entry block takes 0 arguments, its type 1}}
kir.func @g (!kir.type<"kotlin.Int">) -> () {
^bb0:
  kir.return
}

// -----

kir.func @h () -> !kir.type<"kotlin.Int"> {
^bb0:
  %n = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
  %w = kir.when : !kir.type<"kotlin.Int"> {
    // expected-error @below {{condition yields '!kir.type<"kotlin.Int">', not kotlin.Boolean}}
    kir.branch cond {
      kir.yield %n : !kir.type<"kotlin.Int">
    } then {
      kir.yield %n : !kir.type<"kotlin.Int">
    }
  }
  kir.return %w : !kir.type<"kotlin.Int">
}

// -----

// the verifier stops at the first invalid op, so each cell error has its own section
kir.func @cell_init (!kir.type<"kotlin.Int">) -> () {
^bb0(%n: !kir.type<"kotlin.Int">):
  // expected-error @below {{holds "kotlin.Int", its cell type says "kotlin.String"}}
  %c = kir.cell %n : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.String">
  kir.return
}

// -----

kir.func @cell_get (!kir.type<"kotlin.Int">) -> () {
^bb0(%n: !kir.type<"kotlin.Int">):
  %c = kir.cell %n : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
  // expected-error @below {{reads '!kir.type<"kotlin.String">' from '!kir.cell<"kotlin.Int">'}}
  %v = kir.cell_get %c : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.String">
  kir.return
}

// -----

kir.func @cell_set (!kir.type<"kotlin.Int">, !kir.type<"kotlin.String">) -> () {
^bb0(%n: !kir.type<"kotlin.Int">, %s: !kir.type<"kotlin.String">):
  %c = kir.cell %n : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
  // expected-error @below {{writes '!kir.type<"kotlin.String">' into '!kir.cell<"kotlin.Int">'}}
  kir.cell_set %c, %s : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.String">
  kir.return
}

// -----

kir.class @"t.N" [] {
  // expected-error@+1 {{has no body and is not abstract}}
  kir.func @"t.N.f()" (!kir.type<"t.N">) -> !kir.type<"kotlin.Int"> {
  }
} {kind = "CLASS"}

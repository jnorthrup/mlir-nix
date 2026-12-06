// The inline `hienum` dialect's verifier (test/hienum/hienum-opt.cpp): what a hierarchical enum may not be.
// RUN: hienum-opt %s -split-input-file -verify-diagnostics

hienum.enum @E {
  hienum.value @A = 0
  // expected-error @+1 {{has the parent @B of ordinal 2, not lower than its own: parents come first, so that the hierarchy is a DAG}}
  hienum.value @C = 1 parents [@B]
  hienum.value @B = 2 parents [@A]
}

// -----

hienum.enum @E {
  hienum.value @A = 0
  // expected-error @+1 {{names a parent @Z that is not an enumerator of @E}}
  hienum.value @B = 1 parents [@Z]
}

// -----

hienum.enum @E {
  hienum.value @A = 0
  // expected-error @+1 {{has the ordinal 0 of @A}}
  hienum.value @B = 0
}

// -----

hienum.enum @E {
  hienum.value @A = 0
  // expected-error @+1 {{names its parent @A twice}}
  hienum.value @B = 1 parents [@A, @A]
}

// -----

hienum.enum @E {
  hienum.value @A = 0
}
func.func @f(%a: index) -> i1 {
  // expected-error @+1 {{takes 2 enumerators, not 1}}
  %r = hienum.is_child_of @E %a : i1
  return %r : i1
}

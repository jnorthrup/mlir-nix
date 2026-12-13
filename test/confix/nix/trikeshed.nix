# TrikeShed's kernel algebra in Nix, as PRELOAD.md states it:
#
#   Join<A, B>          a pair, a and b
#   Series<T> = Join<Int, (Int) -> T>   a size and an index oracle (lazy: Nix is)
#   α                   lazy projection over a Series
#   j                   the pair, infix
#   _l _a _s _m s_      the typed literals (Series is the default, s_)
#
# This is not a translation of the Kotlin: it is Nix's own idiom for the same
# shapes - an attrset for a Join, a function for the oracle, builtins for the
# list and attrset literals - so a benchmark of it measures Nix's evaluation,
# not a mapping of Kotlin's code.
rec {
  # Join<A, B>: a pair.  j is the infix form (Kotlin's `a j b`).
  join = a: b: { inherit a b; };
  j = a: b: join a b;

  # Series<T> = Join<Int, (Int) -> T>
  series = size: at: join size at;
  size = s: s.a;
  at = s: i: s.b i;

  # α: lazy projection; a Series of the results, no element forced early.
  # (Nix identifiers are ASCII, so the algebra's name is a quoted attribute.)
  "α" = f: s: series (size s) (i: f (at s i));

  # view: the elements in order, as a list (IterableSeries).
  view = s: builtins.genList (at s) (size s);

  # a range IS a Series: (lo..hi).toSeries() α { f(it) }
  toSeries = xs: series (builtins.length xs) (i: builtins.elemAt xs i);

  # the typed literals.  _l/_a are Nix's list, _s a set, _m a map from Joins,
  # s_ a Series.
  _l = xs: xs;
  _a = xs: xs;
  _s = xs: builtins.listToAttrs (map (x: { name = x; value = null; }) xs);
  _m = pairs: builtins.listToAttrs (map (p: { name = p.a; value = p.b; }) pairs);
  s_ = xs: toSeries xs;
}

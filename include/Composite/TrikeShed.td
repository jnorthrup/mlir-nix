//===- TrikeShed.td - borg.trikeshed.lib as an MLIR dialect ------*- tablegen -*-===//
//
// ../TrikeShed/src/commonMain/kotlin/borg/trikeshed/{lib,cursor}/ is the kernel of this compiler, and this file is that
// package as IR.  Join is the one binary composition; MetaSeries<I, T> is a bound and an index oracle; Series<T> is the
// Int-indexed one; Series2 is a series of pairs with two projections; Cursor is its dataframe form; α projects lazily;
// ↺ anchors a constant; a list that is mutated says so in its type.
//
// The dialect is generated (TrikeShed.h.inc / TrikeShed.cpp.inc): `!trikeshed.series<!nix.value>` and `trikeshed.j`,
// `trikeshed.alpha`, `trikeshed.joins`, `trikeshed.select`, `trikeshed.slice`, `trikeshed.bisect` are ops a module can
// hold, print, parse and verify.  The runtime that interprets them is include/Composite/Series.h.  That is the point:
// the geometry of this compiler's data is declarable rather than implied by C++.
//
//   lib/Join.kt        Join<A,B>                  !trikeshed.join<A, B>        j, first, second
//                      Twin<T>                    !trikeshed.twin<T>           (Join<T,T>)
//                      TwinPacked, Twin8           !trikeshed.twinpacked / twin8   Pack.h's TwInt and its 8-bit form
//                      MetaSeries<I,T>             !trikeshed.metaseries<I, T>  domain
//                      Series<T>                   !trikeshed.series<T>         series, size, at
//                      Series2<A,B>                !trikeshed.series2<A, B>     joins, leftOf, rightOf
//                      α, ↺, range get             alpha, anchor, slice
//   lib/Series.kt      get(IntArray), filter       project, where               fancy indexing and K's where-vector
//                      binarySearch, fold          bisect, fold                 K's contract; a typed reducer
//                      drop/take/reversed          slice, reversed
//                      zipWithNext, contains       zipnext, contains
//                      sortedWith, compareTo       sorted, compare
//   lib/ReifiedSplitSeries2.kt   split            !trikeshed.split<A, B>       reify, splitSelect, take
//   lib/Either.kt      Either<L,R>                !trikeshed.either<L, R>      eitherLeft, eitherRight, eitherFold
//   cursor/Cursor.kt                              !trikeshed.cursor<schema, [columns]>  column, facet
//   collections/MutableSeries.kt, cas/CursorTrie.kt   !trikeshed.lane<columns>          lane, append, anchor, drain
//
// A Join of fixed-width scalars is ONE integer (Pack.h: Twin<i32> is an i64, Join<i32, Twin<i32>> an i96), so those
// types are declared with their layout in the description and their C++ representation in Pack.h.  The Kotlin literals
// (_l, _a, _s, s_) are syntax, not IR; the builder is their IR equivalent.
//
//===----------------------------------------------------------------------===//

#ifndef TRIKESHED_TD
#define TRIKESHED_TD

include "mlir/IR/OpBase.td"
include "mlir/IR/AttrTypeBase.td"
include "mlir/IR/EnumAttr.td"
include "mlir/Interfaces/SideEffectInterfaces.td"

def TrikeShed_Dialect : Dialect {
  let name = "trikeshed";
  let cppNamespace = "::composite";
  let summary = "Join, MetaSeries, Series, Cursor, α and ↺: TrikeShed's kernel as IR";
  let description = [{
    `!trikeshed.metaseries<I, T>` is `Join<I, (I) -> T>`: a bound and an index oracle.  `!trikeshed.series<T>` is the
    Int-indexed one.  Reading element k calls the oracle; nothing is stored but what it closes over.

    Every op carries its law in its description: the C++ in Series.h implements them, TrikeShed.kt implements them, and
    either one may be checked against the text rather than against the other.
  }];
  let useDefaultTypePrinterParser = 1;
}

// The kernel types (Join, Twin, MetaSeries, Series and their projections) are the shared component.
include "TrikeShedCore.td"

//===----------------------------------------------------------------------===//
// Types
//===----------------------------------------------------------------------===//

def TS_CursorType : TS_Type<"Cursor", "cursor"> {
  let summary = "Cursor = Series<RowVec>: columns, each a MutableSeries, and their ColumnMeta";
  let parameters = (ins ArrayRefParameter<"::mlir::Type">:$columns, "::mlir::StringAttr":$schema);
  let assemblyFormat = "`<` $schema `,` `[` $columns `]` `>`";
  let description = [{
    Series.h: `composite::Cursor<T...>`, a tuple of MutableSeries and `meta`.  `schema` names the enum of this file
    whose cases are the columns: ColumnMeta is `stringifyEnum` of each case, `col<Case>()` the typed column.

    The evaluator's value heap is its instance: `!trikeshed.cursor<"Value", [i8, i32, i64, i64]>` -- a row a
    `Value` (Nix/Eval.h), the columns the tag, the count (a string's or a list's length) and the two payload
    words.  The facets are the tag's cases: int, string, attrs, and the rest; a force re-types the row in place,
    so every row carries the largest facet's words -- `MLNIX_STATS`'s "value heap by facet" table measures what
    that uniform row costs against facet-sized rows.  The deferred-lambda pools of lib/Eval/Eval.cpp are another
    instance (`cursor<"PoolCol", ...>`), one a file.
  }];
}

//===----------------------------------------------------------------------===//
// Rows: a series or a lane read the same way
//===----------------------------------------------------------------------===//

//===----------------------------------------------------------------------===//
// Layers and Cursor: the evaluator's shapes
//===----------------------------------------------------------------------===//

def TS_LayersType : TS_Type<"Layers", "layers"> {
  let summary = "a chain of layers, each depending on the one before it: a read is the first layer that binds the key";
  let parameters = (ins "::mlir::Type":$element);
  let assemblyFormat = "`<` $element `>`";
  let description = [{
    The dependency form of a set.  `base // top` is not a merge: it is a layer that DEPENDS on `base`, and a `//` of a
    `//` extends the chain instead of merging into a top.  Nix/Eval.h's `Bindings::Layer` is one node of it (`top` j the
    layer it depends on), and `Bindings::get` walks the chain: the first layer that binds the key wins, and the walk is
    bounded (`kMaxDepth`), past which the chain is materialised.

    The chain law covers three chains of the evaluator, one type for all three: the attribute-set layers above (a
    read resolved by NAME), the frames of lambda calls (each frame a row of cells made for exactly one region,
    resolved by REGION -- `trikeshed.cell`), and the lexical scopes of `with` (resolved by name again, Eval.h's
    `with` list).  In all three the nearest layer wins and the walk never materialises.

    Laws: a chain is acyclic and ordered -- a layer depends only on layers already made; resolve(layers(l0, l1, ... lk), k)
    is lk's row for k if it has one, else resolve of the chain before it; the rows of a chain are the rows of its layers
    in name order, a later layer's row shadowing an earlier one's for the same name.
  }];
}

def TS_ResolveOp : TS_Op<"resolve", [Pure]> {
  let summary = "read a key through a chain of layers: the first layer that binds it";
  let arguments = (ins TS_LayersType:$layers, AnyType:$key);
  let results = (outs AnyType:$value);
  let description = [{
    Series.h/Nix: `Bindings::get` over a `Layer` chain.  Laws: resolve is left-to-right with the nearest layer winning,
    and it never materialises the chain -- a layer that does not bind the key passes the read to the layer it depends on.
  }];
}

def TS_CellOp : TS_Op<"cell", [Pure]> {
  let summary = "the cell of a value: the first frame of a frame chain whose region defines it";
  let arguments = (ins AnyType:$value);
  let results = (outs AnyType:$cell);
  let description = [{
    The frame chain's half of the resolve law (`!trikeshed.layers` above covers all three chains).  A lambda call
    makes a frame: a row of cells, one a free variable of the body, made for exactly one region (`Frame::info` in
    Nix/Eval.h says which `RegionInfo` the frame is made of).  Frames chain through `Frame::up`, the caller's
    frame the callee's layer.  Reading a value walks the chain nearest-first and stops at the first frame of the
    value's own region -- the frame made for the region that defines it holds its cell (`EvalState::lookup`).
    A value with one use, strict or tail, is evaluated in place instead and has no cell: the use makes a thunk of
    its own (`EvalState::operand`).

    Laws: a frame is made for exactly one region; the chain is acyclic and ordered, a frame's layer the frame it
    was made in; the cell is the frame of the value's own region, and past that frame the value has no cell.
  }];
}

def TS_CombineOp : TS_Op<"combine", [Pure]> {
  let summary = "the rows of a, then of b: one after the other";
  let arguments = (ins Variadic<TS_SeriesType>:$parts);
  let results = (outs TS_SeriesType:$result);
  let assemblyFormat = "$parts attr-dict `:` type($parts) `->` type($result)";
  let hasVerifier = 1;
  let description = [{
    Combine.kt's `combine(vararg catn)` and `Series.plus` (`a + b`); Series.h `a + b` and `Combine`, where the size is
    counted once in 64 bits and the parts are drained one by one, never indexed (an indexed combine is the staircase
    `reify` exists to decide about).  Lowered as the view it is: its size is the parts' sizes added and a drain of it
    drains the parts in turn into the cells, so nothing is copied twice; only where something else reads it (by index,
    or across a call or a return) is it made, a buffer of its size drained into.
    Laws: size(combine(a, b)) = size(a) + size(b); at(combine(a, b), i) = at(a, i) for i < size(a), else
    at(b, i - size(a)); combine is associative and the empty series is its unit.
  }];
}

def TS_CombineAllOp : TS_Op<"combineAll", [Pure]> {
  let summary = "combine(count j { k -> part }): the parts one after the other, and where each one is";
  let arguments = (ins Index:$count);
  let results = (outs TS_SeriesType:$result, TS_SeriesType:$coordinates);
  let regions = (region SizedRegion<1>:$part);
  let assemblyFormat = "$count attr-dict `:` type($result) `,` type($coordinates) $part";
  let hasVerifier = 1;
  let description = [{
    Combine.kt's `combine(catn: Series<Series<A>>)`, with catn = `count j { k -> part }`: the region, run with k, yields
    part k.  Kotlin's combine keeps each part's offset inside the view it returns; here the parts are copied into one
    buffer, so where each one landed is a result: its (start, length), the TwinPacked a `trikeshed.parts` gives (this
    is parts' inverse: the parts of xs at d, combined with d between each two, are xs again).
    Laws: size(result) = the sum of size(part k); slice(result, coordinates[k]) = part k; size(coordinates) = count;
    the starts ascend from 0, each the one before plus its length.
    Lowered as a view, like combine: a drain of it runs the region once for each k and drains part k where part k - 1
    ended, so a part that is a slice is never made; its size, or its coordinates when they are read, is a loop over the
    region that adds up the parts' sizes (a slice's is its count, a series' its n) without making them.
  }];
}

def TS_SliceOp : TS_Op<"slice", [Pure]> {
  let summary = "`xs[r]`: a range of a series as a view, not a copy";
  let arguments = (ins TS_SeriesType:$series, Index:$offset, Index:$count);
  let results = (outs TS_SeriesType:$result);
  let assemblyFormat = "$series `[` $offset `,` $count `]` attr-dict `:` type($series) `->` type($result)";
  let description = [{
    Join.kt's range get: `range.count() j { i -> this[range.first + i] }`.  `drop` and `take` are its cases.
    Laws: size(xs[r]) = r.count; at(xs[r], i) = at(xs, r.first + i); xs[0, size(xs)] = xs.  Lowered, a slice is a view of
    the same buffer at an offset, never a copy.
  }];
}

def TS_ReversedOp : TS_Op<"reversed", [Pure]> {
  let summary = "the same elements in the opposite order, still a view";
  let arguments = (ins TS_SeriesType:$series);
  let results = (outs TS_SeriesType:$result);
  let assemblyFormat = "$series attr-dict `:` type($series) `->` type($result)";
  let description = [{ Law: at(xs.reversed, i) = at(xs, size(xs) - 1 - i); reversed of reversed is xs. }];
}

def TS_ProjectOp : TS_Op<"project", [Pure]> {
  let summary = "`xs[idx]`: the elements at the indices of another series (fancy indexing)";
  let arguments = (ins TS_SeriesType:$series, TS_SeriesType:$index);
  let results = (outs TS_SeriesType:$result);
  let assemblyFormat = "$series `[` $index `]` attr-dict `:` type($series) `,` type($index) `->` type($result)";
  let description = [{
    Series.kt's `get(IntArray)`.  A reordering, a selection and a `where` vector all compose here without touching an
    element.  Laws: size(xs[idx]) = size(idx); at(xs[idx], i) = at(xs, at(idx, i)).
  }];
}

def TS_WhereOp : TS_Op<"where", [Pure]> {
  let summary = "`xs.filter(p)`: the matching indices, scanned once, then a projection";
  let arguments = (ins TS_SeriesType:$series);
  let results = (outs TS_SeriesType:$result);
  let regions = (region SizedRegion<1>:$predicate);
  let assemblyFormat = "$series attr-dict `:` type($series) `->` type($result) $predicate";
  let description = [{
    Series.kt's `filter`: the scan runs on the first access of the size or an element, not at call time, and the
    memoised index vector is K's `&` (where).  The result is `project(xs, where(xs, p))`; the matches are in
    increasing index order.
  }];
}

def TS_BisectOp : TS_Op<"bisect", [Pure]> {
  let summary = "binary search over a series sorted by its key: K's contract";
  let arguments = (ins TS_SeriesType:$series, AnyType:$key);
  let results = (outs Index:$index);
  let regions = (region MaxSizedRegion<1>:$order);
  let assemblyFormat = "$series `,` $key attr-dict `:` type($series) `,` type($key) `->` type($index) (`by` $order^)?";
  let description = [{
    Series.kt's `binarySearch(key, comparison)`: the index of an element equal to the key when there is one, else
    `-(insertion) - 1`, where the insertion point is the index of the first greater element (the size when the key is
    greater than all of them).  The series must be sorted by the same order.  Series.h `lowerBound(xs, less)` is the
    same search, and it is how an attribute set's sorted rows are looked up (`Bindings::get`).

    The order is the region, when there is one: `^bb0(%x: T, %key: K)` yields an i32, negative when the element sorts
    before the key, zero when they are equal, positive after.  Without it the elements and the key are integers of one
    type, compared signed (Kotlin's Int and Byte).
  }];
}

def TS_FoldOp : TS_Op<"fold", [Pure]> {
  let summary = "fold a series with a zero and a combiner, left to right";
  let arguments = (ins TS_SeriesType:$series, AnyType:$zero);
  let results = (outs AnyType:$result);
  let regions = (region SizedRegion<1>:$combine);
  let assemblyFormat = "$series `,` $zero attr-dict `:` type($series) `,` type($zero) `->` type($result) $combine";
  let hasCanonicalizeMethod = 1;
  let description = [{
    Series.kt's `fold` and typed `Reducer<T, R>`.  Sequential, so a non-associative combiner is legal.
    Law: fold(size(xs) j { k -> k }, z) { acc, k -> f(acc, xs[k]) } = fold(xs, z) { acc, x -> f(acc, x) }: a fold of
    a range that reads its counter only to index one series, over the whole of that series, is the fold of the series
    (the canonical form: the loop over indices is gone, as PRELOAD.md's refactor recipes say of `(0 until n).map`).
  }];
}

def TS_ZipNextOp : TS_Op<"zipnext", [Pure]> {
  let summary = "each element with the one after it: size-1 rows of `a j b`";
  let arguments = (ins TS_SeriesType:$series);
  let results = (outs TS_Series2Type:$result);
  let assemblyFormat = "$series attr-dict `:` type($series) `->` type($result)";
  let description = [{
    Series.kt's `zipWithNext`.  Laws: size(xs.zipnext) = size(xs) - 1 (0 when empty); at(xs.zipnext, i) =
    at(xs, i) j at(xs, i + 1).
  }];
}

def TS_ContainsOp : TS_Op<"contains", [Pure]> {
  let summary = "does the series hold this element";
  let arguments = (ins TS_SeriesType:$series, AnyType:$element);
  let results = (outs I1:$found);
  let assemblyFormat = "$series `,` $element attr-dict `:` type($series) `,` type($element)";
}

def TS_SortedOp : TS_Op<"sorted", [Pure]> {
  let summary = "fill one buffer, sort it, drain it: an ordered series";
  let arguments = (ins TS_SeriesType:$series);
  let results = (outs TS_SeriesType:$result);
  let regions = (region MaxSizedRegion<1>:$order);
  let assemblyFormat = "$series attr-dict `:` type($series) `->` type($result) (`by` $order^)?";
  let description = [{
    Series.kt's `sortedWith`.  A sort is the one place a lazy series must be read to be ordered.  The sort is stable,
    as Kotlin's is: equal elements keep their order.

    The order is the region, when there is one: `^bb0(%a: T, %b: T)` yields an i32, negative when a sorts before b, zero
    when they are equal, positive after (a Comparator).  Without it the elements are integers, compared signed.  A
    series of row indices ordered by the text each row stands for is a region that compares two slices.
  }];
}

def TS_PartsOp : TS_Op<"parts", [Pure]> {
  let summary = "the parts of a series between the elements equal to a delimiter: Series.div, the lazy split";
  let arguments = (ins TS_SeriesType:$series, AnyType:$delimiter);
  let results = (outs TS_SeriesType:$parts);
  let assemblyFormat = [{
    $series `,` $delimiter attr-dict `:` type($series) `,` type($delimiter) `->` type($parts)
  }];
  let hasVerifier = 1;
  let description = [{
    CharSeries.kt's `Series<Char>.div(delim)` and `Series<Byte>.div(delim)`: one part more than there are delimiters,
    part i running from just after the i-th delimiter (or the start) to the next one (or the end), so two delimiters side
    by side give an empty part and an empty series gives one empty part.  Kotlin's part is `this[p until l]`, a view; here
    it is that view's coordinates, a TwinPacked (start, length) within the series, not a copy.
    Laws: size(parts(xs, d)) = (the number of d in xs) + 1; the parts with a d between each two are xs again.
  }];
}

def TS_AdjacencyOp : TS_Op<"adjacency", [Pure]> {
  let summary = "a graph given as edges (from, to) over nodes 0 ..< n, as each node's (first, count) into the far ends";
  let arguments = (ins TS_SeriesType:$from, TS_SeriesType:$to, Index:$nodes);
  let results = (outs TS_SeriesType:$index, TS_SeriesType:$ends);
  let assemblyFormat = [{
    $from `,` $to `over` $nodes attr-dict `:` type($from) `,` type($to) `->` type($index) `,` type($ends)
  }];
  let hasVerifier = 1;
  let description = [{
    The counting sort of ClosureIndex.kt's build (childCount, then fill) and of SumoClassifier.of's parent lists: edge e
    runs from from[e] to to[e]; index[k] is the TwinPacked (first, count) of node k's edges in ends, which holds their
    far ends, k's in edge order.  That is the shape trikeshed.closure reads and Confix's DirectChildren has.  An edge
    whose from is not a node (below 0 or n and above) is left out.
    Laws: size(index) = n; sum of the counts = size(ends) = the edges kept; ends[first(k) + i] is the to of k's i-th edge.
  }];
}

def TS_ClosureOp : TS_Op<"closure", [Pure]> {
  let summary = "every node above each node of a graph of parents: ClosureIndex";
  let arguments = (ins TS_SeriesType:$parents, TS_SeriesType:$above);
  let results = (outs TS_SeriesType:$ancestors, TS_SeriesType:$members);
  let assemblyFormat = [{
    $parents `,` $above attr-dict `:` type($parents) `,` type($above) `->` type($ancestors) `,` type($members)
  }];
  let hasVerifier = 1;
  let description = [{
    collections/bits/ClosureIndex.kt's ancestor sets (`ancestorNodes`), over nodes 0 ..< size(parents): node k's parents
    are above[first(k) ..< first(k) + count(k)], where parents[k] is the TwinPacked (first, count), the shape Confix's
    DirectChildren has.  The result has the same shape: ancestors[k] is (first, count) into members, the nodes k reaches by
    one or more parent edges, k itself not among them (a self edge adds nothing, as ClosureIndex skips p == n), each once,
    in the order the walk first meets them (k's parents, then theirs) where ClosureIndex orders a set by preorder id.  A
    node met again is not walked again, so a cycle is cut where it is met.  The preorder numbering and the descendant
    sets ClosureIndex also keeps are not built here.
    Laws: on a graph without cycles a is among k's ancestors iff a path k -> ... -> a of parent edges exists (sumo-nix's
    sumo.nix `ancestors`); the ancestors of k are those of its parents and the parents themselves.
  }];
}

def TS_ClusterOrderOp : TS_Op<"cluster_order"> {
  let summary = "order one cache-local cluster, keeping payloads at their original rows";
  let arguments = (ins Arg<AnyMemRef, "signed i64 keys", [MemRead]>:$keys,
                       Arg<AnyMemRef, "row indices in key order", [MemWrite]>:$order);
  let results = (outs I1:$accepted);
  let hasVerifier = 1;
  let description = [{
    MinMaxHeap.h `clusterOrder`: read a contiguous run of at most 23 keys,
    fill a 15-row Atkinson min-max heap and eight spare pegs, and drain row
    indices in (signed key, original row) order. Equal keys keep their input
    order. Payloads stay in place; `trikeshed.project` can read the permutation.

    Both buffers are rank-one i64 memrefs in host memory. A run over capacity,
    unequal lengths, or a non-unit stride returns false without reading keys
    or writing output. An accepted run writes every output row and returns
    true. Input and output may alias: fill reads the whole run before drain
    writes. The scratch belongs to the invocation, never a shared hash table.

    A coroutine owns its output until it publishes a completion token or
    async value. Graph edges carry dependencies; no implicit cross-task
    reads are allowed. This op has memory effects and is not speculatable:
    a caller must keep speculative output private and validate before use.
    `trikeshed-lower-clusters` lowers it to the bounded native kernel; MLIR's
    async dialect owns suspension, fan-in and coroutine lowering.
  }];
}

def TS_CompareOp : TS_Op<"compare", [Pure]> {
  let summary = "the first difference between two series, then the shorter one is less";
  let arguments = (ins TS_SeriesType:$a, TS_SeriesType:$b, UnitAttr:$unsignedOrder);
  let results = (outs I32:$order);
  let assemblyFormat = "$a `,` $b (`unsigned` $unsignedOrder^)? attr-dict `:` type($a) `,` type($b)";
  let description = [{
    Join.kt's `CSeries<T : Comparable<T>>`: walk both to the shorter length and return the first non-zero comparison,
    else compare the sizes.  `shortestLength` and `commonPrefixWith` are what that walk gives.  The elements are integers,
    compared signed as Kotlin compares Int and Byte; the result is -1, 0 or 1.  With `unsigned` they are compared
    unsigned, as Kotlin compares Chars (by their code): the bytes of a text, so that a UTF-8 text sorts in the order of its
    code points, as its String would.
  }];
}

//===----------------------------------------------------------------------===//
// Series2, the split, and the two projections that allocate nothing
//===----------------------------------------------------------------------===//

// ReifiedSplitSeries2 IS a Series2 (ReifiedSplitSeries2.kt), so the projections take either.
def TS_Series2OrSplit : AnyTypeOf<[TS_Series2Type, TS_SplitType], "a Series2 or a split">;

def TS_LeftOfOp : TS_Op<"leftOf", [Pure]> {
  let summary = "the left projection of a Series2 (a column, read where it lies)";
  let arguments = (ins TS_Series2OrSplit:$series);
  let results = (outs TS_SeriesType:$result);
  let assemblyFormat = "$series attr-dict `:` type($series) `->` type($result)";
  let description = [{
    Join.kt's `Series2.left`: over a `!trikeshed.split` it reads the stored side, no Join per element and the other
    side never evaluated.
  }];
}

def TS_RightOfOp : TS_Op<"rightOf", [Pure]> {
  let summary = "the right projection of a Series2, as leftOf projects the left";
  let arguments = (ins TS_Series2OrSplit:$series);
  let results = (outs TS_SeriesType:$result);
  let assemblyFormat = "$series attr-dict `:` type($series) `->` type($result)";
}

def TS_ReifyOp : TS_Op<"reify", [Pure]> {
  let summary = "a Series2 as a split: the two sides stored apart";
  let arguments = (ins TS_Series2Type:$series);
  let results = (outs TS_SplitType:$result);
  let assemblyFormat = "$series attr-dict `:` type($series) `->` type($result)";
  let description = [{ ReifiedSplitSeries2.kt's `reify()`: the only shape a column scan reads without allocating a Join. }];
}

def TS_SplitSelectOp : TS_Op<"splitSelect", [Pure]> {
  let summary = "select a subset of a split's columns by index, values and metadata in step";
  let arguments = (ins TS_SplitType:$split, TS_SeriesType:$indices);
  let results = (outs TS_SplitType:$result);
  let assemblyFormat = "$split `[` $indices `]` attr-dict `:` type($split) `,` type($indices) `->` type($result)";
  let description = [{ Column i of the result is column at(indices, i) of the split, both sides. }];
}

def TS_YieldOp : TS_Op<"yield", [Pure, Terminator]> {
  let summary = "the element a region of the algebra produces";
  let arguments = (ins Variadic<AnyType>:$values);
  let builders = [OpBuilder<(ins), [{ /* no element: the end of a region that produces none */ }]>];
  let assemblyFormat = "$values attr-dict `:` type($values)";
}

//===----------------------------------------------------------------------===//
// The cursor: rows, columns, and the combinators of borg.trikeshed.cursor
//===----------------------------------------------------------------------===//

def TS_ColKeyType : TS_Type<"ColKey", "colkey"> {
  let summary = "a typed column key of a Cursor's schema";
  let parameters = (ins "::mlir::StringAttr":$schema);
  let assemblyFormat = "`<` $schema `>`";
  let description = [{
    ColK.kt: a column is addressed by a key that fixes its type, so reading one needs no name lookup and no cast -- the
    case of the schema enum IS the ColumnMeta.  Series.h: `cursor.col<BandCol::Span>()`; the generated enums at the end
    of this file are the case sets.
  }];
}

def TS_KeyOp : TS_Op<"key", [Pure, ConstantLike]> {
  let summary = "the key of column `index` of a schema";
  let arguments = (ins I64Attr:$index);
  let results = (outs TS_ColKeyType:$key);
  let assemblyFormat = "$index attr-dict `:` type($key)";
  let description = [{
    ColK.kt's key object as a value: `trikeshed.key 2 : !trikeshed.colkey<"Corpus">` names column 2 of the cursors of
    schema "Corpus".  The column it names is fixed when the IR is written, so `column`, `facet` and the cursor lowering
    read it here, not from a value at run time.
  }];
}

def TS_RowOp : TS_Op<"row", [Pure]> {
  let summary = "row i of a cursor: a row vector, values j metadata";
  let arguments = (ins TS_CursorType:$cursor, Index:$row);
  let results = (outs TS_Series2Type:$result);
  let description = [{
    Cursor.kt: `cursor[i]`, a RowVec.  Reading a row copies nothing: it is a view by position over the columns of the
    cursor, which is why a row's cost is the same whether the row is read once or a thousand times.
  }];
}

def TS_RowsOp : TS_Op<"rows", [Pure]> {
  let summary = "a cursor's rows as a Series: size j row";
  let arguments = (ins TS_CursorType:$cursor);
  let results = (outs TS_SeriesType:$result);
  let description = [{ Cursor.kt: a Cursor IS `Series<RowVec>`; this is that face of the columns. }];
}

def TS_ColumnOp : TS_Op<"column", [Pure]> {
  let summary = "one column of a cursor, by its typed key";
  let arguments = (ins TS_CursorType:$cursor, TS_ColKeyType:$key);
  let results = (outs TS_SeriesType:$result);
  let assemblyFormat = "$cursor `[` $key `]` attr-dict `:` type($cursor) `,` type($key) `->` type($result)";
  let description = [{
    ColK.kt / ColumnCursor.kt: a column read by a key that fixes its type.  Laws: size(column(c, k)) = size(rows(c));
    the i-th element of the column is the column's value in row i.
  }];
}

def TS_CursorSelectOp : TS_Op<"cursorSelect", [Pure]> {
  let summary = "a subset of a cursor's columns, by key: a cursor of the same rows";
  let arguments = (ins TS_CursorType:$cursor, Variadic<TS_ColKeyType>:$keys);
  let results = (outs TS_CursorType:$result);
  let description = [{
    CursorOps.kt / ColumnCursor.kt: column selection is composition, not a copy of the rows -- the result reads the same
    cells through fewer keys, so a projection costs the size of its key list.
  }];
}

def TS_CursorCombineOp : TS_Op<"cursorCombine", [Pure]> {
  let summary = "the rows of a, then the rows of b: two cursors of one schema, stacked";
  let arguments = (ins TS_CursorType:$a, TS_CursorType:$b);
  let results = (outs TS_CursorType:$result);
  let description = [{
    cursor/Combine.kt: combine along the rows.  Laws: the size is the sum; row i is row i of a while i < size(a), else
    row (i - size(a)) of b.
  }];
}

def TS_CursorJoinsOp : TS_Op<"cursorJoins", [Pure]> {
  let summary = "two cursors side by side: the columns of b added to the rows of a";
  let arguments = (ins TS_CursorType:$a, TS_CursorType:$b);
  let results = (outs TS_CursorType:$result);
  let description = [{ cursor/Combine.kt's join: widens along the columns; the size is size(a). }];
}

def TS_GroupByOp : TS_Op<"groupBy", [Pure]> {
  let summary = "group a series' elements by an order: each element's group, and each group's first element";
  let arguments = (ins TS_SeriesType:$series, UnitAttr:$ordered);
  let results = (outs TS_SeriesType:$codes, TS_SeriesType:$exemplars);
  let regions = (region MaxSizedRegion<1>:$order);
  let assemblyFormat = [{
    $series (`ordered` $ordered^)? attr-dict `:` type($series) `->` type($codes) `,` type($exemplars) (`by` $order^)?
  }];
  let description = [{
    GroupBy.kt's `groupClusters`: two elements are in one group when the order yields 0 for them.  A group holds the
    INDICES of its elements, not copies, so grouping never moves a cell: codes[i] is element i's group, exemplars[g]
    the index of group g's first element (Kotlin's exemplar `rows[0]`).  The groups are in first-appearance order;
    `ordered`, in the order's order (Cursor.ordered, then groupClusters: ColumnCursor.kt's DictColumn, whose names
    keep their places as the counts change).  The members of each group, in index order, are
    `adjacency(codes, 0 ..< size(codes), size(exemplars))`.  A cursor is grouped by a series of its row indices whose
    order compares the key columns, so the key may be any number of columns.

    The order is the region, when there is one: `^bb0(%a: T, %b: T)` yields an i32 as sorted's does.  Without it the
    elements are integers, compared signed.  Lowered (trikeshed-lower-cursors) it is the decomposition: the indices
    sorted (stable), the starts of the runs of equal elements (where), each run's first index (project), sorted again
    for first-appearance order, and each element's group found by bisect.  codes and exemplars are series of an integer.
    Laws: every element is in exactly one group; codes[exemplars[g]] = g; exemplars[codes[i]] <= i.
  }];
}

def TS_PivotOp : TS_Op<"pivot", [Pure]> {
  let summary = "long to wide: a column's values become columns";
  let arguments = (ins TS_CursorType:$cursor, TS_ColKeyType:$keys, TS_ColKeyType:$values);
  let results = (outs TS_CursorType:$result);
  let description = [{ Pivot.kt.  Laws: one row per distinct key, in first-appearance order; the columns are the distinct values. }];
}

def TS_KeyedJoinOp : TS_Op<"keyedJoin", [Pure]> {
  let summary = "join each element of one series to the run of equal elements of another, sorted by the order";
  let arguments = (ins TS_SeriesType:$left, TS_SeriesType:$right);
  let results = (outs TS_SeriesType:$matches);
  let regions = (region MaxSizedRegion<1>:$order);
  let assemblyFormat = [{
    $left `,` $right attr-dict `:` type($left) `,` type($right) `->` type($matches) (`by` $order^)?
  }];
  let description = [{
    KeyedJoin.kt's `join(left, right, on, outer)`: the right side is the build side and left the probe.  Kotlin builds a
    hash index of the right; here the index is the right side sorted by the order (a trikeshed.sorted of its row
    indices, written once and probed by as many joins as read it), and matches[l] is the TwinPacked (first, count) of
    the elements of right equal to left[l]: the shape adjacency and closure make.  So the pairs of the inner join are
    (l, right[first(l) + i]) for i < count(l), in left's order and, within one left element, right's; a left element
    with count 0 is the outer join's unmatched row; first(l) is how many elements of right sort below left[l], so a
    full outer join ranks an element by its own place plus first.

    The order is the region, when there is one: `^bb0(%x: R, %key: L)` yields an i32, negative when the right element
    sorts before the left one, as bisect's does.  Without it the elements are integers of one type, compared signed.
    Lowered (trikeshed-lower-cursors) each left element is two bisects, the lower and the upper bound.  The matches are
    a series of a pair of two equal integers.
    Laws: right[first(l) + i] is equal to left[l] for i < count(l), and no other element of right is; the matches of
    an element that sorts above all of right are (size(right), 0).
  }];
}

def TS_FacetOp : TS_Op<"facet", [Pure]> {
  let summary = "a query facet over a column: count, min, max, sum, where";
  let arguments = (ins TS_CursorType:$cursor, TS_ColKeyType:$key);
  let results = (outs AnyType:$facet);
  let regions = (region SizedRegion<1>:$compute);
  let assemblyFormat = "$cursor `[` $key `]` attr-dict `:` type($cursor) `,` type($key) `->` type($facet) $compute";
  let description = [{
    cursor/query/QueryFacets.kt and query/Fusion.kt: a facet is (a column, an operation) and the operation is a fold over
    that column's series, so facets fuse with the projection that feeds them instead of materialising rows.  The region's
    one argument is the column (`column(cursor, key)`); what it yields is the facet.
  }];
}

def TS_TensorOp : TS_Op<"tensor", [Pure]> {
  let summary = "a cursor as a dense tile: row-major, 512-byte tiles";
  let arguments = (ins TS_CursorType:$cursor);
  let results = (outs AnyType:$tile);
  let description = [{
    CursorTensor.kt: the dense face of a cursor, row-major so a row scan is contiguous, in 512-byte tiles so a tile is
    one cache line.  The reification of a cursor into the layout a numeric kernel wants.
  }];
}

//===----------------------------------------------------------------------===//
// The Cursors mlnix keeps: their columns, generated for the C++ (TrikeShedEnums.h.inc)
//===----------------------------------------------------------------------===//

class TS_Column<string sym, int val, string str> : I32EnumAttrCase<sym, val, str>;

// confix::Bands, layers 0 and 1 of NixSyntax.td: the bands of one source in the order they open.
def TS_BandColumns : I32EnumAttr<"BandCol", "the columns of confix::Bands", [
    TS_Column<"Span", 0, "span">,   // opening offset j closing offset
    TS_Column<"Kind", 1, "kind">,   // the BandKind (NixSyntax.td)
    TS_Column<"Stmts", 2, "stmts">  // first j count into the ends: the qualified semicolons and commas of the band
  ]> {
  let cppNamespace = "::nixfe::confix";
  let genSpecializedAttr = 0;
}

// nixfe::FilePool: the lambdas of one source whose bodies wait for their first call.
def TS_PoolColumns : I32EnumAttr<"PoolCol", "the columns of nixfe::FilePool", [
    TS_Column<"At", 0, "at">,        // where the lambda starts: its body is parsed again from there
    TS_Column<"AtPos", 1, "pos">,    // the position of that offset
    TS_Column<"Op", 2, "op">,        // the nix.lambda that waits for its body; drained when the body is minted
    TS_Column<"Withs", 3, "withs">,  // how many leading captures are the `with` chain
    TS_Column<"Names", 4, "names">,  // first j count into the pool's names: the captures after the withs
    TS_Column<"Body", 5, "body">     // ↺: the indexed region of the minted body
  ]> {
  let cppNamespace = "::nixfe";
  let genSpecializedAttr = 0;
}

// The bindings of the scopes of one parse: a scope is a run of rows, first j count, a view by position.
def TS_BindColumns : I32EnumAttr<"BindCol", "the columns of the parser's bindings", [
    TS_Column<"Key", 0, "name">,     // the name, a slice of the source
    TS_Column<"Hash", 1, "hash">,    // its hash, compared before its bytes
    TS_Column<"Val", 2, "value">     // what it is bound to (Gen); nothing in a skim, where only its presence counts
  ]> {
  let cppNamespace = "::nixfe";
  let genSpecializedAttr = 0;
}

// The graph of a son.fun (Son.td's son.graph), one row a node of the graph in the order it stands in the graph.
def TS_SonNodeColumns : I32EnumAttr<"SonNodeCol", "the columns of a son graph's node cursor", [
    TS_Column<"Kind", 0, "kind">,     // the node's kind (Son.td's NodeKind: start, xctrl, if, region, loop, phi, return, data, effect)
    TS_Column<"Inputs", 1, "inputs">, // the node's operands
    TS_Column<"Users", 2, "users">    // the edges that leave the node in the graph's edge series
  ]> {
  let cppNamespace = "::mlir::son";
  let genSpecializedAttr = 0;
}

#endif // TRIKESHED_TD

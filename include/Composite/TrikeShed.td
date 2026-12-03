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

class TS_Type<string name, string typeMnemonic> : TypeDef<TrikeShed_Dialect, name> {
  let mnemonic = typeMnemonic;
}

class TS_Op<string mnemonic, list<Trait> traits = []> : Op<TrikeShed_Dialect, mnemonic, traits>;

//===----------------------------------------------------------------------===//
// Types
//===----------------------------------------------------------------------===//

def TS_JoinType : TS_Type<"Join", "join"> {
  let summary = "Join<A, B>: the one binary composition the other shapes collapse to";
  let parameters = (ins "::mlir::Type":$a, "::mlir::Type":$b);
  let assemblyFormat = "`<` $a `,` $b `>`";
  let description = [{
    Join.kt: two properties and nothing else.  Series.h: `composite::Join<A, B>`, made by `a |j| b`, destructured as
    `auto [x, y]`.  A Join of fixed-width scalars is ONE integer, first side high: Twin<i32> an i64, Join<i32,
    Twin<i32>> an i96, Twin<i64> an i128 (Pack.h's `static_assert`s: TwInt(7, 9) is 30064771081).
    That is Pack.h's layout; the lowering packs a pair of equal halves only up to a machine word (`!trikeshed.twin`).
  }];
}

def TS_TwinType : TS_Type<"Twin", "twin"> {
  let summary = "Twin<T> = Join<T, T>";
  let parameters = (ins "::mlir::Type":$element);
  let assemblyFormat = "`<` $element `>`";
  let description = [{
    Join.kt's `Twin<T>`.  Its representation is a property of the type, chosen by one rule where Kotlin writes a value
    class a width (TwInt, Twhort, Twhar, Twyte, TwFloat, TwBoolean) and boxes each of them behind `Twin<T>`:

      two halves fit a machine word (2 * width(T) <= 64)   one integer of 2 * width(T) bits, the first half high:
                                                           twin<i32> an i64, twin<i16> an i32, twin<i8> an i16,
                                                           twin<i1> an i2, twin<f32> an i64 of the two floats' bits
      otherwise                                            the two halves apart: two values, and a series of them
                                                           two columns

    `trikeshed-lower-cursors` applies the rule, so a `!trikeshed.series<!trikeshed.twin<i32>>` is one `memref<?xi64>`
    through generic code as well.  A `Join<T, T>` is the same pair and follows the same rule.  Two limits belong to the
    rule.  Float halves are packed as bits: arithmetic takes them apart first (a bitcast each), so what packing buys a
    float pair is its layout and one load for both halves.  And packing is free only where the halves are read together:
    `trikeshed-route-twins` splits a series whose every read takes one half into a column a half, whatever its width.
  }];
}

def TS_TwinPackedType : TS_Type<"TwinPacked", "twinpacked"> {
  let summary = "a (start, len) pair in one 64-bit word: TwinPacked, Pack.h's TwInt, a token's span";
  let parameters = (ins "::mlir::Type":$element);
  let assemblyFormat = "`<` $element `>`";
  let description = [{
    Twin.kt: `TwinPacked.of(start, len)`, both halves 32-bit, start high.  Pack.h's `TwInt`: one shift and one mask per
    access.  A token's span, a body_index, a packed position, and the `row j side` word of `trikeshed.select`.
  }];
}

def TS_Twin8Type : TS_Type<"Twin8", "twin8"> {
  let summary = "a small offset and an 8-bit length in one 32-bit word";
  let description = [{
    Twin.kt: `Twin8.of(offset, len)`, len in 0..0xFF, widened to a TwinPacked relative to a base when it is reified.
  }];
}

def TS_MetaSeriesType : TS_Type<"MetaSeries", "metaseries"> {
  let summary = "MetaSeries<I, T> = Join<I, (I) -> T>: a bound and an index oracle";
  let parameters = (ins "::mlir::Type":$domain, "::mlir::Type":$element);
  let assemblyFormat = "`<` $domain `,` $element `>`";
  let description = [{
    Join.kt.  The domain is ANY index type -- a count, a span, a line and column, an enum case -- and reading is
    `xs[k]` for a k of that domain.  Series.h: `Join<I, F>` with `operator[](const I &)` and `domain()`.
  }];
}

def TS_SeriesType : TS_Type<"Series", "series"> {
  let summary = "Series<T> = MetaSeries<Int, T>: size j index-function";
  let parameters = (ins "::mlir::Type":$element);
  let assemblyFormat = "`<` $element `>`";
  let description = [{
    Series.h: `Series<F>` is `Join<uint32_t, F>`; `xs[i]` is the oracle, unchecked (the index came from the builder).
    Range-for and the STL loop ops walk it through an iterator that carries the index function.
  }];
}

def TS_Series2Type : TS_Type<"Series2", "series2"> {
  let summary = "Series2<A, B> = Series<Join<A, B>>, with left and right projections";
  let parameters = (ins "::mlir::Type":$a, "::mlir::Type":$b);
  let assemblyFormat = "`<` $a `,` $b `>`";
  let description = [{ Join.kt: `joins` makes one, `left`/`right` project a side without a Join per element. }];
}

def TS_SplitType : TS_Type<"Split", "split"> {
  let summary = "ReifiedSplitSeries2<A, B>: the two sides stored apart, so a column scan allocates nothing";
  let parameters = (ins "::mlir::Type":$a, "::mlir::Type":$b);
  let assemblyFormat = "`<` $a `,` $b `>`";
  let description = [{
    ReifiedSplitSeries2.kt.  `valueAt(col)`, `select(indices)`, `mapLeft`, `mapRight`, `swap` bypass the Join: one
    array load.  The shape of a Cursor row (values j metadata) and of an attribute set's rows (name j value j pos).
  }];
}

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

def TS_LaneType : TS_Type<"Lane", "lane"> {
  let summary = "a MutableSeries as LaneTrie keeps one: columns of rows in pages that never move, and one published count";
  let parameters = (ins ArrayRefParameter<"::mlir::Type">:$columns);
  let assemblyFormat = "`<` $columns `>`";
  let description = [{
    collections/MutableSeries.kt's series that takes appends, in the shape cas/CursorTrie.kt's LaneTrie gives a relation's
    rows: fixed-width rows in fixed pages, found through a directory that is replaced whole when a page opens past its
    end, and a count published after the row it covers.  So a row never moves, an append copies nothing but, now and
    then, the directory, and a read below the count needs nothing else.  `!trikeshed.lane<i64>` is a MutableSeries of
    i64; `!trikeshed.lane<i32, i8>` a cursor's rows while they are filled, the columns sharing the one count (Series.h
    `Cursor::append`).  Mutable.h's `Chunked` body is the same shape in C++.

    The lane is the fill: `trikeshed.lane` makes an empty one, `trikeshed.append` adds a row and gives its index,
    `trikeshed.drain` of a series into it adds the series' rows a page's run at a time, `trikeshed.size` and
    `trikeshed.at` read it as it is now, `trikeshed.take` is one column of it (a lane over the same count),
    `trikeshed.anchor` mints a cell once.  `trikeshed.drain` of it is where the fill stops: the pages copied into one
    buffer of exactly the count, a `!trikeshed.series` that every other op reads unchanged.

    Lowered (trikeshed-lower-cursors) a lane is cells of its own, never a series' or a cursor's buffers: the count, and
    for each column the directory of its pages.  A page holds at most 16 KiB (LaneTrie's TRIE_PAGE) and at most 4096
    rows, a power of two of them, so that a row's page and its place there are a shift and a mask: 4096 rows of one to
    four bytes, 2048 of eight (a lane of a few bytes does not take 16 KiB for them).  The lane lives in the frame of the
    function that makes it, its count, its first directories and the first page of each column there (so a fill of up
    to a page allocates nothing, and a lane costs its maker's frame a page a column: it is made where a fill begins,
    not in a function that recurses), and its other pages go back when that function returns: it is handed down to
    the functions that fill and read it, and never returned.  size and at read what an append or an anchor changes: two of them either
    side of one are two reads (their memory effect says so; of a series they have none).
  }];
}

def TS_EitherType : TS_Type<"Either", "either"> {
  let summary = "Either<L, R>: one side of two, and the fold over it";
  let parameters = (ins "::mlir::Type":$left, "::mlir::Type":$right);
  let assemblyFormat = "`<` $left `,` $right `>`";
  let description = [{ Either.kt: a failure without an exception; the element of a path selection. }];
}

//===----------------------------------------------------------------------===//
// Join: construction, the two halves, and the domain
//===----------------------------------------------------------------------===//

// Join.kt: `Twin<T> = Join<T, T>`, and TwinPacked is a Twin in one word, so all three are pairs that j makes and first and
// second take apart.
def TS_PairType : AnyTypeOf<[TS_JoinType, TS_TwinType, TS_TwinPackedType], "a Join, a Twin or a TwinPacked">;

def TS_JOp : TS_Op<"j", [Pure]> {
  let summary = "`a j b`: the infix constructor";
  let arguments = (ins AnyType:$a, AnyType:$b);
  let results = (outs TS_PairType:$result);
  let assemblyFormat = "$a `,` $b attr-dict `:` type($a) `,` type($b) `->` type($result)";
  let description = [{
    Laws: first(a j b) = a; second(a j b) = b; first(p) j second(p) = p.  Series.h: `a |j| b`.  The three laws are the
    folds of j, first and second, so a pair made and taken apart again is never made, whatever it would lower to.  A pair
    of two halves that fit a word is that word, the first half high (Pack.h's TwInt; `!trikeshed.twin` has the rule):
    `trikeshed-lower-cursors` lowers j, first and second on such pairs to shifts, and on wider ones to the halves.
  }];
  let hasFolder = 1;
}

def TS_FirstOp : TS_Op<"first", [Pure]> {
  let summary = "the `a` of a Join";
  let arguments = (ins TS_PairType:$join);
  let results = (outs AnyType:$a);
  let assemblyFormat = "$join attr-dict `:` type($join) `->` type($a)";
  let hasFolder = 1;
}

def TS_SecondOp : TS_Op<"second", [Pure]> {
  let summary = "the `b` of a Join";
  let arguments = (ins TS_PairType:$join);
  let results = (outs AnyType:$b);
  let assemblyFormat = "$join attr-dict `:` type($join) `->` type($b)";
  let hasFolder = 1;
}

def TS_DomainOp : TS_Op<"domain", [Pure]> {
  let summary = "the bound of a MetaSeries: its `a`, the only key its oracle accepts";
  let arguments = (ins TS_MetaSeriesType:$series);
  let results = (outs AnyType:$domain);
  let assemblyFormat = "$series attr-dict `:` type($series) `->` type($domain)";
  let description = [{ Law: domain(n j f) = n.  Over a Series this is `size`. }];
}

//===----------------------------------------------------------------------===//
// Series
//===----------------------------------------------------------------------===//

def TS_SeriesOp : TS_Op<"series", [Pure]> {
  let summary = "`n j { k -> x }`: the series of n elements whose element k is x";
  let arguments = (ins Index:$size);
  let results = (outs TS_SeriesType:$result);
  let regions = (region SizedRegion<1>:$at);
  let assemblyFormat = "$size attr-dict `:` type($result) $at";
  let description = [{
    Series.h: `n |j| f` and `series(p, n)`.  The region runs each time an element is read: a series costs nothing
    until it is read.
  }];
}

def TS_TextOp : TS_Op<"text", [Pure]> {
  let summary = "a source's bytes as a Series<Char>: what a span indexes into";
  let arguments = (ins AnyType:$witness);
  let results = (outs TS_SeriesType:$result);
  let assemblyFormat = "$witness attr-dict `:` type($witness) `->` type($result)";
  let description = [{
    Series.kt's `String.toSeries()` and CharSeries' 4096-byte window.  The witness is the immutable `Source`; a token is
    a `!trikeshed.twinpacked` index into it, never a copy.  A 1-D memref witness of the series' elements (a constant's
    buffer, from memref.get_global) lowers to that buffer itself, seen in the series' strided layout.
  }];
}

// A MutableSeries IS a Series (MutableSeries.kt), so what reads a series' rows reads a lane's of one column as they are now.
// Of a series that is pure; of a lane it is a read of what an append or an anchor changes (TrikeShedDialect.cpp), so two
// of them either side of an append stay two.
def TS_Rows : AnyTypeOf<[TS_SeriesType, TS_LaneType], "a series or a lane">;
defvar TS_ReadsRows = [AlwaysSpeculatable, DeclareOpInterfaceMethods<MemoryEffectsOpInterface>];

def TS_SizeOp : TS_Op<"size", TS_ReadsRows> {
  let summary = "the `a` of a series";
  let arguments = (ins TS_Rows:$series);
  let results = (outs Index:$size);
  let assemblyFormat = "$series attr-dict `:` type($series)";
  let description = [{
    Laws: size(n j f) = n; size(xs α g) = size(xs); size(joins(a, b)) = size(a); size(combine(a, b)) =
    size(a) + size(b); size(xs[r]) = r.count; size(xs[idx]) = size(idx).  A lane's is its published count: the rows
    an append has finished.
  }];
}

def TS_AtOp : TS_Op<"at", TS_ReadsRows> {
  let summary = "element k: the oracle applied to k";
  let arguments = (ins TS_Rows:$series, AnyType:$index);
  let results = (outs AnyType:$element);
  let assemblyFormat = "$series `[` $index `]` attr-dict `:` type($series) `,` type($index) `->` type($element)";
  let description = [{
    Laws: at(n j f, i) = f(i); at(xs α g, i) = g(at(xs, i)); at(joins(a, b), i) = at(a, i) j at(b, i);
    at(xs[r], i) = at(xs, r.first + i); at(select(a, b, sel), i) = at(sel[i].second ? b : a, sel[i].first).
    No bounds check: the index belongs to whoever built the series.  Of a lane of one column: at(l, append(l, x)) = x,
    and the row stays where it is whatever is appended after it.
  }];
}

def TS_AlphaOp : TS_Op<"alpha", [Pure]> {
  let summary = "`xs α g`: the lazy projection";
  let arguments = (ins TS_SeriesType:$series);
  let results = (outs TS_SeriesType:$result);
  let regions = (region SizedRegion<1>:$xform);
  let assemblyFormat = "$series attr-dict `:` type($series) `->` type($result) $xform";
  let description = [{
    Laws: size(xs α g) = size(xs); at(xs α g, i) = g(at(xs, i)); α of α is α of the composition.  Nothing is read when
    the projection is made (Series.h `|α|`; the `static_assert` checks the fusion).
  }];
}

def TS_JoinsOp : TS_Op<"joins", [Pure]> {
  let summary = "two series side by side: row i is a[i] j b[i]";
  let arguments = (ins TS_SeriesType:$a, TS_SeriesType:$b);
  let results = (outs TS_Series2Type:$result);
  let assemblyFormat = "$a `,` $b attr-dict `:` type($a) `,` type($b) `->` type($result)";
  let description = [{ Series.h `joins(a, b)`: as many rows as `a`, the caller's word that `b` has as many. }];
}

def TS_SelectOp : TS_Op<"select", [Pure]> {
  let summary = "the rows of two series chosen by a series of `row j side` words: a shadowing top, as a view";
  let arguments = (ins TS_SeriesType:$a, TS_SeriesType:$b, TS_SeriesType:$sel);
  let results = (outs TS_SeriesType:$result);
  let assemblyFormat = "$a `,` $b `,` $sel attr-dict `:` type($a) `,` type($b) `,` type($sel) `->` type($result)";
  let description = [{
    Series.h `select(a, b, sel)`: word i of `sel` is `row j side`, side 0 reads a's row and 1 b's.  This is how
    `base // top` is read (Nix/Eval.h, Bindings::Layer): 8 bytes a row of selection, never a copy of a row.

    Laws: size(select(a, b, sel)) = size(sel); at(select(a, b, sel), i) = at(sel[i].second ? b : a, sel[i].first).
  }];
}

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

def TS_DrainOp : TS_Op<"drain"> {
  let summary = "copy a series into cells, part by part; the end of what was written";
  let arguments = (ins TS_Rows:$series, Optional<AnyType>:$into);
  let results = (outs AnyType:$end);
  let assemblyFormat = "$series (`,` $into^)? attr-dict `:` type($series) (`,` type($into)^)? `->` type($end)";
  let description = [{
    Series.h `drain`.  Where a lazy composition stops and cells begin: the drain of a combine or a combineAll is the
    drains of their parts, each where the one before ended, and a series of the cells' type is stored element by
    element, so no view between them and the cells is ever a buffer.

    A lane of one column drains the same way, its pages one after the other.  With no cells given the drain makes
    them: one buffer of exactly size(lane) rows, and the result is the `!trikeshed.series` over it (MutableSeries.kt's
    `snapshot()`: an append after it does not reach it).  That is the end of a fill: sorted, bisect, where, fold,
    slice and combine read the drained series as they read any other.

    The cells may be a lane's: `drain %xs, %lane` (a lane of one column of xs's element) makes xs's rows the lane's
    next rows, in order, and gives the lane's size after them (Mutable.h `appendAll`: text written in pieces).  The
    rows are copied a page's run at a time, a page opened where a run begins one, and the count is published once,
    after them all.  A combine or a combineAll drains into a lane as into cells, its parts in turn, and its region
    runs once: a lane is not sized ahead, so nothing is added up first.
    Laws: drain(xs, l) = size(l) before it + size(xs); at(l, n + i) = at(xs, i) for the n it was before;
    drain(combine(a, b), l) = drain(a, l) then drain(b, l).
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
  let description = [{ Series.kt's `fold` and typed `Reducer<T, R>`.  Sequential, so a non-associative combiner is legal. }];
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

def TS_TakeOp : TS_Op<"take", [Pure]> {
  let summary = "one column of a split, a cursor or a lane, by column index";
  let arguments = (ins AnyType:$of, Index:$column);
  let results = (outs AnyType:$value);
  let assemblyFormat = "$of `[` $column `]` attr-dict `:` type($of) `->` type($value)";
  let description = [{
    ReifiedSplitSeries2's `valueAt` / `rightAt`: one array load, no Join.  Of a lane (by a constant index): that
    column as a lane of one column over the same rows and the same count, to read (size, at, drain) and to anchor in.
    A row is appended to the whole lane, never to a column of it: the count is the row's in every column.
  }];
}

//===----------------------------------------------------------------------===//
// MutableSeries, ↺, Either
//===----------------------------------------------------------------------===//

def TS_LaneOp : TS_Op<"lane"> {
  let summary = "an empty lane: the MutableSeries a fill appends to";
  let results = (outs TS_LaneType:$lane);
  let assemblyFormat = "attr-dict `:` type($lane)";
  let description = [{
    MutableSeries.kt's `mutableSeriesOf()` with LaneTrie's storage (`!trikeshed.lane`): no row.  It stands in the
    entry block of its function: the lane lives until that function returns, when the pages it took go back (Kotlin's
    `use { }` over the appender).  Law: size(lane) = 0.
  }];
}

def TS_AppendOp : TS_Op<"append"> {
  let summary = "accumulate one row; the result is its index, the `b` of whatever refers back to it";
  let arguments = (ins TS_LaneType:$lane, Variadic<AnyType>:$cells);
  let results = (outs Index:$row);
  let assemblyFormat = "$lane `,` $cells attr-dict `:` type($lane) `,` type($cells) `->` type($row)";
  let description = [{
    Series.h `MutableSeries::append` / `Cursor::append`, and LaneTrie's `Appender.append`: one cell a column.  A list
    that is mutated says so in its type, and a pool an index refers into is never renumbered: a drained cell stays a
    default cell.  The row n = size(lane) is written into page n / perPage at n % perPage of each column (a page
    opened where the row is the first of it), then n + 1 is published, and n is the result.
    Laws: append(l, x) = size(l) before it; size(l) after it is one more; at(l, n) = x from then on.
  }];
}

def TS_AnchorOp : TS_Op<"anchor"> {
  let summary = "↺: the first force of a cell mints it; every read after is the constant it produced";
  let arguments = (ins TS_LaneType:$cells, Index:$index);
  let results = (outs AnyType:$constant);
  let regions = (region SizedRegion<1>:$mint);
  let assemblyFormat = "$cells `[` $index `]` attr-dict `:` type($cells) `->` type($constant) $mint";
  let description = [{
    Series.h `anchor(cells, i, mint)`, over a lane of one integer column: a cell that was never forced is 0.  The
    region is the mint (its argument, when it takes one, is the index); it runs only for a cell that is 0, and what it
    yields is stored and is the result.  The cell is addressed by index again after the mint, because a mint may
    append to the series it anchors in.
  }];
}

def TS_EitherLeftOp : TS_Op<"eitherLeft", [Pure]> {
  let summary = "the left of an Either";
  let arguments = (ins TS_EitherType:$either);
  let results = (outs AnyType:$left);
  let assemblyFormat = "$either attr-dict `:` type($either) `->` type($left)";
}

def TS_EitherRightOp : TS_Op<"eitherRight", [Pure]> {
  let summary = "the right of an Either";
  let arguments = (ins TS_EitherType:$either);
  let results = (outs AnyType:$right);
  let assemblyFormat = "$either attr-dict `:` type($either) `->` type($right)";
}

def TS_EitherFoldOp : TS_Op<"eitherFold", [Pure]> {
  let summary = "fold an Either into one type, one region per side";
  let arguments = (ins TS_EitherType:$either);
  let results = (outs AnyType:$result);
  let regions = (region SizedRegion<1>:$ifLeft, SizedRegion<1>:$ifRight);
  let assemblyFormat = "$either attr-dict `:` type($either) `->` type($result) $ifLeft `,` $ifRight";
  let description = [{ Either.kt's `fold`; `map`, `mapLeft`, `mapRight` and `flatMap` are its cases. }];
}

def TS_YieldOp : TS_Op<"yield", [Pure, Terminator]> {
  let summary = "the element a region of the algebra produces";
  let arguments = (ins Variadic<AnyType>:$values);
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

#endif // TRIKESHED_TD

//===----------------------------------------------------------------------===//
// SHA-256: the one digest as TrikeShed algebra (fill/drain/combine)
//===----------------------------------------------------------------------===//

// sha256.init: the initial hash value and the two zero counters
//   one drain of a constant series into the context's first 12 words (8 for IV, 4 for counters)
//   context is 176 bytes: h[8] i32 @0, bufLen i64 @32, totalLen i64 @40, buf[128] i8 @48
def TS_SHA256InitOp : TS_Op<"sha256_init", [Pure]> {
  let summary = "sha256.init(ctx: !llvm.ptr): the initial hash value and two zero counters";
  let arguments = (ins AnyType:$ctx);
  let results = (outs Index:$drained);
  let description = [{
    Series.h's `mlnix_sha256_init`: drains the IV (8 words) + two zero i64 counters into the context.
    The context layout: h[8] @0, bufLen @32, totalLen @40, buf[128] @48.  176 bytes, 16-aligned.
    Law: after init, the context holds IV and zeros; totalLen=0, bufLen=0.
  }];
}

// sha256.update(ctx, bytes): totalLen += n; partial block completed first, then whole blocks to rounds, tail to buffer
def TS_SHA256UpdateOp : TS_Op<"sha256_update"> {
  let summary = "sha256.update(ctx: !llvm.ptr, bytes: !trikeshed.series<i8>, n: index): absorb bytes";
  let arguments = (ins AnyType:$ctx, TS_SeriesType:$bytes, Index:$n);
  let results = (outs Index:$processed);
  let description = [{
    Series.h's `mlnix_sha256_update`: totalLen += n; a partial block is completed first (a slice drained into the buffer),
    then the whole blocks go to the rounds straight from the input, then the tail is drained into the buffer.
    ctx and bytes do not overlap (as for memcpy).
    The rounds use the chosen form: 1=portable, 2=CPU SHA-2 instructions.
  }];
}

// sha256.final(ctx, out[32]): 0x80, zeros to 56 mod 64, 64-bit bit length -> ONE combine (pad + length) drained, then rounds
def TS_SHA256FinalOp : TS_Op<"sha256_final", [Pure]> {
  let summary = "sha256.final(ctx: !llvm.ptr, out: !trikeshed.series<i8>): finalize into 32 bytes";
  let arguments = (ins AnyType:$ctx, TS_SeriesType:$out);
  let results = (outs Index:$drained);
  let description = [{
    Series.h's `mlnix_sha256_final`: 0x80, zeros to 56 mod 64, 64-bit big-endian bit length.
    ONE combine: a slice of the constant pad + a series of the length bytes, drained where the buffer ends.
    One or two blocks to the rounds.  Then the digest: a combineAll of each word's big-endian bytes, drained into out[32].
  }];
}

// sha256.compress(ctx, block[64]): one block by the portable rounds (scalar core) or hardware rounds
def TS_SHA256CompressOp : TS_Op<"sha256_compress", [Pure]> {
  let summary = "sha256.compress(ctx: !llvm.ptr, block: !trikeshed.series<i8>): one 64-byte block";
  let arguments = (ins AnyType:$ctx, TS_SeriesType:$block);
  let results = (outs Index:$ok);
  let description = [{
    The portable rounds: w[0..16) are the block's big-endian words, a fold over each 4-byte slice;
    the schedule and the 64 rounds are scf.for loops over i32, K read by trikeshed.at from its table,
    the state read and written through one i32 view of the context's first 8 words.
    The hardware rounds (form 2): @s256_hw_block, an llvm-dialect function carrying the target feature,
    the state's halves go in and come back as vectors.  @mlnix_sha256_form holds the chosen form.
  }];
}

// sha256.hw_probe(): 2 where CPU has SHA-2 instructions, else 1
def TS_SHA256HwProbeOp : TS_Op<"sha256_hw_probe", [Pure]> {
  let summary = "sha256.hw_probe(): 2 if CPU has SHA-2 instructions, else 1 (portable)";
  let results = (outs I64:$form);
  let description = [{
    Platform probe: getauxval on Linux arm64, cpuid on x86_64, always 2 on macOS arm64.
    A test can set the form before hashing to force one.
  }];
}

// sha256.hw_block: the hardware round function (state halves in/out as vectors)
def TS_SHA256HwBlockOp : TS_Op<"sha256_hw_block", [Pure]> {
  let summary = "sha256.hw_block(state_lo: vector<4xi32>, state_hi: vector<4xi32>, k: ptr, ctx: ptr) -> (vector<4xi32>, vector<4xi32>)";
  let arguments = (ins AnyType:$state_lo, AnyType:$state_hi, AnyType:$k_ptr, AnyType:$ctx_ptr);
  let results = (outs AnyType:$new_lo, AnyType:$new_hi);
  let description = [{
    The CPU's SHA-2 instructions: sha256h/sha256h2/sha256su0/sha256su1 (arm64) or SHA-NI (x86_64).
    The state's two halves (a b c d) and (e f g h) in, the new halves out; K at k_ptr.
  }];
}

// The constant tables used by sha256.compress
def TS_SHA256KSeriesOp : TS_Op<"sha256_k", [Pure, ConstantLike]> {
  let summary = "sha256.k(): the 64 round constants as a Series<i32>";
  let results = (outs TS_SeriesType:$series);
  let description = [{
    The FIPS 180-4 K constants, 16-aligned.  Read by trikeshed.at in the schedule fold.
  }];
}

def TS_SHA256IVSeriesOp : TS_Op<"sha256_iv", [Pure, ConstantLike]> {
  let summary = "sha256.iv(): the initial hash value (8 words) + two zero counters (4 words) as Series<i32>";
  let results = (outs TS_SeriesType:$series);
  let description = [{
    The IV (1779033703, -1150833019, 1013904242, -1521486534, 1359893119, -1694144372, 528734635, 1541459225)
    followed by four zeros for bufLen and totalLen.
  }];
}

def TS_SHA256PadSeriesOp : TS_Op<"sha256_pad", [Pure, ConstantLike]> {
  let summary = "sha256.pad(): the 64-byte padding pattern (0x80, then zeros)";
  let results = (outs TS_SeriesType:$series);
  let description = [{
    The padding: 0x80 followed by 63 zeros.  Combined with length bytes in final.
  }];
}

// Fill-drain law for sha256: the context is filled by init, updated by drain of blocks, finalized by drain of pad+length.
//   init:      drain(iv_series, ctx_view)       -> 12 words written
//   update:    drain(block_series, rounds)      -> 16 words per block (schedule) + rounds
//   final:     drain(combine(pad, len), ctx)    -> 1-2 blocks -> combineAll(be_bytes, out)
// Each is a single drain of a lazy composition.


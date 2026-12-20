//===- TrikeShedCore.td - TrikeShed's kernel types, shared by dialect files -------*- tablegen -*-===//
//
// The algebra of borg.trikeshed.lib as MLIR types: Join, Twin, MetaSeries, Series and their
// projections.  This file is the shared component: it declares no dialect of its own and
// reads TrikeShed_Dialect from the file that includes it (TrikeShed.td defines it first),
// so a supporting dialect can take the same types without restating them.
//
//===-------------------------------------------------------------------------------------------===//

#ifndef TRIKESHED_CORE_TD
#define TRIKESHED_CORE_TD

include "mlir/IR/OpBase.td"
include "mlir/IR/AttrTypeBase.td"

class TS_Type<string name, string typeMnemonic> : TypeDef<TrikeShed_Dialect, name> {
  let mnemonic = typeMnemonic;
}

class TS_Op<string mnemonic, list<Trait> traits = []> : Op<TrikeShed_Dialect, mnemonic, traits>;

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

//===-------------------------------------------------------------------------------------------===//
// Join: construction, the two halves, and the domain
//===-------------------------------------------------------------------------------------------===//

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

//===-------------------------------------------------------------------------------------------===//
// Series: construction, the text witness, the projection, and the two-series views
//===-------------------------------------------------------------------------------------------===//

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

//===-------------------------------------------------------------------------------------------===//
// Lane and the rows read: a series or a lane
//===-------------------------------------------------------------------------------------------===//

def TS_LaneType : TS_Type<"Lane", "lane"> {
  let summary = "a MutableSeries as LaneTrie keeps one: columns of rows in pages that never move, and one published count";
  let parameters = (ins ArrayRefParameter<"::mlir::Type">:$columns, DefaultValuedParameter<"unsigned", "0">:$ring);
  let assemblyFormat = "`<` (`ring` $ring^ `,` ` `)? $columns `>`";
  let builders = [TypeBuilder<(ins "::llvm::ArrayRef<::mlir::Type>":$columns), [{ return $_get($_ctxt, columns, 0u); }]>];
  let genVerifyDecl = 1;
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

    The ring.  `!trikeshed.lane<ring 8, i64>` is the same MutableSeries kept as collections/RingSeries.kt keeps one:
    room for 8 rows and no more (a power of two, so a row's place is a mask), a head and a count.  Its fill and its
    drain go round: `trikeshed.append` adds a row after the newest; `trikeshed.size` is the rows held and
    `trikeshed.at` row i of them, the oldest first, read where it lies; `trikeshed.drain` of it to nowhere (no cells,
    an index for a result) lets every row go, gives how many went, and leaves the ring empty for the next fill.  An
    append to a full ring is RingSeries's too: the oldest row is displaced, drained to nowhere by the append itself,
    and the new row is the last.  Whoever must not lose a row reads the size before the append (a mach port refuses a
    send there); whoever only wants the newest rows appends and lets the old ones go.  Either way the rows that went
    nowhere are a count, `trikeshed.drained`: the load that passed through, with nothing kept of it.
    Lowered it is its count and its head and, for each column, the rows, all in its maker's frame: it never opens a
    page, never asks a heap for one, and gives nothing back when its function returns.  It is not anchored in (a row's
    index changes when an older one goes), and its rows are not drained into cells here: they are read in place.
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

def TS_EitherType : TS_Type<"Either", "either"> {
  let summary = "Either<L, R>: one side of two, and the fold over it";
  let parameters = (ins "::mlir::Type":$left, "::mlir::Type":$right);
  let assemblyFormat = "`<` $left `,` $right `>`";
  let description = [{ Either.kt: a failure without an exception; the element of a path selection. }];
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

//===-------------------------------------------------------------------------------------------===//
// The fill and its drain: a lane takes rows, a drain ends the fill
//===-------------------------------------------------------------------------------------------===//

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

def TS_DrainedOp : TS_Op<"drained", TS_ReadsRows> {
  let summary = "the rows a ring has let go since it was made";
  let arguments = (ins TS_LaneType:$ring);
  let results = (outs Index:$rows);
  let assemblyFormat = "$ring attr-dict `:` type($ring)";
  let description = [{
    A ring's head (collections/RingSeries.kt), counted on and never masked: every row that a drain to nowhere let go
    and every row that an append to a full ring displaced.  Nothing is kept of them but this, so it is what there is
    to say of the load that passed through: read twice, the difference is how many went in between.
    Laws: drained(lane) = 0 for a new ring; a drain to nowhere adds its result; an append to a full ring adds 1;
    drained + size is the rows ever appended.
  }];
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

#endif // TRIKESHED_CORE_TD

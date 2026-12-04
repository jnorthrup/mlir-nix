// The relation closures of KifTptp.cpp's KB cache (SigmaKEE's KBcache.getChildRelations and the reachability its
// instance and subrelation walks read) in TrikeShed forms.  An edge (from[e], to[e]) is one (rel a b) of the theory's
// atoms, from = a, to = b, for one relation rel (the C++ passes one relation's edges at a time).  The closure is
// trikeshed.adjacency (a counting sort: each node's edges in edge order) and trikeshed.closure (ClosureIndex's
// ancestor sets: the nodes reached from k by one or more edges, k not among them, each once, a cycle cut where it is
// met).  The C++ keeps the sets: it sorts each node's members into its SymSet, so the walk order never leaves here.
//
//   kift_closure(from, to, e, n, first, count, members, cap) -> total
//     first[k], count[k]  node k's members are members[first[k] ..< first[k] + count[k]]   (k < n)
//     total               the members of all nodes.  If total <= cap they are written (first, count, members);
//                         otherwise nothing is written and the caller grows members to total and calls again.
//
// Edges whose from is no node (below 0 or at n and above) are left out, as trikeshed.adjacency leaves them.  Helper
// names are module-unique (kift_*): the pipeline exports func.func private as global symbols.

!s32 = !trikeshed.series<i32>
!tp = !trikeshed.twinpacked<i32>
!sp = !trikeshed.series<!tp>
!m32 = memref<?xi32, strided<[1], offset: ?>>
!d = !llvm.struct<(ptr, ptr, i64, array<1 x i64>, array<1 x i64>)>

// the descriptor of n i32 cells at p (a contiguous run: stride 1, offset 0)
func.func private @kift_desc(%p: !llvm.ptr, %n: i64) -> !d {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %u = llvm.mlir.undef : !d
  %a = llvm.insertvalue %p, %u[0] : !d
  %b = llvm.insertvalue %p, %a[1] : !d
  %c = llvm.insertvalue %c0, %b[2] : !d
  %e = llvm.insertvalue %n, %c[3, 0] : !d
  %f = llvm.insertvalue %c1, %e[4, 0] : !d
  return %f : !d
}

// the series of n i32 cells at p
func.func private @kift_series(%p: !llvm.ptr, %n: i64) -> !s32 {
  %d = func.call @kift_desc(%p, %n) : (!llvm.ptr, i64) -> !d
  %m = builtin.unrealized_conversion_cast %d : !d to !m32
  %s = builtin.unrealized_conversion_cast %m : !m32 to !s32
  return %s : !s32
}

// the buffer of n i32 cells at p, as a drain's destination
func.func private @kift_buffer(%p: !llvm.ptr, %n: i64) -> !m32 {
  %d = func.call @kift_desc(%p, %n) : (!llvm.ptr, i64) -> !d
  %m = builtin.unrealized_conversion_cast %d : !d to !m32
  return %m : !m32
}

// the first (high word) and the count (low word) of each node's packed (first, count)
func.func private @kift_firsts(%ps: !sp) -> !s32 {
  %f = trikeshed.alpha %ps : !sp -> !s32 {
  ^bb0(%p: !tp):
    %x = trikeshed.first %p : !tp -> i32
    trikeshed.yield %x : i32
  }
  return %f : !s32
}

func.func private @kift_counts(%ps: !sp) -> !s32 {
  %c = trikeshed.alpha %ps : !sp -> !s32 {
  ^bb0(%p: !tp):
    %x = trikeshed.second %p : !tp -> i32
    trikeshed.yield %x : i32
  }
  return %c : !s32
}

func.func @kift_closure(%from: !llvm.ptr, %to: !llvm.ptr, %e: i64, %n: i64, %first: !llvm.ptr, %count: !llvm.ptr,
                        %members: !llvm.ptr, %cap: i64) -> i64 {
  %fs = func.call @kift_series(%from, %e) : (!llvm.ptr, i64) -> !s32
  %ts = func.call @kift_series(%to, %e) : (!llvm.ptr, i64) -> !s32
  %ni = arith.index_cast %n : i64 to index
  %adj:2 = trikeshed.adjacency %fs, %ts over %ni : !s32, !s32 -> !sp, !s32
  %anc:2 = trikeshed.closure %adj#0, %adj#1 : !sp, !s32 -> !sp, !s32
  %total = trikeshed.size %anc#1 : !s32
  %total64 = arith.index_cast %total : index to i64
  %fits = arith.cmpi sle, %total64, %cap : i64
  scf.if %fits {
    %fi = func.call @kift_firsts(%anc#0) : (!sp) -> !s32
    %co = func.call @kift_counts(%anc#0) : (!sp) -> !s32
    %fo = func.call @kift_buffer(%first, %n) : (!llvm.ptr, i64) -> !m32
    %co2 = func.call @kift_buffer(%count, %n) : (!llvm.ptr, i64) -> !m32
    %mo = func.call @kift_buffer(%members, %total64) : (!llvm.ptr, i64) -> !m32
    %w1 = trikeshed.drain %fi, %fo : !s32, !m32 -> index
    %w2 = trikeshed.drain %co, %co2 : !s32, !m32 -> index
    %w3 = trikeshed.drain %anc#1, %mo : !s32, !m32 -> index
  }
  return %total64 : i64
}

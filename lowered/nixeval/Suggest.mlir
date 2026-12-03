// Nix's Suggestions (libutil/suggestions.cc) for "Did you mean ...?" after an error: the names within a Levenshtein
// distance of 2 of the one asked for, nearest first and then in byte order (std::set<Suggestion>'s order: distance, then
// the name as std::string compares it), at most 5 (trim(5, 2)), in the line Nix's showErrorInfo writes: "Did you mean " +
// Suggestions::to_string (one name, or "one of a, b or c") + "?", nothing when none is near.  Nix asks for them where a
// select misses an attribute (the set's names) and where a lambda gets an argument it does not take (its formals).
//
// nixev_ts_suggest(q, qn, syms, stride, n, names, into, cap) -> the text's size, its bytes written into `into` only when
// cap holds them (the bridge asks for the size, then the bytes).  The candidates are n symbols (u32) `stride` bytes apart
// (a Bindings' rows, or a lambda's formals); `names` is the symbol table's names (llvm::StringRef: ptr, i64 len).
// Lowered by lib/CMakeLists.txt's mlnix_lower_trikeshed into NixEval; the helpers are sug_ (lowered names are global).
!s = !trikeshed.series<i8>
!m = memref<?xi8, strided<[1], offset: ?>>
!d = !llvm.struct<(ptr, ptr, i64, array<1 x i64>, array<1 x i64>)>
!rows = memref<?xi64>

func.func private @sug_desc(%p: !llvm.ptr, %n: i64) -> !d {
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

// (a helper returns a descriptor, never a series: the deallocation pass would clone a returned buffer)

// candidate k's name: the symbol `stride * k` bytes into syms, its (ptr, len) in the symbol table
func.func private @sug_name(%syms: !llvm.ptr, %stride: i64, %k: i64, %names: !llvm.ptr) -> (!llvm.ptr, i64) {
  %c1 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %off = arith.muli %k, %stride : i64
  %sp = llvm.getelementptr %syms[%off] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %sym32 = llvm.load %sp : !llvm.ptr -> i32
  %sym = arith.extui %sym32 : i32 to i64
  %w = arith.muli %sym, %c2 : i64
  %pp = llvm.getelementptr %names[%w] : (!llvm.ptr, i64) -> !llvm.ptr, i64
  %p = llvm.load %pp : !llvm.ptr -> !llvm.ptr
  %w1 = arith.addi %w, %c1 : i64
  %lp = llvm.getelementptr %names[%w1] : (!llvm.ptr, i64) -> !llvm.ptr, i64
  %len = llvm.load %lp : !llvm.ptr -> i64
  return %p, %len : !llvm.ptr, i64
}

// Nix's levenshteinDistance(q, name): two rows of qn + 1 cells (row r at r * (qn + 1) of `rows`), one per byte of name
func.func private @sug_dist(%qp: !llvm.ptr, %qn: i64, %p: !llvm.ptr, %pn: i64, %rows: !rows) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %c1 = arith.constant 1 : i64
  %w = arith.index_cast %qn : i64 to index
  %w1 = arith.addi %w, %one : index
  %pni = arith.index_cast %pn : i64 to index
  %qd = func.call @sug_desc(%qp, %qn) : (!llvm.ptr, i64) -> !d
  %qm = builtin.unrealized_conversion_cast %qd : !d to !m
  %q = builtin.unrealized_conversion_cast %qm : !m to !s
  %nd = func.call @sug_desc(%p, %pn) : (!llvm.ptr, i64) -> !d
  %nm = builtin.unrealized_conversion_cast %nd : !d to !m
  %name = builtin.unrealized_conversion_cast %nm : !m to !s
  scf.for %j = %z to %w1 step %one {
    %j64 = arith.index_cast %j : index to i64
    memref.store %j64, %rows[%j] : !rows
  }
  scf.for %i = %z to %pni step %one {
    %two = arith.constant 2 : index
    %pi = arith.remui %i, %two : index
    %i1 = arith.addi %i, %one : index
    %ci = arith.remui %i1, %two : index
    %po = arith.muli %pi, %w1 : index
    %co = arith.muli %ci, %w1 : index
    %i164 = arith.index_cast %i1 : index to i64
    memref.store %i164, %rows[%co] : !rows
    %b = trikeshed.at %name[%i] : !s, index -> i8
    scf.for %j = %z to %w step %one {
      %j1 = arith.addi %j, %one : index
      %pj1 = arith.addi %po, %j1 : index
      %pj = arith.addi %po, %j : index
      %cj = arith.addi %co, %j : index
      %cj1 = arith.addi %co, %j1 : index
      %up = memref.load %rows[%pj1] : !rows
      %left = memref.load %rows[%cj] : !rows
      %diag = memref.load %rows[%pj] : !rows
      %qb = trikeshed.at %q[%j] : !s, index -> i8
      %ne = arith.cmpi ne, %b, %qb : i8
      %cost = arith.extui %ne : i1 to i64
      %del = arith.addi %up, %c1 : i64
      %ins = arith.addi %left, %c1 : i64
      %sub = arith.addi %diag, %cost : i64
      %m1 = arith.minui %del, %ins : i64
      %m2 = arith.minui %m1, %sub : i64
      memref.store %m2, %rows[%cj1] : !rows
    }
  }
  %two = arith.constant 2 : index
  %last = arith.remui %pni, %two : index
  %lo = arith.muli %last, %w1 : index
  %at = arith.addi %lo, %w : index
  %r = memref.load %rows[%at] : !rows
  return %r : i64
}

// a before b, in std::string's order (bytes unsigned, a prefix first)
func.func private @sug_less(%a: !llvm.ptr, %an: i64, %b: !llvm.ptr, %bn: i64) -> i1 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %ad = func.call @sug_desc(%a, %an) : (!llvm.ptr, i64) -> !d
  %am = builtin.unrealized_conversion_cast %ad : !d to !m
  %sa = builtin.unrealized_conversion_cast %am : !m to !s
  %bd = func.call @sug_desc(%b, %bn) : (!llvm.ptr, i64) -> !d
  %bm = builtin.unrealized_conversion_cast %bd : !d to !m
  %sb = builtin.unrealized_conversion_cast %bm : !m to !s
  %mn = arith.minui %an, %bn : i64
  %mni = arith.index_cast %mn : i64 to index
  %short = arith.cmpi ult, %an, %bn : i64
  // the first differing byte decides (state 0 undecided, 1 a first, 2 b first)
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %st = scf.for %i = %z to %mni step %one iter_args(%s = %c0) -> (i64) {
    %open = arith.cmpi eq, %s, %c0 : i64
    %r = scf.if %open -> (i64) {
      %x = trikeshed.at %sa[%i] : !s, index -> i8
      %y = trikeshed.at %sb[%i] : !s, index -> i8
      %lt = arith.cmpi ult, %x, %y : i8
      %gt = arith.cmpi ugt, %x, %y : i8
      %v1 = arith.select %gt, %c2, %c0 : i64
      %v = arith.select %lt, %c1, %v1 : i64
      scf.yield %v : i64
    } else {
      scf.yield %s : i64
    }
    scf.yield %r : i64
  }
  %und = arith.cmpi eq, %st, %c0 : i64
  %afirst = arith.cmpi eq, %st, %c1 : i64
  %res = arith.select %und, %short, %afirst : i1
  return %res : i1
}

// (da, a) before (db, b): the nearer, then the first in byte order
func.func private @sug_before(%da: i64, %a: !llvm.ptr, %an: i64, %db: i64, %b: !llvm.ptr, %bn: i64) -> i1 {
  %lt = arith.cmpi ult, %da, %db : i64
  %eq = arith.cmpi eq, %da, %db : i64
  %r = scf.if %eq -> (i1) {
    %l = func.call @sug_less(%a, %an, %b, %bn) : (!llvm.ptr, i64, !llvm.ptr, i64) -> i1
    scf.yield %l : i1
  } else {
    scf.yield %lt : i1
  }
  return %r : i1
}

// n bytes of p at into[at] (when the room holds them); the next offset
func.func private @sug_put(%into: !llvm.ptr, %write: i1, %at: i64, %p: !llvm.ptr, %n: i64) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %ni = arith.index_cast %n : i64 to index
  scf.if %write {
    scf.for %i = %z to %ni step %one {
      %i64 = arith.index_cast %i : index to i64
      %src = llvm.getelementptr %p[%i64] : (!llvm.ptr, i64) -> !llvm.ptr, i8
      %b = llvm.load %src : !llvm.ptr -> i8
      %o = arith.addi %at, %i64 : i64
      %dst = llvm.getelementptr %into[%o] : (!llvm.ptr, i64) -> !llvm.ptr, i8
      llvm.store %b, %dst : i8, !llvm.ptr
    }
  }
  %next = arith.addi %at, %n : i64
  return %next : i64
}

llvm.mlir.global internal constant @sug_words("Did you mean one of ,  or ?") {addr_space = 0 : i32} : !llvm.array<27 x i8>

// the line for `count` picks from `at0` (nothing when there are none; else "Did you mean ", "one of " when more than one,
// ", " between, " or " before the last, "?"), written into `into` when `w` is 1; the end offset
func.func private @sug_write(%syms: !llvm.ptr, %stride: i64, %names: !llvm.ptr, %picks: memref<5xi64>, %c: index,
                            %into: !llvm.ptr, %w: i64, %words: !llvm.ptr, %comma: !llvm.ptr, %orw: !llvm.ptr, %at0: i64) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %c4 = arith.constant 4 : i64
  %c13 = arith.constant 13 : i64
  %c20 = arith.constant 20 : i64
  %write = arith.cmpi ne, %w, %c0 : i64
  %many = arith.cmpi ugt, %c, %one : index
  %some = arith.cmpi ugt, %c, %z : index
  %lead1 = arith.select %many, %c20, %c13 : i64
  %lead = arith.select %some, %lead1, %c0 : i64
  %a1 = func.call @sug_put(%into, %write, %at0, %words, %lead) : (!llvm.ptr, i1, i64, !llvm.ptr, i64) -> i64
  %end = scf.for %i = %z to %c step %one iter_args(%at = %a1) -> (i64) {
    %first = arith.cmpi eq, %i, %z : index
    %i1 = arith.addi %i, %one : index
    %last = arith.cmpi eq, %i1, %c : index
    %seplen0 = arith.select %last, %c4, %c2 : i64
    %seplen = arith.select %first, %c0, %seplen0 : i64
    %sepp = arith.select %last, %orw, %comma : !llvm.ptr
    %a2 = func.call @sug_put(%into, %write, %at, %sepp, %seplen) : (!llvm.ptr, i1, i64, !llvm.ptr, i64) -> i64
    %k = memref.load %picks[%i] : memref<5xi64>
    %p, %pn = func.call @sug_name(%syms, %stride, %k, %names) : (!llvm.ptr, i64, i64, !llvm.ptr) -> (!llvm.ptr, i64)
    %a3 = func.call @sug_put(%into, %write, %a2, %p, %pn) : (!llvm.ptr, i1, i64, !llvm.ptr, i64) -> i64
    scf.yield %a3 : i64
  }
  %qlen = arith.select %some, %c1, %c0 : i64
  %qm = llvm.getelementptr %words[26] : (!llvm.ptr) -> !llvm.ptr, i8
  %fin = func.call @sug_put(%into, %write, %end, %qm, %qlen) : (!llvm.ptr, i1, i64, !llvm.ptr, i64) -> i64
  return %fin : i64
}

func.func @nixev_ts_suggest(%qp: !llvm.ptr, %qn: i64, %syms: !llvm.ptr, %stride: i64, %n: i64, %names: !llvm.ptr,
                            %into: !llvm.ptr, %cap: i64) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %c4 = arith.constant 4 : i64
  %c5 = arith.constant 5 : i64
  %c7 = arith.constant 7 : i64
  %far = arith.constant 3 : i64
  %none = arith.constant -1 : i64
  %ni = arith.index_cast %n : i64 to index
  // every candidate's distance
  %w = arith.index_cast %qn : i64 to index
  %w1 = arith.addi %w, %one : index
  %two = arith.constant 2 : index
  %rn = arith.muli %w1, %two : index
  %rows = memref.alloc(%rn) : !rows
  %dist = memref.alloc(%ni) : !rows
  scf.for %k = %z to %ni step %one {
    %k64 = arith.index_cast %k : index to i64
    %p, %pn = func.call @sug_name(%syms, %stride, %k64, %names) : (!llvm.ptr, i64, i64, !llvm.ptr) -> (!llvm.ptr, i64)
    %dk = func.call @sug_dist(%qp, %qn, %p, %pn, %rows) : (!llvm.ptr, i64, !llvm.ptr, i64, !rows) -> i64
    memref.store %dk, %dist[%k] : !rows
  }
  // up to 5 picks, each the least (distance, name) after the one before, within distance 2 (the buffers are freed by
  // the pipeline's ownership-based deallocation)
  %picks = memref.alloca() : memref<5xi64>
  %c5i = arith.constant 5 : index
  %count = scf.for %r = %z to %c5i step %one iter_args(%c = %c0) -> (i64) {
    %prevAt = arith.subi %c, %c1 : i64
    %hasPrev = arith.cmpi sgt, %c, %c0 : i64
    %pr = scf.if %hasPrev -> (i64) {
      %pi = arith.index_cast %prevAt : i64 to index
      %pv = memref.load %picks[%pi] : memref<5xi64>
      scf.yield %pv : i64
    } else {
      scf.yield %none : i64
    }
    %best = scf.for %k = %z to %ni step %one iter_args(%b = %none) -> (i64) {
      %k64 = arith.index_cast %k : index to i64
      %dk = memref.load %dist[%k] : !rows
      %near = arith.cmpi ult, %dk, %far : i64
      %r1 = scf.if %near -> (i64) {
        %p, %pn = func.call @sug_name(%syms, %stride, %k64, %names) : (!llvm.ptr, i64, i64, !llvm.ptr) -> (!llvm.ptr, i64)
        // after the previous pick
        %noPrev = arith.cmpi slt, %pr, %c0 : i64
        %after = scf.if %noPrev -> (i1) {
          %t = arith.constant true
          scf.yield %t : i1
        } else {
          %pri = arith.index_cast %pr : i64 to index
          %dp = memref.load %dist[%pri] : !rows
          %pp, %ppn = func.call @sug_name(%syms, %stride, %pr, %names) : (!llvm.ptr, i64, i64, !llvm.ptr) -> (!llvm.ptr, i64)
          %bf = func.call @sug_before(%dp, %pp, %ppn, %dk, %p, %pn) : (i64, !llvm.ptr, i64, i64, !llvm.ptr, i64) -> i1
          scf.yield %bf : i1
        }
        // and before the best so far
        %noBest = arith.cmpi slt, %b, %c0 : i64
        %better = scf.if %noBest -> (i1) {
          %t = arith.constant true
          scf.yield %t : i1
        } else {
          %bi = arith.index_cast %b : i64 to index
          %db = memref.load %dist[%bi] : !rows
          %bp, %bpn = func.call @sug_name(%syms, %stride, %b, %names) : (!llvm.ptr, i64, i64, !llvm.ptr) -> (!llvm.ptr, i64)
          %bf = func.call @sug_before(%dk, %p, %pn, %db, %bp, %bpn) : (i64, !llvm.ptr, i64, i64, !llvm.ptr, i64) -> i1
          scf.yield %bf : i1
        }
        %take = arith.andi %after, %better : i1
        %nb = arith.select %take, %k64, %b : i64
        scf.yield %nb : i64
      } else {
        scf.yield %b : i64
      }
      scf.yield %r1 : i64
    }
    %found = arith.cmpi sge, %best, %c0 : i64
    %c2n = scf.if %found -> (i64) {
      %ci = arith.index_cast %c : i64 to index
      memref.store %best, %picks[%ci] : memref<5xi64>
      %cn = arith.addi %c, %c1 : i64
      scf.yield %cn : i64
    } else {
      scf.yield %c : i64
    }
    scf.yield %c2n : i64
  }
  // the text: one name, or "one of " then the names, ", " between and " or " before the last; sized, then written
  %words = llvm.mlir.addressof @sug_words : !llvm.ptr
  %comma = llvm.getelementptr %words[20] : (!llvm.ptr) -> !llvm.ptr, i8
  %orw = llvm.getelementptr %words[22] : (!llvm.ptr) -> !llvm.ptr, i8
  %ci = arith.index_cast %count : i64 to index
  %size = func.call @sug_write(%syms, %stride, %names, %picks, %ci, %into, %c0, %words, %comma, %orw, %c0) : (!llvm.ptr, i64, !llvm.ptr, memref<5xi64>, index, !llvm.ptr, i64, !llvm.ptr, !llvm.ptr, !llvm.ptr, i64) -> i64
  %fits = arith.cmpi ule, %size, %cap : i64
  %some = arith.cmpi sgt, %size, %c0 : i64
  %write = arith.andi %fits, %some : i1
  scf.if %write {
    %wr = func.call @sug_write(%syms, %stride, %names, %picks, %ci, %into, %c1, %words, %comma, %orw, %c0) : (!llvm.ptr, i64, !llvm.ptr, memref<5xi64>, index, !llvm.ptr, i64, !llvm.ptr, !llvm.ptr, !llvm.ptr, i64) -> i64
  }
  return %size : i64
}

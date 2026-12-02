// Eval.cpp's error text hollowed into trikeshed fill-drain: formatError and formatParseError are ONE entry,
//   nixev_et_error(recs, n, into, cap) -> size (drained into `into` only when it fits cap)
// a combineAll over records of 15 words {kind, msg, mn, label, ln, hasPos, file, fn, line, col, indent, with, text,
// tn, flags}, each record's text a combine of nested compositions:
//   kind 0, a trace:              "\n       … " msg [pos] "\n"
//   kind 1, the error, no traces: "error: " msg' [pos]
//   kind 2, the error after them: "\n       error: " msg' [pos]; as kind 1 when no trace prints
//   kind 3, a parse error:        label ": " msg [pos]
//   kind 4, the start of a trace list: "error:", when a trace prints
//   kind 5, the note that traces were cut: "\n       " msg "\n", when one was
//   kind 6, a line after the error (Nix's "Did you mean ...?"): "\n       " msg
// Which traces print is Nix's showErrorInfo's rule (error.cc): a trace with no text never does; without --show-trace
// (the first record's flags are 0), once the count (one for each trace printed, one for its position) has passed 3,
// only a trace whose flags are 1 (addErrorContext's, Nix's TracePrint::Always) does.  A trace equal to one taken before
// (the position and the text: Trace's operator<=>) is held; the run held since the last new trace prints before the next
// one (or at the end), each as itself when they are 5 or fewer (their positions count then), else as one line
// "(N duplicate frames omitted)".  Equal traces are found by sorting the trace records by that key (trikeshed.sorted),
// and one walk of the records in order (Nix's loop) gives each its fate; a second walk, back, gives each held run its
// length.
// msg' is the message with the record's indent of spaces after each newline that a non-empty line follows (a nested
// combineAll over its newline-ended segments: Nix's indent() of its whole text, every line chomped), for every kind.
// [pos], when hasPos: "\n" + indent spaces (two more for a trace) + "at " + file
// + ":" + line +
// ":" + col + ":", then, when `with`, the code lines around `line` of `text` (a nested combineAll of four slots):
// the text's lines are the windows between its newlines (trikeshed.where over the byte indices: one more line than
// newlines), and each of lines line-1, line, line+1 that exists is "\n" + (indent+1) spaces + "%5u" + "| " + the
// line, its trailing ' ' '\t' '\n' '\r' chomped (an all-blank line loses the space after '|' too); under line, when
// col > 0, "\n" + indent spaces + "      |" + col spaces + "^".  The bridge decodes the positions, reads the sources
// (sourceFor) and lays the records out, outermost trace first; the formatting is all here.
// The numbers are unsigned 32-bit in the C++ (line, col); the i64 arithmetic here is the same on that range.
// Every series is made in the entry that drains it: a helper returning one would be cloned (the dealloc pass), so
// helpers return descriptors and scalars only.
!s = !trikeshed.series<i8>
!s64 = !trikeshed.series<i64>
!m = memref<?xi8, strided<[1], offset: ?>>
!d = !llvm.struct<(ptr, ptr, i64, array<1 x i64>, array<1 x i64>)>
!tp = !trikeshed.twinpacked<i32>
!coords = !trikeshed.series<!tp>

// "\n       error: " 0..15 ('\n' 0, "\n       " 0..8, "error: " 8..15, "error:" 8..14, ": " 13..15, ' ' 14),
// "… " 15..19, "at " 19..22, ':' 22, '|' 23, "      |" 24..31, '^' 31
memref.global "private" constant @et_blob : memref<32xi8> = dense<[10, 32, 32, 32, 32, 32, 32, 32, 101, 114, 114, 111, 114, 58, 32, 226, 128, 166, 32, 97, 116, 32, 58, 124, 32, 32, 32, 32, 32, 32, 124, 94]>
memref.global "private" constant @et_pow : memref<10xi64> = dense<[1, 10, 100, 1000, 10000, 100000, 1000000, 10000000, 100000000, 1000000000]>
// "( duplicate frames omitted)": "(" 0..1, the rest 1..27
memref.global "private" constant @et_dup : memref<27xi8> = dense<[40, 32, 100, 117, 112, 108, 105, 99, 97, 116, 101, 32, 102, 114, 97, 109, 101, 115, 32, 111, 109, 105, 116, 116, 101, 100, 41]>

// the descriptor of n bytes at p
func.func private @et_desc(%p: !llvm.ptr, %n: i64) -> !d {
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

// how many decimal digits x (unsigned, below 10^10) has
func.func private @et_ndigits(%x: i64) -> index {
  %c1 = arith.constant 1 : index
  %c9 = arith.constant 9 : index
  %pg = memref.get_global @et_pow : memref<10xi64>
  %pow = trikeshed.text %pg : memref<10xi64> -> !s64
  %above = trikeshed.slice %pow[%c1, %c9] : !s64 -> !s64
  %nd = trikeshed.fold %above, %c1 : !s64, index -> index {
  ^bb0(%acc: index, %p: i64):
    %reach = arith.cmpi uge, %x, %p : i64
    %more = arith.addi %acc, %c1 : index
    %r = arith.select %reach, %more, %acc : index
    trikeshed.yield %r : index
  }
  return %nd : index
}

// digit k of the nd-digit decimal x, as a character
func.func private @et_digit(%x: i64, %nd: index, %k: index) -> i8 {
  %c1 = arith.constant 1 : index
  %c10 = arith.constant 10 : i64
  %zero = arith.constant 48 : i8
  %pg = memref.get_global @et_pow : memref<10xi64>
  %pow = trikeshed.text %pg : memref<10xi64> -> !s64
  %last = arith.subi %nd, %c1 : index
  %e = arith.subi %last, %k : index
  %p = trikeshed.at %pow[%e] : !s64, index -> i64
  %q = arith.divui %x, %p : i64
  %dd = arith.remui %q, %c10 : i64
  %d8 = arith.trunci %dd : i64 to i8
  %ch = arith.addi %d8, %zero : i8
  return %ch : i8
}

// is c one of the bytes chomp drops: ' ' '\t' '\n' '\r'
func.func private @et_blank(%ch: i8) -> i1 {
  %spc = arith.constant 32 : i8
  %tab = arith.constant 9 : i8
  %nlc = arith.constant 10 : i8
  %crc = arith.constant 13 : i8
  %d1 = arith.cmpi eq, %ch, %spc : i8
  %d2 = arith.cmpi eq, %ch, %tab : i8
  %d3 = arith.cmpi eq, %ch, %nlc : i8
  %d4 = arith.cmpi eq, %ch, %crc : i8
  %d12 = arith.ori %d1, %d2 : i1
  %d34 = arith.ori %d3, %d4 : i1
  %b = arith.ori %d12, %d34 : i1
  return %b : i1
}

// word w of record r
func.func private @et_word(%recs: !llvm.ptr, %r: index, %w: i64) -> i64 {
  %c15 = arith.constant 15 : i64
  %r64 = arith.index_cast %r : index to i64
  %base = arith.muli %r64, %c15 : i64
  %at = arith.addi %base, %w : i64
  %p = llvm.getelementptr %recs[%at] : (!llvm.ptr, i64) -> !llvm.ptr, i64
  %v = llvm.load %p : !llvm.ptr -> i64
  return %v : i64
}

// -1, 0 or 1 as x is below, equal to or above y (unsigned)
func.func private @et_cmp(%x: i64, %y: i64) -> i32 {
  %gt = arith.cmpi ugt, %x, %y : i64
  %lt = arith.cmpi ult, %x, %y : i64
  %g = arith.extui %gt : i1 to i32
  %l = arith.extui %lt : i1 to i32
  %d = arith.subi %g, %l : i32
  return %d : i32
}

// the bytes word p of record r points at, word p + 1 long, as a series
func.func private @et_view(%recs: !llvm.ptr, %r: index, %p: i64) -> !d {
  %c1 = arith.constant 1 : i64
  %q = func.call @et_word(%recs, %r, %p) : (!llvm.ptr, index, i64) -> i64
  %p1 = arith.addi %p, %c1 : i64
  %len = func.call @et_word(%recs, %r, %p1) : (!llvm.ptr, index, i64) -> i64
  %qp = llvm.inttoptr %q : i64 to !llvm.ptr
  %d = func.call @et_desc(%qp, %len) : (!llvm.ptr, i64) -> !d
  return %d : !d
}

// the order of two trace records by (has a position, line, column, file, text): they are equal when Nix's traces are
// (Trace's operator<=>: the position by value, then the text)
func.func private @et_order(%recs: !llvm.ptr, %a: i64, %b: i64) -> i32 {
  %c1 = arith.constant 1 : i64
  %c5 = arith.constant 5 : i64
  %c6 = arith.constant 6 : i64
  %c8 = arith.constant 8 : i64
  %c9 = arith.constant 9 : i64
  %z32 = arith.constant 0 : i32
  %ai = arith.index_cast %a : i64 to index
  %bi = arith.index_cast %b : i64 to index
  %ha = func.call @et_word(%recs, %ai, %c5) : (!llvm.ptr, index, i64) -> i64
  %hb = func.call @et_word(%recs, %bi, %c5) : (!llvm.ptr, index, i64) -> i64
  %la = func.call @et_word(%recs, %ai, %c8) : (!llvm.ptr, index, i64) -> i64
  %lb = func.call @et_word(%recs, %bi, %c8) : (!llvm.ptr, index, i64) -> i64
  %ca = func.call @et_word(%recs, %ai, %c9) : (!llvm.ptr, index, i64) -> i64
  %cb = func.call @et_word(%recs, %bi, %c9) : (!llvm.ptr, index, i64) -> i64
  %oh = func.call @et_cmp(%ha, %hb) : (i64, i64) -> i32
  %ol = func.call @et_cmp(%la, %lb) : (i64, i64) -> i32
  %oc = func.call @et_cmp(%ca, %cb) : (i64, i64) -> i32
  %fda = func.call @et_view(%recs, %ai, %c6) : (!llvm.ptr, index, i64) -> !d
  %fdb = func.call @et_view(%recs, %bi, %c6) : (!llvm.ptr, index, i64) -> !d
  %fma = builtin.unrealized_conversion_cast %fda : !d to !m
  %fmb = builtin.unrealized_conversion_cast %fdb : !d to !m
  %fa = builtin.unrealized_conversion_cast %fma : !m to !s
  %fb = builtin.unrealized_conversion_cast %fmb : !m to !s
  %of = trikeshed.compare %fa, %fb unsigned : !s, !s
  %mda = func.call @et_view(%recs, %ai, %c1) : (!llvm.ptr, index, i64) -> !d
  %mdb = func.call @et_view(%recs, %bi, %c1) : (!llvm.ptr, index, i64) -> !d
  %mma = builtin.unrealized_conversion_cast %mda : !d to !m
  %mmb = builtin.unrealized_conversion_cast %mdb : !d to !m
  %ma = builtin.unrealized_conversion_cast %mma : !m to !s
  %mb = builtin.unrealized_conversion_cast %mmb : !m to !s
  %om = trikeshed.compare %ma, %mb unsigned : !s, !s
  // the first that differs
  %nf = arith.cmpi ne, %of, %z32 : i32
  %d4 = arith.select %nf, %of, %om : i32
  %nc = arith.cmpi ne, %oc, %z32 : i32
  %d3 = arith.select %nc, %oc, %d4 : i32
  %nl = arith.cmpi ne, %ol, %z32 : i32
  %d2 = arith.select %nl, %ol, %d3 : i32
  %nh = arith.cmpi ne, %oh, %z32 : i32
  %d1 = arith.select %nh, %oh, %d2 : i32
  return %d1 : i32
}

// is record r a trace with text (Nix's loop passes over the others)
func.func private @et_said(%recs: !llvm.ptr, %r: i64) -> i1 {
  %c0 = arith.constant 0 : i64
  %c2 = arith.constant 2 : i64
  %ri = arith.index_cast %r : i64 to index
  %kind = func.call @et_word(%recs, %ri, %c0) : (!llvm.ptr, index, i64) -> i64
  %mn = func.call @et_word(%recs, %ri, %c2) : (!llvm.ptr, index, i64) -> i64
  %isT = arith.cmpi eq, %kind, %c0 : i64
  %said = arith.cmpi ne, %mn, %c0 : i64
  %b = arith.andi %isT, %said : i1
  return %b : i1
}

// is trace r weighed (Nix's gate): it comes before the cut, or is flagged to print past it
func.func private @et_gated(%recs: !llvm.ptr, %r: i64, %cutAt: i32) -> i1 {
  %c0 = arith.constant 0 : i64
  %c14 = arith.constant 14 : i64
  %ri = arith.index_cast %r : i64 to index
  %fl = func.call @et_word(%recs, %ri, %c14) : (!llvm.ptr, index, i64) -> i64
  %r32 = arith.trunci %r : i64 to i32
  %before = arith.cmpi ult, %r32, %cutAt : i32
  %always = arith.cmpi ne, %fl, %c0 : i64
  %b = arith.ori %before, %always : i1
  return %b : i1
}

// the insertion point of a key a bisect did not find (it returns -(insertion) - 1), or the found index
func.func private @et_ins(%res: index) -> i64 {
  %m1 = arith.constant -1 : i64
  %c0 = arith.constant 0 : i64
  %r = arith.index_cast %res : index to i64
  %found = arith.cmpi sge, %r, %c0 : i64
  %ins = arith.subi %m1, %r : i64
  %v = arith.select %found, %r, %ins : i64
  return %v : i64
}

func.func @nixev_et_error(%recs: !llvm.ptr, %n: i64, %into: !llvm.ptr, %cap: i64) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %three = arith.constant 3 : index
  %four = arith.constant 4 : index
  %five = arith.constant 5 : index
  %six = arith.constant 6 : index
  %seven = arith.constant 7 : index
  %eight = arith.constant 8 : index
  %i13 = arith.constant 13 : index
  %i15 = arith.constant 15 : index
  %i14 = arith.constant 14 : index
  %i19 = arith.constant 19 : index
  %i22 = arith.constant 22 : index
  %i23 = arith.constant 23 : index
  %i24 = arith.constant 24 : index
  %i31 = arith.constant 31 : index
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %c3 = arith.constant 3 : i64
  %c4 = arith.constant 4 : i64
  %c5 = arith.constant 5 : i64
  %c6 = arith.constant 6 : i64
  %c7 = arith.constant 7 : i64
  %c8 = arith.constant 8 : i64
  %c9 = arith.constant 9 : i64
  %c10 = arith.constant 10 : i64
  %c11 = arith.constant 11 : i64
  %c12 = arith.constant 12 : i64
  %c13 = arith.constant 13 : i64
  %c14 = arith.constant 14 : i64
  %spc = arith.constant 32 : i8
  %nlc = arith.constant 10 : i8
  %bg = memref.get_global @et_blob : memref<32xi8>
  %blob = trikeshed.text %bg : memref<32xi8> -> !s
  %nlw = trikeshed.slice %blob[%z, %one] : !s -> !s
  %empty = trikeshed.slice %blob[%z, %z] : !s -> !s
  %ni = arith.index_cast %n : i64 to index
  // The traces with text, in order (dqSaid); sorted by their key, equal ones in order (dqByKey); the held ones, each
  // equal to the one before it there, as record indices in order (dqHeld): a trace is held when one before it is equal
  %n32 = arith.trunci %n : i64 to i32
  %zero32 = arith.constant 0 : i32
  %one32 = arith.constant 1 : i32
  %three32 = arith.constant 3 : i32
  %four32 = arith.constant 4 : i32
  %five32 = arith.constant 5 : i32
  %six32 = arith.constant 6 : i32
  %seven32 = arith.constant 7 : i32
  %fullw = func.call @et_word(%recs, %z, %c14) : (!llvm.ptr, index, i64) -> i64
  %partial = arith.cmpi eq, %fullw, %c0 : i64
  %ri = trikeshed.series %ni : !s64 {
  ^bb0(%q: index):
    %q64 = arith.index_cast %q : index to i64
    trikeshed.yield %q64 : i64
  }
  %dqSaid = trikeshed.where %ri : !s64 -> !s64 {
  ^bb0(%dqr: i64):
    %dqsd = func.call @et_said(%recs, %dqr) : (!llvm.ptr, i64) -> i1
    trikeshed.yield %dqsd : i1
  }
  %dqByKey = trikeshed.sorted %dqSaid : !s64 -> !s64 by {
  ^bb0(%dqa: i64, %dqb: i64):
    %dqo = func.call @et_order(%recs, %dqa, %dqb) : (!llvm.ptr, i64, i64) -> i32
    %dqoz = arith.cmpi eq, %dqo, %zero32 : i32
    %dqoi = func.call @et_cmp(%dqa, %dqb) : (i64, i64) -> i32
    %dqof = arith.select %dqoz, %dqoi, %dqo : i32
    trikeshed.yield %dqof : i32
  }
  %dqNs = trikeshed.size %dqByKey : !s64
  %dqPos = trikeshed.series %dqNs : !s64 {
  ^bb0(%dqp: index):
    %dqp64 = arith.index_cast %dqp : index to i64
    trikeshed.yield %dqp64 : i64
  }
  %dqHeldAt = trikeshed.where %dqPos : !s64 -> !s64 {
  ^bb0(%dqh: i64):
    %dqh0 = arith.cmpi eq, %dqh, %c0 : i64
    %dqhe = scf.if %dqh0 -> (i1) {
      %dqf = arith.constant false
      scf.yield %dqf : i1
    } else {
      %dqhi = arith.index_cast %dqh : i64 to index
      %dqhm = arith.subi %dqhi, %one : index
      %dqx = trikeshed.at %dqByKey[%dqhm] : !s64, index -> i64
      %dqy = trikeshed.at %dqByKey[%dqhi] : !s64, index -> i64
      %dqxy = func.call @et_order(%recs, %dqx, %dqy) : (!llvm.ptr, i64, i64) -> i32
      %dqeq = arith.cmpi eq, %dqxy, %zero32 : i32
      scf.yield %dqeq : i1
    }
    trikeshed.yield %dqhe : i1
  }
  %dqHeldK = trikeshed.project %dqByKey[%dqHeldAt] : !s64, !s64 -> !s64
  %dqHeld = trikeshed.sorted %dqHeldK : !s64 -> !s64
  // The cut (without --show-trace): the first trace with text met while the count is past 3.  A trace taken counts one,
  // and one more for its position; a held run counts its traces' positions when it prints (before the next trace taken)
  // if it has 5 or fewer.  The count saturates at 4, the run and its positions at 6, all three in the first half
  // (count | run << 3 | positions << 6); the second is the cut, n when none.
  %tally0 = trikeshed.j %zero32, %n32 : i32, i32 -> !tp
  %tally = trikeshed.fold %dqSaid, %tally0 : !s64, !tp -> !tp {
  ^bb0(%acc: !tp, %q64: i64):
    %st = trikeshed.first %acc : !tp -> i32
    %cut0 = trikeshed.second %acc : !tp -> i32
    %cnt = arith.andi %st, %seven32 : i32
    %st3 = arith.shrui %st, %three32 : i32
    %run = arith.andi %st3, %seven32 : i32
    %st6 = arith.shrui %st, %six32 : i32
    %rps = arith.andi %st6, %seven32 : i32
    %open = arith.cmpi eq, %cut0, %n32 : i32
    %over = arith.cmpi ugt, %cnt, %three32 : i32
    %h2 = arith.andi %open, %partial : i1
    %here = arith.andi %h2, %over : i1
    %q32 = arith.trunci %q64 : i64 to i32
    %cut1 = arith.select %here, %q32, %cut0 : i32
    %live = arith.cmpi eq, %cut1, %n32 : i32
    %q = arith.index_cast %q64 : i64 to index
    %qpos = func.call @et_word(%recs, %q, %c5) : (!llvm.ptr, index, i64) -> i64
    %hasq = arith.cmpi ne, %qpos, %c0 : i64
    %w1 = arith.extui %hasq : i1 to i32
    %hk = trikeshed.bisect %dqHeld, %q64 : !s64, i64 -> index
    %hk64 = arith.index_cast %hk : index to i64
    %isHeld = arith.cmpi sge, %hk64, %c0 : i64
    %run1 = arith.addi %run, %one32 : i32
    %runS = arith.minui %run1, %six32 : i32
    %rps1 = arith.addi %rps, %w1 : i32
    %rpsS = arith.minui %rps1, %six32 : i32
    %runSome = arith.cmpi ugt, %run, %zero32 : i32
    %runFew = arith.cmpi ule, %run, %five32 : i32
    %runCounts = arith.andi %runSome, %runFew : i1
    %rpAdd = arith.select %runCounts, %rps, %zero32 : i32
    %ca = arith.addi %cnt, %rpAdd : i32
    %cb = arith.addi %ca, %one32 : i32
    %cc = arith.addi %cb, %w1 : i32
    %cntS = arith.minui %cc, %four32 : i32
    %hr3 = arith.shli %runS, %three32 : i32
    %hp6 = arith.shli %rpsS, %six32 : i32
    %hc = arith.ori %cnt, %hr3 : i32
    %stHeld = arith.ori %hc, %hp6 : i32
    %stLive = arith.select %isHeld, %stHeld, %cntS : i32
    %st1 = arith.select %live, %stLive, %st : i32
    %next = trikeshed.j %st1, %cut1 : i32, i32 -> !tp
    trikeshed.yield %next : !tp
  }
  %cutAt = trikeshed.second %tally : !tp -> i32
  %any = arith.cmpi ugt, %dqNs, %z : index
  %wasCut = arith.cmpi ne, %cutAt, %n32 : i32
  // The traces weighed (before the cut, or flagged): the ones taken, and the held ones (a run is the held ones between
  // two taken), each in order
  %dqTaken = trikeshed.where %dqSaid : !s64 -> !s64 {
  ^bb0(%dqt: i64):
    %dqtg = func.call @et_gated(%recs, %dqt, %cutAt) : (!llvm.ptr, i64, i32) -> i1
    %dqtk = trikeshed.bisect %dqHeld, %dqt : !s64, i64 -> index
    %dqtk64 = arith.index_cast %dqtk : index to i64
    %dqtn = arith.cmpi slt, %dqtk64, %c0 : i64
    %dqtt = arith.andi %dqtg, %dqtn : i1
    trikeshed.yield %dqtt : i1
  }
  %dqRun = trikeshed.where %dqHeld : !s64 -> !s64 {
  ^bb0(%dqu: i64):
    %dqug = func.call @et_gated(%recs, %dqu, %cutAt) : (!llvm.ptr, i64, i32) -> i1
    trikeshed.yield %dqug : i1
  }
  %dqNt = trikeshed.size %dqTaken : !s64
  %dqNt64 = arith.index_cast %dqNt : index to i64
  %dqm1 = arith.constant -1 : i64
  %dqdg = memref.get_global @et_dup : memref<27xi8>
  %dqdup = trikeshed.text %dqdg : memref<27xi8> -> !s
  %i26 = arith.constant 26 : index
  %dqOpen = trikeshed.slice %dqdup[%z, %one] : !s -> !s
  %dqRest = trikeshed.slice %dqdup[%one, %i26] : !s -> !s
  %all, %where = trikeshed.combineAll %ni : !s, !coords {
  ^bb0(%r: index):
    %kind = func.call @et_word(%recs, %r, %c0) : (!llvm.ptr, index, i64) -> i64
    %mp = func.call @et_word(%recs, %r, %c1) : (!llvm.ptr, index, i64) -> i64
    %mn = func.call @et_word(%recs, %r, %c2) : (!llvm.ptr, index, i64) -> i64
    %lp = func.call @et_word(%recs, %r, %c3) : (!llvm.ptr, index, i64) -> i64
    %lnn = func.call @et_word(%recs, %r, %c4) : (!llvm.ptr, index, i64) -> i64
    %hasPos = func.call @et_word(%recs, %r, %c5) : (!llvm.ptr, index, i64) -> i64
    %fp = func.call @et_word(%recs, %r, %c6) : (!llvm.ptr, index, i64) -> i64
    %fn = func.call @et_word(%recs, %r, %c7) : (!llvm.ptr, index, i64) -> i64
    %line = func.call @et_word(%recs, %r, %c8) : (!llvm.ptr, index, i64) -> i64
    %col = func.call @et_word(%recs, %r, %c9) : (!llvm.ptr, index, i64) -> i64
    %indent = func.call @et_word(%recs, %r, %c10) : (!llvm.ptr, index, i64) -> i64
    %with = func.call @et_word(%recs, %r, %c11) : (!llvm.ptr, index, i64) -> i64
    %tp = func.call @et_word(%recs, %r, %c12) : (!llvm.ptr, index, i64) -> i64
    %tn = func.call @et_word(%recs, %r, %c13) : (!llvm.ptr, index, i64) -> i64
    %k0 = arith.cmpi eq, %kind, %c0 : i64
    %k1raw = arith.cmpi eq, %kind, %c1 : i64
    %k2raw = arith.cmpi eq, %kind, %c2 : i64
    %k3 = arith.cmpi eq, %kind, %c3 : i64
    // the error after traces is the error alone when none printed
    %k2 = arith.andi %k2raw, %any : i1
    %alone = arith.xori %k2raw, %k2 : i1
    %k1 = arith.ori %k1raw, %alone : i1
    // what prints: a trace by the walk's rule, the header when a trace does, the note when one was cut, the rest always.
    // A trace weighed prints when it is taken, or held in a run of 5 or fewer; the first of a longer run prints the
    // run's one line, "(N duplicate frames omitted)", where Nix prints it (nothing else prints between)
    %k4 = arith.cmpi eq, %kind, %c4 : i64
    %true = arith.constant true
    %dqr64 = arith.index_cast %r : index to i64
    %dqSaidR = func.call @et_said(%recs, %dqr64) : (!llvm.ptr, i64) -> i1
    %dqG0 = func.call @et_gated(%recs, %dqr64, %cutAt) : (!llvm.ptr, i64, i32) -> i1
    %dqG = arith.andi %dqSaidR, %dqG0 : i1
    %dqhk = trikeshed.bisect %dqHeld, %dqr64 : !s64, i64 -> index
    %dqhk64 = arith.index_cast %dqhk : index to i64
    %dqIsHeld = arith.cmpi sge, %dqhk64, %c0 : i64
    %dqti = trikeshed.bisect %dqTaken, %dqr64 : !s64, i64 -> index
    %dqtins = func.call @et_ins(%dqti) : (index) -> i64
    %dqtinsI = arith.index_cast %dqtins : i64 to index
    %dqHasPrev = arith.cmpi sgt, %dqtins, %c0 : i64
    %dqPrev = scf.if %dqHasPrev -> (i64) {
      %dqpi = arith.subi %dqtinsI, %one : index
      %dqpv = trikeshed.at %dqTaken[%dqpi] : !s64, index -> i64
      scf.yield %dqpv : i64
    } else {
      scf.yield %dqm1 : i64
    }
    %dqHasNext = arith.cmpi slt, %dqtins, %dqNt64 : i64
    %dqNext = scf.if %dqHasNext -> (i64) {
      %dqnv = trikeshed.at %dqTaken[%dqtinsI] : !s64, index -> i64
      scf.yield %dqnv : i64
    } else {
      scf.yield %n : i64
    }
    %dqrsB = trikeshed.bisect %dqRun, %dqPrev : !s64, i64 -> index
    %dqreB = trikeshed.bisect %dqRun, %dqNext : !s64, i64 -> index
    %dqriB = trikeshed.bisect %dqRun, %dqr64 : !s64, i64 -> index
    %dqrs = func.call @et_ins(%dqrsB) : (index) -> i64
    %dqre = func.call @et_ins(%dqreB) : (index) -> i64
    %dqri = arith.index_cast %dqriB : index to i64
    %dqLen = arith.subi %dqre, %dqrs : i64
    %dqFirst = arith.cmpi eq, %dqri, %dqrs : i64
    %dqBig = arith.cmpi ugt, %dqLen, %c5 : i64
    %dqFew = arith.xori %dqBig, %true : i1
    %dqTakenR = arith.xori %dqIsHeld, %true : i1
    %dqS1 = arith.ori %dqTakenR, %dqFew : i1
    %dqS2 = arith.ori %dqS1, %dqFirst : i1
    %shownT = arith.andi %dqG, %dqS2 : i1
    %dqD1 = arith.andi %dqG, %dqIsHeld : i1
    %dqD2 = arith.andi %dqD1, %dqBig : i1
    %isDup = arith.andi %dqD2, %dqFirst : i1
    %notDup = arith.xori %isDup, %true : i1
    %p0 = arith.select %k0, %shownT, %true : i1
    %p4 = arith.select %k4, %any, %p0 : i1
    // a note (kind 5) leads and ends as a trace does, with no "… " and no position; a line after the error (kind 6, Nix's
    // "Did you mean ...?") leads as a note does and ends with nothing
    %k5 = arith.cmpi eq, %kind, %c5 : i64
    %k05 = arith.ori %k0, %k5 : i1
    %c6k = arith.constant 6 : i64
    %k6 = arith.cmpi eq, %kind, %c6k : i64
    %k056 = arith.ori %k05, %k6 : i1
    %prints = arith.select %k5, %wasCut, %p4 : i1
    // the lead: "\n       " "… " (0), "error: " (1), "\n       error: " (2), label ": " (3), "error:" (4), "\n       " (5, 6)
    %as01 = arith.select %k056, %z, %eight : index
    %as = arith.select %k2, %z, %as01 : index
    %al0 = arith.select %k056, %eight, %six : index
    %al1 = arith.select %k1, %seven, %al0 : index
    %al = arith.select %k2, %i15, %al1 : index
    %leadBlob = trikeshed.slice %blob[%as, %al] : !s -> !s
    %lpp = llvm.inttoptr %lp : i64 to !llvm.ptr
    %labd = func.call @et_desc(%lpp, %lnn) : (!llvm.ptr, i64) -> !d
    %labm = builtin.unrealized_conversion_cast %labd : !d to !m
    %label = builtin.unrealized_conversion_cast %labm : !m to !s
    %leadA = arith.select %k3, %label, %leadBlob : !s
    %bs = arith.select %k0, %i15, %i13 : index
    %k0nd = arith.andi %k0, %notDup : i1
    %bl0 = arith.select %k0nd, %four, %z : index
    %bl = arith.select %k3, %two, %bl0 : index
    %leadB = trikeshed.slice %blob[%bs, %bl] : !s -> !s
    // the message as Nix prints it, indent(chomp(text)): its trailing blanks dropped, each line after its first under the
    // lead's width, every line chomped (one left empty gets no indent).  A message that ends in ESC ends inside an argument
    // HintFmt colored, whose reset Nix filters out only after chomping: the ESC does not print, nothing before it is
    // chomped, and its last line keeps the indent even when empty
    %mpp = llvm.inttoptr %mp : i64 to !llvm.ptr
    %msgd = func.call @et_desc(%mpp, %mn) : (!llvm.ptr, i64) -> !d
    %msgm = builtin.unrealized_conversion_cast %msgd : !d to !m
    %msg = builtin.unrealized_conversion_cast %msgm : !m to !s
    %step = arith.index_cast %indent : i64 to index
    %mni = arith.index_cast %mn : i64 to index
    %midx = trikeshed.series %mni : !s64 {
    ^bb0(%q: index):
      %q64 = arith.index_cast %q : index to i64
      trikeshed.yield %q64 : i64
    }
    %hasMsg = arith.cmpi ugt, %mn, %c0 : i64
    %lastAt = arith.select %hasMsg, %mn, %c1 : i64
    %lastAt1 = arith.subi %lastAt, %c1 : i64
    %lastI = arith.index_cast %lastAt1 : i64 to index
    %lastCh = scf.if %hasMsg -> (i8) {
      %lc = trikeshed.at %msg[%lastI] : !s, index -> i8
      scf.yield %lc : i8
    } else {
      %nul = arith.constant 0 : i8
      scf.yield %nul : i8
    }
    %escc = arith.constant 27 : i8
    %keepEnd = arith.cmpi eq, %lastCh, %escc : i8
    %chompEnd = trikeshed.fold %midx, %c0 : !s64, i64 -> i64 {
    ^bb0(%acc: i64, %j: i64):
      %ji = arith.index_cast %j : i64 to index
      %ch = trikeshed.at %msg[%ji] : !s, index -> i8
      %blank = func.call @et_blank(%ch) : (i8) -> i1
      %j1 = arith.addi %j, %c1 : i64
      %nacc = arith.select %blank, %acc, %j1 : i64
      trikeshed.yield %nacc : i64
    }
    %mend = arith.select %keepEnd, %lastAt1, %chompEnd : i64
    %mnls = trikeshed.where %midx : !s64 -> !s64 {
    ^bb0(%j: i64):
      %ji = arith.index_cast %j : i64 to index
      %ch = trikeshed.at %msg[%ji] : !s, index -> i8
      %is = arith.cmpi eq, %ch, %nlc : i8
      %in = arith.cmpi ult, %j, %mend : i64
      %inLine = arith.andi %is, %in : i1
      trikeshed.yield %inLine : i1
    }
    %mnnl = trikeshed.size %mnls : !s64
    %msegs = arith.addi %mnnl, %one : index
    %body, %bwhere = trikeshed.combineAll %msegs : !s, !coords {
    ^bb0(%k: index):
      %first = arith.cmpi eq, %k, %z : index
      %km1 = arith.subi %k, %one : index
      %start = scf.if %first -> (i64) {
        scf.yield %c0 : i64
      } else {
        %pp = trikeshed.at %mnls[%km1] : !s64, index -> i64
        %pp1 = arith.addi %pp, %c1 : i64
        scf.yield %pp1 : i64
      }
      %ended = arith.cmpi ult, %k, %mnnl : index
      %stop = scf.if %ended -> (i64) {
        %nx = trikeshed.at %mnls[%k] : !s64, index -> i64
        scf.yield %nx : i64
      } else {
        scf.yield %mend : i64
      }
      %len = arith.subi %stop, %start : i64
      %starti = arith.index_cast %start : i64 to index
      %leni = arith.index_cast %len : i64 to index
      %seg = trikeshed.slice %msg[%starti, %leni] : !s -> !s
      // chomped: up to its last byte that is not blank, unless it is the colored argument's last line
      %sidx = trikeshed.series %leni : !s64 {
      ^bb0(%q: index):
        %q64 = arith.index_cast %q : index to i64
        trikeshed.yield %q64 : i64
      }
      %clen = trikeshed.fold %sidx, %c0 : !s64, i64 -> i64 {
      ^bb0(%acc: i64, %j: i64):
        %ji = arith.index_cast %j : i64 to index
        %ch = trikeshed.at %seg[%ji] : !s, index -> i8
        %blank = func.call @et_blank(%ch) : (i8) -> i1
        %j1 = arith.addi %j, %c1 : i64
        %nacc = arith.select %blank, %acc, %j1 : i64
        trikeshed.yield %nacc : i64
      }
      %isLast = arith.xori %ended, %true : i1
      %keep = arith.andi %isLast, %keepEnd : i1
      %kl = arith.select %keep, %len, %clen : i64
      %kli = arith.index_cast %kl : i64 to index
      %shown = trikeshed.slice %seg[%z, %kli] : !s -> !s
      %some0 = arith.cmpi ugt, %kl, %c0 : i64
      %some = arith.ori %some0, %keep : i1
      %notFirst = arith.xori %first, %true : i1
      %nln = arith.select %notFirst, %one, %z : index
      %nlp = trikeshed.slice %nlw[%z, %nln] : !s -> !s
      %indOn = arith.andi %notFirst, %some : i1
      %indn = arith.select %indOn, %step, %z : index
      %tail = trikeshed.series %indn : !s {
      ^bb0(%q: index):
        trikeshed.yield %spc : i8
      }
      %part = trikeshed.combine %nlp, %tail, %shown : !s, !s, !s -> !s
      trikeshed.yield %part : !s
    }
    // a first line left empty: Nix chomps the lead's space with it ("error:", "…")
    %anyNl = arith.cmpi ugt, %mnnl, %z : index
    %fstop = scf.if %anyNl -> (i64) {
      %f0 = trikeshed.at %mnls[%z] : !s64, index -> i64
      scf.yield %f0 : i64
    } else {
      scf.yield %mend : i64
    }
    %flen = trikeshed.fold %midx, %c0 : !s64, i64 -> i64 {
    ^bb0(%acc: i64, %j: i64):
      %ji = arith.index_cast %j : i64 to index
      %ch = trikeshed.at %msg[%ji] : !s, index -> i8
      %blank = func.call @et_blank(%ch) : (i8) -> i1
      %inF = arith.cmpi ult, %j, %fstop : i64
      %solid = arith.xori %blank, %true : i1
      %counts = arith.andi %solid, %inF : i1
      %j1 = arith.addi %j, %c1 : i64
      %nacc = arith.select %counts, %j1, %acc : i64
      trikeshed.yield %nacc : i64
    }
    %fe0 = arith.cmpi eq, %flen, %c0 : i64
    %oneLine = arith.xori %anyNl, %true : i1
    %fkept = arith.andi %keepEnd, %oneLine : i1
    %fkept1 = arith.xori %fkept, %true : i1
    %fempty = arith.andi %fe0, %fkept1 : i1
    %k12 = arith.ori %k1, %k2 : i1
    %trimA = arith.andi %fempty, %k12 : i1
    %tA = arith.select %trimA, %one, %z : index
    %al2 = arith.subi %al, %tA : index
    %leadBlob2 = trikeshed.slice %blob[%as, %al2] : !s -> !s
    %leadA2 = arith.select %k3, %label, %leadBlob2 : !s
    %trimB = arith.andi %fempty, %k0nd : i1
    %tB = arith.select %trimB, %one, %z : index
    %bl2 = arith.subi %bl, %tB : index
    %leadB2 = trikeshed.slice %blob[%bs, %bl2] : !s -> !s
    // [pos]: "\n" indent "at " file ":" line ":" col ":", then the code lines (none for a run's line)
    %has0 = arith.cmpi ne, %hasPos, %c0 : i64
    %has = arith.andi %has0, %notDup : i1
    %ind = arith.index_cast %indent : i64 to index
    %spaces = trikeshed.series %ind : !s {
    ^bb0(%k: index):
      trikeshed.yield %spc : i8
    }
    %atw = trikeshed.slice %blob[%i19, %three] : !s -> !s
    // a trace's "at" sits under its "… ", two spaces in (Nix's ellipsisIndent); its code lines and caret do not
    %atn = arith.select %k0, %two, %z : index
    %atpad = trikeshed.slice %blob[%one, %atn] : !s -> !s
    %fpp = llvm.inttoptr %fp : i64 to !llvm.ptr
    %fd = func.call @et_desc(%fpp, %fn) : (!llvm.ptr, i64) -> !d
    %fm = builtin.unrealized_conversion_cast %fd : !d to !m
    %fw = builtin.unrealized_conversion_cast %fm : !m to !s
    %colon = trikeshed.slice %blob[%i22, %one] : !s -> !s
    %lnd = func.call @et_ndigits(%line) : (i64) -> index
    %ldig = trikeshed.series %lnd : !s {
    ^bb0(%k: index):
      %ch = func.call @et_digit(%line, %lnd, %k) : (i64, index, index) -> i8
      trikeshed.yield %ch : i8
    }
    %cnd = func.call @et_ndigits(%col) : (i64) -> index
    %cdig = trikeshed.series %cnd : !s {
    ^bb0(%k: index):
      %ch = func.call @et_digit(%col, %cnd, %k) : (i64, index, index) -> i8
      trikeshed.yield %ch : i8
    }
    %head0 = trikeshed.combine %nlw, %spaces, %atpad, %atw, %fw, %colon, %ldig, %colon, %cdig, %colon : !s, !s, !s, !s, !s, !s, !s, !s, !s, !s -> !s
    %head = arith.select %has, %head0, %empty : !s
    // the code lines: four slots (line-1, line, the caret, line+1), each empty when it does not print
    %tpp = llvm.inttoptr %tp : i64 to !llvm.ptr
    %td = func.call @et_desc(%tpp, %tn) : (!llvm.ptr, i64) -> !d
    %tm = builtin.unrealized_conversion_cast %td : !d to !m
    %tx = builtin.unrealized_conversion_cast %tm : !m to !s
    %w0 = arith.cmpi ne, %with, %c0 : i64
    %w = arith.andi %w0, %has : i1
    %tnv = arith.select %w, %tn, %c0 : i64
    %tni = arith.index_cast %tnv : i64 to index
    %idx = trikeshed.series %tni : !s64 {
    ^bb0(%q: index):
      %q64 = arith.index_cast %q : index to i64
      trikeshed.yield %q64 : i64
    }
    // the line ends, as Nix's LinesIterator has them: each '\n', and a '\r' that no '\n' follows ("\r\n" ends one line, at
    // its '\n'; the '\r' left on the line is chomped below)
    %nls = trikeshed.where %idx : !s64 -> !s64 {
    ^bb0(%j: i64):
      %ji = arith.index_cast %j : i64 to index
      %ch = trikeshed.at %tx[%ji] : !s, index -> i8
      %is = arith.cmpi eq, %ch, %nlc : i8
      %cr = arith.constant 13 : i8
      %isCr = arith.cmpi eq, %ch, %cr : i8
      %j1 = arith.addi %j, %c1 : i64
      %more = arith.cmpi ult, %j1, %tnv : i64
      %crlf = scf.if %more -> (i1) {
        %j1i = arith.index_cast %j1 : i64 to index
        %nc = trikeshed.at %tx[%j1i] : !s, index -> i8
        %isLf = arith.cmpi eq, %nc, %nlc : i8
        scf.yield %isLf : i1
      } else {
        %no = arith.constant false
        scf.yield %no : i1
      }
      %yes = arith.constant true
      %lone0 = arith.xori %crlf, %yes : i1
      %lone = arith.andi %isCr, %lone0 : i1
      %ends = arith.ori %is, %lone : i1
      trikeshed.yield %ends : i1
    }
    %nnl = trikeshed.size %nls : !s64
    %nnl64 = arith.index_cast %nnl : index to i64
    %nlines = arith.addi %nnl64, %c1 : i64
    %slots = arith.select %w, %four, %z : index
    %ind1 = arith.addi %ind, %one : index
    %lineHas = arith.cmpi uge, %line, %c1 : i64
    %lineIn = arith.cmpi ule, %line, %nlines : i64
    %lineOk = arith.andi %lineHas, %lineIn : i1
    %colPos = arith.cmpi ugt, %col, %c0 : i64
    %caretOk = arith.andi %lineOk, %colPos : i1
    %coli = arith.index_cast %col : i64 to index
    %lines, %lwhere = trikeshed.combineAll %slots : !s, !coords {
    ^bb0(%k: index):
      %k64 = arith.index_cast %k : index to i64
      %isCaret = arith.cmpi eq, %k, %two : index
      %isLast = arith.cmpi eq, %k, %three : index
      // the line of this slot: line-1, line, -, line+1
      %kk = arith.select %isLast, %c2, %k64 : i64
      %lnp = arith.addi %line, %kk : i64
      %ln = arith.subi %lnp, %c1 : i64
      %lnHas = arith.cmpi uge, %ln, %c1 : i64
      %lnIn = arith.cmpi ule, %ln, %nlines : i64
      %lnOk0 = arith.andi %lnHas, %lnIn : i1
      %notCaret = arith.cmpi ne, %k, %two : index
      %lnOk = arith.andi %lnOk0, %notCaret : i1
      // its window: after newline ln-2 (or from 0) up to newline ln-1 (or the end); empty when it does not print
      %lnS = arith.select %lnOk, %ln, %c1 : i64
      %first = arith.cmpi eq, %lnS, %c1 : i64
      %pv = arith.subi %lnS, %c2 : i64
      %pvi = arith.index_cast %pv : i64 to index
      %start = scf.if %first -> (i64) {
        scf.yield %c0 : i64
      } else {
        %pn = trikeshed.at %nls[%pvi] : !s64, index -> i64
        %pn1 = arith.addi %pn, %c1 : i64
        scf.yield %pn1 : i64
      }
      %hasEnd = arith.cmpi ule, %lnS, %nnl64 : i64
      %ei64 = arith.subi %lnS, %c1 : i64
      %ei = arith.index_cast %ei64 : i64 to index
      %stop = scf.if %hasEnd -> (i64) {
        %nn = trikeshed.at %nls[%ei] : !s64, index -> i64
        scf.yield %nn : i64
      } else {
        scf.yield %tnv : i64
      }
      %len0 = arith.subi %stop, %start : i64
      %len = arith.select %lnOk, %len0, %c0 : i64
      %starti = arith.index_cast %start : i64 to index
      %leni = arith.index_cast %len : i64 to index
      %lbody = trikeshed.slice %tx[%starti, %leni] : !s -> !s
      // chomped: up to its last byte that is not ' ' '\t' '\n' '\r'
      %bidx = trikeshed.series %leni : !s64 {
      ^bb0(%q: index):
        %q64 = arith.index_cast %q : index to i64
        trikeshed.yield %q64 : i64
      }
      %keep = trikeshed.fold %bidx, %c0 : !s64, i64 -> i64 {
      ^bb0(%acc: i64, %j: i64):
        %ji = arith.index_cast %j : i64 to index
        %ch = trikeshed.at %lbody[%ji] : !s, index -> i8
        %blank = func.call @et_blank(%ch) : (i8) -> i1
        %j1 = arith.addi %j, %c1 : i64
        %nacc = arith.select %blank, %acc, %j1 : i64
        trikeshed.yield %nacc : i64
      }
      %keepi = arith.index_cast %keep : i64 to index
      %shown = trikeshed.slice %lbody[%z, %keepi] : !s -> !s
      %some = arith.cmpi ugt, %keep, %c0 : i64
      %sepn = arith.select %some, %one, %z : index
      %sep = trikeshed.slice %blob[%i14, %sepn] : !s -> !s
      // "%5u": the number right-aligned in five columns, wider when it has more digits
      %lnum = arith.select %lnOk, %ln, %c0 : i64
      %nd = func.call @et_ndigits(%lnum) : (i64) -> index
      %short = arith.cmpi ult, %nd, %five : index
      %gap = arith.subi %five, %nd : index
      %padn = arith.select %short, %gap, %z : index
      %padw = arith.addi %ind1, %padn : index
      %lead = trikeshed.series %padw : !s {
      ^bb0(%q: index):
        trikeshed.yield %spc : i8
      }
      %num = trikeshed.series %nd : !s {
      ^bb0(%q: index):
        %ch = func.call @et_digit(%lnum, %nd, %q) : (i64, index, index) -> i8
        trikeshed.yield %ch : i8
      }
      %bar = trikeshed.slice %blob[%i23, %one] : !s -> !s
      %lineText = trikeshed.combine %nlw, %lead, %num, %bar, %sep, %shown : !s, !s, !s, !s, !s, !s -> !s
      // the caret: "\n" indent "      |" col spaces "^"
      %cbar = trikeshed.slice %blob[%i24, %seven] : !s -> !s
      %ccol = trikeshed.series %coli : !s {
      ^bb0(%q: index):
        trikeshed.yield %spc : i8
      }
      %hat = trikeshed.slice %blob[%i31, %one] : !s -> !s
      %caret = trikeshed.combine %nlw, %spaces, %cbar, %ccol, %hat : !s, !s, !s, !s, !s -> !s
      %lineOr = arith.select %lnOk, %lineText, %empty : !s
      %caretOr = arith.select %caretOk, %caret, %empty : !s
      %part = arith.select %isCaret, %caretOr, %lineOr : !s
      trikeshed.yield %part : !s
    }
    // a trace and a note end their line
    %trl = arith.select %k05, %one, %z : index
    %trailer = trikeshed.slice %blob[%z, %trl] : !s -> !s
    // a run's line: "(" N " duplicate frames omitted)"
    %dqnd = func.call @et_ndigits(%dqLen) : (i64) -> index
    %dqdig = trikeshed.series %dqnd : !s {
    ^bb0(%dqk: index):
      %dqch = func.call @et_digit(%dqLen, %dqnd, %dqk) : (i64, index, index) -> i8
      trikeshed.yield %dqch : i8
    }
    %dqText = trikeshed.combine %dqOpen, %dqdig, %dqRest : !s, !s, !s -> !s
    %body2 = arith.select %isDup, %dqText, %body : !s
    %rec0 = trikeshed.combine %leadA2, %leadB2, %body2, %head, %lines, %trailer : !s, !s, !s, !s, !s, !s -> !s
    %rec = arith.select %prints, %rec0, %empty : !s
    trikeshed.yield %rec : !s
  }
  %sz = trikeshed.size %all : !s
  %sz64 = arith.index_cast %sz : index to i64
  %fits = arith.cmpi ule, %sz64, %cap : i64
  scf.if %fits {
    %om = func.call @et_desc(%into, %sz64) : (!llvm.ptr, i64) -> !d
    %omm = builtin.unrealized_conversion_cast %om : !d to !m
    %end = trikeshed.drain %all, %omm : !s, !m -> index
  }
  return %sz64 : i64
}

// nixstore::jsonFloat (lib/Store/StorePaths.cpp) hollowed into the TrikeShed dialect: a float as Nix 2.35.4's toJSON
// writes it, nlohmann::json's dump (detail/conversions/to_chars.hpp): grisu2's digits and decimal exponent, then
// format_buffer's layout.  grisu2 is not always the shortest round-tripping reading (5e22 is 4.9999999999999996e+22,
// 1e23 9.999999999999999e+22), so its own steps are here: compute_boundaries, the cached power of ten, diyfp::mul
// (the upper 64 bits of the product, rounded half up), grisu2_digit_gen (the integral part's digits, then the
// fraction's) and grisu2_round.  The text is one combine of slices drained once:
//   sign, a literal, zeros, digits, zeros, a literal, digits, a literal, the exponent's digits
// each case of format_buffer choosing the slices' extents:
//   k <= n <= 15        digits[0,k] zeros[n-k] ".0"
//   0 < n <= 15         digits[0,n] "." digits[n,k-n]
//   -4 < n <= 0         "0." zeros[-n] digits[0,k]
//   otherwise           digits[0,1] ["." digits[1,k-1]] "e+"/"e-" ["0"] |n-1|
// with k the digits grisu2 made and n the decimal exponent + k.  NaN and the infinities are "null", the zeros "0.0" /
// "-0.0".  The digits are written at `into` + 40, past the longest text, so the drain never reads what it wrote.
!b = !trikeshed.series<i8>
!s64 = !trikeshed.series<i64>
!m = memref<?xi8, strided<[1], offset: ?>>
!d = !llvm.struct<(ptr, ptr, i64, array<1 x i64>, array<1 x i64>)>

// "-.00.e+0e-0null-0.0": "-" 0, "." 1, ".0" 1+2, "0." 3+2, "e+0" 5, "e-0" 8, "null" 11, "-0.0" 15, "0.0" 16
memref.global "private" constant @jf_lits : memref<19xi8> = dense<"0x2d2e30302e652b30652d306e756c6c2d302e30">
memref.global "private" constant @jf_zeros : memref<24xi8> = dense<48>

// grisu2's cached powers c = f * 2^e ~= 10^k, k = -300 + 8 i (to_chars.hpp's kCachedPowers): f, then e
llvm.mlir.global internal constant @jf_cf(dense<[-6093090917745768758, -38366372719436721, -4731433901725329908, -8228041688891786180, -3219690930897053053, -7101705404292871755, -1541319077368263733, -5851220927660403859, -9062348037703676329, -4462904269766699465, -8027971522334779313, -2921563150702462265, -6879582898840692748, -1210330751515841307, -5604615407819967858, -8878612607581929669, -4189117143640191558, -7823984217374209642, -2617598379430861436, -6653111496142234890, -872862063775190746, -5353181642124984136, -8691279853972075893, -3909969587797413805, -7616003081050118571, -2307682335666372931, -6422206049907525489, -528786136287117932, -5096825099203863601, -8500279345513818773, -3625356651333078602, -7403949918844649556, -1991698500497491194, -6186779746782440749, -177973607073265138, -4835449396872013077, -8305539271883716404, -3335171328526686932, -7187745005283311616, -1669528073709551616, -5946744073709551616, -9133518327554766460, -4568956265895094861, -8106986416796705680, -3039304518611664792, -6967307053960650171, -1341049929119499481, -5702008784649933400, -8951176327949752869, -4297245513042813542, -7904546130479028392, -2737644984756826646, -6742553186979055798, -1006140569036166267, -5452481866653427593, -8765264286586255934, -4020214983419339459, -7698142301602209613, -2430079312244744221, -6513398903789220827, -664674077828931748, -5198069505264599346, -8575712306248138270, -3737760522056206171, -7487697328667536417, -2116491865831296966, -6279758049420528746, -316522074587315140, -4938676049251384304, -8382449121214030822, -3449775934753242068, -7273132090830278359, -1796764746270372707, -6041542782089432023, -9204148869281624187, -4674203974643163859, -8185402070463610993, -3156152948152813503, -7054365918152680535]> : tensor<79xi64>) {addr_space = 0 : i32} : !llvm.array<79 x i64>
llvm.mlir.global internal constant @jf_ce(dense<[-1060, -1034, -1007, -980, -954, -927, -901, -874, -847, -821, -794, -768, -741, -715, -688, -661, -635, -608, -582, -555, -529, -502, -475, -449, -422, -396, -369, -343, -316, -289, -263, -236, -210, -183, -157, -130, -103, -77, -50, -24, 3, 30, 56, 83, 109, 136, 162, 189, 216, 242, 269, 295, 322, 348, 375, 402, 428, 455, 481, 508, 534, 561, 588, 614, 641, 667, 694, 720, 747, 774, 800, 827, 853, 880, 907, 933, 960, 986, 1013]> : tensor<79xi64>) {addr_space = 0 : i32} : !llvm.array<79 x i64>

func.func private @jf_desc(%p: !llvm.ptr, %n: i64) -> !d {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %u = llvm.mlir.undef : !d
  %a = llvm.insertvalue %p, %u[0] : !d
  %bb = llvm.insertvalue %p, %a[1] : !d
  %c = llvm.insertvalue %c0, %bb[2] : !d
  %e = llvm.insertvalue %n, %c[3, 0] : !d
  %f = llvm.insertvalue %c1, %e[4, 0] : !d
  return %f : !d
}

// the literal at [off, off + len) drained into `into`: its length
func.func private @jf_lit(%off: index, %len: index, %into: !llvm.ptr) -> i64 {
  %g = memref.get_global @jf_lits : memref<19xi8>
  %lits = trikeshed.text %g : memref<19xi8> -> !b
  %s = trikeshed.slice %lits[%off, %len] : !b -> !b
  %n = arith.index_cast %len : index to i64
  %od = func.call @jf_desc(%into, %n) : (!llvm.ptr, i64) -> !d
  %om = builtin.unrealized_conversion_cast %od : !d to !m
  %end = trikeshed.drain %s, %om : !b, !m -> index
  return %n : i64
}

// ---- grisu2 (to_chars.hpp's dtoa_impl), for a finite positive double ----

// diyfp::mul's significand: the upper 64 bits of x * y, rounded half up
func.func private @jf_mul(%x: i64, %y: i64) -> i64 {
  %lo, %hi = arith.mului_extended %x, %y : i64
  %c63 = arith.constant 63 : i64
  %r = arith.shrui %lo, %c63 : i64
  %h = arith.addi %hi, %r : i64
  return %h : i64
}
// the digit '0' + d at buf[i]
func.func private @jf_put(%buf: !llvm.ptr, %i: i64, %d: i64) {
  %c48 = arith.constant 48 : i64
  %ch = arith.addi %d, %c48 : i64
  %b = arith.trunci %ch : i64 to i8
  %p = llvm.getelementptr %buf[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %b, %p : i8, !llvm.ptr
  return
}
// grisu2_round: the last digit decremented while that brings buf * 10^k closer to w and keeps it in [M-, M+]
func.func private @jf_round(%buf: !llvm.ptr, %len: i64, %dist: i64, %delta: i64, %rest0: i64, %ten: i64) {
  %c1 = arith.constant 1 : i64
  %one8 = arith.constant 1 : i8
  %last = arith.subi %len, %c1 : i64
  %p = llvm.getelementptr %buf[%last] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %r = scf.while (%rest = %rest0) : (i64) -> i64 {
    %a = arith.cmpi ult, %rest, %dist : i64
    %dr = arith.subi %delta, %rest : i64
    %b = arith.cmpi uge, %dr, %ten : i64
    %rt = arith.addi %rest, %ten : i64
    %c1a = arith.cmpi ult, %rt, %dist : i64
    %lhs = arith.subi %dist, %rest : i64
    %rhs = arith.subi %rt, %dist : i64
    %c1b = arith.cmpi ugt, %lhs, %rhs : i64
    %c = arith.ori %c1a, %c1b : i1
    %ab = arith.andi %a, %b : i1
    %go = arith.andi %ab, %c : i1
    scf.condition(%go) %rest : i64
  } do {
  ^bb0(%rest1: i64):
    %ch = llvm.load %p : !llvm.ptr -> i8
    %ch1 = arith.subi %ch, %one8 : i8
    llvm.store %ch1, %p : i8, !llvm.ptr
    %rest2 = arith.addi %rest1, %ten : i64
    scf.yield %rest2 : i64
  }
  return
}
// grisu2 of v > 0: its digits into buf, (how many, the decimal exponent): v ~= buf * 10^exponent
func.func private @jf_grisu2(%v: f64, %buf: !llvm.ptr) -> (i64, i64) {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %c4 = arith.constant 4 : i64
  %c10 = arith.constant 10 : i64
  %c52 = arith.constant 52 : i64
  %c64 = arith.constant 64 : i64
  %hidden = arith.constant 4503599627370496 : i64
  %fmask = arith.constant 4503599627370495 : i64
  %kbias = arith.constant 1075 : i64
  %kminexp = arith.constant -1074 : i64
  // compute_boundaries: v = f * 2^e, m+ = (2f + 1) * 2^(e-1), m- below it, as diyfps normalized to m+'s exponent
  %bits = arith.bitcast %v : f64 to i64
  %E = arith.shrui %bits, %c52 : i64
  %F = arith.andi %bits, %fmask : i64
  %den = arith.cmpi eq, %E, %c0 : i64
  %fn = arith.addi %F, %hidden : i64
  %en = arith.subi %E, %kbias : i64
  %vf = arith.select %den, %F, %fn : i64
  %ve = arith.select %den, %kminexp, %en : i64
  %F0 = arith.cmpi eq, %F, %c0 : i64
  %E1 = arith.cmpi ugt, %E, %c1 : i64
  %closer = arith.andi %F0, %E1 : i1
  %v2 = arith.muli %vf, %c2 : i64
  %mpf = arith.addi %v2, %c1 : i64
  %mpe = arith.subi %ve, %c1 : i64
  %v4 = arith.muli %vf, %c4 : i64
  %mmf4 = arith.subi %v4, %c1 : i64
  %mme2 = arith.subi %ve, %c2 : i64
  %mmf2 = arith.subi %v2, %c1 : i64
  %mmf = arith.select %closer, %mmf4, %mmf2 : i64
  %mme = arith.select %closer, %mme2, %mpe : i64
  %lzp = "llvm.intr.ctlz"(%mpf) <{is_zero_poison = false}> : (i64) -> i64
  %wpf = arith.shli %mpf, %lzp : i64
  %wpe = arith.subi %mpe, %lzp : i64
  %dm = arith.subi %mme, %wpe : i64
  %wmf = arith.shli %mmf, %dm : i64
  %lzv = "llvm.intr.ctlz"(%vf) <{is_zero_poison = false}> : (i64) -> i64
  %wf = arith.shli %vf, %lzv : i64
  // the cached power for m+'s exponent: k = ceil((alpha - e - 1) log10 2), its index (k + 307) / 8
  %fa = arith.constant -61 : i64
  %f = arith.subi %fa, %wpe : i64
  %l2 = arith.constant 78913 : i64
  %fl = arith.muli %f, %l2 : i64
  %two18 = arith.constant 262144 : i64
  %kq = arith.divsi %fl, %two18 : i64
  %fpos = arith.cmpi sgt, %f, %c0 : i64
  %fposi = arith.extui %fpos : i1 to i64
  %k = arith.addi %kq, %fposi : i64
  %c307 = arith.constant 307 : i64
  %c8 = arith.constant 8 : i64
  %k307 = arith.addi %k, %c307 : i64
  %idx = arith.divsi %k307, %c8 : i64
  %cfp = llvm.mlir.addressof @jf_cf : !llvm.ptr
  %cep = llvm.mlir.addressof @jf_ce : !llvm.ptr
  %cfq = llvm.getelementptr %cfp[%idx] : (!llvm.ptr, i64) -> !llvm.ptr, i64
  %ceq = llvm.getelementptr %cep[%idx] : (!llvm.ptr, i64) -> !llvm.ptr, i64
  %cf = llvm.load %cfq : !llvm.ptr -> i64
  %ce = llvm.load %ceq : !llvm.ptr -> i64
  %i8x = arith.muli %idx, %c8 : i64
  %c300 = arith.constant 300 : i64
  %ck = arith.subi %i8x, %c300 : i64
  // w, M- and M+ scaled by c ~= 10^-k: their exponent e = e(m+) + e(c) + 64 lies in [-60, -32]
  %w = func.call @jf_mul(%wf, %cf) : (i64, i64) -> i64
  %wm = func.call @jf_mul(%wmf, %cf) : (i64, i64) -> i64
  %wp = func.call @jf_mul(%wpf, %cf) : (i64, i64) -> i64
  %ee0 = arith.addi %wpe, %ce : i64
  %ee = arith.addi %ee0, %c64 : i64
  %Mm = arith.addi %wm, %c1 : i64
  %Mp = arith.subi %wp, %c1 : i64
  %dexp0 = arith.subi %c0, %ck : i64
  // grisu2_digit_gen: M+ = p1 + p2 * 2^e, the digits of p1 from the left, then of the fraction p2 * 2^e
  %delta = arith.subi %Mp, %Mm : i64
  %dist = arith.subi %Mp, %w : i64
  %sh = arith.subi %c0, %ee : i64
  %one = arith.shli %c1, %sh : i64
  %mask = arith.subi %one, %c1 : i64
  %p1 = arith.shrui %Mp, %sh : i64
  %p2 = arith.andi %Mp, %mask : i64
  // find_largest_pow10: 10^(kd-1) <= p1 < 10^kd
  %nine = arith.constant 9 : i64
  %lp:2 = scf.while (%pw = %c1, %kd = %c1) : (i64, i64) -> (i64, i64) {
    %more = arith.cmpi ult, %kd, %c10 : i64
    %pw10 = arith.muli %pw, %c10 : i64
    %ge = arith.cmpi uge, %p1, %pw10 : i64
    %go = arith.andi %more, %ge : i1
    scf.condition(%go) %pw, %kd : i64, i64
  } do {
  ^bb0(%pw1: i64, %kd1: i64):
    %pw2 = arith.muli %pw1, %c10 : i64
    %kd2 = arith.addi %kd1, %c1 : i64
    scf.yield %pw2, %kd2 : i64, i64
  }
  cf.br ^int(%lp#1, %p1, %lp#0, %c0 : i64, i64, i64, i64)
^int(%n: i64, %q1: i64, %pow: i64, %len: i64):
  %intmore = arith.cmpi sgt, %n, %c0 : i64
  cf.cond_br %intmore, ^intdigit, ^frac(%p2, %delta, %dist, %c0, %len : i64, i64, i64, i64, i64)
^intdigit:
  %dd = arith.divui %q1, %pow : i64
  %rr = arith.remui %q1, %pow : i64
  func.call @jf_put(%buf, %len, %dd) : (!llvm.ptr, i64, i64) -> ()
  %len1 = arith.addi %len, %c1 : i64
  %n1 = arith.subi %n, %c1 : i64
  %rs = arith.shli %rr, %sh : i64
  %rest = arith.addi %rs, %p2 : i64
  %enough = arith.cmpi ule, %rest, %delta : i64
  cf.cond_br %enough, ^intdone, ^intnext
^intnext:
  %pow1 = arith.divui %pow, %c10 : i64
  cf.br ^int(%n1, %rr, %pow1, %len1 : i64, i64, i64, i64)
^intdone:
  %dexp1 = arith.addi %dexp0, %n1 : i64
  %tenn = arith.shli %pow, %sh : i64
  func.call @jf_round(%buf, %len1, %dist, %delta, %rest, %tenn) : (!llvm.ptr, i64, i64, i64, i64, i64) -> ()
  return %len1, %dexp1 : i64, i64
^frac(%q2: i64, %del: i64, %dis: i64, %m: i64, %flen: i64):
  %q2x = arith.muli %q2, %c10 : i64
  %fd = arith.shrui %q2x, %sh : i64
  %fr = arith.andi %q2x, %mask : i64
  func.call @jf_put(%buf, %flen, %fd) : (!llvm.ptr, i64, i64) -> ()
  %flen1 = arith.addi %flen, %c1 : i64
  %m1 = arith.addi %m, %c1 : i64
  %del1 = arith.muli %del, %c10 : i64
  %dis1 = arith.muli %dis, %c10 : i64
  %fdone = arith.cmpi ule, %fr, %del1 : i64
  cf.cond_br %fdone, ^fracdone, ^frac(%fr, %del1, %dis1, %m1, %flen1 : i64, i64, i64, i64, i64)
^fracdone:
  %dexp2 = arith.subi %dexp0, %m1 : i64
  func.call @jf_round(%buf, %flen1, %dis1, %del1, %fr, %one) : (!llvm.ptr, i64, i64, i64, i64, i64) -> ()
  return %flen1, %dexp2 : i64, i64
}

// The text of d drained into `into` (64 bytes of room: the text, 25 at most, at the start; grisu2's digits, 17 at most,
// at 40).  Returns its length.
func.func @nixstore_ts_jsonfloat(%x: f64, %into: !llvm.ptr) -> i64 {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c40 = arith.constant 40 : i64
  %buf = llvm.getelementptr %into[%c40] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %i0 = arith.constant 0 : index
  %i1 = arith.constant 1 : index
  %i2 = arith.constant 2 : index
  %i3 = arith.constant 3 : index
  %i4 = arith.constant 4 : index
  %zf = arith.constant 0.0 : f64
  %true = arith.constant true
  %inf = arith.constant 0x7FF0000000000000 : f64
  %ninf = arith.constant 0xFFF0000000000000 : f64
  %nan = arith.cmpf uno, %x, %x : f64
  %pinf = arith.cmpf oeq, %x, %inf : f64
  %minf = arith.cmpf oeq, %x, %ninf : f64
  %isinf = arith.ori %pinf, %minf : i1
  %bad = arith.ori %nan, %isinf : i1
  %r = scf.if %bad -> (i64) {
    %i11 = arith.constant 11 : index
    %n = func.call @jf_lit(%i11, %i4, %into) : (index, index, !llvm.ptr) -> i64
    scf.yield %n : i64
  } else {
    %zero = arith.cmpf oeq, %x, %zf : f64
    %r2 = scf.if %zero -> (i64) {
      %bits = arith.bitcast %x : f64 to i64
      %neg0 = arith.cmpi slt, %bits, %c0 : i64
      %i15 = arith.constant 15 : index
      %i16 = arith.constant 16 : index
      %off = arith.select %neg0, %i15, %i16 : index
      %len = arith.select %neg0, %i4, %i3 : index
      %n = func.call @jf_lit(%off, %len, %into) : (index, index, !llvm.ptr) -> i64
      scf.yield %n : i64
    } else {
      // grisu2 of |x|: k digits, n the decimal point's place in them
      %neg = arith.cmpf olt, %x, %zf : f64
      %nx = arith.negf %x : f64
      %ax = arith.select %neg, %nx, %x : f64
      %k64, %dexp = func.call @jf_grisu2(%ax, %buf) : (f64, !llvm.ptr) -> (i64, i64)
      %n = arith.addi %k64, %dexp : i64
      %dgd = func.call @jf_desc(%buf, %k64) : (!llvm.ptr, i64) -> !d
      %dgm = builtin.unrealized_conversion_cast %dgd : !d to !m
      %digits = builtin.unrealized_conversion_cast %dgm : !m to !b
      // format_buffer's cases
      %c15 = arith.constant 15 : i64
      %cm4 = arith.constant -4 : i64
      %nle15 = arith.cmpi sle, %n, %c15 : i64
      %kle = arith.cmpi sle, %k64, %n : i64
      %case1 = arith.andi %kle, %nle15 : i1
      %npos = arith.cmpi sgt, %n, %c0 : i64
      %case2 = arith.andi %npos, %nle15 : i1
      %ngt = arith.cmpi sgt, %n, %cm4 : i64
      %nle0 = arith.cmpi sle, %n, %c0 : i64
      %case3 = arith.andi %ngt, %nle0 : i1
      %k = arith.index_cast %k64 : i64 to index
      %ni = arith.index_cast %n : i64 to index
      %negn = arith.subi %i0, %ni : index
      %kmn = arith.subi %k, %ni : index
      %km1 = arith.subi %k, %i1 : index
      %kgt1 = arith.cmpi sgt, %k, %i1 : index
      // case 4: the exponent e = n - 1, its magnitude's digits
      %e = arith.subi %n, %c1 : i64
      %eneg4 = arith.cmpi slt, %e, %c0 : i64
      %ee = arith.subi %c0, %e : i64
      %ae = arith.select %eneg4, %ee, %e : i64
      %c10 = arith.constant 10 : i64
      %c100 = arith.constant 100 : i64
      %ge10 = arith.cmpi sge, %ae, %c10 : i64
      %ge100 = arith.cmpi sge, %ae, %c100 : i64
      %nd2 = arith.select %ge10, %i2, %i1 : index
      %ndig = arith.select %ge100, %i3, %nd2 : index
      // the nine slices' (offset, count), case by case (1, 2, 3, else 4)
      %i5 = arith.constant 5 : index
      %i8 = arith.constant 8 : index
      %p3off = arith.select %eneg4, %i8, %i5 : index
      %p3len = arith.select %ge10, %i2, %i3 : index
      %d2c4 = arith.select %kgt1, %km1, %i0 : index
      %p2c4 = arith.select %kgt1, %i1, %i0 : index
      // P1: "0." in case 3
      %c3n = arith.xori %case1, %true : i1
      %c3a = arith.xori %case2, %true : i1
      %only3 = arith.andi %c3n, %c3a : i1
      %is3 = arith.andi %only3, %case3 : i1
      %not12 = arith.andi %c3n, %c3a : i1
      %c3x = arith.xori %case3, %true : i1
      %is4 = arith.andi %not12, %c3x : i1
      %is2 = arith.andi %c3n, %case2 : i1
      %p1len = arith.select %is3, %i2, %i0 : index
      %z1len = arith.select %is3, %negn, %i0 : index
      // D1: digits[0, k | n | k | 1]
      %d1a = arith.select %is4, %i1, %k : index
      %d1len = arith.select %is2, %ni, %d1a : index
      %nmk = arith.subi %ni, %k : index
      %z2len2 = arith.select %case1, %nmk, %i0 : index
      // P2: ".0" (1) / "." (2) / "" (3) / "." or "" (4)
      %p2a = arith.select %is4, %p2c4, %i0 : index
      %p2b = arith.select %is2, %i1, %p2a : index
      %p2len = arith.select %case1, %i2, %p2b : index
      // D2: digits[n, k-n] (2) / digits[1, k-1] (4)
      %d2a = arith.select %is4, %d2c4, %i0 : index
      %d2len = arith.select %is2, %kmn, %d2a : index
      %d2o4 = arith.select %is4, %i1, %i0 : index
      %d2o = arith.select %is2, %ni, %d2o4 : index
      %p3l = arith.select %is4, %p3len, %i0 : index
      %xl = arith.select %is4, %ndig, %i0 : index
      %slen = arith.select %neg, %i1, %i0 : index
      %lg = memref.get_global @jf_lits : memref<19xi8>
      %lits = trikeshed.text %lg : memref<19xi8> -> !b
      %zg = memref.get_global @jf_zeros : memref<24xi8>
      %zeros = trikeshed.text %zg : memref<24xi8> -> !b
      %ps = trikeshed.slice %lits[%i0, %slen] : !b -> !b
      %pp1 = trikeshed.slice %lits[%i3, %p1len] : !b -> !b
      %pz1 = trikeshed.slice %zeros[%i0, %z1len] : !b -> !b
      %pd1 = trikeshed.slice %digits[%i0, %d1len] : !b -> !b
      %pz2 = trikeshed.slice %zeros[%i0, %z2len2] : !b -> !b
      %pp2 = trikeshed.slice %lits[%i1, %p2len] : !b -> !b
      %pd2 = trikeshed.slice %digits[%d2o, %d2len] : !b -> !b
      %pp3 = trikeshed.slice %lits[%p3off, %p3l] : !b -> !b
      %px = trikeshed.series %xl : !b {
      ^bb0(%i: index):
        // digit i of ae, most significant first
        %i64 = arith.index_cast %i : index to i64
        %nd64 = arith.index_cast %ndig : index to i64
        %last = arith.subi %nd64, %c1 : i64
        %pw = arith.subi %last, %i64 : i64
        %one = arith.constant 1 : i64
        %ten = arith.constant 10 : i64
        %is0 = arith.cmpi eq, %pw, %c0 : i64
        %is1 = arith.cmpi eq, %pw, %one : i64
        %hund = arith.constant 100 : i64
        %dv1 = arith.select %is1, %ten, %hund : i64
        %div = arith.select %is0, %one, %dv1 : i64
        %q = arith.divui %ae, %div : i64
        %dgt = arith.remui %q, %ten : i64
        %c48 = arith.constant 48 : i64
        %ch = arith.addi %dgt, %c48 : i64
        %b8 = arith.trunci %ch : i64 to i8
        trikeshed.yield %b8 : i8
      }
      %text = trikeshed.combine %ps, %pp1, %pz1, %pd1, %pz2, %pp2, %pd2, %pp3, %px : !b, !b, !b, !b, !b, !b, !b, !b, !b -> !b
      %tn = trikeshed.size %text : !b
      %tn64 = arith.index_cast %tn : index to i64
      %od = func.call @jf_desc(%into, %tn64) : (!llvm.ptr, i64) -> !d
      %om = builtin.unrealized_conversion_cast %od : !d to !m
      %end = trikeshed.drain %text, %om : !b, !m -> index
      scf.yield %tn64 : i64
    }
    scf.yield %r2 : i64
  }
  return %r : i64
}

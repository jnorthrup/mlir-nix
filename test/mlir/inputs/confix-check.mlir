// Checks the Confix scanner (lowered/confix/ConfixCore.mlir) against what TrikeShed's own scanners gave (confix-golden.ll, confix-golden-yaml.ll).  For every case
// it runs confix_scan_json, confix_scan_cbor or confix_scan_yaml and compares the whole Flat record; then twice more for the cases that scan through, once with the arrays
// of exactly the row count (a write past one is a fault under AddressSanitizer) and once with one row too few (the fault must be Room).  Exit
// status 0 when every case agrees.  A disagreement prints "case what" and a newline: what is 1 the fault, 2 the offset of a Bounds fault, 3
// the row count, 4 an open, 5 a close, 6 a tag, 7 a depth, 8 where the children start, 9 how many children, 10 a child, 11 no Room fault, 12 a
// nonzero offset after a scan without a fault, or after a YAML scan that stopped with a fault; plus 100 in the second run and 200 in the third.  This is test code: it reports with write(2).
// A YAML case gets room 3 * its size + 1 + its row count in the first run (the rows of a YAML text are not bounded by its size), and work of
// max(9 * (size + 1), 3 * room) words.
// In MLIR's shared dialects: func and cf for the control, arith for the arithmetic, llvm for the pointers, the records and the external data
// and scanners.  mlir-opt --convert-arith-to-llvm --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts, then
// mlir-translate --mlir-to-llvmir, gives the module llvm-link joins to ConfixCore.ll and a golden data module.

!chars = !llvm.struct<"confix.chars", (i32, ptr, i32, i32, i32)>
!flat = !llvm.struct<"confix.flat", (i32, i32, i32, i32, ptr, ptr, ptr, ptr, ptr, ptr)>

module {
  llvm.func @write(i32, !llvm.ptr, i64) -> i64
  llvm.func @confix_scan_json(!llvm.ptr, !llvm.ptr) -> i32
  llvm.func @confix_scan_cbor(!llvm.ptr, !llvm.ptr) -> i32
  llvm.func @confix_scan_yaml(!llvm.ptr, !llvm.ptr) -> i32

  llvm.mlir.global external constant @ncases() : i32
  llvm.mlir.global external constant @in_data() : i8
  llvm.mlir.global external constant @in_off() : i32
  llvm.mlir.global external constant @in_syn() : i32
  llvm.mlir.global external constant @ex_fault() : i32
  llvm.mlir.global external constant @ex_at() : i32
  llvm.mlir.global external constant @ex_total() : i32
  llvm.mlir.global external constant @rows_off() : i32
  llvm.mlir.global external constant @ex_rows() : i32
  llvm.mlir.global external constant @kids_off() : i32
  llvm.mlir.global external constant @ex_kids() : i32

  func.func private @max1(%x: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %z = arith.cmpi eq, %x, %c0 : i32
    %r = arith.select %z, %c1, %x : i32
    return %r : i32
  }

  func.func private @ld(%base: !llvm.ptr, %i: i32) -> i32 {
    %z = arith.extui %i : i32 to i64
    %q = llvm.getelementptr inbounds %base[%z] : (!llvm.ptr, i64) -> !llvm.ptr, i32
    %v = llvm.load %q {alignment = 4 : i64} : !llvm.ptr -> i32
    return %v : i32
  }

  // v in decimal at buf[pos...]; the new pos
  func.func private @dec(%buf: !llvm.ptr, %pos: i32, %v: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c10 = arith.constant 10 : i32
    %c12 = arith.constant 12 : i32
    %c48 = arith.constant 48 : i32
    %tmp = llvm.alloca %c1 x !llvm.array<12 x i8> {alignment = 1 : i64} : (i32) -> !llvm.ptr
    cf.br ^dl(%c12, %v : i32, i32)
  ^dl(%i: i32, %x: i32):
    %i1 = arith.subi %i, %c1 : i32
    %d = arith.remui %x, %c10 : i32
    %x1 = arith.divui %x, %c10 : i32
    %c = arith.addi %d, %c48 : i32
    %cb = arith.trunci %c : i32 to i8
    %iz = arith.extui %i1 : i32 to i64
    %tp = llvm.getelementptr inbounds %tmp[%iz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    llvm.store %cb, %tp {alignment = 1 : i64} : i8, !llvm.ptr
    %more = arith.cmpi ne, %x1, %c0 : i32
    cf.cond_br %more, ^dl(%i1, %x1 : i32, i32), ^cp(%i1, %pos : i32, i32)
  ^cp(%j: i32, %o: i32):
    %jc = arith.cmpi ult, %j, %c12 : i32
    cf.cond_br %jc, ^cpb, ^out
  ^cpb:
    %jz = arith.extui %j : i32 to i64
    %sp = llvm.getelementptr inbounds %tmp[%jz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %b = llvm.load %sp {alignment = 1 : i64} : !llvm.ptr -> i8
    %oz = arith.extui %o : i32 to i64
    %dp = llvm.getelementptr inbounds %buf[%oz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    llvm.store %b, %dp {alignment = 1 : i64} : i8, !llvm.ptr
    %j1 = arith.addi %j, %c1 : i32
    %o1 = arith.addi %o, %c1 : i32
    cf.br ^cp(%j1, %o1 : i32, i32)
  ^out:
    return %o : i32
  }

  func.func private @report(%case: i32, %what: i32) {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c2 = arith.constant 2 : i32
    %sp8 = arith.constant 32 : i8
    %nl8 = arith.constant 10 : i8
    %buf = llvm.alloca %c1 x !llvm.array<40 x i8> {alignment = 1 : i64} : (i32) -> !llvm.ptr
    %p1 = call @dec(%buf, %c0, %case) : (!llvm.ptr, i32, i32) -> i32
    %p1z = arith.extui %p1 : i32 to i64
    %sp = llvm.getelementptr inbounds %buf[%p1z] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    llvm.store %sp8, %sp {alignment = 1 : i64} : i8, !llvm.ptr
    %p2 = arith.addi %p1, %c1 : i32
    %p3 = call @dec(%buf, %p2, %what) : (!llvm.ptr, i32, i32) -> i32
    %p3z = arith.extui %p3 : i32 to i64
    %nl = llvm.getelementptr inbounds %buf[%p3z] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    llvm.store %nl8, %nl {alignment = 1 : i64} : i8, !llvm.ptr
    %p4 = arith.addi %p3, %c1 : i32
    %n = arith.extui %p4 : i32 to i64
    %w = llvm.call @write(%c2, %buf, %n) : (i32, !llvm.ptr, i64) -> i64
    return
  }

  // 0 when case i agrees; else the number of what disagrees first.  Mode 0 gives the record room for a row a byte; mode 1 exactly as many rows as the
  // case has (every array of the record of exactly its size); mode 2 one row too few, and the scan must give the fault Room.  Modes 1 and 2 are
  // for the cases that scan through.
  func.func private @check(%i: i32, %mode: i32) -> i32 {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c2 = arith.constant 2 : i32
    %c3 = arith.constant 3 : i32
    %c4 = arith.constant 4 : i32
    %c5 = arith.constant 5 : i32
    %c6 = arith.constant 6 : i32
    %c7 = arith.constant 7 : i32
    %c8 = arith.constant 8 : i32
    %c9 = arith.constant 9 : i32
    %c10 = arith.constant 10 : i32
    %c11 = arith.constant 11 : i32
    %c12 = arith.constant 12 : i32
    %cm1 = arith.constant -1 : i32
    %in_off = llvm.mlir.addressof @in_off : !llvm.ptr
    %in_data = llvm.mlir.addressof @in_data : !llvm.ptr
    %in_syn = llvm.mlir.addressof @in_syn : !llvm.ptr
    %ex_fault = llvm.mlir.addressof @ex_fault : !llvm.ptr
    %ex_at = llvm.mlir.addressof @ex_at : !llvm.ptr
    %ex_total = llvm.mlir.addressof @ex_total : !llvm.ptr
    %rows_off = llvm.mlir.addressof @rows_off : !llvm.ptr
    %ex_rows = llvm.mlir.addressof @ex_rows : !llvm.ptr
    %kids_off = llvm.mlir.addressof @kids_off : !llvm.ptr
    %ex_kids = llvm.mlir.addressof @ex_kids : !llvm.ptr
    %cs = llvm.alloca %c1 x !chars {alignment = 8 : i64} : (i32) -> !llvm.ptr
    %flat = llvm.alloca %c1 x !flat {alignment = 8 : i64} : (i32) -> !llvm.ptr
    %off = call @ld(%in_off, %i) : (!llvm.ptr, i32) -> i32
    %i1 = arith.addi %i, %c1 : i32
    %end = call @ld(%in_off, %i1) : (!llvm.ptr, i32) -> i32
    %size = arith.subi %end, %off : i32
    %offz = arith.extui %off : i32 to i64
    %data = llvm.getelementptr inbounds %in_data[%offz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %wf0 = call @ld(%ex_fault, %i) : (!llvm.ptr, i32) -> i32
    %wt0 = call @ld(%ex_total, %i) : (!llvm.ptr, i32) -> i32
    %isz = arith.cmpi eq, %wf0, %c0 : i32
    %is3 = arith.cmpi eq, %wf0, %c3 : i32
    %fullscan = arith.ori %isz, %is3 : i1
    %hasrows = arith.cmpi ne, %wt0, %c0 : i32
    %rowsok = arith.andi %fullscan, %hasrows : i1
    %mode0 = arith.cmpi eq, %mode, %c0 : i32
    %runs = arith.ori %mode0, %rowsok : i1
    cf.cond_br %runs, ^setup, ^skipped
  ^skipped:
    return %c0 : i32
  ^setup:
    // the text, the arrays of the record: each of exactly the size the scanner may use, so that a read or a write past it is a fault under
    // AddressSanitizer (the text is copied out of the data module for the same reason)
    %mode1 = arith.cmpi eq, %mode, %c1 : i32
    %wtm1 = arith.subi %wt0, %c1 : i32
    %r12 = arith.select %mode1, %wt0, %wtm1 : i32
    %syn00 = call @ld(%in_syn, %i) : (!llvm.ptr, i32) -> i32
    %isy0 = arith.cmpi eq, %syn00, %c2 : i32
    %sz3 = arith.muli %size, %c3 : i32
    %szy0 = arith.addi %sz3, %c1 : i32
    %szy = arith.addi %szy0, %wt0 : i32
    %size_r = arith.select %isy0, %szy, %size : i32
    %roomv = arith.select %mode0, %size_r, %r12 : i32
    %m = call @max1(%roomv) : (i32) -> i32
    %tm = call @max1(%size) : (i32) -> i32
    %m2 = arith.shli %m, %c1 : i32
    %m3a = arith.muli %m, %c3 : i32
    %sz1 = arith.addi %size, %c1 : i32
    %yw = arith.muli %sz1, %c9 : i32
    %ywz = arith.select %isy0, %yw, %c0 : i32
    %bigger = arith.cmpi ugt, %ywz, %m3a : i32
    %m3 = arith.select %bigger, %ywz, %m3a : i32
    %m1 = arith.addi %m, %c1 : i32
    %txt = llvm.alloca %tm x i8 {alignment = 16 : i64} : (i32) -> !llvm.ptr
    %spanb = llvm.alloca %m2 x i32 {alignment = 16 : i64} : (i32) -> !llvm.ptr
    %tagb = llvm.alloca %m x i8 {alignment = 16 : i64} : (i32) -> !llvm.ptr
    %depthb = llvm.alloca %m x i32 {alignment = 16 : i64} : (i32) -> !llvm.ptr
    %startb = llvm.alloca %m1 x i32 {alignment = 16 : i64} : (i32) -> !llvm.ptr
    %kidb = llvm.alloca %m x i32 {alignment = 16 : i64} : (i32) -> !llvm.ptr
    %workb = llvm.alloca %m3 x i32 {alignment = 16 : i64} : (i32) -> !llvm.ptr
    cf.br ^copy(%c0 : i32)
  ^copy(%ci: i32):
    %cc = arith.cmpi ult, %ci, %size : i32
    cf.cond_br %cc, ^copyb, ^ready
  ^copyb:
    %ciz = arith.extui %ci : i32 to i64
    %sp = llvm.getelementptr inbounds %data[%ciz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %sb = llvm.load %sp {alignment = 1 : i64} : !llvm.ptr -> i8
    %dp = llvm.getelementptr inbounds %txt[%ciz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    llvm.store %sb, %dp {alignment = 1 : i64} : i8, !llvm.ptr
    %ci1 = arith.addi %ci, %c1 : i32
    cf.br ^copy(%ci1 : i32)
  ^ready:
    llvm.store %size, %cs {alignment = 8 : i64} : i32, !llvm.ptr
    %cd = llvm.getelementptr inbounds %cs[0, 1] : (!llvm.ptr) -> !llvm.ptr, !chars
    llvm.store %txt, %cd {alignment = 8 : i64} : !llvm.ptr, !llvm.ptr
    %cs2 = llvm.getelementptr inbounds %cs[0, 2] : (!llvm.ptr) -> !llvm.ptr, !chars
    llvm.store %c0, %cs2 {alignment = 4 : i64} : i32, !llvm.ptr
    %cs3 = llvm.getelementptr inbounds %cs[0, 3] : (!llvm.ptr) -> !llvm.ptr, !chars
    llvm.store %size, %cs3 {alignment = 4 : i64} : i32, !llvm.ptr
    %cs4 = llvm.getelementptr inbounds %cs[0, 4] : (!llvm.ptr) -> !llvm.ptr, !chars
    llvm.store %cm1, %cs4 {alignment = 4 : i64} : i32, !llvm.ptr
    %f3 = llvm.getelementptr inbounds %flat[0, 3] : (!llvm.ptr) -> !llvm.ptr, !flat
    llvm.store %roomv, %f3 {alignment = 4 : i64} : i32, !llvm.ptr
    %f4 = llvm.getelementptr inbounds %flat[0, 4] : (!llvm.ptr) -> !llvm.ptr, !flat
    llvm.store %spanb, %f4 {alignment = 8 : i64} : !llvm.ptr, !llvm.ptr
    %f5 = llvm.getelementptr inbounds %flat[0, 5] : (!llvm.ptr) -> !llvm.ptr, !flat
    llvm.store %tagb, %f5 {alignment = 8 : i64} : !llvm.ptr, !llvm.ptr
    %f6 = llvm.getelementptr inbounds %flat[0, 6] : (!llvm.ptr) -> !llvm.ptr, !flat
    llvm.store %depthb, %f6 {alignment = 8 : i64} : !llvm.ptr, !llvm.ptr
    %f7 = llvm.getelementptr inbounds %flat[0, 7] : (!llvm.ptr) -> !llvm.ptr, !flat
    llvm.store %startb, %f7 {alignment = 8 : i64} : !llvm.ptr, !llvm.ptr
    %f8 = llvm.getelementptr inbounds %flat[0, 8] : (!llvm.ptr) -> !llvm.ptr, !flat
    llvm.store %kidb, %f8 {alignment = 8 : i64} : !llvm.ptr, !llvm.ptr
    %f9 = llvm.getelementptr inbounds %flat[0, 9] : (!llvm.ptr) -> !llvm.ptr, !flat
    llvm.store %workb, %f9 {alignment = 8 : i64} : !llvm.ptr, !llvm.ptr
    cf.switch %syn00 : i32, [
      default: ^cbor,
      0: ^json,
      2: ^yaml
    ]
  ^json:
    %rj = llvm.call @confix_scan_json(%cs, %flat) : (!llvm.ptr, !llvm.ptr) -> i32
    cf.br ^scanned(%rj : i32)
  ^cbor:
    %rc = llvm.call @confix_scan_cbor(%cs, %flat) : (!llvm.ptr, !llvm.ptr) -> i32
    cf.br ^scanned(%rc : i32)
  ^yaml:
    %ry = llvm.call @confix_scan_yaml(%cs, %flat) : (!llvm.ptr, !llvm.ptr) -> i32
    cf.br ^scanned(%ry : i32)
  ^scanned(%got: i32):
    %short = arith.cmpi eq, %mode, %c2 : i32
    cf.cond_br %short, ^shortcheck, ^fullcheck
  ^shortcheck:
    %isroom = arith.cmpi eq, %got, %c5 : i32
    %rs = arith.select %isroom, %c0, %c11 : i32
    return %rs : i32
  ^fullcheck:
    %fok = arith.cmpi eq, %got, %wf0 : i32
    cf.cond_br %fok, ^f_ok, ^ret(%c1 : i32)
  ^f_ok:
    %wint = arith.cmpi eq, %wf0, %c3 : i32
    %wnone = arith.cmpi eq, %wf0, %c0 : i32
    %full = arith.ori %wint, %wnone : i1
    cf.cond_br %full, ^cmp_at, ^chk_fault
  ^chk_fault:
    // a YAML scan that stops with a fault reports no offset
    cf.cond_br %isy0, ^cmp_at0(%c0 : i32), ^ret(%c0 : i32)
  ^cmp_at:
    cf.cond_br %wint, ^cmp_at2, ^cmp_at0(%c1 : i32)
  ^cmp_at0(%then_rows: i32):
    // an offset of 0: past it the rows (1) or a pass (0)
    %fa0 = llvm.getelementptr inbounds %flat[0, 2] : (!llvm.ptr) -> !llvm.ptr, !flat
    %gat0 = llvm.load %fa0 {alignment = 4 : i64} : !llvm.ptr -> i32
    %a0ok = arith.cmpi eq, %gat0, %c0 : i32
    %rowsnext = arith.cmpi ne, %then_rows, %c0 : i32
    cf.cond_br %a0ok, ^after_at0(%rowsnext : i1), ^ret(%c12 : i32)
  ^after_at0(%go_rows: i1):
    cf.cond_br %go_rows, ^cmp_total, ^ret(%c0 : i32)
  ^cmp_at2:
    %fa = llvm.getelementptr inbounds %flat[0, 2] : (!llvm.ptr) -> !llvm.ptr, !flat
    %gat = llvm.load %fa {alignment = 4 : i64} : !llvm.ptr -> i32
    %wat = call @ld(%ex_at, %i) : (!llvm.ptr, i32) -> i32
    %aok = arith.cmpi eq, %gat, %wat : i32
    cf.cond_br %aok, ^cmp_total, ^ret(%c2 : i32)
  ^cmp_total:
    %gt = llvm.load %flat {alignment = 4 : i64} : !llvm.ptr -> i32
    %tok = arith.cmpi eq, %gt, %wt0 : i32
    cf.cond_br %tok, ^rows, ^ret(%c3 : i32)
  ^rows:
    %ro = call @ld(%rows_off, %i) : (!llvm.ptr, i32) -> i32
    cf.br ^rl(%c0 : i32)
  ^rl(%k: i32):
    %kc = arith.cmpi ult, %k, %wt0 : i32
    cf.cond_br %kc, ^rb, ^kidscheck
  ^rb:
    %wr = arith.addi %ro, %k : i32
    %wr6 = arith.muli %wr, %c6 : i32
    %k2 = arith.shli %k, %c1 : i32
    %go = call @ld(%spanb, %k2) : (!llvm.ptr, i32) -> i32
    %k2p = arith.addi %k2, %c1 : i32
    %gc = call @ld(%spanb, %k2p) : (!llvm.ptr, i32) -> i32
    %wo = call @ld(%ex_rows, %wr6) : (!llvm.ptr, i32) -> i32
    %w1 = arith.addi %wr6, %c1 : i32
    %wc = call @ld(%ex_rows, %w1) : (!llvm.ptr, i32) -> i32
    %kz = arith.extui %k : i32 to i64
    %tp = llvm.getelementptr inbounds %tagb[%kz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %gtag8 = llvm.load %tp {alignment = 1 : i64} : !llvm.ptr -> i8
    %gtag = arith.extui %gtag8 : i8 to i32
    %w2 = arith.addi %wr6, %c2 : i32
    %wtag = call @ld(%ex_rows, %w2) : (!llvm.ptr, i32) -> i32
    %gd = call @ld(%depthb, %k) : (!llvm.ptr, i32) -> i32
    %w3 = arith.addi %wr6, %c3 : i32
    %wd = call @ld(%ex_rows, %w3) : (!llvm.ptr, i32) -> i32
    %gs = call @ld(%startb, %k) : (!llvm.ptr, i32) -> i32
    %ks1 = arith.addi %k, %c1 : i32
    %ge = call @ld(%startb, %ks1) : (!llvm.ptr, i32) -> i32
    %gcount = arith.subi %ge, %gs : i32
    %w4 = arith.addi %wr6, %c4 : i32
    %wfirst = call @ld(%ex_rows, %w4) : (!llvm.ptr, i32) -> i32
    %w5 = arith.addi %wr6, %c5 : i32
    %wcount = call @ld(%ex_rows, %w5) : (!llvm.ptr, i32) -> i32
    %o_ok = arith.cmpi eq, %go, %wo : i32
    cf.cond_br %o_ok, ^rb2, ^ret(%c4 : i32)
  ^rb2:
    %c_ok = arith.cmpi eq, %gc, %wc : i32
    cf.cond_br %c_ok, ^rb3, ^ret(%c5 : i32)
  ^rb3:
    %t_ok = arith.cmpi eq, %gtag, %wtag : i32
    cf.cond_br %t_ok, ^rb4, ^ret(%c6 : i32)
  ^rb4:
    %d_ok = arith.cmpi eq, %gd, %wd : i32
    cf.cond_br %d_ok, ^rb5, ^ret(%c7 : i32)
  ^rb5:
    %s_ok = arith.cmpi eq, %gs, %wfirst : i32
    cf.cond_br %s_ok, ^rb6, ^ret(%c8 : i32)
  ^rb6:
    %n_ok = arith.cmpi eq, %gcount, %wcount : i32
    %k1 = arith.addi %k, %c1 : i32
    cf.cond_br %n_ok, ^rl(%k1 : i32), ^ret(%c9 : i32)
  ^kidscheck:
    %ko = call @ld(%kids_off, %i) : (!llvm.ptr, i32) -> i32
    %kn = call @ld(%startb, %wt0) : (!llvm.ptr, i32) -> i32
    cf.br ^kl(%c0 : i32)
  ^kl(%j: i32):
    %jc = arith.cmpi ult, %j, %kn : i32
    cf.cond_br %jc, ^kb, ^ret(%c0 : i32)
  ^kb:
    %gk = call @ld(%kidb, %j) : (!llvm.ptr, i32) -> i32
    %wj = arith.addi %ko, %j : i32
    %wk = call @ld(%ex_kids, %wj) : (!llvm.ptr, i32) -> i32
    %kk_ok = arith.cmpi eq, %gk, %wk : i32
    %j1 = arith.addi %j, %c1 : i32
    cf.cond_br %kk_ok, ^kl(%j1 : i32), ^ret(%c10 : i32)
  ^ret(%r: i32):
    return %r : i32
  }

  func.func @main() -> i32 {
    %c0 = arith.constant 0 : i32
    %c1 = arith.constant 1 : i32
    %c2 = arith.constant 2 : i32
    %c20 = arith.constant 20 : i32
    %c100 = arith.constant 100 : i32
    %c200 = arith.constant 200 : i32
    %ncases = llvm.mlir.addressof @ncases : !llvm.ptr
    %n = llvm.load %ncases {alignment = 4 : i64} : !llvm.ptr -> i32
    cf.br ^loop(%c0, %c0 : i32, i32)
  ^loop(%i: i32, %bad: i32):
    %c = arith.cmpi ult, %i, %n : i32
    cf.cond_br %c, ^body, ^done
  ^body:
    %m0 = call @check(%i, %c0) : (i32, i32) -> i32
    %m1 = call @check(%i, %c1) : (i32, i32) -> i32
    %m2 = call @check(%i, %c2) : (i32, i32) -> i32
    %m1x = arith.addi %m1, %c100 : i32
    %m2x = arith.addi %m2, %c200 : i32
    %z0 = arith.cmpi eq, %m0, %c0 : i32
    %z1 = arith.cmpi eq, %m1, %c0 : i32
    %z2 = arith.cmpi eq, %m2, %c0 : i32
    %t2 = arith.select %z2, %c0, %m2x : i32
    %t1 = arith.select %z1, %t2, %m1x : i32
    %r = arith.select %z0, %t1, %m0 : i32
    %failed = arith.cmpi ne, %r, %c0 : i32
    cf.cond_br %failed, ^fail, ^next(%bad : i32)
  ^fail:
    %few = arith.cmpi ult, %bad, %c20 : i32
    cf.cond_br %few, ^say, ^count
  ^say:
    call @report(%i, %r) : (i32, i32) -> ()
    cf.br ^count
  ^count:
    %bad1 = arith.addi %bad, %c1 : i32
    cf.br ^next(%bad1 : i32)
  ^next(%bad2: i32):
    %i1 = arith.addi %i, %c1 : i32
    cf.br ^loop(%i1, %bad2 : i32, i32)
  ^done:
    %ok = arith.cmpi eq, %bad, %c0 : i32
    %rc = arith.select %ok, %c0, %c1 : i32
    return %rc : i32
  }
}

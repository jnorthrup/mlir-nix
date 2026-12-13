// at8 (lib/Confix/confix.ll): the byte at i of the text the scan reads - the one read every scanner
// rule goes through.  The first helper of the scanner chopped out of the raw LLVM IR blob: same
// signature, same inbounds walk, same aligned load, written in the LLVM dialect so a supporting
// dialect can express it (the Confix index already does, in lowered/confix/ConfixIndex.mlir).
func.func @at8(%s: !llvm.ptr, %i: i32) -> i8 {
  %z = arith.extui %i : i32 to i64
  %q = llvm.getelementptr inbounds %s[%z] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %c = llvm.load %q : !llvm.ptr -> i8
  return %c : i8
}

// put: row r's (open, close) into the span array, two i32 a row, and its tag byte.
func.func @put(%span: !llvm.ptr, %tag: !llvm.ptr, %r: i32, %open: i32, %close: i32, %t: i8) {
  %one = arith.constant 1 : i64
  %rz = arith.extui %r : i32 to i64
  %r2 = arith.shli %rz, %one : i64
  %sp = llvm.getelementptr inbounds %span[%r2] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %open, %sp : i32, !llvm.ptr
  %sp1 = llvm.getelementptr inbounds %sp[%one] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %close, %sp1 : i32, !llvm.ptr
  %tp = llvm.getelementptr inbounds %tag[%rz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %t, %tp : i8, !llvm.ptr
  return
}

// setclose: row r's close, the second i32 of its span.
func.func @setclose(%span: !llvm.ptr, %r: i32, %close: i32) {
  %one = arith.constant 1 : i64
  %rz = arith.extui %r : i32 to i64
  %r2 = arith.shli %rz, %one : i64
  %sp = llvm.getelementptr inbounds %span[%r2] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %sp1 = llvm.getelementptr inbounds %sp[%one] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %close, %sp1 : i32, !llvm.ptr
  return
}

// getclose: row r's close, the second i32 of its span.
func.func @getclose(%span: !llvm.ptr, %r: i32) -> i32 {
  %one = arith.constant 1 : i64
  %rz = arith.extui %r : i32 to i64
  %r2 = arith.shli %rz, %one : i64
  %sp = llvm.getelementptr inbounds %span[%r2] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %sp1 = llvm.getelementptr inbounds %sp[%one] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %v = llvm.load %sp1 : !llvm.ptr -> i32
  return %v : i32
}

// getopen: row r's open, the first i32 of its span.
func.func @getopen(%span: !llvm.ptr, %r: i32) -> i32 {
  %one = arith.constant 1 : i64
  %rz = arith.extui %r : i32 to i64
  %r2 = arith.shli %rz, %one : i64
  %sp = llvm.getelementptr inbounds %span[%r2] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %v = llvm.load %sp : !llvm.ptr -> i32
  return %v : i32
}

// add: row r for an element whose open and close are known; false when the record has no room for it.
func.func @add(%span: !llvm.ptr, %tag: !llvm.ptr, %rows: !llvm.ptr, %room: i32, %open: i32, %close: i32, %t: i8) -> i1 {
  %r = llvm.load %rows : !llvm.ptr -> i32
  %full = arith.cmpi uge, %r, %room : i32
  cf.cond_br %full, ^no, ^yes
^yes:
  func.call @put(%span, %tag, %r, %open, %close, %t) : (!llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> ()
  %one = arith.constant 1 : i32
  %r1 = arith.addi %r, %one : i32
  llvm.store %r1, %rows : i32, !llvm.ptr
  %true = arith.constant true
  return %true : i1
^no:
  %false = arith.constant false
  return %false : i1
}

// row_less: (open, slot) of row a is before row b's - open first, the slot breaking a tie.
func.func @row_less(%span: !llvm.ptr, %a: i32, %b: i32) -> i1 {
  %one = arith.constant 1 : i64
  %az = arith.extui %a : i32 to i64
  %bz = arith.extui %b : i32 to i64
  %a2 = arith.shli %az, %one : i64
  %b2 = arith.shli %bz, %one : i64
  %pa = llvm.getelementptr inbounds %span[%a2] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %pb = llvm.getelementptr inbounds %span[%b2] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %oa = llvm.load %pa : !llvm.ptr -> i32
  %ob = llvm.load %pb : !llvm.ptr -> i32
  %lt = arith.cmpi slt, %oa, %ob : i32
  %eq = arith.cmpi eq, %oa, %ob : i32
  %ab = arith.cmpi ult, %a, %b : i32
  %tie = arith.andi %eq, %ab : i1
  %r = arith.ori %lt, %tie : i1
  return %r : i1
}

// sift: the heap order[root ..< end] with its largest on top.  The loop's phis are block arguments.
func.func @sift(%order: !llvm.ptr, %span: !llvm.ptr, %root0: i32, %end: i32) {
  cf.br ^loop(%root0 : i32)
^loop(%root: i32):
  %i32one = arith.constant 1 : i32
  %i64one = arith.constant 1 : i64
  %c0 = arith.shli %root, %i32one : i32
  %child = arith.addi %c0, %i32one : i32
  %has = arith.cmpi ult, %child, %end : i32
  cf.cond_br %has, ^pick, ^done
^pick:
  %ch1 = arith.addi %child, %i32one : i32
  %has2 = arith.cmpi ult, %ch1, %end : i32
  cf.cond_br %has2, ^cmp2, ^cmp3(%child : i32)
^cmp2:
  %cz = arith.extui %child : i32 to i64
  %op = llvm.getelementptr inbounds %order[%cz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %oc = llvm.load %op : !llvm.ptr -> i32
  %op1 = llvm.getelementptr inbounds %op[%i64one] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %oc1 = llvm.load %op1 : !llvm.ptr -> i32
  %less = func.call @row_less(%span, %oc, %oc1) : (!llvm.ptr, i32, i32) -> i1
  %childb = arith.select %less, %ch1, %child : i32
  cf.br ^cmp3(%childb : i32)
^cmp3(%child2: i32):
  %rz = arith.extui %root : i32 to i64
  %rp = llvm.getelementptr inbounds %order[%rz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %ro = llvm.load %rp : !llvm.ptr -> i32
  %c2z = arith.extui %child2 : i32 to i64
  %cp = llvm.getelementptr inbounds %order[%c2z] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %co = llvm.load %cp : !llvm.ptr -> i32
  %lt = func.call @row_less(%span, %ro, %co) : (!llvm.ptr, i32, i32) -> i1
  cf.cond_br %lt, ^swap, ^done
^swap:
  llvm.store %co, %rp : i32, !llvm.ptr
  llvm.store %ro, %cp : i32, !llvm.ptr
  cf.br ^loop(%child2 : i32)
^done:
  return
}

// bounds: the first row whose span is reversed or does not fit n, or -1 when every row fits.
func.func @bounds(%span: !llvm.ptr, %total: i32, %n: i32) -> i32 {
  %zero = arith.constant 0 : i32
  cf.br ^loop(%zero : i32)
^loop(%k: i32):
  %c = arith.cmpi ult, %k, %total : i32
  cf.cond_br %c, ^body, ^none
^body:
  %o = func.call @getopen(%span, %k) : (!llvm.ptr, i32) -> i32
  %e = func.call @getclose(%span, %k) : (!llvm.ptr, i32) -> i32
  %rev = arith.cmpi slt, %e, %o : i32
  %nn = arith.cmpi sge, %o, %zero : i32
  %inb = arith.cmpi slt, %e, %n : i32
  %fit = arith.andi %nn, %inb : i1
  %ok = arith.ori %rev, %fit : i1
  cf.cond_br %ok, ^next, ^bad
^next:
  %one = arith.constant 1 : i32
  %k1 = arith.addi %k, %one : i32
  cf.br ^loop(%k1 : i32)
^bad:
  return %k : i32
^none:
  %minus = arith.constant -1 : i32
  return %minus : i32
}

// The Flat record (confix.ll: %confix.flat): the scan's outputs, the caller's arrays and the scratch.
!flat = !llvm.struct<(i32, i32, i32, i32, !llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr)>

// build_tree: every row's parent, its depth, and the children arrays, from the open/close spans.  The phis are block
// arguments; a struct field is a GEP with struct indices.
func.func @build_tree(%flat: !llvm.ptr, %total: i32, %sort: i32) {
  %i64one = arith.constant 1 : i64
  %i32zero = arith.constant 0 : i32
  %i32one = arith.constant 1 : i32
  %i32minus1 = arith.constant -1 : i32
  %p4 = llvm.getelementptr inbounds %flat[0, 4] : (!llvm.ptr) -> !llvm.ptr, !flat
  %span = llvm.load %p4 : !llvm.ptr -> !llvm.ptr
  %p6 = llvm.getelementptr inbounds %flat[0, 6] : (!llvm.ptr) -> !llvm.ptr, !flat
  %depth = llvm.load %p6 : !llvm.ptr -> !llvm.ptr
  %p7 = llvm.getelementptr inbounds %flat[0, 7] : (!llvm.ptr) -> !llvm.ptr, !flat
  %start = llvm.load %p7 : !llvm.ptr -> !llvm.ptr
  %p8 = llvm.getelementptr inbounds %flat[0, 8] : (!llvm.ptr) -> !llvm.ptr, !flat
  %kid = llvm.load %p8 : !llvm.ptr -> !llvm.ptr
  %p9 = llvm.getelementptr inbounds %flat[0, 9] : (!llvm.ptr) -> !llvm.ptr, !flat
  %stack = llvm.load %p9 : !llvm.ptr -> !llvm.ptr
  %tz = arith.extui %total : i32 to i64
  %parent = llvm.getelementptr inbounds %stack[%tz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %t2 = arith.shli %tz, %i64one : i64
  %fill = llvm.getelementptr inbounds %stack[%t2] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %dosort = arith.cmpi ne, %sort, %i32zero : i32
  cf.cond_br %dosort, ^sortit, ^zero(%i32zero : i32)
^sortit:
  func.call @sort_rows(%flat, %total) : (!llvm.ptr, i32) -> ()
  cf.br ^zero(%i32zero : i32)
^zero(%zi: i32):
  %zc = arith.cmpi ule, %zi, %total : i32
  cf.cond_br %zc, ^zerob, ^sweep(%i32zero, %i32zero : i32, i32)
^zerob:
  %zz = arith.extui %zi : i32 to i64
  %zp = llvm.getelementptr inbounds %start[%zz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %i32zero, %zp : i32, !llvm.ptr
  %zi1 = arith.addi %zi, %i32one : i32
  cf.br ^zero(%zi1 : i32)
^sweep(%k: i32, %top0: i32):
  %kc = arith.cmpi ult, %k, %total : i32
  cf.cond_br %kc, ^body, ^prefix(%i32zero : i32)
^body:
  %ck = func.call @getclose(%span, %k) : (!llvm.ptr, i32) -> i32
  cf.br ^pop(%top0 : i32)
^pop(%top: i32):
  %has = arith.cmpi ne, %top, %i32zero : i32
  cf.cond_br %has, ^popchk, ^popdone
^popchk:
  %ti = arith.subi %top, %i32one : i32
  %tiz = arith.extui %ti : i32 to i64
  %srp = llvm.getelementptr inbounds %stack[%tiz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %srow = llvm.load %srp : !llvm.ptr -> i32
  %cs = func.call @getclose(%span, %srow) : (!llvm.ptr, i32) -> i32
  %less = arith.cmpi slt, %cs, %ck : i32
  cf.cond_br %less, ^popb, ^popdone
^popb:
  %topm = arith.subi %top, %i32one : i32
  cf.br ^pop(%topm : i32)
^popdone:
  %kz = arith.extui %k : i32 to i64
  %hast = arith.cmpi ne, %top, %i32zero : i32
  cf.cond_br %hast, ^hasparent, ^havepar(%i32minus1 : i32)
^hasparent:
  %tj = arith.subi %top, %i32one : i32
  %tjz = arith.extui %tj : i32 to i64
  %pp = llvm.getelementptr inbounds %stack[%tjz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %prow = llvm.load %pp : !llvm.ptr -> i32
  cf.br ^havepar(%prow : i32)
^havepar(%par: i32):
  %pap = llvm.getelementptr inbounds %parent[%kz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %par, %pap : i32, !llvm.ptr
  %dp = llvm.getelementptr inbounds %depth[%kz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %top, %dp : i32, !llvm.ptr
  cf.cond_br %hast, ^count, ^push
^count:
  %par1 = arith.addi %par, %i32one : i32
  %par1z = arith.extui %par1 : i32 to i64
  %scp = llvm.getelementptr inbounds %start[%par1z] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %sc = llvm.load %scp : !llvm.ptr -> i32
  %sc1 = arith.addi %sc, %i32one : i32
  llvm.store %sc1, %scp : i32, !llvm.ptr
  cf.br ^push
^push:
  %topz = arith.extui %top : i32 to i64
  %stp = llvm.getelementptr inbounds %stack[%topz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %k, %stp : i32, !llvm.ptr
  %top2 = arith.addi %top, %i32one : i32
  %k1 = arith.addi %k, %i32one : i32
  cf.br ^sweep(%k1, %top2 : i32, i32)
^prefix(%q: i32):
  %qc = arith.cmpi ult, %q, %total : i32
  cf.cond_br %qc, ^prefixb, ^copy(%i32zero : i32)
^prefixb:
  %qz = arith.extui %q : i32 to i64
  %qp = llvm.getelementptr inbounds %start[%qz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %qa = llvm.load %qp : !llvm.ptr -> i32
  %qp1 = llvm.getelementptr inbounds %qp[%i64one] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %qb = llvm.load %qp1 : !llvm.ptr -> i32
  %qs = arith.addi %qb, %qa : i32
  llvm.store %qs, %qp1 : i32, !llvm.ptr
  %q1 = arith.addi %q, %i32one : i32
  cf.br ^prefix(%q1 : i32)
^copy(%ci: i32):
  %cc = arith.cmpi ult, %ci, %total : i32
  cf.cond_br %cc, ^copyb, ^kids(%i32zero : i32)
^copyb:
  %cz = arith.extui %ci : i32 to i64
  %cs0 = llvm.getelementptr inbounds %start[%cz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %cv = llvm.load %cs0 : !llvm.ptr -> i32
  %cf = llvm.getelementptr inbounds %fill[%cz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %cv, %cf : i32, !llvm.ptr
  %ci1 = arith.addi %ci, %i32one : i32
  cf.br ^copy(%ci1 : i32)
^kids(%ki: i32):
  %kcnd = arith.cmpi ult, %ki, %total : i32
  cf.cond_br %kcnd, ^kidb, ^done
^kidb:
  %kiz = arith.extui %ki : i32 to i64
  %kpp = llvm.getelementptr inbounds %parent[%kiz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %kpar = llvm.load %kpp : !llvm.ptr -> i32
  %kok = arith.cmpi sge, %kpar, %i32zero : i32
  cf.cond_br %kok, ^kidput, ^kidnext
^kidput:
  %kparz = arith.extui %kpar : i32 to i64
  %kfp = llvm.getelementptr inbounds %fill[%kparz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %kslot = llvm.load %kfp : !llvm.ptr -> i32
  %kslotz = arith.extui %kslot : i32 to i64
  %kkp = llvm.getelementptr inbounds %kid[%kslotz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %ki, %kkp : i32, !llvm.ptr
  %kslot1 = arith.addi %kslot, %i32one : i32
  llvm.store %kslot1, %kfp : i32, !llvm.ptr
  cf.br ^kidnext
^kidnext:
  %ki1 = arith.addi %ki, %i32one : i32
  cf.br ^kids(%ki1 : i32)
^done:
  return
}

// sort_rows: the rows sorted by (open, slot) as a heap sort; the order array is the permutation, then the rows are
// moved in place along its cycles (each row's span and tag carried to where the order says it goes).
func.func @sort_rows(%flat: !llvm.ptr, %total: i32) {
  %i32zero = arith.constant 0 : i32
  %i32one = arith.constant 1 : i32
  %i64one = arith.constant 1 : i64
  %p4 = llvm.getelementptr inbounds %flat[0, 4] : (!llvm.ptr) -> !llvm.ptr, !flat
  %span = llvm.load %p4 : !llvm.ptr -> !llvm.ptr
  %p5 = llvm.getelementptr inbounds %flat[0, 5] : (!llvm.ptr) -> !llvm.ptr, !flat
  %tag = llvm.load %p5 : !llvm.ptr -> !llvm.ptr
  %p8 = llvm.getelementptr inbounds %flat[0, 8] : (!llvm.ptr) -> !llvm.ptr, !flat
  %order = llvm.load %p8 : !llvm.ptr -> !llvm.ptr
  cf.br ^initl(%i32zero : i32)
^initl(%ii: i32):
  %iic = arith.cmpi ult, %ii, %total : i32
  cf.cond_br %iic, ^initb, ^heapify
^initb:
  %iz = arith.extui %ii : i32 to i64
  %ip = llvm.getelementptr inbounds %order[%iz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %ii, %ip : i32, !llvm.ptr
  %ii1 = arith.addi %ii, %i32one : i32
  cf.br ^initl(%ii1 : i32)
^heapify:
  cf.br ^hl(%total : i32)
^hl(%hs: i32):
  %hc = arith.cmpi ugt, %hs, %i32zero : i32
  cf.cond_br %hc, ^hb, ^extract
^hb:
  %hs1 = arith.subi %hs, %i32one : i32
  func.call @sift(%order, %span, %hs1, %total) : (!llvm.ptr, !llvm.ptr, i32, i32) -> ()
  cf.br ^hl(%hs1 : i32)
^extract:
  cf.br ^el(%total : i32)
^el(%e: i32):
  %ec = arith.cmpi ugt, %e, %i32one : i32
  cf.cond_br %ec, ^eb, ^gather
^eb:
  %e1 = arith.subi %e, %i32one : i32
  %e1z = arith.extui %e1 : i32 to i64
  %ep = llvm.getelementptr inbounds %order[%e1z] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %eo = llvm.load %ep : !llvm.ptr -> i32
  %o0v = llvm.load %order : !llvm.ptr -> i32
  llvm.store %eo, %order : i32, !llvm.ptr
  llvm.store %o0v, %ep : i32, !llvm.ptr
  func.call @sift(%order, %span, %i32zero, %e1) : (!llvm.ptr, !llvm.ptr, i32, i32) -> ()
  cf.br ^el(%e1 : i32)
^gather:
  cf.br ^gl(%i32zero : i32)
^gl(%gi: i32):
  %gc = arith.cmpi ult, %gi, %total : i32
  cf.cond_br %gc, ^gb, ^ret
^gb:
  %giz = arith.extui %gi : i32 to i64
  %gop = llvm.getelementptr inbounds %order[%giz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %gov = llvm.load %gop : !llvm.ptr -> i32
  %fixed = arith.cmpi eq, %gov, %gi : i32
  cf.cond_br %fixed, ^gnext, ^cyc
^cyc:
  %gi2 = arith.shli %giz, %i64one : i64
  %sp0 = llvm.getelementptr inbounds %span[%gi2] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %t_open = llvm.load %sp0 : !llvm.ptr -> i32
  %sp1 = llvm.getelementptr inbounds %sp0[%i64one] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %t_close = llvm.load %sp1 : !llvm.ptr -> i32
  %tgp = llvm.getelementptr inbounds %tag[%giz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %t_tag = llvm.load %tgp : !llvm.ptr -> i8
  cf.br ^cl(%gi : i32)
^cl(%j: i32):
  %jz = arith.extui %j : i32 to i64
  %jop = llvm.getelementptr inbounds %order[%jz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %src = llvm.load %jop : !llvm.ptr -> i32
  llvm.store %j, %jop : i32, !llvm.ptr
  %j2 = arith.shli %jz, %i64one : i64
  %jsp0 = llvm.getelementptr inbounds %span[%j2] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %jsp1 = llvm.getelementptr inbounds %jsp0[%i64one] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %jtp = llvm.getelementptr inbounds %tag[%jz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %last = arith.cmpi eq, %src, %gi : i32
  cf.cond_br %last, ^cend, ^cmove
^cmove:
  %srz = arith.extui %src : i32 to i64
  %sr2 = arith.shli %srz, %i64one : i64
  %ssp0 = llvm.getelementptr inbounds %span[%sr2] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %ssp1 = llvm.getelementptr inbounds %ssp0[%i64one] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %so = llvm.load %ssp0 : !llvm.ptr -> i32
  %sc = llvm.load %ssp1 : !llvm.ptr -> i32
  %stp = llvm.getelementptr inbounds %tag[%srz] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %st = llvm.load %stp : !llvm.ptr -> i8
  llvm.store %so, %jsp0 : i32, !llvm.ptr
  llvm.store %sc, %jsp1 : i32, !llvm.ptr
  llvm.store %st, %jtp : i8, !llvm.ptr
  cf.br ^cl(%src : i32)
^cend:
  llvm.store %t_open, %jsp0 : i32, !llvm.ptr
  llvm.store %t_close, %jsp1 : i32, !llvm.ptr
  llvm.store %t_tag, %jtp : i8, !llvm.ptr
  cf.br ^gnext
^gnext:
  %gi1 = arith.addi %gi, %i32one : i32
  cf.br ^gl(%gi1 : i32)
^ret:
  return
}

// fin: the end of every scan - the tree and its check when nothing went wrong, then total, fault and at into the record.
func.func @fin(%flat: !llvm.ptr, %total: i32, %n: i32, %fault: i32, %at0: i32, %sort: i32) -> i32 {
  %i32zero = arith.constant 0 : i32
  %i32three = arith.constant 3 : i32
  %ok = arith.cmpi eq, %fault, %i32zero : i32
  cf.cond_br %ok, ^tree, ^out(%fault, %at0 : i32, i32)
^tree:
  func.call @build_tree(%flat, %total, %sort) : (!llvm.ptr, i32, i32) -> ()
  %p4 = llvm.getelementptr inbounds %flat[0, 4] : (!llvm.ptr) -> !llvm.ptr, !flat
  %span = llvm.load %p4 : !llvm.ptr -> !llvm.ptr
  %bad = func.call @bounds(%span, %total, %n) : (!llvm.ptr, i32, i32) -> i32
  %isbad = arith.cmpi sge, %bad, %i32zero : i32
  %f2 = arith.select %isbad, %i32three, %i32zero : i32
  %a2 = arith.select %isbad, %bad, %i32zero : i32
  cf.br ^out(%f2, %a2 : i32, i32)
^out(%ff: i32, %aa: i32):
  %q0 = llvm.getelementptr inbounds %flat[0, 0] : (!llvm.ptr) -> !llvm.ptr, !flat
  llvm.store %total, %q0 : i32, !llvm.ptr
  %q1 = llvm.getelementptr inbounds %flat[0, 1] : (!llvm.ptr) -> !llvm.ptr, !flat
  llvm.store %ff, %q1 : i32, !llvm.ptr
  %q2 = llvm.getelementptr inbounds %flat[0, 2] : (!llvm.ptr) -> !llvm.ptr, !flat
  llvm.store %aa, %q2 : i32, !llvm.ptr
  return %ff : i32
}

// jpush: a row for an element that is still open, on the stack of open rows; false when the record has no room.
func.func @jpush(%span: !llvm.ptr, %tag: !llvm.ptr, %work: !llvm.ptr, %rows: !llvm.ptr, %sp: !llvm.ptr, %room: i32, %open: i32, %t: i8) -> i1 {
  %r = llvm.load %rows : !llvm.ptr -> i32
  %full = arith.cmpi uge, %r, %room : i32
  cf.cond_br %full, ^no, ^yes
^yes:
  func.call @put(%span, %tag, %r, %open, %open, %t) : (!llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> ()
  %s0 = llvm.load %sp : !llvm.ptr -> i32
  %sz = arith.extui %s0 : i32 to i64
  %wp = llvm.getelementptr inbounds %work[%sz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %r, %wp : i32, !llvm.ptr
  %one = arith.constant 1 : i32
  %s1 = arith.addi %s0, %one : i32
  llvm.store %s1, %sp : i32, !llvm.ptr
  %r1 = arith.addi %r, %one : i32
  llvm.store %r1, %rows : i32, !llvm.ptr
  %true = arith.constant true
  return %true : i1
^no:
  %false = arith.constant false
  return %false : i1
}

// jpop: with nothing open it does nothing; else the top open row's close is set.
func.func @jpop(%span: !llvm.ptr, %work: !llvm.ptr, %sp: !llvm.ptr, %close: i32) {
  %s0 = llvm.load %sp : !llvm.ptr -> i32
  %zero = arith.constant 0 : i32
  %z = arith.cmpi eq, %s0, %zero : i32
  cf.cond_br %z, ^out, ^go
^go:
  %one = arith.constant 1 : i32
  %s1 = arith.subi %s0, %one : i32
  llvm.store %s1, %sp : i32, !llvm.ptr
  %sz = arith.extui %s1 : i32 to i64
  %wp = llvm.getelementptr inbounds %work[%sz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %r = llvm.load %wp : !llvm.ptr -> i32
  func.call @setclose(%span, %r, %close) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^out
^out:
  return
}

// The yaml record (confix.ll: %yaml = type { [8 x ptr], [24 x i32] }): its slots and its table.
!yaml = !llvm.struct<(!llvm.array<8 x !llvm.ptr>, !llvm.array<24 x i32>)>

// yget/yset: word k of the record's scalars; yptr/yptrset: pointer k of its slots.
func.func @yget(%Y: !llvm.ptr, %k: i32) -> i32 {
  %p = llvm.getelementptr inbounds %Y[0, 1, %k] : (!llvm.ptr, i32) -> !llvm.ptr, !yaml
  %v = llvm.load %p : !llvm.ptr -> i32
  return %v : i32
}
func.func @yset(%Y: !llvm.ptr, %k: i32, %v: i32) {
  %p = llvm.getelementptr inbounds %Y[0, 1, %k] : (!llvm.ptr, i32) -> !llvm.ptr, !yaml
  llvm.store %v, %p : i32, !llvm.ptr
  return
}
func.func @yptr(%Y: !llvm.ptr, %k: i32) -> !llvm.ptr {
  %p = llvm.getelementptr inbounds %Y[0, 0, %k] : (!llvm.ptr, i32) -> !llvm.ptr, !yaml
  %v = llvm.load %p : !llvm.ptr -> !llvm.ptr
  return %v : !llvm.ptr
}
func.func @yptrset(%Y: !llvm.ptr, %k: i32, %v: !llvm.ptr) {
  %p = llvm.getelementptr inbounds %Y[0, 0, %k] : (!llvm.ptr, i32) -> !llvm.ptr, !yaml
  llvm.store %v, %p : !llvm.ptr, !llvm.ptr
  return
}

// fget/fset: word k of a frame.
func.func @fget(%fr: !llvm.ptr, %k: i32) -> i32 {
  %kz = arith.extui %k : i32 to i64
  %p = llvm.getelementptr inbounds %fr[%kz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %v = llvm.load %p : !llvm.ptr -> i32
  return %v : i32
}
func.func @fset(%fr: !llvm.ptr, %k: i32, %v: i32) {
  %kz = arith.extui %k : i32 to i64
  %p = llvm.getelementptr inbounds %fr[%kz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %v, %p : i32, !llvm.ptr
  return
}

// tget: word k of line l0 of the table - 0 start, 1 lead, 2 tlen, 3 the offset of the line in the text.
func.func @tget(%Y: !llvm.ptr, %l0: i32, %k: i32) -> i32 {
  %i32one = arith.constant 1 : i32
  %i32four = arith.constant 4 : i32
  %tab = func.call @yptr(%Y, %i32one) : (!llvm.ptr, i32) -> !llvm.ptr
  %l4 = arith.muli %l0, %i32four : i32
  %w = arith.addi %l4, %k : i32
  %wz = arith.extui %w : i32 to i64
  %p = llvm.getelementptr inbounds %tab[%wz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %v = llvm.load %p : !llvm.ptr -> i32
  return %v : i32
}

// isws: Char.isWhitespace on the bytes - 9 to 13 and 28 to 32.
func.func @isws(%c: i8) -> i1 {
  %i8nine = arith.constant 9 : i8
  %i8twentyeight = arith.constant 28 : i8
  %i8four = arith.constant 4 : i8
  %a = arith.subi %c, %i8nine : i8
  %b = arith.cmpi ule, %a, %i8four : i8
  %d = arith.subi %c, %i8twentyeight : i8
  %e = arith.cmpi ule, %d, %i8four : i8
  %r = arith.ori %b, %e : i1
  return %r : i1
}

// y_firstnonws: the index of the first byte that is not white space, or -1.
func.func @y_firstnonws(%s: !llvm.ptr, %n: i32) -> i32 {
  %zero = arith.constant 0 : i32
  cf.br ^loop(%zero : i32)
^loop(%i: i32):
  %c = arith.cmpi ult, %i, %n : i32
  cf.cond_br %c, ^body, ^none
^body:
  %ch = func.call @at8(%s, %i) : (!llvm.ptr, i32) -> i8
  %w = func.call @isws(%ch) : (i8) -> i1
  cf.cond_br %w, ^next, ^found
^next:
  %one = arith.constant 1 : i32
  %i1 = arith.addi %i, %one : i32
  cf.br ^loop(%i1 : i32)
^found:
  return %i : i32
^none:
  %minus = arith.constant -1 : i32
  return %minus : i32
}

// y_off: the offset of line `line` (1-based) in the text.
func.func @y_off(%Y: !llvm.ptr, %line: i32) -> i32 {
  %one = arith.constant 1 : i32
  %three = arith.constant 3 : i32
  %l0 = arith.subi %line, %one : i32
  %v = func.call @tget(%Y, %l0, %three) : (!llvm.ptr, i32, i32) -> i32
  return %v : i32
}

// y_endoff: the offset of the last byte of line `line`; for the last line the end of the text.
func.func @y_endoff(%Y: !llvm.ptr, %line: i32) -> i32 {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %three = arith.constant 3 : i32
  %L = func.call @yget(%Y, %one) : (!llvm.ptr, i32) -> i32
  %eq = arith.cmpi eq, %line, %L : i32
  cf.cond_br %eq, ^last, ^tab
^tab:
  %v = func.call @tget(%Y, %line, %three) : (!llvm.ptr, i32, i32) -> i32
  %v1 = arith.subi %v, %one : i32
  return %v1 : i32
^last:
  %n = func.call @yget(%Y, %zero) : (!llvm.ptr, i32) -> i32
  %nm = arith.subi %n, %one : i32
  return %nm : i32
}

// y_addline: one line (start, length) into the table - its lead, its trimmed length, and the running offset.
func.func @y_addline(%Y: !llvm.ptr, %start: i32, %len: i32) {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %four = arith.constant 4 : i32
  %twelve = arith.constant 12 : i32
  %i64one = arith.constant 1 : i64
  %i64two = arith.constant 2 : i64
  %i64three = arith.constant 3 : i64
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  %tab = func.call @yptr(%Y, %one) : (!llvm.ptr, i32) -> !llvm.ptr
  %L = func.call @yget(%Y, %one) : (!llvm.ptr, i32) -> i32
  %norm = func.call @yget(%Y, %twelve) : (!llvm.ptr, i32) -> i32
  cf.br ^lead(%zero : i32)
^lead(%li: i32):
  %lc = arith.cmpi ult, %li, %len : i32
  cf.cond_br %lc, ^leadt, ^leaddone
^leadt:
  %a = arith.addi %start, %li : i32
  %ch = func.call @at8(%s, %a) : (!llvm.ptr, i32) -> i8
  %w = func.call @isws(%ch) : (i8) -> i1
  cf.cond_br %w, ^leadb, ^leaddone
^leadb:
  %li1 = arith.addi %li, %one : i32
  cf.br ^lead(%li1 : i32)
^leaddone:
  %blank = arith.cmpi eq, %li, %len : i32
  cf.cond_br %blank, ^tl0, ^trail(%len : i32)
^trail(%te: i32):
  %tm = arith.subi %te, %one : i32
  %tp = arith.addi %start, %tm : i32
  %tch = func.call @at8(%s, %tp) : (!llvm.ptr, i32) -> i8
  %tw = func.call @isws(%tch) : (i8) -> i1
  cf.cond_br %tw, ^trailb, ^tldone
^trailb:
  %te1 = arith.subi %te, %one : i32
  cf.br ^trail(%te1 : i32)
^tldone:
  %tlen = arith.subi %te, %li : i32
  cf.br ^store(%tlen : i32)
^tl0:
  cf.br ^store(%zero : i32)
^store(%tl: i32):
  %l4 = arith.muli %L, %four : i32
  %w0 = arith.extui %l4 : i32 to i64
  %p0 = llvm.getelementptr inbounds %tab[%w0] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %start, %p0 : i32, !llvm.ptr
  %p1 = llvm.getelementptr inbounds %p0[%i64one] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %li, %p1 : i32, !llvm.ptr
  %p2 = llvm.getelementptr inbounds %p0[%i64two] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %tl, %p2 : i32, !llvm.ptr
  %p3 = llvm.getelementptr inbounds %p0[%i64three] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %norm, %p3 : i32, !llvm.ptr
  %L1 = arith.addi %L, %one : i32
  func.call @yset(%Y, %one, %L1) : (!llvm.ptr, i32, i32) -> ()
  %n1 = arith.addi %len, %one : i32
  %nn = arith.addi %norm, %n1 : i32
  func.call @yset(%Y, %twelve, %nn) : (!llvm.ptr, i32, i32) -> ()
  return
}

// y_lines: the lines of the text - a break is \n, \r or \r\n.
func.func @y_lines(%Y: !llvm.ptr) {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %i8ten = arith.constant 10 : i8
  %i8thirteen = arith.constant 13 : i8
  %false = arith.constant false
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  %n = func.call @yget(%Y, %zero) : (!llvm.ptr, i32) -> i32
  cf.br ^loop(%zero, %zero : i32, i32)
^loop(%i: i32, %st: i32):
  %c = arith.cmpi ult, %i, %n : i32
  cf.cond_br %c, ^body, ^last
^body:
  %ch = func.call @at8(%s, %i) : (!llvm.ptr, i32) -> i8
  %is10 = arith.cmpi eq, %ch, %i8ten : i8
  %is13 = arith.cmpi eq, %ch, %i8thirteen : i8
  %isnl = arith.ori %is10, %is13 : i1
  cf.cond_br %isnl, ^brk, ^plain
^plain:
  cf.br ^next(%i, %st : i32, i32)
^brk:
  %len = arith.subi %i, %st : i32
  func.call @y_addline(%Y, %st, %len) : (!llvm.ptr, i32, i32) -> ()
  %nx = arith.addi %i, %one : i32
  %inb = arith.cmpi ult, %nx, %n : i32
  %both = arith.andi %is13, %inb : i1
  cf.cond_br %both, ^brk2, ^brk3(%false : i1)
^brk2:
  %nc = func.call @at8(%s, %nx) : (!llvm.ptr, i32) -> i8
  %nl = arith.cmpi eq, %nc, %i8ten : i8
  cf.br ^brk3(%nl : i1)
^brk3(%skip: i1):
  %ib = arith.select %skip, %nx, %i : i32
  %stb = arith.addi %ib, %one : i32
  cf.br ^next(%ib, %stb : i32, i32)
^next(%ii: i32, %stn: i32):
  %i2 = arith.addi %ii, %one : i32
  cf.br ^loop(%i2, %stn : i32, i32)
^last:
  %len2 = arith.subi %n, %st : i32
  func.call @y_addline(%Y, %st, %len2) : (!llvm.ptr, i32, i32) -> ()
  return
}

// y_emit: a row into the record; 0, or 5 (Room) with the fault in Y.
func.func @y_emit(%Y: !llvm.ptr, %open: i32, %close: i32, %t: i8) -> i32 {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %two = arith.constant 2 : i32
  %three = arith.constant 3 : i32
  %five = arith.constant 5 : i32
  %thirteen = arith.constant 13 : i32
  %rows = func.call @yget(%Y, %three) : (!llvm.ptr, i32) -> i32
  %room = func.call @yget(%Y, %two) : (!llvm.ptr, i32) -> i32
  %full = arith.cmpi uge, %rows, %room : i32
  cf.cond_br %full, ^no, ^yes
^yes:
  %span = func.call @yptr(%Y, %two) : (!llvm.ptr, i32) -> !llvm.ptr
  %tag = func.call @yptr(%Y, %three) : (!llvm.ptr, i32) -> !llvm.ptr
  func.call @put(%span, %tag, %rows, %open, %close, %t) : (!llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> ()
  %r1 = arith.addi %rows, %one : i32
  func.call @yset(%Y, %three, %r1) : (!llvm.ptr, i32, i32) -> ()
  return %zero : i32
^no:
  func.call @yset(%Y, %thirteen, %five) : (!llvm.ptr, i32, i32) -> ()
  return %five : i32
}

// y_container: the row of a container node whose span is the single line `line`.
func.func @y_container(%Y: !llvm.ptr, %t: i8, %line: i32) -> i32 {
  %o = func.call @y_off(%Y, %line) : (!llvm.ptr, i32) -> i32
  %e = func.call @y_endoff(%Y, %line) : (!llvm.ptr, i32) -> i32
  %r = func.call @y_emit(%Y, %o, %e, %t) : (!llvm.ptr, i32, i32, i8) -> i32
  return %r : i32
}

// y_push: a frame of the parse - its address, or null (the fault Room).
func.func @y_push(%Y: !llvm.ptr) -> !llvm.ptr {
  %one = arith.constant 1 : i32
  %four = arith.constant 4 : i32
  %five = arith.constant 5 : i32
  %ten = arith.constant 10 : i32
  %eleven = arith.constant 11 : i32
  %thirteen = arith.constant 13 : i32
  %sp = func.call @yget(%Y, %ten) : (!llvm.ptr, i32) -> i32
  %cap = func.call @yget(%Y, %eleven) : (!llvm.ptr, i32) -> i32
  %full = arith.cmpi uge, %sp, %cap : i32
  cf.cond_br %full, ^no, ^yes
^yes:
  %frames = func.call @yptr(%Y, %four) : (!llvm.ptr, i32) -> !llvm.ptr
  %w = arith.muli %sp, %five : i32
  %wz = arith.extui %w : i32 to i64
  %fr = llvm.getelementptr inbounds %frames[%wz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %sp1 = arith.addi %sp, %one : i32
  func.call @yset(%Y, %ten, %sp1) : (!llvm.ptr, i32, i32) -> ()
  return %fr : !llvm.ptr
^no:
  func.call @yset(%Y, %thirteen, %four) : (!llvm.ptr, i32, i32) -> ()
  %null = llvm.mlir.zero : !llvm.ptr
  return %null : !llvm.ptr
}

// y_frame: the frame at index i.
func.func @y_frame(%Y: !llvm.ptr, %i: i32) -> !llvm.ptr {
  %four = arith.constant 4 : i32
  %five = arith.constant 5 : i32
  %frames = func.call @yptr(%Y, %four) : (!llvm.ptr, i32) -> !llvm.ptr
  %w = arith.muli %i, %five : i32
  %wz = arith.extui %w : i32 to i64
  %fr = llvm.getelementptr inbounds %frames[%wz] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  return %fr : !llvm.ptr
}

// y_peek: peekLine from lineIdx - out = { line (1-based), indent, start of the trimmed content, its length }; false when
// there is none.  A blank line and a line starting with # are skipped; the context line stands for the line it replaces.
func.func @y_peek(%Y: !llvm.ptr, %o: !llvm.ptr) -> i1 {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %two = arith.constant 2 : i32
  %three = arith.constant 3 : i32
  %four = arith.constant 4 : i32
  %five = arith.constant 5 : i32
  %six = arith.constant 6 : i32
  %seven = arith.constant 7 : i32
  %eight = arith.constant 8 : i32
  %i64zero = arith.constant 0 : i64
  %i64one = arith.constant 1 : i64
  %i64two = arith.constant 2 : i64
  %i64three = arith.constant 3 : i64
  %i8hash = arith.constant 35 : i8
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  %L = func.call @yget(%Y, %one) : (!llvm.ptr, i32) -> i32
  %idx0 = func.call @yget(%Y, %four) : (!llvm.ptr, i32) -> i32
  %ovl = func.call @yget(%Y, %five) : (!llvm.ptr, i32) -> i32
  cf.br ^loop(%idx0 : i32)
^loop(%idx: i32):
  %c = arith.cmpi slt, %idx, %L : i32
  cf.cond_br %c, ^body, ^none
^body:
  %isov = arith.cmpi eq, %idx, %ovl : i32
  cf.cond_br %isov, ^ov, ^tabl
^ov:
  %ovs = func.call @yget(%Y, %six) : (!llvm.ptr, i32) -> i32
  %ovt = func.call @yget(%Y, %seven) : (!llvm.ptr, i32) -> i32
  %ovi = func.call @yget(%Y, %eight) : (!llvm.ptr, i32) -> i32
  cf.br ^chk(%ovs, %ovt, %ovi : i32, i32, i32)
^tabl:
  %start = func.call @tget(%Y, %idx, %zero) : (!llvm.ptr, i32, i32) -> i32
  %lead = func.call @tget(%Y, %idx, %one) : (!llvm.ptr, i32, i32) -> i32
  %tlen = func.call @tget(%Y, %idx, %two) : (!llvm.ptr, i32, i32) -> i32
  %cst = arith.addi %start, %lead : i32
  cf.br ^chk(%cst, %tlen, %lead : i32, i32, i32)
^chk(%cs: i32, %ct: i32, %ind: i32):
  %empty = arith.cmpi eq, %ct, %zero : i32
  cf.cond_br %empty, ^skip, ^hash
^hash:
  %ch = func.call @at8(%s, %cs) : (!llvm.ptr, i32) -> i8
  %ish = arith.cmpi eq, %ch, %i8hash : i8
  cf.cond_br %ish, ^skip, ^found
^skip:
  %idx1 = arith.addi %idx, %one : i32
  cf.br ^loop(%idx1 : i32)
^found:
  %ln = arith.addi %idx, %one : i32
  %o0 = llvm.getelementptr inbounds %o[%i64zero] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %ln, %o0 : i32, !llvm.ptr
  %o1 = llvm.getelementptr inbounds %o[%i64one] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %ind, %o1 : i32, !llvm.ptr
  %o2 = llvm.getelementptr inbounds %o[%i64two] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %cs, %o2 : i32, !llvm.ptr
  %o3 = llvm.getelementptr inbounds %o[%i64three] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %ct, %o3 : i32, !llvm.ptr
  %true = arith.constant true
  return %true : i1
^none:
  %false = arith.constant false
  return %false : i1
}

// y_findcolon: the index of the first : outside quotes followed by white space or the end, or -1.
func.func @y_findcolon(%Y: !llvm.ptr, %cs: i32, %ct: i32) -> i32 {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %i32_34 = arith.constant 34 : i32
  %i32_39 = arith.constant 39 : i32
  %i32_58 = arith.constant 58 : i32
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  cf.br ^loop(%zero, %zero : i32, i32)
^loop(%i: i32, %q: i32):
  %c = arith.cmpi slt, %i, %ct : i32
  cf.cond_br %c, ^body, ^none
^body:
  %a = arith.addi %cs, %i : i32
  %ch = func.call @at8(%s, %a) : (!llvm.ptr, i32) -> i8
  %chz = arith.extui %ch : i8 to i32
  %inq = arith.cmpi ne, %q, %zero : i32
  cf.cond_br %inq, ^inquote, ^outq
^inquote:
  %same = arith.cmpi eq, %chz, %q : i32
  %qa = arith.select %same, %zero, %q : i32
  cf.br ^next(%qa : i32)
^outq:
  %is34 = arith.cmpi eq, %chz, %i32_34 : i32
  %is39 = arith.cmpi eq, %chz, %i32_39 : i32
  %isq = arith.ori %is34, %is39 : i1
  cf.cond_br %isq, ^openq, ^notq
^openq:
  cf.br ^next(%chz : i32)
^notq:
  %iscol = arith.cmpi eq, %chz, %i32_58 : i32
  cf.cond_br %iscol, ^colon, ^nonq
^colon:
  %nx = arith.addi %i, %one : i32
  %atend = arith.cmpi eq, %nx, %ct : i32
  cf.cond_br %atend, ^hit, ^peekn
^peekn:
  %na = arith.addi %cs, %nx : i32
  %nch = func.call @at8(%s, %na) : (!llvm.ptr, i32) -> i8
  %nw = func.call @isws(%nch) : (i8) -> i1
  cf.cond_br %nw, ^hit, ^nonq
^nonq:
  cf.br ^next(%q : i32)
^hit:
  return %i : i32
^next(%q2: i32):
  %i1 = arith.addi %i, %one : i32
  cf.br ^loop(%i1, %q2 : i32, i32)
^none:
  %minus = arith.constant -1 : i32
  return %minus : i32
}

// A range: the { i32, i32 } the trims return.
!pair = !llvm.struct<(i32, i32)>

// y_trim: String.trim() of the range [a0, b0).
func.func @y_trim(%Y: !llvm.ptr, %a0: i32, %b0: i32) -> !pair {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  cf.br ^lt(%a0 : i32)
^lt(%a: i32):
  %c = arith.cmpi slt, %a, %b0 : i32
  cf.cond_br %c, ^ltt, ^rt
^ltt:
  %ch = func.call @at8(%s, %a) : (!llvm.ptr, i32) -> i8
  %w = func.call @isws(%ch) : (i8) -> i1
  cf.cond_br %w, ^ltb, ^rt
^ltb:
  %a1 = arith.addi %a, %one : i32
  cf.br ^lt(%a1 : i32)
^rt:
  cf.br ^rl(%b0 : i32)
^rl(%b: i32):
  %c2 = arith.cmpi sgt, %b, %a : i32
  cf.cond_br %c2, ^rlt, ^done
^rlt:
  %bm = arith.subi %b, %one : i32
  %ch2 = func.call @at8(%s, %bm) : (!llvm.ptr, i32) -> i8
  %w2 = func.call @isws(%ch2) : (i8) -> i1
  cf.cond_br %w2, ^rlb, ^done
^rlb:
  %b1 = arith.subi %b, %one : i32
  cf.br ^rl(%b1 : i32)
^done:
  %undef = llvm.mlir.undef : !pair
  %r0 = llvm.insertvalue %a, %undef[0] : !pair
  %r1 = llvm.insertvalue %b, %r0[1] : !pair
  return %r1 : !pair
}

// bstep: the states of the words true/false on one char c - 0 start, 1-3 t r u, 4 true, 5-8 f a l s, 9 false, 31 no.
func.func @bstep(%st: i32, %c: i32) -> i32 {
  %no = arith.constant 31 : i32
  cf.switch %st : i32, [
    default: ^rej,
    0: ^b0,
    1: ^b1,
    2: ^b2,
    3: ^b3,
    5: ^b5,
    6: ^b6,
    7: ^b7,
    8: ^b8
  ]
^rej:
  return %no : i32
^b0:
  %c116 = arith.constant 116 : i32
  %c102 = arith.constant 102 : i32
  %s1 = arith.constant 1 : i32
  %s5 = arith.constant 5 : i32
  %ist = arith.cmpi eq, %c, %c116 : i32
  %isf = arith.cmpi eq, %c, %c102 : i32
  %r0a = arith.select %isf, %s5, %no : i32
  %r0 = arith.select %ist, %s1, %r0a : i32
  return %r0 : i32
^b1:
  %c114 = arith.constant 114 : i32
  %s2 = arith.constant 2 : i32
  %e1 = arith.cmpi eq, %c, %c114 : i32
  %r1 = arith.select %e1, %s2, %no : i32
  return %r1 : i32
^b2:
  %c117 = arith.constant 117 : i32
  %s3 = arith.constant 3 : i32
  %e2 = arith.cmpi eq, %c, %c117 : i32
  %r2 = arith.select %e2, %s3, %no : i32
  return %r2 : i32
^b3:
  %c101 = arith.constant 101 : i32
  %s4 = arith.constant 4 : i32
  %e3 = arith.cmpi eq, %c, %c101 : i32
  %r3 = arith.select %e3, %s4, %no : i32
  return %r3 : i32
^b5:
  %c97 = arith.constant 97 : i32
  %s6 = arith.constant 6 : i32
  %e5 = arith.cmpi eq, %c, %c97 : i32
  %r5 = arith.select %e5, %s6, %no : i32
  return %r5 : i32
^b6:
  %c108 = arith.constant 108 : i32
  %s7 = arith.constant 7 : i32
  %e6 = arith.cmpi eq, %c, %c108 : i32
  %r6 = arith.select %e6, %s7, %no : i32
  return %r6 : i32
^b7:
  %c115 = arith.constant 115 : i32
  %s8 = arith.constant 8 : i32
  %e7 = arith.cmpi eq, %c, %c115 : i32
  %r7 = arith.select %e7, %s8, %no : i32
  return %r7 : i32
^b8:
  %c101b = arith.constant 101 : i32
  %s9 = arith.constant 9 : i32
  %e8 = arith.cmpi eq, %c, %c101b : i32
  %r8 = arith.select %e8, %s9, %no : i32
  return %r8 : i32
}

// y_indexof: the index of byte ch in [a, b), or -1.
func.func @y_indexof(%Y: !llvm.ptr, %a: i32, %b: i32, %ch: i8) -> i32 {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  cf.br ^loop(%a : i32)
^loop(%i: i32):
  %c = arith.cmpi slt, %i, %b : i32
  cf.cond_br %c, ^body, ^none
^body:
  %x = func.call @at8(%s, %i) : (!llvm.ptr, i32) -> i8
  %eq = arith.cmpi eq, %x, %ch : i8
  cf.cond_br %eq, ^hit, ^next
^next:
  %i1 = arith.addi %i, %one : i32
  cf.br ^loop(%i1 : i32)
^hit:
  return %i : i32
^none:
  %minus = arith.constant -1 : i32
  return %minus : i32
}

// y_trimi: trimInlineWhitespace of the range [a0, b0) - only space and tab.
func.func @y_trimi(%Y: !llvm.ptr, %a0: i32, %b0: i32) -> !pair {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %i8_32 = arith.constant 32 : i8
  %i8_9 = arith.constant 9 : i8
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  cf.br ^lt(%a0 : i32)
^lt(%a: i32):
  %c = arith.cmpi slt, %a, %b0 : i32
  cf.cond_br %c, ^ltt, ^rt
^ltt:
  %ch = func.call @at8(%s, %a) : (!llvm.ptr, i32) -> i8
  %is32 = arith.cmpi eq, %ch, %i8_32 : i8
  %is9 = arith.cmpi eq, %ch, %i8_9 : i8
  %w = arith.ori %is32, %is9 : i1
  cf.cond_br %w, ^ltb, ^rt
^ltb:
  %a1 = arith.addi %a, %one : i32
  cf.br ^lt(%a1 : i32)
^rt:
  cf.br ^rl(%b0 : i32)
^rl(%b: i32):
  %c2 = arith.cmpi sgt, %b, %a : i32
  cf.cond_br %c2, ^rlt, ^done
^rlt:
  %bm = arith.subi %b, %one : i32
  %ch2 = func.call @at8(%s, %bm) : (!llvm.ptr, i32) -> i8
  %x32 = arith.cmpi eq, %ch2, %i8_32 : i8
  %x9 = arith.cmpi eq, %ch2, %i8_9 : i8
  %w2 = arith.ori %x32, %x9 : i1
  cf.cond_br %w2, ^rlb, ^done
^rlb:
  %b1 = arith.subi %b, %one : i32
  cf.br ^rl(%b1 : i32)
^done:
  %undef = llvm.mlir.undef : !pair
  %r0 = llvm.insertvalue %a, %undef[0] : !pair
  %r1 = llvm.insertvalue %b, %r0[1] : !pair
  return %r1 : !pair
}

// nstep: the states of String.toDoubleOrNull on one char c (see confix.ll for the state list; 31 no).
func.func @nstep(%st: i32, %c: i32) -> i32 {
  %k0 = arith.constant 0 : i32
  %k1 = arith.constant 1 : i32
  %k2 = arith.constant 2 : i32
  %k3 = arith.constant 3 : i32
  %k4 = arith.constant 4 : i32
  %k5 = arith.constant 5 : i32
  %k6 = arith.constant 6 : i32
  %k7 = arith.constant 7 : i32
  %k8 = arith.constant 8 : i32
  %k9 = arith.constant 9 : i32
  %k10 = arith.constant 10 : i32
  %k11 = arith.constant 11 : i32
  %k12 = arith.constant 12 : i32
  %k13 = arith.constant 13 : i32
  %k14 = arith.constant 14 : i32
  %k15 = arith.constant 15 : i32
  %k16 = arith.constant 16 : i32
  %k17 = arith.constant 17 : i32
  %k18 = arith.constant 18 : i32
  %k19 = arith.constant 19 : i32
  %k20 = arith.constant 20 : i32
  %k21 = arith.constant 21 : i32
  %k22 = arith.constant 22 : i32
  %k23 = arith.constant 23 : i32
  %k24 = arith.constant 24 : i32
  %k25 = arith.constant 25 : i32
  %k26 = arith.constant 26 : i32
  %k27 = arith.constant 27 : i32
  %k28 = arith.constant 28 : i32
  %k29 = arith.constant 29 : i32
  %k31 = arith.constant 31 : i32
  %k32 = arith.constant 32 : i32
  %k43 = arith.constant 43 : i32
  %k45 = arith.constant 45 : i32
  %k46 = arith.constant 46 : i32
  %k48 = arith.constant 48 : i32
  %k73 = arith.constant 73 : i32
  %k78 = arith.constant 78 : i32
  %k97 = arith.constant 97 : i32
  %k100 = arith.constant 100 : i32
  %k101 = arith.constant 101 : i32
  %k102 = arith.constant 102 : i32
  %k105 = arith.constant 105 : i32
  %k110 = arith.constant 110 : i32
  %k112 = arith.constant 112 : i32
  %k116 = arith.constant 116 : i32
  %k120 = arith.constant 120 : i32
  %k121 = arith.constant 121 : i32
  %ctl = arith.cmpi ule, %c, %k32 : i32
  %cd = arith.subi %c, %k48 : i32
  %isd = arith.cmpi ule, %cd, %k9 : i32
  %cl = arith.ori %c, %k32 : i32
  %la = arith.subi %cl, %k97 : i32
  %hexl = arith.cmpi ule, %la, %k5 : i32
  %ishex = arith.ori %isd, %hexl : i1
  %ise = arith.cmpi eq, %cl, %k101 : i32
  %isd1 = arith.cmpi eq, %cl, %k100 : i32
  %isf1 = arith.cmpi eq, %cl, %k102 : i32
  %issuf = arith.ori %isd1, %isf1 : i1
  %isp = arith.cmpi eq, %cl, %k112 : i32
  %isx = arith.cmpi eq, %cl, %k120 : i32
  %isp1 = arith.cmpi eq, %c, %k43 : i32
  %ism1 = arith.cmpi eq, %c, %k45 : i32
  %issign = arith.ori %isp1, %ism1 : i1
  %isdot = arith.cmpi eq, %c, %k46 : i32
  %is0 = arith.cmpi eq, %c, %k48 : i32
  %isN = arith.cmpi eq, %c, %k78 : i32
  %isI = arith.cmpi eq, %c, %k73 : i32
  %f_i = arith.select %isI, %k21, %k31 : i32
  %f_n = arith.select %isN, %k18, %f_i : i32
  %f_dot = arith.select %isdot, %k4, %f_n : i32
  %f_d = arith.select %isd, %k3, %f_dot : i32
  %f_0 = arith.select %is0, %k2, %f_d : i32
  %first = arith.select %issign, %k1, %f_0 : i32
  cf.switch %st : i32, [
    default: ^rej,
    0: ^s0,
    1: ^s1,
    2: ^s23,
    3: ^s23,
    4: ^s4,
    5: ^s5,
    6: ^s6,
    7: ^s7,
    8: ^s8,
    10: ^s9,
    11: ^s11,
    12: ^s12,
    13: ^s13,
    14: ^s14,
    15: ^s15,
    16: ^s16,
    17: ^s17,
    18: ^s18,
    19: ^s19,
    20: ^s20,
    21: ^s21,
    22: ^s22,
    23: ^s23c,
    24: ^s24,
    25: ^s25,
    26: ^s26,
    27: ^s27,
    28: ^s20,
    29: ^s29
  ]
^rej:
  return %k31 : i32
^s0:
  %r0 = arith.select %ctl, %k0, %first : i32
  return %r0 : i32
^s1:
  %bad1 = arith.ori %ctl, %issign : i1
  %r1 = arith.select %bad1, %k31, %first : i32
  return %r1 : i32
^s23:
  %t23a = arith.select %ctl, %k10, %k31 : i32
  %t23b = arith.select %issuf, %k10, %t23a : i32
  %is2 = arith.cmpi eq, %st, %k2 : i32
  %x2 = arith.andi %is2, %isx : i1
  %t23c = arith.select %x2, %k11, %t23b : i32
  %t23d = arith.select %ise, %k6, %t23c : i32
  %t23e = arith.select %isdot, %k5, %t23d : i32
  %r23 = arith.select %isd, %k3, %t23e : i32
  return %r23 : i32
^s4:
  %r4 = arith.select %isd, %k5, %k31 : i32
  return %r4 : i32
^s5:
  %t5a = arith.select %ctl, %k10, %k31 : i32
  %t5b = arith.select %issuf, %k10, %t5a : i32
  %t5c = arith.select %ise, %k6, %t5b : i32
  %r5 = arith.select %isd, %k5, %t5c : i32
  return %r5 : i32
^s6:
  %t6 = arith.select %isd, %k8, %k31 : i32
  %t6b = arith.select %ism1, %k7, %t6 : i32
  %r6 = arith.select %isp1, %k29, %t6b : i32
  return %r6 : i32
^s29:
  %t29 = arith.select %isd, %k8, %k31 : i32
  %r29 = arith.select %isp1, %k7, %t29 : i32
  return %r29 : i32
^s7:
  %r7 = arith.select %isd, %k8, %k31 : i32
  return %r7 : i32
^s8:
  %t8a = arith.select %ctl, %k10, %k31 : i32
  %t8b = arith.select %issuf, %k10, %t8a : i32
  %r8 = arith.select %isd, %k8, %t8b : i32
  return %r8 : i32
^s9:
  %r9 = arith.select %ctl, %k10, %k31 : i32
  return %r9 : i32
^s11:
  %t11 = arith.select %isdot, %k13, %k31 : i32
  %r11 = arith.select %ishex, %k12, %t11 : i32
  return %r11 : i32
^s12:
  %t12a = arith.select %isp, %k15, %k31 : i32
  %t12b = arith.select %isdot, %k14, %t12a : i32
  %r12 = arith.select %ishex, %k12, %t12b : i32
  return %r12 : i32
^s13:
  %r13 = arith.select %ishex, %k14, %k31 : i32
  return %r13 : i32
^s14:
  %t14 = arith.select %isp, %k15, %k31 : i32
  %r14 = arith.select %ishex, %k14, %t14 : i32
  return %r14 : i32
^s15:
  %t15 = arith.select %isd, %k17, %k31 : i32
  %r15 = arith.select %issign, %k16, %t15 : i32
  return %r15 : i32
^s16:
  %r16 = arith.select %isd, %k17, %k31 : i32
  return %r16 : i32
^s17:
  %t17a = arith.select %ctl, %k10, %k31 : i32
  %t17b = arith.select %issuf, %k10, %t17a : i32
  %r17 = arith.select %isd, %k17, %t17b : i32
  return %r17 : i32
^s18:
  %e18 = arith.cmpi eq, %c, %k97 : i32
  %r18 = arith.select %e18, %k19, %k31 : i32
  return %r18 : i32
^s19:
  %r19 = arith.select %isN, %k20, %k31 : i32
  return %r19 : i32
^s20:
  %r20 = arith.select %ctl, %k10, %k31 : i32
  return %r20 : i32
^s21:
  %e21 = arith.cmpi eq, %c, %k110 : i32
  %r21 = arith.select %e21, %k22, %k31 : i32
  return %r21 : i32
^s22:
  %e22 = arith.cmpi eq, %c, %k102 : i32
  %r22 = arith.select %e22, %k23, %k31 : i32
  return %r22 : i32
^s23c:
  %e23 = arith.cmpi eq, %c, %k105 : i32
  %r23c = arith.select %e23, %k24, %k31 : i32
  return %r23c : i32
^s24:
  %e24 = arith.cmpi eq, %c, %k110 : i32
  %r24 = arith.select %e24, %k25, %k31 : i32
  return %r24 : i32
^s25:
  %e25 = arith.cmpi eq, %c, %k105 : i32
  %r25 = arith.select %e25, %k26, %k31 : i32
  return %r25 : i32
^s26:
  %e26 = arith.cmpi eq, %c, %k116 : i32
  %r26 = arith.select %e26, %k27, %k31 : i32
  return %r26 : i32
^s27:
  %e27 = arith.cmpi eq, %c, %k121 : i32
  %r27 = arith.select %e27, %k28, %k31 : i32
  return %r27 : i32
}

// y_feed: the two states (number, boolean) after the bytes [a, b) of the text.
func.func @y_feed(%Y: !llvm.ptr, %a: i32, %b: i32, %ns0: i32, %bs0: i32) -> !pair {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  cf.br ^loop(%a, %ns0, %bs0 : i32, i32, i32)
^loop(%i: i32, %ns: i32, %bs: i32):
  %c = arith.cmpi slt, %i, %b : i32
  cf.cond_br %c, ^body, ^done
^body:
  %ch = func.call @at8(%s, %i) : (!llvm.ptr, i32) -> i8
  %chz = arith.extui %ch : i8 to i32
  %ns1 = func.call @nstep(%ns, %chz) : (i32, i32) -> i32
  %bs1 = func.call @bstep(%bs, %chz) : (i32, i32) -> i32
  %i1 = arith.addi %i, %one : i32
  cf.br ^loop(%i1, %ns1, %bs1 : i32, i32, i32)
^done:
  %undef = llvm.mlir.undef : !pair
  %r0 = llvm.insertvalue %ns, %undef[0] : !pair
  %r1 = llvm.insertvalue %bs, %r0[1] : !pair
  return %r1 : !pair
}

// y_kind: 1 when the text is a number (toDoubleOrNull is not null), 2 when it is true or false, else 3 (a string).
// 269616428 is the mask of the number machine's accepting states 2 3 5 8 10 17 20 28.
func.func @y_kind(%ns: i32, %bs: i32) -> i32 {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %two = arith.constant 2 : i32
  %three = arith.constant 3 : i32
  %four = arith.constant 4 : i32
  %nine = arith.constant 9 : i32
  %accept = arith.constant 269616428 : i32
  %sh = arith.shli %one, %ns : i32
  %m = arith.andi %sh, %accept : i32
  %isnum = arith.cmpi ne, %m, %zero : i32
  %b4 = arith.cmpi eq, %bs, %four : i32
  %b9 = arith.cmpi eq, %bs, %nine : i32
  %isb = arith.ori %b4, %b9 : i1
  %k2 = arith.select %isb, %two, %three : i32
  %k = arith.select %isnum, %one, %k2 : i32
  return %k : i32
}

// y_classify: the kind of the text [a, b).
func.func @y_classify(%Y: !llvm.ptr, %a: i32, %b: i32) -> i32 {
  %zero = arith.constant 0 : i32
  %r = func.call @y_feed(%Y, %a, %b, %zero, %zero) : (!llvm.ptr, i32, i32, i32, i32) -> !pair
  %ns = llvm.extractvalue %r[0] : !pair
  %bs = llvm.extractvalue %r[1] : !pair
  %k = func.call @y_kind(%ns, %bs) : (i32, i32) -> i32
  return %k : i32
}

// y_scalar_row: the row of a scalar node over lines spanA to spanB - kind 0 Nothing, 1 Double, 2 Boolean, 3 a string
// (a quote on either side taken in).  White space is cut off the end.  0, or 5 (Room).
func.func @y_scalar_row(%Y: !llvm.ptr, %spanA: i32, %spanB: i32, %kind: i32) -> i32 {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %t0 = arith.constant 0 : i8
  %t1 = arith.constant 1 : i8
  %t3 = arith.constant 3 : i8
  %t4 = arith.constant 4 : i8
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  %vo = func.call @y_off(%Y, %spanA) : (!llvm.ptr, i32) -> i32
  %eo = func.call @y_endoff(%Y, %spanB) : (!llvm.ptr, i32) -> i32
  %l0 = arith.subi %spanA, %one : i32
  %lead = func.call @tget(%Y, %l0, %one) : (!llvm.ptr, i32, i32) -> i32
  %vstart = arith.addi %vo, %lead : i32
  cf.br ^cut(%eo : i32)
^cut(%vend: i32):
  %cc = arith.cmpi sge, %vend, %vstart : i32
  cf.cond_br %cc, ^cutt, ^cutdone
^cutt:
  %ch = func.call @at8(%s, %vend) : (!llvm.ptr, i32) -> i8
  %w = func.call @isws(%ch) : (i8) -> i1
  cf.cond_br %w, ^cutb, ^cutdone
^cutb:
  %vend1 = arith.subi %vend, %one : i32
  cf.br ^cut(%vend1 : i32)
^cutdone:
  cf.switch %kind : i32, [
    default: ^str,
    0: ^nothing,
    1: ^dbl,
    2: ^bool
  ]
^nothing:
  %rn = func.call @y_emit(%Y, %vstart, %vend, %t0) : (!llvm.ptr, i32, i32, i8) -> i32
  return %rn : i32
^dbl:
  %rd = func.call @y_emit(%Y, %vstart, %vend, %t3) : (!llvm.ptr, i32, i32, i8) -> i32
  return %rd : i32
^bool:
  %rb = func.call @y_emit(%Y, %vstart, %vend, %t1) : (!llvm.ptr, i32, i32, i8) -> i32
  return %rb : i32
^str:
  %vs = func.call @y_quote_before(%Y, %vstart) : (!llvm.ptr, i32) -> i32
  %ve2 = func.call @y_quote_after(%Y, %vend) : (!llvm.ptr, i32) -> i32
  %rs = func.call @y_emit(%Y, %vs, %ve2, %t4) : (!llvm.ptr, i32, i32, i8) -> i32
  return %rs : i32
}

// y_quote_before: a start moved to the quote before it, if the byte before it is a ".
func.func @y_quote_before(%Y: !llvm.ptr, %start: i32) -> i32 {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %quote = arith.constant 34 : i8
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  %pos = arith.cmpi sgt, %start, %zero : i32
  cf.cond_br %pos, ^look, ^keep
^look:
  %pi = arith.subi %start, %one : i32
  %pc = func.call @at8(%s, %pi) : (!llvm.ptr, i32) -> i8
  %isq = arith.cmpi eq, %pc, %quote : i8
  %r = arith.select %isq, %pi, %start : i32
  return %r : i32
^keep:
  return %start : i32
}

// y_quote_after: an end moved to the quote after it, if the byte after it is a ".
func.func @y_quote_after(%Y: !llvm.ptr, %end: i32) -> i32 {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %quote = arith.constant 34 : i8
  %s = func.call @yptr(%Y, %zero) : (!llvm.ptr, i32) -> !llvm.ptr
  %n = func.call @yget(%Y, %zero) : (!llvm.ptr, i32) -> i32
  %e1 = arith.addi %end, %one : i32
  %inb = arith.cmpi slt, %e1, %n : i32
  cf.cond_br %inb, ^look, ^keep
^look:
  %ec = func.call @at8(%s, %e1) : (!llvm.ptr, i32) -> i8
  %isq = arith.cmpi eq, %ec, %quote : i8
  %r = arith.select %isq, %e1, %end : i32
  return %r : i32
^keep:
  return %end : i32
}

// y_key_row: the row of the key of an entry whose span begins at line spanA, keyLen chars long (a quote on either
// side belongs to it).
func.func @y_key_row(%Y: !llvm.ptr, %spanA: i32, %keyLen: i32) -> i32 {
  %one = arith.constant 1 : i32
  %t4 = arith.constant 4 : i8
  %ko = func.call @y_off(%Y, %spanA) : (!llvm.ptr, i32) -> i32
  %l0 = arith.subi %spanA, %one : i32
  %lead = func.call @tget(%Y, %l0, %one) : (!llvm.ptr, i32, i32) -> i32
  %kstart = arith.addi %ko, %lead : i32
  %kc0 = arith.addi %kstart, %keyLen : i32
  %kclose = arith.subi %kc0, %one : i32
  %ks = func.call @y_quote_before(%Y, %kstart) : (!llvm.ptr, i32) -> i32
  %ke = func.call @y_quote_after(%Y, %kclose) : (!llvm.ptr, i32) -> i32
  %rk = func.call @y_emit(%Y, %ks, %ke, %t4) : (!llvm.ptr, i32, i32, i8) -> i32
  return %rk : i32
}

// Kotlin's readLength result: { the Long, where the text goes on, the fault }.
!len = !llvm.struct<(i64, i32, i32)>

// readlen: Kotlin's readLength at p for the additional information ai.  On a fault the second is the offset it was
// found at; the fault is 1 for a read past the end, 2 for ai 28 to 30 (Kotlin's error).
func.func @readlen(%s: !llvm.ptr, %n: i32, %p: i32, %ai: i32) -> !len {
  %i32zero = arith.constant 0 : i32
  %i32one = arith.constant 1 : i32
  %i32two = arith.constant 2 : i32
  %i32three = arith.constant 3 : i32
  %i32four = arith.constant 4 : i32
  %i32eight = arith.constant 8 : i32
  %i32_16 = arith.constant 16 : i32
  %i32_23 = arith.constant 23 : i32
  %i32_24 = arith.constant 24 : i32
  %i64zero = arith.constant 0 : i64
  %i64one = arith.constant 1 : i64
  %i64two = arith.constant 2 : i64
  %i64four = arith.constant 4 : i64
  %i64eight = arith.constant 8 : i64
  %i64minus = arith.constant -1 : i64
  %undef = llvm.mlir.undef : !len
  %small = arith.cmpi ule, %ai, %i32_23 : i32
  cf.cond_br %small, ^direct, ^wide
^direct:
  %dv = arith.extui %ai : i32 to i64
  %d0 = llvm.insertvalue %dv, %undef[0] : !len
  %d1 = llvm.insertvalue %p, %d0[1] : !len
  %d2 = llvm.insertvalue %i32zero, %d1[2] : !len
  return %d2 : !len
^wide:
  %pz = arith.extui %p : i32 to i64
  %nz = arith.extui %n : i32 to i64
  cf.switch %ai : i32, [
    default: ^reserved,
    24: ^a24,
    25: ^a25,
    26: ^a26,
    27: ^a27,
    31: ^a31
  ]
^a24:
  %e24 = arith.addi %pz, %i64one : i64
  %o24 = arith.cmpi ule, %e24, %nz : i64
  cf.cond_br %o24, ^a24ok, ^trunc
^a24ok:
  %b24 = func.call @at8(%s, %p) : (!llvm.ptr, i32) -> i8
  %v24 = arith.extui %b24 : i8 to i64
  %x24 = arith.addi %p, %i32one : i32
  %r24a = llvm.insertvalue %v24, %undef[0] : !len
  %r24b = llvm.insertvalue %x24, %r24a[1] : !len
  %r24c = llvm.insertvalue %i32zero, %r24b[2] : !len
  return %r24c : !len
^a25:
  %e25 = arith.addi %pz, %i64two : i64
  %o25 = arith.cmpi ule, %e25, %nz : i64
  cf.cond_br %o25, ^a25ok, ^trunc
^a25ok:
  %b250 = func.call @at8(%s, %p) : (!llvm.ptr, i32) -> i8
  %p251 = arith.addi %p, %i32one : i32
  %b251 = func.call @at8(%s, %p251) : (!llvm.ptr, i32) -> i8
  %z250 = arith.extui %b250 : i8 to i32
  %z251 = arith.extui %b251 : i8 to i32
  %h250 = arith.shli %z250, %i32eight : i32
  %v25i = arith.ori %h250, %z251 : i32
  %v25 = arith.extsi %v25i : i32 to i64
  %x25 = arith.addi %p, %i32two : i32
  %r25a = llvm.insertvalue %v25, %undef[0] : !len
  %r25b = llvm.insertvalue %x25, %r25a[1] : !len
  %r25c = llvm.insertvalue %i32zero, %r25b[2] : !len
  return %r25c : !len
^a26:
  %e26 = arith.addi %pz, %i64four : i64
  %o26 = arith.cmpi ule, %e26, %nz : i64
  cf.cond_br %o26, ^a26ok, ^trunc
^a26ok:
  %b260 = func.call @at8(%s, %p) : (!llvm.ptr, i32) -> i8
  %p261 = arith.addi %p, %i32one : i32
  %b261 = func.call @at8(%s, %p261) : (!llvm.ptr, i32) -> i8
  %p262 = arith.addi %p, %i32two : i32
  %b262 = func.call @at8(%s, %p262) : (!llvm.ptr, i32) -> i8
  %p263 = arith.addi %p, %i32three : i32
  %b263 = func.call @at8(%s, %p263) : (!llvm.ptr, i32) -> i8
  %z260 = arith.extui %b260 : i8 to i32
  %z261 = arith.extui %b261 : i8 to i32
  %z262 = arith.extui %b262 : i8 to i32
  %z263 = arith.extui %b263 : i8 to i32
  %h260 = arith.shli %z260, %i32_24 : i32
  %h261 = arith.shli %z261, %i32_16 : i32
  %h262 = arith.shli %z262, %i32eight : i32
  %m260 = arith.ori %h260, %h261 : i32
  %m261 = arith.ori %m260, %h262 : i32
  %v26i = arith.ori %m261, %z263 : i32
  %v26 = arith.extsi %v26i : i32 to i64
  %x26 = arith.addi %p, %i32four : i32
  %r26a = llvm.insertvalue %v26, %undef[0] : !len
  %r26b = llvm.insertvalue %x26, %r26a[1] : !len
  %r26c = llvm.insertvalue %i32zero, %r26b[2] : !len
  return %r26c : !len
^a27:
  %e27 = arith.addi %pz, %i64eight : i64
  %o27 = arith.cmpi ule, %e27, %nz : i64
  cf.cond_br %o27, ^a27l(%i32zero, %i64zero : i32, i64), ^trunc
^a27l(%k27: i32, %acc: i64):
  %kc27 = arith.cmpi ult, %k27, %i32eight : i32
  cf.cond_br %kc27, ^a27b, ^a27d
^a27b:
  %pk = arith.addi %p, %k27 : i32
  %bk = func.call @at8(%s, %pk) : (!llvm.ptr, i32) -> i8
  %zk = arith.extui %bk : i8 to i64
  %sh = arith.shli %acc, %i64eight : i64
  %acc2 = arith.ori %sh, %zk : i64
  %k271 = arith.addi %k27, %i32one : i32
  cf.br ^a27l(%k271, %acc2 : i32, i64)
^a27d:
  %x27 = arith.addi %p, %i32eight : i32
  %r27a = llvm.insertvalue %acc, %undef[0] : !len
  %r27b = llvm.insertvalue %x27, %r27a[1] : !len
  %r27c = llvm.insertvalue %i32zero, %r27b[2] : !len
  return %r27c : !len
^a31:
  %r31a = llvm.insertvalue %i64minus, %undef[0] : !len
  %r31b = llvm.insertvalue %p, %r31a[1] : !len
  %r31c = llvm.insertvalue %i32zero, %r31b[2] : !len
  return %r31c : !len
^reserved:
  %hp = arith.subi %p, %i32one : i32
  %rra = llvm.insertvalue %i64zero, %undef[0] : !len
  %rrb = llvm.insertvalue %hp, %rra[1] : !len
  %rrc = llvm.insertvalue %i32two, %rrb[2] : !len
  return %rrc : !len
^trunc:
  %ge = arith.cmpi uge, %p, %n : i32
  %at = arith.select %ge, %p, %n : i32
  %tra = llvm.insertvalue %i64zero, %undef[0] : !len
  %trb = llvm.insertvalue %at, %tra[1] : !len
  %trc = llvm.insertvalue %i32one, %trb[2] : !len
  return %trc : !len
}

// The chars record (confix.ll: %confix.chars = type { i32, ptr, i32, i32, i32 }): its size and its bytes first.
!chars = !llvm.struct<(i32, !llvm.ptr, i32, i32, i32)>

// confix_scan_json: Syntax.scan0 - the JSON scanner, translated op for op from confix.ll.
func.func @confix_scan_json(%cs: !llvm.ptr, %flat: !llvm.ptr) -> i32 {
  %_k1_i32 = arith.constant 1 : i32
  %_k0_i32 = arith.constant 0 : i32
  %_k0_i1 = arith.constant false
  %_k92_i8 = arith.constant 92 : i8
  %_k1_i1 = arith.constant true
  %_k34_i8 = arith.constant 34 : i8
  %_k48_i8 = arith.constant 48 : i8
  %_k9_i8 = arith.constant 9 : i8
  %_k5_i8 = arith.constant 5 : i8
  %_k6_i8 = arith.constant 6 : i8
  %_k4_i8 = arith.constant 4 : i8
  %_k3_i32 = arith.constant 3 : i32
  %_k114_i8 = arith.constant 114 : i8
  %_k2_i32 = arith.constant 2 : i32
  %_k117_i8 = arith.constant 117 : i8
  %_k101_i8 = arith.constant 101 : i8
  %_k1_i8 = arith.constant 1 : i8
  %_k4_i32 = arith.constant 4 : i32
  %_k97_i8 = arith.constant 97 : i8
  %_k108_i8 = arith.constant 108 : i8
  %_k115_i8 = arith.constant 115 : i8
  %_k0_i8 = arith.constant 0 : i8
  %_k46_i8 = arith.constant 46 : i8
  %_k32_i8 = arith.constant 32 : i8
  %_k43_i8 = arith.constant 43 : i8
  %_k45_i8 = arith.constant 45 : i8
  %_k3_i8 = arith.constant 3 : i8
  %_k5_i32 = arith.constant 5 : i32
  %n = llvm.load %cs : !llvm.ptr -> i32
  %dp = llvm.getelementptr inbounds %cs[0, 1] : (!llvm.ptr) -> !llvm.ptr, !chars
  %s = llvm.load %dp : !llvm.ptr -> !llvm.ptr
  %rp = llvm.getelementptr inbounds %flat[0, 3] : (!llvm.ptr) -> !llvm.ptr, !flat
  %room = llvm.load %rp : !llvm.ptr -> i32
  %p4 = llvm.getelementptr inbounds %flat[0, 4] : (!llvm.ptr) -> !llvm.ptr, !flat
  %span = llvm.load %p4 : !llvm.ptr -> !llvm.ptr
  %p5 = llvm.getelementptr inbounds %flat[0, 5] : (!llvm.ptr) -> !llvm.ptr, !flat
  %tag = llvm.load %p5 : !llvm.ptr -> !llvm.ptr
  %p9 = llvm.getelementptr inbounds %flat[0, 9] : (!llvm.ptr) -> !llvm.ptr, !flat
  %work = llvm.load %p9 : !llvm.ptr -> !llvm.ptr
  %rows = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %sp = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %i = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %inq = llvm.alloca %_k1_i32 x i1 : (i32) -> !llvm.ptr
  %esc = llvm.alloca %_k1_i32 x i1 : (i32) -> !llvm.ptr
  llvm.store %_k0_i32, %rows : i32, !llvm.ptr
  llvm.store %_k0_i32, %sp : i32, !llvm.ptr
  llvm.store %_k0_i32, %i : i32, !llvm.ptr
  llvm.store %_k0_i1, %inq : i1, !llvm.ptr
  llvm.store %_k0_i1, %esc : i1, !llvm.ptr
  cf.br ^loop
^loop:
  %iv = llvm.load %i : !llvm.ptr -> i32
  %end = arith.cmpi uge, %iv, %n : i32
  cf.cond_br %end, ^flush, ^body
^body:
  %c = func.call @at8(%s, %iv) : (!llvm.ptr, i32) -> i8
  %q = llvm.load %inq : !llvm.ptr -> i1
  cf.cond_br %q, ^inquote, ^outside
^inquote:
  %e = llvm.load %esc : !llvm.ptr -> i1
  cf.cond_br %e, ^unesc, ^q2
^unesc:
  llvm.store %_k0_i1, %esc : i1, !llvm.ptr
  cf.br ^next
^q2:
  %isbs = arith.cmpi eq, %c, %_k92_i8 : i8
  cf.cond_br %isbs, ^setesc, ^q3
^setesc:
  llvm.store %_k1_i1, %esc : i1, !llvm.ptr
  cf.br ^next
^q3:
  %isq = arith.cmpi eq, %c, %_k34_i8 : i8
  cf.cond_br %isq, ^closestr, ^next
^closestr:
  llvm.store %_k0_i1, %inq : i1, !llvm.ptr
  func.call @jpop(%span, %work, %sp, %iv) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32) -> ()
  cf.br ^next
^outside:
  cf.switch %c : i8, [
    default: ^other,
    123: ^open_obj,
    91: ^open_arr,
    125: ^shut,
    93: ^shut,
    34: ^open_str,
    116: ^lit_t,
    102: ^lit_f,
    110: ^lit_n,
    45: ^number,
    43: ^number
  ]
^other:
  %dd = arith.subi %c, %_k48_i8 : i8
  %isd = arith.cmpi ule, %dd, %_k9_i8 : i8
  cf.cond_br %isd, ^number, ^next
^open_obj:
  %okA = func.call @jpush(%span, %tag, %work, %rows, %sp, %room, %iv, %_k5_i8) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i8) -> i1
  cf.cond_br %okA, ^next, ^roomfault
^open_arr:
  %okB = func.call @jpush(%span, %tag, %work, %rows, %sp, %room, %iv, %_k6_i8) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i8) -> i1
  cf.cond_br %okB, ^next, ^roomfault
^shut:
  func.call @jpop(%span, %work, %sp, %iv) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32) -> ()
  cf.br ^next
^open_str:
  %okC = func.call @jpush(%span, %tag, %work, %rows, %sp, %room, %iv, %_k4_i8) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i8) -> i1
  llvm.store %_k1_i1, %inq : i1, !llvm.ptr
  cf.cond_br %okC, ^next, ^roomfault
^lit_t:
  %rt = arith.subi %n, %iv : i32
  %okt = arith.cmpi ugt, %rt, %_k3_i32 : i32
  cf.cond_br %okt, ^lt1, ^next
^lt1:
  %t1i = arith.addi %iv, %_k1_i32 : i32
  %t1 = func.call @at8(%s, %t1i) : (!llvm.ptr, i32) -> i8
  %t1ok = arith.cmpi eq, %t1, %_k114_i8 : i8
  %t2i = arith.addi %iv, %_k2_i32 : i32
  %t2 = func.call @at8(%s, %t2i) : (!llvm.ptr, i32) -> i8
  %t2ok = arith.cmpi eq, %t2, %_k117_i8 : i8
  %t3i = arith.addi %iv, %_k3_i32 : i32
  %t3 = func.call @at8(%s, %t3i) : (!llvm.ptr, i32) -> i8
  %t3ok = arith.cmpi eq, %t3, %_k101_i8 : i8
  %ta = arith.andi %t1ok, %t2ok : i1
  %tb = arith.andi %ta, %t3ok : i1
  cf.cond_br %tb, ^lt_ok, ^next
^lt_ok:
  %okD = func.call @add(%span, %tag, %rows, %room, %iv, %t3i, %_k1_i8) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> i1
  llvm.store %t3i, %i : i32, !llvm.ptr
  cf.cond_br %okD, ^next, ^roomfault
^lit_f:
  %rf = arith.subi %n, %iv : i32
  %okf = arith.cmpi ugt, %rf, %_k4_i32 : i32
  cf.cond_br %okf, ^lf1, ^next
^lf1:
  %f1i = arith.addi %iv, %_k1_i32 : i32
  %f1 = func.call @at8(%s, %f1i) : (!llvm.ptr, i32) -> i8
  %f1ok = arith.cmpi eq, %f1, %_k97_i8 : i8
  %f2i = arith.addi %iv, %_k2_i32 : i32
  %f2 = func.call @at8(%s, %f2i) : (!llvm.ptr, i32) -> i8
  %f2ok = arith.cmpi eq, %f2, %_k108_i8 : i8
  %f3i = arith.addi %iv, %_k3_i32 : i32
  %f3 = func.call @at8(%s, %f3i) : (!llvm.ptr, i32) -> i8
  %f3ok = arith.cmpi eq, %f3, %_k115_i8 : i8
  %f4i = arith.addi %iv, %_k4_i32 : i32
  %f4 = func.call @at8(%s, %f4i) : (!llvm.ptr, i32) -> i8
  %f4ok = arith.cmpi eq, %f4, %_k101_i8 : i8
  %fa = arith.andi %f1ok, %f2ok : i1
  %fb = arith.andi %f3ok, %f4ok : i1
  %fc = arith.andi %fa, %fb : i1
  cf.cond_br %fc, ^lf_ok, ^next
^lf_ok:
  %okE = func.call @add(%span, %tag, %rows, %room, %iv, %f4i, %_k1_i8) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> i1
  llvm.store %f4i, %i : i32, !llvm.ptr
  cf.cond_br %okE, ^next, ^roomfault
^lit_n:
  %rn = arith.subi %n, %iv : i32
  %okn = arith.cmpi ugt, %rn, %_k3_i32 : i32
  cf.cond_br %okn, ^ln1, ^next
^ln1:
  %n1i = arith.addi %iv, %_k1_i32 : i32
  %n1 = func.call @at8(%s, %n1i) : (!llvm.ptr, i32) -> i8
  %n1ok = arith.cmpi eq, %n1, %_k117_i8 : i8
  %n2i = arith.addi %iv, %_k2_i32 : i32
  %n2 = func.call @at8(%s, %n2i) : (!llvm.ptr, i32) -> i8
  %n2ok = arith.cmpi eq, %n2, %_k108_i8 : i8
  %n3i = arith.addi %iv, %_k3_i32 : i32
  %n3 = func.call @at8(%s, %n3i) : (!llvm.ptr, i32) -> i8
  %n3ok = arith.cmpi eq, %n3, %_k108_i8 : i8
  %na = arith.andi %n1ok, %n2ok : i1
  %nb = arith.andi %na, %n3ok : i1
  cf.cond_br %nb, ^ln_ok, ^next
^ln_ok:
  %okF = func.call @add(%span, %tag, %rows, %room, %iv, %n3i, %_k0_i8) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> i1
  llvm.store %n3i, %i : i32, !llvm.ptr
  cf.cond_br %okF, ^next, ^roomfault
^number:
  cf.br ^numl(%iv : i32)
^numl(%j: i32):
  %jin = arith.cmpi ult, %j, %n : i32
  cf.cond_br %jin, ^numc, ^numend(%j : i32)
^numc:
  %d = func.call @at8(%s, %j) : (!llvm.ptr, i32) -> i8
  %dg = arith.subi %d, %_k48_i8 : i8
  %d1 = arith.cmpi ule, %dg, %_k9_i8 : i8
  %d2 = arith.cmpi eq, %d, %_k46_i8 : i8
  %dl = arith.ori %d, %_k32_i8 : i8
  %d3 = arith.cmpi eq, %dl, %_k101_i8 : i8
  %d4 = arith.cmpi eq, %d, %_k43_i8 : i8
  %d5 = arith.cmpi eq, %d, %_k45_i8 : i8
  %da = arith.ori %d1, %d2 : i1
  %db = arith.ori %d3, %d4 : i1
  %dc = arith.ori %db, %d5 : i1
  %dd2 = arith.ori %da, %dc : i1
  cf.cond_br %dd2, ^numb, ^numend(%j : i32)
^numb:
  %j1 = arith.addi %j, %_k1_i32 : i32
  cf.br ^numl(%j1 : i32)
^numend(%je: i32):
  %jm = arith.subi %je, %_k1_i32 : i32
  %okG = func.call @add(%span, %tag, %rows, %room, %iv, %jm, %_k3_i8) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> i1
  llvm.store %je, %i : i32, !llvm.ptr
  cf.cond_br %okG, ^loop, ^roomfault
^next:
  %ivn = llvm.load %i : !llvm.ptr -> i32
  %ip1 = arith.addi %ivn, %_k1_i32 : i32
  llvm.store %ip1, %i : i32, !llvm.ptr
  cf.br ^loop
^flush:
  %nm1 = arith.subi %n, %_k1_i32 : i32
  cf.br ^fl
^fl:
  %fs = llvm.load %sp : !llvm.ptr -> i32
  %fnz = arith.cmpi ne, %fs, %_k0_i32 : i32
  cf.cond_br %fnz, ^flb, ^built
^flb:
  func.call @jpop(%span, %work, %sp, %nm1) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32) -> ()
  cf.br ^fl
^built:
  %total = llvm.load %rows : !llvm.ptr -> i32
  %r = func.call @fin(%flat, %total, %n, %_k0_i32, %_k0_i32, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %r : i32
^roomfault:
  %rtot = llvm.load %rows : !llvm.ptr -> i32
  %rat = llvm.load %i : !llvm.ptr -> i32
  %rr = func.call @fin(%flat, %rtot, %n, %_k5_i32, %rat, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %rr : i32
}


// confix_scan_cbor: Syntax.scanCbor0 - the CBOR scanner, translated op for op from confix.ll.
func.func @confix_scan_cbor(%cs: !llvm.ptr, %flat: !llvm.ptr) -> i32 {
  %_k1_i32 = arith.constant 1 : i32
  %_k0_i32 = arith.constant 0 : i32
  %_k3_i64 = arith.constant 3 : i64
  %_k4_i32 = arith.constant 4 : i32
  %_km5_i32 = arith.constant -5 : i32
  %_km1_i8 = arith.constant -1 : i8
  %_k2_i32 = arith.constant 2 : i32
  %_k5_i32 = arith.constant 5 : i32
  %_k31_i32 = arith.constant 31 : i32
  %_k2_i8 = arith.constant 2 : i8
  %_k0_i64 = arith.constant 0 : i64
  %_k7_i8 = arith.constant 7 : i8
  %_k4_i8 = arith.constant 4 : i8
  %_k6_i8 = arith.constant 6 : i8
  %_k5_i8 = arith.constant 5 : i8
  %_k20_i32 = arith.constant 20 : i32
  %_k21_i32 = arith.constant 21 : i32
  %_k24_i32 = arith.constant 24 : i32
  %_k25_i32 = arith.constant 25 : i32
  %_k26_i32 = arith.constant 26 : i32
  %_k27_i32 = arith.constant 27 : i32
  %_k3_i8 = arith.constant 3 : i8
  %_k0_i8 = arith.constant 0 : i8
  %_k1_i8 = arith.constant 1 : i8
  %_k8_i32 = arith.constant 8 : i32
  %n = llvm.load %cs : !llvm.ptr -> i32
  %dp = llvm.getelementptr inbounds %cs[0, 1] : (!llvm.ptr) -> !llvm.ptr, !chars
  %s = llvm.load %dp : !llvm.ptr -> !llvm.ptr
  %rp = llvm.getelementptr inbounds %flat[0, 3] : (!llvm.ptr) -> !llvm.ptr, !flat
  %room = llvm.load %rp : !llvm.ptr -> i32
  %p4 = llvm.getelementptr inbounds %flat[0, 4] : (!llvm.ptr) -> !llvm.ptr, !flat
  %span = llvm.load %p4 : !llvm.ptr -> !llvm.ptr
  %p5 = llvm.getelementptr inbounds %flat[0, 5] : (!llvm.ptr) -> !llvm.ptr, !flat
  %tag = llvm.load %p5 : !llvm.ptr -> !llvm.ptr
  %p9 = llvm.getelementptr inbounds %flat[0, 9] : (!llvm.ptr) -> !llvm.ptr, !flat
  %work = llvm.load %p9 : !llvm.ptr -> !llvm.ptr
  %pos = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %rows = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %fp = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %fault = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %fat = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  llvm.store %_k0_i32, %pos : i32, !llvm.ptr
  llvm.store %_k0_i32, %rows : i32, !llvm.ptr
  llvm.store %_k0_i32, %fp : i32, !llvm.ptr
  llvm.store %_k0_i32, %fault : i32, !llvm.ptr
  llvm.store %_k0_i32, %fat : i32, !llvm.ptr
  cf.br ^top
^top:
  %fpv = llvm.load %fp : !llvm.ptr -> i32
  %noframe = arith.cmpi eq, %fpv, %_k0_i32 : i32
  cf.cond_br %noframe, ^top_root, ^top_frame
^top_root:
  %pr = llvm.load %pos : !llvm.ptr -> i32
  %more = arith.cmpi slt, %pr, %n : i32
  cf.cond_br %more, ^parse, ^end
^top_frame:
  %fi = arith.subi %fpv, %_k1_i32 : i32
  %fz = arith.extui %fi : i32 to i64
  %f3 = arith.muli %fz, %_k3_i64 : i64
  %fb = llvm.getelementptr inbounds %work[%f3] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %frow = llvm.load %fb : !llvm.ptr -> i32
  %fremp = llvm.getelementptr inbounds %fb[1] : (!llvm.ptr) -> !llvm.ptr, i32
  %frem = llvm.load %fremp : !llvm.ptr -> i32
  %fflp = llvm.getelementptr inbounds %fb[2] : (!llvm.ptr) -> !llvm.ptr, i32
  %ffl = llvm.load %fflp : !llvm.ptr -> i32
  %fi1 = arith.andi %ffl, %_k1_i32 : i32
  %indef = arith.cmpi ne, %fi1, %_k0_i32 : i32
  cf.cond_br %indef, ^f_indef, ^f_def
^f_def:
  %rem_gt = arith.cmpi sgt, %frem, %_k0_i32 : i32
  cf.cond_br %rem_gt, ^f_def_take, ^finish
^f_def_take:
  %rem1 = arith.subi %frem, %_k1_i32 : i32
  llvm.store %rem1, %fremp : i32, !llvm.ptr
  cf.br ^parse
^f_indef:
  %pd = arith.andi %ffl, %_k4_i32 : i32
  %pending = arith.cmpi ne, %pd, %_k0_i32 : i32
  cf.cond_br %pending, ^f_value, ^f_chk
^f_value:
  %fl_clr = arith.andi %ffl, %_km5_i32 : i32
  llvm.store %fl_clr, %fflp : i32, !llvm.ptr
  cf.br ^parse
^f_chk:
  %pc = llvm.load %pos : !llvm.ptr -> i32
  %lt = arith.cmpi slt, %pc, %n : i32
  cf.cond_br %lt, ^f_chk2, ^finish
^f_chk2:
  %inr = arith.cmpi ult, %pc, %n : i32
  cf.cond_br %inr, ^f_chk3, ^trunc_pc
^f_chk3:
  %bb = func.call @at8(%s, %pc) : (!llvm.ptr, i32) -> i8
  %isbrk = arith.cmpi eq, %bb, %_km1_i8 : i8
  cf.cond_br %isbrk, ^finish, ^f_take
^f_take:
  %fm = arith.andi %ffl, %_k2_i32 : i32
  %ismap = arith.cmpi ne, %fm, %_k0_i32 : i32
  %fl_set = arith.ori %ffl, %_k4_i32 : i32
  %fl_new = arith.select %ismap, %fl_set, %ffl : i32
  llvm.store %fl_new, %fflp : i32, !llvm.ptr
  cf.br ^parse
^finish:
  %pf = llvm.load %pos : !llvm.ptr -> i32
  %inb = arith.cmpi slt, %pf, %n : i32
  %consume = arith.andi %indef, %inb : i1
  %pf1 = arith.addi %pf, %_k1_i32 : i32
  %pf2 = arith.select %consume, %pf1, %pf : i32
  llvm.store %pf2, %pos : i32, !llvm.ptr
  %fclose = arith.subi %pf2, %_k1_i32 : i32
  func.call @setclose(%span, %frow, %fclose) : (!llvm.ptr, i32, i32) -> ()
  llvm.store %fi, %fp : i32, !llvm.ptr
  cf.br ^top
^parse:
  %pp = llvm.load %pos : !llvm.ptr -> i32
  %pin = arith.cmpi ult, %pp, %n : i32
  cf.cond_br %pin, ^head, ^trunc_pp
^head:
  %ib = func.call @at8(%s, %pp) : (!llvm.ptr, i32) -> i8
  %ibz = arith.extui %ib : i8 to i32
  %major = arith.shrui %ibz, %_k5_i32 : i32
  %ai = arith.andi %ibz, %_k31_i32 : i32
  %p1h = arith.addi %pp, %_k1_i32 : i32
  cf.switch %major : i32, [
    default: ^m7,
    0: ^m01,
    1: ^m01,
    2: ^m23,
    3: ^m23,
    4: ^m45,
    5: ^m45,
    6: ^m6
  ]
^m01:
  %r01 = func.call @readlen(%s, %n, %p1h, %ai) : (!llvm.ptr, i32, i32, i32) -> !len
  %f01 = llvm.extractvalue %r01[2] : !len
  %bad01 = arith.cmpi ne, %f01, %_k0_i32 : i32
  cf.cond_br %bad01, ^rl_fault01, ^m01b
^rl_fault01:
  %a01 = llvm.extractvalue %r01[1] : !len
  cf.br ^rl_fault(%f01, %a01 : i32, i32)
^m01b:
  %nx01 = llvm.extractvalue %r01[1] : !len
  %c01 = arith.subi %nx01, %_k1_i32 : i32
  %ok01 = func.call @add(%span, %tag, %rows, %room, %pp, %c01, %_k2_i8) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> i1
  cf.cond_br %ok01, ^m01c, ^roomfault
^m01c:
  llvm.store %nx01, %pos : i32, !llvm.ptr
  cf.br ^top
^m23:
  %r23 = func.call @readlen(%s, %n, %p1h, %ai) : (!llvm.ptr, i32, i32, i32) -> !len
  %f23 = llvm.extractvalue %r23[2] : !len
  %bad23 = arith.cmpi ne, %f23, %_k0_i32 : i32
  cf.cond_br %bad23, ^rl_fault23, ^m23b
^rl_fault23:
  %a23 = llvm.extractvalue %r23[1] : !len
  cf.br ^rl_fault(%f23, %a23 : i32, i32)
^m23b:
  %len23 = llvm.extractvalue %r23[0] : !len
  %nx23 = llvm.extractvalue %r23[1] : !len
  %indef23 = arith.cmpi slt, %len23, %_k0_i64 : i64
  cf.cond_br %indef23, ^m23_skip, ^m23_item
^m23_skip:
  llvm.store %nx23, %pos : i32, !llvm.ptr
  cf.br ^top
^m23_item:
  %l32 = arith.trunci %len23 : i64 to i32
  %np23 = arith.addi %nx23, %l32 : i32
  %c23 = arith.subi %np23, %_k1_i32 : i32
  %fwd = arith.cmpi sgt, %np23, %pp : i32
  cf.cond_br %fwd, ^m23_add, ^m23_back
^m23_back:
  %negp = arith.cmpi slt, %np23, %_k0_i32 : i32
  cf.cond_br %negp, ^trunc_np, ^backward
^m23_add:
  %is2 = arith.cmpi eq, %major, %_k2_i32 : i32
  %t23 = arith.select %is2, %_k7_i8, %_k4_i8 : i8
  %ok23 = func.call @add(%span, %tag, %rows, %room, %pp, %c23, %t23) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> i1
  cf.cond_br %ok23, ^m23_done, ^roomfault
^m23_done:
  llvm.store %np23, %pos : i32, !llvm.ptr
  cf.br ^top
^m45:
  %r45 = func.call @readlen(%s, %n, %p1h, %ai) : (!llvm.ptr, i32, i32, i32) -> !len
  %f45 = llvm.extractvalue %r45[2] : !len
  %bad45 = arith.cmpi ne, %f45, %_k0_i32 : i32
  cf.cond_br %bad45, ^rl_fault45, ^m45b
^rl_fault45:
  %a45 = llvm.extractvalue %r45[1] : !len
  cf.br ^rl_fault(%f45, %a45 : i32, i32)
^m45b:
  %len45 = llvm.extractvalue %r45[0] : !len
  %nx45 = llvm.extractvalue %r45[1] : !len
  %is4 = arith.cmpi eq, %major, %_k4_i32 : i32
  %t45 = arith.select %is4, %_k6_i8, %_k5_i8 : i8
  %ok45 = func.call @add(%span, %tag, %rows, %room, %pp, %pp, %t45) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> i1
  cf.cond_br %ok45, ^m45c, ^roomfault
^m45c:
  %row45 = llvm.load %rows : !llvm.ptr -> i32
  %rowid = arith.subi %row45, %_k1_i32 : i32
  %ind45 = arith.cmpi slt, %len45, %_k0_i64 : i64
  %l45 = arith.trunci %len45 : i64 to i32
  %dbl = arith.shli %l45, %_k1_i32 : i32
  %cnt = arith.select %is4, %l45, %dbl : i32
  %neg = arith.cmpi slt, %cnt, %_k0_i32 : i32
  %cnt1 = arith.select %neg, %_k0_i32, %cnt : i32
  %rem45 = arith.select %ind45, %_k0_i32, %cnt1 : i32
  %fl_i = arith.select %ind45, %_k1_i32, %_k0_i32 : i32
  %fl_m = arith.select %is4, %_k0_i32, %_k2_i32 : i32
  %fl45 = arith.ori %fl_i, %fl_m : i32
  %fpn = llvm.load %fp : !llvm.ptr -> i32
  %fnz = arith.extui %fpn : i32 to i64
  %fn3 = arith.muli %fnz, %_k3_i64 : i64
  %nb = llvm.getelementptr inbounds %work[%fn3] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  llvm.store %rowid, %nb : i32, !llvm.ptr
  %nbr = llvm.getelementptr inbounds %nb[1] : (!llvm.ptr) -> !llvm.ptr, i32
  llvm.store %rem45, %nbr : i32, !llvm.ptr
  %nbf = llvm.getelementptr inbounds %nb[2] : (!llvm.ptr) -> !llvm.ptr, i32
  llvm.store %fl45, %nbf : i32, !llvm.ptr
  %fpn1 = arith.addi %fpn, %_k1_i32 : i32
  llvm.store %fpn1, %fp : i32, !llvm.ptr
  llvm.store %nx45, %pos : i32, !llvm.ptr
  cf.br ^top
^m6:
  %r6 = func.call @readlen(%s, %n, %p1h, %ai) : (!llvm.ptr, i32, i32, i32) -> !len
  %f6 = llvm.extractvalue %r6[2] : !len
  %bad6 = arith.cmpi ne, %f6, %_k0_i32 : i32
  cf.cond_br %bad6, ^rl_fault6, ^m6b
^rl_fault6:
  %a6 = llvm.extractvalue %r6[1] : !len
  cf.br ^rl_fault(%f6, %a6 : i32, i32)
^m6b:
  %nx6 = llvm.extractvalue %r6[1] : !len
  llvm.store %nx6, %pos : i32, !llvm.ptr
  cf.br ^parse
^m7:
  %e20 = arith.cmpi eq, %ai, %_k20_i32 : i32
  %e21 = arith.cmpi eq, %ai, %_k21_i32 : i32
  %e24 = arith.cmpi eq, %ai, %_k24_i32 : i32
  %e25 = arith.cmpi eq, %ai, %_k25_i32 : i32
  %e26 = arith.cmpi eq, %ai, %_k26_i32 : i32
  %e27 = arith.cmpi eq, %ai, %_k27_i32 : i32
  %isbool = arith.ori %e20, %e21 : i1
  %isdbl1 = arith.ori %e25, %e26 : i1
  %isdbl = arith.ori %isdbl1, %e27 : i1
  %t7a = arith.select %isdbl, %_k3_i8, %_k0_i8 : i8
  %t7 = arith.select %isbool, %_k1_i8, %t7a : i8
  %z24 = arith.select %e24, %_k1_i32, %_k0_i32 : i32
  %z25 = arith.select %e25, %_k2_i32, %z24 : i32
  %z26 = arith.select %e26, %_k4_i32, %z25 : i32
  %sz7 = arith.select %e27, %_k8_i32, %z26 : i32
  %c7 = arith.addi %pp, %sz7 : i32
  %ok7 = func.call @add(%span, %tag, %rows, %room, %pp, %c7, %t7) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i32, i32, i32, i8) -> i1
  cf.cond_br %ok7, ^m7b, ^roomfault
^m7b:
  %np7a = arith.addi %pp, %_k1_i32 : i32
  %np7 = arith.addi %np7a, %sz7 : i32
  llvm.store %np7, %pos : i32, !llvm.ptr
  cf.br ^top
^end:
  %total = llvm.load %rows : !llvm.ptr -> i32
  %rend = func.call @fin(%flat, %total, %n, %_k0_i32, %_k0_i32, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %rend : i32
^rl_fault(%rlf: i32, %rla: i32):
  %rlt = llvm.load %rows : !llvm.ptr -> i32
  %rlr = func.call @fin(%flat, %rlt, %n, %rlf, %rla, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %rlr : i32
^trunc_pc:
  %tct = llvm.load %rows : !llvm.ptr -> i32
  %tcr = func.call @fin(%flat, %tct, %n, %_k1_i32, %pc, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %tcr : i32
^trunc_np:
  %tnt = llvm.load %rows : !llvm.ptr -> i32
  %tnr = func.call @fin(%flat, %tnt, %n, %_k1_i32, %np23, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %tnr : i32
^trunc_pp:
  %tpt = llvm.load %rows : !llvm.ptr -> i32
  %tpr = func.call @fin(%flat, %tpt, %n, %_k1_i32, %pp, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %tpr : i32
^backward:
  %bwt = llvm.load %rows : !llvm.ptr -> i32
  %bwr = func.call @fin(%flat, %bwt, %n, %_k4_i32, %pp, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %bwr : i32
^roomfault:
  %rmt = llvm.load %rows : !llvm.ptr -> i32
  %rmp = llvm.load %pos : !llvm.ptr -> i32
  %rmr = func.call @fin(%flat, %rmt, %n, %_k5_i32, %rmp, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %rmr : i32
}


// confix_scan_yaml: the YAML scanner, translated op for op from confix.ll.
func.func @confix_scan_yaml(%cs: !llvm.ptr, %flat: !llvm.ptr) -> i32 {
  %_k1_i32 = arith.constant 1 : i32
  %_zero1 = llvm.mlir.zero : !yaml
  %_k0_i32 = arith.constant 0 : i32
  %_k2_i32 = arith.constant 2 : i32
  %_k3_i32 = arith.constant 3 : i32
  %_k5_i32 = arith.constant 5 : i32
  %_km1_i32 = arith.constant -1 : i32
  %_k123_i8 = arith.constant 123 : i8
  %_k91_i8 = arith.constant 91 : i8
  %_k4_i64 = arith.constant 4 : i64
  %_k4_i32 = arith.constant 4 : i32
  %_k11_i32 = arith.constant 11 : i32
  %_k45_i8 = arith.constant 45 : i8
  %_k6_i8 = arith.constant 6 : i8
  %_null = llvm.mlir.zero : !llvm.ptr
  %_k5_i8 = arith.constant 5 : i8
  %_k32_i32 = arith.constant 32 : i32
  %_k31_i32 = arith.constant 31 : i32
  %_k9_i32 = arith.constant 9 : i32
  %_k10_i32 = arith.constant 10 : i32
  %_k6_i32 = arith.constant 6 : i32
  %_k7_i32 = arith.constant 7 : i32
  %_k8_i32 = arith.constant 8 : i32
  %_k58_i8 = arith.constant 58 : i8
  %_k13_i32 = arith.constant 13 : i32
  %n = llvm.load %cs : !llvm.ptr -> i32
  %dp = llvm.getelementptr inbounds %cs[0, 1] : (!llvm.ptr) -> !llvm.ptr, !chars
  %s = llvm.load %dp : !llvm.ptr -> !llvm.ptr
  %rp = llvm.getelementptr inbounds %flat[0, 3] : (!llvm.ptr) -> !llvm.ptr, !flat
  %room = llvm.load %rp : !llvm.ptr -> i32
  %p4 = llvm.getelementptr inbounds %flat[0, 4] : (!llvm.ptr) -> !llvm.ptr, !flat
  %span = llvm.load %p4 : !llvm.ptr -> !llvm.ptr
  %p5 = llvm.getelementptr inbounds %flat[0, 5] : (!llvm.ptr) -> !llvm.ptr, !flat
  %tag = llvm.load %p5 : !llvm.ptr -> !llvm.ptr
  %p9 = llvm.getelementptr inbounds %flat[0, 9] : (!llvm.ptr) -> !llvm.ptr, !flat
  %work = llvm.load %p9 : !llvm.ptr -> !llvm.ptr
  %Y = llvm.alloca %_k1_i32 x !yaml : (i32) -> !llvm.ptr
  %pk = llvm.alloca %_k1_i32 x !llvm.array<4 x i32> : (i32) -> !llvm.ptr
  %v_ln = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %v_a = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %v_b = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %pi_a = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %pi_size = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %pi_map = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %pi_line = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %t_a = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %t_b = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %k_a = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %k_b = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %a_ns = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %a_bs = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  %a_end = llvm.alloca %_k1_i32 x i32 : (i32) -> !llvm.ptr
  llvm.store %_zero1, %Y : !yaml, !llvm.ptr
  func.call @yptrset(%Y, %_k0_i32, %s) : (!llvm.ptr, i32, !llvm.ptr) -> ()
  func.call @yptrset(%Y, %_k2_i32, %span) : (!llvm.ptr, i32, !llvm.ptr) -> ()
  func.call @yptrset(%Y, %_k3_i32, %tag) : (!llvm.ptr, i32, !llvm.ptr) -> ()
  func.call @yset(%Y, %_k0_i32, %n) : (!llvm.ptr, i32, i32) -> ()
  func.call @yset(%Y, %_k2_i32, %room) : (!llvm.ptr, i32, i32) -> ()
  func.call @yset(%Y, %_k5_i32, %_km1_i32) : (!llvm.ptr, i32, i32) -> ()
  %fnw = func.call @y_firstnonws(%s, %n) : (!llvm.ptr, i32) -> i32
  %hasnw = arith.cmpi sge, %fnw, %_k0_i32 : i32
  cf.cond_br %hasnw, ^chkj, ^noj
^chkj:
  %fch = func.call @at8(%s, %fnw) : (!llvm.ptr, i32) -> i8
  %isbrace = arith.cmpi eq, %fch, %_k123_i8 : i8
  %isbrack = arith.cmpi eq, %fch, %_k91_i8 : i8
  %isjson = arith.ori %isbrace, %isbrack : i1
  cf.cond_br %isjson, ^json, ^noj
^json:
  %rj = func.call @confix_scan_json(%cs, %flat) : (!llvm.ptr, !llvm.ptr) -> i32
  return %rj : i32
^noj:
  %n1 = arith.addi %n, %_k1_i32 : i32
  cf.br ^setup
^setup:
  func.call @yptrset(%Y, %_k1_i32, %work) : (!llvm.ptr, i32, !llvm.ptr) -> ()
  %n1z = arith.extui %n1 : i32 to i64
  %tw = arith.muli %n1z, %_k4_i64 : i64
  %frames = llvm.getelementptr inbounds %work[%tw] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  func.call @yptrset(%Y, %_k4_i32, %frames) : (!llvm.ptr, i32, !llvm.ptr) -> ()
  func.call @yset(%Y, %_k11_i32, %n1) : (!llvm.ptr, i32, i32) -> ()
  func.call @y_lines(%Y) : (!llvm.ptr) -> ()
  cf.br ^block
^block:
  %bf = func.call @y_peek(%Y, %pk) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %bf, ^bhave, ^bnone
^bnone:
  %bL = func.call @yget(%Y, %_k1_i32) : (!llvm.ptr, i32) -> i32
  %bst = func.call @y_scalar_row(%Y, %bL, %bL, %_k0_i32) : (!llvm.ptr, i32, i32, i32) -> i32
  %bbad = arith.cmpi ne, %bst, %_k0_i32 : i32
  cf.cond_br %bbad, ^fail, ^bnone2
^bnone2:
  cf.br ^resume
^bhave:
  %bk0 = llvm.getelementptr inbounds %pk[0, 0] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %bln = llvm.load %bk0 : !llvm.ptr -> i32
  %bk1 = llvm.getelementptr inbounds %pk[0, 1] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %bind = llvm.load %bk1 : !llvm.ptr -> i32
  %bk2 = llvm.getelementptr inbounds %pk[0, 2] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %bcs = llvm.load %bk2 : !llvm.ptr -> i32
  %bk3 = llvm.getelementptr inbounds %pk[0, 3] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %bct = llvm.load %bk3 : !llvm.ptr -> i32
  %bc0 = func.call @at8(%s, %bcs) : (!llvm.ptr, i32) -> i8
  %bdash = arith.cmpi eq, %bc0, %_k45_i8 : i8
  cf.cond_br %bdash, ^pseq, ^bmap
^bmap:
  %bcol = func.call @y_findcolon(%Y, %bcs, %bct) : (!llvm.ptr, i32, i32) -> i32
  %bhas = arith.cmpi sge, %bcol, %_k0_i32 : i32
  cf.cond_br %bhas, ^pmap, ^pscal
^pseq:
  %sli = func.call @yget(%Y, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %sline = arith.addi %sli, %_k1_i32 : i32
  %sst = func.call @y_container(%Y, %_k6_i8, %sline) : (!llvm.ptr, i8, i32) -> i32
  %sbad = arith.cmpi ne, %sst, %_k0_i32 : i32
  cf.cond_br %sbad, ^fail, ^pseq2
^pseq2:
  %sfr = func.call @y_push(%Y) : (!llvm.ptr) -> !llvm.ptr
  %snull = llvm.icmp "eq" %sfr, %_null : !llvm.ptr
  cf.cond_br %snull, ^fail, ^pseq3
^pseq3:
  %srows = func.call @yget(%Y, %_k3_i32) : (!llvm.ptr, i32) -> i32
  %srow = arith.subi %srows, %_k1_i32 : i32
  func.call @fset(%sfr, %_k0_i32, %_k2_i32) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%sfr, %_k1_i32, %bind) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%sfr, %_k3_i32, %srow) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^resume
^pmap:
  %mli = func.call @yget(%Y, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %mline = arith.addi %mli, %_k1_i32 : i32
  %mst = func.call @y_container(%Y, %_k5_i8, %mline) : (!llvm.ptr, i8, i32) -> i32
  %mbad = arith.cmpi ne, %mst, %_k0_i32 : i32
  cf.cond_br %mbad, ^fail, ^pmap2
^pmap2:
  %mfr = func.call @y_push(%Y) : (!llvm.ptr) -> !llvm.ptr
  %mnull = llvm.icmp "eq" %mfr, %_null : !llvm.ptr
  cf.cond_br %mnull, ^fail, ^pmap3
^pmap3:
  %mrows = func.call @yget(%Y, %_k3_i32) : (!llvm.ptr, i32) -> i32
  %mrow = arith.subi %mrows, %_k1_i32 : i32
  func.call @fset(%mfr, %_k0_i32, %_k0_i32) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%mfr, %_k1_i32, %bind) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%mfr, %_k3_i32, %mrow) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^resume
^pscal:
  %qli = func.call @yget(%Y, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %qstart = arith.addi %qli, %_k1_i32 : i32
  func.call @yset(%Y, %_k4_i32, %qstart) : (!llvm.ptr, i32, i32) -> ()
  llvm.store %bln, %a_end : i32, !llvm.ptr
  %qe0 = arith.addi %bcs, %bct : i32
  %qf = func.call @y_feed(%Y, %bcs, %qe0, %_k0_i32, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32) -> !pair
  %qns0 = llvm.extractvalue %qf[0] : !pair
  %qbs0 = llvm.extractvalue %qf[1] : !pair
  llvm.store %qns0, %a_ns : i32, !llvm.ptr
  llvm.store %qbs0, %a_bs : i32, !llvm.ptr
  cf.br ^qloop
^qloop:
  %qp = func.call @y_peek(%Y, %pk) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %qp, ^qhave, ^qdone
^qhave:
  %qk0 = llvm.getelementptr inbounds %pk[0, 0] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %qln = llvm.load %qk0 : !llvm.ptr -> i32
  %qk1 = llvm.getelementptr inbounds %pk[0, 1] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %qind = llvm.load %qk1 : !llvm.ptr -> i32
  %qk2 = llvm.getelementptr inbounds %pk[0, 2] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %qcs = llvm.load %qk2 : !llvm.ptr -> i32
  %qk3 = llvm.getelementptr inbounds %pk[0, 3] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %qct = llvm.load %qk3 : !llvm.ptr -> i32
  %qle = arith.cmpi sle, %qind, %bind : i32
  cf.cond_br %qle, ^qdone, ^qcol
^qcol:
  %qcc = func.call @y_findcolon(%Y, %qcs, %qct) : (!llvm.ptr, i32, i32) -> i32
  %qhas = arith.cmpi sge, %qcc, %_k0_i32 : i32
  cf.cond_br %qhas, ^qdone, ^qtake
^qtake:
  %qli2 = func.call @yget(%Y, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %qli3 = arith.addi %qli2, %_k1_i32 : i32
  func.call @yset(%Y, %_k4_i32, %qli3) : (!llvm.ptr, i32, i32) -> ()
  llvm.store %qln, %a_end : i32, !llvm.ptr
  %qns = llvm.load %a_ns : !llvm.ptr -> i32
  %qns1 = func.call @nstep(%qns, %_k32_i32) : (i32, i32) -> i32
  %qe1 = arith.addi %qcs, %qct : i32
  %qf2 = func.call @y_feed(%Y, %qcs, %qe1, %qns1, %_k31_i32) : (!llvm.ptr, i32, i32, i32, i32) -> !pair
  %qns2 = llvm.extractvalue %qf2[0] : !pair
  llvm.store %qns2, %a_ns : i32, !llvm.ptr
  llvm.store %_k31_i32, %a_bs : i32, !llvm.ptr
  cf.br ^qloop
^qdone:
  %qdns = llvm.load %a_ns : !llvm.ptr -> i32
  %qdbs = llvm.load %a_bs : !llvm.ptr -> i32
  %qkind = func.call @y_kind(%qdns, %qdbs) : (i32, i32) -> i32
  %qend = llvm.load %a_end : !llvm.ptr -> i32
  %qst = func.call @y_scalar_row(%Y, %qstart, %qend, %qkind) : (!llvm.ptr, i32, i32, i32) -> i32
  %qbad = arith.cmpi ne, %qst, %_k0_i32 : i32
  cf.cond_br %qbad, ^fail, ^qdone2
^qdone2:
  func.call @yset(%Y, %_k9_i32, %qend) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^resume
^resume:
  %rsp = func.call @yget(%Y, %_k10_i32) : (!llvm.ptr, i32) -> i32
  %rz = arith.cmpi eq, %rsp, %_k0_i32 : i32
  cf.cond_br %rz, ^finish, ^rdisp
^rdisp:
  %rsm = arith.subi %rsp, %_k1_i32 : i32
  %fr = func.call @y_frame(%Y, %rsm) : (!llvm.ptr, i32) -> !llvm.ptr
  %rpc = func.call @fget(%fr, %_k0_i32) : (!llvm.ptr, i32) -> i32
  %risinl = arith.cmpi eq, %rpc, %_k4_i32 : i32
  cf.cond_br %risinl, ^inl_run, ^rctx
^rctx:
  cf.switch %rpc : i32, [
    default: ^seq_after,
    0: ^map_loop,
    1: ^map_after,
    2: ^seq_loop
  ]
^map_loop:
  %mindent = func.call @fget(%fr, %_k1_i32) : (!llvm.ptr, i32) -> i32
  %mpk = func.call @y_peek(%Y, %pk) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %mpk, ^map_have, ^map_finish
^map_have:
  %mk0 = llvm.getelementptr inbounds %pk[0, 0] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %mln = llvm.load %mk0 : !llvm.ptr -> i32
  %mk1 = llvm.getelementptr inbounds %pk[0, 1] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %mind = llvm.load %mk1 : !llvm.ptr -> i32
  %mk2 = llvm.getelementptr inbounds %pk[0, 2] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %mcs = llvm.load %mk2 : !llvm.ptr -> i32
  %mk3 = llvm.getelementptr inbounds %pk[0, 3] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %mct = llvm.load %mk3 : !llvm.ptr -> i32
  %mless = arith.cmpi slt, %mind, %mindent : i32
  cf.cond_br %mless, ^map_finish, ^map_c2
^map_c2:
  %mmore = arith.cmpi sgt, %mind, %mindent : i32
  cf.cond_br %mmore, ^map_skip, ^map_c3
^map_skip:
  %msl = func.call @yget(%Y, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %msl1 = arith.addi %msl, %_k1_i32 : i32
  func.call @yset(%Y, %_k4_i32, %msl1) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%fr, %_k2_i32, %mln) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^map_loop
^map_c3:
  %mcol = func.call @y_findcolon(%Y, %mcs, %mct) : (!llvm.ptr, i32, i32) -> i32
  %mhas = arith.cmpi sge, %mcol, %_k0_i32 : i32
  cf.cond_br %mhas, ^map_ent, ^map_finish
^map_ent:
  %mel = func.call @yget(%Y, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %mel1 = arith.addi %mel, %_k1_i32 : i32
  func.call @yset(%Y, %_k4_i32, %mel1) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%fr, %_k2_i32, %mln) : (!llvm.ptr, i32, i32) -> ()
  %mke = arith.addi %mcs, %mcol : i32
  %mkr = func.call @y_trim(%Y, %mcs, %mke) : (!llvm.ptr, i32, i32) -> !pair
  %mka = llvm.extractvalue %mkr[0] : !pair
  %mkb = llvm.extractvalue %mkr[1] : !pair
  %mva0 = arith.addi %mke, %_k1_i32 : i32
  %mve0 = arith.addi %mcs, %mct : i32
  %mvr = func.call @y_trim(%Y, %mva0, %mve0) : (!llvm.ptr, i32, i32) -> !pair
  %mva = llvm.extractvalue %mvr[0] : !pair
  %mvb = llvm.extractvalue %mvr[1] : !pair
  %mklen = arith.subi %mkb, %mka : i32
  %mkst = func.call @y_key_row(%Y, %mln, %mklen) : (!llvm.ptr, i32, i32) -> i32
  %mkbad = arith.cmpi ne, %mkst, %_k0_i32 : i32
  cf.cond_br %mkbad, ^fail, ^map_ent2
^map_ent2:
  %mhasv = arith.cmpi sgt, %mvb, %mva : i32
  cf.cond_br %mhasv, ^map_val, ^map_noval
^map_val:
  llvm.store %mln, %v_ln : i32, !llvm.ptr
  llvm.store %mva, %v_a : i32, !llvm.ptr
  llvm.store %mvb, %v_b : i32, !llvm.ptr
  cf.br ^value_at
^map_noval:
  %mnp = func.call @y_peek(%Y, %pk) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %mnp, ^map_nv2, ^map_nullv
^map_nv2:
  %mnk1 = llvm.getelementptr inbounds %pk[0, 1] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %mnind = llvm.load %mnk1 : !llvm.ptr -> i32
  %mndeep = arith.cmpi sgt, %mnind, %mindent : i32
  cf.cond_br %mndeep, ^map_block, ^map_nullv
^map_block:
  func.call @fset(%fr, %_k0_i32, %_k1_i32) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^block
^map_nullv:
  %mnst = func.call @y_scalar_row(%Y, %mln, %mln, %_k0_i32) : (!llvm.ptr, i32, i32, i32) -> i32
  %mnbad = arith.cmpi ne, %mnst, %_k0_i32 : i32
  cf.cond_br %mnbad, ^fail, ^resume
^map_after:
  %mrv = func.call @yget(%Y, %_k9_i32) : (!llvm.ptr, i32) -> i32
  func.call @fset(%fr, %_k2_i32, %mrv) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%fr, %_k0_i32, %_k0_i32) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^map_loop
^map_finish:
  %mfend = func.call @fget(%fr, %_k2_i32) : (!llvm.ptr, i32) -> i32
  %mfrow = func.call @fget(%fr, %_k3_i32) : (!llvm.ptr, i32) -> i32
  %mfeo = func.call @y_endoff(%Y, %mfend) : (!llvm.ptr, i32) -> i32
  func.call @setclose(%span, %mfrow, %mfeo) : (!llvm.ptr, i32, i32) -> ()
  func.call @yset(%Y, %_k9_i32, %mfend) : (!llvm.ptr, i32, i32) -> ()
  %mfsp = func.call @yget(%Y, %_k10_i32) : (!llvm.ptr, i32) -> i32
  %mfsp1 = arith.subi %mfsp, %_k1_i32 : i32
  func.call @yset(%Y, %_k10_i32, %mfsp1) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^resume
^seq_loop:
  %sindent = func.call @fget(%fr, %_k1_i32) : (!llvm.ptr, i32) -> i32
  %spk = func.call @y_peek(%Y, %pk) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %spk, ^seq_have, ^seq_finish
^seq_have:
  %sk0 = llvm.getelementptr inbounds %pk[0, 0] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %sln = llvm.load %sk0 : !llvm.ptr -> i32
  %sk1 = llvm.getelementptr inbounds %pk[0, 1] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %sind = llvm.load %sk1 : !llvm.ptr -> i32
  %sk2 = llvm.getelementptr inbounds %pk[0, 2] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %scs = llvm.load %sk2 : !llvm.ptr -> i32
  %sk3 = llvm.getelementptr inbounds %pk[0, 3] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %sct = llvm.load %sk3 : !llvm.ptr -> i32
  %sless = arith.cmpi slt, %sind, %sindent : i32
  cf.cond_br %sless, ^seq_finish, ^seq_c2
^seq_c2:
  %sc0 = func.call @at8(%s, %scs) : (!llvm.ptr, i32) -> i8
  %sdash = arith.cmpi eq, %sc0, %_k45_i8 : i8
  cf.cond_br %sdash, ^seq_ent, ^seq_finish
^seq_ent:
  %sel = func.call @yget(%Y, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %sel1 = arith.addi %sel, %_k1_i32 : i32
  func.call @yset(%Y, %_k4_i32, %sel1) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%fr, %_k2_i32, %sln) : (!llvm.ptr, i32, i32) -> ()
  %sra0 = arith.addi %scs, %_k1_i32 : i32
  %sre0 = arith.addi %scs, %sct : i32
  %srr = func.call @y_trim(%Y, %sra0, %sre0) : (!llvm.ptr, i32, i32) -> !pair
  %sra = llvm.extractvalue %srr[0] : !pair
  %srb = llvm.extractvalue %srr[1] : !pair
  %shasrest = arith.cmpi sgt, %srb, %sra : i32
  cf.cond_br %shasrest, ^seq_rest, ^seq_empty
^seq_rest:
  %srlen = arith.subi %srb, %sra : i32
  %srcol = func.call @y_findcolon(%Y, %sra, %srlen) : (!llvm.ptr, i32, i32) -> i32
  %srhas = arith.cmpi sge, %srcol, %_k0_i32 : i32
  cf.cond_br %srhas, ^seq_nested, ^seq_val
^seq_val:
  llvm.store %sln, %v_ln : i32, !llvm.ptr
  llvm.store %sra, %v_a : i32, !llvm.ptr
  llvm.store %srb, %v_b : i32, !llvm.ptr
  cf.br ^value_at
^seq_nested:
  %snsaved = func.call @yget(%Y, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %snx = arith.subi %snsaved, %_k1_i32 : i32
  func.call @fset(%fr, %_k4_i32, %snx) : (!llvm.ptr, i32, i32) -> ()
  func.call @yset(%Y, %_k4_i32, %snx) : (!llvm.ptr, i32, i32) -> ()
  func.call @yset(%Y, %_k5_i32, %snx) : (!llvm.ptr, i32, i32) -> ()
  func.call @yset(%Y, %_k6_i32, %sra) : (!llvm.ptr, i32, i32) -> ()
  func.call @yset(%Y, %_k7_i32, %srlen) : (!llvm.ptr, i32, i32) -> ()
  %snind = arith.addi %sindent, %_k2_i32 : i32
  func.call @yset(%Y, %_k8_i32, %snind) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%fr, %_k0_i32, %_k3_i32) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^block
^seq_empty:
  %sep = func.call @y_peek(%Y, %pk) : (!llvm.ptr, !llvm.ptr) -> i1
  cf.cond_br %sep, ^seq_e2, ^seq_nullv
^seq_e2:
  %sek1 = llvm.getelementptr inbounds %pk[0, 1] : (!llvm.ptr) -> !llvm.ptr, !llvm.array<4 x i32>
  %seind = llvm.load %sek1 : !llvm.ptr -> i32
  %sedeep = arith.cmpi sgt, %seind, %sindent : i32
  cf.cond_br %sedeep, ^seq_block, ^seq_nullv
^seq_block:
  func.call @fset(%fr, %_k4_i32, %_km1_i32) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%fr, %_k0_i32, %_k3_i32) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^block
^seq_nullv:
  %snst = func.call @y_scalar_row(%Y, %sln, %sln, %_k0_i32) : (!llvm.ptr, i32, i32, i32) -> i32
  %snbad = arith.cmpi ne, %snst, %_k0_i32 : i32
  cf.cond_br %snbad, ^fail, ^resume
^seq_after:
  %sarv = func.call @yget(%Y, %_k9_i32) : (!llvm.ptr, i32) -> i32
  func.call @fset(%fr, %_k2_i32, %sarv) : (!llvm.ptr, i32, i32) -> ()
  %saX = func.call @fget(%fr, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %saov = arith.cmpi sge, %saX, %_k0_i32 : i32
  %salidx = func.call @yget(%Y, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %sasame = arith.cmpi eq, %salidx, %saX : i32
  %sabw = arith.andi %saov, %sasame : i1
  cf.cond_br %sabw, ^backward, ^seq_after2
^seq_after2:
  func.call @fset(%fr, %_k0_i32, %_k2_i32) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^seq_loop
^seq_finish:
  %sfend = func.call @fget(%fr, %_k2_i32) : (!llvm.ptr, i32) -> i32
  %sfrow = func.call @fget(%fr, %_k3_i32) : (!llvm.ptr, i32) -> i32
  %sfeo = func.call @y_endoff(%Y, %sfend) : (!llvm.ptr, i32) -> i32
  func.call @setclose(%span, %sfrow, %sfeo) : (!llvm.ptr, i32, i32) -> ()
  func.call @yset(%Y, %_k9_i32, %sfend) : (!llvm.ptr, i32, i32) -> ()
  %sfsp = func.call @yget(%Y, %_k10_i32) : (!llvm.ptr, i32) -> i32
  %sfsp1 = arith.subi %sfsp, %_k1_i32 : i32
  func.call @yset(%Y, %_k10_i32, %sfsp1) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^resume
^value_at:
  %vln = llvm.load %v_ln : !llvm.ptr -> i32
  %va = llvm.load %v_a : !llvm.ptr -> i32
  %vb = llvm.load %v_b : !llvm.ptr -> i32
  %vc0 = func.call @at8(%s, %va) : (!llvm.ptr, i32) -> i8
  %visb = arith.cmpi eq, %vc0, %_k91_i8 : i8
  %visc = arith.cmpi eq, %vc0, %_k123_i8 : i8
  %visfl = arith.ori %visb, %visc : i1
  cf.cond_br %visfl, ^value_flow, ^value_scalar
^value_flow:
  %vsz = arith.subi %vb, %va : i32
  llvm.store %va, %pi_a : i32, !llvm.ptr
  llvm.store %vsz, %pi_size : i32, !llvm.ptr
  %vmap = arith.extui %visc : i1 to i32
  llvm.store %vmap, %pi_map : i32, !llvm.ptr
  llvm.store %vln, %pi_line : i32, !llvm.ptr
  cf.br ^push_inl
^value_scalar:
  %vkind = func.call @y_classify(%Y, %va, %vb) : (!llvm.ptr, i32, i32) -> i32
  %vst = func.call @y_scalar_row(%Y, %vln, %vln, %vkind) : (!llvm.ptr, i32, i32, i32) -> i32
  %vbad = arith.cmpi ne, %vst, %_k0_i32 : i32
  cf.cond_br %vbad, ^fail, ^resume
^push_inl:
  %pia = llvm.load %pi_a : !llvm.ptr -> i32
  %pisz = llvm.load %pi_size : !llvm.ptr -> i32
  %pimap = llvm.load %pi_map : !llvm.ptr -> i32
  %piline = llvm.load %pi_line : !llvm.ptr -> i32
  %pismap = arith.cmpi ne, %pimap, %_k0_i32 : i32
  %pitag = arith.select %pismap, %_k5_i8, %_k6_i8 : i8
  %pist = func.call @y_container(%Y, %pitag, %piline) : (!llvm.ptr, i8, i32) -> i32
  %pibad = arith.cmpi ne, %pist, %_k0_i32 : i32
  cf.cond_br %pibad, ^fail, ^push_inl2
^push_inl2:
  %pifr = func.call @y_push(%Y) : (!llvm.ptr) -> !llvm.ptr
  %pinull = llvm.icmp "eq" %pifr, %_null : !llvm.ptr
  cf.cond_br %pinull, ^fail, ^push_inl3
^push_inl3:
  func.call @fset(%pifr, %_k0_i32, %_k4_i32) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%pifr, %_k1_i32, %pia) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%pifr, %_k2_i32, %pisz) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%pifr, %_k3_i32, %_k1_i32) : (!llvm.ptr, i32, i32) -> ()
  func.call @fset(%pifr, %_k4_i32, %pimap) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^resume
^inl_run:
  %iva = func.call @fget(%fr, %_k1_i32) : (!llvm.ptr, i32) -> i32
  %isz = func.call @fget(%fr, %_k2_i32) : (!llvm.ptr, i32) -> i32
  %ii0 = func.call @fget(%fr, %_k3_i32) : (!llvm.ptr, i32) -> i32
  %imap0 = func.call @fget(%fr, %_k4_i32) : (!llvm.ptr, i32) -> i32
  %imap = arith.cmpi ne, %imap0, %_k0_i32 : i32
  %iend = arith.subi %isz, %_k1_i32 : i32
  cf.br ^il_loop(%ii0, %_k0_i32 : i32, i32)
^il_loop(%ii: i32, %idp: i32):
  %ilc = arith.cmpi sle, %ii, %iend : i32
  cf.cond_br %ilc, ^il_body, ^il_after
^il_body:
  %iaddr = arith.addi %iva, %ii : i32
  %ich = func.call @at8(%s, %iaddr) : (!llvm.ptr, i32) -> i8
  cf.switch %ich : i8, [
    default: ^il_plain,
    91: ^il_open,
    123: ^il_open,
    93: ^il_close,
    125: ^il_close,
    44: ^il_comma
  ]
^il_plain:
  cf.br ^il_next(%idp : i32)
^il_open:
  %idpo = arith.addi %idp, %_k1_i32 : i32
  cf.br ^il_next(%idpo : i32)
^il_close:
  %idpos = arith.cmpi sgt, %idp, %_k0_i32 : i32
  %idpm = arith.subi %idp, %_k1_i32 : i32
  %idpc = arith.select %idpos, %idpm, %idp : i32
  cf.br ^il_next(%idpc : i32)
^il_comma:
  %iatz = arith.cmpi eq, %idp, %_k0_i32 : i32
  cf.cond_br %iatz, ^il_token, ^il_plainc
^il_plainc:
  cf.br ^il_next(%idp : i32)
^il_next(%idp1: i32):
  %ii1 = arith.addi %ii, %_k1_i32 : i32
  cf.br ^il_loop(%ii1, %idp1 : i32, i32)
^il_token:
  %itn = arith.addi %ii, %_k1_i32 : i32
  func.call @fset(%fr, %_k3_i32, %itn) : (!llvm.ptr, i32, i32) -> ()
  %ita = arith.addi %iva, %ii0 : i32
  %itb = arith.addi %iva, %ii : i32
  llvm.store %ita, %t_a : i32, !llvm.ptr
  llvm.store %itb, %t_b : i32, !llvm.ptr
  cf.br ^il_tokgo
^il_after:
  %ilast = arith.cmpi slt, %ii0, %iend : i32
  cf.cond_br %ilast, ^il_final, ^il_pop
^il_final:
  %ifn = arith.addi %iend, %_k1_i32 : i32
  func.call @fset(%fr, %_k3_i32, %ifn) : (!llvm.ptr, i32, i32) -> ()
  %ifa = arith.addi %iva, %ii0 : i32
  %ifb = arith.addi %iva, %iend : i32
  llvm.store %ifa, %t_a : i32, !llvm.ptr
  llvm.store %ifb, %t_b : i32, !llvm.ptr
  cf.br ^il_tokgo
^il_pop:
  %ipsp = func.call @yget(%Y, %_k10_i32) : (!llvm.ptr, i32) -> i32
  %ipsp1 = arith.subi %ipsp, %_k1_i32 : i32
  func.call @yset(%Y, %_k10_i32, %ipsp1) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^resume
^il_tokgo:
  %ta = llvm.load %t_a : !llvm.ptr -> i32
  %tb = llvm.load %t_b : !llvm.ptr -> i32
  cf.cond_br %imap, ^il_pair, ^il_seqtok
^il_seqtok:
  llvm.store %ta, %k_a : i32, !llvm.ptr
  llvm.store %tb, %k_b : i32, !llvm.ptr
  cf.br ^tokval
^il_pair:
  %pr = func.call @y_trimi(%Y, %ta, %tb) : (!llvm.ptr, i32, i32) -> !pair
  %pa2 = llvm.extractvalue %pr[0] : !pair
  %pb2 = llvm.extractvalue %pr[1] : !pair
  %pcol = func.call @y_indexof(%Y, %pa2, %pb2, %_k58_i8) : (!llvm.ptr, i32, i32, i8) -> i32
  %pfound = arith.cmpi ne, %pcol, %_km1_i32 : i32
  cf.cond_br %pfound, ^il_pair2, ^resume
^il_pair2:
  %kr = func.call @y_trimi(%Y, %pa2, %pcol) : (!llvm.ptr, i32, i32) -> !pair
  %ika = llvm.extractvalue %kr[0] : !pair
  %ikb = llvm.extractvalue %kr[1] : !pair
  %iklen = arith.subi %ikb, %ika : i32
  %ikst = func.call @y_key_row(%Y, %_k1_i32, %iklen) : (!llvm.ptr, i32, i32) -> i32
  %ikbad = arith.cmpi ne, %ikst, %_k0_i32 : i32
  cf.cond_br %ikbad, ^fail, ^il_pair3
^il_pair3:
  %pv = arith.addi %pcol, %_k1_i32 : i32
  llvm.store %pv, %k_a : i32, !llvm.ptr
  llvm.store %pb2, %k_b : i32, !llvm.ptr
  cf.br ^tokval
^tokval:
  %xa = llvm.load %k_a : !llvm.ptr -> i32
  %xb = llvm.load %k_b : !llvm.ptr -> i32
  %xr = func.call @y_trimi(%Y, %xa, %xb) : (!llvm.ptr, i32, i32) -> !pair
  %xa3 = llvm.extractvalue %xr[0] : !pair
  %xb3 = llvm.extractvalue %xr[1] : !pair
  %xempty = arith.cmpi sle, %xb3, %xa3 : i32
  cf.cond_br %xempty, ^tnull, ^tnon
^tnull:
  %tnst = func.call @y_scalar_row(%Y, %_k1_i32, %_k1_i32, %_k0_i32) : (!llvm.ptr, i32, i32, i32) -> i32
  %tnbad = arith.cmpi ne, %tnst, %_k0_i32 : i32
  cf.cond_br %tnbad, ^fail, ^resume
^tnon:
  %xc0 = func.call @at8(%s, %xa3) : (!llvm.ptr, i32) -> i8
  %xisb = arith.cmpi eq, %xc0, %_k91_i8 : i8
  %xisc = arith.cmpi eq, %xc0, %_k123_i8 : i8
  %xisfl = arith.ori %xisb, %xisc : i1
  cf.cond_br %xisfl, ^tflow, ^tscal
^tflow:
  %xsz = arith.subi %xb3, %xa3 : i32
  llvm.store %xa3, %pi_a : i32, !llvm.ptr
  llvm.store %xsz, %pi_size : i32, !llvm.ptr
  %xmap = arith.extui %xisc : i1 to i32
  llvm.store %xmap, %pi_map : i32, !llvm.ptr
  llvm.store %_k1_i32, %pi_line : i32, !llvm.ptr
  cf.br ^push_inl
^tscal:
  %xkind = func.call @y_classify(%Y, %xa3, %xb3) : (!llvm.ptr, i32, i32) -> i32
  %xst = func.call @y_scalar_row(%Y, %_k1_i32, %_k1_i32, %xkind) : (!llvm.ptr, i32, i32, i32) -> i32
  %xbad = arith.cmpi ne, %xst, %_k0_i32 : i32
  cf.cond_br %xbad, ^fail, ^resume
^finish:
  %total = func.call @yget(%Y, %_k3_i32) : (!llvm.ptr, i32) -> i32
  %fres = func.call @fin(%flat, %total, %n, %_k0_i32, %_k0_i32, %_k1_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %fres : i32
^backward:
  func.call @yset(%Y, %_k13_i32, %_k4_i32) : (!llvm.ptr, i32, i32) -> ()
  cf.br ^fail
^fail:
  %ff = func.call @yget(%Y, %_k13_i32) : (!llvm.ptr, i32) -> i32
  %frows = func.call @yget(%Y, %_k3_i32) : (!llvm.ptr, i32) -> i32
  %fres2 = func.call @fin(%flat, %frows, %n, %ff, %_k0_i32, %_k0_i32) : (!llvm.ptr, i32, i32, i32, i32, i32) -> i32
  return %fres2 : i32
}


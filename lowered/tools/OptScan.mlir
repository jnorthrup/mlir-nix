//===- OptScan.mlir - the option scan of tools/mlnix.cpp in the TrikeShed dialect ---------===//
//
// mlnix.cpp's parseCommon and the per-command option lambdas (cmdInstantiate's flags, cmdStore's
// operation, query flags and --gc print mode) as one table: each argv token is matched against the
// literals below and every match writes records (kind, a, b, c, d, e) into the caller's i64 buffer.
// The C++ bridge keeps the Options struct, getenv/finishOptions, the store and evaluator calls,
// usage()/exit and every error message; it drains the records into the fields (tools/mlnix.cpp's
// applyRecs).  The entry returns -n when n values are wanted (the bridge passes them and calls
// again), 0 when the token is not an option, else 1 + the number of records written.
//
// Lowered by --trikeshed-lower-cursors and the stock buffer pipeline (tools/CMakeLists.txt
// mlnix_lower_trikeshed into the mlnix executable).  Helper names are module-unique (os_):
// convert-func-to-llvm exports a func.func private as a global symbol.
!b = !trikeshed.series<i8>
!m = memref<?xi8, strided<[1], offset: ?>>
!m64 = memref<?xi64, strided<[1], offset: ?>>
!d = !llvm.struct<(ptr, ptr, i64, array<1 x i64>, array<1 x i64>)>

memref.global "private" constant @os_lits : memref<1053xi8> = dense<"0x2d492d2d696e636c7564652d2d6172672d2d6172677374722d412d2d617474722d452d2d657870722d2d73686f772d74726163652d2d6e6f2d73686f772d74726163652d2d74726163652d766572626f73652d2d61626f72742d6f6e2d7761726e2d2d707572652d6576616c2d2d696d707572652d2d72657374726963742d6576616c2d2d65787472612d6578706572696d656e74616c2d66656174757265732d2d6578706572696d656e74616c2d66656174757265732d2d6f7074696f6e2d2d6d61782d63616c6c2d64657074682d2d6c696e742d6162736f6c7574652d706174682d6c69746572616c732d2d6c696e742d73686f72742d706174682d6c69746572616c732d2d6c696e742d75726c2d6c69746572616c732d2d73797374656d2d2d73746f72652d6469722d2d73746f72652d2d726561646f6e6c792d6d6f64652d2d726561642d77726974652d6d6f64652d4b2d2d6b6565702d6661696c65642d6a2d2d6d61782d6a6f62732d2d636f7265732d2d6e6f2d6f70742d762d2d766572626f73652d512d2d6e6f2d6275696c642d6f75747075742d2d71756965742d2d6e6f2d737562737469747574652d2d66616c6c6261636b2d4c2d2d7072696e742d6275696c642d6c6f67732d2d6576616c2d2d6576616c2d6f6e6c792d2d70617273652d2d70617273652d6f6e6c792d2d656d69742d6d6c69722d2d7374726963742d2d6a736f6e2d2d786d6c2d2d7261772d2d6e6f2d6c6f636174696f6e2d2d66696e642d66696c652d2d6472792d72756e2d2d696e6469726563742d2d6e6f2d6f75742d6c696e6b2d2d6164642d2d6164642d66697865642d2d7265616c6973652d722d2d71756572792d712d2d64756d702d2d67632d2d64656c6574652d2d7665726966792d706174682d2d7072696e742d656e762d2d726573746f72652d2d726561642d6c6f672d2d64756d702d64622d2d7665726966792d2d7265666572656e6365732d2d726571756973697465732d522d2d7265666572726572732d2d646572697665722d642d2d6f7574707574732d2d686173682d2d73697a652d2d696e636c7564652d6f7574707574732d2d7072696e742d646561642d2d7072696e742d6c6976652d2d72656375727369766564756d6d793a2f2f6c6f63616c3f726f6f743d6175746f6c6f63616c6461656d6f6e706970652d6f70657261746f727370617273652d746f6d6c2d74696d657374616d70737761726e666174616c69676e6f72656d61782d63616c6c2d646570746873797374656d707572652d6576616c7472756565787472612d6578706572696d656e74616c2d66656174757265736578706572696d656e74616c2d66656174757265732d2d6170706c792d2d6e69782d7368656c6c2d2d6e69782d636c692d2d6e69782d656e762d2d7072696e742d6f75742d70617468732d2d6164642d726f6f74">
memref.global "private" constant @os_off : memref<97xi64> = dense<[0, 2, 0, 11, 16, 24, 26, 32, 34, 40, 52, 67, 82, 97, 108, 116, 131, 160, 183, 191, 207, 236, 262, 281, 289, 289, 300, 307, 322, 339, 341, 354, 356, 366, 373, 381, 383, 392, 394, 411, 418, 433, 443, 445, 463, 469, 480, 480, 487, 487, 499, 499, 510, 518, 524, 529, 534, 547, 558, 567, 577, 590, 595, 606, 615, 617, 624, 626, 632, 636, 644, 657, 668, 677, 687, 696, 704, 716, 728, 730, 741, 750, 752, 761, 767, 773, 790, 802, 814, 990, 997, 1008, 1017, 567, 1026, 558, 1043]>
memref.global "private" constant @os_len : memref<97xi64> = dense<[2, 9, 2, 5, 8, 2, 6, 2, 6, 12, 15, 15, 15, 11, 8, 15, 29, 23, 8, 16, 29, 26, 19, 8, 11, 11, 7, 15, 17, 2, 13, 2, 10, 7, 8, 2, 9, 2, 17, 7, 15, 10, 2, 18, 6, 11, 7, 7, 12, 12, 11, 11, 8, 6, 5, 5, 13, 11, 9, 10, 13, 5, 11, 9, 2, 7, 2, 6, 4, 8, 13, 11, 9, 10, 9, 8, 12, 12, 2, 11, 9, 2, 9, 6, 6, 17, 12, 12, 11, 7, 11, 9, 9, 10, 17, 9, 10]>
memref.global "private" constant @os_cmd : memref<97xi64> = dense<[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 0, 0, 0, 2, 0, 1, 2, 2]>
memref.global "private" constant @os_kind : memref<97xi64> = dense<[4, 4, 16, 5, 5, 4, 4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 14, 14, 15, 8, 6, 6, 6, 2, 3, 1, 13, 1, 1, 1, 1, 0, 0, 9, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 12, 1, 2, 1, 1, 1, 0, 1, 1, 2]>
memref.global "private" constant @os_a : memref<97xi64> = dense<[2, 2, 0, 0, 1, 1, 1, 0, 0, 16, 16, 17, 18, 19, 19, 20, 0, 0, 0, 0, 0, 1, 2, 2, 3, 24, 0, 11, 10, 22, 22, 0, 0, 0, 15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 2, 3, 2, 3, 2, 14, 2, 4, 5, 6, 7, 8, 9, 12, 0, 13, 0, 1, 2, 2, 3, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 2, 4, 8, 8, 16, 32, 64, 128, 1, 2, 31, 5, 27, 28, 29, 0, 30, 12, 1]>
memref.global "private" constant @os_b : memref<97xi64> = dense<[0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 1, 1, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1, 1, 0]>
memref.global "private" constant @os_nv : memref<97xi64> = dense<[1, 1, 0, 2, 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 2, 1, 1, 1, 1, 1, 1, 0, 1, 0, 0, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1]>
func.func private @os_desc(%p: !llvm.ptr, %n: i64) -> !d {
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

// the window p/n as a descriptor; the caller casts it (a series result would be copied by bufferization)
func.func private @os_textd(%p: !llvm.ptr, %n: i64) -> !d {
  %d = func.call @os_desc(%p, %n) : (!llvm.ptr, i64) -> !d
  return %d : !d
}

// s[so:so+n) is blob[off:off+len), byte for byte
func.func private @os_is(%s: !b, %so: index, %n: index, %blob: !b, %off: i64, %len: i64) -> i1 {
  %zi = arith.constant 0 : index
  %oi = arith.constant 1 : index
  %true = arith.constant 1 : i1
  %false = arith.constant 0 : i1
  %li = arith.index_cast %off : i64 to index
  %ln = arith.index_cast %len : i64 to index
  %same = arith.cmpi eq, %n, %ln : index
  %r = scf.if %same -> i1 {
    %ok = scf.for %k = %zi to %ln step %oi iter_args(%acc = %true) -> i1 {
      %sk = arith.addi %so, %k : index
      %a = trikeshed.at %s[%sk] : !b, index -> i8
      %j = arith.addi %li, %k : index
      %bb = trikeshed.at %blob[%j] : !b, index -> i8
      %eq = arith.cmpi eq, %a, %bb : i8
      %na = arith.andi %acc, %eq : i1
      scf.yield %na : i1
    }
    scf.yield %ok : i1
  } else {
    scf.yield %false : i1
  }
  return %r : i1
}

// s[0:n) begins with blob[off:off+len)
func.func private @os_starts(%s: !b, %n: index, %blob: !b, %off: i64, %len: i64) -> i1 {
  %zi = arith.constant 0 : index
  %false = arith.constant 0 : i1
  %ln = arith.index_cast %len : i64 to index
  %fits = arith.cmpi uge, %n, %ln : index
  %r = scf.if %fits -> i1 {
    %x = func.call @os_is(%s, %zi, %ln, %blob, %off, %len) : (!b, index, index, !b, i64, i64) -> i1
    scf.yield %x : i1
  } else {
    scf.yield %false : i1
  }
  return %r : i1
}

// whether blob[off:off+len) occurs in s[0:n)
func.func private @os_contains(%s: !b, %n: index, %blob: !b, %off: i64, %len: i64) -> i1 {
  %zi = arith.constant 0 : index
  %oi = arith.constant 1 : index
  %false = arith.constant 0 : i1
  %ln = arith.index_cast %len : i64 to index
  %fits = arith.cmpi uge, %n, %ln : index
  %r = scf.if %fits -> i1 {
    %last = arith.subi %n, %ln : index
    %limit = arith.addi %last, %oi : index
    %found = scf.for %i = %zi to %limit step %oi iter_args(%acc = %false) -> i1 {
      %eq = func.call @os_is(%s, %i, %ln, %blob, %off, %len) : (!b, index, index, !b, i64, i64) -> i1
      %nacc = arith.ori %acc, %eq : i1
      scf.yield %nacc : i1
    }
    scf.yield %found : i1
  } else {
    scf.yield %false : i1
  }
  return %r : i1
}

// record idx of 6 i64 cells (kind, a, b, c, d, e); the next index
func.func private @os_put(%recs: !llvm.ptr, %cells: i64, %idx: index, %k: i64, %a: i64, %b: i64, %c: i64, %d: i64, %e: i64) -> index {
  %six = arith.constant 6 : index
  %zero = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %three = arith.constant 3 : index
  %four = arith.constant 4 : index
  %five = arith.constant 5 : index
  %dd = func.call @os_desc(%recs, %cells) : (!llvm.ptr, i64) -> !d
  %mm = builtin.unrealized_conversion_cast %dd : !d to !m64
  %base = arith.muli %idx, %six : index
  %p0 = arith.addi %base, %zero : index
  memref.store %k, %mm[%p0] : !m64
  %p1 = arith.addi %base, %one : index
  memref.store %a, %mm[%p1] : !m64
  %p2 = arith.addi %base, %two : index
  memref.store %b, %mm[%p2] : !m64
  %p3 = arith.addi %base, %three : index
  memref.store %c, %mm[%p3] : !m64
  %p4 = arith.addi %base, %four : index
  memref.store %d, %mm[%p4] : !m64
  %p5 = arith.addi %base, %five : index
  memref.store %e, %mm[%p5] : !m64
  %nidx = arith.addi %idx, %one : index
  return %nidx : index
}

// --store's value: dummy:// (read only, dummy); local?root=DIR (the root after its 11 bytes); any other directory
// (auto/local/daemon name a store kind and set nothing)
func.func private @os_store(%v: !llvm.ptr, %vn: i64, %recs: !llvm.ptr, %cells: i64, %idx: index) -> index {
  %c1 = arith.constant 1 : i64
  %c3 = arith.constant 3 : i64
  %c4 = arith.constant 4 : i64
  %c23 = arith.constant 23 : i64
  %c25 = arith.constant 25 : i64
  %c0 = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %c11 = arith.constant 11 : i64
  %zi = arith.constant 0 : index
  %oDummy = arith.constant 825 : i64
  %lDummy = arith.constant 8 : i64
  %oLocal = arith.constant 833 : i64
  %oAuto = arith.constant 844 : i64
  %lAuto = arith.constant 4 : i64
  %oLocalK = arith.constant 848 : i64
  %lLocalK = arith.constant 5 : i64
  %oDaemon = arith.constant 853 : i64
  %lDaemon = arith.constant 6 : i64
  %sd = func.call @os_textd(%v, %vn) : (!llvm.ptr, i64) -> !d
  %sm = builtin.unrealized_conversion_cast %sd : !d to !m
  %s = builtin.unrealized_conversion_cast %sm : !m to !b
  %n = arith.index_cast %vn : i64 to index
  %bg = memref.get_global @os_lits : memref<1053xi8>
  %blob = trikeshed.text %bg : memref<1053xi8> -> !b
  %isDummy = func.call @os_is(%s, %zi, %n, %blob, %oDummy, %lDummy) : (!b, index, index, !b, i64, i64) -> i1
  %isLocal = func.call @os_starts(%s, %n, %blob, %oLocal, %c11) : (!b, index, !b, i64, i64) -> i1
  %isAuto = func.call @os_is(%s, %zi, %n, %blob, %oAuto, %lAuto) : (!b, index, index, !b, i64, i64) -> i1
  %isLocalK = func.call @os_is(%s, %zi, %n, %blob, %oLocalK, %lLocalK) : (!b, index, index, !b, i64, i64) -> i1
  %isDaemon = func.call @os_is(%s, %zi, %n, %blob, %oDaemon, %lDaemon) : (!b, index, index, !b, i64, i64) -> i1
  %named = arith.ori %isAuto, %isLocalK : i1
  %named2 = arith.ori %named, %isDaemon : i1
  %r = scf.if %isDummy -> index {
    %i1 = func.call @os_put(%recs, %cells, %idx, %c1, %c11, %one, %c0, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
    %i2 = func.call @os_put(%recs, %cells, %i1, %c1, %c23, %one, %c0, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
    scf.yield %i2 : index
  } else {
    %r2 = scf.if %isLocal -> index {
      %p = llvm.getelementptr %v[%c11] : (!llvm.ptr, i64) -> !llvm.ptr, i8
      %rest = arith.subi %vn, %c11 : i64
      %pi = llvm.ptrtoint %p : !llvm.ptr to i64
      %i1 = func.call @os_put(%recs, %cells, %idx, %c3, %c4, %pi, %rest, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
      %i2 = func.call @os_put(%recs, %cells, %i1, %c1, %c25, %one, %c0, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
      scf.yield %i2 : index
    } else {
      %r3 = scf.if %named2 -> index {
        scf.yield %idx : index
      } else {
        %vi = llvm.ptrtoint %v : !llvm.ptr to i64
        %i1 = func.call @os_put(%recs, %cells, %idx, %c3, %c4, %vi, %vn, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
        %i2 = func.call @os_put(%recs, %cells, %i1, %c1, %c25, %one, %c0, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
        scf.yield %i2 : index
      }
      scf.yield %r3 : index
    }
    scf.yield %r2 : index
  }
  return %r : index
}

// the words of v: pipe-operators and parse-toml-timestamps set their flags (nothing is cleared)
func.func private @os_expfeat(%v: !llvm.ptr, %vn: i64, %recs: !llvm.ptr, %cells: i64, %idx: index) -> index {
  %c1 = arith.constant 1 : i64
  %c21 = arith.constant 21 : i64
  %c26 = arith.constant 26 : i64
  %zi = arith.constant 0 : index
  %oi = arith.constant 1 : index
  %false = arith.constant 0 : i1
  %sp = arith.constant 32 : i8
  %nine = arith.constant 9 : i8
  %thirteen = arith.constant 13 : i8
  %true = arith.constant 1 : i1
  %oPipe = arith.constant 859 : i64
  %lPipe = arith.constant 14 : i64
  %oToml = arith.constant 873 : i64
  %lToml = arith.constant 21 : i64
  %one = arith.constant 1 : i64
  %c0 = arith.constant 0 : i64
  %sd = func.call @os_textd(%v, %vn) : (!llvm.ptr, i64) -> !d
  %sm = builtin.unrealized_conversion_cast %sd : !d to !m
  %s = builtin.unrealized_conversion_cast %sm : !m to !b
  %n = arith.index_cast %vn : i64 to index
  %bg = memref.get_global @os_lits : memref<1053xi8>
  %blob = trikeshed.text %bg : memref<1053xi8> -> !b
  %res:3 = scf.while (%i = %zi, %pipe = %false, %toml = %false) : (index, i1, i1) -> (index, i1, i1) {
    %in = arith.cmpi ult, %i, %n : index
    scf.condition(%in) %i, %pipe, %toml : index, i1, i1
  } do {
  ^bb0(%i: index, %pipe: i1, %toml: i1):
    %b = scf.while (%j = %i) : (index) -> index {
      %in = arith.cmpi ult, %j, %n : index
      %c = trikeshed.at %s[%j] : !b, index -> i8
      %is1 = arith.cmpi eq, %c, %sp : i8
      %is2 = arith.cmpi uge, %c, %nine : i8
      %is3 = arith.cmpi ule, %c, %thirteen : i8
      %is23 = arith.andi %is2, %is3 : i1
      %issp = arith.ori %is1, %is23 : i1
      %go = arith.andi %in, %issp : i1
      scf.condition(%go) %j : index
    } do {
    ^bb0(%j: index):
      %j1 = arith.addi %j, %oi : index
      scf.yield %j1 : index
    }
    %e = scf.while (%j = %b) : (index) -> index {
      %in = arith.cmpi ult, %j, %n : index
      %c = trikeshed.at %s[%j] : !b, index -> i8
      %is1 = arith.cmpi eq, %c, %sp : i8
      %is2 = arith.cmpi uge, %c, %nine : i8
      %is3 = arith.cmpi ule, %c, %thirteen : i8
      %is23 = arith.andi %is2, %is3 : i1
      %issp = arith.ori %is1, %is23 : i1
      %nsp = arith.xori %issp, %true : i1
      %go = arith.andi %in, %nsp : i1
      scf.condition(%go) %j : index
    } do {
    ^bb0(%j: index):
      %j1 = arith.addi %j, %oi : index
      scf.yield %j1 : index
    }
    %wl = arith.subi %e, %b : index
    %wp = func.call @os_is(%s, %b, %wl, %blob, %oPipe, %lPipe) : (!b, index, index, !b, i64, i64) -> i1
    %wt = func.call @os_is(%s, %b, %wl, %blob, %oToml, %lToml) : (!b, index, index, !b, i64, i64) -> i1
    %p2 = arith.ori %pipe, %wp : i1
    %t2 = arith.ori %toml, %wt : i1
    scf.yield %e, %p2, %t2 : index, i1, i1
  }
  %i1 = scf.if %res#1 -> index {
    %x = func.call @os_put(%recs, %cells, %idx, %c1, %c21, %one, %c0, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
    scf.yield %x : index
  } else {
    scf.yield %idx : index
  }
  %i2 = scf.if %res#2 -> index {
    %x = func.call @os_put(%recs, %cells, %i1, %c1, %c26, %one, %c0, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
    scf.yield %x : index
  } else {
    scf.yield %i1 : index
  }
  return %i2 : index
}

// --option NAME VALUE: max-call-depth; experimental features containing pipe-operators; system; pure-eval
func.func private @os_option(%nm: !llvm.ptr, %nmlen: i64, %v: !llvm.ptr, %vlen: i64, %recs: !llvm.ptr, %cells: i64, %idx: index) -> index {
  %c1 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %c8 = arith.constant 8 : i64
  %c19 = arith.constant 19 : i64
  %c21 = arith.constant 21 : i64
  %c0 = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %nt = func.call @os_textd(%nm, %nmlen) : (!llvm.ptr, i64) -> !d
  %nm2 = builtin.unrealized_conversion_cast %nt : !d to !m
  %ns = builtin.unrealized_conversion_cast %nm2 : !m to !b
  %nn = arith.index_cast %nmlen : i64 to index
  %vt = func.call @os_textd(%v, %vlen) : (!llvm.ptr, i64) -> !d
  %vm = builtin.unrealized_conversion_cast %vt : !d to !m
  %vs = builtin.unrealized_conversion_cast %vm : !m to !b
  %vn = arith.index_cast %vlen : i64 to index
  %bg = memref.get_global @os_lits : memref<1053xi8>
  %blob = trikeshed.text %bg : memref<1053xi8> -> !b
  %zi = arith.constant 0 : index
  %vi = llvm.ptrtoint %v : !llvm.ptr to i64
  %oMax = arith.constant 909 : i64
  %lMax = arith.constant 14 : i64
  %oE1 = arith.constant 942 : i64
  %lE1 = arith.constant 27 : i64
  %oE2 = arith.constant 969 : i64
  %lE2 = arith.constant 21 : i64
  %oSys = arith.constant 923 : i64
  %lSys = arith.constant 6 : i64
  %oPure = arith.constant 929 : i64
  %lPure = arith.constant 9 : i64
  %oPipe = arith.constant 859 : i64
  %lPipe = arith.constant 14 : i64
  %oTrue = arith.constant 938 : i64
  %lTrue = arith.constant 4 : i64
  %isMax = func.call @os_is(%ns, %zi, %nn, %blob, %oMax, %lMax) : (!b, index, index, !b, i64, i64) -> i1
  %isE1 = func.call @os_is(%ns, %zi, %nn, %blob, %oE1, %lE1) : (!b, index, index, !b, i64, i64) -> i1
  %isE2 = func.call @os_is(%ns, %zi, %nn, %blob, %oE2, %lE2) : (!b, index, index, !b, i64, i64) -> i1
  %isExp = arith.ori %isE1, %isE2 : i1
  %isSys = func.call @os_is(%ns, %zi, %nn, %blob, %oSys, %lSys) : (!b, index, index, !b, i64, i64) -> i1
  %isPure = func.call @os_is(%ns, %zi, %nn, %blob, %oPure, %lPure) : (!b, index, index, !b, i64, i64) -> i1
  %hasPipe = func.call @os_contains(%vs, %vn, %blob, %oPipe, %lPipe) : (!b, index, !b, i64, i64) -> i1
  %isTrue = func.call @os_is(%vs, %zi, %vn, %blob, %oTrue, %lTrue) : (!b, index, index, !b, i64, i64) -> i1
  %pv = arith.select %isTrue, %one, %c0 : i64
  %r = scf.if %isMax -> index {
    %x = func.call @os_put(%recs, %cells, %idx, %c8, %c0, %vi, %vlen, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
    scf.yield %x : index
  } else {
    %r1 = scf.if %isExp -> index {
      %r2 = scf.if %hasPipe -> index {
        %x = func.call @os_put(%recs, %cells, %idx, %c1, %c21, %one, %c0, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
        scf.yield %x : index
      } else {
        scf.yield %idx : index
      }
      scf.yield %r2 : index
    } else {
      %r3 = scf.if %isSys -> index {
        %x = func.call @os_put(%recs, %cells, %idx, %c2, %c2, %vi, %vlen, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
        scf.yield %x : index
      } else {
        %r4 = scf.if %isPure -> index {
          %x = func.call @os_put(%recs, %cells, %idx, %c1, %c19, %pv, %c0, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
          scf.yield %x : index
        } else {
          scf.yield %idx : index
        }
        scf.yield %r4 : index
      }
      scf.yield %r3 : index
    }
    scf.yield %r1 : index
  }
  return %r : index
}

// one record for a matched table entry: the static payload, or the value's
func.func private @os_emit(%kd: i64, %a: i64, %b: i64, %v1: !llvm.ptr, %v1len: i64, %v2: !llvm.ptr, %v2len: i64, %s: !b, %n: index, %arg: !llvm.ptr, %recs: !llvm.ptr, %cells: i64, %idx: index) -> index {
  %c2 = arith.constant 2 : i64
  %c3 = arith.constant 3 : i64
  %c4 = arith.constant 4 : i64
  %c5 = arith.constant 5 : i64
  %c6 = arith.constant 6 : i64
  %c7 = arith.constant 7 : i64
  %c8 = arith.constant 8 : i64
  %c9 = arith.constant 9 : i64
  %c13 = arith.constant 13 : i64
  %c14 = arith.constant 14 : i64
  %c15 = arith.constant 15 : i64
  %c16 = arith.constant 16 : i64
  %c0 = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %zi = arith.constant 0 : index
  %twoi = arith.constant 2 : index
  %false = arith.constant 0 : i1
  %isPair = arith.cmpi eq, %kd, %c5 : i64
  %w1 = arith.cmpi eq, %kd, %c2 : i64
  %w2 = arith.cmpi eq, %kd, %c3 : i64
  %w3 = arith.cmpi eq, %kd, %c4 : i64
  %w4 = arith.cmpi eq, %kd, %c8 : i64
  %w5 = arith.cmpi eq, %kd, %c9 : i64
  %w12 = arith.ori %w1, %w2 : i1
  %w34 = arith.ori %w3, %w4 : i1
  %w1234 = arith.ori %w12, %w34 : i1
  %isWin = arith.ori %w1234, %w5 : i1
  %isLint = arith.cmpi eq, %kd, %c6 : i64
  %isStore = arith.cmpi eq, %kd, %c13 : i64
  %isExp = arith.cmpi eq, %kd, %c14 : i64
  %isOpt = arith.cmpi eq, %kd, %c15 : i64
  %isInc = arith.cmpi eq, %kd, %c16 : i64
  %v1i = llvm.ptrtoint %v1 : !llvm.ptr to i64
  %v2i = llvm.ptrtoint %v2 : !llvm.ptr to i64
  %r0 = scf.if %isPair -> index {
    %x = func.call @os_put(%recs, %cells, %idx, %kd, %a, %v1i, %v1len, %v2i, %v2len) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
    scf.yield %x : index
  } else {
    %r1 = scf.if %isWin -> index {
      %x = func.call @os_put(%recs, %cells, %idx, %kd, %a, %v1i, %v1len, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
      scf.yield %x : index
    } else {
      %r2 = scf.if %isLint -> index {
        %lt = func.call @os_textd(%v1, %v1len) : (!llvm.ptr, i64) -> !d
        %lm = builtin.unrealized_conversion_cast %lt : !d to !m
        %ls = builtin.unrealized_conversion_cast %lm : !m to !b
        %ln = arith.index_cast %v1len : i64 to index
        %bg = memref.get_global @os_lits : memref<1053xi8>
        %blob = trikeshed.text %bg : memref<1053xi8> -> !b
        %oWarn = arith.constant 894 : i64
        %lWarn = arith.constant 4 : i64
        %oFatal = arith.constant 898 : i64
        %lFatal = arith.constant 5 : i64
        %oIgn = arith.constant 903 : i64
        %lIgn = arith.constant 6 : i64
        %isWarn = func.call @os_is(%ls, %zi, %ln, %blob, %oWarn, %lWarn) : (!b, index, index, !b, i64, i64) -> i1
        %isFatal = func.call @os_is(%ls, %zi, %ln, %blob, %oFatal, %lFatal) : (!b, index, index, !b, i64, i64) -> i1
        %isIgn = func.call @os_is(%ls, %zi, %ln, %blob, %oIgn, %lIgn) : (!b, index, index, !b, i64, i64) -> i1
        %two64 = arith.constant 2 : i64
        %three64 = arith.constant 3 : i64
        %code1 = arith.select %isWarn, %one, %three64 : i64
        %code2 = arith.select %isFatal, %two64, %code1 : i64
        %code = arith.select %isIgn, %c0, %code2 : i64
        %bad = arith.cmpi eq, %code, %three64 : i64
        %x = scf.if %bad -> index {
          %y = func.call @os_put(%recs, %cells, %idx, %c7, %a, %v1i, %v1len, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
          scf.yield %y : index
        } else {
          %y = func.call @os_put(%recs, %cells, %idx, %c6, %a, %code, %c0, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
          scf.yield %y : index
        }
        scf.yield %x : index
      } else {
        %r3 = scf.if %isStore -> index {
          %x = func.call @os_store(%v1, %v1len, %recs, %cells, %idx) : (!llvm.ptr, i64, !llvm.ptr, i64, index) -> index
          scf.yield %x : index
        } else {
          %r4 = scf.if %isExp -> index {
            %x = func.call @os_expfeat(%v1, %v1len, %recs, %cells, %idx) : (!llvm.ptr, i64, !llvm.ptr, i64, index) -> index
            scf.yield %x : index
          } else {
            %r5 = scf.if %isOpt -> index {
              %x = func.call @os_option(%v1, %v1len, %v2, %v2len, %recs, %cells, %idx) : (!llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, index) -> index
              scf.yield %x : index
            } else {
              %r6 = scf.if %isInc -> index {
                %gt = arith.cmpi ugt, %n, %twoi : index
                %x = scf.if %gt -> index {
                  %p = llvm.getelementptr %arg[%two] : (!llvm.ptr, i64) -> !llvm.ptr, i8
                  %n64 = arith.index_cast %n : index to i64
                  %rest = arith.subi %n64, %two : i64
                  %pi = llvm.ptrtoint %p : !llvm.ptr to i64
                  %y = func.call @os_put(%recs, %cells, %idx, %c4, %c2, %pi, %rest, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
                  scf.yield %y : index
                } else {
                  scf.yield %idx : index
                }
                scf.yield %x : index
              } else {
                %y = func.call @os_put(%recs, %cells, %idx, %kd, %a, %b, %c0, %c0, %c0) : (!llvm.ptr, i64, index, i64, i64, i64, i64, i64, i64) -> index
                scf.yield %y : index
              }
              scf.yield %r6 : index
            }
            scf.yield %r5 : index
          }
          scf.yield %r4 : index
        }
        scf.yield %r3 : index
      }
      scf.yield %r2 : index
    }
    scf.yield %r1 : index
  }
  return %r0 : index
}

// the option scan: -n = n values wanted; 0 = not an option; k = k-1 records written
func.func @mlnix_ts_opt(%cmd: i64, %recs: !llvm.ptr, %cap: i64, %arg: !llvm.ptr, %alen: i64, %v1: !llvm.ptr, %v1len: i64, %v2: !llvm.ptr, %v2len: i64, %nvals: i64) -> i64 {
  %zi = arith.constant 0 : index
  %oi = arith.constant 1 : index
  %k = arith.constant 97 : index
  %c0 = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %six = arith.constant 6 : i64
  %sd = func.call @os_textd(%arg, %alen) : (!llvm.ptr, i64) -> !d
  %sm = builtin.unrealized_conversion_cast %sd : !d to !m
  %s = builtin.unrealized_conversion_cast %sm : !m to !b
  %n = arith.index_cast %alen : i64 to index
  %bg = memref.get_global @os_lits : memref<1053xi8>
  %blob = trikeshed.text %bg : memref<1053xi8> -> !b
  %toff = memref.get_global @os_off : memref<97xi64>
  %tlen = memref.get_global @os_len : memref<97xi64>
  %tcmd = memref.get_global @os_cmd : memref<97xi64>
  %tkind = memref.get_global @os_kind : memref<97xi64>
  %ta = memref.get_global @os_a : memref<97xi64>
  %tb = memref.get_global @os_b : memref<97xi64>
  %tnv = memref.get_global @os_nv : memref<97xi64>
  %need = scf.for %e = %zi to %k step %oi iter_args(%mx = %c0) -> i64 {
    %ce = memref.load %tcmd[%e] : memref<97xi64>
    %off = memref.load %toff[%e] : memref<97xi64>
    %len = memref.load %tlen[%e] : memref<97xi64>
    %m = func.call @os_is(%s, %zi, %n, %blob, %off, %len) : (!b, index, index, !b, i64, i64) -> i1
    %is0 = arith.cmpi eq, %ce, %c0 : i64
    %isC = arith.cmpi eq, %ce, %cmd : i64
    %use = arith.ori %is0, %isC : i1
    %m2 = arith.andi %use, %m : i1
    %nv = memref.load %tnv[%e] : memref<97xi64>
    %take = arith.select %m2, %nv, %c0 : i64
    %mx2 = arith.maxsi %mx, %take : i64
    scf.yield %mx2 : i64
  }
  %enough = arith.cmpi uge, %nvals, %need : i64
  %neg = arith.subi %c0, %need : i64
  %cells = arith.muli %cap, %six : i64
  %r = scf.if %enough -> i64 {
    %res:2 = scf.for %e = %zi to %k step %oi iter_args(%idx = %zi, %hit = %c0) -> (index, i64) {
      %ce = memref.load %tcmd[%e] : memref<97xi64>
      %off = memref.load %toff[%e] : memref<97xi64>
      %len = memref.load %tlen[%e] : memref<97xi64>
      %m = func.call @os_is(%s, %zi, %n, %blob, %off, %len) : (!b, index, index, !b, i64, i64) -> i1
      %is0 = arith.cmpi eq, %ce, %c0 : i64
      %isC = arith.cmpi eq, %ce, %cmd : i64
      %use = arith.ori %is0, %isC : i1
      %m2 = arith.andi %use, %m : i1
      %idx2 = scf.if %m2 -> index {
        %kd = memref.load %tkind[%e] : memref<97xi64>
        %a = memref.load %ta[%e] : memref<97xi64>
        %b = memref.load %tb[%e] : memref<97xi64>
        %ni = func.call @os_emit(%kd, %a, %b, %v1, %v1len, %v2, %v2len, %s, %n, %arg, %recs, %cells, %idx) : (i64, i64, i64, !llvm.ptr, i64, !llvm.ptr, i64, !b, index, !llvm.ptr, !llvm.ptr, i64, index) -> index
        scf.yield %ni : index
      } else {
        scf.yield %idx : index
      }
      %hit2 = arith.select %m2, %one, %hit : i64
      scf.yield %idx2, %hit2 : index, i64
    }
    %cnt = arith.addi %res#0, %oi : index
    %hit64 = arith.cmpi ne, %res#1, %c0 : i64
    %cnt64 = arith.index_cast %cnt : index to i64
    %out = arith.select %hit64, %cnt64, %c0 : i64
    scf.yield %out : i64
  } else {
    scf.yield %neg : i64
  }
  return %r : i64
}

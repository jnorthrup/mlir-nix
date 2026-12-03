// Flake references and the UTF-8 check hollowed out of lib/Eval/Formats.cpp into the TrikeShed dialect:
// percentDecode, percentEncode (with its keep sets), parseQuery, isHexRev, putFlakeAttr's typing, parseFlakeRef,
// flakeRefToString and checkUTF8.  Lowered by --trikeshed-lower-cursors and the stock buffer pipeline
// (lib/CMakeLists.txt mlnix_lower_trikeshed) into NixEval.
//
// What stays C++ (Formats.cpp's bridges): forcing the argument and each attribute (Nix's error order), the throws with
// their exact wording, BindingsBuilder/mkString/mkInt/mkBool/mkAttrs (the evaluator's values), canonPath + getcwd for
// a relative path (a callback), and the room the entries write into.
//
//   nixev_ts_utf8_bad(p, n)                       the index toJSON reports as invalid UTF-8, or -1
//   nixev_ts_flake_parse(ctx, p, n, out, cap, recs) parseFlakeRef: records (name, value, kind) over bytes in out
//   nixev_ts_flake_unparse(ents, n, into, cap)    flakeRefToString: the reference's text drained into `into`
//
// The splits are trikeshed.parts (Series.div: the query at '&', github's owner/repo/rev at '/', and every "first
// '?' / '#' / ':' / '=' / '+' / '/'" as the length of the first part); words are slices of one constant blob compared
// unsigned (trikeshed.compare, Text ==); the parameters are a trikeshed.sorted series of row indices ordered by key
// (stable, so the SortedMap's last-assignment-wins is the last row of each run); isHexRev is a fold; the unparsed text
// is ONE trikeshed.combine of the head's pieces and a combineAll of the remaining attributes, each byte encoded as a
// slice of a 256 x 4 table (the byte itself, then "%XY") chosen by a keep-set bit, drained once.
//
// Word ids (fr_blob / fr_off / fr_len):
//   0 github  1 gitlab  2 sourcehut  3 path  4 git+  5 hg+  6 tarball+  7 file+
//   8 http  9 https  10 file  11 flake  12 mercurial  13 tarball  14 indirect  15 type
//   16 owner  17 repo  18 url  19 id  20 rev  21 ref  22 dir  23 narHash
//   24 revCount  25 lastModified  26 submodules  27 shallow  28 allRefs  29 exportIgnore  30 lfs  31 verifyCommit
//   32 true  33 1  34 .zip  35 .tar  36 .tgz  37 .tar.gz  38 .tar.xz  39 .tar.bz2
//   40 .tar.zst  41 hg  42 git  43 ?  44 &  45 =  46 :  47 /
//   48 +
//
// Helper names are module-unique (fr_*): convert-func-to-llvm exports a func.func private as a global symbol.
!s = !trikeshed.series<i8>
!s32 = !trikeshed.series<i32>
!s64 = !trikeshed.series<i64>
!tp = !trikeshed.twinpacked<i32>
!sp = !trikeshed.series<!tp>
!m = memref<?xi8, strided<[1], offset: ?>>
!m64 = memref<?xi64, strided<[1], offset: ?>>
!pm = memref<?xi64>
!d = !llvm.struct<(ptr, ptr, i64, array<1 x i64>, array<1 x i64>)>

memref.global "private" constant @fr_blob : memref<787xi8> = dense<"0x6769746875626769746C6162736F75726365687574706174686769742B68672B74617262616C6C2B66696C652B68747470687474707366696C65666C616B656D657263757269616C74617262616C6C696E646972656374747970656F776E65727265706F75726C69647265767265666469726E617248617368726576436F756E746C6173744D6F6469666965647375626D6F64756C65737368616C6C6F77616C6C526566736578706F727449676E6F72656C6673766572696679436F6D6D697474727565312E7A69702E7461722E74677A2E7461722E677A2E7461722E787A2E7461722E627A322E7461722E7A737468676769743F263D3A2F2B666C616B65207265666572656E6365202727206973206E6F7420616E206162736F6C7574652070617468756E657870656374656420667261676D656E7420272720696E20666C616B65207265666572656E63652027696E20666C616B652055524C2027666C616B653A272C202727206973206E6F74206120636F6D6D6974206861736827206973206E6F742061206272616E63682F746167206E616D6527206973206E6F74206120636F6D6D69742068617368206F72206272616E63682F746167206E616D654769744875622055524C2027666C616B653A2720697320696E76616C6964696E70757420272720697320756E737570706F7274656427686F73742E6C6F636B747265654861736866616B656E616D656469727479526576646972747953686F72745265766B6579747970657075626C69634B65797075626C69634B657973756E7061636B696E70757420617474726962757465202727206973206D697373696E6727206E6F7420737570706F7274656420627920736368656D65202727206973206E6F7420612076616C696420666C616B6520494468617368202727206973206E6F7420535249696E76616C6964205552492071756572792027273A206C6566746F766572696E76616C69642055524920706172616D657465722027273A206261642068657864696720696E207063742D656E636F64696E67273A20696E636F6D706C657465207063742D656E636F64696E67">
memref.global "private" constant @fr_off : memref<86xi32> = dense<[0, 6, 12, 21, 25, 29, 32, 40, 45, 49, 54, 58, 63, 72, 79, 87, 91, 96, 100, 103, 105, 108, 111, 114, 121, 129, 141, 151, 158, 165, 177, 180, 192, 196, 197, 201, 205, 209, 216, 223, 231, 239, 241, 244, 245, 246, 247, 248, 249, 250, 267, 292, 313, 335, 355, 359, 381, 407, 448, 466, 478, 485, 501, 502, 502, 506, 511, 519, 523, 527, 535, 548, 555, 564, 574, 580, 597, 609, 636, 661, 667, 679, 698, 709, 732, 761]>
memref.global "private" constant @fr_len : memref<86xi32> = dense<[6, 6, 9, 4, 4, 3, 8, 5, 4, 5, 4, 5, 9, 7, 8, 4, 5, 4, 3, 2, 3, 3, 3, 7, 8, 12, 10, 7, 7, 12, 3, 12, 4, 1, 4, 4, 4, 7, 7, 8, 8, 2, 3, 1, 1, 1, 1, 1, 1, 17, 25, 21, 22, 20, 4, 22, 26, 41, 18, 12, 7, 16, 1, 0, 4, 5, 8, 4, 4, 8, 13, 7, 9, 10, 6, 17, 12, 27, 25, 6, 12, 19, 11, 23, 29, 26]>
memref.global "private" constant @fr_enc : memref<1024xi8> = dense<"0x002530300125303102253032032530330425303405253035062530360725303708253038092530390A2530410B2530420C2530430D2530440E2530450F253046102531301125313112253132132531331425313415253135162531361725313718253138192531391A2531411B2531421C2531431D2531441E2531451F253146202532302125323122253232232532332425323425253235262532362725323728253238292532392A2532412B2532422C2532432D2532442E2532452F253246302533303125333132253332332533333425333435253335362533363725333738253338392533393A2533413B2533423C2533433D2533443E2533453F253346402534304125343142253432432534334425343445253435462534364725343748253438492534394A2534414B2534424C2534434D2534444E2534454F253446502535305125353152253532532535335425353455253535562535365725353758253538592535395A2535415B2535425C2535435D2535445E2535455F253546602536306125363162253632632536336425363465253635662536366725363768253638692536396A2536416B2536426C2536436D2536446E2536456F253646702537307125373172253732732537337425373475253735762537367725373778253738792537397A2537417B2537427C2537437D2537447E2537457F253746802538308125383182253832832538338425383485253835862538368725383788253838892538398A2538418B2538428C2538438D2538448E2538458F253846902539309125393192253932932539339425393495253935962539369725393798253938992539399A2539419B2539429C2539439D2539449E2539459F253946A0254130A1254131A2254132A3254133A4254134A5254135A6254136A7254137A8254138A9254139AA254141AB254142AC254143AD254144AE254145AF254146B0254230B1254231B2254232B3254233B4254234B5254235B6254236B7254237B8254238B9254239BA254241BB254242BC254243BD254244BE254245BF254246C0254330C1254331C2254332C3254333C4254334C5254335C6254336C7254337C8254338C9254339CA254341CB254342CC254343CD254344CE254345CF254346D0254430D1254431D2254432D3254433D4254434D5254435D6254436D7254437D8254438D9254439DA254441DB254442DC254443DD254444DE254445DF254446E0254530E1254531E2254532E3254533E4254534E5254535E6254536E7254537E8254538E9254539EA254541EB254542EC254543ED254544EE254545EF254546F0254630F1254631F2254632F3254633F4254634F5254635F6254636F7254637F8254638F9254639FA254641FB254642FC254643FD254644FE254645FF254646">
memref.global "private" constant @fr_keep : memref<256xi8> = dense<"0x0700000000000000000000000000000000000000000000000000000000000000000100000100000101010101010F0F070F0F0F0F0F0F0F0F0F0F0F01000100060F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F000000000F000F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0F0000000F000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000">
memref.global "private" constant @fr_pow : memref<19xi64> = dense<[1, 10, 100, 1000, 10000, 100000, 1000000, 10000000, 100000000, 1000000000, 10000000000, 100000000000, 1000000000000, 10000000000000, 100000000000000, 1000000000000000, 10000000000000000, 100000000000000000, 1000000000000000000]>
memref.global "private" constant @fr_cls : memref<256xi8> = dense<[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 64, -64, -64, -128, -64, -64, -64, -64, -64, -64, 64, -24, -64, -22, -24, 72, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, 64, -64, -128, -64, -128, 64, -52, -1, -1, -1, -1, -1, -1, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, 0, 0, -128, 64, -54, -128, -1, -1, -1, -1, -1, -1, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -17, -128, -128, -128, 64, 0, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128, -128]>
memref.global "private" constant @fr_aw : memref<26xi32> = dense<[16, 17, 64, 66, 21, 20, 23, 25, 24, 3, 67, 18, 19, 27, 26, 30, 29, 28, 69, 70, 31, 71, 72, 73, 68, 74]>
memref.global "private" constant @fr_am : memref<26xi8> = dense<[1, 1, 1, 1, 45, 63, 63, 23, 30, 2, 2, 28, 32, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 28, 16]>

// the descriptor of n cells at p (i8 and i64 cells share the struct)
func.func private @fr_desc(%p: !llvm.ptr, %n: i64) -> !d {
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

//===----------------------------------------------------------------------===//
// checkUTF8
//===----------------------------------------------------------------------===//

// the index of the byte toJSON reports as invalid UTF-8 in the n bytes at p, or -1 when they are valid.  A lead byte's
// class gives the sequence length (0 for a stray continuation or 0xf8..0xff); the sequence is bad when it has no length,
// runs past the end, or a byte after the lead is not 10xxxxxx -- and then the bad byte is the first such byte that is
// there, else the lead.
func.func @nixev_ts_utf8_bad(%p: !llvm.ptr, %n: i64) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %three = arith.constant 3 : index
  %four = arith.constant 4 : index
  %m1 = arith.constant -1 : i64
  %z64 = arith.constant 0 : i64
  %x80 = arith.constant -128 : i8
  %k6 = arith.constant 6 : i8
  %k14 = arith.constant 14 : i8
  %k30 = arith.constant 30 : i8
  %k2 = arith.constant 2 : i8
  %k5 = arith.constant 5 : i8
  %k4 = arith.constant 4 : i8
  %k3 = arith.constant 3 : i8
  %true = arith.constant true
  %dd = func.call @fr_desc(%p, %n) : (!llvm.ptr, i64) -> !d
  %dm = builtin.unrealized_conversion_cast %dd : !d to !m
  %xs = builtin.unrealized_conversion_cast %dm : !m to !s
  %ni = arith.index_cast %n : i64 to index
  %r:2 = scf.while (%i = %z, %bad = %m1) : (index, i64) -> (index, i64) {
    %in = arith.cmpi ult, %i, %ni : index
    %none = arith.cmpi slt, %bad, %z64 : i64
    %go = arith.andi %in, %none : i1
    scf.condition(%go) %i, %bad : index, i64
  } do {
  ^bb0(%i: index, %bad: i64):
    %c = trikeshed.at %xs[%i] : !s, index -> i8
    %ascii = arith.cmpi ult, %c, %x80 : i8
    %h5 = arith.shrui %c, %k5 : i8
    %h4 = arith.shrui %c, %k4 : i8
    %h3 = arith.shrui %c, %k3 : i8
    %is2 = arith.cmpi eq, %h5, %k6 : i8
    %is3 = arith.cmpi eq, %h4, %k14 : i8
    %is4 = arith.cmpi eq, %h3, %k30 : i8
    %l4 = arith.select %is4, %four, %z : index
    %l3 = arith.select %is3, %three, %l4 : index
    %l2 = arith.select %is2, %two, %l3 : index
    %len = arith.select %ascii, %one, %l2 : index
    %end = arith.addi %i, %len : index
    %has = arith.cmpi ne, %len, %z : index
    %inside = arith.cmpi ule, %end, %ni : index
    %fits = arith.andi %has, %inside : i1
    %fb = scf.for %k = %one to %len step %one iter_args(%f = %z) -> (index) {
      %ik = arith.addi %i, %k : index
      %inr = arith.cmpi ult, %ik, %ni : index
      %cont = scf.if %inr -> (i1) {
        %b = trikeshed.at %xs[%ik] : !s, index -> i8
        %b6 = arith.shrui %b, %k6 : i8
        %iscont = arith.cmpi eq, %b6, %k2 : i8
        scf.yield %iscont : i1
      } else {
        scf.yield %true : i1
      }
      %notcont = arith.xori %cont, %true : i1
      %unset = arith.cmpi eq, %f, %z : index
      %h1 = arith.andi %unset, %notcont : i1
      %f2 = arith.select %h1, %k, %f : index
      scf.yield %f2 : index
    }
    %clean = arith.cmpi eq, %fb, %z : index
    %ok = arith.andi %fits, %clean : i1
    %multi = arith.cmpi ugt, %len, %one : index
    %found = arith.cmpi ne, %fb, %z : index
    %atk = arith.andi %multi, %found : i1
    %ifb = arith.addi %i, %fb : index
    %bpos = arith.select %atk, %ifb, %i : index
    %bpos64 = arith.index_cast %bpos : index to i64
    %bad2 = arith.select %ok, %m1, %bpos64 : i64
    scf.yield %end, %bad2 : index, i64
  }
  return %r#1 : i64
}

//===----------------------------------------------------------------------===//
// shared text helpers (module-unique fr_* names: convert-func-to-llvm exports them)
//===----------------------------------------------------------------------===//

// the first index in [from, to) holding byte c, else to: the length of the first part of Series.div at c
func.func private @fr_find(%xs: !s, %from: index, %to: index, %c: i8) -> index {
  %z = arith.constant 0 : index
  %len = arith.subi %to, %from : index
  %sl = trikeshed.slice %xs[%from, %len] : !s -> !s
  %ps = trikeshed.parts %sl, %c : !s, i8 -> !sp
  %p0 = trikeshed.at %ps[%z] : !sp, index -> !tp
  %l = trikeshed.second %p0 : !tp -> i32
  %li = arith.index_cast %l : i32 to index
  %r = arith.addi %from, %li : index
  return %r : index
}

// the (start, length) of word id in the blob
func.func private @fr_word(%id: index) -> (index, index) {
  %og = memref.get_global @fr_off : memref<86xi32>
  %offs = trikeshed.text %og : memref<86xi32> -> !s32
  %lg = memref.get_global @fr_len : memref<86xi32>
  %lens = trikeshed.text %lg : memref<86xi32> -> !s32
  %o = trikeshed.at %offs[%id] : !s32, index -> i32
  %l = trikeshed.at %lens[%id] : !s32, index -> i32
  %oi = arith.index_cast %o : i32 to index
  %li = arith.index_cast %l : i32 to index
  return %oi, %li : index, index
}

// whether the len bytes of xs at from are word id (compared unsigned, as Text ==)
func.func private @fr_is(%xs: !s, %from: index, %len: index, %id: index) -> i1 {
  %false = arith.constant false
  %w:2 = func.call @fr_word(%id) : (index) -> (index, index)
  %eqlen = arith.cmpi eq, %len, %w#1 : index
  %r = scf.if %eqlen -> (i1) {
    %g = memref.get_global @fr_blob : memref<787xi8>
    %b = trikeshed.text %g : memref<787xi8> -> !s
    %wd = trikeshed.slice %b[%w#0, %w#1] : !s -> !s
    %x = trikeshed.slice %xs[%from, %len] : !s -> !s
    %c = trikeshed.compare %x, %wd unsigned : !s, !s
    %z32 = arith.constant 0 : i32
    %e = arith.cmpi eq, %c, %z32 : i32
    scf.yield %e : i1
  } else {
    scf.yield %false : i1
  }
  return %r : i1
}

// whether the len bytes at from start with word id
func.func private @fr_prefix(%xs: !s, %from: index, %len: index, %id: index) -> i1 {
  %false = arith.constant false
  %w:2 = func.call @fr_word(%id) : (index) -> (index, index)
  %fits = arith.cmpi ule, %w#1, %len : index
  %r = scf.if %fits -> (i1) {
    %e = func.call @fr_is(%xs, %from, %w#1, %id) : (!s, index, index, index) -> i1
    scf.yield %e : i1
  } else {
    scf.yield %false : i1
  }
  return %r : i1
}

// whether the len bytes at from end with word id
func.func private @fr_suffix(%xs: !s, %from: index, %len: index, %id: index) -> i1 {
  %false = arith.constant false
  %w:2 = func.call @fr_word(%id) : (index) -> (index, index)
  %fits = arith.cmpi ule, %w#1, %len : index
  %r = scf.if %fits -> (i1) {
    %end = arith.addi %from, %len : index
    %at = arith.subi %end, %w#1 : index
    %e = func.call @fr_is(%xs, %at, %w#1, %id) : (!s, index, index, index) -> i1
    scf.yield %e : i1
  } else {
    scf.yield %false : i1
  }
  return %r : i1
}

// whether the len bytes at from are one of the words lo ..= hi
func.func private @fr_in(%xs: !s, %from: index, %len: index, %lo: index, %hi: index) -> i1 {
  %false = arith.constant false
  %one = arith.constant 1 : index
  %end = arith.addi %hi, %one : index
  %r = scf.for %id = %lo to %end step %one iter_args(%acc = %false) -> (i1) {
    %e = func.call @fr_is(%xs, %from, %len, %id) : (!s, index, index, index) -> i1
    %a2 = arith.ori %acc, %e : i1
    scf.yield %a2 : i1
  }
  return %r : i1
}

// isDigitIn(c, 16): 0-9, a-f, A-F (a byte past 0x7f is none)
func.func private @fr_hexd(%c: i8) -> i1 {
  %c0 = arith.constant 48 : i8
  %c9 = arith.constant 57 : i8
  %ca = arith.constant 97 : i8
  %cf = arith.constant 102 : i8
  %cA = arith.constant 65 : i8
  %cF = arith.constant 70 : i8
  %a1 = arith.cmpi uge, %c, %c0 : i8
  %a2 = arith.cmpi ule, %c, %c9 : i8
  %d = arith.andi %a1, %a2 : i1
  %b1 = arith.cmpi uge, %c, %ca : i8
  %b2 = arith.cmpi ule, %c, %cf : i8
  %l = arith.andi %b1, %b2 : i1
  %u1 = arith.cmpi uge, %c, %cA : i8
  %u2 = arith.cmpi ule, %c, %cF : i8
  %u = arith.andi %u1, %u2 : i1
  %dl = arith.ori %d, %l : i1
  %r = arith.ori %dl, %u : i1
  return %r : i1
}

// a hex digit's value (digitValue)
func.func private @fr_hexv(%c: i8) -> i8 {
  %c0 = arith.constant 48 : i8
  %c9 = arith.constant 57 : i8
  %ca = arith.constant 97 : i8
  %cA = arith.constant 65 : i8
  %ten = arith.constant 10 : i8
  %isd = arith.cmpi ule, %c, %c9 : i8
  %islow = arith.cmpi uge, %c, %ca : i8
  %vd = arith.subi %c, %c0 : i8
  %vl0 = arith.subi %c, %ca : i8
  %vl = arith.addi %vl0, %ten : i8
  %vu0 = arith.subi %c, %cA : i8
  %vu = arith.addi %vu0, %ten : i8
  %va = arith.select %islow, %vl, %vu : i8
  %r = arith.select %isd, %vd, %va : i8
  return %r : i8
}

// isHexRev: exactly 40 hex digits (a fold over the slice)
func.func private @fr_hexrev(%xs: !s, %from: index, %len: index) -> i1 {
  %false = arith.constant false
  %true = arith.constant true
  %forty = arith.constant 40 : index
  %is40 = arith.cmpi eq, %len, %forty : index
  %r = scf.if %is40 -> (i1) {
    %sl = trikeshed.slice %xs[%from, %len] : !s -> !s
    %all = trikeshed.fold %sl, %true : !s, i1 -> i1 {
    ^bb0(%acc: i1, %c: i8):
      %h = func.call @fr_hexd(%c) : (i8) -> i1
      %a2 = arith.andi %acc, %h : i1
      trikeshed.yield %a2 : i1
    }
    scf.yield %all : i1
  } else {
    scf.yield %false : i1
  }
  return %r : i1
}

// percentDecode of xs[from, to) written at `at` in out; returns the end.  "%XY" (two hex digits, both before `to`)
// is the byte 0xXY, anything else is itself.
func.func private @fr_decode(%xs: !s, %from: index, %to: index, %om: !m, %at: index) -> index {
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %three = arith.constant 3 : index
  %pc = arith.constant 37 : i8
  %sixteen = arith.constant 16 : i8
  %false = arith.constant false
  %r:2 = scf.while (%i = %from, %w = %at) : (index, index) -> (index, index) {
    %go = arith.cmpi ult, %i, %to : index
    scf.condition(%go) %i, %w : index, index
  } do {
  ^bb0(%i: index, %w: index):
    %ch = trikeshed.at %xs[%i] : !s, index -> i8
    %ispc = arith.cmpi eq, %ch, %pc : i8
    %i2 = arith.addi %i, %two : index
    %room = arith.cmpi ult, %i2, %to : index
    %cand = arith.andi %ispc, %room : i1
    %v:2 = scf.if %cand -> (i1, i8) {
      %i1 = arith.addi %i, %one : index
      %a = trikeshed.at %xs[%i1] : !s, index -> i8
      %b = trikeshed.at %xs[%i2] : !s, index -> i8
      %ha = func.call @fr_hexd(%a) : (i8) -> i1
      %hb = func.call @fr_hexd(%b) : (i8) -> i1
      %both = arith.andi %ha, %hb : i1
      %va = func.call @fr_hexv(%a) : (i8) -> i8
      %vb = func.call @fr_hexv(%b) : (i8) -> i8
      %hi = arith.muli %va, %sixteen : i8
      %byte = arith.addi %hi, %vb : i8
      scf.yield %both, %byte : i1, i8
    } else {
      scf.yield %false, %ch : i1, i8
    }
    %out = arith.select %v#0, %v#1, %ch : i8
    memref.store %out, %om[%w] : !m
    %adv = arith.select %v#0, %three, %one : index
    %in = arith.addi %i, %adv : index
    %w2 = arith.addi %w, %one : index
    scf.yield %in, %w2 : index, index
  }
  return %r#1 : index
}

// the len bytes of xs at from drained at `at` in out; returns the end
func.func private @fr_copy(%xs: !s, %from: index, %len: index, %om: !m, %at: index) -> index {
  %sl = trikeshed.slice %xs[%from, %len] : !s -> !s
  %cells = memref.subview %om[%at] [%len] [1] : !m to !m
  %e = trikeshed.drain %sl, %cells : !s, !m -> index
  %r = arith.addi %at, %len : index
  return %r : index
}

// word id drained at `at` in out; returns the end
func.func private @fr_putw(%id: index, %om: !m, %at: index) -> index {
  %g = memref.get_global @fr_blob : memref<787xi8>
  %b = trikeshed.text %g : memref<787xi8> -> !s
  %w:2 = func.call @fr_word(%id) : (index) -> (index, index)
  %r = func.call @fr_copy(%b, %w#0, %w#1, %om, %at) : (!s, index, index, !m, index) -> index
  return %r : index
}

// xs[from, from + len) percent-encoded at `at` in out (Nix's percentEncode: a byte the keep set's bit names is itself,
// any other "%XY", fr_enc's slices); returns the end
func.func private @fr_penc(%xs: !s, %from: index, %len: index, %om: !m, %at: index, %bit: i8) -> index {
  %z8 = arith.constant 0 : i8
  %one = arith.constant 1 : index
  %three = arith.constant 3 : index
  %four = arith.constant 4 : index
  %eg = memref.get_global @fr_enc : memref<1024xi8>
  %enc = trikeshed.text %eg : memref<1024xi8> -> !s
  %kg = memref.get_global @fr_keep : memref<256xi8>
  %keep = trikeshed.text %kg : memref<256xi8> -> !s
  %sl = trikeshed.slice %xs[%from, %len] : !s -> !s
  %ev, %evc = trikeshed.combineAll %len : !s, !sp {
  ^bb0(%u: index):
    %c = trikeshed.at %sl[%u] : !s, index -> i8
    %ci = arith.index_castui %c : i8 to index
    %kb = trikeshed.at %keep[%ci] : !s, index -> i8
    %m = arith.andi %kb, %bit : i8
    %y = arith.cmpi ne, %m, %z8 : i8
    %sa = arith.muli %ci, %four : index
    %sb = arith.addi %sa, %one : index
    %s = arith.select %y, %sa, %sb : index
    %l = arith.select %y, %one, %three : index
    %pc = trikeshed.slice %enc[%s, %l] : !s -> !s
    trikeshed.yield %pc : !s
  }
  %n = trikeshed.size %ev : !s
  %cells = memref.subview %om[%at] [%n] [1] : !m to !m
  %e = trikeshed.drain %ev, %cells : !s, !m -> index
  %r = arith.addi %at, %n : index
  return %r : index
}

// record k (6 words: name off, name len, value off, value len, kind 0 string / 1 int / 2 bool, the int or bool)
func.func private @fr_rec(%recs: !m64, %k: index, %no: index, %nl: index, %vo: index, %vl: index, %kind: i64, %iv: i64) -> index {
  %one = arith.constant 1 : index
  %six = arith.constant 6 : index
  %b = arith.muli %k, %six : index
  %no64 = arith.index_cast %no : index to i64
  %nl64 = arith.index_cast %nl : index to i64
  %vo64 = arith.index_cast %vo : index to i64
  %vl64 = arith.index_cast %vl : index to i64
  %b1 = arith.addi %b, %one : index
  %b2 = arith.addi %b1, %one : index
  %b3 = arith.addi %b2, %one : index
  %b4 = arith.addi %b3, %one : index
  %b5 = arith.addi %b4, %one : index
  memref.store %no64, %recs[%b] : !m64
  memref.store %nl64, %recs[%b1] : !m64
  memref.store %vo64, %recs[%b2] : !m64
  memref.store %vl64, %recs[%b3] : !m64
  memref.store %kind, %recs[%b4] : !m64
  memref.store %iv, %recs[%b5] : !m64
  %r = arith.addi %k, %one : index
  return %r : index
}

// readInteger<10, signed>: blanks skipped, one sign, the digits saturating at 2^63 - 1 (2^63 negative); 0 when none
func.func private @fr_int(%xs: !s, %from: index, %len: index) -> i64 {
  %one = arith.constant 1 : index
  %z64 = arith.constant 0 : i64
  %ten = arith.constant 10 : i64
  %max = arith.constant 9223372036854775807 : i64
  %min = arith.constant -9223372036854775808 : i64
  %sp = arith.constant 32 : i8
  %c9 = arith.constant 9 : i8
  %c13 = arith.constant 13 : i8
  %plus = arith.constant 43 : i8
  %minus = arith.constant 45 : i8
  %d0 = arith.constant 48 : i8
  %d9 = arith.constant 57 : i8
  %false = arith.constant false
  %true = arith.constant true
  %end = arith.addi %from, %len : index
  %ws = scf.while (%i = %from) : (index) -> (index) {
    %in = arith.cmpi ult, %i, %end : index
    %blank = scf.if %in -> (i1) {
      %c = trikeshed.at %xs[%i] : !s, index -> i8
      %isp = arith.cmpi eq, %c, %sp : i8
      %ge = arith.cmpi uge, %c, %c9 : i8
      %le = arith.cmpi ule, %c, %c13 : i8
      %ctl = arith.andi %ge, %le : i1
      %b = arith.ori %isp, %ctl : i1
      scf.yield %b : i1
    } else {
      scf.yield %false : i1
    }
    scf.condition(%blank) %i : index
  } do {
  ^bb0(%i: index):
    %i2 = arith.addi %i, %one : index
    scf.yield %i2 : index
  }
  %more = arith.cmpi ult, %ws, %end : index
  %sg:2 = scf.if %more -> (index, i1) {
    %c = trikeshed.at %xs[%ws] : !s, index -> i8
    %isp = arith.cmpi eq, %c, %plus : i8
    %ism = arith.cmpi eq, %c, %minus : i8
    %signed = arith.ori %isp, %ism : i1
    %next = arith.addi %ws, %one : index
    %at = arith.select %signed, %next, %ws : index
    scf.yield %at, %ism : index, i1
  } else {
    scf.yield %ws, %false : index, i1
  }
  %limit = arith.select %sg#1, %min, %max : i64
  %acc:4 = scf.while (%i = %sg#0, %v = %z64, %over = %false, %nd = %false) : (index, i64, i1, i1) -> (index, i64, i1, i1) {
    %in = arith.cmpi ult, %i, %end : index
    %dig = scf.if %in -> (i1) {
      %c = trikeshed.at %xs[%i] : !s, index -> i8
      %ge = arith.cmpi uge, %c, %d0 : i8
      %le = arith.cmpi ule, %c, %d9 : i8
      %isd = arith.andi %ge, %le : i1
      scf.yield %isd : i1
    } else {
      scf.yield %false : i1
    }
    scf.condition(%dig) %i, %v, %over, %nd : index, i64, i1, i1
  } do {
  ^bb0(%i: index, %v: i64, %over: i1, %nd: i1):
    %c = trikeshed.at %xs[%i] : !s, index -> i8
    %d8 = arith.subi %c, %d0 : i8
    %d = arith.extui %d8 : i8 to i64
    %room = arith.subi %limit, %d : i64
    %cut = arith.divui %room, %ten : i64
    %past = arith.cmpi ugt, %v, %cut : i64
    %o2 = arith.ori %over, %past : i1
    %m = arith.muli %v, %ten : i64
    %v1 = arith.addi %m, %d : i64
    %v2 = arith.select %o2, %limit, %v1 : i64
    %i2 = arith.addi %i, %one : index
    scf.yield %i2, %v2, %o2, %true : index, i64, i1, i1
  }
  %negv = arith.subi %z64, %acc#1 : i64
  %nonover = arith.xori %acc#2, %true : i1
  %negok = arith.andi %sg#1, %nonover : i1
  %neg2 = arith.select %sg#1, %min, %acc#1 : i64
  %val = arith.select %negok, %negv, %neg2 : i64
  %r = arith.select %acc#3, %val, %z64 : i64
  return %r : i64
}

// putFlakeAttr's typing: revCount / lastModified an int read from the value, the six flags a bool ("1" or "true"),
// any other name a string
func.func private @fr_attr(%os: !s, %recs: !m64, %k: index, %ko: index, %kl: index, %vo: index, %vl: index) -> index {
  %w24 = arith.constant 24 : index
  %w25 = arith.constant 25 : index
  %w26 = arith.constant 26 : index
  %w31 = arith.constant 31 : index
  %w32 = arith.constant 32 : index
  %w33 = arith.constant 33 : index
  %z64 = arith.constant 0 : i64
  %one64 = arith.constant 1 : i64
  %two64 = arith.constant 2 : i64
  %isint = func.call @fr_in(%os, %ko, %kl, %w24, %w25) : (!s, index, index, index, index) -> i1
  %isbool = func.call @fr_in(%os, %ko, %kl, %w26, %w31) : (!s, index, index, index, index) -> i1
  %iv = scf.if %isint -> (i64) {
    %x = func.call @fr_int(%os, %vo, %vl) : (!s, index, index) -> i64
    scf.yield %x : i64
  } else {
    %b = scf.if %isbool -> (i64) {
      %is1 = func.call @fr_is(%os, %vo, %vl, %w33) : (!s, index, index, index) -> i1
      %ist = func.call @fr_is(%os, %vo, %vl, %w32) : (!s, index, index, index) -> i1
      %t = arith.ori %is1, %ist : i1
      %t64 = arith.extui %t : i1 to i64
      scf.yield %t64 : i64
    } else {
      scf.yield %z64 : i64
    }
    scf.yield %b : i64
  }
  %kb = arith.select %isbool, %two64, %z64 : i64
  %kind = arith.select %isint, %one64, %kb : i64
  %r = func.call @fr_rec(%recs, %k, %ko, %kl, %vo, %vl, %kind, %iv) : (!m64, index, index, index, index, index, i64, i64) -> index
  return %r : index
}

// a query parameter (key off, len, value off, len in out) as row np of pm; returns np + 1
func.func private @fr_padd(%pm: !pm, %np: index, %ko: index, %kl: index, %vo: index, %vl: index) -> index {
  %one = arith.constant 1 : index
  %four = arith.constant 4 : index
  %b = arith.muli %np, %four : index
  %b1 = arith.addi %b, %one : index
  %b2 = arith.addi %b1, %one : index
  %b3 = arith.addi %b2, %one : index
  %ko64 = arith.index_cast %ko : index to i64
  %kl64 = arith.index_cast %kl : index to i64
  %vo64 = arith.index_cast %vo : index to i64
  %vl64 = arith.index_cast %vl : index to i64
  memref.store %ko64, %pm[%b] : !pm
  memref.store %kl64, %pm[%b1] : !pm
  memref.store %vo64, %pm[%b2] : !pm
  memref.store %vl64, %pm[%b3] : !pm
  %r = arith.addi %np, %one : index
  return %r : index
}

// decodeQuery (Nix 2.35.4): the parts of xs[qs, qe) at '&' (Series.div); "k=v" (the first '=') decodes both sides, a
// part without '=' is skipped (Nix warns "dubious URI query"), as an empty one.  Rows go to pm in the order met, bytes
// to out at `at`.
func.func private @fr_query(%xs: !s, %qs: index, %qe: index, %om: !m, %pm: !pm, %at: index) -> (index, index) {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %amp = arith.constant 38 : i8
  %eqc = arith.constant 61 : i8
  %qlen = arith.subi %qe, %qs : index
  %q = trikeshed.slice %xs[%qs, %qlen] : !s -> !s
  %ps = trikeshed.parts %q, %amp : !s, i8 -> !sp
  %cnt = trikeshed.size %ps : !sp
  %r:2 = scf.for %j = %z to %cnt step %one iter_args(%np = %z, %w = %at) -> (index, index) {
    %pc = trikeshed.at %ps[%j] : !sp, index -> !tp
    %st = trikeshed.first %pc : !tp -> i32
    %ln = trikeshed.second %pc : !tp -> i32
    %sti = arith.index_cast %st : i32 to index
    %lni = arith.index_cast %ln : i32 to index
    %kvs = arith.addi %qs, %sti : index
    %kve = arith.addi %kvs, %lni : index
    %eq = func.call @fr_find(%xs, %kvs, %kve, %eqc) : (!s, index, index, i8) -> index
    %has = arith.cmpi ult, %eq, %kve : index
    %nonempty = arith.cmpi ugt, %lni, %z : index
    %o:2 = scf.if %has -> (index, index) {
      %a1 = func.call @fr_decode(%xs, %kvs, %eq, %om, %w) : (!s, index, index, !m, index) -> index
      %kl = arith.subi %a1, %w : index
      %vs = arith.addi %eq, %one : index
      %a2 = func.call @fr_decode(%xs, %vs, %kve, %om, %a1) : (!s, index, index, !m, index) -> index
      %vl = arith.subi %a2, %a1 : index
      %np2 = func.call @fr_padd(%pm, %np, %w, %kl, %a1, %vl) : (!pm, index, index, index, index, index) -> index
      scf.yield %np2, %a2 : index, index
    } else {
      scf.yield %np, %w : index, index
    }
    scf.yield %o#0, %o#1 : index, index
  }
  return %r#0, %r#1 : index, index
}

// the key (off, len) of parameter row e
func.func private @fr_pkey(%pm: !pm, %e: index) -> (index, index) {
  %one = arith.constant 1 : index
  %four = arith.constant 4 : index
  %b = arith.muli %e, %four : index
  %b1 = arith.addi %b, %one : index
  %o = memref.load %pm[%b] : !pm
  %l = memref.load %pm[%b1] : !pm
  %oi = arith.index_cast %o : i64 to index
  %li = arith.index_cast %l : i64 to index
  return %oi, %li : index, index
}

// the parameters as Nix's decodeQuery holds them: sorted by key (stable), the first row of each key winning.  mode 0 makes
// each a putFlakeAttr record; mode 1 (git+ / hg+ / tarball+ / file+, http/https/file) records only the fetcher's
// attributes and appends the others to the url being written at `at` ("?k=v", then "&k=v", each encoded as Nix's
// encodeQuery).  Returns (records, end).
func.func private @fr_params(%os: !s, %om: !m, %recs: !m64, %pm: !pm, %np: index, %k: index, %at: index, %mode: i1) -> (index, index) {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %three = arith.constant 3 : index
  %four = arith.constant 4 : index
  %w20 = arith.constant 20 : index
  %w30 = arith.constant 30 : index
  %wq = arith.constant 43 : index
  %wa = arith.constant 44 : index
  %we = arith.constant 45 : index
  %z32 = arith.constant 0 : i32
  %true = arith.constant true
  %false = arith.constant false
  %idx = trikeshed.series %np : !s64 {
  ^bb0(%q: index):
    %q64 = arith.index_cast %q : index to i64
    trikeshed.yield %q64 : i64
  }
  %srt = trikeshed.sorted %idx : !s64 -> !s64 by {
  ^bb0(%a: i64, %b: i64):
    %ai = arith.index_cast %a : i64 to index
    %bi = arith.index_cast %b : i64 to index
    %ka:2 = func.call @fr_pkey(%pm, %ai) : (!pm, index) -> (index, index)
    %kb:2 = func.call @fr_pkey(%pm, %bi) : (!pm, index) -> (index, index)
    %xa = trikeshed.slice %os[%ka#0, %ka#1] : !s -> !s
    %xb = trikeshed.slice %os[%kb#0, %kb#1] : !s -> !s
    %c = trikeshed.compare %xa, %xb unsigned : !s, !s
    trikeshed.yield %c : i32
  }
  %r:3 = scf.for %j = %z to %np step %one iter_args(%kk = %k, %w = %at, %first = %true) -> (index, index, i1) {
    %e64 = trikeshed.at %srt[%j] : !s64, index -> i64
    %e = arith.index_cast %e64 : i64 to index
    %key:2 = func.call @fr_pkey(%pm, %e) : (!pm, index) -> (index, index)
    %eb = arith.muli %e, %four : index
    %eb2 = arith.addi %eb, %two : index
    %eb3 = arith.addi %eb, %three : index
    %vo64 = memref.load %pm[%eb2] : !pm
    %vl64 = memref.load %pm[%eb3] : !pm
    %vo = arith.index_cast %vo64 : i64 to index
    %vl = arith.index_cast %vl64 : i64 to index
    %j1 = arith.addi %j, %one : index
    // the first row of each key wins, as Nix's decodeQuery (emplace into its map): the row before is another key's
    %isfirst = arith.cmpi eq, %j, %z : index
    %last = scf.if %isfirst -> (i1) {
      scf.yield %true : i1
    } else {
      %jp = arith.subi %j, %one : index
      %f64 = trikeshed.at %srt[%jp] : !s64, index -> i64
      %f = arith.index_cast %f64 : i64 to index
      %kf:2 = func.call @fr_pkey(%pm, %f) : (!pm, index) -> (index, index)
      %xe = trikeshed.slice %os[%key#0, %key#1] : !s -> !s
      %xf = trikeshed.slice %os[%kf#0, %kf#1] : !s -> !s
      %c = trikeshed.compare %xe, %xf unsigned : !s, !s
      %ne = arith.cmpi ne, %c, %z32 : i32
      scf.yield %ne : i1
    }
    %o:3 = scf.if %last -> (index, index, i1) {
      %isattr = func.call @fr_in(%os, %key#0, %key#1, %w20, %w30) : (!s, index, index, index, index) -> i1
      %notattr = arith.xori %isattr, %true : i1
      %tourl = arith.andi %mode, %notattr : i1
      %o2:3 = scf.if %tourl -> (index, index, i1) {
        // Nix's encodeQuery: the key and the value percent-encoded (fr_keep bits 2 and 4: unreserved and ":@/?")
        %bk = arith.constant 2 : i8
        %bv = arith.constant 4 : i8
        %sep = arith.select %first, %wq, %wa : index
        %a1 = func.call @fr_putw(%sep, %om, %w) : (index, !m, index) -> index
        %a2 = func.call @fr_penc(%os, %key#0, %key#1, %om, %a1, %bk) : (!s, index, index, !m, index, i8) -> index
        %a3 = func.call @fr_putw(%we, %om, %a2) : (index, !m, index) -> index
        %a4 = func.call @fr_penc(%os, %vo, %vl, %om, %a3, %bv) : (!s, index, index, !m, index, i8) -> index
        scf.yield %kk, %a4, %false : index, index, i1
      } else {
        %k2 = func.call @fr_attr(%os, %recs, %kk, %key#0, %key#1, %vo, %vl) : (!s, !m64, index, index, index, index, index) -> index
        scf.yield %k2, %w, %first : index, index, i1
      }
      scf.yield %o2#0, %o2#1, %o2#2 : index, index, i1
    } else {
      scf.yield %kk, %w, %first : index, index, i1
    }
    scf.yield %o#0, %o#1, %o#2 : index, index, i1
  }
  return %r#0, %r#1 : index, index
}

//===----------------------------------------------------------------------===//
// parseFlakeRef: one function per reference type
//===----------------------------------------------------------------------===//

// github:/gitlab:/sourcehut:  owner/repo[/rev-or-ref], each part percent-decoded; 2 or 3 parts, else -2 (Nix's BadURL);
// -2 too when the query names the rev or the ref the path did (github.cc: "contains multiple ...")
func.func private @fr_gh(%xs: !s, %os: !s, %om: !m, %recs: !m64, %pm: !pm, %np: index, %at: index, %si: index, %colon: index, %slen: index) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %three = arith.constant 3 : index
  %wtype = arith.constant 15 : index
  %wowner = arith.constant 16 : index
  %wrepo = arith.constant 17 : index
  %wrev = arith.constant 20 : index
  %wref = arith.constant 21 : index
  %slash = arith.constant 47 : i8
  %z64 = arith.constant 0 : i64
  %m1 = arith.constant -2 : i64
  %false = arith.constant false
  %rs = arith.addi %colon, %one : index
  %rl = arith.subi %si, %rs : index
  %rest = trikeshed.slice %xs[%rs, %rl] : !s -> !s
  %ps = trikeshed.parts %rest, %slash : !s, i8 -> !sp
  %cnt = trikeshed.size %ps : !sp
  %few = arith.cmpi ult, %cnt, %two : index
  %many = arith.cmpi ugt, %cnt, %three : index
  %bad = arith.ori %few, %many : i1
  %r = scf.if %bad -> (i64) {
    scf.yield %m1 : i64
  } else {
    %a1 = func.call @fr_putw(%wtype, %om, %at) : (index, !m, index) -> index
    %a2 = func.call @fr_copy(%xs, %z, %slen, %om, %a1) : (!s, index, index, !m, index) -> index
    %n1 = arith.subi %a1, %at : index
    %k1 = func.call @fr_rec(%recs, %z, %at, %n1, %a1, %slen, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
    %p0 = trikeshed.at %ps[%z] : !sp, index -> !tp
    %s0 = trikeshed.first %p0 : !tp -> i32
    %l0 = trikeshed.second %p0 : !tp -> i32
    %s0i = arith.index_cast %s0 : i32 to index
    %l0i = arith.index_cast %l0 : i32 to index
    %f0 = arith.addi %rs, %s0i : index
    %t0 = arith.addi %f0, %l0i : index
    %a3 = func.call @fr_putw(%wowner, %om, %a2) : (index, !m, index) -> index
    %a4 = func.call @fr_decode(%xs, %f0, %t0, %om, %a3) : (!s, index, index, !m, index) -> index
    %n2 = arith.subi %a3, %a2 : index
    %v2 = arith.subi %a4, %a3 : index
    %k2 = func.call @fr_rec(%recs, %k1, %a2, %n2, %a3, %v2, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
    %p1 = trikeshed.at %ps[%one] : !sp, index -> !tp
    %s1 = trikeshed.first %p1 : !tp -> i32
    %l1 = trikeshed.second %p1 : !tp -> i32
    %s1i = arith.index_cast %s1 : i32 to index
    %l1i = arith.index_cast %l1 : i32 to index
    %f1 = arith.addi %rs, %s1i : index
    %t1 = arith.addi %f1, %l1i : index
    %a5 = func.call @fr_putw(%wrepo, %om, %a4) : (index, !m, index) -> index
    %a6 = func.call @fr_decode(%xs, %f1, %t1, %om, %a5) : (!s, index, index, !m, index) -> index
    %n3 = arith.subi %a5, %a4 : index
    %v3 = arith.subi %a6, %a5 : index
    %k3 = func.call @fr_rec(%recs, %k2, %a4, %n3, %a5, %v3, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
    %is3 = arith.cmpi eq, %cnt, %three : index
    %o:3 = scf.if %is3 -> (index, index, i1) {
      %p2 = trikeshed.at %ps[%two] : !sp, index -> !tp
      %s2 = trikeshed.first %p2 : !tp -> i32
      %l2 = trikeshed.second %p2 : !tp -> i32
      %s2i = arith.index_cast %s2 : i32 to index
      %l2i = arith.index_cast %l2 : i32 to index
      %f2 = arith.addi %rs, %s2i : index
      %t2 = arith.addi %f2, %l2i : index
      %a7 = func.call @fr_decode(%xs, %f2, %t2, %om, %a6) : (!s, index, index, !m, index) -> index
      %v7 = arith.subi %a7, %a6 : index
      %hex = func.call @fr_hexrev(%os, %a6, %v7) : (!s, index, index) -> i1
      %kid = arith.select %hex, %wrev, %wref : index
      %dup = func.call @fr_haskey(%os, %pm, %np, %kid) : (!s, !pm, index, index) -> i1
      %a8 = func.call @fr_putw(%kid, %om, %a7) : (index, !m, index) -> index
      %n8 = arith.subi %a8, %a7 : index
      %np2 = func.call @fr_padd(%pm, %np, %a7, %n8, %a6, %v7) : (!pm, index, index, index, index, index) -> index
      scf.yield %np2, %a8, %dup : index, index, i1
    } else {
      scf.yield %np, %a6, %false : index, index, i1
    }
    %fin:2 = func.call @fr_params(%os, %om, %recs, %pm, %o#0, %k3, %o#1, %false) : (!s, !m, !m64, !pm, index, index, index, i1) -> (index, index)
    %k64 = arith.index_cast %fin#0 : index to i64
    %kr = arith.select %o#2, %m1, %k64 : i64
    scf.yield %kr : i64
  }
  return %r : i64
}

// path:  (or a bare absolute path): the path as written after the scheme, percent-decoded.  builtins.parseFlakeRef gives
// no base directory, so a relative path is kept as it is under `path:` and refused bare (the caller's test, fr_parse).
func.func private @fr_path(%xs: !s, %os: !s, %om: !m, %recs: !m64, %pm: !pm, %np: index, %at: index, %si: index, %colon: index, %slen: index) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %wtype = arith.constant 15 : index
  %wpath = arith.constant 3 : index
  %z64 = arith.constant 0 : i64
  %false = arith.constant false
  %bare = arith.cmpi eq, %slen, %z : index
  %after = arith.addi %colon, %one : index
  %pst = arith.select %bare, %z, %after : index
  %a1 = func.call @fr_putw(%wtype, %om, %at) : (index, !m, index) -> index
  %a2 = func.call @fr_putw(%wpath, %om, %a1) : (index, !m, index) -> index
  %n1 = arith.subi %a1, %at : index
  %v1 = arith.subi %a2, %a1 : index
  %k1 = func.call @fr_rec(%recs, %z, %at, %n1, %a1, %v1, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
  %a3 = func.call @fr_putw(%wpath, %om, %a2) : (index, !m, index) -> index
  %a4 = func.call @fr_decode(%xs, %pst, %si, %om, %a3) : (!s, index, index, !m, index) -> index
  %n2 = arith.subi %a3, %a2 : index
  %v2 = arith.subi %a4, %a3 : index
  %k2 = func.call @fr_rec(%recs, %k1, %a2, %n2, %a3, %v2, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
  %fin:2 = func.call @fr_params(%os, %om, %recs, %pm, %np, %k2, %a4, %false) : (!s, !m, !m64, !pm, index, index, index, i1) -> (index, index)
  %k64 = arith.index_cast %fin#0 : index to i64
  return %k64 : i64
}

// git+ / hg+ / tarball+ / file+:  the type before '+', the fetcher's attributes from the query, the
// url after '+' with the other parameters put back ("?k=v&k=v", decoded, in key order).  The url record is last.
func.func private @fr_git(%xs: !s, %os: !s, %om: !m, %recs: !m64, %pm: !pm, %np: index, %at: index, %si: index, %slen: index) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %wtype = arith.constant 15 : index
  %wurl = arith.constant 18 : index
  %plusc = arith.constant 43 : i8
  %z64 = arith.constant 0 : i64
  %true = arith.constant true
  %plus = func.call @fr_find(%xs, %z, %slen, %plusc) : (!s, index, index, i8) -> index
  %a1 = func.call @fr_putw(%wtype, %om, %at) : (index, !m, index) -> index
  %a2 = func.call @fr_copy(%xs, %z, %plus, %om, %a1) : (!s, index, index, !m, index) -> index
  %n1 = arith.subi %a1, %at : index
  %v1 = arith.subi %a2, %a1 : index
  %k1 = func.call @fr_rec(%recs, %z, %at, %n1, %a1, %v1, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
  %a3 = func.call @fr_putw(%wurl, %om, %a2) : (index, !m, index) -> index
  %us = arith.addi %plus, %one : index
  %ul = arith.subi %si, %us : index
  %a4 = func.call @fr_copy(%xs, %us, %ul, %om, %a3) : (!s, index, index, !m, index) -> index
  %fin:2 = func.call @fr_params(%os, %om, %recs, %pm, %np, %k1, %a4, %true) : (!s, !m, !m64, !pm, index, index, index, i1) -> (index, index)
  %n3 = arith.subi %a3, %a2 : index
  %v3 = arith.subi %fin#1, %a3 : index
  %k3 = func.call @fr_rec(%recs, %fin#0, %a2, %n3, %a3, %v3, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
  %r = arith.index_cast %k3 : index to i64
  return %r : i64
}

// http: / https: / file:  a tarball (Nix's tarball input takes any such URL; file+ names the file input), the url the
// reference up to its query, then the parameters that are not the fetcher's as Nix's url.to_string() writes them (in
// key order, encoded: fr_params' mode 1)
func.func private @fr_http(%xs: !s, %os: !s, %om: !m, %recs: !m64, %pm: !pm, %np: index, %at: index, %si: index) -> i64 {
  %z = arith.constant 0 : index
  %wtype = arith.constant 15 : index
  %tid = arith.constant 13 : index
  %wurl = arith.constant 18 : index
  %z64 = arith.constant 0 : i64
  %true = arith.constant true
  %a1 = func.call @fr_putw(%wtype, %om, %at) : (index, !m, index) -> index
  %a2 = func.call @fr_putw(%tid, %om, %a1) : (index, !m, index) -> index
  %n1 = arith.subi %a1, %at : index
  %v1 = arith.subi %a2, %a1 : index
  %k1 = func.call @fr_rec(%recs, %z, %at, %n1, %a1, %v1, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
  %a3 = func.call @fr_putw(%wurl, %om, %a2) : (index, !m, index) -> index
  %a4 = func.call @fr_copy(%xs, %z, %si, %om, %a3) : (!s, index, index, !m, index) -> index
  %fin:2 = func.call @fr_params(%os, %om, %recs, %pm, %np, %k1, %a4, %true) : (!s, !m, !m64, !pm, index, index, index, i1) -> (index, index)
  %n3 = arith.subi %a3, %a2 : index
  %v3 = arith.subi %fin#1, %a3 : index
  %k2 = func.call @fr_rec(%recs, %fin#0, %a2, %n3, %a3, %v3, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
  %r = arith.index_cast %k2 : index to i64
  return %r : i64
}

// the class bits of byte c (fr_cls)
func.func private @fr_cl(%c: i8) -> i8 {
  %g = memref.get_global @fr_cls : memref<256xi8>
  %u = arith.extui %c : i8 to i64
  %i = arith.index_cast %u : i64 to index
  %v = memref.load %g[%i] : memref<256xi8>
  return %v : i8
}

// the first index in [from, to) whose byte has none of the class bits m, else to
func.func private @fr_span(%xs: !s, %from: index, %to: index, %m: i8) -> index {
  %one = arith.constant 1 : index
  %z8 = arith.constant 0 : i8
  %false = arith.constant false
  %r = scf.while (%i = %from) : (index) -> index {
    %in = arith.cmpi ult, %i, %to : index
    %go = scf.if %in -> (i1) {
      %c = trikeshed.at %xs[%i] : !s, index -> i8
      %v = func.call @fr_cl(%c) : (i8) -> i8
      %b = arith.andi %v, %m : i8
      %ok = arith.cmpi ne, %b, %z8 : i8
      scf.yield %ok : i1
    } else {
      scf.yield %false : i1
    }
    scf.condition(%go) %i : index
  } do {
  ^bb0(%i: index):
    %i1 = arith.addi %i, %one : index
    scf.yield %i1 : index
  }
  return %r : index
}

// whether byte i of xs has the class bits m
func.func private @fr_has(%xs: !s, %i: index, %m: i8) -> i1 {
  %z8 = arith.constant 0 : i8
  %c = trikeshed.at %xs[%i] : !s, index -> i8
  %v = func.call @fr_cl(%c) : (i8) -> i8
  %b = arith.andi %v, %m : i8
  %ok = arith.cmpi ne, %b, %z8 : i8
  return %ok : i1
}

// whether xs[from, to) is a URL fragment as url-parts.hh's fragmentRegex has it (pchar, '/', '?', ' ', '"', '^'; a '%'
// before two hex digits)
func.func private @fr_frag(%xs: !s, %from: index, %to: index) -> i1 {
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %m64 = arith.constant 64 : i8
  %m16 = arith.constant 16 : i8
  %pct = arith.constant 37 : i8
  %true = arith.constant true
  %false = arith.constant false
  %r = scf.for %i = %from to %to step %one iter_args(%acc = %true) -> (i1) {
    %ok = func.call @fr_has(%xs, %i, %m64) : (!s, index, i8) -> i1
    %c = trikeshed.at %xs[%i] : !s, index -> i8
    %isp = arith.cmpi eq, %c, %pct : i8
    %i2 = arith.addi %i, %two : index
    %room = arith.cmpi ult, %i2, %to : index
    %need = arith.andi %isp, %room : i1
    %hx = scf.if %need -> (i1) {
      %i1 = arith.addi %i, %one : index
      %h1 = func.call @fr_has(%xs, %i1, %m16) : (!s, index, i8) -> i1
      %h2 = func.call @fr_has(%xs, %i2, %m16) : (!s, index, i8) -> i1
      %h = arith.andi %h1, %h2 : i1
      scf.yield %h : i1
    } else {
      %nop = arith.xori %isp, %true : i1
      scf.yield %nop : i1
    }
    %a1 = arith.andi %acc, %ok : i1
    %a2 = arith.andi %a1, %hx : i1
    scf.yield %a2 : i1
  }
  return %r : i1
}

// whether xs[from, to) is a URL query that Nix's lenient parseURL and decodeQuery take: each byte fr_frag's (pchar,
// '/', '?', ' ', '"') but '^', or a bracket (boost takes '[' and ']' in a query); a '%' before two hex digits
func.func private @fr_qvalid(%xs: !s, %from: index, %to: index) -> i1 {
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %m64 = arith.constant 64 : i8
  %m16 = arith.constant 16 : i8
  %pct = arith.constant 37 : i8
  %caret = arith.constant 94 : i8
  %lb = arith.constant 91 : i8
  %rb = arith.constant 93 : i8
  %true = arith.constant true
  %r = scf.for %i = %from to %to step %one iter_args(%acc = %true) -> (i1) {
    %cl = func.call @fr_has(%xs, %i, %m64) : (!s, index, i8) -> i1
    %c = trikeshed.at %xs[%i] : !s, index -> i8
    %nc = arith.cmpi ne, %c, %caret : i8
    %l = arith.cmpi eq, %c, %lb : i8
    %rr = arith.cmpi eq, %c, %rb : i8
    %br = arith.ori %l, %rr : i1
    %cl2 = arith.andi %cl, %nc : i1
    %ok = arith.ori %cl2, %br : i1
    %isp = arith.cmpi eq, %c, %pct : i8
    %i2 = arith.addi %i, %two : index
    %room = arith.cmpi ult, %i2, %to : index
    %need = arith.andi %isp, %room : i1
    %hx = scf.if %need -> (i1) {
      %i1 = arith.addi %i, %one : index
      %h1 = func.call @fr_has(%xs, %i1, %m16) : (!s, index, i8) -> i1
      %h2 = func.call @fr_has(%xs, %i2, %m16) : (!s, index, i8) -> i1
      %h = arith.andi %h1, %h2 : i1
      scf.yield %h : i1
    } else {
      %nop = arith.xori %isp, %true : i1
      scf.yield %nop : i1
    }
    %a1 = arith.andi %acc, %ok : i1
    %a2 = arith.andi %a1, %hx : i1
    scf.yield %a2 : i1
  }
  return %r : i1
}

// the first malformed percent-escape of xs[from, to) as boost's make_pct_string_view finds it: 0 none, 1 a '%' whose two
// next bytes are not both hex digits ("bad hexdig in pct-encoding"), 2 a '%' with fewer than two bytes after it
// ("incomplete pct-encoding")
func.func private @fr_pctbad(%xs: !s, %from: index, %to: index) -> i64 {
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %m16 = arith.constant 16 : i8
  %pct = arith.constant 37 : i8
  %z64 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %r = scf.for %i = %from to %to step %one iter_args(%res = %z64) -> (i64) {
    %c = trikeshed.at %xs[%i] : !s, index -> i8
    %isp = arith.cmpi eq, %c, %pct : i8
    %unset = arith.cmpi eq, %res, %z64 : i64
    %look = arith.andi %isp, %unset : i1
    %x = scf.if %look -> (i64) {
      %i2 = arith.addi %i, %two : index
      %room = arith.cmpi ult, %i2, %to : index
      %y = scf.if %room -> (i64) {
        %i1 = arith.addi %i, %one : index
        %h1 = func.call @fr_has(%xs, %i1, %m16) : (!s, index, i8) -> i1
        %h2 = func.call @fr_has(%xs, %i2, %m16) : (!s, index, i8) -> i1
        %hh = arith.andi %h1, %h2 : i1
        %v = arith.select %hh, %z64, %c1 : i64
        scf.yield %v : i64
      } else {
        scf.yield %c2 : i64
      }
      scf.yield %y : i64
    } else {
      scf.yield %res : i64
    }
    scf.yield %x : i64
  }
  return %r : i64
}

// whether the reference is parseFlakeIdRef's: xs[0, hi) is a flake id [a-zA-Z][a-zA-Z0-9_-]* with an optional
// "/" ref-or-rev ([a-zA-Z0-9@][a-zA-Z0-9_.\/@+-]*, of which a 40-hex rev is one), and xs[hi + 1, n) a fragment when
// hi < n (hi: the first '#')
func.func private @fr_idform(%xs: !s, %hi: index, %ni: index) -> i1 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %m1 = arith.constant 1 : i8
  %m2 = arith.constant 2 : i8
  %m4 = arith.constant 4 : i8
  %m8 = arith.constant 8 : i8
  %slash = arith.constant 47 : i8
  %false = arith.constant false
  %true = arith.constant true
  %some = arith.cmpi ugt, %hi, %z : index
  %body = scf.if %some -> (i1) {
    %lead = func.call @fr_has(%xs, %z, %m1) : (!s, index, i8) -> i1
    %e1 = func.call @fr_span(%xs, %one, %hi, %m2) : (!s, index, index, i8) -> index
    %idonly = arith.cmpi eq, %e1, %hi : index
    %r1 = scf.if %idonly -> (i1) {
      scf.yield %true : i1
    } else {
      %c = trikeshed.at %xs[%e1] : !s, index -> i8
      %sl = arith.cmpi eq, %c, %slash : i8
      %j = arith.addi %e1, %one : index
      %jin = arith.cmpi ult, %j, %hi : index
      %go = arith.andi %sl, %jin : i1
      %r2 = scf.if %go -> (i1) {
        %st = func.call @fr_has(%xs, %j, %m4) : (!s, index, i8) -> i1
        %j1 = arith.addi %j, %one : index
        %e2 = func.call @fr_span(%xs, %j1, %hi, %m8) : (!s, index, index, i8) -> index
        %all = arith.cmpi eq, %e2, %hi : index
        %ok = arith.andi %st, %all : i1
        scf.yield %ok : i1
      } else {
        scf.yield %false : i1
      }
      scf.yield %r2 : i1
    }
    %b = arith.andi %lead, %r1 : i1
    scf.yield %b : i1
  } else {
    scf.yield %false : i1
  }
  %hasf = arith.cmpi ult, %hi, %ni : index
  %fok = scf.if %hasf -> (i1) {
    %fs = arith.addi %hi, %one : index
    %f = func.call @fr_frag(%xs, %fs, %ni) : (!s, index, index) -> i1
    scf.yield %f : i1
  } else {
    scf.yield %true : i1
  }
  %r = arith.andi %body, %fok : i1
  return %r : i1
}

// whether the l bytes at s are a legal git ref name (isLegalRefName, libgit2's rules for a one-level name): not "@",
// no control byte, space, DEL or ~^:?*[\ (fr_cls's sign bit), no "..", not starting or ending with '.', not ending
// with ".lock"
func.func private @fr_legal(%xs: !s, %s: index, %l: index) -> i1 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %dot = arith.constant 46 : i8
  %at = arith.constant 64 : i8
  %sign = arith.constant -128 : i8
  %wlock = arith.constant 65 : index
  %false = arith.constant false
  %true = arith.constant true
  %e = arith.addi %s, %l : index
  %sp = func.call @fr_span(%xs, %s, %e, %sign) : (!s, index, index, i8) -> index
  %g = arith.cmpi eq, %sp, %e : index
  %ne = arith.cmpi ugt, %l, %z : index
  %ok0 = arith.andi %g, %ne : i1
  %r = scf.if %ok0 -> (i1) {
    %c0 = trikeshed.at %xs[%s] : !s, index -> i8
    %el = arith.subi %e, %one : index
    %cl = trikeshed.at %xs[%el] : !s, index -> i8
    %d0 = arith.cmpi eq, %c0, %dot : i8
    %dl = arith.cmpi eq, %cl, %dot : i8
    %is1 = arith.cmpi eq, %l, %one : index
    %isat = arith.cmpi eq, %c0, %at : i8
    %lone = arith.andi %is1, %isat : i1
    %lock = func.call @fr_suffix(%xs, %s, %l, %wlock) : (!s, index, index, index) -> i1
    %dd = scf.for %i = %s to %el step %one iter_args(%acc = %false) -> (i1) {
      %a = trikeshed.at %xs[%i] : !s, index -> i8
      %i1 = arith.addi %i, %one : index
      %b = trikeshed.at %xs[%i1] : !s, index -> i8
      %da = arith.cmpi eq, %a, %dot : i8
      %db = arith.cmpi eq, %b, %dot : i8
      %both = arith.andi %da, %db : i1
      %o = arith.ori %acc, %both : i1
      scf.yield %o : i1
    }
    %b1 = arith.ori %d0, %dl : i1
    %b2 = arith.ori %b1, %lone : i1
    %b3 = arith.ori %b2, %lock : i1
    %b4 = arith.ori %b3, %dd : i1
    %good = arith.xori %b4, %true : i1
    scf.yield %good : i1
  } else {
    scf.yield %false : i1
  }
  return %r : i1
}

// the first three non-empty parts of xs[rs, re) at '/' (absolute starts and lengths) and how many non-empty parts
// there are (Nix's pathSegments(skipEmpty))
func.func private @fr_segs(%xs: !s, %rs: index, %re: index) -> (index, index, index, index, index, index, index) {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %slash = arith.constant 47 : i8
  %rl = arith.subi %re, %rs : index
  %rest = trikeshed.slice %xs[%rs, %rl] : !s -> !s
  %ps = trikeshed.parts %rest, %slash : !s, i8 -> !sp
  %cnt = trikeshed.size %ps : !sp
  %r:7 = scf.for %i = %z to %cnt step %one iter_args(%ne = %z, %s0 = %z, %l0 = %z, %s1 = %z, %l1 = %z, %s2 = %z, %l2 = %z) -> (index, index, index, index, index, index, index) {
    %p = trikeshed.at %ps[%i] : !sp, index -> !tp
    %ps32 = trikeshed.first %p : !tp -> i32
    %pl32 = trikeshed.second %p : !tp -> i32
    %psi = arith.index_cast %ps32 : i32 to index
    %pli = arith.index_cast %pl32 : i32 to index
    %st = arith.addi %rs, %psi : index
    %has = arith.cmpi ugt, %pli, %z : index
    %is0 = arith.cmpi eq, %ne, %z : index
    %is1 = arith.cmpi eq, %ne, %one : index
    %is2 = arith.cmpi eq, %ne, %two : index
    %t0 = arith.andi %has, %is0 : i1
    %t1 = arith.andi %has, %is1 : i1
    %t2 = arith.andi %has, %is2 : i1
    %n0 = arith.select %t0, %st, %s0 : index
    %m0 = arith.select %t0, %pli, %l0 : index
    %n1 = arith.select %t1, %st, %s1 : index
    %m1 = arith.select %t1, %pli, %l1 : index
    %n2 = arith.select %t2, %st, %s2 : index
    %m2 = arith.select %t2, %pli, %l2 : index
    %inc = arith.select %has, %one, %z : index
    %ne2 = arith.addi %ne, %inc : index
    scf.yield %ne2, %n0, %m0, %n1, %m1, %n2, %m2 : index, index, index, index, index, index, index
  }
  return %r#0, %r#1, %r#2, %r#3, %r#4, %r#5, %r#6 : index, index, index, index, index, index, index
}

// whether a query key (parameter rows of pm) is word w
func.func private @fr_haskey(%os: !s, %pm: !pm, %np: index, %w: index) -> i1 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %false = arith.constant false
  %r = scf.for %e = %z to %np step %one iter_args(%acc = %false) -> (i1) {
    %k:2 = func.call @fr_pkey(%pm, %e) : (!pm, index) -> (index, index)
    %is = func.call @fr_is(%os, %k#0, %k#1, %w) : (!s, index, index, index) -> i1
    %o = arith.ori %acc, %is : i1
    scf.yield %o : i1
  }
  return %r : i1
}

// whether every query key is one github.cc's inputFromURL takes (rev, ref, host, narHash) or `dir` (fromParsedURL's)
func.func private @fr_ghkeys(%os: !s, %pm: !pm, %np: index) -> i1 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %w20 = arith.constant 20 : index
  %w23 = arith.constant 23 : index
  %whost = arith.constant 64 : index
  %true = arith.constant true
  %r = scf.for %e = %z to %np step %one iter_args(%acc = %true) -> (i1) {
    %k:2 = func.call @fr_pkey(%pm, %e) : (!pm, index) -> (index, index)
    %a = func.call @fr_in(%os, %k#0, %k#1, %w20, %w23) : (!s, index, index, index, index) -> i1
    %b = func.call @fr_is(%os, %k#0, %k#1, %whost) : (!s, index, index, index) -> i1
    %ok = arith.ori %a, %b : i1
    %o = arith.andi %acc, %ok : i1
    scf.yield %o : i1
  }
  return %r : i1
}

// the parameter rows whose key is word w moved to the front, in order; returns how many
func.func private @fr_only(%os: !s, %pm: !pm, %np: index, %w: index) -> index {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %four = arith.constant 4 : index
  %r = scf.for %e = %z to %np step %one iter_args(%j = %z) -> (index) {
    %k:2 = func.call @fr_pkey(%pm, %e) : (!pm, index) -> (index, index)
    %is = func.call @fr_is(%os, %k#0, %k#1, %w) : (!s, index, index, index) -> i1
    %j2 = scf.if %is -> (index) {
      %src = arith.muli %e, %four : index
      %dst = arith.muli %j, %four : index
      scf.for %q = %z to %four step %one {
        %si = arith.addi %src, %q : index
        %di = arith.addi %dst, %q : index
        %v = memref.load %pm[%si] : !pm
        memref.store %v, %pm[%di] : !pm
      }
      %jn = arith.addi %j, %one : index
      scf.yield %jn : index
    } else {
      scf.yield %j : index
    }
    scf.yield %j2 : index
  }
  return %r : index
}

// a message written at the start of out: word a, the l1 bytes of xs at s1 (percent-decoded when dec), word b, the l2
// bytes at s2, word c (63 is the empty word).  Its length goes to recs[0]; the result is -1, which the bridge throws.
func.func private @fr_err(%xs: !s, %om: !m, %recs: !m64, %a: index, %s1: index, %l1: index, %dec: i1, %b: index, %s2: index, %l2: index, %c: index) -> i64 {
  %z = arith.constant 0 : index
  %m1 = arith.constant -1 : i64
  %w1 = func.call @fr_putw(%a, %om, %z) : (index, !m, index) -> index
  %e1 = arith.addi %s1, %l1 : index
  %w2 = scf.if %dec -> (index) {
    %d = func.call @fr_decode(%xs, %s1, %e1, %om, %w1) : (!s, index, index, !m, index) -> index
    scf.yield %d : index
  } else {
    %d = func.call @fr_copy(%xs, %s1, %l1, %om, %w1) : (!s, index, index, !m, index) -> index
    scf.yield %d : index
  }
  %w3 = func.call @fr_putw(%b, %om, %w2) : (index, !m, index) -> index
  %w4 = func.call @fr_copy(%xs, %s2, %l2, %om, %w3) : (!s, index, index, !m, index) -> index
  %w5 = func.call @fr_putw(%c, %om, %w4) : (index, !m, index) -> index
  %len = arith.index_cast %w5 : index to i64
  memref.store %len, %recs[%z] : !m64
  return %m1 : i64
}

// indirect: a flake id with an optional ref and / or rev, from the path's non-empty segments as Nix's indirect input
// reads them: 1 the id, 2 a rev (40 hex digits) or a legal ref name, 3 a ref and a rev, else "GitHub URL ... is
// invalid"; then the id must be [a-zA-Z][a-zA-Z0-9_-]*.  A failure is Nix's BadURL: its message for a bare reference
// (parseFlakeIdRef lets it through), -2 for a `flake:` URL (parseURLFlakeRef catches it: the reference is then a path
// that is not absolute).  A URL's query keeps `dir` alone (the indirect input ignores the rest).
func.func private @fr_ind(%xs: !s, %os: !s, %om: !m, %recs: !m64, %pm: !pm, %np: index, %at: index, %rs: index, %re: index, %url: i1) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %three = arith.constant 3 : index
  %wtype = arith.constant 15 : index
  %wind = arith.constant 14 : index
  %wid = arith.constant 19 : index
  %wrev = arith.constant 20 : index
  %wref = arith.constant 21 : index
  %wdir = arith.constant 22 : index
  %w53 = arith.constant 53 : index
  %w54 = arith.constant 54 : index
  %w55 = arith.constant 55 : index
  %w56 = arith.constant 56 : index
  %w57 = arith.constant 57 : index
  %w58 = arith.constant 58 : index
  %w59 = arith.constant 59 : index
  %w63 = arith.constant 63 : index
  %c1 = arith.constant 1 : i8
  %c2 = arith.constant 2 : i8
  %z64 = arith.constant 0 : i64
  %m2 = arith.constant -2 : i64
  %false = arith.constant false
  %true = arith.constant true
  %sg:7 = func.call @fr_segs(%xs, %rs, %re) : (!s, index, index) -> (index, index, index, index, index, index, index)
  %bl = arith.subi %re, %rs : index
  %e0 = arith.addi %sg#1, %sg#2 : index
  %e1 = arith.addi %sg#3, %sg#4 : index
  %e2 = arith.addi %sg#5, %sg#6 : index
  %is2 = arith.cmpi eq, %sg#0, %two : index
  %is3 = arith.cmpi eq, %sg#0, %three : index
  %many = arith.cmpi ugt, %sg#0, %three : index
  %none = arith.cmpi eq, %sg#0, %z : index
  %badn = arith.ori %many, %none : i1
  %hex1 = func.call @fr_hexrev(%xs, %sg#3, %sg#4) : (!s, index, index) -> i1
  %leg1 = func.call @fr_legal(%xs, %sg#3, %sg#4) : (!s, index, index) -> i1
  %hex2 = func.call @fr_hexrev(%xs, %sg#5, %sg#6) : (!s, index, index) -> i1
  %nl1 = arith.xori %leg1, %true : i1
  %nh1 = arith.xori %hex1, %true : i1
  %nh2 = arith.xori %hex2, %true : i1
  %b2a = arith.andi %is2, %nh1 : i1
  %bad2 = arith.andi %b2a, %nl1 : i1
  %bad3 = arith.andi %is3, %nl1 : i1
  %b4a = arith.andi %is3, %leg1 : i1
  %bad4 = arith.andi %b4a, %nh2 : i1
  %has0 = arith.xori %none, %true : i1
  %idok = scf.if %has0 -> (i1) {
    %lead = func.call @fr_has(%xs, %sg#1, %c1) : (!s, index, i8) -> i1
    %s1 = arith.addi %sg#1, %one : index
    %sp = func.call @fr_span(%xs, %s1, %e0, %c2) : (!s, index, index, i8) -> index
    %all = arith.cmpi eq, %sp, %e0 : index
    %ok = arith.andi %lead, %all : i1
    scf.yield %ok : i1
  } else {
    scf.yield %false : i1
  }
  %badid = arith.xori %idok, %true : i1
  %f1 = arith.ori %badn, %bad2 : i1
  %f2 = arith.ori %f1, %bad3 : i1
  %f3 = arith.ori %f2, %bad4 : i1
  %fail = arith.ori %f3, %badid : i1
  %asurl = arith.andi %fail, %url : i1
  %r = scf.if %asurl -> (i64) {
    scf.yield %m2 : i64
  } else {
    %r1 = scf.if %badn -> (i64) {
      %x = func.call @fr_err(%xs, %om, %recs, %w58, %rs, %bl, %false, %w59, %z, %z, %w63) : (!s, !m, !m64, index, index, index, i1, index, index, index, index) -> i64
      scf.yield %x : i64
    } else {
      %bs = arith.ori %bad2, %bad3 : i1
      %r2 = scf.if %bs -> (i64) {
        %wc = arith.select %bad2, %w57, %w56 : index
        %x = func.call @fr_err(%xs, %om, %recs, %w53, %rs, %bl, %false, %w54, %sg#3, %sg#4, %wc) : (!s, !m, !m64, index, index, index, i1, index, index, index, index) -> i64
        scf.yield %x : i64
      } else {
        %r3 = scf.if %bad4 -> (i64) {
          %x = func.call @fr_err(%xs, %om, %recs, %w53, %rs, %bl, %false, %w54, %sg#5, %sg#6, %w55) : (!s, !m, !m64, index, index, index, i1, index, index, index, index) -> i64
          scf.yield %x : i64
        } else {
          %r4 = scf.if %badid -> (i64) {
            scf.yield %m2 : i64
          } else {
            %a1 = func.call @fr_putw(%wtype, %om, %at) : (index, !m, index) -> index
            %a2 = func.call @fr_putw(%wind, %om, %a1) : (index, !m, index) -> index
            %n1 = arith.subi %a1, %at : index
            %v1 = arith.subi %a2, %a1 : index
            %k1 = func.call @fr_rec(%recs, %z, %at, %n1, %a1, %v1, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
            %a3 = func.call @fr_putw(%wid, %om, %a2) : (index, !m, index) -> index
            %a4 = func.call @fr_decode(%xs, %sg#1, %e0, %om, %a3) : (!s, index, index, !m, index) -> index
            %n2 = arith.subi %a3, %a2 : index
            %v2 = arith.subi %a4, %a3 : index
            %k2 = func.call @fr_rec(%recs, %k1, %a2, %n2, %a3, %v2, %z64, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
            %npd = scf.if %url -> (index) {
              %q = func.call @fr_only(%os, %pm, %np, %wdir) : (!s, !pm, index, index) -> index
              scf.yield %q : index
            } else {
              scf.yield %z : index
            }
            %has1 = arith.cmpi uge, %sg#0, %two : index
            %o1:2 = scf.if %has1 -> (index, index) {
              %a5 = func.call @fr_decode(%xs, %sg#3, %e1, %om, %a4) : (!s, index, index, !m, index) -> index
              %k1rev = arith.andi %is2, %hex1 : i1
              %kid = arith.select %k1rev, %wrev, %wref : index
              %a6 = func.call @fr_putw(%kid, %om, %a5) : (index, !m, index) -> index
              %kl = arith.subi %a6, %a5 : index
              %vl = arith.subi %a5, %a4 : index
              %np2 = func.call @fr_padd(%pm, %npd, %a5, %kl, %a4, %vl) : (!pm, index, index, index, index, index) -> index
              scf.yield %np2, %a6 : index, index
            } else {
              scf.yield %npd, %a4 : index, index
            }
            %o2:2 = scf.if %is3 -> (index, index) {
              %a7 = func.call @fr_decode(%xs, %sg#5, %e2, %om, %o1#1) : (!s, index, index, !m, index) -> index
              %a8 = func.call @fr_putw(%wrev, %om, %a7) : (index, !m, index) -> index
              %kl = arith.subi %a8, %a7 : index
              %vl = arith.subi %a7, %o1#1 : index
              %np3 = func.call @fr_padd(%pm, %o1#0, %a7, %kl, %o1#1, %vl) : (!pm, index, index, index, index, index) -> index
              scf.yield %np3, %a8 : index, index
            } else {
              scf.yield %o1#0, %o1#1 : index, index
            }
            %fin:2 = func.call @fr_params(%os, %om, %recs, %pm, %o2#0, %k2, %o2#1, %false) : (!s, !m, !m64, !pm, index, index, index, i1) -> (index, index)
            %k64 = arith.index_cast %fin#0 : index to i64
            scf.yield %k64 : i64
          }
          scf.yield %r4 : i64
        }
        scf.yield %r3 : i64
      }
      scf.yield %r2 : i64
    }
    scf.yield %r1 : i64
  }
  return %r : i64
}

// parseFlakeRef as Nix's parseFlakeRefWithFragment with no base directory: the reference splits at its first '#' (the
// fragment) and the first '?' before it (the query).  A bare flake id form (fr_idform) is an indirect input; else a
// scheme ([a-zA-Z][a-zA-Z0-9+.-]* ':') chooses the input (github, gitlab, sourcehut, path, git+ / hg+ / tarball+ /
// file+, http / https / file, flake; any other is "input '...' is unsupported"); else an absolute path is a path
// input.  A URL whose input refuses it (Nix's BadURL, -2 here) and anything else end as "flake reference '...' is not
// an absolute path"; a fragment left after a reference that parsed is "unexpected fragment".
func.func private @fr_parse(%p: !llvm.ptr, %n: i64, %out: !llvm.ptr, %cap: i64, %recs: !llvm.ptr) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %four = arith.constant 4 : index
  %qc = arith.constant 63 : i8
  %hc = arith.constant 35 : i8
  %cc = arith.constant 58 : i8
  %slashc = arith.constant 47 : i8
  %c1 = arith.constant 1 : i8
  %c32 = arith.constant 32 : i8
  %w0 = arith.constant 0 : index
  %w2 = arith.constant 2 : index
  %w3 = arith.constant 3 : index
  %w4 = arith.constant 4 : index
  %w8 = arith.constant 8 : index
  %w10 = arith.constant 10 : index
  %w11 = arith.constant 11 : index
  %w49 = arith.constant 49 : index
  %w50 = arith.constant 50 : index
  %w51 = arith.constant 51 : index
  %w52 = arith.constant 52 : index
  %w60 = arith.constant 60 : index
  %w61 = arith.constant 61 : index
  %w62 = arith.constant 62 : index
  %w63 = arith.constant 63 : index
  %false = arith.constant false
  %true = arith.constant true
  %eight64 = arith.constant 8 : i64
  %six64 = arith.constant 6 : i64
  %z64 = arith.constant 0 : i64
  %m2 = arith.constant -2 : i64
  %xd = func.call @fr_desc(%p, %n) : (!llvm.ptr, i64) -> !d
  %xm = builtin.unrealized_conversion_cast %xd : !d to !m
  %xs = builtin.unrealized_conversion_cast %xm : !m to !s
  %od = func.call @fr_desc(%out, %cap) : (!llvm.ptr, i64) -> !d
  %om = builtin.unrealized_conversion_cast %od : !d to !m
  %os = builtin.unrealized_conversion_cast %om : !m to !s
  %nr0 = arith.addi %n, %eight64 : i64
  %nr = arith.muli %nr0, %six64 : i64
  %rd = func.call @fr_desc(%recs, %nr) : (!llvm.ptr, i64) -> !d
  %rm = builtin.unrealized_conversion_cast %rd : !d to !m64
  %ni = arith.index_cast %n : i64 to index
  %hi = func.call @fr_find(%xs, %z, %ni, %hc) : (!s, index, index, i8) -> index
  %qi = func.call @fr_find(%xs, %z, %hi, %qc) : (!s, index, index, i8) -> index
  %hasq = arith.cmpi ult, %qi, %hi : index
  %qi1 = arith.addi %qi, %one : index
  %qs = arith.select %hasq, %qi1, %hi : index
  %si = arith.addi %qi, %z : index
  %ql = arith.subi %hi, %qs : index
  %ql2 = arith.addi %ql, %two : index
  %pms = arith.muli %ql2, %four : index
  %pm = memref.alloc(%pms) : !pm
  %q:2 = func.call @fr_query(%xs, %qs, %hi, %om, %pm, %z) : (!s, index, index, !m, !pm, index) -> (index, index)
  // a query Nix's lenient parseURL refuses (fr_qvalid): the URL step fails, and the path step every refused reference
  // ends in decodes the query first (decodeQuery: boost's "leftover")
  %w81 = arith.constant 81 : index
  %w82 = arith.constant 82 : index
  %qgood = func.call @fr_qvalid(%xs, %qs, %hi) : (!s, index, index) -> i1
  %qbad0 = arith.xori %qgood, %true : i1
  %qbad = arith.andi %hasq, %qbad0 : i1
  %idm = func.call @fr_idform(%xs, %hi, %ni) : (!s, index, index) -> i1
  // then the fragment, which the path step decodes before anything else (percentDecode: boost's words)
  %fs0 = arith.addi %hi, %one : index
  %hasf0 = arith.cmpi ult, %hi, %ni : index
  %fl0 = arith.subi %ni, %fs0 : index
  %fbad = scf.if %hasf0 -> (i64) {
    %x = func.call @fr_pctbad(%xs, %fs0, %ni) : (!s, index, index) -> i64
    scf.yield %x : i64
  } else {
    scf.yield %z64 : i64
  }
  %isfb = arith.cmpi ne, %fbad, %z64 : i64
  %one64f = arith.constant 1 : i64
  %w83 = arith.constant 83 : index
  %w84 = arith.constant 84 : index
  %w85 = arith.constant 85 : index
  %fhex = arith.cmpi eq, %fbad, %one64f : i64
  %wfb = arith.select %fhex, %w84, %w85 : index
  %r = scf.if %qbad -> (i64) {
    %x = func.call @fr_err(%xs, %om, %rm, %w81, %qs, %ql, %false, %w82, %z, %z, %w63) : (!s, !m, !m64, index, index, index, i1, index, index, index, index) -> i64
    scf.yield %x : i64
  } else {
  %rf = scf.if %isfb -> (i64) {
    %x = func.call @fr_err(%xs, %om, %rm, %w83, %fs0, %fl0, %false, %wfb, %z, %z, %w63) : (!s, !m, !m64, index, index, index, i1, index, index, index, index) -> i64
    scf.yield %x : i64
  } else {
  %r0 = scf.if %idm -> (i64) {
    %x = func.call @fr_ind(%xs, %os, %om, %rm, %pm, %z, %q#1, %z, %hi, %false) : (!s, !s, !m, !m64, !pm, index, index, index, index, i1) -> i64
    scf.yield %x : i64
  } else {
    // a scheme: a letter, then [a-zA-Z0-9+.-], then ':'
    %some = arith.cmpi ugt, %si, %z : index
    %colon = scf.if %some -> (index) {
      %lead = func.call @fr_has(%xs, %z, %c1) : (!s, index, i8) -> i1
      %e = func.call @fr_span(%xs, %one, %si, %c32) : (!s, index, index, i8) -> index
      %in = arith.cmpi ult, %e, %si : index
      %isc = scf.if %in -> (i1) {
        %c = trikeshed.at %xs[%e] : !s, index -> i8
        %ok = arith.cmpi eq, %c, %cc : i8
        scf.yield %ok : i1
      } else {
        scf.yield %false : i1
      }
      %valid = arith.andi %lead, %isc : i1
      %cl = arith.select %valid, %e, %z : index
      scf.yield %cl : index
    } else {
      scf.yield %z : index
    }
    %schemed = arith.cmpi ugt, %colon, %z : index
    %slen = arith.addi %colon, %z : index
    %r1 = scf.if %schemed -> (i64) {
      %gh = func.call @fr_in(%xs, %z, %slen, %w0, %w2) : (!s, index, index, index, index) -> i1
      %r2 = scf.if %gh -> (i64) {
        %keys = func.call @fr_ghkeys(%os, %pm, %q#0) : (!s, !pm, index) -> i1
        %r3 = scf.if %keys -> (i64) {
          %x = func.call @fr_gh(%xs, %os, %om, %rm, %pm, %q#0, %q#1, %si, %colon, %slen) : (!s, !s, !m, !m64, !pm, index, index, index, index, index) -> i64
          scf.yield %x : i64
        } else {
          scf.yield %m2 : i64
        }
        scf.yield %r3 : i64
      } else {
        %ispath = func.call @fr_is(%xs, %z, %slen, %w3) : (!s, index, index, index) -> i1
        %r4 = scf.if %ispath -> (i64) {
          %x = func.call @fr_path(%xs, %os, %om, %rm, %pm, %q#0, %q#1, %si, %colon, %slen) : (!s, !s, !m, !m64, !pm, index, index, index, index, index) -> i64
          scf.yield %x : i64
        } else {
          %c3 = scf.for %id = %w4 to %w8 step %one iter_args(%acc = %false) -> (i1) {
            %e = func.call @fr_prefix(%xs, %z, %slen, %id) : (!s, index, index, index) -> i1
            %a = arith.ori %acc, %e : i1
            scf.yield %a : i1
          }
          %r5 = scf.if %c3 -> (i64) {
            %x = func.call @fr_git(%xs, %os, %om, %rm, %pm, %q#0, %q#1, %si, %slen) : (!s, !s, !m, !m64, !pm, index, index, index, index) -> i64
            scf.yield %x : i64
          } else {
            %c4 = func.call @fr_in(%xs, %z, %slen, %w8, %w10) : (!s, index, index, index, index) -> i1
            %r6 = scf.if %c4 -> (i64) {
              %x = func.call @fr_http(%xs, %os, %om, %rm, %pm, %q#0, %q#1, %si) : (!s, !s, !m, !m64, !pm, index, index, index) -> i64
              scf.yield %x : i64
            } else {
              %fl = func.call @fr_is(%xs, %z, %slen, %w11) : (!s, index, index, index) -> i1
              %r7 = scf.if %fl -> (i64) {
                %rs = arith.addi %colon, %one : index
                %x = func.call @fr_ind(%xs, %os, %om, %rm, %pm, %q#0, %q#1, %rs, %si, %true) : (!s, !s, !m, !m64, !pm, index, index, index, index, i1) -> i64
                scf.yield %x : i64
              } else {
                %x = func.call @fr_err(%xs, %om, %rm, %w60, %z, %ni, %false, %w61, %z, %z, %w63) : (!s, !m, !m64, index, index, index, i1, index, index, index, index) -> i64
                scf.yield %x : i64
              }
              scf.yield %r7 : i64
            }
            scf.yield %r6 : i64
          }
          scf.yield %r5 : i64
        }
        scf.yield %r4 : i64
      }
      scf.yield %r2 : i64
    } else {
      // no scheme: an absolute path, or not a reference
      %abs = scf.if %some -> (i1) {
        %c = trikeshed.at %xs[%z] : !s, index -> i8
        %ok = arith.cmpi eq, %c, %slashc : i8
        scf.yield %ok : i1
      } else {
        scf.yield %false : i1
      }
      %r8 = scf.if %abs -> (i64) {
        %x = func.call @fr_path(%xs, %os, %om, %rm, %pm, %q#0, %q#1, %si, %z, %z) : (!s, !s, !m, !m64, !pm, index, index, index, index, index) -> i64
        scf.yield %x : i64
      } else {
        scf.yield %m2 : i64
      }
      scf.yield %r8 : i64
    }
    scf.yield %r1 : i64
  }
  scf.yield %r0 : i64
  }
  scf.yield %rf : i64
  }
  // a BadURL is the path's error; a fragment after a reference that parsed is refused (parseFlakeRef)
  %isbad = arith.cmpi eq, %r, %m2 : i64
  %fs = arith.addi %hi, %one : index
  %hasf = arith.cmpi ult, %fs, %ni : index
  %good = arith.cmpi sge, %r, %z64 : i64
  %frag = arith.andi %good, %hasf : i1
  %r9 = scf.if %isbad -> (i64) {
    %x = func.call @fr_err(%xs, %om, %rm, %w49, %z, %ni, %false, %w50, %z, %z, %w63) : (!s, !m, !m64, index, index, index, i1, index, index, index, index) -> i64
    scf.yield %x : i64
  } else {
    %r10 = scf.if %frag -> (i64) {
      %fl = arith.subi %ni, %fs : index
      %x = func.call @fr_err(%xs, %om, %rm, %w51, %fs, %fl, %true, %w52, %z, %ni, %w62) : (!s, !m, !m64, index, index, index, i1, index, index, index, index) -> i64
      scf.yield %x : i64
    } else {
      scf.yield %r : i64
    }
    scf.yield %r10 : i64
  }
  // Nix's decodeQuery warns of each query part without '=' (it skips it): after a reference that parsed, records of
  // kind 3 whose name is the part's window in the reference, which the bridge warns of
  %ok9 = arith.cmpi sge, %r9, %z64 : i64
  %warn = arith.andi %ok9, %hasq : i1
  %r11 = scf.if %warn -> (i64) {
    %amp = arith.constant 38 : i8
    %eqc = arith.constant 61 : i8
    %k3 = arith.constant 3 : i64
    %qv = trikeshed.slice %xs[%qs, %ql] : !s -> !s
    %ps = trikeshed.parts %qv, %amp : !s, i8 -> !sp
    %cnt = trikeshed.size %ps : !sp
    %k0 = arith.index_cast %r9 : i64 to index
    %kn = scf.for %j = %z to %cnt step %one iter_args(%k = %k0) -> (index) {
      %pc = trikeshed.at %ps[%j] : !sp, index -> !tp
      %st = trikeshed.first %pc : !tp -> i32
      %ln = trikeshed.second %pc : !tp -> i32
      %sti = arith.index_cast %st : i32 to index
      %lni = arith.index_cast %ln : i32 to index
      %ps0 = arith.addi %qs, %sti : index
      %pe = arith.addi %ps0, %lni : index
      %eq = func.call @fr_find(%xs, %ps0, %pe, %eqc) : (!s, index, index, i8) -> index
      %noeq = arith.cmpi eq, %eq, %pe : index
      %some = arith.cmpi ugt, %lni, %z : index
      %dub = arith.andi %noeq, %some : i1
      %k2 = scf.if %dub -> (index) {
        %kk = func.call @fr_rec(%rm, %k, %ps0, %lni, %z, %z, %k3, %z64) : (!m64, index, index, index, index, index, i64, i64) -> index
        scf.yield %kk : index
      } else {
        scf.yield %k : index
      }
      scf.yield %k2 : index
    }
    %kn64 = arith.index_cast %kn : index to i64
    scf.yield %kn64 : i64
  } else {
    scf.yield %r9 : i64
  }
  return %r11 : i64
}

// parseFlakeRef's whole text algebra.  The n bytes at p become records (6 i64 each at recs, room for n + 8) naming
// bytes written to out (cap bytes): returns the record count; -1 when Nix refuses the reference, its message then at
// the start of out and its length in recs[0]; or -(need) - 2 when out must hold `need` bytes (the bridge retries).
func.func @nixev_ts_flake_parse(%p: !llvm.ptr, %n: i64, %out: !llvm.ptr, %cap: i64, %recs: !llvm.ptr) -> i64 {
  %z64 = arith.constant 0 : i64
  %two64 = arith.constant 2 : i64
  %four64 = arith.constant 4 : i64
  %c128 = arith.constant 128 : i64
  %n4 = arith.muli %n, %four64 : i64
  %need = arith.addi %n4, %c128 : i64
  %short = arith.cmpi slt, %cap, %need : i64
  %r = scf.if %short -> (i64) {
    %neg = arith.subi %z64, %need : i64
    %st = arith.subi %neg, %two64 : i64
    scf.yield %st : i64
  } else {
    %x = func.call @fr_parse(%p, %n, %out, %cap, %recs) : (!llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr) -> i64
    scf.yield %x : i64
  }
  return %r : i64
}

// Input::fromAttrs' and the scheme's checks before a reference is written (flakeRefToString), in Nix's order: the first
// attribute (in key order) the scheme's allowedAttrs lacks, a required attribute missing (github-like owner then repo,
// path path, git/hg/tarball/file url, indirect id), an indirect id that is no flake id, and toURL's narHash parse for
// github-like and tarball/file (an SRI hash: "algo-..."). fr_aw / fr_am: each attribute word and the schemes allowing it
// as bits (1 github-like, 2 path, 4 git, 8 hg, 16 tarball/file, 32 indirect); type and dir are always allowed (dir is
// FlakeRef::fromAttrs' own).

// whether entry e's key is an attribute the scheme bit allows
func.func private @fr_allowed(%em: !m64, %e: index, %bit: i8) -> i1 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %rows = arith.constant 26 : index
  %z8 = arith.constant 0 : i8
  %wtype = arith.constant 15 : index
  %wdir = arith.constant 22 : index
  %ag = memref.get_global @fr_aw : memref<26xi32>
  %aw = trikeshed.text %ag : memref<26xi32> -> !s32
  %mg = memref.get_global @fr_am : memref<26xi8>
  %am = trikeshed.text %mg : memref<26xi8> -> !s
  %t = func.call @fr_ekeyis(%em, %e, %wtype) : (!m64, index, index) -> i1
  %d = func.call @fr_ekeyis(%em, %e, %wdir) : (!m64, index, index) -> i1
  %base = arith.ori %t, %d : i1
  %r = scf.for %j = %z to %rows step %one iter_args(%acc = %base) -> (i1) {
    %w32 = trikeshed.at %aw[%j] : !s32, index -> i32
    %w = arith.index_cast %w32 : i32 to index
    %m = trikeshed.at %am[%j] : !s, index -> i8
    %is = func.call @fr_ekeyis(%em, %e, %w) : (!m64, index, index) -> i1
    %b = arith.andi %m, %bit : i8
    %ok = arith.cmpi ne, %b, %z8 : i8
    %both = arith.andi %is, %ok : i1
    %o = arith.ori %acc, %both : i1
    scf.yield %o : i1
  }
  return %r : i1
}

// a message at `into`: word a, the xl bytes at xp, word b, the yl bytes at yp, word c (63 is the empty word); returns
// -(its length) - 3, which the bridge throws
func.func private @fr_msg(%into: !llvm.ptr, %cap: i64, %a: index, %xp: i64, %xl: i64, %b: index, %yp: i64, %yl: i64, %c: index) -> i64 {
  %z64 = arith.constant 0 : i64
  %m3 = arith.constant -3 : i64
  %bg = memref.get_global @fr_blob : memref<787xi8>
  %blob = trikeshed.text %bg : memref<787xi8> -> !s
  %wa:2 = func.call @fr_word(%a) : (index) -> (index, index)
  %wb:2 = func.call @fr_word(%b) : (index) -> (index, index)
  %wc:2 = func.call @fr_word(%c) : (index) -> (index, index)
  %pa = trikeshed.slice %blob[%wa#0, %wa#1] : !s -> !s
  %pb = trikeshed.slice %blob[%wb#0, %wb#1] : !s -> !s
  %pc = trikeshed.slice %blob[%wc#0, %wc#1] : !s -> !s
  %xa = llvm.inttoptr %xp : i64 to !llvm.ptr
  %xd = func.call @fr_desc(%xa, %xl) : (!llvm.ptr, i64) -> !d
  %xm = builtin.unrealized_conversion_cast %xd : !d to !m
  %xs = builtin.unrealized_conversion_cast %xm : !m to !s
  %ya = llvm.inttoptr %yp : i64 to !llvm.ptr
  %yd = func.call @fr_desc(%ya, %yl) : (!llvm.ptr, i64) -> !d
  %ym = builtin.unrealized_conversion_cast %yd : !d to !m
  %ys = builtin.unrealized_conversion_cast %ym : !m to !s
  %all = trikeshed.combine %pa, %xs, %pb, %ys, %pc : !s, !s, !s, !s, !s -> !s
  %od = func.call @fr_desc(%into, %cap) : (!llvm.ptr, i64) -> !d
  %om = builtin.unrealized_conversion_cast %od : !d to !m
  %end = trikeshed.drain %all, %om : !s, !m -> index
  %e64 = arith.index_cast %end : index to i64
  %neg = arith.subi %z64, %e64 : i64
  %r = arith.addi %neg, %m3 : i64
  return %r : i64
}

// 0 when the reference passes the checks, else fr_msg's -(L) - 3 with Nix's words at `into`
func.func private @fr_check(%em: !m64, %vw: !pm, %n: index, %into: !llvm.ptr, %cap: i64, %tp: i64, %tl: i64, %cls: i64, %bit: i8) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %z64 = arith.constant 0 : i64
  %one64 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %c4 = arith.constant 4 : i64
  %z32 = arith.constant 0 : i32
  %b1 = arith.constant 1 : i8
  %b2 = arith.constant 2 : i8
  %b16 = arith.constant 16 : i8
  %dash = arith.constant 45 : i8
  %false = arith.constant false
  %true = arith.constant true
  %wpath = arith.constant 3 : index
  %wowner = arith.constant 16 : index
  %wrepo = arith.constant 17 : index
  %wurl = arith.constant 18 : index
  %wid = arith.constant 19 : index
  %wnar = arith.constant 23 : index
  %wq = arith.constant 62 : index
  %wnone = arith.constant 63 : index
  %wia = arith.constant 75 : index
  %wmiss = arith.constant 76 : index
  %wnsup = arith.constant 77 : index
  %wnid = arith.constant 78 : index
  %whash = arith.constant 79 : index
  %wsri = arith.constant 80 : index
  %dflt = llvm.ptrtoint %into : !llvm.ptr to i64
  // the first attribute, in key order, the scheme does not allow
  %best = scf.for %e = %z to %n step %one iter_args(%bst = %n) -> (index) {
    %ok = func.call @fr_allowed(%em, %e, %bit) : (!m64, index, i8) -> i1
    %r = scf.if %ok -> (index) {
      scf.yield %bst : index
    } else {
      %none = arith.cmpi eq, %bst, %n : index
      %r2 = scf.if %none -> (index) {
        scf.yield %e : index
      } else {
        %ka:2 = func.call @fr_ekey(%em, %e) : (!m64, index) -> (i64, i64)
        %kb:2 = func.call @fr_ekey(%em, %bst) : (!m64, index) -> (i64, i64)
        %pa = llvm.inttoptr %ka#0 : i64 to !llvm.ptr
        %pb = llvm.inttoptr %kb#0 : i64 to !llvm.ptr
        %da = func.call @fr_desc(%pa, %ka#1) : (!llvm.ptr, i64) -> !d
        %db = func.call @fr_desc(%pb, %kb#1) : (!llvm.ptr, i64) -> !d
        %ma = builtin.unrealized_conversion_cast %da : !d to !m
        %mb = builtin.unrealized_conversion_cast %db : !d to !m
        %xa = builtin.unrealized_conversion_cast %ma : !m to !s
        %xb = builtin.unrealized_conversion_cast %mb : !m to !s
        %c = trikeshed.compare %xa, %xb unsigned : !s, !s
        %lt = arith.cmpi slt, %c, %z32 : i32
        %s = arith.select %lt, %e, %bst : index
        scf.yield %s : index
      }
      scf.yield %r2 : index
    }
    scf.yield %r : index
  }
  %bad1 = arith.cmpi ult, %best, %n : index
  %r = scf.if %bad1 -> (i64) {
    %k:2 = func.call @fr_ekey(%em, %best) : (!m64, index) -> (i64, i64)
    %x = func.call @fr_msg(%into, %cap, %wia, %k#0, %k#1, %wnsup, %tp, %tl, %wq) : (!llvm.ptr, i64, index, i64, i64, index, i64, i64, index) -> i64
    scf.yield %x : i64
  } else {
    %is1 = arith.cmpi eq, %cls, %one64 : i64
    %is2 = arith.cmpi eq, %cls, %c2 : i64
    %is4 = arith.cmpi eq, %cls, %c4 : i64
    %ow = func.call @fr_ekeyfind(%em, %n, %wowner) : (!m64, index, index) -> index
    %hasow = arith.cmpi ult, %ow, %n : index
    %w1 = arith.select %hasow, %wrepo, %wowner : index
    %wa = arith.select %is4, %wid, %wurl : index
    %wb = arith.select %is2, %wpath, %wa : index
    %need = arith.select %is1, %w1, %wb : index
    %f = func.call @fr_ekeyfind(%em, %n, %need) : (!m64, index, index) -> index
    %missing = arith.cmpi eq, %f, %n : index
    %r2 = scf.if %missing -> (i64) {
      %np:2 = func.call @fr_wptr(%need) : (index) -> (i64, i64)
      %x = func.call @fr_msg(%into, %cap, %wia, %np#0, %np#1, %wmiss, %z64, %z64, %wnone) : (!llvm.ptr, i64, index, i64, i64, index, i64, i64, index) -> i64
      scf.yield %x : i64
    } else {
      // an indirect id: [a-zA-Z][a-zA-Z0-9_-]* (fr_cls bits 1 and 2)
      %iv:2 = func.call @fr_take(%em, %vw, %n, %wid, %dflt) : (!m64, !pm, index, index, i64) -> (i64, i64)
      %ia = llvm.inttoptr %iv#0 : i64 to !llvm.ptr
      %idd = func.call @fr_desc(%ia, %iv#1) : (!llvm.ptr, i64) -> !d
      %idm = builtin.unrealized_conversion_cast %idd : !d to !m
      %ids = builtin.unrealized_conversion_cast %idm : !m to !s
      %il = arith.index_cast %iv#1 : i64 to index
      %has1 = arith.cmpi ugt, %il, %z : index
      %idok = scf.if %has1 -> (i1) {
        %lead = func.call @fr_has(%ids, %z, %b1) : (!s, index, i8) -> i1
        %sp = func.call @fr_span(%ids, %one, %il, %b2) : (!s, index, index, i8) -> index
        %all = arith.cmpi eq, %sp, %il : index
        %ok = arith.andi %lead, %all : i1
        scf.yield %ok : i1
      } else {
        scf.yield %false : i1
      }
      %idbad0 = arith.xori %idok, %true : i1
      %idbad = arith.andi %is4, %idbad0 : i1
      %r3 = scf.if %idbad -> (i64) {
        %x = func.call @fr_msg(%into, %cap, %wq, %iv#0, %iv#1, %wnid, %z64, %z64, %wnone) : (!llvm.ptr, i64, index, i64, i64, index, i64, i64, index) -> i64
        scf.yield %x : i64
      } else {
        // toURL's narHash for github-like and tarball/file: an SRI hash has its algorithm before a '-'
        %nv:2 = func.call @fr_take(%em, %vw, %n, %wnar, %dflt) : (!m64, !pm, index, index, i64) -> (i64, i64)
        %na = llvm.inttoptr %nv#0 : i64 to !llvm.ptr
        %nd = func.call @fr_desc(%na, %nv#1) : (!llvm.ptr, i64) -> !d
        %nm = builtin.unrealized_conversion_cast %nd : !d to !m
        %ns = builtin.unrealized_conversion_cast %nm : !m to !s
        %nl = arith.index_cast %nv#1 : i64 to index
        %dp = func.call @fr_find(%ns, %z, %nl, %dash) : (!s, index, index, i8) -> index
        %nodash = arith.cmpi eq, %dp, %nl : index
        %nonempty = arith.cmpi ugt, %nl, %z : index
        %bb = arith.andi %bit, %b16 : i8
        %isB = arith.cmpi ne, %bb, %b16 : i8
        %isB2 = arith.xori %isB, %true : i1
        %gb = arith.ori %is1, %isB2 : i1
        %t1 = arith.andi %gb, %nonempty : i1
        %sribad = arith.andi %t1, %nodash : i1
        %r4 = scf.if %sribad -> (i64) {
          %x = func.call @fr_msg(%into, %cap, %whash, %nv#0, %nv#1, %wsri, %z64, %z64, %wnone) : (!llvm.ptr, i64, index, i64, i64, index, i64, i64, index) -> i64
          scf.yield %x : i64
        } else {
          scf.yield %z64 : i64
        }
        scf.yield %r4 : i64
      }
      scf.yield %r3 : i64
    }
    scf.yield %r2 : i64
  }
  return %r : i64
}

//===----------------------------------------------------------------------===//
// flakeRefToString
//===----------------------------------------------------------------------===//

// x >= 0 in decimal at dst (room for 20); returns the digit count.  A fold over the powers of ten counts the digits,
// a series makes them, one drain writes them (PrintOps.mlir's recipe).
func.func private @fr_digits(%x: i64, %dst: !llvm.ptr) -> i64 {
  %c1 = arith.constant 1 : index
  %c18 = arith.constant 18 : index
  %ten = arith.constant 10 : i64
  %d0 = arith.constant 48 : i8
  %pg = memref.get_global @fr_pow : memref<19xi64>
  %powers = trikeshed.text %pg : memref<19xi64> -> !s64
  %above = trikeshed.slice %powers[%c1, %c18] : !s64 -> !s64
  %count = trikeshed.fold %above, %c1 : !s64, index -> index {
  ^bb0(%acc: index, %pw: i64):
    %reach = arith.cmpi uge, %x, %pw : i64
    %more = arith.addi %acc, %c1 : index
    %r = arith.select %reach, %more, %acc : index
    trikeshed.yield %r : index
  }
  %digits = trikeshed.series %count : !s {
  ^bb0(%k: index):
    %last = arith.subi %count, %c1 : index
    %e = arith.subi %last, %k : index
    %pe = trikeshed.at %powers[%e] : !s64, index -> i64
    %q = arith.divui %x, %pe : i64
    %dg = arith.remui %q, %ten : i64
    %d8 = arith.trunci %dg : i64 to i8
    %c = arith.addi %d8, %d0 : i8
    trikeshed.yield %c : i8
  }
  %c64 = arith.index_cast %count : index to i64
  %dd = func.call @fr_desc(%dst, %c64) : (!llvm.ptr, i64) -> !d
  %dm = builtin.unrealized_conversion_cast %dd : !d to !m
  %end = trikeshed.drain %digits, %dm : !s, !m -> index
  return %c64 : i64
}

// the address of word id in the blob, and its length
func.func private @fr_wptr(%id: index) -> (i64, i64) {
  %g = memref.get_global @fr_blob : memref<787xi8>
  %base = memref.extract_aligned_pointer_as_index %g : memref<787xi8> -> index
  %w:2 = func.call @fr_word(%id) : (index) -> (index, index)
  %at = arith.addi %base, %w#0 : index
  %at64 = arith.index_cast %at : index to i64
  %l64 = arith.index_cast %w#1 : index to i64
  return %at64, %l64 : i64, i64
}

// entry e's key as (address, length)
func.func private @fr_ekey(%em: !m64, %e: index) -> (i64, i64) {
  %one = arith.constant 1 : index
  %five = arith.constant 5 : index
  %b = arith.muli %e, %five : index
  %b1 = arith.addi %b, %one : index
  %es = builtin.unrealized_conversion_cast %em : !m64 to !s64
  %kp = trikeshed.at %es[%b] : !s64, index -> i64
  %kl = trikeshed.at %es[%b1] : !s64, index -> i64
  return %kp, %kl : i64, i64
}

// whether entry e's key is word id
func.func private @fr_ekeyis(%em: !m64, %e: index, %id: index) -> i1 {
  %z = arith.constant 0 : index
  %k:2 = func.call @fr_ekey(%em, %e) : (!m64, index) -> (i64, i64)
  %kp = llvm.inttoptr %k#0 : i64 to !llvm.ptr
  %kd = func.call @fr_desc(%kp, %k#1) : (!llvm.ptr, i64) -> !d
  %km = builtin.unrealized_conversion_cast %kd : !d to !m
  %ks = builtin.unrealized_conversion_cast %km : !m to !s
  %kli = arith.index_cast %k#1 : i64 to index
  %r = func.call @fr_is(%ks, %z, %kli, %id) : (!s, index, index, index) -> i1
  return %r : i1
}

// the entry whose key is word id (the map's find), or n
func.func private @fr_ekeyfind(%em: !m64, %n: index, %id: index) -> index {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %r = scf.for %e = %z to %n step %one iter_args(%found = %n) -> (index) {
    %is = func.call @fr_ekeyis(%em, %e, %id) : (!m64, index, index) -> i1
    %unset = arith.cmpi eq, %found, %n : index
    %take = arith.andi %is, %unset : i1
    %f2 = arith.select %take, %e, %found : index
    scf.yield %f2 : index
  }
  return %r : index
}

// take(word id): the value window (address, length) of that entry, or an empty window at dflt
func.func private @fr_take(%em: !m64, %vw: !pm, %n: index, %id: index, %dflt: i64) -> (i64, i64) {
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %z64 = arith.constant 0 : i64
  %e = func.call @fr_ekeyfind(%em, %n, %id) : (!m64, index, index) -> index
  %has = arith.cmpi ult, %e, %n : index
  %r:2 = scf.if %has -> (i64, i64) {
    %b = arith.muli %e, %two : index
    %b1 = arith.addi %b, %one : index
    %vp = memref.load %vw[%b] : !pm
    %vl = memref.load %vw[%b1] : !pm
    scf.yield %vp, %vl : i64, i64
  } else {
    scf.yield %dflt, %z64 : i64, i64
  }
  return %r#0, %r#1 : i64, i64
}

// the reference's text, once the type is one of the five kinds (cls 1 github-like, 2 path, 3 git/hg/tarball/
// file, 4 indirect): one combine of the head's pieces (each 0 bytes when the kind has none) and the remaining
// attributes' query, drained once.  Encoding is per byte a slice of fr_enc (the byte itself, or "%XY"), chosen by the
// keep set's bit: 1 path/owner/repo/ref, 2 a query key, 4 a query value (both Nix's encodeQuery: unreserved and
// ":@/?"), 8 a path segment of its own (encodeUrlPath: unreserved and ":@").
func.func private @fr_compose(%em: !m64, %vw: !pm, %n: index, %into: !llvm.ptr, %cap: i64, %tp: i64, %tl: i64, %cls: i64, %merc: i1) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %four = arith.constant 4 : index
  %five = arith.constant 5 : index
  %three = arith.constant 3 : index
  %z64 = arith.constant 0 : i64
  %one64 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %c3 = arith.constant 3 : i64
  %c4 = arith.constant 4 : i64
  %z8 = arith.constant 0 : i8
  %b1 = arith.constant 1 : i8
  %b2 = arith.constant 2 : i8
  %b4 = arith.constant 4 : i8
  %true = arith.constant true
  %wpath = arith.constant 3 : index
  %wflake = arith.constant 11 : index
  %whg = arith.constant 41 : index
  %wtype = arith.constant 15 : index
  %wowner = arith.constant 16 : index
  %wrepo = arith.constant 17 : index
  %wurl = arith.constant 18 : index
  %wid = arith.constant 19 : index
  %wrev = arith.constant 20 : index
  %wref = arith.constant 21 : index
  %wq = arith.constant 43 : index
  %wa = arith.constant 44 : index
  %we = arith.constant 45 : index
  %wc = arith.constant 46 : index
  %ws = arith.constant 47 : index
  %wp = arith.constant 48 : index
  %is1 = arith.cmpi eq, %cls, %one64 : i64
  %is2 = arith.cmpi eq, %cls, %c2 : i64
  %is3 = arith.cmpi eq, %cls, %c3 : i64
  %is4 = arith.cmpi eq, %cls, %c4 : i64
  %dflt = llvm.ptrtoint %into : !llvm.ptr to i64
  %owner:2 = func.call @fr_take(%em, %vw, %n, %wowner, %dflt) : (!m64, !pm, index, index, i64) -> (i64, i64)
  %repo:2 = func.call @fr_take(%em, %vw, %n, %wrepo, %dflt) : (!m64, !pm, index, index, i64) -> (i64, i64)
  %rev:2 = func.call @fr_take(%em, %vw, %n, %wrev, %dflt) : (!m64, !pm, index, index, i64) -> (i64, i64)
  %ref:2 = func.call @fr_take(%em, %vw, %n, %wref, %dflt) : (!m64, !pm, index, index, i64) -> (i64, i64)
  %path:2 = func.call @fr_take(%em, %vw, %n, %wpath, %dflt) : (!m64, !pm, index, index, i64) -> (i64, i64)
  %url:2 = func.call @fr_take(%em, %vw, %n, %wurl, %dflt) : (!m64, !pm, index, index, i64) -> (i64, i64)
  %id:2 = func.call @fr_take(%em, %vw, %n, %wid, %dflt) : (!m64, !pm, index, index, i64) -> (i64, i64)
  // which entries the kind takes (the map's erase), then the rest in key order and each one's rank among the rest
  %tk = memref.alloc(%n) : !pm
  scf.for %e = %z to %n step %one {
    %kt = func.call @fr_ekeyis(%em, %e, %wtype) : (!m64, index, index) -> i1
    %ko = func.call @fr_ekeyis(%em, %e, %wowner) : (!m64, index, index) -> i1
    %kr = func.call @fr_ekeyis(%em, %e, %wrepo) : (!m64, index, index) -> i1
    %kv = func.call @fr_ekeyis(%em, %e, %wrev) : (!m64, index, index) -> i1
    %kf = func.call @fr_ekeyis(%em, %e, %wref) : (!m64, index, index) -> i1
    %kp = func.call @fr_ekeyis(%em, %e, %wpath) : (!m64, index, index) -> i1
    %ku = func.call @fr_ekeyis(%em, %e, %wurl) : (!m64, index, index) -> i1
    %ki = func.call @fr_ekeyis(%em, %e, %wid) : (!m64, index, index) -> i1
    %or1 = arith.ori %ko, %kr : i1
    %vf = arith.ori %kv, %kf : i1
    %gh0 = arith.ori %or1, %vf : i1
    %gh = arith.andi %is1, %gh0 : i1
    %pt = arith.andi %is2, %kp : i1
    %gt = arith.andi %is3, %ku : i1
    %in0 = arith.ori %ki, %vf : i1
    %ind = arith.andi %is4, %in0 : i1
    %t1 = arith.ori %kt, %gh : i1
    %t2 = arith.ori %pt, %gt : i1
    %t3 = arith.ori %t1, %t2 : i1
    %t4 = arith.ori %t3, %ind : i1
    %t64 = arith.extui %t4 : i1 to i64
    memref.store %t64, %tk[%e] : !pm
  }
  %idx = trikeshed.series %n : !s64 {
  ^bb0(%q: index):
    %q64 = arith.index_cast %q : index to i64
    trikeshed.yield %q64 : i64
  }
  %srt = trikeshed.sorted %idx : !s64 -> !s64 by {
  ^bb0(%a: i64, %b: i64):
    %ai = arith.index_cast %a : i64 to index
    %bi = arith.index_cast %b : i64 to index
    %ka:2 = func.call @fr_ekey(%em, %ai) : (!m64, index) -> (i64, i64)
    %kb:2 = func.call @fr_ekey(%em, %bi) : (!m64, index) -> (i64, i64)
    %pa = llvm.inttoptr %ka#0 : i64 to !llvm.ptr
    %pb = llvm.inttoptr %kb#0 : i64 to !llvm.ptr
    %da = func.call @fr_desc(%pa, %ka#1) : (!llvm.ptr, i64) -> !d
    %db = func.call @fr_desc(%pb, %kb#1) : (!llvm.ptr, i64) -> !d
    %ma = builtin.unrealized_conversion_cast %da : !d to !m
    %mb = builtin.unrealized_conversion_cast %db : !d to !m
    %xa = builtin.unrealized_conversion_cast %ma : !m to !s
    %xb = builtin.unrealized_conversion_cast %mb : !m to !s
    %c = trikeshed.compare %xa, %xb unsigned : !s, !s
    trikeshed.yield %c : i32
  }
  %rk = memref.alloc(%n) : !pm
  %kept = scf.for %j = %z to %n step %one iter_args(%cnt = %z64) -> (i64) {
    %e64 = trikeshed.at %srt[%j] : !s64, index -> i64
    %e = arith.index_cast %e64 : i64 to index
    memref.store %cnt, %rk[%j] : !pm
    %t = memref.load %tk[%e] : !pm
    %free = arith.cmpi eq, %t, %z64 : i64
    %f64 = arith.extui %free : i1 to i64
    %cnt2 = arith.addi %cnt, %f64 : i64
    scf.yield %cnt2 : i64
  }
  // the tables
  %bg = memref.get_global @fr_blob : memref<787xi8>
  %blob = trikeshed.text %bg : memref<787xi8> -> !s
  %eg = memref.get_global @fr_enc : memref<1024xi8>
  %enc = trikeshed.text %eg : memref<1024xi8> -> !s
  %kg = memref.get_global @fr_keep : memref<256xi8>
  %keep = trikeshed.text %kg : memref<256xi8> -> !s
  // P1 the type word: the type itself (github-like; git/hg), or "path", "flake"; none for tarball/file (bare: Nix's
  // toURL is the url itself)
  %w24 = arith.select %is4, %wflake, %whg : index
  %wid1 = arith.select %is2, %wpath, %w24 : index
  %useword = arith.ori %is2, %is4 : i1
  %wd:2 = func.call @fr_wptr(%wid1) : (index) -> (i64, i64)
  %p1p = arith.select %useword, %wd#0, %tp : i64
  %p1l0 = arith.select %useword, %wd#1, %tl : i64
  %p1l = arith.select %merc, %z64, %p1l0 : i64
  %p1a = llvm.inttoptr %p1p : i64 to !llvm.ptr
  %p1d = func.call @fr_desc(%p1a, %p1l) : (!llvm.ptr, i64) -> !d
  %p1m = builtin.unrealized_conversion_cast %p1d : !d to !m
  %p1 = builtin.unrealized_conversion_cast %p1m : !m to !s
  // P2 ':' or '+' (none when bare)
  %sepw = arith.select %is3, %wp, %wc : index
  %sepb:2 = func.call @fr_word(%sepw) : (index) -> (index, index)
  %sepn = arith.select %merc, %z, %one : index
  %p2 = trikeshed.slice %blob[%sepb#0, %sepn] : !s -> !s
  // P3 owner (github-like) or path, encoded
  %a0p = arith.select %is2, %path#0, %dflt : i64
  %a0l = arith.select %is2, %path#1, %z64 : i64
  %ap = arith.select %is1, %owner#0, %a0p : i64
  %al = arith.select %is1, %owner#1, %a0l : i64
  %apa = llvm.inttoptr %ap : i64 to !llvm.ptr
  %ad = func.call @fr_desc(%apa, %al) : (!llvm.ptr, i64) -> !d
  %am = builtin.unrealized_conversion_cast %ad : !d to !m
  %as = builtin.unrealized_conversion_cast %am : !m to !s
  %ali = arith.index_cast %al : i64 to index
  %p3, %p3c = trikeshed.combineAll %ali : !s, !sp {
  ^bb0(%u3: index):
    %c3b = trikeshed.at %as[%u3] : !s, index -> i8
    %c3i = arith.index_castui %c3b : i8 to index
    %k3b = trikeshed.at %keep[%c3i] : !s, index -> i8
    %m3 = arith.andi %k3b, %b1 : i8
    %y3 = arith.cmpi ne, %m3, %z8 : i8
    %s3a = arith.muli %c3i, %four : index
    %s3b = arith.addi %s3a, %one : index
    %s3 = arith.select %y3, %s3a, %s3b : index
    %l3 = arith.select %y3, %one, %three : index
    %pc3 = trikeshed.slice %enc[%s3, %l3] : !s -> !s
    trikeshed.yield %pc3 : !s
  }
  // P4 url (git kinds) or id (indirect), raw
  %b0p = arith.select %is4, %id#0, %dflt : i64
  %b0l = arith.select %is4, %id#1, %z64 : i64
  %bp = arith.select %is3, %url#0, %b0p : i64
  %bl = arith.select %is3, %url#1, %b0l : i64
  %bpa = llvm.inttoptr %bp : i64 to !llvm.ptr
  %bd = func.call @fr_desc(%bpa, %bl) : (!llvm.ptr, i64) -> !d
  %bm = builtin.unrealized_conversion_cast %bd : !d to !m
  %p4 = builtin.unrealized_conversion_cast %bm : !m to !s
  // P5 '/' and P6 repo, encoded (github-like)
  %slb:2 = func.call @fr_word(%ws) : (index) -> (index, index)
  %l5 = arith.select %is1, %one, %z : index
  %p5 = trikeshed.slice %blob[%slb#0, %l5] : !s -> !s
  %rl6 = arith.select %is1, %repo#1, %z64 : i64
  %rpa = llvm.inttoptr %repo#0 : i64 to !llvm.ptr
  %rd6 = func.call @fr_desc(%rpa, %rl6) : (!llvm.ptr, i64) -> !d
  %rm6 = builtin.unrealized_conversion_cast %rd6 : !d to !m
  %rs6 = builtin.unrealized_conversion_cast %rm6 : !m to !s
  %rl6i = arith.index_cast %rl6 : i64 to index
  %p6, %p6c = trikeshed.combineAll %rl6i : !s, !sp {
  ^bb0(%u6: index):
    %c6b = trikeshed.at %rs6[%u6] : !s, index -> i8
    %c6i = arith.index_castui %c6b : i8 to index
    %k6b = trikeshed.at %keep[%c6i] : !s, index -> i8
    %m6 = arith.andi %k6b, %b1 : i8
    %y6 = arith.cmpi ne, %m6, %z8 : i8
    %s6a = arith.muli %c6i, %four : index
    %s6b = arith.addi %s6a, %one : index
    %s6 = arith.select %y6, %s6a, %s6b : index
    %l6 = arith.select %y6, %one, %three : index
    %pc6 = trikeshed.slice %enc[%s6, %l6] : !s -> !s
    trikeshed.yield %pc6 : !s
  }
  // P7 '/' before a rev or ref
  %hasrev = arith.cmpi ne, %rev#1, %z64 : i64
  %hasref = arith.cmpi ne, %ref#1, %z64 : i64
  %either = arith.ori %hasrev, %hasref : i1
  %g7 = arith.andi %is1, %either : i1
  %i7 = arith.andi %is4, %hasref : i1
  %s7 = arith.ori %g7, %i7 : i1
  %l7 = arith.select %s7, %one, %z : index
  %p7 = trikeshed.slice %blob[%slb#0, %l7] : !s -> !s
  // P8 ref encoded (github-like without a rev)
  %norev = arith.xori %hasrev, %true : i1
  %g8 = arith.andi %is1, %norev : i1
  %rl8 = arith.select %g8, %ref#1, %z64 : i64
  %fpa = llvm.inttoptr %ref#0 : i64 to !llvm.ptr
  %fd8 = func.call @fr_desc(%fpa, %rl8) : (!llvm.ptr, i64) -> !d
  %fm8 = builtin.unrealized_conversion_cast %fd8 : !d to !m
  %fs8 = builtin.unrealized_conversion_cast %fm8 : !m to !s
  %rl8i = arith.index_cast %rl8 : i64 to index
  %p8, %p8c = trikeshed.combineAll %rl8i : !s, !sp {
  ^bb0(%u8: index):
    %c8b = trikeshed.at %fs8[%u8] : !s, index -> i8
    %c8i = arith.index_castui %c8b : i8 to index
    %k8b = trikeshed.at %keep[%c8i] : !s, index -> i8
    %m8 = arith.andi %k8b, %b1 : i8
    %y8 = arith.cmpi ne, %m8, %z8 : i8
    %s8a = arith.muli %c8i, %four : index
    %s8b = arith.addi %s8a, %one : index
    %s8 = arith.select %y8, %s8a, %s8b : index
    %l8 = arith.select %y8, %one, %three : index
    %pc8 = trikeshed.slice %enc[%s8, %l8] : !s -> !s
    trikeshed.yield %pc8 : !s
  }
  // P9 ref (indirect): a path segment of its own, encoded as Nix's encodeUrlPath (keep bit 8: '/' is %2F), P10 '/'
  // before an indirect rev, P11 rev raw
  %b8 = arith.constant 8 : i8
  %rl9 = arith.select %is4, %ref#1, %z64 : i64
  %rd9 = func.call @fr_desc(%fpa, %rl9) : (!llvm.ptr, i64) -> !d
  %rm9 = builtin.unrealized_conversion_cast %rd9 : !d to !m
  %rs9 = builtin.unrealized_conversion_cast %rm9 : !m to !s
  %rl9i = arith.index_cast %rl9 : i64 to index
  %p9, %p9c = trikeshed.combineAll %rl9i : !s, !sp {
  ^bb0(%u9: index):
    %c9b = trikeshed.at %rs9[%u9] : !s, index -> i8
    %c9i = arith.index_castui %c9b : i8 to index
    %k9b = trikeshed.at %keep[%c9i] : !s, index -> i8
    %m9 = arith.andi %k9b, %b8 : i8
    %y9 = arith.cmpi ne, %m9, %z8 : i8
    %s9a = arith.muli %c9i, %four : index
    %s9b = arith.addi %s9a, %one : index
    %s9 = arith.select %y9, %s9a, %s9b : index
    %l9 = arith.select %y9, %one, %three : index
    %pc9 = trikeshed.slice %enc[%s9, %l9] : !s -> !s
    trikeshed.yield %pc9 : !s
  }
  %i10 = arith.andi %is4, %hasrev : i1
  %l10 = arith.select %i10, %one, %z : index
  %p10 = trikeshed.slice %blob[%slb#0, %l10] : !s -> !s
  %g11 = arith.ori %is1, %is4 : i1
  %rl11 = arith.select %g11, %rev#1, %z64 : i64
  %vpa = llvm.inttoptr %rev#0 : i64 to !llvm.ptr
  %vd11 = func.call @fr_desc(%vpa, %rl11) : (!llvm.ptr, i64) -> !d
  %vm11 = builtin.unrealized_conversion_cast %vd11 : !d to !m
  %p11 = builtin.unrealized_conversion_cast %vm11 : !m to !s
  // '?' and the rest: "k=v" joined by '&', keys and values encoded
  %qb:2 = func.call @fr_word(%wq) : (index) -> (index, index)
  %anyq = arith.cmpi ne, %kept, %z64 : i64
  %lq = arith.select %anyq, %one, %z : index
  %pq = trikeshed.slice %blob[%qb#0, %lq] : !s -> !s
  %ab:2 = func.call @fr_word(%wa) : (index) -> (index, index)
  %eb:2 = func.call @fr_word(%we) : (index) -> (index, index)
  %qa, %qac = trikeshed.combineAll %n : !s, !sp {
  ^bb0(%j: index):
    %ej64 = trikeshed.at %srt[%j] : !s64, index -> i64
    %ej = arith.index_cast %ej64 : i64 to index
    %tj = memref.load %tk[%ej] : !pm
    %fj = arith.cmpi eq, %tj, %z64 : i64
    %rj = memref.load %rk[%j] : !pm
    %later = arith.cmpi ne, %rj, %z64 : i64
    %sepj = arith.andi %fj, %later : i1
    %lsep = arith.select %sepj, %one, %z : index
    %psep = trikeshed.slice %blob[%ab#0, %lsep] : !s -> !s
    %keyj:2 = func.call @fr_ekey(%em, %ej) : (!m64, index) -> (i64, i64)
    %klj = arith.select %fj, %keyj#1, %z64 : i64
    %kpj = llvm.inttoptr %keyj#0 : i64 to !llvm.ptr
    %kdj = func.call @fr_desc(%kpj, %klj) : (!llvm.ptr, i64) -> !d
    %kmj = builtin.unrealized_conversion_cast %kdj : !d to !m
    %ksj = builtin.unrealized_conversion_cast %kmj : !m to !s
    %klji = arith.index_cast %klj : i64 to index
    %ek, %ekc = trikeshed.combineAll %klji : !s, !sp {
    ^bb0(%uk: index):
      %ckb = trikeshed.at %ksj[%uk] : !s, index -> i8
      %cki = arith.index_castui %ckb : i8 to index
      %kkb = trikeshed.at %keep[%cki] : !s, index -> i8
      %mk = arith.andi %kkb, %b2 : i8
      %yk = arith.cmpi ne, %mk, %z8 : i8
      %ska = arith.muli %cki, %four : index
      %skb = arith.addi %ska, %one : index
      %sk = arith.select %yk, %ska, %skb : index
      %lk = arith.select %yk, %one, %three : index
      %pck = trikeshed.slice %enc[%sk, %lk] : !s -> !s
      trikeshed.yield %pck : !s
    }
    %leq = arith.select %fj, %one, %z : index
    %peq = trikeshed.slice %blob[%eb#0, %leq] : !s -> !s
    %vb = arith.muli %ej, %two : index
    %vb1 = arith.addi %vb, %one : index
    %vpj = memref.load %vw[%vb] : !pm
    %vlj0 = memref.load %vw[%vb1] : !pm
    %vlj = arith.select %fj, %vlj0, %z64 : i64
    %vpja = llvm.inttoptr %vpj : i64 to !llvm.ptr
    %vdj = func.call @fr_desc(%vpja, %vlj) : (!llvm.ptr, i64) -> !d
    %vmj = builtin.unrealized_conversion_cast %vdj : !d to !m
    %vsj = builtin.unrealized_conversion_cast %vmj : !m to !s
    %vlji = arith.index_cast %vlj : i64 to index
    %ev, %evc = trikeshed.combineAll %vlji : !s, !sp {
    ^bb0(%uv: index):
      %cvb = trikeshed.at %vsj[%uv] : !s, index -> i8
      %cvi = arith.index_castui %cvb : i8 to index
      %kvb = trikeshed.at %keep[%cvi] : !s, index -> i8
      %mv = arith.andi %kvb, %b4 : i8
      %yv = arith.cmpi ne, %mv, %z8 : i8
      %sva = arith.muli %cvi, %four : index
      %svb = arith.addi %sva, %one : index
      %sv = arith.select %yv, %sva, %svb : index
      %lv = arith.select %yv, %one, %three : index
      %pcv = trikeshed.slice %enc[%sv, %lv] : !s -> !s
      trikeshed.yield %pcv : !s
    }
    %piece = trikeshed.combine %psep, %ek, %peq, %ev : !s, !s, !s, !s -> !s
    trikeshed.yield %piece : !s
  }
  %all = trikeshed.combine %p1, %p2, %p3, %p4, %p5, %p6, %p7, %p8, %p9, %p10, %p11, %pq, %qa : !s, !s, !s, !s, !s, !s, !s, !s, !s, !s, !s, !s, !s -> !s
  %od = func.call @fr_desc(%into, %cap) : (!llvm.ptr, i64) -> !d
  %om = builtin.unrealized_conversion_cast %od : !d to !m
  %end = trikeshed.drain %all, %om : !s, !m -> index
  %r = arith.index_cast %end : index to i64
  return %r : i64
}

// flakeRefToString's whole text algebra over the forced attributes: n entries of 5 i64 at ents (key address, key
// length, value address, value length or the int/bool, kind 0 string / 1 int >= 0 / 2 bool).  The bridge sized
// `into` (cap bytes) so that its last 21 n bytes hold the ints' digits.  Returns the bytes written, -1 when the type
// is missing or empty, -2 for an unsupported type, or -(L) - 3 for a scheme's refusal whose L bytes (Nix's words) are
// at into (fr_check).
func.func @nixev_ts_flake_unparse(%ents: !llvm.ptr, %n: i64, %into: !llvm.ptr, %cap: i64) -> i64 {
  %z = arith.constant 0 : index
  %one = arith.constant 1 : index
  %two = arith.constant 2 : index
  %three = arith.constant 3 : index
  %four = arith.constant 4 : index
  %five = arith.constant 5 : index
  %twentyone = arith.constant 21 : index
  %z64 = arith.constant 0 : i64
  %one64 = arith.constant 1 : i64
  %two64 = arith.constant 2 : i64
  %c3 = arith.constant 3 : i64
  %c4 = arith.constant 4 : i64
  %five64 = arith.constant 5 : i64
  %m1 = arith.constant -1 : i64
  %c21 = arith.constant 21 : i64
  %w0 = arith.constant 0 : index
  %w2 = arith.constant 2 : index
  %wpath = arith.constant 3 : index
  %wfile = arith.constant 10 : index
  %wmerc = arith.constant 41 : index
  %mtwo = arith.constant -2 : i64
  %wtar = arith.constant 13 : index
  %wind = arith.constant 14 : index
  %wtype = arith.constant 15 : index
  %wgit = arith.constant 42 : index
  %ni = arith.index_cast %n : i64 to index
  %n5 = arith.muli %n, %five64 : i64
  %ed = func.call @fr_desc(%ents, %n5) : (!llvm.ptr, i64) -> !d
  %em = builtin.unrealized_conversion_cast %ed : !d to !m64
  // the entries as a word view, made once: five words per entry, read with trikeshed.at
  %es = builtin.unrealized_conversion_cast %em : !m64 to !s64
  %n21 = arith.muli %n, %c21 : i64
  %base = arith.subi %cap, %n21 : i64
  %n2 = arith.muli %ni, %two : index
  %vw = memref.alloc(%n2) : !pm
  // each value as a window: a string's own bytes, an int's or bool's digits in the scratch tail
  scf.for %e = %z to %ni step %one {
    %eb = arith.muli %e, %five : index
    %eb2 = arith.addi %eb, %two : index
    %eb3 = arith.addi %eb, %three : index
    %eb4 = arith.addi %eb, %four : index
    %kind = trikeshed.at %es[%eb4] : !s64, index -> i64
    %vp = trikeshed.at %es[%eb2] : !s64, index -> i64
    %vx = trikeshed.at %es[%eb3] : !s64, index -> i64
    %isstr = arith.cmpi eq, %kind, %z64 : i64
    %w:2 = scf.if %isstr -> (i64, i64) {
      scf.yield %vp, %vx : i64, i64
    } else {
      %e64 = arith.index_cast %e : index to i64
      %eo = arith.muli %e64, %c21 : i64
      %off = arith.addi %base, %eo : i64
      %dp = llvm.getelementptr %into[%off] : (!llvm.ptr, i64) -> !llvm.ptr, i8
      %dl = func.call @fr_digits(%vx, %dp) : (i64, !llvm.ptr) -> i64
      %dpi = llvm.ptrtoint %dp : !llvm.ptr to i64
      scf.yield %dpi, %dl : i64, i64
    }
    %vb = arith.muli %e, %two : index
    %vb1 = arith.addi %vb, %one : index
    memref.store %w#0, %vw[%vb] : !pm
    memref.store %w#1, %vw[%vb1] : !pm
  }
  %t = func.call @fr_ekeyfind(%em, %ni, %wtype) : (!m64, index, index) -> index
  %has = arith.cmpi ult, %t, %ni : index
  %r = scf.if %has -> (i64) {
    %tb = arith.muli %t, %two : index
    %tb1 = arith.addi %tb, %one : index
    %tp = memref.load %vw[%tb] : !pm
    %tl = memref.load %vw[%tb1] : !pm
    %empty = arith.cmpi eq, %tl, %z64 : i64
    %r2 = scf.if %empty -> (i64) {
      scf.yield %m1 : i64
    } else {
      %tpa = llvm.inttoptr %tp : i64 to !llvm.ptr
      %td = func.call @fr_desc(%tpa, %tl) : (!llvm.ptr, i64) -> !d
      %tm = builtin.unrealized_conversion_cast %td : !d to !m
      %ts = builtin.unrealized_conversion_cast %tm : !m to !s
      %tli = arith.index_cast %tl : i64 to index
      %k1 = func.call @fr_in(%ts, %z, %tli, %w0, %w2) : (!s, index, index, index, index) -> i1
      %k2 = func.call @fr_is(%ts, %z, %tli, %wpath) : (!s, index, index, index) -> i1
      %kg = func.call @fr_is(%ts, %z, %tli, %wgit) : (!s, index, index, index) -> i1
      %km = func.call @fr_is(%ts, %z, %tli, %wmerc) : (!s, index, index, index) -> i1
      %kt = func.call @fr_is(%ts, %z, %tli, %wtar) : (!s, index, index, index) -> i1
      %kf = func.call @fr_is(%ts, %z, %tli, %wfile) : (!s, index, index, index) -> i1
      %k4 = func.call @fr_is(%ts, %z, %tli, %wind) : (!s, index, index, index) -> i1
      %gm = arith.ori %kg, %km : i1
      %tf = arith.ori %kt, %kf : i1
      %k3 = arith.ori %gm, %tf : i1
      %c34 = arith.select %k3, %c3, %c4 : i64
      %c234 = arith.select %k2, %two64, %c34 : i64
      %cls = arith.select %k1, %one64, %c234 : i64
      %a12 = arith.ori %k1, %k2 : i1
      %a34 = arith.ori %k3, %k4 : i1
      %known = arith.ori %a12, %a34 : i1
      %r3 = scf.if %known -> (i64) {
        // the scheme's bit for fr_check: 1 github-like, 2 path, 4 git, 8 hg, 16 tarball/file, 32 indirect
        %u1 = arith.constant 1 : i8
        %u2 = arith.constant 2 : i8
        %u4 = arith.constant 4 : i8
        %u8 = arith.constant 8 : i8
        %u16 = arith.constant 16 : i8
        %u32 = arith.constant 32 : i8
        %s4 = arith.select %k4, %u32, %u16 : i8
        %s3 = arith.select %km, %u8, %s4 : i8
        %s2 = arith.select %kg, %u4, %s3 : i8
        %s1 = arith.select %k2, %u2, %s2 : i8
        %bit = arith.select %k1, %u1, %s1 : i8
        %chk = func.call @fr_check(%em, %vw, %ni, %into, %cap, %tp, %tl, %cls, %bit) : (!m64, !pm, index, !llvm.ptr, i64, i64, i64, i64, i8) -> i64
        %bad = arith.cmpi ne, %chk, %z64 : i64
        %y = scf.if %bad -> (i64) {
          scf.yield %chk : i64
        } else {
          %x = func.call @fr_compose(%em, %vw, %ni, %into, %cap, %tp, %tl, %cls, %tf) : (!m64, !pm, index, !llvm.ptr, i64, i64, i64, i64, i1) -> i64
          scf.yield %x : i64
        }
        scf.yield %y : i64
      } else {
        // an unsupported scheme: Input::toURL's refusal, which the bridge words with the attributes' JSON
        scf.yield %mtwo : i64
      }
      scf.yield %r3 : i64
    }
    scf.yield %r2 : i64
  } else {
    scf.yield %m1 : i64
  }
  return %r : i64
}

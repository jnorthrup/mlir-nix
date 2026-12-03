// Parser.cpp's text algorithms hollowed into trikeshed fill-drain (the C++ bodies are gone; the bridges marshal
// the parts and keep the grammar actions, the throws and the node building):
//   nixfe_ts_strip(recs, n, out, cap, wins) -> written -- stripIndentation.  recs is 3 i64 words a part: the text
//     window's ptr bits, its length, its kind (0 a literal with indent, 1 a literal without, 2 an antiquotation
//     Node).  Pass 1 scans the indent (minIndent); pass 2 walks every literal part's bytes with the carried
//     (atStartOfLine, curDropped) state and fills the KEPT SEGMENTS -- one contiguous slice a line, its leading
//     minIndent spaces dropped -- into cells; ONE combineAll of those slices drains once into the caller's Text.
//     The last part's trailing all-space line after its last newline is dropped (length 0).  wins is 2 words a
//     part: its stripped bytes' offset/length in out.  The Node parts and the strLit/concat stay in the bridge.
//   nixfe_ts_strparts(ctx) -> kind -- parseStringParts' loop driver: the fast path (one text run then the closing
//     quote), the T_STR / T_DOLLAR_CURLY loop and the interpolated/single selection.  The grammar actions are
//     callbacks at the points the C++ loop did them: peek (0 T_STR / 1 '${' / 2 '"' / 3 other), str (take + nameOf,
//     push unless the fast path may still fire), push, expr (parseExpr under the '${'), close (the '"' check).
//     kind 0 the empty literal, 1 the single text (ctx.single), 2 a concatenation (the bridge's parts).
//   nixfe_ts_path_kind(hp, lit, n) -> kind -- makePath's lint classification: 1 home, 2 absolute, 3 short, 0 none.
//   nixfe_ts_path_msg(kind, lit, n, into, cap) -> written -- the lint message as ONE combine of blob-word slices
//     and the literal's windows (the short-path message names it twice), drained once.
//   nixfe_ts_path_home(home, hn, lit, n, into, cap) -> written -- the home path's text: home + the literal past
//     its '~', one combine drained once.
//   nixfe_ts_path_text(kind, home, hn, base, bn, lit, n, into, cap) -> written -- makePath's whole text: the home
//     path, or canonPath (CanonPath.mlir) of the literal or of base + literal, its trailing '/' kept.
//   nixfe_ts_partloop(ctx) -- the indented string's and the path's part loops: tp_strloop under the bridge's mode.
!s = !trikeshed.series<i8>
!m = memref<?xi8, strided<[1], offset: ?>>
!d = !llvm.struct<(ptr, ptr, i64, array<1 x i64>, array<1 x i64>)>
!coords = !trikeshed.series<!trikeshed.twinpacked<i32>>
!q = !trikeshed.series<i64>

// the descriptor of n cells at p (a struct, not a memref: returning it allocates nothing and clones nothing)
func.func private @tp_desc(%p: !llvm.ptr, %n: i64) -> !d {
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

func.func @nixfe_ts_strip(%recs: !llvm.ptr, %n: i64, %out: !llvm.ptr, %cap: i64, %wins: !llvm.ptr) -> i64 {
  %c0_i64 = arith.constant 0 : i64
  %c1_i64 = arith.constant 1 : i64
  %c2_i64 = arith.constant 2 : i64
  %c3_i64 = arith.constant 3 : i64
  %c32_i64 = arith.constant 32 : i64
  %cmin_i64 = arith.constant 1000000 : i64
  %cinit_i64 = arith.constant 4294967296000001 : i64
  %cidx_i64 = arith.constant 2147483647 : i64
  %c5_i8 = arith.constant 32 : i8
  %c6_i8 = arith.constant 10 : i8
  %c7_index = arith.constant 0 : index
  %c8_index = arith.constant 1 : index
  %ni_1 = arith.index_cast %n : i64 to index
  %n3_2 = arith.muli %n, %c3_i64 : i64
  %n2_3 = arith.muli %n, %c2_i64 : i64
  %rc_4 = func.call @tp_desc(%recs, %n3_2) : (!llvm.ptr, i64) -> !d
  %recm_5 = builtin.unrealized_conversion_cast %rc_4 : !d to memref<?xi64>
  %recv = trikeshed.text %recm_5 : memref<?xi64> -> !q
  %wc_6 = func.call @tp_desc(%wins, %n2_3) : (!llvm.ptr, i64) -> !d
  %winm_7 = builtin.unrealized_conversion_cast %wc_6 : !d to memref<?xi64>
  // pass 1, the measure: the state (atStartOfLine, indent, minIndent) packed as (minIndent << 32) | (indent << 1) | a,
  // carried across the parts with the literal total.  A literal part is a fold over its bytes (a part's indent
  // counts from its line start, which may be in an earlier part: the packed state carries it).  An antiquotation
  // closes an open line's indent (minIndent = min(minIndent, indent)).  Indents stay below 2^31 (a part's length).
  %p1:2 = scf.for %k = %c7_index to %ni_1 step %c8_index iter_args(%st0 = %cinit_i64, %tot0 = %c0_i64) -> (i64, i64) {
    %k_8 = arith.index_cast %k : index to i64
    %k3_9 = arith.muli %k_8, %c3_i64 : i64
    %k31_10 = arith.addi %k3_9, %c1_i64 : i64
    %k32_11 = arith.addi %k3_9, %c2_i64 : i64
    %kindi_12 = arith.index_cast %k32_11 : i64 to index
    %kind_13 = trikeshed.at %recv[%kindi_12] : !q, index -> i64
    %leni_14 = arith.index_cast %k31_10 : i64 to index
    %len_15 = trikeshed.at %recv[%leni_14] : !q, index -> i64
    %lit0_16 = arith.cmpi eq, %kind_13, %c0_i64 : i64
    %st1, %tot1 = scf.if %lit0_16 -> (i64, i64) {
      %pbi_21 = arith.index_cast %k3_9 : i64 to index
      %pb_22 = trikeshed.at %recv[%pbi_21] : !q, index -> i64
      %ptr_23 = llvm.inttoptr %pb_22 : i64 to !llvm.ptr
      %txd_24 = func.call @tp_desc(%ptr_23, %len_15) : (!llvm.ptr, i64) -> !d
      %txm_25 = builtin.unrealized_conversion_cast %txd_24 : !d to !m
      %tx_26 = builtin.unrealized_conversion_cast %txm_25 : !m to !s
      %stf = trikeshed.fold %tx_26, %st0 : !s, i64 -> i64 {
      ^bb0(%s: i64, %ch: i8):
        %a = arith.andi %s, %c1_i64 : i64
        %cs = arith.shrui %s, %c1_i64 : i64
        %cw = arith.andi %cs, %cidx_i64 : i64
        %mw = arith.shrui %s, %c32_i64 : i64
        %sp = arith.cmpi eq, %ch, %c5_i8 : i8
        %nl = arith.cmpi eq, %ch, %c6_i8 : i8
        %open = arith.cmpi ne, %a, %c0_i64 : i64
        %c1x = arith.addi %cw, %c1_i64 : i64
        %opensp = arith.andi %open, %sp : i1
        %cb = arith.select %opensp, %c1x, %cw : i64
        %c2 = arith.select %nl, %c0_i64, %cb : i64
        %nsp = arith.cmpi ne, %ch, %c5_i8 : i8
        %nnl = arith.cmpi ne, %ch, %c6_i8 : i8
        %sn = arith.andi %nsp, %nnl : i1
        %oth = arith.andi %open, %sn : i1
        %mn = arith.minui %mw, %cw : i64
        %m2 = arith.select %oth, %mn, %mw : i64
        %a0 = arith.select %oth, %c0_i64, %a : i64
        %a2 = arith.select %nl, %c1_i64, %a0 : i64
        %m2s = arith.shli %m2, %c32_i64 : i64
        %c2s = arith.shli %c2, %c1_i64 : i64
        %pk0 = arith.ori %m2s, %c2s : i64
        %pk = arith.ori %pk0, %a2 : i64
        trikeshed.yield %pk : i64
      }
      %t2 = arith.addi %tot0, %len_15 : i64
      scf.yield %stf, %t2 : i64, i64
    } else {
      // an antiquotation or a path-literal without indent: an open line's indent is final
      %a_1 = arith.andi %st0, %c1_i64 : i64
      %cs_1 = arith.shrui %st0, %c1_i64 : i64
      %cw_1 = arith.andi %cs_1, %cidx_i64 : i64
      %mw_1 = arith.shrui %st0, %c32_i64 : i64
      %open_1 = arith.cmpi ne, %a_1, %c0_i64 : i64
      %mn_1 = arith.minui %mw_1, %cw_1 : i64
      %m_1 = arith.select %open_1, %mn_1, %mw_1 : i64
      %mshift = arith.shli %m_1, %c32_i64 : i64
      %cshift = arith.shli %cw_1, %c1_i64 : i64
      %closed = arith.ori %mshift, %cshift : i64
      %stc = arith.select %open_1, %closed, %st0 : i64
      %k1_52 = arith.cmpi eq, %kind_13, %c1_i64 : i64
      %t2_53 = arith.addi %tot0, %len_15 : i64
      %tot_54 = arith.select %k1_52, %t2_53, %tot0 : i64
      scf.yield %stc, %tot_54 : i64, i64
    }
    scf.yield %st1, %tot1 : i64, i64
  }
  %mfin = arith.shrui %p1#0, %c32_i64 : i64
  %tp_55 = arith.addi %p1#1, %n : i64
  %words_56 = arith.muli %tp_55, %c2_i64 : i64
  %wsi_57 = arith.index_cast %words_56 : i64 to index
  %segs_58 = memref.alloc(%wsi_57) : memref<?xi64>
  // pass 2: the segments (a line's piece in a part, from its first kept byte to its newline) and the windows
  %p2:4 = scf.for %k2 = %c7_index to %ni_1 step %c8_index iter_args(%aS2 = %c1_i64, %dr = %c0_i64, %off = %c0_i64, %ns = %c0_i64) -> (i64, i64, i64, i64) {
  %k2_59 = arith.index_cast %k2 : index to i64
  %k3_60 = arith.muli %k2_59, %c3_i64 : i64
  %k31_61 = arith.addi %k3_60, %c1_i64 : i64
  %k32_62 = arith.addi %k3_60, %c2_i64 : i64
  %kindi_63 = arith.index_cast %k32_62 : i64 to index
  %kind_64 = trikeshed.at %recv[%kindi_63] : !q, index -> i64
  %leni_65 = arith.index_cast %k31_61 : i64 to index
  %len_66 = trikeshed.at %recv[%leni_65] : !q, index -> i64
  %pbi_67 = arith.index_cast %k3_60 : i64 to index
  %pb_68 = trikeshed.at %recv[%pbi_67] : !q, index -> i64
  %node_69 = arith.cmpi eq, %kind_64, %c2_i64 : i64
  %k2x2_70 = arith.muli %k2_59, %c2_i64 : i64
  %k2x21_71 = arith.addi %k2x2_70, %c1_i64 : i64
  %p_72, %p_73, %p_74, %p_75 = scf.if %node_69 -> (i64, i64, i64, i64) {
  %si_76 = arith.index_cast %k2x2_70 : i64 to index
  memref.store %c0_i64, %winm_7[%si_76] : memref<?xi64>
  %si_77 = arith.index_cast %k2x21_71 : i64 to index
  memref.store %c0_i64, %winm_7[%si_77] : memref<?xi64>
  scf.yield %c0_i64, %c0_i64, %off, %ns : i64, i64, i64, i64
    } else {
  %ptr_78 = llvm.inttoptr %pb_68 : i64 to !llvm.ptr
  %txd_79 = func.call @tp_desc(%ptr_78, %len_66) : (!llvm.ptr, i64) -> !d
  %txm_80 = builtin.unrealized_conversion_cast %txd_79 : !d to !m
  %tx_81 = builtin.unrealized_conversion_cast %txm_80 : !m to !s
  %lni_82 = arith.index_cast %len_66 : i64 to index
  %in2:6 = scf.for %j2 = %c7_index to %lni_82 step %c8_index iter_args(%a2 = %aS2, %d2 = %dr, %ks = %c0_i64, %of = %off, %ne = %ns, %sn = %c0_i64) -> (i64, i64, i64, i64, i64, i64) {
  %ch_83 = trikeshed.at %tx_81[%j2] : !s, index -> i8
  %nl_84 = arith.cmpi eq, %ch_83, %c6_i8 : i8
  %sp_85 = arith.cmpi eq, %ch_83, %c5_i8 : i8
  %j_86 = arith.index_cast %j2 : index to i64
  %j1_87 = arith.addi %j_86, %c1_i64 : i64
  %q_88, %q_89, %q_90, %q_91, %q_92, %q_93 = scf.if %nl_84 -> (i64, i64, i64, i64, i64, i64) {
  %eln_94 = arith.subi %j1_87, %ks : i64
  %addr_95 = arith.addi %pb_68, %ks : i64
  %ne2_96 = arith.muli %ne, %c2_i64 : i64
  %ne21_97 = arith.addi %ne2_96, %c1_i64 : i64
  %si_98 = arith.index_cast %ne2_96 : i64 to index
  memref.store %addr_95, %segs_58[%si_98] : memref<?xi64>
  %si_99 = arith.index_cast %ne21_97 : i64 to index
  memref.store %eln_94, %segs_58[%si_99] : memref<?xi64>
  %of2_100 = arith.addi %of, %eln_94 : i64
  %ne3_101 = arith.addi %ne, %c1_i64 : i64
  scf.yield %c1_i64, %c0_i64, %j1_87, %of2_100, %ne3_101, %c1_i64 : i64, i64, i64, i64, i64, i64
    } else {
  %anz_102 = arith.cmpi ne, %a2, %c0_i64 : i64
  %q_103, %q_104, %q_105, %q_106, %q_107, %q_108 = scf.if %anz_102 -> (i64, i64, i64, i64, i64, i64) {
  %q_109, %q_110, %q_111, %q_112, %q_113, %q_114 = scf.if %sp_85 -> (i64, i64, i64, i64, i64, i64) {
  %keep_115 = arith.cmpi uge, %d2, %mfin : i64
  %ks1_116 = arith.addi %ks, %c1_i64 : i64
  %ks_117 = arith.select %keep_115, %ks, %ks1_116 : i64
  %d3_118 = arith.addi %d2, %c1_i64 : i64
  scf.yield %a2, %d3_118, %ks_117, %of, %ne, %sn : i64, i64, i64, i64, i64, i64
    } else {
  scf.yield %c0_i64, %c0_i64, %ks, %of, %ne, %sn : i64, i64, i64, i64, i64, i64
    }
  scf.yield %q_109, %q_110, %q_111, %q_112, %q_113, %q_114 : i64, i64, i64, i64, i64, i64
    } else {
  scf.yield %a2, %d2, %ks, %of, %ne, %sn : i64, i64, i64, i64, i64, i64
    }
  scf.yield %q_103, %q_104, %q_105, %q_106, %q_107, %q_108 : i64, i64, i64, i64, i64, i64
    }
  scf.yield %q_88, %q_89, %q_90, %q_91, %q_92, %q_93 : i64, i64, i64, i64, i64, i64
  }
  %fln_119 = arith.subi %len_66, %in2#2 : i64
  %nm1_120 = arith.subi %n, %c1_i64 : i64
  %last_121 = arith.cmpi eq, %k2_59, %nm1_120 : i64
  %snz_122 = arith.cmpi ne, %in2#5, %c0_i64 : i64
  %aend_123 = arith.cmpi ne, %in2#0, %c0_i64 : i64
  %g1_124 = arith.andi %last_121, %snz_122 : i1
  %drop_125 = arith.andi %g1_124, %aend_123 : i1
  %fln_126 = arith.select %drop_125, %c0_i64, %fln_119 : i64
  %addrf_127 = arith.addi %pb_68, %in2#2 : i64
  %nef_128 = arith.muli %in2#4, %c2_i64 : i64
  %nef1_129 = arith.addi %nef_128, %c1_i64 : i64
  %si_130 = arith.index_cast %nef_128 : i64 to index
  memref.store %addrf_127, %segs_58[%si_130] : memref<?xi64>
  %si_131 = arith.index_cast %nef1_129 : i64 to index
  memref.store %fln_126, %segs_58[%si_131] : memref<?xi64>
  %offend_132 = arith.addi %in2#3, %fln_126 : i64
  %nsend_133 = arith.addi %in2#4, %c1_i64 : i64
  %wlen_134 = arith.subi %offend_132, %off : i64
  %si_135 = arith.index_cast %k2x2_70 : i64 to index
  memref.store %off, %winm_7[%si_135] : memref<?xi64>
  %si_136 = arith.index_cast %k2x21_71 : i64 to index
  memref.store %wlen_134, %winm_7[%si_136] : memref<?xi64>
  scf.yield %in2#0, %in2#1, %offend_132, %nsend_133 : i64, i64, i64, i64
    }
  scf.yield %p_72, %p_73, %p_74, %p_75 : i64, i64, i64, i64
  }
  %nsi_137 = arith.index_cast %p2#3 : i64 to index
  %all, %co = trikeshed.combineAll %nsi_137 : !s, !coords {
  ^bb0(%kk: index):
  %kk_138 = arith.index_cast %kk : index to i64
  %w0_139 = arith.muli %kk_138, %c2_i64 : i64
  %w1_140 = arith.addi %w0_139, %c1_i64 : i64
  %pbi_141 = arith.index_cast %w0_139 : i64 to index
  %pb_142 = memref.load %segs_58[%pbi_141] : memref<?xi64>
  %lni_143 = arith.index_cast %w1_140 : i64 to index
  %ln_144 = memref.load %segs_58[%lni_143] : memref<?xi64>
  %sp_145 = llvm.inttoptr %pb_142 : i64 to !llvm.ptr
  %partd_146 = func.call @tp_desc(%sp_145, %ln_144) : (!llvm.ptr, i64) -> !d
  %partm_147 = builtin.unrealized_conversion_cast %partd_146 : !d to !m
  %part_148 = builtin.unrealized_conversion_cast %partm_147 : !m to !s
  trikeshed.yield %part_148 : !s
  }
  %sz_149 = trikeshed.size %all : !s
  %sz_150 = arith.index_cast %sz_149 : index to i64
  %ok_151 = arith.cmpi ule, %sz_150, %cap : i64
  %written_152 = scf.if %ok_151 -> (i64) {
  %into_153 = func.call @tp_desc(%out, %sz_150) : (!llvm.ptr, i64) -> !d
  %intom_154 = builtin.unrealized_conversion_cast %into_153 : !d to !m
  %end_155 = trikeshed.drain %all, %intom_154 : !s, !m -> index
  %end_156 = arith.index_cast %end_155 : index to i64
  scf.yield %end_156 : i64
    } else {
  %neg_157 = arith.subi %c0_i64, %sz_150 : i64
  scf.yield %neg_157 : i64
    }
  return %written_152 : i64
}

func.func private @nixfe_sp_peek(!llvm.ptr) -> i64
func.func private @nixfe_sp_str(!llvm.ptr, i64)
func.func private @nixfe_sp_push(!llvm.ptr)
func.func private @nixfe_sp_expr(!llvm.ptr)
func.func private @nixfe_sp_close(!llvm.ptr)

func.func private @tp_strloop(%ctx: !llvm.ptr, %hs0: i64) -> i64 {
  %c0_i64 = arith.constant 0 : i64
  %c1_i64 = arith.constant 1 : i64
  %c2_i64 = arith.constant 2 : i64
  %wl:2 = scf.while (%inter = %c0_i64, %hs = %hs0) : (i64, i64) -> (i64, i64) {
  %t_1 = func.call @nixfe_sp_peek(%ctx) : (!llvm.ptr) -> i64
  %iss_2 = arith.cmpi eq, %t_1, %c0_i64 : i64
  %isd_3 = arith.cmpi eq, %t_1, %c1_i64 : i64
  %go_4 = arith.ori %iss_2, %isd_3 : i1
  scf.condition(%go_4) %inter, %hs : i64, i64
  } do {
  ^bb0(%inter2: i64, %hs2: i64):
  %t2_5 = func.call @nixfe_sp_peek(%ctx) : (!llvm.ptr) -> i64
  %iss_6 = arith.cmpi eq, %t2_5, %c0_i64 : i64
  %u_7, %u_8 = scf.if %iss_6 -> (i64, i64) {
  func.call @nixfe_sp_str(%ctx, %c1_i64) : (!llvm.ptr, i64) -> ()
  scf.yield %inter2, %c1_i64 : i64, i64
    } else {
  func.call @nixfe_sp_expr(%ctx) : (!llvm.ptr) -> ()
  scf.yield %c1_i64, %hs2 : i64, i64
    }
  scf.yield %u_7, %u_8 : i64, i64
  }
  func.call @nixfe_sp_close(%ctx) : (!llvm.ptr) -> ()
  %hasi_9 = arith.cmpi ne, %wl#0, %c0_i64 : i64
  %hass_10 = arith.cmpi ne, %wl#1, %c0_i64 : i64
  %k1_11 = arith.select %hass_10, %c1_i64, %c0_i64 : i64
  %k_12 = arith.select %hasi_9, %c2_i64, %k1_11 : i64
  return %k_12 : i64
}

func.func @nixfe_ts_strparts(%ctx: !llvm.ptr) -> i64 {
  %c0_i64 = arith.constant 0 : i64
  %c1_i64 = arith.constant 1 : i64
  %c2_i64 = arith.constant 2 : i64
  %t0_1 = func.call @nixfe_sp_peek(%ctx) : (!llvm.ptr) -> i64
  %iss_2 = arith.cmpi eq, %t0_1, %c0_i64 : i64
  %k_3 = scf.if %iss_2 -> (i64) {
  func.call @nixfe_sp_str(%ctx, %c0_i64) : (!llvm.ptr, i64) -> ()
  %t1_4 = func.call @nixfe_sp_peek(%ctx) : (!llvm.ptr) -> i64
  %isc_5 = arith.cmpi eq, %t1_4, %c2_i64 : i64
  %kk_6 = scf.if %isc_5 -> (i64) {
  scf.yield %c1_i64 : i64
    } else {
  func.call @nixfe_sp_push(%ctx) : (!llvm.ptr) -> ()
  %ll_7 = func.call @tp_strloop(%ctx, %c0_i64) : (!llvm.ptr, i64) -> i64
  scf.yield %ll_7 : i64
    }
  scf.yield %kk_6 : i64
    } else {
  %ise_8 = arith.cmpi eq, %t0_1, %c2_i64 : i64
  %kk_9 = scf.if %ise_8 -> (i64) {
  scf.yield %c0_i64 : i64
    } else {
  %ll_10 = func.call @tp_strloop(%ctx, %c0_i64) : (!llvm.ptr, i64) -> i64
  scf.yield %ll_10 : i64
    }
  scf.yield %kk_9 : i64
    }
  return %k_3 : i64
}

func.func @nixfe_ts_path_kind(%hp: i64, %p: !llvm.ptr, %n: i64) -> i64 {
  %c0_i64 = arith.constant 0 : i64
  %c1_i64 = arith.constant 1 : i64
  %c2_i64 = arith.constant 2 : i64
  %c3_i64 = arith.constant 3 : i64
  %c4_i8 = arith.constant 47 : i8
  %c5_i8 = arith.constant 46 : i8
  %c6_index = arith.constant 0 : index
  %ish_1 = arith.cmpi ne, %hp, %c0_i64 : i64
  %kind_2 = scf.if %ish_1 -> (i64) {
  scf.yield %c1_i64 : i64
    } else {
  %hasn_3 = arith.cmpi ugt, %n, %c0_i64 : i64
  %r_4 = scf.if %hasn_3 -> (i64) {
  %litd_5 = func.call @tp_desc(%p, %n) : (!llvm.ptr, i64) -> !d
  %litm_6 = builtin.unrealized_conversion_cast %litd_5 : !d to !m
  %lit_7 = builtin.unrealized_conversion_cast %litm_6 : !m to !s
  %c0_8 = trikeshed.at %lit_7[%c6_index] : !s, index -> i8
  %sl_9 = arith.cmpi eq, %c0_8, %c4_i8 : i8
  %r_10 = scf.if %sl_9 -> (i64) {
  scf.yield %c2_i64 : i64
    } else {
  %dot_11 = arith.cmpi eq, %c0_8, %c5_i8 : i8
  %r_12 = scf.if %dot_11 -> (i64) {
  scf.yield %c0_i64 : i64
    } else {
  scf.yield %c3_i64 : i64
    }
  scf.yield %r_12 : i64
    }
  scf.yield %r_10 : i64
    } else {
  scf.yield %c0_i64 : i64
    }
  scf.yield %r_4 : i64
    }
  return %kind_2 : i64
}

memref.global "private" constant @tp_blob : memref<256xi8> = dense<"0x686f6d652070617468206c69746572616c7320617265206e6f7420706f727461626c652e20436f6e7369646572207265706c6163696e672070617468206c69746572616c20276162736f6c7574652070617468206c69746572616c7320617265206e6f7420706f727461626c652e20436f6e7369646572207265706c6163696e672070617468206c69746572616c202727206279206120737472696e672c2072656c617469766520706174682c206f7220706172616d6574657272656c61746976652070617468206c69746572616c2027272073686f756c64206265207072656669786564207769746820272e2720666f7220636c61726974793a20272e2f27">

memref.global "private" constant @tp_off : memref<6xi32> = dense<[0, 70, 144, 186, 209, 255]>

memref.global "private" constant @tp_len : memref<6xi32> = dense<[70, 74, 42, 23, 46, 1]>

func.func private @tp_bounds(%i: index) -> (index, index) {
  %og_1 = memref.get_global @tp_off : memref<6xi32>
  %lg_2 = memref.get_global @tp_len : memref<6xi32>
  %o32_3 = memref.load %og_1[%i] : memref<6xi32>
  %l32_4 = memref.load %lg_2[%i] : memref<6xi32>
  %oi_5 = arith.index_castui %o32_3 : i32 to index
  %li_6 = arith.index_castui %l32_4 : i32 to index
  return %oi_5, %li_6 : index, index
}

func.func @nixfe_ts_path_msg(%kind: i64, %p: !llvm.ptr, %n: i64, %into: !llvm.ptr, %cap: i64) -> i64 {
  %c0_i64 = arith.constant 0 : i64
  %c1_i64 = arith.constant 1 : i64
  %c2_i64 = arith.constant 3 : i64
  %c3_index = arith.constant 0 : index
  %c4_index = arith.constant 1 : index
  %c5_index = arith.constant 2 : index
  %c6_index = arith.constant 3 : index
  %c7_index = arith.constant 4 : index
  %c8_index = arith.constant 5 : index
  %ish_1 = arith.cmpi eq, %kind, %c1_i64 : i64
  %iss_2 = arith.cmpi eq, %kind, %c2_i64 : i64
  %bg_3 = memref.get_global @tp_blob : memref<256xi8>
  %blob_4 = trikeshed.text %bg_3 : memref<256xi8> -> !s
  %o0_5, %l0_6 = func.call @tp_bounds(%c3_index) : (index) -> (index, index)
  %o1_7, %l1_8 = func.call @tp_bounds(%c4_index) : (index) -> (index, index)
  %o2_9, %l2_10 = func.call @tp_bounds(%c5_index) : (index) -> (index, index)
  %o3_11, %l3_12 = func.call @tp_bounds(%c6_index) : (index) -> (index, index)
  %o4_13, %l4_14 = func.call @tp_bounds(%c7_index) : (index) -> (index, index)
  %o5_15, %l5_16 = func.call @tp_bounds(%c8_index) : (index) -> (index, index)
  %p0stA_17 = arith.select %ish_1, %o0_5, %o1_7 : index
  %p0st_18 = arith.select %iss_2, %o3_11, %p0stA_17 : index
  %p0lnA_19 = arith.select %ish_1, %l0_6, %l1_8 : index
  %p0ln_20 = arith.select %iss_2, %l3_12, %p0lnA_19 : index
  %p0_21 = trikeshed.slice %blob_4[%p0st_18, %p0ln_20] : !s -> !s
  %p1d_22 = func.call @tp_desc(%p, %n) : (!llvm.ptr, i64) -> !d
  %p1m_23 = builtin.unrealized_conversion_cast %p1d_22 : !d to !m
  %p1_24 = builtin.unrealized_conversion_cast %p1m_23 : !m to !s
  %p2st_25 = arith.select %iss_2, %o4_13, %o2_9 : index
  %p2ln_26 = arith.select %iss_2, %l4_14, %l2_10 : index
  %p2_27 = trikeshed.slice %blob_4[%p2st_25, %p2ln_26] : !s -> !s
  %p3ln_28 = arith.select %iss_2, %n, %c0_i64 : i64
  %p3d_29 = func.call @tp_desc(%p, %p3ln_28) : (!llvm.ptr, i64) -> !d
  %p3m_30 = builtin.unrealized_conversion_cast %p3d_29 : !d to !m
  %p3_31 = builtin.unrealized_conversion_cast %p3m_30 : !m to !s
  %p4ln_32 = arith.select %iss_2, %l5_16, %c3_index : index
  %p4_33 = trikeshed.slice %blob_4[%o5_15, %p4ln_32] : !s -> !s
  %all_34 = trikeshed.combine %p0_21, %p1_24, %p2_27, %p3_31, %p4_33 : !s, !s, !s, !s, !s -> !s
  %sz_35 = trikeshed.size %all_34 : !s
  %sz_36 = arith.index_cast %sz_35 : index to i64
  %ok_37 = arith.cmpi ule, %sz_36, %cap : i64
  %written_38 = scf.if %ok_37 -> (i64) {
  %into_39 = func.call @tp_desc(%into, %sz_36) : (!llvm.ptr, i64) -> !d
  %intom_40 = builtin.unrealized_conversion_cast %into_39 : !d to !m
  %end_41 = trikeshed.drain %all_34, %intom_40 : !s, !m -> index
  %end_42 = arith.index_cast %end_41 : index to i64
  scf.yield %end_42 : i64
    } else {
  %neg_43 = arith.subi %c0_i64, %sz_36 : i64
  scf.yield %neg_43 : i64
    }
  return %written_38 : i64
}

func.func @nixfe_ts_path_home(%home: !llvm.ptr, %hn: i64, %p: !llvm.ptr, %n: i64, %into: !llvm.ptr, %cap: i64) -> i64 {
  %c0_i64 = arith.constant 0 : i64
  %c1_i64 = arith.constant 1 : i64
  %c2_index = arith.constant 0 : index
  %c3_index = arith.constant 1 : index
  %hwd_1 = func.call @tp_desc(%home, %hn) : (!llvm.ptr, i64) -> !d
  %hwm_2 = builtin.unrealized_conversion_cast %hwd_1 : !d to !m
  %hw_3 = builtin.unrealized_conversion_cast %hwm_2 : !m to !s
  %hasn_4 = arith.cmpi ugt, %n, %c0_i64 : i64
  %st_5 = arith.select %hasn_4, %c3_index, %c2_index : index
  %nm1_6 = arith.subi %n, %c1_i64 : i64
  %nm1i_7 = arith.index_cast %nm1_6 : i64 to index
  %ln_8 = arith.select %hasn_4, %nm1i_7, %c2_index : index
  %litd_9 = func.call @tp_desc(%p, %n) : (!llvm.ptr, i64) -> !d
  %litm_10 = builtin.unrealized_conversion_cast %litd_9 : !d to !m
  %lit_11 = builtin.unrealized_conversion_cast %litm_10 : !m to !s
  %rest_12 = trikeshed.slice %lit_11[%st_5, %ln_8] : !s -> !s
  %all_13 = trikeshed.combine %hw_3, %rest_12 : !s, !s -> !s
  %sz_14 = trikeshed.size %all_13 : !s
  %sz_15 = arith.index_cast %sz_14 : index to i64
  %ok_16 = arith.cmpi ule, %sz_15, %cap : i64
  %written_17 = scf.if %ok_16 -> (i64) {
  %into_18 = func.call @tp_desc(%into, %sz_15) : (!llvm.ptr, i64) -> !d
  %intom_19 = builtin.unrealized_conversion_cast %into_18 : !d to !m
  %end_20 = trikeshed.drain %all_13, %intom_19 : !s, !m -> index
  %end_21 = arith.index_cast %end_20 : index to i64
  scf.yield %end_21 : i64
    } else {
  %neg_22 = arith.subi %c0_i64, %sz_15 : i64
  scf.yield %neg_22 : i64
    }
  return %written_17 : i64
}

// ---- the part loops of an indented string and of a path (parseSimple's T_IND_STRING_OPEN and T_PATH arms): the
// same driver as string_parts' (tp_strloop: text and '${' parts until neither comes, then the close), the bridge's
// mode choosing the text token, where a part goes and the close (T_IND_STRING_CLOSE / T_PATH_END, taken).
func.func @nixfe_ts_partloop(%ctx: !llvm.ptr) -> i64 {
  %c0_i64 = arith.constant 0 : i64
  %k = func.call @tp_strloop(%ctx, %c0_i64) : (!llvm.ptr, i64) -> i64
  return %k : i64
}

// ---- makePath's text: the home path (nixfe_ts_path_home) for kind 1; otherwise the canonical path
// (CanonPath.mlir's walk) of the literal (kind 2, absolute) or of the base directory then the literal, and the
// literal's trailing '/' kept when it has more than one byte.  `into` has room for home + base + literal + 2.
func.func private @nixfe_ts_canonpath(!llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64) -> i64

func.func @nixfe_ts_path_text(%kind: i64, %home: !llvm.ptr, %hn: i64, %base: !llvm.ptr, %bn: i64, %p: !llvm.ptr,
                              %n: i64, %into: !llvm.ptr, %cap: i64) -> i64 {
  %c0_i64 = arith.constant 0 : i64
  %c1_i64 = arith.constant 1 : i64
  %c2_i64 = arith.constant 2 : i64
  %slash = arith.constant 47 : i8
  %ish = arith.cmpi eq, %kind, %c1_i64 : i64
  %w = scf.if %ish -> (i64) {
    %h = func.call @nixfe_ts_path_home(%home, %hn, %p, %n, %into, %cap) : (!llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64) -> i64
    scf.yield %h : i64
  } else {
    %abs = arith.cmpi eq, %kind, %c2_i64 : i64
    %ap = arith.select %abs, %p, %base : !llvm.ptr
    %an = arith.select %abs, %n, %bn : i64
    %bl = arith.select %abs, %c0_i64, %n : i64
    %cw = func.call @nixfe_ts_canonpath(%ap, %an, %p, %bl, %into, %c0_i64) : (!llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64) -> i64
    %more = arith.cmpi ugt, %n, %c1_i64 : i64
    %t = scf.if %more -> (i64) {
      %litd = func.call @tp_desc(%p, %n) : (!llvm.ptr, i64) -> !d
      %litm = builtin.unrealized_conversion_cast %litd : !d to !m
      %lit = builtin.unrealized_conversion_cast %litm : !m to !s
      %nm1 = arith.subi %n, %c1_i64 : i64
      %li = arith.index_cast %nm1 : i64 to index
      %last = trikeshed.at %lit[%li] : !s, index -> i8
      %sl = arith.cmpi eq, %last, %slash : i8
      %one = arith.extui %sl : i1 to i64
      scf.yield %one : i64
    } else {
      scf.yield %c0_i64 : i64
    }
    %trail = arith.cmpi ne, %t, %c0_i64 : i64
    scf.if %trail {
      %cw1 = arith.addi %cw, %c1_i64 : i64
      %od = func.call @tp_desc(%into, %cw1) : (!llvm.ptr, i64) -> !d
      %om = builtin.unrealized_conversion_cast %od : !d to !m
      %wi = arith.index_cast %cw : i64 to index
      memref.store %slash, %om[%wi] : !m
    }
    %all = arith.addi %cw, %t : i64
    scf.yield %all : i64
  }
  return %w : i64
}

// ---- the cursed `or` warning (Nix's ExprCall::warnIfCursedOr) ----
//   nixfe_ts_cursed(src, from, to, name, nn, line, col, out, cap) -> its length: "at NAME:LINE:COL: This expression
//     uses `or` ...:\n    (TEXT)\nGive feedback at ...", TEXT the expression's bytes [from, to) with its lines joined by
//     '\n' (getSnippetUpTo: a CR before an LF dropped, a lone CR an LF); at most cap bytes of it written (drainText's protocol).
// "at " 0, ":" 3, ": This ... meaning:\n    (" 4..181, ")\nGive feedback ..." 181..239
llvm.mlir.global internal constant @tp_cursed("at :: This expression uses `or` as an identifier in a way that will change in a future Nix release.\0AWrap this entire expression in parentheses to preserve its current meaning:\0A    ()\0AGive feedback at https://github.com/NixOS/nix/pull/11121") {addr_space = 0 : i32}

// byte b at out[w] when w < cap: w + 1
func.func private @tp_putb(%out: !llvm.ptr, %cap: i64, %w: i64, %b: i8) -> i64 {
  %c1 = arith.constant 1 : i64
  %room = arith.cmpi ult, %w, %cap : i64
  scf.if %room {
    %q = llvm.getelementptr %out[%w] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    llvm.store %b, %q : i8, !llvm.ptr
  }
  %w1 = arith.addi %w, %c1 : i64
  return %w1 : i64
}
// bytes [from, to) of p at out[w0...] (with lines, a CR before an LF dropped and a lone CR an LF): the next w
func.func private @tp_puts(%out: !llvm.ptr, %cap: i64, %w0: i64, %p: !llvm.ptr, %from: i64, %to: i64, %lines: i1) -> i64 {
  %c1 = arith.constant 1 : i64
  %cr = arith.constant 13 : i8
  %lf = arith.constant 10 : i8
  %no = arith.constant false
  %r:2 = scf.while (%i = %from, %w = %w0) : (i64, i64) -> (i64, i64) {
    %more = arith.cmpi ult, %i, %to : i64
    scf.condition(%more) %i, %w : i64, i64
  } do {
  ^bb0(%i1: i64, %w1: i64):
    %q = llvm.getelementptr %p[%i1] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %b = llvm.load %q : !llvm.ptr -> i8
    %i2 = arith.addi %i1, %c1 : i64
    %iscr0 = arith.cmpi eq, %b, %cr : i8
    %iscr = arith.andi %iscr0, %lines : i1
    %in = arith.cmpi ult, %i2, %to : i64
    %chk = arith.andi %iscr, %in : i1
    %crlf = scf.if %chk -> (i1) {
      %q2 = llvm.getelementptr %p[%i2] : (!llvm.ptr, i64) -> !llvm.ptr, i8
      %b2 = llvm.load %q2 : !llvm.ptr -> i8
      %l = arith.cmpi eq, %b2, %lf : i8
      scf.yield %l : i1
    } else {
      scf.yield %no : i1
    }
    %wb = arith.select %iscr, %lf, %b : i8
    %w2 = scf.if %crlf -> (i64) {
      scf.yield %w1 : i64
    } else {
      %w3 = func.call @tp_putb(%out, %cap, %w1, %wb) : (!llvm.ptr, i64, i64, i8) -> i64
      scf.yield %w3 : i64
    }
    scf.yield %i2, %w2 : i64, i64
  }
  return %r#1 : i64
}
// v's decimal digits at out[w0...]: the next w
func.func private @tp_putu(%out: !llvm.ptr, %cap: i64, %w0: i64, %v: i64) -> i64 {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c10 = arith.constant 10 : i64
  %c48 = arith.constant 48 : i64
  %top = scf.while (%x = %c1) : (i64) -> i64 {
    %x10 = arith.muli %x, %c10 : i64
    %le = arith.cmpi ule, %x10, %v : i64
    scf.condition(%le) %x : i64
  } do {
  ^bb0(%x1: i64):
    %x2 = arith.muli %x1, %c10 : i64
    scf.yield %x2 : i64
  }
  %r:2 = scf.while (%pw = %top, %w = %w0) : (i64, i64) -> (i64, i64) {
    %more = arith.cmpi ugt, %pw, %c0 : i64
    scf.condition(%more) %pw, %w : i64, i64
  } do {
  ^bb0(%pw1: i64, %w1: i64):
    %q = arith.divui %v, %pw1 : i64
    %d = arith.remui %q, %c10 : i64
    %ch = arith.addi %d, %c48 : i64
    %b = arith.trunci %ch : i64 to i8
    %w2 = func.call @tp_putb(%out, %cap, %w1, %b) : (!llvm.ptr, i64, i64, i8) -> i64
    %pw2 = arith.divui %pw1, %c10 : i64
    scf.yield %pw2, %w2 : i64, i64
  }
  return %r#1 : i64
}
func.func @nixfe_ts_cursed(%src: !llvm.ptr, %from: i64, %to: i64, %name: !llvm.ptr, %nn: i64, %line: i64, %col: i64, %out: !llvm.ptr, %cap: i64) -> i64 {
  %c0 = arith.constant 0 : i64
  %c3 = arith.constant 3 : i64
  %c4 = arith.constant 4 : i64
  %c181 = arith.constant 181 : i64
  %c239 = arith.constant 239 : i64
  %yes = arith.constant true
  %no = arith.constant false
  %m = llvm.mlir.addressof @tp_cursed : !llvm.ptr
  %w1 = func.call @tp_puts(%out, %cap, %c0, %m, %c0, %c3, %no) : (!llvm.ptr, i64, i64, !llvm.ptr, i64, i64, i1) -> i64
  %w2 = func.call @tp_puts(%out, %cap, %w1, %name, %c0, %nn, %no) : (!llvm.ptr, i64, i64, !llvm.ptr, i64, i64, i1) -> i64
  %w3 = func.call @tp_puts(%out, %cap, %w2, %m, %c3, %c4, %no) : (!llvm.ptr, i64, i64, !llvm.ptr, i64, i64, i1) -> i64
  %w4 = func.call @tp_putu(%out, %cap, %w3, %line) : (!llvm.ptr, i64, i64, i64) -> i64
  %w5 = func.call @tp_puts(%out, %cap, %w4, %m, %c3, %c4, %no) : (!llvm.ptr, i64, i64, !llvm.ptr, i64, i64, i1) -> i64
  %w6 = func.call @tp_putu(%out, %cap, %w5, %col) : (!llvm.ptr, i64, i64, i64) -> i64
  %w7 = func.call @tp_puts(%out, %cap, %w6, %m, %c4, %c181, %no) : (!llvm.ptr, i64, i64, !llvm.ptr, i64, i64, i1) -> i64
  %w8 = func.call @tp_puts(%out, %cap, %w7, %src, %from, %to, %yes) : (!llvm.ptr, i64, i64, !llvm.ptr, i64, i64, i1) -> i64
  %w9 = func.call @tp_puts(%out, %cap, %w8, %m, %c181, %c239, %no) : (!llvm.ptr, i64, i64, !llvm.ptr, i64, i64, i1) -> i64
  return %w9 : i64
}

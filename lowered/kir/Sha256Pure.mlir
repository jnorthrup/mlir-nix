// TrikeShed's SHA-256 (src/commonMain/kotlin/borg/trikeshed/job/Sha256Pure.kt: the object Sha256Pure and the class Sha256) in
// kir, as TrikeShed's compiler plugin (src/kirPlugin) imports it, and nothing written by hand below this line:
//   kotlinc -Xplugin=<the plugin> -P plugin:borg.trikeshed.kir:out=kir.mlir Sha256Pure.kt
// without the module around it.  Import it again when the Kotlin changes: nothing here notices.  Its caller is
// lowered/nixstore/Sha256Kir.mlir.

  kir.class @"borg.trikeshed.job.Sha256Pure" ["kotlin.Any"] {
  kir.func @"borg.trikeshed.job.Sha256Pure.<init>()" (!kir.type<"borg.trikeshed.job.Sha256Pure">) -> !kir.type<"kotlin.Unit"> attributes {access = "private"} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256Pure">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256Pure">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const 64 : i32 -> !kir.type<"kotlin.Int">
    kir.set_field "borg.trikeshed.job.Sha256Pure.K_SIZE" %v0, %v2 : !kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">
    %v3 = kir.const 1116352408 : i32 -> !kir.type<"kotlin.Int">
    %v4 = kir.call "kotlin.Int.toInt()"(%v3) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v5 = kir.const 1899447441 : i32 -> !kir.type<"kotlin.Int">
    %v6 = kir.call "kotlin.Int.toInt()"(%v5) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v7 = kir.const 3049323471 : i64 -> !kir.type<"kotlin.Long">
    %v8 = kir.call "kotlin.Long.toInt()"(%v7) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v9 = kir.const 3921009573 : i64 -> !kir.type<"kotlin.Long">
    %v10 = kir.call "kotlin.Long.toInt()"(%v9) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v11 = kir.const 961987163 : i32 -> !kir.type<"kotlin.Int">
    %v12 = kir.call "kotlin.Int.toInt()"(%v11) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v13 = kir.const 1508970993 : i32 -> !kir.type<"kotlin.Int">
    %v14 = kir.call "kotlin.Int.toInt()"(%v13) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v15 = kir.const 2453635748 : i64 -> !kir.type<"kotlin.Long">
    %v16 = kir.call "kotlin.Long.toInt()"(%v15) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v17 = kir.const 2870763221 : i64 -> !kir.type<"kotlin.Long">
    %v18 = kir.call "kotlin.Long.toInt()"(%v17) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v19 = kir.const 3624381080 : i64 -> !kir.type<"kotlin.Long">
    %v20 = kir.call "kotlin.Long.toInt()"(%v19) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v21 = kir.const 310598401 : i32 -> !kir.type<"kotlin.Int">
    %v22 = kir.call "kotlin.Int.toInt()"(%v21) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v23 = kir.const 607225278 : i32 -> !kir.type<"kotlin.Int">
    %v24 = kir.call "kotlin.Int.toInt()"(%v23) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v25 = kir.const 1426881987 : i32 -> !kir.type<"kotlin.Int">
    %v26 = kir.call "kotlin.Int.toInt()"(%v25) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v27 = kir.const 1925078388 : i32 -> !kir.type<"kotlin.Int">
    %v28 = kir.call "kotlin.Int.toInt()"(%v27) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v29 = kir.const 2162078206 : i64 -> !kir.type<"kotlin.Long">
    %v30 = kir.call "kotlin.Long.toInt()"(%v29) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v31 = kir.const 2614888103 : i64 -> !kir.type<"kotlin.Long">
    %v32 = kir.call "kotlin.Long.toInt()"(%v31) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v33 = kir.const 3248222580 : i64 -> !kir.type<"kotlin.Long">
    %v34 = kir.call "kotlin.Long.toInt()"(%v33) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v35 = kir.const 3835390401 : i64 -> !kir.type<"kotlin.Long">
    %v36 = kir.call "kotlin.Long.toInt()"(%v35) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v37 = kir.const 4022224774 : i64 -> !kir.type<"kotlin.Long">
    %v38 = kir.call "kotlin.Long.toInt()"(%v37) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v39 = kir.const 264347078 : i32 -> !kir.type<"kotlin.Int">
    %v40 = kir.call "kotlin.Int.toInt()"(%v39) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v41 = kir.const 604807628 : i32 -> !kir.type<"kotlin.Int">
    %v42 = kir.call "kotlin.Int.toInt()"(%v41) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v43 = kir.const 770255983 : i32 -> !kir.type<"kotlin.Int">
    %v44 = kir.call "kotlin.Int.toInt()"(%v43) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v45 = kir.const 1249150122 : i32 -> !kir.type<"kotlin.Int">
    %v46 = kir.call "kotlin.Int.toInt()"(%v45) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v47 = kir.const 1555081692 : i32 -> !kir.type<"kotlin.Int">
    %v48 = kir.call "kotlin.Int.toInt()"(%v47) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v49 = kir.const 1996064986 : i32 -> !kir.type<"kotlin.Int">
    %v50 = kir.call "kotlin.Int.toInt()"(%v49) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v51 = kir.const 2554220882 : i64 -> !kir.type<"kotlin.Long">
    %v52 = kir.call "kotlin.Long.toInt()"(%v51) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v53 = kir.const 2821834349 : i64 -> !kir.type<"kotlin.Long">
    %v54 = kir.call "kotlin.Long.toInt()"(%v53) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v55 = kir.const 2952996808 : i64 -> !kir.type<"kotlin.Long">
    %v56 = kir.call "kotlin.Long.toInt()"(%v55) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v57 = kir.const 3210313671 : i64 -> !kir.type<"kotlin.Long">
    %v58 = kir.call "kotlin.Long.toInt()"(%v57) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v59 = kir.const 3336571891 : i64 -> !kir.type<"kotlin.Long">
    %v60 = kir.call "kotlin.Long.toInt()"(%v59) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v61 = kir.const 3584528711 : i64 -> !kir.type<"kotlin.Long">
    %v62 = kir.call "kotlin.Long.toInt()"(%v61) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v63 = kir.const 113926993 : i32 -> !kir.type<"kotlin.Int">
    %v64 = kir.call "kotlin.Int.toInt()"(%v63) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v65 = kir.const 338241895 : i32 -> !kir.type<"kotlin.Int">
    %v66 = kir.call "kotlin.Int.toInt()"(%v65) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v67 = kir.const 666307205 : i32 -> !kir.type<"kotlin.Int">
    %v68 = kir.call "kotlin.Int.toInt()"(%v67) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v69 = kir.const 773529912 : i32 -> !kir.type<"kotlin.Int">
    %v70 = kir.call "kotlin.Int.toInt()"(%v69) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v71 = kir.const 1294757372 : i32 -> !kir.type<"kotlin.Int">
    %v72 = kir.call "kotlin.Int.toInt()"(%v71) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v73 = kir.const 1396182291 : i32 -> !kir.type<"kotlin.Int">
    %v74 = kir.call "kotlin.Int.toInt()"(%v73) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v75 = kir.const 1695183700 : i32 -> !kir.type<"kotlin.Int">
    %v76 = kir.call "kotlin.Int.toInt()"(%v75) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v77 = kir.const 1986661051 : i32 -> !kir.type<"kotlin.Int">
    %v78 = kir.call "kotlin.Int.toInt()"(%v77) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v79 = kir.const 2177026350 : i64 -> !kir.type<"kotlin.Long">
    %v80 = kir.call "kotlin.Long.toInt()"(%v79) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v81 = kir.const 2456956037 : i64 -> !kir.type<"kotlin.Long">
    %v82 = kir.call "kotlin.Long.toInt()"(%v81) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v83 = kir.const 2730485921 : i64 -> !kir.type<"kotlin.Long">
    %v84 = kir.call "kotlin.Long.toInt()"(%v83) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v85 = kir.const 2820302411 : i64 -> !kir.type<"kotlin.Long">
    %v86 = kir.call "kotlin.Long.toInt()"(%v85) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v87 = kir.const 3259730800 : i64 -> !kir.type<"kotlin.Long">
    %v88 = kir.call "kotlin.Long.toInt()"(%v87) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v89 = kir.const 3345764771 : i64 -> !kir.type<"kotlin.Long">
    %v90 = kir.call "kotlin.Long.toInt()"(%v89) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v91 = kir.const 3516065817 : i64 -> !kir.type<"kotlin.Long">
    %v92 = kir.call "kotlin.Long.toInt()"(%v91) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v93 = kir.const 3600352804 : i64 -> !kir.type<"kotlin.Long">
    %v94 = kir.call "kotlin.Long.toInt()"(%v93) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v95 = kir.const 4094571909 : i64 -> !kir.type<"kotlin.Long">
    %v96 = kir.call "kotlin.Long.toInt()"(%v95) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v97 = kir.const 275423344 : i32 -> !kir.type<"kotlin.Int">
    %v98 = kir.call "kotlin.Int.toInt()"(%v97) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v99 = kir.const 430227734 : i32 -> !kir.type<"kotlin.Int">
    %v100 = kir.call "kotlin.Int.toInt()"(%v99) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v101 = kir.const 506948616 : i32 -> !kir.type<"kotlin.Int">
    %v102 = kir.call "kotlin.Int.toInt()"(%v101) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v103 = kir.const 659060556 : i32 -> !kir.type<"kotlin.Int">
    %v104 = kir.call "kotlin.Int.toInt()"(%v103) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v105 = kir.const 883997877 : i32 -> !kir.type<"kotlin.Int">
    %v106 = kir.call "kotlin.Int.toInt()"(%v105) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v107 = kir.const 958139571 : i32 -> !kir.type<"kotlin.Int">
    %v108 = kir.call "kotlin.Int.toInt()"(%v107) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v109 = kir.const 1322822218 : i32 -> !kir.type<"kotlin.Int">
    %v110 = kir.call "kotlin.Int.toInt()"(%v109) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v111 = kir.const 1537002063 : i32 -> !kir.type<"kotlin.Int">
    %v112 = kir.call "kotlin.Int.toInt()"(%v111) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v113 = kir.const 1747873779 : i32 -> !kir.type<"kotlin.Int">
    %v114 = kir.call "kotlin.Int.toInt()"(%v113) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v115 = kir.const 1955562222 : i32 -> !kir.type<"kotlin.Int">
    %v116 = kir.call "kotlin.Int.toInt()"(%v115) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v117 = kir.const 2024104815 : i32 -> !kir.type<"kotlin.Int">
    %v118 = kir.call "kotlin.Int.toInt()"(%v117) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v119 = kir.const 2227730452 : i64 -> !kir.type<"kotlin.Long">
    %v120 = kir.call "kotlin.Long.toInt()"(%v119) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v121 = kir.const 2361852424 : i64 -> !kir.type<"kotlin.Long">
    %v122 = kir.call "kotlin.Long.toInt()"(%v121) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v123 = kir.const 2428436474 : i64 -> !kir.type<"kotlin.Long">
    %v124 = kir.call "kotlin.Long.toInt()"(%v123) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v125 = kir.const 2756734187 : i64 -> !kir.type<"kotlin.Long">
    %v126 = kir.call "kotlin.Long.toInt()"(%v125) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v127 = kir.const 3204031479 : i64 -> !kir.type<"kotlin.Long">
    %v128 = kir.call "kotlin.Long.toInt()"(%v127) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v129 = kir.const 3329325298 : i64 -> !kir.type<"kotlin.Long">
    %v130 = kir.call "kotlin.Long.toInt()"(%v129) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v131 = kir.vararg %v4, %v6, %v8, %v10, %v12, %v14, %v16, %v18, %v20, %v22, %v24, %v26, %v28, %v30, %v32, %v34, %v36, %v38, %v40, %v42, %v44, %v46, %v48, %v50, %v52, %v54, %v56, %v58, %v60, %v62, %v64, %v66, %v68, %v70, %v72, %v74, %v76, %v78, %v80, %v82, %v84, %v86, %v88, %v90, %v92, %v94, %v96, %v98, %v100, %v102, %v104, %v106, %v108, %v110, %v112, %v114, %v116, %v118, %v120, %v122, %v124, %v126, %v128, %v130 : !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.IntArray">
    %v132 = kir.call "kotlin.intArrayOf(kotlin.IntArray)"(%v131) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.IntArray">
    kir.set_field "borg.trikeshed.job.Sha256Pure.K" %v0, %v132 : !kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.IntArray">
    %v133 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v134 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v134 : !kir.type<"kotlin.Unit">
  }
    kir.field "K_SIZE" : !kir.type<"kotlin.Int"> {final}
    kir.field "K" : !kir.type<"kotlin.IntArray"> {final}
  kir.func @"borg.trikeshed.job.Sha256Pure.<get-K>()" (!kir.type<"borg.trikeshed.job.Sha256Pure">) -> !kir.type<"kotlin.IntArray"> attributes {access = "private", default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256Pure">):
    %v1 = kir.get_field "borg.trikeshed.job.Sha256Pure.K" %v0 : !kir.type<"borg.trikeshed.job.Sha256Pure"> -> !kir.type<"kotlin.IntArray">
    kir.return %v1 : !kir.type<"kotlin.IntArray">
  }
  kir.func @"borg.trikeshed.job.Sha256Pure.digest(kotlin.ByteArray)" (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.ByteArray">) -> !kir.type<"kotlin.ByteArray"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256Pure">, %v1: !kir.type<"kotlin.ByteArray">):
    %v2 = kir.call "borg.trikeshed.job.Sha256.<init>()"() : () -> !kir.type<"borg.trikeshed.job.Sha256">
    %v3 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v4 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v5 = kir.const 6 : i32 -> !kir.type<"kotlin.Int">
    %v6 = kir.const unit -> !kir.type<"kotlin.Any?">
    %v7 = kir.call "borg.trikeshed.job.Sha256.update$default(borg.trikeshed.job.Sha256,kotlin.ByteArray,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)"(%v2, %v1, %v3, %v4, %v5, %v6) : (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Any?">) -> !kir.type<"borg.trikeshed.job.Sha256">
    %v8 = kir.call "borg.trikeshed.job.Sha256.digest()"(%v7) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray">
    kir.return %v8 : !kir.type<"kotlin.ByteArray">
  }
  kir.func @"borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)" (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256Pure">, %v1: !kir.type<"kotlin.Int">, %v2: !kir.type<"kotlin.Int">):
    %v3 = kir.call "kotlin.Int.ushr(kotlin.Int)"(%v1, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v4 = kir.const 32 : i32 -> !kir.type<"kotlin.Int">
    %v5 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v4, %v2) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
    %v6 = kir.call "kotlin.Int.shl(kotlin.Int)"(%v1, %v5) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v7 = kir.call "kotlin.Int.or(kotlin.Int)"(%v3, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    kir.return %v7 : !kir.type<"kotlin.Int">
  }
  kir.func @"borg.trikeshed.job.Sha256Pure.compress(kotlin.IntArray,kotlin.IntArray,kotlin.ByteArray,kotlin.Int)" (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.IntArray">, !kir.type<"kotlin.IntArray">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256Pure">, %v1: !kir.type<"kotlin.IntArray">, %v2: !kir.type<"kotlin.IntArray">, %v3: !kir.type<"kotlin.ByteArray">, %v4: !kir.type<"kotlin.Int">):
    %v5 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v6 = kir.const 16 : i32 -> !kir.type<"kotlin.Int">
    %v7 = kir.call "kotlin.ranges.until(kotlin.Int,kotlin.Int)"(%v5, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange">
    %v8 = kir.call "kotlin.ranges.IntRange.iterator()"(%v7) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v9 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v10 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v8) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v10 : !kir.type<"kotlin.Boolean">
    } body {
      %v11 = kir.call "kotlin.collections.IntIterator.next()"(%v8) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v12 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
      %v13 = kir.call "kotlin.Int.times(kotlin.Int)"(%v11, %v12) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
      %v14 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v4, %v13) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v15 = kir.call "kotlin.ByteArray.get(kotlin.Int)"(%v3, %v14) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Byte"> {origin = "GET_ARRAY_ELEMENT"}
      %v16 = kir.call "kotlin.Byte.toInt()"(%v15) : (!kir.type<"kotlin.Byte">) -> !kir.type<"kotlin.Int">
      %v17 = kir.const 255 : i32 -> !kir.type<"kotlin.Int">
      %v18 = kir.call "kotlin.Int.and(kotlin.Int)"(%v16, %v17) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v19 = kir.const 24 : i32 -> !kir.type<"kotlin.Int">
      %v20 = kir.call "kotlin.Int.shl(kotlin.Int)"(%v18, %v19) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v21 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
      %v22 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v14, %v21) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v23 = kir.call "kotlin.ByteArray.get(kotlin.Int)"(%v3, %v22) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Byte"> {origin = "GET_ARRAY_ELEMENT"}
      %v24 = kir.call "kotlin.Byte.toInt()"(%v23) : (!kir.type<"kotlin.Byte">) -> !kir.type<"kotlin.Int">
      %v25 = kir.const 255 : i32 -> !kir.type<"kotlin.Int">
      %v26 = kir.call "kotlin.Int.and(kotlin.Int)"(%v24, %v25) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v27 = kir.const 16 : i32 -> !kir.type<"kotlin.Int">
      %v28 = kir.call "kotlin.Int.shl(kotlin.Int)"(%v26, %v27) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v29 = kir.call "kotlin.Int.or(kotlin.Int)"(%v20, %v28) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v30 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v31 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v14, %v30) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v32 = kir.call "kotlin.ByteArray.get(kotlin.Int)"(%v3, %v31) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Byte"> {origin = "GET_ARRAY_ELEMENT"}
      %v33 = kir.call "kotlin.Byte.toInt()"(%v32) : (!kir.type<"kotlin.Byte">) -> !kir.type<"kotlin.Int">
      %v34 = kir.const 255 : i32 -> !kir.type<"kotlin.Int">
      %v35 = kir.call "kotlin.Int.and(kotlin.Int)"(%v33, %v34) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v36 = kir.const 8 : i32 -> !kir.type<"kotlin.Int">
      %v37 = kir.call "kotlin.Int.shl(kotlin.Int)"(%v35, %v36) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v38 = kir.call "kotlin.Int.or(kotlin.Int)"(%v29, %v37) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v39 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
      %v40 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v14, %v39) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v41 = kir.call "kotlin.ByteArray.get(kotlin.Int)"(%v3, %v40) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Byte"> {origin = "GET_ARRAY_ELEMENT"}
      %v42 = kir.call "kotlin.Byte.toInt()"(%v41) : (!kir.type<"kotlin.Byte">) -> !kir.type<"kotlin.Int">
      %v43 = kir.const 255 : i32 -> !kir.type<"kotlin.Int">
      %v44 = kir.call "kotlin.Int.and(kotlin.Int)"(%v42, %v43) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v45 = kir.call "kotlin.Int.or(kotlin.Int)"(%v38, %v44) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v46 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v2, %v11, %v45) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    }
    %v47 = kir.const 16 : i32 -> !kir.type<"kotlin.Int">
    %v48 = kir.const 64 : i32 -> !kir.type<"kotlin.Int">
    %v49 = kir.call "kotlin.ranges.until(kotlin.Int,kotlin.Int)"(%v47, %v48) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange">
    %v50 = kir.call "kotlin.ranges.IntRange.iterator()"(%v49) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v51 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v52 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v50) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v52 : !kir.type<"kotlin.Boolean">
    } body {
      %v53 = kir.call "kotlin.collections.IntIterator.next()"(%v50) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v54 = kir.const 15 : i32 -> !kir.type<"kotlin.Int">
      %v55 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v53, %v54) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v56 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v2, %v55) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v57 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
      %v58 = kir.call "borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)"(%v0, %v56, %v57) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v59 = kir.const 15 : i32 -> !kir.type<"kotlin.Int">
      %v60 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v53, %v59) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v61 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v2, %v60) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v62 = kir.const 18 : i32 -> !kir.type<"kotlin.Int">
      %v63 = kir.call "borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)"(%v0, %v61, %v62) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v64 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v58, %v63) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v65 = kir.const 15 : i32 -> !kir.type<"kotlin.Int">
      %v66 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v53, %v65) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v67 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v2, %v66) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v68 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
      %v69 = kir.call "kotlin.Int.ushr(kotlin.Int)"(%v67, %v68) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v70 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v64, %v69) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v71 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v72 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v53, %v71) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v73 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v2, %v72) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v74 = kir.const 17 : i32 -> !kir.type<"kotlin.Int">
      %v75 = kir.call "borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)"(%v0, %v73, %v74) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v76 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v77 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v53, %v76) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v78 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v2, %v77) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v79 = kir.const 19 : i32 -> !kir.type<"kotlin.Int">
      %v80 = kir.call "borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)"(%v0, %v78, %v79) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v81 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v75, %v80) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v82 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v83 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v53, %v82) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v84 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v2, %v83) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v85 = kir.const 10 : i32 -> !kir.type<"kotlin.Int">
      %v86 = kir.call "kotlin.Int.ushr(kotlin.Int)"(%v84, %v85) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v87 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v81, %v86) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v88 = kir.const 16 : i32 -> !kir.type<"kotlin.Int">
      %v89 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v53, %v88) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v90 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v2, %v89) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v91 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v90, %v70) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v92 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
      %v93 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v53, %v92) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v94 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v2, %v93) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v95 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v91, %v94) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v96 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v95, %v87) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v97 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v2, %v53, %v96) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    }
    %v98 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v99 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v98) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v100 = kir.cell %v99 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v101 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v102 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v101) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v103 = kir.cell %v102 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v104 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v105 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v104) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v106 = kir.cell %v105 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v107 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v108 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v107) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v109 = kir.cell %v108 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v110 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v111 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v110) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v112 = kir.cell %v111 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v113 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v114 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v113) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v115 = kir.cell %v114 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v116 = kir.const 6 : i32 -> !kir.type<"kotlin.Int">
    %v117 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v116) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v118 = kir.cell %v117 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v119 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    %v120 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v119) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
    %v121 = kir.cell %v120 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v122 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v123 = kir.const 64 : i32 -> !kir.type<"kotlin.Int">
    %v124 = kir.call "kotlin.ranges.until(kotlin.Int,kotlin.Int)"(%v122, %v123) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange">
    %v125 = kir.call "kotlin.ranges.IntRange.iterator()"(%v124) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v126 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v127 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v125) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v127 : !kir.type<"kotlin.Boolean">
    } body {
      %v128 = kir.call "kotlin.collections.IntIterator.next()"(%v125) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v129 = kir.cell_get %v112 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v130 = kir.const 6 : i32 -> !kir.type<"kotlin.Int">
      %v131 = kir.call "borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)"(%v0, %v129, %v130) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v132 = kir.cell_get %v112 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v133 = kir.const 11 : i32 -> !kir.type<"kotlin.Int">
      %v134 = kir.call "borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)"(%v0, %v132, %v133) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v135 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v131, %v134) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v136 = kir.cell_get %v112 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v137 = kir.const 25 : i32 -> !kir.type<"kotlin.Int">
      %v138 = kir.call "borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)"(%v0, %v136, %v137) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v139 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v135, %v138) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v140 = kir.cell_get %v112 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v141 = kir.cell_get %v115 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v142 = kir.call "kotlin.Int.and(kotlin.Int)"(%v140, %v141) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v143 = kir.cell_get %v112 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v144 = kir.call "kotlin.Int.inv()"(%v143) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v145 = kir.cell_get %v118 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v146 = kir.call "kotlin.Int.and(kotlin.Int)"(%v144, %v145) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v147 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v142, %v146) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v148 = kir.cell_get %v121 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v149 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v148, %v139) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v150 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v149, %v147) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v151 = kir.call "borg.trikeshed.job.Sha256Pure.<get-K>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256Pure">) -> !kir.type<"kotlin.IntArray"> {origin = "GET_PROPERTY"}
      %v152 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v151, %v128) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v153 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v150, %v152) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v154 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v2, %v128) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v155 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v153, %v154) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v156 = kir.cell_get %v100 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v157 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
      %v158 = kir.call "borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)"(%v0, %v156, %v157) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v159 = kir.cell_get %v100 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v160 = kir.const 13 : i32 -> !kir.type<"kotlin.Int">
      %v161 = kir.call "borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)"(%v0, %v159, %v160) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v162 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v158, %v161) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v163 = kir.cell_get %v100 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v164 = kir.const 22 : i32 -> !kir.type<"kotlin.Int">
      %v165 = kir.call "borg.trikeshed.job.Sha256Pure.rotR(kotlin.Int,kotlin.Int)"(%v0, %v163, %v164) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v166 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v162, %v165) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v167 = kir.cell_get %v100 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v168 = kir.cell_get %v103 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v169 = kir.call "kotlin.Int.and(kotlin.Int)"(%v167, %v168) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v170 = kir.cell_get %v100 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v171 = kir.cell_get %v106 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v172 = kir.call "kotlin.Int.and(kotlin.Int)"(%v170, %v171) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v173 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v169, %v172) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v174 = kir.cell_get %v103 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v175 = kir.cell_get %v106 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v176 = kir.call "kotlin.Int.and(kotlin.Int)"(%v174, %v175) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v177 = kir.call "kotlin.Int.xor(kotlin.Int)"(%v173, %v176) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v178 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v166, %v177) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v179 = kir.cell_get %v118 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      kir.cell_set %v121, %v179 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v180 = kir.cell_get %v115 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      kir.cell_set %v118, %v180 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v181 = kir.cell_get %v112 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      kir.cell_set %v115, %v181 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v182 = kir.cell_get %v109 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v183 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v182, %v155) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      kir.cell_set %v112, %v183 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v184 = kir.cell_get %v106 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      kir.cell_set %v109, %v184 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v185 = kir.cell_get %v103 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      kir.cell_set %v106, %v185 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v186 = kir.cell_get %v100 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      kir.cell_set %v103, %v186 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
      %v187 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v155, %v178) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      kir.cell_set %v100, %v187 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    }
    %v188 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v189 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v188) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v190 = kir.cell_get %v100 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v191 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v189, %v190) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v192 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v1, %v188, %v191) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
    %v193 = kir.const 1 : i32 -> !kir.type<"kotlin.Int">
    %v194 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v193) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v195 = kir.cell_get %v103 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v196 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v194, %v195) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v197 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v1, %v193, %v196) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
    %v198 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v199 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v198) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v200 = kir.cell_get %v106 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v201 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v199, %v200) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v202 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v1, %v198, %v201) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
    %v203 = kir.const 3 : i32 -> !kir.type<"kotlin.Int">
    %v204 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v203) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v205 = kir.cell_get %v109 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v206 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v204, %v205) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v207 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v1, %v203, %v206) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
    %v208 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v209 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v208) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v210 = kir.cell_get %v112 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v211 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v209, %v210) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v212 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v1, %v208, %v211) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
    %v213 = kir.const 5 : i32 -> !kir.type<"kotlin.Int">
    %v214 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v213) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v215 = kir.cell_get %v115 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v216 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v214, %v215) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v217 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v1, %v213, %v216) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
    %v218 = kir.const 6 : i32 -> !kir.type<"kotlin.Int">
    %v219 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v218) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v220 = kir.cell_get %v118 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v221 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v219, %v220) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v222 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v1, %v218, %v221) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
    %v223 = kir.const 7 : i32 -> !kir.type<"kotlin.Int">
    %v224 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v1, %v223) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v225 = kir.cell_get %v121 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v226 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v224, %v225) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
    %v227 = kir.call "kotlin.IntArray.set(kotlin.Int,kotlin.Int)"(%v1, %v223, %v226) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
    %v228 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v228 : !kir.type<"kotlin.Unit">
  }
  } {kind = "OBJECT", superclass = "kotlin.Any", access = "internal"}
  kir.class @"borg.trikeshed.job.Sha256" ["kotlin.Any"] {
  kir.func @"borg.trikeshed.job.Sha256.<init>()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Unit"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">):
    %v1 = kir.call "kotlin.Any.<init>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Unit">
    %v2 = kir.const 1779033703 : i32 -> !kir.type<"kotlin.Int">
    %v3 = kir.call "kotlin.Int.toInt()"(%v2) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v4 = kir.const 3144134277 : i64 -> !kir.type<"kotlin.Long">
    %v5 = kir.call "kotlin.Long.toInt()"(%v4) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v6 = kir.const 1013904242 : i32 -> !kir.type<"kotlin.Int">
    %v7 = kir.call "kotlin.Int.toInt()"(%v6) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v8 = kir.const 2773480762 : i64 -> !kir.type<"kotlin.Long">
    %v9 = kir.call "kotlin.Long.toInt()"(%v8) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v10 = kir.const 1359893119 : i32 -> !kir.type<"kotlin.Int">
    %v11 = kir.call "kotlin.Int.toInt()"(%v10) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v12 = kir.const 2600822924 : i64 -> !kir.type<"kotlin.Long">
    %v13 = kir.call "kotlin.Long.toInt()"(%v12) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Int">
    %v14 = kir.const 528734635 : i32 -> !kir.type<"kotlin.Int">
    %v15 = kir.call "kotlin.Int.toInt()"(%v14) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v16 = kir.const 1541459225 : i32 -> !kir.type<"kotlin.Int">
    %v17 = kir.call "kotlin.Int.toInt()"(%v16) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v18 = kir.vararg %v3, %v5, %v7, %v9, %v11, %v13, %v15, %v17 : !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int"> -> !kir.type<"kotlin.IntArray">
    %v19 = kir.call "kotlin.intArrayOf(kotlin.IntArray)"(%v18) : (!kir.type<"kotlin.IntArray">) -> !kir.type<"kotlin.IntArray">
    kir.set_field "borg.trikeshed.job.Sha256.h" %v0, %v19 : !kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.IntArray">
    %v20 = kir.const 64 : i32 -> !kir.type<"kotlin.Int">
    %v21 = kir.call "kotlin.IntArray.<init>(kotlin.Int)"(%v20) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.IntArray">
    kir.set_field "borg.trikeshed.job.Sha256.w" %v0, %v21 : !kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.IntArray">
    %v22 = kir.const 64 : i32 -> !kir.type<"kotlin.Int">
    %v23 = kir.call "kotlin.ByteArray.<init>(kotlin.Int)"(%v22) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ByteArray">
    kir.set_field "borg.trikeshed.job.Sha256.block" %v0, %v23 : !kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.ByteArray">
    %v24 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    kir.set_field "borg.trikeshed.job.Sha256.filled" %v0, %v24 : !kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Int">
    %v25 = kir.const 0 : i64 -> !kir.type<"kotlin.Long">
    kir.set_field "borg.trikeshed.job.Sha256.length" %v0, %v25 : !kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Long">
    %v26 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v27 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v27 : !kir.type<"kotlin.Unit">
  }
    kir.field "h" : !kir.type<"kotlin.IntArray"> {final}
  kir.func @"borg.trikeshed.job.Sha256.<get-h>()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">):
    %v1 = kir.get_field "borg.trikeshed.job.Sha256.h" %v0 : !kir.type<"borg.trikeshed.job.Sha256"> -> !kir.type<"kotlin.IntArray">
    kir.return %v1 : !kir.type<"kotlin.IntArray">
  }
    kir.field "w" : !kir.type<"kotlin.IntArray"> {final}
  kir.func @"borg.trikeshed.job.Sha256.<get-w>()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">):
    %v1 = kir.get_field "borg.trikeshed.job.Sha256.w" %v0 : !kir.type<"borg.trikeshed.job.Sha256"> -> !kir.type<"kotlin.IntArray">
    kir.return %v1 : !kir.type<"kotlin.IntArray">
  }
    kir.field "block" : !kir.type<"kotlin.ByteArray"> {final}
  kir.func @"borg.trikeshed.job.Sha256.<get-block>()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">):
    %v1 = kir.get_field "borg.trikeshed.job.Sha256.block" %v0 : !kir.type<"borg.trikeshed.job.Sha256"> -> !kir.type<"kotlin.ByteArray">
    kir.return %v1 : !kir.type<"kotlin.ByteArray">
  }
    kir.field "filled" : !kir.type<"kotlin.Int">
  kir.func @"borg.trikeshed.job.Sha256.<get-filled>()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Int"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">):
    %v1 = kir.get_field "borg.trikeshed.job.Sha256.filled" %v0 : !kir.type<"borg.trikeshed.job.Sha256"> -> !kir.type<"kotlin.Int">
    kir.return %v1 : !kir.type<"kotlin.Int">
  }
  kir.func @"borg.trikeshed.job.Sha256.<set-filled>(kotlin.Int)" (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">, %v1: !kir.type<"kotlin.Int">):
    kir.set_field "borg.trikeshed.job.Sha256.filled" %v0, %v1 : !kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Int">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
    kir.field "length" : !kir.type<"kotlin.Long">
  kir.func @"borg.trikeshed.job.Sha256.<get-length>()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Long"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">):
    %v1 = kir.get_field "borg.trikeshed.job.Sha256.length" %v0 : !kir.type<"borg.trikeshed.job.Sha256"> -> !kir.type<"kotlin.Long">
    kir.return %v1 : !kir.type<"kotlin.Long">
  }
  kir.func @"borg.trikeshed.job.Sha256.<set-length>(kotlin.Long)" (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Unit"> attributes {default_accessor} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">, %v1: !kir.type<"kotlin.Long">):
    kir.set_field "borg.trikeshed.job.Sha256.length" %v0, %v1 : !kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Long">
    %v2 = kir.const unit -> !kir.type<"kotlin.Unit">
    %v3 = kir.const unit -> !kir.type<"kotlin.Unit">
    kir.return %v3 : !kir.type<"kotlin.Unit">
  }
  kir.func @"borg.trikeshed.job.Sha256.update(kotlin.ByteArray,kotlin.Int,kotlin.Int)" (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"borg.trikeshed.job.Sha256"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">, %v1: !kir.type<"kotlin.ByteArray">, %v2: !kir.type<"kotlin.Int">, %v3: !kir.type<"kotlin.Int">):
    %v4 = kir.cell %v2 : !kir.type<"kotlin.Int"> -> !kir.cell<"kotlin.Int">
    %v5 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v2, %v3) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
    %v6 = kir.call "borg.trikeshed.job.Sha256.<get-length>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Long"> {origin = "PLUSEQ"}
    %v7 = kir.call "kotlin.Long.plus(kotlin.Int)"(%v6, %v3) : (!kir.type<"kotlin.Long">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Long"> {origin = "PLUSEQ"}
    %v8 = kir.call "borg.trikeshed.job.Sha256.<set-length>(kotlin.Long)"(%v0, %v7) : (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
    %v9 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v10 = kir.call "borg.trikeshed.job.Sha256.<get-filled>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v11 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v12 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v10, %v11) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
        kir.yield %v12 : !kir.type<"kotlin.Boolean">
      } then {
        %v13 = kir.const 64 : i32 -> !kir.type<"kotlin.Int">
        %v14 = kir.call "borg.trikeshed.job.Sha256.<get-filled>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v15 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v13, %v14) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
        %v16 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
        %v17 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v5, %v16) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
        %v18 = kir.call "kotlin.comparisons.minOf(kotlin.Int,kotlin.Int)"(%v15, %v17) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
        %v19 = kir.call "borg.trikeshed.job.Sha256.<get-block>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {origin = "GET_PROPERTY"}
        %v20 = kir.call "borg.trikeshed.job.Sha256.<get-filled>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v21 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
        %v22 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
        %v23 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v22, %v18) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
        %v24 = kir.call "kotlin.collections.copyInto(kotlin.ByteArray,kotlin.ByteArray,kotlin.Int,kotlin.Int,kotlin.Int)"(%v1, %v19, %v20, %v21, %v23) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ByteArray">
        %v25 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v24 : !kir.type<"kotlin.ByteArray"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
        %v26 = kir.call "borg.trikeshed.job.Sha256.<get-filled>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
        %v27 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v26, %v18) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
        %v28 = kir.call "borg.trikeshed.job.Sha256.<set-filled>(kotlin.Int)"(%v0, %v27) : (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "PLUSEQ"}
        %v29 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
        %v30 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v29, %v18) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
        kir.cell_set %v4, %v30 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
        %v31 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
          kir.branch cond {
            %v32 = kir.call "borg.trikeshed.job.Sha256.<get-filled>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
            %v33 = kir.const 64 : i32 -> !kir.type<"kotlin.Int">
            %v34 = kir.call "kotlin.internal.ir.less(kotlin.Int,kotlin.Int)"(%v32, %v33) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "LT"}
            kir.yield %v34 : !kir.type<"kotlin.Boolean">
          } then {
            kir.return %v0 : !kir.type<"borg.trikeshed.job.Sha256">
          }
        }
        %v35 = kir.object "borg.trikeshed.job.Sha256Pure" : !kir.type<"borg.trikeshed.job.Sha256Pure">
        %v36 = kir.call "borg.trikeshed.job.Sha256.<get-h>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {origin = "GET_PROPERTY"}
        %v37 = kir.call "borg.trikeshed.job.Sha256.<get-w>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {origin = "GET_PROPERTY"}
        %v38 = kir.call "borg.trikeshed.job.Sha256.<get-block>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {origin = "GET_PROPERTY"}
        %v39 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v40 = kir.call "borg.trikeshed.job.Sha256Pure.compress(kotlin.IntArray,kotlin.IntArray,kotlin.ByteArray,kotlin.Int)"(%v35, %v36, %v37, %v38, %v39) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.IntArray">, !kir.type<"kotlin.IntArray">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
        %v41 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v42 = kir.call "borg.trikeshed.job.Sha256.<set-filled>(kotlin.Int)"(%v0, %v41) : (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
        kir.yield %v42 : !kir.type<"kotlin.Unit">
      }
    }
    %v43 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v44 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v45 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v5, %v44) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v46 = kir.const 64 : i32 -> !kir.type<"kotlin.Int">
      %v47 = kir.call "kotlin.internal.ir.greaterOrEqual(kotlin.Int,kotlin.Int)"(%v45, %v46) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GTEQ"}
      kir.yield %v47 : !kir.type<"kotlin.Boolean">
    } body {
      %v48 = kir.object "borg.trikeshed.job.Sha256Pure" : !kir.type<"borg.trikeshed.job.Sha256Pure">
      %v49 = kir.call "borg.trikeshed.job.Sha256.<get-h>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {origin = "GET_PROPERTY"}
      %v50 = kir.call "borg.trikeshed.job.Sha256.<get-w>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {origin = "GET_PROPERTY"}
      %v51 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v52 = kir.call "borg.trikeshed.job.Sha256Pure.compress(kotlin.IntArray,kotlin.IntArray,kotlin.ByteArray,kotlin.Int)"(%v48, %v49, %v50, %v1, %v51) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.IntArray">, !kir.type<"kotlin.IntArray">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
      %v53 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
      %v54 = kir.const 64 : i32 -> !kir.type<"kotlin.Int">
      %v55 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v53, %v54) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUSEQ"}
      kir.cell_set %v4, %v55 : !kir.cell<"kotlin.Int">, !kir.type<"kotlin.Int">
    }
    %v56 = kir.call "borg.trikeshed.job.Sha256.<get-block>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {origin = "GET_PROPERTY"}
    %v57 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v58 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v59 = kir.call "kotlin.collections.copyInto(kotlin.ByteArray,kotlin.ByteArray,kotlin.Int,kotlin.Int,kotlin.Int)"(%v1, %v56, %v57, %v58, %v5) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ByteArray">
    %v60 = kir.type_op "IMPLICIT_COERCION_TO_UNIT" %v59 : !kir.type<"kotlin.ByteArray"> to "kotlin.Unit" -> !kir.type<"kotlin.Unit">
    %v61 = kir.cell_get %v4 : !kir.cell<"kotlin.Int"> -> !kir.type<"kotlin.Int">
    %v62 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v5, %v61) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
    %v63 = kir.call "borg.trikeshed.job.Sha256.<set-filled>(kotlin.Int)"(%v0, %v62) : (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    kir.return %v0 : !kir.type<"borg.trikeshed.job.Sha256">
  }
  kir.func @"borg.trikeshed.job.Sha256.update$default(borg.trikeshed.job.Sha256,kotlin.ByteArray,kotlin.Int,kotlin.Int,kotlin.Int,kotlin.Any?)" (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Any?">) -> !kir.type<"borg.trikeshed.job.Sha256"> attributes {default_stub, static_stub} {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">, %v1: !kir.type<"kotlin.ByteArray">, %v2: !kir.type<"kotlin.Int">, %v3: !kir.type<"kotlin.Int">, %v4: !kir.type<"kotlin.Int">, %v5: !kir.type<"kotlin.Any?">):
    %v6 = kir.const 2 : i32 -> !kir.type<"kotlin.Int">
    %v7 = kir.call "kotlin.Int.and(kotlin.Int)"(%v4, %v6) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v8 = kir.when : !kir.type<"kotlin.Int"> {
      kir.branch cond {
        %v9 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v10 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v7, %v9) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v10 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v2 : !kir.type<"kotlin.Int">
      }
      kir.branch cond {
        %v11 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v11 : !kir.type<"kotlin.Boolean">
      } then {
        %v12 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        kir.yield %v12 : !kir.type<"kotlin.Int">
      }
    }
    %v13 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
    %v14 = kir.call "kotlin.Int.and(kotlin.Int)"(%v4, %v13) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
    %v15 = kir.when : !kir.type<"kotlin.Int"> {
      kir.branch cond {
        %v16 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v17 = kir.call "kotlin.internal.ir.EQEQ(kotlin.Any?,kotlin.Any?)"(%v14, %v16) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "EQEQ"}
        kir.yield %v17 : !kir.type<"kotlin.Boolean">
      } then {
        kir.yield %v3 : !kir.type<"kotlin.Int">
      }
      kir.branch cond {
        %v18 = kir.const true -> !kir.type<"kotlin.Boolean">
        kir.yield %v18 : !kir.type<"kotlin.Boolean">
      } then {
        %v19 = kir.call "kotlin.ByteArray.<get-size>()"(%v1) : (!kir.type<"kotlin.ByteArray">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v20 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v19, %v8) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
        kir.yield %v20 : !kir.type<"kotlin.Int">
      }
    }
    %v21 = kir.call "borg.trikeshed.job.Sha256.update(kotlin.ByteArray,kotlin.Int,kotlin.Int)"(%v0, %v1, %v8, %v15) : (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"borg.trikeshed.job.Sha256">
    kir.return %v21 : !kir.type<"borg.trikeshed.job.Sha256">
  }
  kir.func @"borg.trikeshed.job.Sha256.digest()" (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {
  ^bb0(%v0: !kir.type<"borg.trikeshed.job.Sha256">):
    %v1 = kir.call "borg.trikeshed.job.Sha256.<get-length>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Long"> {origin = "GET_PROPERTY"}
    %v2 = kir.const 8 : i32 -> !kir.type<"kotlin.Int">
    %v3 = kir.call "kotlin.Long.times(kotlin.Int)"(%v1, %v2) : (!kir.type<"kotlin.Long">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Long"> {origin = "MUL"}
    %v4 = kir.call "borg.trikeshed.job.Sha256.<get-block>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {origin = "GET_PROPERTY"}
    %v5 = kir.call "borg.trikeshed.job.Sha256.<get-filled>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Int"> {origin = "POSTFIX_INCR"}
    %v6 = kir.call "kotlin.Int.inc()"(%v5) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "POSTFIX_INCR"}
    %v7 = kir.call "borg.trikeshed.job.Sha256.<set-filled>(kotlin.Int)"(%v0, %v6) : (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "POSTFIX_INCR"}
    %v8 = kir.const 128 : i32 -> !kir.type<"kotlin.Int">
    %v9 = kir.call "kotlin.Int.toByte()"(%v8) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Byte">
    %v10 = kir.call "kotlin.ByteArray.set(kotlin.Int,kotlin.Byte)"(%v4, %v5, %v9) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Byte">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    %v11 = kir.when {origin = "IF"} : !kir.type<"kotlin.Unit"> {
      kir.branch cond {
        %v12 = kir.call "borg.trikeshed.job.Sha256.<get-filled>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v13 = kir.const 56 : i32 -> !kir.type<"kotlin.Int">
        %v14 = kir.call "kotlin.internal.ir.greater(kotlin.Int,kotlin.Int)"(%v12, %v13) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Boolean"> {origin = "GT"}
        kir.yield %v14 : !kir.type<"kotlin.Boolean">
      } then {
        %v15 = kir.call "borg.trikeshed.job.Sha256.<get-block>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {origin = "GET_PROPERTY"}
        %v16 = kir.const 0 : i8 -> !kir.type<"kotlin.Byte">
        %v17 = kir.call "borg.trikeshed.job.Sha256.<get-filled>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
        %v18 = kir.const 64 : i32 -> !kir.type<"kotlin.Int">
        %v19 = kir.call "kotlin.collections.fill(kotlin.ByteArray,kotlin.Byte,kotlin.Int,kotlin.Int)"(%v15, %v16, %v17, %v18) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Byte">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
        %v20 = kir.object "borg.trikeshed.job.Sha256Pure" : !kir.type<"borg.trikeshed.job.Sha256Pure">
        %v21 = kir.call "borg.trikeshed.job.Sha256.<get-h>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {origin = "GET_PROPERTY"}
        %v22 = kir.call "borg.trikeshed.job.Sha256.<get-w>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {origin = "GET_PROPERTY"}
        %v23 = kir.call "borg.trikeshed.job.Sha256.<get-block>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {origin = "GET_PROPERTY"}
        %v24 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v25 = kir.call "borg.trikeshed.job.Sha256Pure.compress(kotlin.IntArray,kotlin.IntArray,kotlin.ByteArray,kotlin.Int)"(%v20, %v21, %v22, %v23, %v24) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.IntArray">, !kir.type<"kotlin.IntArray">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
        %v26 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
        %v27 = kir.call "borg.trikeshed.job.Sha256.<set-filled>(kotlin.Int)"(%v0, %v26) : (!kir.type<"borg.trikeshed.job.Sha256">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
        kir.yield %v27 : !kir.type<"kotlin.Unit">
      }
    }
    %v28 = kir.call "borg.trikeshed.job.Sha256.<get-block>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {origin = "GET_PROPERTY"}
    %v29 = kir.const 0 : i8 -> !kir.type<"kotlin.Byte">
    %v30 = kir.call "borg.trikeshed.job.Sha256.<get-filled>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.Int"> {origin = "GET_PROPERTY"}
    %v31 = kir.const 56 : i32 -> !kir.type<"kotlin.Int">
    %v32 = kir.call "kotlin.collections.fill(kotlin.ByteArray,kotlin.Byte,kotlin.Int,kotlin.Int)"(%v28, %v29, %v30, %v31) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Byte">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v33 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v34 = kir.const 8 : i32 -> !kir.type<"kotlin.Int">
    %v35 = kir.call "kotlin.ranges.until(kotlin.Int,kotlin.Int)"(%v33, %v34) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.ranges.IntRange">
    %v36 = kir.call "kotlin.ranges.IntRange.iterator()"(%v35) : (!kir.type<"kotlin.ranges.IntRange">) -> !kir.type<"kotlin.collections.IntIterator"> {origin = "FOR_LOOP_ITERATOR"}
    %v37 = kir.while : !kir.type<"kotlin.Unit"> cond {
      %v38 = kir.call "kotlin.collections.IntIterator.hasNext()"(%v36) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Boolean"> {origin = "FOR_LOOP_HAS_NEXT"}
      kir.yield %v38 : !kir.type<"kotlin.Boolean">
    } body {
      %v39 = kir.call "kotlin.collections.IntIterator.next()"(%v36) : (!kir.type<"kotlin.collections.IntIterator">) -> !kir.type<"kotlin.Int"> {origin = "FOR_LOOP_NEXT"}
      %v40 = kir.call "borg.trikeshed.job.Sha256.<get-block>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {origin = "GET_PROPERTY"}
      %v41 = kir.const 56 : i32 -> !kir.type<"kotlin.Int">
      %v42 = kir.call "kotlin.Int.plus(kotlin.Int)"(%v41, %v39) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PLUS"}
      %v43 = kir.const 56 : i32 -> !kir.type<"kotlin.Int">
      %v44 = kir.const 8 : i32 -> !kir.type<"kotlin.Int">
      %v45 = kir.call "kotlin.Int.times(kotlin.Int)"(%v44, %v39) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
      %v46 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v43, %v45) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v47 = kir.call "kotlin.Long.ushr(kotlin.Int)"(%v3, %v46) : (!kir.type<"kotlin.Long">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Long">
      %v48 = kir.call "kotlin.Long.toByte()"(%v47) : (!kir.type<"kotlin.Long">) -> !kir.type<"kotlin.Byte">
      %v49 = kir.call "kotlin.ByteArray.set(kotlin.Int,kotlin.Byte)"(%v40, %v42, %v48) : (!kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">, !kir.type<"kotlin.Byte">) -> !kir.type<"kotlin.Unit"> {origin = "EQ"}
    }
    %v50 = kir.object "borg.trikeshed.job.Sha256Pure" : !kir.type<"borg.trikeshed.job.Sha256Pure">
    %v51 = kir.call "borg.trikeshed.job.Sha256.<get-h>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {origin = "GET_PROPERTY"}
    %v52 = kir.call "borg.trikeshed.job.Sha256.<get-w>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {origin = "GET_PROPERTY"}
    %v53 = kir.call "borg.trikeshed.job.Sha256.<get-block>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.ByteArray"> {origin = "GET_PROPERTY"}
    %v54 = kir.const 0 : i32 -> !kir.type<"kotlin.Int">
    %v55 = kir.call "borg.trikeshed.job.Sha256Pure.compress(kotlin.IntArray,kotlin.IntArray,kotlin.ByteArray,kotlin.Int)"(%v50, %v51, %v52, %v53, %v54) : (!kir.type<"borg.trikeshed.job.Sha256Pure">, !kir.type<"kotlin.IntArray">, !kir.type<"kotlin.IntArray">, !kir.type<"kotlin.ByteArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Unit">
    %v56 = kir.const 32 : i32 -> !kir.type<"kotlin.Int">
    %v57 = kir.lambda (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Byte"> as !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Byte>"> {
    ^bb0(%v58: !kir.type<"kotlin.Int">):
      %v59 = kir.call "borg.trikeshed.job.Sha256.<get-h>()"(%v0) : (!kir.type<"borg.trikeshed.job.Sha256">) -> !kir.type<"kotlin.IntArray"> {origin = "GET_PROPERTY"}
      %v60 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
      %v61 = kir.call "kotlin.Int.div(kotlin.Int)"(%v58, %v60) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "DIV"}
      %v62 = kir.call "kotlin.IntArray.get(kotlin.Int)"(%v59, %v61) : (!kir.type<"kotlin.IntArray">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "GET_ARRAY_ELEMENT"}
      %v63 = kir.const 24 : i32 -> !kir.type<"kotlin.Int">
      %v64 = kir.const 4 : i32 -> !kir.type<"kotlin.Int">
      %v65 = kir.call "kotlin.Int.rem(kotlin.Int)"(%v58, %v64) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "PERC"}
      %v66 = kir.const 8 : i32 -> !kir.type<"kotlin.Int">
      %v67 = kir.call "kotlin.Int.times(kotlin.Int)"(%v65, %v66) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MUL"}
      %v68 = kir.call "kotlin.Int.minus(kotlin.Int)"(%v63, %v67) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int"> {origin = "MINUS"}
      %v69 = kir.call "kotlin.Int.ushr(kotlin.Int)"(%v62, %v68) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Int">
      %v70 = kir.call "kotlin.Int.toByte()"(%v69) : (!kir.type<"kotlin.Int">) -> !kir.type<"kotlin.Byte">
      kir.return %v70 : !kir.type<"kotlin.Byte">
    }
    %v71 = kir.call "kotlin.ByteArray.<init>(kotlin.Int,kotlin.Function1<kotlin.Int, kotlin.Byte>)"(%v56, %v57) : (!kir.type<"kotlin.Int">, !kir.type<"kotlin.Function1<kotlin.Int, kotlin.Byte>">) -> !kir.type<"kotlin.ByteArray">
    kir.return %v71 : !kir.type<"kotlin.ByteArray">
  }
  } {kind = "CLASS", superclass = "kotlin.Any"}

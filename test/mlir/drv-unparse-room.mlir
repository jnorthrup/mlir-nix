// nixstore_ts_unparse (lowered/nixstore/DrvUnparse.mlir) writes the same ATerm through both of its paths: into a room of
// at least dr_worst's bound it drains without sizing the views; into a smaller one it sizes them first, answering -needed
// when the room is short.  A derivation with every escaped byte in its fields: the ATerm printed from the room that fits
// exactly (the sizing path) and from a large one (the bound path), and the three answers checked.
//
// RUN: mlir-translate --mlir-to-llvmir %s | llvm-link - build/lib/lowered/DrvUnparse.ll -S | lli | FileCheck %s
// CHECK: Derive([("out","/nix/store/x","","")],[("/nix/store/d.drv",["dev","out"])],["/nix/store/s"],"x86_64-linux","/bin/sh",["-c","a\"b\\c\nd\re"],[("k","v\tw")])
// CHECK-NEXT: Derive([("out","/nix/store/x","","")],[("/nix/store/d.drv",["dev","out"])],["/nix/store/s"],"x86_64-linux","/bin/sh",["-c","a\"b\\c\nd\re"],[("k","v\tw")])
// CHECK-NEXT: answers agree

llvm.func @nixstore_ts_unparse(!llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64,
                               !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64) -> i64
llvm.func @puts(!llvm.ptr) -> i32
llvm.func @memcmp(!llvm.ptr, !llvm.ptr, i64) -> i32

llvm.mlir.global internal constant @s_out("out") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_path("/nix/store/x") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_in("/nix/store/d.drv") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_dev("dev") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_src("/nix/store/s") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_plat("x86_64-linux") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_bld("/bin/sh") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_c("-c") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_esc("a\22b\5Cc\0Ad\0De") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_k("k") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_v("v\09w") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_ok("answers agree\00") {addr_space = 0 : i32}
llvm.mlir.global internal constant @s_bad("answers differ\00") {addr_space = 0 : i32}

!win = !llvm.struct<(ptr, i64)>
// a window's two words at slot k of a record array
llvm.func @put(%a: !llvm.ptr, %k: i64, %p: !llvm.ptr, %n: i64) {
  %c16 = llvm.mlir.constant(16 : i64) : i64
  %c8 = llvm.mlir.constant(8 : i64) : i64
  %o = llvm.mul %k, %c16 : i64
  %q = llvm.getelementptr %a[%o] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %p, %q : !llvm.ptr, !llvm.ptr
  %r = llvm.getelementptr %q[%c8] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %n, %r : i64, !llvm.ptr
  llvm.return
}

llvm.func @main() -> i32 {
  %c0 = llvm.mlir.constant(0 : i64) : i64
  %c1 = llvm.mlir.constant(1 : i64) : i64
  %c2 = llvm.mlir.constant(2 : i64) : i64
  %c3 = llvm.mlir.constant(3 : i64) : i64
  %c7 = llvm.mlir.constant(7 : i64) : i64
  %c9 = llvm.mlir.constant(9 : i64) : i64
  %c12 = llvm.mlir.constant(12 : i64) : i64
  %c16 = llvm.mlir.constant(16 : i64) : i64
  %c24 = llvm.mlir.constant(24 : i64) : i64
  %big = llvm.mlir.constant(4096 : i64) : i64
  %null = llvm.mlir.zero : !llvm.ptr
  %out = llvm.mlir.addressof @s_out : !llvm.ptr
  %path = llvm.mlir.addressof @s_path : !llvm.ptr
  %in = llvm.mlir.addressof @s_in : !llvm.ptr
  %dev = llvm.mlir.addressof @s_dev : !llvm.ptr
  %src = llvm.mlir.addressof @s_src : !llvm.ptr
  %plat = llvm.mlir.addressof @s_plat : !llvm.ptr
  %bld = llvm.mlir.addressof @s_bld : !llvm.ptr
  %sc = llvm.mlir.addressof @s_c : !llvm.ptr
  %esc = llvm.mlir.addressof @s_esc : !llvm.ptr
  %k = llvm.mlir.addressof @s_k : !llvm.ptr
  %v = llvm.mlir.addressof @s_v : !llvm.ptr
  // one output (name, path, algo, hash): four windows
  %outs = llvm.alloca %c9 x !win : (i64) -> !llvm.ptr
  llvm.call @put(%outs, %c0, %out, %c3) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  llvm.call @put(%outs, %c1, %path, %c12) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  llvm.call @put(%outs, %c2, %null, %c0) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  llvm.call @put(%outs, %c3, %null, %c0) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  // one input with two outputs: its path, the outputs' windows and their count
  %iouts = llvm.alloca %c2 x !win : (i64) -> !llvm.ptr
  llvm.call @put(%iouts, %c0, %dev, %c3) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  llvm.call @put(%iouts, %c1, %out, %c3) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  %ins = llvm.alloca %c2 x !win : (i64) -> !llvm.ptr
  %c16n = llvm.mlir.constant(16 : i64) : i64
  llvm.call @put(%ins, %c0, %in, %c16n) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  llvm.call @put(%ins, %c1, %iouts, %c2) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  %srcs = llvm.alloca %c1 x !win : (i64) -> !llvm.ptr
  llvm.call @put(%srcs, %c0, %src, %c12) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  %args = llvm.alloca %c2 x !win : (i64) -> !llvm.ptr
  llvm.call @put(%args, %c0, %sc, %c2) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  llvm.call @put(%args, %c1, %esc, %c9) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  %env = llvm.alloca %c2 x !win : (i64) -> !llvm.ptr
  llvm.call @put(%env, %c0, %k, %c1) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  llvm.call @put(%env, %c1, %v, %c3) : (!llvm.ptr, i64, !llvm.ptr, i64) -> ()
  // the room that fits nothing: -needed
  %neg = llvm.call @nixstore_ts_unparse(%outs, %c1, %ins, %c1, %srcs, %c1, %plat, %c12, %bld, %c7, %args, %c2, %env, %c1, %null, %c0) : (!llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64) -> i64
  %need = llvm.sub %c0, %neg : i64
  // exactly that room (below the bound: the sizing path), and a large one (the bound path), each with a NUL after it
  %need1 = llvm.add %need, %c1 : i64
  %a = llvm.alloca %need1 x i8 : (i64) -> !llvm.ptr
  %wa = llvm.call @nixstore_ts_unparse(%outs, %c1, %ins, %c1, %srcs, %c1, %plat, %c12, %bld, %c7, %args, %c2, %env, %c1, %a, %need) : (!llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64) -> i64
  %b = llvm.alloca %big x i8 : (i64) -> !llvm.ptr
  %wb = llvm.call @nixstore_ts_unparse(%outs, %c1, %ins, %c1, %srcs, %c1, %plat, %c12, %bld, %c7, %args, %c2, %env, %c1, %b, %big) : (!llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64, !llvm.ptr, i64) -> i64
  %z8 = llvm.mlir.constant(0 : i8) : i8
  %ea = llvm.getelementptr %a[%wa] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %z8, %ea : i8, !llvm.ptr
  %eb = llvm.getelementptr %b[%wb] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %z8, %eb : i8, !llvm.ptr
  %pa = llvm.call @puts(%a) : (!llvm.ptr) -> i32
  %pb = llvm.call @puts(%b) : (!llvm.ptr) -> i32
  // the answers: the same size from all three, the same bytes from both writes
  %s1 = llvm.icmp "eq" %wa, %need : i64
  %s2 = llvm.icmp "eq" %wb, %need : i64
  %m = llvm.call @memcmp(%a, %b, %need) : (!llvm.ptr, !llvm.ptr, i64) -> i32
  %z32 = llvm.mlir.constant(0 : i32) : i32
  %s3 = llvm.icmp "eq" %m, %z32 : i32
  %s12 = llvm.and %s1, %s2 : i1
  %all = llvm.and %s12, %s3 : i1
  %ok = llvm.mlir.addressof @s_ok : !llvm.ptr
  %bad = llvm.mlir.addressof @s_bad : !llvm.ptr
  %msg = llvm.select %all, %ok, %bad : i1, !llvm.ptr
  %pm = llvm.call @puts(%msg) : (!llvm.ptr) -> i32
  llvm.return %z32 : i32
}

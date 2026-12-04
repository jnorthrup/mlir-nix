// lowered/kif/Chase.mlir: kif-chase's algorithm, the forward chaining of sumo-nix/datalog.nix, over flat rows.
//
// lib/Dialect/KifChase.cpp lays a theory out through this C ABI and turns the entries back into kif.derived ops:
//   ctx = kifk_new()                      one context per theory (zeroed)
//   kifk_atom(ctx, bytes, n) / kifk_list(ctx, kids, n)   terms, interned: equal atoms and equal lists are one id
//   kifk_add_fact / kifk_add_rule(ante, cons) / kifk_add_edge(child, parent) / kifk_set_special / kifk_set_onto
//   kifk_run(ctx)   0: the fixpoint; 1: a consequent keeps a variable (kifk_err_rule, kifk_err_fact)
//   kifk_nentries, kifk_ent_fact / _rule / _round / _nfrom / _from: the entries in the order they were found
//   kifk_text(ctx, t, &len): datalog.nix's show of a term (pointer valid until the next call on ctx)
//
// Order is the contract (datalog.nix, see KifChase.cpp's header): a round reads the entries of the rounds before it;
// within a round the rules in order, each rule's solutions in the order its premises find them; a premise reads its
// candidates from the narrowest index (the fact itself when ground, else by head and first argument, else by head,
// else all), each index in show order; the first solution that gives a new fact keeps it.
//
// Storage: every table is a growable array in the context (slots: pointer k at ctx+8k, scalar j at ctx+512+8j,
// capacity of pointer slot k in scalar 64+k).  Term ids are rows: kind (0 atom, 1 var, 2 list), the show text
// (pool offset and length), a list's kids (kid offset and count), ground flag, hash.  A solution state is a record in
// the arena: [nb][nu][used fact ids x nu][(var, value) x nb]; a premise maps a run of records to the run of its
// solutions (datalog.nix's concatMap over its states), appended at the arena's top.
//
// Every func name is kifk_-prefixed (module-unique: the symbols are global).

llvm.func @calloc(i64, i64) -> !llvm.ptr
llvm.func @malloc(i64) -> !llvm.ptr
llvm.func @realloc(!llvm.ptr, i64) -> !llvm.ptr
llvm.func @free(!llvm.ptr)
llvm.func @memcpy(!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
llvm.func @memcmp(!llvm.ptr, !llvm.ptr, i64) -> i32

// ---------------------------------------------------------------------------------------------------------------
// slots: pointer slots 0..37 (ctx+8k); scalars 0..27 (ctx+512+8j); capacity of pointer slot k: scalar 64+k
// pointer slots:
//   0 KIND 1 TOFF 2 TLEN 3 TKOFF 4 TKN 5 TGRD 6 TH 7 ENTRYOF 8 PEND 9 ANCOFF 10 ANCN 11 VIS 12 POFF 13 HTAB
//   14 KIDS 15 POOL 16 KSTK 17 ENF 18 ENR 19 ENRD 20 ENFO 21 ENFN 22 ENFROM 23 ARENA 24 SORT 25 TMP 26 L0 27 L0T
//   28 L2 29 L2T 30 RULEA 31 RULEC 32 FACTS 33 EDC 34 EDP 35 PADJ 36 ANCPOOL 37 STK
// scalars:
//   0 NT 1 KIDN 2 KSTKTOP 3 POOLN 4 HN 5 NE 6 FROMN 7 ARTOP 8 NR 9 NF 10 NED 11 ONTO 12 AND 13 EXISTS 14 NOT
//   15 EQUAL 16 INSTANCE 17 ERRR 18 ERRF 19 STAMP 20 L0N 21 L2N 22 ROUND 23 NTB 24 ANCPOOLN 25 SP 26 ECUR 27 STATUS
// ---------------------------------------------------------------------------------------------------------------------

func.func @kifk_pslot(%c: !llvm.ptr, %k: i64) -> !llvm.ptr {
  %c8 = arith.constant 8 : i64
  %o = arith.muli %k, %c8 : i64
  %a = llvm.getelementptr %c[%o] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %p = llvm.load %a : !llvm.ptr -> !llvm.ptr
  return %p : !llvm.ptr
}

func.func @kifk_setp(%c: !llvm.ptr, %k: i64, %p: !llvm.ptr) {
  %c8 = arith.constant 8 : i64
  %o = arith.muli %k, %c8 : i64
  %a = llvm.getelementptr %c[%o] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %p, %a : !llvm.ptr, !llvm.ptr
  return
}

func.func @kifk_sget(%c: !llvm.ptr, %j: i64) -> i64 {
  %c8 = arith.constant 8 : i64
  %c512 = arith.constant 512 : i64
  %o0 = arith.muli %j, %c8 : i64
  %o = arith.addi %o0, %c512 : i64
  %a = llvm.getelementptr %c[%o] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %v = llvm.load %a : !llvm.ptr -> i64
  return %v : i64
}

func.func @kifk_sset(%c: !llvm.ptr, %j: i64, %v: i64) {
  %c8 = arith.constant 8 : i64
  %c512 = arith.constant 512 : i64
  %o0 = arith.muli %j, %c8 : i64
  %o = arith.addi %o0, %c512 : i64
  %a = llvm.getelementptr %c[%o] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  llvm.store %v, %a : i64, !llvm.ptr
  return
}

func.func @kifk_aget(%c: !llvm.ptr, %k: i64, %i: i64) -> i64 {
  %p = func.call @kifk_pslot(%c, %k) : (!llvm.ptr, i64) -> !llvm.ptr
  %a = llvm.getelementptr %p[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i64
  %v = llvm.load %a : !llvm.ptr -> i64
  return %v : i64
}

func.func @kifk_aput(%c: !llvm.ptr, %k: i64, %i: i64, %v: i64) {
  %p = func.call @kifk_pslot(%c, %k) : (!llvm.ptr, i64) -> !llvm.ptr
  %a = llvm.getelementptr %p[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i64
  llvm.store %v, %a : i64, !llvm.ptr
  return
}

// pool byte i (the text pool is pointer slot 15)
func.func @kifk_bget(%c: !llvm.ptr, %i: i64) -> i64 {
  %k = arith.constant 15 : i64
  %p = func.call @kifk_pslot(%c, %k) : (!llvm.ptr, i64) -> !llvm.ptr
  %a = llvm.getelementptr %p[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %b = llvm.load %a : !llvm.ptr -> i8
  %v = arith.extui %b : i8 to i64
  return %v : i64
}

func.func @kifk_bput(%c: !llvm.ptr, %i: i64, %v: i64) {
  %k = arith.constant 15 : i64
  %p = func.call @kifk_pslot(%c, %k) : (!llvm.ptr, i64) -> !llvm.ptr
  %a = llvm.getelementptr %p[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %b = arith.trunci %v : i64 to i8
  llvm.store %b, %a : i8, !llvm.ptr
  return
}

// capacity of pointer slot k to at least need elements of es bytes (grown to max(need, 2 cap, 64))
func.func @kifk_reserve(%c: !llvm.ptr, %k: i64, %need: i64, %es: i64) {
  %c64 = arith.constant 64 : i64
  %capj = arith.addi %k, %c64 : i64
  %cap = func.call @kifk_sget(%c, %capj) : (!llvm.ptr, i64) -> i64
  %grow = arith.cmpi sgt, %need, %cap : i64
  scf.if %grow {
    %c2 = arith.constant 2 : i64
    %c64b = arith.constant 64 : i64
    %dbl = arith.muli %cap, %c2 : i64
    %m1 = arith.maxsi %need, %dbl : i64
    %nc = arith.maxsi %m1, %c64b : i64
    %p = func.call @kifk_pslot(%c, %k) : (!llvm.ptr, i64) -> !llvm.ptr
    %bytes = arith.muli %nc, %es : i64
    %np = llvm.call @realloc(%p, %bytes) : (!llvm.ptr, i64) -> !llvm.ptr
    func.call @kifk_setp(%c, %k, %np) : (!llvm.ptr, i64, !llvm.ptr) -> ()
    func.call @kifk_sset(%c, %capj, %nc) : (!llvm.ptr, i64, i64) -> ()
  }
  return
}

// the term tables grow together (13 pointer slots 0..12, one capacity: scalar 64)
func.func @kifk_realloc8(%c: !llvm.ptr, %k: i64, %nc: i64) {
  %c8 = arith.constant 8 : i64
  %p = func.call @kifk_pslot(%c, %k) : (!llvm.ptr, i64) -> !llvm.ptr
  %bytes = arith.muli %nc, %c8 : i64
  %np = llvm.call @realloc(%p, %bytes) : (!llvm.ptr, i64) -> !llvm.ptr
  func.call @kifk_setp(%c, %k, %np) : (!llvm.ptr, i64, !llvm.ptr) -> ()
  return
}

func.func @kifk_growterms(%c: !llvm.ptr, %need: i64) {
  %c0 = arith.constant 0 : i64
  %c64 = arith.constant 64 : i64
  %cap = func.call @kifk_sget(%c, %c64) : (!llvm.ptr, i64) -> i64
  %grow = arith.cmpi sgt, %need, %cap : i64
  scf.if %grow {
    %c2 = arith.constant 2 : i64
    %c256 = arith.constant 256 : i64
    %dbl = arith.muli %cap, %c2 : i64
    %m1 = arith.maxsi %need, %dbl : i64
    %nc = arith.maxsi %m1, %c256 : i64
    %k0 = arith.constant 0 : i64
    %k1 = arith.constant 1 : i64
    %k2 = arith.constant 2 : i64
    %k3 = arith.constant 3 : i64
    %k4 = arith.constant 4 : i64
    %k5 = arith.constant 5 : i64
    %k6 = arith.constant 6 : i64
    %k7 = arith.constant 7 : i64
    %k8 = arith.constant 8 : i64
    %k9 = arith.constant 9 : i64
    %k10 = arith.constant 10 : i64
    %k11 = arith.constant 11 : i64
    %k12 = arith.constant 12 : i64
    func.call @kifk_realloc8(%c, %k0, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k1, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k2, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k3, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k4, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k5, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k6, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k7, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k8, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k9, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k10, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k11, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_realloc8(%c, %k12, %nc) : (!llvm.ptr, i64, i64) -> ()
    // the new slots: the sentinels the lookups read first
    %init = scf.while (%i = %cap) : (i64) -> i64 {
      %lt = arith.cmpi slt, %i, %nc : i64
      scf.condition(%lt) %i : i64
    } do {
    ^bb0(%i1: i64):
      %m1_u1 = arith.constant -1 : i64
      %z = arith.constant 0 : i64
      %k7b = arith.constant 7 : i64
      %k8b = arith.constant 8 : i64
      %k10b = arith.constant 10 : i64
      %k11b = arith.constant 11 : i64
      %k12b = arith.constant 12 : i64
      func.call @kifk_aput(%c, %k7b, %i1, %m1_u1) : (!llvm.ptr, i64, i64, i64) -> ()
      func.call @kifk_aput(%c, %k8b, %i1, %z) : (!llvm.ptr, i64, i64, i64) -> ()
      func.call @kifk_aput(%c, %k10b, %i1, %m1_u1) : (!llvm.ptr, i64, i64, i64) -> ()
      func.call @kifk_aput(%c, %k11b, %i1, %z) : (!llvm.ptr, i64, i64, i64) -> ()
      func.call @kifk_aput(%c, %k12b, %i1, %z) : (!llvm.ptr, i64, i64, i64) -> ()
      %one = arith.constant 1 : i64
      %n = arith.addi %i1, %one : i64
      scf.yield %n : i64
    }
    %cc0 = arith.constant 0 : i64
    %cc1 = arith.constant 1 : i64
    %cc2 = arith.constant 2 : i64
    %cc3 = arith.constant 3 : i64
    %cc4 = arith.constant 4 : i64
    %cc5 = arith.constant 5 : i64
    %cc6 = arith.constant 6 : i64
    %cc7 = arith.constant 7 : i64
    %cc8 = arith.constant 8 : i64
    %cc9 = arith.constant 9 : i64
    %cc10 = arith.constant 10 : i64
    %cc11 = arith.constant 11 : i64
    %cc12 = arith.constant 12 : i64
    %s0 = arith.addi %cc0, %c64 : i64
    %s1 = arith.addi %cc1, %c64 : i64
    %s2 = arith.addi %cc2, %c64 : i64
    %s3 = arith.addi %cc3, %c64 : i64
    %s4 = arith.addi %cc4, %c64 : i64
    %s5 = arith.addi %cc5, %c64 : i64
    %s6 = arith.addi %cc6, %c64 : i64
    %s7 = arith.addi %cc7, %c64 : i64
    %s8 = arith.addi %cc8, %c64 : i64
    %s9 = arith.addi %cc9, %c64 : i64
    %s10 = arith.addi %cc10, %c64 : i64
    %s11 = arith.addi %cc11, %c64 : i64
    %s12 = arith.addi %cc12, %c64 : i64
    func.call @kifk_sset(%c, %s0, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s1, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s2, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s3, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s4, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s5, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s6, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s7, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s8, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s9, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s10, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s11, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %s12, %nc) : (!llvm.ptr, i64, i64) -> ()
  }
  return
}

// a fresh term id (the caller fills its row)
func.func @kifk_newterm(%c: !llvm.ptr) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %t = func.call @kifk_sget(%c, %z) : (!llvm.ptr, i64) -> i64
  %n = arith.addi %t, %one : i64
  func.call @kifk_growterms(%c, %n) : (!llvm.ptr, i64) -> ()
  func.call @kifk_sset(%c, %z, %n) : (!llvm.ptr, i64, i64) -> ()
  return %t : i64
}

// term rows
func.func @kifk_tk(%c: !llvm.ptr, %t: i64) -> i64 {
  %k = arith.constant 0 : i64
  %v = func.call @kifk_aget(%c, %k, %t) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}
func.func @kifk_toff(%c: !llvm.ptr, %t: i64) -> i64 {
  %k = arith.constant 1 : i64
  %v = func.call @kifk_aget(%c, %k, %t) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}
func.func @kifk_tlen(%c: !llvm.ptr, %t: i64) -> i64 {
  %k = arith.constant 2 : i64
  %v = func.call @kifk_aget(%c, %k, %t) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}
func.func @kifk_tkoff(%c: !llvm.ptr, %t: i64) -> i64 {
  %k = arith.constant 3 : i64
  %v = func.call @kifk_aget(%c, %k, %t) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}
func.func @kifk_tkn(%c: !llvm.ptr, %t: i64) -> i64 {
  %k = arith.constant 4 : i64
  %v = func.call @kifk_aget(%c, %k, %t) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}
func.func @kifk_tgrd(%c: !llvm.ptr, %t: i64) -> i64 {
  %k = arith.constant 5 : i64
  %v = func.call @kifk_aget(%c, %k, %t) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}
func.func @kifk_th(%c: !llvm.ptr, %t: i64) -> i64 {
  %k = arith.constant 6 : i64
  %v = func.call @kifk_aget(%c, %k, %t) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}
func.func @kifk_entryof(%c: !llvm.ptr, %t: i64) -> i64 {
  %k = arith.constant 7 : i64
  %v = func.call @kifk_aget(%c, %k, %t) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}
func.func @kifk_pend(%c: !llvm.ptr, %t: i64) -> i64 {
  %k = arith.constant 8 : i64
  %v = func.call @kifk_aget(%c, %k, %t) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}

// kid i of list t
func.func @kifk_kid(%c: !llvm.ptr, %t: i64, %i: i64) -> i64 {
  %off = func.call @kifk_tkoff(%c, %t) : (!llvm.ptr, i64) -> i64
  %j = arith.addi %off, %i : i64
  %k = arith.constant 14 : i64
  %v = func.call @kifk_aget(%c, %k, %j) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}

// sign of x: -1, 0, 1
func.func @kifk_sign(%x: i64) -> i64 {
  %z = arith.constant 0 : i64
  %m1 = arith.constant -1 : i64
  %one = arith.constant 1 : i64
  %gt = arith.cmpi sgt, %x, %z : i64
  %lt = arith.cmpi slt, %x, %z : i64
  %a = arith.select %gt, %one, %z : i64
  %b = arith.select %lt, %m1, %a : i64
  return %b : i64
}

// ---------------------------------------------------------------------------------------------------------------
// interning: the hash table (slot 13, capacity scalar 77) holds term id + 1, linear probing
// ---------------------------------------------------------------------------------------------------------------

func.func @kifk_hinsert(%c: !llvm.ptr, %t: i64) {
  %k13 = arith.constant 13 : i64
  %capj = arith.constant 77 : i64
  %one = arith.constant 1 : i64
  %z = arith.constant 0 : i64
  %h = func.call @kifk_th(%c, %t) : (!llvm.ptr, i64) -> i64
  %cap = func.call @kifk_sget(%c, %capj) : (!llvm.ptr, i64) -> i64
  %mask = arith.subi %cap, %one : i64
  %i0 = arith.andi %h, %mask : i64
  %slot = scf.while (%i = %i0) : (i64) -> i64 {
    %v = func.call @kifk_aget(%c, %k13, %i) : (!llvm.ptr, i64, i64) -> i64
    %busy = arith.cmpi ne, %v, %z : i64
    scf.condition(%busy) %i : i64
  } do {
  ^bb0(%i1: i64):
    %n0 = arith.addi %i1, %one : i64
    %n = arith.andi %n0, %mask : i64
    scf.yield %n : i64
  }
  %tp1 = arith.addi %t, %one : i64
  func.call @kifk_aput(%c, %k13, %slot, %tp1) : (!llvm.ptr, i64, i64, i64) -> ()
  %hn = func.call @kifk_sget(%c, %z) : (!llvm.ptr, i64) -> i64
  %z4 = arith.constant 4 : i64
  %hn1 = func.call @kifk_sget(%c, %z4) : (!llvm.ptr, i64) -> i64
  %hn2 = arith.addi %hn1, %one : i64
  func.call @kifk_sset(%c, %z4, %hn2) : (!llvm.ptr, i64, i64) -> ()
  return
}

// the table holds every term: grow (double, at least 1024) and reinsert all when (HN + 1) * 2 > capacity
func.func @kifk_hensure(%c: !llvm.ptr) {
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %z = arith.constant 0 : i64
  %c4 = arith.constant 4 : i64
  %c77 = arith.constant 77 : i64
  %c1024 = arith.constant 1024 : i64
  %c8 = arith.constant 8 : i64
  %k13 = arith.constant 13 : i64
  %hn = func.call @kifk_sget(%c, %c4) : (!llvm.ptr, i64) -> i64
  %cap = func.call @kifk_sget(%c, %c77) : (!llvm.ptr, i64) -> i64
  %hn1 = arith.addi %hn, %one : i64
  %need = arith.muli %hn1, %two : i64
  %grow = arith.cmpi sgt, %need, %cap : i64
  scf.if %grow {
    %dbl = arith.muli %cap, %two : i64
    %nc = arith.maxsi %dbl, %c1024 : i64
    %old = func.call @kifk_pslot(%c, %k13) : (!llvm.ptr, i64) -> !llvm.ptr
    %np = llvm.call @calloc(%nc, %c8) : (i64, i64) -> !llvm.ptr
    func.call @kifk_setp(%c, %k13, %np) : (!llvm.ptr, i64, !llvm.ptr) -> ()
    func.call @kifk_sset(%c, %c77, %nc) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %c4, %z) : (!llvm.ptr, i64, i64) -> ()
    %nt = func.call @kifk_sget(%c, %z) : (!llvm.ptr, i64) -> i64
    scf.while (%t = %z) : (i64) -> i64 {
      %lt = arith.cmpi slt, %t, %nt : i64
      scf.condition(%lt) %t : i64
    } do {
    ^bb0(%t1: i64):
      func.call @kifk_hinsert(%c, %t1) : (!llvm.ptr, i64) -> ()
      %t2 = arith.addi %t1, %one : i64
      scf.yield %t2 : i64
    }
    llvm.call @free(%old) : (!llvm.ptr) -> ()
  }
  return
}

// FNV-1a over the pool bytes at off .. off + n
func.func @kifk_hbytes(%c: !llvm.ptr, %off: i64, %n: i64) -> i64 {
  %seed = arith.constant 1469598103934665603 : i64
  %prime = arith.constant 1099511628211 : i64
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %r:2 = scf.while (%i = %z, %h = %seed) : (i64, i64) -> (i64, i64) {
    %lt = arith.cmpi slt, %i, %n : i64
    scf.condition(%lt) %i, %h : i64, i64
  } do {
  ^bb0(%i1: i64, %h1: i64):
    %p = arith.addi %off, %i1 : i64
    %b = func.call @kifk_bget(%c, %p) : (!llvm.ptr, i64) -> i64
    %x = arith.xori %h1, %b : i64
    %h2 = arith.muli %x, %prime : i64
    %i2 = arith.addi %i1, %one : i64
    scf.yield %i2, %h2 : i64, i64
  }
  return %r#1 : i64
}

// the same over a list's kids, which sit in the kid stack at base
func.func @kifk_hkids(%c: !llvm.ptr, %base: i64, %n: i64) -> i64 {
  %seed = arith.constant 1469598103934665603 : i64
  %prime = arith.constant 1099511628211 : i64
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %k16 = arith.constant 16 : i64
  %r:2 = scf.while (%i = %z, %h = %seed) : (i64, i64) -> (i64, i64) {
    %lt = arith.cmpi slt, %i, %n : i64
    scf.condition(%lt) %i, %h : i64, i64
  } do {
  ^bb0(%i1: i64, %h1: i64):
    %p = arith.addi %base, %i1 : i64
    %v = func.call @kifk_aget(%c, %k16, %p) : (!llvm.ptr, i64, i64) -> i64
    %x = arith.xori %h1, %v : i64
    %h2 = arith.muli %x, %prime : i64
    %i2 = arith.addi %i1, %one : i64
    scf.yield %i2, %h2 : i64, i64
  }
  return %r#1 : i64
}

// 1 when atom or variable t has text off .. off + n
func.func @kifk_matchatom(%c: !llvm.ptr, %t: i64, %off: i64, %n: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %k = func.call @kifk_tk(%c, %t) : (!llvm.ptr, i64) -> i64
  %tl = func.call @kifk_tlen(%c, %t) : (!llvm.ptr, i64) -> i64
  %two = arith.constant 2 : i64
  %isa = arith.cmpi ne, %k, %two : i64
  %lenok = arith.cmpi eq, %tl, %n : i64
  %g = arith.andi %isa, %lenok : i1
  %res = scf.if %g -> (i64) {
    %toff = func.call @kifk_toff(%c, %t) : (!llvm.ptr, i64) -> i64
    %k15 = arith.constant 15 : i64
    %pl = func.call @kifk_pslot(%c, %k15) : (!llvm.ptr, i64) -> !llvm.ptr
    %pa = llvm.getelementptr %pl[%toff] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %pb = llvm.getelementptr %pl[%off] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %pos = arith.cmpi sgt, %n, %z : i64
    %eqb = scf.if %pos -> (i64) {
      %m = llvm.call @memcmp(%pa, %pb, %n) : (!llvm.ptr, !llvm.ptr, i64) -> i32
      %m64 = arith.extsi %m : i32 to i64
      %same = arith.cmpi eq, %m64, %z : i64
      %se = arith.extui %same : i1 to i64
      scf.yield %se : i64
    } else {
      scf.yield %one : i64
    }
    scf.yield %eqb : i64
  } else {
    scf.yield %z : i64
  }
  return %res : i64
}

// ---------------------------------------------------------------------------------------------------------------
// interning of new terms (the caller has the text or the kids in place)
// ---------------------------------------------------------------------------------------------------------------

// the atom or variable whose text the caller appended to the pool at off .. off + n: its id (the bytes are given back
// when the text is interned already)
func.func @kifk_intern_atom(%c: !llvm.ptr, %off: i64, %n: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %c3 = arith.constant 3 : i64
  %c63 = arith.constant 63 : i64
  %ge2 = arith.cmpi sge, %n, %c2 : i64
  %isv = scf.if %ge2 -> (i64) {
    %b = func.call @kifk_bget(%c, %off) : (!llvm.ptr, i64) -> i64
    %q = arith.cmpi eq, %b, %c63 : i64
    %qe = arith.extui %q : i1 to i64
    scf.yield %qe : i64
  } else {
    scf.yield %z : i64
  }
  %h = func.call @kifk_hbytes(%c, %off, %n) : (!llvm.ptr, i64, i64) -> i64
  func.call @kifk_hensure(%c) : (!llvm.ptr) -> ()
  %f = func.call @kifk_hfind_atom(%c, %off, %n, %h) : (!llvm.ptr, i64, i64, i64) -> i64
  %found = arith.cmpi sge, %f, %z : i64
  %res = scf.if %found -> (i64) {
    func.call @kifk_sset(%c, %c3, %off) : (!llvm.ptr, i64, i64) -> ()
    scf.yield %f : i64
  } else {
    %t = func.call @kifk_newterm(%c) : (!llvm.ptr) -> i64
    %k0 = arith.constant 0 : i64
    %k1 = arith.constant 1 : i64
    %k2 = arith.constant 2 : i64
    %k3 = arith.constant 3 : i64
    %k4 = arith.constant 4 : i64
    %k5 = arith.constant 5 : i64
    %k6 = arith.constant 6 : i64
    %nv = arith.subi %one, %isv : i64
    func.call @kifk_aput(%c, %k0, %t, %isv) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k1, %t, %off) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k2, %t, %n) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k3, %t, %z) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k4, %t, %z) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k5, %t, %nv) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k6, %t, %h) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_hinsert(%c, %t) : (!llvm.ptr, i64) -> ()
    scf.yield %t : i64
  }
  return %res : i64
}

// the list whose kids are in the kid stack at base .. base + n: its id (equal lists are one term)
func.func @kifk_intern_list(%c: !llvm.ptr, %base: i64, %n: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %c1 = arith.constant 1 : i64
  %c3 = arith.constant 3 : i64
  %c8 = arith.constant 8 : i64
  %c14 = arith.constant 14 : i64
  %c15 = arith.constant 15 : i64
  %c16 = arith.constant 16 : i64
  %c32 = arith.constant 32 : i64
  %c40 = arith.constant 40 : i64
  %c41 = arith.constant 41 : i64
  func.call @kifk_hensure(%c) : (!llvm.ptr) -> ()
  %h = func.call @kifk_hkids(%c, %base, %n) : (!llvm.ptr, i64, i64) -> i64
  %f = func.call @kifk_hfind_list(%c, %base, %n, %h) : (!llvm.ptr, i64, i64, i64) -> i64
  %found = arith.cmpi sge, %f, %z : i64
  %res = scf.if %found -> (i64) {
    scf.yield %f : i64
  } else {
    %kidoff = func.call @kifk_sget(%c, %c1) : (!llvm.ptr, i64) -> i64
    %kn = arith.addi %kidoff, %n : i64
    func.call @kifk_reserve(%c, %c14, %kn, %c8) : (!llvm.ptr, i64, i64, i64) -> ()
    // the kids into the kid array, and the sum of their text lengths
    %sl:2 = scf.while (%i = %z, %acc = %z) : (i64, i64) -> (i64, i64) {
      %lt = arith.cmpi slt, %i, %n : i64
      scf.condition(%lt) %i, %acc : i64, i64
    } do {
    ^bb0(%i1: i64, %a1: i64):
      %p = arith.addi %base, %i1 : i64
      %kv = func.call @kifk_aget(%c, %c16, %p) : (!llvm.ptr, i64, i64) -> i64
      %d = arith.addi %kidoff, %i1 : i64
      func.call @kifk_aput(%c, %c14, %d, %kv) : (!llvm.ptr, i64, i64, i64) -> ()
      %tl = func.call @kifk_tlen(%c, %kv) : (!llvm.ptr, i64) -> i64
      %a2 = arith.addi %a1, %tl : i64
      %i2 = arith.addi %i1, %one : i64
      scf.yield %i2, %a2 : i64, i64
    }
    func.call @kifk_sset(%c, %c1, %kn) : (!llvm.ptr, i64, i64) -> ()
    %nm1 = arith.subi %n, %one : i64
    %seps = arith.maxsi %nm1, %z : i64
    %tot0 = arith.addi %sl#1, %seps : i64
    %tot = arith.addi %tot0, %two : i64
    %off = func.call @kifk_sget(%c, %c3) : (!llvm.ptr, i64) -> i64
    %offe = arith.addi %off, %tot : i64
    func.call @kifk_reserve(%c, %c15, %offe, %one) : (!llvm.ptr, i64, i64, i64) -> ()
    // ( kid kid ... ): a space before every kid but the first, each kid's text copied in
    func.call @kifk_bput(%c, %off, %c40) : (!llvm.ptr, i64, i64) -> ()
    %q0 = arith.addi %off, %one : i64
    %pe:2 = scf.while (%i3 = %z, %q1 = %q0) : (i64, i64) -> (i64, i64) {
      %lt3 = arith.cmpi slt, %i3, %n : i64
      scf.condition(%lt3) %i3, %q1 : i64, i64
    } do {
    ^bb0(%i4: i64, %q2: i64):
      %isz = arith.cmpi sgt, %i4, %z : i64
      scf.if %isz {
        func.call @kifk_bput(%c, %q2, %c32) : (!llvm.ptr, i64, i64) -> ()
      }
      %sp = arith.extui %isz : i1 to i64
      %q3 = arith.addi %q2, %sp : i64
      %kp = arith.addi %base, %i4 : i64
      %kt = func.call @kifk_aget(%c, %c16, %kp) : (!llvm.ptr, i64, i64) -> i64
      %kl = func.call @kifk_tlen(%c, %kt) : (!llvm.ptr, i64) -> i64
      %ko = func.call @kifk_toff(%c, %kt) : (!llvm.ptr, i64) -> i64
      %haslen = arith.cmpi sgt, %kl, %z : i64
      scf.if %haslen {
        %pool = func.call @kifk_pslot(%c, %c15) : (!llvm.ptr, i64) -> !llvm.ptr
        %dst = llvm.getelementptr %pool[%q3] : (!llvm.ptr, i64) -> !llvm.ptr, i8
        %src = llvm.getelementptr %pool[%ko] : (!llvm.ptr, i64) -> !llvm.ptr, i8
        llvm.call @memcpy(%dst, %src, %kl) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
      }
      %q4 = arith.addi %q3, %kl : i64
      %i5 = arith.addi %i4, %one : i64
      scf.yield %i5, %q4 : i64, i64
    }
    func.call @kifk_bput(%c, %pe#1, %c41) : (!llvm.ptr, i64, i64) -> ()
    func.call @kifk_sset(%c, %c3, %offe) : (!llvm.ptr, i64, i64) -> ()
    // ground when every kid is
    %gr:2 = scf.while (%i6 = %z, %g = %one) : (i64, i64) -> (i64, i64) {
      %lt6 = arith.cmpi slt, %i6, %n : i64
      scf.condition(%lt6) %i6, %g : i64, i64
    } do {
    ^bb0(%i7: i64, %g1: i64):
      %p7 = arith.addi %base, %i7 : i64
      %kv7 = func.call @kifk_aget(%c, %c16, %p7) : (!llvm.ptr, i64, i64) -> i64
      %kg = func.call @kifk_tgrd(%c, %kv7) : (!llvm.ptr, i64) -> i64
      %g2 = arith.andi %g1, %kg : i64
      %i8 = arith.addi %i7, %one : i64
      scf.yield %i8, %g2 : i64, i64
    }
    %t = func.call @kifk_newterm(%c) : (!llvm.ptr) -> i64
    %k0 = arith.constant 0 : i64
    %k1 = arith.constant 1 : i64
    %k2 = arith.constant 2 : i64
    %k3 = arith.constant 3 : i64
    %k4 = arith.constant 4 : i64
    %k5 = arith.constant 5 : i64
    %k6 = arith.constant 6 : i64
    %two2 = arith.constant 2 : i64
    func.call @kifk_aput(%c, %k0, %t, %two2) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k1, %t, %off) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k2, %t, %tot) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k3, %t, %kidoff) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k4, %t, %n) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k5, %t, %gr#1) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k6, %t, %h) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_hinsert(%c, %t) : (!llvm.ptr, i64) -> ()
    scf.yield %t : i64
  }
  return %res : i64
}

// datalog.nix's compare of two terms' shows: -1, 0, 1 (unsigned bytes, then the shorter first)
func.func @kifk_cmp_text(%c: !llvm.ptr, %a: i64, %b: i64) -> i64 {
  %z = arith.constant 0 : i64
  %la = func.call @kifk_tlen(%c, %a) : (!llvm.ptr, i64) -> i64
  %lb = func.call @kifk_tlen(%c, %b) : (!llvm.ptr, i64) -> i64
  %oa = func.call @kifk_toff(%c, %a) : (!llvm.ptr, i64) -> i64
  %ob = func.call @kifk_toff(%c, %b) : (!llvm.ptr, i64) -> i64
  %lt = arith.cmpi slt, %la, %lb : i64
  %m = arith.select %lt, %la, %lb : i64
  %pos = arith.cmpi sgt, %m, %z : i64
  %mc = scf.if %pos -> (i64) {
    %k15 = arith.constant 15 : i64
    %pl = func.call @kifk_pslot(%c, %k15) : (!llvm.ptr, i64) -> !llvm.ptr
    %pa = llvm.getelementptr %pl[%oa] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %pb = llvm.getelementptr %pl[%ob] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %mm = llvm.call @memcmp(%pa, %pb, %m) : (!llvm.ptr, !llvm.ptr, i64) -> i32
    %mm64 = arith.extsi %mm : i32 to i64
    scf.yield %mm64 : i64
  } else {
    scf.yield %z : i64
  }
  %s1 = func.call @kifk_sign(%mc) : (i64) -> i64
  %dl = arith.subi %la, %lb : i64
  %s2 = func.call @kifk_sign(%dl) : (i64) -> i64
  %nz = arith.cmpi ne, %s1, %z : i64
  %res = arith.select %nz, %s1, %s2 : i64
  return %res : i64
}

// the value of var in the pairs at b0 .. b1 (the arena), or -1
func.func @kifk_bfind_range(%c: !llvm.ptr, %b0: i64, %b1: i64, %var: i64) -> i64 {
  %m1 = arith.constant -1 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %k23 = arith.constant 23 : i64
  %r:2 = scf.while (%p = %b0, %res = %m1) : (i64, i64) -> (i64, i64) {
    %lt = arith.cmpi slt, %p, %b1 : i64
    %nf = arith.cmpi eq, %res, %m1 : i64
    %go = arith.andi %lt, %nf : i1
    scf.condition(%go) %p, %res : i64, i64
  } do {
  ^bb0(%p1: i64, %r1: i64):
    %v = func.call @kifk_aget(%c, %k23, %p1) : (!llvm.ptr, i64, i64) -> i64
    %hit = arith.cmpi eq, %v, %var : i64
    %val = scf.if %hit -> (i64) {
      %p2 = arith.addi %p1, %one : i64
      %w = func.call @kifk_aget(%c, %k23, %p2) : (!llvm.ptr, i64, i64) -> i64
      scf.yield %w : i64
    } else {
      scf.yield %m1 : i64
    }
    %p3 = arith.addi %p1, %two : i64
    scf.yield %p3, %val : i64, i64
  }
  return %r#1 : i64
}

// the value of var in the state record rec: [nb][nu][used x nu][binds x 2nb]
func.func @kifk_bfind(%c: !llvm.ptr, %rec: i64, %var: i64) -> i64 {
  %two = arith.constant 2 : i64
  %k23 = arith.constant 23 : i64
  %one = arith.constant 1 : i64
  %nb = func.call @kifk_aget(%c, %k23, %rec) : (!llvm.ptr, i64, i64) -> i64
  %rn = arith.addi %rec, %one : i64
  %nu = func.call @kifk_aget(%c, %k23, %rn) : (!llvm.ptr, i64, i64) -> i64
  %b0a = arith.addi %rec, %two : i64
  %b0 = arith.addi %b0a, %nu : i64
  %nb2 = arith.muli %nb, %two : i64
  %b1 = arith.addi %b0, %nb2 : i64
  %v = func.call @kifk_bfind_range(%c, %b0, %b1, %var) : (!llvm.ptr, i64, i64, i64) -> i64
  return %v : i64
}

// datalog.nix's subst: a variable its binding, a list rebuilt when it keeps a variable, anything else itself
func.func @kifk_subst(%c: !llvm.ptr, %t: i64, %rec: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %m1 = arith.constant -1 : i64
  %k = func.call @kifk_tk(%c, %t) : (!llvm.ptr, i64) -> i64
  %isv = arith.cmpi eq, %k, %one : i64
  %res = scf.if %isv -> (i64) {
    %x = func.call @kifk_bfind(%c, %rec, %t) : (!llvm.ptr, i64, i64) -> i64
    %neg = arith.cmpi slt, %x, %z : i64
    %y = arith.select %neg, %t, %x : i64
    scf.yield %y : i64
  } else {
    %two = arith.constant 2 : i64
    %isl = arith.cmpi eq, %k, %two : i64
    %g = func.call @kifk_tgrd(%c, %t) : (!llvm.ptr, i64) -> i64
    %gz = arith.cmpi eq, %g, %z : i64
    %need = arith.andi %isl, %gz : i1
    %r2 = scf.if %need -> (i64) {
      %n = func.call @kifk_tkn(%c, %t) : (!llvm.ptr, i64) -> i64
      %k1 = arith.constant 1 : i64
      %k2 = arith.constant 2 : i64
      %k16 = arith.constant 16 : i64
      %base = func.call @kifk_sget(%c, %k2) : (!llvm.ptr, i64) -> i64
      %top = arith.addi %base, %n : i64
      func.call @kifk_reserve(%c, %k16, %top, %one) : (!llvm.ptr, i64, i64, i64) -> ()
      %ks = arith.constant 8 : i64
      func.call @kifk_sset(%c, %k2, %top) : (!llvm.ptr, i64, i64) -> ()
      %ig = scf.while (%i = %z) : (i64) -> i64 {
        %lt = arith.cmpi slt, %i, %n : i64
        scf.condition(%lt) %i : i64
      } do {
      ^bb0(%i1: i64):
        %kd = func.call @kifk_kid(%c, %t, %i1) : (!llvm.ptr, i64, i64) -> i64
        %v = func.call @kifk_subst(%c, %kd, %rec) : (!llvm.ptr, i64, i64) -> i64
        %pp = arith.addi %base, %i1 : i64
        func.call @kifk_aput(%c, %k16, %pp, %v) : (!llvm.ptr, i64, i64, i64) -> ()
        %i2 = arith.addi %i1, %one : i64
        scf.yield %i2 : i64
      }
      %r = func.call @kifk_intern_list(%c, %base, %n) : (!llvm.ptr, i64, i64) -> i64
      func.call @kifk_sset(%c, %k2, %base) : (!llvm.ptr, i64, i64) -> ()
      scf.yield %r : i64
    } else {
      scf.yield %t : i64
    }
    scf.yield %r2 : i64
  }
  return %res : i64
}

// the arena's top
func.func @kifk_push(%c: !llvm.ptr, %v: i64) {
  %one = arith.constant 1 : i64
  %k23 = arith.constant 23 : i64
  %z = arith.constant 0 : i64
  %j7 = arith.constant 7 : i64
  %top = func.call @kifk_sget(%c, %j7) : (!llvm.ptr, i64) -> i64
  %need = arith.addi %top, %one : i64
  func.call @kifk_reserve(%c, %k23, %need, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k23, %top, %v) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_sset(%c, %j7, %need) : (!llvm.ptr, i64, i64) -> ()
  return
}

// arena words dst .. dst + n from src .. src + n (dst <= src, or disjoint)
func.func @kifk_acopy(%c: !llvm.ptr, %dst: i64, %src: i64, %n: i64) {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %k23 = arith.constant 23 : i64
  %ig = scf.while (%i = %z) : (i64) -> i64 {
    %lt = arith.cmpi slt, %i, %n : i64
    scf.condition(%lt) %i : i64
  } do {
  ^bb0(%i1: i64):
    %s = arith.addi %src, %i1 : i64
    %v = func.call @kifk_aget(%c, %k23, %s) : (!llvm.ptr, i64, i64) -> i64
    %d = arith.addi %dst, %i1 : i64
    func.call @kifk_aput(%c, %k23, %d, %v) : (!llvm.ptr, i64, i64, i64) -> ()
    %i2 = arith.addi %i1, %one : i64
    scf.yield %i2 : i64
  }
  return
}

// the words of record r: 2 + nu + 2 nb
func.func @kifk_rlen(%c: !llvm.ptr, %r: i64) -> i64 {
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %k23 = arith.constant 23 : i64
  %nb = func.call @kifk_aget(%c, %k23, %r) : (!llvm.ptr, i64, i64) -> i64
  %rn = arith.addi %r, %one : i64
  %nu = func.call @kifk_aget(%c, %k23, %rn) : (!llvm.ptr, i64, i64) -> i64
  %nb2 = arith.muli %nb, %two : i64
  %a = arith.addi %two, %nu : i64
  %l = arith.addi %a, %nb2 : i64
  return %l : i64
}

// record r again at the top of the arena
func.func @kifk_copyrec(%c: !llvm.ptr, %r: i64) {
  %z = arith.constant 0 : i64
  %j7 = arith.constant 7 : i64
  %top = func.call @kifk_sget(%c, %j7) : (!llvm.ptr, i64) -> i64
  %l = func.call @kifk_rlen(%c, %r) : (!llvm.ptr, i64) -> i64
  %end = arith.addi %top, %l : i64
  %k23 = arith.constant 23 : i64
  func.call @kifk_reserve(%c, %k23, %end, %l) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_acopy(%c, %top, %r, %l) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_sset(%c, %j7, %end) : (!llvm.ptr, i64, i64) -> ()
  return
}

// unify pattern p with ground f, appending the bindings to the record under construction at R (its used list is
// before them, its bindings run to the arena's top): 1 when they agree
func.func @kifk_unify(%c: !llvm.ptr, %p: i64, %f: i64, %R: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %k23 = arith.constant 23 : i64
  %j7 = arith.constant 7 : i64
  %kp = func.call @kifk_tk(%c, %p) : (!llvm.ptr, i64) -> i64
  %isv = arith.cmpi eq, %kp, %one : i64
  %isl = arith.cmpi eq, %kp, %two : i64
  %res = scf.if %isv -> (i64) {
    %Rn = arith.addi %R, %one : i64
    %nu = func.call @kifk_aget(%c, %k23, %Rn) : (!llvm.ptr, i64, i64) -> i64
    %ub = arith.addi %R, %two : i64
    %b0 = arith.addi %ub, %nu : i64
    %b1 = func.call @kifk_sget(%c, %j7) : (!llvm.ptr, i64) -> i64
    %x = func.call @kifk_bfind_range(%c, %b0, %b1, %p) : (!llvm.ptr, i64, i64, i64) -> i64
    %has = arith.cmpi sge, %x, %z : i64
    %r = scf.if %has -> (i64) {
      %eqx = arith.cmpi eq, %x, %f : i64
      %ex = arith.extui %eqx : i1 to i64
      scf.yield %ex : i64
    } else {
      func.call @kifk_push(%c, %p) : (!llvm.ptr, i64, i64) -> ()
      func.call @kifk_push(%c, %f) : (!llvm.ptr, i64, i64) -> ()
      scf.yield %one : i64
    }
    scf.yield %r : i64
  } else {
    %r2 = scf.if %isl -> (i64) {
      %kf = func.call @kifk_tk(%c, %f) : (!llvm.ptr, i64) -> i64
      %tnp = func.call @kifk_tkn(%c, %p) : (!llvm.ptr, i64) -> i64
      %tnf = func.call @kifk_tkn(%c, %f) : (!llvm.ptr, i64) -> i64
      %fl = arith.cmpi eq, %kf, %two : i64
      %same = arith.cmpi eq, %tnp, %tnf : i64
      %ok0 = arith.andi %fl, %same : i1
      %r3 = scf.if %ok0 -> (i64) {
        %rr:2 = scf.while (%i = %z, %ok = %one) : (i64, i64) -> (i64, i64) {
          %lt = arith.cmpi slt, %i, %tnp : i64
          %g = arith.cmpi eq, %ok, %one : i64
          %go = arith.andi %lt, %g : i1
          scf.condition(%go) %i, %ok : i64, i64
        } do {
        ^bb0(%i1: i64, %ok1: i64):
          %kpi = func.call @kifk_kid(%c, %p, %i1) : (!llvm.ptr, i64, i64) -> i64
          %kfi = func.call @kifk_kid(%c, %f, %i1) : (!llvm.ptr, i64, i64) -> i64
          %u = func.call @kifk_unify(%c, %kpi, %kfi, %R) : (!llvm.ptr, i64, i64, i64) -> i64
          %i2 = arith.addi %i1, %one : i64
          scf.yield %i2, %u : i64, i64
        }
        scf.yield %rr#1 : i64
      } else {
        scf.yield %z : i64
      }
      scf.yield %r3 : i64
    } else {
      %eqa = arith.cmpi eq, %p, %f : i64
      %ea = arith.extui %eqa : i1 to i64
      scf.yield %ea : i64
    }
    scf.yield %r2 : i64
  }
  return %res : i64
}

// one candidate: the record r extended with the fact f matched by pat (f is the used fact); the record stays on
// the arena when it unifies, else the arena is cut back
func.func @kifk_try(%c: !llvm.ptr, %pat: i64, %mf: i64, %r: i64, %used: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %k23 = arith.constant 23 : i64
  %j7 = arith.constant 7 : i64
  %rn = arith.addi %r, %one : i64
  %nb = func.call @kifk_aget(%c, %k23, %r) : (!llvm.ptr, i64, i64) -> i64
  %nu = func.call @kifk_aget(%c, %k23, %rn) : (!llvm.ptr, i64, i64) -> i64
  %R = func.call @kifk_sget(%c, %j7) : (!llvm.ptr, i64) -> i64
  %base = arith.addi %R, %nu : i64
  %base3 = arith.addi %base, %two : i64
  %base4 = arith.addi %base3, %one : i64
  %nb2 = arith.muli %nb, %two : i64
  %need = arith.addi %base4, %nb2 : i64
  func.call @kifk_reserve(%c, %k23, %need, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k23, %R, %z) : (!llvm.ptr, i64, i64, i64) -> ()
  %nu1 = arith.addi %nu, %one : i64
  func.call @kifk_aput(%c, %k23, %rn, %nu1) : (!llvm.ptr, i64, i64, i64) -> ()
  %Ru = arith.addi %R, %two : i64
  func.call @kifk_acopy(%c, %Ru, %rn, %nu) : (!llvm.ptr, i64, i64, i64) -> ()
  %ur = arith.addi %Ru, %nu : i64
  func.call @kifk_aput(%c, %k23, %ur, %used) : (!llvm.ptr, i64, i64, i64) -> ()
  %srcb0 = arith.addi %r, %two : i64
  %srcb = arith.addi %srcb0, %nu : i64
  %bdst = arith.addi %ur, %one : i64
  func.call @kifk_acopy(%c, %bdst, %srcb, %nb2) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_sset(%c, %j7, %need) : (!llvm.ptr, i64, i64) -> ()
  %ok = func.call @kifk_unify(%c, %pat, %mf, %R) : (!llvm.ptr, i64, i64, i64) -> i64
  %okb = arith.cmpi eq, %ok, %one : i64
  scf.if %okb {
    %top = func.call @kifk_sget(%c, %j7) : (!llvm.ptr, i64) -> i64
    %bl = arith.subi %top, %bdst : i64
    %nbf = arith.divsi %bl, %two : i64
    func.call @kifk_aput(%c, %k23, %R, %nbf) : (!llvm.ptr, i64, i64, i64) -> ()
  } else {
    func.call @kifk_sset(%c, %j7, %R) : (!llvm.ptr, i64, i64) -> ()
  }
  return %ok : i64
}

// the states a premise gives from the one record r, appended to the arena (datalog.nix's step)
func.func @kifk_stepone(%c: !llvm.ptr, %p: i64, %r: i64) {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %c3 = arith.constant 3 : i64
  %c4 = arith.constant 4 : i64
  %c5 = arith.constant 5 : i64
  %m1 = arith.constant -1 : i64
  %pk = func.call @kifk_tk(%c, %p) : (!llvm.ptr, i64) -> i64
  %isl = arith.cmpi eq, %pk, %c2 : i64
  %pn = scf.if %isl -> (i64) {
    %x = func.call @kifk_tkn(%c, %p) : (!llvm.ptr, i64) -> i64
    scf.yield %x : i64
  } else {
    scf.yield %z : i64
  }
  %hasp = arith.cmpi sgt, %pn, %z : i64
  %h = scf.if %hasp -> (i64) {
    %x_u2 = func.call @kifk_kid(%c, %p, %z) : (!llvm.ptr, i64, i64) -> i64
    scf.yield %x_u2 : i64
  } else {
    scf.yield %m1 : i64
  }
  %s12 = arith.constant 12 : i64
  %s13 = arith.constant 13 : i64
  %s14 = arith.constant 14 : i64
  %s15 = arith.constant 15 : i64
  %s16 = arith.constant 16 : i64
  %s11 = arith.constant 11 : i64
  %hAnd = func.call @kifk_sget(%c, %s12) : (!llvm.ptr, i64) -> i64
  %hEx = func.call @kifk_sget(%c, %s13) : (!llvm.ptr, i64) -> i64
  %hNot = func.call @kifk_sget(%c, %s14) : (!llvm.ptr, i64) -> i64
  %hEq = func.call @kifk_sget(%c, %s15) : (!llvm.ptr, i64) -> i64
  %hIns = func.call @kifk_sget(%c, %s16) : (!llvm.ptr, i64) -> i64
  %onto = func.call @kifk_sget(%c, %s11) : (!llvm.ptr, i64) -> i64
  %eAnd = arith.cmpi eq, %h, %hAnd : i64
  %ge2 = arith.cmpi sge, %pn, %c2 : i64
  %ge3 = arith.cmpi sge, %pn, %c3 : i64
  %eq3 = arith.cmpi eq, %pn, %c3 : i64
  %eEx = arith.cmpi eq, %h, %hEx : i64
  %cEx = arith.andi %eEx, %ge3 : i1
  %eNot = arith.cmpi eq, %h, %hNot : i64
  %cNot = arith.andi %eNot, %ge2 : i1
  %eEq = arith.cmpi eq, %h, %hEq : i64
  %cEq = arith.andi %eEq, %ge3 : i1
  %eIns = arith.cmpi eq, %h, %hIns : i64
  %onOn = arith.cmpi eq, %onto, %one : i64
  %cIns0 = arith.andi %eIns, %onOn : i1
  %cIns = arith.andi %cIns0, %eq3 : i1
  // the code: 0 and, 1 exists, 2 not, 3 equal, 4 instance (with an ontology), 5 a pattern
  %code4 = arith.select %cIns, %c4, %c5 : i64
  %code3 = arith.select %cEq, %c3, %code4 : i64
  %code2 = arith.select %cNot, %c2, %code3 : i64
  %code1 = arith.select %cEx, %one, %code2 : i64
  %code = arith.select %eAnd, %z, %code1 : i64
  %d0 = arith.cmpi eq, %code, %z : i64
  scf.if %d0 {
    func.call @kifk_s_and(%c, %p, %r) : (!llvm.ptr, i64, i64) -> ()
  } else {
    %d1 = arith.cmpi eq, %code, %one : i64
    scf.if %d1 {
      func.call @kifk_s_exists(%c, %p, %r) : (!llvm.ptr, i64, i64) -> ()
    } else {
      %d2 = arith.cmpi eq, %code, %c2 : i64
      scf.if %d2 {
        func.call @kifk_s_not(%c, %p, %r) : (!llvm.ptr, i64, i64) -> ()
      } else {
        %d3 = arith.cmpi eq, %code, %c3 : i64
        scf.if %d3 {
          func.call @kifk_s_equal(%c, %p, %r) : (!llvm.ptr, i64, i64) -> ()
        } else {
          %d4 = arith.cmpi eq, %code, %c4 : i64
          scf.if %d4 {
            func.call @kifk_s_instance(%c, %p, %r) : (!llvm.ptr, i64, i64) -> ()
          } else {
            func.call @kifk_s_generic(%c, %p, %r) : (!llvm.ptr, i64, i64) -> ()
          }
        }
      }
    }
  }
  return
}

// datalog.nix's `and`: the premises one after another, each over all the states the ones before gave (the states of
// the last one end at the top; the result is moved down to where this premise's states started)
func.func @kifk_s_and(%c: !llvm.ptr, %p: i64, %r: i64) {
  %one = arith.constant 1 : i64
  %j7 = arith.constant 7 : i64
  %x0 = func.call @kifk_sget(%c, %j7) : (!llvm.ptr, i64) -> i64
  %pn = func.call @kifk_tkn(%c, %p) : (!llvm.ptr, i64) -> i64
  %isone = arith.cmpi eq, %pn, %one : i64
  scf.if %isone {
    func.call @kifk_copyrec(%c, %r) : (!llvm.ptr, i64) -> ()
  } else {
    %rl = func.call @kifk_rlen(%c, %r) : (!llvm.ptr, i64) -> i64
    %rend = arith.addi %r, %rl : i64
    %fin:3 = scf.while (%i = %one, %s0 = %r, %s1 = %rend) : (i64, i64, i64) -> (i64, i64, i64) {
      %lt = arith.cmpi slt, %i, %pn : i64
      scf.condition(%lt) %i, %s0, %s1 : i64, i64, i64
    } do {
    ^bb0(%i1: i64, %a0: i64, %a1: i64):
      %kc = func.call @kifk_kid(%c, %p, %i1) : (!llvm.ptr, i64, i64) -> i64
      %st:2 = func.call @kifk_steplist(%c, %kc, %a0, %a1) : (!llvm.ptr, i64, i64, i64) -> (i64, i64)
      %i2 = arith.addi %i1, %one : i64
      scf.yield %i2, %st#0, %st#1 : i64, i64, i64
    }
    %len = arith.subi %fin#2, %fin#1 : i64
    func.call @kifk_acopy(%c, %x0, %fin#1, %len) : (!llvm.ptr, i64, i64, i64) -> ()
    %xl = arith.addi %x0, %len : i64
    func.call @kifk_sset(%c, %j7, %xl) : (!llvm.ptr, i64, i64) -> ()
  }
  return
}

// `exists vars p`: p
func.func @kifk_s_exists(%c: !llvm.ptr, %p: i64, %r: i64) {
  %c2 = arith.constant 2 : i64
  %q = func.call @kifk_kid(%c, %p, %c2) : (!llvm.ptr, i64, i64) -> i64
  func.call @kifk_stepone(%c, %q, %r) : (!llvm.ptr, i64, i64) -> ()
  return
}

// `not p`: the state when p gives none from it
func.func @kifk_s_not(%c: !llvm.ptr, %p: i64, %r: i64) {
  %one = arith.constant 1 : i64
  %j7 = arith.constant 7 : i64
  %mark = func.call @kifk_sget(%c, %j7) : (!llvm.ptr, i64) -> i64
  %rl = func.call @kifk_rlen(%c, %r) : (!llvm.ptr, i64) -> i64
  %rend = arith.addi %r, %rl : i64
  %sub = func.call @kifk_kid(%c, %p, %one) : (!llvm.ptr, i64, i64) -> i64
  %st:2 = func.call @kifk_steplist(%c, %sub, %r, %rend) : (!llvm.ptr, i64, i64, i64) -> (i64, i64)
  func.call @kifk_sset(%c, %j7, %mark) : (!llvm.ptr, i64, i64) -> ()
  %emp = arith.cmpi eq, %st#0, %st#1 : i64
  scf.if %emp {
    func.call @kifk_copyrec(%c, %r) : (!llvm.ptr, i64) -> ()
  }
  return
}

// `equal a b`: the state when a and b substitute to the same term
func.func @kifk_s_equal(%c: !llvm.ptr, %p: i64, %r: i64) {
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %k1 = func.call @kifk_kid(%c, %p, %one) : (!llvm.ptr, i64, i64) -> i64
  %k2 = func.call @kifk_kid(%c, %p, %two) : (!llvm.ptr, i64, i64) -> i64
  %a = func.call @kifk_subst(%c, %k1, %r) : (!llvm.ptr, i64, i64) -> i64
  %b = func.call @kifk_subst(%c, %k2, %r) : (!llvm.ptr, i64, i64) -> i64
  %eq = arith.cmpi eq, %a, %b : i64
  scf.if %eq {
    func.call @kifk_copyrec(%c, %r) : (!llvm.ptr, i64, i64) -> ()
  }
  return
}

// a pattern: the entries its substitution is an index of (or the whole round), each one unified
func.func @kifk_s_generic(%c: !llvm.ptr, %p: i64, %r: i64) {
  %one = arith.constant 1 : i64
  %q = func.call @kifk_subst(%c, %p, %r) : (!llvm.ptr, i64, i64) -> i64
  %cs:3 = func.call @kifk_cands(%c, %q) : (!llvm.ptr, i64) -> (i64, i64, i64)
  %ig = scf.while (%i = %cs#1) : (i64) -> i64 {
    %lt = arith.cmpi slt, %i, %cs#2 : i64
    scf.condition(%lt) %i : i64
  } do {
  ^bb0(%i1: i64):
    %ent = func.call @kifk_candat(%c, %cs#0, %i1) : (!llvm.ptr, i64, i64) -> i64
    %k17 = arith.constant 17 : i64
    %f = func.call @kifk_aget(%c, %k17, %ent) : (!llvm.ptr, i64, i64) -> i64
    %ign = func.call @kifk_try(%c, %p, %f, %r, %f) : (!llvm.ptr, i64, i64, i64, i64) -> i64
    %i2 = arith.addi %i1, %one : i64
    scf.yield %i2 : i64
  }
  return
}

// `(instance X C)` with an ontology and a class C: the instances whose class is a subclass of C
func.func @kifk_s_instance(%c: !llvm.ptr, %p: i64, %r: i64) {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %three = arith.constant 3 : i64
  %k16 = arith.constant 16 : i64
  %k20 = arith.constant 20 : i64
  %k26 = arith.constant 26 : i64
  %k17 = arith.constant 17 : i64
  %z_u3 = arith.constant 0 : i64
  %one_u4 = arith.constant 1 : i64
  %two_u5 = arith.constant 2 : i64
  %three_u6 = arith.constant 3 : i64
  %k2 = arith.constant 2 : i64
  %s16 = arith.constant 16 : i64
  %s20 = arith.constant 20 : i64
  %k26_u7 = arith.constant 26 : i64
  %k17_u8 = arith.constant 17 : i64
  %cq = func.call @kifk_kid(%c, %p, %two_u5) : (!llvm.ptr, i64, i64) -> i64
  %cl = func.call @kifk_subst(%c, %cq, %r) : (!llvm.ptr, i64, i64) -> i64
  %kc = func.call @kifk_tk(%c, %cl) : (!llvm.ptr, i64) -> i64
  %isv = arith.cmpi eq, %kc, %one_u4 : i64
  scf.if %isv {
    func.call @kifk_s_generic(%c, %p, %r) : (!llvm.ptr, i64, i64) -> ()
  } else {
    %ai = func.call @kifk_sget(%c, %s16) : (!llvm.ptr, i64) -> i64
    %n0 = func.call @kifk_sget(%c, %s20) : (!llvm.ptr, i64) -> i64
    %lo = func.call @kifk_bound(%c, %k26_u7, %n0, %ai, %z_u3, %z_u3, %z_u3) : (!llvm.ptr, i64, i64, i64, i64, i64, i64) -> i64
    %hi = func.call @kifk_bound(%c, %k26_u7, %n0, %ai, %z_u3, %z_u3, %one_u4) : (!llvm.ptr, i64, i64, i64, i64, i64, i64) -> i64
    %ig = scf.while (%i = %lo) : (i64) -> i64 {
      %lt = arith.cmpi slt, %i, %hi : i64
      scf.condition(%lt) %i : i64
    } do {
    ^bb0(%i1: i64):
      %ent = func.call @kifk_aget(%c, %k26_u7, %i1) : (!llvm.ptr, i64, i64) -> i64
      %f = func.call @kifk_aget(%c, %k17_u8, %ent) : (!llvm.ptr, i64, i64) -> i64
      %tf = func.call @kifk_tkn(%c, %f) : (!llvm.ptr, i64) -> i64
      %is3 = arith.cmpi eq, %tf, %three_u6 : i64
      scf.if %is3 {
        %fc = func.call @kifk_kid(%c, %f, %k2) : (!llvm.ptr, i64, i64) -> i64
        %x = func.call @kifk_isub(%c, %fc, %cl) : (!llvm.ptr, i64, i64) -> i64
        %ok = arith.cmpi eq, %x, %one_u4 : i64
        scf.if %ok {
          %mf = func.call @kifk_kid(%c, %f, %one_u4) : (!llvm.ptr, i64, i64) -> i64
          %a1 = func.call @kifk_kid(%c, %p, %one_u4) : (!llvm.ptr, i64, i64) -> i64
          %ign = func.call @kifk_try(%c, %a1, %mf, %r, %f) : (!llvm.ptr, i64, i64, i64, i64) -> i64
        }
      }
      %i2 = arith.addi %i1, %one_u4 : i64
      scf.yield %i2 : i64
    }
  }
  return
}

// the i-th entry of candidate kind k (0 the round's show order, 1 L0, 2 L2, 3 the single entry i)
func.func @kifk_candat(%c: !llvm.ptr, %k: i64, %i: i64) -> i64 {
  %k0 = arith.constant 0 : i64
  %k1 = arith.constant 1 : i64
  %k2 = arith.constant 2 : i64
  %is0 = arith.cmpi eq, %k, %k0 : i64
  %v = scf.if %is0 -> (i64) {
    %a = arith.constant 24 : i64
    %x = func.call @kifk_aget(%c, %a, %i) : (!llvm.ptr, i64, i64) -> i64
    scf.yield %x : i64
  } else {
    %is1 = arith.cmpi eq, %k, %k1 : i64
    %v1 = scf.if %is1 -> (i64) {
      %a_u9 = arith.constant 26 : i64
      %x_u10 = func.call @kifk_aget(%c, %a_u9, %i) : (!llvm.ptr, i64, i64) -> i64
      scf.yield %x_u10 : i64
    } else {
      %is2 = arith.cmpi eq, %k, %k2 : i64
      %v2 = scf.if %is2 -> (i64) {
        %a_u11 = arith.constant 28 : i64
        %x_u12 = func.call @kifk_aget(%c, %a_u11, %i) : (!llvm.ptr, i64, i64) -> i64
        scf.yield %x_u12 : i64
      } else {
        scf.yield %i : i64
      }
      scf.yield %v2 : i64
    }
    scf.yield %v1 : i64
  }
  return %v : i64
}

// the candidates of a premise whose substitution is q: (kind, lo, hi) as datalog.nix's `candidates`
func.func @kifk_cands(%c: !llvm.ptr, %q: i64) -> (i64, i64, i64) {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %three = arith.constant 3 : i64
  %m1 = arith.constant -1 : i64
  %g = func.call @kifk_tgrd(%c, %q) : (!llvm.ptr, i64) -> i64
  %isg = arith.cmpi eq, %g, %one : i64
  %k, %lo, %hi = scf.if %isg -> (i64, i64, i64) {
    %e = func.call @kifk_entryof(%c, %q) : (!llvm.ptr, i64) -> i64
    %has = arith.cmpi sge, %e, %z : i64
    %e1 = arith.addi %e, %one : i64
    %lo1 = arith.select %has, %e, %z : i64
    %hi1 = arith.select %has, %e1, %z : i64
    scf.yield %three, %lo1, %hi1 : i64, i64, i64
  } else {
    %pk = func.call @kifk_tk(%c, %q) : (!llvm.ptr, i64) -> i64
    %isl = arith.cmpi eq, %pk, %two : i64
    %pn = scf.if %isl -> (i64) {
      %x = func.call @kifk_tkn(%c, %q) : (!llvm.ptr, i64) -> i64
      scf.yield %x : i64
    } else {
      scf.yield %z : i64
    }
    %hasp = arith.cmpi sgt, %pn, %z : i64
    %h = scf.if %hasp -> (i64) {
      %x_u13 = func.call @kifk_kid(%c, %q, %z) : (!llvm.ptr, i64, i64) -> i64
      scf.yield %x_u13 : i64
    } else {
      scf.yield %m1 : i64
    }
    %hk = scf.if %hasp -> (i64) {
      %x_u14 = func.call @kifk_tk(%c, %h) : (!llvm.ptr, i64) -> i64
      scf.yield %x_u14 : i64
    } else {
      scf.yield %m1 : i64
    }
    %atomh = arith.cmpi eq, %hk, %z : i64
    %k2, %lo2, %hi2 = scf.if %atomh -> (i64, i64, i64) {
      %hasa = arith.cmpi sgt, %pn, %one : i64
      %sec = scf.if %hasa -> (i64) {
        %a = func.call @kifk_kid(%c, %q, %one) : (!llvm.ptr, i64, i64) -> i64
        %x_u15 = func.call @kifk_tk(%c, %a) : (!llvm.ptr, i64) -> i64
        scf.yield %x_u15 : i64
      } else {
        scf.yield %m1 : i64
      }
      %atoma = arith.cmpi eq, %sec, %z : i64
      %k3, %lo3, %hi3 = scf.if %atoma -> (i64, i64, i64) {
        %a2 = func.call @kifk_kid(%c, %q, %one) : (!llvm.ptr, i64, i64) -> i64
        %n2s = arith.constant 21 : i64
        %n2 = func.call @kifk_sget(%c, %n2s) : (!llvm.ptr, i64) -> i64
        %s28 = arith.constant 28 : i64
        %lo4 = func.call @kifk_bound(%c, %s28, %n2, %h, %a2, %one, %z) : (!llvm.ptr, i64, i64, i64, i64, i64, i64) -> i64
        %hi4 = func.call @kifk_bound(%c, %s28, %n2, %h, %a2, %one, %one) : (!llvm.ptr, i64, i64, i64, i64, i64, i64) -> i64
        scf.yield %two, %lo4, %hi4 : i64, i64, i64
      } else {
        %s20 = arith.constant 20 : i64
        %n0 = func.call @kifk_sget(%c, %s20) : (!llvm.ptr, i64) -> i64
        %s26 = arith.constant 26 : i64
        %lo5 = func.call @kifk_bound(%c, %s26, %n0, %h, %z, %z, %z) : (!llvm.ptr, i64, i64, i64, i64, i64, i64) -> i64
        %hi5 = func.call @kifk_bound(%c, %s26, %n0, %h, %z, %z, %one) : (!llvm.ptr, i64, i64, i64, i64, i64, i64) -> i64
        scf.yield %one, %lo5, %hi5 : i64, i64, i64
      }
      scf.yield %k3, %lo3, %hi3 : i64, i64, i64
    } else {
      %s26b = arith.constant 26 : i64
      %ec = func.call @kifk_sget(%c, %s26b) : (!llvm.ptr, i64) -> i64
      scf.yield %z, %z, %ec : i64, i64, i64
    }
    scf.yield %k2, %lo2, %hi2 : i64, i64, i64
  }
  return %k, %lo, %hi : i64, i64, i64
}

// the first index in slot's rows 0 .. n whose key is not below (h, a) (upper: above it): key is the head, and with
// two the first argument too
func.func @kifk_bound(%c: !llvm.ptr, %slot: i64, %n: i64, %h: i64, %a: i64, %two: i64, %upper: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %k17 = arith.constant 17 : i64
  %rl:2 = scf.while (%lo = %z, %hi = %n) : (i64, i64) -> (i64, i64) {
    %lt = arith.cmpi slt, %lo, %hi : i64
    scf.condition(%lt) %lo, %hi : i64, i64
  } do {
  ^bb0(%lo1: i64, %hi1: i64):
    %s = arith.addi %lo1, %hi1 : i64
    %mid = arith.shrsi %s, %one : i64
    %ent = func.call @kifk_aget(%c, %slot, %mid) : (!llvm.ptr, i64, i64) -> i64
    %f = func.call @kifk_aget(%c, %k17, %ent) : (!llvm.ptr, i64, i64) -> i64
    %cv = func.call @kifk_cmpkey(%c, %f, %h, %a, %two) : (!llvm.ptr, i64, i64, i64, i64) -> i64
    %le = arith.cmpi sle, %cv, %z : i64
    %lt0 = arith.cmpi slt, %cv, %z : i64
    %up = arith.cmpi eq, %upper, %one : i64
    %go = arith.select %up, %le, %lt0 : i1
    %mid1 = arith.addi %mid, %one : i64
    %lo2 = arith.select %go, %mid1, %lo1 : i64
    %hi2 = arith.select %go, %hi1, %mid : i64
    scf.yield %lo2, %hi2 : i64, i64
  }
  return %rl#0 : i64
}

// the sign of fact f's key against (h, a): its head, and with two its first argument
func.func @kifk_cmpkey(%c: !llvm.ptr, %f: i64, %h: i64, %a: i64, %two: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %k1 = func.call @kifk_kid(%c, %f, %z) : (!llvm.ptr, i64, i64) -> i64
  %dh = arith.subi %k1, %h : i64
  %s1 = func.call @kifk_sign(%dh) : (i64) -> i64
  %tw = arith.cmpi eq, %two, %one : i64
  %s1z = arith.cmpi eq, %s1, %z : i64
  %cond = arith.andi %tw, %s1z : i1
  %s2 = scf.if %cond -> (i64) {
    %k2 = func.call @kifk_kid(%c, %f, %one) : (!llvm.ptr, i64, i64) -> i64
    %da = arith.subi %k2, %a : i64
    %sa = func.call @kifk_sign(%da) : (i64) -> i64
    scf.yield %sa : i64
  } else {
    scf.yield %z : i64
  }
  %nz = arith.cmpi ne, %s1, %z : i64
  %res = arith.select %nz, %s1, %s2 : i64
  return %res : i64
}

// 1 when x is a (transitive) subclass of a by the ontology's edges, or x is a
func.func @kifk_isub(%c: !llvm.ptr, %x: i64, %a: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %eqx = arith.cmpi eq, %x, %a : i64
  %res = scf.if %eqx -> (i64) {
    scf.yield %one : i64
  } else {
    %kx = func.call @kifk_tk(%c, %x) : (!llvm.ptr, i64) -> i64
    %ka = func.call @kifk_tk(%c, %a) : (!llvm.ptr, i64) -> i64
    %lx = arith.cmpi eq, %kx, %two : i64
    %la = arith.cmpi eq, %ka, %two : i64
    %isl = arith.ori %lx, %la : i1
    %r2 = scf.if %isl -> (i64) {
      scf.yield %z : i64
    } else {
      %an = func.call @kifk_aget(%c, %z, %x) : (!llvm.ptr, i64, i64) -> i64
      %k10 = arith.constant 10 : i64
      %anc = func.call @kifk_aget(%c, %k10, %x) : (!llvm.ptr, i64, i64) -> i64
      %need = arith.cmpi slt, %anc, %z : i64
      scf.if %need {
        func.call @kifk_ancestors(%c, %x) : (!llvm.ptr, i64) -> ()
      }
      %k9 = arith.constant 9 : i64
      %start = func.call @kifk_aget(%c, %k9, %x) : (!llvm.ptr, i64, i64) -> i64
      %cnt = func.call @kifk_aget(%c, %k10, %x) : (!llvm.ptr, i64, i64) -> i64
      %k36 = arith.constant 36 : i64
      %fr:2 = scf.while (%j = %z, %fd = %z) : (i64, i64) -> (i64, i64) {
        %lt = arith.cmpi slt, %j, %cnt : i64
        %nf = arith.cmpi eq, %fd, %z : i64
        %go = arith.andi %lt, %nf : i1
        scf.condition(%go) %j, %fd : i64, i64
      } do {
      ^bb0(%j1: i64, %fd1: i64):
        %p = arith.addi %start, %j1 : i64
        %y = func.call @kifk_aget(%c, %k36, %p) : (!llvm.ptr, i64, i64) -> i64
        %hit = arith.cmpi eq, %y, %a : i64
        %hb = arith.extui %hit : i1 to i64
        %j2 = arith.addi %j1, %one : i64
        scf.yield %j2, %hb : i64, i64
      }
      scf.yield %fr#1 : i64
    }
    scf.yield %r2 : i64
  }
  return %res : i64
}

// the ancestors of x (the classes reached by its parent edges), memoized: ANCPOOL[ANCOFF[x] .. + ANCN[x])
func.func @kifk_ancestors(%c: !llvm.ptr, %x: i64) {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %s19 = arith.constant 19 : i64
  %s25 = arith.constant 25 : i64
  %s24 = arith.constant 24 : i64
  %k36 = arith.constant 36 : i64
  %k37 = arith.constant 37 : i64
  %k9 = arith.constant 9 : i64
  %k10 = arith.constant 10 : i64
  %k11 = arith.constant 11 : i64
  %st0 = func.call @kifk_sget(%c, %s19) : (!llvm.ptr, i64) -> i64
  %stamp = arith.addi %st0, %one : i64
  func.call @kifk_sset(%c, %s19, %stamp) : (!llvm.ptr, i64, i64) -> ()
  func.call @kifk_sset(%c, %s25, %z) : (!llvm.ptr, i64, i64) -> ()
  func.call @kifk_pushparents(%c, %x) : (!llvm.ptr, i64) -> ()
  %start = func.call @kifk_sget(%c, %s24) : (!llvm.ptr, i64) -> i64
  %dm = scf.while (%d = %z) : (i64) -> i64 {
    %sp = func.call @kifk_sget(%c, %s25) : (!llvm.ptr, i64) -> i64
    %go = arith.cmpi sgt, %sp, %z : i64
    scf.condition(%go) %d : i64
  } do {
  ^bb0(%d1: i64):
    %sp1 = func.call @kifk_sget(%c, %s25) : (!llvm.ptr, i64) -> i64
    %sp2 = arith.subi %sp1, %one : i64
    func.call @kifk_sset(%c, %s25, %sp2) : (!llvm.ptr, i64, i64) -> ()
    %y = func.call @kifk_aget(%c, %k37, %sp2) : (!llvm.ptr, i64, i64) -> i64
    %vis = func.call @kifk_aget(%c, %k11, %y) : (!llvm.ptr, i64, i64) -> i64
    %nv = arith.cmpi ne, %vis, %stamp : i64
    scf.if %nv {
      func.call @kifk_aput(%c, %k11, %y, %stamp) : (!llvm.ptr, i64, i64, i64) -> ()
      %top = func.call @kifk_sget(%c, %s24) : (!llvm.ptr, i64) -> i64
      %top1 = arith.addi %top, %one : i64
      %k36b = arith.constant 36 : i64
      func.call @kifk_reserve(%c, %k36b, %top1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
      func.call @kifk_aput(%c, %k36b, %top, %y) : (!llvm.ptr, i64, i64, i64) -> ()
      func.call @kifk_sset(%c, %s24, %top1) : (!llvm.ptr, i64, i64) -> ()
      func.call @kifk_pushparents(%c, %y) : (!llvm.ptr, i64) -> ()
    }
    scf.yield %d1 : i64
  }
  func.call @kifk_aput(%c, %k9, %x, %start) : (!llvm.ptr, i64, i64, i64) -> ()
  %end = func.call @kifk_sget(%c, %s24) : (!llvm.ptr, i64) -> i64
  %cnt = arith.subi %end, %start : i64
  func.call @kifk_aput(%c, %k10, %x, %cnt) : (!llvm.ptr, i64, i64, i64) -> ()
  return
}

// the parents of y onto the DFS stack
func.func @kifk_pushparents(%c: !llvm.ptr, %y: i64) {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %k12 = arith.constant 12 : i64
  %k35 = arith.constant 35 : i64
  %k37 = arith.constant 37 : i64
  %s25 = arith.constant 25 : i64
  %st = func.call @kifk_aget(%c, %k12, %y) : (!llvm.ptr, i64, i64) -> i64
  %y1 = arith.addi %y, %one : i64
  %en = func.call @kifk_aget(%c, %k12, %y1) : (!llvm.ptr, i64, i64) -> i64
  %ig = scf.while (%k = %st) : (i64) -> i64 {
    %lt = arith.cmpi slt, %k, %en : i64
    scf.condition(%lt) %k : i64
  } do {
  ^bb0(%k1: i64):
    %p = func.call @kifk_aget(%c, %k35, %k1) : (!llvm.ptr, i64, i64) -> i64
    %sp = func.call @kifk_sget(%c, %s25) : (!llvm.ptr, i64) -> i64
    %sp1 = arith.addi %sp, %one : i64
    func.call @kifk_reserve(%c, %k37, %sp1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k37, %sp, %p) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_sset(%c, %s25, %sp1) : (!llvm.ptr, i64, i64) -> ()
    %k2 = arith.addi %k1, %one : i64
    scf.yield %k2 : i64
  }
  return
}

func.func @kifk_pget(%p: !llvm.ptr, %i: i64) -> i64 {
  %a = llvm.getelementptr %p[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i64
  %v = llvm.load %a : !llvm.ptr -> i64
  return %v : i64
}

func.func @kifk_pput(%p: !llvm.ptr, %i: i64, %v: i64) {
  %a = llvm.getelementptr %p[%i] : (!llvm.ptr, i64, i64) -> !llvm.ptr, i64
  llvm.store %v, %a : i64, !llvm.ptr
  return
}

// datalog.nix's order of two entries: mode 0 by show, 2 by head, 1 by head then first argument
func.func @kifk_cmpent(%c: !llvm.ptr, %a: i64, %b: i64, %mode: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %k17 = arith.constant 17 : i64
  %fa = func.call @kifk_aget(%c, %k17, %a) : (!llvm.ptr, i64, i64) -> i64
  %fb = func.call @kifk_aget(%c, %k17, %b) : (!llvm.ptr, i64, i64) -> i64
  %m0 = arith.cmpi eq, %mode, %z : i64
  %res = scf.if %m0 -> (i64) {
    %t = func.call @kifk_cmp_text(%c, %fa, %fb) : (!llvm.ptr, i64, i64) -> i64
    scf.yield %t : i64
  } else {
    %ha = func.call @kifk_kid(%c, %fa, %z) : (!llvm.ptr, i64, i64) -> i64
    %hb = func.call @kifk_kid(%c, %fb, %z) : (!llvm.ptr, i64, i64) -> i64
    %dh = arith.subi %ha, %hb : i64
    %s1 = func.call @kifk_sign(%dh) : (i64) -> i64
    %m1 = arith.cmpi eq, %mode, %one : i64
    %s1z = arith.cmpi eq, %s1, %z : i64
    %cc = arith.andi %m1, %s1z : i1
    %s2 = scf.if %cc -> (i64) {
      %ka = func.call @kifk_kid(%c, %fa, %one) : (!llvm.ptr, i64, i64) -> i64
      %kb = func.call @kifk_kid(%c, %fb, %one) : (!llvm.ptr, i64, i64) -> i64
      %da = arith.subi %ka, %kb : i64
      %sa = func.call @kifk_sign(%da) : (i64) -> i64
      scf.yield %sa : i64
    } else {
      scf.yield %z : i64
    }
    %nz = arith.cmpi ne, %s1, %z : i64
    %r = arith.select %nz, %s1, %s2 : i64
    scf.yield %r : i64
  }
  return %res : i64
}

// one merge pass of width w over n entries from src into dst (stable: the left run wins a tie)
func.func @kifk_mpass(%c: !llvm.ptr, %src: !llvm.ptr, %dst: !llvm.ptr, %n: i64, %w: i64, %mode: i64) {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %lw2 = arith.muli %w, %two : i64
  %ig = scf.while (%lo = %z) : (i64) -> i64 {
    %lt = arith.cmpi slt, %lo, %n : i64
    scf.condition(%lt) %lo : i64
  } do {
  ^bb0(%lo1: i64):
    %lw = arith.addi %lo1, %w : i64
    %mid = arith.minsi %lw, %n : i64
    %hi0 = arith.addi %lo1, %lw2 : i64
    %hi = arith.minsi %hi0, %n : i64
    %fi:3 = scf.while (%i = %lo1, %j = %mid, %k = %lo1) : (i64, i64, i64) -> (i64, i64, i64) {
      %ci = arith.cmpi slt, %i, %mid : i64
      %cj = arith.cmpi slt, %j, %hi : i64
      %go = arith.ori %ci, %cj : i1
      scf.condition(%go) %i, %j, %k : i64, i64, i64
    } do {
    ^bb0(%i1: i64, %j1: i64, %k1: i64):
      %ci_u16 = arith.cmpi slt, %i1, %mid : i64
      %cj_u17 = arith.cmpi slt, %j1, %hi : i64
      %both = arith.andi %ci_u16, %cj_u17 : i1
      %takeA = scf.if %both -> (i1) {
        %a = func.call @kifk_pget(%src, %i1) : (!llvm.ptr, i64) -> i64
        %b = func.call @kifk_pget(%src, %j1) : (!llvm.ptr, i64) -> i64
        %cm = func.call @kifk_cmpent(%c, %a, %b, %mode) : (!llvm.ptr, i64, i64, i64) -> i64
        %le = arith.cmpi sle, %cm, %z : i64
        scf.yield %le : i1
      } else {
        scf.yield %ci_u16 : i1
      }
      %val = scf.if %takeA -> (i64) {
        %va = func.call @kifk_pget(%src, %i1) : (!llvm.ptr, i64) -> i64
        scf.yield %va : i64
      } else {
        %vb = func.call @kifk_pget(%src, %j1) : (!llvm.ptr, i64) -> i64
        scf.yield %vb : i64
      }
      func.call @kifk_pput(%dst, %k1, %val) : (!llvm.ptr, i64, i64) -> ()
      %ta = arith.extui %takeA : i1 to i64
      %tb = arith.subi %one, %ta : i64
      %i2 = arith.addi %i1, %ta : i64
      %j2 = arith.addi %j1, %tb : i64
      %k2 = arith.addi %k1, %one : i64
      scf.yield %i2, %j2, %k2 : i64, i64, i64
    }
    %lo2 = arith.addi %lo1, %lw2 : i64
    scf.yield %lo2 : i64
  }
  return
}

// bottom-up merge sort of n entries between a and b: the pointer and 1 when it ended in b
func.func @kifk_msort(%c: !llvm.ptr, %a: !llvm.ptr, %b: !llvm.ptr, %n: i64, %mode: i64) -> (!llvm.ptr, i64) {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %r:4 = scf.while (%w = %one, %s = %a, %d = %b, %f = %z) : (i64, !llvm.ptr, !llvm.ptr, i64) -> (i64, !llvm.ptr, !llvm.ptr, i64) {
    %lt = arith.cmpi slt, %w, %n : i64
    scf.condition(%lt) %w, %s, %d, %f : i64, !llvm.ptr, !llvm.ptr, i64
  } do {
  ^bb0(%w1: i64, %s1: !llvm.ptr, %d1: !llvm.ptr, %f1: i64):
    func.call @kifk_mpass(%c, %s1, %d1, %n, %w1, %mode) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i64, i64, i64) -> ()
    %w2 = arith.muli %w1, %two : i64
    %f2 = arith.subi %one, %f1 : i64
    scf.yield %w2, %d1, %s1, %f2 : i64, !llvm.ptr, !llvm.ptr, i64
  }
  return %r#1, %r#3 : !llvm.ptr, i64
}

// sort the n slots' entries in dst (tmp is scratch): the result is copied back into dst
func.func @kifk_sortslot(%c: !llvm.ptr, %dst: i64, %tmp: i64, %n: i64, %mode: i64) {
  %one = arith.constant 1 : i64
  %c8 = arith.constant 8 : i64
  %pd = func.call @kifk_pslot(%c, %dst) : (!llvm.ptr, i64) -> !llvm.ptr
  %pt = func.call @kifk_pslot(%c, %tmp) : (!llvm.ptr, i64) -> !llvm.ptr
  %res:2 = func.call @kifk_msort(%c, %pd, %pt, %n, %mode) : (!llvm.ptr, !llvm.ptr, !llvm.ptr, i64, i64) -> (!llvm.ptr, i64)
  %isb = arith.cmpi eq, %res#1, %one : i64
  scf.if %isb {
    %bytes = arith.muli %n, %c8 : i64
    llvm.call @memcpy(%pd, %pt, %bytes) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  }
  return
}

// 1 when entry ent is an atom-headed list: L0's members
func.func @kifk_isl0(%c: !llvm.ptr, %ent: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %k17 = arith.constant 17 : i64
  %f = func.call @kifk_aget(%c, %k17, %ent) : (!llvm.ptr, i64, i64) -> i64
  %k = func.call @kifk_tk(%c, %f) : (!llvm.ptr, i64) -> i64
  %n = func.call @kifk_tkn(%c, %f) : (!llvm.ptr, i64) -> i64
  %isl = arith.cmpi eq, %k, %two : i64
  %hasn = arith.cmpi sgt, %n, %z : i64
  %both = arith.andi %isl, %hasn : i1
  %r = scf.if %both -> (i64) {
    %h = func.call @kifk_kid(%c, %f, %z) : (!llvm.ptr, i64, i64) -> i64
    %hk = func.call @kifk_tk(%c, %h) : (!llvm.ptr, i64) -> i64
    %a = arith.cmpi eq, %hk, %z : i64
    %ae = arith.extui %a : i1 to i64
    scf.yield %ae : i64
  } else {
    scf.yield %z : i64
  }
  return %r : i64
}

// 1 when entry ent is an L0 member whose first argument is not a list: L2's members
func.func @kifk_isl2(%c: !llvm.ptr, %ent: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %k17 = arith.constant 17 : i64
  %l0 = func.call @kifk_isl0(%c, %ent) : (!llvm.ptr, i64) -> i64
  %is0 = arith.cmpi eq, %l0, %one : i64
  %r = scf.if %is0 -> (i64) {
    %f = func.call @kifk_aget(%c, %k17, %ent) : (!llvm.ptr, i64, i64) -> i64
    %n = func.call @kifk_tkn(%c, %f) : (!llvm.ptr, i64) -> i64
    %gt1 = arith.cmpi sgt, %n, %one : i64
    %r2 = scf.if %gt1 -> (i64) {
      %a1 = func.call @kifk_kid(%c, %f, %one) : (!llvm.ptr, i64, i64) -> i64
      %k1 = func.call @kifk_tk(%c, %a1) : (!llvm.ptr, i64) -> i64
      %nl = arith.cmpi ne, %k1, %two : i64
      %nle = arith.extui %nl : i1 to i64
      scf.yield %nle : i64
    } else {
      scf.yield %z : i64
    }
    scf.yield %r2 : i64
  } else {
    scf.yield %z : i64
  }
  return %r : i64
}

// the entries of the round's show order (slot 24, n of them) that pass the filter (which: 0 L0, 1 L2) into dst
func.func @kifk_filter(%c: !llvm.ptr, %which: i64, %dst: i64, %n: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %k24 = arith.constant 24 : i64
  %r:2 = scf.while (%i = %z, %m = %z) : (i64, i64) -> (i64, i64) {
    %lt = arith.cmpi slt, %i, %n : i64
    scf.condition(%lt) %i, %m : i64, i64
  } do {
  ^bb0(%i1: i64, %m1: i64):
    %ent = func.call @kifk_aget(%c, %k24, %i1) : (!llvm.ptr, i64, i64) -> i64
    %w0 = arith.cmpi eq, %which, %z : i64
    %keep = scf.if %w0 -> (i64) {
      %x = func.call @kifk_isl0(%c, %ent) : (!llvm.ptr, i64, i64) -> i64
      scf.yield %x : i64
    } else {
      %y = func.call @kifk_isl2(%c, %ent) : (!llvm.ptr, i64, i64) -> i64
      scf.yield %y : i64
    }
    %isk = arith.cmpi eq, %keep, %one : i64
    %m2 = scf.if %isk -> (i64) {
      func.call @kifk_aput(%c, %dst, %m1, %ent) : (!llvm.ptr, i64, i64, i64) -> ()
      %mm = arith.addi %m1, %one : i64
      scf.yield %mm : i64
    } else {
      scf.yield %m1 : i64
    }
    %i2 = arith.addi %i1, %one : i64
    scf.yield %i2, %m2 : i64, i64
  }
  return %r#1 : i64
}

// the round's index: the entries in show order (slot 24), L0 by head (slot 26), L2 by head and first argument (28)
func.func @kifk_build_index(%c: !llvm.ptr) {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %s5 = arith.constant 5 : i64
  %s20 = arith.constant 20 : i64
  %s21 = arith.constant 21 : i64
  %s26 = arith.constant 26 : i64
  %E = func.call @kifk_sget(%c, %s5) : (!llvm.ptr, i64) -> i64
  func.call @kifk_sset(%c, %s26, %E) : (!llvm.ptr, i64, i64) -> ()
  %k24 = arith.constant 24 : i64
  %k25 = arith.constant 25 : i64
  %k26 = arith.constant 26 : i64
  %k27 = arith.constant 27 : i64
  %k28 = arith.constant 28 : i64
  %k29 = arith.constant 29 : i64
  %c8 = arith.constant 8 : i64
  func.call @kifk_reserve(%c, %k24, %E, %c8) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k25, %E, %c8) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k26, %E, %c8) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k27, %E, %c8) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k28, %E, %c8) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k29, %E, %c8) : (!llvm.ptr, i64, i64, i64) -> ()
  %ig = scf.while (%i = %z) : (i64) -> i64 {
    %lt = arith.cmpi slt, %i, %E : i64
    scf.condition(%lt) %i : i64
  } do {
  ^bb0(%i1: i64):
    func.call @kifk_aput(%c, %k24, %i1, %i1) : (!llvm.ptr, i64, i64, i64) -> ()
    %i2 = arith.addi %i1, %one : i64
    scf.yield %i2 : i64
  }
  func.call @kifk_sortslot(%c, %k24, %k25, %E, %z) : (!llvm.ptr, i64, i64, i64, i64) -> ()
  %n0 = func.call @kifk_filter(%c, %z, %k26, %E) : (!llvm.ptr, i64, i64, i64) -> i64
  func.call @kifk_sset(%c, %s20, %n0) : (!llvm.ptr, i64, i64) -> ()
  %two = arith.constant 2 : i64
  func.call @kifk_sortslot(%c, %k26, %k27, %n0, %two) : (!llvm.ptr, i64, i64, i64, i64) -> ()
  %n2 = func.call @kifk_filter(%c, %one, %k28, %E) : (!llvm.ptr, i64, i64, i64) -> i64
  func.call @kifk_sset(%c, %s21, %n2) : (!llvm.ptr, i64, i64) -> ()
  func.call @kifk_sortslot(%c, %k28, %k29, %n2, %one) : (!llvm.ptr, i64, i64, i64, i64) -> ()
  return
}

// a new entry: fact f, the rule r (-1 asserted), its round, and the used facts of the state rec (none when rec < 0)
func.func @kifk_newentry(%c: !llvm.ptr, %f: i64, %r: i64, %round: i64, %rec: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %s5 = arith.constant 5 : i64
  %s6 = arith.constant 6 : i64
  %k17 = arith.constant 17 : i64
  %k18 = arith.constant 18 : i64
  %k19 = arith.constant 19 : i64
  %k20 = arith.constant 20 : i64
  %k21 = arith.constant 21 : i64
  %k22 = arith.constant 22 : i64
  %k23 = arith.constant 23 : i64
  %e = func.call @kifk_sget(%c, %s5) : (!llvm.ptr, i64) -> i64
  %e1 = arith.addi %e, %one : i64
  func.call @kifk_reserve(%c, %k17, %e1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k18, %e1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k19, %e1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k20, %e1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k21, %e1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k17, %e, %f) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k18, %e, %r) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k19, %e, %round) : (!llvm.ptr, i64, i64, i64) -> ()
  %has = arith.cmpi sge, %rec, %z : i64
  %nu = scf.if %has -> (i64) {
    %rn = arith.addi %rec, %one : i64
    %x = func.call @kifk_aget(%c, %k23, %rn) : (!llvm.ptr, i64, i64) -> i64
    scf.yield %x : i64
  } else {
    scf.yield %z : i64
  }
  %fo = func.call @kifk_sget(%c, %s6) : (!llvm.ptr, i64) -> i64
  %fe = arith.addi %fo, %nu : i64
  func.call @kifk_reserve(%c, %k22, %fe, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  %ig = scf.while (%i = %z) : (i64) -> i64 {
    %lt = arith.cmpi slt, %i, %nu : i64
    scf.condition(%lt) %i : i64
  } do {
  ^bb0(%i1: i64):
    %sp = arith.addi %rec, %i1 : i64
    %sp2 = arith.addi %sp, %z : i64
    %sv = arith.constant 2 : i64
    %sp3 = arith.addi %sp2, %sv : i64
    %v = func.call @kifk_aget(%c, %k23, %sp3) : (!llvm.ptr, i64, i64) -> i64
    %d = arith.addi %fo, %i1 : i64
    func.call @kifk_aput(%c, %k22, %d, %v) : (!llvm.ptr, i64, i64, i64) -> ()
    %i2 = arith.addi %i1, %one : i64
    scf.yield %i2 : i64
  }
  func.call @kifk_sset(%c, %s6, %fe) : (!llvm.ptr, i64, i64) -> ()
  func.call @kifk_aput(%c, %k20, %e, %fo) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k21, %e, %nu) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_sset(%c, %s5, %e1) : (!llvm.ptr, i64, i64) -> ()
  return %e : i64
}

// the ontology's parent edges as CSR rows over the terms: POFF (offsets), PADJ (parents), per child
func.func @kifk_build_adj(%c: !llvm.ptr) {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %m1 = arith.constant -1 : i64
  %c8 = arith.constant 8 : i64
  %s0 = arith.constant 0 : i64
  %s10 = arith.constant 10 : i64
  %s23 = arith.constant 23 : i64
  %s24 = arith.constant 24 : i64
  %k9 = arith.constant 9 : i64
  %k10 = arith.constant 10 : i64
  %k12 = arith.constant 12 : i64
  %k33 = arith.constant 33 : i64
  %k34 = arith.constant 34 : i64
  %k35 = arith.constant 35 : i64
  %k37 = arith.constant 37 : i64
  %nt = func.call @kifk_sget(%c, %s0) : (!llvm.ptr, i64) -> i64
  %nt1 = arith.addi %nt, %one : i64
  func.call @kifk_growterms(%c, %nt1) : (!llvm.ptr, i64) -> ()
  %ned = func.call @kifk_sget(%c, %s10) : (!llvm.ptr, i64) -> i64
  func.call @kifk_reserve(%c, %k35, %ned, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  %two = arith.constant 2 : i64
  %st = arith.muli %ned, %two : i64
  %st2 = arith.addi %st, %two : i64
  func.call @kifk_reserve(%c, %k37, %st2, %c8) : (!llvm.ptr, i64, i64, i64) -> ()
  // zero the offsets, count the children, prefix-sum them
  %z1 = scf.while (%i = %z) : (i64) -> i64 {
    %lt = arith.cmpi slt, %i, %nt1 : i64
    scf.condition(%lt) %i : i64
  } do {
  ^bb0(%i1: i64):
    func.call @kifk_aput(%c, %k12, %i1, %z) : (!llvm.ptr, i64, i64, i64) -> ()
    %i2 = arith.addi %i1, %one : i64
    scf.yield %i2 : i64
  }
  %cnt = scf.while (%k = %z) : (i64) -> i64 {
    %lt_u18 = arith.cmpi slt, %k, %ned : i64
    scf.condition(%lt_u18) %k : i64
  } do {
  ^bb0(%k1: i64):
    %ch = func.call @kifk_aget(%c, %k33, %k1) : (!llvm.ptr, i64, i64) -> i64
    %ch1 = arith.addi %ch, %one : i64
    %old = func.call @kifk_aget(%c, %k12, %ch1) : (!llvm.ptr, i64, i64) -> i64
    %new = arith.addi %old, %one : i64
    func.call @kifk_aput(%c, %k12, %ch1, %new) : (!llvm.ptr, i64, i64, i64) -> ()
    %k2 = arith.addi %k1, %one : i64
    scf.yield %k2 : i64
  }
  %ps = scf.while (%i_u19 = %one) : (i64) -> i64 {
    %lt_u20 = arith.cmpi slt, %i_u19, %nt1 : i64
    scf.condition(%lt_u20) %i_u19 : i64
  } do {
  ^bb0(%i3: i64):
    %pa = func.call @kifk_aget(%c, %k12, %i3) : (!llvm.ptr, i64, i64) -> i64
    %im1 = arith.subi %i3, %one : i64
    %pb = func.call @kifk_aget(%c, %k12, %im1) : (!llvm.ptr, i64, i64) -> i64
    %sum = arith.addi %pa, %pb : i64
    func.call @kifk_aput(%c, %k12, %i3, %sum) : (!llvm.ptr, i64, i64, i64) -> ()
    %i4 = arith.addi %i3, %one : i64
    scf.yield %i4 : i64
  }
  // the fill positions, in ANCOFF (slot 9) for the moment
  %ps2 = scf.while (%i_u21 = %z) : (i64) -> i64 {
    %lt_u22 = arith.cmpi slt, %i_u21, %nt : i64
    scf.condition(%lt_u22) %i_u21 : i64
  } do {
  ^bb0(%i5: i64):
    %pv = func.call @kifk_aget(%c, %k12, %i5) : (!llvm.ptr, i64, i64) -> i64
    func.call @kifk_aput(%c, %k9, %i5, %pv) : (!llvm.ptr, i64, i64, i64) -> ()
    %i6 = arith.addi %i5, %one : i64
    scf.yield %i6 : i64
  }
  %fill = scf.while (%k_u23 = %z) : (i64) -> i64 {
    %lt_u24 = arith.cmpi slt, %k_u23, %ned : i64
    scf.condition(%lt_u24) %k_u23 : i64
  } do {
  ^bb0(%k3: i64):
    %ch_u25 = func.call @kifk_aget(%c, %k33, %k3) : (!llvm.ptr, i64, i64) -> i64
    %pos = func.call @kifk_aget(%c, %k9, %ch_u25) : (!llvm.ptr, i64, i64) -> i64
    %par = func.call @kifk_aget(%c, %k34, %k3) : (!llvm.ptr, i64, i64) -> i64
    func.call @kifk_aput(%c, %k35, %pos, %par) : (!llvm.ptr, i64, i64, i64) -> ()
    %pos1 = arith.addi %pos, %one : i64
    func.call @kifk_aput(%c, %k9, %ch_u25, %pos1) : (!llvm.ptr, i64, i64, i64) -> ()
    %k4 = arith.addi %k3, %one : i64
    scf.yield %k4 : i64
  }
  // the ancestor memo starts empty
  %rs = scf.while (%i_u26 = %z) : (i64) -> i64 {
    %lt_u27 = arith.cmpi slt, %i_u26, %nt : i64
    scf.condition(%lt_u27) %i_u26 : i64
  } do {
  ^bb0(%i7: i64):
    func.call @kifk_aput(%c, %k9, %i7, %z) : (!llvm.ptr, i64, i64, i64) -> ()
    func.call @kifk_aput(%c, %k10, %i7, %m1) : (!llvm.ptr, i64, i64, i64) -> ()
    %i8 = arith.addi %i7, %one : i64
    scf.yield %i8 : i64
  }
  func.call @kifk_sset(%c, %s23, %nt) : (!llvm.ptr, i64, i64) -> ()
  func.call @kifk_sset(%c, %s24, %z) : (!llvm.ptr, i64, i64) -> ()
  return
}

// the fixpoint: rounds until a round gives no fact (datalog.nix's fix)
func.func @kifk_chase(%c: !llvm.ptr) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %s5 = arith.constant 5 : i64
  %s8 = arith.constant 8 : i64
  %s9 = arith.constant 9 : i64
  %s11 = arith.constant 11 : i64
  %s7 = arith.constant 7 : i64
  %s27 = arith.constant 27 : i64
  %s17 = arith.constant 17 : i64
  %s18 = arith.constant 18 : i64
  %k8 = arith.constant 8 : i64
  %k7 = arith.constant 7 : i64
  %k23 = arith.constant 23 : i64
  %k30 = arith.constant 30 : i64
  %k31 = arith.constant 31 : i64
  %k32 = arith.constant 32 : i64
  %nf = func.call @kifk_sget(%c, %s9) : (!llvm.ptr, i64) -> i64
  %ig0 = scf.while (%i = %z) : (i64) -> i64 {
    %lt = arith.cmpi slt, %i, %nf : i64
    scf.condition(%lt) %i : i64
  } do {
  ^bb0(%i1: i64):
    %f = func.call @kifk_aget(%c, %k32, %i1) : (!llvm.ptr, i64, i64) -> i64
    %e0 = func.call @kifk_entryof(%c, %f) : (!llvm.ptr, i64) -> i64
    %need = arith.cmpi slt, %e0, %z : i64
    scf.if %need {
      %m1a = arith.constant -1 : i64
      %e = func.call @kifk_newentry(%c, %f, %m1a, %z, %m1a) : (!llvm.ptr, i64, i64, i64, i64) -> i64
      func.call @kifk_aput(%c, %k7, %f, %e) : (!llvm.ptr, i64, i64, i64) -> ()
    }
    %i2 = arith.addi %i1, %one : i64
    scf.yield %i2 : i64
  }
  %onto = func.call @kifk_sget(%c, %s11) : (!llvm.ptr, i64) -> i64
  %isonto = arith.cmpi eq, %onto, %one : i64
  scf.if %isonto {
    func.call @kifk_build_adj(%c) : (!llvm.ptr) -> ()
  }
  %go0 = arith.constant 1 : i64
  %rr:2 = scf.while (%go = %go0, %round = %one) : (i64, i64) -> (i64, i64) {
    %st = func.call @kifk_sget(%c, %s27) : (!llvm.ptr, i64) -> i64
    %g1 = arith.cmpi eq, %go, %one : i64
    %s0 = arith.cmpi eq, %st, %z : i64
    %cond = arith.andi %g1, %s0 : i1
    scf.condition(%cond) %go, %round : i64, i64
  } do {
  ^bb0(%go1: i64, %round1: i64):
    func.call @kifk_build_index(%c) : (!llvm.ptr) -> ()
    %startE = func.call @kifk_sget(%c, %s5) : (!llvm.ptr, i64) -> i64
    %nr = func.call @kifk_sget(%c, %s8) : (!llvm.ptr, i64) -> i64
    %ir = scf.while (%rr1 = %z) : (i64) -> i64 {
      %st2 = func.call @kifk_sget(%c, %s27) : (!llvm.ptr, i64) -> i64
      %lt_u28 = arith.cmpi slt, %rr1, %nr : i64
      %s02 = arith.cmpi eq, %st2, %z : i64
      %cond2 = arith.andi %lt_u28, %s02 : i1
      scf.condition(%cond2) %rr1 : i64
    } do {
    ^bb0(%rr2: i64):
      // rule rr2 from the empty state at the arena's bottom
      func.call @kifk_sset(%c, %s7, %z) : (!llvm.ptr, i64, i64) -> ()
      %k23b = arith.constant 23 : i64
      %two3 = arith.constant 2 : i64
      func.call @kifk_reserve(%c, %k23b, %two3, %one) : (!llvm.ptr, i64, i64, i64) -> ()
      func.call @kifk_aput(%c, %k23b, %z, %z) : (!llvm.ptr, i64, i64, i64) -> ()
      %one2 = arith.constant 1 : i64
      func.call @kifk_aput(%c, %k23b, %one2, %z) : (!llvm.ptr, i64, i64, i64) -> ()
      func.call @kifk_sset(%c, %s7, %two3) : (!llvm.ptr, i64, i64) -> ()
      %k30_u29 = arith.constant 30 : i64
      %k31_u30 = arith.constant 31 : i64
      %ante = func.call @kifk_aget(%c, %k30_u29, %rr2) : (!llvm.ptr, i64, i64) -> i64
      %cons = func.call @kifk_aget(%c, %k31_u30, %rr2) : (!llvm.ptr, i64, i64) -> i64
      %so:2 = func.call @kifk_steplist(%c, %ante, %z, %two3) : (!llvm.ptr, i64, i64, i64) -> (i64, i64)
      // each solution, in order: its consequent is a fact unless it is known or already found this round
      %cur = scf.while (%cu = %so#0) : (i64) -> i64 {
        %st3 = func.call @kifk_sget(%c, %s27) : (!llvm.ptr, i64) -> i64
        %lt3 = arith.cmpi slt, %cu, %so#1 : i64
        %s03 = arith.cmpi eq, %st3, %z : i64
        %c3 = arith.andi %lt3, %s03 : i1
        scf.condition(%c3) %cu : i64
      } do {
      ^bb0(%cu1: i64):
        %f_u31 = func.call @kifk_subst(%c, %cons, %cu1) : (!llvm.ptr, i64, i64) -> i64
        %gf = func.call @kifk_tgrd(%c, %f_u31) : (!llvm.ptr, i64) -> i64
        %notg = arith.cmpi eq, %gf, %z : i64
        scf.if %notg {
          func.call @kifk_sset(%c, %s17, %rr2) : (!llvm.ptr, i64, i64) -> ()
          func.call @kifk_sset(%c, %s18, %f_u31) : (!llvm.ptr, i64, i64) -> ()
          func.call @kifk_sset(%c, %s27, %one) : (!llvm.ptr, i64, i64) -> ()
        } else {
          %e0_u32 = func.call @kifk_entryof(%c, %f_u31) : (!llvm.ptr, i64) -> i64
          %pp = func.call @kifk_pend(%c, %f_u31) : (!llvm.ptr, i64) -> i64
          %n0 = arith.cmpi slt, %e0_u32, %z : i64
          %p0 = arith.cmpi eq, %pp, %z : i64
          %both = arith.andi %n0, %p0 : i1
          scf.if %both {
            %e_u33 = func.call @kifk_newentry(%c, %f_u31, %rr2, %round1, %cu1) : (!llvm.ptr, i64, i64, i64, i64) -> i64
            %e1 = arith.addi %e_u33, %one : i64
            func.call @kifk_aput(%c, %k8, %f_u31, %e1) : (!llvm.ptr, i64, i64, i64) -> ()
          }
        }
        %rl = func.call @kifk_rlen(%c, %cu1) : (!llvm.ptr, i64) -> i64
        %nx = arith.addi %cu1, %rl : i64
        scf.yield %nx : i64
      }
      func.call @kifk_sset(%c, %s7, %z) : (!llvm.ptr, i64, i64) -> ()
      %rr3 = arith.addi %rr2, %one : i64
      scf.yield %rr3 : i64
    }
    // this round's facts become entries seen by the next round
    %ne = func.call @kifk_sget(%c, %s5) : (!llvm.ptr, i64) -> i64
    %same = arith.cmpi eq, %ne, %startE : i64
    %nsame = arith.cmpi ne, %ne, %startE : i64
    scf.if %nsame {
      %ig2 = scf.while (%e_u34 = %startE) : (i64) -> i64 {
        %lt_u35 = arith.cmpi slt, %e_u34, %ne : i64
        scf.condition(%lt_u35) %e_u34 : i64
      } do {
      ^bb0(%e1_u36: i64):
        %k17b = arith.constant 17 : i64
        %k7b = arith.constant 7 : i64
        %k8b = arith.constant 8 : i64
        %f_u37 = func.call @kifk_aget(%c, %k17b, %e1_u36) : (!llvm.ptr, i64, i64) -> i64
        func.call @kifk_aput(%c, %k7b, %f_u37, %e1_u36) : (!llvm.ptr, i64, i64, i64) -> ()
        func.call @kifk_aput(%c, %k8b, %f_u37, %z) : (!llvm.ptr, i64, i64, i64) -> ()
        %e2 = arith.addi %e1_u36, %one : i64
        scf.yield %e2 : i64
      }
    }
    %st4 = func.call @kifk_sget(%c, %s27) : (!llvm.ptr, i64) -> i64
    %go2 = arith.select %same, %z, %one : i64
    %stz = arith.cmpi eq, %st4, %z : i64
    %go3 = arith.select %stz, %go2, %z : i64
    %round2 = arith.addi %round1, %one : i64
    scf.yield %go3, %round2 : i64, i64
  }
  %fin = func.call @kifk_sget(%c, %s27) : (!llvm.ptr, i64) -> i64
  return %fin : i64
}

// the C ABI: lib/Dialect/KifChase.cpp calls these
func.func @kifk_new() -> !llvm.ptr {
  %one = arith.constant 1 : i64
  %sz = arith.constant 2048 : i64
  %p = llvm.call @calloc(%one, %sz) : (i64, i64) -> !llvm.ptr
  return %p : !llvm.ptr
}

func.func @kifk_atom(%c: !llvm.ptr, %p: !llvm.ptr, %n: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %j3 = arith.constant 3 : i64
  %k15 = arith.constant 15 : i64
  %off = func.call @kifk_sget(%c, %j3) : (!llvm.ptr, i64) -> i64
  %offe = arith.addi %off, %n : i64
  func.call @kifk_reserve(%c, %k15, %offe, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  %pool = func.call @kifk_pslot(%c, %k15) : (!llvm.ptr, i64) -> !llvm.ptr
  %dst = llvm.getelementptr %pool[%off] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %pos = arith.cmpi sgt, %n, %z : i64
  scf.if %pos {
    llvm.call @memcpy(%dst, %p, %n) : (!llvm.ptr, !llvm.ptr, i64) -> !llvm.ptr
  }
  func.call @kifk_sset(%c, %j3, %offe) : (!llvm.ptr, i64, i64) -> ()
  %t = func.call @kifk_intern_atom(%c, %off, %n) : (!llvm.ptr, i64, i64) -> i64
  return %t : i64
}

func.func @kifk_list(%c: !llvm.ptr, %kids: !llvm.ptr, %n: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %j2 = arith.constant 2 : i64
  %k16 = arith.constant 16 : i64
  %base = func.call @kifk_sget(%c, %j2) : (!llvm.ptr, i64) -> i64
  %top = arith.addi %base, %n : i64
  func.call @kifk_reserve(%c, %k16, %top, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  %ig = scf.while (%i = %z) : (i64) -> i64 {
    %lt = arith.cmpi slt, %i, %n : i64
    scf.condition(%lt) %i : i64
  } do {
  ^bb0(%i1: i64):
    %v = func.call @kifk_pget(%kids, %i1) : (!llvm.ptr, i64) -> i64
    %d = arith.addi %base, %i1 : i64
    func.call @kifk_aput(%c, %k16, %d, %v) : (!llvm.ptr, i64, i64, i64) -> ()
    %i2 = arith.addi %i1, %one : i64
    scf.yield %i2 : i64
  }
  func.call @kifk_sset(%c, %j2, %top) : (!llvm.ptr, i64, i64) -> ()
  %t = func.call @kifk_intern_list(%c, %base, %n) : (!llvm.ptr, i64, i64) -> i64
  func.call @kifk_sset(%c, %j2, %base) : (!llvm.ptr, i64, i64) -> ()
  return %t : i64
}

// the show text of t; its length is stored at lenp (the pointer is valid until the next call on c)
func.func @kifk_text(%c: !llvm.ptr, %t: i64, %lenp: !llvm.ptr) -> !llvm.ptr {
  %k15 = arith.constant 15 : i64
  %len = func.call @kifk_tlen(%c, %t) : (!llvm.ptr, i64) -> i64
  llvm.store %len, %lenp : i64, !llvm.ptr
  %off = func.call @kifk_toff(%c, %t) : (!llvm.ptr, i64) -> i64
  %pool = func.call @kifk_pslot(%c, %k15) : (!llvm.ptr, i64) -> !llvm.ptr
  %a = llvm.getelementptr %pool[%off] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  return %a : !llvm.ptr
}

func.func @kifk_term_kind(%c: !llvm.ptr, %t: i64) -> i64 {
  %v = func.call @kifk_tk(%c, %t) : (!llvm.ptr, i64) -> i64
  return %v : i64
}

func.func @kifk_term_nkids(%c: !llvm.ptr, %t: i64) -> i64 {
  %v = func.call @kifk_tkn(%c, %t) : (!llvm.ptr, i64) -> i64
  return %v : i64
}

func.func @kifk_term_kid(%c: !llvm.ptr, %t: i64, %i: i64) -> i64 {
  %v = func.call @kifk_kid(%c, %t, %i) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}

func.func @kifk_add_fact(%c: !llvm.ptr, %t: i64) {
  %one = arith.constant 1 : i64
  %k9 = arith.constant 9 : i64
  %k32 = arith.constant 32 : i64
  %nf = func.call @kifk_sget(%c, %k9) : (!llvm.ptr, i64) -> i64
  %nf1 = arith.addi %nf, %one : i64
  func.call @kifk_reserve(%c, %k32, %nf1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k32, %nf, %t) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_sset(%c, %k9, %nf1) : (!llvm.ptr, i64, i64) -> ()
  return
}

func.func @kifk_add_rule(%c: !llvm.ptr, %a: i64, %cc: i64) {
  %one = arith.constant 1 : i64
  %k8 = arith.constant 8 : i64
  %k30 = arith.constant 30 : i64
  %k31 = arith.constant 31 : i64
  %nr = func.call @kifk_sget(%c, %k8) : (!llvm.ptr, i64) -> i64
  %nr1 = arith.addi %nr, %one : i64
  func.call @kifk_reserve(%c, %k30, %nr1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k31, %nr1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k30, %nr, %a) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k31, %nr, %cc) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_sset(%c, %k8, %nr1) : (!llvm.ptr, i64, i64) -> ()
  return
}

func.func @kifk_add_edge(%c: !llvm.ptr, %ch: i64, %pa: i64) {
  %one = arith.constant 1 : i64
  %j10 = arith.constant 10 : i64
  %k33 = arith.constant 33 : i64
  %k34 = arith.constant 34 : i64
  %ne = func.call @kifk_sget(%c, %j10) : (!llvm.ptr, i64) -> i64
  %ne1 = arith.addi %ne, %one : i64
  func.call @kifk_reserve(%c, %k33, %ne1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_reserve(%c, %k34, %ne1, %one) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k33, %ne, %ch) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_aput(%c, %k34, %ne, %pa) : (!llvm.ptr, i64, i64, i64) -> ()
  func.call @kifk_sset(%c, %j10, %ne1) : (!llvm.ptr, i64, i64) -> ()
  return
}

func.func @kifk_set_special(%c: !llvm.ptr, %a: i64, %e: i64, %n: i64, %q: i64, %i: i64) {
  %j12 = arith.constant 12 : i64
  %j13 = arith.constant 13 : i64
  %j14 = arith.constant 14 : i64
  %j15 = arith.constant 15 : i64
  %j16 = arith.constant 16 : i64
  func.call @kifk_sset(%c, %j12, %a) : (!llvm.ptr, i64, i64) -> ()
  func.call @kifk_sset(%c, %j13, %e) : (!llvm.ptr, i64, i64) -> ()
  func.call @kifk_sset(%c, %j14, %n) : (!llvm.ptr, i64, i64) -> ()
  func.call @kifk_sset(%c, %j15, %q) : (!llvm.ptr, i64, i64) -> ()
  func.call @kifk_sset(%c, %j16, %i) : (!llvm.ptr, i64, i64) -> ()
  return
}

func.func @kifk_set_onto(%c: !llvm.ptr, %v: i64) {
  %j11 = arith.constant 11 : i64
  func.call @kifk_sset(%c, %j11, %v) : (!llvm.ptr, i64, i64) -> ()
  return
}

func.func @kifk_run(%c: !llvm.ptr) -> i64 {
  %st = func.call @kifk_chase(%c) : (!llvm.ptr) -> i64
  return %st : i64
}

func.func @kifk_err_rule(%c: !llvm.ptr) -> i64 {
  %j = arith.constant 17 : i64
  %v = func.call @kifk_sget(%c, %j) : (!llvm.ptr, i64) -> i64
  return %v : i64
}

func.func @kifk_err_fact(%c: !llvm.ptr) -> i64 {
  %j = arith.constant 18 : i64
  %v = func.call @kifk_sget(%c, %j) : (!llvm.ptr, i64) -> i64
  return %v : i64
}

func.func @kifk_nentries(%c: !llvm.ptr) -> i64 {
  %j = arith.constant 5 : i64
  %v = func.call @kifk_sget(%c, %j) : (!llvm.ptr, i64) -> i64
  return %v : i64
}

func.func @kifk_ent_fact(%c: !llvm.ptr, %e: i64) -> i64 {
  %k = arith.constant 17 : i64
  %v = func.call @kifk_aget(%c, %k, %e) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}

func.func @kifk_ent_rule(%c: !llvm.ptr, %e: i64) -> i64 {
  %k = arith.constant 18 : i64
  %v = func.call @kifk_aget(%c, %k, %e) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}

func.func @kifk_ent_round(%c: !llvm.ptr, %e: i64) -> i64 {
  %k = arith.constant 19 : i64
  %v = func.call @kifk_aget(%c, %k, %e) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}

func.func @kifk_ent_nfrom(%c: !llvm.ptr, %e: i64) -> i64 {
  %k = arith.constant 21 : i64
  %v = func.call @kifk_aget(%c, %k, %e) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}

func.func @kifk_ent_from(%c: !llvm.ptr, %e: i64, %j: i64) -> i64 {
  %k20 = arith.constant 20 : i64
  %k22 = arith.constant 22 : i64
  %o = func.call @kifk_aget(%c, %k20, %e) : (!llvm.ptr, i64, i64) -> i64
  %p = arith.addi %o, %j : i64
  %v = func.call @kifk_aget(%c, %k22, %p) : (!llvm.ptr, i64, i64) -> i64
  return %v : i64
}

// 1 when list t has the kids at base .. base + n
func.func @kifk_kidseq(%c: !llvm.ptr, %t: i64, %base: i64, %n: i64) -> i64 {
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %two = arith.constant 2 : i64
  %k16 = arith.constant 16 : i64
  %k = func.call @kifk_tk(%c, %t) : (!llvm.ptr, i64) -> i64
  %tn = func.call @kifk_tkn(%c, %t) : (!llvm.ptr, i64) -> i64
  %isl = arith.cmpi eq, %k, %two : i64
  %same = arith.cmpi eq, %tn, %n : i64
  %both = arith.andi %isl, %same : i1
  %res = scf.if %both -> (i64) {
    %r:2 = scf.while (%i = %z, %ok = %one) : (i64, i64) -> (i64, i64) {
      %lt = arith.cmpi slt, %i, %n : i64
      %g = arith.cmpi eq, %ok, %one : i64
      %go = arith.andi %lt, %g : i1
      scf.condition(%go) %i, %ok : i64, i64
    } do {
    ^bb0(%i1: i64, %ok1: i64):
      %kt = func.call @kifk_kid(%c, %t, %i1) : (!llvm.ptr, i64, i64) -> i64
      %p = arith.addi %base, %i1 : i64
      %kv = func.call @kifk_aget(%c, %k16, %p) : (!llvm.ptr, i64, i64) -> i64
      %eq = arith.cmpi eq, %kt, %kv : i64
      %e = arith.extui %eq : i1 to i64
      %i2 = arith.addi %i1, %one : i64
      scf.yield %i2, %e : i64, i64
    }
    scf.yield %r#1 : i64
  } else {
    scf.yield %z : i64
  }
  return %res : i64
}

// the atom or variable with text off .. off + n: its id, or -1
func.func @kifk_hfind_atom(%c: !llvm.ptr, %off: i64, %n: i64, %h: i64) -> i64 {
  %m1 = arith.constant -1 : i64
  %m2 = arith.constant -2 : i64
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %k13 = arith.constant 13 : i64
  %c77 = arith.constant 77 : i64
  %cap = func.call @kifk_sget(%c, %c77) : (!llvm.ptr, i64) -> i64
  %mask = arith.subi %cap, %one : i64
  %i0 = arith.andi %h, %mask : i64
  %r:2 = scf.while (%i = %i0, %res = %m2) : (i64, i64) -> (i64, i64) {
    %go = arith.cmpi eq, %res, %m2 : i64
    scf.condition(%go) %i, %res : i64, i64
  } do {
  ^bb0(%i1: i64, %r1: i64):
    %v = func.call @kifk_aget(%c, %k13, %i1) : (!llvm.ptr, i64, i64) -> i64
    %empty = arith.cmpi eq, %v, %z : i64
    %rr = scf.if %empty -> (i64) {
      scf.yield %m1 : i64
    } else {
      %t = arith.subi %v, %one : i64
      %m = func.call @kifk_matchatom(%c, %t, %off, %n) : (!llvm.ptr, i64, i64, i64) -> i64
      %hit = arith.cmpi eq, %m, %one : i64
      %sel = arith.select %hit, %t, %m2 : i64
      scf.yield %sel : i64
    }
    %ni0 = arith.addi %i1, %one : i64
    %ni = arith.andi %ni0, %mask : i64
    scf.yield %ni, %rr : i64, i64
  }
  return %r#1 : i64
}

// the list with the kids at base .. base + n: its id, or -1
func.func @kifk_hfind_list(%c: !llvm.ptr, %base: i64, %n: i64, %h: i64) -> i64 {
  %m1 = arith.constant -1 : i64
  %m2 = arith.constant -2 : i64
  %z = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %k13 = arith.constant 13 : i64
  %c77 = arith.constant 77 : i64
  %cap = func.call @kifk_sget(%c, %c77) : (!llvm.ptr, i64) -> i64
  %mask = arith.subi %cap, %one : i64
  %i0 = arith.andi %h, %mask : i64
  %r:2 = scf.while (%i = %i0, %res = %m2) : (i64, i64) -> (i64, i64) {
    %go = arith.cmpi eq, %res, %m2 : i64
    scf.condition(%go) %i, %res : i64, i64
  } do {
  ^bb0(%i1: i64, %r1: i64):
    %v = func.call @kifk_aget(%c, %k13, %i1) : (!llvm.ptr, i64, i64) -> i64
    %empty = arith.cmpi eq, %v, %z : i64
    %rr = scf.if %empty -> (i64) {
      scf.yield %m1 : i64
    } else {
      %t = arith.subi %v, %one : i64
      %m = func.call @kifk_kidseq(%c, %t, %base, %n) : (!llvm.ptr, i64, i64, i64) -> i64
      %hit = arith.cmpi eq, %m, %one : i64
      %sel = arith.select %hit, %t, %m2 : i64
      scf.yield %sel : i64
    }
    %ni0 = arith.addi %i1, %one : i64
    %ni = arith.andi %ni0, %mask : i64
    scf.yield %ni, %rr : i64, i64
  }
  return %r#1 : i64
}

// A kernel, run: tasks wired by ports in the mach dialect (include/NixDialect/Mach.td), lowered through trikeshed and
// executed.  A task is a function and holds the rights it is handed, nothing else:
//
//   @kernel    allocates the ports and wires them, so it alone decides who sends where and who runs when a port fires;
//              then it takes six turns
//   @clock     the tick port's subscriber, bound a send right to the store's port: each tick is a lookup, the keys
//              11 42 8 99 5 7 in turn
//   @store     the store port's subscriber, bound a send right to the answer port: a keyed store in Reiser4's manner, an
//              object found by its key among keys kept in key order (trikeshed.bisect: no hash).  It runs when its port
//              fires, over the rows the port held, and answers each once: a RetCode and the value
//   @answers   the answer port's subscriber, bound the round's cells: each answer's RetCode and value, appended
//
// A turn is one tick.  The kernel waits for it (@await, the module's one way in), sends it to the tick port and flushes
// that port, so @clock runs at once.  What the tick sets off goes as far as the ports' room lets it and no further:
// nobody is refused and nobody asks for a message.  The store port and the answer port have room for four rows, and a
// send to a full port fires it first: its four rows are taken out, its subscriber runs over them, and the send goes
// on.  So the fifth tick's lookup runs @store over the first four keys, whose four answers just fill the answer port.
// After the sixth turn the kernel flushes its ports in the order a message passes through them: the store port holds
// two keys, and @store's first answer to them finds the answer port full, so @answers runs from inside @store's fire;
// the answer port then holds the last two answers, and its flush runs @answers over them.
//
// Each of the three, when it runs, sends who it is (1, 2, 3) and how many rows it was handed to the journal port,
// through a right with no subscriber: that port has room for four records and fires nothing, so the ten of a round
// pass through it and the six oldest fall off.  What fell off is a count, mach.seqno, and nothing else is kept of it.
//
// The 30 cells of a round, in the order they happen, are
//   each lookup's row in the store port (0 1 2 3, then 0 1 after the fire);  the first four answers;  the two keys the
//   store port's flush let go;  the last two answers;  the two answers the answer port's flush let go;  the six records
//   the journal let go and the four it holds;  those four: the sixth tick, the store over two keys, the answers over
//   four and then over two
// with 8 absent (RetCode -2, ENOENT negated) and every key answered, in the order it was asked.
//
// @await is defined here, weakly, as a hosted run's clock: it ticks whenever it is asked.  The booted kernel links
// utils/mach/runtime.mlir's in its place: the machine sleeps until its timer interrupts, twelve times for two rounds.
//
// No port carries an id.  A port is a channel of one kind of row: the store's carries lookups and nothing else, so
// the store looks at no cell to learn what it was asked, and the k-th answer is the answer to the k-th lookup.
//
// Every buffer here is a lane in a frame, with a lane's life: made empty where a fill begins, filled by appends, read,
// and gone when its function returns.  A round's ports are rings in @kernel's frame and its cells a lane in @round's.
// No fill here leaves its lane's first page, so a run takes nothing from a heap, and nothing is written at an index.
//
// The console is a port too, @main's, so it outlives the rounds: room for 64 bytes, and @console its subscriber.
// @show sends it a round's cells as a JSON array, a byte a message, and each line is longer than the port's room, so
// @console runs part way through every line and again over what is left when @main flushes the port at the end.
// @console's @putchar is the module's one way out: libc's in a hosted run, a PL011 on the booted one
// (utils/mach/runtime.mlir).  The second round is the first again.
//
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s --check-prefix=ROUND
// RUN: mlnix-opt %s --mach-to-trikeshed | FileCheck %s --check-prefix=LANES
// RUN: mlnix-opt %s --mach-to-trikeshed --trikeshed-lower-cursors | FileCheck %s --check-prefix=LOWERED
// RUN: mlnix-opt %s --mach-to-trikeshed --trikeshed-lower-cursors | mlir-opt --ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm=use-bare-ptr-memref-call-conv=1 --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=void | FileCheck %s

// Inside its own op a right prints without its name: the op's operand says which right it is.
// ROUND-LABEL: func.func private @clock(%{{.*}}: !mach.receive<1, [i64]>, %{{.*}}: !mach.send<4, [i64], @store>,
// ROUND: mach.msg_send %{{.*}}, %{{.*}}, %{{.*}} : <4, [i64, i64]>, i64, i64
// ROUND: mach.msg_send %{{.*}}, %{{.*}} : <4, [i64], @store>, i64
// ROUND-LABEL: func.func private @store(%{{.*}}: !mach.receive<4, [i64]>, %{{.*}}: !mach.send<4, [i32, i64], @answers>, %{{.*}}: !mach.send<4, [i64, i64]>)
// ROUND: mach.msgcount %{{.*}} : <4, [i64]>
// ROUND: mach.msg_receive %{{.*}}[%{{.*}}] : <4, [i64]> -> i64
// ROUND: mach.msg_send %{{.*}}, %{{.*}}, %{{.*}} : <4, [i32, i64], @answers>, i32, i64
// ROUND-LABEL: func.func private @kernel(
// ROUND: mach.port_allocate : <4, [i64]>
// ROUND: mach.port_allocate : <4, [i32, i64]>
// ROUND: mach.make_send %{{.*}} : <4, [i64, i64]> -> <4, [i64, i64]>
// ROUND: mach.make_send %{{.*}}(%{{.*}}, %{{.*}} : !trikeshed.lane<i64>, !mach.send<4, [i64, i64]>) : <4, [i32, i64]> -> <4, [i32, i64], @answers>
// ROUND: mach.make_send %{{.*}}(%{{.*}}, %{{.*}} : !mach.send<4, [i32, i64], @answers>, !mach.send<4, [i64, i64]>) : <4, [i64]> -> <4, [i64], @store>
// ROUND: mach.flush %{{.*}} : <1, [i64], @clock>
// ROUND: mach.flush %{{.*}} : <4, [i64], @store>
// ROUND: mach.seqno %{{.*}} : <4, [i64, i64]>

// A right is its port's ring and what it was wired to, side by side, in every signature: the clock is handed its own
// port; then the store port, and with it the answer port, the cells and the journal that @answers is bound, and the
// journal that @store is bound; then its own cells and journal.  A send is the size, the fire where the ring is full,
// and the append; a send through a right with no subscriber is the append alone; a flush is the fire where the ring
// holds rows.  The fire is a call of the subscriber's own, written once (@store.fire): the port's rows appended to a
// slab in that function's frame and the port drained to nowhere, then the subscriber over the slab and its bindings.
// LANES-LABEL: func.func private @clock(
// LANES-SAME: %{{.*}}: !trikeshed.lane<ring 1, i64>, %{{.*}}: !trikeshed.lane<ring 4, i64>, %{{.*}}: !trikeshed.lane<ring 4, i32, i64>, %{{.*}}: !trikeshed.lane<i64>, %{{.*}}: !trikeshed.lane<ring 4, i64, i64>, %{{.*}}: !trikeshed.lane<ring 4, i64, i64>, %{{.*}}: !trikeshed.lane<i64>, %[[JOURNAL:.*]]: !trikeshed.lane<ring 4, i64, i64>)
// LANES: trikeshed.append %[[JOURNAL]], %{{.*}}, %{{.*}} : <ring 4, i64, i64>, i64, i64 -> index
// LANES: %[[N:.*]] = trikeshed.size %[[PORT:.*]] : !trikeshed.lane<ring 4, i64>
// LANES: %[[FULL:.*]] = arith.cmpi eq, %[[N]], %{{.*}} : index
// LANES: scf.if %[[FULL]] {
// LANES: call @store.fire(%[[PORT]], %{{.*}}, %{{.*}}, %{{.*}}, %{{.*}}) : (!trikeshed.lane<ring 4, i64>, !trikeshed.lane<ring 4, i32, i64>, !trikeshed.lane<i64>, !trikeshed.lane<ring 4, i64, i64>, !trikeshed.lane<ring 4, i64, i64>) -> index
// LANES: }
// LANES: trikeshed.append %[[PORT]], %{{.*}} : <ring 4, i64>, i64 -> index
// LANES-LABEL: func.func private @store(%{{.*}}: !trikeshed.lane<ring 4, i64>, %{{.*}}: !trikeshed.lane<ring 4, i32, i64>, %{{.*}}: !trikeshed.lane<i64>, %{{.*}}: !trikeshed.lane<ring 4, i64, i64>, %{{.*}}: !trikeshed.lane<ring 4, i64, i64>)
// LANES: trikeshed.at %{{.*}}[%{{.*}}] : !trikeshed.lane<ring 4, i64>, index -> i64
// LANES: call @answers.fire(
// LANES-LABEL: func.func private @answers(%{{.*}}: !trikeshed.lane<ring 4, i32, i64>, %{{.*}}: !trikeshed.lane<i64>, %{{.*}}: !trikeshed.lane<ring 4, i64, i64>)
// LANES: trikeshed.take %{{.*}}[%{{.*}}] : !trikeshed.lane<ring 4, i32, i64> -> !trikeshed.lane<ring 4, i32>
// LANES: trikeshed.at %{{.*}}[%{{.*}}] : !trikeshed.lane<ring 4, i32>, index -> i32
// LANES-LABEL: func.func private @kernel(
// LANES: call @await()
// LANES: call @clock.fire(
// LANES: scf.if %{{.*}} -> (index) {
// LANES: call @store.fire(
// LANES: trikeshed.drained %{{.*}} : <ring 4, i64, i64>
// LANES-LABEL: func.func private @store.fire(
// LANES: %[[SLAB:.*]] = trikeshed.lane : <ring 4, i64>
// LANES: trikeshed.append %[[SLAB]], %{{.*}} : <ring 4, i64>, i64 -> index
// LANES: %[[WENT:.*]] = trikeshed.drain %{{.*}} : !trikeshed.lane<ring 4, i64> -> index
// LANES: call @store(%[[SLAB]],
// LANES: return %[[WENT]] : index
// LANES-NOT: mach.

// LOWERED-NOT: mach.
// LOWERED-NOT: trikeshed.

// CHECK: [0,1,2,3,0,1,0,110,0,420,-2,0,0,990,2,0,50,0,70,2,6,4,1,1,2,2,3,4,3,2]
// CHECK: [0,1,2,3,0,1,0,110,0,420,-2,0,0,990,2,0,50,0,70,2,6,4,1,1,2,2,3,4,3,2]

!cells = !trikeshed.lane<i64>
!keys = !trikeshed.series<i64>
!answer_port = !mach.receive<4, [i32, i64]>
!answer = !mach.send<4, [i32, i64], @answers>
!store_port = !mach.receive<4, [i64]>
!store = !mach.send<4, [i64], @store>
!tick_port = !mach.receive<1, [i64]>
!tick = !mach.send<1, [i64], @clock>
!journal_port = !mach.receive<4, [i64, i64]>
!note = !mach.send<4, [i64, i64]>
!console_port = !mach.receive<64, [i8]>
!console = !mach.send<64, [i8], @console>

memref.global "private" constant @wanted : memref<6xi64> = dense<[11, 42, 8, 99, 5, 7]>
memref.global "private" constant @store_keys : memref<5xi64> = dense<[5, 7, 11, 42, 99]>
memref.global "private" constant @store_values : memref<5xi64> = dense<[50, 70, 110, 420, 990]>

// the next tick.  A hosted run's clock ticks whenever it is asked; the booted kernel's sleeps until the timer interrupts
func.func @await() -> i64 attributes { llvm.linkage = #llvm.linkage<weak> } {
  %one = arith.constant 1 : i64
  return %one : i64
}

// the clock: its port has fired, and each tick it holds is a lookup: the send's row in the store's port
func.func private @clock(%port: !tick_port, %store: !store, %out: !cells, %note: !note) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %wanted = memref.get_global @wanted : memref<6xi64>
  %held = mach.msgcount %port : !tick_port
  %who = arith.constant 1 : i64
  %held64 = arith.index_cast %held : index to i64
  %noted = mach.msg_send %note, %who, %held64 : !note, i64, i64
  scf.for %k = %c0 to %held step %c1 {
    %tick = mach.msg_receive %port[%k] : !tick_port -> i64
    %which = arith.index_cast %tick : i64 to index
    %key = memref.load %wanted[%which] : memref<6xi64>
    %row = mach.msg_send %store, %key : !store, i64
    %row64 = arith.index_cast %row : index to i64
    %a = trikeshed.append %out, %row64 : !cells, i64 -> index
  }
  return
}

// the store: its port has fired, and every key it holds is answered once
func.func private @store(%port: !store_port, %answer: !answer, %note: !note) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %stored_keys = memref.get_global @store_keys : memref<5xi64>
  %stored_values = memref.get_global @store_values : memref<5xi64>
  %keys = trikeshed.text %stored_keys : memref<5xi64> -> !keys
  %values = trikeshed.text %stored_values : memref<5xi64> -> !keys
  %held = mach.msgcount %port : !store_port
  %who = arith.constant 2 : i64
  %held64 = arith.index_cast %held : index to i64
  %noted = mach.msg_send %note, %who, %held64 : !note, i64, i64
  scf.for %k = %c0 to %held step %c1 {
    %key = mach.msg_receive %port[%k] : !store_port -> i64
    %at = trikeshed.bisect %keys, %key : !keys, i64 -> index
    %found = arith.cmpi sge, %at, %c0 : index
    %ret, %value = scf.if %found -> (i32, i64) {
      %kept = trikeshed.at %values[%at] : !keys, index -> i64
      %success = arith.constant 0 : i32
      scf.yield %success, %kept : i32, i64
    } else {
      %enoent = arith.constant -2 : i32
      %nothing = arith.constant 0 : i64
      scf.yield %enoent, %nothing : i32, i64
    }
    %row = mach.msg_send %answer, %ret, %value : !answer, i32, i64
  }
  return
}

// the answers: their port has fired, and each one's RetCode and value are the round's next two cells
func.func private @answers(%port: !answer_port, %out: !cells, %note: !note) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %held = mach.msgcount %port : !answer_port
  %who = arith.constant 3 : i64
  %held64 = arith.index_cast %held : index to i64
  %noted = mach.msg_send %note, %who, %held64 : !note, i64, i64
  scf.for %k = %c0 to %held step %c1 {
    %ret, %value = mach.msg_receive %port[%k] : !answer_port -> i32, i64
    %ret64 = arith.extsi %ret : i32 to i64
    %a = trikeshed.append %out, %ret64 : !cells, i64 -> index
    %b = trikeshed.append %out, %value : !cells, i64 -> index
  }
  return
}

// the kernel: the ports, their wiring, six turns, and then the flush, in the order a message passes through the ports
func.func private @kernel(%out: !cells) {
  %ticks = mach.port_allocate : !tick_port
  %port = mach.port_allocate : !store_port
  %answered = mach.port_allocate : !answer_port
  %journal = mach.port_allocate : !journal_port
  %note = mach.make_send %journal : !journal_port -> !note
  %answer = mach.make_send %answered(%out, %note : !cells, !note) : !answer_port -> !answer
  %store = mach.make_send %port(%answer, %note : !answer, !note) : !store_port -> !store
  %tick = mach.make_send %ticks(%store, %out, %note : !store, !cells, !note) : !tick_port -> !tick
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c6 = arith.constant 6 : index
  scf.for %turn = %c0 to %c6 step %c1 {
    %came = func.call @await() : () -> i64
    %turn64 = arith.index_cast %turn : index to i64
    %row = mach.msg_send %tick, %turn64 : !tick, i64
    %went = mach.flush %tick : !tick
  }
  %keys_went = mach.flush %store : !store
  %keys_went64 = arith.index_cast %keys_went : index to i64
  %a = trikeshed.append %out, %keys_went64 : !cells, i64 -> index
  %answers_went = mach.flush %answer : !answer
  %answers_went64 = arith.index_cast %answers_went : index to i64
  %b = trikeshed.append %out, %answers_went64 : !cells, i64 -> index
  %fell_off = mach.seqno %journal : !journal_port
  %fell_off64 = arith.index_cast %fell_off : index to i64
  %c = trikeshed.append %out, %fell_off64 : !cells, i64 -> index
  %kept = mach.msgcount %journal : !journal_port
  %kept64 = arith.index_cast %kept : index to i64
  %d = trikeshed.append %out, %kept64 : !cells, i64 -> index
  scf.for %k = %c0 to %kept step %c1 {
    %who, %rows = mach.msg_receive %journal[%k] : !journal_port -> i64, i64
    %e = trikeshed.append %out, %who : !cells, i64 -> index
    %f = trikeshed.append %out, %rows : !cells, i64 -> index
  }
  return
}

// a number's decimal digits to the console: a minus sign, the power of ten of its first digit, then each digit down from it
func.func private @number(%console: !console, %v: i64) {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c10 = arith.constant 10 : i64
  %zero = arith.constant 48 : i8
  %minus = arith.constant 45 : i8
  %negative = arith.cmpi slt, %v, %c0 : i64
  %magnitude = scf.if %negative -> (i64) {
    %sign = mach.msg_send %console, %minus : !console, i8
    %positive = arith.subi %c0, %v : i64
    scf.yield %positive : i64
  } else {
    scf.yield %v : i64
  }
  %first = scf.while (%power = %c1) : (i64) -> i64 {
    %above = arith.divui %magnitude, %power : i64
    %more = arith.cmpi uge, %above, %c10 : i64
    scf.condition(%more) %power : i64
  } do {
  ^bb0(%power: i64):
    %next = arith.muli %power, %c10 : i64
    scf.yield %next : i64
  }
  %spent = scf.while (%power = %first) : (i64) -> i64 {
    %live = arith.cmpi ne, %power, %c0 : i64
    scf.condition(%live) %power : i64
  } do {
  ^bb0(%power: i64):
    %above = arith.divui %magnitude, %power : i64
    %digit = arith.remui %above, %c10 : i64
    %digit8 = arith.trunci %digit : i64 to i8
    %char = arith.addi %digit8, %zero : i8
    %row = mach.msg_send %console, %char : !console, i8
    %next = arith.divui %power, %c10 : i64
    scf.yield %next : i64
  }
  return
}

func.func private @putchar(i32) -> i32

// the console: its port has fired, and each byte it holds goes out
func.func private @console(%port: !console_port) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %held = mach.msgcount %port : !console_port
  scf.for %k = %c0 to %held step %c1 {
    %byte = mach.msg_receive %port[%k] : !console_port -> i8
    %char = arith.extui %byte : i8 to i32
    %put = func.call @putchar(%char) : (i32) -> i32
  }
  return
}

// the cells as one line to the console, a JSON array of integers
func.func private @show(%out: !cells, %console: !console) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %open = arith.constant 91 : i8
  %comma = arith.constant 44 : i8
  %close = arith.constant 93 : i8
  %newline = arith.constant 10 : i8
  %a = mach.msg_send %console, %open : !console, i8
  %cells = trikeshed.size %out : !cells
  scf.for %k = %c0 to %cells step %c1 {
    %later = arith.cmpi ne, %k, %c0 : index
    scf.if %later {
      %b = mach.msg_send %console, %comma : !console, i8
    }
    %v = trikeshed.at %out[%k] : !cells, index -> i64
    func.call @number(%console, %v) : (!console, i64) -> ()
  }
  %c = mach.msg_send %console, %close : !console, i8
  %d = mach.msg_send %console, %newline : !console, i8
  return
}

// one round: its cells live here, and go when it returns
func.func private @round(%console: !console) {
  %out = trikeshed.lane : !cells
  func.call @kernel(%out) : (!cells) -> ()
  func.call @show(%out, %console) : (!cells, !console) -> ()
  return
}

func.func @main() {
  %port = mach.port_allocate : !console_port
  %console = mach.make_send %port : !console_port -> !console
  func.call @round(%console) : (!console) -> ()
  func.call @round(%console) : (!console) -> ()
  %went = mach.flush %console : !console
  return
}

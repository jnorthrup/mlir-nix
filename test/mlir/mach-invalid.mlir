// What the mach dialect refuses (include/NixDialect/Mach.td), each at the op that breaks its law.  A port is allocated
// once, in the entry block of the function whose frame it is, as a ring: a power of two of rows, of integer or float
// cells.  A send right is to the port it was made from, and is wired there to a function of the module that takes the
// port and then exactly what the right is bound; a message's cells are its port's.  A right is handed down and never
// back: a port is a ring, and the ring's own rule refuses the function that returns one.  A wiring that would fire a
// subscriber from inside its own fire is refused where a function is handed it.  A right with no subscriber is bound
// nothing and flushes nothing.
//
// RUN: mlnix-opt %s --split-input-file --mach-to-trikeshed --trikeshed-lower-cursors --verify-diagnostics

func.func @in_a_loop(%n: index) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  scf.for %i = %c0 to %n step %c1 {
    // expected-error @+1 {{stands in the entry block of its function}}
    %port = mach.port_allocate : !mach.receive<4, [i64]>
  }
  return
}

// -----

func.func @not_a_ring() {
  // expected-error @+1 {{allocates a port that is a ring: its qlimit is a power of two, not 6}}
  %port = mach.port_allocate : !mach.receive<6, [i64]>
  return
}

// -----

func.func @cells_of_another_dialect() {
  // expected-error @+1 {{makes a port of integer or float cells, not 'memref<?xi8>'}}
  %port = mach.port_allocate : !mach.receive<4, [memref<?xi8>]>
  return
}

// -----

func.func private @subscriber(%port: !mach.receive<4, [i64]>) {
  return
}

func.func @a_longer_queue() {
  %port = mach.port_allocate : !mach.receive<4, [i64]>
  // expected-error @+1 {{makes a send right to another port than '!mach.receive<4, [i64]>'}}
  %right = mach.make_send %port : !mach.receive<4, [i64]> -> !mach.send<8, [i64], @subscriber>
  return
}

// -----

func.func @wired_to_nobody() {
  %port = mach.port_allocate : !mach.receive<4, [i64]>
  // expected-error @+1 {{wires its port to @nobody, which is no function of this module}}
  %right = mach.make_send %port : !mach.receive<4, [i64]> -> !mach.send<4, [i64], @nobody>
  return
}

// -----

func.func private @subscriber(%port: !mach.receive<4, [i64]>, %cells: !trikeshed.lane<i64>) {
  return
}

func.func @bound_nothing() {
  %port = mach.port_allocate : !mach.receive<4, [i64]>
  // expected-error @+1 {{hands @subscriber its port and then what it is bound, and takes nothing back}}
  %right = mach.make_send %port : !mach.receive<4, [i64]> -> !mach.send<4, [i64], @subscriber>
  return
}

// -----

func.func @flushes_nothing(%right: !mach.send<4, [i64]>) {
  // expected-error @+1 {{flushes a port through a wired right: this one has no subscriber to run}}
  %went = mach.flush %right : !mach.send<4, [i64]>
  return
}

// -----

func.func @binds_to_no_one(%cells: !trikeshed.lane<i64>) {
  %port = mach.port_allocate : !mach.receive<4, [i64]>
  // expected-error @+1 {{binds nothing to a right with no subscriber: nothing is handed them}}
  %right = mach.make_send %port(%cells : !trikeshed.lane<i64>) : !mach.receive<4, [i64]> -> !mach.send<4, [i64]>
  return
}

// -----

func.func @other_cells(%right: !mach.send<4, [i64], @subscriber>, %cell: i32) {
  // expected-error @+1 {{sends the cells of its port, '!mach.send<4, [i64], @subscriber>'}}
  %row = mach.msg_send %right, %cell : !mach.send<4, [i64], @subscriber>, i32
  return
}

// -----

func.func @fewer_cells(%port: !mach.receive<8, [i32, i64]>, %at: index) {
  // expected-error @+1 {{receives the cells of its port, '!mach.receive<8, [i32, i64]>'}}
  %ret = mach.msg_receive %port[%at] : !mach.receive<8, [i32, i64]> -> i32
  return
}

// -----

// expected-note @+1 {{prior use here}}
func.func @forged(%port: !mach.send<4, [i64], @subscriber>, %at: index) {
  // expected-error @+1 {{use of value '%port' expects different type than prior uses: '!mach.receive<4, [i64]>' vs '!mach.send<4, [i64], @subscriber>'}}
  %cell = mach.msg_receive %port[%at] : !mach.receive<4, [i64]> -> i64
  return
}

// -----

// Each of the two is bound a right to the other's port: a send from either could fire the other, and that one it.
// expected-error @+1 {{@there would be fired from inside its own fire: a synapse that feeds back crosses a turn}}
func.func private @here(%port: !mach.receive<4, [i64]>, %other: !mach.send<4, [i64], @there>) {
  return
}

func.func private @there(%port: !mach.receive<4, [i64]>, %other: !mach.send<4, [i64], @here>) {
  return
}

// -----

func.func private @subscriber(%port: !mach.receive<4, [i64]>) {
  return
}

// expected-error @+1 {{returns a send right: one is handed down, never back}}
func.func @handed_back(%right: !mach.send<4, [i64], @subscriber>) -> !mach.send<4, [i64], @subscriber> {
  // expected-error @+1 {{takes a send right: one is sent to, flushed, bound or handed down in a func.call, nothing else}}
  return %right : !mach.send<4, [i64], @subscriber>
}

// -----

func.func @returned() -> !mach.receive<4, [i64]> {
  // expected-error @+2 {{is in a function that returns a lane}}
  // expected-error @+1 {{failed to legalize operation 'trikeshed.lane'}}
  %port = mach.port_allocate : !mach.receive<4, [i64]>
  return %port : !mach.receive<4, [i64]>
}

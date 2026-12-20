// What a ring refuses (TrikeShedCore.td, !trikeshed.lane, "The ring"; trikeshed-lower-cursors says which law is broken,
// at the op that breaks it).  Its room is a power of two of rows.  It is read in place and drained to nowhere, not into
// cells; nothing is drained into it, a row at a time is appended; it is not anchored in, because a row's index changes
// when an older one goes; a column of it is a ring of the same room; and only a ring has let rows go.
//
// RUN: mlnix-opt %s --split-input-file --trikeshed-lower-cursors --verify-diagnostics

func.func @room_of_six() {
  // expected-error @+1 {{a ring holds a power of two of rows, not 6}}
  %r = trikeshed.lane : !trikeshed.lane<ring 6, i64>
  return
}

// -----

func.func @into_cells(%cells: memref<?xi64>) {
  %r = trikeshed.lane : !trikeshed.lane<ring 4, i64>
  // expected-error @+2 {{drains a ring to nowhere (no cells, an index for a result): its rows are read in place}}
  // expected-error @+1 {{failed to legalize operation 'trikeshed.drain'}}
  %n = trikeshed.drain %r, %cells : !trikeshed.lane<ring 4, i64>, memref<?xi64> -> index
  return
}

// -----

func.func @a_series_into_it(%xs: !trikeshed.series<i64>) {
  %r = trikeshed.lane : !trikeshed.lane<ring 4, i64>
  // expected-error @+2 {{drains into a lane that grows: a ring takes its rows one append at a time}}
  // expected-error @+1 {{failed to legalize operation 'trikeshed.drain'}}
  %n = trikeshed.drain %xs, %r : !trikeshed.series<i64>, !trikeshed.lane<ring 4, i64> -> index
  return
}

// -----

func.func @anchored(%i: index) -> i64 {
  %r = trikeshed.lane : !trikeshed.lane<ring 4, i64>
  // expected-error @+2 {{anchors in a lane that grows, not in a ring}}
  // expected-error @+1 {{failed to legalize operation 'trikeshed.anchor'}}
  %v = trikeshed.anchor %r[%i] : !trikeshed.lane<ring 4, i64> -> i64 {
    %c = arith.constant 7 : i64
    trikeshed.yield %c : i64
  }
  return %v : i64
}

// -----

func.func @a_column_of_other_room() {
  %r = trikeshed.lane : !trikeshed.lane<ring 4, i32, i64>
  %c0 = arith.constant 0 : index
  // expected-error @+2 {{takes a ring's column as a ring of the same room}}
  // expected-error @+1 {{failed to legalize operation 'trikeshed.take'}}
  %left = trikeshed.take %r[%c0] : !trikeshed.lane<ring 4, i32, i64> -> !trikeshed.lane<i32>
  return
}

// -----

func.func @a_lane_lets_none_go() -> index {
  %l = trikeshed.lane : !trikeshed.lane<i64>
  // expected-error @+2 {{reads the rows a ring has let go: a lane that grows lets none go}}
  // expected-error @+1 {{failed to legalize operation 'trikeshed.drained'}}
  %n = trikeshed.drained %l : !trikeshed.lane<i64>
  return %n : index
}

// What a lease and a borrow refuse (include/NixDialect/UringLease.td, LinearTraits.h), each at the op that breaks the law.
// One is consumed exactly once, in the block that made it, and nothing reads it, or what a view of it gave, after that.
// Between a lease and its release the ring is only read, by whatever column of it it is named.
//
// RUN: mlnix-opt %s --split-input-file --verify-diagnostics

!ring = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func @never_released(%r: !ring) {
  // expected-error @+1 {{gives what is consumed exactly once, not 0 times}}
  %lease = uring.acquire %r : !ring -> !lease
  return
}

// -----

!ring = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func @released_twice(%r: !ring) {
  // expected-error @+1 {{gives what is consumed exactly once, not 2 times}}
  %lease = uring.acquire %r : !ring -> !lease
  %n = uring.release %lease : !lease -> index
  %m = uring.release %lease : !lease -> index
  return
}

// -----

!ring = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func @released_on_one_path(%r: !ring, %c: i1) {
  // expected-error @+1 {{gives what is consumed in the block that made it}}
  %lease = uring.acquire %r : !ring -> !lease
  scf.if %c {
    %n = uring.release %lease : !lease -> index
  }
  return
}

// -----

!ring = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func @handed_back(%r: !ring) -> !lease {
  // expected-error @+1 {{gives what only its own dialect takes, not func.return}}
  %lease = uring.acquire %r : !ring -> !lease
  return %lease : !lease
}

// -----

!ring = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func @a_row_read_late(%r: !ring, %i: index) -> i64 {
  %lease = uring.acquire %r : !ring -> !lease
  %rows = uring.window %lease : !lease -> !trikeshed.series<i64>
  %n = uring.release %lease : !lease -> index
  // expected-error @+1 {{reads what uring.release has consumed}}
  %x = trikeshed.at %rows[%i] : !trikeshed.series<i64>, index -> i64
  return %x : i64
}

// -----

// A slice of the window is the window's rows still.
!ring = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func @a_slice_read_late(%r: !ring, %i: index) -> i64 {
  %lease = uring.acquire %r : !ring -> !lease
  %rows = uring.window %lease : !lease -> !trikeshed.series<i64>
  %some = trikeshed.slice %rows[%i, %i] : !trikeshed.series<i64> -> !trikeshed.series<i64>
  %n = uring.release %lease : !lease -> index
  // expected-error @+1 {{reads what uring.release has consumed}}
  %x = trikeshed.at %some[%i] : !trikeshed.series<i64>, index -> i64
  return %x : i64
}

// -----

// So is what a branch gives, though the window is only named inside it.
!ring = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func @a_branch_read_late(%r: !ring, %other: !trikeshed.series<i64>, %c: i1, %i: index) -> i64 {
  %lease = uring.acquire %r : !ring -> !lease
  %rows = uring.window %lease : !lease -> !trikeshed.series<i64>
  %some = scf.if %c -> (!trikeshed.series<i64>) {
    scf.yield %rows : !trikeshed.series<i64>
  } else {
    scf.yield %other : !trikeshed.series<i64>
  }
  %n = uring.release %lease : !lease -> index
  // expected-error @+1 {{reads what uring.release has consumed}}
  %x = trikeshed.at %some[%i] : !trikeshed.series<i64>, index -> i64
  return %x : i64
}

// -----

!ring = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func @a_window_returned(%r: !ring) -> !trikeshed.series<i64> {
  %lease = uring.acquire %r : !ring -> !lease
  %rows = uring.window %lease : !lease -> !trikeshed.series<i64>
  %n = uring.release %lease : !lease -> index
  // expected-error @+1 {{reads what uring.release has consumed}}
  return %rows : !trikeshed.series<i64>
}

// -----

// A full ring's append displaces the oldest row, which is leased.
!ring = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func @appended_to(%r: !ring, %x: i64) {
  %lease = uring.acquire %r : !ring -> !lease
  // expected-error @+1 {{takes a ring whose rows are leased: until uring.release it is only read}}
  %row = trikeshed.append %r, %x : !ring, i64 -> index
  %n = uring.release %lease : !lease -> index
  return
}

// -----

!ring = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func private @fill(!ring)
func.func @handed_down(%r: !ring, %c: i1) {
  %lease = uring.acquire %r : !ring -> !lease
  scf.if %c {
    // expected-error @+1 {{takes a ring whose rows are leased: until uring.release it is only read}}
    func.call @fill(%r) : (!ring) -> ()
  }
  %n = uring.release %lease : !lease -> index
  return
}

// -----

// A column of the ring has the ring's rows, whichever of the two is leased.
!ring = !trikeshed.lane<ring 4, i32, i64>
!column = !trikeshed.lane<ring 4, i64>
!lease = !uring.lease<ring 4, i64>
func.func @leased_by_another_name(%r: !ring) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %column = trikeshed.take %r[%c1] : !ring -> !column
  %again = trikeshed.take %r[%c0] : !ring -> !trikeshed.lane<ring 4, i32>
  %lease = uring.acquire %column : !column -> !lease
  // expected-error @+1 {{takes a ring whose rows are leased: until uring.release it is only read}}
  %went = trikeshed.drain %again : !trikeshed.lane<ring 4, i32> -> index
  %n = uring.release %lease : !lease -> index
  return
}

// -----

func.func @a_lane_that_grows(%l: !trikeshed.lane<i64>) {
  // expected-error @+1 {{must be a ring, !trikeshed.lane<ring q, ...>}}
  %lease = uring.acquire %l : !trikeshed.lane<i64> -> !uring.lease<ring 4, i64>
  %n = uring.release %lease : !uring.lease<ring 4, i64> -> index
  return
}

// -----

func.func @another_rings_lease(%r: !trikeshed.lane<ring 4, i64>) {
  // expected-error @+1 {{the lease is of its ring's room and cells}}
  %lease = uring.acquire %r : !trikeshed.lane<ring 4, i64> -> !uring.lease<ring 8, i64>
  %n = uring.release %lease : !uring.lease<ring 8, i64> -> index
  return
}

// -----

// expected-error @+1 {{a ring holds a power of two of rows, not 6}}
func.func private @no_ring(!uring.lease<ring 6, i64>)

// -----

// expected-error @+1 {{a ring's cells are integers or floats, not 'index'}}
func.func private @no_cell(!uring.lease<ring 4, index>)

// -----

func.func @half_a_window(%r: !trikeshed.lane<ring 4, i32, i64>) {
  %lease = uring.acquire %r : !trikeshed.lane<ring 4, i32, i64> -> !uring.lease<ring 4, i32, i64>
  // expected-error @+1 {{gives a series for each cell of '!uring.lease<ring 4, i32, i64>'}}
  %a = uring.window %lease : !uring.lease<ring 4, i32, i64> -> !trikeshed.series<i32>
  %n = uring.release %lease : !uring.lease<ring 4, i32, i64> -> index
  return
}

// -----

func.func @read_after_the_loan(%x: i64) -> i64 {
  %loan = mvs.borrow %x : i64 -> !mvs.borrow<i64>
  %back = mvs.end %loan : !mvs.borrow<i64> -> i64
  // expected-error @+1 {{reads what mvs.end has consumed}}
  %late = mvs.read %loan : !mvs.borrow<i64> -> i64
  return %late : i64
}

// -----

func.func private @keep(!mvs.borrow<i64>)
func.func @lent_on(%x: i64) {
  // expected-error @+1 {{gives what only its own dialect takes, not func.call}}
  %loan = mvs.borrow %x : i64 -> !mvs.borrow<i64>
  func.call @keep(%loan) : (!mvs.borrow<i64>) -> ()
  %back = mvs.end %loan : !mvs.borrow<i64> -> i64
  return
}

// -----

func.func @written_as_another(%x: i64, %y: i32) {
  %loan = mvs.borrow %x : i64 -> !mvs.borrow<i64>
  // expected-error @+1 {{the borrow is of the value's type}}
  mvs.write %loan, %y : !mvs.borrow<i64>, i32
  %back = mvs.end %loan : !mvs.borrow<i64> -> i64
  return
}

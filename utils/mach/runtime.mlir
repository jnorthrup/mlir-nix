// What the kernel's module takes from its host, on no host, and is the same on every machine: await, and the malloc
// and free a lane's later pages would ask for.  A hosted run gets malloc, free and putchar from libc and the module's
// own await.  Nothing in this file is the kernel: the kernel is the module (test/mlir/mach.mlir), the same one a hosted
// run executes.  What differs by machine is beside it, in <machine>/machine.mlir (the UART, irq, machine_start: the
// devices) and <machine>/start.S (the image's first words and the machine's registers).
//
//   await     the module's one way in: the next tick, and the machine asleep until it comes.  The first call starts the
//             machine's timer and its interrupt (machine_start).  Each call then hands on one tick that the machine's
//             irq has counted (tick), sleeping while there is none.  The check and the sleep are made with interrupts
//             masked (a pending one still ends the sleep), so a tick between them is not slept through.
//   tick      what an interrupt does to the kernel: one more is counted, and nothing else is touched.
//   putchar, serial_poll, serial_await    the serial line, which is a virtio console where the machine has one
//             (virtio-console.mlir) and its UART where it has not: a byte to it; a byte it has received, or -1 while
//             there is none; and the machine asleep until there is one.  The line's interrupt ends that sleep and does
//             no more.  What was received stays in the device until serial_poll takes it, so a reader that is late loses
//             nothing: who sends waits.  await is still the next tick, whatever is typed.
//   malloc    memory on 16 bytes: a lane's pages past the first, which is in its frame, and a kir module's objects.
//             Nobody gives it back: it is collected, below.
//   free      nothing.

memref.global "private" @heap : memref<4456448xi8> = uninitialized {alignment = 16 : i64}
memref.global "private" @next_free : memref<1xi64> = dense<[0]>
memref.global "private" @unread : memref<1xi64> = dense<[0]>
memref.global "private" @until_collection : memref<1xi64> = dense<[0]>
memref.global "private" @counted : memref<1xi64> = dense<[0]>
memref.global "private" @handed : memref<1xi64> = dense<[0]>
memref.global "private" @armed : memref<1xi64> = dense<[0]>

func.func private @sleep()
func.func private @irqs_off()
func.func private @irqs_on()
func.func private @machine_start()
func.func private @machine_off()
func.func private @heap_collect()
func.func private @uart_put(i32)
func.func private @uart_ready() -> i1
func.func private @uart_poll() -> i32
func.func private @uart_listen()
func.func private @console_present() -> i1
func.func private @console_ready() -> i1
func.func private @console_poll() -> i32
func.func private @console_put(i32)

// the ticks counted, read as an interrupt may have just changed them
func.func private @ticks() -> i64 {
  %counted = memref.get_global @counted : memref<1xi64>
  %address = memref.extract_aligned_pointer_as_index %counted : memref<1xi64> -> index
  %address64 = arith.index_cast %address : index to i64
  %cell = llvm.inttoptr %address64 : i64 to !llvm.ptr
  %n = llvm.load volatile %cell : !llvm.ptr -> i64
  return %n : i64
}

func.func @tick() {
  %c0 = arith.constant 0 : index
  %one = arith.constant 1 : i64
  %counted = memref.get_global @counted : memref<1xi64>
  %was = memref.load %counted[%c0] : memref<1xi64>
  %now = arith.addi %was, %one : i64
  memref.store %now, %counted[%c0] : memref<1xi64>
  return
}

func.func @await() -> i64 {
  %c0 = arith.constant 0 : index
  %one = arith.constant 1 : i64
  %zero = arith.constant 0 : i64
  %armed = memref.get_global @armed : memref<1xi64>
  %handed = memref.get_global @handed : memref<1xi64>
  %is_armed = memref.load %armed[%c0] : memref<1xi64>
  %first = arith.cmpi eq, %is_armed, %zero : i64
  scf.if %first {
    func.call @machine_start() : () -> ()
    memref.store %one, %armed[%c0] : memref<1xi64>
  }
  func.call @irqs_off() : () -> ()
  scf.while : () -> () {
    %counted = func.call @ticks() : () -> i64
    %given = memref.load %handed[%c0] : memref<1xi64>
    %none = arith.cmpi eq, %counted, %given : i64
    scf.condition(%none)
  } do {
    func.call @sleep() : () -> ()
    func.call @irqs_on() : () -> ()
    func.call @irqs_off() : () -> ()
    scf.yield
  }
  %given = memref.load %handed[%c0] : memref<1xi64>
  %next = arith.addi %given, %one : i64
  memref.store %next, %handed[%c0] : memref<1xi64>
  func.call @irqs_on() : () -> ()
  return %one : i64
}

//===- the serial line ------------------------------------------------------===//

func.func @putchar(%char: i32) -> i32 {
  %console = func.call @console_present() : () -> i1
  scf.if %console {
    func.call @console_put(%char) : (i32) -> ()
  } else {
    func.call @uart_put(%char) : (i32) -> ()
  }
  return %char : i32
}

func.func @serial_poll() -> i32 {
  %console = func.call @console_present() : () -> i1
  %byte = scf.if %console -> (i32) {
    %b = func.call @console_poll() : () -> i32
    scf.yield %b : i32
  } else {
    %b = func.call @uart_poll() : () -> i32
    scf.yield %b : i32
  }
  return %byte : i32
}

// as await sleeps: the look and the sleep with interrupts masked, so a byte between them is not slept through.  The UART's
// interrupt lasts as long as a byte is not read, so it is let through for one sleep at a time (irq masks it)
func.func @serial_await() {
  %true = arith.constant true
  %console = func.call @console_present() : () -> i1
  func.call @irqs_off() : () -> ()
  scf.while : () -> () {
    %ready = scf.if %console -> (i1) {
      %r = func.call @console_ready() : () -> i1
      scf.yield %r : i1
    } else {
      %r = func.call @uart_ready() : () -> i1
      scf.yield %r : i1
    }
    %none = arith.xori %ready, %true : i1
    scf.condition(%none)
  } do {
    %uart = arith.xori %console, %true : i1
    scf.if %uart {
      func.call @uart_listen() : () -> ()
    }
    func.call @sleep() : () -> ()
    func.call @irqs_on() : () -> ()
    func.call @irqs_off() : () -> ()
    scf.yield
  }
  func.call @irqs_on() : () -> ()
  return
}

//===- memory ---------------------------------------------------------------===//
//
// The heap is 4 MiB in blocks that lie end to end.  A block is 16 bytes of its own (its size with them; a link) and then
// what malloc gives, and its kind is a byte of a table after the heap, at its first 16 bytes' place: 1 free, 2 taken, 3
// taken and marked.  Every other byte of the table is 0, so any address in a block leads back to its first.
//
// malloc cuts the free blocks in the order they lie and never looks back.  Past the last it collects, and before that when
// it has given as much as was held after the last collection, and half a megabyte at least: so what lasts settles low in
// the heap, not a little everywhere, and a large block still finds its room above.  To collect: a word of the stack,
// of a register a call keeps, or of the image's data that is an address in a taken block, its middle too, marks it, and
// so does a word of a marked block.  What is not marked is free, joined with what lies free before it, and the cutting
// begins again.  Nothing tells an address from a number that looks like one, so a block may be kept that nothing holds.
// The link of a free block is the next free one, and of a marked one the next that is still to be read, so marking takes
// no memory.  With no room after that, the line says so and the machine goes off.
//
// free does nothing: what is let go is found by the next collection.

func.func private @load(%at: i64) -> i64 attributes {llvm.linkage = #llvm.linkage<internal>} {
  %p = llvm.inttoptr %at : i64 to !llvm.ptr
  %x = llvm.load %p : !llvm.ptr -> i64
  return %x : i64
}
func.func private @store(%x: i64, %at: i64) attributes {llvm.linkage = #llvm.linkage<internal>} {
  %p = llvm.inttoptr %at : i64 to !llvm.ptr
  llvm.store %x, %p : i64, !llvm.ptr
  return
}

func.func private @heap_start() -> i64 attributes {llvm.linkage = #llvm.linkage<internal>} {
  %heap = memref.get_global @heap : memref<4456448xi8>
  %base = memref.extract_aligned_pointer_as_index %heap : memref<4456448xi8> -> index
  %base64 = arith.index_cast %base : index to i64
  return %base64 : i64
}

// where the kind of the block at `at` is
func.func private @kind_of(%at: i64) -> !llvm.ptr attributes {llvm.linkage = #llvm.linkage<internal>} {
  %size = arith.constant 4194304 : i64
  %c4 = arith.constant 4 : i64
  %base = func.call @heap_start() : () -> i64
  %offset = arith.subi %at, %base : i64
  %place = arith.shrui %offset, %c4 : i64
  %table = arith.addi %base, %size : i64
  %kind = arith.addi %table, %place : i64
  %p = llvm.inttoptr %kind : i64 to !llvm.ptr
  return %p : !llvm.ptr
}

// a block of `need` bytes, its own 16 with them, cut from the free blocks that are left; 0 when none has the room
func.func private @take(%need: i64) -> i64 attributes {llvm.linkage = #llvm.linkage<internal>} {
  %c0 = arith.constant 0 : index
  %none = arith.constant 0 : i64
  %c8 = arith.constant 8 : i64
  %least = arith.constant 32 : i64
  %free_kind = arith.constant 1 : i8
  %taken_kind = arith.constant 2 : i8
  %next_free = memref.get_global @next_free : memref<1xi64>
  %first = memref.load %next_free[%c0] : memref<1xi64>
  %at = scf.while (%b = %first) : (i64) -> i64 {
    %is = arith.cmpi ne, %b, %none : i64
    %small = scf.if %is -> (i1) {
      %size = func.call @load(%b) : (i64) -> i64
      %less = arith.cmpi ult, %size, %need : i64
      scf.yield %less : i1
    } else {
      scf.yield %is : i1
    }
    scf.condition(%small) %b : i64
  } do {
  ^bb0(%b: i64):
    %link = arith.addi %b, %c8 : i64
    %next = func.call @load(%link) : (i64) -> i64
    scf.yield %next : i64
  }
  %found = arith.cmpi ne, %at, %none : i64
  %left = scf.if %found -> (i64) {
    %link = arith.addi %at, %c8 : i64
    %size = func.call @load(%at) : (i64) -> i64
    %next = func.call @load(%link) : (i64) -> i64
    %rest = arith.subi %size, %need : i64
    %cuts = arith.cmpi uge, %rest, %least : i64
    %after = scf.if %cuts -> (i64) {
      %tail = arith.addi %at, %need : i64
      %tail_link = arith.addi %tail, %c8 : i64
      func.call @store(%rest, %tail) : (i64, i64) -> ()
      func.call @store(%next, %tail_link) : (i64, i64) -> ()
      func.call @store(%need, %at) : (i64, i64) -> ()
      %tail_kind = func.call @kind_of(%tail) : (i64) -> !llvm.ptr
      llvm.store %free_kind, %tail_kind : i8, !llvm.ptr
      scf.yield %tail : i64
    } else {
      scf.yield %next : i64
    }
    func.call @store(%none, %link) : (i64, i64) -> ()
    %kind = func.call @kind_of(%at) : (i64) -> !llvm.ptr
    llvm.store %taken_kind, %kind : i8, !llvm.ptr
    scf.yield %after : i64
  } else {
    scf.yield %none : i64
  }
  memref.store %left, %next_free[%c0] : memref<1xi64>
  return %at : i64
}

// if `word` is an address in a taken block, the block is marked and is the first still to be read
func.func private @mark(%word: i64) attributes {llvm.linkage = #llvm.linkage<internal>} {
  %c0 = arith.constant 0 : index
  %c8 = arith.constant 8 : i64
  %c16 = arith.constant 16 : i64
  %on16 = arith.constant -16 : i64
  %size = arith.constant 4194304 : i64
  %within = arith.constant 0 : i8
  %taken_kind = arith.constant 2 : i8
  %marked_kind = arith.constant 3 : i8
  %base = func.call @heap_start() : () -> i64
  %offset = arith.subi %word, %base : i64
  %inside = arith.cmpi ult, %offset, %size : i64
  scf.if %inside {
    %down = arith.andi %offset, %on16 : i64
    %place = arith.addi %base, %down : i64
    %at = scf.while (%b = %place) : (i64) -> i64 {
      %kp = func.call @kind_of(%b) : (i64) -> !llvm.ptr
      %k = llvm.load %kp : !llvm.ptr -> i8
      %middle = arith.cmpi eq, %k, %within : i8
      scf.condition(%middle) %b : i64
    } do {
    ^bb0(%b: i64):
      %before = arith.subi %b, %c16 : i64
      scf.yield %before : i64
    }
    %kp = func.call @kind_of(%at) : (i64) -> !llvm.ptr
    %k = llvm.load %kp : !llvm.ptr -> i8
    %is = arith.cmpi eq, %k, %taken_kind : i8
    scf.if %is {
      %unread = memref.get_global @unread : memref<1xi64>
      %head = memref.load %unread[%c0] : memref<1xi64>
      %link = arith.addi %at, %c8 : i64
      llvm.store %marked_kind, %kp : i8, !llvm.ptr
      func.call @store(%head, %link) : (i64, i64) -> ()
      memref.store %at, %unread[%c0] : memref<1xi64>
    }
  }
  return
}

// every word from `from` to `to`
func.func private @mark_words(%from: i64, %to: i64) attributes {llvm.linkage = #llvm.linkage<internal>} {
  %c8 = arith.constant 8 : i64
  %end = scf.while (%a = %from) : (i64) -> i64 {
    %more = arith.cmpi ult, %a, %to : i64
    scf.condition(%more) %a : i64
  } do {
  ^bb0(%a: i64):
    %word = func.call @load(%a) : (i64) -> i64
    func.call @mark(%word) : (i64) -> ()
    %next = arith.addi %a, %c8 : i64
    scf.yield %next : i64
  }
  return
}

// a symbol of the link: the image's data and the stack
llvm.mlir.global external @data_start() {addr_space = 0 : i32} : i8
llvm.mlir.global external @bss_end() {addr_space = 0 : i32} : i8
llvm.mlir.global external @stack_top() {addr_space = 0 : i32} : i8

// start.S's heap_collect has put the registers a call keeps on the stack, which goes on from `stack`
func.func @heap_collect_from(%stack: i64) {
  %c0 = arith.constant 0 : index
  %none = arith.constant 0 : i64
  %c8 = arith.constant 8 : i64
  %c16 = arith.constant 16 : i64
  %size = arith.constant 4194304 : i64
  %with_table = arith.constant 4456448 : i64
  %within = arith.constant 0 : i8
  %free_kind = arith.constant 1 : i8
  %taken_kind = arith.constant 2 : i8
  %marked_kind = arith.constant 3 : i8
  %base = func.call @heap_start() : () -> i64
  %unread = memref.get_global @unread : memref<1xi64>
  %next_free = memref.get_global @next_free : memref<1xi64>
  %dp = llvm.mlir.addressof @data_start : !llvm.ptr
  %bp = llvm.mlir.addressof @bss_end : !llvm.ptr
  %sp = llvm.mlir.addressof @stack_top : !llvm.ptr
  %data = llvm.ptrtoint %dp : !llvm.ptr to i64
  %data_end = llvm.ptrtoint %bp : !llvm.ptr to i64
  %top = llvm.ptrtoint %sp : !llvm.ptr to i64
  %past = arith.addi %base, %with_table : i64
  func.call @mark_words(%stack, %top) : (i64, i64) -> ()
  func.call @mark_words(%data, %base) : (i64, i64) -> ()
  func.call @mark_words(%past, %data_end) : (i64, i64) -> ()
  scf.while : () -> () {
    %b = memref.load %unread[%c0] : memref<1xi64>
    %more = arith.cmpi ne, %b, %none : i64
    scf.condition(%more)
  } do {
    %b = memref.load %unread[%c0] : memref<1xi64>
    %link = arith.addi %b, %c8 : i64
    %next = func.call @load(%link) : (i64) -> i64
    memref.store %next, %unread[%c0] : memref<1xi64>
    %bytes = func.call @load(%b) : (i64) -> i64
    %first = arith.addi %b, %c16 : i64
    %end = arith.addi %b, %bytes : i64
    func.call @mark_words(%first, %end) : (i64, i64) -> ()
    scf.yield
  }
  // the blocks in the order they lie: `run` is the free block that ends where this one begins, `last` the last free block
  %heap_end = arith.addi %base, %size : i64
  memref.store %none, %next_free[%c0] : memref<1xi64>
  %done:4 = scf.while (%b = %base, %run = %none, %last = %none, %kept = %none) : (i64, i64, i64, i64) -> (i64, i64, i64, i64) {
    %more = arith.cmpi ult, %b, %heap_end : i64
    scf.condition(%more) %b, %run, %last, %kept : i64, i64, i64, i64
  } do {
  ^bb0(%b: i64, %run: i64, %last: i64, %kept: i64):
    %bytes = func.call @load(%b) : (i64) -> i64
    %kp = func.call @kind_of(%b) : (i64) -> !llvm.ptr
    %k = llvm.load %kp : !llvm.ptr -> i8
    %held = arith.cmpi eq, %k, %marked_kind : i8
    %now:2 = scf.if %held -> (i64, i64) {
      llvm.store %taken_kind, %kp : i8, !llvm.ptr
      scf.yield %none, %last : i64, i64
    } else {
      %joins = arith.cmpi ne, %run, %none : i64
      %r:2 = scf.if %joins -> (i64, i64) {
        %had = func.call @load(%run) : (i64) -> i64
        %has = arith.addi %had, %bytes : i64
        func.call @store(%has, %run) : (i64, i64) -> ()
        llvm.store %within, %kp : i8, !llvm.ptr
        scf.yield %run, %last : i64, i64
      } else {
        %link = arith.addi %b, %c8 : i64
        func.call @store(%none, %link) : (i64, i64) -> ()
        llvm.store %free_kind, %kp : i8, !llvm.ptr
        %is_first = arith.cmpi eq, %last, %none : i64
        scf.if %is_first {
          memref.store %b, %next_free[%c0] : memref<1xi64>
        } else {
          %last_link = arith.addi %last, %c8 : i64
          func.call @store(%b, %last_link) : (i64, i64) -> ()
        }
        scf.yield %b, %b : i64, i64
      }
      scf.yield %r#0, %r#1 : i64, i64
    }
    %next = arith.addi %b, %bytes : i64
    %mine = arith.select %held, %bytes, %none : i64
    %keeps = arith.addi %kept, %mine : i64
    scf.yield %next, %now#0, %now#1, %keeps : i64, i64, i64, i64
  }
  %half_megabyte = arith.constant 524288 : i64
  %until = arith.maxui %done#3, %half_megabyte : i64
  %until_collection = memref.get_global @until_collection : memref<1xi64>
  memref.store %until, %until_collection[%c0] : memref<1xi64>
  return
}

memref.global "private" constant @spent : memref<15xi8> = dense<[13, 10, 111, 117, 116, 32, 111, 102, 32, 109, 101, 109, 111, 114, 121]>
func.func private @out_of_memory() attributes {llvm.linkage = #llvm.linkage<internal>} {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %n = arith.constant 15 : index
  %text = memref.get_global @spent : memref<15xi8>
  scf.for %i = %c0 to %n step %c1 {
    %c = memref.load %text[%i] : memref<15xi8>
    %w = arith.extui %c : i8 to i32
    %r = func.call @putchar(%w) : (i32) -> i32
  }
  %cr = arith.constant 13 : i32
  %lf = arith.constant 10 : i32
  %a = func.call @putchar(%cr) : (i32) -> i32
  %b = func.call @putchar(%lf) : (i32) -> i32
  func.call @machine_off() : () -> ()
  return
}

func.func @malloc(%bytes: i64) -> !llvm.ptr {
  %c0 = arith.constant 0 : index
  %none = arith.constant 0 : i64
  %c8 = arith.constant 8 : i64
  %c16 = arith.constant 16 : i64
  // its own 16, and a byte more than asked, so that an address just past what was given is still in the block
  %over = arith.constant 32 : i64
  %on16 = arith.constant -16 : i64
  %size = arith.constant 4194304 : i64
  %fresh_kind = arith.constant 0 : i8
  %free_kind = arith.constant 1 : i8
  %base = func.call @heap_start() : () -> i64
  %next_free = memref.get_global @next_free : memref<1xi64>
  %kp = func.call @kind_of(%base) : (i64) -> !llvm.ptr
  %k = llvm.load %kp : !llvm.ptr -> i8
  %first = arith.cmpi eq, %k, %fresh_kind : i8
  %half_megabyte = arith.constant 524288 : i64
  %until_collection = memref.get_global @until_collection : memref<1xi64>
  scf.if %first {
    func.call @store(%size, %base) : (i64, i64) -> ()
    llvm.store %free_kind, %kp : i8, !llvm.ptr
    memref.store %base, %next_free[%c0] : memref<1xi64>
    memref.store %half_megabyte, %until_collection[%c0] : memref<1xi64>
  }
  %up = arith.addi %bytes, %over : i64
  %need = arith.andi %up, %on16 : i64
  %can = arith.cmpi ult, %bytes, %size : i64
  %at = scf.if %can -> (i64) {
    %until = memref.load %until_collection[%c0] : memref<1xi64>
    %due = arith.cmpi ult, %until, %need : i64
    scf.if %due {
      func.call @heap_collect() : () -> ()
    }
    %still = memref.load %until_collection[%c0] : memref<1xi64>
    %less = arith.subi %still, %need : i64
    %more = arith.cmpi ugt, %still, %need : i64
    %left = arith.select %more, %less, %none : i64
    memref.store %left, %until_collection[%c0] : memref<1xi64>
    %b = func.call @take(%need) : (i64) -> i64
    %full = arith.cmpi eq, %b, %none : i64
    %got = scf.if %full -> (i64) {
      func.call @heap_collect() : () -> ()
      %again = func.call @take(%need) : (i64) -> i64
      scf.yield %again : i64
    } else {
      scf.yield %b : i64
    }
    scf.yield %got : i64
  } else {
    scf.yield %none : i64
  }
  %lacks = arith.cmpi eq, %at, %none : i64
  scf.if %lacks {
    func.call @out_of_memory() : () -> ()
  }
  %given = arith.addi %at, %c16 : i64
  %p = llvm.inttoptr %given : i64 to !llvm.ptr
  return %p : !llvm.ptr
}

func.func @free(%page: !llvm.ptr) {
  return
}

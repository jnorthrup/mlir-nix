// A console for the serial line, on no host: a virtio console device behind a legacy virtio-mmio transport (Version 1).
// As virtio-net.mlir is, this file is what is the same on every machine that has such transports.  runtime.mlir's line
// is this device where the machine has one, and the machine's own UART where it has not.  Its edge is four functions:
//
//   console_present   whether the machine has one.  The first call looks for it and takes it
//   console_ready     whether a received byte waits
//   console_poll      the next received byte, -1 while there is none
//   console_put       a byte to the device.  It returns when the device has taken it, so the one transmit buffer is free
//
// The first transport whose MagicValue is 0x74726976 ("virt"), Version 1 and DeviceID 3 (console) is reset and taken as
// the specification's legacy sequence says (virtio 1.2: 3.1.1, 4.2.4, 5.3.5), and no feature is accepted.  Without
// MULTIPORT the device is its port 0 alone: two queues, receive 0 and transmit 1 (5.3.2), no control queue, and nothing
// to say before a byte can pass.  QEMU keeps port 0 for a virtconsole, so a virtserialport alone is no line.
//
// A queue of 16 is one block of two pages, zero when it is told to the device (QueuePFN is its first page), and !queue
// is its layout: the descriptors, what this driver offers (flags, index, ring), the rest of the page, and what the
// device has used (flags, index, ring of descriptor and length).  An index counts entries since the start and wraps at
// 16 bits; an entry's place in its ring is the index modulo 16.  The index is the memory barrier between the device and
// the machine's processor, as virtio-net.mlir says: ours is written as a release, theirs read as an acquire.
//
// Receive: every descriptor holds its own buffer of 256 bytes, writable by the device (flags 2), and all 16 are offered
// at the start.  A buffer goes back to the device when its last byte has been read, so what is typed or pasted faster
// than it is read waits with the sender, and no byte is let go.  The device interrupts when it has used one: the
// interrupt ends the reader's sleep (runtime.mlir, serial_await) and carries nothing.
// Transmit: descriptor 0, one byte, and no interrupt (flags 1).

#internal = #llvm.linkage<internal>

!descriptor = !llvm.struct<(i64, i32, i16, i16)>
!queue = !llvm.struct<(array<16 x !descriptor>, i16, i16, array<16 x i16>, array<3804 x i8>, i16, i16, array<16 x struct<(i32, i32)>>)>

llvm.mlir.global internal @receive_queue(#llvm.zero) {alignment = 4096 : i64} : !queue
llvm.mlir.global internal @transmit_queue(#llvm.zero) {alignment = 4096 : i64} : !queue
llvm.mlir.global internal @receive_bytes(#llvm.zero) {alignment = 16 : i64} : !llvm.array<16 x array<256 x i8>>
llvm.mlir.global internal @transmit_byte(0 : i8) : i8
// the transport looked for, and where the device is (0: none)
llvm.mlir.global internal @probed(0 : i32) : i32
llvm.mlir.global internal @transport(0 : i64) : i64
// used entries read to their end since the start, as the device's index counts them; the bytes read of the one after;
// and bytes sent
llvm.mlir.global internal @taken(0 : i16) : i16
llvm.mlir.global internal @at(0 : i32) : i32
llvm.mlir.global internal @sent(0 : i16) : i16

// the machine's: the address of its virtio-mmio transport number slot, 0 past the last, and that transport's interrupt
// let through
func.func private @virtio_mmio(i32) -> i64
func.func private @virtio_listen(i32)

// a register of the transport, by its number of words from the first
func.func private @register(%transport: i64, %word: i32) -> i32 attributes { llvm.linkage = #internal } {
  %registers = llvm.inttoptr %transport : i64 to !llvm.ptr
  %cell = llvm.getelementptr %registers[%word] : (!llvm.ptr, i32) -> !llvm.ptr, i32
  %v = llvm.load volatile %cell : !llvm.ptr -> i32
  return %v : i32
}

func.func private @register_set(%transport: i64, %word: i32, %v: i32) attributes { llvm.linkage = #internal } {
  %registers = llvm.inttoptr %transport : i64 to !llvm.ptr
  %cell = llvm.getelementptr %registers[%word] : (!llvm.ptr, i32) -> !llvm.ptr, i32
  llvm.store volatile %v, %cell : i32, !llvm.ptr
  return
}

// one queue told to the device: selected (0x30), its size (0x38) and alignment (0x3c), and the page its block starts at
// (0x40).  False, and nothing told, when the device has the queue in use or has no room in it for 16 (0x34)
func.func private @queue(%transport: i64, %which: i32, %block: !llvm.ptr) -> i1 attributes { llvm.linkage = #internal } {
  %queue_sel = arith.constant 12 : i32
  %queue_num_max = arith.constant 13 : i32
  %queue_num = arith.constant 14 : i32
  %queue_align = arith.constant 15 : i32
  %queue_pfn = arith.constant 16 : i32
  %room = arith.constant 16 : i32
  %page = arith.constant 4096 : i32
  %page_bits = arith.constant 12 : i64
  %none = arith.constant 0 : i32
  func.call @register_set(%transport, %queue_sel, %which) : (i64, i32, i32) -> ()
  %in_use = func.call @register(%transport, %queue_pfn) : (i64, i32) -> i32
  %most = func.call @register(%transport, %queue_num_max) : (i64, i32) -> i32
  %free = arith.cmpi eq, %in_use, %none : i32
  %fits = arith.cmpi uge, %most, %room : i32
  %ours = arith.andi %free, %fits : i1
  scf.if %ours {
    %address = llvm.ptrtoint %block : !llvm.ptr to i64
    %frame64 = arith.shrui %address, %page_bits : i64
    %frame = arith.trunci %frame64 : i64 to i32
    func.call @register_set(%transport, %queue_num, %room) : (i64, i32, i32) -> ()
    func.call @register_set(%transport, %queue_align, %page) : (i64, i32, i32) -> ()
    func.call @register_set(%transport, %queue_pfn, %frame) : (i64, i32, i32) -> ()
  }
  return %ours : i1
}

// the device reset and taken (Status 0x70: ACKNOWLEDGE, DRIVER, then DRIVER_OK or FAILED); true when it is driven
func.func private @start(%transport: i64) -> i1 attributes { llvm.linkage = #internal } {
  %guest_features = arith.constant 8 : i32
  %guest_features_sel = arith.constant 9 : i32
  %guest_page_size = arith.constant 10 : i32
  %queue_notify = arith.constant 20 : i32
  %status = arith.constant 28 : i32
  %none = arith.constant 0 : i32
  %acknowledge = arith.constant 1 : i32
  %driver = arith.constant 3 : i32
  %driver_ok = arith.constant 7 : i32
  %failed = arith.constant 131 : i32
  %page = arith.constant 4096 : i32
  %receive = arith.constant 0 : i32
  %transmit = arith.constant 1 : i32
  %receive_queue = llvm.mlir.addressof @receive_queue : !llvm.ptr
  %transmit_queue = llvm.mlir.addressof @transmit_queue : !llvm.ptr
  func.call @register_set(%transport, %status, %none) : (i64, i32, i32) -> ()
  func.call @register_set(%transport, %status, %acknowledge) : (i64, i32, i32) -> ()
  func.call @register_set(%transport, %status, %driver) : (i64, i32, i32) -> ()
  func.call @register_set(%transport, %guest_features_sel, %none) : (i64, i32, i32) -> ()
  func.call @register_set(%transport, %guest_features, %none) : (i64, i32, i32) -> ()
  func.call @register_set(%transport, %guest_page_size, %page) : (i64, i32, i32) -> ()
  %receives = func.call @queue(%transport, %receive, %receive_queue) : (i64, i32, !llvm.ptr) -> i1
  %transmits = func.call @queue(%transport, %transmit, %transmit_queue) : (i64, i32, !llvm.ptr) -> i1
  %driven = arith.andi %receives, %transmits : i1
  scf.if %driven {
    %one = arith.constant 1 : i32
    %sixteen = arith.constant 16 : i32
    %buffer_room = arith.constant 256 : i32
    %byte_room = arith.constant 1 : i32
    %writable = arith.constant 2 : i16
    %no_interrupt = arith.constant 1 : i16
    %all = arith.constant 16 : i16
    %bytes = llvm.mlir.addressof @receive_bytes : !llvm.ptr
    scf.for %i = %none to %sixteen step %one : i32 {
      %buffer = llvm.getelementptr %bytes[0, %i] : (!llvm.ptr, i32) -> !llvm.ptr, !llvm.array<16 x array<256 x i8>>
      %address = llvm.ptrtoint %buffer : !llvm.ptr to i64
      %address_at = llvm.getelementptr %receive_queue[0, 0, %i, 0] : (!llvm.ptr, i32) -> !llvm.ptr, !queue
      %length_at = llvm.getelementptr %receive_queue[0, 0, %i, 1] : (!llvm.ptr, i32) -> !llvm.ptr, !queue
      %flags_at = llvm.getelementptr %receive_queue[0, 0, %i, 2] : (!llvm.ptr, i32) -> !llvm.ptr, !queue
      %place = llvm.getelementptr %receive_queue[0, 3, %i] : (!llvm.ptr, i32) -> !llvm.ptr, !queue
      %n = arith.trunci %i : i32 to i16
      llvm.store volatile %address, %address_at : i64, !llvm.ptr
      llvm.store volatile %buffer_room, %length_at : i32, !llvm.ptr
      llvm.store volatile %writable, %flags_at : i16, !llvm.ptr
      llvm.store volatile %n, %place : i16, !llvm.ptr
    }
    %offered = llvm.getelementptr %receive_queue[0, 2] : (!llvm.ptr) -> !llvm.ptr, !queue
    llvm.store volatile %all, %offered atomic release {alignment = 2 : i64} : i16, !llvm.ptr
    %byte = llvm.mlir.addressof @transmit_byte : !llvm.ptr
    %byte_address = llvm.ptrtoint %byte : !llvm.ptr to i64
    %byte_length = llvm.getelementptr %transmit_queue[0, 0, 0, 1] : (!llvm.ptr) -> !llvm.ptr, !queue
    %quiet = llvm.getelementptr %transmit_queue[0, 1] : (!llvm.ptr) -> !llvm.ptr, !queue
    llvm.store volatile %byte_address, %transmit_queue : i64, !llvm.ptr
    llvm.store volatile %byte_room, %byte_length : i32, !llvm.ptr
    llvm.store volatile %no_interrupt, %quiet : i16, !llvm.ptr
    func.call @register_set(%transport, %status, %driver_ok) : (i64, i32, i32) -> ()
    func.call @register_set(%transport, %queue_notify, %receive) : (i64, i32, i32) -> ()
  } else {
    func.call @register_set(%transport, %status, %failed) : (i64, i32, i32) -> ()
  }
  return %driven : i1
}

// a legacy transport with a console behind it
func.func private @legacy_console(%transport: i64) -> i1 attributes { llvm.linkage = #internal } {
  %magic_value = arith.constant 0 : i32
  %version = arith.constant 1 : i32
  %device_id = arith.constant 2 : i32
  %virt = arith.constant 1953655158 : i32
  %legacy = arith.constant 1 : i32
  %console = arith.constant 3 : i32
  %magic = func.call @register(%transport, %magic_value) : (i64, i32) -> i32
  %is_virtio = arith.cmpi eq, %magic, %virt : i32
  %found = scf.if %is_virtio -> (i1) {
    %read = func.call @register(%transport, %version) : (i64, i32) -> i32
    %device = func.call @register(%transport, %device_id) : (i64, i32) -> i32
    %is_legacy = arith.cmpi eq, %read, %legacy : i32
    %is_console = arith.cmpi eq, %device, %console : i32
    %both = arith.andi %is_legacy, %is_console : i1
    scf.yield %both : i1
  } else {
    scf.yield %is_virtio : i1
  }
  return %found : i1
}

// the first such transport taken, and its interrupt let through
func.func private @probe() attributes { llvm.linkage = #internal } {
  %one = arith.constant 1 : i32
  %slot0 = arith.constant 0 : i32
  %nowhere = arith.constant 0 : i64
  %slot, %at = scf.while (%slot = %slot0) : (i32) -> (i32, i64) {
    %here = func.call @virtio_mmio(%slot) : (i32) -> i64
    %present = arith.cmpi ne, %here, %nowhere : i64
    %other = scf.if %present -> (i1) {
      %console = func.call @legacy_console(%here) : (i64) -> i1
      %true = arith.constant true
      %not = arith.xori %console, %true : i1
      scf.yield %not : i1
    } else {
      scf.yield %present : i1
    }
    scf.condition(%other) %slot, %here : i32, i64
  } do {
  ^bb0(%slot: i32, %here: i64):
    %next = arith.addi %slot, %one : i32
    scf.yield %next : i32
  }
  %found = arith.cmpi ne, %at, %nowhere : i64
  scf.if %found {
    %driven = func.call @start(%at) : (i64) -> i1
    scf.if %driven {
      %transport = llvm.mlir.addressof @transport : !llvm.ptr
      llvm.store %at, %transport : i64, !llvm.ptr
      func.call @virtio_listen(%slot) : (i32) -> ()
    }
  }
  return
}

func.func @console_present() -> i1 {
  %unprobed = arith.constant 0 : i32
  %nowhere = arith.constant 0 : i64
  %probed = llvm.mlir.addressof @probed : !llvm.ptr
  %transport = llvm.mlir.addressof @transport : !llvm.ptr
  %was = llvm.load %probed : !llvm.ptr -> i32
  %first = arith.cmpi eq, %was, %unprobed : i32
  scf.if %first {
    %one = arith.constant 1 : i32
    llvm.store %one, %probed : i32, !llvm.ptr
    func.call @probe() : () -> ()
  }
  %at = llvm.load %transport : !llvm.ptr -> i64
  %present = arith.cmpi ne, %at, %nowhere : i64
  return %present : i1
}

func.func @console_ready() -> i1 {
  %queue = llvm.mlir.addressof @receive_queue : !llvm.ptr
  %taken_at = llvm.mlir.addressof @taken : !llvm.ptr
  %used_at = llvm.getelementptr %queue[0, 6] : (!llvm.ptr) -> !llvm.ptr, !queue
  %used = llvm.load volatile %used_at atomic acquire {alignment = 2 : i64} : !llvm.ptr -> i16
  %taken = llvm.load %taken_at : !llvm.ptr -> i16
  %ready = arith.cmpi ne, %used, %taken : i16
  return %ready : i1
}

// the buffer of the used entry that has been read goes back to the device, which is told, since it may be waiting for
// one.  As many are offered as were at the start and have been taken since: 16 more than taken
func.func private @give_back(%buffer: i32) attributes { llvm.linkage = #internal } {
  %one = arith.constant 1 : i16
  %all = arith.constant 16 : i16
  %wrap = arith.constant 15 : i16
  %none = arith.constant 0 : i32
  %receive = arith.constant 0 : i32
  %queue_notify = arith.constant 20 : i32
  %queue = llvm.mlir.addressof @receive_queue : !llvm.ptr
  %transport = llvm.mlir.addressof @transport : !llvm.ptr
  %taken_at = llvm.mlir.addressof @taken : !llvm.ptr
  %at = llvm.mlir.addressof @at : !llvm.ptr
  %taken = llvm.load %taken_at : !llvm.ptr -> i16
  %place16 = arith.andi %taken, %wrap : i16
  %place32 = arith.extui %place16 : i16 to i32
  %place = llvm.getelementptr %queue[0, 3, %place32] : (!llvm.ptr, i32) -> !llvm.ptr, !queue
  %offered_at = llvm.getelementptr %queue[0, 2] : (!llvm.ptr) -> !llvm.ptr, !queue
  %buffer16 = arith.trunci %buffer : i32 to i16
  %more = arith.addi %taken, %one : i16
  %offered = arith.addi %more, %all : i16
  llvm.store volatile %buffer16, %place : i16, !llvm.ptr
  llvm.store volatile %offered, %offered_at atomic release {alignment = 2 : i64} : i16, !llvm.ptr
  llvm.store %more, %taken_at : i16, !llvm.ptr
  llvm.store %none, %at : i32, !llvm.ptr
  %device = llvm.load %transport : !llvm.ptr -> i64
  func.call @register_set(%device, %queue_notify, %receive) : (i64, i32, i32) -> ()
  return
}

// the next used entry's next byte.  One that the device used for nothing is given back, and the next is looked at
func.func @console_poll() -> i32 {
  %nothing = arith.constant -1 : i32
  %one = arith.constant 1 : i32
  %wrap = arith.constant 15 : i16
  %wrap32 = arith.constant 15 : i32
  %buffer_room = arith.constant 256 : i32
  %queue = llvm.mlir.addressof @receive_queue : !llvm.ptr
  %bytes = llvm.mlir.addressof @receive_bytes : !llvm.ptr
  %taken_at = llvm.mlir.addressof @taken : !llvm.ptr
  %at_at = llvm.mlir.addressof @at : !llvm.ptr
  %got = scf.while : () -> i32 {
    %ready = func.call @console_ready() : () -> i1
    %byte, %empty = scf.if %ready -> (i32, i1) {
      %taken = llvm.load %taken_at : !llvm.ptr -> i16
      %place16 = arith.andi %taken, %wrap : i16
      %place = arith.extui %place16 : i16 to i32
      %descriptor_at = llvm.getelementptr %queue[0, 7, %place, 0] : (!llvm.ptr, i32) -> !llvm.ptr, !queue
      %length_at = llvm.getelementptr %queue[0, 7, %place, 1] : (!llvm.ptr, i32) -> !llvm.ptr, !queue
      %descriptor = llvm.load volatile %descriptor_at : !llvm.ptr -> i32
      %written = llvm.load volatile %length_at : !llvm.ptr -> i32
      %buffer = arith.andi %descriptor, %wrap32 : i32
      %length = arith.minui %written, %buffer_room : i32
      %at = llvm.load %at_at : !llvm.ptr -> i32
      %inside = arith.cmpi ult, %at, %length : i32
      %b = scf.if %inside -> (i32) {
        %cell = llvm.getelementptr %bytes[0, %buffer, %at] : (!llvm.ptr, i32, i32) -> !llvm.ptr, !llvm.array<16 x array<256 x i8>>
        %b8 = llvm.load volatile %cell : !llvm.ptr -> i8
        %b32 = arith.extui %b8 : i8 to i32
        scf.yield %b32 : i32
      } else {
        scf.yield %nothing : i32
      }
      %next = arith.addi %at, %one : i32
      %more = arith.cmpi ult, %next, %length : i32
      scf.if %more {
        llvm.store %next, %at_at : i32, !llvm.ptr
      } else {
        func.call @give_back(%buffer) : (i32) -> ()
      }
      %true = arith.constant true
      %none = arith.xori %inside, %true : i1
      scf.yield %b, %none : i32, i1
    } else {
      scf.yield %nothing, %ready : i32, i1
    }
    scf.condition(%empty) %byte : i32
  } do {
  ^bb0(%byte: i32):
    scf.yield
  }
  return %got : i32
}

func.func @console_put(%byte: i32) {
  %one = arith.constant 1 : i16
  %wrap = arith.constant 15 : i16
  %first = arith.constant 0 : i16
  %transmit = arith.constant 1 : i32
  %queue_notify = arith.constant 20 : i32
  %queue = llvm.mlir.addressof @transmit_queue : !llvm.ptr
  %transport = llvm.mlir.addressof @transport : !llvm.ptr
  %cell = llvm.mlir.addressof @transmit_byte : !llvm.ptr
  %sent_at = llvm.mlir.addressof @sent : !llvm.ptr
  %b8 = arith.trunci %byte : i32 to i8
  llvm.store volatile %b8, %cell : i8, !llvm.ptr
  %sent = llvm.load %sent_at : !llvm.ptr -> i16
  %place16 = arith.andi %sent, %wrap : i16
  %place32 = arith.extui %place16 : i16 to i32
  %place = llvm.getelementptr %queue[0, 3, %place32] : (!llvm.ptr, i32) -> !llvm.ptr, !queue
  %offered_at = llvm.getelementptr %queue[0, 2] : (!llvm.ptr) -> !llvm.ptr, !queue
  %used_at = llvm.getelementptr %queue[0, 6] : (!llvm.ptr) -> !llvm.ptr, !queue
  %more = arith.addi %sent, %one : i16
  llvm.store volatile %first, %place : i16, !llvm.ptr
  llvm.store volatile %more, %offered_at atomic release {alignment = 2 : i64} : i16, !llvm.ptr
  llvm.store %more, %sent_at : i16, !llvm.ptr
  %device = llvm.load %transport : !llvm.ptr -> i64
  func.call @register_set(%device, %queue_notify, %transmit) : (i64, i32, i32) -> ()
  scf.while : () -> () {
    %used = llvm.load volatile %used_at atomic acquire {alignment = 2 : i64} : !llvm.ptr -> i16
    %pending = arith.cmpi ne, %used, %more : i16
    scf.condition(%pending)
  } do {
    scf.yield
  }
  return
}

// A network device for the kernel's module, on no host: a virtio network device behind a legacy virtio-mmio transport
// (Version 1), polled.  This file is what is the same on every machine that has such transports; where a machine's are
// is that machine's to say (<machine>/machine.mlir, virtio_mmio).  The module's edge is five functions:
//
//   nic_mac     byte i (0..5) of the device's MAC, read from its configuration space
//   nic_poll    the length of the next received frame, 0 when there is none.  That frame stays current until the next
//               poll, which hands its buffer back to the device
//   nic_byte    byte i of the current received frame, 0 past its end
//   nic_put     one more byte of the frame being sent; a byte past the buffer's room is not kept
//   nic_commit  the frame put so far goes to the device and a new one starts.  It returns when the device has taken
//               the frame, so the one transmit buffer is free again
//
// The first call of nic_mac, nic_poll or nic_commit looks for the device: the first transport whose MagicValue is
// 0x74726976 ("virt"), Version 1 and DeviceID 1 (network).  It is then reset and taken as the specification's legacy
// sequence says (virtio 1.2: 3.1.1, 4.2.4, 5.1.5): Status ACKNOWLEDGE, DRIVER; HostFeatures read, and GuestFeatures MAC
// (bit 5) and ANY_LAYOUT (bit 27) and no other when the device offers both, so the header before every frame is ten
// bytes (no MRG_RXBUF) and a frame and its header may share one descriptor; GuestPageSize 4096; the two queues, receive
// 0 and transmit 1; Status DRIVER_OK.  With no such device, or one that does not offer both features (without
// ANY_LAYOUT a header takes a descriptor of its own, 5.1.6.6), or one whose queues have no room for 256, nic_poll and
// nic_mac answer 0 and nic_commit lets the frame go.
//
// The registers, at their offsets from the transport, each read and written as a volatile i32:
//   0x000 MagicValue   0x004 Version     0x008 DeviceID   0x010 HostFeatures     0x014 HostFeaturesSel
//   0x020 GuestFeatures                  0x024 GuestFeaturesSel                  0x028 GuestPageSize  0x030 QueueSel
//   0x034 QueueNumMax  0x038 QueueNum    0x03c QueueAlign 0x040 QueuePFN         0x050 QueueNotify    0x070 Status
// and the configuration space from 0x100, whose first six bytes are the MAC, read as bytes.
//
// A queue of 256 is one block of three pages, zero when it is told to the device (QueuePFN is its first page):
//   the descriptor table at 0      256 of { i64 address, i32 length, i16 flags, i16 next }
//   the available ring at 4096     { i16 flags, i16 index, i16 ring[256] }: what this driver offers
//   the used ring at 8192          { i16 flags, i16 index, { i32 descriptor, i32 length } ring[256] }: the device's
// in the machine's own byte order.  An index counts entries since the start and wraps at 16 bits; an entry's place in
// its ring is the index modulo 256.  What the device writes is read as volatile, and what it reads is written so.  The
// device runs beside the machine's processor, and an index is the memory barrier between them: an available index is
// written as a release, so what it counts is seen before it is (2.7.13.3.1), and the used index is read as an acquire,
// so the entry it counts is read after it.
//
// Receive: every descriptor holds its own buffer of 2048 bytes, writable by the device (flags 2), and all 256 are
// offered at the start.  A frame arrives as one used entry: the descriptor, and the bytes written, header included,
// taken as no more than the buffer holds.  An entry of the header's ten bytes or fewer is no frame: its buffer is
// offered again and the next entry is looked at.
// Transmit: one buffer, descriptor 0, the ten zero bytes of the header and the frame behind them.
//
// Both queues are polled, on the module's own turns: each asks the device for no interrupt (available flags 1), no
// function here waits for one, and a machine leaves its transports' interrupts disabled.
//
// Only the edge's functions are this object's to give: every other is internal to it, so the module beside it in the
// link is free to use the same names.

#internal = #llvm.linkage<internal>

memref.global "private" @receive_queue : memref<12288xi8> = dense<0> {alignment = 4096}
memref.global "private" @transmit_queue : memref<12288xi8> = dense<0> {alignment = 4096}
memref.global "private" @receive_frames : memref<524288xi8> = uninitialized {alignment = 4096}
memref.global "private" @transmit_frame : memref<2048xi8> = dense<0> {alignment = 4096}
// the transport looked for, and where the device is (0: none)
memref.global "private" @probed : memref<1xi32> = dense<[0]>
memref.global "private" @transport : memref<1xi64> = dense<[0]>
// receive: buffers offered and used entries taken since the start, the current frame's descriptor plus 1 (0: none), and
// its length
memref.global "private" @offered : memref<1xi32> = dense<[0]>
memref.global "private" @taken : memref<1xi32> = dense<[0]>
memref.global "private" @held : memref<1xi32> = dense<[0]>
memref.global "private" @length : memref<1xi32> = dense<[0]>
// transmit: frames handed over since the start, and the bytes put of the one being built
memref.global "private" @sent : memref<1xi32> = dense<[0]>
memref.global "private" @put : memref<1xi32> = dense<[0]>

// the machine's: the address of its virtio-mmio transport number slot, 0 past the last
func.func private @virtio_mmio(i32) -> i64

func.func private @load8(%at: i64) -> i32 attributes { llvm.linkage = #internal } {
  %cell = llvm.inttoptr %at : i64 to !llvm.ptr
  %byte = llvm.load volatile %cell : !llvm.ptr -> i8
  %v = arith.extui %byte : i8 to i32
  return %v : i32
}

func.func private @load16(%at: i64) -> i32 attributes { llvm.linkage = #internal } {
  %cell = llvm.inttoptr %at : i64 to !llvm.ptr
  %half = llvm.load volatile %cell : !llvm.ptr -> i16
  %v = arith.extui %half : i16 to i32
  return %v : i32
}

func.func private @load32(%at: i64) -> i32 attributes { llvm.linkage = #internal } {
  %cell = llvm.inttoptr %at : i64 to !llvm.ptr
  %v = llvm.load volatile %cell : !llvm.ptr -> i32
  return %v : i32
}

func.func private @store8(%at: i64, %v: i32) attributes { llvm.linkage = #internal } {
  %cell = llvm.inttoptr %at : i64 to !llvm.ptr
  %byte = arith.trunci %v : i32 to i8
  llvm.store volatile %byte, %cell : i8, !llvm.ptr
  return
}

func.func private @store16(%at: i64, %v: i32) attributes { llvm.linkage = #internal } {
  %cell = llvm.inttoptr %at : i64 to !llvm.ptr
  %half = arith.trunci %v : i32 to i16
  llvm.store volatile %half, %cell : i16, !llvm.ptr
  return
}

func.func private @store32(%at: i64, %v: i32) attributes { llvm.linkage = #internal } {
  %cell = llvm.inttoptr %at : i64 to !llvm.ptr
  llvm.store volatile %v, %cell : i32, !llvm.ptr
  return
}

func.func private @store64(%at: i64, %v: i64) attributes { llvm.linkage = #internal } {
  %cell = llvm.inttoptr %at : i64 to !llvm.ptr
  llvm.store volatile %v, %cell : i64, !llvm.ptr
  return
}

// a register of the transport
func.func private @register(%transport: i64, %offset: i64) -> i32 attributes { llvm.linkage = #internal } {
  %at = arith.addi %transport, %offset : i64
  %v = func.call @load32(%at) : (i64) -> i32
  return %v : i32
}

func.func private @register_set(%transport: i64, %offset: i64, %v: i32) attributes { llvm.linkage = #internal } {
  %at = arith.addi %transport, %offset : i64
  func.call @store32(%at, %v) : (i64, i32) -> ()
  return
}

// a ring's index, which the device and this driver count by.  The device's is read as an acquire: what is read after
// it is no older than it.  This driver's is written as a release: what was written before it is seen before it
func.func private @acquire16(%at: i64) -> i32 attributes { llvm.linkage = #internal } {
  %cell = llvm.inttoptr %at : i64 to !llvm.ptr
  %half = llvm.load volatile %cell atomic acquire {alignment = 2 : i64} : !llvm.ptr -> i16
  %v = arith.extui %half : i16 to i32
  return %v : i32
}

func.func private @release16(%at: i64, %v: i32) attributes { llvm.linkage = #internal } {
  %cell = llvm.inttoptr %at : i64 to !llvm.ptr
  %half = arith.trunci %v : i32 to i16
  llvm.store volatile %half, %cell atomic release {alignment = 2 : i64} : i16, !llvm.ptr
  return
}

// where the static memory is: a queue's block, the receive buffers, the transmit buffer
func.func private @receive_queue_at() -> i64 attributes { llvm.linkage = #internal } {
  %block = memref.get_global @receive_queue : memref<12288xi8>
  %address = memref.extract_aligned_pointer_as_index %block : memref<12288xi8> -> index
  %at = arith.index_cast %address : index to i64
  return %at : i64
}

func.func private @transmit_queue_at() -> i64 attributes { llvm.linkage = #internal } {
  %block = memref.get_global @transmit_queue : memref<12288xi8>
  %address = memref.extract_aligned_pointer_as_index %block : memref<12288xi8> -> index
  %at = arith.index_cast %address : index to i64
  return %at : i64
}

func.func private @receive_frames_at() -> i64 attributes { llvm.linkage = #internal } {
  %frames = memref.get_global @receive_frames : memref<524288xi8>
  %address = memref.extract_aligned_pointer_as_index %frames : memref<524288xi8> -> index
  %at = arith.index_cast %address : index to i64
  return %at : i64
}

func.func private @transmit_frame_at() -> i64 attributes { llvm.linkage = #internal } {
  %frame = memref.get_global @transmit_frame : memref<2048xi8>
  %address = memref.extract_aligned_pointer_as_index %frame : memref<2048xi8> -> index
  %at = arith.index_cast %address : index to i64
  return %at : i64
}

// a legacy transport with a network device behind it
func.func private @legacy_net(%transport: i64) -> i1 attributes { llvm.linkage = #internal } {
  %magic_value = arith.constant 0 : i64
  %version = arith.constant 4 : i64
  %device_id = arith.constant 8 : i64
  %virt = arith.constant 1953655158 : i32
  %legacy = arith.constant 1 : i32
  %network = arith.constant 1 : i32
  %magic = func.call @register(%transport, %magic_value) : (i64, i64) -> i32
  %is_virtio = arith.cmpi eq, %magic, %virt : i32
  %found = scf.if %is_virtio -> (i1) {
    %read = func.call @register(%transport, %version) : (i64, i64) -> i32
    %device = func.call @register(%transport, %device_id) : (i64, i64) -> i32
    %is_legacy = arith.cmpi eq, %read, %legacy : i32
    %is_network = arith.cmpi eq, %device, %network : i32
    %both = arith.andi %is_legacy, %is_network : i1
    scf.yield %both : i1
  } else {
    %no = arith.constant false
    scf.yield %no : i1
  }
  return %found : i1
}

// one queue told to the device: selected, its size and alignment, and the page its block starts at.  False, and nothing
// told, when the device has the queue in use or has no room in it for 256
func.func private @queue(%transport: i64, %which: i32, %block: i64) -> i1 attributes { llvm.linkage = #internal } {
  %queue_sel = arith.constant 48 : i64
  %queue_num_max = arith.constant 52 : i64
  %queue_num = arith.constant 56 : i64
  %queue_align = arith.constant 60 : i64
  %queue_pfn = arith.constant 64 : i64
  %room = arith.constant 256 : i32
  %page = arith.constant 4096 : i32
  %page_bits = arith.constant 12 : i64
  %none = arith.constant 0 : i32
  func.call @register_set(%transport, %queue_sel, %which) : (i64, i64, i32) -> ()
  %in_use = func.call @register(%transport, %queue_pfn) : (i64, i64) -> i32
  %most = func.call @register(%transport, %queue_num_max) : (i64, i64) -> i32
  %free = arith.cmpi eq, %in_use, %none : i32
  %fits = arith.cmpi uge, %most, %room : i32
  %ours = arith.andi %free, %fits : i1
  scf.if %ours {
    %frame64 = arith.shrui %block, %page_bits : i64
    %frame = arith.trunci %frame64 : i64 to i32
    func.call @register_set(%transport, %queue_num, %room) : (i64, i64, i32) -> ()
    func.call @register_set(%transport, %queue_align, %page) : (i64, i64, i32) -> ()
    func.call @register_set(%transport, %queue_pfn, %frame) : (i64, i64, i32) -> ()
  }
  return %ours : i1
}

// the device reset and taken; true when it is driven.  The features it offers are read (their low word: both selectors
// 0), and the two this driver frames by are accepted when both are there; nothing is accepted, and no queue told, when
// one is not.  Every receive descriptor is given its buffer and offered; the transmit queue's descriptor 0 is given the
// transmit buffer; neither queue asks for an interrupt
func.func private @start(%transport: i64) -> i1 attributes { llvm.linkage = #internal } {
  %status = arith.constant 112 : i64
  %host_features = arith.constant 16 : i64
  %host_features_sel = arith.constant 20 : i64
  %guest_features = arith.constant 32 : i64
  %guest_features_sel = arith.constant 36 : i64
  %guest_page_size = arith.constant 40 : i64
  %reset = arith.constant 0 : i32
  %acknowledge = arith.constant 1 : i32
  %driver = arith.constant 3 : i32
  %driver_ok = arith.constant 7 : i32
  %failed = arith.constant 131 : i32
  %low_word = arith.constant 0 : i32
  %mac_any_layout = arith.constant 134217760 : i32
  %page = arith.constant 4096 : i32
  %receive = arith.constant 0 : i32
  %transmit = arith.constant 1 : i32
  %receive_queue = func.call @receive_queue_at() : () -> i64
  %transmit_queue = func.call @transmit_queue_at() : () -> i64
  func.call @register_set(%transport, %status, %reset) : (i64, i64, i32) -> ()
  func.call @register_set(%transport, %status, %acknowledge) : (i64, i64, i32) -> ()
  func.call @register_set(%transport, %status, %driver) : (i64, i64, i32) -> ()
  func.call @register_set(%transport, %host_features_sel, %low_word) : (i64, i64, i32) -> ()
  %features = func.call @register(%transport, %host_features) : (i64, i64) -> i32
  %framing = arith.andi %features, %mac_any_layout : i32
  %suits = arith.cmpi eq, %framing, %mac_any_layout : i32
  %driven = scf.if %suits -> (i1) {
    func.call @register_set(%transport, %guest_features_sel, %low_word) : (i64, i64, i32) -> ()
    func.call @register_set(%transport, %guest_features, %mac_any_layout) : (i64, i64, i32) -> ()
    func.call @register_set(%transport, %guest_page_size, %page) : (i64, i64, i32) -> ()
    %has_receive = func.call @queue(%transport, %receive, %receive_queue) : (i64, i32, i64) -> i1
    %has_transmit = func.call @queue(%transport, %transmit, %transmit_queue) : (i64, i32, i64) -> i1
    %has_both = arith.andi %has_receive, %has_transmit : i1
    scf.yield %has_both : i1
  } else {
    %no = arith.constant false
    scf.yield %no : i1
  }
  scf.if %driven {
    %c0 = arith.constant 0 : index
    %c1 = arith.constant 1 : index
    %c256 = arith.constant 256 : index
    %frames = func.call @receive_frames_at() : () -> i64
    %frame = func.call @transmit_frame_at() : () -> i64
    %available = arith.constant 4096 : i64
    %ring = arith.constant 4100 : i64
    %index_at = arith.constant 4098 : i64
    %descriptor_bytes = arith.constant 16 : i64
    %length_at = arith.constant 8 : i64
    %flags_at = arith.constant 12 : i64
    %buffer_bytes = arith.constant 2048 : i64
    %buffer_room = arith.constant 2048 : i32
    %writable = arith.constant 2 : i32
    %no_interrupt = arith.constant 1 : i32
    %all = arith.constant 256 : i32
    %two = arith.constant 2 : i64
    %ring_at = arith.addi %receive_queue, %ring : i64
    scf.for %i = %c0 to %c256 step %c1 {
      %n = arith.index_cast %i : index to i64
      %n32 = arith.trunci %n : i64 to i32
      %descriptor_offset = arith.muli %n, %descriptor_bytes : i64
      %descriptor = arith.addi %receive_queue, %descriptor_offset : i64
      %buffer_offset = arith.muli %n, %buffer_bytes : i64
      %buffer = arith.addi %frames, %buffer_offset : i64
      %descriptor_length = arith.addi %descriptor, %length_at : i64
      %descriptor_flags = arith.addi %descriptor, %flags_at : i64
      %place_offset = arith.muli %n, %two : i64
      %place = arith.addi %ring_at, %place_offset : i64
      func.call @store64(%descriptor, %buffer) : (i64, i64) -> ()
      func.call @store32(%descriptor_length, %buffer_room) : (i64, i32) -> ()
      func.call @store16(%descriptor_flags, %writable) : (i64, i32) -> ()
      func.call @store16(%place, %n32) : (i64, i32) -> ()
    }
    %receive_index = arith.addi %receive_queue, %index_at : i64
    %receive_flags = arith.addi %receive_queue, %available : i64
    %transmit_flags = arith.addi %transmit_queue, %available : i64
    func.call @store16(%receive_flags, %no_interrupt) : (i64, i32) -> ()
    func.call @release16(%receive_index, %all) : (i64, i32) -> ()
    func.call @store64(%transmit_queue, %frame) : (i64, i64) -> ()
    func.call @store16(%transmit_flags, %no_interrupt) : (i64, i32) -> ()
    %offered = memref.get_global @offered : memref<1xi32>
    memref.store %all, %offered[%c0] : memref<1xi32>
    func.call @register_set(%transport, %status, %driver_ok) : (i64, i64, i32) -> ()
  } else {
    func.call @register_set(%transport, %status, %failed) : (i64, i64, i32) -> ()
  }
  return %driven : i1
}

// the device's transport, 0 when the machine has none.  The first call looks for it and takes it
func.func private @nic() -> i64 attributes { llvm.linkage = #internal } {
  %c0 = arith.constant 0 : index
  %probed = memref.get_global @probed : memref<1xi32>
  %transport = memref.get_global @transport : memref<1xi64>
  %unprobed = arith.constant 0 : i32
  %was = memref.load %probed[%c0] : memref<1xi32>
  %first = arith.cmpi eq, %was, %unprobed : i32
  scf.if %first {
    %one = arith.constant 1 : i32
    %slot0 = arith.constant 0 : i32
    %nowhere = arith.constant 0 : i64
    memref.store %one, %probed[%c0] : memref<1xi32>
    %last, %at = scf.while (%slot = %slot0) : (i32) -> (i32, i64) {
      %here = func.call @virtio_mmio(%slot) : (i32) -> i64
      %present = arith.cmpi ne, %here, %nowhere : i64
      %other = scf.if %present -> (i1) {
        %net = func.call @legacy_net(%here) : (i64) -> i1
        %true = arith.constant true
        %not = arith.xori %net, %true : i1
        scf.yield %not : i1
      } else {
        %stop = arith.constant false
        scf.yield %stop : i1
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
        memref.store %at, %transport[%c0] : memref<1xi64>
      }
    }
  }
  %is = memref.load %transport[%c0] : memref<1xi64>
  return %is : i64
}

func.func @nic_mac(%i: i32) -> i32 {
  %config = arith.constant 256 : i64
  %nowhere = arith.constant 0 : i64
  %six = arith.constant 6 : i32
  %transport = func.call @nic() : () -> i64
  %present = arith.cmpi ne, %transport, %nowhere : i64
  %inside = arith.cmpi ult, %i, %six : i32
  %has = arith.andi %present, %inside : i1
  %byte = scf.if %has -> (i32) {
    %n = arith.extui %i : i32 to i64
    %mac = arith.addi %transport, %config : i64
    %at = arith.addi %mac, %n : i64
    %v = func.call @load8(%at) : (i64) -> i32
    scf.yield %v : i32
  } else {
    %none = arith.constant 0 : i32
    scf.yield %none : i32
  }
  return %byte : i32
}

func.func @nic_poll() -> i32 {
  %c0 = arith.constant 0 : index
  %nowhere = arith.constant 0 : i64
  %none = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %wrap = arith.constant 255 : i32
  %index_bits = arith.constant 65535 : i32
  %held = memref.get_global @held : memref<1xi32>
  %length = memref.get_global @length : memref<1xi32>
  %offered = memref.get_global @offered : memref<1xi32>
  %taken = memref.get_global @taken : memref<1xi32>
  %transport = func.call @nic() : () -> i64
  %present = arith.cmpi ne, %transport, %nowhere : i64
  %frame = scf.if %present -> (i32) {
    %queue = func.call @receive_queue_at() : () -> i64
    %two = arith.constant 2 : i64
    %eight = arith.constant 8 : i64
    %four = arith.constant 4 : i64
    %available_ring = arith.constant 4100 : i64
    %available_index = arith.constant 4098 : i64
    %used_index = arith.constant 8194 : i64
    %used_ring = arith.constant 8196 : i64
    // one used entry a pass, until one holds a frame or the device has no more
    %bytes = scf.while : () -> (i32) {
      // the frame that was current, or the entry that held none: its descriptor offered again, and the device told
      %holding = memref.load %held[%c0] : memref<1xi32>
      %is_holding = arith.cmpi ne, %holding, %none : i32
      scf.if %is_holding {
        %queue_notify = arith.constant 80 : i64
        %receive = arith.constant 0 : i32
        %descriptor = arith.subi %holding, %one : i32
        %count = memref.load %offered[%c0] : memref<1xi32>
        %place = arith.andi %count, %wrap : i32
        %place64 = arith.extui %place : i32 to i64
        %place_offset = arith.muli %place64, %two : i64
        %ring_at = arith.addi %queue, %available_ring : i64
        %place_at = arith.addi %ring_at, %place_offset : i64
        %index_at = arith.addi %queue, %available_index : i64
        %more = arith.addi %count, %one : i32
        func.call @store16(%place_at, %descriptor) : (i64, i32) -> ()
        func.call @release16(%index_at, %more) : (i64, i32) -> ()
        memref.store %more, %offered[%c0] : memref<1xi32>
        memref.store %none, %held[%c0] : memref<1xi32>
        func.call @register_set(%transport, %queue_notify, %receive) : (i64, i64, i32) -> ()
      }
      // the next used entry, when the device's index has passed ours
      %count = memref.load %taken[%c0] : memref<1xi32>
      %ours = arith.andi %count, %index_bits : i32
      %theirs_at = arith.addi %queue, %used_index : i64
      %theirs = func.call @acquire16(%theirs_at) : (i64) -> i32
      %arrived = arith.cmpi ne, %theirs, %ours : i32
      %n, %empty = scf.if %arrived -> (i32, i1) {
        %header = arith.constant 10 : i32
        %buffer_room = arith.constant 2048 : i32
        %place = arith.andi %count, %wrap : i32
        %place64 = arith.extui %place : i32 to i64
        %place_offset = arith.muli %place64, %eight : i64
        %ring_at = arith.addi %queue, %used_ring : i64
        %entry = arith.addi %ring_at, %place_offset : i64
        %entry_length = arith.addi %entry, %four : i64
        %read = func.call @load32(%entry) : (i64) -> i32
        %written = func.call @load32(%entry_length) : (i64) -> i32
        %descriptor = arith.andi %read, %wrap : i32
        %keep = arith.addi %descriptor, %one : i32
        %more = arith.addi %count, %one : i32
        %inside = arith.minui %written, %buffer_room : i32
        %framed = arith.maxui %inside, %header : i32
        %frame_bytes = arith.subi %framed, %header : i32
        %no_frame = arith.cmpi eq, %frame_bytes, %none : i32
        memref.store %more, %taken[%c0] : memref<1xi32>
        memref.store %keep, %held[%c0] : memref<1xi32>
        scf.yield %frame_bytes, %no_frame : i32, i1
      } else {
        %stop = arith.constant false
        scf.yield %none, %stop : i32, i1
      }
      scf.condition(%empty) %n : i32
    } do {
    ^bb0(%n: i32):
      scf.yield
    }
    scf.yield %bytes : i32
  } else {
    scf.yield %none : i32
  }
  memref.store %frame, %length[%c0] : memref<1xi32>
  return %frame : i32
}

func.func @nic_byte(%i: i32) -> i32 {
  %c0 = arith.constant 0 : index
  %held = memref.get_global @held : memref<1xi32>
  %length = memref.get_global @length : memref<1xi32>
  %bytes = memref.load %length[%c0] : memref<1xi32>
  %inside = arith.cmpi ult, %i, %bytes : i32
  %byte = scf.if %inside -> (i32) {
    %one = arith.constant 1 : i32
    %header = arith.constant 10 : i64
    %buffer_bytes = arith.constant 2048 : i64
    %frames = func.call @receive_frames_at() : () -> i64
    %holding = memref.load %held[%c0] : memref<1xi32>
    %descriptor = arith.subi %holding, %one : i32
    %descriptor64 = arith.extui %descriptor : i32 to i64
    %buffer_offset = arith.muli %descriptor64, %buffer_bytes : i64
    %buffer = arith.addi %frames, %buffer_offset : i64
    %frame = arith.addi %buffer, %header : i64
    %n = arith.extui %i : i32 to i64
    %at = arith.addi %frame, %n : i64
    %v = func.call @load8(%at) : (i64) -> i32
    scf.yield %v : i32
  } else {
    %none = arith.constant 0 : i32
    scf.yield %none : i32
  }
  return %byte : i32
}

func.func @nic_put(%byte: i32) {
  %c0 = arith.constant 0 : index
  %room = arith.constant 2038 : i32
  %put = memref.get_global @put : memref<1xi32>
  %bytes = memref.load %put[%c0] : memref<1xi32>
  %fits = arith.cmpi ult, %bytes, %room : i32
  scf.if %fits {
    %one = arith.constant 1 : i32
    %header = arith.constant 10 : i64
    %buffer = func.call @transmit_frame_at() : () -> i64
    %frame = arith.addi %buffer, %header : i64
    %n = arith.extui %bytes : i32 to i64
    %at = arith.addi %frame, %n : i64
    %more = arith.addi %bytes, %one : i32
    func.call @store8(%at, %byte) : (i64, i32) -> ()
    memref.store %more, %put[%c0] : memref<1xi32>
  }
  return
}

func.func @nic_commit() {
  %c0 = arith.constant 0 : index
  %nowhere = arith.constant 0 : i64
  %none = arith.constant 0 : i32
  %put = memref.get_global @put : memref<1xi32>
  %sent = memref.get_global @sent : memref<1xi32>
  %transport = func.call @nic() : () -> i64
  %bytes = memref.load %put[%c0] : memref<1xi32>
  memref.store %none, %put[%c0] : memref<1xi32>
  %present = arith.cmpi ne, %transport, %nowhere : i64
  %some = arith.cmpi ne, %bytes, %none : i32
  %goes = arith.andi %present, %some : i1
  scf.if %goes {
    %one = arith.constant 1 : i32
    %header = arith.constant 10 : i32
    %wrap = arith.constant 255 : i32
    %index_bits = arith.constant 65535 : i32
    %transmit = arith.constant 1 : i32
    %queue_notify = arith.constant 80 : i64
    %two = arith.constant 2 : i64
    %length_at = arith.constant 8 : i64
    %available_ring = arith.constant 4100 : i64
    %available_index = arith.constant 4098 : i64
    %used_index = arith.constant 8194 : i64
    %queue = func.call @transmit_queue_at() : () -> i64
    %count = memref.load %sent[%c0] : memref<1xi32>
    %place = arith.andi %count, %wrap : i32
    %place64 = arith.extui %place : i32 to i64
    %place_offset = arith.muli %place64, %two : i64
    %ring_at = arith.addi %queue, %available_ring : i64
    %place_at = arith.addi %ring_at, %place_offset : i64
    %index_at = arith.addi %queue, %available_index : i64
    %descriptor_length = arith.addi %queue, %length_at : i64
    %theirs_at = arith.addi %queue, %used_index : i64
    %framed = arith.addi %bytes, %header : i32
    %more = arith.addi %count, %one : i32
    %ours = arith.andi %more, %index_bits : i32
    func.call @store32(%descriptor_length, %framed) : (i64, i32) -> ()
    func.call @store16(%place_at, %none) : (i64, i32) -> ()
    func.call @release16(%index_at, %more) : (i64, i32) -> ()
    memref.store %more, %sent[%c0] : memref<1xi32>
    func.call @register_set(%transport, %queue_notify, %transmit) : (i64, i64, i32) -> ()
    scf.while : () -> () {
      %theirs = func.call @load16(%theirs_at) : (i64) -> i32
      %pending = arith.cmpi ne, %theirs, %ours : i32
      scf.condition(%pending)
    } do {
      scf.yield
    }
  }
  return
}

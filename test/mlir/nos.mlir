// A network stack, run: the services of a KA9Q NOS (interface, ARP, IP, ICMP, UDP, TCP) as tasks wired by ports in the
// mach dialect (include/NixDialect/Mach.td), lowered through trikeshed and executed.  What NOS did with mbuf chains,
// queues a receiver probes and pwait/psignal is done here with a port for each kind of packet and a subscriber that
// runs when its port fires.  The wire laws are the RFCs'; no line of NOS is here.
//
// A frame is a slab.  Every port that carries a packet has room for 2048 bytes, a byte a message.  A producer sends
// the bytes of one packet and flushes the port, so a fire hands its subscriber exactly one packet, and the subscriber
// reads its fields where they lie (@u8, @be16, @be32, @be48, @sum).  Nothing is written in place: a sender works out
// its checksum from the values it is about to send, and sends the bytes in order.
//
//   @frame     Ethernet II, received: a frame for this interface's MAC or for everyone, by its type to @arp or @ip
//   @arp       RFC 826, Ethernet and IPv4: the sender's binding learned, a request for our address answered
//   @ip        RFC 791, received: the header's tests, the datagram cut to its total length, by its protocol to @icmp,
//              @udp or @tcp
//   @icmp      RFC 792: an echo request answered with its own identifier, sequence and data; an echo reply's
//              identifier and sequence handed to @pong
//   @udp       RFC 768, and on port 7 RFC 862: each datagram answered with its data
//   @tcp       RFC 9293, and on port 7 RFC 862: one connection at a time, opened by its peer; a segment's data
//              answered in one segment, which is kept until it is acknowledged
//   @tcp_timer TCP's timer port's subscriber: the tick kept as TCP's clock, and the kept segment sent again when it
//              has waited a second
//   @ping      the timer port's subscriber: every fourth tick an echo request to the gateway, identifier 0x4e4f, its
//              sequence counting from 1
//   @pong      the reply port's subscriber, the ping's other side: a reply to a sequence the ping asked is a line on
//              the console, "pong" and the sequence
//   @ipout     what an upper service sends (a destination, a protocol, the bytes) given its IPv4 header, its next hop
//              found among the routes, that hop's MAC found among the bindings, and sent as a frame; or, the MAC not
//              known, an ARP request broadcast and the one request kept waiting
//   @pending   the request that waits, asked again at the end of each turn: sent, kept another turn, or dropped
//   @transmit  a frame to the device, one shorter than 60 bytes filled out with zeros
//
// The wiring is a tree of calls, all of it made in @main before anything runs: @frame fires @arp or @ip, @ip fires
// @icmp, @udp or @tcp, @icmp fires @pong, @icmp, @udp, @tcp, @tcp_timer and @ping fire @ipout, and @ipout, @pending
// and @arp fire @transmit.  A port carries one kind of row: a request that is new goes to @ipout's port and the one
// that waits for a MAC lies in the pending port, so neither subscriber reads a byte to learn which it was handed.  The
// pending port is the one path that feeds back, and it crosses a turn (test/mlir/mach-feedback.mlir): @ipout and
// @pending only append to it, through a right with no subscriber, and @main fires it at the end of each turn.  A fire
// empties its port before its subscriber runs, so a request @pending keeps lands in the emptied port.  One waits at a
// time: a register holds the turns it has waited, 0 while none does, and the register is all @ipout sees of the wait:
// while it is not 0 a new request for a hop with no MAC is dropped.  After a second of turns @pending drops the one
// that waits.  A port fired once a turn counts the turns by itself: no clock is read.
//
// State that outlives a fire is a ring bound to its subscribers: the last 16 ARP bindings, where a binding that
// changes is appended and the newest is the one found; the last 16 sequences the ping asked; and registers, each a
// ring with room for one row, which an append displaces: the IPv4 identification, the turns of the wait, and TCP's
// connection (its state, its peer, the sequences on both sides: see @tcp).  The one segment TCP has outstanding is a
// ring of 2048 bytes, the segment whole as it is handed to @ipout: its acknowledgement drains the ring, and until
// then @tcp_timer sends what the ring holds again.  Nothing of TCP feeds back: @tcp answers a segment inside its own
// fire, and the timer's port is fired by @main.  A count is a journal (Mach.td): a port with room for one row and no
// subscriber, sent a row for each packet counted, so what it has let go and what it holds are how many.  Each service
// counts the packets it was handed and the ones it dropped, and @main reads the counts; TCP counts its segments in,
// the ones dropped by cause (not whole or a wrong checksum; for no connection; out of order), the ones sent and how
// many of those were sent again, and the connections opened, closed and reset.
//
// A subnet is a prefix, an address and how many of its bits are fixed, never a mask; subnets are concentric, a
// longer prefix inside a shorter one.  The interface is 10.0.2.15/24 and the routes are three, each inside the one
// before: 0.0.0.0/0, every address, through 10.0.2.2; 10.0.2.0/24, the link's 256, which are on it; and
// 10.0.2.96/30, four of those, which are not on it but through 10.0.2.2 again.  @route walks outward from the
// snuggest subnet that could hold a destination (32 bits fixed: the host alone) to the largest (none fixed:
// everything), a bit freed at each step, and the first one the table holds is the route: the longest prefix, each
// step a trikeshed.bisect over the prefixes in key order.  The free bits are counted up from none a successor at a
// time, so a table may hold subnets as snug as one host and as large as every address, each inside the next.
//
// A turn is one tick.  @main waits for it (@await), sends every frame the device has into the receive port, a flush
// after each; then sends the tick to the timer port and flushes it, and to TCP's timer port and flushes that; then
// flushes the pending port.  Every other port was flushed by its producer, a packet at a time, in the order a packet
// passes through them; and the console a line at a time, so a line is whole and in its place among the hosted
// device's.
//
// The device is five functions the machine supplies: @nic_mac (byte i of its MAC), @nic_poll (the length of the next
// received frame, 0 when there is none; that frame is current until the next poll), @nic_byte (byte i of the current
// frame), @nic_put (one more byte of the frame being sent) and @nic_commit (send it and start another).  They are
// defined here, weakly, as a hosted run's device: its MAC is 52:54:00:12:34:56, it replays a script, a frame a poll,
// and it prints every frame sent as a line, "tx" and the bytes in hex.  A booted kernel links its driver's in their
// place, as it does @await (utils/mach/runtime.mlir).
//
// How many turns the stack takes is @turns, weak here too: a hosted run's are the script's, 1636.  A boot may link
// another count in its place (utils/mach/Makefile's TURNS), so the booted kernel is there long enough to be spoken
// to.  On QEMU's virt machine with its user network, from the checkout's root: 3000 turns, the host's port 27007,
// UDP's and TCP's, brought to the kernel's port 7, and every frame of the link written to a capture
//   make -C utils/mach boot KERNEL=$PWD/test/mlir/nos.mlir ARCH=aarch64 BUILD=$PWD/build/nos TURNS=3000 \
//     QEMU_OPTIONS="-netdev user,id=n0,hostfwd=udp:127.0.0.1:27007-:7,hostfwd=tcp:127.0.0.1:27007-:7 -device \
//     virtio-net-device,netdev=n0 -object filter-dump,id=d0,netdev=n0,file=$PWD/build/nos/n0.pcap"
// The serial line is then "pong" and its sequence for each ping the gateway answered, and after the last turn the
// counts; a datagram sent to the host's 127.0.0.1:27007 meanwhile comes back as it went, and so does what is written
// to a TCP connection made there, a segment a turn (the device is asked once a turn, and a segment waits for the
// acknowledgement of its echo).
//
// The script, and what it draws in 1636 turns (a ping every fourth tick).  The gateway, 10.0.2.2, is at
// 52:55:0a:00:02:02, as QEMU's user network has it, and here it says nothing for the first second:
//   turns 0 to 100  nothing comes.  Tick 0's ping finds no MAC for the gateway: an ARP request, and the ping waits.
//                   The 25 pings of ticks 4 to 100 find it still waiting and are dropped.  At the end of turn 100
//                   it has waited longer than a second, and is dropped
//   turn 101        the gateway asks who has 10.0.2.15: its binding is learned and it is answered.  Nothing waits
//   turn 102        three frames in one turn: an echo request with 5 bytes of data, whose answer is the first
//                   datagram this stack sends (identification 1); UDP to port 7 from 192.0.2.7, answered through the
//                   gateway; UDP to port 7 with no checksum, answered with one
//   turn 103        an echo request under a header with options, answered under one without; an echo request with 7
//                   bytes after its total length, answered without them
//   turn 104        tick 104's ping goes out, its sequence 27
//   turn 105        its echo reply: "pong 27".  Then three that are none: under another identifier; to sequence 28,
//                   not asked yet; to sequence 11, which the last 16 asked (12 to 27) no longer hold
//   turn 106        nothing drawn: a frame for another MAC; a header and nothing after it; an IPv6 router
//                   advertisement, whose type is no service's; 10.0.2.3's ARP request for another address; ARP of
//                   another hardware, and of other sizes; an ARP probe, whose sender has no address; an echo
//                   request in a frame of 1515 bytes
//   turn 107        nothing drawn: a wrong IPv4 header checksum; version 6; a header of four words; a total length
//                   past what came, and one shorter than the header; a first fragment, and a later one; a datagram
//                   for 10.0.2.16
//   turn 108        echo requests to the subnet's broadcast, 10.0.2.255, and to 255.255.255.255, both answered; UDP
//                   whose answer's checksum computes to 0, sent as 0xffff; then tick 108's ping
//   turn 109        nothing drawn: a wrong ICMP checksum; 4 bytes of ICMP; a wrong UDP checksum; UDP to port 9; UDP
//                   lengths of 4 and of more than came; a TCP reset for port 7, where no connection is
//   turn 110        an echo request from 10.0.2.3, on the link, whose MAC is not known (its ARP request in turn 106
//                   was not for us): an ARP request, and the answer waits
//   turn 111        an echo request from 10.0.2.4, as little known, whose answer is dropped while that one waits;
//                   10.0.2.3's ARP reply, learned and, a reply, not answered; at the end of the turn the answer
//                   that waited goes to 10.0.2.3 itself
//   turn 112        an echo request from 10.0.2.97, inside 10.0.2.96/30, answered through the gateway; 10.0.2.2
//                   asks for another address from another MAC, which replaces its binding; an echo request from
//                   10.0.2.4 again, and nothing waits now: an ARP request, and the answer waits; tick 112's ping
//                   goes to the gateway's new MAC
// Then TCP, the peer 10.0.2.2 as QEMU's user network has a connection of the host's come, and through it all the ping
// of every fourth tick, 380 more of them, to a gateway that no longer answers:
//   turn 113        a SYN for port 7 from port 40000, its sequence 1000 and its MSS 1460: SYN,ACK, our sequence
//                   280000 (the clock stands at tick 112, and 2500 to a tick), our MSS 1460, a window of 1460
//   turn 213        a hundred ticks after it was sent, and no acknowledgement: the SYN,ACK again
//   turn 215        its ACK: the connection is established, and nothing is sent
//   turn 216        data 5 ahead of sequence while the window is open: the current ACK, the window 1460, and dropped.
//                   Data in order under a data offset of 4 words, and under one of 15 in a segment of 25 bytes:
//                   nothing.  Then 5 bytes of data whose ACK is 2^31 + 1 past our next sequence, behind it modulo
//                   2^32, an old one: one segment that acknowledges the data and echoes it, its window 0
//   turn 217        three that are answered with the current ACK and dropped: that segment again; a segment 100
//                   ahead of sequence; data in order while the echo is not acknowledged.  And nothing for an ACK of
//                   2 of the echo's 5 bytes, which lets go of nothing, nor for a reset 1 ahead, outside a window of 0
//   turn 316        a hundred ticks since the echo was kept, its wait its own: the echo again, the same bytes
//   turn 317        its ACK: a window update, the window 1460 again
//   turn 318        data whose checksum is wrong: nothing.  Then a full MSS of data, 1460 bytes: echoed in one segment
//   turn 319        the peer's FIN, which acknowledges that echo: one segment, the ACK of the FIN and our own
//   turn 320        the ACK of our FIN: the connection is closed, and the seat is free
//   turn 321        a SYN from port 40001, its MSS 9000: SYN,ACK, our sequence 800000, the window our MSS, 1460.  Then,
//                   the SYN,ACK not yet acknowledged, data that acknowledges only that sequence, and an ACK 5 past
//                   it: each a reset whose sequence is what it acknowledged, and dropped.  A reset 10 past the next
//                   expected, inside the window: the current ACK, its window the SYN,ACK's
//   turn 322        its ACK.  An ACK of 1000 bytes never sent: the current ACK again.  A SYN from another peer's port
//                   40001, 192.0.2.7's, and one from this peer's port 40006, while the seat is taken: each a reset,
//                   the first through the gateway.  A reset 10 past the next expected, inside the window: the
//                   current ACK.  Data in order with no ACK: nothing.  A SYN at the next expected: the current ACK
//   turn 323        a reset at the next expected: the connection is gone, and nothing is sent
//   turn 324        seven for no connection.  A SYN for port 80: RST,ACK from port 80, acknowledging the SYN.  An
//                   ACK, and a SYN,ACK for port 7, which a SYN alone would open: each a reset whose sequence is
//                   what it acknowledged.  A FIN with 3 bytes and no ACK for port 80: RST,ACK, acknowledging the 3
//                   and the FIN; the same for port 7, which listens: nothing.  A SYN with RST for port 7, and a SYN
//                   for port 7 at 10.0.2.255: nothing
//   turn 325        a SYN from port 40002, its sequence 0xffffffff, its one option an MSS cut off by the header's end
//                   and 2 bytes of data after it: SYN,ACK acknowledging 0, a window of 536
//   turn 326        its ACK with 600 bytes of data at sequence 0 and a FIN: the handshake is done and the first 536,
//                   all the window said, are echoed; the FIN lies past bytes that were not taken, and is not taken
//   turn 327        the ACK of that echo with the other 64 bytes and the FIN: echoed in one segment that acknowledges
//                   the FIN and carries our own
//   turn 427        a second without its acknowledgement: that segment again
//   turn 428        the peer answers it with the ACK it came with and a window of 0: nothing is sent, and the count
//                   of timeouts starts again
//   turns 527 to 1527  nothing comes: that segment again at each hundredth tick, eleven times
//   turn 1627       the twelfth timeout since the answer: a reset, and the seat is free
//   turn 1628       a SYN from port 40004, its options two no-operations, MSS 1200, a user timeout (RFC 5482: 4
//                   bytes, as the MSS is, of another kind) and an end: SYN,ACK, a window of 1200
//   turn 1629       its ACK with 10 bytes of data: echoed
//   turn 1630       the peer's FIN, which does not acknowledge the echo: acknowledged alone, and our FIN waits
//   turn 1631       the echo's ACK: our FIN
//   turn 1632       its ACK: the connection is closed
//   turn 1633       a SYN from port 40007: SYN,ACK
//   turn 1634       its ACK with 3 bytes of data and a FIN: echoed in one segment that acknowledges the FIN and
//                   carries our own
//   turn 1635       the ACK of both: the connection is closed
// and then the counts, a service a line and for TCP a count a line.
//
// Where this rendering stops, and why.  A ring lets go of its oldest row or of all of them, never of one: so the ARP
// bindings have no lifetime and a stale one is only ever shadowed; a ping that was answered stays among the last 16
// asked, so its reply come twice is a pong twice, and a reply later than 16 pings is none; and one request waits for
// a MAC, not one for each hop.  The ring holds what the ping handed @ipout: whether that went out or was dropped is
// @ipout's count, and nothing tells the ping.
//
// TCP stops at the same law.  A ring drains whole, so a send buffer cannot let go of its acknowledged prefix: one
// segment is outstanding at a time (stop and wait), only an ACK of all of it lets it go, and while it is there the
// window is 0, so a peer sends a segment and waits for its echo.  A window that closes from one MSS to 0 on the first
// byte taken has taken back what it offered: a second segment sent into it is dropped and must come again.  A FIN
// that comes alone while an echo is outstanding is acknowledged at once, but our FIN, a second segment, waits for the
// echo's acknowledgement.  A lane only appends, so segments cannot be kept in the order of their sequence: one that
// is not the next expected is dropped, and so is a FIN the peer sends again below it to carry its acknowledgement of
// an echo, with that acknowledgement (RFC 9293 3.10.7.4 would take a valid ACK while the window is 0), and the echo
// waits its second.  A table of connections would be rows found by their peer and changed and let go one at a time,
// which no ring does, so the registers hold one connection and a SYN that comes while they do is refused with a
// reset, one that comes before the ACK of our FIN has freed the seat among them.  No clock is read: a second is a
// hundred turns, a segment is sent again every second and not by a measured round trip, so twelve timeouts give up
// after twelve seconds, where RFC 9293 3.8.3 says R2 should be at least 100; and an initial sequence is the turn
// count's.  Left out, though registers could hold them: the peer's window (an echo is never longer than the peer's
// MSS, and is sent at once), and any limit on a connection that is idle with nothing outstanding, which keeps the
// seat until its peer closes or resets it.
//
// Not here at all: fragments (dropped and counted), forwarding, ICMP errors, UDP ports other than 7; and of TCP an
// active open, a close of our own before the peer's and the states both pass through, TIME-WAIT, urgent data (URG is
// not looked at, and its data is data), options other than a SYN's MSS, and every congestion rule.
//
// RUN: mlnix-opt %s | mlnix-opt | FileCheck %s --check-prefix=ROUND
// RUN: mlnix-opt %s --mach-to-trikeshed | FileCheck %s --check-prefix=LANES
// RUN: mlnix-opt %s --mach-to-trikeshed --trikeshed-lower-cursors | FileCheck %s --check-prefix=LOWERED
// RUN: mlnix-opt %s --mach-to-trikeshed --trikeshed-lower-cursors | mlir-opt --ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine --finalize-memref-to-llvm --convert-arith-to-llvm --convert-index-to-llvm --convert-cf-to-llvm --convert-func-to-llvm=use-bare-ptr-memref-call-conv=1 --reconcile-unrealized-casts | mlir-runner -e main -entry-point-result=void | FileCheck %s

// The wiring, as it is written.  A service is the subscriber of its own port and is handed a right to each port it
// sends to, so none runs but by a fire.  @ipout and @pending hold of the pending port only the right that appends, and
// the register of the wait; @connection and @tcp_timer drain the ring of the segment TCP has outstanding, and
// @control and @out_held are where TCP's segments go to @ipout; the rings' room is in their types; and a turn's
// flushes are @main's, in order.
// ROUND-LABEL: func.func private @frame(%{{.*}}: !mach.receive<2048, [i8]>, %{{.*}}: !mach.send<2048, [i8], @arp>, %{{.*}}: !mach.send<2048, [i8], @ip>,
// ROUND: mach.flush %{{.*}} : <2048, [i8], @arp>
// ROUND: mach.flush %{{.*}} : <2048, [i8], @ip>
// ROUND-LABEL: func.func private @arp(%{{.*}}: !mach.receive<2048, [i8]>, %{{.*}}: !mach.send<2048, [i8], @transmit>, %{{.*}}: !trikeshed.lane<ring 16, i32, i64>,
// ROUND-LABEL: func.func private @ip(%{{.*}}: !mach.receive<2048, [i8]>, %{{.*}}: !mach.send<2048, [i8], @icmp>, %{{.*}}: !mach.send<2048, [i8], @udp>, %{{.*}}: !mach.send<2048, [i8], @tcp>,
// ROUND: mach.flush %{{.*}} : <2048, [i8], @icmp>
// ROUND: mach.flush %{{.*}} : <2048, [i8], @udp>
// ROUND: mach.flush %{{.*}} : <2048, [i8], @tcp>
// ROUND-LABEL: func.func private @icmp(%{{.*}}: !mach.receive<2048, [i8]>, %{{.*}}: !mach.send<2048, [i8], @ipout>, %{{.*}}: !mach.send<1, [i32, i32], @pong>, %{{.*}}: !mach.send<1, [i32]>, %{{.*}}: !mach.send<1, [i32]>)
// ROUND: mach.flush %{{.*}} : <2048, [i8], @ipout>
// ROUND: mach.msg_send %{{.*}}, %{{.*}}, %{{.*}} : <1, [i32, i32], @pong>, i32, i32
// ROUND: mach.flush %{{.*}} : <1, [i32, i32], @pong>
// ROUND-LABEL: func.func private @udp(%{{.*}}: !mach.receive<2048, [i8]>, %{{.*}}: !mach.send<2048, [i8], @ipout>,
// ROUND: mach.flush %{{.*}} : <2048, [i8], @ipout>
// ROUND-LABEL: func.func private @control(%{{.*}}: !mach.send<2048, [i8], @ipout>, %{{.*}}: !mach.send<1, [i32]>,
// ROUND: mach.flush %{{.*}} : <2048, [i8], @ipout>
// ROUND-LABEL: func.func private @keep(%{{.*}}: !trikeshed.lane<ring 2048, i8>,
// ROUND-LABEL: func.func private @out_held(%{{.*}}: !mach.send<2048, [i8], @ipout>, %{{.*}}: !trikeshed.lane<ring 2048, i8>, %{{.*}}: !mach.send<1, [i32]>)
// ROUND: mach.flush %{{.*}} : <2048, [i8], @ipout>
// ROUND-LABEL: func.func private @connection(%{{.*}}: !mach.receive<2048, [i8]>, %{{.*}}: !mach.send<2048, [i8], @ipout>, %{{.*}}: !trikeshed.lane<ring 2048, i8>,
// ROUND: trikeshed.drain %{{.*}} : !trikeshed.lane<ring 2048, i8> -> index
// ROUND-LABEL: func.func private @tcp(%{{.*}}: !mach.receive<2048, [i8]>, %{{.*}}: !mach.send<2048, [i8], @ipout>, %{{.*}}: !trikeshed.lane<ring 2048, i8>,
// ROUND-LABEL: func.func private @tcp_timer(%{{.*}}: !mach.receive<1, [i32]>, %{{.*}}: !mach.send<2048, [i8], @ipout>, %{{.*}}: !trikeshed.lane<ring 2048, i8>,
// ROUND: trikeshed.drain %{{.*}} : !trikeshed.lane<ring 2048, i8> -> index
// ROUND-LABEL: func.func private @ping(%{{.*}}: !mach.receive<1, [i32]>, %{{.*}}: !mach.send<2048, [i8], @ipout>, %{{.*}}: i32, %{{.*}}: i32, %{{.*}}: !trikeshed.lane<ring 16, i32>)
// ROUND: mach.flush %{{.*}} : <2048, [i8], @ipout>
// ROUND-LABEL: func.func private @pong(%{{.*}}: !mach.receive<1, [i32, i32]>, %{{.*}}: i32, %{{.*}}: !trikeshed.lane<ring 16, i32>, %{{.*}}: !mach.send<64, [i8], @console>, %{{.*}}: !mach.send<1, [i32]>)
// ROUND: mach.flush %{{.*}} : <64, [i8], @console>
// ROUND-LABEL: func.func private @ipout(%{{.*}}: !mach.receive<2048, [i8]>, %{{.*}}: !mach.send<2048, [i8], @transmit>, %{{.*}}: !mach.send<2048, [i8]>, %{{.*}}: !trikeshed.lane<ring 1, i32>, %{{.*}}: !trikeshed.lane<ring 16, i32, i64>, %{{.*}}: !trikeshed.lane<ring 1, i32>, %{{.*}}: i64, %{{.*}}: i32, %{{.*}}: !mach.send<1, [i32]>, %{{.*}}: !mach.send<1, [i32]>)
// ROUND: mach.msg_send %{{.*}}, %{{.*}} : <2048, [i8]>, i8
// ROUND-LABEL: func.func private @pending(%{{.*}}: !mach.receive<2048, [i8]>, %{{.*}}: !mach.send<2048, [i8], @transmit>, %{{.*}}: !mach.send<2048, [i8]>, %{{.*}}: !trikeshed.lane<ring 1, i32>, %{{.*}}: !trikeshed.lane<ring 16, i32, i64>, %{{.*}}: !trikeshed.lane<ring 1, i32>, %{{.*}}: i64, %{{.*}}: i32, %{{.*}}: !mach.send<1, [i32]>)
// ROUND: mach.msg_send %{{.*}}, %{{.*}} : <2048, [i8]>, i8
// ROUND-LABEL: func.func private @transmit(%{{.*}}: !mach.receive<2048, [i8]>, %{{.*}}: !mach.send<1, [i32]>)
// ROUND-LABEL: func.func @main()
// ROUND: trikeshed.lane : <ring 16, i32, i64>
// ROUND: trikeshed.lane : <ring 16, i32>
// ROUND: trikeshed.lane : <ring 2048, i8>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <2048, [i8]> -> <2048, [i8], @transmit>
// ROUND: mach.make_send %{{.*}} : <2048, [i8]> -> <2048, [i8]>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <2048, [i8]> -> <2048, [i8], @ipout>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <2048, [i8]> -> <2048, [i8], @pending>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <1, [i32, i32]> -> <1, [i32, i32], @pong>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <2048, [i8]> -> <2048, [i8], @icmp>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <2048, [i8]> -> <2048, [i8], @udp>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <2048, [i8]> -> <2048, [i8], @tcp>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <1, [i32]> -> <1, [i32], @tcp_timer>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <2048, [i8]> -> <2048, [i8], @ip>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <2048, [i8]> -> <2048, [i8], @arp>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <2048, [i8]> -> <2048, [i8], @frame>
// ROUND: mach.make_send %{{.*}}(%{{.*}}) : <1, [i32]> -> <1, [i32], @ping>
// ROUND: mach.flush %{{.*}} : <2048, [i8], @frame>
// ROUND: mach.flush %{{.*}} : <1, [i32], @ping>
// ROUND: mach.flush %{{.*}} : <1, [i32], @tcp_timer>
// ROUND: mach.flush %{{.*}} : <2048, [i8], @pending>
// ROUND: mach.flush %{{.*}} : <64, [i8], @console>

// Lowered, a fire is a call, and the tree of them is the wiring again.  Neither @ipout nor @pending fires the pending
// port: only @main does, once a turn.  @tcp and @tcp_timer fire nothing themselves: their segments go out where
// @control and @out_held fire @ipout.
// LANES-LABEL: func.func private @frame(
// LANES: call @arp.fire(
// LANES: call @ip.fire(
// LANES-LABEL: func.func private @ip(
// LANES: call @icmp.fire(
// LANES: call @udp.fire(
// LANES: call @tcp.fire(
// LANES-LABEL: func.func private @icmp(
// LANES: call @ipout.fire(
// LANES: call @pong.fire(
// LANES-LABEL: func.func private @udp(
// LANES: call @ipout.fire(
// LANES-LABEL: func.func private @control(
// LANES: call @ipout.fire(
// LANES-LABEL: func.func private @out_held(
// LANES: call @ipout.fire(
// LANES-LABEL: func.func private @tcp(
// LANES-NOT: .fire(
// LANES-LABEL: func.func private @tcp_timer(
// LANES-NOT: .fire(
// LANES-LABEL: func.func private @ping(
// LANES: call @ipout.fire(
// LANES-LABEL: func.func private @pong(
// LANES: call @console.fire(
// LANES-LABEL: func.func private @ip_frame(
// LANES: call @transmit.fire(
// LANES-LABEL: func.func private @ipout(
// LANES-NOT: {{ipout|pending}}.fire(
// LANES-LABEL: func.func private @pending(
// LANES-NOT: {{ipout|pending}}.fire(
// LANES-LABEL: func.func private @transmit(
// LANES-LABEL: func.func @main()
// LANES: call @frame.fire(
// LANES: call @ping.fire(
// LANES: call @tcp_timer.fire(
// LANES: call @pending.fire(
// LANES: call @console.fire(
// LANES-NOT: mach.

// LOWERED-NOT: mach.
// LOWERED-NOT: trikeshed.

// Every line of the hosted run.  The frames, in order: the ARP request for the gateway; the reply to the gateway's; the
// echo reply to the request with 5 bytes; the UDP answers, to 192.0.2.7 and to 10.0.2.2; the echo replies to the
// request under options and to the one with bytes after it; the ping of tick 104.  After its pong: the echo replies
// to the requests for the subnet's broadcast and for 255.255.255.255; the UDP answer whose checksum is 0xffff; the
// ping of tick 108; the ARP request for 10.0.2.3 and the echo reply that waited for it; the echo reply to 10.0.2.97,
// through the gateway; the ARP request for 10.0.2.4; the ping of tick 112, to the gateway's new MAC.  Then every
// segment TCP sends from turn 113 on, as the head of this file tells them, among the pings of every fourth tick; and
// the counts.
// CHECK: tx ffffffffffff525400123456080600010800060400015254001234560a00020f0000000000000a000202000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a000202525400123456080600010800060400025254001234560a00020f52550a0002020a000202000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00020252540012345608004500002100010000400162cb0a00020f0a000202000027f8123400016b6139712100000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a000202525400123456080045000029000200004011acac0a00020fc0000207000713880015d3d268656c6c6f2c20776f726c640a0000000000{{$}}
// CHECK-NEXT: tx 52550a00020252540012345608004500003600030000401162a40a00020f0a000202000713890022456e6162636465666768696a6b6c6d6e6f707172737475767778797a{{$}}
// CHECK-NEXT: tx 52550a00020252540012345608004500002400040000400162c50a00020f0a00020200002760123400026f7074696f6e732100000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00020252540012345608004500002000050000400162c80a00020f0a00020200000fe9123400037472696d0000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00020252540012345608004500001c00060000400162cb0a00020f0a0002020800a9954e4f001b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: pong 27{{$}}
// CHECK-NEXT: tx 52550a00020252540012345608004500002200070000400162c40a00020f0a0002020000b2661234000d7375626e6574000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00020252540012345608004500001f00080000400162c60a00020f0a000202000020511234000e616c6c000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00020252540012345608004500001e00090000401162b60a00020f0a0002020007138b000affffd43700000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00020252540012345608004500001c000a0000400162c70a00020f0a0002020800a9944e4f001c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx ffffffffffff525400123456080600010800060400015254001234560a00020f0000000000000a000203000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a000203525400123456080045000022000b0000400162bf0a00020f0a0002030000b37812340010646972656374000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a000202525400123456080045000020000c0000400162620a00020f0a000261000004e412340012736e75670000000000000000000000000000{{$}}
// CHECK-NEXT: tx ffffffffffff525400123456080600010800060400015254001234560a00020f0000000000000a000204000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c000d0000400162c40a00020f0a0002020800a9934e4f001d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002c000e0000400662ae0a00020f0a00020200079c40000445c0000003e9601205b4945d0000020405b40000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c000f0000400162c20a00020f0a0002020800a9924e4f001e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00100000400162c10a00020f0a0002020800a9914e4f001f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00110000400162c00a00020f0a0002020800a9904e4f0020000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00120000400162bf0a00020f0a0002020800a98f4e4f0021000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00130000400162be0a00020f0a0002020800a98e4e4f0022000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00140000400162bd0a00020f0a0002020800a98d4e4f0023000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00150000400162bc0a00020f0a0002020800a98c4e4f0024000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00160000400162bb0a00020f0a0002020800a98b4e4f0025000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00170000400162ba0a00020f0a0002020800a98a4e4f0026000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00180000400162b90a00020f0a0002020800a9894e4f0027000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00190000400162b80a00020f0a0002020800a9884e4f0028000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c001a0000400162b70a00020f0a0002020800a9874e4f0029000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c001b0000400162b60a00020f0a0002020800a9864e4f002a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c001c0000400162b50a00020f0a0002020800a9854e4f002b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c001d0000400162b40a00020f0a0002020800a9844e4f002c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c001e0000400162b30a00020f0a0002020800a9834e4f002d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c001f0000400162b20a00020f0a0002020800a9824e4f002e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00200000400162b10a00020f0a0002020800a9814e4f002f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00210000400162b00a00020f0a0002020800a9804e4f0030000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00220000400162af0a00020f0a0002020800a97f4e4f0031000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00230000400162ae0a00020f0a0002020800a97e4e4f0032000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00240000400162ad0a00020f0a0002020800a97d4e4f0033000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00250000400162ac0a00020f0a0002020800a97c4e4f0034000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00260000400162ab0a00020f0a0002020800a97b4e4f0035000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00270000400162aa0a00020f0a0002020800a97a4e4f0036000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002c00280000400662940a00020f0a00020200079c40000445c0000003e9601205b4945d0000020405b40000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002800290000400662970a00020f0a00020200079c40000445c1000003e9501005b4ac1a0000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002d002a0000400662910a00020f0a00020200079c40000445c1000003ee501800006dea000068656c6c6f00{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c002b0000400162a60a00020f0a0002020800a9794e4f0037000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028002c0000400662940a00020f0a00020200079c40000445c6000003ee50100000b1c40000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028002d0000400662930a00020f0a00020200079c40000445c6000003ee50100000b1c40000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028002e0000400662920a00020f0a00020200079c40000445c6000003ee50100000b1c40000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c002f0000400162a20a00020f0a0002020800a9784e4f0038000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00300000400162a10a00020f0a0002020800a9774e4f0039000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00310000400162a00a00020f0a0002020800a9764e4f003a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003200004001629f0a00020f0a0002020800a9754e4f003b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003300004001629e0a00020f0a0002020800a9744e4f003c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003400004001629d0a00020f0a0002020800a9734e4f003d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003500004001629c0a00020f0a0002020800a9724e4f003e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003600004001629b0a00020f0a0002020800a9714e4f003f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003700004001629a0a00020f0a0002020800a9704e4f0040000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00380000400162990a00020f0a0002020800a96f4e4f0041000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00390000400162980a00020f0a0002020800a96e4e4f0042000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003a0000400162970a00020f0a0002020800a96d4e4f0043000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003b0000400162960a00020f0a0002020800a96c4e4f0044000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003c0000400162950a00020f0a0002020800a96b4e4f0045000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003d0000400162940a00020f0a0002020800a96a4e4f0046000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003e0000400162930a00020f0a0002020800a9694e4f0047000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c003f0000400162920a00020f0a0002020800a9684e4f0048000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00400000400162910a00020f0a0002020800a9674e4f0049000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00410000400162900a00020f0a0002020800a9664e4f004a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c004200004001628f0a00020f0a0002020800a9654e4f004b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c004300004001628e0a00020f0a0002020800a9644e4f004c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c004400004001628d0a00020f0a0002020800a9634e4f004d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c004500004001628c0a00020f0a0002020800a9624e4f004e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c004600004001628b0a00020f0a0002020800a9614e4f004f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c004700004001628a0a00020f0a0002020800a9604e4f0050000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002d00480000400662730a00020f0a00020200079c40000445c1000003ee501800006dea000068656c6c6f00{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002800490000400662770a00020f0a00020200079c40000445c6000003ee501005b4ac100000000000000000{{$}}
// CHECK-NEXT: tx 52550a0002995254001234560800450005dc004a000040065cc20a00020f0a00020200079c40000445c6000009a25018000036850000030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf400070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef501080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6020910171e252c333a41484f565d646b727980878e959ca3aab1b8bfc6cdd4dbe2e9f0f7030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf400070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef501080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6020910171e252c333a41484f565d646b727980878e959ca3aab1b8bfc6cdd4dbe2e9f0f7030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf400070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef501080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6020910171e252c333a41484f565d646b727980878e959ca3aab1b8bfc6cdd4dbe2e9f0f7030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf400070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef501080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6020910171e252c333a41484f565d646b727980878e959ca3aab1b8bfc6cdd4dbe2e9f0f7030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf400070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef501080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6020910171e252c333a41484f565d646b727980878e959ca3aab1b8bfc6cdd4dbe2e9f0f7030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf400070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef501080f161d242b323940474e555c636a71787f868d949ba2a9b0{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028004b0000400662750a00020f0a00020200079c4000044b7a000009a350110000a65a0000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c004c0000400162850a00020f0a0002020800a95f4e4f0051000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002c004d00004006626f0a00020f0a00020200079c41000c350000001389601205b495740000020405b40000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028004e0000400662720a00020f0a00020200079c41000c35000000000050040000c67b0000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028004f0000400662710a00020f0a00020200079c41000c35050000000050040000c6760000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002800500000400662700a00020f0a00020200079c41000c350100001389501005b4ad310000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028005100004006626f0a00020f0a00020200079c41000c350100001389501005b4ad310000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028005200004006ac680a00020fc000020700079c410000000000012cc95014000018a80000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028005300004006626d0a00020f0a00020200079c4600000000000157c150140000a3b00000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028005400004006626c0a00020f0a00020200079c41000c350100001389501005b4ad310000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028005500004006626b0a00020f0a00020200079c41000c350100001389501005b4ad310000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000028005600004006626a0a00020f0a00020200509c430000000000001b5950140000dfd30000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002800570000400662690a00020f0a00020200079c450001e240000000005004000019420000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002800580000400662680a00020f0a00020200079c450009fbf10000000050040000ff880000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002800590000400662670a00020f0a00020200509c43000000000000232c50140000d8000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c005a0000400162770a00020f0a0002020800a95e4e4f0052000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002c005b0000400662610a00020f0a00020200079c42000c5c10000000006012021885880000020405b40000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000240005c00004006604c0a00020f0a00020200079c42000c5c110000021850180000e5f90000030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf400070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef501080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6020910171e252c333a41484f565d646b727980878e959ca3aab1b8bfc6cdd4dbe2e9f0f7030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf400070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef501080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6020910171e252c333a41484f565d646b727980878e959ca3aab1b8bfc6cdd4dbe2e9f0f7030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3ea{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000068005d0000400662230a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c005e0000400162730a00020f0a0002020800a95d4e4f0053000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c005f0000400162720a00020f0a0002020800a95c4e4f0054000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00600000400162710a00020f0a0002020800a95b4e4f0055000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00610000400162700a00020f0a0002020800a95a4e4f0056000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006200004001626f0a00020f0a0002020800a9594e4f0057000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006300004001626e0a00020f0a0002020800a9584e4f0058000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006400004001626d0a00020f0a0002020800a9574e4f0059000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006500004001626c0a00020f0a0002020800a9564e4f005a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006600004001626b0a00020f0a0002020800a9554e4f005b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006700004001626a0a00020f0a0002020800a9544e4f005c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00680000400162690a00020f0a0002020800a9534e4f005d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00690000400162680a00020f0a0002020800a9524e4f005e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006a0000400162670a00020f0a0002020800a9514e4f005f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006b0000400162660a00020f0a0002020800a9504e4f0060000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006c0000400162650a00020f0a0002020800a94f4e4f0061000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006d0000400162640a00020f0a0002020800a94e4e4f0062000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006e0000400162630a00020f0a0002020800a94d4e4f0063000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c006f0000400162620a00020f0a0002020800a94c4e4f0064000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00700000400162610a00020f0a0002020800a94b4e4f0065000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00710000400162600a00020f0a0002020800a94a4e4f0066000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007200004001625f0a00020f0a0002020800a9494e4f0067000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007300004001625e0a00020f0a0002020800a9484e4f0068000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007400004001625d0a00020f0a0002020800a9474e4f0069000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007500004001625c0a00020f0a0002020800a9464e4f006a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007600004001625b0a00020f0a0002020800a9454e4f006b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500006800770000400662090a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00780000400162590a00020f0a0002020800a9444e4f006c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00790000400162580a00020f0a0002020800a9434e4f006d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007a0000400162570a00020f0a0002020800a9424e4f006e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007b0000400162560a00020f0a0002020800a9414e4f006f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007c0000400162550a00020f0a0002020800a9404e4f0070000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007d0000400162540a00020f0a0002020800a93f4e4f0071000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007e0000400162530a00020f0a0002020800a93e4e4f0072000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c007f0000400162520a00020f0a0002020800a93d4e4f0073000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00800000400162510a00020f0a0002020800a93c4e4f0074000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00810000400162500a00020f0a0002020800a93b4e4f0075000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008200004001624f0a00020f0a0002020800a93a4e4f0076000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008300004001624e0a00020f0a0002020800a9394e4f0077000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008400004001624d0a00020f0a0002020800a9384e4f0078000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008500004001624c0a00020f0a0002020800a9374e4f0079000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008600004001624b0a00020f0a0002020800a9364e4f007a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008700004001624a0a00020f0a0002020800a9354e4f007b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00880000400162490a00020f0a0002020800a9344e4f007c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00890000400162480a00020f0a0002020800a9334e4f007d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008a0000400162470a00020f0a0002020800a9324e4f007e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008b0000400162460a00020f0a0002020800a9314e4f007f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008c0000400162450a00020f0a0002020800a9304e4f0080000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008d0000400162440a00020f0a0002020800a92f4e4f0081000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008e0000400162430a00020f0a0002020800a92e4e4f0082000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c008f0000400162420a00020f0a0002020800a92d4e4f0083000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00900000400162410a00020f0a0002020800a92c4e4f0084000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500006800910000400661ef0a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009200004001623f0a00020f0a0002020800a92b4e4f0085000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009300004001623e0a00020f0a0002020800a92a4e4f0086000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009400004001623d0a00020f0a0002020800a9294e4f0087000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009500004001623c0a00020f0a0002020800a9284e4f0088000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009600004001623b0a00020f0a0002020800a9274e4f0089000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009700004001623a0a00020f0a0002020800a9264e4f008a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00980000400162390a00020f0a0002020800a9254e4f008b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00990000400162380a00020f0a0002020800a9244e4f008c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009a0000400162370a00020f0a0002020800a9234e4f008d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009b0000400162360a00020f0a0002020800a9224e4f008e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009c0000400162350a00020f0a0002020800a9214e4f008f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009d0000400162340a00020f0a0002020800a9204e4f0090000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009e0000400162330a00020f0a0002020800a91f4e4f0091000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c009f0000400162320a00020f0a0002020800a91e4e4f0092000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00a00000400162310a00020f0a0002020800a91d4e4f0093000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00a10000400162300a00020f0a0002020800a91c4e4f0094000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00a200004001622f0a00020f0a0002020800a91b4e4f0095000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00a300004001622e0a00020f0a0002020800a91a4e4f0096000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00a400004001622d0a00020f0a0002020800a9194e4f0097000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00a500004001622c0a00020f0a0002020800a9184e4f0098000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00a600004001622b0a00020f0a0002020800a9174e4f0099000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00a700004001622a0a00020f0a0002020800a9164e4f009a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00a80000400162290a00020f0a0002020800a9154e4f009b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00a90000400162280a00020f0a0002020800a9144e4f009c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00aa0000400162270a00020f0a0002020800a9134e4f009d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500006800ab0000400661d50a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ac0000400162250a00020f0a0002020800a9124e4f009e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ad0000400162240a00020f0a0002020800a9114e4f009f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ae0000400162230a00020f0a0002020800a9104e4f00a0000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00af0000400162220a00020f0a0002020800a90f4e4f00a1000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00b00000400162210a00020f0a0002020800a90e4e4f00a2000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00b10000400162200a00020f0a0002020800a90d4e4f00a3000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00b200004001621f0a00020f0a0002020800a90c4e4f00a4000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00b300004001621e0a00020f0a0002020800a90b4e4f00a5000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00b400004001621d0a00020f0a0002020800a90a4e4f00a6000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00b500004001621c0a00020f0a0002020800a9094e4f00a7000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00b600004001621b0a00020f0a0002020800a9084e4f00a8000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00b700004001621a0a00020f0a0002020800a9074e4f00a9000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00b80000400162190a00020f0a0002020800a9064e4f00aa000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00b90000400162180a00020f0a0002020800a9054e4f00ab000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ba0000400162170a00020f0a0002020800a9044e4f00ac000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00bb0000400162160a00020f0a0002020800a9034e4f00ad000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00bc0000400162150a00020f0a0002020800a9024e4f00ae000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00bd0000400162140a00020f0a0002020800a9014e4f00af000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00be0000400162130a00020f0a0002020800a9004e4f00b0000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00bf0000400162120a00020f0a0002020800a8ff4e4f00b1000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00c00000400162110a00020f0a0002020800a8fe4e4f00b2000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00c10000400162100a00020f0a0002020800a8fd4e4f00b3000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00c200004001620f0a00020f0a0002020800a8fc4e4f00b4000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00c300004001620e0a00020f0a0002020800a8fb4e4f00b5000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00c400004001620d0a00020f0a0002020800a8fa4e4f00b6000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500006800c50000400661bb0a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00c600004001620b0a00020f0a0002020800a8f94e4f00b7000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00c700004001620a0a00020f0a0002020800a8f84e4f00b8000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00c80000400162090a00020f0a0002020800a8f74e4f00b9000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00c90000400162080a00020f0a0002020800a8f64e4f00ba000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ca0000400162070a00020f0a0002020800a8f54e4f00bb000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00cb0000400162060a00020f0a0002020800a8f44e4f00bc000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00cc0000400162050a00020f0a0002020800a8f34e4f00bd000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00cd0000400162040a00020f0a0002020800a8f24e4f00be000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ce0000400162030a00020f0a0002020800a8f14e4f00bf000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00cf0000400162020a00020f0a0002020800a8f04e4f00c0000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00d00000400162010a00020f0a0002020800a8ef4e4f00c1000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00d10000400162000a00020f0a0002020800a8ee4e4f00c2000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00d20000400161ff0a00020f0a0002020800a8ed4e4f00c3000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00d30000400161fe0a00020f0a0002020800a8ec4e4f00c4000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00d40000400161fd0a00020f0a0002020800a8eb4e4f00c5000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00d50000400161fc0a00020f0a0002020800a8ea4e4f00c6000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00d60000400161fb0a00020f0a0002020800a8e94e4f00c7000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00d70000400161fa0a00020f0a0002020800a8e84e4f00c8000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00d80000400161f90a00020f0a0002020800a8e74e4f00c9000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00d90000400161f80a00020f0a0002020800a8e64e4f00ca000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00da0000400161f70a00020f0a0002020800a8e54e4f00cb000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00db0000400161f60a00020f0a0002020800a8e44e4f00cc000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00dc0000400161f50a00020f0a0002020800a8e34e4f00cd000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00dd0000400161f40a00020f0a0002020800a8e24e4f00ce000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00de0000400161f30a00020f0a0002020800a8e14e4f00cf000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500006800df0000400661a10a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00e00000400161f10a00020f0a0002020800a8e04e4f00d0000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00e10000400161f00a00020f0a0002020800a8df4e4f00d1000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00e20000400161ef0a00020f0a0002020800a8de4e4f00d2000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00e30000400161ee0a00020f0a0002020800a8dd4e4f00d3000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00e40000400161ed0a00020f0a0002020800a8dc4e4f00d4000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00e50000400161ec0a00020f0a0002020800a8db4e4f00d5000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00e60000400161eb0a00020f0a0002020800a8da4e4f00d6000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00e70000400161ea0a00020f0a0002020800a8d94e4f00d7000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00e80000400161e90a00020f0a0002020800a8d84e4f00d8000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00e90000400161e80a00020f0a0002020800a8d74e4f00d9000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ea0000400161e70a00020f0a0002020800a8d64e4f00da000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00eb0000400161e60a00020f0a0002020800a8d54e4f00db000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ec0000400161e50a00020f0a0002020800a8d44e4f00dc000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ed0000400161e40a00020f0a0002020800a8d34e4f00dd000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ee0000400161e30a00020f0a0002020800a8d24e4f00de000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ef0000400161e20a00020f0a0002020800a8d14e4f00df000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00f00000400161e10a00020f0a0002020800a8d04e4f00e0000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00f10000400161e00a00020f0a0002020800a8cf4e4f00e1000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00f20000400161df0a00020f0a0002020800a8ce4e4f00e2000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00f30000400161de0a00020f0a0002020800a8cd4e4f00e3000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00f40000400161dd0a00020f0a0002020800a8cc4e4f00e4000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00f50000400161dc0a00020f0a0002020800a8cb4e4f00e5000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00f60000400161db0a00020f0a0002020800a8ca4e4f00e6000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00f70000400161da0a00020f0a0002020800a8c94e4f00e7000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00f80000400161d90a00020f0a0002020800a8c84e4f00e8000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500006800f90000400661870a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00fa0000400161d70a00020f0a0002020800a8c74e4f00e9000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00fb0000400161d60a00020f0a0002020800a8c64e4f00ea000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00fc0000400161d50a00020f0a0002020800a8c54e4f00eb000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00fd0000400161d40a00020f0a0002020800a8c44e4f00ec000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00fe0000400161d30a00020f0a0002020800a8c34e4f00ed000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c00ff0000400161d20a00020f0a0002020800a8c24e4f00ee000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01000000400161d10a00020f0a0002020800a8c14e4f00ef000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01010000400161d00a00020f0a0002020800a8c04e4f00f0000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01020000400161cf0a00020f0a0002020800a8bf4e4f00f1000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01030000400161ce0a00020f0a0002020800a8be4e4f00f2000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01040000400161cd0a00020f0a0002020800a8bd4e4f00f3000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01050000400161cc0a00020f0a0002020800a8bc4e4f00f4000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01060000400161cb0a00020f0a0002020800a8bb4e4f00f5000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01070000400161ca0a00020f0a0002020800a8ba4e4f00f6000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01080000400161c90a00020f0a0002020800a8b94e4f00f7000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01090000400161c80a00020f0a0002020800a8b84e4f00f8000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c010a0000400161c70a00020f0a0002020800a8b74e4f00f9000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c010b0000400161c60a00020f0a0002020800a8b64e4f00fa000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c010c0000400161c50a00020f0a0002020800a8b54e4f00fb000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c010d0000400161c40a00020f0a0002020800a8b44e4f00fc000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c010e0000400161c30a00020f0a0002020800a8b34e4f00fd000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c010f0000400161c20a00020f0a0002020800a8b24e4f00fe000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01100000400161c10a00020f0a0002020800a8b14e4f00ff000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01110000400161c00a00020f0a0002020800a8b04e4f0100000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01120000400161bf0a00020f0a0002020800a8af4e4f0101000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000068011300004006616d0a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01140000400161bd0a00020f0a0002020800a8ae4e4f0102000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01150000400161bc0a00020f0a0002020800a8ad4e4f0103000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01160000400161bb0a00020f0a0002020800a8ac4e4f0104000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01170000400161ba0a00020f0a0002020800a8ab4e4f0105000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01180000400161b90a00020f0a0002020800a8aa4e4f0106000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01190000400161b80a00020f0a0002020800a8a94e4f0107000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c011a0000400161b70a00020f0a0002020800a8a84e4f0108000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c011b0000400161b60a00020f0a0002020800a8a74e4f0109000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c011c0000400161b50a00020f0a0002020800a8a64e4f010a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c011d0000400161b40a00020f0a0002020800a8a54e4f010b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c011e0000400161b30a00020f0a0002020800a8a44e4f010c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c011f0000400161b20a00020f0a0002020800a8a34e4f010d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01200000400161b10a00020f0a0002020800a8a24e4f010e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01210000400161b00a00020f0a0002020800a8a14e4f010f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01220000400161af0a00020f0a0002020800a8a04e4f0110000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01230000400161ae0a00020f0a0002020800a89f4e4f0111000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01240000400161ad0a00020f0a0002020800a89e4e4f0112000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01250000400161ac0a00020f0a0002020800a89d4e4f0113000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01260000400161ab0a00020f0a0002020800a89c4e4f0114000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01270000400161aa0a00020f0a0002020800a89b4e4f0115000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01280000400161a90a00020f0a0002020800a89a4e4f0116000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01290000400161a80a00020f0a0002020800a8994e4f0117000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c012a0000400161a70a00020f0a0002020800a8984e4f0118000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c012b0000400161a60a00020f0a0002020800a8974e4f0119000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c012c0000400161a50a00020f0a0002020800a8964e4f011a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000068012d0000400661530a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c012e0000400161a30a00020f0a0002020800a8954e4f011b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c012f0000400161a20a00020f0a0002020800a8944e4f011c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01300000400161a10a00020f0a0002020800a8934e4f011d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01310000400161a00a00020f0a0002020800a8924e4f011e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013200004001619f0a00020f0a0002020800a8914e4f011f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013300004001619e0a00020f0a0002020800a8904e4f0120000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013400004001619d0a00020f0a0002020800a88f4e4f0121000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013500004001619c0a00020f0a0002020800a88e4e4f0122000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013600004001619b0a00020f0a0002020800a88d4e4f0123000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013700004001619a0a00020f0a0002020800a88c4e4f0124000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01380000400161990a00020f0a0002020800a88b4e4f0125000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01390000400161980a00020f0a0002020800a88a4e4f0126000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013a0000400161970a00020f0a0002020800a8894e4f0127000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013b0000400161960a00020f0a0002020800a8884e4f0128000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013c0000400161950a00020f0a0002020800a8874e4f0129000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013d0000400161940a00020f0a0002020800a8864e4f012a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013e0000400161930a00020f0a0002020800a8854e4f012b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c013f0000400161920a00020f0a0002020800a8844e4f012c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01400000400161910a00020f0a0002020800a8834e4f012d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01410000400161900a00020f0a0002020800a8824e4f012e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014200004001618f0a00020f0a0002020800a8814e4f012f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014300004001618e0a00020f0a0002020800a8804e4f0130000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014400004001618d0a00020f0a0002020800a87f4e4f0131000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014500004001618c0a00020f0a0002020800a87e4e4f0132000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014600004001618b0a00020f0a0002020800a87d4e4f0133000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500006801470000400661390a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01480000400161890a00020f0a0002020800a87c4e4f0134000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01490000400161880a00020f0a0002020800a87b4e4f0135000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014a0000400161870a00020f0a0002020800a87a4e4f0136000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014b0000400161860a00020f0a0002020800a8794e4f0137000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014c0000400161850a00020f0a0002020800a8784e4f0138000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014d0000400161840a00020f0a0002020800a8774e4f0139000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014e0000400161830a00020f0a0002020800a8764e4f013a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c014f0000400161820a00020f0a0002020800a8754e4f013b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01500000400161810a00020f0a0002020800a8744e4f013c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01510000400161800a00020f0a0002020800a8734e4f013d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015200004001617f0a00020f0a0002020800a8724e4f013e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015300004001617e0a00020f0a0002020800a8714e4f013f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015400004001617d0a00020f0a0002020800a8704e4f0140000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015500004001617c0a00020f0a0002020800a86f4e4f0141000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015600004001617b0a00020f0a0002020800a86e4e4f0142000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015700004001617a0a00020f0a0002020800a86d4e4f0143000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01580000400161790a00020f0a0002020800a86c4e4f0144000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01590000400161780a00020f0a0002020800a86b4e4f0145000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015a0000400161770a00020f0a0002020800a86a4e4f0146000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015b0000400161760a00020f0a0002020800a8694e4f0147000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015c0000400161750a00020f0a0002020800a8684e4f0148000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015d0000400161740a00020f0a0002020800a8674e4f0149000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015e0000400161730a00020f0a0002020800a8664e4f014a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c015f0000400161720a00020f0a0002020800a8654e4f014b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01600000400161710a00020f0a0002020800a8644e4f014c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000068016100004006611f0a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016200004001616f0a00020f0a0002020800a8634e4f014d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016300004001616e0a00020f0a0002020800a8624e4f014e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016400004001616d0a00020f0a0002020800a8614e4f014f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016500004001616c0a00020f0a0002020800a8604e4f0150000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016600004001616b0a00020f0a0002020800a85f4e4f0151000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016700004001616a0a00020f0a0002020800a85e4e4f0152000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01680000400161690a00020f0a0002020800a85d4e4f0153000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01690000400161680a00020f0a0002020800a85c4e4f0154000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016a0000400161670a00020f0a0002020800a85b4e4f0155000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016b0000400161660a00020f0a0002020800a85a4e4f0156000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016c0000400161650a00020f0a0002020800a8594e4f0157000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016d0000400161640a00020f0a0002020800a8584e4f0158000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016e0000400161630a00020f0a0002020800a8574e4f0159000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c016f0000400161620a00020f0a0002020800a8564e4f015a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01700000400161610a00020f0a0002020800a8554e4f015b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01710000400161600a00020f0a0002020800a8544e4f015c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017200004001615f0a00020f0a0002020800a8534e4f015d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017300004001615e0a00020f0a0002020800a8524e4f015e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017400004001615d0a00020f0a0002020800a8514e4f015f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017500004001615c0a00020f0a0002020800a8504e4f0160000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017600004001615b0a00020f0a0002020800a84f4e4f0161000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017700004001615a0a00020f0a0002020800a84e4e4f0162000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01780000400161590a00020f0a0002020800a84d4e4f0163000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01790000400161580a00020f0a0002020800a84c4e4f0164000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017a0000400161570a00020f0a0002020800a84b4e4f0165000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a000299525400123456080045000068017b0000400661050a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017c0000400161550a00020f0a0002020800a84a4e4f0166000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017d0000400161540a00020f0a0002020800a8494e4f0167000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017e0000400161530a00020f0a0002020800a8484e4f0168000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c017f0000400161520a00020f0a0002020800a8474e4f0169000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01800000400161510a00020f0a0002020800a8464e4f016a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01810000400161500a00020f0a0002020800a8454e4f016b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018200004001614f0a00020f0a0002020800a8444e4f016c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018300004001614e0a00020f0a0002020800a8434e4f016d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018400004001614d0a00020f0a0002020800a8424e4f016e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018500004001614c0a00020f0a0002020800a8414e4f016f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018600004001614b0a00020f0a0002020800a8404e4f0170000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018700004001614a0a00020f0a0002020800a83f4e4f0171000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01880000400161490a00020f0a0002020800a83e4e4f0172000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01890000400161480a00020f0a0002020800a83d4e4f0173000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018a0000400161470a00020f0a0002020800a83c4e4f0174000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018b0000400161460a00020f0a0002020800a83b4e4f0175000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018c0000400161450a00020f0a0002020800a83a4e4f0176000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018d0000400161440a00020f0a0002020800a8394e4f0177000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018e0000400161430a00020f0a0002020800a8384e4f0178000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c018f0000400161420a00020f0a0002020800a8374e4f0179000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01900000400161410a00020f0a0002020800a8364e4f017a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01910000400161400a00020f0a0002020800a8354e4f017b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019200004001613f0a00020f0a0002020800a8344e4f017c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019300004001613e0a00020f0a0002020800a8334e4f017d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019400004001613d0a00020f0a0002020800a8324e4f017e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500006801950000400660eb0a00020f0a00020200079c42000c5e2900000259501900006f990000f1f8040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f9050c131a21282f363d444b525960676e757c838a91989fa6adb4{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019600004001613b0a00020f0a0002020800a8314e4f017f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019700004001613a0a00020f0a0002020800a8304e4f0180000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01980000400161390a00020f0a0002020800a82f4e4f0181000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01990000400161380a00020f0a0002020800a82e4e4f0182000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019a0000400161370a00020f0a0002020800a82d4e4f0183000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019b0000400161360a00020f0a0002020800a82c4e4f0184000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019c0000400161350a00020f0a0002020800a82b4e4f0185000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019d0000400161340a00020f0a0002020800a82a4e4f0186000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019e0000400161330a00020f0a0002020800a8294e4f0187000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c019f0000400161320a00020f0a0002020800a8284e4f0188000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01a00000400161310a00020f0a0002020800a8274e4f0189000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01a10000400161300a00020f0a0002020800a8264e4f018a000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01a200004001612f0a00020f0a0002020800a8254e4f018b000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01a300004001612e0a00020f0a0002020800a8244e4f018c000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01a400004001612d0a00020f0a0002020800a8234e4f018d000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01a500004001612c0a00020f0a0002020800a8224e4f018e000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01a600004001612b0a00020f0a0002020800a8214e4f018f000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01a700004001612a0a00020f0a0002020800a8204e4f0190000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01a80000400161290a00020f0a0002020800a81f4e4f0191000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01a90000400161280a00020f0a0002020800a81e4e4f0192000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01aa0000400161270a00020f0a0002020800a81d4e4f0193000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01ab0000400161260a00020f0a0002020800a81c4e4f0194000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01ac0000400161250a00020f0a0002020800a81b4e4f0195000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01ad0000400161240a00020f0a0002020800a81a4e4f0196000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01ae0000400161230a00020f0a0002020800a8194e4f0197000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002801af0000400661110a00020f0a00020200079c42000c5e6a00000000500400009d100000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002c01b000004006610c0a00020f0a00020200079c44003e10ac0000002b601204b0cdf50000020405b40000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01b10000400161200a00020f0a0002020800a8184e4f0198000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500003201b20000400661040a00020f0a00020200079c44003e10ad0000003550180000161400006c61737420776f726473{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002801b300004006610d0a00020f0a00020200079c44003e10b70000003650100000ea4d0000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002801b400004006610c0a00020f0a00020200079c44003e10b70000003650110000ea4c0000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500001c01b500004001611c0a00020f0a0002020800a8174e4f0199000000000000000000000000000000000000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002c01b60000400661060a00020f0a00020200079c47003e418000001b59601205b480ec0000020405b40000{{$}}
// CHECK-NEXT: tx 52550a00029952540012345608004500002b01b70000400661060a00020f0a00020200079c47003e418100001b5d50190000d6d30000627965000000{{$}}
// CHECK-NEXT: frame 89 dropped 4{{$}}
// CHECK-NEXT: arp 7 dropped 2{{$}}
// CHECK-NEXT: ip 78 dropped 8{{$}}
// CHECK-NEXT: icmp 15 dropped 5{{$}}
// CHECK-NEXT: udp 7 dropped 4{{$}}
// CHECK-NEXT: tcp 48{{$}}
// CHECK-NEXT: tcp checksum 3{{$}}
// CHECK-NEXT: tcp no connection 10{{$}}
// CHECK-NEXT: tcp out of order 12{{$}}
// CHECK-NEXT: tcp sent 46{{$}}
// CHECK-NEXT: tcp retransmitted 14{{$}}
// CHECK-NEXT: tcp opened 5{{$}}
// CHECK-NEXT: tcp closed 3{{$}}
// CHECK-NEXT: tcp reset 2{{$}}
// CHECK-NEXT: ipout 467 dropped 28{{$}}
// CHECK-NEXT: tx 443{{$}}
// CHECK-NOT: {{.}}

!packet_port = !mach.receive<2048, [i8]>
!frame = !mach.send<2048, [i8], @frame>
!arp = !mach.send<2048, [i8], @arp>
!ip = !mach.send<2048, [i8], @ip>
!icmp = !mach.send<2048, [i8], @icmp>
!udp = !mach.send<2048, [i8], @udp>
!tcp = !mach.send<2048, [i8], @tcp>
!ipout = !mach.send<2048, [i8], @ipout>
!wait = !mach.send<2048, [i8]>
!pending = !mach.send<2048, [i8], @pending>
!transmit = !mach.send<2048, [i8], @transmit>
!tick_port = !mach.receive<1, [i32]>
!tick = !mach.send<1, [i32], @ping>
!tcp_tick = !mach.send<1, [i32], @tcp_timer>
!count_port = !mach.receive<1, [i32]>
!count = !mach.send<1, [i32]>
!reply_port = !mach.receive<1, [i32, i32]>
!reply = !mach.send<1, [i32, i32], @pong>
!console_port = !mach.receive<64, [i8]>
!console = !mach.send<64, [i8], @console>
!bindings = !trikeshed.lane<ring 16, i32, i64>
!pings = !trikeshed.lane<ring 16, i32>
!register = !trikeshed.lane<ring 1, i32>
!held = !trikeshed.lane<ring 2048, i8>
!text = !trikeshed.series<i8>
!prefixes = !trikeshed.series<i64>
!gateways = !trikeshed.series<i32>

// the routes, in key order: a prefix is how many bits are fixed, above the 32 bits of the address with the rest zero;
// and each one's gateway, 0 where the destination is on the link.  0.0.0.0/0 through 10.0.2.2; 10.0.2.0/24, on the
// link; 10.0.2.96/30 through 10.0.2.2
memref.global "private" constant @route_prefixes : memref<3xi64> = dense<[0, 0x180a000200, 0x1e0a000260]>
memref.global "private" constant @route_gateways : memref<3xi32> = dense<[0x0a000202, 0, 0x0a000202]>

// the console's words, end to end: "frame ", "arp ", "ip ", "icmp ", "udp ", "tcp ", "ipout ", "tx ", " dropped ",
// "pong ", "checksum ", "no connection ", "out of order ", "sent ", "retransmitted ", "opened ", "closed " and
// "reset ", which start at 0, 6, 10, 13, 18, 22, 26, 32, 35, 44, 49, 58, 72, 85, 90, 104, 111 and 118
memref.global "private" constant @words : memref<124xi8> = dense<[
  102, 114, 97, 109, 101, 32, 97, 114, 112, 32, 105, 112, 32, 105, 99, 109, 112, 32, 117, 100, 112, 32, 116, 99, 112,
  32, 105, 112, 111, 117, 116, 32, 116, 120, 32, 32, 100, 114, 111, 112, 112, 101, 100, 32, 112, 111, 110, 103, 32, 99,
  104, 101, 99, 107, 115, 117, 109, 32, 110, 111, 32, 99, 111, 110, 110, 101, 99, 116, 105, 111, 110, 32, 111, 117, 116,
  32, 111, 102, 32, 111, 114, 100, 101, 114, 32, 115, 101, 110, 116, 32, 114, 101, 116, 114, 97, 110, 115, 109, 105,
  116, 116, 101, 100, 32, 111, 112, 101, 110, 101, 100, 32, 99, 108, 111, 115, 101, 100, 32, 114, 101, 115, 101, 116,
  32]>

// the next tick.  A hosted run's clock ticks whenever it is asked; a booted kernel's sleeps until the timer interrupts
func.func @await() -> i64 attributes { llvm.linkage = #llvm.linkage<weak> } {
  %one = arith.constant 1 : i64
  return %one : i64
}

// how many turns the stack takes before it shows its counts.  A hosted run's are the script's; a boot may link a count
// of its own in this one's place (utils/mach/Makefile's TURNS)
func.func @turns() -> i64 attributes { llvm.linkage = #llvm.linkage<weak> } {
  %script = arith.constant 1636 : i64
  return %script : i64
}

// a byte of a packet, as a number
func.func private @u8(%packet: !packet_port, %at: index) -> i32 {
  %byte = mach.msg_receive %packet[%at] : !packet_port -> i8
  %v = arith.extui %byte : i8 to i32
  return %v : i32
}

// a field of 16 bits, the high byte first, as every field of these packets is
func.func private @be16(%packet: !packet_port, %at: index) -> i32 {
  %c1 = arith.constant 1 : index
  %c8 = arith.constant 8 : i32
  %next = arith.addi %at, %c1 : index
  %high = func.call @u8(%packet, %at) : (!packet_port, index) -> i32
  %low = func.call @u8(%packet, %next) : (!packet_port, index) -> i32
  %up = arith.shli %high, %c8 : i32
  %v = arith.ori %up, %low : i32
  return %v : i32
}

// a field of 32 bits: an IPv4 address
func.func private @be32(%packet: !packet_port, %at: index) -> i32 {
  %c2 = arith.constant 2 : index
  %c16 = arith.constant 16 : i32
  %next = arith.addi %at, %c2 : index
  %high = func.call @be16(%packet, %at) : (!packet_port, index) -> i32
  %low = func.call @be16(%packet, %next) : (!packet_port, index) -> i32
  %up = arith.shli %high, %c16 : i32
  %v = arith.ori %up, %low : i32
  return %v : i32
}

// a field of 48 bits: a MAC
func.func private @be48(%packet: !packet_port, %at: index) -> i64 {
  %c2 = arith.constant 2 : index
  %c32 = arith.constant 32 : i64
  %next = arith.addi %at, %c2 : index
  %high = func.call @be16(%packet, %at) : (!packet_port, index) -> i32
  %low = func.call @be32(%packet, %next) : (!packet_port, index) -> i32
  %high64 = arith.extui %high : i32 to i64
  %low64 = arith.extui %low : i32 to i64
  %up = arith.shli %high64, %c32 : i64
  %v = arith.ori %up, %low64 : i64
  return %v : i64
}

// RFC 1071's sum over the bytes from one index up to another: 16-bit words added, an odd last byte padded with zero
// on the right, the carries not yet folded
func.func private @sum(%packet: !packet_port, %from: index, %to: index) -> i32 {
  %c1 = arith.constant 1 : index
  %c2 = arith.constant 2 : index
  %c8 = arith.constant 8 : i32
  %zero = arith.constant 0 : i32
  %sum = scf.for %k = %from to %to step %c2 iter_args(%acc = %zero) -> (i32) {
    %high = func.call @u8(%packet, %k) : (!packet_port, index) -> i32
    %next = arith.addi %k, %c1 : index
    %paired = arith.cmpi ult, %next, %to : index
    %low = scf.if %paired -> (i32) {
      %byte = func.call @u8(%packet, %next) : (!packet_port, index) -> i32
      scf.yield %byte : i32
    } else {
      scf.yield %zero : i32
    }
    %up = arith.shli %high, %c8 : i32
    %word = arith.ori %up, %low : i32
    %more = arith.addi %acc, %word : i32
    scf.yield %more : i32
  }
  return %sum : i32
}

// the two 16-bit words of an address, added: its part of a sum
func.func private @sum32(%address: i32) -> i32 {
  %c16 = arith.constant 16 : i32
  %ones = arith.constant 0xffff : i32
  %high = arith.shrui %address, %c16 : i32
  %low = arith.andi %address, %ones : i32
  %both = arith.addi %high, %low : i32
  return %both : i32
}

// RFC 1071's checksum of a sum: the carries folded back in, and the complement
func.func private @checksum(%sum: i32) -> i32 {
  %c16 = arith.constant 16 : i32
  %ones = arith.constant 0xffff : i32
  %carried = arith.shrui %sum, %c16 : i32
  %kept = arith.andi %sum, %ones : i32
  %once = arith.addi %carried, %kept : i32
  %carried_again = arith.shrui %once, %c16 : i32
  %kept_again = arith.andi %once, %ones : i32
  %twice = arith.addi %carried_again, %kept_again : i32
  %check = arith.xori %twice, %ones : i32
  return %check : i32
}

// a register's value: the row it holds, 0 before the first
func.func private @last(%register: !register) -> i32 {
  %c0 = arith.constant 0 : index
  %rows = trikeshed.size %register : !register
  %written = arith.cmpi ne, %rows, %c0 : index
  %v = scf.if %written -> (i32) {
    %kept = trikeshed.at %register[%c0] : !register, index -> i32
    scf.yield %kept : i32
  } else {
    %zero = arith.constant 0 : i32
    scf.yield %zero : i32
  }
  return %v : i32
}

// the MAC bound to an address: of the bindings that name it the newest, and -1 where none does
func.func private @resolve(%bindings: !bindings, %address: i32) -> i64 {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %none = arith.constant -1 : i64
  %addresses = trikeshed.take %bindings[%c0] : !bindings -> !trikeshed.lane<ring 16, i32>
  %macs = trikeshed.take %bindings[%c1] : !bindings -> !trikeshed.lane<ring 16, i64>
  %held = trikeshed.size %bindings : !bindings
  %mac = scf.for %k = %c0 to %held step %c1 iter_args(%found = %none) -> (i64) {
    %bound = trikeshed.at %addresses[%k] : !trikeshed.lane<ring 16, i32>, index -> i32
    %to = trikeshed.at %macs[%k] : !trikeshed.lane<ring 16, i64>, index -> i64
    %named = arith.cmpi eq, %bound, %address : i32
    %newest = arith.select %named, %to, %found : i64
    scf.yield %newest : i64
  }
  return %mac : i64
}

// the next hop to a destination, and 0 where no route holds it.  The routes are concentric subnets, and the walk goes
// outward from the snuggest that could hold the destination, the host alone, to the largest, everything: the free bits
// are counted from none to 32, one more at each step, and the first subnet the table holds is the route
func.func private @route(%to: i32) -> i32 {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c33 = arith.constant 33 : index
  %none = arith.constant -1 : index
  %c32 = arith.constant 32 : i64
  %every_bit = arith.constant 0xffffffff : i64
  %on_link = arith.constant 0 : i32
  %prefix_cells = memref.get_global @route_prefixes : memref<3xi64>
  %gateway_cells = memref.get_global @route_gateways : memref<3xi32>
  %prefixes = trikeshed.text %prefix_cells : memref<3xi64> -> !prefixes
  %gateways = trikeshed.text %gateway_cells : memref<3xi32> -> !gateways
  %to64 = arith.extui %to : i32 to i64
  %row = scf.for %free = %c0 to %c33 step %c1 iter_args(%found = %none) -> (index) {
    %sought = arith.cmpi slt, %found, %c0 : index
    %next = scf.if %sought -> (index) {
      %free64 = arith.index_cast %free : index to i64
      %fixed = arith.subi %c32, %free64 : i64
      %shifted = arith.shli %every_bit, %free64 : i64
      %mask = arith.andi %shifted, %every_bit : i64
      %subnet = arith.andi %to64, %mask : i64
      %up = arith.shli %fixed, %c32 : i64
      %key = arith.ori %up, %subnet : i64
      %at = trikeshed.bisect %prefixes, %key : !prefixes, i64 -> index
      scf.yield %at : index
    } else {
      scf.yield %found : index
    }
    scf.yield %next : index
  }
  %routed = arith.cmpi sge, %row, %c0 : index
  %hop = scf.if %routed -> (i32) {
    %gateway = trikeshed.at %gateways[%row] : !gateways, index -> i32
    %direct = arith.cmpi eq, %gateway, %on_link : i32
    %through = arith.select %direct, %to, %gateway : i32
    scf.yield %through : i32
  } else {
    scf.yield %on_link : i32
  }
  return %hop : i32
}

// a count's decimal digits to the console: the power of ten of its first digit, then each digit down from it
func.func private @number(%console: !console, %v: i64) {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c10 = arith.constant 10 : i64
  %zero = arith.constant 48 : i8
  %first = scf.while (%power = %c1) : (i64) -> i64 {
    %above = arith.divui %v, %power : i64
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
    %above = arith.divui %v, %power : i64
    %digit = arith.remui %above, %c10 : i64
    %digit8 = arith.trunci %digit : i64 to i8
    %char = arith.addi %digit8, %zero : i8
    %row = mach.msg_send %console, %char : !console, i8
    %next = arith.divui %power, %c10 : i64
    scf.yield %next : i64
  }
  return
}

// one of the console's words, by where it starts and where the next one does
func.func private @say(%console: !console, %from: index, %to: index) {
  %c1 = arith.constant 1 : index
  %cells = memref.get_global @words : memref<124xi8>
  %words = trikeshed.text %cells : memref<124xi8> -> !text
  scf.for %k = %from to %to step %c1 {
    %char = trikeshed.at %words[%k] : !text, index -> i8
    %row = mach.msg_send %console, %char : !console, i8
  }
  return
}

// a word and a count: every row a journal was sent, the ones it let go and the one it holds
func.func private @show(%console: !console, %from: index, %to: index, %journal: !count_port) {
  func.call @say(%console, %from, %to) : (!console, index, index) -> ()
  %gone = mach.seqno %journal : !count_port
  %kept = mach.msgcount %journal : !count_port
  %sent = arith.addi %gone, %kept : index
  %sent64 = arith.index_cast %sent : index to i64
  func.call @number(%console, %sent64) : (!console, i64) -> ()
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

// 16 bits to the transmit port, the high byte first
func.func private @tx16(%tx: !transmit, %v: i32) {
  %c8 = arith.constant 8 : i32
  %up = arith.shrui %v, %c8 : i32
  %high = arith.trunci %up : i32 to i8
  %low = arith.trunci %v : i32 to i8
  %a = mach.msg_send %tx, %high : !transmit, i8
  %b = mach.msg_send %tx, %low : !transmit, i8
  return
}

// 32 bits to the transmit port: an IPv4 address
func.func private @tx32(%tx: !transmit, %v: i32) {
  %c16 = arith.constant 16 : i32
  %high = arith.shrui %v, %c16 : i32
  func.call @tx16(%tx, %high) : (!transmit, i32) -> ()
  func.call @tx16(%tx, %v) : (!transmit, i32) -> ()
  return
}

// 48 bits to the transmit port: a MAC
func.func private @tx48(%tx: !transmit, %v: i64) {
  %c32 = arith.constant 32 : i64
  %up = arith.shrui %v, %c32 : i64
  %high = arith.trunci %up : i64 to i32
  %low = arith.trunci %v : i64 to i32
  func.call @tx16(%tx, %high) : (!transmit, i32) -> ()
  func.call @tx32(%tx, %low) : (!transmit, i32) -> ()
  return
}

// an Ethernet II header to the transmit port: who the frame is for, who it is from, and its type
func.func private @ethernet(%tx: !transmit, %to: i64, %from: i64, %type: i32) {
  func.call @tx48(%tx, %to) : (!transmit, i64) -> ()
  func.call @tx48(%tx, %from) : (!transmit, i64) -> ()
  func.call @tx16(%tx, %type) : (!transmit, i32) -> ()
  return
}

// an ARP packet for Ethernet and IPv4 (RFC 826), sent as a frame: who the frame is for, the operation, then the
// sender's MAC and address and the target's
func.func private @arp_frame(%tx: !transmit, %to: i64, %operation: i32, %sha: i64, %spa: i32, %tha: i64, %tpa: i32) {
  %arp_type = arith.constant 0x0806 : i32
  %ethernet = arith.constant 1 : i32
  %ipv4 = arith.constant 0x0800 : i32
  %sizes = arith.constant 0x0604 : i32
  func.call @ethernet(%tx, %to, %sha, %arp_type) : (!transmit, i64, i64, i32) -> ()
  func.call @tx16(%tx, %ethernet) : (!transmit, i32) -> ()
  func.call @tx16(%tx, %ipv4) : (!transmit, i32) -> ()
  func.call @tx16(%tx, %sizes) : (!transmit, i32) -> ()
  func.call @tx16(%tx, %operation) : (!transmit, i32) -> ()
  func.call @tx48(%tx, %sha) : (!transmit, i64) -> ()
  func.call @tx32(%tx, %spa) : (!transmit, i32) -> ()
  func.call @tx48(%tx, %tha) : (!transmit, i64) -> ()
  func.call @tx32(%tx, %tpa) : (!transmit, i32) -> ()
  %went = mach.flush %tx : !transmit
  return
}

// 16 bits to @ipout's port, the high byte first
func.func private @out16(%ipout: !ipout, %v: i32) {
  %c8 = arith.constant 8 : i32
  %up = arith.shrui %v, %c8 : i32
  %high = arith.trunci %up : i32 to i8
  %low = arith.trunci %v : i32 to i8
  %a = mach.msg_send %ipout, %high : !ipout, i8
  %b = mach.msg_send %ipout, %low : !ipout, i8
  return
}

// what a request to @ipout opens with: the destination and the protocol.  The bytes the datagram is to carry follow
func.func private @lead(%ipout: !ipout, %to: i32, %protocol: i32) {
  %c16 = arith.constant 16 : i32
  %high = arith.shrui %to, %c16 : i32
  %protocol8 = arith.trunci %protocol : i32 to i8
  func.call @out16(%ipout, %high) : (!ipout, i32) -> ()
  func.call @out16(%ipout, %to) : (!ipout, i32) -> ()
  %row = mach.msg_send %ipout, %protocol8 : !ipout, i8
  return
}

// Ethernet II, received: a frame is taken when it is for this interface's MAC or for everyone and has something after
// its header of 14 bytes, and what follows the header goes to the service of its type.  Any other is dropped
func.func private @frame(%port: !packet_port, %arp: !arp, %ip: !ip, %mac: i64, %seen: !count, %dropped: !count) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c12 = arith.constant 12 : index
  %c14 = arith.constant 14 : index
  %everyone = arith.constant 0xffffffffffff : i64
  %arp_type = arith.constant 0x0806 : i32
  %ip_type = arith.constant 0x0800 : i32
  %no_type = arith.constant 0 : i32
  %true = arith.constant true
  %held = mach.msgcount %port : !packet_port
  %length = arith.index_cast %held : index to i32
  %counted = mach.msg_send %seen, %length : !count, i32
  %whole = arith.cmpi ugt, %held, %c14 : index
  // the type of a frame that is taken, 0 of one that is not
  %type = scf.if %whole -> (i32) {
    %to = func.call @be48(%port, %c0) : (!packet_port, index) -> i64
    %to_us = arith.cmpi eq, %to, %mac : i64
    %to_all = arith.cmpi eq, %to, %everyone : i64
    %taken = arith.ori %to_us, %to_all : i1
    %stated = func.call @be16(%port, %c12) : (!packet_port, index) -> i32
    %kept = arith.select %taken, %stated, %no_type : i32
    scf.yield %kept : i32
  } else {
    scf.yield %no_type : i32
  }
  %is_arp = arith.cmpi eq, %type, %arp_type : i32
  scf.if %is_arp {
    scf.for %k = %c14 to %held step %c1 {
      %byte = mach.msg_receive %port[%k] : !packet_port -> i8
      %row = mach.msg_send %arp, %byte : !arp, i8
    }
    %went = mach.flush %arp : !arp
  }
  %is_ip = arith.cmpi eq, %type, %ip_type : i32
  scf.if %is_ip {
    scf.for %k = %c14 to %held step %c1 {
      %byte = mach.msg_receive %port[%k] : !packet_port -> i8
      %row = mach.msg_send %ip, %byte : !ip, i8
    }
    %went = mach.flush %ip : !ip
  }
  %handed = arith.ori %is_arp, %is_ip : i1
  %lost = arith.xori %handed, %true : i1
  scf.if %lost {
    %noted = mach.msg_send %dropped, %length : !count, i32
  }
  return
}

// ARP (RFC 826).  A packet that is not Ethernet's and IPv4's (hardware 1, protocol 0x0800, addresses of 6 and 4 bytes)
// is dropped.  Of one whose sender has an address: a sender the bindings already name is bound to the MAC it now
// gives; and where the target is our address, a sender they do not name is added, and a request (operation 1) is
// answered with a reply (2) to the sender's MAC.  A binding is learned by appending it, and only when it says
// something new, so the ring holds the last 16 learned
func.func private @arp(%port: !packet_port, %tx: !transmit, %bindings: !bindings, %mac: i64, %address: i32,
                       %seen: !count, %dropped: !count) {
  %c0 = arith.constant 0 : index
  %c4 = arith.constant 4 : index
  %c6 = arith.constant 6 : index
  %c8 = arith.constant 8 : index
  %c14 = arith.constant 14 : index
  %c24 = arith.constant 24 : index
  %c28 = arith.constant 28 : index
  %ethernet_ipv4 = arith.constant 0x00010800 : i32
  %sizes_6_4 = arith.constant 0x0604 : i32
  %request = arith.constant 1 : i32
  %reply = arith.constant 2 : i32
  %no_address = arith.constant 0 : i32
  %none = arith.constant -1 : i64
  %false = arith.constant false
  %held = mach.msgcount %port : !packet_port
  %length = arith.index_cast %held : index to i32
  %counted = mach.msg_send %seen, %length : !count, i32
  %whole = arith.cmpi uge, %held, %c28 : index
  %valid = scf.if %whole -> (i1) {
    %kinds = func.call @be32(%port, %c0) : (!packet_port, index) -> i32
    %sizes = func.call @be16(%port, %c4) : (!packet_port, index) -> i32
    %kinds_fit = arith.cmpi eq, %kinds, %ethernet_ipv4 : i32
    %sizes_fit = arith.cmpi eq, %sizes, %sizes_6_4 : i32
    %both = arith.andi %kinds_fit, %sizes_fit : i1
    scf.yield %both : i1
  } else {
    scf.yield %false : i1
  }
  scf.if %valid {
    %operation = func.call @be16(%port, %c6) : (!packet_port, index) -> i32
    %sha = func.call @be48(%port, %c8) : (!packet_port, index) -> i64
    %spa = func.call @be32(%port, %c14) : (!packet_port, index) -> i32
    %tpa = func.call @be32(%port, %c24) : (!packet_port, index) -> i32
    %sender = arith.cmpi ne, %spa, %no_address : i32
    scf.if %sender {
      %known = func.call @resolve(%bindings, %spa) : (!bindings, i32) -> i64
      %news = arith.cmpi ne, %known, %sha : i64
      %named = arith.cmpi ne, %known, %none : i64
      %ours = arith.cmpi eq, %tpa, %address : i32
      %wanted = arith.ori %named, %ours : i1
      %learn = arith.andi %news, %wanted : i1
      scf.if %learn {
        %row = trikeshed.append %bindings, %spa, %sha : !bindings, i32, i64 -> index
      }
      %asked = arith.cmpi eq, %operation, %request : i32
      %answer = arith.andi %ours, %asked : i1
      scf.if %answer {
        func.call @arp_frame(%tx, %sha, %reply, %mac, %address, %sha, %spa)
            : (!transmit, i64, i32, i64, i32, i64, i32) -> ()
      }
    }
  } else {
    %noted = mach.msg_send %dropped, %length : !count, i32
  }
  return
}

// how long a datagram's header is: the low four bits of its first byte, in words of 32 bits
func.func private @header(%port: !packet_port) -> index {
  %c0 = arith.constant 0 : index
  %low_four = arith.constant 15 : i32
  %two = arith.constant 2 : i32
  %first = func.call @u8(%port, %c0) : (!packet_port, index) -> i32
  %words = arith.andi %first, %low_four : i32
  %bytes = arith.shli %words, %two : i32
  %header = arith.index_cast %bytes : i32 to index
  return %header : index
}

// the total length of the IPv4 datagram a port holds, where its header is one this stack takes (RFC 791: version 4, a
// header of five words or more, the header's checksum good, a total length that covers the header and has all
// arrived), and 0 where it is not
func.func private @datagram(%port: !packet_port) -> index {
  %c0 = arith.constant 0 : index
  %c2 = arith.constant 2 : index
  %c20 = arith.constant 20 : index
  %four = arith.constant 4 : i32
  %good = arith.constant 0 : i32
  %held = mach.msgcount %port : !packet_port
  %whole = arith.cmpi uge, %held, %c20 : index
  %total = scf.if %whole -> (index) {
    %first = func.call @u8(%port, %c0) : (!packet_port, index) -> i32
    %version = arith.shrui %first, %four : i32
    %header = func.call @header(%port) : (!packet_port) -> index
    %stated32 = func.call @be16(%port, %c2) : (!packet_port, index) -> i32
    %stated = arith.index_cast %stated32 : i32 to index
    %v4 = arith.cmpi eq, %version, %four : i32
    %long = arith.cmpi uge, %header, %c20 : index
    %covers = arith.cmpi ule, %header, %stated : index
    %arrived = arith.cmpi ule, %stated, %held : index
    %ours = arith.andi %v4, %long : i1
    %sized = arith.andi %covers, %arrived : i1
    %shaped = arith.andi %ours, %sized : i1
    %checked = scf.if %shaped -> (index) {
      %sum = func.call @sum(%port, %c0, %header) : (!packet_port, index, index) -> i32
      %check = func.call @checksum(%sum) : (i32) -> i32
      %sound = arith.cmpi eq, %check, %good : i32
      %taken = arith.select %sound, %stated, %c0 : index
      scf.yield %taken : index
    } else {
      scf.yield %c0 : index
    }
    scf.yield %checked : index
  } else {
    scf.yield %c0 : index
  }
  return %total : index
}

// IPv4 (RFC 791), received.  A datagram whose header is taken, whose destination is this interface's address, the
// subnet's broadcast or 255.255.255.255, and which is whole (no more fragments, offset 0) goes, cut to its total
// length, to the service of its protocol: its options are skipped by whoever reads it.  Any other is dropped: nothing
// is forwarded and no fragment is kept
func.func private @ip(%port: !packet_port, %icmp: !icmp, %udp: !udp, %tcp: !tcp, %address: i32, %bits: i32,
                      %seen: !count, %dropped: !count) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c6 = arith.constant 6 : index
  %c9 = arith.constant 9 : index
  %c16 = arith.constant 16 : index
  %every_bit = arith.constant 0xffffffff : i64
  %everyone = arith.constant -1 : i32
  %fragment_bits = arith.constant 0x3fff : i32
  %no_piece = arith.constant 0 : i32
  %no_protocol = arith.constant 0 : i32
  %icmp_protocol = arith.constant 1 : i32
  %tcp_protocol = arith.constant 6 : i32
  %udp_protocol = arith.constant 17 : i32
  %true = arith.constant true
  %held = mach.msgcount %port : !packet_port
  %length = arith.index_cast %held : index to i32
  %counted = mach.msg_send %seen, %length : !count, i32
  %total = func.call @datagram(%port) : (!packet_port) -> index
  %taken = arith.cmpi ne, %total, %c0 : index
  // the protocol of a datagram that is delivered here, 0 of one that is not
  %protocol = scf.if %taken -> (i32) {
    %to = func.call @be32(%port, %c16) : (!packet_port, index) -> i32
    %bits64 = arith.extui %bits : i32 to i64
    %free64 = arith.shrui %every_bit, %bits64 : i64
    %free = arith.trunci %free64 : i64 to i32
    %broadcast = arith.ori %address, %free : i32
    %to_us = arith.cmpi eq, %to, %address : i32
    %to_subnet = arith.cmpi eq, %to, %broadcast : i32
    %to_all = arith.cmpi eq, %to, %everyone : i32
    %to_either = arith.ori %to_us, %to_subnet : i1
    %local = arith.ori %to_either, %to_all : i1
    %pieces = func.call @be16(%port, %c6) : (!packet_port, index) -> i32
    %piece = arith.andi %pieces, %fragment_bits : i32
    %entire = arith.cmpi eq, %piece, %no_piece : i32
    %deliver = arith.andi %local, %entire : i1
    %stated = func.call @u8(%port, %c9) : (!packet_port, index) -> i32
    %kept = arith.select %deliver, %stated, %no_protocol : i32
    scf.yield %kept : i32
  } else {
    scf.yield %no_protocol : i32
  }
  %is_icmp = arith.cmpi eq, %protocol, %icmp_protocol : i32
  scf.if %is_icmp {
    scf.for %k = %c0 to %total step %c1 {
      %byte = mach.msg_receive %port[%k] : !packet_port -> i8
      %row = mach.msg_send %icmp, %byte : !icmp, i8
    }
    %went = mach.flush %icmp : !icmp
  }
  %is_udp = arith.cmpi eq, %protocol, %udp_protocol : i32
  scf.if %is_udp {
    scf.for %k = %c0 to %total step %c1 {
      %byte = mach.msg_receive %port[%k] : !packet_port -> i8
      %row = mach.msg_send %udp, %byte : !udp, i8
    }
    %went = mach.flush %udp : !udp
  }
  %is_tcp = arith.cmpi eq, %protocol, %tcp_protocol : i32
  scf.if %is_tcp {
    scf.for %k = %c0 to %total step %c1 {
      %byte = mach.msg_receive %port[%k] : !packet_port -> i8
      %row = mach.msg_send %tcp, %byte : !tcp, i8
    }
    %went = mach.flush %tcp : !tcp
  }
  %datagrams = arith.ori %is_icmp, %is_udp : i1
  %handed = arith.ori %datagrams, %is_tcp : i1
  %lost = arith.xori %handed, %true : i1
  scf.if %lost {
    %noted = mach.msg_send %dropped, %length : !count, i32
  }
  return
}

// ICMP (RFC 792), over the datagram that carries it.  A message of 8 bytes or more whose checksum is good: an echo
// request (type 8) is answered with an echo reply (type 0) of the same identifier, sequence and data, to the
// datagram's source; an echo reply's identifier and sequence go to the reply port, whose subscriber knows what was
// asked.  Anything else is dropped
func.func private @icmp(%port: !packet_port, %ipout: !ipout, %reply: !reply, %seen: !count, %dropped: !count) {
  %c1 = arith.constant 1 : index
  %c4 = arith.constant 4 : index
  %c6 = arith.constant 6 : index
  %c8 = arith.constant 8 : index
  %c12 = arith.constant 12 : index
  %echo_reply = arith.constant 0 : i32
  %echo_request = arith.constant 8 : i32
  %no_type = arith.constant -1 : i32
  %protocol = arith.constant 1 : i32
  %good = arith.constant 0 : i32
  %zero8 = arith.constant 0 : i8
  %true = arith.constant true
  %held = mach.msgcount %port : !packet_port
  %length = arith.index_cast %held : index to i32
  %counted = mach.msg_send %seen, %length : !count, i32
  %header = func.call @header(%port) : (!packet_port) -> index
  %message = arith.subi %held, %header : index
  %whole = arith.cmpi uge, %message, %c8 : index
  // the type of a message whose checksum is good, -1 of anything else
  %type = scf.if %whole -> (i32) {
    %sum = func.call @sum(%port, %header, %held) : (!packet_port, index, index) -> i32
    %check = func.call @checksum(%sum) : (i32) -> i32
    %sound = arith.cmpi eq, %check, %good : i32
    %stated = func.call @u8(%port, %header) : (!packet_port, index) -> i32
    %kept = arith.select %sound, %stated, %no_type : i32
    scf.yield %kept : i32
  } else {
    scf.yield %no_type : i32
  }
  %asked = arith.cmpi eq, %type, %echo_request : i32
  scf.if %asked {
    // the reply's type and code are a word of zero, so its sum is the sum of what follows them
    %from = func.call @be32(%port, %c12) : (!packet_port, index) -> i32
    %rest = arith.addi %header, %c4 : index
    %rest_sum = func.call @sum(%port, %rest, %held) : (!packet_port, index, index) -> i32
    %reply_check = func.call @checksum(%rest_sum) : (i32) -> i32
    func.call @lead(%ipout, %from, %protocol) : (!ipout, i32, i32) -> ()
    %type_sent = mach.msg_send %ipout, %zero8 : !ipout, i8
    %code_sent = mach.msg_send %ipout, %zero8 : !ipout, i8
    func.call @out16(%ipout, %reply_check) : (!ipout, i32) -> ()
    scf.for %k = %rest to %held step %c1 {
      %byte = mach.msg_receive %port[%k] : !packet_port -> i8
      %row = mach.msg_send %ipout, %byte : !ipout, i8
    }
    %went = mach.flush %ipout : !ipout
  }
  %answered = arith.cmpi eq, %type, %echo_reply : i32
  scf.if %answered {
    %identifier_at = arith.addi %header, %c4 : index
    %sequence_at = arith.addi %header, %c6 : index
    %identifier = func.call @be16(%port, %identifier_at) : (!packet_port, index) -> i32
    %sequence = func.call @be16(%port, %sequence_at) : (!packet_port, index) -> i32
    %row = mach.msg_send %reply, %identifier, %sequence : !reply, i32, i32
    %went = mach.flush %reply : !reply
  }
  %handed = arith.ori %asked, %answered : i1
  %lost = arith.xori %handed, %true : i1
  scf.if %lost {
    %noted = mach.msg_send %dropped, %length : !count, i32
  }
  return
}

// UDP (RFC 768), over the datagram that carries it, and on port 7 the echo service (RFC 862).  A datagram is taken
// when its length is 8 or more and has all arrived, and its checksum, where it gives one (not 0), is good over the
// pseudo-header.  One for port 7 is answered with its data, from port 7 to the port and the address it came from, and
// always with a checksum, a computed 0 sent as 0xffff.  Any other is dropped
func.func private @udp(%port: !packet_port, %ipout: !ipout, %address: i32, %seen: !count, %dropped: !count) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c2 = arith.constant 2 : index
  %c4 = arith.constant 4 : index
  %c6 = arith.constant 6 : index
  %c8 = arith.constant 8 : index
  %c12 = arith.constant 12 : index
  %c16 = arith.constant 16 : index
  %echo_port = arith.constant 7 : i32
  %protocol = arith.constant 17 : i32
  %zero = arith.constant 0 : i32
  %ones = arith.constant 0xffff : i32
  %true = arith.constant true
  %false = arith.constant false
  %held = mach.msgcount %port : !packet_port
  %length = arith.index_cast %held : index to i32
  %counted = mach.msg_send %seen, %length : !count, i32
  %header = func.call @header(%port) : (!packet_port) -> index
  %arrived = arith.subi %held, %header : index
  %whole = arith.cmpi uge, %arrived, %c8 : index
  // the length of a datagram that is taken, 0 of one that is not
  %taken = scf.if %whole -> (index) {
    %length_at = arith.addi %header, %c4 : index
    %stated32 = func.call @be16(%port, %length_at) : (!packet_port, index) -> i32
    %stated = arith.index_cast %stated32 : i32 to index
    %long = arith.cmpi uge, %stated, %c8 : index
    %inside = arith.cmpi ule, %stated, %arrived : index
    %shaped = arith.andi %long, %inside : i1
    %checked = scf.if %shaped -> (index) {
      %check_at = arith.addi %header, %c6 : index
      %given = func.call @be16(%port, %check_at) : (!packet_port, index) -> i32
      %from = func.call @be32(%port, %c12) : (!packet_port, index) -> i32
      %to = func.call @be32(%port, %c16) : (!packet_port, index) -> i32
      %end = arith.addi %header, %stated : index
      %own = func.call @sum(%port, %header, %end) : (!packet_port, index, index) -> i32
      %from_words = func.call @sum32(%from) : (i32) -> i32
      %to_words = func.call @sum32(%to) : (i32) -> i32
      %s0 = arith.addi %own, %from_words : i32
      %s1 = arith.addi %s0, %to_words : i32
      %s2 = arith.addi %s1, %protocol : i32
      %s3 = arith.addi %s2, %stated32 : i32
      %check = func.call @checksum(%s3) : (i32) -> i32
      %not_given = arith.cmpi eq, %given, %zero : i32
      %sound = arith.cmpi eq, %check, %zero : i32
      %accepted = arith.ori %not_given, %sound : i1
      %kept = arith.select %accepted, %stated, %c0 : index
      scf.yield %kept : index
    } else {
      scf.yield %c0 : index
    }
    scf.yield %checked : index
  } else {
    scf.yield %c0 : index
  }
  %is_datagram = arith.cmpi ne, %taken, %c0 : index
  %echoed = scf.if %is_datagram -> (i1) {
    %to_port_at = arith.addi %header, %c2 : index
    %to_port = func.call @be16(%port, %to_port_at) : (!packet_port, index) -> i32
    %for_echo = arith.cmpi eq, %to_port, %echo_port : i32
    scf.if %for_echo {
      // the reply's sum, from what it will carry: the pseudo-header (our address, the peer's, the protocol, the
      // length), then the two ports, the length again, and the data
      %peer = func.call @be32(%port, %c12) : (!packet_port, index) -> i32
      %peer_port = func.call @be16(%port, %header) : (!packet_port, index) -> i32
      %data = arith.addi %header, %c8 : index
      %data_end = arith.addi %header, %taken : index
      %taken32 = arith.index_cast %taken : index to i32
      %data_sum = func.call @sum(%port, %data, %data_end) : (!packet_port, index, index) -> i32
      %our_words = func.call @sum32(%address) : (i32) -> i32
      %peer_words = func.call @sum32(%peer) : (i32) -> i32
      %t0 = arith.addi %data_sum, %our_words : i32
      %t1 = arith.addi %t0, %peer_words : i32
      %t2 = arith.addi %t1, %protocol : i32
      %t3 = arith.addi %t2, %taken32 : i32
      %t4 = arith.addi %t3, %echo_port : i32
      %t5 = arith.addi %t4, %peer_port : i32
      %t6 = arith.addi %t5, %taken32 : i32
      %computed = func.call @checksum(%t6) : (i32) -> i32
      %none = arith.cmpi eq, %computed, %zero : i32
      %reply_check = arith.select %none, %ones, %computed : i32
      func.call @lead(%ipout, %peer, %protocol) : (!ipout, i32, i32) -> ()
      func.call @out16(%ipout, %echo_port) : (!ipout, i32) -> ()
      func.call @out16(%ipout, %peer_port) : (!ipout, i32) -> ()
      func.call @out16(%ipout, %taken32) : (!ipout, i32) -> ()
      func.call @out16(%ipout, %reply_check) : (!ipout, i32) -> ()
      scf.for %k = %data to %data_end step %c1 {
        %byte = mach.msg_receive %port[%k] : !packet_port -> i8
        %row = mach.msg_send %ipout, %byte : !ipout, i8
      }
      %went = mach.flush %ipout : !ipout
    }
    scf.yield %for_echo : i1
  } else {
    scf.yield %false : i1
  }
  %lost = arith.xori %echoed, %true : i1
  scf.if %lost {
    %noted = mach.msg_send %dropped, %length : !count, i32
  }
  return
}

// how long the header is of the TCP segment a datagram carries, where the segment is one this stack takes (RFC 9293
// 3.1: a header of five words or more that has all arrived, and a checksum that is good over the pseudo-header and
// the segment), and 0 where it is not
func.func private @segment(%port: !packet_port) -> index {
  %c0 = arith.constant 0 : index
  %c12 = arith.constant 12 : index
  %c16 = arith.constant 16 : index
  %c20 = arith.constant 20 : index
  %two = arith.constant 2 : i32
  %four = arith.constant 4 : i32
  %protocol = arith.constant 6 : i32
  %good = arith.constant 0 : i32
  %held = mach.msgcount %port : !packet_port
  %header = func.call @header(%port) : (!packet_port) -> index
  %arrived = arith.subi %held, %header : index
  %whole = arith.cmpi uge, %arrived, %c20 : index
  %own = scf.if %whole -> (index) {
    %offset_at = arith.addi %header, %c12 : index
    %offset = func.call @u8(%port, %offset_at) : (!packet_port, index) -> i32
    %words = arith.shrui %offset, %four : i32
    %bytes = arith.shli %words, %two : i32
    %stated = arith.index_cast %bytes : i32 to index
    %long = arith.cmpi uge, %stated, %c20 : index
    %inside = arith.cmpi ule, %stated, %arrived : index
    %from = func.call @be32(%port, %c12) : (!packet_port, index) -> i32
    %to = func.call @be32(%port, %c16) : (!packet_port, index) -> i32
    %arrived32 = arith.index_cast %arrived : index to i32
    %sum = func.call @sum(%port, %header, %held) : (!packet_port, index, index) -> i32
    %from_words = func.call @sum32(%from) : (i32) -> i32
    %to_words = func.call @sum32(%to) : (i32) -> i32
    %s0 = arith.addi %sum, %from_words : i32
    %s1 = arith.addi %s0, %to_words : i32
    %s2 = arith.addi %s1, %protocol : i32
    %s3 = arith.addi %s2, %arrived32 : i32
    %check = func.call @checksum(%s3) : (i32) -> i32
    %sound = arith.cmpi eq, %check, %good : i32
    %shaped = arith.andi %long, %inside : i1
    %taken = arith.andi %shaped, %sound : i1
    %kept = arith.select %taken, %stated, %c0 : index
    scf.yield %kept : index
  } else {
    scf.yield %c0 : index
  }
  return %own : index
}

// the maximum segment size a SYN's options state (RFC 9293 3.2: kind 2, of 4 bytes), and 536 where none does (3.7.1).
// The options lie from one index up to another and are walked a stride at a time: kind 1 is a byte, any other
// states its own length, and kind 0 or a length under 2 ends them
func.func private @mss(%port: !packet_port, %from: index, %to: index) -> i32 {
  %c1 = arith.constant 1 : index
  %c2 = arith.constant 2 : index
  %end_kind = arith.constant 0 : i32
  %no_operation = arith.constant 1 : i32
  %mss_kind = arith.constant 2 : i32
  %shortest = arith.constant 2 : i32
  %mss_length = arith.constant 4 : i32
  %unstated = arith.constant 536 : i32
  %true = arith.constant true
  %walked, %mss = scf.while (%at = %from, %found = %unstated) : (index, i32) -> (index, i32) {
    %length_at = arith.addi %at, %c1 : index
    %more = arith.cmpi ult, %length_at, %to : index
    scf.condition(%more) %at, %found : index, i32
  } do {
  ^bb0(%at: index, %found: i32):
    %length_at = arith.addi %at, %c1 : index
    %kind = func.call @u8(%port, %at) : (!packet_port, index) -> i32
    %stated = func.call @u8(%port, %length_at) : (!packet_port, index) -> i32
    %stated_bytes = arith.index_cast %stated : i32 to index
    %option_end = arith.addi %at, %stated_bytes : index
    %is_mss = arith.cmpi eq, %kind, %mss_kind : i32
    %four_long = arith.cmpi eq, %stated, %mss_length : i32
    %inside = arith.cmpi ule, %option_end, %to : index
    %sized = arith.andi %is_mss, %four_long : i1
    %states = arith.andi %sized, %inside : i1
    %value = scf.if %states -> (i32) {
      %value_at = arith.addi %at, %c2 : index
      %size = func.call @be16(%port, %value_at) : (!packet_port, index) -> i32
      scf.yield %size : i32
    } else {
      scf.yield %found : i32
    }
    %is_end = arith.cmpi eq, %kind, %end_kind : i32
    %is_byte = arith.cmpi eq, %kind, %no_operation : i32
    %has_length = arith.xori %is_byte, %true : i1
    %short = arith.cmpi ult, %stated, %shortest : i32
    %broken = arith.andi %has_length, %short : i1
    %last = arith.ori %is_end, %broken : i1
    %stride = arith.select %is_byte, %length_at, %option_end : index
    %next = arith.select %last, %to, %stride : index
    scf.yield %next, %value : index, i32
  }
  return %mss : i32
}

// 32 bits to @ipout's port: a sequence number
func.func private @out32(%ipout: !ipout, %v: i32) {
  %c16 = arith.constant 16 : i32
  %high = arith.shrui %v, %c16 : i32
  func.call @out16(%ipout, %high) : (!ipout, i32) -> ()
  func.call @out16(%ipout, %v) : (!ipout, i32) -> ()
  return
}

// 16 bits to the ring that holds a segment, the high byte first
func.func private @hold16(%held: !held, %v: i32) {
  %c8 = arith.constant 8 : i32
  %up = arith.shrui %v, %c8 : i32
  %high = arith.trunci %up : i32 to i8
  %low = arith.trunci %v : i32 to i8
  %a = trikeshed.append %held, %high : !held, i8 -> index
  %b = trikeshed.append %held, %low : !held, i8 -> index
  return
}

// 32 bits to the ring that holds a segment
func.func private @hold32(%held: !held, %v: i32) {
  %c16 = arith.constant 16 : i32
  %high = arith.shrui %v, %c16 : i32
  func.call @hold16(%held, %high) : (!held, i32) -> ()
  func.call @hold16(%held, %v) : (!held, i32) -> ()
  return
}

// a segment that is its header alone and takes no sequence space, sent at once and not kept: an acknowledgement or a
// reset, from one of our ports to a peer's (RFC 9293 3.1).  Five words, no options, the urgent pointer 0, and the
// checksum worked out from the words it is about to send, under the pseudo-header
func.func private @control(%ipout: !ipout, %sent: !count, %address: i32, %to: i32, %from_port: i32, %to_port: i32,
                           %seq: i32, %ack: i32, %flags: i32, %window: i32) {
  %protocol = arith.constant 6 : i32
  %length = arith.constant 20 : i32
  %five_words = arith.constant 0x5000 : i32
  %urgent = arith.constant 0 : i32
  %offset_flags = arith.ori %five_words, %flags : i32
  %our_words = func.call @sum32(%address) : (i32) -> i32
  %to_words = func.call @sum32(%to) : (i32) -> i32
  %seq_words = func.call @sum32(%seq) : (i32) -> i32
  %ack_words = func.call @sum32(%ack) : (i32) -> i32
  %s0 = arith.addi %our_words, %to_words : i32
  %s1 = arith.addi %s0, %protocol : i32
  %s2 = arith.addi %s1, %length : i32
  %s3 = arith.addi %s2, %from_port : i32
  %s4 = arith.addi %s3, %to_port : i32
  %s5 = arith.addi %s4, %seq_words : i32
  %s6 = arith.addi %s5, %ack_words : i32
  %s7 = arith.addi %s6, %offset_flags : i32
  %s8 = arith.addi %s7, %window : i32
  %check = func.call @checksum(%s8) : (i32) -> i32
  func.call @lead(%ipout, %to, %protocol) : (!ipout, i32, i32) -> ()
  func.call @out16(%ipout, %from_port) : (!ipout, i32) -> ()
  func.call @out16(%ipout, %to_port) : (!ipout, i32) -> ()
  func.call @out32(%ipout, %seq) : (!ipout, i32) -> ()
  func.call @out32(%ipout, %ack) : (!ipout, i32) -> ()
  func.call @out16(%ipout, %offset_flags) : (!ipout, i32) -> ()
  func.call @out16(%ipout, %window) : (!ipout, i32) -> ()
  func.call @out16(%ipout, %check) : (!ipout, i32) -> ()
  func.call @out16(%ipout, %urgent) : (!ipout, i32) -> ()
  %went = mach.flush %ipout : !ipout
  %counted = mach.msg_send %sent, %length : !count, i32
  return
}

// a segment that takes sequence space (a SYN, data, a FIN), put whole into the ring that holds it until it is
// acknowledged: a request to @ipout as it will be sent, the peer and the protocol, then the header from port 7, the one
// option a SYN carries (the MSS, 0 where there is none) and the data, which are bytes of the segment being answered.
// The checksum is worked out from the words it is about to keep.  Its wait and its count of timeouts start from none
func.func private @keep(%held: !held, %timeouts: !register, %waited: !register, %address: i32, %to: i32,
                        %to_port: i32, %seq: i32, %ack: i32, %flags: i32, %window: i32, %option: i32,
                        %port: !packet_port, %from: index, %end: index) {
  %c1 = arith.constant 1 : index
  %protocol = arith.constant 6 : i32
  %protocol8 = arith.constant 6 : i8
  %echo_port = arith.constant 7 : i32
  %none = arith.constant 0 : i32
  %five_words = arith.constant 0x5000 : i32
  %six_words = arith.constant 0x6000 : i32
  %five_long = arith.constant 20 : i32
  %six_long = arith.constant 24 : i32
  %mss_option = arith.constant 0x0204 : i32
  %urgent = arith.constant 0 : i32
  %optioned = arith.cmpi ne, %option, %none : i32
  %words = arith.select %optioned, %six_words, %five_words : i32
  %header = arith.select %optioned, %six_long, %five_long : i32
  %offset_flags = arith.ori %words, %flags : i32
  %option_words = arith.addi %mss_option, %option : i32
  %option_sum = arith.select %optioned, %option_words, %none : i32
  %data = arith.subi %end, %from : index
  %data32 = arith.index_cast %data : index to i32
  %length = arith.addi %header, %data32 : i32
  %data_sum = func.call @sum(%port, %from, %end) : (!packet_port, index, index) -> i32
  %our_words = func.call @sum32(%address) : (i32) -> i32
  %to_words = func.call @sum32(%to) : (i32) -> i32
  %seq_words = func.call @sum32(%seq) : (i32) -> i32
  %ack_words = func.call @sum32(%ack) : (i32) -> i32
  %s0 = arith.addi %our_words, %to_words : i32
  %s1 = arith.addi %s0, %protocol : i32
  %s2 = arith.addi %s1, %length : i32
  %s3 = arith.addi %s2, %echo_port : i32
  %s4 = arith.addi %s3, %to_port : i32
  %s5 = arith.addi %s4, %seq_words : i32
  %s6 = arith.addi %s5, %ack_words : i32
  %s7 = arith.addi %s6, %offset_flags : i32
  %s8 = arith.addi %s7, %window : i32
  %s9 = arith.addi %s8, %option_sum : i32
  %s10 = arith.addi %s9, %data_sum : i32
  %check = func.call @checksum(%s10) : (i32) -> i32
  func.call @hold32(%held, %to) : (!held, i32) -> ()
  %lead = trikeshed.append %held, %protocol8 : !held, i8 -> index
  func.call @hold16(%held, %echo_port) : (!held, i32) -> ()
  func.call @hold16(%held, %to_port) : (!held, i32) -> ()
  func.call @hold32(%held, %seq) : (!held, i32) -> ()
  func.call @hold32(%held, %ack) : (!held, i32) -> ()
  func.call @hold16(%held, %offset_flags) : (!held, i32) -> ()
  func.call @hold16(%held, %window) : (!held, i32) -> ()
  func.call @hold16(%held, %check) : (!held, i32) -> ()
  func.call @hold16(%held, %urgent) : (!held, i32) -> ()
  scf.if %optioned {
    func.call @hold16(%held, %mss_option) : (!held, i32) -> ()
    func.call @hold16(%held, %option) : (!held, i32) -> ()
  }
  scf.for %k = %from to %end step %c1 {
    %byte = mach.msg_receive %port[%k] : !packet_port -> i8
    %row = trikeshed.append %held, %byte : !held, i8 -> index
  }
  %unwaited = trikeshed.append %waited, %none : !register, i32 -> index
  %untimed = trikeshed.append %timeouts, %none : !register, i32 -> index
  return
}

// the segment the ring holds, to @ipout: how it is first sent, and how it is sent again, the same bytes
func.func private @out_held(%ipout: !ipout, %held: !held, %sent: !count) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %kept = trikeshed.size %held : !held
  scf.for %k = %c0 to %kept step %c1 {
    %byte = trikeshed.at %held[%k] : !held, index -> i8
    %row = mach.msg_send %ipout, %byte : !ipout, i8
  }
  %went = mach.flush %ipout : !ipout
  %length = arith.index_cast %kept : index to i32
  %counted = mach.msg_send %sent, %length : !count, i32
  return
}

// a segment for no connection (RFC 9293 3.10.7.1), answered from the port it was for.  Nothing for a reset.  For one
// with ACK, a reset whose sequence is that acknowledgement: <SEQ=SEG.ACK><CTL=RST>.  For any other, a reset that
// acknowledges all the sequence space it took, its data and one each for a SYN and a FIN:
// <SEQ=0><ACK=SEG.SEQ+SEG.LEN><CTL=RST,ACK>.  It is answered only where it may be: a segment that is not for this
// interface's own address (a broadcast's) is no connection's either, and draws nothing (RFC 9293 3.9.2.3), and nor
// does one without an ACK for the port that listens (@tcp)
func.func private @closed(%ipout: !ipout, %sent: !count, %address: i32, %answerable: i1, %from: i32, %from_port: i32,
                          %to_port: i32, %seq: i32, %ack: i32, %flags: i32, %data: i32, %stray: !count) {
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %fin_bit = arith.constant 1 : i32
  %rst_bit = arith.constant 4 : i32
  %ack_bit = arith.constant 16 : i32
  %rst_ack = arith.constant 0x14 : i32
  %true = arith.constant true
  %counted = mach.msg_send %stray, %data : !count, i32
  %rst_set = arith.andi %flags, %rst_bit : i32
  %ack_set = arith.andi %flags, %ack_bit : i32
  %is_rst = arith.cmpi ne, %rst_set, %zero : i32
  %acks = arith.cmpi ne, %ack_set, %zero : i32
  %no_rst = arith.xori %is_rst, %true : i1
  %answered = arith.andi %answerable, %no_rst : i1
  scf.if %answered {
    scf.if %acks {
      func.call @control(%ipout, %sent, %address, %from, %to_port, %from_port, %ack, %zero, %rst_bit, %zero)
          : (!ipout, !count, i32, i32, i32, i32, i32, i32, i32, i32) -> ()
    } else {
      // SEG.LEN: the data, and one each for a SYN (bit 1) and a FIN (bit 0)
      %syn_one = arith.shrui %flags, %one : i32
      %syn = arith.andi %syn_one, %one : i32
      %fin = arith.andi %flags, %fin_bit : i32
      %controls = arith.addi %syn, %fin : i32
      %taken = arith.addi %data, %controls : i32
      %next = arith.addi %seq, %taken : i32
      func.call @control(%ipout, %sent, %address, %from, %to_port, %from_port, %zero, %next, %rst_ack, %zero)
          : (!ipout, !count, i32, i32, i32, i32, i32, i32, i32, i32) -> ()
    }
  }
  return
}

// a SYN for port 7 while no connection is held (RFC 9293 3.10.7.2): the connection is opened, passively.  The
// registers take the peer, its MSS, the next sequence expected (the SYN's and one) and our own, which starts at the
// clock: RFC 9293 3.4.1 has the initial sequence go up by one each 4 microseconds, 2500 in a hundredth of a second,
// which is a tick.  The answer is SYN,ACK, the one option our MSS, the MTU less 40; it is kept until it is
// acknowledged, and it says the window that is open once it is: the smaller of the two MSS, so that whatever the peer
// is invited to send can be echoed in one segment it can take
func.func private @listen(%port: !packet_port, %ipout: !ipout, %held: !held, %clock: !register, %state: !register,
                          %peer: !register, %peer_port: !register, %rcv_nxt: !register, %snd_nxt: !register,
                          %snd_una: !register, %mss: !register, %timeouts: !register, %waited: !register,
                          %address: i32, %from: i32, %from_port: i32, %seq: i32, %options: index, %data_at: index,
                          %sent: !count, %opened: !count) {
  %c0 = arith.constant 0 : index
  %one = arith.constant 1 : i32
  %a_tick = arith.constant 2500 : i32
  %our_mss = arith.constant 1460 : i32
  %syn_received = arith.constant 1 : i32
  %syn_ack = arith.constant 0x12 : i32
  %theirs = func.call @mss(%port, %options, %data_at) : (!packet_port, index, index) -> i32
  %smaller = arith.cmpi ult, %theirs, %our_mss : i32
  %window = arith.select %smaller, %theirs, %our_mss : i32
  %ticks = func.call @last(%clock) : (!register) -> i32
  %iss = arith.muli %ticks, %a_tick : i32
  %ours = arith.addi %iss, %one : i32
  %expected = arith.addi %seq, %one : i32
  %r0 = trikeshed.append %peer, %from : !register, i32 -> index
  %r1 = trikeshed.append %peer_port, %from_port : !register, i32 -> index
  %r2 = trikeshed.append %mss, %theirs : !register, i32 -> index
  %r3 = trikeshed.append %rcv_nxt, %expected : !register, i32 -> index
  %r4 = trikeshed.append %snd_una, %iss : !register, i32 -> index
  %r5 = trikeshed.append %snd_nxt, %ours : !register, i32 -> index
  %r6 = trikeshed.append %state, %syn_received : !register, i32 -> index
  func.call @keep(%held, %timeouts, %waited, %address, %from, %from_port, %iss, %expected, %syn_ack, %window,
      %our_mss, %port, %c0, %c0)
      : (!held, !register, !register, i32, i32, i32, i32, i32, i32, i32, i32, !packet_port, index, index) -> ()
  func.call @out_held(%ipout, %held, %sent) : (!ipout, !held, !count) -> ()
  %counted = mach.msg_send %opened, %from_port : !count, i32
  return
}

// a segment for the connection that is held (RFC 9293 3.10.7.4), in order only.  What it does is decided from the
// registers as they stood and the segment's own words, before anything is sent or appended:
//   its sequence   one that is not the next expected, or a SYN, is answered with the current ACK and dropped; a reset
//                  there is dropped, and answered with the current ACK only where it lies inside the window.  A reset
//                  at the next expected ends the connection
//   its ACK        a segment without one is dropped.  While the SYN,ACK is held, one that does not acknowledge it is
//                  answered with a reset, <SEQ=SEG.ACK><CTL=RST>, and dropped.  Else one that acknowledges what was not
//                  yet sent is answered with the current ACK and dropped.  One that acknowledges all of the segment the
//                  ring holds empties the ring: a SYN,ACK so acknowledged makes the connection established, our FIN
//                  ends it and frees the seat.  One that leaves the ring holding has still answered it, and its count
//                  of timeouts starts again (RFC 9293 3.8.6.1: a peer that acknowledges keeps the connection open)
//   its data       taken while the connection is established and the ring is empty, as much of it as the window said,
//                  and echoed at once in one segment that also acknowledges it and says a window of 0; the echo is
//                  kept in the ring.  Data that comes while the ring holds a segment is answered with the current ACK
//                  and dropped
//   its FIN        taken where all before it was, and answered at once: by the echo, which carries our FIN too, where
//                  it came with data; by our own FIN, where the ring is empty; and by an ACK alone, where the ring
//                  still holds an echo, and then our FIN waits for that echo's acknowledgement, so that one segment is
//                  ever outstanding
// An acknowledgement that empties the ring of an echo and brings nothing else is answered with a window update.  The
// current ACK is <SEQ=SND.NXT><ACK=RCV.NXT><CTL=ACK>.  Its window is 0 while the ring holds an echo or our FIN, and
// once the peer has sent its FIN the ring always does: the echo our FIN waits for, or our FIN.  Else it is the smaller
// MSS: while the ring is empty, and while it holds the SYN,ACK, which said so
func.func private @connection(%port: !packet_port, %ipout: !ipout, %held: !held, %state: !register,
                              %rcv_nxt: !register, %snd_nxt: !register, %snd_una: !register, %mss: !register,
                              %timeouts: !register, %waited: !register, %address: i32, %from: i32, %from_port: i32,
                              %seq: i32, %ack: i32, %flags: i32, %data_at: index, %data: i32,
                              %disordered: !count, %sent: !count, %closed: !count, %reset: !count) {
  %c0 = arith.constant 0 : index
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %echo_port = arith.constant 7 : i32
  %our_mss = arith.constant 1460 : i32
  %fin_bit = arith.constant 1 : i32
  %syn_bit = arith.constant 2 : i32
  %rst_bit = arith.constant 4 : i32
  %ack_bit = arith.constant 16 : i32
  %fin_ack = arith.constant 0x11 : i32
  %psh_ack = arith.constant 0x18 : i32
  %fin_psh_ack = arith.constant 0x19 : i32
  %no_connection = arith.constant 0 : i32
  %syn_received = arith.constant 1 : i32
  %established = arith.constant 2 : i32
  %close_wait = arith.constant 3 : i32
  %last_ack = arith.constant 4 : i32
  %true = arith.constant true
  %was = func.call @last(%state) : (!register) -> i32
  %expected = func.call @last(%rcv_nxt) : (!register) -> i32
  %next = func.call @last(%snd_nxt) : (!register) -> i32
  %unacknowledged = func.call @last(%snd_una) : (!register) -> i32
  %theirs = func.call @last(%mss) : (!register) -> i32
  %smaller = arith.cmpi ult, %theirs, %our_mss : i32
  %window = arith.select %smaller, %theirs, %our_mss : i32
  %fin_set = arith.andi %flags, %fin_bit : i32
  %syn_set = arith.andi %flags, %syn_bit : i32
  %rst_set = arith.andi %flags, %rst_bit : i32
  %ack_set = arith.andi %flags, %ack_bit : i32
  %is_fin = arith.cmpi ne, %fin_set, %zero : i32
  %is_syn = arith.cmpi ne, %syn_set, %zero : i32
  %is_rst = arith.cmpi ne, %rst_set, %zero : i32
  %acks = arith.cmpi ne, %ack_set, %zero : i32
  %no_syn = arith.xori %is_syn, %true : i1
  %no_rst = arith.xori %is_rst, %true : i1
  %no_ack = arith.xori %acks, %true : i1

  // the sequence: in order is the next expected and no SYN
  %at_next = arith.cmpi eq, %seq, %expected : i32
  %in_order = arith.andi %at_next, %no_syn : i1
  %disorder = arith.xori %in_order, %true : i1
  %ends = arith.andi %in_order, %is_rst : i1
  %live = arith.andi %in_order, %no_rst : i1
  %mute = arith.andi %live, %no_ack : i1
  %heard = arith.andi %live, %acks : i1

  // the acknowledgement, compared modulo 2^32: beyond our next sequence is the difference's sign
  %outstanding = arith.cmpi ne, %unacknowledged, %next : i32
  %ahead = arith.subi %ack, %next : i32
  %beyond = arith.cmpi sgt, %ahead, %zero : i32
  %within = arith.xori %beyond, %true : i1
  %unsent = arith.andi %heard, %beyond : i1
  %taken = arith.andi %heard, %within : i1
  %covers = arith.cmpi eq, %ack, %next : i32
  %acknowledged = arith.andi %outstanding, %covers : i1
  %released = arith.andi %taken, %acknowledged : i1
  %unreleased = arith.xori %released, %true : i1
  %still = arith.andi %outstanding, %unreleased : i1
  %empty = arith.xori %still, %true : i1

  // the state the acknowledgement leaves
  %was_syn_received = arith.cmpi eq, %was, %syn_received : i32
  %was_established = arith.cmpi eq, %was, %established : i32
  %was_close_wait = arith.cmpi eq, %was, %close_wait : i32
  %was_last_ack = arith.cmpi eq, %was, %last_ack : i32
  %opening = arith.andi %was_syn_received, %released : i1
  %open = arith.ori %was_established, %opening : i1
  %reads = arith.andi %taken, %open : i1
  %owed = arith.andi %taken, %was_close_wait : i1
  %fin_late = arith.andi %owed, %released : i1
  %finishing = arith.andi %taken, %was_last_ack : i1
  %finished = arith.andi %finishing, %released : i1
  // SYN-RECEIVED takes one acknowledgement, the SYN,ACK's; any other is refused with <SEQ=SEG.ACK><CTL=RST>
  %refusal = arith.andi %heard, %was_syn_received : i1
  %rejected = arith.andi %refusal, %unreleased : i1
  %accepted = arith.xori %rejected, %true : i1
  // one that leaves the ring holding answers what is outstanding: the peer is there, and the timeouts start again
  %probed = arith.andi %taken, %still : i1
  %not_opening = arith.xori %was_syn_received, %true : i1
  %answered = arith.andi %probed, %not_opening : i1

  // the data and the FIN: what the window said is taken, and only while the ring is empty
  %room = arith.select %empty, %window, %zero : i32
  %fits = arith.cmpi ule, %data, %room : i32
  %most = arith.select %fits, %data, %room : i32
  %take = arith.select %reads, %most, %zero : i32
  %all = arith.cmpi eq, %take, %data : i32
  %echoes = arith.cmpi ne, %take, %zero : i32
  %no_echo = arith.xori %echoes, %true : i1
  %fin_whole = arith.andi %is_fin, %all : i1
  %fin_taken = arith.andi %reads, %fin_whole : i1
  %fin_alone = arith.andi %fin_taken, %no_echo : i1
  %fin_now = arith.andi %fin_alone, %empty : i1
  %fin_acked = arith.andi %fin_alone, %still : i1
  %fin_with_echo = arith.andi %echoes, %fin_taken : i1
  %our_fin = arith.ori %fin_now, %fin_late : i1
  %fin_one = arith.extui %is_fin : i1 to i32
  %brought = arith.addi %data, %fin_one : i32
  %brings = arith.cmpi ne, %brought, %zero : i32
  %bare = arith.xori %brings, %true : i1
  %used = arith.ori %echoes, %fin_taken : i1
  %unused = arith.xori %used, %true : i1
  %unread = arith.andi %brings, %unused : i1
  %ignored = arith.andi %taken, %unread : i1
  %echo_acked = arith.andi %was_established, %released : i1
  %opened_wide = arith.andi %taken, %echo_acked : i1
  %update = arith.andi %opened_wide, %bare : i1

  // what goes back where nothing was taken: the current ACK, but not to a reset outside the window, nor beside our
  // FIN, nor to a seat that has just been freed, nor where a reset refuses the ACK.  A reset inside the window but not
  // at the next expected draws it as a challenge (RFC 9293 3.10.7.4, after RFC 5961 3.2): the window is the one the
  // current ACK says
  %shut = arith.andi %outstanding, %not_opening : i1
  %current_window = arith.select %shut, %zero, %window : i32
  %disordered_live = arith.andi %disorder, %no_rst : i1
  %offset = arith.subi %seq, %expected : i32
  %past_next = arith.cmpi ne, %offset, %zero : i32
  %inside = arith.cmpi ult, %offset, %current_window : i32
  %in_window = arith.andi %past_next, %inside : i1
  %challenged = arith.andi %is_rst, %in_window : i1
  %no_fin_late = arith.xori %fin_late, %true : i1
  %not_finished = arith.xori %finished, %true : i1
  %ignored_open = arith.andi %ignored, %no_fin_late : i1
  %ignored_answered = arith.andi %ignored_open, %not_finished : i1
  %refused0 = arith.ori %disordered_live, %unsent : i1
  %refused = arith.ori %refused0, %challenged : i1
  %answers = arith.ori %refused, %ignored_answered : i1
  %current = arith.andi %answers, %accepted : i1
  %lost0 = arith.ori %disorder, %mute : i1
  %lost1 = arith.ori %lost0, %unsent : i1
  %lost2 = arith.ori %lost1, %ignored : i1
  %lost = arith.ori %lost2, %rejected : i1

  // the state this segment leaves: a FIN taken with data is answered by the echo, which carries our FIN too
  %closing = arith.ori %our_fin, %fin_with_echo : i1
  %freed = arith.ori %ends, %finished : i1
  %n0 = arith.select %reads, %established, %was : i32
  %n1 = arith.select %fin_acked, %close_wait, %n0 : i32
  %n2 = arith.select %closing, %last_ack, %n1 : i32
  %now = arith.select %freed, %no_connection, %n2 : i32

  scf.if %released {
    %let_go = trikeshed.drain %held : !held -> index
    %r = trikeshed.append %snd_una, %next : !register, i32 -> index
  }
  scf.if %ends {
    %let_go = trikeshed.drain %held : !held -> index
    %counted = mach.msg_send %reset, %was : !count, i32
  }
  scf.if %finished {
    %counted = mach.msg_send %closed, %was : !count, i32
  }
  scf.if %answered {
    %r = trikeshed.append %timeouts, %zero : !register, i32 -> index
  }
  scf.if %rejected {
    func.call @control(%ipout, %sent, %address, %from, %echo_port, %from_port, %ack, %zero, %rst_bit, %zero)
        : (!ipout, !count, i32, i32, i32, i32, i32, i32, i32, i32) -> ()
  }
  scf.if %echoes {
    // the echo, and where the FIN came with the data, our FIN in the same segment: one sequence number more
    %take_bytes = arith.index_cast %take : i32 to index
    %data_end = arith.addi %data_at, %take_bytes : index
    %after_data = arith.addi %expected, %take : i32
    %fin_too = arith.extui %fin_taken : i1 to i32
    %after = arith.addi %after_data, %fin_too : i32
    %ours_data = arith.addi %next, %take : i32
    %ours_after = arith.addi %ours_data, %fin_too : i32
    %echo_flags = arith.select %fin_taken, %fin_psh_ack, %psh_ack : i32
    func.call @keep(%held, %timeouts, %waited, %address, %from, %from_port, %next, %after, %echo_flags, %zero,
        %zero, %port, %data_at, %data_end)
        : (!held, !register, !register, i32, i32, i32, i32, i32, i32, i32, i32, !packet_port, index, index) -> ()
    func.call @out_held(%ipout, %held, %sent) : (!ipout, !held, !count) -> ()
    %r0 = trikeshed.append %rcv_nxt, %after : !register, i32 -> index
    %r1 = trikeshed.append %snd_nxt, %ours_after : !register, i32 -> index
  }
  scf.if %fin_acked {
    %after = arith.addi %expected, %one : i32
    %r = trikeshed.append %rcv_nxt, %after : !register, i32 -> index
    func.call @control(%ipout, %sent, %address, %from, %echo_port, %from_port, %next, %after, %ack_bit, %zero)
        : (!ipout, !count, i32, i32, i32, i32, i32, i32, i32, i32) -> ()
  }
  scf.if %our_fin {
    // our FIN acknowledges the peer's where this segment brought it, and takes one of our sequence space
    %fin_here = arith.extui %fin_now : i1 to i32
    %after = arith.addi %expected, %fin_here : i32
    %ours_after = arith.addi %next, %one : i32
    func.call @keep(%held, %timeouts, %waited, %address, %from, %from_port, %next, %after, %fin_ack, %zero, %zero,
        %port, %c0, %c0)
        : (!held, !register, !register, i32, i32, i32, i32, i32, i32, i32, i32, !packet_port, index, index) -> ()
    func.call @out_held(%ipout, %held, %sent) : (!ipout, !held, !count) -> ()
    %r0 = trikeshed.append %rcv_nxt, %after : !register, i32 -> index
    %r1 = trikeshed.append %snd_nxt, %ours_after : !register, i32 -> index
  }
  scf.if %update {
    func.call @control(%ipout, %sent, %address, %from, %echo_port, %from_port, %next, %expected, %ack_bit, %window)
        : (!ipout, !count, i32, i32, i32, i32, i32, i32, i32, i32) -> ()
  }
  scf.if %current {
    func.call @control(%ipout, %sent, %address, %from, %echo_port, %from_port, %next, %expected, %ack_bit,
        %current_window) : (!ipout, !count, i32, i32, i32, i32, i32, i32, i32, i32) -> ()
  }
  scf.if %lost {
    %counted = mach.msg_send %disordered, %data : !count, i32
  }
  %changed = arith.cmpi ne, %now, %was : i32
  scf.if %changed {
    %r = trikeshed.append %state, %now : !register, i32 -> index
  }
  return
}

// TCP (RFC 9293), over the datagram that carries it: an echo service on port 7 (RFC 862), opened passively by one peer
// at a time.  A segment that is not whole or whose checksum is wrong is dropped.  One from the peer and the port that
// hold the connection, for port 7 at this interface's address, is the connection's.  Any other is for no connection:
// a SYN for port 7 that carries neither ACK nor RST, while none is held, opens one; the rest is answered as the
// closed state answers.  The connection is registers: its state (0 none, 1 SYN-RECEIVED, 2 ESTABLISHED, 3 CLOSE-WAIT,
// 4 LAST-ACK: the states a passive open and a peer's close pass through), the peer's address, port and MSS, the next
// sequence expected, our next sequence and the oldest not acknowledged, and for the segment the ring holds how many
// times it timed out and the turns it has waited
func.func private @tcp(%port: !packet_port, %ipout: !ipout, %held: !held, %clock: !register, %state: !register,
                       %peer: !register, %peer_port: !register, %rcv_nxt: !register, %snd_nxt: !register,
                       %snd_una: !register, %mss: !register, %timeouts: !register, %waited: !register,
                       %address: i32, %seen: !count, %unsound: !count, %stray: !count, %disordered: !count,
                       %sent: !count, %opened: !count, %closed: !count, %reset: !count) {
  %c0 = arith.constant 0 : index
  %c2 = arith.constant 2 : index
  %c4 = arith.constant 4 : index
  %c8 = arith.constant 8 : index
  %c12 = arith.constant 12 : index
  %c13 = arith.constant 13 : index
  %c16 = arith.constant 16 : index
  %c20 = arith.constant 20 : index
  %zero = arith.constant 0 : i32
  %echo_port = arith.constant 7 : i32
  %syn_bit = arith.constant 2 : i32
  %ack_bit = arith.constant 16 : i32
  %opens_with = arith.constant 0x16 : i32
  %no_connection = arith.constant 0 : i32
  %true = arith.constant true
  %held_bytes = mach.msgcount %port : !packet_port
  %length = arith.index_cast %held_bytes : index to i32
  %counted = mach.msg_send %seen, %length : !count, i32
  %own = func.call @segment(%port) : (!packet_port) -> index
  %sound = arith.cmpi ne, %own, %c0 : index
  scf.if %sound {
    %header = func.call @header(%port) : (!packet_port) -> index
    %to_port_at = arith.addi %header, %c2 : index
    %seq_at = arith.addi %header, %c4 : index
    %ack_at = arith.addi %header, %c8 : index
    %flags_at = arith.addi %header, %c13 : index
    %options = arith.addi %header, %c20 : index
    %data_at = arith.addi %header, %own : index
    %data_bytes = arith.subi %held_bytes, %data_at : index
    %data = arith.index_cast %data_bytes : index to i32
    %from = func.call @be32(%port, %c12) : (!packet_port, index) -> i32
    %to = func.call @be32(%port, %c16) : (!packet_port, index) -> i32
    %from_port = func.call @be16(%port, %header) : (!packet_port, index) -> i32
    %to_port = func.call @be16(%port, %to_port_at) : (!packet_port, index) -> i32
    %seq = func.call @be32(%port, %seq_at) : (!packet_port, index) -> i32
    %ack = func.call @be32(%port, %ack_at) : (!packet_port, index) -> i32
    %flags = func.call @u8(%port, %flags_at) : (!packet_port, index) -> i32
    %now = func.call @last(%state) : (!register) -> i32
    %its_peer = func.call @last(%peer) : (!register) -> i32
    %its_port = func.call @last(%peer_port) : (!register) -> i32
    %to_us = arith.cmpi eq, %to, %address : i32
    %to_echo = arith.cmpi eq, %to_port, %echo_port : i32
    %here = arith.andi %to_us, %to_echo : i1
    %connected = arith.cmpi ne, %now, %no_connection : i32
    %same_peer = arith.cmpi eq, %from, %its_peer : i32
    %same_port = arith.cmpi eq, %from_port, %its_port : i32
    %same = arith.andi %same_peer, %same_port : i1
    %theirs = arith.andi %connected, %same : i1
    %ours = arith.andi %theirs, %here : i1
    scf.if %ours {
      func.call @connection(%port, %ipout, %held, %state, %rcv_nxt, %snd_nxt, %snd_una, %mss, %timeouts, %waited,
          %address, %from, %from_port, %seq, %ack, %flags, %data_at, %data, %disordered, %sent, %closed, %reset)
          : (!packet_port, !ipout, !held, !register, !register, !register, !register, !register, !register,
             !register, i32, i32, i32, i32, i32, i32, index, i32, !count, !count, !count, !count) -> ()
    } else {
      // of SYN, RST and ACK (bits 1, 2 and 4), the SYN alone
      %free = arith.cmpi eq, %now, %no_connection : i32
      %controls = arith.andi %flags, %opens_with : i32
      %syn_alone = arith.cmpi eq, %controls, %syn_bit : i32
      %asked = arith.andi %here, %syn_alone : i1
      %opens = arith.andi %asked, %free : i1
      scf.if %opens {
        func.call @listen(%port, %ipout, %held, %clock, %state, %peer, %peer_port, %rcv_nxt, %snd_nxt, %snd_una,
            %mss, %timeouts, %waited, %address, %from, %from_port, %seq, %options, %data_at, %sent, %opened)
            : (!packet_port, !ipout, !held, !register, !register, !register, !register, !register, !register,
               !register, !register, !register, !register, i32, i32, i32, i32, index, index, !count, !count) -> ()
      } else {
        // port 7 listens while no connection is held (RFC 9293 3.10.7.2): a reset is dropped, an ACK draws the
        // reset as the closed state's does, and anything else without an ACK is dropped, not answered
        %ack_set = arith.andi %flags, %ack_bit : i32
        %unacked = arith.cmpi eq, %ack_set, %zero : i32
        %listening = arith.andi %here, %free : i1
        %unanswered = arith.andi %listening, %unacked : i1
        %answered = arith.xori %unanswered, %true : i1
        %answerable = arith.andi %to_us, %answered : i1
        func.call @closed(%ipout, %sent, %address, %answerable, %from, %from_port, %to_port, %seq, %ack, %flags,
            %data, %stray) : (!ipout, !count, i32, i1, i32, i32, i32, i32, i32, i32, i32, !count) -> ()
      }
    }
  } else {
    %noted = mach.msg_send %unsound, %length : !count, i32
  }
  return
}

// TCP's timer: its port has fired, once a turn, and the tick is kept: the clock an initial sequence is taken from.
// While the ring holds a segment its turns are counted, the turn it was sent in the first, and when they come past a
// second (more than 100, as @pending counts them) it has timed out, a hundred ticks after it was sent: it is sent
// again, the same bytes, and waits again from that turn.  The twelfth timeout in a row, when it has gone out 12 times
// and nothing has answered it since the last acknowledgement (@connection starts the count again), ends the
// connection instead: a reset, <SEQ=SND.NXT><CTL=RST> (RFC 9293 3.10.5), the ring emptied, and the seat free for the
// next SYN
func.func private @tcp_timer(%port: !tick_port, %ipout: !ipout, %held: !held, %clock: !register, %state: !register,
                             %peer: !register, %peer_port: !register, %snd_nxt: !register, %timeouts: !register,
                             %waited: !register, %address: i32, %sent: !count, %resent: !count, %reset: !count) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %zero = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %second = arith.constant 100 : i32
  %limit = arith.constant 12 : i32
  %echo_port = arith.constant 7 : i32
  %rst_bit = arith.constant 4 : i32
  %no_connection = arith.constant 0 : i32
  %ticks = mach.msgcount %port : !tick_port
  scf.for %k = %c0 to %ticks step %c1 {
    %tick = mach.msg_receive %port[%k] : !tick_port -> i32
    %kept = trikeshed.append %clock, %tick : !register, i32 -> index
    %bytes = trikeshed.size %held : !held
    %holds = arith.cmpi ne, %bytes, %c0 : index
    scf.if %holds {
      %turns = func.call @last(%waited) : (!register) -> i32
      %longer = arith.addi %turns, %one : i32
      %timed_out = arith.cmpi ugt, %longer, %second : i32
      %next_wait = arith.select %timed_out, %one, %longer : i32
      %w = trikeshed.append %waited, %next_wait : !register, i32 -> index
      scf.if %timed_out {
        %before = func.call @last(%timeouts) : (!register) -> i32
        %count = arith.addi %before, %one : i32
        %spent = arith.cmpi uge, %count, %limit : i32
        scf.if %spent {
          %to = func.call @last(%peer) : (!register) -> i32
          %to_port = func.call @last(%peer_port) : (!register) -> i32
          %next = func.call @last(%snd_nxt) : (!register) -> i32
          %was = func.call @last(%state) : (!register) -> i32
          func.call @control(%ipout, %sent, %address, %to, %echo_port, %to_port, %next, %zero, %rst_bit, %zero)
              : (!ipout, !count, i32, i32, i32, i32, i32, i32, i32, i32) -> ()
          %let_go = trikeshed.drain %held : !held -> index
          %s = trikeshed.append %state, %no_connection : !register, i32 -> index
          %counted = mach.msg_send %reset, %was : !count, i32
        } else {
          func.call @out_held(%ipout, %held, %sent) : (!ipout, !held, !count) -> ()
          %t = trikeshed.append %timeouts, %count : !register, i32 -> index
          %counted = mach.msg_send %resent, %count : !count, i32
        }
      }
    }
  }
  return
}

// the ping task: the timer port has fired, and every fourth tick is an echo request (type 8) to the gateway with no
// data, its sequence one more than the last, 16 bits going round, the first 1.  The sequences asked are a ring, the
// last 16
func.func private @ping(%port: !tick_port, %ipout: !ipout, %gateway: i32, %identifier: i32, %pings: !pings) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %every = arith.constant 4 : i32
  %due_at = arith.constant 0 : i32
  %none = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %ones = arith.constant 0xffff : i32
  %protocol = arith.constant 1 : i32
  %echo_request = arith.constant 0x0800 : i32
  %held = mach.msgcount %port : !tick_port
  scf.for %k = %c0 to %held step %c1 {
    %tick = mach.msg_receive %port[%k] : !tick_port -> i32
    %phase = arith.remui %tick, %every : i32
    %due = arith.cmpi eq, %phase, %due_at : i32
    scf.if %due {
      %asked = trikeshed.size %pings : !pings
      %any = arith.cmpi ne, %asked, %c0 : index
      %was = scf.if %any -> (i32) {
        %newest = arith.subi %asked, %c1 : index
        %last = trikeshed.at %pings[%newest] : !pings, index -> i32
        scf.yield %last : i32
      } else {
        scf.yield %none : i32
      }
      %more = arith.addi %was, %one : i32
      %next = arith.andi %more, %ones : i32
      %kept = trikeshed.append %pings, %next : !pings, i32 -> index
      %s0 = arith.addi %echo_request, %identifier : i32
      %s1 = arith.addi %s0, %next : i32
      %check = func.call @checksum(%s1) : (i32) -> i32
      func.call @lead(%ipout, %gateway, %protocol) : (!ipout, i32, i32) -> ()
      func.call @out16(%ipout, %echo_request) : (!ipout, i32) -> ()
      func.call @out16(%ipout, %check) : (!ipout, i32) -> ()
      func.call @out16(%ipout, %identifier) : (!ipout, i32) -> ()
      func.call @out16(%ipout, %next) : (!ipout, i32) -> ()
      %went = mach.flush %ipout : !ipout
    }
  }
  return
}

// the ping task's other side: the reply port has fired.  An echo reply with the ping's identifier and a sequence among
// those asked is a line on the console, "pong" and the sequence, said at once.  Any other is dropped, one of ICMP's
func.func private @pong(%port: !reply_port, %identifier: i32, %pings: !pings, %console: !console, %dropped: !count) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %pong = arith.constant 44 : index
  %pong_end = arith.constant 49 : index
  %newline = arith.constant 10 : i8
  %false = arith.constant false
  %held = mach.msgcount %port : !reply_port
  %asked = trikeshed.size %pings : !pings
  scf.for %k = %c0 to %held step %c1 {
    %theirs, %echoed = mach.msg_receive %port[%k] : !reply_port -> i32, i32
    %ours = arith.cmpi eq, %theirs, %identifier : i32
    %sent = scf.for %n = %c0 to %asked step %c1 iter_args(%found = %false) -> (i1) {
      %sequence = trikeshed.at %pings[%n] : !pings, index -> i32
      %same = arith.cmpi eq, %sequence, %echoed : i32
      %either = arith.ori %found, %same : i1
      scf.yield %either : i1
    }
    %match = arith.andi %ours, %sent : i1
    scf.if %match {
      %echoed64 = arith.extui %echoed : i32 to i64
      func.call @say(%console, %pong, %pong_end) : (!console, index, index) -> ()
      func.call @number(%console, %echoed64) : (!console, i64) -> ()
      %line = mach.msg_send %console, %newline : !console, i8
      %said = mach.flush %console : !console
    } else {
      %noted = mach.msg_send %dropped, %echoed : !count, i32
    }
  }
  return
}

// a request sent as a frame to its next hop's MAC, under an IPv4 header of 20 bytes (RFC 791): no options, TOS 0, an
// identification one more than the last datagram's (16 bits, the first 1), flags and offset 0, TTL 64.  The header's
// checksum is worked out from the words it is about to send
func.func private @ip_frame(%request: !packet_port, %tx: !transmit, %hop_mac: i64, %identification: !register,
                            %mac: i64, %address: i32) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c4 = arith.constant 4 : index
  %c5 = arith.constant 5 : index
  %one = arith.constant 1 : i32
  %ones = arith.constant 0xffff : i32
  %header_bytes = arith.constant 20 : i32
  %version_ihl_tos = arith.constant 0x4500 : i32
  %unfragmented = arith.constant 0 : i32
  %ttl = arith.constant 0x4000 : i32
  %ip_type = arith.constant 0x0800 : i32
  %held = mach.msgcount %request : !packet_port
  %to = func.call @be32(%request, %c0) : (!packet_port, index) -> i32
  %protocol = func.call @u8(%request, %c4) : (!packet_port, index) -> i32
  %carried = arith.subi %held, %c5 : index
  %carried32 = arith.index_cast %carried : index to i32
  %total = arith.addi %carried32, %header_bytes : i32
  %was = func.call @last(%identification) : (!register) -> i32
  %more = arith.addi %was, %one : i32
  %id = arith.andi %more, %ones : i32
  %kept = trikeshed.append %identification, %id : !register, i32 -> index
  %ttl_protocol = arith.ori %ttl, %protocol : i32
  %our_words = func.call @sum32(%address) : (i32) -> i32
  %to_words = func.call @sum32(%to) : (i32) -> i32
  %s0 = arith.addi %version_ihl_tos, %total : i32
  %s1 = arith.addi %s0, %id : i32
  %s2 = arith.addi %s1, %ttl_protocol : i32
  %s3 = arith.addi %s2, %our_words : i32
  %s4 = arith.addi %s3, %to_words : i32
  %check = func.call @checksum(%s4) : (i32) -> i32
  func.call @ethernet(%tx, %hop_mac, %mac, %ip_type) : (!transmit, i64, i64, i32) -> ()
  func.call @tx16(%tx, %version_ihl_tos) : (!transmit, i32) -> ()
  func.call @tx16(%tx, %total) : (!transmit, i32) -> ()
  func.call @tx16(%tx, %id) : (!transmit, i32) -> ()
  func.call @tx16(%tx, %unfragmented) : (!transmit, i32) -> ()
  func.call @tx16(%tx, %ttl_protocol) : (!transmit, i32) -> ()
  func.call @tx16(%tx, %check) : (!transmit, i32) -> ()
  func.call @tx32(%tx, %address) : (!transmit, i32) -> ()
  func.call @tx32(%tx, %to) : (!transmit, i32) -> ()
  scf.for %k = %c5 to %held step %c1 {
    %byte = mach.msg_receive %request[%k] : !packet_port -> i8
    %row = mach.msg_send %tx, %byte : !transmit, i8
  }
  %went = mach.flush %tx : !transmit
  return
}

// IPv4 (RFC 791), sent.  A request is the destination, the protocol, and the bytes to carry.  Its next hop is the
// destination where the route is on the link, else the route's gateway.  The hop's MAC known, the request goes to the
// transmit port as a frame.  The MAC not known: one ARP request for the hop is broadcast, and the request is kept in
// the pending port, where @pending finds it at the end of the turn.  It is dropped instead when there is no route, or
// when a request already waits there: the wait register is how many turns that one has waited, 0 while none does
func.func private @ipout(%port: !packet_port, %tx: !transmit, %wait: !wait, %waited: !register,
                         %bindings: !bindings, %identification: !register, %mac: i64, %address: i32,
                         %seen: !count, %dropped: !count) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %no_route = arith.constant 0 : i32
  %no_wait = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %arp_request = arith.constant 1 : i32
  %everyone = arith.constant 0xffffffffffff : i64
  %unknown = arith.constant 0 : i64
  %none = arith.constant -1 : i64
  %held = mach.msgcount %port : !packet_port
  %length = arith.index_cast %held : index to i32
  %counted = mach.msg_send %seen, %length : !count, i32
  %to = func.call @be32(%port, %c0) : (!packet_port, index) -> i32
  %hop = func.call @route(%to) : (i32) -> i32
  %routed = arith.cmpi ne, %hop, %no_route : i32
  %hop_mac = func.call @resolve(%bindings, %hop) : (!bindings, i32) -> i64
  %resolved = arith.cmpi ne, %hop_mac, %none : i64
  scf.if %resolved {
    func.call @ip_frame(%port, %tx, %hop_mac, %identification, %mac, %address)
        : (!packet_port, !transmit, i64, !register, i64, i32) -> ()
  } else {
    %turns = func.call @last(%waited) : (!register) -> i32
    %room = arith.cmpi eq, %turns, %no_wait : i32
    %waits = arith.andi %routed, %room : i1
    scf.if %waits {
      func.call @arp_frame(%tx, %everyone, %arp_request, %mac, %address, %unknown, %hop)
          : (!transmit, i64, i32, i64, i32, i64, i32) -> ()
      scf.for %k = %c0 to %held step %c1 {
        %byte = mach.msg_receive %port[%k] : !packet_port -> i8
        %row = mach.msg_send %wait, %byte : !wait, i8
      }
      %kept = trikeshed.append %waited, %one : !register, i32 -> index
    } else {
      %noted = mach.msg_send %dropped, %length : !count, i32
    }
  }
  return
}

// the pending port has fired, at the end of a turn: the request that waits for a MAC is asked again.  The MAC known by
// now, it goes to the transmit port as a frame.  Else it waits another turn, in the port this fire emptied, through
// a right that only appends; and once it has waited longer than a second it is dropped, one of @ipout's
func.func private @pending(%port: !packet_port, %tx: !transmit, %wait: !wait, %waited: !register,
                           %bindings: !bindings, %identification: !register, %mac: i64, %address: i32,
                           %dropped: !count) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %no_wait = arith.constant 0 : i32
  %one = arith.constant 1 : i32
  %none = arith.constant -1 : i64
  // a second, in ticks: the machine's timer interrupts a hundred times a second (utils/mach/aarch64/start.S's
  // timer_arm sets it a hundredth of a second ahead, and machine.mlir's irq arms it again at every tick), a turn is
  // a tick, and this port is fired once a turn
  %limit = arith.constant 100 : i32
  %held = mach.msgcount %port : !packet_port
  %to = func.call @be32(%port, %c0) : (!packet_port, index) -> i32
  %hop = func.call @route(%to) : (i32) -> i32
  %hop_mac = func.call @resolve(%bindings, %hop) : (!bindings, i32) -> i64
  %resolved = arith.cmpi ne, %hop_mac, %none : i64
  %turns = func.call @last(%waited) : (!register) -> i32
  // the turns it will have waited when it is asked next, 0 where it waits no longer
  %next = scf.if %resolved -> (i32) {
    func.call @ip_frame(%port, %tx, %hop_mac, %identification, %mac, %address)
        : (!packet_port, !transmit, i64, !register, i64, i32) -> ()
    scf.yield %no_wait : i32
  } else {
    %expired = arith.cmpi ugt, %turns, %limit : i32
    %again = scf.if %expired -> (i32) {
      %length = arith.index_cast %held : index to i32
      %noted = mach.msg_send %dropped, %length : !count, i32
      scf.yield %no_wait : i32
    } else {
      scf.for %k = %c0 to %held step %c1 {
        %byte = mach.msg_receive %port[%k] : !packet_port -> i8
        %row = mach.msg_send %wait, %byte : !wait, i8
      }
      %older = arith.addi %turns, %one : i32
      scf.yield %older : i32
    }
    scf.yield %again : i32
  }
  %kept = trikeshed.append %waited, %next : !register, i32 -> index
  return
}

// the transmit port has fired: its frame goes to the device a byte at a time, one shorter than 60 bytes filled out with
// zeros, and is sent
func.func private @transmit(%port: !packet_port, %seen: !count) {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c60 = arith.constant 60 : index
  %zero = arith.constant 0 : i32
  %held = mach.msgcount %port : !packet_port
  %length = arith.index_cast %held : index to i32
  %counted = mach.msg_send %seen, %length : !count, i32
  scf.for %k = %c0 to %held step %c1 {
    %byte = func.call @u8(%port, %k) : (!packet_port, index) -> i32
    func.call @nic_put(%byte) : (i32) -> ()
  }
  scf.for %k = %held to %c60 step %c1 {
    func.call @nic_put(%zero) : (i32) -> ()
  }
  func.call @nic_commit() : () -> ()
  return
}

// The device, hosted: what a booted kernel's driver defines in its place.  The script is the polls in order; the
// state is how many polls have been made, where in the frames the current frame starts and the next one will, and how
// many bytes the frame being sent has been put

// the device's polls in order: the length of the frame each one finds, 0 where it finds none, which ends a
// turn's receiving.  A turn that frames come in is a row; the turns between them, a poll each, are rows of 25
memref.global "private" constant @script_lengths : memref<1725xi32> = dense<[
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0,
  60, 0,
  47, 55, 68, 0,
  54, 53, 0,
  0,
  42, 42, 42, 42, 0,
  47, 14, 70, 60, 60, 60, 60, 1515, 0,
  48, 49, 47, 47, 47, 50, 48, 48, 0,
  48, 45, 44, 0,
  45, 38, 50, 49, 46, 47, 54, 0,
  48, 0,
  48, 60, 0,
  46, 60, 47, 0,
  58, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0,
  54, 0,
  59, 58, 59, 59, 0,
  59, 59, 58, 54, 54, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  54, 0,
  59, 1514, 0,
  54, 0,
  54, 0,
  58, 58, 54, 54, 0,
  54, 54, 58, 58, 54, 58, 58, 0,
  54, 0,
  58, 54, 58, 57, 57, 58, 58, 0,
  60, 0,
  654, 0,
  118, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  54, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  66, 0,
  64, 0,
  54, 0,
  54, 0,
  54, 0,
  58, 0,
  57, 0,
  54, 0
]>

// the frames those polls find, end to end
memref.global "private" constant @script : memref<8335xi8> = dense<[
  // 1. the gateway asks who has 10.0.2.15: ARP request, padded to 60 as a wire pads it (60 bytes)
  0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x06, 0x00, 0x01,
  0x08, 0x00, 0x06, 0x04, 0x00, 0x01, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00, 0x02, 0x02,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0a, 0x00, 0x02, 0x0f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  // 2. an echo request to us, its 5 bytes of data an odd length (identifier 0x1234, sequence 1) (47 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x21, 0x10, 0x01, 0x00, 0x00, 0xff, 0x01, 0x93, 0xca, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0x1f, 0xf8, 0x12, 0x34, 0x00, 0x01, 0x6b, 0x61, 0x39, 0x71, 0x21,
  // 3. UDP to port 7 from 192.0.2.7:5000, a host beyond the gateway: 13 bytes, checksummed (55 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x29, 0x12, 0x01, 0x00, 0x00, 0x3f, 0x11, 0x9b, 0xad, 0xc0, 0x00, 0x02, 0x07, 0x0a, 0x00,
  0x02, 0x0f, 0x13, 0x88, 0x00, 0x07, 0x00, 0x15, 0xd3, 0xd2, 0x68, 0x65, 0x6c, 0x6c, 0x6f, 0x2c,
  0x20, 0x77, 0x6f, 0x72, 0x6c, 0x64, 0x0a,
  // 4. UDP to port 7 from 10.0.2.2:5001 with no checksum (0): 26 bytes (68 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x36, 0x12, 0x02, 0x00, 0x00, 0xff, 0x11, 0x91, 0xa4, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x13, 0x89, 0x00, 0x07, 0x00, 0x22, 0x00, 0x00, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66,
  0x67, 0x68, 0x69, 0x6a, 0x6b, 0x6c, 0x6d, 0x6e, 0x6f, 0x70, 0x71, 0x72, 0x73, 0x74, 0x75, 0x76,
  0x77, 0x78, 0x79, 0x7a,
  // 5. an echo request, sequence 2, under a header of 24 bytes (IHL 6: three no-operations, end of options) (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x46, 0x00,
  0x00, 0x28, 0x10, 0x02, 0x00, 0x00, 0xff, 0x01, 0x90, 0xc1, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x01, 0x01, 0x01, 0x00, 0x08, 0x00, 0x1f, 0x60, 0x12, 0x34, 0x00, 0x02, 0x6f, 0x70,
  0x74, 0x69, 0x6f, 0x6e, 0x73, 0x21,
  // 6. an echo request, sequence 3, and 7 bytes of 0xa5 after the datagram's total length (53 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x20, 0x10, 0x03, 0x00, 0x00, 0xff, 0x01, 0x93, 0xc9, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0x07, 0xe9, 0x12, 0x34, 0x00, 0x03, 0x74, 0x72, 0x69, 0x6d, 0xa5, 0xa5,
  0xa5, 0xa5, 0xa5, 0xa5, 0xa5,
  // 7. the gateway's echo reply to the ping of tick 104 (identifier 0x4e4f, sequence 27) (42 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x1c, 0x11, 0x01, 0x00, 0x00, 0xff, 0x01, 0x92, 0xcf, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x00, 0x00, 0xb1, 0x95, 0x4e, 0x4f, 0x00, 0x1b,
  // 8. draws nothing: an echo reply to sequence 27 under another identifier (0x1234) (42 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x1c, 0x11, 0x02, 0x00, 0x00, 0xff, 0x01, 0x92, 0xce, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x00, 0x00, 0xed, 0xb0, 0x12, 0x34, 0x00, 0x1b,
  // 9. draws nothing: an echo reply to a ping not asked yet (sequence 28) (42 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x1c, 0x11, 0x03, 0x00, 0x00, 0xff, 0x01, 0x92, 0xcd, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x00, 0x00, 0xb1, 0x94, 0x4e, 0x4f, 0x00, 0x1c,
  // 10. draws nothing: an echo reply to the ping before the last 16 asked (sequence 11) (42 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x1c, 0x11, 0x04, 0x00, 0x00, 0xff, 0x01, 0x92, 0xcc, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x00, 0x00, 0xb1, 0xa5, 0x4e, 0x4f, 0x00, 0x0b,
  // 11. draws nothing: an echo request to our address in a frame for another MAC (52:54:00:12:34:57) (47 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x57, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x21, 0x10, 0x04, 0x00, 0x00, 0xff, 0x01, 0x93, 0xc7, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0x9b, 0xed, 0x12, 0x34, 0x00, 0x04, 0x6f, 0x74, 0x68, 0x65, 0x72,
  // 12. draws nothing: a header of 14 bytes and nothing after it (14 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00,
  // 13. draws nothing: an IPv6 router advertisement (ethertype 0x86dd), sent to our MAC (70 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x56, 0x00, 0x00, 0x00, 0x02, 0x86, 0xdd, 0x60, 0x00,
  0x00, 0x00, 0x00, 0x10, 0x3a, 0xff, 0xfe, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0xff, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x86, 0x00, 0x35, 0x26, 0x40, 0x00, 0x07, 0x08, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  // 14. draws nothing, and teaches nothing: 10.0.2.3 asks who has 10.0.2.99 (60 bytes)
  0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x03, 0x08, 0x06, 0x00, 0x01,
  0x08, 0x00, 0x06, 0x04, 0x00, 0x01, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x03, 0x0a, 0x00, 0x02, 0x03,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0a, 0x00, 0x02, 0x63, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  // 15. draws nothing: the gateway asks who has 10.0.2.15 in an ARP packet of hardware 6, not Ethernet's 1 (60 bytes)
  0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x06, 0x00, 0x06,
  0x08, 0x00, 0x06, 0x04, 0x00, 0x01, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00, 0x02, 0x02,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0a, 0x00, 0x02, 0x0f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  // 16. draws nothing: and in one whose protocol addresses are 5 bytes (60 bytes)
  0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x06, 0x00, 0x01,
  0x08, 0x00, 0x06, 0x05, 0x00, 0x01, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00, 0x02, 0x02,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0a, 0x00, 0x02, 0x0f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  // 17. draws nothing: an ARP probe for 10.0.2.15, its sender's address 0.0.0.0 (60 bytes)
  0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x52, 0x54, 0x00, 0x12, 0x34, 0x57, 0x08, 0x06, 0x00, 0x01,
  0x08, 0x00, 0x06, 0x04, 0x00, 0x01, 0x52, 0x54, 0x00, 0x12, 0x34, 0x57, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0a, 0x00, 0x02, 0x0f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  // 18. draws nothing: an echo request in a frame one byte too long for Ethernet, its 1473 of data all 0 (1515 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x05, 0xdd, 0x10, 0x14, 0x00, 0x00, 0xff, 0x01, 0x8d, 0xfb, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0xe5, 0xb7, 0x12, 0x34, 0x00, 0x14,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  // 19. draws nothing: an echo request whose IPv4 header checksum is wrong (48 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x22, 0x10, 0x05, 0x00, 0x00, 0xff, 0x01, 0x92, 0xc5, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0xb6, 0x8a, 0x12, 0x34, 0x00, 0x05, 0x68, 0x65, 0x61, 0x64, 0x65, 0x72,
  // 20. draws nothing: version 6 under ethertype 0x0800 (49 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x65, 0x00,
  0x00, 0x23, 0x10, 0x07, 0x00, 0x00, 0xff, 0x01, 0x73, 0xc2, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0x25, 0x7c, 0x12, 0x34, 0x00, 0x07, 0x76, 0x65, 0x72, 0x73, 0x69, 0x6f,
  0x6e,
  // 21. draws nothing: a header of four words (47 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x44, 0x00,
  0x00, 0x21, 0x10, 0x08, 0x00, 0x00, 0xff, 0x01, 0xa0, 0xd2, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0x88, 0xef, 0x12, 0x34, 0x00, 0x08, 0x77, 0x6f, 0x72, 0x64, 0x73,
  // 22. draws nothing: a total length of 200 in a datagram of 33 bytes (47 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0xc8, 0x10, 0x09, 0x00, 0x00, 0xff, 0x01, 0x93, 0x1b, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0x90, 0xf1, 0x12, 0x34, 0x00, 0x09, 0x74, 0x6f, 0x74, 0x61, 0x6c,
  // 23. draws nothing: a total length of 16, shorter than its header (47 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x10, 0x10, 0x0a, 0x00, 0x00, 0xff, 0x01, 0x93, 0xd2, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0x8e, 0xe6, 0x12, 0x34, 0x00, 0x0a, 0x73, 0x68, 0x6f, 0x72, 0x74,
  // 24. draws nothing: the first fragment of an echo request (more fragments set) (50 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x24, 0x10, 0x06, 0x20, 0x00, 0xff, 0x01, 0x73, 0xc2, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0x42, 0x12, 0x12, 0x34, 0x00, 0x06, 0x66, 0x72, 0x61, 0x67, 0x6d, 0x65,
  0x6e, 0x74,
  // 25. draws nothing: a later fragment (offset 1, no more fragments) (48 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x22, 0x10, 0x0b, 0x00, 0x01, 0xff, 0x01, 0x93, 0xbe, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0xaa, 0x72, 0x12, 0x34, 0x00, 0x0b, 0x6f, 0x66, 0x66, 0x73, 0x65, 0x74,
  // 26. draws nothing: an echo request for 10.0.2.16, in a frame for our MAC (48 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x22, 0x10, 0x0c, 0x00, 0x00, 0xff, 0x01, 0x93, 0xbd, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x10, 0x08, 0x00, 0x8d, 0xbc, 0x12, 0x34, 0x00, 0x0c, 0x6e, 0x6f, 0x74, 0x20, 0x75, 0x73,
  // 27. an echo request to the subnet's broadcast, 10.0.2.255, in a frame for everyone (48 bytes)
  0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x22, 0x10, 0x0d, 0x00, 0x00, 0xff, 0x01, 0x92, 0xcd, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0xff, 0x08, 0x00, 0xaa, 0x66, 0x12, 0x34, 0x00, 0x0d, 0x73, 0x75, 0x62, 0x6e, 0x65, 0x74,
  // 28. an echo request to 255.255.255.255 (45 bytes)
  0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x1f, 0x10, 0x0e, 0x00, 0x00, 0xff, 0x01, 0x9f, 0xce, 0x0a, 0x00, 0x02, 0x02, 0xff, 0xff,
  0xff, 0xff, 0x08, 0x00, 0x18, 0x51, 0x12, 0x34, 0x00, 0x0e, 0x61, 0x6c, 0x6c,
  // 29. UDP to port 7 from 10.0.2.2:5003, 2 bytes chosen so that the answer's checksum computes to 0 (44 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x1e, 0x12, 0x03, 0x00, 0x00, 0xff, 0x11, 0x91, 0xbb, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x13, 0x8b, 0x00, 0x07, 0x00, 0x0a, 0xff, 0xff, 0xd4, 0x37,
  // 30. draws nothing: an echo request whose ICMP checksum is wrong (45 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x1f, 0x10, 0x0f, 0x00, 0x00, 0xff, 0x01, 0x93, 0xbe, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0x45, 0x47, 0x12, 0x34, 0x00, 0x0f, 0x73, 0x75, 0x6d,
  // 31. draws nothing: 4 bytes of ICMP (38 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x18, 0x10, 0x10, 0x00, 0x00, 0xff, 0x01, 0x93, 0xc4, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0xf7, 0xff,
  // 32. draws nothing: UDP to port 7 whose checksum is wrong (50 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x24, 0x12, 0x04, 0x00, 0x00, 0xff, 0x11, 0x91, 0xb4, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x13, 0x8a, 0x00, 0x07, 0x00, 0x10, 0x2b, 0x81, 0x63, 0x68, 0x65, 0x63, 0x6b, 0x73,
  0x75, 0x6d,
  // 33. draws nothing: UDP to port 9 (49 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x23, 0x12, 0x05, 0x00, 0x00, 0xff, 0x11, 0x91, 0xb4, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x13, 0x8c, 0x00, 0x09, 0x00, 0x0f, 0x36, 0xeb, 0x64, 0x69, 0x73, 0x63, 0x61, 0x72,
  0x64,
  // 34. draws nothing: UDP to port 7 with a length of 4 and no checksum (46 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x20, 0x12, 0x06, 0x00, 0x00, 0xff, 0x11, 0x91, 0xb6, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x13, 0x8d, 0x00, 0x07, 0x00, 0x04, 0x00, 0x00, 0x6c, 0x65, 0x6e, 0x34,
  // 35. draws nothing: UDP to port 7 with a length of 99 where 13 bytes came, and no checksum (47 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x21, 0x12, 0x07, 0x00, 0x00, 0xff, 0x11, 0x91, 0xb4, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x13, 0x8e, 0x00, 0x07, 0x00, 0x63, 0x00, 0x00, 0x6c, 0x65, 0x6e, 0x39, 0x39,
  // 36. draws nothing but two counts: a TCP reset to port 7 from 10.0.2.2:40009, for no connection (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x13, 0x01, 0x00, 0x00, 0xff, 0x06, 0x90, 0xbe, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x49, 0x00, 0x07, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x50, 0x04,
  0x00, 0x00, 0xfb, 0x7e, 0x00, 0x00,
  // 37. an echo request from 10.0.2.3, on the link, whose MAC no ARP packet has taught (48 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x03, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x22, 0x10, 0x10, 0x00, 0x00, 0xff, 0x01, 0x93, 0xb9, 0x0a, 0x00, 0x02, 0x03, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0xab, 0x78, 0x12, 0x34, 0x00, 0x10, 0x64, 0x69, 0x72, 0x65, 0x63, 0x74,
  // 38. draws nothing: an echo request from 10.0.2.4, also not known, while that answer waits (48 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x04, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x22, 0x10, 0x11, 0x00, 0x00, 0xff, 0x01, 0x93, 0xb7, 0x0a, 0x00, 0x02, 0x04, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0xa0, 0x81, 0x12, 0x34, 0x00, 0x11, 0x73, 0x65, 0x63, 0x6f, 0x6e, 0x64,
  // 39. 10.0.2.3's ARP reply to us: learned, and a reply is not answered (60 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x03, 0x08, 0x06, 0x00, 0x01,
  0x08, 0x00, 0x06, 0x04, 0x00, 0x02, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x03, 0x0a, 0x00, 0x02, 0x03,
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x0a, 0x00, 0x02, 0x0f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  // 40. an echo request from 10.0.2.97, inside 10.0.2.96/30, in a frame from the gateway (46 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x02, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x20, 0x10, 0x12, 0x00, 0x00, 0xff, 0x01, 0x93, 0x5b, 0x0a, 0x00, 0x02, 0x61, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0xfc, 0xe3, 0x12, 0x34, 0x00, 0x12, 0x73, 0x6e, 0x75, 0x67,
  // 41. draws nothing: 10.0.2.2, now at 52:55:0a:00:02:99, asks who has 10.0.2.99 (60 bytes)
  0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x06, 0x00, 0x01,
  0x08, 0x00, 0x06, 0x04, 0x00, 0x01, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x0a, 0x00, 0x02, 0x02,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0a, 0x00, 0x02, 0x63, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  // 42. an echo request from 10.0.2.4 again, now that nothing waits (47 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x04, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x21, 0x10, 0x13, 0x00, 0x00, 0xff, 0x01, 0x93, 0xb6, 0x0a, 0x00, 0x02, 0x04, 0x0a, 0x00,
  0x02, 0x0f, 0x08, 0x00, 0xb4, 0xe7, 0x12, 0x34, 0x00, 0x13, 0x61, 0x67, 0x61, 0x69, 0x6e,
  // 43. TCP: a SYN for port 7 from 10.0.2.2:40000, sequence 1000, its one option MSS 1460 (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x01, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xbb, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xe8, 0x00, 0x00, 0x00, 0x00, 0x60, 0x02,
  0xff, 0xff, 0xdf, 0xe6, 0x00, 0x00, 0x02, 0x04, 0x05, 0xb4,
  // 44. TCP: draws nothing: the ACK of our SYN,ACK, which has been sent twice by now (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x02, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xbe, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xe9, 0x00, 0x04, 0x45, 0xc1, 0x50, 0x10,
  0xff, 0xff, 0xb1, 0xce, 0x00, 0x00,
  // 45. TCP: data 5 past the next expected, while the window is open (59 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2d, 0x14, 0x03, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb8, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xee, 0x00, 0x04, 0x45, 0xc1, 0x50, 0x18,
  0xff, 0xff, 0x60, 0xee, 0x00, 0x00, 0x65, 0x61, 0x72, 0x6c, 0x79,
  // 46. TCP: draws nothing: data in order under a data offset of 4 words (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x04, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb8, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xe9, 0x00, 0x04, 0x45, 0xc1, 0x40, 0x18,
  0xff, 0xff, 0xe5, 0xe0, 0x00, 0x00, 0x66, 0x6f, 0x75, 0x72,
  // 47. TCP: draws nothing: data in order under a data offset of 15 words, in a segment of 25 bytes (59 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2d, 0x14, 0x05, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb6, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xe9, 0x00, 0x04, 0x45, 0xc1, 0xf0, 0x18,
  0xff, 0xff, 0xba, 0xe5, 0x00, 0x00, 0x73, 0x68, 0x6f, 0x72, 0x74,
  // 48. TCP: 5 bytes of data, "hello", its ACK 2^31 + 1 past our next sequence: behind it, modulo 2^32 (59 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2d, 0x14, 0x06, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb5, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xe9, 0x80, 0x04, 0x45, 0xc2, 0x50, 0x18,
  0xff, 0xff, 0xed, 0xed, 0x00, 0x00, 0x68, 0x65, 0x6c, 0x6c, 0x6f,
  // 49. TCP: the same segment again (59 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2d, 0x14, 0x07, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb4, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xe9, 0x00, 0x04, 0x45, 0xc1, 0x50, 0x18,
  0xff, 0xff, 0x6d, 0xef, 0x00, 0x00, 0x68, 0x65, 0x6c, 0x6c, 0x6f,
  // 50. TCP: a segment ahead of sequence, 100 past the next expected (59 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2d, 0x14, 0x08, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb3, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x04, 0x52, 0x00, 0x04, 0x45, 0xc1, 0x50, 0x18,
  0xff, 0xff, 0x86, 0x8e, 0x00, 0x00, 0x61, 0x68, 0x65, 0x61, 0x64,
  // 51. TCP: data in order, "more", while the echo is not acknowledged (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x09, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb3, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xee, 0x00, 0x04, 0x45, 0xc1, 0x50, 0x18,
  0xff, 0xff, 0xd1, 0xe8, 0x00, 0x00, 0x6d, 0x6f, 0x72, 0x65,
  // 52. TCP: draws nothing: an ACK of 2 of the echo's 5 bytes, which lets go of nothing (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x0a, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb6, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xee, 0x00, 0x04, 0x45, 0xc3, 0x50, 0x10,
  0xff, 0xff, 0xb1, 0xc7, 0x00, 0x00,
  // 53. TCP: draws nothing: a reset 1 past the next expected, outside a window of 0 (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x0b, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb5, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xef, 0x00, 0x00, 0x00, 0x00, 0x50, 0x04,
  0x00, 0x00, 0xf7, 0x99, 0x00, 0x00,
  // 54. TCP: the ACK of the echo, which has been sent twice by now (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x0c, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb4, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xee, 0x00, 0x04, 0x45, 0xc6, 0x50, 0x10,
  0xff, 0xff, 0xb1, 0xc4, 0x00, 0x00,
  // 55. TCP: draws nothing: data whose checksum is wrong (59 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2d, 0x14, 0x0d, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xae, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xee, 0x00, 0x04, 0x45, 0xc6, 0x50, 0x18,
  0xff, 0xff, 0x63, 0xd7, 0x00, 0x00, 0x77, 0x72, 0x6f, 0x6e, 0x67,
  // 56. TCP: a full MSS of data, 1460 bytes (1514 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x05, 0xdc, 0x14, 0x0e, 0x00, 0x00, 0x40, 0x06, 0x48, 0xfe, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x03, 0xee, 0x00, 0x04, 0x45, 0xc6, 0x50, 0x18,
  0xff, 0xff, 0x3c, 0x39, 0x00, 0x00, 0x03, 0x0a, 0x11, 0x18, 0x1f, 0x26, 0x2d, 0x34, 0x3b, 0x42,
  0x49, 0x50, 0x57, 0x5e, 0x65, 0x6c, 0x73, 0x7a, 0x81, 0x88, 0x8f, 0x96, 0x9d, 0xa4, 0xab, 0xb2,
  0xb9, 0xc0, 0xc7, 0xce, 0xd5, 0xdc, 0xe3, 0xea, 0xf1, 0xf8, 0x04, 0x0b, 0x12, 0x19, 0x20, 0x27,
  0x2e, 0x35, 0x3c, 0x43, 0x4a, 0x51, 0x58, 0x5f, 0x66, 0x6d, 0x74, 0x7b, 0x82, 0x89, 0x90, 0x97,
  0x9e, 0xa5, 0xac, 0xb3, 0xba, 0xc1, 0xc8, 0xcf, 0xd6, 0xdd, 0xe4, 0xeb, 0xf2, 0xf9, 0x05, 0x0c,
  0x13, 0x1a, 0x21, 0x28, 0x2f, 0x36, 0x3d, 0x44, 0x4b, 0x52, 0x59, 0x60, 0x67, 0x6e, 0x75, 0x7c,
  0x83, 0x8a, 0x91, 0x98, 0x9f, 0xa6, 0xad, 0xb4, 0xbb, 0xc2, 0xc9, 0xd0, 0xd7, 0xde, 0xe5, 0xec,
  0xf3, 0xfa, 0x06, 0x0d, 0x14, 0x1b, 0x22, 0x29, 0x30, 0x37, 0x3e, 0x45, 0x4c, 0x53, 0x5a, 0x61,
  0x68, 0x6f, 0x76, 0x7d, 0x84, 0x8b, 0x92, 0x99, 0xa0, 0xa7, 0xae, 0xb5, 0xbc, 0xc3, 0xca, 0xd1,
  0xd8, 0xdf, 0xe6, 0xed, 0xf4, 0x00, 0x07, 0x0e, 0x15, 0x1c, 0x23, 0x2a, 0x31, 0x38, 0x3f, 0x46,
  0x4d, 0x54, 0x5b, 0x62, 0x69, 0x70, 0x77, 0x7e, 0x85, 0x8c, 0x93, 0x9a, 0xa1, 0xa8, 0xaf, 0xb6,
  0xbd, 0xc4, 0xcb, 0xd2, 0xd9, 0xe0, 0xe7, 0xee, 0xf5, 0x01, 0x08, 0x0f, 0x16, 0x1d, 0x24, 0x2b,
  0x32, 0x39, 0x40, 0x47, 0x4e, 0x55, 0x5c, 0x63, 0x6a, 0x71, 0x78, 0x7f, 0x86, 0x8d, 0x94, 0x9b,
  0xa2, 0xa9, 0xb0, 0xb7, 0xbe, 0xc5, 0xcc, 0xd3, 0xda, 0xe1, 0xe8, 0xef, 0xf6, 0x02, 0x09, 0x10,
  0x17, 0x1e, 0x25, 0x2c, 0x33, 0x3a, 0x41, 0x48, 0x4f, 0x56, 0x5d, 0x64, 0x6b, 0x72, 0x79, 0x80,
  0x87, 0x8e, 0x95, 0x9c, 0xa3, 0xaa, 0xb1, 0xb8, 0xbf, 0xc6, 0xcd, 0xd4, 0xdb, 0xe2, 0xe9, 0xf0,
  0xf7, 0x03, 0x0a, 0x11, 0x18, 0x1f, 0x26, 0x2d, 0x34, 0x3b, 0x42, 0x49, 0x50, 0x57, 0x5e, 0x65,
  0x6c, 0x73, 0x7a, 0x81, 0x88, 0x8f, 0x96, 0x9d, 0xa4, 0xab, 0xb2, 0xb9, 0xc0, 0xc7, 0xce, 0xd5,
  0xdc, 0xe3, 0xea, 0xf1, 0xf8, 0x04, 0x0b, 0x12, 0x19, 0x20, 0x27, 0x2e, 0x35, 0x3c, 0x43, 0x4a,
  0x51, 0x58, 0x5f, 0x66, 0x6d, 0x74, 0x7b, 0x82, 0x89, 0x90, 0x97, 0x9e, 0xa5, 0xac, 0xb3, 0xba,
  0xc1, 0xc8, 0xcf, 0xd6, 0xdd, 0xe4, 0xeb, 0xf2, 0xf9, 0x05, 0x0c, 0x13, 0x1a, 0x21, 0x28, 0x2f,
  0x36, 0x3d, 0x44, 0x4b, 0x52, 0x59, 0x60, 0x67, 0x6e, 0x75, 0x7c, 0x83, 0x8a, 0x91, 0x98, 0x9f,
  0xa6, 0xad, 0xb4, 0xbb, 0xc2, 0xc9, 0xd0, 0xd7, 0xde, 0xe5, 0xec, 0xf3, 0xfa, 0x06, 0x0d, 0x14,
  0x1b, 0x22, 0x29, 0x30, 0x37, 0x3e, 0x45, 0x4c, 0x53, 0x5a, 0x61, 0x68, 0x6f, 0x76, 0x7d, 0x84,
  0x8b, 0x92, 0x99, 0xa0, 0xa7, 0xae, 0xb5, 0xbc, 0xc3, 0xca, 0xd1, 0xd8, 0xdf, 0xe6, 0xed, 0xf4,
  0x00, 0x07, 0x0e, 0x15, 0x1c, 0x23, 0x2a, 0x31, 0x38, 0x3f, 0x46, 0x4d, 0x54, 0x5b, 0x62, 0x69,
  0x70, 0x77, 0x7e, 0x85, 0x8c, 0x93, 0x9a, 0xa1, 0xa8, 0xaf, 0xb6, 0xbd, 0xc4, 0xcb, 0xd2, 0xd9,
  0xe0, 0xe7, 0xee, 0xf5, 0x01, 0x08, 0x0f, 0x16, 0x1d, 0x24, 0x2b, 0x32, 0x39, 0x40, 0x47, 0x4e,
  0x55, 0x5c, 0x63, 0x6a, 0x71, 0x78, 0x7f, 0x86, 0x8d, 0x94, 0x9b, 0xa2, 0xa9, 0xb0, 0xb7, 0xbe,
  0xc5, 0xcc, 0xd3, 0xda, 0xe1, 0xe8, 0xef, 0xf6, 0x02, 0x09, 0x10, 0x17, 0x1e, 0x25, 0x2c, 0x33,
  0x3a, 0x41, 0x48, 0x4f, 0x56, 0x5d, 0x64, 0x6b, 0x72, 0x79, 0x80, 0x87, 0x8e, 0x95, 0x9c, 0xa3,
  0xaa, 0xb1, 0xb8, 0xbf, 0xc6, 0xcd, 0xd4, 0xdb, 0xe2, 0xe9, 0xf0, 0xf7, 0x03, 0x0a, 0x11, 0x18,
  0x1f, 0x26, 0x2d, 0x34, 0x3b, 0x42, 0x49, 0x50, 0x57, 0x5e, 0x65, 0x6c, 0x73, 0x7a, 0x81, 0x88,
  0x8f, 0x96, 0x9d, 0xa4, 0xab, 0xb2, 0xb9, 0xc0, 0xc7, 0xce, 0xd5, 0xdc, 0xe3, 0xea, 0xf1, 0xf8,
  0x04, 0x0b, 0x12, 0x19, 0x20, 0x27, 0x2e, 0x35, 0x3c, 0x43, 0x4a, 0x51, 0x58, 0x5f, 0x66, 0x6d,
  0x74, 0x7b, 0x82, 0x89, 0x90, 0x97, 0x9e, 0xa5, 0xac, 0xb3, 0xba, 0xc1, 0xc8, 0xcf, 0xd6, 0xdd,
  0xe4, 0xeb, 0xf2, 0xf9, 0x05, 0x0c, 0x13, 0x1a, 0x21, 0x28, 0x2f, 0x36, 0x3d, 0x44, 0x4b, 0x52,
  0x59, 0x60, 0x67, 0x6e, 0x75, 0x7c, 0x83, 0x8a, 0x91, 0x98, 0x9f, 0xa6, 0xad, 0xb4, 0xbb, 0xc2,
  0xc9, 0xd0, 0xd7, 0xde, 0xe5, 0xec, 0xf3, 0xfa, 0x06, 0x0d, 0x14, 0x1b, 0x22, 0x29, 0x30, 0x37,
  0x3e, 0x45, 0x4c, 0x53, 0x5a, 0x61, 0x68, 0x6f, 0x76, 0x7d, 0x84, 0x8b, 0x92, 0x99, 0xa0, 0xa7,
  0xae, 0xb5, 0xbc, 0xc3, 0xca, 0xd1, 0xd8, 0xdf, 0xe6, 0xed, 0xf4, 0x00, 0x07, 0x0e, 0x15, 0x1c,
  0x23, 0x2a, 0x31, 0x38, 0x3f, 0x46, 0x4d, 0x54, 0x5b, 0x62, 0x69, 0x70, 0x77, 0x7e, 0x85, 0x8c,
  0x93, 0x9a, 0xa1, 0xa8, 0xaf, 0xb6, 0xbd, 0xc4, 0xcb, 0xd2, 0xd9, 0xe0, 0xe7, 0xee, 0xf5, 0x01,
  0x08, 0x0f, 0x16, 0x1d, 0x24, 0x2b, 0x32, 0x39, 0x40, 0x47, 0x4e, 0x55, 0x5c, 0x63, 0x6a, 0x71,
  0x78, 0x7f, 0x86, 0x8d, 0x94, 0x9b, 0xa2, 0xa9, 0xb0, 0xb7, 0xbe, 0xc5, 0xcc, 0xd3, 0xda, 0xe1,
  0xe8, 0xef, 0xf6, 0x02, 0x09, 0x10, 0x17, 0x1e, 0x25, 0x2c, 0x33, 0x3a, 0x41, 0x48, 0x4f, 0x56,
  0x5d, 0x64, 0x6b, 0x72, 0x79, 0x80, 0x87, 0x8e, 0x95, 0x9c, 0xa3, 0xaa, 0xb1, 0xb8, 0xbf, 0xc6,
  0xcd, 0xd4, 0xdb, 0xe2, 0xe9, 0xf0, 0xf7, 0x03, 0x0a, 0x11, 0x18, 0x1f, 0x26, 0x2d, 0x34, 0x3b,
  0x42, 0x49, 0x50, 0x57, 0x5e, 0x65, 0x6c, 0x73, 0x7a, 0x81, 0x88, 0x8f, 0x96, 0x9d, 0xa4, 0xab,
  0xb2, 0xb9, 0xc0, 0xc7, 0xce, 0xd5, 0xdc, 0xe3, 0xea, 0xf1, 0xf8, 0x04, 0x0b, 0x12, 0x19, 0x20,
  0x27, 0x2e, 0x35, 0x3c, 0x43, 0x4a, 0x51, 0x58, 0x5f, 0x66, 0x6d, 0x74, 0x7b, 0x82, 0x89, 0x90,
  0x97, 0x9e, 0xa5, 0xac, 0xb3, 0xba, 0xc1, 0xc8, 0xcf, 0xd6, 0xdd, 0xe4, 0xeb, 0xf2, 0xf9, 0x05,
  0x0c, 0x13, 0x1a, 0x21, 0x28, 0x2f, 0x36, 0x3d, 0x44, 0x4b, 0x52, 0x59, 0x60, 0x67, 0x6e, 0x75,
  0x7c, 0x83, 0x8a, 0x91, 0x98, 0x9f, 0xa6, 0xad, 0xb4, 0xbb, 0xc2, 0xc9, 0xd0, 0xd7, 0xde, 0xe5,
  0xec, 0xf3, 0xfa, 0x06, 0x0d, 0x14, 0x1b, 0x22, 0x29, 0x30, 0x37, 0x3e, 0x45, 0x4c, 0x53, 0x5a,
  0x61, 0x68, 0x6f, 0x76, 0x7d, 0x84, 0x8b, 0x92, 0x99, 0xa0, 0xa7, 0xae, 0xb5, 0xbc, 0xc3, 0xca,
  0xd1, 0xd8, 0xdf, 0xe6, 0xed, 0xf4, 0x00, 0x07, 0x0e, 0x15, 0x1c, 0x23, 0x2a, 0x31, 0x38, 0x3f,
  0x46, 0x4d, 0x54, 0x5b, 0x62, 0x69, 0x70, 0x77, 0x7e, 0x85, 0x8c, 0x93, 0x9a, 0xa1, 0xa8, 0xaf,
  0xb6, 0xbd, 0xc4, 0xcb, 0xd2, 0xd9, 0xe0, 0xe7, 0xee, 0xf5, 0x01, 0x08, 0x0f, 0x16, 0x1d, 0x24,
  0x2b, 0x32, 0x39, 0x40, 0x47, 0x4e, 0x55, 0x5c, 0x63, 0x6a, 0x71, 0x78, 0x7f, 0x86, 0x8d, 0x94,
  0x9b, 0xa2, 0xa9, 0xb0, 0xb7, 0xbe, 0xc5, 0xcc, 0xd3, 0xda, 0xe1, 0xe8, 0xef, 0xf6, 0x02, 0x09,
  0x10, 0x17, 0x1e, 0x25, 0x2c, 0x33, 0x3a, 0x41, 0x48, 0x4f, 0x56, 0x5d, 0x64, 0x6b, 0x72, 0x79,
  0x80, 0x87, 0x8e, 0x95, 0x9c, 0xa3, 0xaa, 0xb1, 0xb8, 0xbf, 0xc6, 0xcd, 0xd4, 0xdb, 0xe2, 0xe9,
  0xf0, 0xf7, 0x03, 0x0a, 0x11, 0x18, 0x1f, 0x26, 0x2d, 0x34, 0x3b, 0x42, 0x49, 0x50, 0x57, 0x5e,
  0x65, 0x6c, 0x73, 0x7a, 0x81, 0x88, 0x8f, 0x96, 0x9d, 0xa4, 0xab, 0xb2, 0xb9, 0xc0, 0xc7, 0xce,
  0xd5, 0xdc, 0xe3, 0xea, 0xf1, 0xf8, 0x04, 0x0b, 0x12, 0x19, 0x20, 0x27, 0x2e, 0x35, 0x3c, 0x43,
  0x4a, 0x51, 0x58, 0x5f, 0x66, 0x6d, 0x74, 0x7b, 0x82, 0x89, 0x90, 0x97, 0x9e, 0xa5, 0xac, 0xb3,
  0xba, 0xc1, 0xc8, 0xcf, 0xd6, 0xdd, 0xe4, 0xeb, 0xf2, 0xf9, 0x05, 0x0c, 0x13, 0x1a, 0x21, 0x28,
  0x2f, 0x36, 0x3d, 0x44, 0x4b, 0x52, 0x59, 0x60, 0x67, 0x6e, 0x75, 0x7c, 0x83, 0x8a, 0x91, 0x98,
  0x9f, 0xa6, 0xad, 0xb4, 0xbb, 0xc2, 0xc9, 0xd0, 0xd7, 0xde, 0xe5, 0xec, 0xf3, 0xfa, 0x06, 0x0d,
  0x14, 0x1b, 0x22, 0x29, 0x30, 0x37, 0x3e, 0x45, 0x4c, 0x53, 0x5a, 0x61, 0x68, 0x6f, 0x76, 0x7d,
  0x84, 0x8b, 0x92, 0x99, 0xa0, 0xa7, 0xae, 0xb5, 0xbc, 0xc3, 0xca, 0xd1, 0xd8, 0xdf, 0xe6, 0xed,
  0xf4, 0x00, 0x07, 0x0e, 0x15, 0x1c, 0x23, 0x2a, 0x31, 0x38, 0x3f, 0x46, 0x4d, 0x54, 0x5b, 0x62,
  0x69, 0x70, 0x77, 0x7e, 0x85, 0x8c, 0x93, 0x9a, 0xa1, 0xa8, 0xaf, 0xb6, 0xbd, 0xc4, 0xcb, 0xd2,
  0xd9, 0xe0, 0xe7, 0xee, 0xf5, 0x01, 0x08, 0x0f, 0x16, 0x1d, 0x24, 0x2b, 0x32, 0x39, 0x40, 0x47,
  0x4e, 0x55, 0x5c, 0x63, 0x6a, 0x71, 0x78, 0x7f, 0x86, 0x8d, 0x94, 0x9b, 0xa2, 0xa9, 0xb0, 0xb7,
  0xbe, 0xc5, 0xcc, 0xd3, 0xda, 0xe1, 0xe8, 0xef, 0xf6, 0x02, 0x09, 0x10, 0x17, 0x1e, 0x25, 0x2c,
  0x33, 0x3a, 0x41, 0x48, 0x4f, 0x56, 0x5d, 0x64, 0x6b, 0x72, 0x79, 0x80, 0x87, 0x8e, 0x95, 0x9c,
  0xa3, 0xaa, 0xb1, 0xb8, 0xbf, 0xc6, 0xcd, 0xd4, 0xdb, 0xe2, 0xe9, 0xf0, 0xf7, 0x03, 0x0a, 0x11,
  0x18, 0x1f, 0x26, 0x2d, 0x34, 0x3b, 0x42, 0x49, 0x50, 0x57, 0x5e, 0x65, 0x6c, 0x73, 0x7a, 0x81,
  0x88, 0x8f, 0x96, 0x9d, 0xa4, 0xab, 0xb2, 0xb9, 0xc0, 0xc7, 0xce, 0xd5, 0xdc, 0xe3, 0xea, 0xf1,
  0xf8, 0x04, 0x0b, 0x12, 0x19, 0x20, 0x27, 0x2e, 0x35, 0x3c, 0x43, 0x4a, 0x51, 0x58, 0x5f, 0x66,
  0x6d, 0x74, 0x7b, 0x82, 0x89, 0x90, 0x97, 0x9e, 0xa5, 0xac, 0xb3, 0xba, 0xc1, 0xc8, 0xcf, 0xd6,
  0xdd, 0xe4, 0xeb, 0xf2, 0xf9, 0x05, 0x0c, 0x13, 0x1a, 0x21, 0x28, 0x2f, 0x36, 0x3d, 0x44, 0x4b,
  0x52, 0x59, 0x60, 0x67, 0x6e, 0x75, 0x7c, 0x83, 0x8a, 0x91, 0x98, 0x9f, 0xa6, 0xad, 0xb4, 0xbb,
  0xc2, 0xc9, 0xd0, 0xd7, 0xde, 0xe5, 0xec, 0xf3, 0xfa, 0x06, 0x0d, 0x14, 0x1b, 0x22, 0x29, 0x30,
  0x37, 0x3e, 0x45, 0x4c, 0x53, 0x5a, 0x61, 0x68, 0x6f, 0x76, 0x7d, 0x84, 0x8b, 0x92, 0x99, 0xa0,
  0xa7, 0xae, 0xb5, 0xbc, 0xc3, 0xca, 0xd1, 0xd8, 0xdf, 0xe6, 0xed, 0xf4, 0x00, 0x07, 0x0e, 0x15,
  0x1c, 0x23, 0x2a, 0x31, 0x38, 0x3f, 0x46, 0x4d, 0x54, 0x5b, 0x62, 0x69, 0x70, 0x77, 0x7e, 0x85,
  0x8c, 0x93, 0x9a, 0xa1, 0xa8, 0xaf, 0xb6, 0xbd, 0xc4, 0xcb, 0xd2, 0xd9, 0xe0, 0xe7, 0xee, 0xf5,
  0x01, 0x08, 0x0f, 0x16, 0x1d, 0x24, 0x2b, 0x32, 0x39, 0x40, 0x47, 0x4e, 0x55, 0x5c, 0x63, 0x6a,
  0x71, 0x78, 0x7f, 0x86, 0x8d, 0x94, 0x9b, 0xa2, 0xa9, 0xb0,
  // 57. TCP: the peer's FIN, which acknowledges that echo (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x0f, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb1, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x09, 0xa2, 0x00, 0x04, 0x4b, 0x7a, 0x50, 0x11,
  0xff, 0xff, 0xa6, 0x5b, 0x00, 0x00,
  // 58. TCP: draws nothing: the ACK of our FIN, and the connection is closed (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x10, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xb0, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x40, 0x00, 0x07, 0x00, 0x00, 0x09, 0xa3, 0x00, 0x04, 0x4b, 0x7b, 0x50, 0x10,
  0xff, 0xff, 0xa6, 0x5a, 0x00, 0x00,
  // 59. TCP: a SYN from port 40001, sequence 5000, its MSS 9000: the seat is free (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x11, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xab, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x00, 0x13, 0x88, 0x00, 0x00, 0x00, 0x00, 0x60, 0x02,
  0xff, 0xff, 0xb2, 0xd1, 0x00, 0x00, 0x02, 0x04, 0x23, 0x28,
  // 60. TCP: data that acknowledges no more than our initial sequence, before the SYN,ACK is acknowledged (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x12, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xaa, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x00, 0x13, 0x89, 0x00, 0x0c, 0x35, 0x00, 0x50, 0x18,
  0xff, 0xff, 0xcf, 0xfc, 0x00, 0x00, 0x73, 0x6f, 0x6f, 0x6e,
  // 61. TCP: an ACK past our next sequence, before the SYN,ACK is acknowledged (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x13, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xad, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x00, 0x13, 0x89, 0x00, 0x0c, 0x35, 0x05, 0x50, 0x10,
  0xff, 0xff, 0xb2, 0xe1, 0x00, 0x00,
  // 62. TCP: a reset 10 past the next expected, inside the window the SYN,ACK said (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x14, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xac, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x00, 0x13, 0x93, 0x00, 0x00, 0x00, 0x00, 0x50, 0x04,
  0x00, 0x00, 0xe7, 0xf4, 0x00, 0x00,
  // 63. TCP: draws nothing: the ACK of our SYN,ACK (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x15, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xab, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x00, 0x13, 0x89, 0x00, 0x0c, 0x35, 0x01, 0x50, 0x10,
  0xff, 0xff, 0xb2, 0xe5, 0x00, 0x00,
  // 64. TCP: an ACK of 1000 bytes that were never sent (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x16, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xaa, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x00, 0x13, 0x89, 0x00, 0x0c, 0x38, 0xe9, 0x50, 0x10,
  0xff, 0xff, 0xae, 0xfd, 0x00, 0x00,
  // 65. TCP: a SYN from another peer's port 40001, 192.0.2.7's, while the seat is taken (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x17, 0x00, 0x00, 0x40, 0x06, 0x98, 0x9f, 0xc0, 0x00, 0x02, 0x07, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x01, 0x2c, 0xc8, 0x00, 0x00, 0x00, 0x00, 0x60, 0x02,
  0xff, 0xff, 0x00, 0xff, 0x00, 0x00, 0x02, 0x04, 0x05, 0xb4,
  // 66. TCP: a SYN from the peer's other port 40006, while the seat is taken (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x18, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xa4, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x46, 0x00, 0x07, 0x00, 0x01, 0x57, 0xc0, 0x00, 0x00, 0x00, 0x00, 0x60, 0x02,
  0xff, 0xff, 0x8c, 0x07, 0x00, 0x00, 0x02, 0x04, 0x05, 0xb4,
  // 67. TCP: a reset 10 past the next expected, inside the window (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x19, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xa7, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x00, 0x13, 0x93, 0x00, 0x00, 0x00, 0x00, 0x50, 0x04,
  0x00, 0x00, 0xe7, 0xf4, 0x00, 0x00,
  // 68. TCP: draws nothing: data in order with no ACK (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x1a, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xa2, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x00, 0x13, 0x89, 0x00, 0x00, 0x00, 0x00, 0x50, 0x08,
  0xff, 0xff, 0x06, 0x1c, 0x00, 0x00, 0x6d, 0x75, 0x74, 0x65,
  // 69. TCP: a SYN at the next expected (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x1b, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xa1, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x00, 0x13, 0x89, 0x00, 0x00, 0x00, 0x00, 0x60, 0x02,
  0xff, 0xff, 0xd0, 0x44, 0x00, 0x00, 0x02, 0x04, 0x05, 0xb4,
  // 70. TCP: draws nothing: a reset at the next expected, and the connection is gone (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x1c, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xa4, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x41, 0x00, 0x07, 0x00, 0x00, 0x13, 0x89, 0x00, 0x00, 0x00, 0x00, 0x50, 0x04,
  0x00, 0x00, 0xe7, 0xfe, 0x00, 0x00,
  // 71. TCP: a SYN for port 80 (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x1d, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x9f, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x43, 0x00, 0x50, 0x00, 0x00, 0x1b, 0x58, 0x00, 0x00, 0x00, 0x00, 0x60, 0x02,
  0xff, 0xff, 0xc8, 0x2a, 0x00, 0x00, 0x02, 0x04, 0x05, 0xb4,
  // 72. TCP: an ACK for no connection, acknowledging 123456 (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x1e, 0x00, 0x00, 0x40, 0x06, 0x4e, 0xa2, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x45, 0x00, 0x07, 0x00, 0x00, 0x17, 0x70, 0x00, 0x01, 0xe2, 0x40, 0x50, 0x10,
  0xff, 0xff, 0x01, 0xc6, 0x00, 0x00,
  // 73. TCP: a SYN,ACK for port 7, acknowledging 654321, where a SYN alone would open (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x1f, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x9d, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x45, 0x00, 0x07, 0x00, 0x00, 0x17, 0x70, 0x00, 0x09, 0xfb, 0xf1, 0x60, 0x12,
  0xff, 0xff, 0xd0, 0x4e, 0x00, 0x00, 0x02, 0x04, 0x05, 0xb4,
  // 74. TCP: a FIN with 3 bytes and no ACK, for port 80 (57 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2b, 0x14, 0x20, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x9d, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x43, 0x00, 0x50, 0x00, 0x00, 0x23, 0x28, 0x00, 0x00, 0x00, 0x00, 0x50, 0x09,
  0xff, 0xff, 0x10, 0x93, 0x00, 0x00, 0x62, 0x79, 0x65,
  // 75. TCP: draws nothing: the same for port 7, which listens (57 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2b, 0x14, 0x21, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x9c, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x43, 0x00, 0x07, 0x00, 0x00, 0x23, 0x28, 0x00, 0x00, 0x00, 0x00, 0x50, 0x09,
  0xff, 0xff, 0x10, 0xdc, 0x00, 0x00, 0x62, 0x79, 0x65,
  // 76. TCP: draws nothing: a SYN with RST for port 7 (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x22, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x9a, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x43, 0x00, 0x07, 0x00, 0x00, 0x23, 0x8c, 0x00, 0x00, 0x00, 0x00, 0x60, 0x06,
  0xff, 0xff, 0xc0, 0x3b, 0x00, 0x00, 0x02, 0x04, 0x05, 0xb4,
  // 77. TCP: draws nothing: a SYN for port 7 at the subnet's broadcast, 10.0.2.255 (58 bytes)
  0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x23, 0x00, 0x00, 0x40, 0x06, 0x4d, 0xa9, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0xff, 0x9c, 0x43, 0x00, 0x07, 0x00, 0x00, 0x1f, 0x40, 0x00, 0x00, 0x00, 0x00, 0x60, 0x02,
  0xff, 0xff, 0xc3, 0x9b, 0x00, 0x00, 0x02, 0x04, 0x05, 0xb4,
  // 78. TCP: a SYN from port 40002, sequence 0xffffffff, its one option an MSS cut off by the header's end (60 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2e, 0x14, 0x24, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x96, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x42, 0x00, 0x07, 0xff, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00, 0x60, 0x02,
  0xff, 0xff, 0xe4, 0x95, 0x00, 0x00, 0x01, 0x01, 0x02, 0x04, 0x03, 0xe8,
  // 79. TCP: its ACK, sequence 0, with 600 bytes of data and a FIN: 64 bytes more than the window said (654 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x02, 0x80, 0x14, 0x25, 0x00, 0x00, 0x40, 0x06, 0x4c, 0x43, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x42, 0x00, 0x07, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0c, 0x5c, 0x11, 0x50, 0x19,
  0xff, 0xff, 0xbc, 0xc6, 0x00, 0x00, 0x03, 0x0a, 0x11, 0x18, 0x1f, 0x26, 0x2d, 0x34, 0x3b, 0x42,
  0x49, 0x50, 0x57, 0x5e, 0x65, 0x6c, 0x73, 0x7a, 0x81, 0x88, 0x8f, 0x96, 0x9d, 0xa4, 0xab, 0xb2,
  0xb9, 0xc0, 0xc7, 0xce, 0xd5, 0xdc, 0xe3, 0xea, 0xf1, 0xf8, 0x04, 0x0b, 0x12, 0x19, 0x20, 0x27,
  0x2e, 0x35, 0x3c, 0x43, 0x4a, 0x51, 0x58, 0x5f, 0x66, 0x6d, 0x74, 0x7b, 0x82, 0x89, 0x90, 0x97,
  0x9e, 0xa5, 0xac, 0xb3, 0xba, 0xc1, 0xc8, 0xcf, 0xd6, 0xdd, 0xe4, 0xeb, 0xf2, 0xf9, 0x05, 0x0c,
  0x13, 0x1a, 0x21, 0x28, 0x2f, 0x36, 0x3d, 0x44, 0x4b, 0x52, 0x59, 0x60, 0x67, 0x6e, 0x75, 0x7c,
  0x83, 0x8a, 0x91, 0x98, 0x9f, 0xa6, 0xad, 0xb4, 0xbb, 0xc2, 0xc9, 0xd0, 0xd7, 0xde, 0xe5, 0xec,
  0xf3, 0xfa, 0x06, 0x0d, 0x14, 0x1b, 0x22, 0x29, 0x30, 0x37, 0x3e, 0x45, 0x4c, 0x53, 0x5a, 0x61,
  0x68, 0x6f, 0x76, 0x7d, 0x84, 0x8b, 0x92, 0x99, 0xa0, 0xa7, 0xae, 0xb5, 0xbc, 0xc3, 0xca, 0xd1,
  0xd8, 0xdf, 0xe6, 0xed, 0xf4, 0x00, 0x07, 0x0e, 0x15, 0x1c, 0x23, 0x2a, 0x31, 0x38, 0x3f, 0x46,
  0x4d, 0x54, 0x5b, 0x62, 0x69, 0x70, 0x77, 0x7e, 0x85, 0x8c, 0x93, 0x9a, 0xa1, 0xa8, 0xaf, 0xb6,
  0xbd, 0xc4, 0xcb, 0xd2, 0xd9, 0xe0, 0xe7, 0xee, 0xf5, 0x01, 0x08, 0x0f, 0x16, 0x1d, 0x24, 0x2b,
  0x32, 0x39, 0x40, 0x47, 0x4e, 0x55, 0x5c, 0x63, 0x6a, 0x71, 0x78, 0x7f, 0x86, 0x8d, 0x94, 0x9b,
  0xa2, 0xa9, 0xb0, 0xb7, 0xbe, 0xc5, 0xcc, 0xd3, 0xda, 0xe1, 0xe8, 0xef, 0xf6, 0x02, 0x09, 0x10,
  0x17, 0x1e, 0x25, 0x2c, 0x33, 0x3a, 0x41, 0x48, 0x4f, 0x56, 0x5d, 0x64, 0x6b, 0x72, 0x79, 0x80,
  0x87, 0x8e, 0x95, 0x9c, 0xa3, 0xaa, 0xb1, 0xb8, 0xbf, 0xc6, 0xcd, 0xd4, 0xdb, 0xe2, 0xe9, 0xf0,
  0xf7, 0x03, 0x0a, 0x11, 0x18, 0x1f, 0x26, 0x2d, 0x34, 0x3b, 0x42, 0x49, 0x50, 0x57, 0x5e, 0x65,
  0x6c, 0x73, 0x7a, 0x81, 0x88, 0x8f, 0x96, 0x9d, 0xa4, 0xab, 0xb2, 0xb9, 0xc0, 0xc7, 0xce, 0xd5,
  0xdc, 0xe3, 0xea, 0xf1, 0xf8, 0x04, 0x0b, 0x12, 0x19, 0x20, 0x27, 0x2e, 0x35, 0x3c, 0x43, 0x4a,
  0x51, 0x58, 0x5f, 0x66, 0x6d, 0x74, 0x7b, 0x82, 0x89, 0x90, 0x97, 0x9e, 0xa5, 0xac, 0xb3, 0xba,
  0xc1, 0xc8, 0xcf, 0xd6, 0xdd, 0xe4, 0xeb, 0xf2, 0xf9, 0x05, 0x0c, 0x13, 0x1a, 0x21, 0x28, 0x2f,
  0x36, 0x3d, 0x44, 0x4b, 0x52, 0x59, 0x60, 0x67, 0x6e, 0x75, 0x7c, 0x83, 0x8a, 0x91, 0x98, 0x9f,
  0xa6, 0xad, 0xb4, 0xbb, 0xc2, 0xc9, 0xd0, 0xd7, 0xde, 0xe5, 0xec, 0xf3, 0xfa, 0x06, 0x0d, 0x14,
  0x1b, 0x22, 0x29, 0x30, 0x37, 0x3e, 0x45, 0x4c, 0x53, 0x5a, 0x61, 0x68, 0x6f, 0x76, 0x7d, 0x84,
  0x8b, 0x92, 0x99, 0xa0, 0xa7, 0xae, 0xb5, 0xbc, 0xc3, 0xca, 0xd1, 0xd8, 0xdf, 0xe6, 0xed, 0xf4,
  0x00, 0x07, 0x0e, 0x15, 0x1c, 0x23, 0x2a, 0x31, 0x38, 0x3f, 0x46, 0x4d, 0x54, 0x5b, 0x62, 0x69,
  0x70, 0x77, 0x7e, 0x85, 0x8c, 0x93, 0x9a, 0xa1, 0xa8, 0xaf, 0xb6, 0xbd, 0xc4, 0xcb, 0xd2, 0xd9,
  0xe0, 0xe7, 0xee, 0xf5, 0x01, 0x08, 0x0f, 0x16, 0x1d, 0x24, 0x2b, 0x32, 0x39, 0x40, 0x47, 0x4e,
  0x55, 0x5c, 0x63, 0x6a, 0x71, 0x78, 0x7f, 0x86, 0x8d, 0x94, 0x9b, 0xa2, 0xa9, 0xb0, 0xb7, 0xbe,
  0xc5, 0xcc, 0xd3, 0xda, 0xe1, 0xe8, 0xef, 0xf6, 0x02, 0x09, 0x10, 0x17, 0x1e, 0x25, 0x2c, 0x33,
  0x3a, 0x41, 0x48, 0x4f, 0x56, 0x5d, 0x64, 0x6b, 0x72, 0x79, 0x80, 0x87, 0x8e, 0x95, 0x9c, 0xa3,
  0xaa, 0xb1, 0xb8, 0xbf, 0xc6, 0xcd, 0xd4, 0xdb, 0xe2, 0xe9, 0xf0, 0xf7, 0x03, 0x0a, 0x11, 0x18,
  0x1f, 0x26, 0x2d, 0x34, 0x3b, 0x42, 0x49, 0x50, 0x57, 0x5e, 0x65, 0x6c, 0x73, 0x7a, 0x81, 0x88,
  0x8f, 0x96, 0x9d, 0xa4, 0xab, 0xb2, 0xb9, 0xc0, 0xc7, 0xce, 0xd5, 0xdc, 0xe3, 0xea, 0xf1, 0xf8,
  0x04, 0x0b, 0x12, 0x19, 0x20, 0x27, 0x2e, 0x35, 0x3c, 0x43, 0x4a, 0x51, 0x58, 0x5f, 0x66, 0x6d,
  0x74, 0x7b, 0x82, 0x89, 0x90, 0x97, 0x9e, 0xa5, 0xac, 0xb3, 0xba, 0xc1, 0xc8, 0xcf, 0xd6, 0xdd,
  0xe4, 0xeb, 0xf2, 0xf9, 0x05, 0x0c, 0x13, 0x1a, 0x21, 0x28, 0x2f, 0x36, 0x3d, 0x44, 0x4b, 0x52,
  0x59, 0x60, 0x67, 0x6e, 0x75, 0x7c, 0x83, 0x8a, 0x91, 0x98, 0x9f, 0xa6, 0xad, 0xb4,
  // 80. TCP: the ACK of that echo, with the 64 bytes that were not taken and the FIN (118 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x68, 0x14, 0x26, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x5a, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x42, 0x00, 0x07, 0x00, 0x00, 0x02, 0x18, 0x00, 0x0c, 0x5e, 0x29, 0x50, 0x19,
  0xff, 0xff, 0x6f, 0xda, 0x00, 0x00, 0xf1, 0xf8, 0x04, 0x0b, 0x12, 0x19, 0x20, 0x27, 0x2e, 0x35,
  0x3c, 0x43, 0x4a, 0x51, 0x58, 0x5f, 0x66, 0x6d, 0x74, 0x7b, 0x82, 0x89, 0x90, 0x97, 0x9e, 0xa5,
  0xac, 0xb3, 0xba, 0xc1, 0xc8, 0xcf, 0xd6, 0xdd, 0xe4, 0xeb, 0xf2, 0xf9, 0x05, 0x0c, 0x13, 0x1a,
  0x21, 0x28, 0x2f, 0x36, 0x3d, 0x44, 0x4b, 0x52, 0x59, 0x60, 0x67, 0x6e, 0x75, 0x7c, 0x83, 0x8a,
  0x91, 0x98, 0x9f, 0xa6, 0xad, 0xb4,
  // 81. TCP: draws nothing: the copy of that echo answered with the ACK it came with and a window of 0 (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x27, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x99, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x42, 0x00, 0x07, 0x00, 0x00, 0x02, 0x59, 0x00, 0x0c, 0x5e, 0x29, 0x50, 0x10,
  0x00, 0x00, 0x9a, 0xec, 0x00, 0x00,
  // 82. TCP: a SYN from port 40004, its options two no-operations, MSS 1200, a user timeout and an end (66 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x34, 0x14, 0x28, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x8c, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x44, 0x00, 0x07, 0x00, 0x00, 0x00, 0x2a, 0x00, 0x00, 0x00, 0x00, 0x80, 0x02,
  0xff, 0xff, 0xa5, 0x3f, 0x00, 0x00, 0x01, 0x01, 0x02, 0x04, 0x04, 0xb0, 0x1c, 0x04, 0x02, 0x58,
  0x00, 0x00,
  // 83. TCP: its ACK with 10 bytes of data (64 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x32, 0x14, 0x29, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x8d, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x44, 0x00, 0x07, 0x00, 0x00, 0x00, 0x2b, 0x00, 0x3e, 0x10, 0xad, 0x50, 0x18,
  0xff, 0xff, 0x16, 0x1e, 0x00, 0x00, 0x6c, 0x61, 0x73, 0x74, 0x20, 0x77, 0x6f, 0x72, 0x64, 0x73,
  // 84. TCP: the peer's FIN, which does not acknowledge the echo (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x2a, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x96, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x44, 0x00, 0x07, 0x00, 0x00, 0x00, 0x35, 0x00, 0x3e, 0x10, 0xad, 0x50, 0x11,
  0xff, 0xff, 0xea, 0x57, 0x00, 0x00,
  // 85. TCP: the ACK of the echo (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x2b, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x95, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x44, 0x00, 0x07, 0x00, 0x00, 0x00, 0x36, 0x00, 0x3e, 0x10, 0xb7, 0x50, 0x10,
  0xff, 0xff, 0xea, 0x4d, 0x00, 0x00,
  // 86. TCP: draws nothing: the ACK of our FIN, and the connection is closed (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x2c, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x94, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x44, 0x00, 0x07, 0x00, 0x00, 0x00, 0x36, 0x00, 0x3e, 0x10, 0xb8, 0x50, 0x10,
  0xff, 0xff, 0xea, 0x4c, 0x00, 0x00,
  // 87. TCP: a SYN from port 40007, sequence 7000 (58 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2c, 0x14, 0x2d, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x8f, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x47, 0x00, 0x07, 0x00, 0x00, 0x1b, 0x58, 0x00, 0x00, 0x00, 0x00, 0x60, 0x02,
  0xff, 0xff, 0xc8, 0x6f, 0x00, 0x00, 0x02, 0x04, 0x05, 0xb4,
  // 88. TCP: its ACK with 3 bytes of data and the FIN (57 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x2b, 0x14, 0x2e, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x8f, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x47, 0x00, 0x07, 0x00, 0x00, 0x1b, 0x59, 0x00, 0x3e, 0x41, 0x81, 0x50, 0x19,
  0xff, 0xff, 0xd6, 0xd7, 0x00, 0x00, 0x62, 0x79, 0x65,
  // 89. TCP: draws nothing: the ACK of that echo and of our FIN, and the connection is closed (54 bytes)
  0x52, 0x54, 0x00, 0x12, 0x34, 0x56, 0x52, 0x55, 0x0a, 0x00, 0x02, 0x99, 0x08, 0x00, 0x45, 0x00,
  0x00, 0x28, 0x14, 0x2f, 0x00, 0x00, 0x40, 0x06, 0x4e, 0x91, 0x0a, 0x00, 0x02, 0x02, 0x0a, 0x00,
  0x02, 0x0f, 0x9c, 0x47, 0x00, 0x07, 0x00, 0x00, 0x1b, 0x5d, 0x00, 0x3e, 0x41, 0x85, 0x50, 0x10,
  0xff, 0xff, 0x9e, 0x55, 0x00, 0x00
]>

memref.global "private" constant @script_mac : memref<6xi8> = dense<[0x52, 0x54, 0x00, 0x12, 0x34, 0x56]>
memref.global "private" @replay : memref<4xi64> = dense<[0, 0, 0, 0]>

// byte i of the device's MAC: 52:54:00:12:34:56
func.func @nic_mac(%i: i32) -> i32 attributes { llvm.linkage = #llvm.linkage<weak> } {
  %mac = memref.get_global @script_mac : memref<6xi8>
  %at = arith.index_cast %i : i32 to index
  %byte = memref.load %mac[%at] : memref<6xi8>
  %v = arith.extui %byte : i8 to i32
  return %v : i32
}

// the length of the next received frame, which is then the current one; 0 where there is none, and after the script
func.func @nic_poll() -> i32 attributes { llvm.linkage = #llvm.linkage<weak> } {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c2 = arith.constant 2 : index
  %one = arith.constant 1 : i64
  %polls = arith.constant 1725 : i64
  %state = memref.get_global @replay : memref<4xi64>
  %lengths = memref.get_global @script_lengths : memref<1725xi32>
  %made = memref.load %state[%c0] : memref<4xi64>
  %scripted = arith.cmpi ult, %made, %polls : i64
  %length = scf.if %scripted -> (i32) {
    %at = arith.index_cast %made : i64 to index
    %found = memref.load %lengths[%at] : memref<1725xi32>
    %found64 = arith.extui %found : i32 to i64
    %start = memref.load %state[%c2] : memref<4xi64>
    %end = arith.addi %start, %found64 : i64
    %next = arith.addi %made, %one : i64
    memref.store %next, %state[%c0] : memref<4xi64>
    memref.store %start, %state[%c1] : memref<4xi64>
    memref.store %end, %state[%c2] : memref<4xi64>
    scf.yield %found : i32
  } else {
    %nothing = arith.constant 0 : i32
    scf.yield %nothing : i32
  }
  return %length : i32
}

// byte i of the current received frame
func.func @nic_byte(%i: i32) -> i32 attributes { llvm.linkage = #llvm.linkage<weak> } {
  %c1 = arith.constant 1 : index
  %state = memref.get_global @replay : memref<4xi64>
  %frames = memref.get_global @script : memref<8335xi8>
  %start = memref.load %state[%c1] : memref<4xi64>
  %offset = arith.extui %i : i32 to i64
  %place = arith.addi %start, %offset : i64
  %at = arith.index_cast %place : i64 to index
  %byte = memref.load %frames[%at] : memref<8335xi8>
  %v = arith.extui %byte : i8 to i32
  return %v : i32
}

// a hexadecimal digit's character
func.func private @hex(%digit: i32) -> i32 {
  %ten = arith.constant 10 : i32
  %from_0 = arith.constant 48 : i32
  %from_a = arith.constant 87 : i32
  %small = arith.cmpi ult, %digit, %ten : i32
  %base = arith.select %small, %from_0, %from_a : i32
  %char = arith.addi %digit, %base : i32
  return %char : i32
}

// one more byte of the frame being sent: its two hexadecimal digits, after "tx " where it is the frame's first
func.func @nic_put(%byte: i32) attributes { llvm.linkage = #llvm.linkage<weak> } {
  %c3 = arith.constant 3 : index
  %none = arith.constant 0 : i64
  %one = arith.constant 1 : i64
  %four = arith.constant 4 : i32
  %low_four = arith.constant 15 : i32
  %t = arith.constant 116 : i32
  %x = arith.constant 120 : i32
  %space = arith.constant 32 : i32
  %state = memref.get_global @replay : memref<4xi64>
  %put = memref.load %state[%c3] : memref<4xi64>
  %first = arith.cmpi eq, %put, %none : i64
  scf.if %first {
    %p0 = func.call @putchar(%t) : (i32) -> i32
    %p1 = func.call @putchar(%x) : (i32) -> i32
    %p2 = func.call @putchar(%space) : (i32) -> i32
  }
  %up = arith.shrui %byte, %four : i32
  %high = arith.andi %up, %low_four : i32
  %low = arith.andi %byte, %low_four : i32
  %high_char = func.call @hex(%high) : (i32) -> i32
  %low_char = func.call @hex(%low) : (i32) -> i32
  %p3 = func.call @putchar(%high_char) : (i32) -> i32
  %p4 = func.call @putchar(%low_char) : (i32) -> i32
  %more = arith.addi %put, %one : i64
  memref.store %more, %state[%c3] : memref<4xi64>
  return
}

// send the frame put so far, and start another: the line ends
func.func @nic_commit() attributes { llvm.linkage = #llvm.linkage<weak> } {
  %c3 = arith.constant 3 : index
  %none = arith.constant 0 : i64
  %newline = arith.constant 10 : i32
  %state = memref.get_global @replay : memref<4xi64>
  %p = func.call @putchar(%newline) : (i32) -> i32
  memref.store %none, %state[%c3] : memref<4xi64>
  return
}

// the interface's MAC as one number, its first byte the highest
func.func private @interface_mac() -> i64 {
  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %c6 = arith.constant 6 : index
  %nothing = arith.constant 0 : i64
  %eight = arith.constant 8 : i64
  %mac = scf.for %k = %c0 to %c6 step %c1 iter_args(%above = %nothing) -> (i64) {
    %k32 = arith.index_cast %k : index to i32
    %byte = func.call @nic_mac(%k32) : (i32) -> i32
    %byte64 = arith.extui %byte : i32 to i64
    %up = arith.shli %above, %eight : i64
    %with = arith.ori %up, %byte64 : i64
    scf.yield %with : i64
  }
  return %mac : i64
}

// the stack: the ports, the rings and the journals; the wiring, from the device's side of each path back to where it
// starts; the turns, as many as @turns says; and the counts
func.func @main() {
  %console_port = mach.port_allocate : !console_port
  %received = mach.port_allocate : !packet_port
  %arp_port = mach.port_allocate : !packet_port
  %ip_port = mach.port_allocate : !packet_port
  %icmp_port = mach.port_allocate : !packet_port
  %udp_port = mach.port_allocate : !packet_port
  %tcp_port = mach.port_allocate : !packet_port
  %ipout_port = mach.port_allocate : !packet_port
  %pending_port = mach.port_allocate : !packet_port
  %tx_port = mach.port_allocate : !packet_port
  %reply_port = mach.port_allocate : !reply_port
  %ticks = mach.port_allocate : !tick_port
  %tcp_ticks = mach.port_allocate : !tick_port
  %frame_seen = mach.port_allocate : !count_port
  %frame_dropped = mach.port_allocate : !count_port
  %arp_seen = mach.port_allocate : !count_port
  %arp_dropped = mach.port_allocate : !count_port
  %ip_seen = mach.port_allocate : !count_port
  %ip_dropped = mach.port_allocate : !count_port
  %icmp_seen = mach.port_allocate : !count_port
  %icmp_dropped = mach.port_allocate : !count_port
  %udp_seen = mach.port_allocate : !count_port
  %udp_dropped = mach.port_allocate : !count_port
  %tcp_seen = mach.port_allocate : !count_port
  %tcp_unsound = mach.port_allocate : !count_port
  %tcp_stray = mach.port_allocate : !count_port
  %tcp_disordered = mach.port_allocate : !count_port
  %tcp_sent = mach.port_allocate : !count_port
  %tcp_resent = mach.port_allocate : !count_port
  %tcp_opened = mach.port_allocate : !count_port
  %tcp_closed = mach.port_allocate : !count_port
  %tcp_reset = mach.port_allocate : !count_port
  %ipout_seen = mach.port_allocate : !count_port
  %ipout_dropped = mach.port_allocate : !count_port
  %tx_seen = mach.port_allocate : !count_port
  %bindings = trikeshed.lane : !bindings
  %identification = trikeshed.lane : !register
  %waited = trikeshed.lane : !register
  %pings = trikeshed.lane : !pings
  %held = trikeshed.lane : !held
  %clock = trikeshed.lane : !register
  %tcp_state = trikeshed.lane : !register
  %tcp_peer = trikeshed.lane : !register
  %tcp_peer_port = trikeshed.lane : !register
  %rcv_nxt = trikeshed.lane : !register
  %snd_nxt = trikeshed.lane : !register
  %snd_una = trikeshed.lane : !register
  %mss = trikeshed.lane : !register
  %timeouts = trikeshed.lane : !register
  %tcp_waited = trikeshed.lane : !register

  // the interface, 10.0.2.15/24 with the device's MAC; and whom the ping asks, 10.0.2.2, under which identifier
  %address = arith.constant 0x0a00020f : i32
  %bits = arith.constant 24 : i32
  %gateway = arith.constant 0x0a000202 : i32
  %identifier = arith.constant 0x4e4f : i32
  %mac = func.call @interface_mac() : () -> i64

  %console = mach.make_send %console_port : !console_port -> !console
  %see_frame = mach.make_send %frame_seen : !count_port -> !count
  %drop_frame = mach.make_send %frame_dropped : !count_port -> !count
  %see_arp = mach.make_send %arp_seen : !count_port -> !count
  %drop_arp = mach.make_send %arp_dropped : !count_port -> !count
  %see_ip = mach.make_send %ip_seen : !count_port -> !count
  %drop_ip = mach.make_send %ip_dropped : !count_port -> !count
  %see_icmp = mach.make_send %icmp_seen : !count_port -> !count
  %drop_icmp = mach.make_send %icmp_dropped : !count_port -> !count
  %see_udp = mach.make_send %udp_seen : !count_port -> !count
  %drop_udp = mach.make_send %udp_dropped : !count_port -> !count
  %see_tcp = mach.make_send %tcp_seen : !count_port -> !count
  %unsound_tcp = mach.make_send %tcp_unsound : !count_port -> !count
  %stray_tcp = mach.make_send %tcp_stray : !count_port -> !count
  %disordered_tcp = mach.make_send %tcp_disordered : !count_port -> !count
  %sent_tcp = mach.make_send %tcp_sent : !count_port -> !count
  %resent_tcp = mach.make_send %tcp_resent : !count_port -> !count
  %opened_tcp = mach.make_send %tcp_opened : !count_port -> !count
  %closed_tcp = mach.make_send %tcp_closed : !count_port -> !count
  %reset_tcp = mach.make_send %tcp_reset : !count_port -> !count
  %see_ipout = mach.make_send %ipout_seen : !count_port -> !count
  %drop_ipout = mach.make_send %ipout_dropped : !count_port -> !count
  %see_tx = mach.make_send %tx_seen : !count_port -> !count
  %tx = mach.make_send %tx_port(%see_tx : !count) : !packet_port -> !transmit
  %wait = mach.make_send %pending_port : !packet_port -> !wait
  %ipout = mach.make_send %ipout_port(%tx, %wait, %waited, %bindings, %identification, %mac, %address,
      %see_ipout, %drop_ipout : !transmit, !wait, !register, !bindings, !register, i64, i32, !count, !count)
      : !packet_port -> !ipout
  %pending = mach.make_send %pending_port(%tx, %wait, %waited, %bindings, %identification, %mac, %address,
      %drop_ipout : !transmit, !wait, !register, !bindings, !register, i64, i32, !count) : !packet_port -> !pending
  %reply = mach.make_send %reply_port(%identifier, %pings, %console, %drop_icmp : i32, !pings, !console, !count)
      : !reply_port -> !reply
  %icmp = mach.make_send %icmp_port(%ipout, %reply, %see_icmp, %drop_icmp : !ipout, !reply, !count, !count)
      : !packet_port -> !icmp
  %udp = mach.make_send %udp_port(%ipout, %address, %see_udp, %drop_udp : !ipout, i32, !count, !count)
      : !packet_port -> !udp
  %tcp = mach.make_send %tcp_port(%ipout, %held, %clock, %tcp_state, %tcp_peer, %tcp_peer_port, %rcv_nxt,
      %snd_nxt, %snd_una, %mss, %timeouts, %tcp_waited, %address, %see_tcp, %unsound_tcp, %stray_tcp,
      %disordered_tcp, %sent_tcp, %opened_tcp, %closed_tcp, %reset_tcp
      : !ipout, !held, !register, !register, !register, !register, !register, !register, !register,
        !register, !register, !register, i32, !count, !count, !count, !count, !count, !count, !count, !count)
      : !packet_port -> !tcp
  %tcp_tick = mach.make_send %tcp_ticks(%ipout, %held, %clock, %tcp_state, %tcp_peer, %tcp_peer_port, %snd_nxt,
      %timeouts, %tcp_waited, %address, %sent_tcp, %resent_tcp, %reset_tcp
      : !ipout, !held, !register, !register, !register, !register, !register, !register, !register, i32,
        !count, !count, !count) : !tick_port -> !tcp_tick
  %ip = mach.make_send %ip_port(%icmp, %udp, %tcp, %address, %bits, %see_ip, %drop_ip
      : !icmp, !udp, !tcp, i32, i32, !count, !count) : !packet_port -> !ip
  %arp = mach.make_send %arp_port(%tx, %bindings, %mac, %address, %see_arp, %drop_arp
      : !transmit, !bindings, i64, i32, !count, !count) : !packet_port -> !arp
  %frame = mach.make_send %received(%arp, %ip, %mac, %see_frame, %drop_frame : !arp, !ip, i64, !count, !count)
      : !packet_port -> !frame
  %tick = mach.make_send %ticks(%ipout, %gateway, %identifier, %pings : !ipout, i32, i32, !pings)
      : !tick_port -> !tick

  %c0 = arith.constant 0 : index
  %c1 = arith.constant 1 : index
  %given = func.call @turns() : () -> i64
  %turns = arith.index_cast %given : i64 to index
  %nothing = arith.constant 0 : i32
  %longest = arith.constant 1514 : i32
  scf.for %turn = %c0 to %turns step %c1 {
    %came = func.call @await() : () -> i64
    // every frame the device has, each one the receive port's whole fire.  One longer than 1514 bytes (Ethernet's
    // header and an MTU of 1500) is no frame: so no packet here outgrows its port, and no answer the link
    %last = scf.while : () -> i32 {
      %polled = func.call @nic_poll() : () -> i32
      %some = arith.cmpi ne, %polled, %nothing : i32
      scf.condition(%some) %polled : i32
    } do {
    ^bb0(%length: i32):
      %fits = arith.cmpi ule, %length, %longest : i32
      scf.if %fits {
        %bytes = arith.index_castui %length : i32 to index
        scf.for %k = %c0 to %bytes step %c1 {
          %k32 = arith.index_cast %k : index to i32
          %byte32 = func.call @nic_byte(%k32) : (i32) -> i32
          %byte = arith.trunci %byte32 : i32 to i8
          %row = mach.msg_send %frame, %byte : !frame, i8
        }
        %went = mach.flush %frame : !frame
      } else {
        %counted = mach.msg_send %see_frame, %length : !count, i32
        %noted = mach.msg_send %drop_frame, %length : !count, i32
      }
      scf.yield
    }
    %turn32 = arith.index_cast %turn : index to i32
    %ticked = mach.msg_send %tick, %turn32 : !tick, i32
    %pinged = mach.flush %tick : !tick
    %timed = mach.msg_send %tcp_tick, %turn32 : !tcp_tick, i32
    %clocked = mach.flush %tcp_tick : !tcp_tick
    %asked = mach.flush %pending : !pending
  }

  // the counts, a service a line; the words are the console's, each from where it starts to where the next one does
  %w0 = arith.constant 0 : index
  %w1 = arith.constant 6 : index
  %w2 = arith.constant 10 : index
  %w3 = arith.constant 13 : index
  %w4 = arith.constant 18 : index
  %w5 = arith.constant 22 : index
  %w6 = arith.constant 26 : index
  %w7 = arith.constant 32 : index
  %w8 = arith.constant 35 : index
  %w9 = arith.constant 44 : index
  %w10 = arith.constant 49 : index
  %w11 = arith.constant 58 : index
  %w12 = arith.constant 72 : index
  %w13 = arith.constant 85 : index
  %w14 = arith.constant 90 : index
  %w15 = arith.constant 104 : index
  %w16 = arith.constant 111 : index
  %w17 = arith.constant 118 : index
  %w18 = arith.constant 124 : index
  %newline = arith.constant 10 : i8
  func.call @show(%console, %w0, %w1, %frame_seen) : (!console, index, index, !count_port) -> ()
  func.call @show(%console, %w8, %w9, %frame_dropped) : (!console, index, index, !count_port) -> ()
  %l0 = mach.msg_send %console, %newline : !console, i8
  func.call @show(%console, %w1, %w2, %arp_seen) : (!console, index, index, !count_port) -> ()
  func.call @show(%console, %w8, %w9, %arp_dropped) : (!console, index, index, !count_port) -> ()
  %l1 = mach.msg_send %console, %newline : !console, i8
  func.call @show(%console, %w2, %w3, %ip_seen) : (!console, index, index, !count_port) -> ()
  func.call @show(%console, %w8, %w9, %ip_dropped) : (!console, index, index, !count_port) -> ()
  %l2 = mach.msg_send %console, %newline : !console, i8
  func.call @show(%console, %w3, %w4, %icmp_seen) : (!console, index, index, !count_port) -> ()
  func.call @show(%console, %w8, %w9, %icmp_dropped) : (!console, index, index, !count_port) -> ()
  %l3 = mach.msg_send %console, %newline : !console, i8
  func.call @show(%console, %w4, %w5, %udp_seen) : (!console, index, index, !count_port) -> ()
  func.call @show(%console, %w8, %w9, %udp_dropped) : (!console, index, index, !count_port) -> ()
  %l4 = mach.msg_send %console, %newline : !console, i8
  func.call @show(%console, %w5, %w6, %tcp_seen) : (!console, index, index, !count_port) -> ()
  %l5 = mach.msg_send %console, %newline : !console, i8
  func.call @say(%console, %w5, %w6) : (!console, index, index) -> ()
  func.call @show(%console, %w10, %w11, %tcp_unsound) : (!console, index, index, !count_port) -> ()
  %l6 = mach.msg_send %console, %newline : !console, i8
  func.call @say(%console, %w5, %w6) : (!console, index, index) -> ()
  func.call @show(%console, %w11, %w12, %tcp_stray) : (!console, index, index, !count_port) -> ()
  %l7 = mach.msg_send %console, %newline : !console, i8
  func.call @say(%console, %w5, %w6) : (!console, index, index) -> ()
  func.call @show(%console, %w12, %w13, %tcp_disordered) : (!console, index, index, !count_port) -> ()
  %l8 = mach.msg_send %console, %newline : !console, i8
  func.call @say(%console, %w5, %w6) : (!console, index, index) -> ()
  func.call @show(%console, %w13, %w14, %tcp_sent) : (!console, index, index, !count_port) -> ()
  %l9 = mach.msg_send %console, %newline : !console, i8
  func.call @say(%console, %w5, %w6) : (!console, index, index) -> ()
  func.call @show(%console, %w14, %w15, %tcp_resent) : (!console, index, index, !count_port) -> ()
  %l10 = mach.msg_send %console, %newline : !console, i8
  func.call @say(%console, %w5, %w6) : (!console, index, index) -> ()
  func.call @show(%console, %w15, %w16, %tcp_opened) : (!console, index, index, !count_port) -> ()
  %l11 = mach.msg_send %console, %newline : !console, i8
  func.call @say(%console, %w5, %w6) : (!console, index, index) -> ()
  func.call @show(%console, %w16, %w17, %tcp_closed) : (!console, index, index, !count_port) -> ()
  %l12 = mach.msg_send %console, %newline : !console, i8
  func.call @say(%console, %w5, %w6) : (!console, index, index) -> ()
  func.call @show(%console, %w17, %w18, %tcp_reset) : (!console, index, index, !count_port) -> ()
  %l13 = mach.msg_send %console, %newline : !console, i8
  func.call @show(%console, %w6, %w7, %ipout_seen) : (!console, index, index, !count_port) -> ()
  func.call @show(%console, %w8, %w9, %ipout_dropped) : (!console, index, index, !count_port) -> ()
  %l14 = mach.msg_send %console, %newline : !console, i8
  func.call @show(%console, %w7, %w8, %tx_seen) : (!console, index, index, !count_port) -> ()
  %l15 = mach.msg_send %console, %newline : !console, i8
  %shown = mach.flush %console : !console
  return
}

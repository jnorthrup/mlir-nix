//===- Mach.td - A kernel's channels as IR ------------------------*- tablegen -*-===//
//
// The mach dialect is the kernel of a Tanenbaum system as IR: what passes between its tasks and nothing else.  Its nouns
// are Mach's (a port, the receive right and the send rights to it, a message) and its message is MINIX's, a row of
// fixed width.  What happens at a port is not Mach's queue.  It is TrikeShed's synapse (cursor/SynapseRing.kt): a ring
// that fires.
//
//   a port          a ring (collections/RingSeries.kt; !trikeshed.lane<ring q, ...>): room for q rows of one kind, in
//                   the frame of the function that allocated it
//   a send right    made once, from the receive right, and wired there to the port's one subscriber and to what that
//                   subscriber is handed when it runs: the right's type names the subscriber
//   a send          appends a row.  A send to a full port first FIRES it: the subscriber is called with the rows where
//                   they lie, the rows are drained, and the sender goes on.  Nothing is refused and nothing waits
//   a flush         fires a port that holds rows: what a port's allocator does once its producers have returned
//
// So the queue limit is a threshold, the room a batch has, and a port never reports that it is full.  No scheduler
// picks who runs: the wiring says it, and it is all there before anything runs.  A port is a channel, not a mailbox:
// its type says the one kind of row it carries, so a message has no msgh_id and no receiver looks at a cell to decide
// what it was asked; an answer goes out on the subscriber's own send right, in the order the questions came.
//
// A task is a function, and its port name space is its arguments: a right is an SSA value, made only by
// mach.port_allocate and mach.make_send or handed down in a call.  No op reaches a port by a number or a name, a right
// cannot be stored (no memref holds one) and none is returned (a ring is handed down, never back), so what a task can
// send to is what its caller gave it: MINIX's s_ipc_to, read off the IR.  A fire is a call, so the wiring is a tree of
// calls: a port that would fire its own subscriber from inside that subscriber's fire is refused (a synapse that feeds
// back must cross a turn, and that is not here).  The check is the verifier's and the lowering's, before anything
// runs; after the lowering a right is pointers, and one address space holds every task.
//
//   mach.port_allocate              trikeshed.lane (a ring)
//   mach.make_send                  nothing: the right is its port's ring and what it was bound, side by side
//   mach.msg_send                   trikeshed.size; where the ring is full, a call of the subscriber and trikeshed.drain
//                                   to nowhere; then trikeshed.append
//   mach.flush                      trikeshed.size; where the ring holds rows, the call and the drain
//   mach.msg_receive, mach.msgcount trikeshed.take and trikeshed.at; trikeshed.size
//   mach.seqno                      trikeshed.drained
//
// A send right with no subscriber only appends, and a full port then lets its oldest row go: a journal, and the way a
// path that feeds back crosses a turn (its port is fired later, by its allocator, through a wired right).
//
// Not here: send-once rights, port sets, rights carried in a message, out-of-line memory.
//
//===----------------------------------------------------------------------===//

#ifndef MACH_TD
#define MACH_TD

include "mlir/IR/OpBase.td"
include "mlir/IR/AttrTypeBase.td"
include "mlir/IR/SymbolInterfaces.td"
include "mlir/Interfaces/SideEffectInterfaces.td"

def Mach_Dialect : Dialect {
  let name = "mach";
  let cppNamespace = "::mlir::mach";
  let summary = "Ports, rights and messages, where a full port fires its subscriber";
  let description = [{
    `!mach.receive<q, [T...]>` is the receive right of a port with room for q messages, each a row of the cells T...;
    `!mach.send<q, [T...], @f>` is a send right to such a port, wired to its subscriber @f.  Every op carries its law in
    its description, and mach-to-trikeshed lowers each one to the trikeshed ops that already keep it.
  }];
  let useDefaultTypePrinterParser = 1;
}

def Mach_ReceiveType : TypeDef<Mach_Dialect, "Receive"> {
  let mnemonic = "receive";
  let summary = "MACH_PORT_RIGHT_RECEIVE: the port itself, as its allocator and its subscriber hold it";
  let parameters = (ins "unsigned":$qlimit, ArrayRefParameter<"::mlir::Type">:$body);
  let assemblyFormat = "`<` $qlimit `,` `[` $body `]` `>`";
  let description = [{
    `qlimit` is the port's room, a power of two (mach_port_limits_t's mpl_qlimit, here the ring's rows); `body` the
    cells of a message, integers or floats, at least one.
    The port lives in the frame of the function that allocated it and dies when that function returns.
  }];
}

def Mach_SendType : TypeDef<Mach_Dialect, "Send"> {
  let mnemonic = "send";
  let summary = "MACH_PORT_RIGHT_SEND: a right to send to a port, wired to the port's subscriber or to none";
  let parameters = (ins "unsigned":$qlimit, ArrayRefParameter<"::mlir::Type">:$body,
                        OptionalParameter<"::mlir::FlatSymbolRefAttr">:$subscriber);
  let assemblyFormat = "`<` $qlimit `,` `[` $body `]` (`,` $subscriber^)? `>`";
  let description = [{
    The subscriber is a function of this module that takes the port's receive right and then what it was bound
    (mach.make_send), and returns nothing.  Who holds the right can make that function run, on these rows, with those
    rights, and can do nothing else to it.

    A right with no subscriber, `!mach.send<q, [T...]>`, only appends: it fires nothing, and a send through it to a
    full port displaces the oldest message, as a ring's append does.  That is a journal (the newest q rows of what
    passed, and mach.seqno for how many went by), and it is how a path that feeds back crosses a turn: the holder
    sends, and the port's allocator fires the port later, through a wired right of its own.
  }];
}

class Mach_Op<string mnemonic, list<Trait> traits = []> : Op<Mach_Dialect, mnemonic, traits>;

def Mach_PortAllocateOp : Mach_Op<"port_allocate"> {
  let summary = "a new port, by its receive right";
  let results = (outs Mach_ReceiveType:$name);
  let assemblyFormat = "attr-dict `:` type($name)";
  let hasVerifier = 1;
  let description = [{
    mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &name).  It stands in the entry block of its function, as
    trikeshed.lane does: the port is that function's until it returns.  Law: msgcount(port_allocate) = 0.
  }];
}

def Mach_MakeSendOp : Mach_Op<"make_send", [Pure, DeclareOpInterfaceMethods<SymbolUserOpInterface>]> {
  let summary = "a send right made from the receive right, wired to the subscriber and what it is handed";
  let arguments = (ins Mach_ReceiveType:$name, Variadic<AnyType>:$bound);
  let results = (outs Mach_SendType:$right);
  let assemblyFormat = "$name (`(` $bound^ `:` type($bound) `)`)? attr-dict `:` type($name) `->` type($right)";
  let hasVerifier = 1;
  let description = [{
    MACH_MSG_TYPE_MAKE_SEND: only the holder of the receive right makes send rights, so a task that was handed neither
    has no way to the port.  This is also where the port is wired: the right's type names the subscriber, and `bound`
    is what that subscriber takes after the port, each a right or a lane this function holds or a plain value.  The
    wiring is made once and is the same wherever the right is handed.
    Laws: a message sent through the right is a message of the port it was made from; when the port fires, the
    subscriber is called with that port and with `bound`, as they were here.
  }];
}

def Mach_MsgSendOp : Mach_Op<"msg_send"> {
  let summary = "queue one message, after firing the port if it is full";
  let arguments = (ins Mach_SendType:$remote, Variadic<AnyType>:$body);
  let results = (outs Index:$row);
  let assemblyFormat = "$remote `,` $body attr-dict `:` type($remote) `,` type($body)";
  let hasVerifier = 1;
  let description = [{
    mach_msg(MACH_SEND_MSG): `remote` is msgh_remote_port.  Admission is the send itself, and it always admits.
    Laws: where msgcount < qlimit the message becomes row msgcount and `row` is that index.  Where msgcount = qlimit
    the port fires first (the subscriber runs over the qlimit rows and they are drained), then the message is row 0.
    A message admitted is handed to the subscriber exactly once, in the order it was sent.
    Through a right with no subscriber nothing fires: where msgcount = qlimit the oldest message is displaced, the new
    one is the last, and `row` is qlimit - 1.
  }];
}

def Mach_FlushOp : Mach_Op<"flush"> {
  let summary = "fire a port that holds messages; how many went";
  let arguments = (ins Mach_SendType:$remote);
  let results = (outs Index:$went);
  let assemblyFormat = "$remote attr-dict `:` type($remote)";
  let hasVerifier = 1;
  let description = [{
    SynapseRing.kt's flush at the end of a turn: what a port's allocator does when the port's producers have returned,
    for the ports in the order a message passes through them.  Laws: where msgcount = 0 nothing runs and `went` is 0;
    else the subscriber runs over the msgcount rows, they are drained, and `went` is that count; msgcount is 0 after.
  }];
}

def Mach_MsgReceiveOp : Mach_Op<"msg_receive"> {
  let summary = "a message the port holds, read where it lies";
  let arguments = (ins Mach_ReceiveType:$name, Index:$at);
  let results = (outs Variadic<AnyType>:$body);
  let assemblyFormat = "$name `[` $at `]` attr-dict `:` type($name) `->` type($body)";
  let hasVerifier = 1;
  let description = [{
    mach_msg(MACH_RCV_MSG), as a subscriber does it: the port it is handed holds the rows of this fire, and it reads
    them by index, the oldest first.  Law: msg_receive(p, k), for k < msgcount(p), is the cells of the k-th message
    sent since the port last fired.
  }];
}

def Mach_MsgCountOp : Mach_Op<"msgcount"> {
  let summary = "the messages a port holds";
  let arguments = (ins Mach_ReceiveType:$name);
  let results = (outs Index:$count);
  let assemblyFormat = "$name attr-dict `:` type($name)";
  let description = [{
    mach_port_status_t's mps_msgcount: the messages sent since the port last fired.  Law: 0 <= msgcount <= qlimit.
  }];
}

def Mach_SeqnoOp : Mach_Op<"seqno"> {
  let summary = "the messages a port has let go";
  let arguments = (ins Mach_ReceiveType:$name);
  let results = (outs Index:$gone);
  let assemblyFormat = "$name attr-dict `:` type($name)";
  let description = [{
    mach_port_status_t's mps_seqno: every message the port handed to its subscriber and every one a send through an
    unwired right displaced.  Laws: it never decreases; seqno + msgcount is the messages ever sent to the port.
  }];
}

#endif // MACH_TD

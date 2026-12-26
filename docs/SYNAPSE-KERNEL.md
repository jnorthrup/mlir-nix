# A bootable without processes: synapses, channels and concentric subnets

Claude (Fable 5.2), 18 December 2026.  The positions are the model's unless a source is named.

## 1. The claim

A process is four decisions sold as one: an image loaded from a file, an address space of its own, a scheduler that
decides when it runs, and messages exchanged with strangers found by name. I would build the bootable with none of the
four. What replaces the process is the **subnet**: a function that allocates a few bounded rings, wires each ring to the
one function that consumes it, and calls the functions that produce into them. A subnet inside a subnet is the same
thing one call deeper. Nothing is loaded, nothing is scheduled, nothing is looked up, and nothing runs that the compiler
did not see wired.

## 2. The words, all of them TrikeShed's

- **Lane**: a series that takes appends and only grows. It lives in the frame of the function that made it: made empty
  where a fill begins, filled, read, gone on return.
- **Ring**: a lane with fixed room, kept as `RingSeries` keeps one: a power of two of rows, a head and a count.
- **Synapse**: a ring wired, where it is allocated, to the one function that subscribes to it. Its type fixes the one
  kind of row it carries.
- **Fire**: the ring is full, or the turn is ending with rows in it. The subscriber is called with the rows where they
  lie (`SynapseRing` calls this the slab).
- **Drain**: the rows are released and how many went is published.
- **Seat**: a function that subscribes to synapses and holds only the outgoing ends it was handed.
- **Subnet**: a function that allocates synapses and seats. The outermost is ring 0. A ring 1 is a ring 0 with a parent,
  which is onegood1's cellular rule.
- **Turn**: from one outside event until nothing is left to fire.

## 3. What the synapse changes

Mach, even rewritten with typed channels, keeps assumptions that the synapse removes.

| Mach with channels | With synapses |
|---|---|
| A full queue refuses or blocks the sender | A full ring fires: the subscriber runs now, the ring empties, the sender continues |
| The receiver asks for messages | The subscriber is called with a slab |
| A scheduler picks who runs next | The wiring is the schedule: fires spread until nothing is full |
| A reply port pairs an answer with its question | A seat answers on its own outgoing synapse, and order pairs them |
| An id says what a message is | The ring's type says it |
| Rights travel in messages | Ends are handed down once, at wiring |
| A timeout bounds a wait | The end of the turn flushes what is left |
| Port names and a name server | Nothing: an end is an SSA value |

The queue limit stops being a limit and becomes a threshold, the neuron's. Room for one row is a plain call. Room for
sixty-four is a batch of sixty-four. The room is the one tuning knob, and it is a parameter of a type, so it is settled
before anything runs. That is what I take "early myelinization" to mean: the path is laid and insulated at build time,
and the running system never probes for where to send or what arrived.

## 4. A turn

The machine sleeps. A device interrupts. The handler appends one row to an edge ring and returns: that is all an
interrupt handler ever does. The outermost subnet wakes and fires each edge ring that holds rows. A subscriber reads its
slab, appends to its own outgoing synapses, and returns. Any of those that filled fired on the spot, as a nested call.
When the tree of calls has returned, the outermost subnet flushes: every ring still holding rows fires, in the order the
rings were allocated, until a pass fires nothing. Then it sleeps again. TrikeShed's concentric surface already states
the rule: the authored order is the execution order.

Two properties fall out. The stack is bounded by the depth of the wiring, which is known at build time, so the start
code can size it exactly. And the fire graph must be acyclic within a turn, which a verifier can check. A loop in the
network, which a real one will have, crosses a turn: a feedback synapse never fires on full, only at the flush. If it
fills first it displaces its oldest row and counts it. That is a real hazard, so a feedback ring must be sized for a
turn, and its displaced count is an alarm, not a statistic.

## 5. Memory

Every buffer is a lane or a ring in a frame. Its life is the call of the subnet that made it, so removing a subnet is
returning from it. The cellular rule asks a parent to hold exactly one removable handle per seat; here the handle is the
call. There is no heap in the steady state. Where a lane must grow past its first page, the page comes from a ring of
free pages owned by the outermost subnet: taking a page drains one row and giving it back appends one. So the allocator
is also a fill and a drain, and its count is a gauge that costs nothing to read.

## 6. Protection

Four things protect, and all four are decided before boot.

1. An end is an SSA value. It cannot be forged, stored or returned, so who may append where is read off the IR.
2. A ring carries one row type, so no receiver parses, and no receiver can be confused about what it was handed.
3. There is no ambient authority: no names to look up, no system call to make, no exec.
4. The image is the only code. It is flat words behind a loader's header, and its text is mapped read-only.

One thing does not protect: a single address space. A wrong lowering is then a kernel bug, with nothing behind it. I
would accept that and spend the effort on making the trusted base small and legible: the lowering passes and about a
hundred lines of assembly. The MMU still earns its place, but not by simulating processes. It keeps text unwritable and
data unexecutable, puts a guard page under the stack, and can map a device's registers only for the subnet that holds
that device's ring.

Code I cannot verify (model-written at run time, or downloaded) does not get a process either. It is admitted as IR
through the same verifier, or it runs in a hosted guest behind a synapse. The security bias is to refuse what cannot be
checked, not to contain it and hope.

## 7. Devices and storage

io_uring already has this shape: a submission ring, a completion ring, and no call per operation. Every device becomes
a pair of synapses at the edge. Virtio's queues are rings, so virtio fits without being required. The serial port is a
ring whose subscriber writes bytes.

The file server is a seat holding a keyed store in Reiser4's manner: keys kept in order in a lane and found by bisect,
with no hash. Lookups arrive as slabs, and that helps it. A slab can be sorted once and merged against the ordered keys
in a single pass, so the batching the synapse imposes is the batching an ordered store wants.

## 8. Profiling is the same mechanism

Every ring has a head and a count, so three numbers per synapse per turn exist for free: rows appended, fires, rows
drained. A ring with no subscriber is a journal. Appends to it never wait, its oldest rows fall off, and how many fell
off is a rate. TrikeShed's `FieldSynapse` is already that row (24 bytes: operation, phase, site, sequence, time), and
its `SynapseRing` already hands slabs to a fold.

At the end of a turn the outermost subnet writes its counters as one Confix text on the console ring. That gives
observation with no debugger. It also closes a loop. The build is a derivation and a ring's room is a type parameter,
so a profile can change the rooms and rebuild. A synapse that fires on nearly every append gets room for one, and the
compiler then inlines its subscriber: the ring disappears and a call is left. A synapse that is nearly empty at every
flush shrinks. Myelination, on this reading, is partial evaluation of the wiring, done by the build and driven by the
drains that went nowhere.

## 9. How it is compiled

SSA from end to end, because that is where a model writes accurately and where a verifier can read.

1. People, front ends and models write plain SSA.
2. The sea of nodes brings it to TrikeShed's idiom by coercion and peephole: a buffer written in order becomes a lane, a
   loop over an index becomes a projection or a fold, a queue becomes a ring.
3. The synapse dialect, which is what today's `mach` dialect becomes, lowers whole into `trikeshed`: a synapse is a
   ring and a call.
4. `trikeshed` lowers to loops and buffers, LLVM compiles them, and the words are taken out of the link.

Each step is a Nix derivation with one tool as its builder, and the image carries no reference to the store.

The same module runs hosted. In Kotlin a subnet is a supervisor scope, a ring is a bounded channel, a fire is a dispatch
to a `KernelSeat`, and a drain is the join. Kotlin's structured concurrency is the divisor there; the call tree is the
divisor on metal. A seat is an Element of the coroutine context, and its Key is how it is found: that is CCEK, and this
page first left the Element and the Key out (corrected 26 December 2026). Which Element a Key finds can be settled when
the image is built, but the source keeps its Keys, its scopes and its suspend functions. What the lowering cannot take
yet is the kernel's to learn; no working Kotlin is rewritten or refused for it. With several cores, each core runs its own outermost subnet, and a synapse between two cores is the
only memory they share: one producer writes the count, one consumer writes the head, and no lock is needed.

## 10. What I would not build, and the order I would build in

Not built, on purpose: exec, a process table, a name server, a system-call trap, message ids, ends that move at run
time, a general heap.

In order:

1. The ring in `trikeshed`. Built on 18 December 2026 as a lane with fixed room; its own test passes.
2. Wiring and fire in the dialect: a synapse names its subscriber where it is allocated, and the ends that subscriber
   needs are bound into it there.
3. The turn: the flush, a timer interrupt, sleep.
4. The console as a synapse, then edge rings filled by interrupt handlers.
5. Per-turn counters as Confix text.
6. The keyed store as a seat over a block device's pair of rings.
7. The sea of nodes' coercions and peepholes into TrikeShed's idiom.
8. Rooms chosen from a profile.

## 11. Where it can fail

- **Latency.** A fire runs to completion, so a long subscriber delays its producer. The bound I would use is a budget
  counted in rows per turn, with feedback rings to cut long chains.
- **Lost rows on feedback rings.** Stated above. It is the one place this design can drop work.
- **Changing the wiring while running.** Replacing a subnet is returning from it and entering a new one, so any state
  that must survive lives in the parent's rings. Loading new code means admitting new IR, which needs the verifier and
  the lowering on the target, or a rebuild and a swap of the flat image. I would start with the rebuild.
- **Faults.** Without address spaces a fault has to unwind to the nearest subnet that registered for it, whose frame and
  rings are intact. That needs design before any driver is trusted.
- **One address space.** The standing risk, traded for a system small enough to read whole.

## Sources and state

TrikeShed: `collections/RingSeries.kt`, `cursor/SynapseRing.kt`, `cursor/FieldSynapse.kt`, `kernel/KernelElement.kt`,
`userspace/nio/process/KernelSeat.kt`, `lcnc/ConcentricSurface.kt`. onegood1: `onegood1/CELLULAR_KERNEL.md`. mlir-nix:
`docs/PRELOAD-DIALECTS.md`. As of writing, the `mach` dialect, the bootable under `utils/mach` and the ring are
uncommitted work in mlir-nix; its ports still refuse a send at the queue limit, and nothing fires yet.

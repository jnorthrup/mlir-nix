# Lifecycle beyond the frame

A design for mlnix's memory, from the merged tree (master `26b53ec`, the D3M of 2026-12-03 that
merged every Perceus and son experiment branch). It says what the probes proved, what their shape
stopped short of, and what to build next, with each lever's expected payoff taken from a measurement
already in the record and never added to another's.

## The landscape, measured

Peak RSS 1,054 MB on nixos-toplevel and 1,002 MB on nixpkgs-73 (Mac, demand). Nix 2.35.4 peaks
592-636 / 593-609 MB with its collector as shipped. The arena of an ordinary run, by use:

| use | toplevel MB | nixpkgs-73 MB |
|---|---:|---:|
| value cells (10.49M / 7.91M of 24 B) | 240 | 181 |
| frames | 120 | 89 |
| attribute rows | 92 | 79 |
| `//` flat merges | 165 | 311 |
| lists | 15 | 14 |
| strings | 12 | 17 |
| unnamed (slab tails, alignment) | 49 | 32 |
| outside the arena | ~361 | ~278 |

Three facts order everything else:

- The bytes are held, not garbage: with its collector off Nix still peaks 286 / 275 MB below
  mlnix. Collecting buys Nix 118-176 MB as shipped, ~260-300 MB tight.
- The arena never frees. The process exits right after evaluation and the teardown is skipped on
  purpose (`runEvalCommand`), so only peak matters, and only reuse before the peak pays.
- What holds a frame is not escape in the classic sense but thunks over it
  (`77de09c:docs/FRAME-BYTES.md`): every ceiling past "every thunk forced" needs eager cells or
  counts the simulation did not price.

## What the probes proved, and where the shape stopped

`docs/SEA-OF-NODES.md` records the current shape. On the merged tree today (MLNIX_STATS, nixpkgs-73,
demand):

    returns                    2,841,083   (89.3 MB of frames)
    dead by the run              965,799   34.0%, 22.9 MB
    dead by son                  345,009   12.1%,  8.2 MB
    son wrong                          0
    kept by son although dead by the run, by why:
      the body makes a closure                      58,004
      a value forced on some path that returns only 22,236
      a value passed to a callee son does not see  517,062
      a value passed on unforced                    23,488
    pinned at exit                             1,192,153
    simulated frame reuse                      994,955 frames, 24,301 KB (26.56% of frame bytes)

The probes were deliberately one lever at a time and measurement-only:

- `son.release` names what a frame may keep, but frees nothing; the native evaluator counts and the
  Graal arm checks. The frame pool was simulated, not built; the recycler that once existed was
  removed (-2 to -3% peak, +1 to +4% time).
- The Perceus row experiment donated an exact-fit `//` only when provenance proved a fresh result
  (2.841 / 12.125 MiB requested, <1.1% peak); the overlay census measured 47.4 / 106.4 MiB flat
  merges that a bounded layer would cover, but only as allocation counts.
- Value-level refcounting was ruled out by measurement: cyclic heap, shared `//` left sides, no
  spare word in the 24-byte cell (+42-84 MB for counts), no free path.

So the shape stopped at: no actual free, no interprocedural facts, no dynamic ownership, no
structural sharing of `//`, and minting at lambda grain.

## The design

Four levers, each with its own track, its measured target and its gate. They overlap in what they
reclaim, so their projections are rows, never a sum.

### L1. Layered `//` with a linearity-driven flatten

The largest byte pool on nixpkgs-73 (311 MB of flat merges) and the one where the premise was
wrong. mlnix dropped its layered bindings at `b58d02c` "as Nix does" (+55 / +122 MB peak for
-2.5% / -7% time), but Nix 2.35.4 has layers now (NixOS/nix#13987: a header over the base for a
right side of <= 16 attrs, bounded depth, k-way merge on iteration; sets.bytes -37%, heap -30%,
CPU +0.8% not significant).

- `Bindings` gains a layer form: base, small right side, count, depth. Lookup walks the layers
  newest first; iteration is the k-way merge. Beyond a depth bound, flatten.
- Flatten when the base is provably linear instead: a `//` whose left operand has exactly one
  use can be rewritten as one n-way merge, from use-def counts, with no runtime count. That is
  the sound piece named in `references/lifecycle-prior-art.md`.
- The exact-fit donation and this compose: a linear base is flattened, a shared base is layered.
- Target: the census's 106.4 MiB on nixpkgs-73 (47.4 on toplevel) in merges with base >= 128,
  rhs <= 16, base >= 16*rhs; Nix's own outcome suggests most of the 311 MB can go.
- Gate: A/B wall and peak on both hosts; the attrset and update tests; outputs identical.

### L2. The frame ledger

The lifecycle core: son's facts become interprocedural and path-aware, and the arena gets a real
free path for frames.

- **Interprocedural summaries.** The callee gap is 517,062 frames, all decided by `nix.apply`. A
  `son.body` gains a summary: which operands it forces on every returning path (today's
  `arg_forced` is the one-argument case), which it escapes, which it pins. `son-summaries`
  computes them bottom-up over the call graph to a fixpoint; a recursive group starts at top and
  descends. A first-class callee is top. The summary is kept on the body and read at the call
  edge.
- **The ledger, not a bit.** Each frame carries two counters, always on: thunks over it not yet
  forced, and closures over it (today a pin bit). At exit, a frame with both zero is donated; a
  later unref donates the last one. The static certificate and the counts must agree:
  `son wrong` stays 0 as a runtime invariant, not a probe.
- **The pool.** A per-slot-count free list of frame blocks in the arena, exact fit, no
  coalescing and no page return (the process is about to exit). The Prefaulter is untouched: a
  reused block is already resident, which is why 97-98.5% of simulated reuses landing within
  32 KiB matters - a recycled frame is hot.
- Target: the simulated 26.56% of frame bytes on nixpkgs-73 (24.3 MB; toplevel's ceiling is
  32.2%, 70.7 MB at the "every thunk forced" row), with the exit path paying one two-word check.
  The late-forced remainder is 0.96%: the design should not spend time chasing it.
- Gate: son wrong 0 over the corpus; peak and wall A/B; the release check
  (`truffle-release-check.py`) still 0 kept outside `son.release`.

### L3. Flat closures

Pinned at exit: 1,192,153 frames. A thunk that is self-contained - its operands copied into it, not read through its frame - removes the pin. That is the flat-closure row: 46.5% of frame bytes on toplevel (167.8 MB) and 53.0% on nixpkgs-drvs (181.3 MB), the design's largest frame ceiling.

- The closure record holds its captured cells, promoted in place where the capture is the only
  use (the dialect's promotion already proves that per frame).
- This is closure conversion, not reference counting: the count changes because the edge does.
- Gate: the FRAMEBYTES simulation row against the built one; peak and wall A/B.

### L4. Op-grain minting

Today a lambda body is minted whole on its first call, and 89-90% of even the demand schedule's ops
are never evaluated. The schedule's grain is lambda, and that is what caps the demand schedule's
win (wall breaks even at 88-89% of lambdas called; real workloads call 15-18%).

- Demand propagates inside a body: a forced use demands its op's operands under the strictness
  rules (the must-force discipline and each primop's `nix.strict`), and ops never demanded are
  never indexed.
- Effectful ops keep their order: the evaluator already knows which ops can fail, trace or touch
  the store; those are scheduled eagerly in program order.
- Target: the 43-52% of ops already removed at lambda grain moves down; lowering 899 -> 77 ms and the 77 ms plan cost shrink again; the crossover moves well past 89%, making MLNIX_DEFER the default.
- Gate: the lang suite both schedules, the A/B shape table (the 100%-called row must stop regressing), outputs identical.

## The order

L2 first: it is the lifecycle foundation, and its summaries are what L4's strictness and L3's capture decisions read. L1 is its own track (attrset structure, no frames) and is the biggest single memory item, so it can run in parallel. L3 needs L2's pin counts to be real. L4 last: it changes what is minted, so it should be built on a stable analysis.

## What is deliberately not proposed

- Refcounted values or a tracing collector over the arena: ruled out by the measurements above
  (cyclic heap, shared left sides, no spare word, no free path). Nix's collector buys it
  118-176 MB; mlnix's held bytes are the larger part of the gap.
- Cyclic Perceus (drop on force) without L3: a frame is shared by every thunk of its call, so the
  win is exactly the "every thunk over it forced" row, which L2 already takes.
- Chasing late-forced frames: 0.96% of frame bytes.
- Shrinking the 24-byte value cell to Nix's 16: a different design (tagged representation), not a
  lifecycle one; the 240 / 181 MB it holds is noted here so the lifecycle targets are read against
  the right total.

## Gates for every stage

- Outputs identical (result hashes on both real workloads).
- Peak RSS and wall time A/B, alternating rounds, on Mac and Kali; a change that trades time for
  memory is opt-in until the trade is measured in favour.
- The language suite exact 488/488 in both schedules, MLIR tests, primops, difftest, and the son
  release check; `son wrong` 0.
- C++ ratchet: a new arena path must not add C++ where an MLIR form is due.

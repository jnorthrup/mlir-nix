# TrikeShed's lib and the confix scan, in Nix

The nix-lang half of the comparison the Confix dialect exists for: the same
kernel algebra and the same JSON scan written in Nix's own idiom, so the cost of
the compiled MLIR path and the cost of Nix evaluation can be measured on the same
work.

- `trikeshed.nix` - PRELOAD.md's algebra in Nix: `Join` as an attrset, `Series` as
  a size and an index oracle (lazy, as Nix is), the lazy projection, and the typed
  literals. Nix identifiers are ASCII, so the algebra's `α` is the quoted attribute
  `"α"`.
- `scan.nix` - the confix parser over it, following `Syntax.scan0` for JSON: a
  fold over the text's characters with the quote state, the escape flag and the
  opener stack; a container's row is added when it closes, with its opener's tag
  and depth, and what stays open closes at the last position. The index exposes
  the `Spans`, `Tags` and `Depths` facets and `children` is `DirectChildren`.
- `check.nix` - hand-computed cases: nested spans, an unclosed opener, a stray
  closer, an escaped quote hiding a bracket, the tree's parent links, and two
  summary numbers.
- `bench.nix` - one text (or a corpus directory) in, rows/maxDepth/checksum/bytes
  out, nothing dropped as unused.

## Running

```sh
nix-instantiate --eval --strict --json test/confix/nix/check.nix
time nix-instantiate --eval --strict --json test/confix/nix/bench.nix --argstr textFile PATH
```

## Measured

On this Mac (mlnix 2.35.4, aarch64-darwin), the same work on both sides:

- outer-nix (this module, evaluated by mlnix): 80 KB of JSON in 0.03 s, 800 KB in
  0.18 s - about 4.8 MB/s once mlnix's ~15 ms startup is subtracted.
- inner-mlir (`confix::scan` compiled through MLIR, printed by
  `scripts/confix-corpus.py` over `test/confix`): 8964 bytes in 0.000128 s,
  70 MB/s (the real Nix lexer beside it is 21.5 MB/s).

So the MLIR-compiled scan is about 15x the Nix evaluation of it. The texts differ
(JSON for the Nix side, the .nix hazard corpus for the MLIR side): MB/s is the
comparable unit, not a row count.

## Not done, and why

Scalars are not indexed (containers only). CBOR needs a byte's numeric value and
Nix has no ord/char primitive (this mlnix registers none) - only text is
readable. YAML is a whole indentation parser on the Kotlin side
(`borg.trikeshed.parse.yaml.YamlParser`), not a byte scan. Key names are not
resolved (`KeyToChild`).

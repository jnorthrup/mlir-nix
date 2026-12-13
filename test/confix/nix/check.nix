# The scan's own check, hand-computed: run with
#   nix-instantiate --eval --strict --json test/confix/nix/check.nix
let
  lib = import ./trikeshed.nix;
  scan = import ./scan.nix { inherit lib; };
  ok = cond: what: if cond then null else throw "check failed: ${what}";
  rowsOf = text: scan.scan text;
  # a row as [open close tag depth], for a literal expectation
  flat = text: map (r: [ r.open r.close r.tag r.depth ]) (rowsOf text);

  # {"a":[1]}  positions: 0 {, 5 [, 7 ], 8 }  - rows are in close order
  nested = flat ''{"a":[1]}'';
  # an opener left open closes at the text's last position
  unclosed = flat ''[ 1 2'';
  # a stray closer closes nothing: no row
  stray = flat ''1 ] 2'';
  # an escaped quote never closes the string, so the [ inside it opens nothing
  escaped = flat ''"a\"[b" ]'';
  # a row's children: the rows it encloses, no other row nearest to them
  nestedKids = scan.children ''{"a":[1]}'';
in
[
  (ok (nested == [ [ 5 7 "ARRAY" 1 ] [ 0 8 "OBJECT" 0 ] ]) "nested spans ${builtins.toJSON nested}")
  (ok (unclosed == [ [ 0 4 "ARRAY" 0 ] ]) "unclosed ${builtins.toJSON unclosed}")
  (ok (stray == [ ]) "stray ${builtins.toJSON stray}")
  (ok (escaped == [ ]) "escaped ${builtins.toJSON escaped}")
  (ok (map (r: r.open) (nestedKids (-1)) == [ 0 ]) "the root under the whole text")
  (ok (map (r: r.open) (nestedKids 0) == [ 5 ]) "the array under the root")
  (ok (nestedKids 5 == [ ]) "the array encloses no container")
  (ok ((scan.summary ''{"a":[1]}'').checksum == 170) "checksum")
  (ok ((scan.summary ''{"a":[1]}'').maxDepth == 1) "maxDepth")
  "ok"
]

# Step 3 of 3: lambdas -> MLIR.  Step 2's enum (Nix lambdas) written as a module of the inline `hienum` dialect (hienum-opt.cpp),
# with FileCheck lines whose answers are the lambdas' own.
#
#   mlnix eval --impure --raw --expr 'import test/hienum/lambdas2mlir.nix { enum = ./sumo-enum.nix; }' > sumo.mlir
#   hienum-opt sumo.mlir --hienum-evaluate --canonicalize | FileCheck sumo.mlir
#
# The module holds the whole enum (`hienum.enum`, one `hienum.value` per enumerator: its ordinal and its parents by name; no
# ascendant is written) and one function per query.  hienum-opt computes the closure again, in C++, from the parents alone, and
# folds every query to a constant; each function's CHECK lines are the constant the Nix lambdas gave.  So the two
# implementations, Nix's precomputed tables and the dialect's own, are compared over:
#   - the whole enum: its size, its parent and ascendant links, its roots, the most ascendants any enumerator has;
#   - every `stride`-th enumerator i (ordinals 0, stride, 2*stride, ...): BHE's queries against its first parent, against an
#     ascendant from the middle of its ascendants, against its neighbour i+1 and against a scattered partner (i*7919+13 mod size),
#     and its numbers of parents, children, ascendants and descendants;
#   - the named pairs in `pairs` that the enum has.
{ enum, stride ? 97, pairs ? [ [ "Human" "Animal" ] [ "Animal" "Human" ] [ "Human" "Entity" ] [ "Human" "Canine" ]
    [ "BacterialAgent" "Human" ] [ "Socrates" "Primate" ] [ "Fido" "Dog" ] ] }:
let
  inherit (builtins) concatLists concatMap concatStringsSep elemAt filter foldl' genList hasAttr length map replaceStrings toString;
  e = if builtins.isAttrs enum then enum else import enum;
  E = e.enumerators;
  all = genList (i: i) e.size;
  sum = f: foldl' (a: i: a + f i) 0 all;
  mod = a: b: a - b * (a / b);

  sym = s: "@\"" + replaceStrings [ "\\" "\"" ] [ "\\\\" "\\\"" ] s + "\"";
  ref = i: "@${e.name}::${sym (e.nameOf i)}";
  bool = b: if b then "true" else "false";
  opt = x: if x == null then "-1" else toString x;

  # a query: its op, its operands (ordinals), its result type and the answer the lambdas give
  pred = op: f: a: b: { inherit op; args = [ a b ]; type = "i1"; want = bool (f a b); };
  first = op: f: a: b: { inherit op; args = [ a b ]; type = "i64"; want = "${opt (f a b)} : i64"; };
  count = op: f: a: { inherit op; args = [ a ]; type = "index"; want = "${toString (f a)} : index"; };
  whole = op: v: { inherit op; args = [ ]; type = "index"; want = "${toString v} : index"; };

  pairQueries = a: b: [
    (pred "is_child_of" e.isChildOf a b)
    (pred "is_parent_of" e.isParentOf b a)
    (pred "is_descendant_of" e.isDescendantOf a b)
    (pred "is_strict_descendant_of" e.isStrictDescendantOf a b)
    (pred "is_ascendant_of" e.isAscendantOf b a)
    (pred "is_strict_ascendant_of" e.isStrictAscendantOf b a)
    (pred "have_common_ascendant" e.haveCommonAscendant a b)
    (pred "have_strict_common_ascendant" e.haveStrictCommonAscendant a b)
    (first "first_common_ascendant_of" e.firstCommonAscendantOf a b)
    (first "first_strict_common_ascendant_of" e.firstStrictCommonAscendantOf a b)
  ];
  sampled = i:
    let ps = e.parentsOf i; as = e.ascendantsOf i; in
    [ (count "num_parents" (x: length (e.parentsOf x)) i) (count "num_children" (x: length (e.childrenOf x)) i)
      (count "num_ascendants" (x: length (e.ascendantsOf x)) i) (count "num_descendants" (x: length (e.descendantsOf x)) i) ]
    ++ (if ps == [ ] then [ ] else pairQueries i (elemAt ps 0))
    ++ (if as == [ ] then [ ] else pairQueries i (elemAt as (length as / 2)))
    ++ (if i + 1 < e.size then pairQueries i (i + 1) else [ ])
    ++ pairQueries i (mod (i * 7919 + 13) e.size);

  named = concatMap (p: pairQueries E.${elemAt p 0} E.${elemAt p 1})
    (filter (p: hasAttr (elemAt p 0) E && hasAttr (elemAt p 1) E) pairs);

  queries = [
    (whole "size" e.size)
    (whole "parent_links" (sum (i: length (e.parentsOf i))))
    (whole "ascendant_links" (sum (i: length (e.ascendantsOf i))))
    (whole "roots" (length (filter (i: !(e.hasParent i)) all)))
    (whole "max_ascendants" (foldl' (m: i: let n = length (e.ascendantsOf i); in if n > m then n else m) 0 all))
  ] ++ named ++ concatMap sampled (filter (i: mod i stride == 0) all);

  func = k: qy:
    let
      operands = genList (n: "%a${toString n}") (length qy.args);
      loads = genList (n: "  %a${toString n} = hienum.ordinal ${ref (elemAt qy.args n)} : index") (length qy.args);
      call = "  %r = hienum.${qy.op} @${e.name}" + (if operands == [ ] then "" else " " + concatStringsSep ", " operands)
        + " : ${qy.type}";
    in concatStringsSep "\n" ([ "func.func @q${toString k}() -> ${qy.type} {" ] ++ loads ++ [ call "  return %r : ${qy.type}" "}"
      "// CHECK-LABEL: func.func @q${toString k}()" "// CHECK-NEXT: arith.constant ${qy.want}" "// CHECK-NEXT: return" ]);

  value = i: "  hienum.value ${sym (e.nameOf i)} = ${toString i}"
    + (let ps = e.parentsOf i; in if ps == [ ] then "" else " parents [${concatStringsSep ", " (map (p: sym (e.nameOf p)) ps)}]");
in
''
  // Generated by test/hienum/lambdas2mlir.nix (step 3 of 3: lambdas -> MLIR) from the hierarchical enum ${e.name}:
  // ${toString e.size} enumerators, ${toString (length queries)} queries.  Do not edit.
  hienum.enum @${e.name} {
  ${concatStringsSep "\n" (map value all)}
  }
  ${concatStringsSep "\n" (genList (k: func k (elemAt queries k)) (length queries))}
''

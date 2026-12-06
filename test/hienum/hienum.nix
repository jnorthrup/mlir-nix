# A hierarchical enum as Nix lambdas: Boost.HierarchicalEnum (github.com/0xCopy/Boost.HierarchicalEnum) in the Nix language.
#
# BHE puts a tree-like relation on the enumerators of a C++ enum and answers "is A a descendant of B?" or "what is the nearest
# common ascendant of A and B?", with every answer precomputed so that a query is a switch and a constant.  Here an enumerator
# is its ordinal (an integer), the relation is each enumerator's list of parents (BHE's RoadMap: a DAG, "parents instead of
# father", which SUMO needs), and the precomputed part is each enumerator's strict ascendants, which step 2 writes out as data.
#
#   import ./hienum.nix { name = "MovingState"; names = [ "Still" "Laying" ... ]; parents = [ [ ] [ 0 ] ... ]; }
#
# names: the enumerators, by ordinal.  parents: by ordinal, each enumerator's parents' ordinals.  Parents come before their
# children (every parent's ordinal is lower), which makes the relation a DAG by construction and the ordinals a topological
# order; it is checked.  ascendants (optional): by ordinal, each enumerator's strict ascendants, ascending; computed when absent.
#
# The functions are BHE's (Reference.md), camelCased, with enumerators as arguments and results:
#   isChildOf a b        a is listed among b's children (b is one of a's parents)
#   childrenOf a         the bs that are children of a, ascending
#   isStrictDescendantOf a b, isDescendantOf a b (a == b or strict), isAscendantOf, isStrictAscendantOf
#   isParentOf a b, hasParent a, parentsOf a, fatherOf a (its one parent; throws unless it has exactly one, as BHE's father_of)
#   commonAscendantsOf a b, strictCommonAscendantsOf a b (ascending), haveCommonAscendant, haveStrictCommonAscendant
#   firstCommonAscendantOf a b, firstStrictCommonAscendantOf a b: the nearest, or null when there is none.  In a tree it is BHE's
#     (the common ascendant every other one is an ascendant of); in a DAG there can be several nearest ones, and the one with the
#     highest ordinal is taken: no common ascendant descends from it, since descendants have higher ordinals.
{ name, names, parents, ascendants ? null }:
let
  inherit (builtins) all attrValues concatMap elem elemAt filter genList groupBy head length listToAttrs map sort toString;

  size = length names;
  ascending = sort (a: b: a < b);
  uniq = xs: ascending (attrValues (listToAttrs (map (x: { name = toString x; value = x; }) xs)));

  topological = all (i: all (p: p < i) (elemAt parents i)) (genList (i: i) size);

  asc = if ascendants != null then ascendants
    else genList (i: uniq (concatMap (p: [ p ] ++ elemAt asc p) (elemAt parents i))) size;
  ascSet = genList (i: listToAttrs (map (a: { name = toString a; value = true; }) (elemAt asc i))) size;

  # the inverse relations, grouped by the parent (ascendant), in ascending child (descendant) order
  invert = rel: groupBy (x: toString x.up) (concatMap (i: map (up: { inherit up; down = i; }) (elemAt rel i)) (genList (i: i) size));
  kids = invert parents;
  descs = invert asc;
  downOf = g: a: map (x: x.down) (g.${toString a} or [ ]);

  lastOr = d: xs: if xs == [ ] then d else elemAt xs (length xs - 1);
in
assert length parents == size || throw "hienum.nix ${name}: ${toString size} names but ${toString (length parents)} parent lists";
assert topological || throw "hienum.nix ${name}: a parent's ordinal is not lower than its child's (not a topological order)";
rec {
  inherit name names size;
  enumerators = listToAttrs (genList (i: { name = elemAt names i; value = i; }) size);
  nameOf = a: elemAt names a;
  tables = { inherit parents; ascendants = asc; };

  parentsOf = a: elemAt parents a;
  hasParent = a: parentsOf a != [ ];
  fatherOf = a: let ps = parentsOf a; in
    if length ps == 1 then head ps else throw "hienum.nix ${name}: ${nameOf a} has ${toString (length ps)} parents, not one";
  childrenOf = downOf kids;
  ascendantsOf = a: elemAt asc a;
  descendantsOf = downOf descs;

  isChildOf = a: b: elem b (parentsOf a);
  isParentOf = a: b: isChildOf b a;
  isStrictDescendantOf = a: b: (elemAt ascSet a) ? ${toString b};
  isDescendantOf = a: b: a == b || isStrictDescendantOf a b;
  isAscendantOf = a: b: isDescendantOf b a;
  isStrictAscendantOf = a: b: isStrictDescendantOf b a;

  strictCommonAscendantsOf = a: b: filter (isStrictDescendantOf b) (ascendantsOf a);
  commonAscendantsOf = a: b: filter (isDescendantOf b) (ascending ([ a ] ++ ascendantsOf a));
  haveCommonAscendant = a: b: commonAscendantsOf a b != [ ];
  haveStrictCommonAscendant = a: b: strictCommonAscendantsOf a b != [ ];
  firstCommonAscendantOf = a: b: lastOr null (commonAscendantsOf a b);
  firstStrictCommonAscendantOf = a: b: lastOr null (strictCommonAscendantsOf a b);
}

# Benchmark: the pinned upstream SUMO selection in memory: parse with kif.nix, then build sumo.nix's ontology,
# forced: every class's ancestors, every thing's classes, every relation's domains.
{ root ? /home/jim/work/sumo-nix, n ? null }:
let
  inherit (builtins) elemAt length foldl' genList attrNames attrValues concatMap;
  kif = import (root + "/kif.nix");
  all = (import (root + "/pins.nix")).corpusPaths;
  files = if n == null then all else genList (elemAt all) n;
  forms = concatMap (f: kif.parse (builtins.readFile f)) files;
  o = import (root + "/sumo.nix") { inherit forms; };
  sum = foldl' (a: b: a + b) 0;
in {
  files = length files;
  forms = length forms;
  classes = length (attrNames o.classes);
  withParent = length (attrNames o.parents);
  ancestorLinks = sum (map length (attrValues o.ancestors));
  things = length (attrNames o.classOf);
  relations = length (attrNames o.domains);
  humanAncestors = length (o.ancestors.Human or [ ]);
}

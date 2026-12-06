# The Nix-language half of the unit test: BHE's queries asserted on what the three generation steps wrote.  run.sh writes the
# files (taxonomy.nix, enum.nix: steps 1 and 2) for test/kif/taxonomy-a.kif and, when given, for all of SUMO, and passes their
# directories here, so what is checked is the generated source itself.
#
#   mlnix eval --json --impure --expr 'import test/hienum/unit.nix { fixture = /out/fixture; sumo = /out/sumo; }'
#
# (The steps could be chained inside one evaluation with builtins.toFile, but mlnix cannot import a path builtins.toFile made:
# `import (builtins.toFile "x.nix" "1 + 1")` is 2 in Nix and "path ... is not valid" in mlnix.)
#
# The value is { passed = N; failed = [ ]; ... } when every case holds; a failed case throws with its name, got and expected.
# The SUMO cases' answers were taken from SUMO's KIF by a separate reading (a Python script over the same 78 files, not in this
# repository), so they check the Nix steps against something other than themselves.
{ fixture ? null, sumo ? null }:
let
  inherit (builtins) filter length map;

  # a directory run.sh wrote: step 1's taxonomy.nix and step 2's enum.nix
  generated = dir: { taxonomy = import (dir + "/taxonomy.nix"); value = import (dir + "/enum.nix"); };

  # Boost.HierarchicalEnum's README example, MovingState, written by hand against the lambdas
  moving = import ./hienum.nix {
    name = "MovingState";
    names = [ "Still" "Laying" "Siting" "Moving" "Walking" "Running" "Swimming" ];
    parents = [ [ ] [ 0 ] [ 0 ] [ ] [ 3 ] [ 4 ] [ 3 ] ];
  };
  M = moving.enumerators;

  # test/kif/taxonomy-a.kif through the three steps
  fx = (generated fixture).value;
  F = fx.enumerators;
  fnames = map fx.nameOf;

  cases = [
    # README: bhe::is_descendant_of( Running, Still ) // false, and so on
    { name = "readme is_descendant_of(Running, Still)"; got = moving.isDescendantOf M.Running M.Still; want = false; }
    { name = "readme is_ascendant_of(Moving, Swimming)"; got = moving.isAscendantOf M.Moving M.Swimming; want = true; }
    { name = "readme first_common_ascendant_of(Running, Moving)"; got = moving.nameOf (moving.firstCommonAscendantOf M.Running M.Moving); want = "Moving"; }
    { name = "readme is_child_of<Running_c, Walking_c>"; got = moving.isChildOf M.Running M.Walking; want = true; }
    { name = "readme is_ascendant_of<Running_c, Moving_c>"; got = moving.isAscendantOf M.Running M.Moving; want = false; }
    { name = "readme children_of<Moving_c>"; got = map moving.nameOf (moving.childrenOf M.Moving); want = [ "Walking" "Swimming" ]; }
    { name = "readme father_of(Running)"; got = moving.nameOf (moving.fatherOf M.Running); want = "Walking"; }
    { name = "readme has_father(Still)"; got = moving.hasParent M.Still; want = false; }
    { name = "readme no common ascendant of Laying and Running"; got = moving.firstCommonAscendantOf M.Laying M.Running; want = null; }

  ] ++ (if fixture == null then [ ] else [
    # taxonomy-a.kif: ten subclass facts and three instance facts count; (UnionFn ...), the three-argument subclass, the string
    # and the facts inside the rule do not
    { name = "fixture enumerators"; got = fnames (builtins.genList (i: i) fx.size);
      want = [ "Agent" "Dog" "Philosopher" "Fido" "Organism" "SentientAgent" "Animal" "CognitiveAgent" "Vertebrate" "Mammal"
               "Primate" "Hominid" "Human" "Socrates" ]; }
    { name = "fixture Human's ascendants"; got = fnames (fx.ascendantsOf F.Human);
      want = [ "Agent" "Organism" "SentientAgent" "Animal" "CognitiveAgent" "Vertebrate" "Mammal" "Primate" "Hominid" ]; }
    { name = "fixture Socrates' parents"; got = fnames (fx.parentsOf F.Socrates); want = [ "Philosopher" "Human" ]; }
    { name = "fixture Agent's descendants"; got = length (fx.descendantsOf F.Agent); want = 10; }
    { name = "fixture Socrates is an Agent"; got = fx.isDescendantOf F.Socrates F.Agent; want = true; }
    { name = "fixture Fido is not an Agent"; got = fx.isDescendantOf F.Fido F.Agent; want = false; }
    { name = "fixture first common ascendant of Human and Organism"; got = fx.nameOf (fx.firstCommonAscendantOf F.Human F.Organism); want = "Organism"; }
    { name = "fixture first strict common ascendant of Animal and CognitiveAgent"; got = fx.nameOf (fx.firstStrictCommonAscendantOf F.Animal F.CognitiveAgent); want = "Agent"; }
    { name = "fixture Socrates and Fido share nothing"; got = fx.haveCommonAscendant F.Socrates F.Fido; want = false; }
  ]) ++ (if sumo == null then [ ] else
    let
      g = generated sumo;
      s = g.value;
      S = s.enumerators;
      sum = f: builtins.foldl' (a: i: a + f i) 0 (builtins.genList (i: i) s.size);
      inherit (g) taxonomy;
    in [
      { name = "sumo files"; got = length taxonomy.files; want = 78; }
      { name = "sumo forms"; got = taxonomy.forms; want = 249597; }
      { name = "sumo facts"; got = length taxonomy.facts; want = 53638; }
      { name = "sumo enumerators"; got = s.size; want = 50158; }
      { name = "sumo parent links"; got = sum (i: length (s.parentsOf i)); want = 53155; }
      { name = "sumo ascendant links"; got = sum (i: length (s.ascendantsOf i)); want = 480145; }
      { name = "sumo roots"; got = map s.nameOf (filter (i: !(s.hasParent i)) (builtins.genList (i: i) s.size)); want = [ "BacterialAgent" "Entity" ]; }
      { name = "sumo Human's ascendants"; got = builtins.sort (a: b: a < b) (map s.nameOf (s.ascendantsOf S.Human));
        want = [ "Animal" "AutonomousAgent" "CognitiveAgent" "CorpuscularObject" "Entity" "Hominid" "Mammal" "Object" "OrganicObject"
                 "OrganicThing" "Organism" "Physical" "Primate" "SelfConnectedObject" "SentientAgent" "Vertebrate" "WarmBloodedVertebrate" ]; }
      { name = "sumo a Human is an Animal"; got = s.isDescendantOf S.Human S.Animal; want = true; }
      { name = "sumo an Animal is not a Human"; got = s.isDescendantOf S.Animal S.Human; want = false; }
      { name = "sumo first common ascendant of Human and Canine"; got = s.nameOf (s.firstCommonAscendantOf S.Human S.Canine); want = "Mammal"; }
      { name = "sumo BacterialAgent and Human share nothing"; got = s.firstCommonAscendantOf S.BacterialAgent S.Human; want = null; }
      { name = "sumo everything else descends from Entity"; got = length (s.descendantsOf S.Entity); want = 50146; }
    ]);

  failed = filter (c: c.got != c.want) cases;
in
if failed != [ ] then
  throw ("hienum unit.nix: ${toString (length failed)} of ${toString (length cases)} failed:\n"
    + builtins.concatStringsSep "\n" (map (c: "  ${c.name}: got ${builtins.toJSON c.got}, want ${builtins.toJSON c.want}") failed))
else { passed = length cases; failed = [ ]; fixture = fixture != null; sumo = sumo != null; }

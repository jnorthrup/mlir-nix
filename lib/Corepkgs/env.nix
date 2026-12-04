# nix-env's derivations of an expression, Nix 2.35.4's (libexpr/get-drvs.cc's getDerivations, nix-env.cc's
# loadDerivations): the value auto-called with the --arg/--argstr arguments, followed along each attribute path ("" the
# value itself), then walked: a derivation is an element; a set's attributes are taken in name order (those that are
# attribute path components: [A-Za-z_][A-Za-z0-9-_+]*), a derivation among them an element, a set among them entered
# only when its recurseForDerivations is true; a list's elements are each an element or walked.  One derivation met
# under two names is kept once per walk, as Nix keeps one per attribute set (here: elements of one name and one
# derivation path).  Each element is { attrPath; name; pname; version; system; outputName; outputs = { NAME = PATH or
# null; }; path } (the paths when `want.paths`) and, as `want` asks, drvPath, meta (its valid entries, Nix's
# checkMeta; others null), description, and for a user environment (want.manifest) the outputs it installs and its
# valid meta: what nix-env uses, and nothing it does not (Nix forces no more).  Embedded as <nix/env.nix>; cli.nix's
# nix-env evaluates it in a child, whose auto-call passes the --arg and --argstr values.
{ root, autoArgs ? { }, attrPaths ? [ "" ], want ? { } }:
let
  inherit (builtins) attrNames concatLists concatMap elemAt foldl' functionArgs genList head intersectAttrs isAttrs
    isFunction isList length listToAttrs match split tail throw;
  # Nix's autoCallFunction: a function with formals called with the arguments it names (the rest from its defaults)
  autoCall = f: if isFunction f && functionArgs f != { } then f (intersectAttrs (functionArgs f) autoArgs) else f;
  isDrv = v: isAttrs v && (v.type or null) == "derivation";
  # Nix's findAlongAttrPath: each component a set's attribute or a list's index, a function auto-called on the way
  along = v: cs: done:
    if cs == [ ] then v
    else let v' = autoCall v; c = head cs; path = builtins.concatStringsSep "." (done ++ [ c ]); in
      if match "[0-9]+" c != null && isList v' then
        (let i = builtins.fromJSON c; in if i >= length v' then throw "list index ${c} in selection path '${path}' is out of range" else along (elemAt v' i) (tail cs) (done ++ [ c ]))
      else if !(isAttrs v') then throw "the expression selected by the selection path '${builtins.concatStringsSep "." done}' should be a set but is ${builtins.typeOf v'}"
      else if !(v' ? ${c}) then throw "attribute '${c}' in selection path '${path}' not found"
      else along v'.${c} (tail cs) (done ++ [ c ]);
  addToPath = p: s: if p == "" then s else "${p}.${s}";
  walk = p: v0:
    let v = autoCall v0; in
    if isDrv v then [ { inherit p v; } ]
    else if isAttrs v then concatLists (map (n:
      let x = v.${n}; p2 = addToPath p n; in
      if match "[A-Za-z_][A-Za-z0-9_+-]*" n == null then [ ]
      else if isDrv x then [ { p = p2; v = x; } ]
      else if isAttrs x && (x.recurseForDerivations or false) == true then walk p2 x
      else [ ]) (attrNames v))
    else if isList v then concatLists (genList (k: let x = elemAt v k; p2 = addToPath p (toString k); in
      if isDrv x then [ { p = p2; v = x; } ] else walk p2 x) (length v))
    else throw "expression does not evaluate to a derivation (or a set or list of those)";
  # an alias (`y = x`) once: among elements of one name, those of one derivation path (forced for those alone)
  unique = found:
    let counts = foldl' (acc: f: acc // { ${f.v.name} = (acc.${f.v.name} or 0) + 1; }) { } found;
        keyOf = f: if counts.${f.v.name} > 1 && f.v ? drvPath then (let t = builtins.tryEval f.v.drvPath; in if t.success then builtins.unsafeDiscardStringContext t.value else f.p) else f.p; in
    (foldl' (acc: f: let k = keyOf f; in if acc.seen ? ${k} then acc else { seen = acc.seen // { ${k} = true; }; out = acc.out ++ [ f ]; })
      { seen = { }; out = [ ]; } found).out;
  walkFrom = ap: unique (walk ap (along root (if ap == "" then [ ] else builtins.filter builtins.isString (split "\\." ap)) [ ]));
  # Nix's checkMeta: strings, numbers, booleans, and lists and sets of those (a set with an outPath is not)
  validMeta = v: if isList v then builtins.all validMeta v else if isAttrs v then !(v ? outPath) && builtins.all validMeta (builtins.attrValues v)
    else builtins.isString v || builtins.isInt v || builtins.isFloat v || builtins.isBool v;
  element = f:
    let v = f.v; n = builtins.parseDrvName v.name; meta = if isAttrs (v.meta or null) then v.meta else { }; paths = want.paths or false || want.manifest or false;
        outPathOf = o: if v ? ${o} then v.${o}.outPath else v.outPath; # (no `outputs`: Nix's one output, `out`, at outPath)
        # Nix's queryOutputs(true, true): the output asked for (outputSpecified), else meta.outputsToInstall's, else all
        install = if (v.outputSpecified or false) == true then [ (v.outputName or "out") ]
          else if isList (meta.outputsToInstall or null) && validMeta meta.outputsToInstall then meta.outputsToInstall
          else if v ? outputs then v.outputs else [ "out" ]; in
    { attrPath = f.p; inherit (v) name; pname = n.name; inherit (n) version; system = v.system or ""; outputName = v.outputName or "";
      path = if paths then v.outPath else null; # (not `outPath`: toJSON would print a set with one as that path)
      outputs = listToAttrs (map (o: { name = o; value = if paths then outPathOf o else null; }) (if v ? outputs then v.outputs else [ "out" ])); }
    // (if want.drvPath or false || want.manifest or false then { drvPath = v.drvPath or null; } else { })
    // (if want.meta or false then { meta = builtins.mapAttrs (k: x: if validMeta x then x else null) meta; } else { })
    // (if want.description or false then { description = let d = meta.description or ""; in if builtins.isString d then d else ""; } else { })
    # for a user environment's manifest: the outputs it installs with their paths, and the valid meta entries alone
    // (if want.manifest or false then { install = listToAttrs (map (o: { name = o; value = outPathOf o; }) install);
      metaValid = builtins.removeAttrs meta (builtins.filter (k: !(validMeta meta.${k})) (attrNames meta)); } else { });
in
map element (concatMap walkFrom attrPaths)

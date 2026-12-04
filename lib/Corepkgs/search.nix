# nix search's walk, Nix 2.35.4's (src/nix/search.cc's visit): from each root, every attribute visited in name order,
# depth-first; a derivation is a result candidate; a set is entered at the top (the root, packages.SYSTEM,
# legacyPackages.SYSTEM), at a root given with an attribute path, and below legacyPackages where recurseForDerivations
# is true.  Under legacyPackages an attribute that fails to evaluate (a throw) is skipped, as Nix skips its EvalError.
# Each root is { path = [ names ]; value; }.  The answer: every visited path (Nix's "evaluating '...'" lines, in its
# order) and the derivations met, each { path; pname; version; description } (the description on one line).
# Embedded as <nix/search.nix>.
{ roots }:
let
  inherit (builtins) attrNames concatLists concatStringsSep head isAttrs length tryEval;
  isDrv = v: isAttrs v && (v.type or null) == "derivation";
  visit = path: v: initial:
    let
      legacy = path != [ ] && head path == "legacyPackages";
      top = path == [ ] || (length path <= 2 && (head path == "legacyPackages" || head path == "packages"));
      node =
        if isDrv v then
          let n = builtins.parseDrvName v.name; d = v.meta.description or ""; in
          { visited = [ ]; drvs = [ { path = concatStringsSep "." path; pname = n.name; inherit (n) version;
              description = builtins.replaceStrings [ "\n" ] [ " " ] d; } ]; }
        else if top || initial || (legacy && length path > 2 && isAttrs v && (v.recurseForDerivations or false) == true) then
          let kids = map (n: visit (path ++ [ n ]) v.${n} false) (attrNames v); in
          { visited = concatLists (map (k: k.visited) kids); drvs = concatLists (map (k: k.drvs) kids); }
        else { visited = [ ]; drvs = [ ]; };
      # a failure under legacyPackages leaves only the line of the attribute that failed
      safe = if legacy then (let t = tryEval (builtins.deepSeq (map (d: d.path + d.pname + d.version + d.description) node.drvs) node); in if t.success then t.value else { visited = [ ]; drvs = [ ]; }) else node;
    in
    { visited = [ (concatStringsSep "." path) ] ++ safe.visited; inherit (safe) drvs; };
  all = map (r: visit r.path r.value true) roots;
in
{ visited = concatLists (map (a: a.visited) all); drvs = concatLists (map (a: a.drvs) all); }

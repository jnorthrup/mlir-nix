# The installable of `nix build REF#ATTR`, `nix profile add REF#ATTR`, ...: a flake reference and an attribute path
# to a derivation, resolved the way the nix command resolves them.  Embedded as <nix/installable.nix>.
#
#   (import <nix/installable.nix>) { ref = "github:owner/repo"; attr = "pkg"; }
#
# With no attribute the flake's default package is taken (packages.<system>.default, then defaultPackage.<system>);
# with one, packages.<system>.ATTR, then legacyPackages.<system>.ATTR, then ATTR as written.
{ ref, attr ? null, system ? builtins.currentSystem, withPath ? false, apps ? false, dev ? false }:
let
  flake = builtins.getFlake ref;

  # "a.b.\"c.d\"" as [ "a" "b" "c.d" ]
  components = s:
    let
      chars = builtins.genList (i: builtins.substring i 1 s) (builtins.stringLength s);
      go = acc: cur: quoted: cs:
        if cs == [ ] then acc ++ [ cur ]
        else
          let c = builtins.head cs; rest = builtins.tail cs; in
          if c == "\"" then go acc cur (!quoted) rest
          else if c == "." && !quoted then go (acc ++ [ cur ]) "" quoted rest
          else go acc (cur + c) quoted rest;
    in
    go [ ] "" false chars;

  has = set: path:
    if path == [ ] then true
    else builtins.isAttrs set && set ? ${builtins.head path} && has set.${builtins.head path} (builtins.tail path);
  get = set: path: if path == [ ] then set else get set.${builtins.head path} (builtins.tail path);

  # nix run looks for an app first (Nix's CmdRun::getDefaultFlakeAttrPaths and its prefixes), nix develop for a dev shell
  candidates =
    if attr == null || attr == "" then
      (if apps then [ [ "apps" system "default" ] [ "defaultApp" system ] ] else [ ])
      ++ (if dev then [ [ "devShells" system "default" ] [ "devShell" system ] ] else [ ]) ++ [ [ "packages" system "default" ] [ "defaultPackage" system ] ]
    else
      let p = components attr; in (if apps then [ ([ "apps" system ] ++ p) ] else [ ]) ++ (if dev then [ ([ "devShells" system ] ++ p) ] else [ ])
        ++ [ ([ "packages" system ] ++ p) ([ "legacyPackages" system ] ++ p) p ];

  found = builtins.filter (p: has flake p) candidates;
  # Nix's words: the reference as it resolved it (a path as path:...), each candidate quoted, the last after "or"
  quoted = map (p: "'${builtins.concatStringsSep "." p}'") candidates;
  n = builtins.length quoted;
  listed = if n == 1 then builtins.head quoted
    else "${builtins.concatStringsSep ", " (builtins.genList (builtins.elemAt quoted) (n - 1))} or ${builtins.elemAt quoted (n - 1)}";
in
if found == [ ] then
  throw "flake '${if builtins.substring 0 1 ref == "/" then "path:${ref}" else ref}' does not provide attribute ${listed}"
else if withPath then { attrPath = builtins.concatStringsSep "." (builtins.head found); value = get flake (builtins.head found); }
else
  get flake (builtins.head found)

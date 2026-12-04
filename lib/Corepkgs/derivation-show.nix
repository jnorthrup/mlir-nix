# `nix derivation show` as Nix 2.35.4 prints it: its derivation JSON, version 4.  Embedded as <nix/derivation-show.nix>;
# lib/Corepkgs/cli.nix evaluates it through `mlnix eval --raw` with the command's store options, so that the store it
# reads is the command's.
#
#   (import <nix/derivation-show.nix>) { args = [ "/nix/store/...drv" ".#pkg" ]; recursive = false; storeArgs = [ ]; cwd = "/x"; }
#
# Each argument is Nix's installable: a store path (a derivation itself, an output by its deriver) or a flake
# reference (its derivation).  The record is mlnix's own (builtins.storeDerivation: the derivation's fields keyed by
# its path), reshaped: paths by their base names, inputs as { drvs; srcs; }, a fixed output's hash in SRI with its
# method, structured attributes as JSON beside the environment.  The text is builtins.toJSON's: keys sorted, compact,
# as Nix's nlohmann writes it.
{ args, recursive ? false, storeArgs ? [ ], cwd ? "/" }:
let
  inherit (builtins) attrNames convertHash elemAt filter fromJSON genericClosure head listToAttrs mapAttrs match
    procRun procSelf removeAttrs split storeDerivation storeDir stringLength substring toJSON;
  storeValid = p: builtins.storeInfo p != null;

  base = p: substring (stringLength storeDir + 1) (stringLength p) p;
  inStore = p: substring 0 (stringLength storeDir + 1) p == "${storeDir}/";
  storePathOf = p: "${storeDir}/${head (split "/" (base p))}"; # a path below a store path: that store path
  record = p: (fromJSON (storeDerivation p)).${p};

  # an argument's derivation, as Nix's installable resolves it
  drvOf = a:
    if inStore a then
      let p = storePathOf a; in
      if !(storeValid p) then throw "path '${p}' is not a valid store path"
      else if match ".*\\.drv" p != null then p
      else
        let d = head (filter (l: l != "" && !builtins.isList l) (split "\n" (procRun { prog = procSelf null; args = [ "store" ] ++ storeArgs ++ [ "-q" "--deriver" p ]; }).stdout ++ [ "" ]));
        in if d == "unknown-deriver" || d == "" then throw "'${p}' does not have a known deriver" else d
    else
      let m = match "([^#]*)#?(.*)" a; ref = if head m == "" then "." else head m; in
      builtins.unsafeDiscardStringContext ((import <nix/installable.nix>) ({ ref = if match "[a-zA-Z][a-zA-Z0-9+.-]*:.*|[a-zA-Z][a-zA-Z0-9_-]*(/.*)?" ref != null then ref else "${cwd}/${ref}"; } // (if elemAt m 1 == "" then { } else { attr = elemAt m 1; }))).drvPath;

  roots = map drvOf args;
  drvs = if !recursive then roots
    else map (x: x.key) (genericClosure { startSet = map (key: { inherit key; }) roots; operator = x: map (key: { inherit key; }) (attrNames (record x.key).inputDrvs); });

  # an output: input-addressed by its path; fixed by its hash (SRI) and method; floating by its algorithm; deferred: none
  output = o:
    let m = match "(r:|text:)?(.*)" (o.hashAlgo or ""); method = { "r:" = "nar"; "text:" = "text"; }.${toString (head m)} or "flat"; algo = elemAt m 1; in
    if (o.hash or "") != "" then { hash = convertHash { hash = o.hash; hashAlgo = algo; toHashFormat = "sri"; }; inherit method; }
    else if (o.path or "") != "" then { path = base o.path; }
    else if algo != "" then { hashAlgo = algo; inherit method; }
    else { };

  show = p:
    let d = record p; in {
      name = base p;
      value = {
        inherit (d) args builder name system;
        env = removeAttrs d.env [ "__json" ];
        inputs = { drvs = listToAttrs (map (k: { name = base k; value = d.inputDrvs.${k}; }) (attrNames d.inputDrvs)); srcs = map base d.inputSrcs; };
        outputs = mapAttrs (n: output) d.outputs;
        version = 4;
      } // (if d.env ? __json then { structuredAttrs = fromJSON d.env.__json; } else { });
    };
in
# the arguments' derivations forced first, each by seq, which adds no frame: an argument's error is then raised with
# frames of this file alone (not shown), not inside the reshaping's builtins, whose argument frames have no position
builtins.seq (builtins.foldl' (acc: d: builtins.seq d acc) null roots) (toJSON { derivations = listToAttrs (map show drvs); version = 4; } + "\n")

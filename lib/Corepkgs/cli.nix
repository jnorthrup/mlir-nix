# The `nix` command, as Nix: mlnix invoked as `nix` evaluates this on its argument vector and prints the string it
# answers.  Installables are lib/Corepkgs/installable.nix (flakes: lib/Corepkgs/flake.nix); building and
# evaluating are mlnix's own commands, reached with procExec / procRun; a profile version is a store path of links
# with a manifest.json, as Nix's.  Embedded as <nix/cli.nix>.
#
#   nix build|eval|run|shell REF#ATTR    nix profile add|list|remove|upgrade|history|... REF#ATTR    nix derivation|store ...
{ args, cwd ? /. }:
let
  inherit (builtins)
    attrNames attrValues concatMap concatStringsSep deepSeq elem elemAt filter foldl' fromJSON genList getEnv
    hasAttr head isNull length map mapAttrs match pathExists readDir readFile removeAttrs replaceStrings seq split
    substring tail toJSON toString;
  inherit (builtins) fsLstat fsMkdir fsRename fsSymlink fsWrite procExec procRun procSelf storeReal;

  self = procSelf null;
  seqAll = xs: foldl' (acc: x: seq acc (seq x null)) null xs;
  hasPrefix = p: s: substring 0 (builtins.stringLength p) s == p;
  hasSuffix = x: s: let n = builtins.stringLength s - builtins.stringLength x; in n >= 0 && substring n (builtins.stringLength x) s == x;
  mapAttrsToList = f: set: map (n: f n set.${n}) (attrNames set);
  quote = s: replaceStrings [ "\${" ] [ "\\\${" ] (toJSON s); # a Nix string literal: JSON, with ${ not left to interpolate

  # -- the argument vector ----------------------------------------------------------------------------------------
  # Nix's options by arity; any may come before the command (`nix --extra-experimental-features 'nix-command flakes'
  # eval ...`).  Experimental features are all on in mlnix, so their options are taken and ignored.
  ignored = [ "--refresh" "--no-write-lock-file" "--accept-flake-config" "--quiet" "-L" "--print-build-logs"
    "--no-warn-dirty" "--offline" "-v" "--verbose" "--debug" "--no-check-sigs" "--substitute-on-destination" ];
  ignored1 = [ "--extra-experimental-features" "--experimental-features" "--log-format" "-j" "--max-jobs" "--cores" ];
  kept0 = [ "--raw" "--json" "--strict" "--show-trace" "--print-out-paths" "--dry-run" ];
  kept1 = [ "-o" "--out-link" "-I" "--store" "--store-dir" "--system" "--apply" ];
  kept2 = [ "--arg" "--argstr" "--option" ];
  envFlags = cmd: elem cmd [ "run" "shell" "develop" ]; # Nix's MixEnvironment: -i, -k NAME, -u NAME, -s NAME VALUE
  arity = cmd: a: if elem a (kept1 ++ ignored1 ++ [ "--expr" "--profile" "-f" "--file" "--priority" "--regex" "--to" "--from" "--older-than" ])
    || envFlags cmd && elem a [ "-k" "--keep-env-var" "--keep" "-u" "--unset-env-var" "--unset" ]
    || cmd == "search" && elem a [ "-e" "--exclude" ] || cmd == "develop" && a == "--phase" then 1
    else if elem a kept2 || envFlags cmd && elem a [ "-s" "--set-env-var" ] then 2 else 0;
  # Nix's usage error: its words, then "Try 'nix --help'", status 1 (mlnix's __usage prints them)
  usageError = msg: procExec { prog = self; args = [ "__usage" msg ]; };

  parse = cmd: acc: xs:
    if xs == [ ] then acc
    else
      let a = head xs; r = tail xs; n = arity cmd a; in
      if acc.dashes then parse cmd (acc // { after = acc.after ++ [ a ]; }) r
      else if a == "--" then parse cmd (acc // { dashes = true; }) r
      else if elem cmd [ "shell" "develop" ] && (a == "-c" || a == "--command") then (if r == [ ] then usageError "--command requires at least one argument" else acc // { command = r; })
      else if n > length r then usageError "flag '${a}' requires ${toString n} argument(s), but only ${toString (length r)} were given"
      else if a == "--no-substitute" then parse cmd (acc // { noSubstitute = true; kept = acc.kept ++ [ a ]; }) r
      else if a == "--no-link" then parse cmd (acc // { kept = acc.kept ++ [ "--no-out-link" ]; }) r
      else if a == "--impure" then parse cmd (acc // { impure = true; }) r
      else if a == "-r" || a == "--recursive" then parse cmd (acc // { recursive = true; }) r
      else if elem a ignored then parse cmd acc r
      else if elem a ignored1 then parse cmd acc (tail r)
      else if elem a kept0 then parse cmd (acc // { kept = acc.kept ++ [ a ]; }) r
      else if elem a kept1 then parse cmd (acc // { kept = acc.kept ++ [ a (head r) ]; }) (tail r)
      else if elem a kept2 then parse cmd (acc // { kept = acc.kept ++ [ a (head r) (elemAt r 1) ]; }) (tail (tail r))
      else if a == "--expr" then parse cmd (acc // { expr = head r; }) (tail r)
      else if a == "-f" || a == "--file" then parse cmd (acc // { file = head r; }) (tail r)
      else if elem a [ "--profile" "--priority" "--to" "--from" "--older-than" ] then parse cmd (acc // { ${if a == "--older-than" then "olderThan" else substring 2 9 a} = head r; }) (tail r)
      else if a == "--regex" || cmd == "search" && elem a [ "-e" "--exclude" ] then parse cmd (acc // { regex = acc.regex ++ [ (head r) ]; }) (tail r)
      else if a == "--all" then parse cmd (acc // { all = true; }) r
      else if cmd == "develop" && a == "--phase" then parse cmd (acc // { phase = head r; }) (tail r)
      else if cmd == "develop" && elem a [ "--unpack" "--configure" "--build" "--check" "--install" "--installcheck" ] then
        parse cmd (acc // { phase = if a == "--installcheck" then "installCheck" else substring 2 20 a; }) r
      else if a == "--no-recursive" then parse cmd (acc // { noRecursive = true; }) r
      else if envFlags cmd && elem a [ "-i" "--ignore-env" "--ignore-environment" ] then parse cmd (acc // { ignoreEnv = true; }) r
      else if envFlags cmd && elem a [ "-k" "--keep-env-var" "--keep" ] then parse cmd (acc // { keep = acc.keep ++ [ (head r) ]; }) (tail r)
      else if envFlags cmd && elem a [ "-u" "--unset-env-var" "--unset" ] then
        (if acc.set ? ${head r} then usageError "Cannot unset environment variable '${head r}' that is set with '--set-env-var'"
        else parse cmd (acc // { unset = acc.unset ++ [ (head r) ]; }) (tail r))
      else if envFlags cmd && elem a [ "-s" "--set-env-var" ] then
        (if elem (head r) acc.unset then usageError "Cannot set environment variable '${head r}' that is unset with '--unset-env-var'"
        else if acc.set ? ${head r} then usageError "Duplicate definition of environment variable '${head r}' with '--set-env-var' is ambiguous"
        else parse cmd (acc // { set = acc.set // { ${head r} = elemAt r 1; }; }) (tail (tail r)))
      else if hasPrefix "-" a && a != "-" then usageError "unrecognised flag '${a}'"
      else parse cmd (acc // { positional = acc.positional ++ [ a ]; }) r;
  parsed = cmd: xs: parse cmd { dashes = false; after = [ ]; kept = [ ]; expr = null; file = null; profile = null; priority = null; to = null; from = null; noRecursive = false; olderThan = null; regex = [ ]; all = false; ignoreEnv = false; keep = [ ]; unset = [ ]; set = { }; command = null; phase = null; noSubstitute = false; impure = false; recursive = false; positional = [ ]; } xs;
  # the command: the first argument that is neither an option nor an option's argument; the options before it go after it
  splitCommand = pre: xs:
    if xs == [ ] then usageError "no subcommand specified"
    else let a = head xs; n = arity null a; in
      if a == "--version" || !(hasPrefix "-" a) then { cmd = a; rest = pre ++ tail xs; }
      else if n >= length xs then usageError "flag '${a}' requires ${toString n} argument(s), but only ${toString (length xs - 1)} were given"
      else splitCommand (pre ++ genList (i: elemAt xs i) (n + 1)) (genList (i: elemAt xs (i + n + 1)) (length xs - n - 1));

  # -- installables -----------------------------------------------------------------------------------------------
  # REF#ATTR; REF as Nix's parseFlakeRefWithFragment reads it with the working directory as its base: a flake id
  # (`nixpkgs`, `nixpkgs/ref`) or a URL with a scheme as written, anything else a path from there (canonical: `..`)
  refOf = r:
    let pm = match "path:([^/?#][^?#]*)(.*)" r; in # path:REL: relative to the working directory, as Nix resolves it
    if pm != null then "path:${toString (cwd + "/${head pm}")}${elemAt pm 1}"
    else if match "[a-zA-Z][a-zA-Z0-9_-]*(/[a-zA-Z0-9@][a-zA-Z0-9_./@+-]*)?|[a-zA-Z][a-zA-Z0-9+.-]*:.*" r != null then r
    else flakePath (toString (if hasPrefix "/" r then /. + r else cwd + "/${r}"));
  # Nix's parsePathFlakeRefWithFragment: a flake.nix names its directory (warned), a directory without one is searched up
  # from (a .git there refuses), up to but not including /
  flakePath = path:
    let
      st = fsLstat path;
      dir = if isNull st then say "" "error: getting status of \"${path}\": No such file or directory\n" 1
        else if st.type == "directory" then path
        else if baseNameOf path == "flake.nix" then note "warning: Path \"${path}\" should point at the directory containing the 'flake.nix' file, not the file itself. Pretending that you meant \"${builtins.dirOf path}\"\n" (builtins.dirOf path)
        else say "" "error: path \"${path}\" is not a flake (because it's not a directory)\n" 1;
      up = d: if d == "/" then say "" "error: could not find a flake.nix file\n" 1 else if pathExists "${d}/flake.nix" then d
        else if pathExists "${d}/.git" then say "" "error: path \"${d}\" is not part of a flake (neither it nor its parent directories contain a 'flake.nix' file)\n" 1
        else up (builtins.dirOf d);
    in if pathExists "${dir}/flake.nix" then dir else note "path \"${dir}\" does not contain a 'flake.nix', searching up\n" (up dir);
  installable = s:
    let o = match "(.*)\\^([^^]*)" s; m = match "([^#]*)#?(.*)" (if isNull o then s else head o); in
    { ref = lockRef (refOf (if head m == "" then "." else head m)); attr = elemAt m 1; original = s; # a local flake locked first
      outputs = if isNull o then null else if elemAt o 1 == "*" then "*" else uniq (filter builtins.isString (split "," (elemAt o 1))); };
  drvOf = i: (import <nix/installable.nix>) ({ inherit (i) ref; } // (if i.attr == "" then { } else { inherit (i) attr; }));
  # an installable's expression: each wanted output of its derivation, marked outputSpecified, in name order (Nix's set).
  # Wanted: ^OUTPUTS (* for all; one the derivation lacks refused in Nix's words), else Nix's InstallableFlake default:
  # an outputSpecified one's outputName, else meta.outputsToInstall, else out
  exprOf = i:
    let
      drv = "((import <nix/installable.nix>) { ref = ${quote i.ref}; ${if i.attr == "" then "" else "attr = ${quote i.attr};"} })";
      d = drvOf i; all = d.outputs or [ "out" ];
      want = builtins.sort builtins.lessThan (if i.outputs == "*" then all else if !(isNull i.outputs) then i.outputs
        else if d ? outputSpecified then (if d.outputSpecified then [ d.outputName ] else [ "out" ]) else d.meta.outputsToInstall or [ "out" ]);
      missing = filter (o: !(elem o all)) want;
    in
    if d.type or null != "derivation" then drv
    else if missing != [ ] then say "" "error: derivation '${builtins.unsafeDiscardStringContext d.drvPath}' does not have wanted outputs '${head missing}'\n" 1
    else "(let d = ${drv}; in map (o: d.\${o} // { outputSpecified = true; }) [ ${concatStringsSep " " (map quote want)} ])";
  installablesOf = p: if p.positional == [ ] then [ (installable ".") ] else map installable p.positional;
  # -E for an expression or each installable; with -f the file itself (its function called with --arg, as Nix's
  # autoCallFunction); with either, the positionals are attribute paths into it (`nix eval` takes one: a second is
  # "unexpected").  An expression is evaluated in pure mode unless --impure, as Nix 2.35 evaluates it; a file is not.
  exprArgs = p: is:
    let attrs = concatMap (a: [ "-A" a ]) p.positional; in
    if !isNull p.expr then (if p.impure then [ ] else [ "--pure-eval" ]) ++ [ "-E" p.expr ] ++ attrs
    else if !isNull p.file then [ p.file ] ++ attrs
    else concatMap (i: [ "-E" (exprOf i) ]) is;
  oneInstallable = p: if length p.positional > 1 then usageError "unexpected argument '${elemAt p.positional 1}'" else p;

  # the substituter: caches are used unless --no-substitute; ensure fetches what a cache holds of a derivation's closure
  substituter = noSubstitute: import <nix/substitute.nix> (if noSubstitute then { caches = [ ]; } else { });

  # Nix reads its settings before it parses the command line (libstore/globals.cc loadConfFile): the
  # files and NIX_CONFIG are lib/Corepkgs/config.nix, a bad setting stops every command, and an unknown
  # one is warned about.  A mlnix sub-command gets the settings the files set after its name
  # (tools/mlnix.cpp parseCommon), so nix.conf reaches the evaluator too.
  configWith = over: import <nix/config.nix> { inherit over; };
  conf = configWith [ ];
  settingsArgs = conf.args;
  withSettings = a: if a == [ ] then a else [ (head a) ] ++ settingsArgs ++ (tail a);
  configuration =
    if conf.err != null then
      (if conf.err.kind == "usage" then usageError conf.err.msg
      else say "" "error: ${conf.err.msg}\n" 1)
    else if conf.warnings == "" then null
    else note conf.warnings null;

  runSelf = a:
    let r = procRun { prog = self; args = withSettings a; }; in
    if r.status == 0 then r.stdout else procExec { prog = self; args = [ "__say" (toString r.status) "" ]; };
  # fetch from the caches what they hold of installable i, before it is built
  fetched = p: i: (substituter p.noSubstitute).ensure (builtins.unsafeDiscardStringContext (drvOf i).drvPath);
  lines = s: filter (l: l != "" && !builtins.isList l) (split "\n" s);

  # -- profiles: Nix 2.35.4's nix profile (src/nix/profile.cc, libstore/profiles.cc, libstore/builtins/buildenv.cc) ----
  # A version is a store path "profile": the packages' tree of links (buildProfile) and manifest.json, referring to
  # every element's paths; PROFILE-N-link is its GC root (nix-store -r --add-root: Nix's addPermRoot) and PROFILE links
  # to the current one.  Packages are read at their real paths (a chroot store's too) and linked at their store paths.
  home = getEnv "HOME";
  stateHome = let x = getEnv "XDG_STATE_HOME"; in if x != "" then x else "${home}/.local/state";
  init = xs: genList (elemAt xs) (length xs - 1);
  reverse = xs: genList (i: elemAt xs (length xs - 1 - i)) (length xs);
  uniq = xs: attrNames (builtins.listToAttrs (map (x: { name = x; value = null; }) xs));
  # where a path is (a store path's in a chroot store at its real place), and a link followed to what it names
  real = p: if hasPrefix "${builtins.storeDir}/" p then storeReal p else p;
  resolveLink = p: let l = fsLstat (real p); in if isNull l || isNull l.target then p else resolveLink (if hasPrefix "/" l.target then l.target else "${builtins.dirOf p}/${l.target}");
  esc = fromJSON "\"\\u001b\"";
  storeOpts = p: let k = p.kept; in concatMap (i: if elem (elemAt k i) [ "--store" "--store-dir" ] then [ (elemAt k i) (elemAt k (i + 1)) ] else [ ]) (genList (i: i) (length k));
  pathName = p: substring 33 (builtins.stringLength (baseNameOf p)) (baseNameOf p);
  showVersions = vs: if vs == [ ] then "∅" else concatStringsSep ", " (builtins.sort builtins.lessThan (uniq (map (v: if v == "" then "ε" else v) vs)));
  # Nix's \"%F\" and \"%F %T\" (Howard Hinnant's civil_from_days)
  civil = days: let z = days + 719468; era = (if z >= 0 then z else z - 146096) / 146097; doe = z - era * 146097;
      yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365; doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
      mp = (5 * doy + 2) / 153; d = doy - (153 * mp + 2) / 5 + 1; m = if mp < 10 then mp + 3 else mp - 9; in
    { y = yoe + era * 400 + (if m <= 2 then 1 else 0); inherit m d; };
  two = n: if n < 10 then "0${toString n}" else toString n;
  ymd = t: let c = civil (t / 86400); in "${toString c.y}-${two c.m}-${two c.d}";
  # Nix's "%F %T" in local time
  localStamp = t: let l = t + builtins.utcOffset t; days = l / 86400; s = l - days * 86400; c = civil days; in
    "${toString c.y}-${two c.m}-${two c.d} ${two (s / 3600)}:${two (s / 60 - s / 3600 * 60)}:${two (s - s / 60 * 60)}";
  # a path flake as Nix locks it: its tree's lastModified and NAR hash in the URL
  pathLock = dir: let src = builtins.fetchTree { type = "path"; path = dir; }; in
    { inherit src; url = "path:${dir}?lastModified=${toString src.lastModified}&narHash=${builtins.replaceStrings [ "+" "=" ] [ "%2B" "%3D" ] src.narHash}"; };

  # Nix's findGenerations of profile NAME in DIR: its versions by number (n, path, t: the link's mtime) and the current one
  generationsOf = dir: name:
    let numOf = f: let m = match "${name}-0*([0-9]+)-link" f; in if isNull m then null else fromJSON (head m); l = fsLstat "${dir}/${name}"; in
    { cur = if isNull l || isNull l.target then null else numOf l.target;
      gens = builtins.sort (a: b: a.n < b.n) (concatMap (f: let n = numOf f; in if isNull n then [ ] else [ { inherit n; path = "${dir}/${f}"; t = (fsLstat "${dir}/${f}").mtime; } ])
        (if pathExists dir then attrNames (readDir dir) else [ ])); };
  # Nix's deleteOldGenerations (before null: every version but the current, oldest first) and deleteGenerationsOlderThan
  # (the newest version older than `before` stays, it was current then; the older go, newest first): a line each
  deleteGenerations = g: before: dryRun:
    removeVersions dryRun (filter (x: x.n != g.cur) (if isNull before then g.gens else let o = filter (x: x.t < before) g.gens; in if o == [ ] then [ ] else reverse (init o)));
  # Nix's deleteGeneration2 of each: a line, and the version's link removed unless it is a dry run
  removeVersions = dryRun: map (x: seq (if dryRun then null else builtins.fsUnlink x.path) "${if dryRun then "would remove" else "removing"} profile version ${toString x.n}\n");
  # Nix's parseOlderThanTimeSpec: "Nd", N an int (string2Int: leading zeros allowed, past INT_MAX refused) of at least 1;
  # the time N days ago
  olderThan = usage: spec:
    let m = match "([0-9]+)d" spec; d = if isNull m then null else match "0*([0-9]+)" (head m);
        digits = if isNull d then "" else head d; n = builtins.stringLength digits; in
    if isNull (match ".*d" spec) then usage "invalid number of days specifier '${spec}', expected something like '14d'"
    else if isNull m || n > 10 || (n == 10 && digits > "2147483647") || fromJSON digits < 1 then usage "invalid number of days specifier '${spec}'"
    else builtins.currentTime - fromJSON digits * 86400;

  # an element's identifier (its source, else its paths' names) and versions, as Nix's ProfileElement
  hasSource = e: (e.url or "") != "";
  identOf = e: if hasSource e then "${e.originalUrl}#${e.attrPath}${if e.outputs or null == null then "" else "^${concatStringsSep "," e.outputs}"}"
    else concatStringsSep ", " (uniq (map (p: (builtins.parseDrvName (pathName p)).name) e.storePaths));
  versionsOf = e: showVersions (map (p: (builtins.parseDrvName (pathName p)).version) e.storePaths);
  # Nix's getNameFromURL of SOURCE#ATTRPATH: the last attribute unless `default`, else the path's last segment
  nameOf = url: attrPath:
    let a = match "(([a-zA-Z0-9_-]+\\.)*)([a-zA-Z0-9_-]+)(\\^.*)?" attrPath; u = match "[a-z+]*:([^?#]*).*" url;
        s = match ".*/([a-zA-Z0-9_-]+)" (if isNull u then url else head u); in
    if a != null && elemAt a 0 != "defaultPackage." && elemAt a 2 != "default" then elemAt a 2 else if s != null then head s else null;
  # Nix's ProfileManifest::printDiff of two versions' elements, by name
  printDiff = prev: cur:
    let
      row = n: let a = prev.${n} or null; b = cur.${n} or null; in
        if isNull a then "  ${identOf b}: ∅ -> ${versionsOf b}\n"
        else if isNull b then "  ${identOf a}: ${versionsOf a} -> ∅\n"
        else if versionsOf a != versionsOf b then "  ${identOf a}: ${versionsOf a} -> ${versionsOf b}\n" else "";
      rows = concatStringsSep "" (map row (attrNames (prev // cur)));
    in if rows == "" then "  No changes.\n" else rows;

  # Nix's buildProfile: the active elements' paths by priority, then path; each one's entries linked into the profile
  # (a directory linked whole until a second package has it too, then a directory of both; of two files the lower
  # priority's), then propagated-user-env-packages at priorities from 1000.  A conflict is returned (__conflict).
  profileTree = els:
    let
      skipped = [ "/propagated-build-inputs" "/nix-support" "/perllocal.pod" "/info/dir" "/log" "/manifest.nix" "/manifest.json" ];
      skip = s: builtins.any (x: let l = builtins.stringLength s; k = builtins.stringLength x; in l >= k && substring (l - k) k s == x) skipped;
      isDir = s: pathExists "${storeReal s}/.";
      links = tree: src: prio: foldl' (t: n:
          let s = "${src}/${n}"; d = t.${n} or null; sub = x: if x ? __conflict then x else t // { ${n} = { dir = x; }; }; in
          if t ? __conflict || substring 0 1 n == "." || skip s || !(pathExists (storeReal s)) then t
          else if isDir s && d != null && d ? dir then sub (links d.dir s prio)
          else if isDir s && d != null then (if isDir d.link then sub (links (links { } d.link d.prio) s prio) else { __conflict = "collision between \"${s}\" and non-directory \"${d.link}\""; })
          else if d == null then t // { ${n} = { link = s; inherit prio; }; }
          else if d ? dir then { __conflict = "collision between non-directory '${s}' and directory '${n}'"; }
          else if d.prio == prio then { __conflict = { a = d.link; b = s; inherit prio; }; }
          else if d.prio < prio then t else t // { ${n} = { link = s; inherit prio; }; })
        tree (attrNames (readDir (storeReal src)));
      pkgs = builtins.sort (a: b: a.prio < b.prio || (a.prio == b.prio && a.path < b.path))
        (concatMap (n: let e = els.${n}; in if e.active then map (path: { inherit path; prio = e.priority; }) e.storePaths else [ ]) (attrNames els));
      propagated = p: let f = "${storeReal p}/nix-support/propagated-user-env-packages"; in
        if pathExists f then filter (x: builtins.isString x && x != "") (split "[ \n]+" (readFile f)) else [ ];
      add = st: path: prio: if elem path st.done then st else { tree = links st.tree path prio; done = st.done ++ [ path ]; post = st.post ++ propagated path; };
      rounds = st: n: let todo = filter (q: !(elem q st.done)) (uniq st.post); in
        if todo == [ ] then st.tree else rounds (foldl' (acc: k: add acc (elemAt todo k) (n + k)) (st // { post = [ ]; }) (genList (k: k) (length todo))) (n + length todo);
    in rounds (foldl' (st: k: add st k.path k.prio) { tree = { }; done = [ ]; post = [ ]; } pkgs) 1000;
  emit = dst: tree: seqAll ([ (fsMkdir dst) ] ++ mapAttrsToList (n: node: if node ? dir then emit "${dst}/${n}" node.dir else fsSymlink { target = node.link; link = "${dst}/${n}"; }) tree);
  mkdirs = path:
    let parts = filter (x: x != "" && !builtins.isList x) (split "/" path);
    in seqAll (genList (i: fsMkdir "/${concatStringsSep "/" (genList (j: elemAt parts j) (i + 1))}") (length parts));
  # Nix's switchLink: PROFILE to the version (by its base name when they share a directory), by a rename
  switchLink = pr: gen: let tmp = "${pr.dir}/.0_${pr.name}"; in
    seqAll [ (builtins.fsUnlink tmp) (fsSymlink { target = if builtins.dirOf gen == pr.dir then baseNameOf gen else gen; link = tmp; }) (fsRename { from = tmp; to = pr.path; }) ];
  # Nix's updateProfile: the version made (or `onConflict` of a conflict), a new PROFILE-N-link unless it is the newest
  # version's path, then PROFILE switched to it
  commit = p: pr: els: onConflict:
    let
      tree = profileTree els;
      tmp = head (lines (procRun { prog = "mktemp"; args = [ "-d" ]; }).stdout);
      path = seq (seqAll [ (emit tmp tree) (fsWrite { path = "${tmp}/manifest.json"; text = toJSON { version = 3; elements = els; }; }) ])
        (builtins.storeAddTree { name = "profile"; path = tmp; references = uniq (concatMap (n: els.${n}.storePaths) (attrNames els)); });
      last = if pr.gens == [ ] then null else elemAt pr.gens (length pr.gens - 1);
      same = last != null && (fsLstat last.path).target == path;
      gen = if same then last.path else "${pr.dir}/${pr.name}-${toString ((if isNull last then 0 else last.n) + 1)}-link";
      user = "${home}/.nix-profile";
    in
    if tree ? __conflict then onConflict tree.__conflict
    else seqAll [ (deepSeq path (builtins.fsUnlink tmp)) (mkdirs pr.dir)
      (if same then null else runSelf ([ "store" ] ++ storeOpts p ++ [ "-r" path "--add-root" gen ]))
      (switchLink pr gen)
      (if isNull p.profile && isNull (fsLstat user) then fsSymlink { target = pr.path; link = user; } else null) ];
  # Nix's printError of a message: "error: " before the first line, the rest indented as far (an empty line stays empty)
  errorWords = msg: "error: ${concatStringsSep "\n" (genList (k: let l = elemAt (lines' msg) k; in if k == 0 || l == "" then l else "       ${l}") (length (lines' msg)))}\n";
  lines' = s: filter builtins.isString (split "\n" s);
  conflictWords = c: errorWords (if builtins.isString c then c else "Unable to build profile. There is a conflict for the following files:\n\n  ${c.a}\n  ${c.b}");

  profile = op: rest:
    let
      p = parsed "profile ${op}" rest;
      path = if isNull p.profile then "${stateHome}/nix/profiles/profile" else if hasPrefix "/" p.profile then p.profile else "${toString cwd}/${p.profile}";
      pr = { inherit path; dir = builtins.dirOf path; name = baseNameOf path; } // generationsOf (builtins.dirOf path) (baseNameOf path);
      manifestOf = g: let f = "${real (resolveLink g)}/manifest.json"; in if pathExists f then (fromJSON (builtins.unsafeDiscardStringContext (readFile f))).elements else { };
      els = manifestOf path;
      dry = elem "--dry-run" p.kept;
      cur = if isNull pr.cur then 0 else pr.cur;
      warnings = ws: concatStringsSep "" (map (w: "warning: ${w}\n") ws);
      # the element an installable makes (Nix's build2, then its source and priority)
      elementOf = s:
        let
          i = installable s;
          dir = let m = match "path:(.*)" i.ref; in if isNull m then i.ref else head m;
          attrPath = ((import <nix/installable.nix>) ({ inherit (i) ref; withPath = true; } // (if i.attr == "" then { } else { inherit (i) attr; }))).attrPath;
          value = { active = true; inherit attrPath; originalUrl = "path:${dir}"; outputs = null; priority = if isNull p.priority then 5 else fromJSON p.priority;
            storePaths = builtins.sort builtins.lessThan (seq (fetched p i) (lines (runSelf ([ "build" ] ++ storeOpts p ++ [ "--no-out-link" "-E" (exprOf i) ]))));
            url = (pathLock dir).url; };
          n = nameOf value.originalUrl attrPath;
        in { name = if isNull n then identOf value else n; inherit value; };
      # Nix's MixProfileElementMatchers: --all, --regex, names, store paths; a warning for each that matches nothing
      matchers = (if p.all then [ { title = "--all"; m = n: true; } ] else [ ])
        ++ map (re: { title = "Regex '${re}'"; m = n: match re (identOf els.${n}) != null; }) p.regex
        ++ map (a: if match "[0-9]+" a != null then say "" "error: 'nix profile' no longer supports indices ('${a}')\n" 1
          else if hasPrefix "/" a && builtins.dirOf a == builtins.storeDir then { title = "Store path '${baseNameOf a}'"; m = n: elem a els.${n}.storePaths; }
          else { title = "Package name '${a}'"; m = n: n == a; }) p.positional;
      matched = seq (if matchers == [ ] then usageError "No packages specified." else if p.all && length matchers > 1 then usageError "--all cannot be used with package names or regular expressions." else null)
        (filter (n: builtins.any (m: m.m n) matchers) (attrNames els));
      matchWarnings = if els == { } then [ "There are no packages in the profile." ]
        else map (m: "${m.title} does not match any packages in the profile.") (filter (m: !(builtins.any m.m (attrNames els))) matchers);
      noneWarning = what: note (warnings (matchWarnings ++ [ "No packages to ${what}. Use 'nix profile list' to see the current profile." ])) "";
      plainConflict = c: say "" (conflictWords c) 1;
    in
    if op == "list" then
      (if elem "--json" p.kept then "${toJSON { version = 3; elements = els; }}\n"
      else concatStringsSep "\n" (mapAttrsToList (n: e:
        "Name:               ${esc}[1m${n}${esc}[0m${if e.active then "" else " ${esc}[31;1m(inactive)${esc}[0m"}\n"
        + (if hasSource e then "Flake attribute:    ${e.attrPath}\nOriginal flake URL: ${e.originalUrl}\nLocked flake URL:   ${e.url}\n" else "")
        + "Store paths:        ${concatStringsSep " " (builtins.sort builtins.lessThan e.storePaths)}\n") els))
    else if op == "add" || op == "install" then
      (if p.positional == [ ] then usageError "'nix profile add' needs at least one installable"
      else
        let
          added = foldl' (acc: e:
            let old = acc.els.${e.name} or null; in
            if old != null && hasSource old && old.originalUrl == e.value.originalUrl && old.attrPath == e.value.attrPath && old.priority == e.value.priority
            then acc // { warns = acc.warns ++ [ "'${e.name}' is already added" ]; }
            else let k = head (filter (x: !(acc.els ? ${x})) ([ e.name ] ++ genList (j: "${e.name}-${toString (j + 1)}") (length (attrNames acc.els) + 1))); in
              acc // { els = acc.els // { ${k} = e.value; }; })
            { inherit els; warns = [ ]; } (map elementOf p.positional);
          # Nix's add: which element has each conflicting file (the existing one first, the new one last), and the fixes
          addConflict = c: if builtins.isString c then plainConflict c else
            let
              owner = ns: head (concatMap (n: concatMap (sp: if hasPrefix sp c.a then [ { file = c.a; inherit n; } ] else if hasPrefix sp c.b then [ { file = c.b; inherit n; } ] else [ ])
                added.els.${n}.storePaths) ns);
              o = owner (attrNames added.els); w = owner (reverse (attrNames added.els));
              refs = let e = added.els.${w.n}; in if hasSource e then "${e.originalUrl}#${e.attrPath}" else concatStringsSep " " e.storePaths;
            in say "" (errorWords ("An existing package already provides the following file:\n\n  \"${o.file}\"\n\nThis is the conflicting file from the new package:\n\n  \"${w.file}\"\n\n"
              + "To remove the existing package:\n\n  nix profile remove ${o.n}\n\nThe new package can also be added next to the existing one by assigning a different priority.\n"
              + "The conflicting packages have a priority of ${toString c.prio}.\nTo prioritise the new package:\n\n  nix profile add ${refs} --priority ${toString (c.prio - 1)}\n\n"
              + "To prioritise the existing package:\n\n  nix profile add ${refs} --priority ${toString (c.prio + 1)}")) 1;
        in note (warnings added.warns) (seq (commit p pr added.els addConflict) ""))
    else if op == "remove" || op == "uninstall" then
      (if matched == [ ] then noneWarning "remove"
      else let kept = builtins.removeAttrs els matched; in
        note (warnings matchWarnings + concatStringsSep "" (map (n: "removing '${identOf els.${n}}'\n") matched)
          + "removed ${toString (length matched)} packages, kept ${toString (length (attrNames kept))} packages\n")
          (seq (commit p pr kept plainConflict) ""))
    else if op == "upgrade" then
      (if matched == [ ] then noneWarning "upgrade"
      else
        let
          # a flake reference is locked when it names a revision or a NAR hash; a path flake's never is
          lockedRef = e: !(hasPrefix "path:" e.originalUrl) && match ".*[?&](rev|narHash)=.*" e.originalUrl != null;
          step = n: let e = els.${n}; in
            if !(hasSource e) then { msg = "warning: Found package '${identOf e}', but it was not added from a flake, so it can't be checked for upgrades!\n"; }
            else if lockedRef e then { msg = "warning: Found package '${identOf e}', but it was added from a locked flake reference so it can't be upgraded!\n"; }
            else let r = (elementOf "${e.originalUrl}#${e.attrPath}").value // { inherit (e) priority active; }; in
              { msg = "upgrading '${e.attrPath}' from flake '${e.url}' to '${r.url}'\n"; new = { name = n; value = r; }; };
          steps = map step matched;
          news = concatMap (s: if s ? new then [ s.new ] else [ ]) steps;
        in
        note (warnings matchWarnings + concatStringsSep "" (map (s: s.msg) steps) + (if news == [ ] then "warning: Found some packages but none of them could be upgraded.\n" else ""))
          (if news == [ ] || dry then "" else seq (commit p pr (els // builtins.listToAttrs news) plainConflict) ""))
    else if op == "history" then
      concatStringsSep "\n" (genList (k:
        let g = elemAt pr.gens k; prev = if k == 0 then null else elemAt pr.gens (k - 1); in
        "Version ${esc}[${if g.n == pr.cur then "32;1" else "1"}m${toString g.n}${esc}[0m (${ymd g.t})${if isNull prev then "" else " <- ${toString prev.n}"}:\n"
        + printDiff (if isNull prev then { } else manifestOf prev.path) (manifestOf g.path)) (length pr.gens))
    else if op == "diff-closures" then
      concatStringsSep "\n" (genList (k:
        let a = elemAt pr.gens k; b = elemAt pr.gens (k + 1); in
        "Version ${toString a.n} -> ${toString b.n}:\n" + concatStringsSep "" (map (l: "  ${l}\n")
          (lines (diffClosuresWith (storeOpts p) (fsLstat a.path).target (fsLstat b.path).target))))
        (if pr.gens == [ ] then 0 else length pr.gens - 1))
    else if op == "rollback" then
      (let
        older = filter (g: g.n < cur && !(isNull pr.cur)) pr.gens;
        to = filter (g: g.n == fromJSON p.to) pr.gens;
        dst = if !(isNull p.to) then (if to == [ ] then null else head to) else if older == [ ] then null else elemAt older (length older - 1);
      in
      if isNull dst then say "" "error: ${if isNull p.to then "no profile version older than the current (${toString cur}) exists" else "profile version ${p.to} does not exist"}\n" 1
      else note "switching profile from version ${toString cur} to ${toString dst.n}\n" (if dry then "" else seq (switchLink pr dst.path) ""))
    else if op == "wipe-history" then
      note (concatStringsSep "" (deleteGenerations pr (if isNull p.olderThan then null else olderThan usageError p.olderThan) dry)) ""
    else usageError "'${op}' is not a recognised command";

  # nix store diff-closures: each package name (an output suffix stripped, then parseDrvName) whose versions or size moved
  diffClosuresWith = opts: before: after:
    let
      closure = ps: lines (runSelf ([ "store" ] ++ opts ++ [ "-q" "-R" ] ++ ps));
      group = top: foldl' (acc: p:
        let n = pathName p; m = match "(.*)-([a-z]+|lib32|lib64)" n;
            d = builtins.parseDrvName (if isNull m then n else head m); g = acc.${d.name} or { };
        in acc // { ${d.name} = g // { ${d.version} = (g.${d.version} or 0) + (builtins.storeInfo p).narSize; }; })
        { } (closure [ top ]);
      b = group before; a = group after;
      line = n:
        let
          bv = b.${n} or { }; av = a.${n} or { };
          size = vs: foldl' (s: v: s + vs.${v}) 0 (attrNames vs);
          delta = size av - size bv; mag = if delta < 0 then 0 - delta else delta;
          removed = filter (v: !(av ? ${v})) (attrNames bv); added = filter (v: !(bv ? ${v})) (attrNames av);
          t = (20 * mag + 1024) / 2048;
          items = (if removed != [ ] || added != [ ] then [ "${showVersions removed} → ${showVersions added}" ] else [ ])
            ++ (if mag >= 8192 then [ "${esc}[${if delta > 0 then "31" else "32"};1m${if delta > 0 then "+" else "-"}${toString (t / 10)}.${toString (t - t / 10 * 10)} KiB${esc}[0m" ] else [ ]);
        in if items == [ ] then "" else "${n}: ${concatStringsSep ", " items}\n";
    in concatStringsSep "" (map line (attrNames (b // a)));

  # -- the store commands (nix store SUB, nix path-info, nix log) ------------------------------------------------
  # As Nix 2.35.4 answers them.  What goes to standard output is this evaluation's value (printed raw); errors and notes
  # go to standard error through mlnix's __say (a child, or with a status the process itself); the store's own operations
  # (removal, gc, dump, the build log) are nix-store's.  The store options (--store, --store-dir) are this evaluation's too.
  say = out: err: status: procExec { prog = self; args = [ "__say" (toString status) err ] ++ (if out == "" then [ ] else [ out ]); };
  note = err: out: seq (if err == "" then null else procRun { prog = self; args = [ "__say" "0" err ]; }) out;
  storeSubs = [ "add-file" "add-path" "add" "build-trace" "cat" "copy-log" "copy-sigs" "delete" "diff-closures" "dump-path"
    "gc" "info" "ls" "make-content-addressed" "optimise" "path-from-hash-part" "prefetch-file" "repair" "roots-daemon"
    "sign" "verify" ];
  # Nix's renderSize: a size in KiB up to 1024 KiB, then MiB, GiB, ..., to one decimal (rounded); aligned to 6 or not
  pow1024 = k: foldl' (a: _: a * 1024) 1 (genList (i: i) k);
  renderSize = align: n:
    let
      q = foldl' (k: i: if n > pow1024 (i + 1) then i + 1 else k) 1 (genList (i: i) 5);
      t = (20 * n + pow1024 q) / (2 * pow1024 q); # tenths, rounded
      num = "${toString (t / 10)}.${toString (t - t / 10 * 10)}";
    in "${if align then pad 6 num else num} ${elemAt [ "KiB" "MiB" "GiB" "TiB" "PiB" "EiB" ] (q - 1)}";
  pad = w: s: concatStringsSep "" (genList (_: " ") (w - builtins.stringLength s)) + s;
  # the arguments: store options, flags (a short group -sS is -s -S), --mode's and --name's values, the paths
  storeParse = acc: xs:
    if xs == [ ] then acc
    else let a = head xs; r = tail xs; one = r != [ ]; in
      if elem a [ "--store" "--store-dir" ] && one then storeParse (acc // { opts = acc.opts ++ [ a (head r) ]; }) (tail r)
      # the options that take a value in this sub-command only (path-info's -s is --size; add's -n is --name)
      else if elem a ({ sign = [ "-k" "--key-file" ]; copy-sigs = [ "-s" "--substituter" ];
          verify = [ "-s" "--substituter" "-n" "--sigs-needed" "--trusted-public-keys" ]; }.${acc.sub or ""} or [ ]) && one then
        storeParse (acc // { vals = (acc.vals or { }) // { ${a} = ((acc.vals or { }).${a} or [ ]) ++ [ (head r) ]; }; }) (tail r)
      else if elem a [ "--mode" "-n" "--name" ] && one then storeParse (acc // { ${if a == "--mode" then "mode" else "name"} = head r; }) (tail r)
      else if elem a ignored1 && one then storeParse acc (tail r)
      else if hasPrefix "--" a then storeParse (acc // { flags = acc.flags ++ [ a ]; }) r
      else if hasPrefix "-" a && a != "-" then storeParse (acc // { flags = acc.flags ++ genList (i: "-${substring (i + 1) 1 a}") (builtins.stringLength a - 1); }) r
      else storeParse (acc // { paths = acc.paths ++ [ a ]; }) r;
  storeCommand = argv:
    let
      q0 = storeParse { opts = [ ]; flags = [ ]; mode = null; name = null; paths = [ ]; sub = let f = filter (a: !(hasPrefix "-" a)) argv; in if f == [ ] then "" else head f; } argv; # the first positional is the command
      sub = if q0.paths == [ ] then null else head q0.paths;
      q = q0 // { paths = if q0.paths == [ ] then [ ] else tail q0.paths; };
      has = fs: builtins.any (f: elem f q.flags) fs;
      nixStore = a: procExec { prog = self; args = withSettings ([ "store" ] ++ q.opts ++ a); };
      info = builtins.storeInfo;
      closure = ps: lines (runSelf ([ "store" ] ++ q.opts ++ [ "-q" "-R" ] ++ ps));
      x = head q.paths;
      real = builtins.storeReal x;
      st = builtins.fsLstat real;
      # nix store ls: a directory's entries (by name) from "." down; -l as Nix's "%s %20d %s", -R into directories
      ls = dir: prefix: concatMap (n:
        let s = builtins.fsLstat "${dir}/${n}"; rel = "${prefix}/${n}";
            mode = if s.type == "directory" then "dr-xr-xr-x" else if s.type == "symlink" then "lrwxrwxrwx" else if s.executable then "-r-xr-xr-x" else "-r--r--r--";
        in [ (if has [ "-l" "--long" ] then "${mode} ${pad 20 (toString s.size)} ${rel}${if s.type == "symlink" then " -> ${s.target}" else ""}" else rel) ]
           ++ (if has [ "-R" "--recursive" ] && s.type == "directory" then ls "${dir}/${n}" rel else [ ]))
        (attrNames (readDir dir));
      lsJson = path: let s = builtins.fsLstat path; in
        if s.type == "directory" then { entries = mapAttrs (n: _: { }) (readDir path); type = "directory"; }
        else if s.type == "symlink" then { inherit (s) target; type = "symlink"; }
        else { size = s.size; type = "regular"; } // (if s.executable then { executable = true; } else { });
      # nix path-info: each path, with -r its closure; -s its NAR size, -S its closure's, -h in renderSize's words
      pathInfo =
        let
          all = if has [ "-r" "--recursive" ] then closure q.paths else q.paths;
          num = n: if has [ "-h" "--human-readable" ] then renderSize true n else pad 11 (toString n);
          closureSize = p: foldl' (a: c: a + (info c).narSize) 0 (closure [ p ]);
          # Nix's: the path padded to the longest when sizes or signatures follow; --sigs "ultimate", "ca:CA", each signature
          width = foldl' (m: p: let n = builtins.stringLength p; in if n > m then n else m) 0 all;
          sigsOf = p: let i = info p; in concatStringsSep " " ((if i.ultimate then [ "ultimate" ] else [ ]) ++ (if isNull i.ca then [ ] else [ "ca:${i.ca}" ]) ++ i.signatures);
          row = p: (if has [ "-s" "--size" "-S" "--closure-size" "--sigs" ] then "${p}${concatStringsSep "" (genList (_: " ") (width - builtins.stringLength p))}" else p)
            + (if has [ "-s" "--size" ] then "\t${num (info p).narSize}" else "") + (if has [ "-S" "--closure-size" ] then "\t${num (closureSize p)}" else "")
            + (if has [ "--sigs" ] then "\t${sigsOf p}" else "") + "\n";
          json = p: let i = info p; in { inherit (i) ca deriver narHash narSize references registrationTime ultimate; signatures = i.signatures; storeDir = builtins.storeDir; version = 1; };
          bad = filter (p: isNull (info p)) q.paths;
        in
        if q.paths == [ ] then say "" "path \"${toString cwd}\" does not contain a 'flake.nix', searching up\nerror: could not find a flake.nix file\n" 1
        else if bad != [ ] then say "" "don't know how to build these paths:\n  ${head bad}\nerror: path '${head bad}' is not valid\n" 1
        else if has [ "--json" ] then note "warning: '--json' without '--json-format' is deprecated; please specify '--json-format 1' or '--json-format 2'. This will become an error in a future release.\n"
          "${toJSON (builtins.listToAttrs (map (p: { name = p; value = json p; }) all))}\n"
        else concatStringsSep "" (map row all);
      diffClosures = diffClosuresWith q.opts;
      vals = k: (q.vals or { }).${k} or [ ];
      # what Nix signs (ValidPathInfo::fingerprint): 1;PATH;NARHASH (nix32);NARSIZE;REFERENCES
      fingerprintOf = p: i: "1;${p};sha256:${builtins.convertHash { hash = i.narHash; toHashFormat = "nix32"; }};${toString i.narSize};${concatStringsSep "," i.references}";
      validSig = fp: keys: sig: let m = match "([^:]+):(.*)" sig; in m != null && builtins.any (k: let km = match "([^:]+):(.*)" k; in
        km != null && head km == head m && builtins.cryptoVerify { sig = elemAt m 1; message = fp; key = elemAt km 1; }) keys;
      abs = p: if hasPrefix "/" p then p else "${toString cwd}/${p}";
    in
    if isNull sub then say "" "error: nix store requires a sub-command. Available sub-commands:\n\n${concatStringsSep "" (map (s: "         · ${s}\n") storeSubs)}Try 'nix --help' for more information.\n" 1
    else if !(elem sub (storeSubs ++ [ "path-info" "log" "why-depends" ])) then usageError "'store ${sub}' is not a recognised command"
    else if sub == "path-info" then pathInfo
    else if sub == "log" then nixStore ([ "--nix-cli" "--read-log" ] ++ q.paths)
    else if sub == "ls" || sub == "cat" then
      (if isNull st then say "" "error: path '${real}' does not exist\n" 1
      else if sub == "cat" then
        (if st.type == "regular" then readFile real
        else say "" "error: path '${let m = match "${builtins.storeDir}/[^/]+(/.*)?" x; in if isNull m || isNull (head m) then "/" else head m}' is not a regular file\n" 1)
      else if has [ "--json" ] then "${toJSON (lsJson real)}\n"
      else if st.type != "directory" then "\n"
      else concatStringsSep "" (map (l: "${l}\n") (ls real ".")))
    else if sub == "dump-path" then nixStore ([ "--dump" ] ++ map builtins.storeReal q.paths)
    else if sub == "path-from-hash-part" then
      (let m = filter (n: hasPrefix "${x}-" n && !isNull (info "${builtins.storeDir}/${n}")) (attrNames (readDir (builtins.storeReal builtins.storeDir)));
      in if m == [ ] then say "" "error: there is no store path corresponding to '${x}'\n" 1 else "${builtins.storeDir}/${head m}\n")
    else if sub == "info" then note "Store URL: local\nVersion: 2.35.4\nTrusted: 1\n" ""
    else if sub == "verify" then
      (let
        all = if has [ "-r" "--recursive" ] then closure q.paths else q.paths;
        needed = let v = vals "--sigs-needed" ++ vals "-n"; in if v == [ ] then 0 else fromJSON (elemAt v (length v - 1));
        keys = concatMap (k: filter (w: builtins.isString w && w != "") (split "[[:space:]]+" k)) (vals "--trusted-public-keys");
        # Nix's CmdVerify: an ultimate path is trusted when no signatures are asked for, a content-addressed one always;
        # else its valid signatures (each key's, against the fingerprint) counted up to the number needed (at least 1)
        trusted = p: let i = info p; valid = length (filter (validSig (fingerprintOf p i) keys) i.signatures); in
          (i.ultimate && needed == 0) || !(isNull i.ca) || valid >= (if needed < 1 then 1 else needed);
        untrusted = if has [ "--no-trust" ] then [ ] else filter (p: !(trusted p)) all;
      in
      seq (if has [ "--no-contents" ] then null else runSelf ([ "store" ] ++ q.opts ++ [ "--verify-path" ] ++ all))
        (if untrusted == [ ] then note (concatStringsSep "" (map (p: "checking '${p}'...\n") all)) ""
        else say "" (concatStringsSep "" (map (p: "checking '${p}'...\n${if elem p untrusted then "path '${p}' is untrusted\n" else ""}") all)) 2))
    # sign: Nix's CmdSign: each path's fingerprint signed by the key file, added unless it is there; "added N signatures"
    else if sub == "sign" then
      (let kf = vals "-k" ++ vals "--key-file"; all = if has [ "-r" "--recursive" ] then closure q.paths else q.paths; in
      if kf == [ ] then usageError "required argument '--key-file' is missing"
      else if !(pathExists (abs (head kf))) then say "" "error: opening file \"${head kf}\": No such file or directory\n" 1
      else let
        key = let m = match "([^:]*):(.*)" (replaceStrings [ "\n" ] [ "" ] (readFile (abs (head kf)))); in { name = head m; data = elemAt m 1; };
        added = foldl' (n: p: n + builtins.storeAddSignatures { path = p; sigs = [ "${key.name}:${builtins.cryptoSign { key = key.data; message = fingerprintOf p (info p); }}" ]; }) 0 all;
      in note "added ${toString added} signatures\n" "")
    # copy-sigs: Nix's CmdCopySigs: from each -s store, the signatures of a path whose NAR hash, size and references agree
    else if sub == "copy-sigs" then
      (let srcs = vals "-s" ++ vals "--substituter"; in
      if srcs == [ ] then usageError "you must specify at least one substituter using '-s'"
      else let
        fromStore = s: p: let r = procRun { prog = self; args = withSettings [ "eval" "--json" "--store" s "--expr" "builtins.storeInfo ${quote p}" ]; }; in if r.status == 0 then fromJSON r.stdout else null;
        added = foldl' (n: p: let i = info p; theirs = concatMap (s: let o = fromStore s p; in
            if isNull o || o.narHash != i.narHash || o.narSize != i.narSize || o.references != i.references then [ ] else o.signatures) srcs;
          new = filter (g: !(elem g i.signatures)) (uniq theirs); in
          n + (if new == [ ] then 0 else builtins.storeAddSignatures { path = p; sigs = new; })) 0 q.paths;
      in note "imported ${toString added} signatures\n" "")
    else if sub == "delete" then nixStore ([ "--delete" ] ++ q.paths)
    else if sub == "gc" then
      (if has [ "--dry-run" ] then "${toString (length (lines (runSelf ([ "store" ] ++ q.opts ++ [ "--gc" "--print-dead" ]))))} store paths would be deleted\n"
      else nixStore [ "--gc" ])
    else if sub == "add" || sub == "add-file" || sub == "add-path" then
      "${builtins.path ({ path = abs x; recursive = !(sub == "add-file" || q.mode == "flat"); } // (if isNull q.name then { } else { inherit (q) name; }))}\n"
    else if sub == "diff-closures" then diffClosures x (elemAt q.paths 1)
    else if sub == "why-depends" then whyDepends q (elemAt q.paths 0) (elemAt q.paths 1)
    else say "" "error: 'nix store ${sub}' is not supported by mlnix\n" 1;

  # -- nix flake metadata / show, for a flake in a local directory (a lock file's inputs: not yet) ------------------
  # As Nix 2.35.4 prints them: the resolved and locked URLs (path:DIR, its lastModified and narHash), the description,
  # the source's store path, the date in local time, Nix's fingerprint (sha256 of "path:NARHASH;SUBDIR;LOCKFILE;
  # lastModified=N", the lock file Nix's for no inputs), with --json Nix's object; `show` the output tree as Nix's
  # walk prints it, each node's "evaluating 'ATTR'..." note on stderr.
  # -- flake.lock: Nix 2.35.4's lockFlake (libflake/flake.cc's computeLocks; lockfile.cc's toJSON, getAllInputs, diff)
  # for a local flake.  The lock is a tree: a node { locked; original; flake; inputs; key? } whose inputs are
  # { node = NODE; } or { follows = [ ID ... ]; } (root-relative); `key` is the node's name in the flake.lock it came from.
  noWriteLock = elem "--no-write-lock-file" args;
  # a declared input, as Nix's parseFlakeInput: its reference, flake = false, follows (the declaring flake's input path
  # first) and the overrides of its own inputs (inputs.X.inputs.Y = ...)
  inputSpec = at: v:
    let x = if builtins.isString v then { url = v; } else v; in
    { ref = if x ? url then refAttrs x.url else if x ? type then removeAttrs x [ "flake" "inputs" "follows" ] else null;
      isFlake = x.flake or true;
      follows = if x ? follows then at ++ filter (c: builtins.isString c && c != "") (split "/" x.follows) else null;
      overrides = mapAttrs (_: inputSpec at) (x.inputs or { }); };
  declaredOf = file: at: mapAttrs (_: inputSpec at) ((import file).inputs or { });
  # an input's overrides of its inputs, by input path ("dep/sub"), those that set a reference or follows (Nix's
  # addOverrides); an ancestor's win
  flatOverrides = q: x: builtins.foldl' (acc: id: let o = x.overrides.${id}; q2 = q ++ [ id ]; in
    acc // (if !isNull o.ref || !isNull o.follows then { ${concatStringsSep "/" q2} = o; } else { }) // flatOverrides q2 o) { } (attrNames x.overrides);
  lockedOf = original: src: if original.type == "path" then { inherit (src) lastModified narHash; inherit (original) path type; }
    else removeAttrs original [ "ref" ] // { inherit (src) narHash; } // (if src ? lastModified then { inherit (src) lastModified; } else { }) // (if src ? rev then { inherit (src) rev; } else { });
  # computeLocks: each declared input (an override first) locked: follows as an edge; else the old lock's node when its
  # original is the same and the input is not being updated; else fetched, its own inputs locked under it
  lockInputs = prefix: declared: overrides: old: updating:
    let ov = builtins.foldl' (acc: id: acc // flatOverrides (prefix ++ [ id ]) declared.${id}) { } (attrNames declared) // overrides; in
    mapAttrs (id: d:
      let
        q = prefix ++ [ id ]; spec = ov.${concatStringsSep "/" q} or d;
        oldEdge = if isNull old then null else old.inputs.${id} or null;
        oldNode = if !isNull oldEdge && oldEdge ? node && oldEdge.node.original == spec.ref then oldEdge.node else null;
      in
      if !isNull spec.follows then { follows = spec.follows; }
      else if !isNull oldNode && !(updating q) then
        { node = oldNode // { inputs = if spec.isFlake then lockInputs q (declaredOf "${(builtins.fetchTree oldNode.locked).outPath}/flake.nix" q) ov oldNode updating else { }; }; }
      else let src = builtins.fetchTree spec.ref; in
        { node = { original = spec.ref; locked = lockedOf spec.ref src; flake = spec.isFlake;
            inputs = if spec.isFlake then lockInputs q (declaredOf "${src.outPath}/flake.nix" q) ov oldNode updating else { }; }; }) declared;
  readLock = file:
    let j = fromJSON (readFile file);
      nodeAt = k: let n = j.nodes.${k}; in { key = k; locked = n.locked or null; original = n.original or null; flake = n.flake or true;
        inputs = mapAttrs (_: e: if builtins.isList e then { follows = e; } else { node = nodeAt e; }) (n.inputs or { }); };
    in nodeAt j.root;
  # toJSON's dumpNode: depth first in input order, a node named by the input that reaches it first (NAME_2, ... when
  # taken), a node read from the old lock once however often it is reached
  lockJSON = root:
    let
      dump = st: name: n:
        if n ? key && st.seen ? ${n.key} then { key = st.seen.${n.key}; inherit st; } else
        let
          key = if !(st.keys ? ${name}) then name else head (filter (k: !(st.keys ? ${k})) (genList (i: "${name}_${toString (i + 2)}") (length (attrNames st.keys) + 1)));
          st1 = st // { keys = st.keys // { ${key} = true; }; seen = st.seen // (if n ? key then { ${n.key} = key; } else { }); };
          w = builtins.foldl' (acc: id: let e = n.inputs.${id}; in if e ? follows then acc // { ins = acc.ins // { ${id} = e.follows; }; }
            else let r = dump acc.st id e.node; in { st = r.st; ins = acc.ins // { ${id} = r.key; }; }) { st = st1; ins = { }; } (attrNames n.inputs);
          json = (if n.inputs == { } then { } else { inputs = w.ins; })
            // (if isNull n.locked then { } else { inherit (n) locked original; } // (if n.flake then { } else { flake = false; }));
        in { inherit key; st = w.st // { nodes = w.st.nodes // { ${key} = json; }; }; };
    in { nodes = (dump { keys = { }; seen = { }; nodes = { }; } "root" root).st.nodes; root = "root"; version = 7; };
  # getAllInputs: every input path with its edge, in path order (a node's inputs once)
  flatLock = root: let go = pre: n: concatMap (id: let e = n.inputs.${id}; q = pre ++ [ id ]; in [ { path = q; edge = e; } ] ++ (if e ? node then go q e.node else [ ])) (attrNames n.inputs); in go [ ] root;
  utcDate = t: let c = civil (t / 86400); in "${toString c.y}-${two c.m}-${two c.d}";
  utcStamp = t: let s = t - t / 86400 * 86400; in "${utcDate t} ${two (s / 3600)}:${two (s / 60 - s / 3600 * 60)}:${two (s - s / 60 * 60)}";
  describeEdge = e: if e ? follows then "follows '${concatStringsSep "/" e.follows}'"
    else "'${builtins.flakeRefToString e.node.locked}'${if e.node.locked ? lastModified then " (${utcDate e.node.locked.lastModified})" else ""}";
  # LockFile::diff: Added, Removed and Updated inputs, in path order
  pathLess = a: b: if a == [ ] then b != [ ] else if b == [ ] then false else if head a == head b then pathLess (tail a) (tail b) else head a < head b;
  diffLocks = old: new:
    let
      byKey = l: builtins.listToAttrs (map (x: { name = concatStringsSep "/" x.path; value = x; }) l);
      o = byKey (flatLock old); n = byKey (flatLock new);
      same = a: b: if a ? follows || b ? follows then a.follows or null == b.follows or null else a.node.locked == b.node.locked;
      keys = builtins.sort (a: b: pathLess (o.${a} or n.${a}).path (o.${b} or n.${b}).path) (uniq (attrNames o ++ attrNames n));
    in concatStringsSep "" (map (k:
      if !(o ? ${k}) then "• Added input '${k}':\n    ${describeEdge n.${k}.edge}\n"
      else if !(n ? ${k}) then "• Removed input '${k}'\n"
      else if same o.${k}.edge n.${k}.edge then ""
      else "• Updated input '${k}':\n    ${describeEdge o.${k}.edge}\n  → ${describeEdge n.${k}.edge}\n") keys);
  # the lock of the flake in DIR made current (written, unless --no-write-lock-file), as lockFlake: nothing said when it
  # does not change; `updating` says which input paths are fetched again
  ensureLock = dir: updating:
    let
      lockFile = "${dir}/flake.lock";
      exists = pathExists lockFile;
      old = if exists then readLock lockFile else { locked = null; flake = true; inputs = { }; };
      new = { locked = null; flake = true; inputs = lockInputs [ ] (declaredOf "${dir}/flake.nix" [ ]) { } old updating; };
      d = let t = diffLocks old new; in if t == "" then "" else substring 0 (builtins.stringLength t - 1) t;
      msg = if noWriteLock then "warning: not writing modified lock file of flake 'path:${dir}':\n${d}\n"
        else if exists then (if d == "" then "warning: updating lock file \"${lockFile}\"\n" else "warning: updating lock file \"${lockFile}\":\n${d}\n")
        else "warning: creating lock file \"${lockFile}\": \n${d}\n";
    in
    if lockJSON old == lockJSON new then new
    else seq (note msg null) (seq (if noWriteLock then null else builtins.fsWrite { path = lockFile; text = "${dump2 "" (lockJSON new)}\n"; }) new);
  # an installable's flake locked first, when it is a local one
  lockRef = r:
    let dir = if hasPrefix "path:" r then head (match "path:([^?]*).*" r) else r; in
    if hasPrefix "/" dir && pathExists "${dir}/flake.nix" then seq (ensureLock dir (_: false)) r else r;

  flakeCommand = argv:
    let
      # nix flake update [INPUT...] --flake REF: the flake is --flake's (default .), the positionals inputs
      fi = filter (j: elemAt argv j == "--flake") (genList (j: j) (length argv));
      argv' = if fi == [ ] then argv else genList (j: elemAt argv (if j < head fi then j else j + 2)) (length argv - 2);
      q = storeParse { opts = [ ]; flags = [ ]; mode = null; name = null; paths = [ ]; } argv';
      sub = head q.paths;
      ref = refOf (if fi != [ ] then elemAt argv (head fi + 1) else if sub != "update" && length q.paths > 1 then elemAt q.paths 1 else ".");
      dir = if hasPrefix "path:" ref then head (match "path:([^?]*).*" ref) else ref;
      wanted = if sub == "update" then map (n: filter builtins.isString (split "/" n)) (tail q.paths) else [ ];
      lockT = seq src (ensureLock dir) (if sub != "update" then (_: false) else if wanted == [ ] then (_: true)
        else (qp: builtins.any (w: let k = length w; in length qp >= k && genList (i: elemAt qp i) k == w) wanted));
      esc = fromJSON "\"\\u001b\"";
      bold = s: "${esc}[1m${s}${esc}[0m";
      # the flake's source as fetched before its lock is written (Nix's lockFlake reads the tree first; the lock it
      # writes goes to the directory, not to that copy)
      lk = pathLock dir; src = builtins.deepSeq [ lk.src.narHash lk.src.lastModified (toString lk.src.outPath) ] lk.src; locked = lk.url;
      flake = seq lockT (builtins.getFlake dir);
      lockJ = lockJSON lockT;
      lock = dump2 "" lockJ;
      fingerprint = builtins.hashString "sha256" "path:${src.narHash};;${lock};lastModified=${toString src.lastModified}";
      desc = (import "${dir}/flake.nix").description or null;
      stamp = localStamp;
      json = { lastModified = src.lastModified; locked = { __final = true; lastModified = src.lastModified; narHash = src.narHash; path = dir; type = "path"; };
        locks = lockJ; original = { path = dir; type = "path"; }; originalUrl = "path:${dir}";
        path = toString src.outPath; resolved = { path = dir; type = "path"; }; resolvedUrl = "path:${dir}"; url = locked; inherit fingerprint; }
        // (if desc == null then { } else { description = desc; });
      inputsTree = n: pre: let ids = attrNames n.inputs; k = length ids; in concatStringsSep "" (genList (i:
        let id = elemAt ids i; e = n.inputs.${id}; lastOne = i == k - 1; c = if lastOne then treeLast else treeConn; in
        if e ? follows then "${pre}${c}${bold id} follows input '${concatStringsSep "/" e.follows}'\n"
        else "${pre}${c}${bold id}: ${builtins.flakeRefToString e.node.locked}${if e.node.locked ? lastModified then " (${utcStamp e.node.locked.lastModified})" else ""}\n"
          + inputsTree e.node "${pre}${if lastOne then treeNull else treeLine}") k);
      # archive --json: each input's source (follows left out), as Nix's traverse
      archived = n: mapAttrs (_: e: { inputs = archived e.node; path = builtins.unsafeDiscardStringContext (toString (builtins.fetchTree e.node.locked).outPath); })
        (builtins.removeAttrs n.inputs (filter (id: n.inputs.${id} ? follows) (attrNames n.inputs)));
      # nix flake show: Nix's tree (its hasContent and visit, for the output kinds a local flake has); a child's header is
      # Nix's ANSI_GREEN prefix, then the name in bold
      sys = builtins.currentSystem;
      treeConn = "├───"; treeLast = "└───"; treeLine = "│   "; treeNull = "    ";
      showNode = path: v: header: next:
        let
          p = concatStringsSep "." path; top = if path == [ ] then "" else head path; n = length path;
          note = "evaluating '${p}'...\n";
          # Nix's hasContent: an apps/checks/devShells/legacyPackages/packages set (depth 1-2) or a formatter/
          # nixosConfigurations/nixosModules/overlays set (depth 1) is shown only when something below it is
          content = path2: x: let t = head path2; k = length path2; in
            if (elem t [ "apps" "checks" "devShells" "legacyPackages" "packages" ] && (k == 1 || k == 2))
              || (k == 1 && elem t [ "formatter" "nixosConfigurations" "nixosModules" "overlays" ])
            then builtins.isAttrs x && builtins.any (nm: content (path2 ++ [ nm ]) x.${nm}) (attrNames x)
            else true;
          recurse = let names = filter (nm: content (path ++ [ nm ]) v.${nm}) (attrNames v); k = length names; in {
            out = "${header}\n" + concatStringsSep "" (genList (i: let nm = elemAt names i; last = i == k - 1; r = showNode (path ++ [ nm ]) v.${nm}
              "${esc}[32;1m${next}${if last then treeLast else treeConn}${esc}[0m${bold nm}" "${next}${if last then treeNull else treeLine}"; in r.out) k);
            err = note + concatStringsSep "" (map (nm: (showNode (path ++ [ nm ]) v.${nm} "" "").err) names); };
          leaf = text: { out = "${header}: ${text}\n"; err = note; };
          warning = s: "${esc}[35;1m${s}${esc}[0m";
          isDrv = x: builtins.isAttrs x && (x.type or null) == "derivation";
          drvLeaf = if isDrv v then leaf "${if (n == 2 && top == "devShell") || (n >= 2 && top == "devShells") then "development environment"
              else if (n == 3 && top == "checks") || top == "hydraJobs" then "derivation" else "package"} '${v.name}'"
            else { out = ""; err = note; };
        in
        if n == 0 || (n == 1 && elem top [ "defaultPackage" "devShell" "formatter" "nixosConfigurations" "nixosModules" "defaultApp" "templates" "overlays" ])
          || ((n == 1 || n == 2) && elem top [ "checks" "packages" "devShells" "apps" ]) then recurse
        else if (n == 2 && elem top [ "defaultPackage" "devShell" "formatter" ]) || (n == 3 && elem top [ "checks" "packages" "devShells" ]) then
          (if elemAt path 1 != sys then { out = "${header} ${warning "omitted"} (use '--all-systems' to show)\n"; err = note; } else drvLeaf)
        else if n > 0 && top == "hydraJobs" then (if isDrv v then drvLeaf else recurse)
        else if (n == 2 && top == "defaultApp") || (n == 3 && top == "apps") then leaf "app: ${bold (v.meta.description or "no description")}"
        else if (n == 1 && top == "defaultTemplate") || (n == 2 && top == "templates") then leaf "template: ${bold v.description}"
        else leaf (warning (if (n == 1 && top == "overlay") || (n == 2 && top == "overlays") then "Nixpkgs overlay"
          else if n == 2 && top == "nixosConfigurations" then "NixOS configuration"
          else if (n == 1 && top == "nixosModule") || (n == 2 && top == "nixosModules") then "NixOS module" else "unknown"));
      shown = showNode [ ] flake.outputs (bold locked) "";
      asJson = elem "--json" q.flags;
      prefetched = { hash = src.narHash; locked = { inherit (src) lastModified; path = dir; type = "path"; }; original = { path = dir; type = "path"; }; storePath = builtins.unsafeDiscardStringContext (toString src.outPath); };
    in
    if q.paths == [ ] then multiUsage "flake" [ "archive" "check" "clone" "info" "init" "lock" "metadata" "new" "prefetch-inputs" "prefetch" "show" "update" ]
    else if sub == "init" || sub == "new" then flakeInit sub argv
    else if !(elem sub [ "archive" "check" "clone" "info" "lock" "metadata" "prefetch" "prefetch-inputs" "show" "update" ]) then usageError "'${sub}' is not a recognised command"
    # clone: a path flake's tree copied to --dest (Nix's Input::clone; other kinds are git or mercurial clones)
    else if sub == "clone" then
      (let di = filter (j: elem (elemAt argv j) [ "--dest" "-f" ]) (genList (j: j) (length argv)); in
      if di == [ ] then say "" "error: missing flag '--dest'\n" 1
      else let dest = elemAt argv (head di + 1); to = if hasPrefix "/" dest then dest else "${toString cwd}/${dest}"; in
        seq (procRun { prog = "cp"; args = [ "-R" "--" dir to ]; }) "")
    else if !(builtins.pathExists "${dir}/flake.nix") then say "" "error: path '${dir}' does not contain a 'flake.nix'\n" 1
    else if sub == "metadata" || sub == "info" then
      (if sub == "info" then note "warning: 'nix flake info' is a deprecated alias for 'nix flake metadata'\n" else (x: x))
      (if elem "--json" q.flags then "${toJSON json}\n"
      else concatStringsSep "" [
        "${bold "Resolved URL:"}  path:${dir}\n" "${bold "Locked URL:"}    ${locked}\n"
        (if desc == null then "" else "${bold "Description:"}   ${desc}\n") "${bold "Path:"}          ${src.outPath}\n"
        "${bold "Last modified:"} ${stamp src.lastModified}\n" "${bold "Fingerprint:"}   ${fingerprint}\n"
        (if lockT.inputs == { } then "" else "${bold "Inputs:"}\n${inputsTree lockT ""}") ])
    else if sub == "show" then note shown.err shown.out
    # prefetch: the source in the store, its locked reference without the NAR hash (lazyFetch's), on stderr or --json
    else if sub == "prefetch" then
      (if asJson then "${toJSON prefetched}\n"
      else note (builtins.unsafeDiscardStringContext "Downloaded 'path:${dir}?lastModified=${toString src.lastModified}' to '${toString src.outPath}' (hash '${src.narHash}').\n") "")
    # archive: the flake's source (already in the store) and its inputs' (none here); --json shows them
    else if sub == "archive" then (if asJson && !(elem "--dry-run" q.flags) then "${toJSON { inputs = archived lockT; path = builtins.unsafeDiscardStringContext (toString src.outPath); }}\n" else "")
    else if sub == "lock" || sub == "update" then seq lockT "" # the lock made current above
    # prefetch-inputs: each locked input's source fetched (a node once), as Nix's: "fetching 'REF'..." for each
    else if sub == "prefetch-inputs" then
      let nodes = n: concatMap (id: let e = n.inputs.${id}; in if e ? follows then [ ] else [ e.node ] ++ nodes e.node) (attrNames n.inputs);
        uniqNodes = builtins.foldl' (acc: n: if elem n.locked (map (x: x.locked) acc) then acc else acc ++ [ n ]) [ ] (nodes lockT); in
      note (concatStringsSep "" (map (n: seq (builtins.fetchTree n.locked).outPath "fetching '${builtins.flakeRefToString n.locked}'...\n") uniqNodes)) ""
    else seq lockT (flakeCheck q dir);

  # nix flake check, Nix 2.35.4's (src/nix/flake.cc's CmdFlakeCheck) for a flake without inputs: "evaluating flake", each
  # output in the order Nix's symbols have (their first appearance in flake.nix, as its parser interns them), checked
  # by its kind (derivations: their .drv; apps; overlays; NixOS modules; templates; Hydra jobs; known community
  # outputs unchecked; anything else "unknown flake output"), systems other than this one omitted (--all-systems:
  # every one); then, unless --no-build, the local system's checks not yet valid built ("running N flake checks").
  # An error stops it as Nix's reportError does without --keep-going (its trace frames left out: no positions here).
  flakeCheck = q: dir:
    let
      flake = builtins.getFlake dir;
      out = flake.outputs;
      text = readFile "${dir}/flake.nix";
      sys = builtins.currentSystem;
      allSystems = elem "--all-systems" q.flags;
      build = !(elem "--no-build" q.flags);
      ident = "[^A-Za-z0-9_'-]";
      firstAt = n: let parts = split "(^|${ident})${replaceStrings [ "." "+" ] [ "\\." "\\+" ] n}(${ident}|$)" text; in
        if length parts == 1 then 1000000000 else builtins.stringLength (head parts);
      ordered = set: builtins.sort (a: b: let x = firstAt a; y = firstAt b; in if x == y then a < b else x < y) (attrNames set);
      isDrv = x: builtins.isAttrs x && (x.type or null) == "derivation";
      line = s: "${s}\n";
      fail = msgs: e: { lines = msgs; error = e; };
      # Nix's code frame (libutil's printCodeLines): "at FILE:L:C:", the line before, the line, a caret under the
      # column, the line after; numbers right-aligned in 5, an empty line without the space after its bar
      frame = what: pos:
        let
          ls = filter builtins.isString (split "\n" (readFile pos.file));
          row = i: let t = elemAt ls (i - 1); n = toString i; in
            "        ${substring 0 (5 - builtins.stringLength n) "     "}${n}|${if t == "" then "" else " ${t}"}\n";
        in "       … ${what}\n" + (if isNull pos then "\n" else "         at ${real pos.file}:${toString pos.line}:${toString pos.column}:\n"
          + (if pos.line > 1 then row (pos.line - 1) else "") + row pos.line
          + "             |${concatStringsSep "" (genList (_: " ") pos.column)}^\n"
          + (if pos.line < length ls then row (pos.line + 1) else "") + "\n");
      # one entry: its lines, and a check derivation to build, or an error that stops the run
      drv = path: v: let t = builtins.tryEval (isDrv v); in
        if !t.success || !t.value then fail [ (line "checking derivation ${path}...") ] "flake attribute '${path}' is not a derivation" // { what = "while checking the derivation '${path}'"; }
        else { lines = [ (line "checking derivation ${path}...") (line "derivation evaluated to ${builtins.unsafeDiscardStringContext v.drvPath}") ]; drvs = [ v.drvPath ]; };
      app = path: v:
        let has = n: builtins.isAttrs v && v ? ${n}; bad = filter (n: !(elem n [ "type" "program" "meta" ])) (attrNames v); in
        if !(has "type") then fail [ (line "checking app '${path}'...") ] "app '${path}' lacks attribute 'type'"
        else if !(has "program") then fail [ (line "checking app '${path}'...") ] "app '${path}' lacks attribute 'program'"
        else if bad != [ ] then fail [ (line "checking app '${path}'...") ] "app '${path}' has unsupported attribute '${head bad}'"
        else { lines = [ (line "checking app '${path}'...") ] ++ (if !(has "meta") then [ (line "warning: app '${path}' lacks attribute 'meta'") ]
          else if !(v.meta ? description) then [ (line "warning: app '${path}' lacks attribute 'meta.description'") ] else [ ]); };
      overlay = path: v:
        let a = builtins.functionArgs v; in
        if !(builtins.isFunction v) then fail [ (line "checking overlay '${path}'...") ] "overlay is not a function, but ${builtins.typeOf v} instead"
        else if a != { } then fail [ (line "checking overlay '${path}'...") ] "overlay does not take an argument named 'final'"
        else { lines = [ (line "checking overlay '${path}'...") ]; };
      module = path: v: seq v { lines = [ (line "checking NixOS module '${path}'...") ]; };
      template = path: v:
        let bad = filter (n: !(elem n [ "path" "description" "welcomeText" ])) (attrNames v); in
        if !(v ? path) then fail [ (line "checking template '${path}'...") ] "template '${path}' lacks attribute 'path'"
        else if !(builtins.pathExists v.path) then fail [ (line "checking template '${path}'...") ] "template '${path}' refers to a non-existent path '${toString v.path}'"
        else if !(v ? description) then fail [ (line "checking template '${path}'...") ] "template '${path}' lacks attribute 'description'"
        else if bad != [ ] then fail [ (line "checking template '${path}'...") ] "template '${path}' has unsupported attribute '${head bad}'"
        else { lines = [ (line "checking template '${path}'...") ]; };
      # per system, the local one (or every one with --all-systems); a name without '-' is not a system
      perSystem = name: set: f:
        map (sy: if builtins.match ".*-.*" sy == null then fail [ ] "'${sy}' is not a valid system type"
          else if allSystems || sy == sys then f sy set.${sy} else { lines = [ ]; omitted = [ sy ]; }) (ordered set);
      # an entry's error positioned at its attribute (as Nix's attr2.pos)
      at = set: n: e: if e ? error then e // { pos = builtins.unsafeGetAttrPos n set; } else e;
      each2 = name: f: set: perSystem name set (sy: v: { sub = map (n: at v n (f "${name}.${sy}.${n}" v.${n})) (ordered v); });
      each1 = name: f: set: perSystem name set (sy: v: at set sy (f "${name}.${sy}" v));
      named = name: f: set: map (n: at set n (f "${name}.${n}" set.${n})) (ordered set);
      deprecated = { defaultPackage = "packages.<system>.default"; defaultApp = "apps.<system>.default"; defaultTemplate = "templates.default";
        defaultBundler = "bundlers.<system>.default"; overlay = "overlays.default"; devShell = "devShells.<system>.default"; nixosModule = "nixosModules.default"; };
      known = [ "lib" "darwinConfigurations" "darwinModules" "flakeModule" "flakeModules" "herculesCI" "homeConfigurations" "homeModule" "homeModules" "nixopsConfigurations" ];
      output = name: v:
        let
          warn = if deprecated ? ${name} then [ (line "warning: flake output attribute '${name}' is deprecated; use '${deprecated.${name}}' instead") ] else [ ];
          parts =
            if name == "checks" then each2 name (p: x: (drv p x) // { check = true; }) v
            else if name == "packages" || name == "devShells" then each2 name drv v
            else if name == "formatter" || name == "defaultPackage" || name == "devShell" then each1 name drv v
            else if name == "apps" then each2 name app v
            else if name == "defaultApp" then each1 name app v
            else if name == "legacyPackages" then perSystem name v (sy: x: { lines = [ ]; })
            else if name == "overlay" then [ (overlay name v) ]
            else if name == "overlays" then named name overlay v
            else if name == "nixosModule" then [ (module name v) ]
            else if name == "nixosModules" then named name module v
            else if name == "defaultTemplate" then [ (template name v) ]
            else if name == "templates" then named name template v
            else if elem name known then [ ]
            else [ { lines = [ (line "warning: unknown flake output '${name}'") ]; } ];
          flat = concatMap (x: if x ? sub then x.sub else [ x ]) parts;
        in { inherit warn flat; };
      # the run: outputs in order, each one's entries, until the first error (an entry's own lines before it)
      run = builtins.foldl' (acc: o: if acc ? error then acc else
          builtins.foldl' (a: e: if a ? error then a else
            { lines = a.lines ++ (e.lines or [ ]); omitted = a.omitted ++ (e.omitted or [ ]); checks = a.checks ++ (if (e.check or false) && e ? drvs then e.drvs else [ ]); }
            // (if e ? error then { error = frame "while checking flake output '${o.name}'" (builtins.unsafeGetAttrPos o.name out)
                + (if e ? what then frame e.what (e.pos or null) else "") + "       error: ${e.error}"; } else { }))
            (acc // { lines = acc.lines ++ [ (line "checking flake output '${o.name}'...") ] ++ o.warn; }) o.flat)
        { lines = [ (line "evaluating flake...") ]; omitted = [ ]; checks = [ ]; }
        (map (n: output n out.${n} // { name = n; }) (ordered out));
      toBuild = filter (d: !(builtins.all (o: builtins.pathExists (real (builtins.unsafeDiscardStringContext o))) (outsOf d))) run.checks;
      outsOf = d: let p = builtins.unsafeDiscardStringContext d; r = (fromJSON (builtins.storeDerivation p)).${p}; in map (n: r.outputs.${n}.path) (attrNames r.outputs);
      built = if build && run.checks != [ ] then [ (line "running ${toString (length toBuild)} flake checks...") ] else [ ];
      # built as Nix's buildPathsWithResults: none of nix-store -r's own lines (its stderr dropped)
      buildIt = if build && toBuild != [ ] then procRun { prog = "sh"; args = [ "-c" "exec \"$0\" \"$@\" 2>/dev/null" self "store" ] ++ q.opts ++ [ "-r" ] ++ map builtins.unsafeDiscardStringContext toBuild; } else null;
      omitted = uniq run.omitted;
      tail' = if omitted == [ ] then "" else "warning: The check omitted these incompatible systems: ${concatStringsSep ", " omitted}\nUse '--all-systems' to check all.\n";
    in
    if run ? error then say "" "${concatStringsSep "" run.lines}error:\n${run.error}\n" 1
    else seq (concatStringsSep "" built) (seq buildIt (note "${concatStringsSep "" (run.lines ++ built)}all checks passed!\n${tail'}" ""));

  # nix flake init / new: Nix 2.35.4's CmdFlakeInitCommon.  The template (-t REF#NAME, by default `templates`:
  # templates.NAME or NAME, without one templates.default or defaultTemplate) is its `path`, copied into the directory
  # (init: here; new: DEST, made): each entry by name, a directory into one, a file or link written unless something
  # is there ("skipping identical file", or "refusing to overwrite" and a conflict), "wrote: \"PATH\"" for each; files
  # get git add -N where the directory is a git work tree; then the welcomeText as Nix renders Markdown to a terminal
  # (here: headings, paragraphs, lists, emphasis, code and links); conflicts end it with an error.
  renderMd = text:
    let
      ls = filter builtins.isString (split "\n" text);
      inl = t: let
          a = builtins.replaceStrings [ "**" "__" "`" ] [ "" "" "" ] t;
          links = split "[[]([^]]*)[]][(]([^)]*)[)]" a;
          b = concatStringsSep "" (map (x: if builtins.isList x then "${elemAt x 0} ${elemAt x 1}" else x) links);
        in concatStringsSep "" (map (x: if builtins.isList x then "${toString (elemAt x 0)}${elemAt x 1}" else x) (split "(^|[^A-Za-z0-9])[*_]([^*_]+)[*_]" b));
      kind = l: if match "#[^#].*" l != null then "h1" else if match "##+ .*" l != null then "h" else if match "[-*+] .*" l != null then "li" else if match "[[:space:]]*" l != null then "blank" else "p";
      step = acc: l:
        let k = kind l; cur = acc.cur; in
        if k == "blank" then acc // { blocks = acc.blocks ++ (if cur == null then [ ] else [ cur ]); cur = null; }
        else if k == "h1" then acc // { blocks = acc.blocks ++ (if cur == null then [ ] else [ cur ]) ++ [ (inl (head (match "#[[:space:]]*(.*)" l))) ]; cur = null; }
        else if k == "h" then acc // { blocks = acc.blocks ++ (if cur == null then [ ] else [ cur ]) ++ [ l ]; cur = null; }
        else if k == "li" then acc // { cur = (if cur != null && acc.list then "${cur}\n" else "") + "  · ${inl (substring 2 (builtins.stringLength l) l)} "; list = true;
          blocks = acc.blocks ++ (if cur != null && !acc.list then [ cur ] else [ ]); }
        else acc // { cur = if cur != null && !acc.list then "${cur} ${inl l}" else inl l; list = false;
          blocks = acc.blocks ++ (if cur != null && acc.list then [ cur ] else [ ]); };
      done = builtins.foldl' step { blocks = [ ]; cur = null; list = false; } ls;
    in concatStringsSep "\n\n" (done.blocks ++ (if done.cur == null then [ ] else [ done.cur ])) + "\n";
  flakeInit = sub: argv:
    let
      tIdx = filter (j: elem (elemAt argv j) [ "-t" "--template" ]) (genList (j: j) (length argv));
      tUrl = if tIdx == [ ] then "templates" else elemAt argv (head tIdx + 1);
      rest = filter (j: !(elem j (tIdx ++ map (x: x + 1) tIdx)) && j > 0 && !(hasPrefix "-" (elemAt argv j))) (genList (j: j) (length argv));
      dest = if sub == "init" then "." else if rest == [ ] then usageError "more arguments are required" else elemAt argv (head rest);
      destAbs = if dest == "." then toString cwd else if hasPrefix "/" dest then dest else "${toString cwd}/${dest}";
      m = match "([^#]*)#?(.*)" tUrl;
      r = refOf (head m); frag = elemAt m 1;
      cands = if frag == "" then [ "templates.default" "defaultTemplate" ] else [ "templates.${frag}" frag ];
      flake = builtins.getFlake r;
      comps = a: filter builtins.isString (split "\\." a);
      at = v: ps: if ps == [ ] then { value = v; } else if builtins.isAttrs v && v ? ${head ps} then at v.${head ps} (tail ps) else null;
      found = filter (c: !isNull c.at) (map (c: { inherit c; at = at flake.outputs (comps c); }) cands);
      tpl = (head found).at.value;
      quoted = map (c: "'${c}'") cands;
      tplDir = toString tpl.path;
      # the walk: one result per entry, in name order, directories first made
      copy = from: to: concatMap (n:
        let
          f = "${from}/${n}"; t = "${to}/${n}"; st = fsLstat (real f); there = fsLstat t;
          conflict = { err = "refusing to overwrite existing file \"${t}\"\n please merge it manually with '${real f}'\n"; conflict = 1; };
        in
        if st.type == "directory" then seq (fsMkdir t) (copy f t)
        else if st.type == "symlink" then
          [ (if !isNull there then (if !isNull there.target && there.target == st.target then { err = "skipping identical file: ${real f}\n"; } else conflict)
            else seq (fsSymlink { target = st.target; link = t; }) { err = "wrote: \"${t}\"\n"; wrote = t; }) ]
        else [ (if !isNull there then (if readFile t == readFile (real f) then { err = "skipping identical file: ${real f}\n"; } else conflict)
            else seq (fsWrite { path = t; text = readFile (real f); }) { err = "wrote: \"${t}\"\n"; wrote = t; }) ]) (attrNames (readDir (real from)));
      results = seq (fsMkdir destAbs) (copy tplDir destAbs);
      wrote = concatMap (x: if x ? wrote then [ x.wrote ] else [ ]) results;
      git = if wrote != [ ] && pathExists "${destAbs}/.git" then procRun { prog = "git"; args = [ "-C" destAbs "add" "--intent-to-add" "--force" "--" ] ++ wrote; } else null;
      conflicts = builtins.foldl' (a: x: a + (x.conflict or 0)) 0 results;
      welcome = if tpl ? welcomeText then "\n\n${renderMd tpl.welcomeText}\n" else "";
      log = concatStringsSep "" (map (x: x.err) results) + welcome;
    in
    if found == [ ] then say "" "error: flake '${if hasPrefix "/" r then "path:${r}" else r}' does not provide attribute ${if length quoted == 1 then head quoted else "${concatStringsSep ", " (init quoted)} or ${elemAt quoted (length quoted - 1)}"}\n" 1
    else seq git (if conflicts > 0 then say "" "${log}error: encountered ${toString conflicts} conflicts - see above\n" 1 else note log "");

  # nix why-depends P D, as Nix's: P's closure; each path's distance to D (Dijkstra over the reversed references, by the
  # order the paths sort in); from P, the edges toward D, nearest first: one path (the first, nearest) unless --all.
  # --precise: before each edge, the files of the node that hold the reference (Nix's "%s: …%s…" with 32 bytes of
  # context either side and the hash part in colour; a link's target in full), and each node printed as "→ P".
  whyDepends = q: pkg: dep:
    let
      all = builtins.elem "--all" q.flags;
      precise = builtins.elem "--precise" q.flags;
      esc = fromJSON "\"\\u001b\"";
      closure = lines (runSelf ([ "store" ] ++ q.opts ++ [ "-q" "-R" pkg ]));
      refs = p: filter (r: r != p || pkg == dep) (builtins.storeInfo p).references;
      inClosure = builtins.listToAttrs (map (p: { name = p; value = true; }) closure);
      # distance of each path to dep, by breadth over the reversed graph (each edge 1, as Nix's Dijkstra with unit weights)
      rrefs = foldl' (acc: p: foldl' (a: r: a // { ${r} = (a.${r} or [ ]) ++ [ p ]; }) acc (builtins.storeInfo p).references) { } closure;
      bfs = dist: frontier: d:
        if frontier == [ ] then dist
        else let next = filter (p: !(dist ? ${p})) (builtins.concatMap (p: rrefs.${p} or [ ]) frontier);
                 uniq = builtins.attrNames (builtins.listToAttrs (map (p: { name = p; value = true; }) next)); in
          bfs (dist // builtins.listToAttrs (map (p: { name = p; value = d + 1; }) uniq)) uniq (d + 1);
      dist = bfs { ${dep} = 0; } [ dep ] 0;
      hashOf = p: substring (builtins.stringLength builtins.storeDir + 1) 32 p;
      grey = "${esc}[38;5;244m";
      treeConn = "├───"; treeLast = "└───"; treeLine = "│   "; treeNull = "    ";
      # the files of node p that hold the hash of each of hs: { HASH = [ "FILE: …context…" ]; }
      hits = p: hs:
        let
          real = builtins.storeReal p;
          walk = rel: let s = builtins.fsLstat "${real}${rel}"; in
            if s.type == "directory" then builtins.concatMap (n: walk "${rel}/${n}") (builtins.attrNames (readDir "${real}${rel}"))
            else [ { inherit rel; inherit (s) type target; } ];
          files = walk "";
          show = f: if f.rel == "" then "/" else substring 1 (builtins.stringLength f.rel) f.rel;
          colour = h: if h == hashOf dep then "32" else "34";
          found = h: builtins.concatMap (f:
            if f.type == "regular" then
              let c = readFile "${real}${f.rel}"; m = builtins.split h c; in
              if builtins.length m < 2 then [ ] else
                let before = head m; pos = builtins.stringLength before; from = if pos >= 32 then pos - 32 else 0;
                    seg = substring from (pos - from) c; after = substring (pos + 32) 32 c;
                    printable = s: builtins.replaceStrings [ "\n" "\t" "\r" ] [ "." "." "." ] s;
                in [ "${show f}: …${printable seg}${esc}[${colour h};1m${h}${esc}[0m${printable after}…" ]
            else if f.type == "symlink" && builtins.match ".*${h}.*" f.target != null then
              let m = builtins.split h f.target; in [ "${show f} -> ${head m}${esc}[${colour h};1m${h}${esc}[0m${elemAt m 2}" ]
            else [ ]) files;
        in builtins.listToAttrs (map (h: { name = h; value = found h; }) hs);
      # the lines of node p, printed with firstPad / tailPad; visited: the nodes already shown (--precise) or whose edges were
      # printed; bail: dep reached without --all.  Returns { out; visited; bail; }.
      printNode = st: p: firstPad: tailPad:
        let
          head1 = if precise then "${firstPad}${if st.visited ? ${p} then grey else ""}${if firstPad != "" then "→ " else ""}${p}${esc}[0m\n" else "";
          st0 = st // { out = st.out + head1; };
        in
        if p == dep && !all && pkg != dep then st0 // { bail = true; }
        else if st0.visited ? ${p} then st0
        else
          let
            st1 = if precise then st0 // { visited = st0.visited // { ${p} = true; }; } else st0;
            near = builtins.sort (a: b: dist.${a} < dist.${b} || (dist.${a} == dist.${b} && a < b))
              (filter (r: inClosure ? ${r} && dist ? ${r}) (refs p));
            hs = if precise then hits p (map hashOf near) else { };
            step = acc: i:
              if acc.bail then acc
              else
                let
                  r = elemAt near i; isLast = i == length near - 1; last = if all then isLast else true;
                  hl = hs.${hashOf r} or [ ];
                  hitLines = concatStringsSep "" (genList (k: "${tailPad}${if k == 0 then (if last then treeLast else treeConn) else (if last then treeNull else treeLine)}${elemAt hl k}\n")
                    (if all then length hl else (if hl == [ ] then 0 else 1)));
                  edge = if precise then "" else "${firstPad}${if acc.visited ? ${r} then grey else ""}${if last then treeLast else treeConn}${r}${esc}[0m\n";
                  acc1 = acc // { out = acc.out + hitLines + edge; visited = if precise then acc.visited else acc.visited // { ${p} = true; }; };
                  pad = tailPad + (if last then treeNull else treeLine);
                in printNode acc1 r pad pad;
          in foldl' step st1 (genList (i: i) (length near));
    in
    if !(inClosure ? ${dep}) then say "" "'${pkg}' does not depend on '${dep}'\n" 0
    else (printNode { out = if precise then "" else "${pkg}\n"; visited = { }; bail = false; } pkg "" "").out;

  # -- nix nar: Nix 2.35.4's (src/nix/nar.cc, cat.cc, ls.cc, dump-path.cc) ---------------------------------------------
  # pack writes a path's NAR (nix-store --dump); cat and ls read the NAR restored into a scratch directory.  A regular
  # file's narOffset (ls --json) is where its contents start in the NAR, from the format's sizes: each string 8 bytes of
  # length and its bytes padded to 8; a node "(" "type" T ... ")"; a directory's entries "entry" "(" "name" N "node" X ")"
  narCommand = argv:
    let
      q = storeParse { opts = [ ]; flags = [ ]; mode = null; name = null; paths = [ ]; } argv;
      sub = if q.paths == [ ] then null else head q.paths;
      ps = if q.paths == [ ] then [ ] else tail q.paths;
      has = fs: builtins.any (f: elem f q.flags) fs;
      args = n: if length ps < n then usageError "more arguments are required" else if length ps > n then usageError "unexpected argument '${elemAt ps n}'" else ps;
      abs = p: if hasPrefix "/" p then p else "${toString cwd}/${p}";
      comps = p: foldl' (acc: c: if c == "" || c == "." then acc else if c == ".." then (if acc == [ ] then [ ] else genList (elemAt acc) (length acc - 1)) else acc ++ [ c ]) [ ] (filter builtins.isString (split "/" p));
      canon = p: "/${concatStringsSep "/" (comps p)}"; # Nix's CanonPath
      str = n: 8 + (n + 7) / 8 * 8;
      entry = d: n: 80 + str (builtins.stringLength n) + nodeSize "${d}/${n}"; # an entry's bytes, its node's included
      nodeSize = p: let s = fsLstat p; in
        if s.type == "regular" then 80 + (if s.executable then 32 else 0) + str s.size
        else if s.type == "symlink" then 80 + str (builtins.stringLength s.target)
        else 72 + foldl' (a: n: a + entry p n) 0 (attrNames (readDir p));
      # the node at path components cs below directory d (its node at offset off): where its own node starts
      offsetOf = d: off: cs: if cs == [ ] then off else
        let c = head cs; in offsetOf "${d}/${c}" (foldl' (a: n: a + entry d n) (off + 56) (filter (n: n < c) (attrNames (readDir d))) + 64 + str (builtins.stringLength c)) (tail cs);
      listing = deep: p: off: let s = fsLstat p; in
        if s.type == "regular" then { type = "regular"; inherit (s) size executable; narOffset = off + 72 + (if s.executable then 32 else 0); }
        else if s.type == "symlink" then { type = "symlink"; inherit (s) target; }
        else { type = "directory"; entries = (foldl' (acc: n: { at = acc.at + entry p n; set = acc.set // { ${n} = if deep then listing true "${p}/${n}" (acc.at + 64 + str (builtins.stringLength n)) else { }; }; })
          { at = off + 56; set = { }; } (attrNames (readDir p))).set; };
      # Nix's MixLs.listText: a directory's entries (with -d the directory itself) as "./NAME", -l as "%s %20d %s", -R down
      fileLines = p: rel: let s = fsLstat p; in
        [ (if has [ "-l" "--long" ] then "${if s.type == "directory" then "dr-xr-xr-x" else if s.type == "symlink" then "lrwxrwxrwx" else if s.executable then "-r-xr-xr-x" else "-r--r--r--"} ${pad 20 (toString s.size)} ${rel}${if s.type == "symlink" then " -> ${s.target}" else ""}" else rel) ]
        ++ (if has [ "-R" "--recursive" ] && s.type == "directory" then textLines p rel false else [ ]);
      textLines = p: rel: showDir: if (fsLstat p).type == "directory" && !showDir then concatMap (n: fileLines "${p}/${n}" "${rel}/${n}") (attrNames (readDir p)) else fileLines p rel;
      # the NAR restored, the answer made from it, the scratch removed, then the answer given
      fromNar = nar: f:
        let
          tmp = head (lines (procRun { prog = "mktemp"; args = [ "-d" ]; }).stdout);
          r = if isNull (fsLstat (abs nar)) then { err = "error: opening NAR file \"${nar}\": No such file or directory\n"; }
            else let x = procRun { prog = "sh"; args = [ "-c" "exec \"$0\" store --restore \"$1\" < \"$2\"" self "${tmp}/r" (abs nar) ]; }; in
              if x.status != 0 then { err = ""; } else f "${tmp}/r";
        in deepSeq r (seq (builtins.fsUnlink tmp) (if r ? err then say "" r.err 1 else note (r.note or "") (r.out or "")));
      at = root: p: "${root}${let c = canon p; in if c == "/" then "" else c}";
    in
    if isNull sub then multiUsage "nar" [ "cat" "dump-path" "ls" "pack" ]
    else if sub == "pack" || sub == "dump-path" then
      let x = abs (head (args 1)); in
      seq (if sub == "dump-path" then note "warning: 'nix nar dump-path' is a deprecated alias for 'nix nar pack'\n" null else null)
        (if isNull (fsLstat x) then say "" "error: opening file \"${x}\": No such file or directory\n" 1 else procExec { prog = self; args = withSettings [ "store" "--dump" x ]; })
    else if sub == "cat" then
      let a = args 2; in fromNar (head a) (root: let s = fsLstat (at root (elemAt a 1)); in
        if !isNull s && s.type == "regular" then { out = readFile (at root (elemAt a 1)); } else { err = "error: NAR does not contain regular file '${canon (elemAt a 1)}'\n"; })
    else if sub == "ls" then
      let a = args 2; c = comps (elemAt a 1); in
      if has [ "--json" ] && has [ "-d" "--directory" ] then usageError "'--directory' is useless with '--json'"
      else fromNar (head a) (root: let p = at root (elemAt a 1); s = fsLstat p; in
        if isNull s then { err = "error: path '«unknown»${canon (elemAt a 1)}' does not exist\n"; }
        else if has [ "--json" ] then { out = "${toJSON (listing (has [ "-R" "--recursive" ]) p (offsetOf root 24 c))}\n"; }
        else { out = concatStringsSep "" (map (l: "${l}\n") (textLines p (if s.type == "directory" then "." else if c == [ ] then "" else elemAt c (length c - 1)) (has [ "-d" "--directory" ]))); })
    else usageError "'${sub}' is not a recognised command";

  # -- develop, print-dev-env: Nix 2.35.4's (src/nix/develop.cc, get-env.sh) ------------------------------------------
  # A derivation's build environment as Nix's getDerivationEnvironment makes it: the derivation remade with get-env.sh
  # (<nix/get-env.sh>, added as Nix adds it) its builder's one argument (storeEnvDerivation; a structured derivation's
  # attributes without outputChecks), built, the first non-empty output read (BuildEnvironment's JSON).
  # print-dev-env prints it (--json) or the shell code makeRcScript makes of it; develop runs bash on that code with
  # -c's command or --phase's phase, else interactively.  The installable's defaults are devShells.SYSTEM.default and
  # devShell.SYSTEM before a package's, its prefix devShells.SYSTEM. before packages'.
  devEnv = cmd: rest:
    let
      p = parsed cmd rest;
      i = head (installablesOf p);
      json = elem "--json" p.kept;
      d = (import <nix/installable.nix>) ({ inherit (i) ref; dev = true; } // (if i.attr == "" then { } else { inherit (i) attr; }));
      drvPath = builtins.unsafeDiscardStringContext d.drvPath;
      drv = (fromJSON (builtins.storeDerivation drvPath)).${drvPath};
      sa = drv.env.__json or null;
      script = builtins.unsafeDiscardStringContext (builtins.toFile "get-env.sh" (readFile <nix/get-env.sh>));
      envDrv = builtins.storeEnvDerivation ({ drv = drvPath; inherit script; }
        // (if isNull sa then { } else { json = toJSON (removeAttrs (fromJSON sa) [ "outputChecks" ]); }));
      # built (from the caches what they hold of it first), each output in name order; the environment the first non-empty
      outPaths = seq ((substituter p.noSubstitute).ensure envDrv) (lines (runSelf ([ "store" "--nix-cli" "--nix-env" ] ++ storeOpts p ++ [ "-r" envDrv ])));
      outPath = let full = filter (o: (fsLstat (storeReal o)).size > 0) outPaths; in
        if full == [ ] then say "" "error: get-env.sh failed to produce an environment\n" 1 else head full;
      env = fromJSON (builtins.unsafeDiscardStringContext (readFile (storeReal outPath)));
      vars = removeAttrs env.variables (filter (n: !(elem env.variables.${n}.type [ "var" "exported" "array" "associative" ])) (attrNames env.variables));
      envJSON = { inherit (env) bashFunctions; variables = vars; } // (if env ? structuredAttrs then { structuredAttrs = { inherit (env.structuredAttrs) ".attrs.json" ".attrs.sh"; }; } else { });
      # Nix's makeRcScript: PATH and XDG_DATA_DIRS kept after the environment's, its variables but those Nix ignores
      # (escapeShellArgAlways), its functions, a temporary NIX_BUILD_TOP; the outputs' paths then OUT_DIR/NAME and, with
      # structured attributes, the .attrs files TMP's, in each rewrite's turn (by the path rewritten)
      esc = s: "'${replaceStrings [ "'" ] [ "'\\''" ] s}'";
      ignored = [ "BASHOPTS" "HOME" "NIX_BUILD_TOP" "NIX_ENFORCE_PURITY" "NIX_LOG_FD" "NIX_REMOTE" "PPID" "SHELLOPTS" "SSL_CERT_FILE" "TEMP" "TEMPDIR" "TERM" "TMP" "TMPDIR" "TZ" "UID" ];
      saved = [ "PATH" "XDG_DATA_DIRS" ];
      rcScript = tmp:
        let
          bash = concatStringsSep "" (map (n: let v = vars.${n}; in
              if elem n ignored then ""
              else if v.type == "array" then "declare -a ${n}=(${concatStringsSep "" (map (s: "${esc s} ") v.value)})\n"
              else if v.type == "associative" then "declare -A ${n}=(${concatStringsSep "" (map (k: "[${esc k}]=${esc v.value.${k}} ") (attrNames v.value))})\n"
              else "${n}=${esc v.value}\n${if v.type == "exported" then "export ${n}\n" else ""}") (attrNames vars))
            + concatStringsSep "" (map (n: "${n} ()\n{\n${env.bashFunctions.${n}}}\n") (attrNames env.bashFunctions));
          text = "unset shellHook\n" + concatStringsSep "" (map (v: "${v}=\${${v}:-}\nnix_saved_${v}=\"\$${v}\"\n") saved) + bash
            + concatStringsSep "" (map (v: "${v}=\"\$${v}\${nix_saved_${v}:+:$nix_saved_${v}}\"\n") saved)
            + "export NIX_BUILD_TOP=\"$(mktemp -d -t nix-shell.XXXXXX)\"\n" + concatStringsSep "" (map (v: "export ${v}=\"$NIX_BUILD_TOP\"\n") [ "TMP" "TMPDIR" "TEMP" "TEMPDIR" ])
            + "eval \"\${shellHook:-}\"\n";
          outs = vars.outputs or (say "" "error: derivation does not have an 'outputs' attribute\n" 1);
          names = if outs.type == "array" then outs.value else if outs.type == "associative" then attrNames outs.value
            else filter (w: builtins.isString w && w != "") (split "[ \t\n\r]+" outs.value);
          rewrites = builtins.listToAttrs (map (n: { name = if env ? structuredAttrs then outs.value.${n} else vars.${n}.value; value = "${toString cwd}/outputs/${n}"; }) names)
            // (if env ? structuredAttrs then builtins.listToAttrs (map (x: { name = vars."NIX_ATTRS_${x}_FILE".value; value = "${tmp}/.attrs.${if x == "SH" then "sh" else "json"}"; }) [ "SH" "JSON" ]) else { });
        in
        seq (if env ? structuredAttrs then seqAll [ (fsWrite { path = "${tmp}/.attrs.sh"; text = env.structuredAttrs.".attrs.sh"; }) (fsWrite { path = "${tmp}/.attrs.json"; text = env.structuredAttrs.".attrs.json"; }) ] else null)
          (foldl' (s: k: replaceStrings [ k ] [ rewrites.${k} ] s) text (attrNames rewrites));
      tmpRoot = let t = getEnv "TMPDIR"; in if t == "" then "/tmp" else t;
      mktemp = a: head (lines (procRun { prog = "mktemp"; args = a; }).stdout);
      # --profile: the environment the profile's next version (Nix's updateProfile)
      profiled = if isNull p.profile then null else
        let path = absPath p.profile; in switchVersion (storeOpts p) ({ inherit path; dir = builtins.dirOf path; name = baseNameOf path; } // generationsOf (builtins.dirOf path) (baseNameOf path)) outPath;
      printDevEnv = if json then "${toJSON envJSON}\n" else let tmp = mktemp [ "-d" "${tmpRoot}/nix-dev-env-XXXXXX" ]; s = rcScript tmp; in seq s (seq (builtins.fsUnlink tmp) "${s}\n");
      # develop: the script's end as Nix's run makes it, then bash: nixpkgs#bashInteractive's when the flake's nixpkgs input
      # (else the registries' nixpkgs) gives one, else `bash` by PATH; with a phase in the flake's directory
      develop =
        let
          rc = mktemp [ "${tmpRoot}/nix-shell.XXXXXX" ];
          base = rcScript (mktemp [ "-d" "${tmpRoot}/nix-develop-XXXXXX" ]) + "command rm -f '${rc}'\n";
          src = let r = i.ref; m = match "(path:|git\\+file://)?(/[^?]*).*" r; in if isNull m then null else elemAt m 1;
          body = if !isNull p.phase then
              (if !isNull p.command then usageError "you cannot use both '--command' and '--phase'"
              else base + "foundMakefile=1\nif declare -f runPhase >/dev/null; then\n  runPhase ${p.phase}Phase\nelse\n  runHook ${p.phase}Phase\nfi\n")
            else if !isNull p.command then base + "exec ${concatStringsSep " " (map esc p.command)}\n"
            else "[ -n \"$PS1\" ] && [ -e ~/.bashrc ] && source ~/.bashrc;\nshopt -u expand_aliases\n" + base + "\nshopt -s expand_aliases\n";
          flakeSrc = (builtins.getFlake i.ref).outPath;
          lock = let f = "${flakeSrc}/flake.lock"; in if pathExists f then fromJSON (readFile f) else null;
          lockedNixpkgs = let n = if isNull lock then null else lock.nodes.${lock.root}.inputs.nixpkgs or null; in
            if builtins.isString n then builtins.flakeRefToString (removeAttrs lock.nodes.${n}.locked [ "__final" ]) else null;
          registered = resolveRef (readRegistry userRegistry) (builtins.parseFlakeRef "flake:nixpkgs");
          nixpkgs = if !isNull lockedNixpkgs then lockedNixpkgs else if registered.type == "indirect" then null else showRef registered;
          built = if isNull nixpkgs then null else
            let sys = builtins.currentSystem; r = procRun { prog = "sh"; args = [ "-c" "exec \"$0\" \"$@\" 2>/dev/null" self "build" "--nix-cli" "--no-out-link" "--print-out-paths" ] ++ storeOpts p ++ [ "-E"
                "let f = builtins.getFlake ${quote nixpkgs}; in f.legacyPackages.${quote sys}.bashInteractive or f.bashInteractive" ]; }; in
            if r.status != 0 then null else head (filter (o: pathExists (storeReal "${o}/bin/bash")) (lines r.stdout ++ [ null ]));
          shell = if isNull built then "bash" else "${built}/bin/bash";
          ignoredError = if isNull nixpkgs then "error (ignored): cannot find flake 'flake:nixpkgs' in the flake registries\n"
            else if isNull built then "error (ignored): package 'nixpkgs#bashInteractive' does not provide a 'bin/bash'\n" else "";
          text = (if !isNull p.phase && !isNull src then "cd ${esc src}\n" else "") + body + "SHELL=\"${shell}\"\n"
            + (if isNull built then "" else "PATH=\"${builtins.dirOf shell}\${PATH:+:$PATH}\"\n");
        in
        seq body (seq (checkEnv p) (note ignoredError (seq (fsWrite { path = rc; inherit text; })
          (procExec { prog = if isNull built then shell else storeReal shell; args = (if isNull p.phase && isNull p.command then [ "--rcfile" ] else [ ]) ++ [ rc ];
            env = environ p // { NIX_GCROOT = outPath; SHELL = shell; }; }))));
    in
    if baseNameOf drv.builder != "bash" then say "" "error: 'nix develop' only works on derivations that use 'bash' as their builder\n" 1
    else seq outPath (seq profiled (if cmd == "print-dev-env" then printDevEnv else develop));

  # -- nix-shell: Nix 2.35.4's (src/nix/nix-build/nix-build.cc, its isNixShell half) --------------------------------------
  # The derivation evaluated (nix-instantiate --nix-shell: inNixShell = true for a function asking for it; a directory's
  # shell.nix, else default.nix), its inputs built but those --exclude matches, the shell found (NIX_BUILD_SHELL, else
  # <nixpkgs>'s bashInteractive, else `bash` with Nix's ignored error), then bash run on Nix's rc script with the
  # derivation's environment (passAsFile in .attr-N files, structured attributes as .attrs files), --pure keeping the
  # variables Nix keeps.  A #! nix-shell script's lines give the arguments (-i the interpreter that runs the script).
  nixShell = argv0:
    let
      usage = msg: procExec { prog = self; args = [ "__usage" msg "nix-shell" ]; };
      fail = msg: say "" "error: ${msg}\n" 1;
      # Nix's shellwords: a #! nix-shell line's words ('...', "...", \x as Perl's shellwords splits them)
      shellwords = s:
        let chars = filter builtins.isString (split "" s);
            step = acc: c:
              if acc.st == "'" then (if c == "'" then acc // { st = ""; } else acc // { cur = acc.cur + c; })
              else if acc.esc then acc // { cur = acc.cur + c; esc = false; }
              else if c == "\\" then acc // { esc = true; }
              else if acc.st == "\"" then (if c == "\"" then acc // { st = ""; } else acc // { cur = acc.cur + c; })
              else if c == "'" || c == "\"" then acc // { st = c; any = true; }
              else if elem c [ " " "\t" "\n" ] then (if acc.cur != "" || acc.any then acc // { ws = acc.ws ++ [ acc.cur ]; cur = ""; any = false; } else acc)
              else acc // { cur = acc.cur + c; };
            r = foldl' step { st = ""; cur = ""; ws = [ ]; esc = false; any = false; } chars; in
        if r.st != "" then fail "unterminated quote in shebang line" else r.ws ++ (if r.cur != "" || r.any then [ r.cur ] else [ ]);
      script = if argv0 == [ ] then null else head argv0;
      scriptLines = if isNull script then [ ] else let l = fsLstat (real (absPath script)); in
        if isNull l || l.type != "regular" then [ ] else lines (readFile (absPath script));
      inShebang = scriptLines != [ ] && hasPrefix "#!" (head scriptLines);
      argv = if !inShebang then argv0
        else concatMap (l: let m = match "#![[:space:]]*nix-shell[[:space:]]+(.*)" l; in if isNull m then [ ] else shellwords (head m)) (tail scriptLines);
      scriptDir = builtins.dirOf (absPath script);
      esc = s: "'${replaceStrings [ "'" ] [ "'\\''" ] s}'";
      need = a: r: k: if r == [ ] then usage "'${a}' requires an argument" else k (head r) (tail r);
      go = acc: xs:
        if xs == [ ] then acc
        else let a = head xs; r = tail xs; in
          if elem a [ "--help" "--version" ] then procExec { prog = self; args = [ "__legacy" "nix-shell" a ]; }
          else if elem a [ "--attr" "-A" ] then need a r (v: go (acc // { attrs = acc.attrs ++ [ v ]; }))
          else if elem a [ "--run" "--command" ] then need a r (v: go (acc // { command = "${v}\nexit"; interactive = acc.interactive && a != "--run"; }))
          else if a == "--exclude" then need a r (v: go (acc // { exclude = acc.exclude ++ [ v ]; }))
          else if a == "--keep" then need a r (v: go (acc // { keep = acc.keep ++ [ v ]; }))
          else if elem a [ "--expr" "-E" ] then go (acc // { fromArgs = true; }) r
          else if elem a [ "--packages" "-p" ] then go (acc // { packages = true; }) r
          else if a == "--pure" || a == "--impure" then go (acc // { pure = a == "--pure"; }) r
          else if a == "--dry-run" then go (acc // { dryRun = true; }) r
          else if inShebang && a == "-i" then need a r (v: go (acc // { interactive = false;
            command = "exec ${if !isNull (match ".*perl.*" v) then "-a PERL" else ""} ${v} ${esc script} ${concatStringsSep "" (map (s: "${esc s} ") (tail argv0))}"; }))
          else if elem a [ "--arg" "--argstr" ] then need a r (n: r2: need a r2 (v: go (acc // { evalArgs = acc.evalArgs ++ [ a n v ]; })))
          else if elem a [ "-I" "--include" "--store" "--store-dir" "--option" ] then need a r (v: go (acc // { evalArgs = acc.evalArgs ++ [ a v ]; }))
          else if elem a [ "--no-out-link" "--no-link" "--add-drv-link" "--indirect" "--run-env" ] then go acc r
          else if elem a [ "--out-link" "-o" "--drv-link" ] then need a r (_: go acc)
          else if a == "-" then go (acc // { stdin = true; }) r
          else if hasPrefix "-" a && a != "" then usage "unrecognised flag '${a}'"
          else go (acc // { rest = acc.rest ++ [ a ]; }) r;
      p = go { attrs = [ ]; command = ""; interactive = builtins.procIsatty 0 && builtins.procIsatty 2; exclude = [ ]; keep = [ ]; fromArgs = false; packages = false; pure = false;
        dryRun = false; evalArgs = [ ]; rest = [ ]; stdin = false; } argv;
      inDir = d: f: pathExists "${d}/${f}";
      # the expression nix-instantiate evaluates for each argument: -p's runCommand, -E's text, a file (a directory's
      # shell.nix, else default.nix; a store derivation itself), relative to a #! script's directory
      fileOf = a: let f = if inShebang && !hasPrefix "/" a && !hasPrefix "<" a then "${scriptDir}/${a}" else a;
          path = if hasPrefix "<" f then f else absPath f; in
        if hasPrefix "<" f then f
        else if !isNull (fsLstat (real path)) && (fsLstat (real (resolveLink path))).type == "directory" then
          (if inDir path "shell.nix" then "${path}/shell.nix" else if inDir path "default.nix" then "${path}/default.nix"
           else fail "neither 'shell.nix' nor 'default.nix' found in '${path}'")
        else path;
      rest = if p.packages then [ "{...}@args: with import <nixpkgs> args; (pkgs.runCommandCC or pkgs.runCommand) \"shell\" { buildInputs = [ ${concatStringsSep "" (map (x: "(${x}) ") p.rest)}]; } \"\"" ]
        else if p.rest != [ ] || p.fromArgs || p.stdin then p.rest
        else if inDir (toString cwd) "shell.nix" || inDir (toString cwd) "default.nix" then [ "." ]
        else fail "no argument specified and no 'shell.nix' or 'default.nix' file found in the working directory";
      drvArgs = if p.packages || p.fromArgs then [ "-E" ] ++ rest else if p.stdin then [ "-" ] else map fileOf rest;
      drvs = if p.packages && p.fromArgs then usage "'-p' and '-E' are mutually exclusive"
        else if !p.fromArgs && !p.packages && length rest == 1 && hasSuffix ".drv" (head rest) && hasPrefix builtins.storeDir (absPath (head rest)) then [ (absPath (head rest)) ]
        else lines (runSelf ([ "instantiate" "--nix-shell" ] ++ p.evalArgs ++ concatMap (a: [ "-A" a ]) p.attrs ++ drvArgs));
      drvPath = if length drvs != 1 then usage "nix-shell requires a single derivation" else head drvs;
      drv = (fromJSON (builtins.storeDerivation drvPath)).${drvPath};
      excluded = d: builtins.any (x: !isNull (match ".*(${x}).*" d)) p.exclude;
      # the shell: NIX_BUILD_SHELL, else <nixpkgs>'s bashInteractive (built with the inputs), else bash with Nix's error
      shellEnv = getEnv "NIX_BUILD_SHELL";
      bashDrv = if shellEnv != "" then null else
        let r = procRun { prog = "sh"; args = [ "-c" "exec \"$0\" \"$@\" 2>&1" self "instantiate" "--nix-shell" ] ++ p.evalArgs ++ [ "-E" "(import <nixpkgs> {}).bashInteractive" ]; }; in
        if r.status == 0 then { ok = head (filter (l: hasSuffix ".drv" l) (lines r.stdout)); } else { err = r.stdout; };
      inputDrvs = filter (d: !excluded d) (attrNames drv.inputDrvs) ++ (if isNull bashDrv || !(bashDrv ? ok) then [ ] else [ bashDrv.ok ]);
      built = runSelf ([ "store" "--realise" "--nix-shell" ] ++ (if p.dryRun then [ "--dry-run" ] else [ ]) ++ storeOpts { kept = p.evalArgs; } ++ inputDrvs ++ drv.inputSrcs);
      shell = if shellEnv != "" then shellEnv else if bashDrv ? ok then "${(fromJSON (builtins.storeDerivation bashDrv.ok)).${bashDrv.ok}.outputs.out.path}/bin/bash" else "bash";
      tmp = head (lines (procRun { prog = "mktemp"; args = [ "-d" "${let t = getEnv "TMPDIR"; in if t == "" then "/tmp" else t}/nix-shell-XXXXXX" ]; }).stdout);
      keepVars = [ "HOME" "XDG_RUNTIME_DIR" "USER" "LOGNAME" "DISPLAY" "WAYLAND_DISPLAY" "WAYLAND_SOCKET" "PATH" "TERM" "IN_NIX_SHELL"
        "NIX_SHELL_PRESERVE_PROMPT" "TZ" "PAGER" "NIX_BUILD_SHELL" "SHLVL" "http_proxy" "https_proxy" "ftp_proxy" "all_proxy" "no_proxy"
        "HTTP_PROXY" "HTTPS_PROXY" "FTP_PROXY" "ALL_PROXY" "NO_PROXY" ] ++ p.keep;
      base = (if p.pure then builtins.intersectAttrs (builtins.listToAttrs (map (k: { name = k; value = null; }) keepVars)) env0 // { __ETC_PROFILE_SOURCED = "1"; } else env0)
        // { IN_NIX_SHELL = if p.pure then "pure" else "impure"; NIX_BUILD_TOP = tmp; TMPDIR = tmp; TEMPDIR = tmp; TMP = tmp; TEMP = tmp;
             NIX_STORE = builtins.storeDir; NIX_BUILD_CORES = head (lines (procRun { prog = "getconf"; args = [ "_NPROCESSORS_ONLN" ]; }).stdout); };
      sa = drv.env.__json or null;
      asFile = if isNull sa then filter (n: elem n (filter builtins.isString (split "[ \t\n\r]+" (drv.env.passAsFile or "")))) (attrNames drv.env) else [ ]; # in the environment's order
      fileVars = builtins.listToAttrs (builtins.genList (k: let n = elemAt asFile k; in { name = "${n}Path"; value = "${tmp}/.attr-${toString k}"; }) (length asFile));
      drvEnv = removeAttrs drv.env (asFile ++ [ "__json" ]) // fileVars
        // (if isNull sa then { } else { NIX_ATTRS_SH_FILE = "${tmp}/.attrs.sh"; NIX_ATTRS_JSON_FILE = "${tmp}/.attrs.json"; });
      attrsFiles = builtins.storeAttrsFiles { json = sa; outputs = attrNames drv.outputs; };
      rc = "_nix_shell_clean_tmpdir() { command rm -rf ${esc tmp}; };trap _nix_shell_clean_tmpdir EXIT; exitHooks+=(_nix_shell_clean_tmpdir); failureHooks+=(_nix_shell_clean_tmpdir); "
        + (if p.pure then "" else "[ -n \"$PS1\" ] && [ -e ~/.bashrc ] && source ~/.bashrc;p=$PATH; ")
        + "unset PATH;dontAddDisableDepTrack=1;\n" + (if isNull sa then "" else elemAt attrsFiles 1)
        + "\n[ -e $stdenv/setup ] && source $stdenv/setup; " + (if p.pure then "" else "PATH=$PATH:$p; unset p; ")
        + "PATH=${esc (if isNull (match ".*/.*" shell) then "" else builtins.dirOf shell)}:\"$PATH\"; SHELL=${esc shell}; BASH=${esc shell}; set +e; "
        + "[ -n \"$PS1\" -a -z \"$NIX_SHELL_PRESERVE_PROMPT\" ] && PS1='\\n\\[\\033[1;32m\\][nix-shell:\\w]\\$\\[\\033[0m\\] '; "
        + "if [ \"$(type -t runHook)\" = function ]; then runHook shellHook; fi; unset NIX_ENFORCE_PURITY; shopt -u nullglob; unset TZ; "
        + (let tz = getEnv "TZ"; in if tz == "" then "" else "export TZ=${esc tz}; ") + "shopt -s execfail;" + p.command;
      writes = seqAll ([ (fsWrite { path = "${tmp}/rc"; text = rc; }) ]
        ++ builtins.genList (k: fsWrite { path = "${tmp}/.attr-${toString k}"; text = drv.env.${elemAt asFile k}; }) (length asFile)
        ++ (if isNull sa then [ ] else [ (fsWrite { path = "${tmp}/.attrs.sh"; text = elemAt attrsFiles 1; }) (fsWrite { path = "${tmp}/.attrs.json"; text = elemAt attrsFiles 0; }) ]));
    in
    seq drvPath (seq (if bashDrv ? err then note "${bashDrv.err}uses bash from your environment\n" null else null) (seq built
      (if p.dryRun then "" else seq writes
        (procExec { prog = shell; args = (if p.interactive then [ "--rcfile" ] else [ ]) ++ [ "${tmp}/rc" ]; env = base // drvEnv; }))));

  # -- nix-hash, nix hash path|file: Nix 2.35.4's (src/nix/hash.cc: CmdHashBase and the legacy nix-hash) ---------------
  # Each path's NAR hash (--flat: the file's bytes, the path as given), md5 and base16 for nix-hash, sha256 and SRI for
  # nix hash; --truncate XOR-folds a hash past 20 bytes into 20 (Nix's compressHash); --to-* converts each hash, its type
  # from --type or its own prefix (Nix's parseAny: no type at all, another type and a wrong length refused in its words).
  nixHash = prog: mode: argv:
    let
      usage = msg: procExec { prog = self; args = [ "__usage" msg ] ++ (if prog == "nix" then [ ] else [ prog ]); };
      algoOf = s: if s == "blake3" then say "" "error: experimental Nix feature 'blake3-hashes' is disabled; add '--extra-experimental-features blake3-hashes' to enable it\n" 1
        else if elem s [ "md5" "sha1" "sha256" "sha512" ] then s else usage "unknown hash algorithm '${s}', expect 'blake3', 'md5', 'sha1', 'sha256', or 'sha512'";
      go = acc: xs:
        if xs == [ ] then acc
        else let a = head xs; r = tail xs; f = match "--(to-)?(base16|base32|base64|sri)" a; in
          if elem a [ "--help" "--version" ] then procExec { prog = self; args = [ "__legacy" "nix-hash" a ]; }
          else if a == "--type" then (if r == [ ] then usage "'--type' requires an argument" else let t = algoOf (head r); in seq t (go (acc // { algo = t; }) (tail r)))
          else if a == "--flat" then (if mode == "" then go (acc // { flat = true; }) r else usage "unrecognised flag '--flat'")
          else if a == "--truncate" then go (acc // { truncate = true; }) r
          else if a == "--mode" then
            (if mode != "path" then usage "unrecognised flag '--mode'"
            else if r == [ ] then usage "flag '--mode' requires 1 argument(s), but only 0 were given"
            else if head r == "flat" then go (acc // { flat = true; }) (tail r)
            else if head r == "nar" then go (acc // { flat = false; }) (tail r)
            else if head r == "git" then say "" "error: experimental Nix feature 'git-hashing' is disabled; add '--extra-experimental-features git-hashing' to enable it\n" 1
            else usage "Unknown file ingestion method '${head r}', expect `flat`, `nar`, or `git`")
          else if !isNull f then go (acc // { fmt = { base16 = "base16"; base32 = "nix32"; base64 = "base64"; sri = "sri"; }.${elemAt f 1}; to = acc.to || !isNull (elemAt f 0); }) r
          else if hasPrefix "-" a then usage "unrecognised flag '${a}'"
          else go (acc // { args = acc.args ++ [ a ]; }) r;
      p = go { algo = null; flat = mode == "file"; truncate = false; fmt = if mode == "" then "base16" else "sri"; to = false; args = [ ]; } argv;
      algo = if !isNull p.algo then p.algo else if mode == "" && !p.to then "md5" else "sha256";
      size = { md5 = 16; sha1 = 20; sha256 = 32; sha512 = 64; };
      conv = h: a: f: builtins.convertHash { hash = h; hashAlgo = a; toHashFormat = f; };
      hex = "0123456789abcdef";
      # compressHash: byte i XORed into byte i mod 20, written as a 20-byte digest (sha1's size; SRI keeps the type's name)
      truncated = h: let b16 = conv h algo "base16"; byte = i: let d = j: builtins.stringLength (head (builtins.split (substring (2 * i + j) 1 b16) hex)); in d 0 * 16 + d 1;
          folded = genList (i: foldl' (acc: k: builtins.bitXor acc (byte k)) 0 (filter (k: k - k / 20 * 20 == i) (genList (k: k) size.${algo}))) 20;
          h20 = concatStringsSep "" (map (x: substring (x / 16) 1 hex + substring (x - x / 16 * 16) 1 hex) folded); in
        if p.fmt == "sri" then "${algo}-${conv h20 "sha1" "base64"}" else conv h20 "sha1" p.fmt;
      lineOf = a:
        if p.to then
          let m = match "(md5|sha1|sha256|sha512)[:-](.*)" a; t = if isNull m then algo else head m; rest = if isNull m then a else elemAt m 1;
              n = size.${t}; len = builtins.stringLength rest; in
          if isNull p.algo && isNull (match ".*[:-].*" a) then { err = "hash '${a}' does not include a type, nor is the type otherwise known from context"; }
          else if !isNull m && !isNull p.algo && t != p.algo then { err = "hash '${a}' should have type '${p.algo}'"; }
          else if isNull (match ".*-.*" a) && !elem len [ (2 * n) ((n * 8 + 4) / 5) (4 * ((n + 2) / 3)) ] then { err = "hash '${rest}' has wrong length for hash algorithm '${t}'"; }
          else conv a t p.fmt
        else if p.flat then
          let path = absPath a; s = fsLstat (real (resolveLink path)); in
          if isNull s then { err = "opening file \"${a}\": No such file or directory"; }
          else if s.type == "directory" then { err = "read of 65536 bytes: Is a directory"; }
          else let h = builtins.hashFile algo path; in if p.truncate && size.${algo} > 20 then truncated h else conv h algo p.fmt
        else
          let path = absPath a; in
          if isNull (fsLstat (real path)) then { err = "opening file \"${path}\": No such file or directory"; }
          else let h = builtins.fsNarHash { inherit path algo; }; in if p.truncate && size.${algo} > 20 then truncated h else conv h algo p.fmt;
      out = foldl' (acc: a: if acc ? err then acc else let l = lineOf a; in if builtins.isAttrs l then acc // l else acc // { s = acc.s + l + "\n"; }) { s = ""; } p.args;
    in
    seq p (if out ? err then say out.s "error: ${out.err}\n" 1 else out.s);

  # -- nix hash convert, nix hash to-base*: Nix 2.35.4's (src/nix/hash.cc: CmdHashConvert and CmdToBase) ------------
  # A hash's type is its prefix (sha256:... or sha256-...) or --hash-algo/--type; its format SRI after a '-', else the
  # encoding its length names (base16, nix32, base64): Nix's Hash::parseAnyReturningFormat, errors in its words.
  hashSizes = { md5 = 16; sha1 = 20; sha256 = 32; sha512 = 64; };
  hashAlgoOf = s: if s == "blake3" then say "" "error: experimental Nix feature 'blake3-hashes' is disabled; add '--extra-experimental-features blake3-hashes' to enable it\n" 1
    else if elem s [ "md5" "sha1" "sha256" "sha512" ] then s
    else usageError "unknown hash algorithm '${s}', expect 'blake3', 'md5', 'sha1', 'sha256', or 'sha512'";
  hashParsed = optAlgo: a:
    let
      colon = match "([^:]*):(.*)" a;
      dash = if isNull colon then match "([^-]*)-(.*)" a else null;
      isSRI = isNull colon && !isNull dash;
      pre = if !isNull colon then head colon else if !isNull dash then head dash else null;
      body = if !isNull colon then elemAt colon 1 else if !isNull dash then elemAt dash 1 else a;
      parsed = if isNull pre then null else hashAlgoOf pre;
      algo = if !isNull parsed then parsed else optAlgo;
      n = hashSizes.${algo};
      len = builtins.stringLength body;
      fmt = if isSRI then "sri" else if len == 2 * n then "base16" else if len == (n * 8 + 4) / 5 then "nix32"
        else if len == 4 * ((n + 2) / 3) then "base64" else null;
    in
    if isNull algo then { err = "hash '${a}' does not include a type, nor is the type otherwise known from context"; }
    else if !isNull parsed && !isNull optAlgo && parsed != optAlgo then { err = "hash '${a}' should have type '${optAlgo}'"; }
    else if isNull fmt then { err = "hash '${body}' has wrong length for hash algorithm '${algo}'"; }
    else { inherit algo fmt; };
  # the format a flag names; base32 is nix32 with Nix's deprecation warning, printed as the flag is read
  hashFormatOf = s:
    if s == "base16" || s == "nix32" || s == "base64" || s == "sri" then { f = s; w = ""; }
    else if s == "base32" then { f = "nix32"; w = "warning: \"base32\" is a deprecated alias for hash format \"nix32\".\n"; }
    else usageError "unknown hash format '${s}', expect 'base16', 'base32', 'base64', or 'sri'";
  hashConvert = argv:
    let
      go = acc: xs:
        if xs == [ ] then acc
        else let a = head xs; r = tail xs; in
          if a == "--from" || a == "--to" then
            (if r == [ ] then usageError "flag '${a}' requires 1 argument(s), but only 0 were given"
            else let f = hashFormatOf (head r); in seq (if f.w == "" then null else note f.w null)
              (go (acc // { ${substring 2 9 a} = f.f; }) (tail r)))
          else if a == "--hash-algo" then
            (if r == [ ] then usageError "flag '--hash-algo' requires 1 argument(s), but only 0 were given"
            else let t = hashAlgoOf (head r); in seq t (go (acc // { algo = t; }) (tail r)))
          else if hasPrefix "-" a && a != "-" then usageError "unrecognised flag '${a}'"
          else go (acc // { hashes = acc.hashes ++ [ a ]; }) r;
      p = go { from = null; to = "sri"; algo = null; hashes = [ ]; } argv;
      out = foldl' (acc: a: if acc ? err then acc else let x = hashParsed p.algo a; in
        if x ? err then acc // { err = x.err; }
        else if !isNull p.from && p.from != x.fmt then acc // { err = "input hash '${a}' has format '${x.fmt}', but '--from ${p.from}' was specified"; }
        else acc // { s = acc.s + builtins.convertHash { hash = a; hashAlgo = x.algo; toHashFormat = p.to; } + "\n"; })
        { s = ""; } p.hashes;
    in
    seq p (if out ? err then say out.s "error: ${out.err}\n" 1 else out.s);
  hashToBase = sub: argv:
    let
      fmt = { to-base16 = "base16"; to-base32 = "nix32"; to-base64 = "base64"; to-sri = "sri"; }.${sub};
      go = acc: xs:
        if xs == [ ] then acc
        else let a = head xs; r = tail xs; in
          if a == "--type" then
            (if r == [ ] then usageError "flag '--type' requires 1 argument(s), but only 0 were given"
            else let t = hashAlgoOf (head r); in seq t (go (acc // { algo = t; }) (tail r)))
          else if hasPrefix "-" a && a != "-" then usageError "unrecognised flag '${a}'"
          else go (acc // { args = acc.args ++ [ a ]; }) r;
      p = go { algo = null; args = [ ]; } argv;
      out = foldl' (acc: a: if acc ? err then acc else let x = hashParsed p.algo a; in
        if x ? err then acc // { err = x.err; }
        else acc // { s = acc.s + builtins.convertHash { hash = a; hashAlgo = x.algo; toHashFormat = fmt; } + "\n"; })
        { s = ""; } p.args;
    in
    seq p (seq (note "warning: The old format conversion subcommands of `nix hash` were deprecated in favor of `nix hash convert`.\n" null)
      (if out ? err then say out.s "error: ${out.err}\n" 1 else out.s));

  # -- run, shell: a program from the store, its environment as Nix's MixEnvironment makes it --------------------------
  # Nix's setEnviron: the environment cleared but for -k's (with -i), -s's set, -u's unset; its two checks, which Nix
  # makes once the installables are built
  environ = p: removeAttrs ((if p.ignoreEnv then builtins.intersectAttrs (builtins.listToAttrs (map (k: { name = k; value = null; }) p.keep)) env0 else env0) // p.set) p.unset;
  env0 = builtins.procEnviron null;
  checkEnv = p: if p.ignoreEnv && p.unset != [ ] then usageError "--unset-env-var does not make sense with --ignore-env"
    else if !p.ignoreEnv && p.keep != [ ] then usageError "--keep-env-var does not make sense without --ignore-env" else null;
  # Nix's message wraps where the error's text passes its width: before "sub-commands:" when the head is longer than 45
  # (derivation and registry), on one line otherwise
  multiUsage = name: subs: let head = "nix ${name} requires a sub-command. Available"; in
    usageError "${head}${if builtins.stringLength head > 45 then "\n       " else " "}sub-commands:\n\n${concatStringsSep "\n" (map (c: "         · ${c}") subs)}";
  # nix run: the app (apps.SYSTEM.NAME's type "app", its program; else a derivation's bin/mainProgram) built, then
  # run with the arguments after the installable
  run = rest:
    let
      p = parsed "run" rest;
      i = head (installablesOf p);
      r = (import <nix/installable.nix>) ({ inherit (i) ref; apps = true; withPath = true; } // (if i.attr == "" then { } else { inherit (i) attr; }));
      v = r.value;
      expected = if elem (head (split "\\." r.attrPath)) [ "apps" "defaultApp" ] then "app" else "derivation";
      ctx = builtins.getContext v.program;
      prog = builtins.unsafeDiscardStringContext v.program;
      program =
        if (v.type or null) != expected then say "" "error: attribute '${r.attrPath}' should have type '${expected}'\n" 1
        else if expected == "app" then
          # the program's context realised (Nix's UnresolvedApp::build), rooted only while it is (no GC warning, as Nix's)
          let tmp = head (lines (procRun { prog = "mktemp"; args = [ "-d" ]; }).stdout); in
          seq (seqAll (map (d: runSelf ([ "store" ] ++ storeOpts p ++ [ "-r" d "--add-root" "${tmp}/r" ])) (filter (d: ctx.${d} ? outputs || ctx.${d}.allOutputs or false) (attrNames ctx))))
            (seq (builtins.fsUnlink tmp)
            (if hasPrefix "${builtins.storeDir}/" prog then prog else say "" "error: app program '${prog}' is not in the Nix store\n" 1))
        else "${head (lines (seq (fetched p i) (runSelf ([ "build" ] ++ storeOpts p ++ [ "--no-out-link" "-E" (exprOf i) ]))))}/bin/${v.meta.mainProgram or v.pname or (builtins.parseDrvName v.name).name}";
    in seq program (seq (checkEnv p) (procExec { prog = storeReal program; args = (if p.positional == [ ] then [ ] else tail p.positional) ++ p.after; env = environ p; }));
  # nix shell (nix env shell): the installables' outputs built, PATH their bin directories (links followed) and those of
  # the packages they propagate, breadth first, before the PATH there was; then the command (-c), else $SHELL or bash
  shell = rest:
    let
      p = parsed "shell" rest;
      is = installablesOf p;
      # each installable built in turn, its outputs in store path order (Nix's toStorePaths: a StorePathSet each)
      built = seq (builtins.all (fetched p) (if isNull p.expr && isNull p.file then is else [ ]))
        (concatMap (a: builtins.sort builtins.lessThan (lines (runSelf ([ "build" "--nix-cli" "--no-out-link" "--print-out-paths" ] ++ storeOpts p ++ a))))
          (if isNull p.expr && isNull p.file then map (i: exprArgs p [ i ]) is # with -E or -f each attribute path is one
          else if p.positional == [ ] then [ (exprArgs p [ ]) ] else map (x: exprArgs (p // { positional = [ x ]; }) [ ]) p.positional));
      walk = done: todo: if todo == [ ] then [ ] else
        let
          x = head todo; f = "${real x}/nix-support/propagated-user-env-packages"; st = fsLstat f;
          bin = resolveLink "${x}/bin";
          more = if !isNull st && st.type == "regular" then filter (w: builtins.isString w && w != "") (split "[ \t\n]+" (builtins.unsafeDiscardStringContext (readFile f))) else [ ];
        in
        if elem x done then walk done (tail todo)
        else if !(hasPrefix "${builtins.storeDir}/" bin) then say "" "error: path '${bin}' is not in the Nix store\n" 1
        else [ (real bin) ] ++ walk (done ++ [ x ]) (tail todo ++ more);
      env = environ p;
      cmd = if isNull p.command then [ (env0.SHELL or "bash") ] else p.command;
    in
    seq (deepSeq built (checkEnv p))
      (procExec { prog = head cmd; args = tail cmd; env = env // { PATH = concatStringsSep ":" (walk [ ] built ++ (if (env.PATH or "") == "" then [ ] else [ env.PATH ])); }; });

  # -- nix copy: Nix 2.35.4's (src/nix/copy.cc, libstore's copyPaths) between local stores --------------------------------
  # The paths (store paths as given, installables built in the source store), unless --no-recursive their closures;
  # those the destination lacks copied references first, each one's NAR dumped from the source and imported with its
  # path info (storeImportNar), as Nix's lines say; -o links to the paths, rooted in the destination.
  copyCommand = rest:
    let
      p = parsed "copy" rest;
      srcOpts = if isNull p.from then storeOpts p else [ "--store" p.from ];
      dstOpts = if isNull p.to then storeOpts p else [ "--store" p.to ];
      evalIn = opts: e: fromJSON (runSelf ([ "eval" "--json" "--read-write-mode" ] ++ opts ++ [ "--expr" e ]));
      json = xs: "(builtins.fromJSON ${quote (toJSON xs)})";
      isStore = x: hasPrefix "${builtins.storeDir}/" x;
      targets = concatMap (x: if isStore x then [ x ]
        else builtins.sort builtins.lessThan (lines (runSelf ([ "build" "--nix-cli" "--no-out-link" "--print-out-paths" ] ++ srcOpts ++ exprArgs p [ (installable x) ]))))
        (if p.positional == [ ] then [ "." ] else p.positional);
      bad = filter (x: isNull x.i) (evalIn srcOpts "map (p: { inherit p; i = builtins.storeInfo p; }) ${json targets}");
      closure = if p.noRecursive then targets else lines (runSelf ([ "store" ] ++ srcOpts ++ [ "-q" "-R" ] ++ targets));
      infos = builtins.listToAttrs (map (x: { name = x.path; value = x; })
        (evalIn srcOpts "map (p: builtins.storeInfo p // { path = p; real = builtins.storeReal p; }) ${json closure}"));
      have = evalIn dstOpts "builtins.filter (p: builtins.storeInfo p != null) ${json closure}";
      # references first (a depth-first walk in path order: Nix's order but for its threads)
      order = foldl' (acc: x: visit acc x) { done = { }; out = [ ]; } (builtins.sort builtins.lessThan (attrNames infos));
      visit = acc: x: if acc.done ? ${x} || !(infos ? ${x}) then acc
        else let a = foldl' visit (acc // { done = acc.done // { ${x} = true; }; }) (builtins.sort builtins.lessThan infos.${x}.references); in a // { out = a.out ++ [ x ]; };
      missing = filter (x: !(elem x have)) order.out;
      # a path whose reference the destination lacks and the copy does not bring is refused there, as Nix's
      # registerValidPaths refuses it ("is not valid"); those before it are copied
      dangling = x: filter (r: r != x && !(elem r (have ++ missing))) infos.${x}.references;
      bads = filter (x: dangling x != [ ]) missing;
      # the paths up to the first refused one (its index: how many come before it), and those copied: the ones before it
      at = if bads == [ ] then length missing else length (builtins.filter (x: x) (builtins.genList (i: builtins.all (j: elemAt missing j != head bads) (builtins.genList (j: j) (i + 1))) (length missing)));
      upTo = genList (i: elemAt missing i) (if bads == [ ] then length missing else at + 1);
      copied = genList (i: elemAt missing i) at;
      tmp = head (lines (procRun { prog = "mktemp"; args = [ "-d" ]; }).stdout);
      nar = i: x: "${tmp}/${toString i}.nar";
      plan = genList (i: let x = elemAt copied i; f = infos.${x}; in
        seq (procRun { prog = "sh"; args = [ "-c" "f=$1; shift; exec \"$0\" store \"$@\" > \"$f\"" self (nar i x) ] ++ srcOpts ++ [ "--dump" f.real ]; })
          { path = x; nar = nar i x; inherit (f) narHash references; sigs = f.signatures; deriver = if isNull f.deriver then "" else f.deriver; ca = if isNull f.ca then "" else f.ca; })
        (length copied);
      link = l: genList (i: runSelf ([ "store" ] ++ dstOpts ++ [ "-r" (elemAt targets i) "--add-root" "${l}${if i == 0 then "" else "-${toString i}"}" ])) (length targets);
      outLink = let k = p.kept; i = builtins.filter (j: elem (elemAt k j) [ "-o" "--out-link" ]) (genList (j: j) (length k)); in if i == [ ] then null else elemAt k (head i + 1);
    in
    if bad != [ ] then say "" "don't know how to build these paths:\n  ${(head bad).p}\nerror: path '${(head bad).p}' is required, but there is no substituter that can build it\n" 1
    else if isNull p.from && isNull p.to then usageError "you must pass '--from' and/or '--to'"
    else seq (if missing == [ ] then null else
        note "copying ${toString (length missing)} paths...\n${concatStringsSep "" (map (x: "copying path '${x}' to 'local://'...\n") upTo)}"
          (seq (evalIn dstOpts "map builtins.storeImportNar ${json plan}") (builtins.fsUnlink tmp)))
      (if bads != [ ] then say "" "error: path '${head (dangling (head bads))}' is not valid\n" 1
      else seq (if isNull outLink then null else seqAll (link (if hasPrefix "/" outLink then outLink else "${toString cwd}/${outLink}"))) "");

  # -- nix edit: Nix 2.35.4's (src/nix/edit.cc, libexpr's findPackageFilename, libcmd's editorFor) ---------------------
  # The installable's meta.position (none, or any error reading it: "cannot find position information", Nix's message
  # with its missing quote), split at its last ':' into a file and a line; in pure evaluation (an installable or
  # --expr without --impure) a file outside the store is refused.  Then $EDITOR (cat when unset or empty) split at
  # whitespace, +LINE for emacs, nano, vim and kak, run on the file, its failure in Nix's words (runProgram2's; a program
  # not found is reported by Nix's forked child, whose message keeps its colours wherever stderr goes).
  edit = rest:
    let
      p = oneInstallable (parsed "edit" rest);
      flakeIn = isNull p.expr && isNull p.file;
      i = installable (if p.positional == [ ] then "." else head p.positional);
      what = if !flakeIn then head (p.positional ++ [ "" ])
        else "${if hasPrefix "/" i.ref then "path:${i.ref}" else i.ref}#${if i.attr == "" then "packages.${builtins.currentSystem}.default" else i.attr}";
      look = "v: if builtins.isAttrs v && v ? meta && builtins.isAttrs v.meta && v.meta ? position then toString v.meta.position else null";
      # an installable's value here (its errors are the installable's, as shell's and run's), -f's and --expr's by eval
      lookAt = v: if builtins.isAttrs v && v ? meta && builtins.isAttrs v.meta && v.meta ? position then builtins.unsafeDiscardStringContext (toString v.meta.position) else null;
      pos = if flakeIn then lookAt (drvOf i)
        else fromJSON (runSelf ([ "eval" "--json" "--read-write-mode" ] ++ p.kept ++ exprArgs p [ ] ++ [ "--apply" look ]));
      m = match "(.*):([0-9]+)" pos;
      file = head m; line = fromJSON (elemAt m 1);
      editor = let e = getEnv "EDITOR"; in if e == "" then "cat" else e;
      words = filter (w: builtins.isString w && w != "") (split "[ \t\n\r]+" editor);
      plus = line > 0 && builtins.any (x: match ".*${x}.*" editor != null) [ "emacs" "nano" "vim" "kak" ];
    in
    if isNull pos then say "" "error: cannot find position information for '${what}\n" 1
    else if isNull m then say "" "error: cannot parse 'meta.position' attribute '${pos}'\n" 1
    else if !p.impure && isNull p.file && !(hasPrefix "${builtins.storeDir}/" file)
    then say "" "error: access to absolute path '${file}' is forbidden in pure evaluation mode (use '--impure' to override)\n" 1
    else procExec { prog = "sh"; args = [ "-c" ''
      if command -v -- "$0" > /dev/null 2>&1; then "$0" "$@"; s=$?; else printf '\033[31;1merror:\033[0m executing \033[35;1m"%s"\033[0m: \033[35;1mNo such file or directory\033[0m\n' "$0" >&2; s=1; fi
      [ $s = 0 ] || { printf 'error: program "%s" failed with exit code %s\n' "$0" $s >&2; exit 1; }'' ] ++ words ++ (if plus then [ "+${toString line}" ] else [ ]) ++ [ file ]; };

  # -- nix registry: Nix 2.35.4's (src/nix/registry.cc, libfetchers/registry.cc) -----------------------------------------
  # The user registry ($XDG_CONFIG_HOME/nix/registry.json, else ~/.config/nix/registry.json) or --registry FILE: version
  # 2's {"flakes": [{from, to, exact?}]} written as Nix's nlohmann dump(2) (keys sorted, 2-space indent).  add replaces
  # an entry with the same `from`, a `dir` of the target kept as the entry's extra attribute; list shows the flag, user
  # and system registries' entries (the global one is the setting flake-registry's, off here: an empty one); resolve
  # follows the registries as lookupInRegistries does.
  userRegistry = let x = getEnv "XDG_CONFIG_HOME"; in "${if x != "" then x else "${home}/.config"}/nix/registry.json";
  readRegistry = path: let f = if pathExists path then (fromJSON (readFile path)).flakes or null else null; in if isNull f then [ ] else f;
  # nlohmann's dump(2): objects' keys sorted, two spaces an indent level
  dump2 = ind: v:
    let i2 = "${ind}  "; in
    if builtins.isAttrs v then (if v == { } then "{}" else "{\n${concatStringsSep ",\n" (map (k: "${i2}${toJSON k}: ${dump2 i2 v.${k}}") (attrNames v))}\n${ind}}")
    else if builtins.isList v then (if v == [ ] then "[]" else "[\n${concatStringsSep ",\n" (map (x: "${i2}${dump2 i2 x}") v)}\n${ind}]")
    else toJSON v;
  writeRegistry = path: entries: seq (procRun { prog = "mkdir"; args = [ "-p" (builtins.dirOf path) ]; })
    (builtins.fsWrite { inherit path; text = dump2 "" { flakes = if entries == [ ] then null else entries; version = 2; }; });
  refAttrs = r: let a = builtins.parseFlakeRef r; in a;
  showRef = a: builtins.flakeRefToString a;
  # an entry's target with its extra attributes (Nix's toURLString(attrsToQuery(extraAttrs)))
  resolveRef = entries: a0:
    let
      go = n: a: if n > 100 then throw "cycle detected in flake registry for '${showRef a}'"
        else let e = builtins.filter (e: let f = e.from; in f.type == a.type && (f.id or null) == (a.id or null)
            && (!(f ? ref) || (a.ref or null) == f.ref) && (!(f ? rev) || (a.rev or null) == f.rev)) entries; in
          if e == [ ] then a
          else let t = (head e).to; in go (n + 1) (t // (if !((head e).from ? ref) && a ? ref then { inherit (a) ref; } else { }) // (if !((head e).from ? rev) && a ? rev then { inherit (a) rev; } else { }));
      r = go 1 a0;
    in r;
  registry = rest:
    let
      q = storeParse { opts = [ ]; flags = [ ]; mode = null; name = null; paths = [ ]; } (builtins.filter (x: x != "--registry") rest);
      custom = let i = builtins.filter (j: elemAt rest j == "--registry") (genList (j: j) (length rest)); in if i == [ ] then null else elemAt rest (head i + 1);
      args0 = builtins.filter (x: x != custom) q.paths;
      sub = if args0 == [ ] then null else head args0;
      ps = if args0 == [ ] then [ ] else tail args0;
      file = if isNull custom then userRegistry else custom;
      entries = readRegistry file;
      args = n: if length ps < n then usageError "more arguments are required" else if length ps > n then usageError "unexpected argument '${elemAt ps n}'" else ps;
      parse = r: let m = builtins.tryEval (builtins.parseFlakeRef r); in
        if m.success then m.value else say "" "error: flake reference '${r}' is not an absolute path\n" 1;
      without = from: builtins.filter (e: e.from != from) entries;
      user = readRegistry userRegistry;
      line = kind: e: "${kind} ${showRef e.from} ${showRef e.to}\n";
      resolved = r: let a = parse r; t = resolveRef user a; in
        if t.type == "indirect" then say "" "error: cannot find flake '${showRef a}' in the flake registries\n" 1 else "${showRef t}\n";
    in
    if isNull sub then multiUsage "registry" [ "add" "list" "pin" "remove" "resolve" ]
    else if sub == "pin" then
      if ps == [ ] then usageError "more arguments are required" else
      let
        from = parse (head ps);
        target0 = parse (if length ps > 1 then elemAt ps 1 else head ps);
        target = if target0.type == "indirect" then resolveRef user target0 else target0;
        relative = target.type == "path" && !(hasPrefix "/" target.path);
        src = builtins.fetchTree target;
        locked = if target.type == "path" then { __final = true; inherit (src) lastModified; inherit (target) path type; } else target;
        warning = if target.type == "path" then "warning: flake '${showRef (removeAttrs locked [ "__final" ])}' is not locked\n" else "";
      in
      if length ps > 2 then usageError "unexpected argument '${elemAt ps 2}'"
      else if target.type == "indirect" then say "" "error: cannot find flake '${showRef target0}' in the flake registries\n" 1
      else if relative then say "" "error:\n       … while fetching the input '${showRef target}'\n\n       error: cannot fetch input '${showRef target}' because it uses a relative path\n" 1
      else note warning (seq (writeRegistry file (without from ++ [ { inherit from; to = locked; } ])) "")
    else if sub == "list" then concatStringsSep "" (map (line "user  ") user)
    else if sub == "add" then
      let a = args 2; from = parse (head a); to = parse (elemAt a 1); in
      seq (writeRegistry file (without from ++ [ { inherit from to; } ])) ""
    else if sub == "remove" then let from = parse (head (args 1)); in seq (writeRegistry file (without from)) ""
    else if sub == "resolve" then concatStringsSep "" (map resolved ps)
    else usageError "'${sub}' is not a recognised command";

  fmt = rest:
    let
      p = parsed "fmt" rest;
      i = installable ".";
      sys = builtins.currentSystem;
      flake = builtins.getFlake i.ref;
      dir = let m = match "path:([^?]*).*" i.ref; in if isNull m then i.ref else head m;
      shown = if hasPrefix "/" i.ref then "path:${i.ref}" else i.ref;
      drv = flake.outputs.formatter.${sys} or null;
      out = head (lines (seq (fetched p (i // { attr = "formatter.${sys}"; })) (runSelf ([ "build" ] ++ storeOpts p ++ [ "--no-out-link" "-E" (exprOf (i // { attr = "formatter.${sys}"; })) ]))));
      prog = "${out}/bin/${drv.meta.mainProgram or drv.pname or (builtins.parseDrvName drv.name).name}";
    in
    if isNull drv then say "" "error: flake '${shown}' does not provide attribute 'formatter.${sys}'\n" 1
    else procExec { prog = storeReal prog; args = p.positional ++ p.after; env = environ p // { PRJ_ROOT = dir; }; };

  # -- nix search: Nix 2.35.4's (src/nix/search.cc, libutil's hiliteMatches) -------------------------------------------
  # The roots: a flake's packages.SYSTEM and legacyPackages.SYSTEM (with an attribute path, each of Nix's candidates
  # that exists), or -f's/--expr's value (names relative to it); the walk (<nix/search.nix>) gives every visited path
  # (Nix's "evaluating '...'..." lines on stderr) and the derivations.  A derivation is a result when every regex
  # matches its attribute path, name or description and no --exclude matches any; regexes are POSIX extended and
  # case-insensitive (here: the text and the regex lowercased, a backslash's character kept, [:upper:] as [:lower:]).
  # Each result as Nix prints it: the matches merged and coloured, a blank line between results; or --json's object.
  search = rest:
    let
      p = parsed "search" rest;
      flakeIn = isNull p.expr && isNull p.file;
      inst = if p.positional == [ ] then "." else head p.positional;
      res = if p.positional == [ ] then [ ] else tail p.positional;
      sys = builtins.currentSystem;
      i = installable inst;
      upper = [ "A" "B" "C" "D" "E" "F" "G" "H" "I" "J" "K" "L" "M" "N" "O" "P" "Q" "R" "S" "T" "U" "V" "W" "X" "Y" "Z" ];
      lower = replaceStrings upper [ "a" "b" "c" "d" "e" "f" "g" "h" "i" "j" "k" "l" "m" "n" "o" "p" "q" "r" "s" "t" "u" "v" "w" "x" "y" "z" ];
      icase = re: replaceStrings [ "[:upper:]" ] [ "[:lower:]" ] (concatStringsSep "" (map (x: if builtins.isList x then head x else lower x) (split "(\\\\.)" re)));
      # where regex re matches s: each match's start and length (the regex in a group: its first capture is the match)
      spans = re: s: (foldl' (acc: x: if builtins.isList x then { pos = acc.pos + builtins.stringLength (head x); out = acc.out ++ [ { start = acc.pos; len = builtins.stringLength (head x); } ]; }
        else acc // { pos = acc.pos + builtins.stringLength x; }) { pos = 0; out = [ ]; } (split "(${icase re})" (lower s))).out;
      # libutil's hiliteMatches: matches sorted by start, those that touch merged, each wrapped in pre ... post
      hilite = s: ms: pre: post:
        let
          flush = acc: acc // { out = acc.out + substring acc.last (acc.cur.start - acc.last) s + pre + substring acc.cur.start (acc.cur.end - acc.cur.start) s + post; last = acc.cur.end; };
          step = acc: m: if !isNull acc.cur && m.start <= acc.cur.end then acc // { cur = acc.cur // { end = if m.start + m.len > acc.cur.end then m.start + m.len else acc.cur.end; }; }
            else (if isNull acc.cur then acc else flush acc) // { cur = { inherit (m) start; end = m.start + m.len; }; };
          fin = foldl' step { cur = null; out = ""; last = 0; } (builtins.sort (a: b: a.start < b.start) ms);
          done = if isNull fin.cur then fin else flush fin;
        in if ms == [ ] then s else done.out + substring done.last (builtins.stringLength s) s;
      # the roots of a flake: getActualAttrPaths' candidates, those the flake has
      cands = if i.attr == "" then [ "packages.${sys}.packages.${sys}" "legacyPackages.${sys}.packages.${sys}" "packages.${sys}" "legacyPackages.${sys}" ]
        else if hasPrefix "." i.attr then [ (substring 1 (builtins.stringLength i.attr) i.attr) ]
        else [ "packages.${sys}.${i.attr}" "legacyPackages.${sys}.${i.attr}" i.attr ];
      comps = a: filter builtins.isString (split "\\." a);
      at = v: ps: if ps == [ ] then { value = v; } else if builtins.isAttrs v && v ? ${head ps} then at v.${head ps} (tail ps) else null;
      flake = builtins.getFlake i.ref;
      roots = filter (r: !isNull r.at) (map (c: { path = comps c; at = at flake (comps c); }) cands);
      quoted = map (c: "'${c}'") cands;
      listed = if length quoted == 1 then head quoted else "${concatStringsSep ", " (init quoted)} or ${elemAt quoted (length quoted - 1)}";
      walked = if !flakeIn then fromJSON (runSelf ([ "eval" "--json" "--read-write-mode" ] ++ p.kept
          ++ exprArgs (p // { positional = if inst == "" then [ ] else [ inst ]; }) [ ]
          ++ [ "--apply" "v: import <nix/search.nix> { roots = [ { path = [ ]; value = v; } ]; }" ]))
        else if roots == [ ] then say "" "error: flake '${if hasPrefix "/" i.ref then "path:${i.ref}" else i.ref}' does not provide attribute ${listed}\n" 1
        else import <nix/search.nix> { roots = map (r: { inherit (r) path; value = r.at.value; }) roots; };
      excludes = p.regex;
      hits = re: d: spans re d.path != [ ] || spans re d.pname != [ ] || spans re d.description != [ ];
      results = filter (d: !(builtins.any (re: hits re d) excludes) && builtins.all (re: hits re d) res) walked.drvs;
      evaluating = concatStringsSep "" (map (v: "evaluating '${v}'...\n") walked.visited);
      shown = d:
        let am = concatMap (re: spans re d.path) res; dm = concatMap (re: spans re d.description) res; in
        "* ${esc}[0;1m${hilite d.path am "${esc}[32;1m" "${esc}[0;1m"}${esc}[0m${if d.version == "" then "" else " (${d.version})"}\n"
        + (if d.description == "" then "" else "  ${hilite d.description dm "${esc}[32;1m" "${esc}[0m"}\n");
      json = elem "--json" p.kept;
    in
    if res == [ ] then usageError "Must provide at least one regex! To match all packages, use 'nix search <installable> ^'."
    else deepSeq (map (re: split "(${icase re})" "") (res ++ excludes)) # an invalid regex before any evaluation, as Nix's
      (if json then note evaluating "${toJSON (builtins.listToAttrs (map (d: { name = d.path; value = { inherit (d) description pname version; }; }) results))}\n"
      else if results == [ ] then say "" "${evaluating}error: no results for the given search term(s)!\n" 1
      else note evaluating (concatStringsSep "\n" (map shown results)));

  # -- nix key: Nix 2.35.4's (src/nix/sigs.cc, libutil's local-keys.cc) ------------------------------------------------
  # generate-secret: NAME:base64(seed || public key) for a random 32-byte seed (/dev/urandom), the public key derived
  # (cryptoSign with no message); convert-secret-to-public: the key read from stdin parsed as Nix's parseColonBase64
  # (NAME up to the first ':'; empty either side: "key is corrupt"), 64 bytes or "secret key is not valid", then
  # NAME:base64(public key).  Neither ends its line, as Nix's writeFull does not.
  keyCommand = rest:
    let
      sub = if rest == [ ] then null else head rest;
      args = if rest == [ ] then [ ] else tail rest;
      nameAt = let i = builtins.filter (j: elemAt args j == "--key-name") (genList (j: j) (length args)); in
        if i == [ ] then null else if head i + 1 < length args then elemAt args (head i + 1) else usageError "flag '--key-name' requires 1 argument(s), but only 0 were given";
      # bytes as hex (od), and hex back to base64 through printf's \\xHH (no xxd on every host)
      b64 = hex: (procRun { prog = "bash"; args = [ "-c" "printf \"$(printf '%s' \"$0\" | sed 's/../\\\\x&/g')\" | base64 | tr -d '\\n'" hex ]; }).stdout;
      seedHex = (procRun { prog = "sh"; args = [ "-c" "head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \\n'" ]; }).stdout;
      hexOf = b: (procRun { prog = "sh"; args = [ "-c" "printf '%s' \"$0\" | base64 -d | od -An -tx1 | tr -d ' \\n'" b ]; }).stdout;
    in
    if isNull sub then multiUsage "key" [ "convert-secret-to-public" "generate-secret" ]
    else if sub == "generate-secret" then
      (if isNull nameAt then usageError "required argument '--key-name' is missing"
      else let pk = builtins.cryptoSign { key = b64 (seedHex + "0000000000000000000000000000000000000000000000000000000000000000"); message = ""; }; in
        "${nameAt}:${b64 (seedHex + hexOf pk)}")
    else if sub == "convert-secret-to-public" then
      # stdin is this process's: read by a shell that replaces it, the key handed back as __convert's argument
      (if args != [ ] then usageError "unexpected argument '${head args}'"
      else procExec { prog = "bash"; args = [ "-c" "exec -a nix \"$0\" key __convert \"$(cat)\"" self ]; })
    else if sub == "__convert" then
      (let
        # Nix's parseColonBase64 and base64::decode: the name up to the first ':', the rest decoded up to a '=' with
        # newlines skipped; another byte outside the alphabet "invalid character" (its %c prints as nothing); an empty
        # name or nothing decoded "key is corrupt"; then 64 bytes or "secret key is not valid"
        text = head args;
        m = match "([^:]*):(.*)" (replaceStrings [ "\n" ] [ "" ] text);
        name = head m;
        data = head (match "([^=]*).*" (elemAt m 1));
        bad = match ".*[^A-Za-z0-9+/].*" data != null;
        decodes = builtins.stringLength data * 6 >= 8;
        err = w: say "" "error:\n       … while decoding key named ''\n\n       error: ${w}\n" 1;
      in
      if isNull m then err "key is corrupt"
      else if bad then err "invalid character in Base64 string: ''"
      else if name == "" || !decodes then err "key is corrupt"
      else let pk = builtins.cryptoSign { key = data; message = ""; }; in
        if pk == "" then say "" "error: secret key is not valid\n" 1 else "${name}:${pk}")
    else usageError "'${sub}' is not a recognised command";

  # -- nix repl (Nix's CmdRepl over libcmd/repl.cc) --------------------------------------------------------------
  # stdin is read by a shell that replaces the process, as key does: `exec -a nix $0 __repl-lines "$(cat)" FLAGS`
  # re-enters here with the lines as an argument.  A line is evaluated from a file holding exactly its text,
  # builtins.scopedImport-ed against a scope file of the bound lines (so nothing is re-parsed but the line).  Nix's
  # value printer (libexpr/print.cc) is lib/Corepkgs/repl-print.nix.  Values go to stdout and the header, notices
  # and errors to stderr, as Nix splits them.
  replP = import <nix/repl-print.nix> { };
  ansi = replP.ansi;
  replStr = replP.str;
  replAttrName = replP.attrName;
  replPrint = replP.print;
  replText = v: # a value as Nix text (a function's printed form is not source: it stays a parenthesised print)
    let t = builtins.typeOf v;
    in if t == "int" || t == "float" || t == "bool" || t == "null" || t == "path" then toString v
    else if t == "string" then replStr v
    else if t == "list" then "[\n" + concatStringsSep "" (map (x: "  (${replText x})\n") v) + "]"
    else if t == "set" then "{\n" + concatStringsSep "" (map (n: "  ${replAttrName n} = ${replText v.${n}};\n") (attrNames v)) + "}"
    else "(" + replPrint 20 v + ")";
  replChars = s: filter (x: !builtins.isList x) (split "" s); # split's match lists are not characters
  replSplitTop = sep: s: # split at sep outside quotes and brackets
    let chars = replChars s; n = length chars;
      go = i: depth: inStr: acc: out:
        if i >= n then if acc == "" then out else out ++ [ acc ]
        else let c = elemAt chars i;
          in if inStr && c == "\\" then go (i + 2) depth inStr (acc + c + elemAt chars (i + 1)) out
          else if c == "\"" then go (i + 1) depth (!inStr) (acc + c) out
          else if inStr then go (i + 1) depth inStr (acc + c) out
          else if elem c [ "[" "{" "(" ] then go (i + 1) (depth + 1) inStr (acc + c) out
          else if elem c [ "]" "}" ")" ] then go (i + 1) (depth - 1) inStr (acc + c) out
          else if depth == 0 && c == sep then go (i + 1) depth inStr "" (out ++ [ acc ])
          else go (i + 1) depth inStr (acc + c) out;
    in go 0 0 false "" [ ];
  replHelp = "The following commands are available:\n\n"
    + "  <expr>                       Evaluate and print expression\n"
    + "  <x> = <expr>                 Bind expression to variable\n"
    + "  :a, :add <expr>              Add attributes from resulting set to scope\n"
    + "  :b <expr>                    Build a derivation\n"
    + "  :bl <expr>                   Build a derivation, creating GC roots in the\n"
    + "                               working directory\n"
    + "  :e, :edit <expr>             Open package or function in $EDITOR\n"
    + "  :i <expr>                    Build derivation, then install result into\n"
    + "                               current profile\n"
    + "  :l, :load <path>             Load Nix expression and add it to scope\n"
    + "  :lf, :load-flake <ref>       Load Nix flake and add it to scope\n"
    + "  :ll, :last-loaded            Show most recently loaded variables added to scope\n"
    + "  :p, :print <expr>            Evaluate and print expression recursively\n"
    + "                               Strings are printed directly, without escaping.\n"
    + "  :q, :quit                    Exit nix-repl\n"
    + "  :r, :reload                  Reload all files\n"
    + "  :sh <expr>                   Build dependencies of derivation, then start\n"
    + "                               nix-shell\n"
    + "  :t <expr>                    Describe result of evaluation\n"
    + "  :u <expr>                    Build derivation, then start nix-shell\n"
    + "  :doc <expr>                  Show documentation of a builtin function\n"
    + "  :log <expr>                  Show logs for a derivation\n"
    + "  :te, :trace-enable [bool]    Enable, disable or toggle showing traces for\n"
    + "                               errors\n"
    + "  :?, :help                    Brings up this help menu\n";
  replType = v: let t = builtins.typeOf v;
    in if t == "int" then "an integer" else if t == "string" then "a string" else if t == "list" then "a list"
    else if t == "set" then "a set" else if t == "lambda" then "a function" else if t == "path" then "a path"
    else if t == "bool" then "a Boolean" else if t == "float" then "a float" else if t == "null" then "null" else t;
  repl = argv: input:
    let
      p = parsed "repl" argv;
      header = "Nix 2.35.4\nType :? for help.\n";
      removePrefix = p: s: if hasPrefix p s then substring (builtins.stringLength p) (builtins.stringLength s) s else s;
      removeSuffix = x: s: let n = builtins.stringLength s - builtins.stringLength x; in if n >= 0 && hasSuffix x s then substring 0 n s else s;
      trim = s: let stripL = c: t: if hasPrefix c t then stripL c (removePrefix c t) else t;
                   stripR = c: t: if hasSuffix c t then stripR c (removeSuffix c t) else t;
               in foldl' (t: c: stripL c (stripR c t)) s [ " " "\t" "\r" "\n" ];
      addErr = st: m: st // { err = st.err + (if hasSuffix "\n" m then m else m + "\n"); };
      # stdin is this process's: read by a shell that replaces it (as key does), the lines handed back as an argument.
      # $(cat) alone drops trailing empty lines, so a sentinel line follows them and is dropped here.
      inputText = if !isNull input then input else procExec { prog = "bash"; args = [ "-c" "exec -a nix \"$0\" __repl-lines \"$(cat; echo .)\" \"$@\"" self ] ++ argv; };
      inputLines = let ls = filter (x: !builtins.isList x) (split "\n" inputText); # Nix's getline
        in genList (i: elemAt ls i) (if ls == [ ] then 0 else length ls - 1);
      firstLine = s: head (filter (x: !builtins.isList x) (split "\n" s));
      tmp = firstLine (procRun { prog = "mktemp"; args = [ "-d" ]; }).stdout;
      sid = builtins.baseNameOf tmp; # this session's prefix for the line files
      # Nix parses a REPL line as «string» in the working directory, so a relative path in a line resolves there:
      # the line files live in the working directory (in a temp dir only when it is not writable), and are removed
      # at the end.  A temp file next to them would resolve ./x against the temp dir instead.
      dir = if (procRun { prog = "test"; args = [ "-w" (toString cwd) ]; }).status == 0 then toString cwd else tmp;
      runMlnix = as: (procRun { prog = "bash"; args = [ "-c" "exec \"$0\" \"$@\" 2>&1" self ] ++ as; }).stdout;
      runStatus = as: # a child mlnix's merged output and whether it succeeded
        let m = (procRun { prog = "bash"; args = [ "-c" "\"$0\" \"$@\" 2>&1; printf '\\nrc=%s' \"$?\"" self ] ++ as; }).stdout;
        in { msg = head (split "\nrc=" m); ok = hasSuffix "\nrc=0" m; };
      write = i: tag: text: let f = "${dir}/.mlnix-repl-${sid}-${toString i}-${tag}.nix"; in seq (fsWrite { path = f; text = text; }) f;
      # the scope as a file: one layer per binding line, each a non-recursive set evaluated in the scope before
      # it, then the names bound from it, so `y = x + 1` sees x while `x = x + 1` still sees the OLD x (Nix's
      # addVarToScope semantics: a thunk reads the slots that existed when it was parsed).  The body re-exports
      # every name once, the innermost binding winning.
      distinct = xs: foldl' (acc: x: if elem x acc then acc else acc ++ [ x ]) [ ] xs;
      pieceText = b: let t = trim b.piece; in if hasSuffix ";" t then t else t + ";";
      scopeExpr = st: body: # the chain, then body as the innermost body
        if st.binds == [ ] then body
        else concatStringsSep "in\n" (genList (i: let b = elemAt st.binds i; nm = replAttrName;
          in "let\n  __l${toString i} = {\n${pieceText b}\n};\n" + concatStringsSep "" (map (x: "in\nlet\n  ${nm x} = __l${toString i}.${nm x};\n") b.names)) (length st.binds))
          + "in\n" + body;
      scopeText = st:
        let allNames = distinct (concatMap (b: b.names) st.binds);
        in scopeExpr st ("{\n" + concatStringsSep "" (map (x: "  ${replAttrName x} = ${replAttrName x};\n") allNames) + "}\n");
      scopeChain = st: scopeExpr st "";
      scopeFile = st: write st.i "scope" (scopeText st);
      # a binding line's key: a.b = 1 binds a (the REPL replaces the whole a); inherit lines stand alone
      keyOf = piece:
        let n = head (filter (x: !builtins.isList x) (builtins.split "[= ]" piece) ++ [ piece ]);
        in if hasPrefix "inherit" piece then piece else head (filter (x: x != "") (split "[.]" n) ++ [ n ]);
      # the names a binding piece binds: the attributes of `{ <piece> }` in the scope before it (k keeps each
      # piece's probe file its own, since the reads are lazy)
      namesOf = st: i: k: p:
        let f = write i "piece-${toString k}" ("{\n" + removeSuffix ";" (trim p) + ";\n}");
            v = builtins.tryEval (builtins.scopedImport (import (scopeFile st)) (builtins.toPath f));
        in if v.success then attrNames v.value else [ (keyOf p) ];
      evalIn = depth: st: i: tag: text:
        let
          f = write i tag text;
          # the pre-parse must see the bound names (the parser resolves variables), so it parses the scope chain
          # followed by the line
          check = write i "check-${tag}" (scopeChain st + text);
          parsed = runStatus [ "instantiate" "--parse" check ]; # a syntax error is not catchable in-process (tryEval takes eval errors only)
          # Nix's REPL catches every error from a line, but mlnix's tryEval does not catch all of them (arithmetic
          # type errors escape it in both Nix and mlnix), so a child first evaluates the line with the very printer
          # the value would be shown by: an error then ends that child, not this session.
          probe = if !parsed.ok then parsed else runStatus [ "eval" "--raw" (write i "show-${tag}" (scopeExpr st ("(import <nix/repl-print.nix> { }).print ${toString depth} (\n" + text + "\n)"))) ];
          r = if !probe.ok then null else builtins.tryEval (builtins.scopedImport (import (scopeFile st)) (builtins.toPath f));
          # the child's message for the line: the scope chain followed by the line, so the error is the one Nix
          # reports (the file's path is shown as «string», as Nix's string-rooted parse shows it)
          msgOf = replaceStrings [ check f ] [ "«string»" "«string»" ] (runMlnix [ "eval" "--read-write-mode" check ]);
        in if isNull r then { ok = false; msg = msgOf; incomplete = builtins.match ".*unexpected end of file.*" probe.msg != null; file = f; }
           else if r.success then { ok = true; value = r.value; file = f; }
           else let msg = msgOf; in { ok = false; msg = msg; incomplete = false; file = f; };
      # :t: a primop is a lambda to typeOf; the child's printed form says which builtin it is
      typeOfVal = r:
        if builtins.typeOf r.value != "lambda" then replType r.value
        else let m = trim (runMlnix [ "eval" "--read-write-mode" r.file ]);
                 nm = builtins.match "«primop ([^»]*)»" m;
             in if nm == null then "a function" else "the built-in function '${head nm}'";
      # a lambda's printed form carries its position, which only a child that parsed the file knows
      showVal = maxD: r:
        if builtins.typeOf r.value != "lambda" then replPrint maxD r.value
        else let m = trim (runMlnix [ "eval" "--read-write-mode" r.file ]);
             in if hasPrefix "«" m then ansi "34;1" (replaceStrings [ r.file ] [ "«string»" ] m) else ansi "34;1" "«lambda»";
      # Nix's forceAttrs error: its context line, then the type and the value (plain, as errors print)
      setErr = v: "error:\n       … while evaluating an attribute set to be merged in the global scope\n\n       error: expected a set but found ${replType v}: ${plainVal v}";
      plainVal = v: let t = builtins.typeOf v;
        in if t == "string" then replStr v else if t == "bool" then (if v then "true" else "false")
        else if t == "null" then "null" else if t == "set" || t == "list" then replPrint 10 v else toString v;
      addSet = st: v:
        let names = attrNames v; shown = genList (i: replAttrName (elemAt names i)) (if length names > 20 then 20 else length names);
        in st // {
          binds = st.binds ++ map (n: { piece = replAttrName n + " = " + replText v.${n}; names = [ n ]; }) names;
          err = st.err + "Added ${toString (length names)} variables.\n" + concatStringsSep ", " shown + "\n"
            + (if length names > 20 then "... and ${toString (length names - 20)} more; view with :ll\n" else "");
          last = v; };
      doLine = st: text0:
        let
          text = trim text0;
          bs = if hasSuffix ";" text then text else text + ";"; # Nix's parseReplBindings retries with the semicolon appended
          # a binding line is only parsed and its names read: Nix adds it to the scope as a thunk, so
          # `x = throw "t"` binds and fails when x is used, not at the binding
          b = runStatus [ "instantiate" "--parse" (write st.i "bind" (scopeChain st + "{\n" + bs + "\n}")) ];
          r = evalIn 1 st st.i "line" text;
          after = st // { i = st.i + 1; };
          pieces = filter (x: x != "") (replSplitTop ";" text);
          layers = genList (k: let p = elemAt pieces k; in { piece = p; names = namesOf st st.i k p; }) (length pieces);
        in
        if st.pending == [ ] && substring 0 1 text == "#" && builtins.match ".*\n.*" text == null then st // { pending = [ text0 ]; } # a comment alone does not parse: Nix reads on
        else if b.ok then after // { binds = st.binds ++ layers; }
        else if !r.ok && r.incomplete then st // { pending = [ text0 ]; }
        else if r.ok then after // { out = st.out + showVal 1 r + "\n"; }
        else after // { err = st.err + r.msg; };
      doCommand = st: text:
        let
          c = head (filter (x: x != "") (split "[ \t\n\r]+" text));
          a = trim (removePrefix c text);
          after = st // { i = st.i + 1; };
          r = evalIn (if elem c [ ":p" ":print" ] then 1000000000 else 1) st st.i "line" a;
          fail = st2: addErr st2 r.msg;
          addOut = st2: o: st2 // { out = st2.out + o; };
        in
        if elem c [ ":q" ":quit" ] then st // { quit = true; }
        else if elem c [ ":?" ":help" ] then addOut after replHelp
        else if elem c [ ":p" ":print" ] then
          (if !r.ok then fail after
           else if builtins.typeOf r.value == "string" then addOut after (r.value + "\n")
           else addOut after (showVal 1000000000 r + "\n"))
        else if c == ":t" then
          (if r.ok then addOut after (typeOfVal r + "\n")
           else if a == "" && r.incomplete then st // { pending = [ text ]; } # keeps reading, as Nix does
           else fail after)
        else if c == ":te" || c == ":trace-enable" then
          (if a == "false" || (a == "" && st.trace) then after // { trace = false; out = st.out + "not showing error traces\n"; }
          else if a == "true" || (a == "" && !st.trace) then after // { trace = true; out = st.out + "showing error traces\n"; }
          else addErr after "error: unexpected argument '${a}' to ${c}")
        else if elem c [ ":a" ":add" ] then
          (if !r.ok then fail after
           else if builtins.typeOf r.value != "set" then addErr after (setErr r.value)
           else addSet after r.value)
        else if elem c [ ":l" ":load" ] then
          (let norm = p: let go = q: if match ".*/\\./.*" q != null then go (replaceStrings [ "/./" ] [ "/" ] q) else q; in go p;
               path = norm (if hasPrefix "/" a then a else "${toString cwd}/${a}");
               pr = runStatus [ "instantiate" "--parse" path ]; # tryEval does not catch a parse error
               ld = builtins.tryEval (import path);
           in if !(pathExists path) then addErr after "error: path '${path}' does not exist"
           else if !pr.ok then addErr after pr.msg
           else if ld.success && builtins.typeOf ld.value == "set" then
                (let st2 = addSet after ld.value; in st2 // { loaded = st.loaded ++ [ { typed = a; abs = path; } ]; })
           else if ld.success then addErr after (setErr ld.value)
           else addErr after (runMlnix [ "eval" "--read-write-mode" path ]))
        else if elem c [ ":ll" ":last-loaded" ] then
          (if isNull st.last then addErr after "error: nothing has been loaded yet"
           else addOut after (concatStringsSep "" (map (n: n + "\n") (attrNames st.last))))
        else if elem c [ ":r" ":reload" ] then
          (let go = s: f:
                 let ld = builtins.tryEval (import f.abs); pre = s // { err = s.err + "Loading \"${f.typed}\"...\n"; };
                 in if ld.success && builtins.typeOf ld.value == "set" then addSet (pre // { loaded = s.loaded ++ [ f ]; }) ld.value
                 else addErr (pre // { loaded = s.loaded ++ [ f ]; }) (runMlnix [ "eval" "--read-write-mode" f.abs ]);
               st1 = foldl' go (after // { binds = [ ]; loaded = [ ]; }) st.loaded;
           in st1)
        else addErr after "error: unknown command '${c}'";
      step = st: raw: # each processed line ends with Nix's mainLoop newline (std::cout << std::endl), but a quit
        let go =
          (let joined = concatStringsSep "\n" (st.pending ++ [ raw ]);
               trimmed = trim joined;
           in
           if st.quit || st.failed then st # a failed start ends the session, as Nix's exit does
           else if st.pending == [ ] && trimmed == "" then st // { i = st.i + 1; }
           else if substring 0 1 trimmed == ":" then doCommand (st // { pending = [ ]; }) trimmed
           else doLine (st // { pending = [ ]; }) trimmed);
        in if go.quit || go.failed || go.pending != [ ] then go else go // { out = go.out + "\n"; }; # no newline for an incomplete line
      start =
        let base = { quit = false; i = 0; binds = [ ]; loaded = [ ]; pending = [ ]; out = ""; err = header; trace = false; last = null; failed = false; };
            addFile = s: f:
              let ld = builtins.tryEval (import f);
              in if ld.success && builtins.typeOf ld.value == "set" then
                   (let st2 = addSet s ld.value; in st2 // { loaded = s.loaded ++ [ f ]; })
                 else addErr s (runMlnix [ "eval" "--read-write-mode" f ]);
        in
        if !isNull p.file then addFile (base // { err = base.err + "Loading installable ''...\n"; }) (if hasPrefix "/" p.file then p.file else "${toString cwd}/${p.file}")
        else if !isNull p.expr then
          (let pre = base // { err = base.err + "Loading installable ''...\n"; i = 1; };
               r = evalIn 1 pre 0 "start" p.expr;
               st2 = if r.ok && builtins.typeOf r.value == "set" then addSet pre r.value
                     else if r.ok then addErr pre (setErr r.value)
                     else addErr pre r.msg;
           in st2)
        else if p.positional != [ ] then
          (let f = head p.positional; abs = if hasPrefix "/" f then f else "${toString cwd}/${f}"; st = fsLstat abs;
           in if isNull st
             then base // { err = base.err + "error: getting status of \"${abs}\": No such file or directory\n"; failed = true; }
             else if st.type != "directory"
             then base // { err = base.err + "error: path \"${abs}\" is not a flake (because it's not a directory)\n"; failed = true; }
             else if !(pathExists "${abs}/flake.nix")
             then base // { err = base.err + "error: path \"${abs}\" is not a flake (because it doesn't contain a 'flake.nix' file)\n"; failed = true; }
             else base // { err = base.err + "error: loading a flake as an installable is not supported yet\n"; failed = true; })
        else base;
      end = foldl' step start inputLines;
      done = if end.quit || end.failed then end else end // { out = end.out + "\n"; }; # Nix's getline at EOF prints a newline
      status = if done.failed then 1 else 0;
      finish = seq done.err (seq done.out (procRun { prog = "bash"; args = [ "-c" "rm -f \"$1\"/.mlnix-repl-\"$2\"-*; rm -r \"$3\"" "mlnix-repl" (toString cwd) sid tmp ]; })); # the temp files are read first
    in seq finish (say (builtins.unsafeDiscardStringContext done.out) (builtins.unsafeDiscardStringContext done.err) status); # the strings may carry a store path's context: printing does not need it

  # nix config show [NAME] (src/nix/config.cc CmdConfigShow): every setting as `name = value`, or one
  # setting's value; --json is not Nix's here yet (a name with --json is Nix's usage error).  The
  # command line's --option/--system/--store/--show-trace/--impure override the files, as Nix's flags do.
  overridesOf = p:
    let
      k = p.kept;
      step = acc: i:
        let a = elemAt k i; in
        if a == "--option" then acc ++ [ { name = elemAt k (i + 1); value = elemAt k (i + 2); } ]
        else if a == "--system" then acc ++ [ { name = "system"; value = elemAt k (i + 1); } ]
        else if a == "--store" then acc ++ [ { name = "store"; value = elemAt k (i + 1); } ]
        else if a == "--show-trace" then acc ++ [ { name = "show-trace"; value = "true"; } ]
        else acc;
    in foldl' step (if p.impure then [ { name = "pure-eval"; value = "false"; } ] else [ ]) (genList (i: i) (length k));
  configCommand = rest:
    let p = parsed "config" rest; in
    if p.positional == [ ] then multiUsage "config" [ "show" ]
    else if head p.positional != "show" then usageError "'${head p.positional}' is not a recognised command"
    else configShow p (tail p.positional);
  configShow = p: names:
    let
      c = configWith (overridesOf p);
      name = if names == [ ] then null else head names;
      json = elem "--json" p.kept;
    in
    if length names > 1 then usageError "unexpected argument '${elemAt names 1}'"
    else if json && !(isNull name) then usageError "'--json' is not supported when specifying a setting name"
    else if json then say "" "error: '--json' is not supported yet\n" 1
    else if isNull name then say c.keyValue "" 0
    else if isNull (c.get name) then say "" "error: could not find setting '${name}'\n" 1
    else say (c.showName name + "\n") "" 0;

  # -- the commands -----------------------------------------------------------------------------------------------
  command = cmd: rest:
    if cmd == "--version" then "nix (mlnix) 2.35.4\n"
    else if cmd == "build" then
      let p = parsed cmd rest; is = installablesOf p; in seq (builtins.all (fetched p) (if isNull p.expr && isNull p.file then is else [ ])) (procExec { prog = self; args = withSettings ([ "build" "--nix-cli" ] ++ p.kept ++ exprArgs p is); })
    else if cmd == "eval" then
      let p = oneInstallable (parsed cmd rest); in procExec { prog = self; args = withSettings ([ "eval" "--read-write-mode" ] ++ p.kept ++ exprArgs p (installablesOf p)); }
    else if cmd == "run" then run rest
    else if cmd == "develop" || cmd == "print-dev-env" then devEnv cmd rest
    else if cmd == "shell" then shell rest
    else if cmd == "env" then (if rest == [ ] then multiUsage "env" [ "shell" ] else if head rest == "shell" then shell (tail rest) else usageError "'${head rest}' is not a recognised command")
    else if cmd == "profile" then
      (if rest == [ ] then multiUsage "profile" [ "add" "diff-closures" "history" "list" "remove" "rollback" "upgrade" "wipe-history" ] else profile (head rest) (tail rest))
    else if cmd == "derivation" then
      (if rest == [ ] then multiUsage "derivation" [ "add" "show" ]
      else if head rest != "show" then usageError "'${head rest}' is not a recognised command"
      else
        let p = parsed "derivation show" (tail rest); list = xs: "[ ${concatStringsSep " " (map quote xs)} ]"; in
        procExec { prog = self; args = withSettings ([ "eval" "--raw" "--read-write-mode" ] ++ p.kept ++ [ "-E" "(import <nix/derivation-show.nix>) { args = ${list (if p.positional == [ ] then [ "." ] else p.positional)}; recursive = ${if p.recursive then "true" else "false"}; storeArgs = ${list p.kept}; cwd = ${quote (toString cwd)}; }" ]); })
    else if cmd == "hash" then
      (if rest == [ ] then usageError "nix hash requires a sub-command. Available sub-commands:\n\n         · convert\n         · file\n         · path\n         · to-base16\n         · to-base32\n         · to-base64\n         · to-sri"
       else if elem (head rest) [ "path" "file" ] then nixHash "nix" (head rest) (tail rest)
       else if head rest == "convert" then hashConvert (tail rest)
       else if elem (head rest) [ "to-base16" "to-base32" "to-base64" "to-sri" ] then hashToBase (head rest) (tail rest)
       else if hasPrefix "-" (head rest) then usageError "unrecognised flag '${head rest}'"
       else usageError "'${head rest}' is not a recognised command")
    else if cmd == "repl" then repl rest null
    else if cmd == "config" then configCommand rest
    else if cmd == "__repl-lines" then repl (tail rest) (head rest)
    else if cmd == "store" || cmd == "path-info" || cmd == "log" || cmd == "why-depends" then storeCommand (if cmd == "store" then rest else [ cmd ] ++ rest)
    else if cmd == "flake" then flakeCommand rest
    else if cmd == "nar" then narCommand rest
    else if cmd == "copy" then copyCommand rest
    else if cmd == "edit" then edit rest
    else if cmd == "registry" then registry rest
    else if cmd == "search" then search rest
    else if cmd == "key" then keyCommand rest
    else if cmd == "fmt" || (cmd == "formatter" && rest != [ ] && head rest == "run") then fmt (if cmd == "fmt" then rest else tail rest)
    else if cmd == "formatter" then (if rest == [ ] then multiUsage "formatter" [ "build" "run" ] else usageError "'${head rest}' is not a recognised command")
    else usageError "'${cmd}' is not a recognised command";
  line = splitCommand [ ] args;

  # nix-collect-garbage as Nix's (mlnix runs this file with "__collect-garbage" first when called by that name): with
  # -d (--delete-older-than Nd: only generations older than N days, the newest of those kept) every profile's old
  # generations removed first, in ~/.local/state/nix/profiles, $NIX_STATE_DIR/profiles and the default profile's
  # directory (Nix's removeOldGenerations: a symlink there whose target has "link" in it is a profile, a directory is
  # searched in turn), then nix-store --gc, or with --dry-run how many paths would go.
  collectGarbage = argv:
    let
      dryRun = elem "--dry-run" argv;
      usage = msg: procExec { prog = self; args = [ "__usage" msg "nix-collect-garbage" ]; };
      older = let i = builtins.filter (k: elemAt argv k == "--delete-older-than") (genList (k: k) (length argv)); in
        if i == [ ] then null else if head i + 1 >= length argv then usage "'--delete-older-than' requires an argument" else elemAt argv (head i + 1);
      before = if isNull older then null else olderThan usage older;
      removeOld = elem "-d" argv || elem "--delete-old" argv || !(isNull older);
      gcArgs = filter (a: !(elem a [ "-d" "--delete-old" "--dry-run" "--delete-older-than" ]) && a != older) argv;
      nsd = let x = getEnv "NIX_STATE_DIR"; in if x != "" then x else "/nix/var/nix";
      def = let l = fsLstat "${home}/.nix-profile"; in if isNull l || l.type != "symlink" then null else l.target;
      dirs = attrNames (builtins.listToAttrs (map (d: { name = d; value = null; }) [ "${stateHome}/nix/profiles" "${nsd}/profiles"
        (if isNull def then "${stateHome}/nix/profiles" else builtins.dirOf (if hasPrefix "/" def then def else "${home}/${def}")) ]));
      inDir = dir: if !(pathExists dir) then [ ] else concatMap (n:
        let s = fsLstat "${dir}/${n}"; in
        if s.type == "directory" then inDir "${dir}/${n}"
        else if s.type != "symlink" || isNull (match ".*link.*" s.target) then [ ]
        else [ "removing old generations of profile ${dir}/${n}\n" ] ++ deleteGenerations (generationsOf dir n) before dryRun)
        (attrNames (readDir dir));
    in
    # the arguments are checked before anything acts (a check left lazy never fires: the sweep would run regardless)
    seq before (
    if elem "--help" argv || elem "--version" argv then procExec { prog = self; args = [ "__legacy" "nix-collect-garbage" (if elem "--help" argv then "--help" else "--version") ]; }
    else note (concatStringsSep "" (if removeOld then concatMap inDir dirs else [ ]))
      (if dryRun then "${toString (length (lines (runSelf ([ "store" "--gc" "--print-dead" ] ++ gcArgs))))} store paths would be deleted\n"
      else procExec { prog = self; args = withSettings ([ "store" "--gc" ] ++ gcArgs); }));

  # nix-prefetch-url as Nix's (mlnix runs this file with "__prefetch-url" first when called by that name): URL [HASH].
  # The file downloaded into a fresh temporary directory (as "tmp"; with --unpack unpacked there: its one entry, else
  # all of it), added under --name (else the URL's last non-empty path segment) flat, or as a NAR with --unpack or
  # --executable, hashed with --type (SHA-256); "path is 'P'" on stderr, the hash on stdout (MD5's in base16, else nix32),
  # then P with --print-path (or PRINT_PATH=1).  With HASH, a path already there under it is taken as it is.
  prefetchUrl = argv:
    let
      usage = msg: procExec { prog = self; args = [ "__usage" msg "nix-prefetch-url" ]; };
      go = acc: xs: if xs == [ ] then acc else
        let a = head xs; r = tail xs; in
        if elem a [ "--type" "--name" "--store" "--store-dir" "-I" "--arg" "--argstr" "--option" ] then
          (if r == [ ] then usage "'${a}' requires an argument"
          else go (acc // { ${substring 2 4 a} = head r; }) (if elem a [ "--arg" "--argstr" "--option" ] && tail r != [ ] then tail (tail r) else tail r))
        else if elem a [ "--print-path" "--unpack" "--executable" ] then go (acc // { ${a} = true; }) r
        else if elem a [ "--help" "--version" ] then procExec { prog = self; args = [ "__legacy" "nix-prefetch-url" a ]; }
        else if hasPrefix "-" a && a != "-" then usage "unrecognised flag '${a}'"
        else go (acc // { args = acc.args ++ [ a ]; }) r;
      o = go { args = [ ]; type = "sha256"; name = null; "--print-path" = getEnv "PRINT_PATH" == "1"; "--unpack" = false; "--executable" = false; } argv;
      url = head o.args;
      recursive = o."--unpack" || o."--executable";
      # Nix's lastPathSegment: the URL's path (after scheme://authority, before ? and #), its last non-empty segment
      m = match "[a-zA-Z][a-zA-Z0-9+.-]*://[^/?#]*([^?#]*).*" url;
      segs = filter (s: builtins.isString s && s != "") (split "/" (if isNull m then url else head m));
      name = if !(isNull o.name) then o.name else if segs == [ ] then null else elemAt segs (length segs - 1);
      expected = if length o.args < 2 then null else builtins.convertHash { hash = elemAt o.args 1; hashAlgo = o.type; toHashFormat = "sri"; };
      algo = if isNull expected then o.type else head (match "([a-z0-9]+)-.*" expected);
      fetched = builtins.storePrefetch { inherit url name algo recursive expected; unpack = o."--unpack"; executable = o."--executable"; };
      shown = builtins.convertHash { hash = fetched.hash; hashAlgo = algo; toHashFormat = if algo == "md5" then "base16" else "nix32"; };
    in
    if length o.args > 2 then usage "too many arguments"
    else if o.args == [ ] then usage "you must specify a URL"
    else if isNull name then say "" "error: cannot figure out file name for '${url}'\n" 1
    else note (if o."--print-path" then "" else "path is '${fetched.path}'\n") "${shown}\n${if o."--print-path" then "${fetched.path}\n" else ""}";

  # -- nix-env: Nix 2.35.4's (src/nix/nix-env/nix-env.cc, libstore/profiles.cc) -----------------------------------------
  # mlnix runs this file with "__env" first when called by that name.  Every run makes ~/.nix-defexpr (its channels
  # links) when it is missing, as Nix's does; an operation but --version then takes its profile: -p, $NIX_PROFILE, else
  # ~/.nix-profile (made a link to the profiles directory's `profile` when missing).  Operations: --query (-q) of the
  # profile's derivations or, with -a, of -f FILE's (else ~/.nix-defexpr's: <nix/env.nix>, in a child evaluation that
  # takes --arg and --argstr), with selectors and Nix's columns, --json or --xml; --list-generations, --rollback,
  # --switch-generation (-G), --delete-generations, --switch-profile (-S), --version; --install (-i), --uninstall (-e),
  # --upgrade (-u), --set-flag and --set (envWrite).
  nixEnv = argv:
    let
      usage = msg: procExec { prog = self; args = [ "__usage" msg "nix-env" ]; };
      fail = msg: say "" (errorWords msg) 1;
      ops = { "--install" = "install"; "-i" = "install"; "--uninstall" = "uninstall"; "-e" = "uninstall"; "--upgrade" = "upgrade"; "-u" = "upgrade";
        "--set-flag" = "set-flag"; "--set" = "set"; "--query" = "query"; "-q" = "query"; "--switch-profile" = "switch-profile"; "-S" = "switch-profile";
        "--switch-generation" = "switch-generation"; "-G" = "switch-generation"; "--rollback" = "rollback"; "--list-generations" = "list-generations";
        "--delete-generations" = "delete-generations"; "--version" = "version"; };
      # Nix's Args: a group of short flags split (-qaP: -q -a -P; at a non-letter the rest is one argument)
      splitShort = a: let n = builtins.stringLength a; stop = foldl' (k: j: if k == n && match "[a-zA-Z]" (substring j 1 a) == null then j else k) n (genList (j: j + 2) (n - 2)); in
        [ (substring 0 2 a) ] ++ genList (j: "-${substring (j + 2) 1 a}") (stop - 2) ++ (if stop == n then [ ] else [ (substring stop (n - stop) a) ]);
      need = a: r: k: if r == [ ] then usage "'${a}' requires an argument" else k (head r) (tail r);
      go = acc: xs:
        if xs == [ ] then acc
        else let a = head xs; r = tail xs; in
          if match "-[a-zA-Z].+" a != null then go acc (splitShort a ++ r)
          else if ops ? ${a} then (if acc.op != null && acc.op != ops.${a} then usage "only one operation may be specified" else go (acc // { op = ops.${a}; }) r)
          else if a == "--help" then go (acc // { help = true; }) r
          else if elem a [ "--profile" "-p" ] then need a r (v: go (acc // { profile = absPath v; }))
          else if elem a [ "--file" "-f" ] then need a r (v: go (acc // { file = v; }))
          else if a == "--system-filter" then need a r (v: go (acc // { systemFilter = v; }))
          else if a == "--dry-run" then go (acc // { dryRun = true; notes = acc.notes + "(dry run; not doing anything)\n"; }) r
          else if elem a [ "--prebuilt-only" "-b" ] then go acc r
          else if elem a [ "--arg" "--argstr" ] then need a r (n: r2: need a r2 (v: go (acc // { evalArgs = acc.evalArgs ++ [ a n v ]; })))
          else if elem a [ "--store" "--store-dir" ] then need a r (v: go (acc // { evalArgs = acc.evalArgs ++ [ a v ]; storeArgs = acc.storeArgs ++ [ a v ]; }))
          else if a == "-I" then need a r (v: go (acc // { evalArgs = acc.evalArgs ++ [ a v ]; }))
          else if a == "--option" then need a r (_: r2: need a r2 (_: go acc))
          else if elem a [ "--include" "--force-name" ] then need a r (_: go acc)
          else if hasPrefix "-" a then
            (if a == "--from-profile" || (acc.op == "query" && elem a [ "-A" "--attr" ]) || (acc.op == "install" && a == "--priority")
             then need a r (v: go (acc // { flags = acc.flags ++ [ a v ]; })) else go (acc // { flags = acc.flags ++ [ a ]; }) r)
          else go (acc // { opArgs = acc.opArgs ++ [ a ]; }) r;
      p = go { op = null; help = false; profile = null; file = null; dryRun = false; notes = ""; systemFilter = "*"; evalArgs = [ ]; storeArgs = [ ]; flags = [ ]; opArgs = [ ]; } argv;
      defexpr = "${home}/.nix-defexpr";
      profilesDir = "${stateHome}/nix/profiles";
      setup = if !(isNull (fsLstat defexpr)) then null else seqAll [ (mkdirs profilesDir) (mkdirs defexpr)
        (fsSymlink { target = "${profilesDir}/channels"; link = "${defexpr}/channels"; })
        (fsSymlink { target = "/nix/var/nix/profiles/per-user/root/channels"; link = "${defexpr}/channels_root"; }) ];
      userLink = "${home}/.nix-profile";
      profile = if p.profile != null then p.profile else let e = getEnv "NIX_PROFILE"; in if e != "" then e
        else seq (if isNull (fsLstat userLink) then seqAll [ (mkdirs profilesDir) (fsSymlink { target = "${profilesDir}/profile"; link = userLink; }) ] else null)
          (let t = (fsLstat userLink).target; in if isNull t then userLink else if hasPrefix "/" t then t else "${home}/${t}");
      pr = { path = profile; dir = builtins.dirOf profile; name = baseNameOf profile; } // generationsOf (builtins.dirOf profile) (baseNameOf profile);
      # Nix's lockProfile: PROFILE.lock made, and removed when the operation ends
      locked = x: seq (fsWrite { path = "${profile}.lock"; text = ""; }) (seq (builtins.fsUnlink "${profile}.lock") x);
      noFlags = x: if p.flags != [ ] then usage "unknown flag '${head p.flags}'" else x;
      noArgs = x: noFlags (if p.opArgs != [ ] then usage "no arguments expected" else x);
      switchTo = dst: note "switching profile from version ${toString (if isNull pr.cur then 0 else pr.cur)} to ${toString dst.n}\n"
        (if p.dryRun then "" else seq (switchLink pr dst.path) "");
      genNum = s: if match "[0-9]+" s == null then null else fromJSON s;
      op = p.op;
    in
    seq setup (seq p (
      if p.help then procExec { prog = self; args = [ "__legacy" "nix-env" "--help" ]; }
      else if isNull op then usage "no operation specified"
      else if op == "version" then procExec { prog = self; args = [ "__legacy" "nix-env" "--version" ]; }
      else note p.notes (seq profile (
        if op == "query" then envQuery p profile
        else if op == "list-generations" then noArgs (locked (concatStringsSep "" (map (g:
          "${pad 4 (toString g.n)}   ${localStamp g.t}   ${if g.n == pr.cur then "(current)" else ""}\n") pr.gens)))
        else if op == "rollback" then noArgs (locked (let o = filter (g: pr.cur != null && g.n < pr.cur) pr.gens; in
          if o == [ ] then fail "no profile version older than the current (${toString (if isNull pr.cur then 0 else pr.cur)}) exists" else switchTo (elemAt o (length o - 1))))
        else if op == "switch-generation" then noFlags (if length p.opArgs != 1 then usage "exactly one argument expected"
          else let n = genNum (head p.opArgs); d = filter (g: g.n == n) pr.gens; in
            if isNull n then usage "expected a generation number" else locked (if d == [ ] then fail "profile version ${toString n} does not exist" else switchTo (head d)))
        else if op == "switch-profile" then noFlags (if length p.opArgs != 1 then usage "exactly one argument expected"
          else let t = head p.opArgs; in seq (switchLink { dir = home; name = ".nix-profile"; path = userLink; } (if hasPrefix "/" t then t else "${toString cwd}/${t}")) "")
        # Nix's opDeleteGenerations: `old`, Nd (older than N days, the newest of those kept), +N (N kept from the current
        # one down, newer ones too), else version numbers (never the current one)
        else if op == "delete-generations" then noFlags (locked (let a = p.opArgs; one = length a == 1; x = if a == [ ] then "" else head a; in
          note (concatStringsSep "" (
            if one && x == "old" then deleteGenerations pr null p.dryRun
            else if one && match ".*d.*" x != null then deleteGenerations pr (olderThan usage x) p.dryRun
            else if one && match ".*[+].*" x != null then
              (let m = genNum (substring 1 (builtins.stringLength x) x); newer = reverse pr.gens;
                   at = let i = filter (k: (elemAt newer k).n == pr.cur) (genList (k: k) (length newer)); in if i == [ ] then length newer else head i;
                   gone = length newer - at - m; in
                if builtins.stringLength x < 2 then fail "invalid number of generations '${x}'"
                else if isNull m then fail "invalid number of generations to keep '${x}'"
                else if m == 0 then fail "Must keep at least one generation, otherwise the current one would be deleted"
                else removeVersions p.dryRun (genList (k: elemAt newer (at + m + k)) (if gone > 0 then gone else 0)))
            else let ns = map (s: let n = genNum s; in if isNull n then usage "invalid generation number '${s}'" else n) a; in
              if pr.cur != null && elem pr.cur ns then fail "cannot delete current version of profile ${toJSON profile}" # (PathFmt: quoted)
              else removeVersions p.dryRun (filter (g: elem g.n ns) pr.gens))) ""))
        else envWrite p profile pr))));

  # nix-env --query (Nix's opQuery): the installed derivations (the profile's manifest.nix) or with -a those of -f FILE
  # (else ~/.nix-defexpr), filtered by --system-filter and the selectors (a NAME regex and a VERSION: Nix's DrvName),
  # sorted by name ignoring case; then Nix's columns (-s the status IPS, -P the attribute path, the name, -c the
  # comparison with the other side's versions, --system, --drv-path, --out-path, --description) as printTable aligns
  # them, or --json (nlohmann's dump(2), by attribute path) or --xml (Nix's XMLWriter).  Nothing here substitutes, so
  # S is never set.
  envQuery = p: profile:
    let
      usage = msg: procExec { prog = self; args = [ "__usage" msg "nix-env" ]; };
      fail = msg: say "" (errorWords msg) 1;
      fl = p.flags;
      canon = { "--status" = "status"; "-s" = "status"; "--no-name" = "noName"; "--system" = "system"; "--description" = "description";
        "--compare-versions" = "compare"; "-c" = "compare"; "--drv-path" = "drvPath"; "--out-path" = "outPath"; "--meta" = "meta";
        "--xml" = "xml"; "--json" = "json"; "--attr-path" = "attrPath"; "-P" = "attrPath"; };
      q = foldl' (acc: k: let f = elemAt fl k; in
          if acc.skip || acc.bad != null then acc // { skip = false; }
          else if elem f [ "-A" "--attr" ] then acc // { attr = elemAt fl (k + 1); skip = true; }
          else if f == "--installed" then acc // { available = false; }
          else if elem f [ "--available" "-a" ] then acc // { available = true; }
          else if canon ? ${f} then acc // { ${canon.${f}} = true; }
          else acc // { bad = f; })
        { skip = false; bad = null; attr = ""; available = false; status = false; noName = false; system = false; description = false; compare = false;
          drvPath = false; outPath = false; meta = false; xml = false; json = false; attrPath = false; } (genList (k: k) (length fl));
      want = { paths = q.outPath || q.status; inherit (q) drvPath meta description; }; # (a set with an outPath is that path to toJSON)
      avail = if !(q.available || q.compare) then [ ] else filter (e: p.systemFilter == "*" || e.system == p.systemFilter) (envElements p want (envSource p fail) [ q.attr ]);
      installed = if q.available && !q.compare && !q.status then [ ] else envInstalled p want fail profile;
      all = if q.available then avail else installed;
      other = if q.available then installed else avail;
      picked = filterBySelector fail false all p.opArgs;
      upper = replaceStrings (lowerChars) (upperChars);
      elems = builtins.sort (a: b: upper a.name < upper b.name) picked;
      instPaths = map (e: e.path) installed;
      # Nix's compareVersionAgainstSet: '<' a newer version on the other side, '=' the same, '>' only older, '-' none
      cmp = e: foldl' (st: i: if i.pname != e.pname then st else let d = builtins.compareVersions e.version i.version; in
          if d < 0 then { c = "<"; v = i.version; }
          else if st.c != "<" && d == 0 then { c = "="; v = i.version; }
          else if st.c != "<" && st.c != "=" && d > 0 then { c = ">"; v = if st.v == "" || builtins.compareVersions st.v i.version < 0 then i.version else st.v; }
          else st) { c = "-"; v = "?"; } other;
      status = e: { i = elem e.path instPaths; p = builtins.storeInfo e.path != null; };
      outs = e: concatStringsSep ";" (map (o: if o == "out" then e.outputs.${o} else "${o}=${e.outputs.${o}}") (attrNames e.outputs));
      row = e: (if q.status then [ (let s = status e; in "${if s.i then "I" else "-"}${if s.p then "P" else "-"}-") ] else [ ])
        ++ (if q.attrPath then [ e.attrPath ] else [ ]) ++ (if q.noName then [ ] else [ e.name ])
        ++ (if q.compare then [ (let c = cmp e; in "${c.c} ${c.v}") ] else [ ])
        ++ (if q.system then [ e.system ] else [ ]) ++ (if q.drvPath then [ (if isNull e.drvPath then "-" else e.drvPath) ] else [ ])
        ++ (if q.outPath then [ (outs e) ] else [ ]) ++ (if q.description then [ e.description ] else [ ]);
      json = e: { inherit (e) name pname version system outputName; outputs = if q.outPath then e.outputs else mapAttrs (_: _: null) e.outputs; }
        // (if q.drvPath && !(isNull e.drvPath) then { inherit (e) drvPath; } else { }) // (if q.meta then { inherit (e) meta; } else { });
      xmlEsc = replaceStrings [ "\"" "<" ">" "&" "\n" ] [ "&quot;" "&lt;" "&gt;" "&amp;" "&#xA;" ];
      xattrs = as: concatStringsSep "" (map (k: " ${k}=\"${xmlEsc as.${k}}\"") (attrNames as));
      xmeta = n: v: let t = if builtins.isString v then "string" else if builtins.isInt v then "int" else if builtins.isFloat v then "float"
          else if builtins.isBool v then "bool" else "strings"; in
        if isNull v then "" else if t != "strings" then "    <meta${xattrs { name = n; type = t; value = if t == "bool" then (if v then "true" else "false") else toString v; }} />\n"
        else "    <meta${xattrs { name = n; type = t; }}>\n${concatStringsSep "" (if builtins.isList v
            then map (x: if builtins.isString x then "      <string${xattrs { value = x; }} />\n" else "") v
            else mapAttrsToList (k: x: if builtins.isString x then "      <string${xattrs { type = k; value = x; }} />\n" else "") v)}    </meta>\n";
      xitem = e: let s = status e; c = cmp e; in
        "  <item${xattrs ({ inherit (e) attrPath name pname version outputName; } // (if e.system != "" then { inherit (e) system; } else { })
          // (if q.status then { installed = if s.i then "1" else "0"; valid = if s.p then "1" else "0"; substitutable = "0"; } else { })
          // (if q.compare && c.c != "-" then { versionDiff = c.c; maxComparedVersion = c.v; } else { })
          // (if q.drvPath && !(isNull e.drvPath) then { inherit (e) drvPath; } else { })
          // (if q.description && e.description != "" then { inherit (e) description; } else { }))}>\n"
        + concatStringsSep "" (map (o: "    <output${xattrs ({ name = o; } // (if q.outPath then { path = e.outputs.${o}; } else { }))} />\n") (attrNames e.outputs))
        + (if q.meta then concatStringsSep "" (mapAttrsToList xmeta e.meta) else "") + "  </item>\n";
    in
    if q.bad != null then usage "unknown flag '${q.bad}'"
    else if q.attrPath && !q.available then usage "--attr-path(-P) only works with --available"
    else seq installed (seq avail (seq picked (
      if q.json then "${dump2 "" (builtins.listToAttrs (map (e: { name = e.attrPath; value = json e; }) elems))}\n"
      else if q.xml then "<?xml version='1.0' encoding='utf-8'?>\n<items>\n${concatStringsSep "" (map xitem elems)}</items>\n"
      else table (map row elems))));
  # Nix's absPath: relative to the working directory, `.`, `..` and repeated slashes resolved
  absPath = v: "/${concatStringsSep "/" (foldl' (acc: c: if c == "" || c == "." then acc else if c == ".." then (if acc == [ ] then [ ] else init acc) else acc ++ [ c ])
    [ ] (filter builtins.isString (split "/" (if hasPrefix "/" v then v else "${toString cwd}/${v}"))))}";
  # nix-env's source expression (Nix's lookupFileArg and loadSourceExpr): -f FILE (a directory: its default.nix), else
  # ~/.nix-defexpr; a directory of channels is no expression here (`[ ]`)
  envSource = p: fail:
    let source = if isNull p.file then "${home}/.nix-defexpr" else if hasPrefix "/" p.file then p.file else "${toString cwd}/${p.file}";
        l = fsLstat (resolveLink source); in
    if isNull l then fail "path '${source}' does not exist"
    else if l.type == "directory" then (if pathExists "${source}/default.nix" then "import ${quote "${source}/default.nix"}" else "[ ]")
    else "import ${quote source}";
  # nix-env's elements of an expression (<nix/env.nix>, evaluated in a child that takes --arg and --argstr: with none, a
  # function at the top stays one, as Nix's nix-instantiate leaves it), along each attribute path, as `want` asks
  envElements = p: want: root: attrPaths: fromJSON (runSelf ([ "instantiate" "--eval" "--strict" "--json" "--read-write-mode" ] ++ p.evalArgs ++ [ "-E"
    "${if builtins.any (a: elem a [ "--arg" "--argstr" ]) p.evalArgs then "{ ... }@autoArgs:" else "let autoArgs = { }; in"} import <nix/env.nix> { root = ${root}; inherit autoArgs; attrPaths = builtins.fromJSON ${quote (toJSON attrPaths)}; want = builtins.fromJSON ${quote (toJSON want)}; }" ]));
  # Nix's queryInstalled: a profile's elements, from its manifest.nix (none without one; a `nix profile` profile refused)
  envInstalled = p: want: fail: profile:
    let prof = resolveLink profile; m = resolveLink "${prof}/manifest.nix"; in
    if pathExists (real "${prof}/manifest.json") then fail "profile ${toJSON profile} is incompatible with 'nix-env'; please use 'nix profile' instead"
    else if pathExists (real m) then envElements p want "import ${quote m}" [ "" ] else [ ];
  # Nix's DrvName.matches: the name a regex (\"*\" any), the version equal when given
  drvMatches = d: e: (d.name == "*" || match d.name e.pname != null) && (d.version == "" || d.version == e.version);
  # Nix's queryMetaInt "priority" (an integer, or a string of one; else 0) and queryMetaBool "keep"
  prioOf = e: let x = e.metaValid.priority or 0; m = if builtins.isString x then match "(-?)0*([0-9]+)" x else null; in
    if builtins.isInt x then x else if m != null then (if head m == "-" then 0 - fromJSON (elemAt m 1) else fromJSON (elemAt m 1)) else 0;
  isKeep = e: let k = e.metaValid.keep or false; in k == true || k == "true";
  # Nix's filterBySelector: each selector's matches in order (with newestOnly, pickNewestOnly's best of each name: this
  # system's, then the highest priority, then the newest version, in name order), each element once; a selector
  # matching none is an error, with up to three names that start like it
  filterBySelector = fail: newestOnly: all: args:
    let
      ks = genList (k: k) (length all);
      newest = hits: let r = foldl' (st: k: let m = elemAt all k; c = st.${m.pname} or null; cur = elemAt all c;
          sys = if c == null then 1 else if m.system == cur.system then 0 else if m.system == builtins.currentSystem then 1 else if cur.system == builtins.currentSystem then -1 else 0;
          cmp = if sys != 0 then sys else if prioOf cur != prioOf m then (if prioOf cur > prioOf m then 1 else -1) else builtins.compareVersions m.version cur.version; in
        if cmp > 0 then st // { ${m.pname} = k; } else st) { } hits; in map (n: r.${n}) (attrNames r);
      sels = map (s: let d = builtins.parseDrvName s; hits = filter (k: drvMatches d (elemAt all k)) ks; in
        { inherit s d; n = length hits; hits = if newestOnly then newest hits else hits; }) (if args == [ ] then [ "*" ] else args);
      bad = filter (x: x.n == 0 && x.s != "*") sels;
      near = n: foldl' (acc: e: if length acc >= 3 || !(hasPrefix n e.pname) then acc else uniq (acc ++ [ e.pname ])) [ ] all;
    in
    if bad != [ ] then fail "selector '${(head bad).s}' matches no derivations${let n = near (head bad).d.name; in if n == [ ] then "" else ", maybe you meant:${concatStringsSep "" (map (x: "\n${x}") n)}"}"
    else map (elemAt all) (foldl' (acc: x: acc ++ filter (k: !(elem k acc)) x.hits) [ ] sels);
  # libstdc++'s std::partition (bidirectional: from both ends, swapping), as Nix's uninstall leaves its elements:
  # { arr; split } (pred true before split)
  stdPartition = pred: arr0:
    let
      swap = arr: i: j: genList (k: if k == i then elemAt arr j else if k == j then elemAt arr i else elemAt arr k) (length arr);
      fwd = arr: i: last: if i == last then i else if pred (elemAt arr i) then fwd arr (i + 1) last else i;
      back = arr: first: j: if j == first then j else if !(pred (elemAt arr j)) then back arr first (j - 1) else j;
      loop = arr: first: last: let f = fwd arr first last; in
        if f == last then { inherit arr; split = f; }
        else let l = back arr f (last - 1); in if l == f then { inherit arr; split = f; } else loop (swap arr f l) (f + 1) l;
    in loop arr0 0 (length arr0);
  # Nix's printAmbiguous: a set's attributes in name order as `{ a = V; }`, a list as `[ V ]`, strings as literals
  ambiguous = v:
    if builtins.isAttrs v then "{ ${concatStringsSep "" (map (k: "${k} = ${ambiguous v.${k}}; ") (attrNames v))}}"
    else if builtins.isList v then "[ ${concatStringsSep "" (map (x: "${ambiguous x} ") v)}]"
    else if builtins.isString v then quote v else if builtins.isBool v then (if v then "true" else "false")
    else if isNull v then "null" else toString v;
  # nix-env's builds (Nix's buildPaths: by name, as its worker takes them; no printMissing, no warning)
  envBuild = p: ds: if ds == [ ] then null else
    runSelf ([ "store" "--nix-env" ] ++ p.storeArgs ++ [ "-r" ] ++ builtins.sort (a: b: pathName a < pathName b || (pathName a == pathName b && a < b)) ds);
  # Nix's printMissing of elements: the derivations to be built
  envMissing = p: es: let ds = filter (d: d != null) (map (e: e.drvPath) es); in if ds == [ ] then null else runSelf ([ "store" "-r" "--dry-run" ] ++ p.storeArgs ++ ds);
  # Nix's createGeneration and switchLink: PROFILE-(N+1)-link rooted at the path unless the newest version links there
  # already, then PROFILE switched to that version
  switchVersion = storeArgs: pr: path:
    let last = if pr.gens == [ ] then null else elemAt pr.gens (length pr.gens - 1);
        same = last != null && (fsLstat last.path).target == path;
        gen = if same then last.path else "${pr.dir}/${pr.name}-${toString ((if isNull last then 0 else last.n) + 1)}-link"; in
    seqAll [ (mkdirs pr.dir) (if same then null else runSelf ([ "store" ] ++ storeArgs ++ [ "-r" path "--add-root" gen ])) (switchLink pr gen) ];
  # Nix's createUserEnv: the elements' derivations built, their manifest (each as a pseudo-derivation: type, name,
  # system, outPath, outputs and each one's outPath, its valid meta; Nix's printAmbiguous of the list) added as
  # env-manifest.nix referring to the outputs it installs, Nix's buildenv.nix built on it, the profile switched to that
  userEnv = p: pr: els:
    let
      pseudo = e: { type = "derivation"; inherit (e) name; outPath = e.path; outputs = attrNames e.install; meta = e.metaValid; }
        // (if e.system == "" then { } else { inherit (e) system; }) // mapAttrs (o: path: { outPath = path; }) e.install;
      list = map pseudo els;
      refs = uniq (concatMap (e: builtins.attrValues e.install) els);
      manifest = builtins.toFile "env-manifest.nix" (builtins.appendContext (ambiguous list) (builtins.listToAttrs (map (r: { name = r; value = { path = true; }; }) refs)));
      env = import <nix/buildenv.nix> { derivations = list; inherit manifest; };
    in seq (seqAll [ (envBuild p (filter (d: d != null) (map (e: e.drvPath) els))) (envBuild p [ (builtins.unsafeDiscardStringContext env.drvPath) ])
      (switchVersion p.storeArgs pr (builtins.unsafeDiscardStringContext env.outPath)) ]) "";
  # Nix's builtin:buildenv (mlnix runs `nix __buildenv` in the user environment derivation's environment): each of
  # $derivations' packages (ACTIVE PRIORITY N PATH...) linked into $out as Nix's buildProfile links them, then
  # $out/manifest.nix to $manifest; a conflict is the builder's error
  buildEnv =
    let
      toks = filter (t: builtins.isString t && t != "") (split "[ \t\n]+" (getEnv "derivations"));
      pkgs = i: if i >= length toks then [ ] else let c = fromJSON (elemAt toks (i + 2)); in
        [ { active = elemAt toks i != "false"; priority = fromJSON (elemAt toks (i + 1)); storePaths = genList (k: elemAt toks (i + 3 + k)) c; } ] ++ pkgs (i + 3 + c);
      ps = pkgs 0;
      tree = profileTree (builtins.listToAttrs (genList (k: { name = toString k; value = elemAt ps k; }) (length ps)));
      out = getEnv "out";
    in
    if tree ? __conflict then say "" (errorWords (let c = tree.__conflict; in if builtins.isString c then c
      else "Unable to build profile. There is a conflict for the following files:\n\n  ${toJSON c.a}\n  ${toJSON c.b}")) 1
    else seq (seqAll [ (emit out tree) (fsSymlink { target = getEnv "manifest"; link = "${out}/manifest.nix"; }) ]) "";

  # nix-env's writes (Nix's opInstall, opUninstall, opUpgrade, opSetFlag, opSet): the elements chosen as Nix chooses
  # them (queryInstSources: selectors over -f's derivations, newest of each name; -A attribute paths; -E functions of
  # the expression; store paths; --from-profile's elements), the lines Nix prints, then unless it is a dry run the new
  # user environment (userEnv) or, for --set, the one derivation's output as the profile's next version
  envWrite = p: profile: pr:
    let
      usage = msg: procExec { prog = self; args = [ "__usage" msg "nix-env" ]; };
      fail = msg: say "" (errorWords msg) 1;
      op = p.op; fl = p.flags; has = f: elem f fl;
      want = { manifest = true; };
      # each operation's flags (Nix's parseInstallSourceOptions and its own); anything else an unknown flag
      own = { install = [ "--preserve-installed" "-P" "--remove-all" "-r" "--priority" ]; upgrade = [ "--lt" "--leq" "--eq" "--always" ]; set = [ ]; }.${op} or null;
      srcFlags = [ "-A" "--attr" "-E" "--from-expression" "--from-profile" ];
      chk = foldl' (acc: k: let f = elemAt fl k; in
          if acc.skip then acc // { skip = false; } else if acc.bad != null then acc
          else if own != null && (f == "--from-profile" || (f == "--priority" && op == "install")) then acc // { skip = true; ${f} = elemAt fl (k + 1); }
          else if own != null && (elem f srcFlags || elem f own) then acc else acc // { bad = f; })
        { skip = false; bad = null; "--from-profile" = null; "--priority" = null; } (genList (k: k) (length fl));
      prio = chk."--priority";
      src = if chk."--from-profile" != null then "profile" else if has "-A" || has "--attr" then "attrs" else if has "-E" || has "--from-expression" then "exprs"
        else if p.opArgs != [ ] && match ".*/.*" (head p.opArgs) != null then "paths" else "drvs";
      installed = envInstalled p want fail profile;
      absolute = absPath;
      storePathOf = a: let r = resolveLink (absolute a); rest = substring (builtins.stringLength builtins.storeDir + 1) (builtins.stringLength r) r; in
        if !(hasPrefix "${builtins.storeDir}/" r) then fail "path '${absolute a}' is not in the Nix store" else "${builtins.storeDir}/${head (split "/" rest)}";
      # a store path installed as itself (Nix's srcStorePaths: a derivation's `out` output; its name kept, ".drv" too)
      pathElement = a: let path = storePathOf a; name = pathName path; drv = builtins.match ".*\\.drv" path != null;
          out = if !drv then path else head (filter (o: pathName o == substring 0 (builtins.stringLength name - 4) name)
            (lines (runSelf ([ "store" ] ++ p.storeArgs ++ [ "-q" "--outputs" path ])))); n = builtins.parseDrvName name; in
        { inherit name; pname = n.name; inherit (n) version; system = ""; path = out; drvPath = if drv then path else null; install = { out = out; }; metaValid = { }; };
      sources = newest: let root = envSource p fail; in
        if src == "profile" then filterBySelector fail newest (envInstalled p want fail (absolute chk."--from-profile")) p.opArgs
        else if src == "attrs" then envElements p want root p.opArgs
        else if src == "exprs" then concatMap (a: envElements p want "(${a}) (${root})" [ "" ]) p.opArgs
        else if src == "paths" then map pathElement p.opArgs
        else filterBySelector fail newest (filter (e: p.systemFilter == "*" || e.system == p.systemFilter) (envElements p want root [ "" ])) p.opArgs;
      # Nix's installDerivations: an installed element of a new one's name replaced (unless -P, or its meta.keep);
      # with -r none kept and no lines
      install = let
          new = map (e: if prio == null then e else e // { metaValid = e.metaValid // { priority = prio; }; }) (sources true);
          names = map (e: e.pname) new; removeAll = has "-r" || has "--remove-all";
          olds = map (i: { inherit i; keep = has "-P" || has "--preserve-installed" || !(elem i.pname names) || isKeep i; }) (if removeAll then [ ] else installed);
          lines = if removeAll then "" else concatStringsSep "" (map (o: if o.keep then "" else "replacing old '${o.i.name}'\n") olds ++ map (e: "installing '${e.name}'\n") new);
        in if prio != null && match "-?[0-9]+" prio == null then usage "'--priority' requires an integer argument"
          else note lines (seq (envMissing p new) (if p.dryRun then "" else userEnv p pr (new ++ map (o: o.i) (filter (o: o.keep) olds))));
      # Nix's uninstallDerivations: each selector (a path: that output; else a name) partitions the elements in place
      uninstall = let
          step = st: sel:
            let pred = if match ".*/.*" sel != null then (let sp = storePathOf sel; in e: e.path != sp) else let d = builtins.parseDrvName sel; in e: !(drvMatches d e);
                r = stdPartition pred st.elems; gone = genList (k: elemAt r.arr (r.split + k)) (length r.arr - r.split); in
            { elems = genList (elemAt r.arr) r.split;
              lines = st.lines + (if gone == [ ] then "warning: selector '${sel}' matched no installed derivations\n" else "") + concatStringsSep "" (map (e: "uninstalling '${e.name}'\n") gone); };
          r = foldl' step { elems = installed; lines = ""; } p.opArgs;
        in note r.lines (if p.dryRun then "" else userEnv p pr r.elems);
      # Nix's upgradeDerivations: each installed element (but a kept one) the best of the source's of its name within the
      # version bound (--lt, --leq, --eq, --always) and never of a lower priority; the highest priority, then the newest
      upgrade = let
          kind = foldl' (k: f: if elem f [ "--lt" "--leq" "--eq" "--always" ] then f else k) "--lt" fl;
          avail = sources false;
          pick = i: if isKeep i then { e = i; line = ""; } else
            let ok = j: prioOf j <= prioOf i && j.pname == i.pname && (let d = builtins.compareVersions i.version j.version; in
                  if kind == "--lt" then d < 0 else if kind == "--leq" then d <= 0 else if kind == "--eq" then d == 0 else true);
                best = foldl' (b: j: if !(ok j) then b else if b == null then j
                  else let d2 = if prioOf j != prioOf b then (if prioOf j < prioOf b then -1 else 1) else builtins.compareVersions b.version j.version; in
                    if d2 < 0 then j else b) null avail; in
            if best != null && best.path != i.path
            then { e = best; line = "${if builtins.compareVersions i.version best.version <= 0 then "upgrading" else "downgrading"} '${i.name}' to '${best.name}'\n"; }
            else { e = i; line = ""; };
          picks = map pick installed; new = map (x: x.e) picks;
        in note (concatStringsSep "" (map (x: x.line) picks)) (seq (envMissing p new) (if p.dryRun then "" else userEnv p pr new));
      # Nix's opSetFlag: NAME VALUE on the elements the selectors match (the first match's), every selector used
      setFlag = if length p.opArgs < 2 then usage "not enough arguments to '--set-flag'" else
        let name = head p.opArgs; value = elemAt p.opArgs 1; ss = tail (tail p.opArgs); ds = map builtins.parseDrvName ss;
            step = st: e: let k = filter (i: drvMatches (elemAt ds i) e) (genList (i: i) (length ds)); in
              if k == [ ] then st // { elems = st.elems ++ [ e ]; }
              else { elems = st.elems ++ [ (e // { metaValid = e.metaValid // { ${name} = value; }; }) ]; hits = st.hits // { ${toString (head k)} = true; };
                lines = st.lines + "setting flag on '${e.name}'\n"; };
            r = foldl' step { elems = [ ]; hits = { }; lines = ""; } installed;
            unused = filter (i: !(r.hits ? ${toString i}) && elemAt ss i != "*") (genList (i: i) (length ss));
        in note r.lines (if unused != [ ] then fail "selector '${elemAt ss (head unused)}' matches no derivations" else userEnv p pr r.elems);
      # Nix's opSet: one derivation, built, its output the profile's next version
      set = let es = sources true; in
        if length es != 1 then fail "--set requires exactly one derivation"
        else seq (envMissing p es) (if p.dryRun then "" else seq (envBuild p (filter (d: d != null) [ (head es).drvPath ])) (seq (switchVersion p.storeArgs pr (head es).path) ""));
    in
    if chk.bad != null then usage "unknown flag '${chk.bad}'"
    else if op == "install" then install else if op == "uninstall" then uninstall else if op == "upgrade" then upgrade
    else if op == "set-flag" then setFlag else set;
  lowerChars = [ "a" "b" "c" "d" "e" "f" "g" "h" "i" "j" "k" "l" "m" "n" "o" "p" "q" "r" "s" "t" "u" "v" "w" "x" "y" "z" ];
  upperChars = [ "A" "B" "C" "D" "E" "F" "G" "H" "I" "J" "K" "L" "M" "N" "O" "P" "Q" "R" "S" "T" "U" "V" "W" "X" "Y" "Z" ];
  # Nix's printTable: each column but the last padded to its widest entry and two spaces (a newline printed as a space)
  table = rows:
    let n = if rows == [ ] then 0 else length (head rows);
        w = genList (c: foldl' (m: r: let l = builtins.stringLength (elemAt r c); in if l > m then l else m) 0 rows) n; in
    concatStringsSep "" (map (r: concatStringsSep "" (genList (c: let s = replaceStrings [ "\n" ] [ " " ] (elemAt r c); in
      if c < n - 1 then s + concatStringsSep "" (genList (_: " ") (elemAt w c - builtins.stringLength s + 2)) else s) n) + "\n") rows);

in
if configuration != null then configuration
else if head args == "__collect-garbage" then collectGarbage (tail args)
else if head args == "__env" then nixEnv (tail args)
else if head args == "__shell" then nixShell (tail args)
else if head args == "__hash" then nixHash "nix-hash" "" (tail args)
else if head args == "__buildenv" then buildEnv
else if head args == "__prefetch-url" then prefetchUrl (tail args) else
command line.cmd line.rest

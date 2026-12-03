# The `nix` command, as Nix: mlnix invoked as `nix` evaluates this on its argument vector and prints the string it
# answers.  Installables are lib/Corepkgs/installable.nix (flakes: lib/Corepkgs/flake.nix); building and
# evaluating are mlnix's own commands, reached with procExec / procRun; a profile is directories of links to
# store paths (fsMkdir, fsSymlink, fsWrite, fsRename) with a manifest.json in Nix's format.  Embedded as <nix/cli.nix>.
#
#   nix build|eval|run REF#ATTR    nix profile add|list|remove REF#ATTR    nix derivation|hash|store ...
{ args, cwd ? /. }:
let
  inherit (builtins)
    attrNames attrValues concatMap concatStringsSep deepSeq elem elemAt filter foldl' fromJSON genList getEnv
    hasAttr head isNull length mapAttrs match pathExists readDir readFile removeAttrs replaceStrings seq split
    substring tail toJSON toString;
  inherit (builtins) fsLstat fsMkdir fsRename fsSymlink fsWrite procExec procRun procSelf storeReal;

  self = procSelf null;
  seqAll = xs: foldl' (acc: x: seq acc (seq x null)) null xs;
  hasPrefix = p: s: substring 0 (builtins.stringLength p) s == p;
  mapAttrsToList = f: set: map (n: f n set.${n}) (attrNames set);
  quote = s: replaceStrings [ "\${" ] [ "\\\${" ] (toJSON s); # a Nix string literal: JSON, with ${ not left to interpolate

  # -- the argument vector ----------------------------------------------------------------------------------------
  # Nix's options by arity; any may come before the command (`nix --extra-experimental-features 'nix-command flakes'
  # eval ...`).  Experimental features are all on in mlnix, so their options are taken and ignored.
  ignored = [ "--refresh" "--no-write-lock-file" "--accept-flake-config" "--quiet" "-L" "--print-build-logs"
    "--no-warn-dirty" "--offline" "-v" "--verbose" "--debug" ];
  ignored1 = [ "--extra-experimental-features" "--experimental-features" "--log-format" "-j" "--max-jobs" "--cores" ];
  kept0 = [ "--raw" "--json" "--strict" "--show-trace" "--print-out-paths" "--dry-run" ];
  kept1 = [ "-o" "--out-link" "-I" "--store" "--store-dir" "--system" "--apply" ];
  kept2 = [ "--arg" "--argstr" "--option" ];
  arity = a: if elem a (kept1 ++ ignored1 ++ [ "--expr" "--profile" "-f" "--file" ]) then 1 else if elem a kept2 then 2 else 0;
  # Nix's usage error: its words, then "Try 'nix --help'", status 1 (mlnix's __usage prints them)
  usageError = msg: procExec { prog = self; args = [ "__usage" msg ]; };

  parse = cmd: acc: xs:
    if xs == [ ] then acc
    else
      let a = head xs; r = tail xs; n = arity a; in
      if acc.dashes then parse cmd (acc // { after = acc.after ++ [ a ]; }) r
      else if a == "--" then parse cmd (acc // { dashes = true; }) r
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
      else if a == "--profile" then parse cmd (acc // { profile = head r; }) (tail r)
      else if hasPrefix "-" a && a != "-" then usageError "unrecognised flag '${a}'"
      else parse cmd (acc // { positional = acc.positional ++ [ a ]; }) r;
  parsed = cmd: xs: parse cmd { dashes = false; after = [ ]; kept = [ ]; expr = null; file = null; profile = null; noSubstitute = false; impure = false; recursive = false; positional = [ ]; } xs;
  # the command: the first argument that is neither an option nor an option's argument; the options before it go after it
  splitCommand = pre: xs:
    if xs == [ ] then usageError "no subcommand specified"
    else let a = head xs; n = arity a; in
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
    else toString (if hasPrefix "/" r then /. + r else cwd + "/${r}");
  installable = s: let m = match "([^#]*)#?(.*)" s; in { ref = refOf (if head m == "" then "." else head m); attr = elemAt m 1; original = s; };
  drvOf = i: (import <nix/installable.nix>) ({ inherit (i) ref; } // (if i.attr == "" then { } else { inherit (i) attr; }));
  exprOf = i: "((import <nix/installable.nix>) { ref = ${quote i.ref}; ${if i.attr == "" then "" else "attr = ${quote i.attr};"} })";
  installablesOf = p: if p.positional == [ ] then [ (installable ".") ] else map installable p.positional;
  # -E for an expression or each installable; with -f the file itself (its function called with --arg, as Nix's
  # autoCallFunction); with either, the positionals are attribute paths into it (`nix eval` takes one: a second is
  # "unexpected").  An expression is evaluated in pure mode unless --impure, as Nix 2.35 evaluates it; a file is not.
  exprArgs = p:
    let attrs = concatMap (a: [ "-A" a ]) p.positional; in
    if !isNull p.expr then (if p.impure then [ ] else [ "--pure-eval" ]) ++ [ "-E" p.expr ] ++ attrs
    else if !isNull p.file then [ p.file ] ++ attrs
    else concatMap (i: [ "-E" (exprOf i) ]) (installablesOf p);
  oneInstallable = p: if length p.positional > 1 then usageError "unexpected argument '${elemAt p.positional 1}'" else p;

  # the substituter: caches are used unless --no-substitute; ensure fetches what a cache holds of a derivation's closure
  substituter = noSubstitute: import <nix/substitute.nix> (if noSubstitute then { caches = [ ]; } else { });

  runSelf = a:
    let r = procRun { prog = self; args = a; }; in
    if r.status == 0 then r.stdout else throw "mlnix ${head a} failed (status ${toString r.status})";
  # fetch from the caches what they hold of installable i, before it is built
  fetched = p: i: (substituter p.noSubstitute).ensure (builtins.unsafeDiscardStringContext (drvOf i).drvPath);
  lines = s: filter (l: l != "" && !builtins.isList l) (split "\n" s);

  # -- profiles ---------------------------------------------------------------------------------------------------
  home = getEnv "HOME";
  stateHome = let x = getEnv "XDG_STATE_HOME"; in if x != "" then x else "${home}/.local/state";

  profileOf = p:
    let
      dir = if isNull p.profile then "${stateHome}/nix/profiles" else builtins.dirOf p.profile;
      name = if isNull p.profile then "profile" else baseNameOf p.profile;
      current = "${dir}/${name}";
      manifest = "${current}/manifest.json";
      generations = concatMap (n: let m = match "${name}-([0-9]+)-link" n; in if isNull m then [ ] else [ (fromJSON (head m)) ])
        (if pathExists dir then attrNames (readDir dir) else [ ]);
    in
    {
      inherit dir name current;
      elements = if pathExists manifest then (fromJSON (readFile manifest)).elements else { };
      next = 1 + foldl' (a: b: if b > a then b else a) 0 generations;
    };

  mkdirs = path:
    let parts = filter (x: x != "" && !builtins.isList x) (split "/" path);
    in seqAll (genList (i: fsMkdir "/${concatStringsSep "/" (genList (j: elemAt parts j) (i + 1))}") (length parts));

  # the files below a store path as a tree of directories and links; a link to a directory is a directory
  treeOf = path:
    mapAttrs (n: t: if t == "directory" || (t == "symlink" && pathExists "${path}/${n}/.") then { dir = treeOf "${path}/${n}"; } else { link = "${path}/${n}"; })
      (readDir path);
  mergeTrees = owner: a: b:
    a // mapAttrs
      (n: nb:
        if !(a ? ${n}) then nb
        else if a.${n} ? dir && nb ? dir then { dir = mergeTrees owner a.${n}.dir nb.dir; }
        else if a.${n} ? link && nb ? link && a.${n}.link == nb.link then a.${n}
        else throw "packages conflict at '${n}' (while installing '${owner}')")
      b;
  emit = dst: tree:
    seqAll ([ (fsMkdir dst) ] ++ mapAttrsToList
      (n: node: if node ? dir then emit "${dst}/${n}" node.dir else fsSymlink { target = storeReal node.link; link = "${dst}/${n}"; })
      tree);

  # generation N+1 from the elements; the profile link is switched last, by a rename
  commit = pr: els:
    let
      gen = "${pr.dir}/${pr.name}-${toString pr.next}-link";
      tree = foldl' (acc: n: foldl' (t: p: mergeTrees n t (treeOf p)) acc els.${n}.storePaths) { } (attrNames els);
      user = "${home}/.nix-profile";
    in
    deepSeq els (seqAll [
      (mkdirs pr.dir)
      (emit gen tree)
      (fsWrite { path = "${gen}/manifest.json"; text = toJSON { version = 3; elements = els; }; })
      (fsSymlink { target = baseNameOf gen; link = "${pr.current}.${toString pr.next}.tmp"; })
      (fsRename { from = "${pr.current}.${toString pr.next}.tmp"; to = pr.current; })
      (if pr.name == "profile" && isNull (fsLstat user) then fsSymlink { target = pr.current; link = user; } else null)
    ]);

  profile = op: rest:
    let
      p = parsed "profile ${op}" rest;
      pr = profileOf p;
      elementOf = s:
        let
          i = installable s;
          d = drvOf i;
          name = d.pname or (builtins.parseDrvName d.name).name;
          built = seq (fetched p i) (lines (runSelf [ "build" "--no-out-link" "-E" (exprOf i) ]));
        in
        { inherit name; value = { active = true; attrPath = i.attr; originalUrl = s; outputs = null; priority = 5; storePaths = built; url = s; }; };
    in
    if op == "list" then
      concatStringsSep "" (mapAttrsToList
        (n: e: "Name:               ${n}\nFlake attribute:    ${e.attrPath}\nOriginal flake URL: ${e.originalUrl}\nStore paths:        ${concatStringsSep " " e.storePaths}\n\n")
        pr.elements)
    else if op == "add" || op == "install" then
      (if p.positional == [ ] then throw "'nix profile add' needs at least one installable"
      else
        let
          added = map elementOf p.positional;
          els = foldl' (acc: e: if acc ? ${e.name} then throw "package '${e.name}' is already installed; remove it first ('nix profile remove ${e.name}')" else acc // { ${e.name} = e.value; }) pr.elements added;
        in
        seq (commit pr els) "")
    else if op == "remove" || op == "uninstall" then
      (if p.positional == [ ] then throw "'nix profile remove' needs the name of an element"
      else
        let
          matches = t: n: n == t || pr.elements.${n}.originalUrl == t;
          unknown = filter (t: !(builtins.any (matches t) (attrNames pr.elements))) p.positional;
          keep = filter (n: !(builtins.any (t: matches t n) p.positional)) (attrNames pr.elements);
        in
        if unknown != [ ] then throw "no profile element matches '${head unknown}'"
        else seq (commit pr (builtins.listToAttrs (map (n: { name = n; value = pr.elements.${n}; }) keep))) "")
    else throw "'nix profile ${op}' is not supported (add, list, remove)";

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
      else if elem a [ "--mode" "-n" "--name" ] && one then storeParse (acc // { ${if a == "--mode" then "mode" else "name"} = head r; }) (tail r)
      else if elem a ignored1 && one then storeParse acc (tail r)
      else if hasPrefix "--" a then storeParse (acc // { flags = acc.flags ++ [ a ]; }) r
      else if hasPrefix "-" a && a != "-" then storeParse (acc // { flags = acc.flags ++ genList (i: "-${substring (i + 1) 1 a}") (builtins.stringLength a - 1); }) r
      else storeParse (acc // { paths = acc.paths ++ [ a ]; }) r;
  storeCommand = argv:
    let
      q0 = storeParse { opts = [ ]; flags = [ ]; mode = null; name = null; paths = [ ]; } argv; # the first positional is the command
      sub = if q0.paths == [ ] then null else head q0.paths;
      q = q0 // { paths = if q0.paths == [ ] then [ ] else tail q0.paths; };
      has = fs: builtins.any (f: elem f q.flags) fs;
      nixStore = a: procExec { prog = self; args = [ "store" ] ++ q.opts ++ a; };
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
          row = p: p + (if has [ "-s" "--size" ] then "\t${num (info p).narSize}" else "") + (if has [ "-S" "--closure-size" ] then "\t${num (closureSize p)}" else "") + "\n";
          json = p: let i = info p; in { inherit (i) ca deriver narHash narSize references registrationTime; signatures = [ ]; storeDir = builtins.storeDir; ultimate = i.deriver != null; version = 1; };
          bad = filter (p: isNull (info p)) q.paths;
        in
        if q.paths == [ ] then say "" "path \"${toString cwd}\" does not contain a 'flake.nix', searching up\nerror: could not find a flake.nix file\n" 1
        else if bad != [ ] then say "" "don't know how to build these paths:\n  ${head bad}\nerror: path '${head bad}' is not valid\n" 1
        else if has [ "--json" ] then note "warning: '--json' without '--json-format' is deprecated; please specify '--json-format 1' or '--json-format 2'. This will become an error in a future release.\n"
          "${toJSON (builtins.listToAttrs (map (p: { name = p; value = json p; }) all))}\n"
        else concatStringsSep "" (map row all);
      # nix store diff-closures: each package name (an output suffix stripped, then parseDrvName) whose versions or size moved
      diffClosures = before: after:
        let
          group = top: foldl' (acc: p:
            let n = substring 33 (builtins.stringLength (baseNameOf p)) (baseNameOf p); m = match "(.*)-([a-z]+|lib32|lib64)" n;
                d = builtins.parseDrvName (if isNull m then n else head m); g = acc.${d.name} or { };
            in acc // { ${d.name} = g // { ${d.version} = (g.${d.version} or 0) + (info p).narSize; }; })
            { } (closure [ top ]);
          b = group before; a = group after;
          esc = fromJSON "\"\\u001b\"";
          shown = vs: if vs == [ ] then "∅" else concatStringsSep ", " (builtins.sort builtins.lessThan (map (v: if v == "" then "ε" else v) vs));
          line = n:
            let
              bv = b.${n} or { }; av = a.${n} or { };
              size = vs: foldl' (s: v: s + vs.${v}) 0 (attrNames vs);
              delta = size av - size bv; mag = if delta < 0 then 0 - delta else delta;
              removed = filter (v: !(av ? ${v})) (attrNames bv); added = filter (v: !(bv ? ${v})) (attrNames av);
              t = (20 * mag + 1024) / 2048;
              items = (if removed != [ ] || added != [ ] then [ "${shown removed} → ${shown added}" ] else [ ])
                ++ (if mag >= 8192 then [ "${esc}[${if delta > 0 then "31" else "32"};1m${if delta > 0 then "+" else "-"}${toString (t / 10)}.${toString (t - t / 10 * 10)} KiB${esc}[0m" ] else [ ]);
            in if items == [ ] then "" else "${n}: ${concatStringsSep ", " items}\n";
        in concatStringsSep "" (map line (attrNames (b // a)));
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
      (let all = if has [ "-r" "--recursive" ] then closure q.paths else q.paths; in
      seq (runSelf ([ "store" ] ++ q.opts ++ [ "--verify-path" ] ++ all)) (note (concatStringsSep "" (map (p: "checking '${p}'...\n") all)) ""))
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
  flakeCommand = argv:
    let
      q = storeParse { opts = [ ]; flags = [ ]; mode = null; name = null; paths = [ ]; } argv;
      sub = head q.paths;
      ref = refOf (if length q.paths > 1 then elemAt q.paths 1 else ".");
      dir = if hasPrefix "path:" ref then substring 5 (builtins.stringLength ref) ref else ref;
      esc = fromJSON "\"\\u001b\"";
      bold = s: "${esc}[1m${s}${esc}[0m";
      src = builtins.fetchTree { type = "path"; path = dir; };
      flake = builtins.getFlake dir;
      lock = "{\n  \"nodes\": {\n    \"root\": {}\n  },\n  \"root\": \"root\",\n  \"version\": 7\n}";
      fingerprint = builtins.hashString "sha256" "path:${src.narHash};;${lock};lastModified=${toString src.lastModified}";
      enc = builtins.replaceStrings [ "+" "/" "=" ] [ "%2B" "%2F" "%3D" ];
      locked = "path:${dir}?lastModified=${toString src.lastModified}&narHash=${enc src.narHash}";
      desc = (import "${dir}/flake.nix").description or null;
      # Nix's "%F %T" of lastModified in local time
      civil = days: let z = days + 719468; era = (if z >= 0 then z else z - 146096) / 146097; doe = z - era * 146097;
          yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365; doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
          mp = (5 * doy + 2) / 153; d = doy - (153 * mp + 2) / 5 + 1; m = if mp < 10 then mp + 3 else mp - 9; in
        { y = yoe + era * 400 + (if m <= 2 then 1 else 0); inherit m d; };
      two = n: if n < 10 then "0${toString n}" else toString n;
      stamp = t: let l = t + builtins.utcOffset t; days = l / 86400; s = l - days * 86400; c = civil days; in
        "${toString c.y}-${two c.m}-${two c.d} ${two (s / 3600)}:${two (s / 60 - s / 3600 * 60)}:${two (s - s / 60 * 60)}";
      json = { lastModified = src.lastModified; locked = { __final = true; lastModified = src.lastModified; narHash = src.narHash; path = dir; type = "path"; };
        locks = { nodes = { root = { }; }; root = "root"; version = 7; }; original = { path = dir; type = "path"; }; originalUrl = "path:${dir}";
        path = toString src.outPath; resolved = { path = dir; type = "path"; }; resolvedUrl = "path:${dir}"; url = locked; inherit fingerprint; }
        // (if desc == null then { } else { description = desc; });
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
    in
    if !(builtins.pathExists "${dir}/flake.nix") then say "" "error: path '${dir}' does not contain a 'flake.nix'\n" 1
    else if builtins.pathExists "${dir}/flake.lock" || (import "${dir}/flake.nix") ? inputs then say "" "error: 'nix flake ${sub}' of a flake with inputs is not supported by mlnix\n" 1
    else if sub == "metadata" then
      (if elem "--json" q.flags then "${toJSON json}\n"
      else concatStringsSep "" [
        "${bold "Resolved URL:"}  path:${dir}\n" "${bold "Locked URL:"}    ${locked}\n"
        (if desc == null then "" else "${bold "Description:"}   ${desc}\n") "${bold "Path:"}          ${src.outPath}\n"
        "${bold "Last modified:"} ${stamp src.lastModified}\n" "${bold "Fingerprint:"}   ${fingerprint}\n" ])
    else if sub == "show" then note shown.err shown.out
    else say "" "error: 'nix flake ${sub}' is not supported by mlnix\n" 1;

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

  # -- the commands -----------------------------------------------------------------------------------------------
  command = cmd: rest:
    if cmd == "--version" then "nix (mlnix) 2.35.4\n"
    else if cmd == "build" then
      let p = parsed cmd rest; in seq (builtins.all (fetched p) (if isNull p.expr && isNull p.file then installablesOf p else [ ])) (procExec { prog = self; args = [ "build" "--nix-cli" ] ++ p.kept ++ exprArgs p; })
    else if cmd == "eval" then
      let p = oneInstallable (parsed cmd rest); in procExec { prog = self; args = [ "eval" "--read-write-mode" ] ++ p.kept ++ exprArgs p; }
    else if cmd == "run" then
      let
        p = parsed cmd rest;
        i = head (installablesOf p);
        d = drvOf i;
        out = seq (fetched p i) (head (lines (runSelf [ "build" "--no-out-link" "-E" (exprOf i) ])));
      in
      procExec { prog = "${storeReal out}/bin/${d.meta.mainProgram or d.pname or (builtins.parseDrvName d.name).name}"; args = p.after; }
    else if cmd == "profile" then
      (if rest == [ ] then throw "a subcommand of 'nix profile' is required: add, list, remove" else profile (head rest) (tail rest))
    else if cmd == "derivation" then
      (if rest == [ ] || head rest != "show" then usageError "'nix derivation' requires a sub-command: show"
      else
        let p = parsed "derivation show" (tail rest); list = xs: "[ ${concatStringsSep " " (map quote xs)} ]"; in
        procExec { prog = self; args = [ "eval" "--raw" "--read-write-mode" ] ++ p.kept ++ [ "-E"
          "(import <nix/derivation-show.nix>) { args = ${list (if p.positional == [ ] then [ "." ] else p.positional)}; recursive = ${if p.recursive then "true" else "false"}; storeArgs = ${list p.kept}; cwd = ${quote (toString cwd)}; }" ]; })
    else if cmd == "hash" then procExec { prog = self; args = [ cmd ] ++ rest; }
    else if cmd == "store" || cmd == "path-info" || cmd == "log" || cmd == "why-depends" then storeCommand (if cmd == "store" then rest else [ cmd ] ++ rest)
    else if cmd == "flake" then flakeCommand rest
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
      # Nix's parseOlderThanTimeSpec: "Nd", N an int (string2Int: leading zeros allowed, past INT_MAX refused) of at least 1
      days = if isNull older then null else
        let m = match "([0-9]+)d" older; d = if isNull m then null else match "0*([0-9]+)" (head m);
            digits = if isNull d then "" else head d; n = builtins.stringLength digits; in
        if isNull (match ".*d" older) then usage "invalid number of days specifier '${older}', expected something like '14d'"
        else if isNull m || n > 10 || (n == 10 && digits > "2147483647") || fromJSON digits < 1 then usage "invalid number of days specifier '${older}'"
        else fromJSON digits;
      removeOld = elem "-d" argv || elem "--delete-old" argv || !(isNull older);
      before = if isNull days then null else builtins.currentTime - days * 86400;
      gcArgs = filter (a: !(elem a [ "-d" "--delete-old" "--dry-run" "--delete-older-than" ]) && a != older) argv;
      nsd = let x = getEnv "NIX_STATE_DIR"; in if x != "" then x else "/nix/var/nix";
      def = let l = fsLstat "${home}/.nix-profile"; in if isNull l || l.type != "symlink" then null else l.target;
      dirs = attrNames (builtins.listToAttrs (map (d: { name = d; value = null; }) [ "${stateHome}/nix/profiles" "${nsd}/profiles"
        (if isNull def then "${stateHome}/nix/profiles" else builtins.dirOf (if hasPrefix "/" def then def else "${home}/${def}")) ]));
      genOf = name: f: let m = match "${name}-([0-9]+)-link" f; in if isNull m then null else fromJSON (head m);
      inDir = dir: if !(pathExists dir) then [ ] else concatMap (n:
        let p = "${dir}/${n}"; s = fsLstat p; in
        if s.type == "directory" then inDir p
        else if s.type != "symlink" || isNull (match ".*link.*" s.target) then [ ]
        else
          let
            gens = builtins.sort (a: b: a.n < b.n) (concatMap (g: let k = genOf n g; in if isNull k then [ ] else [ { n = k; t = (fsLstat "${dir}/${g}").mtime; } ]) (attrNames (readDir dir)));
            cur = genOf n s.target;
            # Nix's deleteGenerationsOlderThan: the newest generation older than `before` stays (it was current then)
            olderIdx = filter (k: (elemAt gens k).t < before) (genList (k: k) (length gens));
            keepFrom = if isNull before then length gens else if olderIdx == [ ] then 0 else foldl' (a: b: if b > a then b else a) 0 olderIdx;
            gone = filter (g: g.n != cur) (genList (k: elemAt gens k) keepFrom);
          in
          [ "removing old generations of profile ${p}\n" ] ++ map (g:
            seq (if dryRun then null else builtins.fsUnlink "${dir}/${n}-${toString g.n}-link")
              "${if dryRun then "would remove" else "removing"} profile version ${toString g.n}\n") gone)
        (attrNames (readDir dir));
    in
    # the arguments are checked before anything acts (a check left lazy never fires: the sweep would run regardless)
    seq days (
    if elem "--help" argv || elem "--version" argv then procExec { prog = self; args = [ "__legacy" "nix-collect-garbage" (if elem "--help" argv then "--help" else "--version") ]; }
    else note (concatStringsSep "" (if removeOld then concatMap inDir dirs else [ ]))
      (if dryRun then "${toString (length (lines (runSelf ([ "store" "--gc" "--print-dead" ] ++ gcArgs))))} store paths would be deleted\n"
      else procExec { prog = self; args = [ "store" "--gc" ] ++ gcArgs; }));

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

in
if head args == "__collect-garbage" then collectGarbage (tail args)
else if head args == "__prefetch-url" then prefetchUrl (tail args) else
command line.cmd line.rest

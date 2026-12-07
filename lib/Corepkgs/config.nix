# mlnix's settings as Nix's nix.conf has them, and `nix config show`, in Nix.
#
# Nix reads its settings at startup (src/libstore/globals.cc loadConfFile): the system nix.conf,
# then the user files in reverse (so the first of them wins), then NIX_CONFIG; this file does the
# same, with Nix's line syntax (libutil/configuration.cc parseConfigFiles) and its value types.
# The table is mlnix's settings only: a setting mlnix has nothing behind is not shown (B103).
{ over ? [ ] }:
let
  inherit (builtins)
    attrNames concatMap concatStringsSep dirOf elem elemAt filter foldl' fromJSON genList getEnv head
    isString length listToAttrs map match pathExists readFile split substring toString;

  reverse = xs: let n = length xs; in genList (i: elemAt xs (n - 1 - i)) n;
  drop = n: xs: let k = length xs; in if k <= n then [ ] else genList (i: elemAt xs (i + n)) (k - n);

  home = getEnv "HOME";

  # -- the files, in the order they are applied ----------------------------------------------------------------
  # Nix's nixConfFile() is $NIX_CONF_DIR/nix.conf (default /etc/nix/nix.conf); nixUserConfFiles() is
  # NIX_USER_CONF_FILES (colon-separated) or $XDG_CONFIG_HOME/nix/nix.conf then $XDG_CONFIG_DIRS/nix/nix.conf;
  # loadConfFile applies them in reverse (the first wins), then NIX_CONFIG.
  userConfFiles =
    let f = getEnv "NIX_USER_CONF_FILES"; in
    if f != "" then filter (x: isString x && x != "") (split ":" f)
    else
      let
        xdgHome = let x = getEnv "XDG_CONFIG_HOME"; in if x != "" then x else "${home}/.config";
        xdgDirs = let x = getEnv "XDG_CONFIG_DIRS"; in if x != "" then x else "/etc/xdg";
      in [ "${xdgHome}/nix/nix.conf" ] ++ map (d: "${d}/nix/nix.conf") (filter (x: isString x && x != "") (split ":" xdgDirs));
  confFiles = [ "${let d = getEnv "NIX_CONF_DIR"; in if d != "" then d else "/etc/nix"}/nix.conf" ] ++ reverse userConfFiles;

  # -- Nix's parseConfigFiles ----------------------------------------------------------------------------------
  # '#' ends a line's settings; tokens are whitespace-separated; `name = value...` (the value is the rest,
  # joined by one space each); `include FILE` and `!include FILE` are followed, relative to the file's
  # directory.  An error keeps Nix's kind: "usage" gets the "Try 'nix --help'" line, "error" does not.
  tokens = line: filter (t: isString t && t != "") (split "[ \t\r]+" line);
  pairsOf = path: text:
    let
      step = acc: line:
        if acc.err != null then acc
        else
          let
            l = head (split "#" line);
            toks = tokens l;
            bad = { err = { kind = "usage"; msg = "syntax error in configuration line '${l}' in \"${path}\""; }; };
          in
          if toks == [ ] then acc
          else if length toks < 2 then acc // bad
          else if elem (head toks) [ "include" "!include" ] then
            (if length toks != 2 then acc // bad
             else
               let
                 inc = elemAt toks 1;
                 p = if substring 0 1 inc == "/" then inc else "${dirOf path}/${inc}";
               in
               if pathExists p then parseInto acc p (readFile p)
               else if head toks == "!include" then acc
               else acc // { err = { kind = "error"; msg = "file \"${p}\" included from \"${path}\" not found"; }; })
          else if elemAt toks 1 != "=" then acc // bad
          else acc // { pairs = acc.pairs ++ [ { name = head toks; value = concatStringsSep " " (drop 2 toks); } ]; };
      parseInto = acc: p: t: foldl' step acc (filter isString (split "\n" t));
    in
    parseInto { pairs = [ ]; err = null; } path text;

  # -- the settings, and Nix's value types ---------------------------------------------------------------------
  # Nix's BaseSetting<T>::parse: booleans are true/yes/1 and false/no/0; an unsigned is decimal digits
  # within 32 bits; a lint level is ignore/warn/fatal.
  parseValue = name: type: v:
    if type == "bool" then
      (if elem v [ "true" "yes" "1" ] then { ok = true; value = true; }
       else if elem v [ "false" "no" "0" ] then { ok = true; value = false; }
       else { ok = false; kind = "usage"; msg = "Boolean setting '${name}' has invalid value '${v}'"; })
    else if type == "int" then
      (if match "[0-9]+" v != null && fromJSON v <= 4294967295 then { ok = true; value = fromJSON v; }
       else { ok = false; kind = "usage"; msg = "setting '${name}' has invalid value '${v}'"; })
    else if type == "lint" then
      (if elem v [ "ignore" "warn" "fatal" ] then { ok = true; value = v; }
       else { ok = false; kind = "usage"; msg = "option '${name}' has invalid value '${v}' (expected 'ignore', 'warn', or 'fatal')"; })
    else if type == "paths" then { ok = true; value = filter (t: isString t && t != "") (split "[ \t]+" (v + " ")); }
    else { ok = true; value = v; };

  # the settings mlnix has, under Nix's names (StoreSettings and EvalSettings in include/Nix)
  table = {
    abort-on-warn = { type = "bool"; default = false; };
    cores = { type = "int"; default = 0; };
    keep-failed = { type = "bool"; default = false; };
    lint-absolute-path-literals = { type = "lint"; default = "ignore"; };
    lint-short-path-literals = { type = "lint"; default = "ignore"; };
    lint-url-literals = { type = "lint"; default = "ignore"; };
    max-call-depth = { type = "int"; default = 10000; };
    nix-path = { type = "paths"; default = [ ]; };
    pure-eval = { type = "bool"; default = false; };
    restrict-eval = { type = "bool"; default = false; };
    show-trace = { type = "bool"; default = false; };
    store = { type = "string"; default = "auto"; };
    system = { type = "string"; default = builtins.currentSystem; };
    trace-verbose = { type = "bool"; default = false; };
  };
  # Nix 2.35.4's setting names, from `nix config show`: a name Nix knows that mlnix has nothing behind is
  # read without a warning, and not shown (Nix's own list prints them; mlnix would only print Nix's
  # defaults).  `extra-` prefixes an appendable setting (Config::set).
  nixSettings = [
    "abort-on-warn" "accept-flake-config" "access-tokens" "allow-dirty" "allow-dirty-locks" "allow-import-from-derivation"
    "allow-new-privileges" "allow-symlinked-store" "allow-unsafe-native-code-during-evaluation" "allowed-impure-host-deps"
    "allowed-uris" "allowed-users" "always-allow-substitutes" "auto-optimise-store" "bash-prompt" "bash-prompt-prefix"
    "bash-prompt-suffix" "build-dir" "build-hook" "build-poll-interval" "build-users-group" "builders" "builders-use-substitutes"
    "commit-lock-file-summary" "compress-build-log" "connect-timeout" "cores" "debugger-on-trace" "debugger-on-warn" "diff-hook"
    "download-buffer-size" "download-speed" "eval-attrset-update-layer-rhs-threshold" "eval-cache" "eval-profile-file"
    "eval-profiler" "eval-profiler-frequency" "eval-system" "experimental-features" "external-builders" "extra-platforms"
    "fallback" "filetransfer-retry-attempts" "filetransfer-retry-delay" "filetransfer-retry-delay-rate-limited"
    "filetransfer-retry-jitter" "filetransfer-retry-max-delay" "filter-syscalls" "flake-registry" "fsync-metadata"
    "fsync-store-paths" "gc-reserved-space" "hashed-mirrors" "http-connections" "http2" "http3" "id-count" "ignore-try"
    "ignored-acls" "impersonate-linux-26" "json-log-path" "keep-build-log" "keep-derivations" "keep-env-derivations"
    "keep-failed" "keep-going" "keep-outputs" "lint-absolute-path-literals" "lint-short-path-literals" "lint-url-literals"
    "log-lines" "max-build-log-size" "max-call-depth" "max-free" "max-jobs" "max-silent-time" "max-substitution-jobs" "min-free"
    "min-free-check-interval" "nar-buffer-size" "narinfo-cache-meta-ttl" "narinfo-cache-negative-ttl" "narinfo-cache-positive-ttl"
    "netrc-file" "nix-path" "nix-shell-always-looks-for-shell-nix" "nix-shell-shebang-arguments-relative-to-script" "plugin-files"
    "post-build-hook" "pre-build-hook" "preallocate-contents" "print-missing" "pure-eval" "require-drop-supplementary-groups"
    "require-sigs" "restrict-eval" "run-diff-hook" "sandbox" "sandbox-build-dir" "sandbox-dev-shm-size" "sandbox-fallback"
    "sandbox-paths" "secret-key-files" "show-trace" "ssl-cert-file" "stalled-download-timeout" "start-id" "store" "substitute"
    "substituters" "sync-before-registering" "system" "system-features" "tarball-ttl" "timeout" "trace-function-calls"
    "trace-import-from-derivation" "trace-verbose" "trust-tarballs-from-git-forges" "trusted-public-keys"
    "trusted-substituters" "trusted-users" "upgrade-nix-store-path-url" "use-case-hack" "use-cgroups" "use-registries"
    "use-sqlite-wal" "use-xdg-base-directories" "user-agent-suffix" "warn-dirty" "warn-large-path-threshold"
    "warn-short-path-literals"
  ];
  isKnown = n: elem n nixSettings || (substring 0 6 n == "extra-" && elem (substring 6 1000000 n) nixSettings);

  # -- applying the pairs --------------------------------------------------------------------------------------
  initial = {
    values = listToAttrs (map (n: { name = n; value = table.${n}.default; }) (attrNames table));
    set = [ ];        # the names a file or the command line set, in order
    unknown = [ ];    # Nix's unknown settings (warned once each, by name in order)
    err = null;
  };
  applyPair = st: p:
    if st.err != null then st
    else if table ? ${p.name} then
      (let r = parseValue p.name table.${p.name}.type p.value; in
       if r.ok then st // { values = st.values // { ${p.name} = r.value; }; set = st.set ++ [ p.name ]; }
       else st // { err = { inherit (r) kind msg; }; })
    else if p.name == "extra-nix-path" then # nix-path is appendable: extra- appends (Config::set)
      (let r = parseValue "nix-path" "paths" p.value; in
       if r.ok then st // { values = st.values // { nix-path = st.values.nix-path ++ r.value; }; set = st.set ++ [ "nix-path" ]; }
       else st // { err = { inherit (r) kind msg; }; })
    else if isKnown p.name then st
    else st // { unknown = st.unknown ++ [ p.name ]; };
  applyText = st: path: text:
    let r = pairsOf path text; in
    if st.err != null then st
    else if r.err != null then st // { err = r.err; }
    else foldl' applyPair st r.pairs;
  readFile' = st: path: if pathExists path then applyText st path (readFile path) else st;
  fromFiles = foldl' readFile' initial confFiles;
  fromEnv = let e = getEnv "NIX_CONFIG"; in if e == "" then fromFiles else applyText fromFiles "NIX_CONFIG" e;
  fromOver = foldl' applyPair fromEnv over;

  # NIX_PATH overrides nix-path from the config (globals.cc: "NIX_PATH must override the regular setting")
  nixPathEnv = getEnv "NIX_PATH";
  applied =
    if nixPathEnv == "" then fromOver
    else fromOver // { values = fromOver.values // { nix-path = filter (t: isString t && t != "") (split ":" nixPathEnv); }; };
  settings = listToAttrs (map (n: { name = n; value = applied.values.${n}; }) (attrNames table));
  err = applied.err;
  overridden = n: elem n applied.set || (n == "nix-path" && nixPathEnv != "");
  warnings =
    if applied.err != null then ""
    else concatStringsSep "" (map (u: "warning: unknown setting '${u}'\n") (attrNames (listToAttrs (map (u: { name = u; value = null; }) applied.unknown))));

  # -- rendering -----------------------------------------------------------------------------------------------
  # BaseSetting<T>::to_string, as `nix config show` prints it
  render = name: v:
    if table.${name}.type == "bool" then (if v then "true" else "false")
    else if table.${name}.type == "int" then toString v
    else if table.${name}.type == "paths" then concatStringsSep " " v
    else if name == "store" then storeUrl v
    else v;
  # Nix's store URI as StoreReference::render shows it (libstore/store-reference.cc)
  storeUrl = s:
    if s == "auto" || s == "local" || s == "daemon" || s == "dummy" then s
    else if s == "dummy://" then s
    else if match "local\\?root=(.*)" s != null then "local://?root=${head (match "local\\?root=(.*)" s)}"
    else if substring 0 1 s == "/" then "local://${s}"
    else s;

  # `nix config show`: every setting as `name = value`, sorted by name, each line ending with a newline and
  # the command's output ending with one more
  keyValue = concatStringsSep "" (map (n: "${n} = ${render n settings.${n}}\n") (attrNames settings)) + "\n";
  get = n: settings.${n} or null;

  # -- the argv for a mlnix sub-command (tools/mlnix.cpp parseCommon takes these after the sub-command) --------
  flags = n: v:
    if n == "abort-on-warn" then (if v then [ "--abort-on-warn" ] else [ ])
    else if n == "cores" then [ "--cores" (toString v) ]
    else if n == "keep-failed" then (if v then [ "-K" ] else [ ])
    else if n == "lint-absolute-path-literals" then [ "--lint-absolute-path-literals" v ]
    else if n == "lint-short-path-literals" then [ "--lint-short-path-literals" v ]
    else if n == "lint-url-literals" then [ "--lint-url-literals" v ]
    else if n == "max-call-depth" then [ "--max-call-depth" (toString v) ]
    else if n == "nix-path" then map (e: "-I${e}") v
    else if n == "pure-eval" then [ (if v then "--pure-eval" else "--impure") ]
    else if n == "restrict-eval" then (if v then [ "--restrict-eval" ] else [ ])
    else if n == "show-trace" then [ (if v then "--show-trace" else "--no-show-trace") ]
    else if n == "store" then (if v == "auto" then [ ] else [ "--store" v ])
    else if n == "system" then [ "--system" v ]
    else if n == "trace-verbose" then (if v then [ "--trace-verbose" ] else [ ])
    else [ ];
  args = concatMap (n: flags n settings.${n}) (filter (n: overridden n && !(n == "nix-path" && nixPathEnv != "")) (attrNames settings));
in
{
  inherit settings warnings err args keyValue;
  inherit get;
  showName = n: if get n == null then null else render n (get n);
}

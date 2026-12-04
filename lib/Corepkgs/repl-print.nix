# Nix's value printer (src/libexpr/print.cc) for the REPL, in Nix.
#
# The REPL prints a value with colours always on, at depth 1 at the prompt and at full depth after
# :p; this file renders the same text.  It is a corepkg (not a part of cli.nix) so that a child
# mlnix, checking a REPL line, can import it too: <nix/repl-print.nix>.
#
# Nix tracks VALUE IDENTITY to print «repeated»; Nix code cannot see identity, so this compares by
# equality instead: distinct but equal values print as repeats.
{ }:
let
  inherit (builtins)
    attrNames attrValues concatStringsSep elem elemAt filter foldl' fromJSON genList head length map match
    replaceStrings split stringLength substring toJSON toString tryEval typeOf;

  esc = fromJSON "\"\\u001b\"";
  ansi = code: s: "${esc}[${code}m${s}${esc}[0m";
  reserved = [ "if" "then" "else" "assert" "with" "let" "in" "rec" "inherit" ];
  isVarName = s: s != "" && !(elem s reserved) && match "[a-zA-Z_][a-zA-Z0-9_'-]*" s != null;
  str = s: "\"" + concatStringsSep "" (genList (i:
      let c = substring i 1 s; nx = substring (i + 1) 1 s; in
      if c == "\"" then "\\\"" else if c == "\\" then "\\\\" else if c == "\n" then "\\n"
      else if c == "\r" then "\\r" else if c == "\t" then "\\t" else if c == "$" && nx == "{" then "\\$" else c)
    (stringLength s)) + "\"";
  attrName = s: if isVarName s then s else str s;
  # C++'s ostream default (%g, 6 significant digits) from the shortest form toJSON gives
  float = v:
    let
      j = toJSON v;
      neg = substring 0 1 j == "-";
      body = if neg then substring 1 (stringLength j - 1) j else j;
      parts = filter (x: !builtins.isList x) (split "[eE]" body);
      mant = head parts;
      intPart = if mant == "" then "0" else head (filter (x: !builtins.isList x) (split "\\." mant));
      fracPart = let m = match "[0-9]*\\.([0-9]*)" mant; in if m == null then "" else head m;
      exStr = if length parts > 1 then elemAt parts 1 else "0";
      exSign = substring 0 1 exStr == "-";
      exDigits = let d = replaceStrings [ "-" "+" ] [ "" "" ] exStr; z = match "0*([0-9]*)" d; in if z == null then "0" else head z;
      ex = (if exSign then -1 else 1) * (if exDigits == "" then 0 else fromJSON exDigits);
      allDigits0 = intPart + fracPart;
      lead = stringLength (head (split "[1-9]" allDigits0)); # digits of leading zeros
      e10 = stringLength intPart - 1 - lead + ex;
      raw = substring lead 40 allDigits0;
      six = substring 0 6 raw;
      roundUp = stringLength raw > 6 && elem (substring 6 1 raw) [ "5" "6" "7" "8" "9" ];
      bumped = if !roundUp then six else let n = fromJSON (head (split "0*$" six) + "0") + 1; in substring 0 6 (toString n + "00000000");
      carry = roundUp && stringLength bumped > 6;
      digits = if carry then substring 1 6 bumped else bumped;
      e = if carry then e10 + 1 else e10;
      strip = d: head (split "0*$" d);
      mantOf = ds: let m = strip ds; in (substring 0 1 m) + (if stringLength m > 1 then "." + substring 1 100 m else "");
      exOf = n: "e" + (if n < 0 then "-" else "+") + (if stringLength (toString (if n < 0 then -n else n)) < 2 then "0" else "") + toString (if n < 0 then -n else n);
      fixedN = e + 1;
      fixed = if fixedN <= 0 then "0." + concatStringsSep "" (genList (_: "0") (-fixedN)) + strip digits
        else if fixedN >= 6 then strip digits
        else let d = digits + "000000"; in (substring 0 fixedN d) + (if strip (substring fixedN 20 d) == "" then "" else "." + strip (substring fixedN 20 d));
    in (if neg then "-" else "") + (if e < -4 || e >= 6 then mantOf digits + exOf e else fixed);
  # printValue at depth d: a collection past maxD elides; seen is threaded through siblings in
  # print order, as Nix's mutable set is
  show = seen: d: maxD: v:
    let
      t = typeOf v;
      ind = concatStringsSep "" (genList (_: "  ") d);
      again = foldl' (acc: y: acc || (tryEval (v == y)).value) false seen;
      scalar = x: { text = x; seen = seen; };
      go = acc: x: let r = show acc.seen (d + 1) maxD x; in { texts = acc.texts ++ [ r.text ]; seen = r.seen; };
      walk = xs: foldl' go { texts = [ ]; seen = seen ++ [ v ]; } xs;
    in
    if t == "int" || t == "bool" || t == "null" then scalar (ansi "36;1" (if t == "bool" then (if v then "true" else "false") else if t == "null" then "null" else toString v))
    else if t == "float" then scalar (ansi "36;1" (float v))
    else if t == "string" then scalar (ansi "35;1" (str v))
    else if t == "path" then scalar (ansi "32;1" (toString v))
    else if t == "lambda" then scalar (ansi "34;1" "«lambda»")
    else if t == "list" then
      (if v != [ ] && again then scalar (ansi "35;1" "«repeated»")
       else if d >= maxD then { text = "[ ... ]"; seen = seen ++ [ v ]; }
       else let acc = walk v;
                pretty = length v > 1 || (length v == 1 && elem (typeOf (head v)) [ "list" "set" ]);
            in { text = if v == [ ] then "[ ]"
                 else if !pretty then "[ " + concatStringsSep " " acc.texts + " ]"
                 else "[\n" + concatStringsSep "" (map (x: ind + "  " + x + "\n") acc.texts) + ind + "]";
                 seen = acc.seen; })
    else # set
      (if again then scalar (ansi "35;1" "«repeated»")
       else if v ? type && (tryEval v.type).value == "derivation" then scalar (ansi "32;1" ("«derivation" + (if v ? drvPath then " " + toString v.drvPath else "") + "»"))
       else if d >= maxD then { text = "{ ... }"; seen = seen ++ [ v ]; }
       else let names = attrNames v; acc = walk (map (n: v.${n}) names);
                pretty = length names > 1 || (length names == 1 && elem (typeOf (head (attrValues v))) [ "list" "set" ]);
                rows = genList (i: attrName (elemAt names i) + " = " + elemAt acc.texts i + ";") (length names);
            in { text = if names == [ ] then "{ }"
                 else if !pretty then "{ " + concatStringsSep " " rows + " }"
                 else "{\n" + concatStringsSep "" (map (r: ind + "  " + r + "\n") rows) + ind + "}";
                 seen = acc.seen; });
  print = maxD: v: (show [ ] 0 maxD v).text;
in { inherit ansi attrName str float show print; }

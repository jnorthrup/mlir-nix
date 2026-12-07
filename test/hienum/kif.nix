# Step 1's reader: KIF text into Nix values, written in the Nix language and nothing else.
#
# A form is a Nix list; an atom is a Nix string, kept as it is written (a "string" keeps its quotes, ?X its question mark).
# `forms text` is every top-level form of a file, in order; comments are dropped.  The tokenizer is one builtins.split; the
# reader is one foldl' over the tokens whose stack and whose top-level list are cons cells ({ h; t; }), so that no step copies a
# growing list, and the top-level forms are read off the cons list at the end by builtins.genericClosure, which walks it
# without recursion (a SUMO file has tens of thousands of forms).
let
  inherit (builtins) elemAt filter foldl' genericClosure head isList length map split substring;

  # a "string" (KIF strings in SUMO hold no escaped quote), a comment, a parenthesis, or any other run of characters
  tokenRe = "(\"[^\"]*\"|;[^\n]*|[()]|[^ \t\r\n();\"]+)";

  tokens = text: filter (t: substring 0 1 t != ";") (map head (filter isList (split tokenRe text)));

  # a cons list's elements, first to last, without recursion
  consToList = c:
    map (x: x.c.h) (filter (x: x.c != null) (genericClosure {
      startSet = [ { key = 0; inherit c; } ];
      operator = x: if x.c == null then [ ] else [ { key = x.key + 1; c = x.c.t; } ];
    }));
  # a cons list built by prepending, read back in the order the elements were prepended
  reverseCons = c: foldl' (acc: x: { h = x; t = acc; }) null (consToList c);

  # state: open = the stack of open forms (cons list; each frame a reversed cons list of its elements, null when empty);
  # top = the top-level forms read so far (reversed cons list); depth = how many forms are open.
  step = s: t:
    if t == "(" then s // { open = { h = null; t = s.open; }; depth = s.depth + 1; }
    else if t == ")" then
      if s.depth == 0 then throw "kif.nix: unbalanced ')'"
      else
        let form = consToList (reverseCons s.open.h); rest = s.open.t; in
        if s.depth == 1 then s // { open = rest; depth = 0; top = { h = form; t = s.top; }; }
        else s // { open = { h = { h = form; t = rest.h; }; t = rest.t; }; depth = s.depth - 1; }
    else if s.depth == 0 then s // { top = { h = t; t = s.top; }; }
    else s // { open = { h = { h = t; t = s.open.h; }; t = s.open.t; }; };

  forms = text:
    let end = foldl' step { open = null; top = null; depth = 0; } (tokens text); in
    if end.depth != 0 then throw "kif.nix: ${toString end.depth} unclosed '('"
    else consToList (reverseCons end.top);

  # A term that names something: not a variable (?X, @ROW), not a string, not a number, not a form.
  isConstant = a:
    !(isList a) && a != "" && (let c = substring 0 1 a; in
      c != "?" && c != "@" && c != "\"" && builtins.match "[-+]?[0-9.].*" a == null);
in
{
  inherit tokens forms isConstant;
}

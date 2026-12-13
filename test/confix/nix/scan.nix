# The confix parser's flat index and tree in Nix, over TrikeShed's algebra:
# a text scanned once into rows (a span, a tag, a depth), then each row's
# children read off the spans.  The JSON syntax only, and only what a scan of
# containers indexes - see "Not done" at the end.
#
# The Kotlin it follows: src/commonMain/kotlin/borg/trikeshed/parse/confix/
# Confix.kt (Syntax.scan0: a byte loop with a quote state, an escape flag and a
# stack of open containers; a container's row is added when it closes, with the
# tag of its opener).  The MLIR twin is lowered/confix/ConfixCore.mlir (at8,
# put, setclose) in mlir-nix.
{ lib }:
let
  inherit (lib) join j series size at view toSeries _s;
  alpha = lib."α";

  # one row: the span (open, close) as a Twin, the tag, the depth it closed at
  row = open: close: tag: depth: { inherit open close tag depth; };

  # a container's tag from its opener
  tagOf = c: if c == "{" then "OBJECT" else if c == "[" then "ARRAY" else "UNKNOWN";

  # the scan: a fold over the text's characters.  State: the quote state, the
  # escape flag, the depth, the openers, the rows.
  #
  # It scans as the Kotlin does, without checking: a stray `]` closes nothing
  # (depth 0, no row), an escaped quote never closes the string, and a
  # container left open is closed at the text's last position.
  scan = text:
    let
      n = builtins.stringLength text;
      positions = builtins.genList (i: i) n;
      step = st: i:
        let c = builtins.substring i 1 text; in
        if st.inQuote then
          if st.escaped then st // { escaped = false; }
          else if c == "\\" then st // { escaped = true; }
          else if c == "\"" then st // { inQuote = false; }
          else st
        else if c == "\"" then st // { inQuote = true; }
        else if c == "{" || c == "[" then
          st // { depth = st.depth + 1; openers = st.openers ++ [ { char = c; pos = i; } ]; }
        else if c == "}" || c == "]" then
          (if st.depth == 0 then st
           else
             let
               d = st.depth - 1;
               o = builtins.elemAt st.openers d;
             in
             st // {
               depth = d;
               rows = st.rows ++ [ (row o.pos i (tagOf o.char) d) ];
             })
        else st;
      folded = builtins.foldl' step {
        inQuote = false; escaped = false; depth = 0; openers = [ ]; rows = [ ];
      } positions;
      # what is still open closes at the last position (scan0: while depth > 0 pop(src.size - 1))
      closeRest = st:
        if st.depth == 0 then st
        else
          let
            d = st.depth - 1;
            o = builtins.elemAt st.openers d;
          in
          closeRest (st // {
            depth = d;
            rows = st.rows ++ [ (row o.pos (n - 1) (tagOf o.char) d) ];
          });
    in
    (closeRest folded).rows;

  # the index as TrikeShed's facets: Spans (a Twin a row), Tags, Depths
  index = text:
    let rows = scan text; in
    {
      Spans = alpha (r: j r.open r.close) (toSeries rows);
      Tags = alpha (r: r.tag) (toSeries rows);
      Depths = alpha (r: r.depth) (toSeries rows);
    };

  # DirectChildren: a row's children are the rows it encloses and no other row
  # between them does - the nearest enclosing row is the parent.
  parentOf = rows: r:
    let
      enclosing = builtins.filter
        (o: o.open < r.open && r.close <= o.close && !(o.open == r.open && o.close == r.close))
        rows;
    in
    if enclosing == [ ] then -1
    else
      # the innermost: the one with the largest open
      (builtins.head (builtins.sort (a: b: a.open > b.open) enclosing)).open;

  children = text:
    let
      rows = scan text;
      withPos = builtins.genList (i: (builtins.elemAt rows i) // { pos = i; }) (builtins.length rows);
      byParent = builtins.groupBy (r: toString (parentOf withPos r)) withPos;
    in
    parent: byParent.${toString parent} or [ ];

  # Not done, and why: scalars are not indexed (this indexes containers
  # only); the CBOR syntax needs a byte's numeric value, and Nix has no
  # ord/char primitive (this mlnix registers none) - only text is readable;
  # YAML is a whole indentation parser on the Kotlin side
  # (borg.trikeshed.parse.yaml.YamlParser), not a byte scan; and key names
  # are not resolved (KeyToChild).  What it does is enough to time a Nix
  # evaluation of the same scan the MLIR side runs.
in
{
  inherit scan index children;
  # the numbers a benchmark prints: rows, the deepest nesting, and a checksum
  # over the spans so no row can be dropped as unused.
  summary = text:
    let
      rows = scan text;
      spans = index text;
    in
    {
      rows = builtins.length rows;
      maxDepth = builtins.foldl' (a: r: if r.depth > a then r.depth else a) 0 rows;
      checksum = builtins.foldl' (a: r: a + r.open * 31 + r.close) 0 rows;
      seriesRows = size spans.Spans;
      firstRow = if rows == [ ] then null else builtins.head rows;
    };
}

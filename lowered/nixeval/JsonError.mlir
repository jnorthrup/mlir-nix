// builtins.fromJSON's error words, as Nix 2.35.4 prints them: nlohmann::json's (3.12; Nix's parser is its sax_parse,
// strict), for a text confix.checked (JsonRead.mlir) faulted on.  The words depend on state that reader does not keep:
// the token last read (a lexer error, or the token's type), the parser's context and what it expected there, the token
// string (all read since the last string or number began, as nlohmann's get pushes and unget pops it; a control byte
// shown as <U+XXXX>) and the position as nlohmann counts it (a character a get, back one an unget, a newline a new line,
// an unget of one leaving column 0).  So the text is read again here from its start, on the error path alone, by
// nlohmann's own lexer and parser: detail/input/lexer.hpp (skip_bom, skip_whitespace, scan, scan_literal, scan_string,
// get_codepoint, next_byte_in_range, scan_number) and parser.hpp (sax_parse_internal with its stack of open containers,
// then the strict end of input; exception_message).  A float out of range (out_of_range.406) is the reader's fault 16.
//
// nixev_json_error(src, n, into, cap) -> the words' length: "[json.exception.parse_error.101] parse error at line L,
// column C: ...", of which at most cap bytes are written into `into` (so (nullptr, 0) measures them, composite::drainText's
// protocol); 0 when nlohmann finds no syntax error.
//
// The lexer's record (i64 words): 0 src, 1 n, 2 the next byte to read, 3 current (a byte, -1 at the end), 4 an unget
// pending, 5 chars_read_total, 6 chars_read_current_line, 7 lines_read, 8 / 9 the token string as a window of src,
// 10 the error (1 invalid literal, 2 BOM, 3-6 a number's, 7-12 a string's, 13 a control character), 11 that character.
// Tokens, lexer::token_type's order: 1 true, 2 false, 3 null, 4 string, 5 number, 6 '[', 7 '{', 8 ']', 9 '}', 10 ':',
// 11 ',', 12 parse error, 13 end of input, 14 '[', '{', or a literal (expected only), 0 none (expected only).
// The words are pieces of one blob: 0-9 the frame, 10-14 the contexts, 15-29 the token names, 30-41 the lexer's errors,
// 42-76 a control character's message and the names of the 32, 77-79 " or \", "<U+", ">".

llvm.mlir.global internal constant @je_blob("[json.exception.parse_error.101] parse error at line , column : attempting to parse an empty input; check that your input string or stream contains the expected JSONsyntax error while parsing  - ; last read: ''unexpected ; expected valueobject keyobject separatorarrayobject<uninitialized>true literalfalse literalnull literalstring literalnumber literal'[''{'']''}'':'','<parse error>end of input'[', '{', or a literalinvalid literalinvalid BOM; must be 0xEF 0xBB 0xBF if giveninvalid number; expected digit after '-'invalid number; expected digit after '.'invalid number; expected '+', '-', or digit after exponentinvalid number; expected digit after exponent signinvalid string: missing closing quoteinvalid string: '\5Cu' must be followed by 4 hex digitsinvalid string: surrogate U+D800..U+DBFF must be followed by U+DC00..U+DFFFinvalid string: surrogate U+DC00..U+DFFF must follow U+D800..U+DBFFinvalid string: forbidden character after backslashinvalid string: ill-formed UTF-8 byteinvalid string: control character U+ () must be escaped to \5CuNULSOHSTXETXEOTENQACKBELBSHTLFVTFFCRSOSIDLEDC1DC2DC3DC4NAKSYNETBCANEMSUBESCFSGSRSUS or \5C<U+>") {addr_space = 0 : i32}
llvm.mlir.global internal constant @je_off(dense<[0, 53, 62, 64, 165, 192, 195, 209, 210, 221, 232, 237, 247, 263, 268, 274, 289, 301, 314, 326, 340, 354, 357, 360, 363, 366, 369, 372, 385, 397, 419, 434, 478, 518, 558, 616, 666, 703, 756, 831, 898, 949, 986, 1022, 1024, 1047, 1050, 1053, 1056, 1059, 1062, 1065, 1068, 1071, 1073, 1075, 1077, 1079, 1081, 1083, 1085, 1087, 1090, 1093, 1096, 1099, 1102, 1105, 1108, 1111, 1114, 1116, 1119, 1122, 1124, 1126, 1128, 1130, 1135, 1138]> : tensor<80xi32>) {addr_space = 0 : i32} : !llvm.array<80 x i32>
llvm.mlir.global internal constant @je_len(dense<[53, 9, 2, 101, 27, 3, 14, 1, 11, 11, 5, 10, 16, 5, 6, 15, 12, 13, 12, 14, 14, 3, 3, 3, 3, 3, 3, 13, 12, 22, 15, 44, 40, 40, 58, 50, 37, 53, 75, 67, 51, 37, 36, 2, 23, 3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 2, 2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 2, 3, 3, 2, 2, 2, 2, 5, 3, 1]> : tensor<80xi32>) {addr_space = 0 : i32} : !llvm.array<80 x i32>

llvm.mlir.global internal constant @je_lits("truefalsenull") {addr_space = 0 : i32}

// ---- the record ----
func.func private @je_rd(%L: !llvm.ptr, %k: i64) -> i64 {
  %p = llvm.getelementptr %L[%k] : (!llvm.ptr, i64) -> !llvm.ptr, i64
  %v = llvm.load %p : !llvm.ptr -> i64
  return %v : i64
}
func.func private @je_wr(%L: !llvm.ptr, %k: i64, %v: i64) {
  %p = llvm.getelementptr %L[%k] : (!llvm.ptr, i64) -> !llvm.ptr, i64
  llvm.store %v, %p : i64, !llvm.ptr
  return
}
func.func private @je_add(%L: !llvm.ptr, %k: i64, %d: i64) {
  %v = func.call @je_rd(%L, %k) : (!llvm.ptr, i64) -> i64
  %w = arith.addi %v, %d : i64
  func.call @je_wr(%L, %k, %w) : (!llvm.ptr, i64, i64) -> ()
  return
}
// byte i of the text, 0..255
func.func private @je_byte(%L: !llvm.ptr, %i: i64) -> i64 {
  %s = llvm.load %L : !llvm.ptr -> !llvm.ptr
  %q = llvm.getelementptr %s[%i] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %b = llvm.load %q : !llvm.ptr -> i8
  %w = arith.extui %b : i8 to i64
  return %w : i64
}
func.func private @je_in(%c: i64, %lo: i64, %hi: i64) -> i1 {
  %a = arith.cmpi sge, %c, %lo : i64
  %b = arith.cmpi sle, %c, %hi : i64
  %r = arith.andi %a, %b : i1
  return %r : i1
}
func.func private @je_digit(%c: i64) -> i1 {
  %lo = arith.constant 48 : i64
  %hi = arith.constant 57 : i64
  %r = func.call @je_in(%c, %lo, %hi) : (i64, i64, i64) -> i1
  return %r : i1
}
func.func private @je_e(%c: i64) -> i1 {
  %e = arith.constant 101 : i64
  %E = arith.constant 69 : i64
  %a = arith.cmpi eq, %c, %e : i64
  %b = arith.cmpi eq, %c, %E : i64
  %r = arith.ori %a, %b : i1
  return %r : i1
}

// ---- the lexer ----
// get: a character read (the ungot one again), counted, pushed to the token string; a newline starts a line
func.func private @je_get(%L: !llvm.ptr) -> i64 {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %m1 = arith.constant -1 : i64
  %nl = arith.constant 10 : i64
  %k1 = arith.constant 1 : i64
  %k2 = arith.constant 2 : i64
  %k3 = arith.constant 3 : i64
  %k4 = arith.constant 4 : i64
  %k5 = arith.constant 5 : i64
  %k6 = arith.constant 6 : i64
  %k7 = arith.constant 7 : i64
  %k9 = arith.constant 9 : i64
  func.call @je_add(%L, %k5, %c1) : (!llvm.ptr, i64, i64) -> ()
  func.call @je_add(%L, %k6, %c1) : (!llvm.ptr, i64, i64) -> ()
  %u = func.call @je_rd(%L, %k4) : (!llvm.ptr, i64) -> i64
  %again = arith.cmpi ne, %u, %c0 : i64
  cf.cond_br %again, ^again, ^read
^again:
  func.call @je_wr(%L, %k4, %c0) : (!llvm.ptr, i64, i64) -> ()
  %cu = func.call @je_rd(%L, %k3) : (!llvm.ptr, i64) -> i64
  cf.br ^got(%cu : i64)
^read:
  %pos = func.call @je_rd(%L, %k2) : (!llvm.ptr, i64) -> i64
  %n = func.call @je_rd(%L, %k1) : (!llvm.ptr, i64) -> i64
  %more = arith.cmpi ult, %pos, %n : i64
  cf.cond_br %more, ^byte, ^got(%m1 : i64)
^byte:
  %b = func.call @je_byte(%L, %pos) : (!llvm.ptr, i64) -> i64
  %pos1 = arith.addi %pos, %c1 : i64
  func.call @je_wr(%L, %k2, %pos1) : (!llvm.ptr, i64, i64) -> ()
  cf.br ^got(%b : i64)
^got(%c: i64):
  func.call @je_wr(%L, %k3, %c) : (!llvm.ptr, i64, i64) -> ()
  %real = arith.cmpi ne, %c, %m1 : i64
  %push = arith.extui %real : i1 to i64
  func.call @je_add(%L, %k9, %push) : (!llvm.ptr, i64, i64) -> ()
  %isnl = arith.cmpi eq, %c, %nl : i64
  cf.cond_br %isnl, ^line, ^done
^line:
  func.call @je_add(%L, %k7, %c1) : (!llvm.ptr, i64, i64) -> ()
  func.call @je_wr(%L, %k6, %c0) : (!llvm.ptr, i64, i64) -> ()
  cf.br ^done
^done:
  return %c : i64
}
// a run of a string's plain bytes (0x20-0x7F but '"' and '\') read at once, as get() reads each: counted, pushed to the
// token string, the last one current (none is a newline).  Nothing when an unget is pending.  Not inlined: it is the
// error path's one loop over most of a text.
func.func private @je_run(%L: !llvm.ptr) attributes {llvm.no_inline} {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %k1 = arith.constant 1 : i64
  %k2 = arith.constant 2 : i64
  %k3 = arith.constant 3 : i64
  %k4 = arith.constant 4 : i64
  %k5 = arith.constant 5 : i64
  %k6 = arith.constant 6 : i64
  %k9 = arith.constant 9 : i64
  %sp = arith.constant 32 : i64
  %x80 = arith.constant 128 : i64
  %quote = arith.constant 34 : i64
  %bslash = arith.constant 92 : i64
  %no = arith.constant false
  %u = func.call @je_rd(%L, %k4) : (!llvm.ptr, i64) -> i64
  %pend = arith.cmpi ne, %u, %c0 : i64
  cf.cond_br %pend, ^done, ^scan
^scan:
  %pos = func.call @je_rd(%L, %k2) : (!llvm.ptr, i64) -> i64
  %n = func.call @je_rd(%L, %k1) : (!llvm.ptr, i64) -> i64
  %end = scf.while (%q = %pos) : (i64) -> i64 {
    %in = arith.cmpi ult, %q, %n : i64
    %ok = scf.if %in -> (i1) {
      %b = func.call @je_byte(%L, %q) : (!llvm.ptr, i64) -> i64
      %ge = arith.cmpi uge, %b, %sp : i64
      %lt = arith.cmpi ult, %b, %x80 : i64
      %nq = arith.cmpi ne, %b, %quote : i64
      %nb = arith.cmpi ne, %b, %bslash : i64
      %r1 = arith.andi %ge, %lt : i1
      %r2 = arith.andi %nq, %nb : i1
      %r = arith.andi %r1, %r2 : i1
      scf.yield %r : i1
    } else {
      scf.yield %no : i1
    }
    scf.condition(%ok) %q : i64
  } do {
  ^bb0(%q1: i64):
    %q2 = arith.addi %q1, %c1 : i64
    scf.yield %q2 : i64
  }
  %k = arith.subi %end, %pos : i64
  %any = arith.cmpi ne, %k, %c0 : i64
  cf.cond_br %any, ^adv, ^done
^adv:
  func.call @je_wr(%L, %k2, %end) : (!llvm.ptr, i64, i64) -> ()
  func.call @je_add(%L, %k5, %k) : (!llvm.ptr, i64, i64) -> ()
  func.call @je_add(%L, %k6, %k) : (!llvm.ptr, i64, i64) -> ()
  func.call @je_add(%L, %k9, %k) : (!llvm.ptr, i64, i64) -> ()
  %lastp = arith.subi %end, %c1 : i64
  %last = func.call @je_byte(%L, %lastp) : (!llvm.ptr, i64) -> i64
  func.call @je_wr(%L, %k3, %last) : (!llvm.ptr, i64, i64) -> ()
  cf.br ^done
^done:
  return
}
// unget: the character read again next; at a line's start the line goes back and the column stays 0
func.func private @je_unget(%L: !llvm.ptr) {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %m1 = arith.constant -1 : i64
  %k3 = arith.constant 3 : i64
  %k4 = arith.constant 4 : i64
  %k5 = arith.constant 5 : i64
  %k6 = arith.constant 6 : i64
  %k7 = arith.constant 7 : i64
  %k9 = arith.constant 9 : i64
  func.call @je_wr(%L, %k4, %c1) : (!llvm.ptr, i64, i64) -> ()
  func.call @je_add(%L, %k5, %m1) : (!llvm.ptr, i64, i64) -> ()
  %col = func.call @je_rd(%L, %k6) : (!llvm.ptr, i64) -> i64
  %start = arith.cmpi eq, %col, %c0 : i64
  cf.cond_br %start, ^line, ^back
^line:
  %ln = func.call @je_rd(%L, %k7) : (!llvm.ptr, i64) -> i64
  %some = arith.cmpi sgt, %ln, %c0 : i64
  %dec = arith.extui %some : i1 to i64
  %ln2 = arith.subi %ln, %dec : i64
  func.call @je_wr(%L, %k7, %ln2) : (!llvm.ptr, i64, i64) -> ()
  cf.br ^pop
^back:
  func.call @je_add(%L, %k6, %m1) : (!llvm.ptr, i64, i64) -> ()
  cf.br ^pop
^pop:
  %c = func.call @je_rd(%L, %k3) : (!llvm.ptr, i64) -> i64
  %real = arith.cmpi ne, %c, %m1 : i64
  %one = arith.extui %real : i1 to i64
  %neg = arith.subi %c0, %one : i64
  func.call @je_add(%L, %k9, %neg) : (!llvm.ptr, i64, i64) -> ()
  return
}
// the token string starts at the current character (reset, for a string or a number)
func.func private @je_reset(%L: !llvm.ptr) {
  %c1 = arith.constant 1 : i64
  %k8 = arith.constant 8 : i64
  %k9 = arith.constant 9 : i64
  %te = func.call @je_rd(%L, %k9) : (!llvm.ptr, i64) -> i64
  %ts = arith.subi %te, %c1 : i64
  func.call @je_wr(%L, %k8, %ts) : (!llvm.ptr, i64, i64) -> ()
  return
}
// a lexer error: its code kept, the token a parse error
func.func private @je_fail(%L: !llvm.ptr, %e: i64) -> i64 {
  %k10 = arith.constant 10 : i64
  %pe = arith.constant 12 : i64
  func.call @je_wr(%L, %k10, %e) : (!llvm.ptr, i64, i64) -> ()
  return %pe : i64
}
// scan_literal: the rest of "true", "false" or "null" (at off, len bytes of je_lits), else an invalid literal
func.func private @je_literal(%L: !llvm.ptr, %off: i64, %len: i64, %tok: i64) -> i64 {
  %c1 = arith.constant 1 : i64
  %lits = llvm.mlir.addressof @je_lits : !llvm.ptr
  cf.br ^next(%c1 : i64)
^next(%i: i64):
  %done = arith.cmpi eq, %i, %len : i64
  cf.cond_br %done, ^ok, ^step
^step:
  %c = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %at = arith.addi %off, %i : i64
  %q = llvm.getelementptr %lits[%at] : (!llvm.ptr, i64) -> !llvm.ptr, i8
  %b = llvm.load %q : !llvm.ptr -> i8
  %want = arith.extui %b : i8 to i64
  %same = arith.cmpi eq, %c, %want : i64
  %i1 = arith.addi %i, %c1 : i64
  cf.cond_br %same, ^next(%i1 : i64), ^bad
^bad:
  %t = func.call @je_fail(%L, %c1) : (!llvm.ptr, i64) -> i64
  return %t : i64
^ok:
  return %tok : i64
}
// a hex digit's value, -1 for any other character
func.func private @je_hexval(%c: i64) -> i64 {
  %m1 = arith.constant -1 : i64
  %d0 = arith.constant 48 : i64
  %d9 = arith.constant 57 : i64
  %ua = arith.constant 65 : i64
  %uf = arith.constant 70 : i64
  %la = arith.constant 97 : i64
  %lf = arith.constant 102 : i64
  %bd = arith.constant 48 : i64
  %bu = arith.constant 55 : i64
  %bl = arith.constant 87 : i64
  %isd = func.call @je_in(%c, %d0, %d9) : (i64, i64, i64) -> i1
  %isu = func.call @je_in(%c, %ua, %uf) : (i64, i64, i64) -> i1
  %isl = func.call @je_in(%c, %la, %lf) : (i64, i64, i64) -> i1
  %vd = arith.subi %c, %bd : i64
  %vu = arith.subi %c, %bu : i64
  %vl = arith.subi %c, %bl : i64
  %r1 = arith.select %isl, %vl, %m1 : i64
  %r2 = arith.select %isu, %vu, %r1 : i64
  %r3 = arith.select %isd, %vd, %r2 : i64
  return %r3 : i64
}
// get_codepoint: the four hex digits after \u, -1 at the first that is none
func.func private @je_hex(%L: !llvm.ptr) -> i64 {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c4 = arith.constant 4 : i64
  %c16 = arith.constant 16 : i64
  %m1 = arith.constant -1 : i64
  cf.br ^next(%c0, %c0 : i64, i64)
^next(%i: i64, %acc: i64):
  %done = arith.cmpi eq, %i, %c4 : i64
  cf.cond_br %done, ^ok, ^step
^step:
  %c = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %v = func.call @je_hexval(%c) : (i64) -> i64
  %bad = arith.cmpi slt, %v, %c0 : i64
  %acc16 = arith.muli %acc, %c16 : i64
  %acc2 = arith.addi %acc16, %v : i64
  %i1 = arith.addi %i, %c1 : i64
  cf.cond_br %bad, ^fail, ^next(%i1, %acc2 : i64, i64)
^fail:
  return %m1 : i64
^ok:
  return %acc : i64
}
// next_byte_in_range: a byte read in [lo, hi] (the end is in none)
func.func private @je_range(%L: !llvm.ptr, %lo: i64, %hi: i64) -> i1 {
  %c = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %r = func.call @je_in(%c, %lo, %hi) : (i64, i64, i64) -> i1
  return %r : i1
}
// a UTF-8 sequence's k bytes after its lead: the first in [lo, hi], the others in [80, BF]; read up to the first that fails
func.func private @je_utf8(%L: !llvm.ptr, %lo: i64, %hi: i64, %k: i64) -> i1 {
  %c1 = arith.constant 1 : i64
  %x80 = arith.constant 128 : i64
  %xbf = arith.constant 191 : i64
  %yes = arith.constant true
  %no = arith.constant false
  %ok = func.call @je_range(%L, %lo, %hi) : (!llvm.ptr, i64, i64) -> i1
  cf.cond_br %ok, ^more(%c1 : i64), ^fail
^more(%i: i64):
  %done = arith.cmpi eq, %i, %k : i64
  cf.cond_br %done, ^pass, ^step
^step:
  %ok2 = func.call @je_range(%L, %x80, %xbf) : (!llvm.ptr, i64, i64) -> i1
  %i1 = arith.addi %i, %c1 : i64
  cf.cond_br %ok2, ^more(%i1 : i64), ^fail
^pass:
  return %yes : i1
^fail:
  return %no : i1
}
// scan_string, from its opening quote: its escapes, its control characters, its UTF-8
func.func private @je_string(%L: !llvm.ptr) -> i64 {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %c3 = arith.constant 3 : i64
  %m1 = arith.constant -1 : i64
  %quote = arith.constant 34 : i64
  %bslash = arith.constant 92 : i64
  %space = arith.constant 32 : i64
  %x80 = arith.constant 128 : i64
  %xa0 = arith.constant 160 : i64
  %x90 = arith.constant 144 : i64
  %x8f = arith.constant 143 : i64
  %x9f = arith.constant 159 : i64
  %xbf = arith.constant 191 : i64
  %xc2 = arith.constant 194 : i64
  %xdf = arith.constant 223 : i64
  %xe0 = arith.constant 224 : i64
  %xe1 = arith.constant 225 : i64
  %xec = arith.constant 236 : i64
  %xed = arith.constant 237 : i64
  %xee = arith.constant 238 : i64
  %xef = arith.constant 239 : i64
  %xf0 = arith.constant 240 : i64
  %xf1 = arith.constant 241 : i64
  %xf3 = arith.constant 243 : i64
  %xf4 = arith.constant 244 : i64
  %hs0 = arith.constant 55296 : i64
  %hs1 = arith.constant 56319 : i64
  %ls0 = arith.constant 56320 : i64
  %ls1 = arith.constant 57343 : i64
  %u = arith.constant 117 : i64
  %e7 = arith.constant 7 : i64
  %e8 = arith.constant 8 : i64
  %e9 = arith.constant 9 : i64
  %e10 = arith.constant 10 : i64
  %e11 = arith.constant 11 : i64
  %e12 = arith.constant 12 : i64
  %k11 = arith.constant 11 : i64
  %str = arith.constant 4 : i64
  func.call @je_reset(%L) : (!llvm.ptr) -> ()
  cf.br ^loop
^loop:
  func.call @je_run(%L) : (!llvm.ptr) -> ()
  %c = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %eof = arith.cmpi eq, %c, %m1 : i64
  cf.cond_br %eof, ^err(%e7 : i64), ^q
^q:
  %isq = arith.cmpi eq, %c, %quote : i64
  cf.cond_br %isq, ^ok, ^bs
^bs:
  %isb = arith.cmpi eq, %c, %bslash : i64
  cf.cond_br %isb, ^esc, ^ctl
^ctl:
  %isc = arith.cmpi slt, %c, %space : i64
  cf.cond_br %isc, ^control, ^ascii
^ascii:
  %isa = arith.cmpi slt, %c, %x80 : i64
  cf.cond_br %isa, ^loop, ^multi
^multi:
  // the lead bytes scan_string takes, and the ranges of the bytes after them (none: an ill-formed byte)
  %two = func.call @je_in(%c, %xc2, %xdf) : (i64, i64, i64) -> i1
  %isE0 = arith.cmpi eq, %c, %xe0 : i64
  %e1ec = func.call @je_in(%c, %xe1, %xec) : (i64, i64, i64) -> i1
  %eeef = func.call @je_in(%c, %xee, %xef) : (i64, i64, i64) -> i1
  %isED = arith.cmpi eq, %c, %xed : i64
  %isF0 = arith.cmpi eq, %c, %xf0 : i64
  %f1f3 = func.call @je_in(%c, %xf1, %xf3) : (i64, i64, i64) -> i1
  %isF4 = arith.cmpi eq, %c, %xf4 : i64
  %t1 = arith.ori %isE0, %e1ec : i1
  %t2 = arith.ori %eeef, %isED : i1
  %three = arith.ori %t1, %t2 : i1
  %f1 = arith.ori %isF0, %f1f3 : i1
  %four = arith.ori %f1, %isF4 : i1
  %k3 = arith.select %four, %c3, %c0 : i64
  %k2 = arith.select %three, %c2, %k3 : i64
  %k = arith.select %two, %c1, %k2 : i64
  %lo1 = arith.select %isF0, %x90, %x80 : i64
  %lo = arith.select %isE0, %xa0, %lo1 : i64
  %hi1 = arith.select %isF4, %x8f, %xbf : i64
  %hi = arith.select %isED, %x9f, %hi1 : i64
  %none = arith.cmpi eq, %k, %c0 : i64
  cf.cond_br %none, ^err(%e12 : i64), ^seq
^seq:
  %wf = func.call @je_utf8(%L, %lo, %hi, %k) : (!llvm.ptr, i64, i64, i64) -> i1
  cf.cond_br %wf, ^loop, ^err(%e12 : i64)
^esc:
  // \" \\ \/ \b \f \n \r \t, \u, else forbidden
  %e = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %s1 = arith.constant 34 : i64
  %s2 = arith.constant 92 : i64
  %s3 = arith.constant 47 : i64
  %s4 = arith.constant 98 : i64
  %s5 = arith.constant 102 : i64
  %s6 = arith.constant 110 : i64
  %s7 = arith.constant 114 : i64
  %s8 = arith.constant 116 : i64
  %a1 = arith.cmpi eq, %e, %s1 : i64
  %a2 = arith.cmpi eq, %e, %s2 : i64
  %a3 = arith.cmpi eq, %e, %s3 : i64
  %a4 = arith.cmpi eq, %e, %s4 : i64
  %a5 = arith.cmpi eq, %e, %s5 : i64
  %a6 = arith.cmpi eq, %e, %s6 : i64
  %a7 = arith.cmpi eq, %e, %s7 : i64
  %a8 = arith.cmpi eq, %e, %s8 : i64
  %o1 = arith.ori %a1, %a2 : i1
  %o2 = arith.ori %a3, %a4 : i1
  %o3 = arith.ori %a5, %a6 : i1
  %o4 = arith.ori %a7, %a8 : i1
  %o5 = arith.ori %o1, %o2 : i1
  %o6 = arith.ori %o3, %o4 : i1
  %simple = arith.ori %o5, %o6 : i1
  cf.cond_br %simple, ^loop, ^isu
^isu:
  %isu = arith.cmpi eq, %e, %u : i64
  cf.cond_br %isu, ^uni, ^err(%e11 : i64)
^uni:
  %cp = func.call @je_hex(%L) : (!llvm.ptr) -> i64
  %neg = arith.cmpi slt, %cp, %c0 : i64
  cf.cond_br %neg, ^err(%e8 : i64), ^surr
^surr:
  %high = func.call @je_in(%cp, %hs0, %hs1) : (i64, i64, i64) -> i1
  cf.cond_br %high, ^pair, ^lone
^lone:
  %low = func.call @je_in(%cp, %ls0, %ls1) : (i64, i64, i64) -> i1
  cf.cond_br %low, ^err(%e10 : i64), ^loop
^pair:
  %g1 = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %gb = arith.cmpi eq, %g1, %bslash : i64
  cf.cond_br %gb, ^pair2, ^err(%e9 : i64)
^pair2:
  %g2 = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %gu = arith.cmpi eq, %g2, %u : i64
  cf.cond_br %gu, ^pair3, ^err(%e9 : i64)
^pair3:
  %cp2 = func.call @je_hex(%L) : (!llvm.ptr) -> i64
  %neg2 = arith.cmpi slt, %cp2, %c0 : i64
  cf.cond_br %neg2, ^err(%e8 : i64), ^pair4
^pair4:
  %low2 = func.call @je_in(%cp2, %ls0, %ls1) : (i64, i64, i64) -> i1
  cf.cond_br %low2, ^loop, ^err(%e9 : i64)
^control:
  func.call @je_wr(%L, %k11, %c) : (!llvm.ptr, i64, i64) -> ()
  %e13 = arith.constant 13 : i64
  cf.br ^err(%e13 : i64)
^ok:
  return %str : i64
^err(%code: i64):
  %t = func.call @je_fail(%L, %code) : (!llvm.ptr, i64) -> i64
  return %t : i64
}
// scan_number, from its first character: nlohmann's states, the character after the number ungot
func.func private @je_number(%L: !llvm.ptr) -> i64 {
  %k3 = arith.constant 3 : i64
  %minus = arith.constant 45 : i64
  %plus = arith.constant 43 : i64
  %zero = arith.constant 48 : i64
  %dot = arith.constant 46 : i64
  %e3 = arith.constant 3 : i64
  %e4 = arith.constant 4 : i64
  %e5 = arith.constant 5 : i64
  %e6 = arith.constant 6 : i64
  %num = arith.constant 5 : i64
  func.call @je_reset(%L) : (!llvm.ptr) -> ()
  %c = func.call @je_rd(%L, %k3) : (!llvm.ptr, i64) -> i64
  %neg = arith.cmpi eq, %c, %minus : i64
  cf.cond_br %neg, ^minus, ^first
^first:
  %z = arith.cmpi eq, %c, %zero : i64
  cf.cond_br %z, ^zero, ^any1
^minus:
  %m = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %mz = arith.cmpi eq, %m, %zero : i64
  cf.cond_br %mz, ^zero, ^minus2
^minus2:
  %md = func.call @je_digit(%m) : (i64) -> i1
  cf.cond_br %md, ^any1, ^err(%e3 : i64)
^zero:
  %d = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %isdot = arith.cmpi eq, %d, %dot : i64
  cf.cond_br %isdot, ^dec1, ^zero2
^zero2:
  %ze = func.call @je_e(%d) : (i64) -> i1
  cf.cond_br %ze, ^exp, ^done
^any1:
  %a = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %ad = func.call @je_digit(%a) : (i64) -> i1
  cf.cond_br %ad, ^any1, ^any1b
^any1b:
  %adot = arith.cmpi eq, %a, %dot : i64
  cf.cond_br %adot, ^dec1, ^any1c
^any1c:
  %ae = func.call @je_e(%a) : (i64) -> i1
  cf.cond_br %ae, ^exp, ^done
^dec1:
  %d1 = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %dd1 = func.call @je_digit(%d1) : (i64) -> i1
  cf.cond_br %dd1, ^dec2, ^err(%e4 : i64)
^dec2:
  %d2 = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %dd2 = func.call @je_digit(%d2) : (i64) -> i1
  cf.cond_br %dd2, ^dec2, ^dec2b
^dec2b:
  %de = func.call @je_e(%d2) : (i64) -> i1
  cf.cond_br %de, ^exp, ^done
^exp:
  %x = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %xp = arith.cmpi eq, %x, %plus : i64
  %xm = arith.cmpi eq, %x, %minus : i64
  %sg = arith.ori %xp, %xm : i1
  cf.cond_br %sg, ^sign, ^exp2
^exp2:
  %xd = func.call @je_digit(%x) : (i64) -> i1
  cf.cond_br %xd, ^any2, ^err(%e5 : i64)
^sign:
  %s = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %sd = func.call @je_digit(%s) : (i64) -> i1
  cf.cond_br %sd, ^any2, ^err(%e6 : i64)
^any2:
  %y = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %yd = func.call @je_digit(%y) : (i64) -> i1
  cf.cond_br %yd, ^any2, ^done
^done:
  func.call @je_unget(%L) : (!llvm.ptr) -> ()
  return %num : i64
^err(%code: i64):
  %t = func.call @je_fail(%L, %code) : (!llvm.ptr, i64) -> i64
  return %t : i64
}
// scan: the BOM at the very start, white space, then the token its first character begins
func.func private @je_scan(%L: !llvm.ptr) -> i64 {
  %c0 = arith.constant 0 : i64
  %m1 = arith.constant -1 : i64
  %k5 = arith.constant 5 : i64
  %xef = arith.constant 239 : i64
  %xbb = arith.constant 187 : i64
  %xbf = arith.constant 191 : i64
  %sp = arith.constant 32 : i64
  %ht = arith.constant 9 : i64
  %lf = arith.constant 10 : i64
  %cr = arith.constant 13 : i64
  %e1 = arith.constant 1 : i64
  %e2 = arith.constant 2 : i64
  %tot = func.call @je_rd(%L, %k5) : (!llvm.ptr, i64) -> i64
  %start = arith.cmpi eq, %tot, %c0 : i64
  cf.cond_br %start, ^bom, ^ws
^bom:
  %b1 = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %isef = arith.cmpi eq, %b1, %xef : i64
  cf.cond_br %isef, ^bom2, ^nobom
^nobom:
  func.call @je_unget(%L) : (!llvm.ptr) -> ()
  cf.br ^ws
^bom2:
  %b2 = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %isbb = arith.cmpi eq, %b2, %xbb : i64
  cf.cond_br %isbb, ^bom3, ^err(%e2 : i64)
^bom3:
  %b3 = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %isbf = arith.cmpi eq, %b3, %xbf : i64
  cf.cond_br %isbf, ^ws, ^err(%e2 : i64)
^ws:
  %c = func.call @je_get(%L) : (!llvm.ptr) -> i64
  %w1 = arith.cmpi eq, %c, %sp : i64
  %w2 = arith.cmpi eq, %c, %ht : i64
  %w3 = arith.cmpi eq, %c, %lf : i64
  %w4 = arith.cmpi eq, %c, %cr : i64
  %w12 = arith.ori %w1, %w2 : i1
  %w34 = arith.ori %w3, %w4 : i1
  %white = arith.ori %w12, %w34 : i1
  cf.cond_br %white, ^ws, ^t1
^t1:
  %ch1 = arith.constant 91 : i64
  %tk1 = arith.constant 6 : i64
  %is1 = arith.cmpi eq, %c, %ch1 : i64
  cf.cond_br %is1, ^ret(%tk1 : i64), ^t2
^t2:
  %ch2 = arith.constant 93 : i64
  %tk2 = arith.constant 8 : i64
  %is2 = arith.cmpi eq, %c, %ch2 : i64
  cf.cond_br %is2, ^ret(%tk2 : i64), ^t3
^t3:
  %ch3 = arith.constant 123 : i64
  %tk3 = arith.constant 7 : i64
  %is3 = arith.cmpi eq, %c, %ch3 : i64
  cf.cond_br %is3, ^ret(%tk3 : i64), ^t4
^t4:
  %ch4 = arith.constant 125 : i64
  %tk4 = arith.constant 9 : i64
  %is4 = arith.cmpi eq, %c, %ch4 : i64
  cf.cond_br %is4, ^ret(%tk4 : i64), ^t5
^t5:
  %ch5 = arith.constant 58 : i64
  %tk5 = arith.constant 10 : i64
  %is5 = arith.cmpi eq, %c, %ch5 : i64
  cf.cond_br %is5, ^ret(%tk5 : i64), ^t6
^t6:
  %ch6 = arith.constant 44 : i64
  %tk6 = arith.constant 11 : i64
  %is6 = arith.cmpi eq, %c, %ch6 : i64
  cf.cond_br %is6, ^ret(%tk6 : i64), ^t7
^t7:
  %cht = arith.constant 116 : i64
  %ist = arith.cmpi eq, %c, %cht : i64
  %o0 = arith.constant 0 : i64
  %l4 = arith.constant 4 : i64
  %tt = arith.constant 1 : i64
  cf.cond_br %ist, ^lit(%o0, %l4, %tt : i64, i64, i64), ^t8
^t8:
  %chf = arith.constant 102 : i64
  %isf = arith.cmpi eq, %c, %chf : i64
  %o4 = arith.constant 4 : i64
  %l5 = arith.constant 5 : i64
  %tf = arith.constant 2 : i64
  cf.cond_br %isf, ^lit(%o4, %l5, %tf : i64, i64, i64), ^t9
^t9:
  %chn = arith.constant 110 : i64
  %isn = arith.cmpi eq, %c, %chn : i64
  %o9 = arith.constant 9 : i64
  %l4n = arith.constant 4 : i64
  %tn = arith.constant 3 : i64
  cf.cond_br %isn, ^lit(%o9, %l4n, %tn : i64, i64, i64), ^t10
^t10:
  %chq = arith.constant 34 : i64
  %isq = arith.cmpi eq, %c, %chq : i64
  cf.cond_br %isq, ^str, ^t11
^t11:
  %chm = arith.constant 45 : i64
  %ism = arith.cmpi eq, %c, %chm : i64
  %isd = func.call @je_digit(%c) : (i64) -> i1
  %isnum = arith.ori %ism, %isd : i1
  cf.cond_br %isnum, ^num, ^t12
^t12:
  %nul = arith.cmpi eq, %c, %c0 : i64
  %end = arith.cmpi eq, %c, %m1 : i64
  %eoi = arith.ori %nul, %end : i1
  %tk13 = arith.constant 13 : i64
  cf.cond_br %eoi, ^ret(%tk13 : i64), ^err(%e1 : i64)
^lit(%off: i64, %len: i64, %tok: i64):
  %tl = func.call @je_literal(%L, %off, %len, %tok) : (!llvm.ptr, i64, i64, i64) -> i64
  return %tl : i64
^str:
  %ts = func.call @je_string(%L) : (!llvm.ptr) -> i64
  return %ts : i64
^num:
  %tn2 = func.call @je_number(%L) : (!llvm.ptr) -> i64
  return %tn2 : i64
^ret(%t: i64):
  return %t : i64
^err(%code: i64):
  %te = func.call @je_fail(%L, %code) : (!llvm.ptr, i64) -> i64
  return %te : i64
}

// ---- the words ----
// a byte at w when there is room; the place after it
func.func private @je_putb(%out: !llvm.ptr, %cap: i64, %w: i64, %b: i64) -> i64 {
  %c1 = arith.constant 1 : i64
  %room = arith.cmpi ult, %w, %cap : i64
  scf.if %room {
    %q = llvm.getelementptr %out[%w] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %t = arith.trunci %b : i64 to i8
    llvm.store %t, %q : i8, !llvm.ptr
  }
  %w1 = arith.addi %w, %c1 : i64
  return %w1 : i64
}
// piece k of the blob
func.func private @je_put(%out: !llvm.ptr, %cap: i64, %w: i64, %k: i64) -> i64 {
  %blob = llvm.mlir.addressof @je_blob : !llvm.ptr
  %offs = llvm.mlir.addressof @je_off : !llvm.ptr
  %lens = llvm.mlir.addressof @je_len : !llvm.ptr
  %op = llvm.getelementptr %offs[%k] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %o32 = llvm.load %op : !llvm.ptr -> i32
  %lp = llvm.getelementptr %lens[%k] : (!llvm.ptr, i64) -> !llvm.ptr, i32
  %l32 = llvm.load %lp : !llvm.ptr -> i32
  %o = arith.extui %o32 : i32 to i64
  %l = arith.extui %l32 : i32 to i64
  %zero = arith.constant 0 : index
  %one = arith.constant 1 : index
  %li = arith.index_cast %l : i64 to index
  %r = scf.for %i = %zero to %li step %one iter_args(%ww = %w) -> (i64) {
    %i64 = arith.index_cast %i : index to i64
    %at = arith.addi %o, %i64 : i64
    %q = llvm.getelementptr %blob[%at] : (!llvm.ptr, i64) -> !llvm.ptr, i8
    %b8 = llvm.load %q : !llvm.ptr -> i8
    %b = arith.extui %b8 : i8 to i64
    %w2 = func.call @je_putb(%out, %cap, %ww, %b) : (!llvm.ptr, i64, i64, i64) -> i64
    scf.yield %w2 : i64
  }
  return %r : i64
}
// v in decimal
func.func private @je_dec(%out: !llvm.ptr, %cap: i64, %w: i64, %v: i64) -> i64 {
  %c1 = arith.constant 1 : i64
  %c10 = arith.constant 10 : i64
  %c48 = arith.constant 48 : i64
  %nd:2 = scf.while (%t = %v, %k = %c1) : (i64, i64) -> (i64, i64) {
    %more = arith.cmpi uge, %t, %c10 : i64
    scf.condition(%more) %t, %k : i64, i64
  } do {
  ^bb0(%t1: i64, %k1: i64):
    %t2 = arith.divui %t1, %c10 : i64
    %k2 = arith.addi %k1, %c1 : i64
    scf.yield %t2, %k2 : i64, i64
  }
  %zero = arith.constant 0 : index
  %one = arith.constant 1 : index
  %ndi = arith.index_cast %nd#1 : i64 to index
  %last = arith.addi %w, %nd#1 : i64
  %top = arith.subi %last, %c1 : i64
  %r = scf.for %j = %zero to %ndi step %one iter_args(%t = %v) -> (i64) {
    %j64 = arith.index_cast %j : index to i64
    %d = arith.remui %t, %c10 : i64
    %ch = arith.addi %d, %c48 : i64
    %at = arith.subi %top, %j64 : i64
    %skip = func.call @je_putb(%out, %cap, %at, %ch) : (!llvm.ptr, i64, i64, i64) -> i64
    %t2 = arith.divui %t, %c10 : i64
    scf.yield %t2 : i64
  }
  return %last : i64
}
// v as four upper-case hex digits
func.func private @je_hex4(%out: !llvm.ptr, %cap: i64, %w: i64, %v: i64) -> i64 {
  %c4 = arith.constant 4 : i64
  %c10 = arith.constant 10 : i64
  %c12 = arith.constant 12 : i64
  %c15 = arith.constant 15 : i64
  %c48 = arith.constant 48 : i64
  %c55 = arith.constant 55 : i64
  %zero = arith.constant 0 : index
  %one = arith.constant 1 : index
  %four = arith.constant 4 : index
  %r = scf.for %j = %zero to %four step %one iter_args(%ww = %w) -> (i64) {
    %j64 = arith.index_cast %j : index to i64
    %j4 = arith.muli %j64, %c4 : i64
    %sh = arith.subi %c12, %j4 : i64
    %s = arith.shrui %v, %sh : i64
    %nib = arith.andi %s, %c15 : i64
    %low = arith.cmpi ult, %nib, %c10 : i64
    %base = arith.select %low, %c48, %c55 : i64
    %ch = arith.addi %nib, %base : i64
    %w2 = func.call @je_putb(%out, %cap, %ww, %ch) : (!llvm.ptr, i64, i64, i64) -> i64
    scf.yield %w2 : i64
  }
  return %r : i64
}
// "[json.exception.parse_error.101] parse error at line L, column C: "
func.func private @je_head(%L: !llvm.ptr, %out: !llvm.ptr, %cap: i64) -> i64 {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c2 = arith.constant 2 : i64
  %k6 = arith.constant 6 : i64
  %k7 = arith.constant 7 : i64
  %w1 = func.call @je_put(%out, %cap, %c0, %c0) : (!llvm.ptr, i64, i64, i64) -> i64
  %ln = func.call @je_rd(%L, %k7) : (!llvm.ptr, i64) -> i64
  %line = arith.addi %ln, %c1 : i64
  %w2 = func.call @je_dec(%out, %cap, %w1, %line) : (!llvm.ptr, i64, i64, i64) -> i64
  %w3 = func.call @je_put(%out, %cap, %w2, %c1) : (!llvm.ptr, i64, i64, i64) -> i64
  %col = func.call @je_rd(%L, %k6) : (!llvm.ptr, i64) -> i64
  %w4 = func.call @je_dec(%out, %cap, %w3, %col) : (!llvm.ptr, i64, i64, i64) -> i64
  %w5 = func.call @je_put(%out, %cap, %w4, %c2) : (!llvm.ptr, i64, i64, i64) -> i64
  return %w5 : i64
}
// exception_message(expected, context) after the head: the lexer's error and the token string, or the token read
func.func private @je_message(%L: !llvm.ptr, %out: !llvm.ptr, %cap: i64, %ctx: i64, %ex: i64, %last: i64) -> i64 {
  %c0 = arith.constant 0 : i64
  %c4 = arith.constant 4 : i64
  %c5 = arith.constant 5 : i64
  %c6 = arith.constant 6 : i64
  %c7 = arith.constant 7 : i64
  %c8 = arith.constant 8 : i64
  %c9 = arith.constant 9 : i64
  %c12 = arith.constant 12 : i64
  %c13 = arith.constant 13 : i64
  %c15 = arith.constant 15 : i64
  %c29 = arith.constant 29 : i64
  %c32 = arith.constant 32 : i64
  %c42 = arith.constant 42 : i64
  %c43 = arith.constant 43 : i64
  %c44 = arith.constant 44 : i64
  %c45 = arith.constant 45 : i64
  %c77 = arith.constant 77 : i64
  %c78 = arith.constant 78 : i64
  %c79 = arith.constant 79 : i64
  %k8 = arith.constant 8 : i64
  %k9 = arith.constant 9 : i64
  %k10 = arith.constant 10 : i64
  %k11 = arith.constant 11 : i64
  %w0 = func.call @je_head(%L, %out, %cap) : (!llvm.ptr, !llvm.ptr, i64) -> i64
  %w1 = func.call @je_put(%out, %cap, %w0, %c4) : (!llvm.ptr, i64, i64, i64) -> i64
  %w2 = func.call @je_put(%out, %cap, %w1, %ctx) : (!llvm.ptr, i64, i64, i64) -> i64
  %w3 = func.call @je_put(%out, %cap, %w2, %c5) : (!llvm.ptr, i64, i64, i64) -> i64
  %pe = arith.cmpi eq, %last, %c12 : i64
  cf.cond_br %pe, ^lex, ^unexpected
^unexpected:
  %u1 = func.call @je_put(%out, %cap, %w3, %c8) : (!llvm.ptr, i64, i64, i64) -> i64
  %tn = arith.addi %c15, %last : i64
  %u2 = func.call @je_put(%out, %cap, %u1, %tn) : (!llvm.ptr, i64, i64, i64) -> i64
  cf.br ^expected(%u2 : i64)
^lex:
  %e = func.call @je_rd(%L, %k10) : (!llvm.ptr, i64) -> i64
  %isc = arith.cmpi eq, %e, %c13 : i64
  cf.cond_br %isc, ^control, ^word
^word:
  %wd = arith.addi %c29, %e : i64
  %x1 = func.call @je_put(%out, %cap, %w3, %wd) : (!llvm.ptr, i64, i64, i64) -> i64
  cf.br ^read(%x1 : i64)
^control:
  // "invalid string: control character U+00XX (NAME) must be escaped to \u00XX" [" or \b" ...]
  %ch = func.call @je_rd(%L, %k11) : (!llvm.ptr, i64) -> i64
  %y1 = func.call @je_put(%out, %cap, %w3, %c42) : (!llvm.ptr, i64, i64, i64) -> i64
  %y2 = func.call @je_hex4(%out, %cap, %y1, %ch) : (!llvm.ptr, i64, i64, i64) -> i64
  %y3 = func.call @je_put(%out, %cap, %y2, %c43) : (!llvm.ptr, i64, i64, i64) -> i64
  %nm = arith.addi %c45, %ch : i64
  %y4 = func.call @je_put(%out, %cap, %y3, %nm) : (!llvm.ptr, i64, i64, i64) -> i64
  %y5 = func.call @je_put(%out, %cap, %y4, %c44) : (!llvm.ptr, i64, i64, i64) -> i64
  %y6 = func.call @je_hex4(%out, %cap, %y5, %ch) : (!llvm.ptr, i64, i64, i64) -> i64
  %lb = arith.constant 98 : i64
  %lt = arith.constant 116 : i64
  %ln = arith.constant 110 : i64
  %lf = arith.constant 102 : i64
  %lr = arith.constant 114 : i64
  %c10 = arith.constant 10 : i64
  %is8 = arith.cmpi eq, %ch, %c8 : i64
  %is9 = arith.cmpi eq, %ch, %c9 : i64
  %is10 = arith.cmpi eq, %ch, %c10 : i64
  %is12 = arith.cmpi eq, %ch, %c12 : i64
  %is13 = arith.cmpi eq, %ch, %c13 : i64
  %v13 = arith.select %is13, %lr, %c0 : i64
  %v12 = arith.select %is12, %lf, %v13 : i64
  %v10 = arith.select %is10, %ln, %v12 : i64
  %v9 = arith.select %is9, %lt, %v10 : i64
  %letter = arith.select %is8, %lb, %v9 : i64
  %has = arith.cmpi ne, %letter, %c0 : i64
  cf.cond_br %has, ^or, ^read(%y6 : i64)
^or:
  %z1 = func.call @je_put(%out, %cap, %y6, %c77) : (!llvm.ptr, i64, i64, i64) -> i64
  %z2 = func.call @je_putb(%out, %cap, %z1, %letter) : (!llvm.ptr, i64, i64, i64) -> i64
  cf.br ^read(%z2 : i64)
^read(%wr: i64):
  // "; last read: '" the token string, a control byte as <U+XXXX> "'"
  %r1 = func.call @je_put(%out, %cap, %wr, %c6) : (!llvm.ptr, i64, i64, i64) -> i64
  %ts = func.call @je_rd(%L, %k8) : (!llvm.ptr, i64) -> i64
  %te = func.call @je_rd(%L, %k9) : (!llvm.ptr, i64) -> i64
  %tsi = arith.index_cast %ts : i64 to index
  %tei = arith.index_cast %te : i64 to index
  %one = arith.constant 1 : index
  %r2 = scf.for %i = %tsi to %tei step %one iter_args(%ww = %r1) -> (i64) {
    %i64 = arith.index_cast %i : index to i64
    %b = func.call @je_byte(%L, %i64) : (!llvm.ptr, i64) -> i64
    %ctl = arith.cmpi ult, %b, %c32 : i64
    %w9 = scf.if %ctl -> (i64) {
      %p1 = func.call @je_put(%out, %cap, %ww, %c78) : (!llvm.ptr, i64, i64, i64) -> i64
      %p2 = func.call @je_hex4(%out, %cap, %p1, %b) : (!llvm.ptr, i64, i64, i64) -> i64
      %p3 = func.call @je_put(%out, %cap, %p2, %c79) : (!llvm.ptr, i64, i64, i64) -> i64
      scf.yield %p3 : i64
    } else {
      %p4 = func.call @je_putb(%out, %cap, %ww, %b) : (!llvm.ptr, i64, i64, i64) -> i64
      scf.yield %p4 : i64
    }
    scf.yield %w9 : i64
  }
  %r3 = func.call @je_put(%out, %cap, %r2, %c7) : (!llvm.ptr, i64, i64, i64) -> i64
  cf.br ^expected(%r3 : i64)
^expected(%we: i64):
  %hasx = arith.cmpi ne, %ex, %c0 : i64
  cf.cond_br %hasx, ^exp, ^fin(%we : i64)
^exp:
  %q1 = func.call @je_put(%out, %cap, %we, %c9) : (!llvm.ptr, i64, i64, i64) -> i64
  %xn = arith.addi %c15, %ex : i64
  %q2 = func.call @je_put(%out, %cap, %q1, %xn) : (!llvm.ptr, i64, i64, i64) -> i64
  cf.br ^fin(%q2 : i64)
^fin(%wf: i64):
  return %wf : i64
}

// ---- the parser: sax_parse_internal, then the strict end ----
func.func @nixev_json_error(%src: !llvm.ptr, %n: i64, %out: !llvm.ptr, %cap: i64) -> i64 {
  %c0 = arith.constant 0 : i64
  %c1 = arith.constant 1 : i64
  %c3 = arith.constant 3 : i64
  %c4 = arith.constant 4 : i64
  %c5 = arith.constant 5 : i64
  %c6 = arith.constant 6 : i64
  %c7 = arith.constant 7 : i64
  %c8 = arith.constant 8 : i64
  %c9 = arith.constant 9 : i64
  %c10 = arith.constant 10 : i64
  %c11 = arith.constant 11 : i64
  %c12 = arith.constant 12 : i64
  %c13 = arith.constant 13 : i64
  %c14 = arith.constant 14 : i64
  %one8 = arith.constant 1 : i8
  %zero8 = arith.constant 0 : i8
  // the contexts' pieces
  %cValue = arith.constant 10 : i64
  %cKey = arith.constant 11 : i64
  %cSep = arith.constant 12 : i64
  %cArray = arith.constant 13 : i64
  %cObject = arith.constant 14 : i64
  %L = llvm.alloca %c12 x i64 : (i64) -> !llvm.ptr
  %zi = arith.constant 0 : index
  %onei = arith.constant 1 : index
  %twelve = arith.constant 12 : index
  scf.for %k = %zi to %twelve step %onei {
    %k64 = arith.index_cast %k : index to i64
    func.call @je_wr(%L, %k64, %c0) : (!llvm.ptr, i64, i64) -> ()
  }
  llvm.store %src, %L : !llvm.ptr, !llvm.ptr
  func.call @je_wr(%L, %c1, %n) : (!llvm.ptr, i64, i64) -> ()
  // the open containers, one byte each: 1 an array, 0 an object
  %room = arith.addi %n, %c1 : i64
  %ri = arith.index_cast %room : i64 to index
  %stack = memref.alloc(%ri) : memref<?xi8>
  %t0 = func.call @je_scan(%L) : (!llvm.ptr) -> i64
  cf.br ^value(%t0, %c0 : i64, i64)
^value(%t: i64, %sp: i64):
  %isO = arith.cmpi eq, %t, %c7 : i64
  cf.cond_br %isO, ^obj(%sp : i64), ^v2
^v2:
  %isA = arith.cmpi eq, %t, %c6 : i64
  cf.cond_br %isA, ^arr(%sp : i64), ^v3
^v3:
  %isV = func.call @je_in(%t, %c1, %c5) : (i64, i64, i64) -> i1
  cf.cond_br %isV, ^after(%sp : i64), ^v4
^v4:
  %isPE = arith.cmpi eq, %t, %c12 : i64
  cf.cond_br %isPE, ^err(%cValue, %c0, %t : i64, i64, i64), ^v5
^v5:
  %isEnd = arith.cmpi eq, %t, %c13 : i64
  cf.cond_br %isEnd, ^eoi, ^err(%cValue, %c14, %t : i64, i64, i64)
^eoi:
  %k5 = arith.constant 5 : i64
  %tot = func.call @je_rd(%L, %k5) : (!llvm.ptr, i64) -> i64
  %empty = arith.cmpi eq, %tot, %c1 : i64
  cf.cond_br %empty, ^empty, ^err(%cValue, %c14, %c13 : i64, i64, i64)
^obj(%so: i64):
  %t2 = func.call @je_scan(%L) : (!llvm.ptr) -> i64
  %closed = arith.cmpi eq, %t2, %c9 : i64
  cf.cond_br %closed, ^after(%so : i64), ^objkey(%so, %t2 : i64, i64)
^objkey(%so2: i64, %tk: i64):
  %isS = arith.cmpi eq, %tk, %c4 : i64
  cf.cond_br %isS, ^objsep(%so2 : i64), ^err(%cKey, %c4, %tk : i64, i64, i64)
^objsep(%so3: i64):
  %t3 = func.call @je_scan(%L) : (!llvm.ptr) -> i64
  %isN = arith.cmpi eq, %t3, %c10 : i64
  cf.cond_br %isN, ^objopen(%so3 : i64), ^err(%cSep, %c10, %t3 : i64, i64, i64)
^objopen(%so4: i64):
  %soi = arith.index_cast %so4 : i64 to index
  memref.store %zero8, %stack[%soi] : memref<?xi8>
  %so5 = arith.addi %so4, %c1 : i64
  cf.br ^next(%so5 : i64)
^arr(%sa: i64):
  %ta = func.call @je_scan(%L) : (!llvm.ptr) -> i64
  %closedA = arith.cmpi eq, %ta, %c8 : i64
  cf.cond_br %closedA, ^after(%sa : i64), ^arropen(%sa, %ta : i64, i64)
^arropen(%sa2: i64, %ta2: i64):
  %sai = arith.index_cast %sa2 : i64 to index
  memref.store %one8, %stack[%sai] : memref<?xi8>
  %sa3 = arith.addi %sa2, %c1 : i64
  cf.br ^value(%ta2, %sa3 : i64, i64)
^next(%sn: i64):
  %tn = func.call @je_scan(%L) : (!llvm.ptr) -> i64
  cf.br ^value(%tn, %sn : i64, i64)
^after(%sp2: i64):
  %top0 = arith.cmpi eq, %sp2, %c0 : i64
  cf.cond_br %top0, ^strict, ^inside(%sp2 : i64)
^inside(%si: i64):
  %sj = arith.subi %si, %c1 : i64
  %sji = arith.index_cast %sj : i64 to index
  %kind = memref.load %stack[%sji] : memref<?xi8>
  %isArr = arith.cmpi eq, %kind, %one8 : i8
  %tc = func.call @je_scan(%L) : (!llvm.ptr) -> i64
  %comma = arith.cmpi eq, %tc, %c11 : i64
  cf.cond_br %isArr, ^inarr(%si, %sj, %tc, %comma : i64, i64, i64, i1), ^inobj(%si, %sj, %tc, %comma : i64, i64, i64, i1)
^inarr(%a1: i64, %a0: i64, %at: i64, %ac: i1):
  cf.cond_br %ac, ^next(%a1 : i64), ^inarr2(%a0, %at : i64, i64)
^inarr2(%a2: i64, %at2: i64):
  %endA = arith.cmpi eq, %at2, %c8 : i64
  cf.cond_br %endA, ^after(%a2 : i64), ^err(%cArray, %c8, %at2 : i64, i64, i64)
^inobj(%o1: i64, %o0: i64, %ot: i64, %oc: i1):
  cf.cond_br %oc, ^key(%o1 : i64), ^inobj2(%o0, %ot : i64, i64)
^key(%ok: i64):
  %tkey = func.call @je_scan(%L) : (!llvm.ptr) -> i64
  %isK = arith.cmpi eq, %tkey, %c4 : i64
  cf.cond_br %isK, ^keysep(%ok : i64), ^err(%cKey, %c4, %tkey : i64, i64, i64)
^keysep(%ok2: i64):
  %tsep = func.call @je_scan(%L) : (!llvm.ptr) -> i64
  %isSep = arith.cmpi eq, %tsep, %c10 : i64
  cf.cond_br %isSep, ^next(%ok2 : i64), ^err(%cSep, %c10, %tsep : i64, i64, i64)
^inobj2(%o2: i64, %ot2: i64):
  %endO = arith.cmpi eq, %ot2, %c9 : i64
  cf.cond_br %endO, ^after(%o2 : i64), ^err(%cObject, %c9, %ot2 : i64, i64, i64)
^strict:
  %tend = func.call @je_scan(%L) : (!llvm.ptr) -> i64
  %fine = arith.cmpi eq, %tend, %c13 : i64
  cf.cond_br %fine, ^none, ^err(%cValue, %c13, %tend : i64, i64, i64)
^none:
  return %c0 : i64
^empty:
  // "attempting to parse an empty input; check that your input string or stream contains the expected JSON"
  %h = func.call @je_head(%L, %out, %cap) : (!llvm.ptr, !llvm.ptr, i64) -> i64
  %h2 = func.call @je_put(%out, %cap, %h, %c3) : (!llvm.ptr, i64, i64, i64) -> i64
  return %h2 : i64
^err(%ctx: i64, %ex: i64, %last: i64):
  %w = func.call @je_message(%L, %out, %cap, %ctx, %ex, %last) : (!llvm.ptr, !llvm.ptr, i64, i64, i64, i64) -> i64
  return %w : i64
}

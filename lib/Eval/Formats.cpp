//===- Formats.cpp - JSON, XML and TOML conversions -----------------------===//

#include "Composite/CharSeries.h"
#include "Composite/Mutable.h"
#include "Nix/Eval.h"

#include "mlir/IR/BuiltinAttributes.h"

#include <math.h>
#include <unistd.h>
#include <limits.h>

using namespace mlir;
namespace nd = mlir::nix;

namespace nixev {

using A = Value **;

//===----------------------------------------------------------------------===//
// JSON output
//===----------------------------------------------------------------------===//

// The scan is lowered/nixeval/FlakeRefOps.mlir's nixev_ts_utf8_bad (the bad byte's index, or -1); the wording stays here.
extern "C" int64_t nixev_ts_utf8_bad(const char *p, int64_t n);
static void checkUTF8(std::string_view s) {
  int64_t at = nixev_ts_utf8_bad(s.data(), int64_t(s.size()));
  if (at < 0) return;
  size_t bad = size_t(at);
  const char hex[] = "0123456789ABCDEF";
  unsigned char byte = (unsigned char)s[bad];
  throw EvalError(composite::cat("JSON serialization error: [json.exception.type_error.316] invalid UTF-8 byte at index ", bad, ": 0x",
                                 hex[byte >> 4], hex[byte & 15]));
}

<<<<<<< HEAD
<<<<<<< HEAD
<<<<<<< HEAD
namespace {
struct CallDepth {
  unsigned &d;
  CallDepth(EvalState &st, PosPtr pos) : d(st.callDepth) {
    if (++d > st.settings.maxCallDepth) {
      --d;
      throw StackOverflowError("stack overflow; max-call-depth exceeded", pos);
    }
  }
  ~CallDepth() { --d; }
};
} // namespace

// The JSON string escaping (quotes, Nix's escapes, \u00xx) is lowered/nixeval/PrintOps.mlir: nixev_ts_escape drains into
// room the caller reserves and returns how many bytes it wrote.  putString is still a bridge for the __structuredAttrs
// key (StoreBuiltins.cpp); the value and set/list composition goes through nixev_ts_json_comp.
extern "C" size_t nixev_ts_escape(const char *p, size_t n, char *into, size_t cap);
||||||| 1b96b68
namespace {
struct CallDepth {
  unsigned &d;
  CallDepth(EvalState &st, PosPtr pos) : d(st.callDepth) { // Nix's addCallDepth: the depth compared before it counts
    if (d > st.settings.maxCallDepth) throw StackOverflowError("stack overflow; max-call-depth exceeded", pos);
    ++d;
  }
  ~CallDepth() { --d; }
};
} // namespace

// The byte emission of JSON (an integer's digits, a string's escaping) is hollowed into lowered/nixeval/PrintOps.mlir
// (trikeshed.fold / series / combine / combineAll / slice / drain), lowered by --trikeshed-lower-cursors and linked into
// NixEval.  Each entry drains into room reserved here and returns how many bytes it wrote; the count is adopted as
// appendAll adopts a copied run (the cells are plain chars, already written).
extern "C" {
size_t nixev_ts_int(int64_t x, char *into, size_t cap);
size_t nixev_ts_escape(const char *p, size_t n, char *into, size_t cap);
}

void JsonOut::putInt(int64_t x) {
  uint32_t off = bytes.size();
  bytes.reserve(size_t(off) + 21); // a sign and at most 19 digits
  bytes.n += uint32_t(nixev_ts_int(x, bytes.data() + off, 21));
}
=======
// A string's JSON escaping (quotes, Nix's escapes, \u00xx) for a key written apart from its value (derivationStrict's
// __structuredAttrs members) is lowered/nixeval/PrintOps.mlir's nixev_ts_escape: it drains into room reserved here and
// returns how many bytes it wrote; the count is adopted as appendAll adopts a copied run.
extern "C" size_t nixev_ts_escape(const char *p, size_t n, char *into, size_t cap);
>>>>>>> 645b55784b67da5285fee44d676c3459e163c7e8
||||||| 190836c
namespace {
struct CallDepth {
  unsigned &d;
  CallDepth(EvalState &st, PosPtr pos) : d(st.callDepth) {
    if (++d > st.settings.maxCallDepth) {
      --d;
      throw StackOverflowError("stack overflow; max-call-depth exceeded", pos);
    }
  }
  ~CallDepth() { --d; }
};
} // namespace

// The byte emission of JSON (an integer's digits, a string's escaping) is hollowed into lowered/nixeval/PrintOps.mlir
// (trikeshed.fold / series / combine / combineAll / slice / drain), lowered by --trikeshed-lower-cursors and linked into
// NixEval.  Each entry drains into room reserved here and returns how many bytes it wrote; the count is adopted as
// appendAll adopts a copied run (the cells are plain chars, already written).
extern "C" {
size_t nixev_ts_int(int64_t x, char *into, size_t cap);
size_t nixev_ts_escape(const char *p, size_t n, char *into, size_t cap);
}

void JsonOut::putInt(int64_t x) {
  uint32_t off = bytes.size();
  bytes.reserve(size_t(off) + 21); // a sign and at most 19 digits
  bytes.n += uint32_t(nixev_ts_int(x, bytes.data() + off, 21));
}
=======
// A string's JSON escaping (quotes, Nix's escapes, \u00xx) for a key written apart from its value (derivationStrict's
// __structuredAttrs members) is lowered/nixeval/PrintOps.mlir's nixev_ts_escape: it drains into room reserved here and
// returns how many bytes it wrote; the count is adopted as appendAll adopts a copied run.
extern "C" size_t nixev_ts_escape(const char *p, size_t n, char *into, size_t cap);
>>>>>>> 6c664de2a76f1f2073ff40f4ffcd84efbdd450ca
||||||| fc2924b
namespace {
struct CallDepth {
  unsigned &d;
  CallDepth(EvalState &st, PosPtr pos) : d(st.callDepth) {
    if (++d > st.settings.maxCallDepth) {
      --d;
      throw StackOverflowError("stack overflow; max-call-depth exceeded", pos);
    }
  }
  ~CallDepth() { --d; }
};
} // namespace

// The byte emission of JSON (an integer's digits, a string's escaping) is hollowed into lowered/nixeval/PrintOps.mlir
// (trikeshed.fold / series / combine / combineAll / slice / drain), lowered by --trikeshed-lower-cursors and linked into
// NixEval.  Each entry drains into room reserved here and returns how many bytes it wrote; the count is adopted as
// appendAll adopts a copied run (the cells are plain chars, already written).
extern "C" {
size_t nixev_ts_int(int64_t x, char *into, size_t cap);
size_t nixev_ts_escape(const char *p, size_t n, char *into, size_t cap);
}

void JsonOut::putInt(int64_t x) {
  uint32_t off = bytes.size();
  bytes.reserve(size_t(off) + 21); // a sign and at most 19 digits
  bytes.n += uint32_t(nixev_ts_int(x, bytes.data() + off, 21));
}
=======
// A string's JSON escaping (quotes, Nix's escapes, \u00xx) for a key written apart from its value (derivationStrict's
// __structuredAttrs members) is lowered/nixeval/PrintOps.mlir's nixev_ts_escape: it drains into room reserved here and
// returns how many bytes it wrote; the count is adopted as appendAll adopts a copied run.
extern "C" size_t nixev_ts_escape(const char *p, size_t n, char *into, size_t cap);
>>>>>>> d4c9b45f0e1006c58e54cd30b8d34ca9843dd136

void JsonOut::putString(std::string_view s) {
  uint32_t off = bytes.size();
  size_t room = 2 + 6 * s.size(); // two quotes and at most six bytes a byte (\\u00xx)
  bytes.reserve(size_t(off) + room);
  bytes.n += uint32_t(nixev_ts_escape(s.data(), s.size(), bytes.data() + off, room));
}

<<<<<<< HEAD
<<<<<<< HEAD
<<<<<<< HEAD
// A set's, a list's or a single value's JSON is lowered/nixeval/JsonCompOps.mlir: one combineAll of the rows, each row's
// pieces (separator, quoted key, ':', the value) chosen and emitted by MLIR from the row's record (JsonRow).
// nixev_json_row describes a row ONCE, on its first use (the combineAll's size pass): the forcing, the coercions
// (copyContext, checkUTF8, copyPathToStore, tryAttrsToString, the outPath short cut), CallDepth and the error traces stay
// here, in the old order.  The bytes a row needs that are not in the input (a copied path, a __toString result, a nested
// set's or list's rendering) are appended to the composition's arena; the record holds their offset.
extern "C" size_t nixev_ts_json_comp(void *ctx, int32_t kind, int64_t n, void *recs, const char *base, char *into,
                                     size_t cap);
extern "C" void nixev_json_row(void *p, int64_t j, void *rec);
struct JsonRow { int64_t kind = 0, payload = 0, off = 0, n = 0; const char *kp = ""; int64_t kn = 0; };
struct JsonComp { // the rows: a set's sorted attributes (rows), a list's elements (list), or one value (root)
  EvalState *st; const composite::Frozen<const Attr *> *rows; Value *list; Value *root; bool strict; NixStringContext *ctx;
  bool copyToStore; PosPtr pos;
  composite::MutableSeries<JsonRow, composite::Spill<JsonRow, 8>> recs; // kind 0 until described
  JsonOut arena;                                                         // the bytes of the rows that are not the input's
};
extern "C" const char *nixev_json_base(void *p) { return static_cast<JsonComp *>(p)->arena.bytes.data(); }

// the size pass (cap 0) describes the rows; the drain writes them into the room reserved in `out`
static void jsonCompose(JsonOut &out, JsonComp &c, int32_t kind, size_t n) {
  c.recs.resize(n);
  size_t need = nixev_ts_json_comp(&c, kind, int64_t(n), c.recs.base(), c.arena.bytes.data(), nullptr, 0);
  uint32_t off = out.bytes.size();
  out.bytes.reserve(size_t(off) + need);
  out.bytes.n += uint32_t(nixev_ts_json_comp(&c, kind, int64_t(n), c.recs.base(), c.arena.bytes.data(), out.bytes.data() + off, need));
}

static void arenaBytes(JsonComp &c, JsonRow &r, std::string_view s, int64_t kind) {
  r.kind = kind; r.off = c.arena.bytes.size(); r.n = int64_t(s.size());
  c.arena.put(s);
}

// a nested composition renders into the arena of the composition it is a row of (its drain is that arena's tail)
static void composed(JsonComp &c, JsonRow &r, JsonComp &sub, int32_t kind, size_t n) {
  r.kind = 6; r.off = c.arena.bytes.size();
  jsonCompose(c.arena, sub, kind, n);
  r.n = int64_t(c.arena.bytes.size()) - r.off;
}

static void jsonDescribe(EvalState &st, JsonComp &c, Value &v, PosPtr pos, JsonRow &r) {
  if (c.strict) st.forceValue(v, pos);
  switch (v.type) {
  case VType::Int: r.kind = 1; r.payload = v.integer; break;
  case VType::Bool: r.kind = 2; r.payload = v.boolean; break;
  case VType::String: st.copyContext(v, *c.ctx); checkUTF8(v.sv()); arenaBytes(c, r, v.sv(), 5); break;
  case VType::Path:
    if (c.copyToStore) arenaBytes(c, r, st.copyPathToStore(*c.ctx, v.pathView()), 5);
    else arenaBytes(c, r, v.pathView(), 5);
    break;
  case VType::Null: case VType::Thunk: case VType::App: case VType::AttrApp: case VType::Failed: case VType::Blackhole: r.kind = 3; break;
  case VType::Float: { union { double d; int64_t i; } u; u.d = v.fpoint; r.kind = 4; r.payload = u.i; break; }
  case VType::Attrs: {
    if (auto s2 = st.tryAttrsToString(v, *c.ctx, false, false)) { arenaBytes(c, r, *s2, 5); break; }
    if (const Attr *o = v.attrs->get(st.s.outPath)) { CallDepth guard(st, st.positionOf(*o)); jsonDescribe(st, c, *o->value, st.positionOf(*o), r); break; }
    auto rows = v.attrs->lexicographicOrder(st.symbols);
    JsonComp sub{&st, &rows, nullptr, nullptr, c.strict, c.ctx, c.copyToStore, pos, {}, {}};
    composed(c, r, sub, 0, rows.size());
    break;
  }
  case VType::List: {
    JsonComp sub{&st, nullptr, &v, nullptr, c.strict, c.ctx, c.copyToStore, pos, {}, {}};
    composed(c, r, sub, 1, v.listSize());
    break;
  }
  default: throw EvalError(composite::cat("cannot convert ", st.showType(v), " to JSON"), pos);
  }
}

// row j's record under its trace: a set's attribute or a list's element (the CallDepth guard inside the try, as
// printValueAsJSON(child) had it).  The root (kind 2) has neither: printValueAsJSON's guard covers it.
extern "C" void nixev_json_row(void *p, int64_t j, void *rec) {
  JsonComp &c = *static_cast<JsonComp *>(p);
  JsonRow &r = *static_cast<JsonRow *>(rec);
  if (c.root) return jsonDescribe(*c.st, c, *c.root, c.pos, r);
  const Attr *a = c.rows ? (*c.rows)[uint32_t(j)] : nullptr;
  PosPtr at = a ? c.st->positionOf(*a) : c.pos;
  if (a) { std::string_view nm = c.st->symbols[a->name]; r.kp = nm.data(); r.kn = int64_t(nm.size()); }
  try { CallDepth guard(*c.st, at); jsonDescribe(*c.st, c, a ? *a->value : *c.list->list.elems[j], at, r); }
  catch (EvalError &e) {
    if (a) e.addTrace(at, composite::cat("while evaluating attribute '", c.st->symbols[a->name], "'"));
    else e.addTrace(c.pos, composite::cat("while evaluating list element at index ", size_t(j)));
    throw;
  }
}

void EvalState::printValueAsJSON(JsonOut &out, Value &v, bool strict, NixStringContext &ctx, bool copyToStore, PosPtr pos) {
  CallDepth guard(*this, pos);
  JsonComp c{this, nullptr, nullptr, &v, strict, &ctx, copyToStore, pos, {}, {}};
  jsonCompose(out, c, 2, 1);
||||||| 1b96b68
||||||| 190836c
=======
// A value's JSON is lowered/nixeval/JsonWrite.mlir, whole: the walk (the depth guard, when a cell is forced, a set's
// members in the byte order of their names, the stitching, the escapes, the digits), filled a piece at a time into a
// lane (trikeshed's MutableSeries) and drained ONCE into `out`, in room of the text's exact size (nixev_jw_room).  Here:
// what the walk asks of the evaluator, and the errors.  No callback throws through the walk's frames: one that fails
// keeps its error in `err` and says so, the walk winds up (each open set and list adds its trace, innermost first, as
// their catch blocks did; the lane's pages go back), and the error is thrown again here.
namespace {
struct JsonWalk {
  EvalState *st;
  NixStringContext *ctx;
  JsonOut *out;
  std::exception_ptr err;
  composite::Text kept; // the latest text made for the walk (a copied path's name, a __toString's result), until it is written
};
template <class F> int64_t jsonKeep(JsonWalk *c, F f) {
  try {
    f();
    return 0;
  } catch (...) {
    c->err = std::current_exception();
    return 1;
  }
}
} // namespace
extern "C" {
int64_t nixev_ts_json(JsonWalk *c, Value *v, PosPtr pos, unsigned *depth, uint64_t limit, uint64_t flags);
int64_t nixev_jw_force(JsonWalk *c, Value *v, PosPtr pos) { return jsonKeep(c, [&] { c->st->forceValue(*v, pos); }); }
int64_t nixev_jw_string(JsonWalk *c, Value *v) { return jsonKeep(c, [&] { c->st->copyContext(*v, *c->ctx), checkUTF8(v->sv()); }); }
int64_t nixev_jw_path(JsonWalk *c, Value *v, uint64_t *w) {
  return jsonKeep(c, [&] { c->kept = c->st->copyPathToStore(*c->ctx, v->pathView()), w[0] = uint64_t(c->kept.data()), w[1] = c->kept.size(); });
}
/// A set: 1 its __toString's text (w: the bytes, their count), 2 its outPath (w: the value, its position), 0 its members.
int64_t nixev_jw_attrs(JsonWalk *c, Value *v, uint64_t *w) {
  int64_t kind = 0;
  return jsonKeep(c, [&] {
    if (auto s = c->st->tryAttrsToString(*v, *c->ctx, false, false)) c->kept = composite::mv(*s), w[0] = uint64_t(c->kept.data()), w[1] = c->kept.size(), kind = 1;
    else if (const Attr *o = v->attrs->get(c->st->s.outPath)) w[0] = uint64_t(o->value), w[1] = uint64_t(c->st->positionOf(*o)), kind = 2;
  }) ? -1 : kind;
}
void nixev_jw_syms(JsonWalk *c, uint64_t *w) { w[0] = uint64_t(c->st->symbols.prefix.data()), w[1] = uint64_t(c->st->symbols.names.data()); }
PosPtr nixev_jw_row(JsonWalk *c, const Attr *a, uint64_t *w) {
  llvm::StringRef name = c->st->symbols[a->name];
  w[0] = uint64_t(name.data()), w[1] = name.size();
  return c->st->positionOf(*a);
}
/// The error of a value that has no JSON, or (no value) of a walk past the depth's limit.
int64_t nixev_jw_fail(JsonWalk *c, Value *v, PosPtr pos) {
  return jsonKeep(c, [&] {
    if (!v) throw StackOverflowError("stack overflow; max-call-depth exceeded", pos);
    throw EvalError(composite::cat("cannot convert ", EvalState::showType(*v), " to JSON"), pos);
  });
}
void nixev_jw_trace(JsonWalk *c, const Attr *a, uint64_t i, PosPtr pos) {
  try {
    std::rethrow_exception(c->err);
  } catch (EvalError &e) {
    e.addTrace(pos, a ? composite::cat("while evaluating attribute '", c->st->symbols[a->name], "'") : composite::cat("while evaluating list element at index ", size_t(i)));
  } catch (...) {
  }
}
char *nixev_jw_room(JsonWalk *c, uint64_t n) {
  uint32_t at = c->out->bytes.size();
  c->out->bytes.reserve(size_t(at) + n);
  c->out->bytes.n += uint32_t(n);
  return c->out->bytes.data() + at;
}
}

>>>>>>> 6c664de2a76f1f2073ff40f4ffcd84efbdd450ca
||||||| fc2924b
=======
// A value's JSON is lowered/nixeval/JsonWrite.mlir, whole: the walk (the depth guard, when a cell is forced, a set's
// members in the byte order of their names, the stitching, the escapes, the digits), filled a piece at a time into a
// lane (trikeshed's MutableSeries) and drained ONCE into `out`, in room of the text's exact size (nixev_jw_room).  Here:
// what the walk asks of the evaluator, and the errors.  No callback throws through the walk's frames: one that fails
// keeps its error in `err` and says so, the walk winds up (each open set and list adds its trace, innermost first, as
// their catch blocks did; the lane's pages go back), and the error is thrown again here.
namespace {
struct JsonWalk {
  EvalState *st;
  NixStringContext *ctx;
  JsonOut *out;
  std::exception_ptr err;
  composite::Text kept; // the latest text made for the walk (a copied path's name, a __toString's result), until it is written
};
template <class F> int64_t jsonKeep(JsonWalk *c, F f) {
  try {
    f();
    return 0;
  } catch (...) {
    c->err = std::current_exception();
    return 1;
  }
}
} // namespace
extern "C" {
int64_t nixev_ts_json(JsonWalk *c, Value *v, PosPtr pos, unsigned *depth, uint64_t limit, uint64_t flags);
int64_t nixev_jw_force(JsonWalk *c, Value *v, PosPtr pos) { return jsonKeep(c, [&] { c->st->forceValue(*v, pos); }); }
int64_t nixev_jw_string(JsonWalk *c, Value *v) { return jsonKeep(c, [&] { c->st->copyContext(*v, *c->ctx), checkUTF8(v->sv()); }); }
int64_t nixev_jw_path(JsonWalk *c, Value *v, uint64_t *w) {
  return jsonKeep(c, [&] { c->kept = c->st->copyPathToStore(*c->ctx, v->pathView()), w[0] = uint64_t(c->kept.data()), w[1] = c->kept.size(); });
}
/// A set: 1 its __toString's text (w: the bytes, their count), 2 its outPath (w: the value, its position), 0 its members.
int64_t nixev_jw_attrs(JsonWalk *c, Value *v, uint64_t *w) {
  int64_t kind = 0;
  return jsonKeep(c, [&] {
    if (auto s = c->st->tryAttrsToString(*v, *c->ctx, false, false)) c->kept = composite::mv(*s), w[0] = uint64_t(c->kept.data()), w[1] = c->kept.size(), kind = 1;
    else if (const Attr *o = v->attrs->get(c->st->s.outPath)) w[0] = uint64_t(o->value), w[1] = uint64_t(c->st->positionOf(*o)), kind = 2;
  }) ? -1 : kind;
}
void nixev_jw_syms(JsonWalk *c, uint64_t *w) { w[0] = uint64_t(c->st->symbols.prefix.data()), w[1] = uint64_t(c->st->symbols.names.data()); }
PosPtr nixev_jw_row(JsonWalk *c, const Attr *a, uint64_t *w) {
  llvm::StringRef name = c->st->symbols[a->name];
  w[0] = uint64_t(name.data()), w[1] = name.size();
  return c->st->positionOf(*a);
}
/// The error of a value that has no JSON, or (no value) of a walk past the depth's limit.
int64_t nixev_jw_fail(JsonWalk *c, Value *v, PosPtr pos) {
  return jsonKeep(c, [&] {
    if (!v) throw StackOverflowError("stack overflow; max-call-depth exceeded", pos);
    throw EvalError(composite::cat("cannot convert ", EvalState::showType(*v), " to JSON"), pos);
  });
}
void nixev_jw_trace(JsonWalk *c, const Attr *a, uint64_t i, PosPtr pos) {
  try {
    std::rethrow_exception(c->err);
  } catch (EvalError &e) {
    e.addTrace(pos, a ? composite::cat("while evaluating attribute '", c->st->symbols[a->name], "'") : composite::cat("while evaluating list element at index ", size_t(i)));
  } catch (...) {
  }
}
char *nixev_jw_room(JsonWalk *c, uint64_t n) {
  uint32_t at = c->out->bytes.size();
  c->out->bytes.reserve(size_t(at) + n);
  c->out->bytes.n += uint32_t(n);
  return c->out->bytes.data() + at;
}
}

>>>>>>> d4c9b45f0e1006c58e54cd30b8d34ca9843dd136
void EvalState::printValueAsJSON(JsonOut &out, Value &v, bool strict, NixStringContext &ctx, bool copyToStore,
                                 PosPtr pos) {
<<<<<<< HEAD
<<<<<<< HEAD
  CallDepth guard(*this, pos);
  if (strict) forceValue(v, pos);
  switch (v.type) {
  case VType::Int: out.putInt(v.integer); break;
  case VType::Bool: out.put(v.boolean ? "true" : "false"); break;
  case VType::String:
    copyContext(v, ctx);
    checkUTF8(v.sv());
    out.putString(v.sv());
    break;
  case VType::Path:
    if (copyToStore) out.putString(copyPathToStore(ctx, v.pathView()));
    else out.putString(v.pathView());
    break;
  case VType::Null: out.put("null"); break;
  case VType::Attrs: {
    if (auto s2 = tryAttrsToString(v, ctx, false, false)) {
      out.putString(*s2);
      break;
    }
    if (const Attr *o = v.attrs->get(s.outPath)) {
      printValueAsJSON(out, *o->value, strict, ctx, copyToStore, positionOf(*o));
      break;
    }
    out.put('{');
    bool first = true;
    for (const Attr *a : v.attrs->lexicographicOrder(symbols)) {
      if (!first) out.put(',');
      first = false;
      out.putString(symbols[a->name]);
      out.put(':');
      try {
        printValueAsJSON(out, *a->value, strict, ctx, copyToStore, positionOf(*a));
      } catch (EvalError &e) {
        e.addTrace(positionOf(*a), composite::cat("while evaluating attribute '", symbols[a->name], "'"));
        throw;
      }
    }
    out.put('}');
    break;
  }
  case VType::List:
    out.put('[');
    for (size_t i = 0; i < v.listSize(); i++) {
      if (i) out.put(',');
      try {
        printValueAsJSON(out, *v.list.elems[i], strict, ctx, copyToStore, pos);
      } catch (EvalError &e) {
        e.addTrace(pos, composite::cat("while evaluating list element at index ", i));
        throw;
      }
    }
    out.put(']');
    break;
  case VType::Float: out.put(nixstore::jsonFloat(v.fpoint)); break;
  case VType::Thunk: case VType::App: case VType::AttrApp: case VType::Failed: case VType::Blackhole:
    out.put("null");
    break;
  default:
    throw EvalError(composite::cat("cannot convert ", showType(v), " to JSON"), determinePos(v, pos));
  }
=======
// A value's JSON is lowered/nixeval/JsonWrite.mlir, whole: the walk (the depth guard, when a cell is forced, a set's
// members in the byte order of their names, the stitching, the escapes, the digits), filled a piece at a time into a
// lane (trikeshed's MutableSeries) and drained ONCE into `out`, in room of the text's exact size (nixev_jw_room).  Here:
// what the walk asks of the evaluator, and the errors.  No callback throws through the walk's frames: one that fails
// keeps its error in `err` and says so, the walk winds up (each open set and list adds its trace, innermost first, as
// their catch blocks did; the lane's pages go back), and the error is thrown again here.
namespace {
struct JsonWalk {
  EvalState *st;
  NixStringContext *ctx;
  JsonOut *out;
  std::exception_ptr err;
  composite::Text kept; // the latest text made for the walk (a copied path's name, a __toString's result), until it is written
};
template <class F> int64_t jsonKeep(JsonWalk *c, F f) {
  try {
    f();
    return 0;
  } catch (...) {
    c->err = std::current_exception();
    return 1;
  }
}
} // namespace
extern "C" {
int64_t nixev_ts_json(JsonWalk *c, Value *v, PosPtr pos, unsigned *depth, uint64_t limit, uint64_t flags);
int64_t nixev_jw_force(JsonWalk *c, Value *v, PosPtr pos) { return jsonKeep(c, [&] { c->st->forceValue(*v, pos); }); }
int64_t nixev_jw_string(JsonWalk *c, Value *v) { return jsonKeep(c, [&] { c->st->copyContext(*v, *c->ctx), checkUTF8(v->sv()); }); }
int64_t nixev_jw_path(JsonWalk *c, Value *v, uint64_t *w) {
  return jsonKeep(c, [&] { c->kept = c->st->copyPathToStore(*c->ctx, v->pathView()), w[0] = uint64_t(c->kept.data()), w[1] = c->kept.size(); });
}
/// A set: 1 its __toString's text (w: the bytes, their count), 2 its outPath (w: the value, its position), 0 its members.
int64_t nixev_jw_attrs(JsonWalk *c, Value *v, uint64_t *w) {
  int64_t kind = 0;
  return jsonKeep(c, [&] {
    if (auto s = c->st->tryAttrsToString(*v, *c->ctx, false, false)) c->kept = composite::mv(*s), w[0] = uint64_t(c->kept.data()), w[1] = c->kept.size(), kind = 1;
    else if (const Attr *o = v->attrs->get(c->st->s.outPath)) w[0] = uint64_t(o->value), w[1] = uint64_t(c->st->positionOf(*o)), kind = 2;
  }) ? -1 : kind;
}
void nixev_jw_syms(JsonWalk *c, uint64_t *w) { w[0] = uint64_t(c->st->symbols.prefix.data()), w[1] = uint64_t(c->st->symbols.names.data()); }
PosPtr nixev_jw_row(JsonWalk *c, const Attr *a, uint64_t *w) {
  llvm::StringRef name = c->st->symbols[a->name];
  w[0] = uint64_t(name.data()), w[1] = name.size();
  return c->st->positionOf(*a);
}
/// The error of a value that has no JSON, or (no value) of a walk past the depth's limit.
int64_t nixev_jw_fail(JsonWalk *c, Value *v, PosPtr pos) {
  return jsonKeep(c, [&] {
    if (!v) throw StackOverflowError("stack overflow; max-call-depth exceeded", pos);
    throw EvalError(composite::cat("cannot convert ", EvalState::showType(*v), " to JSON"), pos);
  });
}
void nixev_jw_trace(JsonWalk *c, const Attr *a, uint64_t i, PosPtr pos) {
  try {
    std::rethrow_exception(c->err);
  } catch (EvalError &e) {
    e.addTrace(pos, a ? composite::cat("while evaluating attribute '", c->st->symbols[a->name], "'") : composite::cat("while evaluating list element at index ", size_t(i)));
  } catch (...) {
  }
}
char *nixev_jw_room(JsonWalk *c, uint64_t n) {
  uint32_t at = c->out->bytes.size();
  c->out->bytes.reserve(size_t(at) + n);
  c->out->bytes.n += uint32_t(n);
  return c->out->bytes.data() + at;
}
}

void EvalState::printValueAsJSON(JsonOut &out, Value &v, bool strict, NixStringContext &ctx, bool copyToStore,
                                 PosPtr pos) {
  JsonWalk c{this, &ctx, &out, {}, {}};
  if (nixev_ts_json(&c, &v, pos, &callDepth, settings.maxCallDepth, strict | statsEnabled << 1 | copyToStore << 2)) std::rethrow_exception(c.err);
>>>>>>> 645b55784b67da5285fee44d676c3459e163c7e8
||||||| 190836c
  CallDepth guard(*this, pos);
  if (strict) forceValue(v, pos);
  switch (v.type) {
  case VType::Int: out.putInt(v.integer); break;
  case VType::Bool: out.put(v.boolean ? "true" : "false"); break;
  case VType::String:
    copyContext(v, ctx);
    checkUTF8(v.sv());
    out.putString(v.sv());
    break;
  case VType::Path:
    if (copyToStore) out.putString(copyPathToStore(ctx, v.pathView()));
    else out.putString(v.pathView());
    break;
  case VType::Null: out.put("null"); break;
  case VType::Attrs: {
    if (auto s2 = tryAttrsToString(v, ctx, false, false)) {
      out.putString(*s2);
      break;
    }
    if (const Attr *o = v.attrs->get(s.outPath)) {
      printValueAsJSON(out, *o->value, strict, ctx, copyToStore, positionOf(*o));
      break;
    }
    out.put('{');
    bool first = true;
    for (const Attr *a : v.attrs->lexicographicOrder(symbols)) {
      if (!first) out.put(',');
      first = false;
      out.putString(symbols[a->name]);
      out.put(':');
      try {
        printValueAsJSON(out, *a->value, strict, ctx, copyToStore, positionOf(*a));
      } catch (EvalError &e) {
        e.addTrace(positionOf(*a), composite::cat("while evaluating attribute '", symbols[a->name], "'"));
        throw;
      }
    }
    out.put('}');
    break;
  }
  case VType::List:
    out.put('[');
    for (size_t i = 0; i < v.listSize(); i++) {
      if (i) out.put(',');
      try {
        printValueAsJSON(out, *v.list.elems[i], strict, ctx, copyToStore, pos);
      } catch (EvalError &e) {
        e.addTrace(pos, composite::cat("while evaluating list element at index ", i));
        throw;
      }
    }
    out.put(']');
    break;
  case VType::Float: out.put(nixstore::jsonFloat(v.fpoint)); break;
  case VType::Thunk: case VType::App: case VType::AttrApp: case VType::Failed: case VType::Blackhole:
    out.put("null");
    break;
  default:
    throw EvalError(composite::cat("cannot convert ", showType(v), " to JSON"), pos);
  }
=======
  JsonWalk c{this, &ctx, &out, {}, {}};
  if (nixev_ts_json(&c, &v, pos, &callDepth, settings.maxCallDepth, strict | statsEnabled << 1 | copyToStore << 2)) std::rethrow_exception(c.err);
>>>>>>> 6c664de2a76f1f2073ff40f4ffcd84efbdd450ca
||||||| fc2924b
  CallDepth guard(*this, pos);
  if (strict) forceValue(v, pos);
  switch (v.type) {
  case VType::Int: out.putInt(v.integer); break;
  case VType::Bool: out.put(v.boolean ? "true" : "false"); break;
  case VType::String:
    copyContext(v, ctx);
    checkUTF8(v.sv());
    out.putString(v.sv());
    break;
  case VType::Path:
    if (copyToStore) out.putString(copyPathToStore(ctx, v.pathView()));
    else out.putString(v.pathView());
    break;
  case VType::Null: out.put("null"); break;
  case VType::Attrs: {
    if (auto s2 = tryAttrsToString(v, ctx, false, false)) {
      out.putString(*s2);
      break;
    }
    if (const Attr *o = v.attrs->get(s.outPath)) {
      printValueAsJSON(out, *o->value, strict, ctx, copyToStore, positionOf(*o));
      break;
    }
    out.put('{');
    bool first = true;
    for (const Attr *a : v.attrs->lexicographicOrder(symbols)) {
      if (!first) out.put(',');
      first = false;
      out.putString(symbols[a->name]);
      out.put(':');
      try {
        printValueAsJSON(out, *a->value, strict, ctx, copyToStore, positionOf(*a));
      } catch (EvalError &e) {
        e.addTrace(positionOf(*a), composite::cat("while evaluating attribute '", symbols[a->name], "'"));
        throw;
      }
    }
    out.put('}');
    break;
  }
  case VType::List:
    out.put('[');
    for (size_t i = 0; i < v.listSize(); i++) {
      if (i) out.put(',');
      try {
        printValueAsJSON(out, *v.list.elems[i], strict, ctx, copyToStore, pos);
      } catch (EvalError &e) {
        e.addTrace(pos, composite::cat("while evaluating list element at index ", i));
        throw;
      }
    }
    out.put(']');
    break;
  case VType::Float: out.put(nixstore::jsonFloat(v.fpoint)); break;
  case VType::Thunk: case VType::App: case VType::AttrApp: case VType::Failed: case VType::Blackhole:
    out.put("null");
    break;
  default:
    throw EvalError(composite::cat("cannot convert ", showType(v), " to JSON"), pos);
  }
=======
  JsonWalk c{this, &ctx, &out, {}, {}};
  if (nixev_ts_json(&c, &v, pos, &callDepth, settings.maxCallDepth, strict | statsEnabled << 1 | copyToStore << 2)) std::rethrow_exception(c.err);
>>>>>>> d4c9b45f0e1006c58e54cd30b8d34ca9843dd136
}

//===----------------------------------------------------------------------===//
// JSON input
//===----------------------------------------------------------------------===//

// builtins.fromJSON's reader is hollowed into lowered/nixeval/JsonRead.mlir (the confix dialect's confix.checked: the scan
// into the rows of an index, a lane of that module's own, checked as the reader before checked; then the rows drained, the
// strings decoded, the numbers read and a Value made for each row, an object's members in key order by trikeshed.sorted).
// Here: the arena (allocValue, mkString, the BindingsBuilder); the words.  The record is confix.checked's: src, n, at, end.
extern "C" {
int32_t nixev_json_read(uint64_t *rec, EvalState *st, Value *root);
uint64_t nixev_json_decode(const char *s, uint64_t from, uint64_t to, char *into, int64_t shown);
uint64_t nixev_json_error(const char *src, uint64_t n, char *into, uint64_t cap); // JsonError.mlir: nlohmann's words
Value *nixev_json_value(EvalState *st) { return st->allocValue(); }
void nixev_json_string(EvalState *st, Value *v, const char *p, uint64_t n) { st->mkString(*v, std::string_view(p, n)); }
void nixev_json_attrs(EvalState *st, Value *v, const composite::Chars *keys, Value **vals, uint64_t n) {
  EvalState::BindingsBuilder bb(*st);
  for (uint64_t k = 0; k < n; k++) bb.insert(llvm::StringRef(keys[k].data(), keys[k].size()), vals[k]);
  st->mkAttrs(*v, bb.finish());
}
}

<<<<<<< HEAD
void parseJSON(EvalState &state, std::string_view json, Value &v) {
  if (json.size() >= 0xFFFFFFFFull) throw EvalError("a JSON text of 4 GiB or more is not supported");
  uint64_t r[4] = {uint64_t(json.data()), json.size()};
  int32_t fault = nixev_json_read(r, &state, &v);
||||||| fc2924b
void parseJSON(EvalState &state, std::string_view json, Value &v) {
  if (json.size() >= 0xFFFFFFFFull) throw EvalError("a JSON text of 4 GiB or more is not supported");
  JsonRec r;
  r.w[0] = uint64_t(json.data()), r.w[1] = json.size();
  r.size(json.size() / 8 + 16, 16);
  int32_t fault = nixev_json_read(&r, &state, &v);
=======
// fromJSON's reader: its one caller is the builtin below.
static void parseJSON(EvalState &state, std::string_view text, Value &v) {
  if (text.size() >= 0xFFFFFFFFull) throw EvalError("a JSON text of 4 GiB or more is not supported");
  std::string_view json = text.starts_with("\xEF\xBB\xBF") ? text.substr(3) : text; // nlohmann's lexer skips a UTF-8 BOM
  JsonRec r;
  r.w[0] = uint64_t(json.data()), r.w[1] = json.size();
  r.size(json.size() / 8 + 16, 16);
  int32_t fault = nixev_json_read(&r, &state, &v);
>>>>>>> c13b7d4c4475f3d8b498b9b4d4293a5e3ab11d6a
  if (!fault) return;
<<<<<<< HEAD
  // The words of the reader that took JSON before the index did; the column is where the reading had got to, plus one.
  uint32_t at = uint32_t(r[2]), end = uint32_t(r[3]);
||||||| fc2924b
  // The words of the reader that took JSON before the index did; the column is where the reading had got to, plus one.
  uint32_t at = uint32_t(r.w[14]), end = uint32_t(r.w[15]);
=======
  uint32_t at = uint32_t(r.w[14]), end = uint32_t(r.w[15]);
>>>>>>> c13b7d4c4475f3d8b498b9b4d4293a5e3ab11d6a
  if (fault == 14) throw EvalError(composite::cat("unsigned json number ", json.substr(at, end - at), " outside of Nix integer range"));
  if (fault == 15) // the string's escapes read, NULs and all, for Nix's forceNoNullByte message
    throw EvalError(nixfe::nullByteMessage(composite::written(end - at, [&](char *p, size_t) { return nixev_json_decode(json.data(), at, end - 1, p, 0); })));
  // nlohmann's words, which its parse_error builds from state the reader does not keep: the text read again (JsonError.mlir),
  // once for the words' size and once to write them (they hold the token read last, which can be most of the text)
  throw EvalError(fault == 16 ? composite::cat("[json.exception.out_of_range.406] number overflow parsing '", json.substr(at, end - at), "'")
                              : composite::drainText([&](char *p, int64_t n) { return nixev_json_error(text.data(), text.size(), p, uint64_t(n)); }))
      .addTrace(nullptr, "while decoding a JSON string"); // Nix's fromJSON traces its parser's errors alone (JSONParseError)
}

//===----------------------------------------------------------------------===//
// XML output
//===----------------------------------------------------------------------===//

// builtins.toXML is a fill-drain: lowered/nixeval/XmlWalk.mlir walks the value (forcing order, the element nesting, the
// attributes' and formals' sorted order, a derivation's drvPath/outPath and «repeated») and fills rows of 20 i64, one a
// tag line; lowered/nixeval/XmlOps.mlir drains them into the text once.  Here: the evaluator, as the walk's callbacks.
namespace {
struct XmlWalk {
  EvalState &st;
  NixStringContext &ctx;
  composite::TextSet seen;                                       // the derivations met, by drvPath
  composite::MutableSeries<int64_t> rows;                        // the fill
  composite::MutableSeries<composite::MutableSeries<int64_t>> cells; // each set's sorted order, through its children's walk
  composite::MutableSeries<int64_t> names;                       // the latest lambda's formals' windows (ptr, len)
  composite::Bump bytes;                                         // the floats' text
};
} // namespace
extern "C" {
void nixev_ts_xml_walk(XmlWalk *x, Value *v, int32_t strict, int32_t location, int64_t room);
int64_t nixev_ts_xml_text(const int64_t *rows, int64_t n, char *into, int64_t cap);
int64_t *nixev_xw_row(XmlWalk *x) { x->rows.resize(x->rows.size() + 20); return x->rows.end() - 20; }
int64_t *nixev_xw_cells(XmlWalk *x, int64_t n) { return x->cells[x->cells.append(composite::MutableSeries<int64_t>(size_t(n)))].data(); }
void nixev_xw_force(XmlWalk *x, Value *v, PosPtr pos) { x->st.forceValue(*v, pos); }
[[noreturn]] void nixev_xw_deep(XmlWalk *x, PosPtr pos) { throw StackOverflowError("stack overflow; max-call-depth exceeded", pos); }
void nixev_xw_ctx(XmlWalk *x, Value *v) { x->st.copyContext(*v, x->ctx); }
int32_t nixev_xw_isdrv(XmlWalk *x, Value *v) { return x->st.isDerivation(*v); }
Value *nixev_xw_drvattr(XmlWalk *x, Value *v, int64_t out, int32_t strict) {
  const Attr *a = v->attrs->get(out ? x->st.s.outPath : x->st.s.drvPath);
  if (a && strict) x->st.forceValue(*a->value, x->st.positionOf(*a));
  return a ? a->value : nullptr;
}
int32_t nixev_xw_seen(XmlWalk *x, const char *p, int64_t n) { return x->seen.insert(p, uint32_t(n)); }
const char *nixev_xw_sym(XmlWalk *x, uint32_t s, int64_t *n) { llvm::StringRef r = x->st.symbols[s]; *n = int64_t(r.size()); return r.data(); }
PosPtr nixev_xw_apos(XmlWalk *x, const Attr *a) { return x->st.positionOf(*a); }
int32_t nixev_xw_pos(XmlWalk *x, PosPtr pos, int64_t *out) {
  auto loc = nd::decodePos(pos);
  std::string_view f = loc ? dataFile(loc->file) : std::string_view();
  if (loc) out[0] = int64_t(f.data()), out[1] = int64_t(f.size()), out[2] = loc->line, out[3] = loc->col;
  return loc.has_value();
}
const char *nixev_xw_float(XmlWalk *x, Value *v, int64_t *n) {
  composite::Text t;
  nixfe::printFloat(t, v->fpoint);
  *n = int64_t(t.size());
  return x->bytes.copy(t.data(), uint32_t(t.size()));
}
void nixev_xw_lambda(XmlWalk *x, Value *v, int64_t *rec) {
  auto lam = cast<nd::LambdaOp>(v->thunk.node->def);
  auto arg = lam.getArgName();
  rec[0] = int64_t(nd::posOfOp(lam)), rec[1] = lam.getFormals() ? 1 : 0, rec[2] = arg ? int64_t(arg->data()) : 0, rec[3] = arg ? int64_t(arg->size()) : -1;
  rec[4] = lam.getEllipsis() ? 1 : 0, rec[5] = lam.getFormals() ? int64_t(ArrayAttr(*lam.getFormals()).size()) : 0;
}
// The formals' windows: the bridge's buffer for n formals (two words each), and formal j's name written into it.
int64_t *nixev_xw_names(XmlWalk *x, int64_t n) {
  x->names.resize(size_t(2 * n));
  return x->names.data();
}
void nixev_xw_formal(Value *v, int64_t j, int64_t *win) {
  llvm::StringRef s = cast<StringAttr>(ArrayAttr(*cast<nd::LambdaOp>(v->thunk.node->def).getFormals()).getValue()[j]).getValue();
  win[0] = int64_t(s.data());
  win[1] = int64_t(s.size());
}
}
static_assert(sizeof(llvm::StringRef) == 16 && sizeof(Attr) == 16 && offsetof(Bindings, attrs) == 16); // as XmlWalk.mlir reads them

// The rows filled before an error are drained too, with a close row for every element still open (Nix's XMLWriter closes
// them as it is destroyed): mlnix eval --xml shows the part written before it, well formed.
void EvalState::printValueAsXML(composite::Text &out, Value &v, bool strict, bool location, NixStringContext &ctx) {
  out.put("<?xml version='1.0' encoding='utf-8'?>\n");
  XmlWalk x{*this, ctx, {}, {}, {}, {}, {}};
  auto drain = [&] { composite::drainInto(out, [&](char *p, int64_t n) { return nixev_ts_xml_text(x.rows.data(), x.rows.size() / 20, p, n); }); };
  try {
    nixev_ts_xml_walk(&x, &v, strict, location, int64_t(settings.maxCallDepth) - int64_t(callDepth) + 1); // Nix's addCallDepth per value
  } catch (...) {
    composite::MutableSeries<int64_t> open; // the rows of the elements still open, innermost last: each gets its close row
    for (size_t r = 0; r < x.rows.size(); r += 20) x.rows[r] == 0 ? void(open.append(int64_t(r))) : x.rows[r] == 1 ? open.dropLast() : void();
    for (size_t k = open.size(); k-- > 0;) { // the row is made first: it may move x.rows
      int64_t *c = nixev_xw_row(&x), o = open[k];
      for (int i = 0; i < 20; i++) c[i] = i == 0 ? 1 : i < 4 ? x.rows[size_t(o) + i] : -1; // a close, no attributes
    }
    drain();
    throw;
  }
  drain();
}

//===----------------------------------------------------------------------===//
// TOML input
//===----------------------------------------------------------------------===//

// The scan of the document (whitespace, comments, keys, headers, strings and escapes, numbers, dates, the array and
// inline-table nesting, the syntax errors) is lowered/nixeval/TomlScan.mlir, and the tables its events build (dotted
// keys, headers, array-of-tables, duplicates and redefinitions, the arrays' lists and the sets) are
// lowered/nixeval/TomlTables.mlir: nixev_toml_ev is its entry.  What stays here: the nodes' storage, the symbols and
// values (the evaluator), the messages' composition (the scan's own, nixev_ts_toml_msg) and the throws.
extern "C" int32_t nixev_ts_toml_scan(int64_t *rec);
extern "C" int64_t nixev_ts_toml_msg(int64_t code, int64_t line, const char *w, int64_t wn, char *into, int64_t cap);
extern "C" Value *nixev_ts_toml_value(void *tt, void *node); // TomlTables.mlir: the set made from a node
extern "C" uint64_t nixev_te_error(const char *src, uint64_t n, char *into, uint64_t cap); // TomlError.mlir: toml11's words
namespace {
// A node of the document's tables: kind @0 (0 table, 1 array of tables, 2 leaf), defined @8, leaf @16 are read by
// TomlTables.mlir, so they come first.  A table's rows are composite::TextTable's (key bytes, length, node: 24 bytes).
struct TomlNode {
  int64_t kind = 0;
  int64_t defined = 0;                        // 1 named by a [header], 2 made by a dotted key (TomlTables.mlir)
  Value *leaf = nullptr;
  composite::TextTable<TomlNode *> table;     // by key; no order (the set is sorted when built)
  composite::MutableSeries<TomlNode *> array; // the nodes are the parser's
};

struct TomlParser {
  EvalState &st;
  bool timestamps;
  composite::MutableSeries<composite::Own<TomlNode>> nodes; // every node of the parse, owned here
  composite::Bump keyBytes;                                  // every key of every table
  composite::MutableSeries<composite::MutableSeries<int64_t>> scratch; // the sets' (symbol, value) cells, kept while nested sets are made
  TomlNode root;
  TomlParser(EvalState &st, bool timestamps) : st(st), timestamps(timestamps) {}
  TomlNode *make() { return nodes[nodes.append(composite::own<TomlNode>())].get(); }
};
} // namespace

// The events and callbacks of TomlTables.mlir (the tables and the Values; the record is the parse's, see there).
extern "C" {
void *nixev_tt_child(TomlParser *P, TomlNode *t, const char *k, int64_t n) {
  return &t->table.at(k, uint32_t(n), [&] { return P->keyBytes.copy(k, uint32_t(n)); });
}
TomlNode *nixev_tt_make(TomlParser *P) { return P->make(); }
void nixev_tt_push(TomlNode *arr, TomlNode *n) { arr->array.append(n); }
TomlNode *nixev_tt_back(TomlNode *arr) { return arr->array.back(); }
int64_t nixev_tt_nkids(TomlNode *n) { return int64_t(n->array.size()); }
TomlNode **nixev_tt_kids(TomlNode *n) { return n->array.data(); }
int64_t nixev_tt_nrows(TomlNode *n) { return int64_t(n->table.size()); }
composite::TextTable<TomlNode *>::Row *nixev_tt_rows(TomlNode *n) { return n->table.begin(); }
// an error, thrown: the scan's and the tables' codes (TomlScan.mlir's message words); a key or a string with a NUL (9,
// 20) is Nix's forceNoNullByte under toml's error
[[noreturn]] void nixev_tt_fail(int64_t code, int64_t line, const char *p, int64_t n) {
  if (code == 9 || code == 20) throw EvalError(composite::cat("while parsing TOML: error: ", nixfe::nullByteMessage({p, size_t(n)})));
  throw EvalError(composite::written(200 + size_t(n), [&](char *q, size_t m) { return nixev_ts_toml_msg(code, line, p, n, q, int64_t(m)); }));
}
Value *nixev_tt_value(TomlParser *P, int64_t kind, const char *p, int64_t a) {
  EvalState &st = P->st;
  switch (kind) {
  case 1: return st.newString(std::string_view(p, size_t(a)));
  case 2: { Value *v = st.allocValue(); st.mkInt(*v, a); return v; }
  case 3: { Value *v = st.allocValue(); st.mkFloat(*v, __builtin_bit_cast(double, a)); return v; }
  case 4: return a ? &st.vTrue : &st.vFalse;
  default: { // 5: a date or time, as the attribute set { _type = "timestamp"; value = ...; }
    if (!P->timestamps) nixev_tt_fail(32, 0, nullptr, 0);
    Value *v = st.allocValue();
    EvalState::BindingsBuilder bb(st);
    st.mkString(bb.alloc("_type"), "timestamp");
    st.mkString(bb.alloc("value"), std::string_view(p, size_t(a)));
    st.mkAttrs(*v, bb.finish());
    return v;
  }
  }
}
Value *nixev_tt_list(TomlParser *P, int64_t n) {
  Value *v = P->st.allocValue();
  P->st.mkList(*v, size_t(n));
  return v;
}
Value **nixev_tt_cells(Value *v) { return v->list.elems; }
int64_t nixev_tt_sym(TomlParser *P, const char *p, int64_t n) {
  return int64_t(P->st.symbols.create(llvm::StringRef(p, size_t(n))));
}
int64_t *nixev_tt_scratch(TomlParser *P, int64_t n) {
  P->scratch.append(composite::MutableSeries<int64_t>(size_t(n)));
  return P->scratch.back().data();
}
Value *nixev_tt_attrs(TomlParser *P, const int64_t *cells, int64_t k) {
  EvalState::BindingsBuilder bb(P->st);
  for (int64_t i = 0; i < k; i++)
    bb.insert(Symbol(cells[2 * i]), reinterpret_cast<Value *>(static_cast<intptr_t>(cells[2 * i + 1])));
  Value *v = P->st.allocValue();
  P->st.mkAttrs(*v, bb.finish());
  return v;
}
}

// builtins.fromTOML: the scan's events drive the tables (the record: see TomlTables.mlir); the root's set is made last.
static void parseTOML(TomlParser &P, std::string_view s, Value &out) {
  size_t cap = s.size() + 2; // a frame, an element and a key part each take a byte of the input at least
  composite::MutableSeries<int64_t> frames(3 * cap), keys(2 * cap);
  composite::MutableSeries<Value *> elems(cap);
  composite::MutableSeries<uint8_t> stack(s.size() + 1);
  composite::MutableSeries<char> dec(2 * s.size() + 16);
  frames.data()[0] = int64_t(&P.root), frames.data()[1] = 0, frames.data()[2] = 0; // frame 0: the current [table]
  int64_t tt[9] = {int64_t(&P), int64_t(frames.data()), 1, int64_t(elems.data()), 0, int64_t(keys.data()), 0, 1,
                   int64_t(&P.root)};
  int64_t rec[16] = {int64_t(s.data()), int64_t(s.size()), int64_t(tt), int64_t(stack.data()), int64_t(dec.data()), 0, 1};
  try { // toml11 parses before Nix's visitor runs: a refusal is in toml11's words (TomlError.mlir) when it has them
    if (int32_t code = nixev_ts_toml_scan(rec)) nixev_tt_fail(code, rec[6], (const char *)rec[9], rec[10]);
  } catch (EvalError &) {
    if (composite::Text w = composite::drainText([&](char *q, size_t m) { return nixev_te_error(s.data(), s.size(), q, m); }); !w.empty())
      throw EvalError(composite::cat("while parsing TOML: ", w));
    throw;
  }
  out = *nixev_ts_toml_value(tt, &P.root);
}

//===----------------------------------------------------------------------===//
// Registration
//===----------------------------------------------------------------------===//

bool tomlTimestamps = false;

//===----------------------------------------------------------------------===//
// Flake references (parseFlakeRef / flakeRefToString)
//===----------------------------------------------------------------------===//

// The text algebra of both (percent-decoding and -encoding with their keep sets, the query's split and SortedMap order,
// isHexRev, putFlakeAttr's typing, Nix's classification of a reference with its refusals' words, and the unparsed text) is
// lowered/nixeval/FlakeRefOps.mlir.  These bridges keep the forcing, the throws, the values (BindingsBuilder,
// mkString/mkInt/mkBool); the entries write into room sized here.
extern "C" {
int64_t nixev_ts_flake_parse(const char *p, int64_t n, char *out, int64_t cap, int64_t *recs);
int64_t nixev_ts_flake_unparse(const int64_t *ents, int64_t n, char *into, int64_t cap);
}

// Records of 6 i64 (name offset, length, value offset, length, kind 0 string / 1 int / 2 bool / 3 a query part Nix warns
// of, its name a window of the reference; the int or bool) over the bytes in `out`; the entry asks for more room with
// -(need) - 2 and refuses a reference with -1, its words in `out`.
static void parseFlakeRef(EvalState &st, std::string_view ref, Value &v, PosPtr pos) {
  composite::Text out;
  composite::MutableSeries<int64_t> recs((ref.size() + 8) * 6);
  int64_t r, cap = 4 * int64_t(ref.size()) + 128;
  do out.resize(size_t(cap)), r = nixev_ts_flake_parse(ref.data(), int64_t(ref.size()), out.begin(), cap, recs.data()), cap = -r - 2;
  while (r < -1);
  if (r < 0) throw EvalError(out.substr(0, size_t(recs[0])), pos);
  EvalState::BindingsBuilder bb(st);
  for (const int64_t *x = recs.data(), *end = x + 6 * r; x != end; x += 6) {
    if (x[4] == 3) { st.warn(composite::cat("dubious URI query '", ref.substr(size_t(x[0]), size_t(x[1])), "' is missing equal sign '=', ignoring")); continue; } // decodeQuery's
    Value &a = bb.alloc(std::string_view(out.begin() + x[0], size_t(x[1])));
    x[4] == 1 ? st.mkInt(a, x[5]) : x[4] == 2 ? st.mkBool(a, x[5] != 0) : st.mkString(a, std::string_view(out.begin() + x[2], size_t(x[3])));
  }
  st.mkAttrs(v, bb.finish());
}

// Entries of 5 i64 (key address, length, value address, length or the int/bool, kind 0 string / 1 int / 2 bool) in
// the set's order; `into`'s last 21 bytes per entry hold the ints' digits.
static void flakeRefToString(EvalState &st, Value &arg, Value &v, PosPtr pos) {
  st.forceAttrs(arg, pos, "while evaluating the argument passed to builtins.flakeRefToString");
  composite::MutableSeries<int64_t> ents;
  int64_t cap = 64;
  for (auto &a : *arg.attrs) {
    st.forceValue(*a.value, pos);
    std::string_view k = st.symbols[a.name]; // the symbol table's bytes: they never move
    Value &x = *a.value;
    if (x.type == VType::Int && x.integer < 0)
      throw EvalError(composite::cat("negative value given for flake ref attr ", k, ": ", x.integer), pos);
    if (x.type != VType::String && x.type != VType::Int && x.type != VType::Bool)
      throw EvalError(composite::cat("flake reference attribute sets may only contain integers, Booleans, and strings, but attribute '", k, "' is ", EvalState::showType(x)), pos);
    std::string_view s = x.type == VType::String ? x.sv() : std::string_view();
    int64_t kind = x.type == VType::String ? 0 : x.type == VType::Int ? 1 : 2;
    for (int64_t w : {(int64_t)k.data(), int64_t(k.size()), (int64_t)s.data(), kind == 0 ? int64_t(s.size()) : kind == 1 ? x.integer : int64_t(x.boolean), kind}) ents.append(w);
    cap += 3 * int64_t(k.size() + s.size()) + 45;
  }
  composite::Text res;
  res.resize(size_t(cap));
  int64_t r = nixev_ts_flake_unparse(ents.data(), int64_t(ents.size() / 5), res.begin(), cap);
  if (r == -1) throw EvalError("'type' attribute to specify input scheme is required but not provided", pos); // Input::fromAttrs
  if (r == -2) // an unsupported scheme's input, as Nix's Input::toURL shows it (attrsToJSON)
    throw EvalError(composite::cat("cannot show unsupported input '", [&] { JsonOut j; NixStringContext c; return st.printValueAsJSON(j, arg, true, c, false, pos), composite::Text(j.view()); }(), "'"), pos);
  if (r < 0) throw EvalError(res.substr(0, size_t(-r - 3)), pos); // the scheme's own refusal, Nix's words (FlakeRefOps.mlir's fr_check)
  res.truncate(size_t(r));
  st.mkString(v, res);
}

void registerFormatBuiltins(EvalState &state) {
  auto &S = state;
  S.addPrimOp("__parseFlakeRef", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto s = st.forceStringNoCtx(*args[0], pos, "while evaluating the argument passed to builtins.parseFlakeRef");
    parseFlakeRef(st, s, v, pos);
  });
  S.addPrimOp("__flakeRefToString", [](EvalState &st, A args, Value &v, PosPtr pos) {
    flakeRefToString(st, *args[0], v, pos);
  });
  S.addPrimOp("__toJSON", [](EvalState &st, A args, Value &v, PosPtr pos) {
    JsonOut os;
    NixStringContext ctx;
    st.printValueAsJSON(os, *args[0], true, ctx, true, pos);
    st.mkString(v, os.view(), ctx);
  });
  S.addPrimOp("__fromJSON", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto s = st.forceStringNoCtx(*args[0], pos, "while evaluating the first argument passed to builtins.fromJSON");
    parseJSON(st, s, v);
  });
  S.addPrimOp("__toXML", [](EvalState &st, A args, Value &v, PosPtr pos) {
    composite::Text xml;
    NixStringContext ctx;
    st.printValueAsXML(xml, *args[0], true, false, ctx);
    st.mkString(v, std::string_view(xml.data(), xml.size()), ctx);
  });
  S.addPrimOp("fromTOML", [](EvalState &st, A args, Value &v, PosPtr pos) {
    auto s = st.forceString(*args[0], pos, "while evaluating the argument passed to builtins.fromTOML");
    TomlParser P{st, tomlTimestamps};
    parseTOML(P, s, v);
  });
}

} // namespace nixev

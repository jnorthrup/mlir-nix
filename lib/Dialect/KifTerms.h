//===- KifTerms.h - a KIF theory's terms, interned by structure --------------===//
//
// The terms of a theory and those a chase makes, by id: equal terms are one id (an atom or a variable by its text, a list by
// its elements' ids), so a substitution or an index costs words and ops are made only when asked for.  kif-chase
// (KifChase.cpp) and its Lean certificates (KifLean.cpp) share it; private to lib/Dialect.
//
//===----------------------------------------------------------------------===//
#ifndef MLNIX_LIB_DIALECT_KIFTERMS_H
#define MLNIX_LIB_DIALECT_KIFTERMS_H

#include "NixDialect/Kif.h"
#include "NixDialect/Sumo.h"
#include "Composite/Series.h"
#include "llvm/ADT/DenseMap.h"
#include "llvm/ADT/SmallString.h"
#include "llvm/ADT/SmallVector.h"
#include "llvm/ADT/StringMap.h"
#include "llvm/Support/Allocator.h"

namespace mlir::kif {

inline constexpr uint32_t kNone = ~0u;

struct Terms {
  enum Kind : uint8_t { Atom, Var, List };
  struct T {
    Kind kind;
    StringRef text;           // an atom's or a variable's
    uint32_t from = 0, n = 0; // a list's elements: kids[from .. from+n)
    Value value;              // its op, when it has one
  };
  SmallVector<T, 0> terms;
  SmallVector<uint32_t, 0> kids;
  llvm::StringMap<uint32_t> atoms;
  llvm::DenseMap<ArrayRef<uint32_t>, uint32_t> lists;
  llvm::DenseMap<Value, uint32_t> byValue;
  llvm::BumpPtrAllocator mem;
  SmallVector<StringRef, 0> shown; // show(id), made on first use
  SmallVector<int8_t, 0> groundMemo;

  ArrayRef<uint32_t> elems(uint32_t id) const { return ArrayRef<uint32_t>(kids).slice(terms[id].from, terms[id].n); }
  bool isList(uint32_t id) const { return terms[id].kind == List; }
  bool isVar(uint32_t id) const { return terms[id].kind == Var; }
  bool isString(uint32_t id) const { return terms[id].kind != List; } // datalog.nix: an atom or a variable is a string
  uint32_t head(uint32_t id) const { return isList(id) && terms[id].n ? kids[terms[id].from] : kNone; } // headOf; kNone is ""
  uint32_t at(uint32_t id, unsigned i) const { return kids[terms[id].from + i]; }
  unsigned size(uint32_t id) const { return terms[id].n; }

  uint32_t atom(StringRef text, Value v = {}) {
    auto [it, fresh] = atoms.try_emplace(text, uint32_t(terms.size()));
    if (fresh) terms.push_back({text.size() >= 2 && text[0] == '?' ? Var : Atom, it->first(), 0, 0, v});
    else if (v && !terms[it->second].value) terms[it->second].value = v;
    return it->second;
  }
  uint32_t lookupAtom(StringRef text) const {
    auto it = atoms.find(text);
    return it == atoms.end() ? kNone : it->second;
  }
  uint32_t list(ArrayRef<uint32_t> es, Value v = {}) {
    if (auto it = lists.find(es); it != lists.end()) {
      if (v && !terms[it->second].value) terms[it->second].value = v;
      return it->second;
    }
    uint32_t id = uint32_t(terms.size());
    terms.push_back({List, StringRef(), uint32_t(kids.size()), uint32_t(es.size()), v});
    kids.append(es.begin(), es.end());
    uint32_t *key = mem.Allocate<uint32_t>(es.size());
    llvm::copy(es, key);
    lists.try_emplace(ArrayRef<uint32_t>(key, es.size()), id);
    return id;
  }
  /// The id of a term of the theory: a graph region may use a term before it is defined, so a list's elements come first.
  uint32_t of(Value v) {
    if (auto it = byValue.find(v); it != byValue.end()) return it->second;
    Operation *d = v.getDefiningOp();
    uint32_t id;
    if (auto a = dyn_cast<AtomOp>(d)) id = atom(a.getName(), v);
    else if (auto x = dyn_cast<VarOp>(d)) id = atom(x.getName(), v);
    else {
      SmallVector<uint32_t, 8> es;
      for (Value e : cast<ListOp>(d).getElements()) es.push_back(of(e));
      id = list(es, v);
    }
    byValue[v] = id;
    return id;
  }

  /// datalog.nix's show: an atom as it is, a list as (a b c).
  StringRef show(uint32_t id) {
    if (!isList(id)) return terms[id].text;
    if (shown.size() <= id) shown.resize(terms.size());
    if (!shown[id].empty()) return shown[id];
    llvm::SmallString<64> s("(");
    for (auto [i, e] : llvm::enumerate(elems(id))) s.append({i ? " " : "", show(e)});
    s += ')';
    char *p = mem.Allocate<char>(s.size());
    memcpy(p, s.data(), s.size());
    if (shown.size() <= id) shown.resize(terms.size());
    return shown[id] = StringRef(p, s.size());
  }

  bool ground(uint32_t id) {
    if (groundMemo.size() <= id) groundMemo.resize(terms.size(), -1);
    if (groundMemo[id] >= 0) return groundMemo[id];
    bool g = !isVar(id);
    if (g && isList(id))
      for (uint32_t e : elems(id))
        if (!ground(e)) { g = false; break; }
    if (groundMemo.size() <= id) groundMemo.resize(terms.size(), -1);
    return groundMemo[id] = g;
  }
};

/// A substitution: variable |j| term, looked up by the variable.
using Bind = SmallVector<join::TwInt, 8>;
inline uint32_t lookup(const Bind &b, uint32_t var) {
  for (join::TwInt kx : b)
    if (kx.first() == var) return kx.second();
  return kNone;
}

/// The chase's matching: a variable of the premise takes the fact's term, or must equal what it took; an atom must be the
/// fact's; a list matches a list of its length element by element.
inline bool unify(Terms &T, Bind &b, uint32_t p, uint32_t f) {
  if (T.isString(p)) {
    if (!T.isVar(p)) return p == f;
    if (uint32_t x = lookup(b, p); x != kNone) return x == f;
    b.push_back(p |composite::j| f);
    return true;
  }
  if (!T.isList(f) || T.size(p) != T.size(f)) return false;
  for (unsigned i = 0; i < T.size(p); i++)
    if (!unify(T, b, T.at(p, i), T.at(f, i))) return false;
  return true;
}
/// s with b's terms for its variables.
inline uint32_t subst(Terms &T, const Bind &b, uint32_t s) {
  if (!T.isList(s)) {
    uint32_t x = T.isVar(s) ? lookup(b, s) : kNone;
    return x == kNone ? s : x;
  }
  if (T.ground(s)) return s;
  SmallVector<uint32_t, 8> es;
  for (uint32_t e : T.elems(s)) es.push_back(subst(T, b, e));
  return T.list(es);
}

/// Each (child, parent) of an ontology theory: its sumo.subclass ops and its (subclass X Y) facts, in order (as
/// datalog.nix reads them through sumo.nix: both sides strings, a variable a string too; a list is skipped).
template <class F> void eachSubclass(TheoryOp onto, F &&edge);

/// The ontology a theory names (none: nothing to read), each of its (child, parent) edges given to `edge`; failure when
/// the name is not a kif.theory.
template <class F> LogicalResult eachOntologyEdge(TheoryOp theory, F &&edge) {
  auto ref = theory.getOntologyAttr();
  if (!ref) return success();
  auto onto = SymbolTable::lookupNearestSymbolFrom<TheoryOp>(theory, ref);
  if (!onto) return theory.emitOpError("names an ontology that is not a kif.theory: ") << ref;
  return eachSubclass(onto, edge), success();
}

template <class F> void eachSubclass(TheoryOp onto, F &&edge) {
  auto text = [](Value v) -> StringRef {
    if (auto x = v.getDefiningOp<AtomOp>()) return x.getName();
    if (auto x = v.getDefiningOp<VarOp>()) return x.getName();
    return StringRef();
  };
  for (Operation &op : onto.getBody().front()) {
    if (auto s = dyn_cast<sumo::SubclassOp>(op)) { edge(s.getChild(), s.getParent()); continue; }
    auto f = dyn_cast<FactOp>(op);
    auto l = f ? f.getTerm().getDefiningOp<ListOp>() : ListOp();
    if (!l || l.getElements().size() != 3) continue;
    auto h = l.getElements()[0].getDefiningOp<AtomOp>();
    StringRef child = text(l.getElements()[1]), parent = text(l.getElements()[2]);
    if (h && h.getName() == "subclass" && !child.empty() && !parent.empty()) edge(child, parent);
  }
}

} // namespace mlir::kif

#endif

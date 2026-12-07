//===- hienum-opt.cpp - the `hienum` dialect, inline, for the SUMO hierarchical-enum test ---------------------------------===//
//
// A hierarchical enum as an MLIR dialect: Boost.HierarchicalEnum (github.com/0xCopy/Boost.HierarchicalEnum) over a DAG, defined in
// this one file for test/hienum's three-step test (KIF -> Nix -> Nix lambdas -> this dialect).  No TableGen, no library: the ops
// are written as C++ classes here and registered with an mlir-opt main.  It is a test's dialect, not one of mlir-nix's.
//
//   hienum.enum @SUMO {                                   a symbol table of enumerators; no terminator
//     hienum.value @Entity = 1                            an enumerator: its ordinal,
//     hienum.value @Physical = 7 parents [@Entity]        and its parents (lower ordinals: a topological order, so a DAG)
//   }
//   %a = hienum.ordinal @SUMO::@Human : index             an enumerator as a value (BHE's run-time enum value)
//   %r = hienum.is_descendant_of @SUMO %a, %b : i1        BHE's queries over two enumerators (i1; i64 for first_*, -1: none),
//   %n = hienum.num_ascendants @SUMO %a : index           counts over one,
//   %s = hienum.ascendant_links @SUMO : index             and over the whole enum
//
// --hienum-evaluate is BHE's compile-time evaluation: from each enum's parents alone it computes the closure (every
// enumerator's strict ascendants), turns each hienum.ordinal into its constant and folds each query whose operands are constants
// into an arith.constant.  The enum stays; a query over operands it cannot see is left alone, with a warning.
//
// Container types are LLVM's (SmallVector, DenseMap, StringRef), not the standard library's strings or vectors, per AGENTS.md.
//
//===----------------------------------------------------------------------------------------------------------------------===//

#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/IR/Builders.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/IR/Dialect.h"
#include "mlir/IR/Matchers.h"
#include "mlir/IR/OpDefinition.h"
#include "mlir/IR/OpImplementation.h"
#include "mlir/IR/SymbolTable.h"
#include "mlir/Pass/Pass.h"
#include "mlir/Pass/PassRegistry.h"
#include "mlir/Tools/mlir-opt/MlirOptMain.h"
#include "mlir/Transforms/Passes.h"
#include "llvm/ADT/DenseMap.h"
#include "llvm/ADT/STLExtras.h"
#include "llvm/ADT/SmallVector.h"

#include <algorithm>
#include <memory>
#include <optional>

using namespace mlir;

namespace hienum {

class EnumOp;

//===- hienum.value -------------------------------------------------------------------------------------------------------===//

class ValueOp : public Op<ValueOp, OpTrait::ZeroOperands, OpTrait::ZeroResults, OpTrait::ZeroRegions,
                          OpTrait::ZeroSuccessors, OpTrait::HasParent<EnumOp>::Impl, SymbolOpInterface::Trait> {
public:
  using Op::Op;
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(ValueOp)
  static constexpr llvm::StringLiteral getOperationName() { return llvm::StringLiteral("hienum.value"); }
  static llvm::ArrayRef<llvm::StringRef> getAttributeNames() {
    static llvm::StringRef names[] = {"sym_name", "ordinal", "parents"};
    return names;
  }

  llvm::StringRef getSymName() { return (*this)->getAttrOfType<StringAttr>("sym_name").getValue(); }
  int64_t getOrdinal() { return (*this)->getAttrOfType<IntegerAttr>("ordinal").getInt(); }
  ArrayAttr getParents() {
    auto ps = (*this)->getAttrOfType<ArrayAttr>("parents");
    return ps ? ps : ArrayAttr::get(getContext(), {});
  }

  LogicalResult verify() {
    auto ord = (*this)->getAttrOfType<IntegerAttr>("ordinal");
    if (!ord || ord.getInt() < 0)
      return emitOpError("needs a non-negative integer 'ordinal'");
    if (auto ps = (*this)->getAttr("parents")) {
      auto arr = llvm::dyn_cast<ArrayAttr>(ps);
      if (!arr || !llvm::all_of(arr, [](Attribute a) { return llvm::isa<FlatSymbolRefAttr>(a); }))
        return emitOpError("'parents' must be an array of enumerator symbols");
    }
    return success();
  }

  static ParseResult parse(OpAsmParser &parser, OperationState &result) {
    StringAttr name;
    int64_t ordinal;
    if (parser.parseSymbolName(name, "sym_name", result.attributes) || parser.parseEqual() ||
        parser.parseInteger(ordinal))
      return failure();
    result.addAttribute("ordinal", parser.getBuilder().getI64IntegerAttr(ordinal));
    if (succeeded(parser.parseOptionalKeyword("parents"))) {
      ArrayAttr parents;
      if (parser.parseAttribute(parents))
        return failure();
      result.addAttribute("parents", parents);
    }
    return parser.parseOptionalAttrDict(result.attributes);
  }

  void print(OpAsmPrinter &p) {
    p << ' ';
    p.printSymbolName(getSymName());
    p << " = " << getOrdinal();
    if (!getParents().empty()) {
      p << " parents ";
      p.printAttribute(getParents());
    }
    p.printOptionalAttrDict((*this)->getAttrs(), {"sym_name", "ordinal", "parents"});
  }
};

//===- hienum.enum --------------------------------------------------------------------------------------------------------===//

class EnumOp : public Op<EnumOp, OpTrait::ZeroOperands, OpTrait::ZeroResults, OpTrait::OneRegion, OpTrait::ZeroSuccessors,
                         OpTrait::NoTerminator, OpTrait::SingleBlock, OpTrait::NoRegionArguments, OpTrait::SymbolTable,
                         OpTrait::IsIsolatedFromAbove, SymbolOpInterface::Trait> {
public:
  using Op::Op;
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(EnumOp)
  static constexpr llvm::StringLiteral getOperationName() { return llvm::StringLiteral("hienum.enum"); }
  static llvm::ArrayRef<llvm::StringRef> getAttributeNames() {
    static llvm::StringRef names[] = {"sym_name"};
    return names;
  }
  llvm::StringRef getSymName() { return (*this)->getAttrOfType<StringAttr>("sym_name").getValue(); }

  // The enumerators: their ordinals 0..n-1, each once; their parents enumerators of this enum, each once, of lower ordinal.
  LogicalResult verifyRegions() {
    Block &body = (*this)->getRegion(0).front();
    llvm::SmallVector<ValueOp> byOrdinal;
    for (Operation &op : body) {
      auto v = llvm::dyn_cast<ValueOp>(op);
      if (!v)
        return op.emitOpError("is not a hienum.value, so it cannot be in a hienum.enum");
      byOrdinal.push_back(v);
    }
    size_t n = byOrdinal.size();
    llvm::SmallVector<ValueOp> slot(n);
    for (ValueOp v : byOrdinal) {
      int64_t o = v.getOrdinal();
      if (o >= static_cast<int64_t>(n))
        return v.emitOpError("has ordinal ") << o << ", but the enum has " << n << " enumerators";
      if (slot[o])
        return v.emitOpError("has the ordinal ") << o << " of @" << slot[o].getSymName();
      slot[o] = v;
    }
    mlir::SymbolTable table(*this);
    for (ValueOp v : byOrdinal) {
      llvm::SmallDenseSet<Attribute, 4> seen;
      for (Attribute a : v.getParents()) {
        auto ref = llvm::cast<FlatSymbolRefAttr>(a);
        auto parent = table.lookup<ValueOp>(ref.getValue());
        if (!parent)
          return v.emitOpError("names a parent @") << ref.getValue() << " that is not an enumerator of @" << getSymName();
        if (!seen.insert(a).second)
          return v.emitOpError("names its parent @") << ref.getValue() << " twice";
        if (parent.getOrdinal() >= v.getOrdinal())
          return v.emitOpError("has the parent @")
                 << ref.getValue() << " of ordinal " << parent.getOrdinal()
                 << ", not lower than its own: parents come first, so that the hierarchy is a DAG";
      }
    }
    return success();
  }

  static ParseResult parse(OpAsmParser &parser, OperationState &result) {
    StringAttr name;
    if (parser.parseSymbolName(name, "sym_name", result.attributes) ||
        parser.parseOptionalAttrDictWithKeyword(result.attributes))
      return failure();
    Region *body = result.addRegion();
    if (parser.parseRegion(*body, {}))
      return failure();
    if (body->empty())
      body->emplaceBlock();
    return success();
  }

  void print(OpAsmPrinter &p) {
    p << ' ';
    p.printSymbolName(getSymName());
    p.printOptionalAttrDictWithKeyword((*this)->getAttrs(), {"sym_name"});
    p << ' ';
    p.printRegion((*this)->getRegion(0), /*printEntryBlockArgs=*/false, /*printBlockTerminators=*/false);
  }
};

//===- hienum.ordinal -----------------------------------------------------------------------------------------------------===//

class OrdinalOp : public Op<OrdinalOp, OpTrait::ZeroOperands, OpTrait::OneResult, OpTrait::OneTypedResult<IndexType>::Impl,
                            OpTrait::ZeroRegions, OpTrait::ZeroSuccessors> {
public:
  using Op::Op;
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(OrdinalOp)
  static constexpr llvm::StringLiteral getOperationName() { return llvm::StringLiteral("hienum.ordinal"); }
  static llvm::ArrayRef<llvm::StringRef> getAttributeNames() {
    static llvm::StringRef names[] = {"ref"};
    return names;
  }
  SymbolRefAttr getRef() { return (*this)->getAttrOfType<SymbolRefAttr>("ref"); }

  LogicalResult verify() {
    auto ref = getRef();
    if (!ref || ref.getNestedReferences().size() != 1)
      return emitOpError("needs 'ref', an enumerator as @Enum::@Enumerator");
    return success();
  }
  static ParseResult parse(OpAsmParser &parser, OperationState &result) {
    SymbolRefAttr ref;
    Type type;
    if (parser.parseAttribute(ref, "ref", result.attributes) || parser.parseOptionalAttrDict(result.attributes) ||
        parser.parseColonType(type))
      return failure();
    result.addTypes(type);
    return success();
  }
  void print(OpAsmPrinter &p) {
    p << ' ';
    p.printAttribute(getRef());
    p.printOptionalAttrDict((*this)->getAttrs(), {"ref"});
    p << " : " << getType();
  }
};

//===- the queries --------------------------------------------------------------------------------------------------------===//

// What a query reads (no enumerator, one or two) and gives (i1, i64 with -1 for "none", or index).
enum class Kind { Pred2, First2, Count1, Whole0 };
enum class Q {
  IsChildOf, IsParentOf, IsDescendantOf, IsStrictDescendantOf, IsAscendantOf, IsStrictAscendantOf, HaveCommonAscendant,
  HaveStrictCommonAscendant, FirstCommonAscendantOf, FirstStrictCommonAscendantOf, NumParents, NumChildren, NumAscendants,
  NumDescendants, Size, ParentLinks, AscendantLinks, Roots, MaxAscendants
};
constexpr llvm::StringLiteral queryNames[] = {
    "hienum.is_child_of", "hienum.is_parent_of", "hienum.is_descendant_of", "hienum.is_strict_descendant_of",
    "hienum.is_ascendant_of", "hienum.is_strict_ascendant_of", "hienum.have_common_ascendant",
    "hienum.have_strict_common_ascendant", "hienum.first_common_ascendant_of", "hienum.first_strict_common_ascendant_of",
    "hienum.num_parents", "hienum.num_children", "hienum.num_ascendants", "hienum.num_descendants", "hienum.size",
    "hienum.parent_links", "hienum.ascendant_links", "hienum.roots", "hienum.max_ascendants"};
constexpr Kind kindOf(Q q) {
  return q <= Q::HaveStrictCommonAscendant ? Kind::Pred2
         : q <= Q::FirstStrictCommonAscendantOf ? Kind::First2
         : q <= Q::NumDescendants ? Kind::Count1
                                  : Kind::Whole0;
}
constexpr unsigned arityOf(Kind k) { return k == Kind::Whole0 ? 0 : k == Kind::Count1 ? 1 : 2; }

template <Q Which>
class QueryOp : public Op<QueryOp<Which>, OpTrait::VariadicOperands, OpTrait::OneResult, OpTrait::ZeroRegions,
                          OpTrait::ZeroSuccessors> {
public:
  using Base = Op<QueryOp<Which>, OpTrait::VariadicOperands, OpTrait::OneResult, OpTrait::ZeroRegions, OpTrait::ZeroSuccessors>;
  using Base::Base;
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(QueryOp)
  static constexpr Q which = Which;
  static constexpr Kind kind = kindOf(Which);
  static constexpr llvm::StringLiteral getOperationName() { return queryNames[static_cast<int>(Which)]; }
  static llvm::ArrayRef<llvm::StringRef> getAttributeNames() {
    static llvm::StringRef names[] = {"enum"};
    return names;
  }
  static Type resultType(MLIRContext *ctx) {
    Builder b(ctx);
    return kind == Kind::Pred2 ? Type(b.getI1Type()) : kind == Kind::First2 ? Type(b.getI64Type()) : Type(b.getIndexType());
  }

  LogicalResult verify() {
    Operation *op = this->getOperation();
    if (!op->template getAttrOfType<FlatSymbolRefAttr>("enum"))
      return this->emitOpError("needs 'enum', the symbol of a hienum.enum");
    if (op->getNumOperands() != arityOf(kind))
      return this->emitOpError("takes ") << arityOf(kind) << " enumerators, not " << op->getNumOperands();
    for (Value v : op->getOperands())
      if (!llvm::isa<IndexType>(v.getType()))
        return this->emitOpError("takes enumerators as index values");
    if (op->getResult(0).getType() != resultType(op->getContext()))
      return this->emitOpError("gives ") << resultType(op->getContext());
    return success();
  }
  static ParseResult parse(OpAsmParser &parser, OperationState &result) {
    FlatSymbolRefAttr enumRef;
    llvm::SmallVector<OpAsmParser::UnresolvedOperand, 2> operands;
    Type type;
    if (parser.parseAttribute(enumRef, "enum", result.attributes) || parser.parseOperandList(operands) ||
        parser.parseOptionalAttrDict(result.attributes) || parser.parseColonType(type) ||
        parser.resolveOperands(operands, parser.getBuilder().getIndexType(), result.operands))
      return failure();
    result.addTypes(type);
    return success();
  }
  void print(OpAsmPrinter &p) {
    Operation *op = this->getOperation();
    p << ' ';
    p.printAttribute(op->getAttr("enum"));
    if (op->getNumOperands()) {
      p << ' ';
      p << op->getOperands();
    }
    p.printOptionalAttrDict(op->getAttrs(), {"enum"});
    p << " : " << op->getResult(0).getType();
  }
};

//===- the dialect --------------------------------------------------------------------------------------------------------===//

class HienumDialect : public Dialect {
public:
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(HienumDialect)
  explicit HienumDialect(MLIRContext *ctx) : Dialect(getDialectNamespace(), ctx, TypeID::get<HienumDialect>()) {
    addOperations<EnumOp, ValueOp, OrdinalOp, QueryOp<Q::IsChildOf>, QueryOp<Q::IsParentOf>, QueryOp<Q::IsDescendantOf>,
                  QueryOp<Q::IsStrictDescendantOf>, QueryOp<Q::IsAscendantOf>, QueryOp<Q::IsStrictAscendantOf>,
                  QueryOp<Q::HaveCommonAscendant>, QueryOp<Q::HaveStrictCommonAscendant>, QueryOp<Q::FirstCommonAscendantOf>,
                  QueryOp<Q::FirstStrictCommonAscendantOf>, QueryOp<Q::NumParents>, QueryOp<Q::NumChildren>,
                  QueryOp<Q::NumAscendants>, QueryOp<Q::NumDescendants>, QueryOp<Q::Size>, QueryOp<Q::ParentLinks>,
                  QueryOp<Q::AscendantLinks>, QueryOp<Q::Roots>, QueryOp<Q::MaxAscendants>>();
  }
  static constexpr llvm::StringLiteral getDialectNamespace() { return llvm::StringLiteral("hienum"); }
};

//===- the closure, and --hienum-evaluate ---------------------------------------------------------------------------------===//

// An enum's relation, computed from its parents alone: parents, children and strict ascendants by ordinal, each ascending.
struct Closure {
  llvm::SmallVector<llvm::SmallVector<uint32_t, 2>> parents, children, ascendants;
  llvm::SmallVector<uint32_t> descendantCount;
  llvm::DenseMap<StringAttr, uint32_t> ordinalOf;

  explicit Closure(EnumOp e) {
    Block &body = e->getRegion(0).front();
    size_t n = std::distance(body.begin(), body.end());
    parents.resize(n);
    children.resize(n);
    ascendants.resize(n);
    descendantCount.assign(n, 0);
    llvm::SmallVector<ValueOp> slot(n);
    for (Operation &op : body) {
      auto v = llvm::cast<ValueOp>(op);
      slot[v.getOrdinal()] = v;
      ordinalOf[v->getAttrOfType<StringAttr>("sym_name")] = v.getOrdinal();
    }
    for (size_t i = 0; i < n; ++i)
      for (Attribute a : slot[i].getParents())
        parents[i].push_back(ordinalOf.lookup(StringAttr::get(e->getContext(), llvm::cast<FlatSymbolRefAttr>(a).getValue())));
    // Parents have lower ordinals (the verifier's rule), so a parent's ascendants are complete before its children ask.
    for (size_t i = 0; i < n; ++i) {
      llvm::sort(parents[i]);
      auto &as = ascendants[i];
      for (uint32_t p : parents[i]) {
        children[p].push_back(i);
        as.push_back(p);
        as.append(ascendants[p].begin(), ascendants[p].end());
      }
      llvm::sort(as);
      as.erase(std::unique(as.begin(), as.end()), as.end());
      for (uint32_t a : as)
        ++descendantCount[a];
    }
  }
  size_t size() const { return parents.size(); }
  bool isStrictDescendantOf(uint32_t a, uint32_t b) const { return std::binary_search(ascendants[a].begin(), ascendants[a].end(), b); }
  bool isDescendantOf(uint32_t a, uint32_t b) const { return a == b || isStrictDescendantOf(a, b); }
  bool isChildOf(uint32_t a, uint32_t b) const { return std::binary_search(parents[a].begin(), parents[a].end(), b); }
  // The nearest common ascendant: the one with the highest ordinal (none descends from it), or -1.
  int64_t firstCommon(uint32_t a, uint32_t b, bool strict) const {
    if (!strict && isDescendantOf(b, a))
      return a;
    for (auto it = ascendants[a].rbegin(); it != ascendants[a].rend(); ++it)
      if (strict ? isStrictDescendantOf(b, *it) : isDescendantOf(b, *it))
        return *it;
    return -1;
  }
  int64_t answer(Q q, llvm::ArrayRef<uint32_t> x) const {
    switch (q) {
    case Q::IsChildOf: return isChildOf(x[0], x[1]);
    case Q::IsParentOf: return isChildOf(x[1], x[0]);
    case Q::IsDescendantOf: return isDescendantOf(x[0], x[1]);
    case Q::IsStrictDescendantOf: return isStrictDescendantOf(x[0], x[1]);
    case Q::IsAscendantOf: return isDescendantOf(x[1], x[0]);
    case Q::IsStrictAscendantOf: return isStrictDescendantOf(x[1], x[0]);
    case Q::HaveCommonAscendant: return firstCommon(x[0], x[1], false) >= 0;
    case Q::HaveStrictCommonAscendant: return firstCommon(x[0], x[1], true) >= 0;
    case Q::FirstCommonAscendantOf: return firstCommon(x[0], x[1], false);
    case Q::FirstStrictCommonAscendantOf: return firstCommon(x[0], x[1], true);
    case Q::NumParents: return parents[x[0]].size();
    case Q::NumChildren: return children[x[0]].size();
    case Q::NumAscendants: return ascendants[x[0]].size();
    case Q::NumDescendants: return descendantCount[x[0]];
    case Q::Size: return size();
    case Q::ParentLinks: return sumOf(parents);
    case Q::AscendantLinks: return sumOf(ascendants);
    case Q::Roots: return llvm::count_if(parents, [](auto &ps) { return ps.empty(); });
    case Q::MaxAscendants: {
      size_t m = 0;
      for (auto &as : ascendants)
        m = std::max(m, as.size());
      return m;
    }
    }
    return -1;
  }
  static int64_t sumOf(const llvm::SmallVector<llvm::SmallVector<uint32_t, 2>> &rel) {
    int64_t s = 0;
    for (auto &r : rel)
      s += r.size();
    return s;
  }
};

struct EvaluatePass : public PassWrapper<EvaluatePass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(EvaluatePass)
  llvm::StringRef getArgument() const final { return "hienum-evaluate"; }
  llvm::StringRef getDescription() const final {
    return "Compute each hienum.enum's closure and fold hienum.ordinal and every query over constants into arith.constant";
  }
  void getDependentDialects(DialectRegistry &registry) const override { registry.insert<arith::ArithDialect>(); }

  template <Q Which>
  void collect(Operation *op, llvm::SmallVectorImpl<std::pair<Operation *, Q>> &out) {
    if (llvm::isa<QueryOp<Which>>(op))
      out.push_back({op, Which});
  }

  void runOnOperation() override {
    ModuleOp module = getOperation();
    SymbolTableCollection symbols;
    llvm::DenseMap<Operation *, std::unique_ptr<Closure>> closures;
    auto closureOf = [&](EnumOp e) -> Closure & {
      auto &c = closures[e.getOperation()];
      if (!c)
        c = std::make_unique<Closure>(e);
      return *c;
    };
    OpBuilder b(&getContext());

    // hienum.ordinal: the enumerator's ordinal, as a constant
    llvm::SmallVector<OrdinalOp> ordinals;
    module.walk([&](OrdinalOp op) { ordinals.push_back(op); });
    for (OrdinalOp op : ordinals) {
      auto e = symbols.lookupNearestSymbolFrom<EnumOp>(op, FlatSymbolRefAttr::get(op.getRef().getRootReference()));
      auto v = e ? symbols.lookupSymbolIn<ValueOp>(e, op.getRef().getLeafReference()) : ValueOp();
      if (!v) {
        op.emitOpError("names ") << op.getRef() << ", which is not an enumerator";
        return signalPassFailure();
      }
      b.setInsertionPoint(op);
      op->getResult(0).replaceAllUsesWith(arith::ConstantIndexOp::create(b, op.getLoc(), v.getOrdinal()));
      op->erase();
    }

    // the queries
    llvm::SmallVector<std::pair<Operation *, Q>> queries;
    module.walk([&](Operation *op) {
      collect<Q::IsChildOf>(op, queries); collect<Q::IsParentOf>(op, queries); collect<Q::IsDescendantOf>(op, queries);
      collect<Q::IsStrictDescendantOf>(op, queries); collect<Q::IsAscendantOf>(op, queries);
      collect<Q::IsStrictAscendantOf>(op, queries); collect<Q::HaveCommonAscendant>(op, queries);
      collect<Q::HaveStrictCommonAscendant>(op, queries); collect<Q::FirstCommonAscendantOf>(op, queries);
      collect<Q::FirstStrictCommonAscendantOf>(op, queries); collect<Q::NumParents>(op, queries);
      collect<Q::NumChildren>(op, queries); collect<Q::NumAscendants>(op, queries); collect<Q::NumDescendants>(op, queries);
      collect<Q::Size>(op, queries); collect<Q::ParentLinks>(op, queries); collect<Q::AscendantLinks>(op, queries);
      collect<Q::Roots>(op, queries); collect<Q::MaxAscendants>(op, queries);
    });
    for (auto [op, q] : queries) {
      auto e = symbols.lookupNearestSymbolFrom<EnumOp>(op, op->getAttrOfType<FlatSymbolRefAttr>("enum"));
      if (!e) {
        op->emitOpError("names ") << op->getAttr("enum") << ", which is not a hienum.enum";
        return signalPassFailure();
      }
      Closure &c = closureOf(e);
      llvm::SmallVector<uint32_t, 2> args;
      for (Value v : op->getOperands()) {
        APInt k;
        if (!matchPattern(v, m_ConstantInt(&k)))
          break;
        if (k.getZExtValue() >= c.size()) {
          op->emitOpError("is given ordinal ") << k.getZExtValue() << ", past the enum's " << c.size() << " enumerators";
          return signalPassFailure();
        }
        args.push_back(k.getZExtValue());
      }
      if (args.size() != op->getNumOperands()) {
        op->emitWarning("left as it is: an operand is not a constant enumerator");
        continue;
      }
      int64_t r = c.answer(q, args);
      Type t = op->getResult(0).getType();
      b.setInsertionPoint(op);
      auto cst = arith::ConstantOp::create(b, op->getLoc(), llvm::cast<TypedAttr>(b.getIntegerAttr(t, r)));
      op->getResult(0).replaceAllUsesWith(cst.getResult());
      op->erase();
    }
  }
};

} // namespace hienum

int main(int argc, char **argv) {
  DialectRegistry registry;
  registry.insert<func::FuncDialect, arith::ArithDialect, hienum::HienumDialect>();
  PassRegistration<hienum::EvaluatePass>();
  registerCanonicalizerPass();
  registerCSEPass();
  return asMainReturnCode(MlirOptMain(argc, argv, "hienum-opt: the hierarchical-enum test dialect", registry));
}

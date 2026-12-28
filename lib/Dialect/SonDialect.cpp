//===- SonDialect.cpp - The son dialect, nix-defer and son-mint ------------===//

#include "NixDialect/Son.h"
#include "NixDialect/Kir.h"

#include "mlir/IR/Builders.h"
#include "mlir/IR/DialectImplementation.h"
#include "llvm/ADT/BitVector.h"
#include "llvm/ADT/DenseSet.h"
#include "llvm/ADT/SmallString.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/IR/IRMapping.h"
#include "mlir/Interfaces/ControlFlowInterfaces.h"
#include "mlir/Pass/Pass.h"
#include "mlir/Transforms/RegionUtils.h"
#include "llvm/Support/JSON.h"

#include "Composite/CursorLowering.h"
#include "Composite/Mutable.h"
#include "Composite/TrikeShed.h"
#include "Composite/Vocab.h"
#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/Dialect/MemRef/IR/MemRef.h"
#include "mlir/Transforms/DialectConversion.h"

#include "NixDialect/SonDialect.cpp.inc"

using mlir::nix::parseNixValues; // son.defer prints its captures as the nix ops print their operands
using mlir::nix::printNixValues;

/// son.defer's result: a Nix function, written as nothing, or any other type after `->` (a kir row's lambda type).
static mlir::ParseResult parseSonResult(mlir::OpAsmParser &p, mlir::Type &t) {
  if (succeeded(p.parseOptionalArrow())) return p.parseType(t);
  t = mlir::nix::fnType(p.getContext());
  return mlir::success();
}
static void printSonResult(mlir::OpAsmPrinter &p, mlir::Operation *, mlir::Type t) {
  if (mlir::nix::isFnType(t)) return;
  p << "-> "; // the format has written the space before it
  p.printType(t);
}

#include "NixDialect/SonEnums.cpp.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/SonTypes.cpp.inc"

#define GET_OP_CLASSES
#include "NixDialect/Son.cpp.inc"

namespace mlir::son {

namespace {
/// The kind of a node of a son graph (Son.td's NodeKind; TrikeShed.td's SonNodeCol::Kind).
int32_t nodeKind(Operation *op) {
  if (isa<StartOp>(op)) return int32_t(NodeKind::Start);
  if (isa<XCtrlOp>(op)) return int32_t(NodeKind::XCtrl);
  if (isa<IfOp>(op)) return int32_t(NodeKind::If);
  if (isa<RegionOp>(op)) return int32_t(NodeKind::Region);
  if (isa<LoopOp>(op)) return int32_t(NodeKind::Loop);
  if (isa<PhiOp>(op)) return int32_t(NodeKind::Phi);
  if (isa<ReturnOp>(op)) return int32_t(NodeKind::Return);
  if (isa<EffectOp>(op)) return int32_t(NodeKind::Effect);
  return int32_t(NodeKind::Data);
}

/// `data` as a constant of the module, seen as a series' buffer.
Value constant(ConversionPatternRewriter &rw, Operation *op, DenseElementsAttr data, StringRef prefix) {
  auto module = op->getParentOfType<ModuleOp>();
  auto type = MemRefType::get(data.getType().getShape(), data.getElementType());
  unsigned k = 0;
  auto name = SymbolTable::generateSymbolName<64>(prefix, [&](StringRef n) { return module.lookupSymbol(n) != nullptr; }, k);
  {
    OpBuilder::InsertionGuard g(rw);
    rw.setInsertionPointToStart(module.getBody());
    memref::GlobalOp::create(rw, module.getLoc(), name, rw.getStringAttr("private"), type, data, /*constant=*/true, IntegerAttr());
  }
  Value whole = memref::GetGlobalOp::create(rw, op->getLoc(), type, name);
  return memref::CastOp::create(rw, op->getLoc(), composite::seriesBuffer(data.getElementType()), whole);
}

/// son.graph: the nodes' three columns (kind, inputs, users) and the edges (from, to) as constants of the module.
struct GraphLowering : OpConversionPattern<GraphOp> {
  using OpConversionPattern<GraphOp>::OpConversionPattern;
  LogicalResult matchAndRewrite(GraphOp op, OpAdaptor a, ConversionPatternRewriter &rw) const override {
    auto fun = SymbolTable::lookupNearestSymbolFrom<FunOp>(op, op.getFunAttr());
    if (!fun) return failure();
    SmallVector<Operation *> nodes;
    llvm::DenseMap<Operation *, int32_t> index;
    std::function<void(Region &)> add = [&](Region &r) {
      for (Block &blk : r)
        for (Operation &o : blk) {
          index[&o] = int32_t(nodes.size());
          nodes.push_back(&o);
          for (Region &child : o.getRegions()) add(child);
        }
    };
    add(fun.getGraph());
    SmallVector<int32_t> kinds, inputs;
    SmallVector<int32_t> from, to;
    for (Operation *node : nodes) {
      kinds.push_back(nodeKind(node));
      inputs.push_back(int32_t(node->getNumOperands()));
    }
    SmallVector<int32_t> users(nodes.size(), 0);
    for (auto [i, node] : llvm::enumerate(nodes)) {
      for (Value operand : node->getOperands()) {
        Operation *def = operand.getDefiningOp();
        if (!def) continue;
        auto it = index.find(def);
        if (it == index.end()) continue;
        from.push_back(it->second);
        to.push_back(int32_t(i));
        users[it->second]++;
      }
    }
    auto i32 = rw.getI32Type();
    auto shaped = [&](size_t n) { return RankedTensorType::get({int64_t(n)}, i32); };
    auto data = [&](const SmallVector<int32_t> &xs) { return DenseElementsAttr::get(shaped(xs.size()), ArrayRef<int32_t>(xs)); };
    Value kindCol = constant(rw, op, data(kinds), "son_graph_kind");
    Value inputCol = constant(rw, op, data(inputs), "son_graph_inputs");
    Value userCol = constant(rw, op, data(users), "son_graph_users");
    Value fromCol = constant(rw, op, data(from), "son_graph_from");
    Value toCol = constant(rw, op, data(to), "son_graph_to");
    SmallVector<SmallVector<Value>> results{{kindCol, inputCol, userCol}, {fromCol}, {toCol}};
    rw.replaceOpWithMultiple(op, std::move(results));
    return success();
  }
};

struct SonCursorLowering : composite::CursorLoweringInterface {
  using CursorLoweringInterface::CursorLoweringInterface;
  void populateCursorLowering(const TypeConverter &types, RewritePatternSet &patterns, ConversionTarget &target) const override {
    patterns.add<GraphLowering>(types, patterns.getContext());
    target.addIllegalOp<GraphOp>();
  }
};
} // namespace

void SonDialect::initialize() {
  addTypes<
#define GET_TYPEDEF_LIST
#include "NixDialect/SonTypes.cpp.inc"
      >();
  addOperations<
#define GET_OP_LIST
#include "NixDialect/Son.cpp.inc"
      >();
  addInterfaces<SonCursorLowering>();
}

/// A son.fun as TrikeShed's cursor of its nodes (SonNodeCol: kind, inputs, users) and its edge series (from, to).
LogicalResult GraphOp::verify() {
  if (!SymbolTable::lookupNearestSymbolFrom<FunOp>(*this, getFunAttr()))
    return emitOpError("projects a son.fun: ") << getFunAttr() << " is no son.fun of this module";
  auto cursor = dyn_cast<composite::CursorType>(getNodes().getType());
  if (!cursor || cursor.getSchema().getValue() != "SonNode" || cursor.getColumns().size() != 3 ||
      !llvm::all_of(cursor.getColumns(), [](Type t) { return t.isSignlessInteger(32); }))
    return emitOpError("gives the nodes as !trikeshed.cursor<\"SonNode\", [i32, i32, i32]>");
  auto isI32Series = [](Type t) { auto s = dyn_cast<composite::SeriesType>(t); return s && s.getElement().isSignlessInteger(32); };
  if (!isI32Series(getFrom().getType()) || !isI32Series(getTo().getType()))
    return emitOpError("gives the edges as two !trikeshed.series<i32>");
  return success();
}

RegionKind BodyOp::getRegionKind(unsigned) { return RegionKind::Graph; }

/// The first demand entering the body, or none proven. Do not skip a constant or a branch: unlike MustForce,
/// a later operand is not safe to move before the first, even on a path that will throw or diverge.
static int64_t firstDemand(BodyOp body) {
  if (auto lam = dyn_cast_or_null<DictionaryAttr>(body.getLambda()); lam && lam.get("formals")) return body.getCaptures();
  Block &b = body.getBody().front();
  auto ret = b.empty() ? nix::ReturnOp() : dyn_cast<nix::ReturnOp>(b.back());
  if (!ret) return -1;
  auto *core = body.getContext()->getLoadedDialect<nix::NixDialect>();
  Value v = ret.getValue();
  for (unsigned fuel = 4096; fuel; --fuel) { // graph-region cycles yield no order certificate
    if (auto arg = dyn_cast<BlockArgument>(v)) return arg.getOwner() == &b ? int64_t(arg.getArgNumber()) : -1;
    Operation *o = v.getDefiningOp();
    if (!o || o->getBlock() != &b) break;
    // These ops evaluate the selected operand before type checks, effects or any other force.
    unsigned first = 0;
    if (isa<nix::UpdateOp>(o)) first = 2;
    else if (isa<nix::IfOp, nix::AssertOp, nix::NotOp, nix::AndOp, nix::OrOp, nix::ImplOp, nix::EqOp, nix::NeqOp,
                 nix::ConcatListsOp, nix::ConcatStringsOp, nix::InterpolateOp, nix::SelectOp, nix::HasAttrOp,
                 nix::FormalOp, nix::WithVarOp, nix::ApplyOp>(o)) first = 1;
    else if (const auto *prim = core ? core->primOf(o) : nullptr; prim && o->getNumOperands() == prim->arity)
      first = core->modesOf(o->getName()).first; // 'nix.first', not the unordered 'nix.strict' mask
    if (!first || first > o->getNumOperands()) break;
    v = o->getOperand(first - 1);
  }
  return -1;
}

LogicalResult BodyOp::verify() {
  Block &entry = getBody().front();
  if (getOrigin()) { // a kir row: the captures, then the lambda's parameters, each of its own type
    auto lam = dyn_cast<DictionaryAttr>(getLambda());
    auto ft = lam ? dyn_cast_or_null<TypeAttr>(lam.get("function_type")) : TypeAttr();
    auto fn = ft ? dyn_cast<FunctionType>(ft.getValue()) : FunctionType();
    if (!fn) return emitOpError("of origin ") << *getOrigin() << " holds no function_type in `lambda`";
    if (entry.getNumArguments() != getCaptures() + fn.getNumInputs())
      return emitOpError("takes its captures and then the lambda's parameters: ") << getCaptures() + fn.getNumInputs() << " block arguments";
    return success();
  }
  if (entry.getNumArguments() != getCaptures() + 1)
    return emitOpError("takes its captures and then the lambda's argument: ") << getCaptures() + 1 << " block arguments";
  for (BlockArgument a : entry.getArguments())
    if (!isa<nix::ValueType>(a.getType()))
      return emitOpError("takes only !nix.value arguments");
  if (auto first = getFirstDemandAttr(); first && first.getInt() != firstDemand(*this))
    return emitOpError("first_demand does not name the first forced block argument");
  return success();
}

LogicalResult DeferOp::verifySymbolUses(SymbolTableCollection &symbols) {
  // From the module: a defer inside a body sits in the pool's own symbol table, and the reference starts at the pool.
  auto body = dyn_cast_or_null<BodyOp>(symbols.lookupSymbolIn((*this)->getParentOfType<ModuleOp>(), getRowAttr()));
  if (!body)
    return emitOpError("refers to ") << getRowAttr() << ", which is no son.body";
  if (body.getCaptures() != getCaptures().size())
    return emitOpError("binds ") << getCaptures().size() << " captures, the body takes " << body.getCaptures();
  return success();
}

namespace {
/// The values of a frame forced on every path on which its call returns: the schedule's half of the frame's lifecycle, read
/// by son.release (Son.td).  The return value is forced (the call returns it in weak head normal form), and forcing a value
/// forces, every time, the operands its op always forces:
///   nix.if        its condition, and what both of its arms force (one of them runs);
///   nix.assert    its condition and its body;            nix.not, nix.formal   their operand (a formal, the argument set);
///   nix.and/or/impl  the left side (the right only when it decides);
///   nix.eq/neq, nix.update, nix.concat_lists  both sides;   nix.concat_strings, nix.interpolate  every part;
///   nix.select, nix.has_attr  the base, and the first key when it is computed;   nix.with_var  the innermost scope;
///   nix.attrs     every computed name;                    nix.apply  the callee, and its first argument when the callee is a
///                 son.defer of this frame whose lambda takes an attribute pattern or whose body forces its argument;
///   a primop      applied to all its arguments: every operand of a nix.strict one, else its nix.first one (NixPrims.irdl.mlir).
/// A list, an attribute's value, an argument of an apply or a primop, a defer's capture: none (they are cells).  A primop that
/// never returns (throw, abort) forces everything, since no path through it returns.  A block argument is the caller's.
/// The set is an under-approximation: a cycle of forcing is cut (it never returns: infinite recursion), and a block too big
/// for the bit sets gets the return value alone.
struct MustForce {
  /// `may`: the values forced on some path that returns instead (the arms of an if joined, both sides of and/or/impl).
  MustForce(Block &block, nix::NixDialect *nixd, llvm::DenseMap<Operation *, bool> *argStrict = nullptr, bool may = false)
      : nixd(nixd), argStrict(argStrict), may(may) {
    for (BlockArgument a : block.getArguments()) if (index.try_emplace(a, index.size()).second) values.append(a);
    for (Operation &o : block)
      for (Value r : o.getResults()) if (index.try_emplace(r, index.size()).second) values.append(r);
    memo.resize(index.size());
    state.assign(index.size(), 0);
    if (block.empty()) return;
    Operation &term = block.back(); // a nix.return, or any grammar's one-value return (ReturnLike)
    if (!isa<nix::ReturnOp>(term) && !(term.hasTrait<OpTrait::ReturnLike>() && term.getNumOperands() == 1)) return;
    Value ret = term.getOperand(0);
    auto it = index.find(ret);
    if (it == index.end()) return;
    if (!of(it->second, 0)) { never = true; return; } // the body never returns: nothing is released
    forcedSet = *memo[it->second];
  }
  /// v is computed when the call returns, on every path that returns.
  bool forced(Value v) const {
    if (never) return true;
    auto it = index.find(v);
    return it != index.end() && forcedSet.size() > it->second && forcedSet.test(it->second);
  }
  /// No path of the body returns (every one throws).
  bool neverReturns() const { return never; }

  nix::NixDialect *nixd;
  llvm::DenseMap<Operation *, bool> *argStrict; // per son.body: forces its argument (memo, shared across bodies)
  bool may;
  llvm::DenseMap<Value, unsigned> index;
  composite::MutableSeries<Value> values; // by index
  composite::MutableSeries<composite::Maybe<llvm::BitVector>> memo; // done: nothing when forcing it never returns
  composite::MutableSeries<uint8_t> state; // 0 not seen, 1 being computed (a cycle), 2 done
  llvm::BitVector forcedSet;
  bool never = false;
  size_t bits = 0;
  static constexpr size_t kBitBudget = size_t(1) << 26; // 8 MB of sets for one frame

  /// The set forced when value i is, or null when forcing it never returns (it throws on every path).
  const llvm::BitVector *of(unsigned i, unsigned depth) {
    if (state[i] == 2) return memo[i] ? &*memo[i] : nullptr;
    llvm::BitVector self(index.size());
    self.set(i);
    if (state[i] == 1 || depth > 4096 || bits + index.size() > kBitBudget) return keep(i, std::move(self), false, state[i] == 1);
    state[i] = 1;
    Value v = values[i];
    SmallVector<Value, 4> must, alts;
    bool throws = false;
    if (Operation *op = v.getDefiningOp()) demands(op, must, alts, throws);
    if (throws) return keep(i, std::move(self), true);
    for (Value m : must) {
      auto it = index.find(m);
      if (it == index.end()) continue;
      const llvm::BitVector *d = of(it->second, depth + 1);
      if (!d) return keep(i, std::move(self), true);
      self |= *d;
    }
    if (!alts.empty()) {
      composite::Maybe<llvm::BitVector> meet; // what every arm that returns forces (`may`: some arm)
      for (Value a : alts) {
        auto it = index.find(a);
        if (it == index.end()) { // an arm from outside the frame: it forces nothing of it
          if (!may) { meet = llvm::BitVector(index.size()); break; }
          if (!meet) meet = llvm::BitVector(index.size());
          continue;
        }
        const llvm::BitVector *d = of(it->second, depth + 1);
        if (!d) continue; // this arm never returns
        if (!meet) meet = *d;
        else if (may) *meet |= *d;
        else *meet &= *d;
      }
      if (!meet) return keep(i, std::move(self), true); // no arm returns
      self |= *meet;
    }
    return keep(i, std::move(self), false);
  }
  const llvm::BitVector *keep(unsigned i, llvm::BitVector set, bool throws, bool cycle = false) {
    if (cycle) { // the value is being computed below us: what is known of it so far is itself (not memoized)
      scratch.append(std::move(set));
      return &scratch.back();
    }
    bits += set.size();
    state[i] = 2;
    if (throws) return nullptr;
    memo[i] = std::move(set);
    return &*memo[i];
  }
  composite::MutableSeries<llvm::BitVector, composite::Chunked<llvm::BitVector>> scratch; // its cells never move: of() hands out their addresses

  void demands(Operation *op, SmallVectorImpl<Value> &must, SmallVectorImpl<Value> &alts, bool &throws) {
    auto firstKey = [](auto path, ValueRange keys, SmallVectorImpl<Value> &out) { // a computed first name: its key
      if (!path.empty() && !keys.empty() && path.front().isNull()) out.push_back(keys.front());
    };
    if (auto d = dyn_cast<SonDemandOpInterface>(op)) { d.demands(must, alts, throws, may); return; } // any grammar's op
    if (auto o = dyn_cast<nix::IfOp>(op)) { must.push_back(o.getCond()); alts.push_back(o.getThenValue()); alts.push_back(o.getElseValue()); }
    else if (auto o = dyn_cast<nix::AssertOp>(op)) { must.push_back(o.getCond()); must.push_back(o.getBody()); }
    else if (isa<nix::NotOp>(op)) must.push_back(op->getOperand(0));
    else if (isa<nix::AndOp, nix::OrOp, nix::ImplOp>(op)) { must.push_back(op->getOperand(0)); if (may) must.push_back(op->getOperand(1)); }
    else if (isa<nix::EqOp, nix::NeqOp, nix::UpdateOp, nix::ConcatListsOp>(op)) { must.push_back(op->getOperand(0)); must.push_back(op->getOperand(1)); }
    else if (isa<nix::ConcatStringsOp, nix::InterpolateOp>(op)) must.append(op->operand_begin(), op->operand_end());
    else if (auto o = dyn_cast<nix::SelectOp>(op)) { must.push_back(o.getBase()); firstKey(o.getPath(), o.getDynKeys(), must); }
    else if (auto o = dyn_cast<nix::HasAttrOp>(op)) { must.push_back(o.getBase()); firstKey(o.getPath(), o.getDynKeys(), must); }
    else if (auto o = dyn_cast<nix::FormalOp>(op)) must.push_back(o.getArg());
    else if (auto o = dyn_cast<nix::WithVarOp>(op)) { if (!o.getScopes().empty()) must.push_back(o.getScopes().front()); }
    else if (auto o = dyn_cast<nix::AttrsOp>(op)) must.append(o.getDynNames().begin(), o.getDynNames().end());
    else if (auto o = dyn_cast<nix::ApplyOp>(op)) {
      must.push_back(o.getCallee());
      if (!o.getArgs().empty() && calleeForcesArg(o.getCallee())) must.push_back(o.getArgs().front());
    } else if (const auto *prim = nixd ? nixd->primOf(op) : nullptr) {
      if (prim->key == "throw" || prim->key == "abort") { throws = true; return; }
      if (prim->key == "__tryEval") return; // catches: its operand's throwing returns, and a cell that threw stays unforced
      if (op->getNumOperands() != prim->arity) return; // a partial application forces nothing
      auto modes = nixd->modesOf(op->getName());
      for (unsigned k = 0; k < op->getNumOperands(); ++k)
        if ((modes.strict >> k) & 1) must.push_back(op->getOperand(k));
      if (modes.first && modes.first <= op->getNumOperands() && !((modes.strict >> (modes.first - 1)) & 1))
        must.push_back(op->getOperand(modes.first - 1));
    }
  }

  /// The callee is a lambda of this frame -- a son.defer, or a nix.lambda with its body -- and calling it forces the
  /// argument: it takes an attribute pattern (a call checks the set's names, which forces it), or its body forces the
  /// argument on every path that returns.
  bool calleeForcesArg(Value callee) {
    if (!argStrict) return false;
    Operation *key = nullptr;
    Block *body = nullptr;
    bool pattern = false;
    if (auto defer = callee.getDefiningOp<DeferOp>()) {
      auto module = defer->getParentOfType<ModuleOp>(); // the row is named from the module, as DeferOp verifies it
      auto row = module ? dyn_cast_or_null<BodyOp>(SymbolTable::lookupSymbolIn(module, defer.getRowAttr())) : BodyOp();
      if (!row || row.getBody().empty()) return false;
      key = row;
      body = &row.getBody().front();
      auto props = dyn_cast_or_null<DictionaryAttr>(row.getLambda());
      pattern = props && props.get("formals");
    } else if (auto lam = callee.getDefiningOp<nix::LambdaOp>()) {
      key = lam;
      pattern = bool(lam.getFormals());
      if (!lam.getBody().empty() && !lam.getBody().front().empty()) body = &lam.getBody().front();
      else if (!pattern) return false; // a deferred shell: its body is not minted yet
    } else {
      return false;
    }
    if (auto it = argStrict->find(key); it != argStrict->end()) return it->second;
    (*argStrict)[key] = false; // a body that calls itself: not known yet, so not strict
    bool strict = pattern;
    if (!strict && body) {
      MustForce inner(*body, nixd, argStrict);
      strict = inner.forced(body->getArgument(body->getNumArguments() - 1));
    }
    (*argStrict)[key] = strict;
    return strict;
  }
};

/// What a frame's cells can read when the call returns (son.release, Son.td).  A cell is an op result passed on without
/// forcing: an operand nix-truffle reads with `lazy` (graal/, Nodes.kt) -- a list's elements, an attribute set's values
/// (static and dynamic; not the dynamic names), an apply's arguments (not the callee), a defer's captures, every operand of a
/// primop -- or a value used inside a lambda not deferred yet, which captures it.  An argument passed on is the caller's cell,
/// as it came, and holds no frame.  A cell forced on every path that returns (MustForce) is a value by then and reads nothing:
/// the cells are the others, and their closure over operands, followed through the operands not forced either (a forced one
/// is kept as the value it is).  In the frame's order: arguments, results.  The Graal arm's keep set at a return is a subset:
/// it starts from the cells still unforced, and stops at a slot forced.
SmallVector<Value> frameReads(Block &block, nix::NixDialect *nixd) {
  llvm::DenseMap<Operation *, bool> argStrict;
  MustForce must(block, nixd, &argStrict);
  SmallVector<Value> work;
  auto pass = [&](ValueRange vs) {
    for (Value v : vs)
      if (isa<OpResult>(v) && v.getParentBlock() == &block && !must.forced(v)) work.push_back(v);
  };
  for (Operation &o : block) {
    if (auto r = dyn_cast<SonRetainOpInterface>(o)) { SmallVector<Value> retained; r.retained(retained); pass(retained); } // any grammar's op
    else if (auto list = dyn_cast<nix::ListOp>(o)) pass(list.getElements());
    else if (auto attrs = dyn_cast<nix::AttrsOp>(o)) { pass(attrs.getValues()); pass(attrs.getDynValues()); }
    else if (auto apply = dyn_cast<nix::ApplyOp>(o)) pass(apply.getArgs());
    else if (auto defer = dyn_cast<DeferOp>(o)) pass(defer.getCaptures());
    else if (nixd && nixd->primOf(&o)) pass(o.getOperands());
    for (Region &r : o.getRegions()) r.walk([&](Operation *inner) { pass(inner->getOperands()); });
  }
  llvm::DenseSet<Value> kept;
  while (!work.empty()) {
    Value v = work.pop_back_val();
    if (v.getParentBlock() != &block || !kept.insert(v).second) continue;
    if (must.forced(v)) continue; // computed by the return: kept as its value, its operands not needed again
    if (Operation *def = v.getDefiningOp()) for (Value u : def->getOperands()) work.push_back(u);
  }
  SmallVector<Value> ordered;
  for (BlockArgument a : block.getArguments()) if (kept.contains(a)) ordered.push_back(a);
  for (Operation &o : block) for (Value r : o.getResults()) if (kept.contains(r)) ordered.push_back(r);
  return ordered;
}
} // namespace

ForcedOnReturn forcedOnReturn(Block &block, nix::NixDialect *nixd, bool may) {
  llvm::DenseMap<Operation *, bool> argStrict;
  MustForce must(block, nixd, &argStrict, may);
  ForcedOnReturn out;
  out.never = must.neverReturns();
  if (!out.never) {
    for (BlockArgument a : block.getArguments()) if (must.forced(a)) out.forced.insert(a);
    for (Operation &o : block) for (Value r : o.getResults()) if (must.forced(r)) out.forced.insert(r);
  }
  return out;
}

LogicalResult ReleaseOp::verify() {
  for (Operation *o = getOperation()->getPrevNode(); o; o = o->getPrevNode())
    if (isa<ReleaseOp>(o)) return emitOpError("follows another in its frame: a frame is released once");
  llvm::DenseSet<Value> kept;
  kept.insert(getKept().begin(), getKept().end());
  for (Value v : frameReads(*getOperation()->getBlock(), getContext()->getLoadedDialect<nix::NixDialect>()))
    if (!kept.contains(v)) {
      InFlightDiagnostic d = emitOpError("releases a value a cell passed on can still read");
      d.attachNote(v.getLoc()) << "this value";
      return d;
    }
  return success();
}

namespace {
constexpr StringLiteral kPool = "bodies";

/// The module's pool, made at its end when there is none.
PoolOp poolOf(ModuleOp module) {
  if (auto pool = module.lookupSymbol<PoolOp>(kPool))
    return pool;
  OpBuilder b = OpBuilder::atBlockEnd(module.getBody());
  PoolOp pool = PoolOp::create(b, module.getLoc(), b.getStringAttr(kPool));
  pool.getRows().emplaceBlock();
  return pool;
}

struct NixDeferPass : PassWrapper<NixDeferPass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(NixDeferPass)
  StringRef getArgument() const override { return "nix-defer"; }
  StringRef getDescription() const override { return "Move each nix.lambda body to a son.pool row; the lambda becomes son.defer"; }
  void getDependentDialects(DialectRegistry &registry) const override { registry.insert<SonDialect>(); }

  void runOnOperation() override {
    ModuleOp module = getOperation();
    SmallVector<nix::LambdaOp> lambdas;
    module.walk([&](nix::LambdaOp l) { lambdas.push_back(l); }); // outer before inner: process in reverse
    if (lambdas.empty())
      return;
    PoolOp pool = poolOf(module);
    unsigned row = pool.getRows().front().getOperations().size();
    for (nix::LambdaOp lambda : llvm::reverse(lambdas)) {
      if (lambda.getBody().empty())
        continue; // a deferred shell of the evaluator: no body to move
      Region &body = lambda.getBody();
      SetVector<Value> captured;
      getUsedValuesDefinedAbove(body, captured);

      OpBuilder b = OpBuilder::atBlockEnd(&pool.getRows().front());
      Attribute props = lambda->getPropertiesAsAttribute();
      unsigned thisRow = row++;
      llvm::SmallString<16> nameBuf;
      (llvm::Twine("row") + llvm::Twine(thisRow)).toVector(nameBuf);
      llvm::StringRef name(nameBuf);
      auto bodyOp = BodyOp::create(b, lambda.getLoc(), name, captured.size(), props, false, {}, /*first_demand=*/{}, /*origin=*/{});
      Type value = nix::ValueType::get(&getContext());
      SmallVector<Type> types(captured.size() + 1, value);
      SmallVector<Location> locs(captured.size() + 1, lambda.getLoc());
      Block *entry = &bodyOp.getBody().emplaceBlock();
      entry->addArguments(types, locs);

      Block &old = body.front();
      old.getArgument(0).replaceAllUsesWith(entry->getArgument(captured.size()));
      for (auto [i, c] : llvm::enumerate(captured)) {
        Value capture = c;
        capture.replaceUsesWithIf(entry->getArgument(i), [&](OpOperand &use) { return body.isAncestor(use.getOwner()->getParentRegion()); });
      }
      entry->getOperations().splice(entry->end(), old.getOperations());

      OpBuilder at(lambda);
      auto ref = SymbolRefAttr::get(&getContext(), kPool, {FlatSymbolRefAttr::get(&getContext(), name)});
      auto defer = DeferOp::create(at, lambda.getLoc(), lambda.getType(), ref, captured.getArrayRef());
      lambda.getResult().replaceAllUsesWith(defer);
      lambda.erase();
    }
  }
};

/// kir-defer: Stage 0 of kir's sea of nodes, the identity schedule.  Each kir.lambda body becomes a son.pool row closed over
/// what it reads of the enclosing function (the captures, in first-use order), and the lambda a son.defer of the row; nothing
/// is reordered, removed or added, and son-mint restores the module.  A lambda with a non-local return (a kir.return naming an
/// enclosing function: a lambda an inline function takes) returns from its caller's frame, so it stays where it is.
struct KirDeferPass : PassWrapper<KirDeferPass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(KirDeferPass)
  StringRef getArgument() const override { return "kir-defer"; }
  StringRef getDescription() const override { return "Move each kir.lambda body to a son.pool row; the lambda becomes son.defer"; }
  void getDependentDialects(DialectRegistry &registry) const override { registry.insert<SonDialect>(); }

  void runOnOperation() override {
    ModuleOp module = getOperation();
    SmallVector<kir::LambdaOp> lambdas;
    module.walk([&](kir::LambdaOp l) {
      bool nonLocal = false;
      l.getBody().walk([&](kir::ReturnOp r) { if (r.getTarget()) nonLocal = true; });
      if (!nonLocal) lambdas.push_back(l);
    });
    if (lambdas.empty())
      return;
    PoolOp pool = poolOf(module);
    unsigned row = pool.getRows().front().getOperations().size();
    for (kir::LambdaOp lambda : llvm::reverse(lambdas)) { // inner before outer: an outer body takes the inner defer along
      Region &body = lambda.getBody();
      SetVector<Value> captured;
      getUsedValuesDefinedAbove(body, captured);
      OpBuilder b = OpBuilder::atBlockEnd(&pool.getRows().front());
      llvm::SmallString<16> nameBuf;
      (llvm::Twine("row") + llvm::Twine(row++)).toVector(nameBuf);
      auto bodyOp = BodyOp::create(b, lambda.getLoc(), StringRef(nameBuf), captured.size(), lambda->getPropertiesAsAttribute(), false, {},
                                   /*first_demand=*/{}, b.getStringAttr(kir::LambdaOp::getOperationName()));
      Block *entry = &bodyOp.getBody().emplaceBlock();
      for (Value c : captured) entry->addArgument(c.getType(), c.getLoc());
      Block &old = body.front();
      for (BlockArgument a : old.getArguments()) a.replaceAllUsesWith(entry->addArgument(a.getType(), a.getLoc()));
      for (auto [i, c] : llvm::enumerate(captured))
        Value(c).replaceUsesWithIf(entry->getArgument(i), [&](OpOperand &use) { return body.isAncestor(use.getOwner()->getParentRegion()); });
      entry->getOperations().splice(entry->end(), old.getOperations());
      OpBuilder at(lambda);
      auto ref = SymbolRefAttr::get(&getContext(), kPool, {FlatSymbolRefAttr::get(&getContext(), StringRef(nameBuf))});
      auto defer = DeferOp::create(at, lambda.getLoc(), lambda.getType(), ref, captured.getArrayRef());
      lambda.getResult().replaceAllUsesWith(defer.getResult());
      lambda.erase();
    }
  }
};

/// kir-suspend-live: stage 1 of kir's ladder (lifecycle and async).  Before each kir.call marked `suspend`, a son.live of
/// the values defined above it that the coroutine still needs on resume: a use after the call in program order, or any
/// use inside a kir.while that holds the call but not the definition (the next iteration).  The call's own operands and
/// result are not among them unless used again.
struct KirSuspendLivePass : PassWrapper<KirSuspendLivePass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(KirSuspendLivePass)
  StringRef getArgument() const override { return "kir-suspend-live"; }
  StringRef getDescription() const override { return "Before each suspending kir.call, a son.live of the values live when it resumes"; }
  void getDependentDialects(DialectRegistry &registry) const override { registry.insert<SonDialect>(); }
  /// whether use `u` runs after `call` (u not an ancestor of call): their ancestors in the innermost block holding both
  static bool after(Operation *call, Operation *u) {
    for (Block *b = call->getBlock(); b; b = b->getParentOp() ? b->getParentOp()->getBlock() : nullptr) {
      Operation *cu = b->findAncestorOpInBlock(*u);
      if (!cu) continue;
      Operation *cc = b->findAncestorOpInBlock(*call);
      if (cu == cc) return false; // u is an ancestor of call, or they part below: handled at the inner block
      return cc->isBeforeInBlock(cu);
    }
    return false;
  }
  void runOnOperation() override {
    SmallVector<kir::CallOp> calls;
    getOperation().walk([&](kir::CallOp c) { if (c->hasAttr("suspend")) calls.push_back(c); });
    for (kir::CallOp call : calls) {
      SetVector<Value> live;
      // candidates: block arguments and results of ops before the call, in each enclosing block
      auto consider = [&](Value v) {
        for (OpOperand &use : v.getUses()) {
          Operation *u = use.getOwner();
          if (u == call.getOperation()) continue;
          if (after(call, u)) { live.insert(v); return; }
          for (Operation *w = call->getParentOp(); w; w = w->getParentOp()) {
            if (w->isAncestor(v.getParentRegion()->getParentOp()) && v.getParentRegion()->getParentOp() != w) break;
            if (isa<kir::WhileOp>(w) && w->isAncestor(u) && !w->isAncestor(v.getParentBlock()->getParentOp())) { live.insert(v); return; }
            if (w == v.getParentBlock()->getParentOp()) break;
          }
        }
      };
      for (Block *b = call->getBlock(); b; b = b->getParentOp() ? b->getParentOp()->getBlock() : nullptr) {
        for (BlockArgument a : b->getArguments()) consider(a);
        Operation *anc = b->findAncestorOpInBlock(*call);
        for (Operation &o : *b) { if (&o == anc) break; for (Value r : o.getResults()) consider(r); }
        Operation *p = b->getParentOp();
        if (!p || isa<ModuleOp>(p) || p->hasTrait<OpTrait::IsIsolatedFromAbove>()) break;
      }
      OpBuilder at(call);
      LiveOp::create(at, call.getLoc(), live.getArrayRef());
    }
  }
};
/// kir-cell-escape: stage 2 of kir's ladder (escape analysis).  Each kir.cell gets `escapes`: whether anything but a
/// cell_get or cell_set of its own frame reads it -- a son.defer capturing it, a call it is passed to (a lifted local
/// function takes the cell), or a kir.lambda reading it (one with a non-local return is inlined at its call: its frame is
/// the enclosing one).  A cell that does not escape is a JVM local; one that does is a kotlin.jvm.internal.Ref.
struct KirCellEscapePass : PassWrapper<KirCellEscapePass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(KirCellEscapePass)
  StringRef getArgument() const override { return "kir-cell-escape"; }
  StringRef getDescription() const override { return "Mark each kir.cell with whether it escapes its frame (escapes = true|false)"; }
  static bool inlinedLambda(kir::LambdaOp l) {
    bool nonLocal = false;
    l.getBody().walk([&](kir::ReturnOp r) { if (r.getTarget()) nonLocal = true; });
    return nonLocal;
  }
  void runOnOperation() override {
    Builder b(&getContext());
    getOperation().walk([&](kir::CellOp cell) {
      bool escapes = false;
      for (OpOperand &use : cell.getResult().getUses()) {
        Operation *u = use.getOwner();
        if (!isa<kir::CellGetOp, kir::CellSetOp>(u)) { escapes = true; break; }
        for (Operation *p = u->getParentOp(); p && p != cell->getParentOp() && !p->isAncestor(cell); p = p->getParentOp())
          if (auto l = dyn_cast<kir::LambdaOp>(p); l && !inlinedLambda(l)) { escapes = true; break; }
        if (escapes) break;
      }
      cell->setAttr("escapes", b.getBoolAttr(escapes));
    });
  }
};
/// kir-peephole: stage 3 of kir's ladder (peepholes), local rewrites that keep every value:
///  - a kir.cell_get right after a kir.cell_set of the same cell, in the same block, reads the value just written: its
///    uses take that value (when its type is the get's), and the get goes;
///  - a conversion of a value to its own type (kotlin.Int.toInt(), kotlin.Long.toLong(), ...) is the value.
struct KirPeepholePass : PassWrapper<KirPeepholePass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(KirPeepholePass)
  StringRef getArgument() const override { return "kir-peephole"; }
  StringRef getDescription() const override { return "Forward a cell_set's value to the cell_get after it; drop identity conversions"; }
  void runOnOperation() override {
    SmallVector<Operation *> dead;
    getOperation().walk([&](kir::CellGetOp get) {
      auto set = dyn_cast_or_null<kir::CellSetOp>(get->getPrevNode());
      if (!set || set.getCell() != get.getCell() || set.getValue().getType() != get.getResult().getType()) return;
      get.getResult().replaceAllUsesWith(set.getValue());
      dead.push_back(get);
    });
    static const char *self[] = {"kotlin.Int.toInt()", "kotlin.Long.toLong()", "kotlin.Short.toShort()", "kotlin.Byte.toByte()",
                                 "kotlin.Char.toChar()", "kotlin.Double.toDouble()", "kotlin.Float.toFloat()"};
    getOperation().walk([&](kir::CallOp call) {
      if (call.getArgs().size() != 1 || call.getArgs()[0].getType() != call.getResult().getType()) return;
      if (!llvm::is_contained(self, call.getCallee())) return;
      call.getResult().replaceAllUsesWith(call.getArgs()[0]);
      dead.push_back(call);
    });
    for (Operation *o : dead) o->erase();
  }
};
struct SonMintPass : PassWrapper<SonMintPass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(SonMintPass)
  StringRef getArgument() const override { return "son-mint"; }
  StringRef getDescription() const override { return "Make every son.defer the lambda it came from (nix.lambda, or its row's origin) with its body; drop the pool"; }

  void runOnOperation() override {
    ModuleOp module = getOperation();
    module.walk([](ReleaseOp r) { r.erase(); }); // derived (son-release), and a minted lambda is not a frame
    module.walk([](LiveOp r) { r.erase(); });    // derived (kir-suspend-live)
    module.walk([](kir::CellOp c) { c->removeAttr("escapes"); }); // derived (kir-cell-escape)
    auto pool = module.lookupSymbol<PoolOp>(kPool);
    if (!pool)
      return;
    for (bool again = true; again;) { // a minted body can hold defers of its own
      again = false;
      SmallVector<DeferOp> defers;
      module.walk([&](DeferOp d) {
        if (!d->getParentOfType<PoolOp>())
          defers.push_back(d);
      });
      for (DeferOp defer : defers) {
        auto row = cast<BodyOp>(SymbolTable::lookupSymbolIn(module, defer.getRowAttr()));
        OpBuilder b(defer);
        OperationState state(defer.getLoc(), row.getOrigin() ? *row.getOrigin() : nix::LambdaOp::getOperationName());
        state.addTypes(defer.getType());
        state.addRegion();
        Operation *lambda = b.create(state);
        if (failed(lambda->setPropertiesFromAttribute(row.getLambda(), [&] { return row.emitOpError(); })))
          return signalPassFailure();
        IRMapping mapping;
        row.getBody().cloneInto(&lambda->getRegion(0), mapping);
        Block &entry = lambda->getRegion(0).front();
        for (auto [i, c] : llvm::enumerate(defer.getCaptures()))
          entry.getArgument(i).replaceAllUsesWith(c);
        entry.eraseArguments(0, row.getCaptures());
        defer.getResult().replaceAllUsesWith(lambda->getResult(0));
        defer.erase();
        again = true;
      }
    }
    pool.erase();
  }
};
} // namespace

namespace {
/// son-release: each frame's son.release (Son.td), as the Graal arm keeps a frame (graal/, Nodes.kt): what frameReads finds; and
/// each son.body's arg_forced and forced_captures, the block arguments in its own must-force set (the callee's half, which a caller
/// reads at the call, through the closures a body returns as well).
struct SonReleasePass : PassWrapper<SonReleasePass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(SonReleasePass)
  StringRef getArgument() const override { return "son-release"; }
  StringRef getDescription() const override { return "Mark in each frame what its unforced cells can read when the call returns"; }

  void frame(Block &block, nix::NixDialect *nixd) {
    for (Operation &o : llvm::make_early_inc_range(block))
      if (isa<ReleaseOp>(o)) o.erase();
    SmallVector<Value> kept = frameReads(block, nixd);
    OpBuilder b(block.getTerminator());
    ReleaseOp::create(b, block.getTerminator()->getLoc(), kept);
  }

  void runOnOperation() override {
    auto *nixd = getContext().getLoadedDialect<nix::NixDialect>();
    getOperation().walk([&](Operation *o) {
      if (isa<BodyOp, nix::ExprOp>(o))
        for (Region &r : o->getRegions())
          for (Block &b : r)
            if (!b.empty() && b.back().hasTrait<OpTrait::IsTerminator>()) frame(b, nixd);
      if (auto body = dyn_cast<BodyOp>(o); body && !body.getBody().empty()) {
        Block &b = body.getBody().front();
        auto lam = dyn_cast_or_null<DictionaryAttr>(body.getLambda());
        ForcedOnReturn on = forcedOnReturn(b, nixd);
        SmallVector<int32_t> caps;
        for (unsigned i = 0; !on.never && i < body.getCaptures(); ++i) if (on.forced.contains(b.getArgument(i))) caps.push_back(i);
        body.setArgForced((lam && lam.get("formals")) || (!on.never && on.forced.contains(b.getArguments().back()))); // a call checks a pattern's set first
        if (caps.empty()) body.removeForcedCapturesAttr(); else body.setForcedCaptures(caps);
        if (int64_t first = firstDemand(body); first >= 0)
          body.setFirstDemandAttr(IntegerAttr::get(IntegerType::get(&getContext(), 32), first));
        else
          body.removeFirstDemandAttr();
      }
    });
  }
};

/// son-export: the module as JSON on stdout, for an executor outside this process (the Graal arm, docs/PRELOAD-DIALECTS.md step 3: a
/// Truffle interpreter builds its nodes from it).  Generic: every op is {"op", "res", "ins", "types", "attrs", "regions"}, a region a
/// list of blocks {"args", "ops"}, a value a number unique in the module (a graph region reads values before their definition, so a
/// number is given at the first sight, use or definition).  `attrs` are the op's properties and attributes as MLIR converts them,
/// without the packed source positions; a null name (a computed attribute path component) is null.  A primop's also hold its
/// builtin, `prim_key`, and how its declaration says it forces, `prim_modes` [nix.strict as a mask of operands, one more than
/// nix.first] (NixPrims.irdl.mlir; NixBase.td, OperandModes).  Run it after nix-defer, with
/// `-o /dev/null`: the module text would follow on stdout.
struct SonExportPass : PassWrapper<SonExportPass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(SonExportPass)
  StringRef getArgument() const override { return "son-export"; }
  StringRef getDescription() const override { return "Write the module as JSON to stdout, for an executor in another runtime"; }

  llvm::DenseMap<Value, unsigned> ids;
  unsigned id(Value v) { return ids.try_emplace(v, unsigned(ids.size())).first->second; }

  static void string(raw_ostream &os, StringRef s) { os << llvm::json::Value(llvm::json::isUTF8(s) ? s.str() : llvm::json::fixUTF8(s)); } // JSON's escapes, llvm's
  static void attr(raw_ostream &os, Attribute a, bool inArray) {
    if (auto b = dyn_cast<BoolAttr>(a)) os << (b.getValue() ? "true" : "false");
    else if (auto i = dyn_cast<IntegerAttr>(a)) os << i.getValue().getSExtValue();
    else if (auto f = dyn_cast<FloatAttr>(a)) { llvm::SmallString<32> s; f.getValue().toString(s, 17, 0); os << s; }
    else if (auto s = dyn_cast<StringAttr>(a)) string(os, s.getValue());
    else if (isa<UnitAttr>(a)) os << (inArray ? "null" : "true"); // a null name in a list; a unit flag set
    else if (auto arr = dyn_cast<ArrayAttr>(a)) { os << '['; llvm::interleaveComma(arr, os, [&](Attribute e) { attr(os, e, true); }); os << ']'; }
    else if (auto d = dyn_cast<DenseBoolArrayAttr>(a)) { os << '['; llvm::interleaveComma(d.asArrayRef(), os, [&](bool e) { os << (e ? "true" : "false"); }); os << ']'; }
    else if (auto d = dyn_cast<DenseI64ArrayAttr>(a)) { os << '['; llvm::interleaveComma(d.asArrayRef(), os); os << ']'; }
    else if (auto d = dyn_cast<DenseI32ArrayAttr>(a)) { os << '['; llvm::interleaveComma(d.asArrayRef(), os); os << ']'; }
    else if (auto d = dyn_cast<DictionaryAttr>(a)) { // son.body's `lambda`: the properties of the lambda it was
      os << '{';
      bool first = true;
      for (NamedAttribute n : d) {
        StringRef k = n.getName().getValue();
        if (k == "pos" || k == "formal_locs") continue;
        if (!first) os << ',';
        first = false;
        string(os, k);
        os << ':';
        attr(os, n.getValue(), false);
      }
      os << '}';
    } else if (auto r = dyn_cast<SymbolRefAttr>(a)) {
      os << '[';
      string(os, r.getRootReference().getValue());
      for (FlatSymbolRefAttr n : r.getNestedReferences()) { os << ','; string(os, n.getValue()); }
      os << ']';
    } else { llvm::SmallString<64> s; llvm::raw_svector_ostream(s) << a; string(os, s); }
  }
  void op(raw_ostream &os, Operation *o) {
    os << "{\"op\":";
    string(os, o->getName().getStringRef());
    os << ",\"res\":[";
    llvm::interleaveComma(o->getResults(), os, [&](Value v) { os << id(v); });
    os << "],\"ins\":[";
    llvm::interleaveComma(o->getOperands(), os, [&](Value v) { os << id(v); });
    os << "],\"types\":[";
    llvm::interleaveComma(o->getResultTypes(), os, [&](Type t) { llvm::SmallString<64> s; llvm::raw_svector_ostream(s) << t; string(os, s); });
    os << "],\"attrs\":{";
    bool first = true;
    auto field = [&](StringRef k, Attribute v) {
      if (k == "pos" || k == "formal_locs" || k == "positions" || k == "part_pos" || k == "dyn_pos") return; // packed source positions: meaningless outside this process
      if (!first) os << ',';
      first = false;
      string(os, k);
      os << ':';
      attr(os, v, false);
    };
    if (auto props = dyn_cast_or_null<DictionaryAttr>(o->getPropertiesAsAttribute()))
      for (NamedAttribute n : props) field(n.getName().getValue(), n.getValue());
    for (NamedAttribute n : o->getDiscardableAttrs()) field(n.getName().getValue(), n.getValue());
    if (auto *nixd = o->getContext()->getLoadedDialect<nix::NixDialect>()) // not loaded for a module of other dialects (kif)
      if (const auto *prim = nixd->primOf(o)) {                              // a primop: the builtin it runs, and its modes
        field("prim_key", StringAttr::get(o->getContext(), prim->key));
        auto m = nixd->modesOf(o->getName());
        field("prim_modes", DenseI32ArrayAttr::get(o->getContext(), {int32_t(m.strict), int32_t(m.first)}));
      }
    os << "},\"regions\":[";
    bool firstRegion = true;
    for (Region &r : o->getRegions()) {
      os << (firstRegion ? "[" : ",[");
      firstRegion = false;
      bool firstBlock = true;
      for (Block &b : r) {
        os << (firstBlock ? "{\"args\":[" : ",{\"args\":[");
        firstBlock = false;
        llvm::interleaveComma(b.getArguments(), os, [&](BlockArgument a) { os << id(a); });
        os << "],\"ops\":[";
        bool firstOp = true;
        for (Operation &inner : b) {
          if (!firstOp) os << ',';
          firstOp = false;
          op(os, &inner);
        }
        os << "]}";
      }
      os << ']';
    }
    os << "]}";
  }
  void runOnOperation() override {
    llvm::raw_ostream &os = llvm::outs();
    os << "{\"module\":[";
    bool first = true;
    for (Operation &o : *getOperation().getBody()) {
      if (!first) os << ',';
      first = false;
      op(os, &o);
    }
    os << "]}\n";
    os.flush();
  }
};
} // namespace

void registerSonPasses() {
  static const bool registered = [] {
    PassRegistration<NixDeferPass>();
    PassRegistration<KirDeferPass>();
    PassRegistration<KirSuspendLivePass>();
    PassRegistration<KirCellEscapePass>();
    PassRegistration<KirPeepholePass>();
    PassRegistration<SonMintPass>();
    PassRegistration<SonReleasePass>();
    PassRegistration<SonExportPass>();
    registerSonSchedulePass();
    return true;
  }();
  (void)registered;
}

} // namespace mlir::son

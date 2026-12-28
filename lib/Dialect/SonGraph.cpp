//===- SonGraph.cpp - The sea of nodes' graph: verifiers, peepholes, son-schedule ===//
//
// The control and data graph of Son.td, as the SeaOfNodes/Simple compiler builds it (Cliff Click's IR; github.com/SeaOfNodes/Simple,
// Apache-2.0, its node names): the verifiers, the peepholes each control node applies (Simple's idealize(), run to a fixpoint by
// the greedy driver as IterPeeps runs them), and son-schedule, Simple's global code motion: every data node and effect placed
// between the earliest block its inputs allow and the latest its uses allow, in the shallowest loop on that path, then written as
// func and cf.
//
//===----------------------------------------------------------------------===//

#include "NixDialect/Son.h"

#include "Composite/TrikeShed.h"
#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/ControlFlow/IR/ControlFlowOps.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/IR/Builders.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/IR/IRMapping.h"
#include "mlir/IR/Matchers.h"
#include "mlir/IR/OpImplementation.h"
#include "mlir/IR/PatternMatch.h"
#include "mlir/Interfaces/SideEffectInterfaces.h"
#include "mlir/Pass/Pass.h"
#include "llvm/ADT/DenseMap.h"
#include "llvm/ADT/SmallVector.h"

#include <algorithm>

namespace mlir::son {

// ── the graph's verifiers ───────────────────────────────────────────────────────────────────────────────────────────

RegionKind FunOp::getRegionKind(unsigned) { return RegionKind::Graph; }

/// A Key's token, which is the order of its effects and nothing at run time.
static bool isToken(Type t) { return isa<TokenType>(t); }
static bool isToken(Value v) { return isToken(v.getType()); }

LogicalResult FunOp::verify() {
  FunctionType type = getFunctionType();
  auto tokens = [](ArrayRef<Type> types) { return llvm::filter_to_vector(types, [](Type t) { return isToken(t); }); };
  SmallVector<Type> handed = tokens(type.getInputs()), back = tokens(type.getResults());
  if (handed != back || llvm::SmallDenseSet<Type>(handed.begin(), handed.end()).size() != handed.size())
    return emitOpError("is handed one token a Key and gives each back, in that order: it is handed (") << handed << ") and gives (" << back << ")";
  Block &g = getGraph().front();
  if (g.getArgumentTypes() != type.getInputs())
    return emitOpError("takes the function's parameters as the graph's arguments: ") << type.getInputs().size() << " of the function's types";
  unsigned starts = 0;
  for (Operation &o : g) {
    if (isa<StartOp>(o)) ++starts;
    if (auto ret = dyn_cast<ReturnOp>(o); ret && ret.getValues().getTypes() != type.getResults())
      return ret.emitOpError("returns ") << ret.getValues().size() << " values, not the function's result types";
  }
  if (starts != 1) return emitOpError("holds one son.start, not ") << starts;
  // What is no node of son's makes no token and takes none, and where it has an effect it stands in a son.effect.
  return failure(g.walk([&](Operation *o) {
    if (o->getBlock() == &g && o->getDialect() == (*this)->getDialect()) return WalkResult::advance();
    if (llvm::any_of(o->getOperands(), [](Value v) { return isToken(v); }) || llvm::any_of(o->getResults(), [](Value v) { return isToken(v); }))
      return WalkResult(o->emitOpError("takes or gives a token: a son.fun is handed a Key's first, and only a son.effect or a son.phi gives another"));
    if (o->getParentOfType<EffectOp>() || isMemoryEffectFree(o)) return WalkResult::advance();
    return WalkResult(o->emitOpError("has an effect and takes no token: it stands in a son.effect, on the token of the Key it is an effect of"));
  }).wasInterrupted());
}

LogicalResult EffectOp::verify() {
  if (getNext().use_empty()) return emitOpError("gives a token that nothing takes: the effect would be lost");
  TypeRange yielded = getBody().front().getTerminator()->getOperandTypes();
  if (yielded != getValues().getTypes()) return emitOpError("yields (") << yielded << "), and gives (" << getValues().getTypes() << ") after its token";
  return success();
}

LogicalResult PhiOp::verify() {
  for (Value v : getValues())
    if (v.getType() != getType()) return emitOpError("takes values of its own type, ") << getType() << ", not " << v.getType();
  Operation *at = getRegion().getDefiningOp();
  if (auto region = dyn_cast_or_null<RegionOp>(at); region && region.getPreds().size() != getValues().size())
    return emitOpError("takes one value for each of its region's ") << region.getPreds().size() << " inputs";
  if (isa_and_nonnull<LoopOp>(at) && getValues().size() != 2)
    return emitOpError("takes two values on a loop: from before it, and from the end of its body");
  if (!isa_and_nonnull<RegionOp, LoopOp, XCtrlOp>(at))
    return emitOpError("stands on a son.region or son.loop");
  return success();
}

ParseResult PhiOp::parse(OpAsmParser &p, OperationState &state) {
  OpAsmParser::UnresolvedOperand region;
  SmallVector<OpAsmParser::UnresolvedOperand, 4> values;
  Type type;
  if (p.parseOperand(region)) return failure();
  while (succeeded(p.parseOptionalComma()))
    if (p.parseOperand(values.emplace_back())) return failure();
  if (p.parseOptionalAttrDict(state.attributes) || p.parseColonType(type)) return failure();
  if (p.resolveOperand(region, CtrlType::get(p.getContext()), state.operands) || p.resolveOperands(values, type, state.operands))
    return failure();
  state.addTypes(type);
  return success();
}

void PhiOp::print(OpAsmPrinter &p) {
  p << ' ' << getRegion();
  for (Value v : getValues()) p << ", " << v;
  p.printOptionalAttrDict((*this)->getAttrs());
  p << " : " << getType();
}

// ── peepholes ───────────────────────────────────────────────────────────────────────────────────────────────────────

namespace {
Value dead(PatternRewriter &rw, Location loc) { return XCtrlOp::create(rw, loc, CtrlType::get(rw.getContext())).getResult(); }
bool isDead(Value ctrl) { return ctrl.getDefiningOp<XCtrlOp>() != nullptr; }
SmallVector<PhiOp, 4> phisOn(Value ctrl) {
  SmallVector<PhiOp, 4> phis;
  for (OpOperand &use : ctrl.getUses())
    if (auto phi = dyn_cast<PhiOp>(use.getOwner()); phi && use.getOperandNumber() == 0) phis.push_back(phi);
  return phis;
}
} // namespace

/// A phi whose inputs are one value, apart from the phi itself (a loop's value the body does not change), is that value.
OpFoldResult PhiOp::fold(FoldAdaptor) {
  if (isDead(getRegion())) return {};
  Value only;
  for (Value v : getValues()) {
    if (v == getResult() || v == only) continue;
    if (only) return {};
    only = v;
  }
  return only;
}

/// Simple's IfNode and its CProjs: on dead control both projections are dead; on a constant predicate the branch not taken is
/// dead and the one taken is the if's own control.  An if nothing follows goes.
LogicalResult IfOp::canonicalize(IfOp op, PatternRewriter &rw) {
  if (op.getThenCtrl().use_empty() && op.getElseCtrl().use_empty()) {
    rw.eraseOp(op);
    return success();
  }
  if (isDead(op.getCtrl())) {
    Value x = dead(rw, op.getLoc());
    rw.replaceOp(op, ValueRange{x, x});
    return success();
  }
  IntegerAttr pred;
  if (matchPattern(op.getPred(), m_Constant(&pred))) {
    Value x = dead(rw, op.getLoc());
    if (pred.getValue().getBoolValue()) rw.replaceOp(op, ValueRange{op.getCtrl(), x});
    else rw.replaceOp(op, ValueRange{x, op.getCtrl()});
    return success();
  }
  return failure();
}

/// Simple's RegionNode: a dead input goes, and with it that input's value from each phi; a region left with one input is that
/// input (each phi its value), and one left with none is dead.
LogicalResult RegionOp::canonicalize(RegionOp op, PatternRewriter &rw) {
  if (op.getCtrl().use_empty()) {
    rw.eraseOp(op);
    return success();
  }
  SmallVector<unsigned, 4> live;
  for (auto [i, pred] : llvm::enumerate(op.getPreds()))
    if (!isDead(pred)) live.push_back(i);
  if (live.size() == op.getPreds().size() && live.size() != 1) return failure();
  SmallVector<PhiOp, 4> phis = phisOn(op.getCtrl());
  if (live.empty()) {
    rw.replaceOp(op, dead(rw, op.getLoc())); // its phis now stand on dead control and go with their last use
    return success();
  }
  if (live.size() == 1) {
    for (PhiOp phi : phis) rw.replaceOp(phi, phi.getValues()[live.front()]);
    rw.replaceOp(op, op.getPreds()[live.front()]);
    return success();
  }
  SmallVector<Value, 4> preds;
  for (unsigned i : live) preds.push_back(op.getPreds()[i]);
  auto merged = RegionOp::create(rw, op.getLoc(), CtrlType::get(rw.getContext()), preds);
  for (PhiOp phi : phis) {
    SmallVector<Value, 4> values;
    for (unsigned i : live) values.push_back(phi.getValues()[i]);
    rw.setInsertionPoint(phi);
    rw.replaceOp(phi, PhiOp::create(rw, phi.getLoc(), phi.getType(), merged.getResult(), values).getResult());
  }
  rw.replaceOp(op, merged.getResult());
  return success();
}

namespace {
/// A loop that counts from 0 by 1 while it is below a bound, and carries one value round, said in TrikeShed's algebra: the
/// fold of the range.  The counter is the series `n j { k -> k }` (a range IS a series: its index coerced to the counter's
/// type), the carried value the fold's accumulator from the value it enters with, and the nodes that make its next value
/// the combiner.  Where the loop leaves, the carried value is the fold and the counter is the bound (0 where the bound is
/// below it).  Then the loop's branch never comes round, and the peepholes above take the loop away: no control is left.
bool raiseFold(LoopOp loop, PatternRewriter &rw) {
  IfOp branch;
  for (Operation *user : loop.getCtrl().getUsers()) {
    if (isa<PhiOp>(user)) continue;
    if (branch || !isa<IfOp>(user)) return false;
    branch = cast<IfOp>(user);
  }
  if (!branch || loop.getBack() != branch.getThenCtrl() || !branch.getThenCtrl().hasOneUse()) return false;
  auto below = branch.getPred().getDefiningOp<arith::CmpIOp>();
  bool isSigned = below && below.getPredicate() == arith::CmpIPredicate::slt;
  if (!below || (!isSigned && below.getPredicate() != arith::CmpIPredicate::ult)) return false;
  SmallVector<PhiOp, 4> phis = phisOn(loop.getCtrl());
  if (phis.size() != 2) return false;
  PhiOp counter = below.getLhs() == phis[0].getResult() ? phis[0] : phis[1], carried = counter == phis[0] ? phis[1] : phis[0];
  Value bound = below.getRhs(), next = carried.getValues()[1];
  auto step = counter.getValues()[1].getDefiningOp<arith::AddIOp>();
  if (below.getLhs() != counter.getResult() || !counter.getType().isSignlessIntOrIndex() || !step ||
      !matchPattern(counter.getValues()[0], m_Zero()))
    return false;
  Value by = step.getLhs() == counter.getResult() ? step.getRhs() : step.getRhs() == counter.getResult() ? step.getLhs() : Value();
  if (!by || !matchPattern(by, m_One())) return false;

  // What varies with the loop is what its two phis reach; the bound is not of it.
  llvm::SmallPtrSet<Operation *, 16> varying;
  SmallVector<Value, 16> work{counter.getResult(), carried.getResult()};
  while (!work.empty())
    for (Operation *user : work.pop_back_val().getUsers())
      if (varying.insert(user).second) llvm::append_range(work, user->getResults());
  if (bound.getDefiningOp() && varying.contains(bound.getDefiningOp())) return false;

  // The combiner: the nodes between the phis and the carried value's next, each after what it reads.  They are data: no
  // control, no region, no effect.
  SmallVector<Operation *, 8> body;
  llvm::SmallPtrSet<Operation *, 8> seen;
  std::function<bool(Value)> reads = [&](Value v) {
    Operation *def = v.getDefiningOp();
    if (v == counter.getResult() || v == carried.getResult() || !def || !varying.contains(def) || !seen.insert(def).second) return true;
    if (def->getDialect() == loop->getDialect() || def->getNumRegions() || !isMemoryEffectFree(def)) return false;
    for (Value operand : def->getOperands())
      if (!reads(operand)) return false;
    body.push_back(def);
    return true;
  };
  if (!reads(next)) return false;

  Location loc = loop.getLoc();
  Type counted = counter.getType(), index = rw.getIndexType();
  rw.setInsertionPoint(loop);
  bool isIndex = counted.isIndex(); // a counter that is an index already is the range's own: nothing to coerce
  Value none = isIndex ? arith::ConstantIndexOp::create(rw, loc, 0).getResult() : arith::ConstantIntOp::create(rw, loc, counted, 0).getResult();
  Value count = isSigned ? arith::MaxSIOp::create(rw, loc, bound, none).getResult() : bound;
  Value size = isIndex ? count : isSigned ? arith::IndexCastOp::create(rw, loc, index, count).getResult()
                                          : arith::IndexCastUIOp::create(rw, loc, index, count).getResult();
  auto range = composite::SeriesOp::create(rw, loc, composite::SeriesType::get(rw.getContext(), counted), size);
  auto fold = composite::FoldOp::create(rw, loc, carried.getType(), range.getResult(), carried.getValues()[0]);
  {
    OpBuilder::InsertionGuard guard(rw);
    Block *at = rw.createBlock(&range.getAt(), {}, TypeRange{index}, {loc});
    Value k = at->getArgument(0);
    composite::YieldOp::create(rw, loc, ValueRange{isIndex ? k : arith::IndexCastOp::create(rw, loc, counted, k).getResult()});
    Block *combine = rw.createBlock(&fold.getCombine(), {}, TypeRange{carried.getType(), counted}, {loc, loc});
    IRMapping map;
    map.map(carried.getResult(), combine->getArgument(0));
    map.map(counter.getResult(), combine->getArgument(1));
    for (Operation *op : body) rw.clone(*op, map);
    composite::YieldOp::create(rw, loc, ValueRange{map.lookupOrDefault(next)});
  }
  rw.replaceAllUsesWith(carried.getResult(), fold.getResult());
  rw.replaceAllUsesWith(counter.getResult(), count);
  rw.replaceOp(branch, ValueRange{dead(rw, loc), loop.getCtrl()});
  return true;
}
} // namespace

/// Simple's LoopNode: a loop not entered is dead; a loop whose body never comes round again is its entry, each phi the value it
/// enters with.  A loop that is a fold is raised to one (raiseFold).
LogicalResult LoopOp::canonicalize(LoopOp op, PatternRewriter &rw) {
  if (op.getCtrl().use_empty()) {
    rw.eraseOp(op);
    return success();
  }
  if (isDead(op.getEntry())) {
    rw.replaceOp(op, dead(rw, op.getLoc()));
    return success();
  }
  if (!isDead(op.getBack())) return raiseFold(op, rw) ? success() : failure();
  for (PhiOp phi : phisOn(op.getCtrl())) rw.replaceOp(phi, phi.getValues()[0]);
  rw.replaceOp(op, op.getEntry());
  return success();
}

/// A return no path reaches goes.
LogicalResult ReturnOp::canonicalize(ReturnOp op, PatternRewriter &rw) {
  if (!isDead(op.getCtrl())) return failure();
  rw.eraseOp(op);
  return success();
}

// ── son-schedule: global code motion ───────────────────────────────────────────────────────────────────────────────

namespace {
constexpr unsigned kNone = ~0u;

/// One son.fun scheduled.  A block is a control value that begins it (the start's, an if's projection, a region's or a loop's)
/// with the one node its control reaches next, its exit: an if, a region or loop it enters, or a return.
struct Schedule {
  FunOp fun;
  Block &graph;
  SmallVector<Value, 16> heads;                 // by block: the control value that begins it
  SmallVector<Operation *, 16> exits;           // by block: where its control goes
  SmallVector<unsigned, 16> exitInput;          // by block whose exit is a region or loop: which of its inputs it is
  SmallVector<SmallVector<unsigned, 2>, 16> succs, preds;
  llvm::DenseMap<Value, unsigned> blockOf;      // control value -> block
  SmallVector<unsigned, 16> rpo, rpoIndex, idom, domDepth, loopDepth;
  llvm::DenseMap<Operation *, unsigned> early, late;
  llvm::DenseMap<Operation *, uint8_t> visiting; // cycle check for the early walk
  llvm::DenseSet<Operation *> live;

  explicit Schedule(FunOp fun) : fun(fun), graph(fun.getGraph().front()) {}

  InFlightDiagnostic fail(Operation *at, const Twine &why) { return at->emitOpError(why); }

  /// The one node a control value goes to.  A phi reading a region's or loop's control is not where it goes.
  FailureOr<Operation *> exitOf(Value ctrl) {
    Operation *exit = nullptr;
    for (OpOperand &use : ctrl.getUses()) {
      Operation *user = use.getOwner();
      if (isa<PhiOp>(user) && use.getOperandNumber() == 0) continue;
      if (!isa<IfOp, RegionOp, LoopOp, ReturnOp>(user)) return fail(user, "takes control where only son.if, son.region, son.loop and son.return do");
      if (exit) return fail(user, "is a second place one control value goes: control does not fork without a son.if");
      exit = user;
    }
    if (!exit) return fail(ctrl.getDefiningOp(), "makes control that reaches no son.return (son-schedule writes no loop without an exit)");
    return exit;
  }

  unsigned blockFor(Value ctrl, SmallVectorImpl<unsigned> &work) {
    auto [it, fresh] = blockOf.try_emplace(ctrl, heads.size());
    if (fresh) {
      heads.push_back(ctrl);
      exits.push_back(nullptr);
      exitInput.push_back(kNone);
      work.push_back(it->second);
    }
    return it->second;
  }
  unsigned blockAt(Value ctrl) const {
    auto it = blockOf.find(ctrl);
    return it == blockOf.end() ? kNone : it->second;
  }
  static SmallVector<Value, 2> nextOf(Operation *exit) {
    if (auto i = dyn_cast<IfOp>(exit)) return {i.getThenCtrl(), i.getElseCtrl()};
    if (isa<RegionOp, LoopOp>(exit)) return {exit->getResult(0)};
    return {};
  }

  /// The blocks control reaches from the start, their exits, then the edges between them.
  LogicalResult cfg() {
    StartOp start;
    for (Operation &o : graph)
      if (auto s = dyn_cast<StartOp>(o)) start = s;
    SmallVector<unsigned, 16> work;
    blockFor(start.getCtrl(), work);
    while (!work.empty()) {
      unsigned b = work.pop_back_val();
      FailureOr<Operation *> exit = exitOf(heads[b]);
      if (failed(exit)) return failure();
      exits[b] = *exit;
      if (isa<RegionOp, LoopOp>(*exit))
        for (OpOperand &in : (*exit)->getOpOperands()) if (in.get() == heads[b]) exitInput[b] = in.getOperandNumber();
      for (Value n : nextOf(*exit)) blockFor(n, work);
    }
    succs.resize(heads.size());
    preds.resize(heads.size());
    for (unsigned b = 0; b < heads.size(); ++b)
      for (Value n : nextOf(exits[b])) {
        unsigned s = blockOf.lookup(n);
        succs[b].push_back(s);
        preds[s].push_back(b);
      }
    return success();
  }

  /// Reverse postorder, the dominator tree (Cooper, Harvey and Kennedy's iteration) and each block's loop depth (its natural
  /// loops: a son.loop's head and every block that reaches the end of its body without passing the head).
  LogicalResult dominators() {
    unsigned n = heads.size();
    SmallVector<uint8_t, 16> seen(n, 0);
    SmallVector<std::pair<unsigned, unsigned>, 16> stack{{0, 0}};
    seen[0] = 1;
    while (!stack.empty()) {
      auto &[b, k] = stack.back();
      if (k < succs[b].size()) {
        unsigned s = succs[b][k++];
        if (!seen[s]) { seen[s] = 1; stack.push_back({s, 0}); }
      } else {
        rpo.push_back(b);
        stack.pop_back();
      }
    }
    std::reverse(rpo.begin(), rpo.end());
    rpoIndex.assign(n, 0);
    for (auto [i, b] : llvm::enumerate(rpo)) rpoIndex[b] = i;
    idom.assign(n, kNone);
    idom[0] = 0;
    for (bool changed = true; changed;) {
      changed = false;
      for (unsigned b : llvm::drop_begin(rpo)) {
        unsigned d = kNone;
        for (unsigned p : preds[b]) {
          if (idom[p] == kNone) continue;
          d = d == kNone ? p : meet(p, d);
        }
        if (d != idom[b]) { idom[b] = d; changed = true; }
      }
    }
    domDepth.assign(n, 0);
    for (unsigned b : llvm::drop_begin(rpo)) domDepth[b] = domDepth[idom[b]] + 1;
    loopDepth.assign(n, 0);
    for (unsigned latch = 0; latch < n; ++latch) {
      auto loop = dyn_cast<LoopOp>(exits[latch]);
      if (!loop || exitInput[latch] != 1) continue;
      unsigned head = blockOf.lookup(loop.getCtrl());
      if (!dominates(head, latch)) return fail(loop, "is entered other than through its head: son-schedule writes reducible loops only");
      SmallVector<uint8_t, 16> in(n, 0);
      in[head] = 1;
      SmallVector<unsigned, 16> work{latch};
      while (!work.empty()) {
        unsigned b = work.pop_back_val();
        if (in[b]) continue;
        in[b] = 1;
        work.append(preds[b].begin(), preds[b].end());
      }
      for (unsigned b = 0; b < n; ++b) loopDepth[b] += in[b];
    }
    return success();
  }

  unsigned meet(unsigned a, unsigned b) const { // the nearest common dominator, by reverse postorder
    while (a != b) {
      while (rpoIndex[a] > rpoIndex[b]) a = idom[a];
      while (rpoIndex[b] > rpoIndex[a]) b = idom[b];
    }
    return a;
  }
  bool dominates(unsigned a, unsigned b) const {
    while (domDepth[b] > domDepth[a]) b = idom[b];
    return a == b;
  }

  /// The block where a phi stands, or kNone when its region is not reached.
  unsigned phiBlock(PhiOp phi) const { return blockAt(phi.getRegion()); }
  /// The block that enters a phi's region by the phi's value at operand `operand`, or kNone when control never comes that way.
  unsigned phiEdge(PhiOp phi, unsigned operand) const {
    Operation *region = phi.getRegion().getDefiningOp();
    return isa_and_nonnull<RegionOp, LoopOp>(region) ? blockAt(region->getOperand(operand - 1)) : kNone;
  }

  /// What a data node reads: its operands, and what the regions it holds read from the graph around them (a fold's
  /// combiner reads the nodes it does not make itself).
  SmallVector<Value, 8> reads(Operation *op) const {
    SmallVector<Value, 8> ins(op->operand_begin(), op->operand_end());
    for (Region &region : op->getRegions())
      region.walk([&](Operation *inner) {
        for (Value v : inner->getOperands()) {
          Operation *def = v.getDefiningOp();
          if ((def ? def->getBlock() : cast<BlockArgument>(v).getOwner()) == &graph) ins.push_back(v);
        }
      });
    return ins;
  }
  /// The node of the graph that an op is, or stands inside a region of.
  Operation *nodeOf(Operation *op) const {
    while (op->getBlock() != &graph) op = op->getParentOp();
    return op;
  }

  /// What the reached control needs: an if's predicate and a return's values, and through them the data nodes, effects and phis
  /// they read.
  LogicalResult liveness() {
    SmallVector<Value, 32> work;
    for (unsigned b = 0; b < heads.size(); ++b) {
      if (auto i = dyn_cast<IfOp>(exits[b])) work.push_back(i.getPred());
      else if (auto r = dyn_cast<ReturnOp>(exits[b])) work.append(r.getValues().begin(), r.getValues().end());
    }
    while (!work.empty()) {
      Value v = work.pop_back_val();
      Operation *def = v.getDefiningOp();
      if (!def || !live.insert(def).second) continue;
      if (auto phi = dyn_cast<PhiOp>(def)) {
        if (phiBlock(phi) == kNone) return fail(phi, "is read on a path control reaches, but stands on control it does not (run -canonicalize first)");
        for (OpOperand &in : phi->getOpOperands())
          if (in.getOperandNumber() > 0 && phiEdge(phi, in.getOperandNumber()) != kNone) work.push_back(in.get());
        continue;
      }
      if (def->getParentRegion() != &fun.getGraph()) return fail(def, "is not a node of the graph");
      if (isa<StartOp, XCtrlOp, IfOp, RegionOp, LoopOp, ReturnOp>(def) || !(isa<EffectOp>(def) || isPure(def)))
        return fail(def, "is read as data, and son-schedule places only pure data nodes");
      SmallVector<Value, 8> ins = reads(def);
      for (Value in : ins)
        if (isa<CtrlType>(in.getType())) return fail(def, "reads control as data");
      work.append(ins.begin(), ins.end());
    }
    for (Operation &o : graph)
      if (isa<EffectOp>(o) && !live.contains(&o)) return fail(&o, "would be lost: its token comes to no son.return that control reaches (run -canonicalize first)");
    return success();
  }

  /// The earliest block a value is available in: the entry for a parameter, its region's block for a phi, and for a data node the
  /// deepest of its inputs' (they lie on one path of the dominator tree in a graph that schedules).
  FailureOr<unsigned> earliest(Value v) {
    if (isa<BlockArgument>(v)) return 0u;
    Operation *def = v.getDefiningOp();
    if (auto phi = dyn_cast<PhiOp>(def)) return phiBlock(phi);
    if (auto it = early.find(def); it != early.end()) return it->second;
    if (visiting.lookup(def)) return fail(def, "reads itself without a phi between");
    visiting[def] = 1;
    unsigned at = 0;
    for (Value in : reads(def)) {
      FailureOr<unsigned> b = earliest(in);
      if (failed(b)) return failure();
      if (domDepth[*b] > domDepth[at]) at = *b;
    }
    visiting[def] = 0;
    early[def] = at;
    return at;
  }

  /// Where a live data node or effect goes: the nearest common dominator of its uses (a phi's use is the edge's block, an if's or return's the
  /// block it ends), then up the dominator tree towards its earliest block, to the shallowest loop (the latest of equals).
  FailureOr<unsigned> place(Operation *op) {
    if (auto it = late.find(op); it != late.end()) return it->second;
    unsigned lca = kNone;
    for (OpOperand &use : op->getUses()) {
      Operation *user = nodeOf(use.getOwner());
      unsigned at = kNone;
      if (auto phi = dyn_cast<PhiOp>(user)) {
        if (live.contains(phi)) at = phiEdge(phi, use.getOperandNumber());
      } else if (auto i = dyn_cast<IfOp>(user)) at = blockAt(i.getCtrl());
      else if (auto r = dyn_cast<ReturnOp>(user)) at = blockAt(r.getCtrl());
      else if (live.contains(user)) {
        FailureOr<unsigned> b = place(user);
        if (failed(b)) return failure();
        at = *b;
      }
      if (at == kNone) continue;
      lca = lca == kNone ? at : meet(lca, at);
    }
    if (lca == kNone) return fail(op, "is live, but no use of it is reached");
    FailureOr<unsigned> first = earliest(op->getResult(0));
    if (failed(first)) return failure();
    if (!dominates(*first, lca)) return fail(op, "is used where its inputs are not all available");
    unsigned best = lca;
    for (unsigned b = lca; b != *first;) {
      b = idom[b];
      if (loopDepth[b] < loopDepth[best]) best = b;
    }
    late[op] = best;
    return best;
  }

  /// func.func and cf: the blocks in reverse postorder, a region's or loop's live phis its block's arguments, each block's data
  /// nodes and effects in an order their uses allow, then its exit as a branch, a conditional branch or a return.  Tokens are not
  /// written.  They are followed: wherever control has come, a Key has one token, what takes it is given that one and gives the
  /// next, and that one goes along every edge.  So on a path no token is taken twice and no effect runs that the path does not have.
  LogicalResult write() {
    for (Operation &o : graph) // a node that reads itself is refused here, before place follows its uses round
      if (live.contains(&o) && !isa<PhiOp>(o) && failed(earliest(o.getResult(0)))) return failure();
    for (Operation *op : live)
      if (!isa<PhiOp>(op) && failed(place(op))) return failure();
    OpBuilder b(fun);
    auto held = [](auto &&range) { return llvm::filter_to_vector(range, [](auto x) { return !isToken(x); }); };
    auto fn = func::FuncOp::create(b, fun.getLoc(), fun.getSymName(),
                                   b.getFunctionType(held(fun.getFunctionType().getInputs()), held(fun.getFunctionType().getResults())));
    SmallVector<Block *, 16> blocks(heads.size(), nullptr);
    blocks[0] = fn.addEntryBlock();
    for (unsigned blk : llvm::drop_begin(rpo)) {
      blocks[blk] = new Block();
      fn.getBody().push_back(blocks[blk]);
    }
    IRMapping map;
    map.map(held(graph.getArguments()), blocks[0]->getArguments());
    SmallVector<SmallVector<PhiOp, 2>, 16> phis(heads.size());
    SmallVector<SmallVector<Operation *, 8>, 16> placed(heads.size());
    for (Operation &o : graph) {
      if (!live.contains(&o)) continue;
      if (auto phi = dyn_cast<PhiOp>(o)) {
        unsigned at = phiBlock(phi);
        phis[at].push_back(phi);
        if (!isToken(phi)) map.map(phi.getResult(), blocks[at]->addArgument(phi.getType(), phi.getLoc()));
      } else {
        placed[late.lookup(&o)].push_back(&o);
      }
    }
    Operation *unmapped = nullptr; // a value read where it was not written: a scheduling fault, reported, never cloned across
    Operation *taken = nullptr;    // what is given a token that its Key has there no more (what reads it is then unmapped)
    auto get = [&](Operation *reader, Value v) {
      Value m = map.lookupOrNull(v);
      if (!m && !unmapped && !isToken(v)) unmapped = reader;
      return m;
    };
    SmallVector<llvm::SmallDenseMap<Type, Value, 2>, 16> tokens(heads.size()); // by block, as it ends: each Key's token
    for (unsigned blk : rpo) {
      auto &now = tokens[blk];
      if (blk) now = tokens[idom[blk]];
      for (Value v : graph.getArguments()) if (!blk && isToken(v)) now[v.getType()] = v;
      for (PhiOp phi : phis[blk]) if (isToken(phi)) now[phi.getType()] = phi;
      b.setInsertionPointToEnd(blocks[blk]);
      llvm::DenseSet<Operation *> done;
      llvm::DenseSet<Operation *> here(placed[blk].begin(), placed[blk].end());
      auto emit = [&](auto &&self, Operation *op) -> void { // its inputs placed in this block first
        if (!done.insert(op).second) return;
        SmallVector<Value, 8> ins = reads(op);
        for (Value in : ins)
          if (Operation *d = in.getDefiningOp(); d && here.contains(d)) self(self, d);
        for (Value in : ins) get(op, in);
        auto effect = dyn_cast<EffectOp>(op);
        if (effect && std::exchange(now[effect.getToken().getType()], effect.getNext()) != effect.getToken()) taken = op;
        if (unmapped || taken) return;
        if (!effect) return void(b.clone(*op, map));
        for (Operation &inner : effect.getBody().front().without_terminator()) b.clone(inner, map);
        for (auto [given, yielded] : llvm::zip(effect.getValues(), effect.getBody().front().getTerminator()->getOperands()))
          map.map(given, map.lookup(yielded));
      };
      for (Operation *op : placed[blk]) emit(emit, op);
      if (unmapped || taken) break;
      Operation *exit = exits[blk];
      SmallVector<Value, 4> args;
      if (auto i = dyn_cast<IfOp>(exit)) {
        Value pred = get(exit, i.getPred());
        if (unmapped) break;
        cf::CondBranchOp::create(b, i.getLoc(), pred, blocks[blockOf.lookup(i.getThenCtrl())], ValueRange{},
                                 blocks[blockOf.lookup(i.getElseCtrl())], ValueRange{});
      } else if (auto r = dyn_cast<ReturnOp>(exit)) {
        for (Value v : r.getValues()) if (isToken(v) && now[v.getType()] != v) taken = exit;
        for (Value v : held(r.getValues())) args.push_back(get(exit, v));
        if (unmapped || taken) break;
        func::ReturnOp::create(b, r.getLoc(), args);
      } else {
        unsigned head = blockOf.lookup(exit->getResult(0));
        auto brought = tokens[idom[head]]; // the tokens the block it enters begins with, on this edge
        for (PhiOp phi : phis[head]) {
          Value in = phi.getValues()[exitInput[blk]];
          if (isToken(in)) brought[in.getType()] = in;
          else args.push_back(get(phi, in));
        }
        if (brought != now) taken = exit;
        if (unmapped || taken) break;
        cf::BranchOp::create(b, exit->getLoc(), blocks[head], args);
      }
    }
    if (unmapped || taken) {
      fn.erase();
      return taken ? fail(taken, "is given a token that is taken already: on a path a Key has one token, and what takes it gives the next")
                   : fail(unmapped, "reads a value son-schedule did not place before it");
    }
    fun.erase();
    return success();
  }

  LogicalResult run() {
    if (failed(cfg()) || failed(dominators()) || failed(liveness())) return failure();
    return write();
  }
};

struct SonSchedulePass : PassWrapper<SonSchedulePass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(SonSchedulePass)
  StringRef getArgument() const override { return "son-schedule"; }
  StringRef getDescription() const override {
    return "Write each son.fun as a func.func of cf blocks, each data node and effect at its latest block in the shallowest loop (global code motion)";
  }
  void getDependentDialects(DialectRegistry &registry) const override {
    registry.insert<func::FuncDialect, cf::ControlFlowDialect, arith::ArithDialect>();
  }
  void runOnOperation() override {
    SmallVector<FunOp> funs;
    getOperation().walk([&](FunOp f) { funs.push_back(f); });
    for (FunOp f : funs) {
      Schedule s(f);
      if (failed(s.run())) return signalPassFailure();
    }
  }
};
} // namespace

void registerSonSchedulePass() { PassRegistration<SonSchedulePass>(); }

} // namespace mlir::son

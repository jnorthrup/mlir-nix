//===- MachToTrikeShed.cpp - a port as a ring, a full port's send as a call ----===//
//
// mach-to-trikeshed: each right becomes what it names, and each op the trikeshed ops that keep its law (Mach.td):
//
//   !mach.receive<q, [T...]>         !trikeshed.lane<ring q, T...>, the port's ring
//   !mach.send<q, [T...], @f>        the ring, and then what @f takes after its port, each the same way: a right is
//                                    its port's ring and its wiring, side by side, wherever it is handed
//   mach.port_allocate               trikeshed.lane
//   mach.make_send p(bound...)       nothing: p and bound are the right
//   mach.msg_send s, cells           where trikeshed.size is q, the fire; then trikeshed.append
//   mach.flush s                     where trikeshed.size is not 0, the fire; how many rows went
//   the fire                         a call of `@f.fire`, written once for each subscriber: the port's rows appended to
//                                    a slab (a ring of the same room in that function's frame) and the port drained
//                                    to nowhere; then a call of @f over the slab and what it is bound
//   mach.msg_receive p[k]            a trikeshed.take and a trikeshed.at for each column (one column: the at)
//   mach.msgcount p, mach.seqno p    trikeshed.size p, trikeshed.drained p
//   !mach.send<q, [T...]>            a right with no subscriber is the ring alone, and a send through it the append alone
//
// A send right is made by mach.make_send or is a function's argument, nothing else, and it is used to send, to flush,
// to bind and to hand down in a func.call, nothing else: so every use sees what the right was wired to.  A function
// that takes a right takes its cells; a call that hands one hands them.  A wiring that would fire a subscriber from
// inside its own fire has no end to its cells, and is refused there.
//
//===----------------------------------------------------------------------===//

#include "NixDialect/Mach.h"

#include "Composite/TrikeShed.h"
#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/Dialect/SCF/IR/SCF.h"
#include "mlir/IR/Builders.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/Interfaces/FunctionInterfaces.h"
#include "mlir/Pass/Pass.h"
#include "llvm/ADT/StringMap.h"

using namespace mlir;

namespace {

/// A port's ring.
Type ringOf(mach::ReceiveType port) { return composite::LaneType::get(port.getContext(), port.getBody(), port.getQlimit()); }
Type ringOf(mach::SendType right) { return composite::LaneType::get(right.getContext(), right.getBody(), right.getQlimit()); }

struct MachToTrikeShedPass : PassWrapper<MachToTrikeShedPass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(MachToTrikeShedPass)

  StringRef getArgument() const override { return "mach-to-trikeshed"; }
  StringRef getDescription() const override { return "Lower ports to trikeshed rings, and a full port's send to a call of its subscriber"; }
  void getDependentDialects(DialectRegistry &registry) const override {
    registry.insert<composite::TrikeShedDialect, arith::ArithDialect, scf::SCFDialect, func::FuncDialect>();
  }

  /// What each function of the module took before any was rewritten: a subscriber's arguments after its port are what a
  /// right wired to it carries.
  llvm::StringMap<SmallVector<Type>> taken;
  /// A send right that is a function's argument, and the arguments it became.
  DenseMap<Value, SmallVector<Value, 4>> handed;

  /// A type with its rights gone: a receive right is its port's ring; a send right that ring and then, in order, what
  /// its subscriber is bound, each the same way.  `firing` is the subscribers above this one on the way down.
  bool flat(Type t, SmallVectorImpl<Type> &out, SmallVectorImpl<StringRef> &firing, Operation *at) {
    if (auto port = dyn_cast<mach::ReceiveType>(t)) return out.push_back(ringOf(port)), true;
    auto right = dyn_cast<mach::SendType>(t);
    if (!right) return out.push_back(t), true;
    if (!right.getSubscriber()) return out.push_back(ringOf(right)), true; // it only appends: the ring is all of it
    StringRef subscriber = right.getSubscriber().getValue();
    auto found = taken.find(subscriber);
    if (found == taken.end() || found->second.empty() || !isa<mach::ReceiveType>(found->second.front()))
      return at->emitError() << "a send right is wired to @" << subscriber << ", which is no function here that takes a port", false;
    if (llvm::is_contained(firing, subscriber))
      return at->emitError() << "@" << subscriber << " would be fired from inside its own fire: a synapse that feeds back crosses a turn", false;
    out.push_back(ringOf(right));
    firing.push_back(subscriber);
    for (Type bound : ArrayRef<Type>(found->second).drop_front())
      if (!flat(bound, out, firing, at)) return false;
    firing.pop_back();
    return true;
  }
  bool flat(Type t, SmallVectorImpl<Type> &out, Operation *at) {
    SmallVector<StringRef> firing;
    return flat(t, out, firing, at);
  }

  /// A value with its rights gone, where it is used: a right made here is its port and what it was bound; a right
  /// handed to this function is the arguments it became; anything else is itself.
  bool cells(Value v, SmallVectorImpl<Value> &out, Operation *at) {
    if (!isa<mach::SendType>(v.getType())) return out.push_back(v), true;
    if (auto made = v.getDefiningOp<mach::MakeSendOp>()) {
      out.push_back(made.getName());
      for (Value bound : made.getBound())
        if (!cells(bound, out, at)) return false;
      return true;
    }
    auto it = handed.find(v);
    if (it == handed.end()) return at->emitOpError("takes a send right that mach.make_send did not make and no call handed down"), false;
    out.append(it->second.begin(), it->second.end());
    return true;
  }

  void runOnOperation() override {
    ModuleOp module = getOperation();
    MLIRContext *ctx = module.getContext();
    taken.clear();
    handed.clear();
    auto fail = [&] { signalPassFailure(); };

    SmallVector<FunctionOpInterface> functions;
    for (Operation &op : *module.getBody())
      if (auto f = dyn_cast<FunctionOpInterface>(&op)) {
        functions.push_back(f);
        taken[f.getName()] = SmallVector<Type>(f.getArgumentTypes());
      }

    // The ops, by what they do to a right; a right that anything else makes, takes or passes through is refused.
    SmallVector<Operation *> sends, flushes, reads, calls, makers, ports;
    bool sound = true;
    module.walk([&](Operation *op) {
      bool mach = op->getDialect() && op->getDialect()->getNamespace() == "mach";
      if (isa<mach::MsgSendOp>(op)) sends.push_back(op);
      else if (isa<mach::FlushOp>(op)) flushes.push_back(op);
      else if (isa<mach::MsgReceiveOp, mach::MsgCountOp, mach::SeqnoOp>(op)) reads.push_back(op);
      else if (isa<mach::MakeSendOp>(op)) makers.push_back(op);
      else if (isa<mach::PortAllocateOp>(op)) ports.push_back(op);
      else if (mach) sound = (op->emitOpError("has no mach-to-trikeshed lowering"), false);
      else if (isa<func::CallOp>(op)) calls.push_back(op);
      else if (llvm::any_of(op->getOperandTypes(), [](Type t) { return isa<mach::SendType>(t); }))
        sound = (op->emitOpError("takes a send right: one is sent to, flushed, bound or handed down in a func.call, nothing else"), false);
      if (!isa<mach::MakeSendOp>(op) && llvm::any_of(op->getResultTypes(), [](Type t) { return isa<mach::SendType>(t); }))
        sound = (op->emitOpError("gives a send right: one is made by mach.make_send or handed down, never passed back"), false);
      for (Region &region : op->getRegions())
        for (Block &block : region)
          if (!(isa<FunctionOpInterface>(op) && block.isEntryBlock()) &&
              llvm::any_of(block.getArgumentTypes(), [](Type t) { return isa<mach::SendType>(t); }))
            sound = (op->emitOpError("passes a send right through a block: one is handed down in a call, nothing else"), false);
    });
    for (FunctionOpInterface f : functions)
      if (llvm::any_of(f.getResultTypes(), [](Type t) { return isa<mach::SendType>(t); }))
        sound = (f->emitOpError("returns a send right: one is handed down, never back"), false);
    if (!sound) return fail();

    // A function that takes a right takes its cells: they stand after the right, which goes last (below).
    for (FunctionOpInterface f : functions) {
      if (f.isExternal()) continue;
      Block &entry = f.getFunctionBody().front();
      for (unsigned i = entry.getNumArguments(); i-- > 0;) {
        BlockArgument right = entry.getArgument(i);
        if (!isa<mach::SendType>(right.getType())) continue;
        SmallVector<Type> types;
        if (!flat(right.getType(), types, f)) return fail();
        auto &became = handed[right];
        for (auto [k, t] : llvm::enumerate(types)) became.push_back(entry.insertArgument(i + 1 + k, t, right.getLoc()));
      }
    }

    Type index = IndexType::get(ctx);
    // A subscriber's fire, written once: `@f.fire`, over the port and what the right is bound.  It is SynapseRing.kt's
    // flush: the port's rows are taken out into a slab (a ring of the port's room, in this function's frame, so it
    // lives as long as the fire) and the port is empty before the subscriber runs, so what the subscriber sets off (a
    // row fed back to this very port too) finds a fresh ring; then the subscriber over the slab, with what it is
    // bound.  It gives how many rows went.
    llvm::StringMap<func::FuncOp> fires;
    auto fireOf = [&](mach::SendType right, Operation *at) -> func::FuncOp {
      StringRef subscriber = right.getSubscriber().getValue();
      func::FuncOp &fire = fires[subscriber];
      if (fire) return fire;
      SmallVector<Type> inputs;
      if (!flat(right, inputs, at)) return nullptr;
      Location loc = at->getLoc();
      OpBuilder b(ctx);
      fire = func::FuncOp::create(b, loc, (subscriber + ".fire").str(), FunctionType::get(ctx, inputs, {index}));
      fire.setPrivate();
      module.push_back(fire);
      b.setInsertionPointToStart(fire.addEntryBlock());
      Value port = fire.getArgument(0), slab = composite::LaneOp::create(b, loc, ringOf(right));
      auto rows = scf::ForOp::create(b, loc, arith::ConstantIndexOp::create(b, loc, 0),
                                     composite::SizeOp::create(b, loc, index, port), arith::ConstantIndexOp::create(b, loc, 1));
      {
        OpBuilder::InsertionGuard guard(b);
        b.setInsertionPoint(rows.getBody()->getTerminator());
        SmallVector<Value> cells;
        for (auto [column, cell] : llvm::enumerate(right.getBody())) {
          Value one = right.getBody().size() == 1 ? port
              : composite::TakeOp::create(b, loc, composite::LaneType::get(ctx, {cell}, right.getQlimit()), port,
                                          arith::ConstantIndexOp::create(b, loc, column)).getResult();
          cells.push_back(composite::AtOp::create(b, loc, cell, one, rows.getInductionVar()));
        }
        composite::AppendOp::create(b, loc, index, slab, cells);
      }
      Value went = composite::DrainOp::create(b, loc, index, port, Value());
      SmallVector<Value> handed{slab};
      llvm::append_range(handed, fire.getArguments().drop_front());
      func::CallOp::create(b, loc, right.getSubscriber(), TypeRange(), ValueRange(handed));
      func::ReturnOp::create(b, loc, ValueRange{went});
      return fire;
    };
    auto fire = [&](OpBuilder &b, Location loc, mach::SendType right, ArrayRef<Value> ends) -> Value {
      func::FuncOp f = fireOf(right, b.getInsertionBlock()->getParentOp());
      if (!f) return {};
      return func::CallOp::create(b, loc, f, ValueRange(ends)).getResult(0);
    };

    for (Operation *op : sends) {
      auto send = cast<mach::MsgSendOp>(op);
      mach::SendType right = send.getRemote().getType();
      SmallVector<Value> ends;
      SmallVector<Type> wired;
      if (!flat(right, wired, op) || !cells(send.getRemote(), ends, op)) return fail();
      OpBuilder b(op);
      Location loc = op->getLoc();
      if (right.getSubscriber()) { // a wired right: a full port fires before it takes the row
        Value n = composite::SizeOp::create(b, loc, index, ends[0]);
        Value full = arith::CmpIOp::create(b, loc, arith::CmpIPredicate::eq, n, arith::ConstantIndexOp::create(b, loc, right.getQlimit()));
        auto fired = scf::IfOp::create(b, loc, full, /*withElseRegion=*/false);
        b.setInsertionPoint(fired.thenBlock()->getTerminator());
        if (!fire(b, loc, right, ends)) return fail();
        b.setInsertionPointAfter(fired);
      }
      send.getRow().replaceAllUsesWith(composite::AppendOp::create(b, loc, index, ends[0], send.getBody()));
      op->erase();
    }

    for (Operation *op : flushes) {
      auto flush = cast<mach::FlushOp>(op);
      mach::SendType right = flush.getRemote().getType();
      SmallVector<Value> ends;
      SmallVector<Type> wired;
      if (!flat(right, wired, op) || !cells(flush.getRemote(), ends, op)) return fail();
      OpBuilder b(op);
      Location loc = op->getLoc();
      Value zero = arith::ConstantIndexOp::create(b, loc, 0);
      Value held = arith::CmpIOp::create(b, loc, arith::CmpIPredicate::ne, composite::SizeOp::create(b, loc, index, ends[0]), zero);
      auto fired = scf::IfOp::create(b, loc, TypeRange{index}, held, /*withElseRegion=*/true);
      b.setInsertionPointToStart(fired.thenBlock());
      Value went = fire(b, loc, right, ends);
      if (!went) return fail();
      scf::YieldOp::create(b, loc, ValueRange{went});
      b.setInsertionPointToStart(fired.elseBlock());
      scf::YieldOp::create(b, loc, ValueRange{zero});
      flush.getWent().replaceAllUsesWith(fired.getResult(0));
      op->erase();
    }

    for (Operation *op : calls) {
      if (llvm::none_of(op->getOperandTypes(), [](Type t) { return isa<mach::SendType>(t); })) continue;
      auto call = cast<func::CallOp>(op);
      SmallVector<Value> operands;
      for (Value v : call.getOperands())
        if (!cells(v, operands, op)) return fail();
      OpBuilder b(op);
      auto down = func::CallOp::create(b, op->getLoc(), call.getCalleeAttr(), op->getResultTypes(), ValueRange(operands));
      op->replaceAllUsesWith(down->getResults());
      op->erase();
    }

    for (Operation *op : reads) {
      OpBuilder b(op);
      Location loc = op->getLoc();
      if (auto receive = dyn_cast<mach::MsgReceiveOp>(op)) {
        unsigned room = receive.getName().getType().getQlimit();
        for (auto [column, cell] : llvm::enumerate(op->getResults())) {
          // A port of one cell is its own column.
          Value one = op->getNumResults() == 1 ? Value(receive.getName())
              : composite::TakeOp::create(b, loc, composite::LaneType::get(ctx, {cell.getType()}, room),
                                          receive.getName(), arith::ConstantIndexOp::create(b, loc, column));
          cell.replaceAllUsesWith(composite::AtOp::create(b, loc, cell.getType(), one, receive.getAt()));
        }
      } else if (auto count = dyn_cast<mach::MsgCountOp>(op)) {
        op->replaceAllUsesWith(ValueRange{composite::SizeOp::create(b, loc, index, count.getName())});
      } else {
        op->replaceAllUsesWith(ValueRange{composite::DrainedOp::create(b, loc, index, cast<mach::SeqnoOp>(op).getName())});
      }
      op->erase();
    }

    // The rights themselves: every use has been written out, so a make_send and a right in a signature go.
    for (Operation *op : makers) op->dropAllReferences();
    for (Operation *op : makers) {
      if (!op->use_empty()) return op->emitOpError("makes a right that is used other than to send, to flush, to bind or to hand down"), fail();
      op->erase();
    }
    for (Operation *op : ports) {
      OpBuilder b(op);
      op->replaceAllUsesWith(ValueRange{composite::LaneOp::create(b, op->getLoc(), ringOf(cast<mach::PortAllocateOp>(op).getName().getType()))});
      op->erase();
    }
    for (FunctionOpInterface f : functions) {
      if (f.isExternal()) continue;
      Block &entry = f.getFunctionBody().front();
      for (unsigned i = entry.getNumArguments(); i-- > 0;)
        if (isa<mach::SendType>(entry.getArgument(i).getType())) {
          if (!entry.getArgument(i).use_empty()) return f->emitOpError("uses a right it was handed other than to send, to flush, to bind or to hand down"), fail();
          entry.eraseArgument(i);
        }
    }

    // What is left names a port: every value, block argument and signature that did names its ring.
    auto ring = [](Type t) { auto port = dyn_cast<mach::ReceiveType>(t); return port ? ringOf(port) : t; };
    module.walk([&](Operation *op) {
      for (Value result : op->getResults()) result.setType(ring(result.getType()));
      for (Region &region : op->getRegions())
        for (Block &block : region)
          for (BlockArgument argument : block.getArguments()) argument.setType(ring(argument.getType()));
    });
    for (FunctionOpInterface f : functions) {
      SmallVector<Type> inputs;
      if (f.isExternal()) {
        for (Type t : taken[f.getName()])
          if (!flat(t, inputs, f)) return fail();
      } else {
        llvm::append_range(inputs, f.getFunctionBody().front().getArgumentTypes());
      }
      f.setFunctionTypeAttr(TypeAttr::get(FunctionType::get(ctx, inputs, llvm::map_to_vector(f.getResultTypes(), ring))));
    }
  }
};

} // namespace

namespace mlir::mach {
void registerMachToTrikeShedPass() { PassRegistration<MachToTrikeShedPass>(); }
} // namespace mlir::mach

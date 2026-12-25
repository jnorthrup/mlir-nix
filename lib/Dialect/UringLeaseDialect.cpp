//===- UringLeaseDialect.cpp - uring, the law of linear values, and their lowering ---===//

#include "NixDialect/UringLease.h"

#include "Composite/TrikeShed.h"
#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/IR/Builders.h"
#include "mlir/IR/DialectImplementation.h"
#include "mlir/Pass/Pass.h"
#include "llvm/ADT/TypeSwitch.h"

#include "NixDialect/UringDialect.cpp.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/UringTypes.cpp.inc"

#define GET_OP_CLASSES
#include "NixDialect/Uring.cpp.inc"

using namespace mlir;

void uring::UringDialect::initialize() {
  addTypes<
#define GET_TYPEDEF_LIST
#include "NixDialect/UringTypes.cpp.inc"
      >();
  addOperations<
#define GET_OP_LIST
#include "NixDialect/Uring.cpp.inc"
      >();
}

static Operation *consumerOf(Value linear) {
  return *llvm::find_if(linear.getUsers(), [](Operation *user) { return user->hasTrait<linear::Consumes>(); });
}

/// LinearTraits.h's law.  What an op gives can still read what it was given unless it is a number; so can what the ops
/// around it give, when it stands in a region of theirs.
LogicalResult linear::verifyMustConsumeOnce(Operation *op) {
  Block *block = op->getBlock();
  for (Value made : op->getResults()) {
    for (Operation *user : made.getUsers())
      if (user->getDialect() != op->getDialect()) return op->emitOpError("gives what only its own dialect takes, not ") << user->getName();
    auto ends = llvm::count_if(made.getUsers(), [](Operation *user) { return user->hasTrait<Consumes>(); });
    if (ends != 1) return op->emitOpError("gives what is consumed exactly once, not ") << ends << " times";
    Operation *end = consumerOf(made);
    if (end->getBlock() != block) return op->emitOpError("gives what is consumed in the block that made it");
    SmallVector<Value> reach{made};
    llvm::DenseSet<Value> seen{made};
    while (!reach.empty())
      for (Operation *user : reach.pop_back_val().getUsers()) {
        if (user == end) continue;
        Operation *at = block->findAncestorOpInBlock(*user);
        if (!at || !at->isBeforeInBlock(end)) return user->emitOpError("reads what ") << end->getName() << " has consumed";
        for (Operation *around = user; around != block->getParentOp(); around = around->getParentOp())
          for (Value given : around->getResults())
            if (!given.getType().isIntOrIndexOrFloat() && seen.insert(given).second) reach.push_back(given);
      }
  }
  return success();
}

LogicalResult uring::LeaseType::verify(function_ref<InFlightDiagnostic()> emitError, unsigned room, ArrayRef<Type> cells) {
  if (!llvm::isPowerOf2_32(room)) return emitError() << "a ring holds a power of two of rows, not " << room;
  for (Type cell : cells)
    if (!cell.isIntOrFloat()) return emitError() << "a ring's cells are integers or floats, not " << cell;
  return success();
}

/// Between a lease and its release the ring is only read, by whatever column of it it is named.
LogicalResult uring::AcquireOp::verify() {
  Operation *end = consumerOf(getLease());
  Value ring = getRing();
  while (auto column = ring.getDefiningOp<composite::TakeOp>()) ring = column.getOf();
  SmallVector<Value> names{ring};
  while (!names.empty())
    for (Operation *user : names.pop_back_val().getUsers()) {
      Operation *at = end->getBlock()->findAncestorOpInBlock(*user);
      if (auto column = dyn_cast<composite::TakeOp>(user)) names.push_back(column.getValue());
      else if (at && (*this)->isBeforeInBlock(at) && at->isBeforeInBlock(end) && !isa<composite::SizeOp, composite::AtOp, composite::DrainedOp>(user))
        return user->emitOpError("takes a ring whose rows are leased: until uring.release it is only read");
    }
  return success();
}

LogicalResult uring::WindowOp::verify() {
  auto columns = llvm::map_to_vector(getLease().getType().getCells(), [](Type cell) -> Type { return composite::SeriesType::get(cell.getContext(), cell); });
  if (TypeRange(columns) != getColumns().getTypes()) return emitOpError("gives a series for each cell of ") << getLease().getType();
  return success();
}

namespace {
struct LinearToTrikeShedPass : PassWrapper<LinearToTrikeShedPass, OperationPass<func::FuncOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(LinearToTrikeShedPass)
  StringRef getArgument() const override { return "linear-to-trikeshed"; }
  StringRef getDescription() const override { return "Lower leases and borrows to the trikeshed rings they are of"; }
  void getDependentDialects(DialectRegistry &registry) const override { registry.insert<composite::TrikeShedDialect, arith::ArithDialect>(); }

  /// A window's column: `at` and `size` of it read the ring itself, whose rows the verifier holds still; what else takes
  /// it takes a series of those rows.
  static void read(OpBuilder &b, Location loc, Value view, Value column, Value held) {
    Type cell = cast<composite::SeriesType>(view.getType()).getElement();
    for (Operation *user : llvm::make_early_inc_range(view.getUsers())) {
      Value now = isa<composite::SizeOp>(user) ? held : Value();
      if (auto at = dyn_cast<composite::AtOp>(user)) now = composite::AtOp::create(b = OpBuilder(at), loc, cell, column, at.getIndex());
      if (!now) continue;
      user->getResult(0).replaceAllUsesWith(now);
      user->erase();
    }
    if (view.use_empty()) return;
    b.setInsertionPointAfterValue(view);
    auto rows = composite::SeriesOp::create(b, loc, view.getType(), held);
    Block *each = b.createBlock(&rows.getAt(), {}, TypeRange{b.getIndexType()}, {loc});
    composite::YieldOp::create(b, loc, ValueRange{composite::AtOp::create(b, loc, cell, column, each->getArgument(0))});
    view.replaceAllUsesWith(rows);
  }

  void runOnOperation() override {
    SmallVector<Operation *> made;
    getOperation().walk([&](Operation *op) { if (op->hasTrait<linear::MustConsumeOnce>()) made.push_back(op); });
    for (Operation *op : made) {
      OpBuilder b(op);
      Location loc = op->getLoc();
      Type index = b.getIndexType(), cell = op->getOperand(0).getType();
      bool leased = isa<uring::AcquireOp>(op);
      // A borrow's cell stands in the function's entry block, where a lane does; the append below begins each loan anew.
      OpBuilder top = OpBuilder::atBlockBegin(&getOperation().front());
      Value ring = leased ? op->getOperand(0) : composite::LaneOp::create(top, loc, composite::LaneType::get(b.getContext(), {cell}, 1)).getResult();
      Value held = leased ? composite::SizeOp::create(b, loc, index, ring) : composite::AppendOp::create(b, loc, index, ring, op->getOperand(0)).getResult();
      for (Operation *user : llvm::make_early_inc_range(op->getUsers())) {
        b.setInsertionPoint(user);
        if (auto window = dyn_cast<uring::WindowOp>(user)) {
          for (auto [k, view] : llvm::enumerate(window.getColumns())) {
            b.setInsertionPoint(user);
            Type element = cast<composite::SeriesType>(view.getType()).getElement();
            read(b, loc, view, window.getNumResults() == 1 ? ring : composite::TakeOp::create(b, loc, composite::LaneType::get(b.getContext(), {element},
                cast<composite::LaneType>(cell).getRing()), ring, arith::ConstantIndexOp::create(b, loc, k)).getResult(), held);
          }
        } else if (auto write = dyn_cast<mvs::WriteOp>(user)) composite::AppendOp::create(b, loc, index, ring, write.getValue());
        else user->getResult(0).replaceAllUsesWith(leased ? composite::DrainOp::create(b, loc, index, ring, Value()).getResult()
                                                          : composite::AtOp::create(b, loc, cell, ring, arith::ConstantIndexOp::create(b, loc, 0)).getResult());
        user->erase();
      }
      op->erase();
    }
  }
};
} // namespace

void linear::registerLinearToTrikeShedPass() { PassRegistration<LinearToTrikeShedPass>(); }

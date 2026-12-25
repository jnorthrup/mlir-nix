//===- DeonticDialect.cpp - The dialect generated from DeonticOps.td --------===//

#include "NixDialect/Deontic.h"

#include "mlir/IR/Builders.h"
#include "mlir/IR/DialectImplementation.h"
#include "mlir/Interfaces/FunctionInterfaces.h"
#include "llvm/ADT/TypeSwitch.h"

#include "NixDialect/DeonticDialect.cpp.inc"
#include "NixDialect/DeonticEnums.cpp.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/DeonticTypes.cpp.inc"

#define GET_OP_CLASSES
#include "NixDialect/Deontic.cpp.inc"

namespace mlir::deontic {

void DeonticDialect::initialize() {
  addTypes<
#define GET_TYPEDEF_LIST
#include "NixDialect/DeonticTypes.cpp.inc"
      >();
  addOperations<
#define GET_OP_LIST
#include "NixDialect/Deontic.cpp.inc"
      >();
}

LogicalResult OutcomeType::verify(function_ref<InFlightDiagnostic()> emitError, Type ok, Type fail) {
  if (!isa<FailureType>(fail)) return emitError() << "an outcome that is no Ok is a !deontic.failure, not " << fail;
  if (isa<CapType>(ok)) return emitError() << "an outcome admits a value, not the authority " << ok;
  return success();
}

/// A cap is the scope's: what a function is handed, or what deontic.with_layer gives its body.
LogicalResult GateOp::verify() {
  auto cap = dyn_cast<BlockArgument>(getCap());
  if (!cap || !cap.getOwner()->isEntryBlock() || !isa_and_nonnull<FunctionOpInterface, WithLayerOp>(cap.getOwner()->getParentOp()))
    return emitOpError("acts by a cap that a deontic.with_layer gave or its function was handed, not one that an op made");
  if (getOnDeny() == FailureKind::ChannelFull) return emitOpError("refuses with drop or escalate_to_pony: channel_full is the want of credit");
  return success();
}

LogicalResult GateOp::verifySymbolUses(SymbolTableCollection &symbols) {
  if (!symbols.lookupNearestSymbolFrom<PolicyOp>(getOperation(), getPolicyAttr()))
    return emitOpError("is decided by ") << getPolicyAttr() << ", which is no deontic.policy of this module";
  return success();
}

/// A region that takes one value and yields what its op gives.
static LogicalResult verifyRegion(Operation *op, Region &region, Type takes) {
  if (region.getArgumentTypes() != ArrayRef<Type>(takes)) return op->emitOpError("has a region that takes ") << takes;
  if (region.front().getTerminator()->getOperandTypes() != op->getResultTypes()) return op->emitOpError("gives what its regions yield");
  return success();
}

LogicalResult OutcomeFoldOp::verify() {
  if (failed(verifyRegion(*this, getIfOk(), getOutcome().getType().getOk()))) return failure();
  return verifyRegion(*this, getIfFail(), getOutcome().getType().getFail());
}

LogicalResult WithLayerOp::verify() {
  if (llvm::any_of(getResultTypes(), llvm::IsaPred<CapType>)) return emitOpError("keeps its cap: what a scope holds does not leave it");
  return verifyRegion(*this, getBody(), CapType::get(getContext(), getElement().getType()));
}

} // namespace mlir::deontic

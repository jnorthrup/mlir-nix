//===- LinearTraits.h - a value that is consumed exactly once ----------------===//
//
// The two traits of UringLease.td's linear values; the check is in lib/Dialect/UringLeaseDialect.cpp.
//
//===----------------------------------------------------------------------===//
#ifndef NIXDIALECT_LINEARTRAITS_H
#define NIXDIALECT_LINEARTRAITS_H

#include "mlir/IR/OpDefinition.h"

namespace mlir::linear {
LogicalResult verifyMustConsumeOnce(Operation *op);

/// An op whose results are linear.  Only its own dialect's ops take one, so it is not returned, stored, yielded or handed
/// to a call; exactly one of them Consumes it, in the block that made it; and nothing reads it after that, nor reads what
/// a view of it gave, through however many ops that went.
template <typename ConcreteType> class MustConsumeOnce : public OpTrait::TraitBase<ConcreteType, MustConsumeOnce> {
public:
  static LogicalResult verifyTrait(Operation *op) { return verifyMustConsumeOnce(op); }
};

/// The op that consumes a linear operand.
template <typename ConcreteType> class Consumes : public OpTrait::TraitBase<ConcreteType, Consumes> {};
} // namespace mlir::linear

#endif // NIXDIALECT_LINEARTRAITS_H

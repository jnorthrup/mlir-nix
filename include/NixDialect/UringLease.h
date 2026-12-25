//===- UringLease.h - the uring and mvs dialects ------------------------------===//
//
// Generated from NixDialect/UringLease.td; uring is in lib/Dialect/UringLeaseDialect.cpp, mvs in MvsDialect.cpp.
//
//===----------------------------------------------------------------------===//
#ifndef NIXDIALECT_URINGLEASE_H
#define NIXDIALECT_URINGLEASE_H

#include "mlir/Bytecode/BytecodeOpInterface.h"
#include "mlir/IR/BuiltinTypes.h"
#include "mlir/IR/Dialect.h"
#include "mlir/IR/OpDefinition.h"
#include "mlir/IR/OpImplementation.h"
#include "mlir/Interfaces/SideEffectInterfaces.h"

#include "NixDialect/LinearTraits.h"

#include "NixDialect/MvsDialect.h.inc"
#include "NixDialect/UringDialect.h.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/MvsTypes.h.inc"
#define GET_TYPEDEF_CLASSES
#include "NixDialect/UringTypes.h.inc"

#define GET_OP_CLASSES
#include "NixDialect/Mvs.h.inc"
#define GET_OP_CLASSES
#include "NixDialect/Uring.h.inc"

namespace mlir::linear {
/// linear-to-trikeshed: a lease as reads of its ring and a drain, a borrow as a ring with room for one row.
void registerLinearToTrikeShedPass();
} // namespace mlir::linear

#endif // NIXDIALECT_URINGLEASE_H

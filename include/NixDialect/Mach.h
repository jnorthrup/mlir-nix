//===- Mach.h - a kernel's channels as a dialect ------------------------------===//
//
// Generated from NixDialect/Mach.td; the dialect is in lib/Dialect/MachDialect.cpp.
//
//===----------------------------------------------------------------------===//
#ifndef NIXDIALECT_MACH_H
#define NIXDIALECT_MACH_H

#include "mlir/Bytecode/BytecodeOpInterface.h"
#include "mlir/IR/BuiltinAttributes.h"
#include "mlir/IR/BuiltinTypes.h"
#include "mlir/IR/Dialect.h"
#include "mlir/IR/OpDefinition.h"
#include "mlir/IR/OpImplementation.h"
#include "mlir/IR/SymbolTable.h"
#include "mlir/Interfaces/SideEffectInterfaces.h"

#include "NixDialect/MachDialect.h.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/MachTypes.h.inc"

#define GET_OP_CLASSES
#include "NixDialect/Mach.h.inc"

namespace mlir::mach {
/// mach-to-trikeshed (lib/Dialect/MachToTrikeShed.cpp): a port as a ring, a full port's send as a call of its subscriber.
void registerMachToTrikeShedPass();
} // namespace mlir::mach

#endif // NIXDIALECT_MACH_H

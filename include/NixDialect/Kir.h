//===- Kir.h - Kotlin backend IR as a dialect ------------------------------===//
//
// Generated from NixDialect/Kir.td; the dialect is in lib/Dialect/KirDialect.cpp.
//
//===----------------------------------------------------------------------===//
#ifndef NIXDIALECT_KIR_H
#define NIXDIALECT_KIR_H

#include "mlir/Bytecode/BytecodeOpInterface.h"
#include "mlir/IR/BuiltinAttributes.h"
#include "mlir/IR/BuiltinTypes.h"
#include "mlir/IR/Dialect.h"
#include "mlir/IR/OpDefinition.h"
#include "mlir/IR/OpImplementation.h"
#include "mlir/IR/SymbolTable.h"
#include "mlir/Interfaces/ControlFlowInterfaces.h"
#include "mlir/Interfaces/SideEffectInterfaces.h"

#include "NixDialect/KirDialect.h.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/KirTypes.h.inc"

#define GET_OP_CLASSES
#include "NixDialect/Kir.h.inc"

namespace mlir::kir {
/// kir-to-std (KirToStd.cpp): kir's numeric core in func, cf, arith and memref.
void registerKirToStdPass();
} // namespace mlir::kir

#endif // NIXDIALECT_KIR_H

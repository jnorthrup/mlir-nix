//===- Deontic.h - the deontic dialect ----------------------------------------===//
//
// Generated from NixDialect/DeonticOps.td; the dialect is in lib/Dialect/DeonticDialect.cpp.
//
//===----------------------------------------------------------------------===//
#ifndef NIXDIALECT_DEONTIC_H
#define NIXDIALECT_DEONTIC_H

#include "mlir/Bytecode/BytecodeOpInterface.h"
#include "mlir/IR/BuiltinAttributes.h"
#include "mlir/IR/BuiltinTypes.h"
#include "mlir/IR/Dialect.h"
#include "mlir/IR/OpDefinition.h"
#include "mlir/IR/OpImplementation.h"
#include "mlir/IR/SymbolTable.h"
#include "mlir/Interfaces/SideEffectInterfaces.h"

#include "NixDialect/DeonticDialect.h.inc"
#include "NixDialect/DeonticEnums.h.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/DeonticTypes.h.inc"

#define GET_OP_CLASSES
#include "NixDialect/Deontic.h.inc"

#endif // NIXDIALECT_DEONTIC_H

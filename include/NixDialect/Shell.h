//===- Shell.h - the nix-std shell line as a dialect ------------------------===//
//
// Generated from NixDialect/Shell.td; the dialect is in lib/Dialect/ShellDialect.cpp.
//
//===----------------------------------------------------------------------===//
#ifndef NIXDIALECT_SHELL_H
#define NIXDIALECT_SHELL_H

#include "mlir/Bytecode/BytecodeOpInterface.h"
#include "mlir/IR/BuiltinAttributes.h"
#include "mlir/IR/BuiltinTypes.h"
#include "mlir/IR/Dialect.h"
#include "mlir/IR/OpDefinition.h"
#include "mlir/IR/OpImplementation.h"
#include "mlir/Interfaces/SideEffectInterfaces.h"

#include "NixDialect/ShellDialect.h.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/ShellTypes.h.inc"

#include "NixDialect/ShellEnums.h.inc"

#define GET_OP_CLASSES
#include "NixDialect/Shell.h.inc"

namespace mlir::shell {
/// shell-to-nix (lib/Dialect/ShellToNix.cpp): the plan as the nix expression NixStd writes as text.
void registerShellToNixPass();
} // namespace mlir::shell

#endif // NIXDIALECT_SHELL_H

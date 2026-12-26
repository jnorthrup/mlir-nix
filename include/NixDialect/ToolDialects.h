//===- ToolDialects.h - the dialects mlnix-opt and the C surface register -===//
//
// mlnix-opt (tools/mlnix-opt.cpp) and the C surface (tools/mlnix-c.cpp, what TrikeShed's mlirMain links) read the same
// modules, so they register the same dialects: the Nix family, TrikeShed, and the upstream ones the lowerings make.
// Header only: the tools link those upstream dialects, MLIRNix does not.
//
//===----------------------------------------------------------------------===//
#ifndef NIXDIALECT_TOOLDIALECTS_H
#define NIXDIALECT_TOOLDIALECTS_H

#include "Composite/TrikeShed.h"
#include "NixDialect/Life.h"
#include "NixDialect/Mach.h"
#include "NixDialect/NixDialect.h"
#include "NixDialect/Shell.h"
#include "NixDialect/UringLease.h"
#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/Async/IR/Async.h"
#include "mlir/Dialect/ControlFlow/IR/ControlFlowOps.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/Dialect/MemRef/IR/MemRef.h"
#include "mlir/Dialect/SCF/IR/SCF.h"

namespace mlir::nix {
inline void registerToolDialects(DialectRegistry &registry) {
  registry.insert<arith::ArithDialect, async::AsyncDialect, cf::ControlFlowDialect, func::FuncDialect, memref::MemRefDialect, scf::SCFDialect>();
  registerNixDialects(registry);
  registry.insert<shell::ShellDialect>();
  registry.insert<life::LifeDialect>(); // its own library (MLIRLife); the evaluator does not register it
  registry.insert<mach::MachDialect>();
  registry.insert<uring::UringDialect, mvs::MvsDialect>();
  composite::registerTrikeShedDialect(registry);
}
} // namespace mlir::nix

#endif // NIXDIALECT_TOOLDIALECTS_H

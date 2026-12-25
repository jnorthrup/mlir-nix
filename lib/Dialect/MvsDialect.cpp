//===- MvsDialect.cpp - mvs, generated from UringLease.td -------------------===//
//
// Its law and its lowering are UringLeaseDialect.cpp's; the generated code of two dialects does not go in one file.
//
//===----------------------------------------------------------------------===//

#include "NixDialect/UringLease.h"

#include "mlir/IR/Builders.h"
#include "mlir/IR/DialectImplementation.h"
#include "llvm/ADT/TypeSwitch.h"

#include "NixDialect/MvsDialect.cpp.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/MvsTypes.cpp.inc"

#define GET_OP_CLASSES
#include "NixDialect/Mvs.cpp.inc"

void mlir::mvs::MvsDialect::initialize() {
  addTypes<
#define GET_TYPEDEF_LIST
#include "NixDialect/MvsTypes.cpp.inc"
      >();
  addOperations<
#define GET_OP_LIST
#include "NixDialect/Mvs.cpp.inc"
      >();
}

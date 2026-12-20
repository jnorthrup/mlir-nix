//===- MachDialect.cpp - The dialect generated from Mach.td ----------------===//

#include "NixDialect/Mach.h"

#include "mlir/IR/Builders.h"
#include "mlir/IR/DialectImplementation.h"
#include "mlir/Interfaces/FunctionInterfaces.h"
#include "llvm/ADT/TypeSwitch.h"

#include "NixDialect/MachDialect.cpp.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/MachTypes.cpp.inc"

#define GET_OP_CLASSES
#include "NixDialect/Mach.cpp.inc"

namespace mlir::mach {

void MachDialect::initialize() {
  addTypes<
#define GET_TYPEDEF_LIST
#include "NixDialect/MachTypes.cpp.inc"
      >();
  addOperations<
#define GET_OP_LIST
#include "NixDialect/Mach.cpp.inc"
      >();
}

/// A port is a ring in the frame of the function that allocates it (trikeshed.lane's rule), and a message is a row of it.
LogicalResult PortAllocateOp::verify() {
  ReceiveType name = getName().getType();
  if (!llvm::isPowerOf2_32(name.getQlimit()))
    return emitOpError("allocates a port that is a ring: its qlimit is a power of two, not ") << name.getQlimit();
  for (Type cell : name.getBody())
    if (!isa<IntegerType, FloatType>(cell)) return emitOpError("makes a port of integer or float cells, not ") << cell;
  if (!isa<FunctionOpInterface>(getOperation()->getParentOp()) || !getOperation()->getBlock()->isEntryBlock())
    return emitOpError("stands in the entry block of its function: the port lives until that function returns");
  return success();
}

/// The send right is to the port it was made from: the same room, the same cells.
LogicalResult MakeSendOp::verify() {
  ReceiveType name = getName().getType();
  SendType right = getRight().getType();
  if (name.getQlimit() != right.getQlimit() || name.getBody() != right.getBody())
    return emitOpError("makes a send right to another port than ") << name;
  return success();
}

/// The subscriber takes the port and then what the right is bound, and gives nothing back.
LogicalResult MakeSendOp::verifySymbolUses(SymbolTableCollection &symbols) {
  FlatSymbolRefAttr wired = getRight().getType().getSubscriber();
  if (!wired) return getBound().empty() ? success() : emitOpError("binds nothing to a right with no subscriber: nothing is handed them");
  auto subscriber = symbols.lookupNearestSymbolFrom<FunctionOpInterface>(getOperation(), wired);
  if (!subscriber) return emitOpError("wires its port to ") << wired << ", which is no function of this module";
  SmallVector<Type> handed{getName().getType()};
  llvm::append_range(handed, getBound().getTypes());
  if (subscriber.getArgumentTypes() != ArrayRef<Type>(handed) || !subscriber.getResultTypes().empty())
    return emitOpError("hands ") << wired << " its port and then what it is bound, and takes nothing back";
  return success();
}

LogicalResult MsgSendOp::verify() {
  SendType remote = getRemote().getType();
  if (TypeRange(remote.getBody()) != getBody().getTypes())
    return emitOpError("sends the cells of its port, ") << remote;
  return success();
}

LogicalResult FlushOp::verify() {
  if (!getRemote().getType().getSubscriber()) return emitOpError("flushes a port through a wired right: this one has no subscriber to run");
  return success();
}

LogicalResult MsgReceiveOp::verify() {
  ReceiveType name = getName().getType();
  if (TypeRange(name.getBody()) != getBody().getTypes())
    return emitOpError("receives the cells of its port, ") << name;
  return success();
}

} // namespace mlir::mach

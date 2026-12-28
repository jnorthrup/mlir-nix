//===- KirDialect.cpp - Kotlin backend IR -----------------------------------===//

#include "NixDialect/Kir.h"
#include "NixDialect/Son.h"

#include "mlir/IR/DialectImplementation.h"
#include "llvm/ADT/StringSwitch.h"
#include "llvm/ADT/TypeSwitch.h"

#include "NixDialect/KirDialect.cpp.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/KirTypes.cpp.inc"

#define GET_OP_CLASSES
#include "NixDialect/Kir.cpp.inc"

namespace mlir::kir {

void KirDialect::initialize() {
  addTypes<
#define GET_TYPEDEF_LIST
#include "NixDialect/KirTypes.cpp.inc"
      >();
  addOperations<
#define GET_OP_LIST
#include "NixDialect/Kir.cpp.inc"
      >();
}

/// A cast that checks throws when its check fails, and a throw is an effect: the op is not removed for an unused result and
/// no other effect moves across it.  The operators that cannot throw have none.
void TypeOp::getEffects(SmallVectorImpl<SideEffects::EffectInstance<MemoryEffects::Effect>> &effects) {
  StringRef k = getKind();
  if (k == "CAST" || k == "IMPLICIT_CAST" || k == "IMPLICIT_NOTNULL") effects.emplace_back(MemoryEffects::Write::get());
}

/// The entry block of a function or a lambda takes exactly the arguments of its type.
static LogicalResult verifyEntry(Operation *op, Region &body, FunctionType t) {
  Block &entry = body.front();
  if (entry.getNumArguments() != t.getNumInputs()) return op->emitOpError("entry block takes ") << entry.getNumArguments() << " arguments, its type " << t.getNumInputs();
  for (auto [i, a] : llvm::enumerate(entry.getArguments()))
    if (a.getType() != t.getInput(i)) return op->emitOpError("entry argument ") << i << " is " << a.getType() << ", its type says " << t.getInput(i);
  return success();
}

/// A function has a body unless it is abstract, and an abstract one has none.
LogicalResult FuncOp::verify() {
  Block &b = getBody().front();
  if (b.empty() && b.getNumArguments() == 0) return getAbstract() ? success() : emitOpError("has no body and is not abstract");
  if (getAbstract()) return emitOpError("is abstract and has a body");
  if (b.empty() || !b.back().hasTrait<OpTrait::IsTerminator>()) return emitOpError("body does not end in a terminator");
  return verifyEntry(*this, getBody(), getFunctionType());
}
LogicalResult LambdaOp::verify() { return verifyEntry(*this, getBody(), getFunctionType()); }

/// A return takes as many values as the nearest enclosing function or lambda returns.  Their types are not compared: a
/// subtype is returned as its supertype throughout the IR, and assignability is the type checker's, not the verifier's.
LogicalResult ReturnOp::verify() {
  Operation *target = (*this)->getParentOp();
  if (auto name = getTarget()) {
    auto named = [&](Operation *op) {
      if (auto lambda = dyn_cast<LambdaOp>(op)) return lambda.getLabel() == name;
      return isa<FuncOp>(op) && cast<FuncOp>(op).getSymName() == *name;
    };
    while (target && !named(target)) target = target->getParentOp();
    if (!target) return emitOpError("names no enclosing function: ") << *name;
  } else {
    // a son.body of a kir row (kir-defer) is the lambda it came from
    while (target && !isa<FuncOp, LambdaOp>(target) && !(isa<son::BodyOp>(target) && cast<son::BodyOp>(target).getOrigin())) target = target->getParentOp();
    if (!target) return emitOpError("is outside every function and lambda");
  }
  FunctionType t;
  if (auto row = dyn_cast<son::BodyOp>(target))
    t = cast<FunctionType>(cast<TypeAttr>(cast<DictionaryAttr>(row.getLambda()).get("function_type")).getValue());
  else t = isa<FuncOp>(target) ? cast<FuncOp>(target).getFunctionType() : cast<LambdaOp>(target).getFunctionType();
  if (getValues().size() != t.getNumResults()) return emitOpError("returns ") << getValues().size() << " values, its function returns " << t.getNumResults();
  return success();
}

/// A cell holds a value of one type, and its type says which: every read and write agrees with it.
static CellType cellOf(Type t) { return dyn_cast<CellType>(t); }

/// Nothing (and Nothing?) is a subtype of every type: a value of it has no form to disagree with a cell's.
static bool isBottom(StringRef name) { return name == "kotlin.Nothing" || name == "kotlin.Nothing?"; }

/// The assignability a cell can decide without a type checker.  A primitive's cell, or a String's, holds that type alone, a
/// bottom value, or, when it is nullable, the type that is not; no other type is a subtype of theirs.  What goes into a cell of
/// any other type is the type checker's to say, as it is for a return.
static bool holds(StringRef cell, StringRef value) {
  auto bare = [](StringRef n) { while (n.starts_with("@[")) n = n.split("] ").second; return n; };
  cell = bare(cell), value = bare(value);
  if (cell == value || isBottom(value)) return true;
  StringRef type = cell;
  if (type.consume_back("?") && type == value) return true;
  return !llvm::StringSwitch<bool>(type)
              .Cases({"kotlin.Boolean", "kotlin.Byte", "kotlin.Short", "kotlin.Char", "kotlin.Int", "kotlin.Long"}, true)
              .Cases({"kotlin.Float", "kotlin.Double", "kotlin.String"}, true)
              .Default(false);
}

LogicalResult CellOp::verify() {
  auto t = dyn_cast<TypeType>(getInit().getType());
  auto c = cellOf(getResult().getType());
  if (!t || !c) return emitOpError("needs a value and a cell type, got ") << getInit().getType() << " and " << getResult().getType();
  if (!holds(c.getName(), t.getName())) return emitOpError("holds ") << t.getName() << ", its cell type says " << c.getName();
  return success();
}

LogicalResult CellGetOp::verify() {
  auto t = dyn_cast<TypeType>(getResult().getType());
  auto c = cellOf(getCell().getType());
  if (!t || !c) return emitOpError("needs a cell and a value type, got ") << getCell().getType() << " and " << getResult().getType();
  if (c.getName() != t.getName()) return emitOpError("reads ") << getResult().getType() << " from " << getCell().getType();
  return success();
}

LogicalResult CellSetOp::verify() {
  auto t = dyn_cast<TypeType>(getValue().getType());
  auto c = cellOf(getCell().getType());
  if (!t || !c) return emitOpError("needs a cell and a value, got ") << getCell().getType() << " and " << getValue().getType();
  if (!holds(c.getName(), t.getName())) return emitOpError("writes ") << getValue().getType() << " into " << getCell().getType();
  return success();
}

LogicalResult WhenOp::verify() {
  Block &b = getBranches().front();
  if (b.empty()) return emitOpError("has no branch");
  for (Operation &o : b)
    if (!isa<BranchOp>(o)) return o.emitOpError("is in a when and is not a branch");
  return success();
}

LogicalResult BranchOp::verify() {
  Block &c = getCondition().front();
  auto cond = c.empty() ? YieldOp() : dyn_cast<YieldOp>(c.back());
  if (!cond) return emitOpError("condition does not yield");
  auto t = dyn_cast<TypeType>(cond.getValue().getType());
  if (!t || t.getName().getValue() != "kotlin.Boolean") return emitOpError("condition yields ") << cond.getValue().getType() << ", not kotlin.Boolean";
  return success();
}

} // namespace mlir::kir

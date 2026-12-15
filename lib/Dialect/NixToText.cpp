//===- NixToText.cpp - the nix dialect back to Nix text --------------------===//
//
// The inverse of the subset of the nix dialect that the shell lowering produces: every value
// op becomes one let binding, so a lowered module is the text mlnix reads.
//
//   %0 = nix.str "echo"                 let v0 = "echo";
//   %1 = nix.list [%0]       becomes     v1 = [ v0 ];
//   %2 = nix.attrs ["argv"](%1)          v2 = { argv = v1; };
//   %3 = nix.builtin "shell.run"         v3 = shell.run;
//   %4 = nix.apply %3(%2)               v4 = (v3 v2);
//                                      in v4
//
//===----------------------------------------------------------------------===//

#include "NixDialect/NixDialect.h"

#include "Composite/TrikeShed.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/Tools/mlir-translate/Translation.h"
#include "llvm/ADT/DenseMap.h"
#include "llvm/Support/raw_ostream.h"

using namespace mlir;
using namespace mlir::nix;

namespace {

/// A name as Nix writes it: bare when it is an identifier, quoted otherwise.
std::string nameOf(StringRef n) {
  bool bare = !n.empty() && (std::isalpha((unsigned char)n.front()) || n.front() == '_');
  for (char c : n)
    bare &= std::isalnum((unsigned char)c) || c == '_' || c == '-' || c == '\'';
  if (bare)
    return n.str();
  std::string out = "\"";
  for (char c : n) {
    if (c == '"' || c == '\\')
      out += '\\';
    out += c;
  }
  return out + "\"";
}

std::string textOf(StringRef s) {
  std::string out = "\"";
  for (char c : s) {
    if (c == '"' || c == '\\')
      out += '\\';
    else if (c == '\n') {
      out += "\\n";
      continue;
    } else if (c == '\t') {
      out += "\\t";
      continue;
    }
    out += c;
  }
  return out + "\"";
}

class Printer {
public:
  explicit Printer(DenseMap<Value, std::string> &names) : names(names) {}

  /// The Nix form of one op, or an empty string if it has no value.
  std::string of(Operation *op) {
    return llvm::TypeSwitch<Operation *, std::string>(op)
        .Case<StringOp>([&](StringOp s) { return textOf(s.getValue().str()); })
        .Case<IntOp>([&](IntOp i) { return std::to_string(i.getValue()); })
        .Case<BoolOp>([&](BoolOp b) { return b.getValue() ? "true" : "false"; })
        .Case<NullOp>([&](NullOp) { return std::string("null"); })
        .Case<BuiltinOp>([&](BuiltinOp b) { return b.getName().str(); })
        .Case<ListOp>([&](ListOp l) {
          std::string out = "[ ";
          for (Value e : l.getElements())
            out += name(e) + " ";
          return out + "]";
        })
        .Case<AttrsOp>([&](AttrsOp a) {
          std::string out = "{ ";
          auto names = a.getNames();
          auto values = a.getValues();
          for (auto [n, v] : llvm::zip(names, values))
            out += nameOf(n.str()) + " = " + name(v) + "; ";
          return out + "}";
        })
        .Case<ApplyOp>([&](ApplyOp ap) {
          std::string out = "(" + name(ap.getCallee());
          for (Value arg : ap.getArgs())
            out += " " + name(arg);
          return out + ")";
        })
        .Default([](Operation *) { return std::string(); });
  }

private:
  std::string name(Value v) { return names.lookup(v); }

  DenseMap<Value, std::string> &names;
};

LogicalResult printNix(Operation *op, raw_ostream &os) {
  auto module = dyn_cast<ModuleOp>(op);
  if (!module)
    return op->emitError("the nix text translation takes a module");
  DenseMap<Value, std::string> names;
  Printer printer(names);
  SmallVector<std::string> lines;
  unsigned i = 0;
  for (Operation &inner : module.getBody()->getOperations()) {
    if (inner.getNumResults() != 1)
      continue;
    std::string text = printer.of(&inner);
    if (text.empty())
      return inner.emitError("no nix text for ") << inner.getName();
    names[inner.getResult(0)] = "v" + std::to_string(i);
    lines.push_back("  v" + std::to_string(i) + " = " + text + ";\n");
    i++;
  }
  if (lines.empty())
    return module.emitError("no nix value to print");
  os << "let\n";
  for (const std::string &l : lines)
    os << l;
  os << "in v" << (i - 1) << "\n";
  return success();
}

} // namespace

void mlir::nix::registerNixTranslations() {
  // A static local: registered on the first call and kept until exit, and the call from
  // mlnix-opt is what keeps this object file linked in.
  static TranslateFromMLIRRegistration reg(
      "mlir-to-nix", "the nix dialect as the Nix text mlnix reads", printNix,
      [](DialectRegistry &registry) {
        registry.insert<NixDialect>();
        composite::registerTrikeShedDialect(registry);
      });
}

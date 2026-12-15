//===- ShellToNix.cpp - the shell plan in the nix dialect -----------------===//
//
// shell-to-nix: each shell op becomes the nix expression NixStd writes as text (TrikeShed,
// borg.trikeshed.host):
//
//   shell.lit "echo"          nix.str "echo"
//   shell.var "HOME"          nix.apply (nix.builtin "shell.var") "HOME"
//   shell.eval "date"         nix.apply (nix.builtin "shell.eval") "date"
//   shell.concat a, b         nix.apply (nix.builtin "shell.concat") a b
//   shell.run w0, w1          nix.apply (nix.builtin "shell.run") { argv = [ w0 w1 ]; }
//   shell.noop                 nix.builtin "shell.noop"
//   shell.pipe a, b            nix.apply (nix.builtin "shell.pipe") a b
//   shell.and / shell.or / shell.seq   likewise
//   shell.print p              nix.apply (nix.builtin "shell.print") p
//
// The contract: the module is evaluated where the base environment holds the shell prims
// (utils/mlnix/shell.nix in TrikeShed). The walk is post-order, so a join's operands are nix
// values already; a shell op left without a lowering fails the pass.
//
//===----------------------------------------------------------------------===//

#include "NixDialect/Shell.h"
#include "NixDialect/NixDialect.h"

#include "Nix/Name.h"
#include "mlir/IR/Builders.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/Pass/Pass.h"

using namespace mlir;

namespace {

/// The nix expression of a shell plan, built at one insertion point.
struct Lowering {
  OpBuilder &b;
  Location loc;
  Type value;

  Value str(StringRef s) {
    return nix::StringOp::create(b, loc, nix::stringType(b.getContext()), nixfe::Name::persist(s));
  }

  Value builtin(StringRef name) { return nix::BuiltinOp::create(b, loc, value, nixfe::Name::persist(name)); }

  Value apply(Value fn, ValueRange args) { return nix::ApplyOp::create(b, loc, value, fn, args); }
};

struct ShellToNixPass : PassWrapper<ShellToNixPass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(ShellToNixPass)

  StringRef getArgument() const override { return "shell-to-nix"; }
  StringRef getDescription() const override { return "Lower a shell plan to the nix dialect's expression"; }
  void getDependentDialects(DialectRegistry &registry) const override { registry.insert<nix::NixDialect>(); }

  void runOnOperation() override {
    MLIRContext *ctx = &getContext();
    WalkResult result = getOperation().walk<WalkOrder::PostOrder>([&](Operation *op) -> WalkResult {
      OpBuilder b(op);
      Lowering l{b, op->getLoc(), nix::ValueType::get(ctx)};
      if (auto run = dyn_cast<shell::RunOp>(op)) {
        Value list = nix::ListOp::create(b, l.loc, composite::SeriesType::get(ctx, l.value), run.getWords());
        Value attrs = nix::AttrsOp::create(b, l.loc, composite::Series2Type::get(ctx, b.getIntegerType(32), l.value),
                                           {nixfe::Name::persist("argv")}, {list}, ValueRange(), ValueRange(), {0});
        run.getResult().replaceAllUsesWith(l.apply(l.builtin("shell.run"), {attrs}));
        run.erase();
        return WalkResult::advance();
      }
      if (auto lit = dyn_cast<shell::LitOp>(op)) {
        lit.getResult().replaceAllUsesWith(l.str(lit.getText()));
        lit.erase();
        return WalkResult::advance();
      }
      if (auto eval = dyn_cast<shell::EvalOp>(op)) {
        eval.getResult().replaceAllUsesWith(l.apply(l.builtin("shell.eval"), {l.str(eval.getText())}));
        eval.erase();
        return WalkResult::advance();
      }
      if (auto var = dyn_cast<shell::VarOp>(op)) {
        var.getResult().replaceAllUsesWith(l.apply(l.builtin("shell.var"), {l.str(var.getName())}));
        var.erase();
        return WalkResult::advance();
      }
      if (auto concat = dyn_cast<shell::ConcatOp>(op)) {
        // A word is its pieces as one list: Nix has no variadic function to apply them one by one.
        Value pieces = nix::ListOp::create(b, l.loc, composite::SeriesType::get(ctx, l.value), concat.getPieces());
        concat.getResult().replaceAllUsesWith(l.apply(l.builtin("shell.concat"), {pieces}));
        concat.erase();
        return WalkResult::advance();
      }
      if (auto rd = dyn_cast<shell::RedirectOp>(op)) {
        SmallVector<Value> args{rd.getPlan(), l.str(stringifyKind(rd.getKind()))};
        if (Value target = rd.getTarget()) args.push_back(target);
        rd.getOut().replaceAllUsesWith(l.apply(l.builtin("shell.redirect"), args));
        rd.erase();
        return WalkResult::advance();
      }
      if (auto noop = dyn_cast<shell::NoopOp>(op)) {
        noop.getResult().replaceAllUsesWith(l.builtin("shell.noop"));
        noop.erase();
        return WalkResult::advance();
      }
      if (auto join = dyn_cast<shell::PipeOp>(op)) {
        join.getResult().replaceAllUsesWith(l.apply(l.builtin("shell.pipe"), {join.getLeft(), join.getRight()}));
        join.erase();
        return WalkResult::advance();
      }
      if (auto join = dyn_cast<shell::AndOp>(op)) {
        join.getResult().replaceAllUsesWith(l.apply(l.builtin("shell.and"), {join.getLeft(), join.getRight()}));
        join.erase();
        return WalkResult::advance();
      }
      if (auto join = dyn_cast<shell::OrOp>(op)) {
        join.getResult().replaceAllUsesWith(l.apply(l.builtin("shell.or"), {join.getLeft(), join.getRight()}));
        join.erase();
        return WalkResult::advance();
      }
      if (auto join = dyn_cast<shell::SeqOp>(op)) {
        join.getResult().replaceAllUsesWith(l.apply(l.builtin("shell.seq"), {join.getLeft(), join.getRight()}));
        join.erase();
        return WalkResult::advance();
      }
      if (auto print = dyn_cast<shell::PrintOp>(op)) {
        l.apply(l.builtin("shell.print"), {print.getPlan()});
        print.erase();
        return WalkResult::advance();
      }
      if (op->getDialect() && op->getDialect()->getNamespace() == "shell") {
        op->emitOpError("has no shell-to-nix lowering");
        return WalkResult::interrupt();
      }
      return WalkResult::advance();
    });
    if (result.wasInterrupted()) signalPassFailure();
  }
};

} // namespace

namespace mlir::shell {
void registerShellToNixPass() { PassRegistration<ShellToNixPass>(); }
} // namespace mlir::shell

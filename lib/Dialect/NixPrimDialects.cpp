//===- NixPrimDialects.cpp - The continent dialects, defined by IRDL data -===//
//
// The 105 primops live in 11 dialects (nixnum, nixstr, nixlist, ...).  Their
// declaration is NixPrims.irdl.mlir: IRDL, i.e. a *dialect definition written as
// IR*.  Everything IRDL can express (names, arity, result) is checked by the
// stock IRDL verifier.  What it cannot express rides along as attributes of each
// `irdl.operation` (`nix.key`, `nix.fx`, `nix.fold`), and this file turns those
// into behaviour *generically*, with no code per op:
//
//   effects      a MemoryEffectOpInterface fallback model, so the stock `cse`,
//                `canonicalize` and DCE treat the ops according to `nix.fx`
//   assembly     `nixnum.add(%a, %b)`, one parser/printer pair for every op
//   folding      a rewrite pattern per `nix.fold` op (dynamic dialects have no
//                constant materializer, so MLIR's own fold hook cannot be used)
//   primop table the core dialect's key -> op table used by the devirtualizer
//                and the evaluator
//
// Nothing here knows an op by name.
//
//===----------------------------------------------------------------------===//

#include "Composite/Vocab.h"
#include "NixDialect/NixDialect.h"
#include "NixDialect/MlnixControl.h"
#include "NixDialect/Son.h"
#include "NixDialect/Confix.h"
#include "NixDialect/Kif.h"
#include "NixDialect/Kir.h"
#include "NixDialect/Kursive.h"

#include "mlir/Dialect/IRDL/IR/IRDL.h"
#include "mlir/Dialect/IRDL/IRDLLoading.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/IR/ExtensibleDialect.h"
#include "mlir/IR/Matchers.h"
#include "mlir/IR/PatternMatch.h"
#include "mlir/Parser/Parser.h"
#include "llvm/ADT/StringSwitch.h"
#include "llvm/Support/ErrorHandling.h"
#include "llvm/Support/MemoryBuffer.h"
#include "llvm/Support/raw_ostream.h"

using namespace mlir;
using namespace mlir::nix;

static const char kPrimsIRDL[] =
#include "NixDialect/NixPrimsIRDL.inc"
    ;

namespace {

//===----------------------------------------------------------------------===//
// Effects, from `nix.fx`
//===----------------------------------------------------------------------===//

struct PrimEffects : public MemoryEffectOpInterface::FallbackModel<PrimEffects> {
  void getEffects(Operation *op, SmallVectorImpl<MemoryEffects::EffectInstance> &effects) const {
    auto *core = op->getContext()->getLoadedDialect<NixDialect>();
    const NixDialect::PrimInfo *info = core->primOf(op);
    switch (info ? info->fx : NixDialect::PrimFx::User) {
    case NixDialect::PrimFx::Pure:
      break;
    case NixDialect::PrimFx::User:
      effects.emplace_back(MemoryEffects::Write::get(), NixTraceResource::get());
      break;
    case NixDialect::PrimFx::FS:
      effects.emplace_back(MemoryEffects::Read::get(), NixFSResource::get());
      break;
    case NixDialect::PrimFx::Env:
      effects.emplace_back(MemoryEffects::Read::get(), NixEnvResource::get());
      break;
    case NixDialect::PrimFx::Store:
      effects.emplace_back(MemoryEffects::Write::get(), NixStoreResource::get());
      break;
    case NixDialect::PrimFx::Import:
      effects.emplace_back(MemoryEffects::Read::get(), NixFSResource::get());
      effects.emplace_back(MemoryEffects::Write::get(), NixTraceResource::get());
      break;
    }
    // A fresh value has observable identity: allocate it, so equal calls are kept.
    if (info && info->fresh)
      effects.emplace_back(MemoryEffects::Allocate::get(), op->getResult(0), SideEffects::DefaultResource::get());
  }
};

//===----------------------------------------------------------------------===//
// Folding, from `nix.fold`
//===----------------------------------------------------------------------===//

/// Every foldable primop is folded by the same code: hand the scalar constant
/// operands to the evaluator's own implementation of the primop.  If the call
/// throws nothing is folded and the error stays a runtime error.
struct FoldPrim : public RewritePattern {
  FoldPrim(StringRef opName, MLIRContext *ctx) : RewritePattern(opName, /*benefit=*/1, ctx) {}
  LogicalResult matchAndRewrite(Operation *op, PatternRewriter &rw) const override {
    auto *core = op->getContext()->getLoadedDialect<NixDialect>();
    const NixDialect::PrimInfo *info = core->primOf(op);
    if (!info || !core->primFolder)
      return failure();
    SmallVector<Attribute, 4> args;
    for (Value v : op->getOperands()) {
      Attribute a;
      if (!matchPattern(v, m_Constant(&a)))
        return failure();
      args.push_back(a);
    }
    Attribute r = core->primFolder(info->key, args);
    if (!r)
      return failure();
    Operation *c = core->materializeConstant(rw, r, op->getResult(0).getType(), op->getLoc());
    if (!c)
      return failure();
    rw.replaceOp(op, c->getResult(0));
    return success();
  }
};

//===----------------------------------------------------------------------===//
// Assembly: `nixnum.add(%a, %b)`
//===----------------------------------------------------------------------===//

ParseResult parsePrim(OpAsmParser &p, OperationState &st) {
  SmallVector<OpAsmParser::UnresolvedOperand> operands;
  SmallVector<Type> types; // a typed operand carries its type (parseNixValues), the rest are !nix.value
  if (p.parseLParen() || parseNixValues(p, operands, types) || p.parseRParen() ||
      p.parseOptionalAttrDict(st.attributes))
    return failure();
  Type v = ValueType::get(p.getContext());
  if (p.resolveOperands(operands, types, p.getCurrentLocation(), st.operands))
    return failure();
  const auto *info = p.getContext()->getLoadedDialect<NixDialect>()->primsByOp.lookup(st.name.getAsOpaquePointer());
  st.addTypes(info && info->result ? info->result : v); // the kind the declaration fixes, which the printer does not write
  return success();
}

void printPrim(Operation *op, OpAsmPrinter &p, StringRef defaultDialect) {
  // Unlike an ODS op, a dynamic op's print function must print its own name
  // (OpState::printOpName is protected; this is its whole body).
  StringRef name = op->getName().getStringRef();
  if (name.starts_with(defaultDialect) && name.drop_front(defaultDialect.size()).starts_with('.') && name.count('.') == 1)
    name = name.drop_front(defaultDialect.size() + 1);
  p << name << "(";
  printNixValues(p, op, op->getOperands(), op->getOperandTypes());
  p << ")";
  p.printOptionalAttrDict(op->getAttrs());
}

//===----------------------------------------------------------------------===//
// Reaching the definition of an IRDL-defined op
//===----------------------------------------------------------------------===//

/// `irdl::loadDialects` is all-or-nothing: it registers the ops and returns, with
/// no hook for assembly or folding, and ExtensibleDialect has no lookup of an op's
/// DynamicOpDefinition.  OperationName::getImpl() is protected; this is the one
/// place that reaches through it.  (77de09c:docs/COMBINATORS.md, failure F3.)
struct NameAccess : public OperationName {
  static DynamicOpDefinition *definition(OperationName name) {
    return static_cast<DynamicOpDefinition *>(reinterpret_cast<NameAccess &>(name).getImpl());
  }
};

composite::Maybe<NixDialect::PrimFx> parseFx(StringRef s) {
  return llvm::StringSwitch<composite::Maybe<NixDialect::PrimFx>>(s)
      .Case("pure", NixDialect::PrimFx::Pure)
      .Case("user", NixDialect::PrimFx::User)
      .Case("fs", NixDialect::PrimFx::FS)
      .Case("env", NixDialect::PrimFx::Env)
      .Case("store", NixDialect::PrimFx::Store)
      .Case("import", NixDialect::PrimFx::Import)
      .Default(nullptr);
}

} // namespace

LogicalResult mlir::nix::loadPrimDialects(MLIRContext *ctx, NixDialect &core) {
  if (!core.prims.empty()) // already defined (the extension can be applied twice)
    return success();
  ctx->getOrLoadDialect<irdl::IRDLDialect>();
  ctx->getOrLoadDialect<composite::TrikeShedDialect>(); // `irdl.base "!trikeshed.series"` names its type

  // The declaration is data, so it can be swapped without rebuilding:
  // MLNIX_PRIMS_IRDL=other.irdl.mlir (used by the mutation tests in test/mlir).
  StringRef source = kPrimsIRDL, name = "NixPrims.irdl.mlir";
  composite::Own<llvm::MemoryBuffer> override;
  if (const char *path = getenv("MLNIX_PRIMS_IRDL")) {
    auto buf = llvm::MemoryBuffer::getFile(path);
    if (!buf) {
      emitError(UnknownLoc::get(ctx)) << "cannot read MLNIX_PRIMS_IRDL=" << path << ": " << composite::Text(buf.getError().message()).c_str();
      return failure();
    }
    override = composite::Own<llvm::MemoryBuffer>(buf->release()); // LLVM hands it over as a unique_ptr
    source = override->getBuffer();
    name = path;
  }
  OwningOpRef<ModuleOp> module = parseSourceString<ModuleOp>(source, ParserConfig(ctx), name);
  if (!module)
    return failure();
  if (failed(irdl::loadDialects(*module)))
    return failure();

  for (auto dialectOp : module->getOps<irdl::DialectOp>()) {
    auto scope = dialectOp->getAttrOfType<StringAttr>("nix.scope");
    auto continent = dialectOp->getAttrOfType<StringAttr>("nix.continent");
    auto &info = core.continents[dialectOp.getSymName()]; // two views on the declaration's attributes
    info.scope = scope ? scope.getValue() : StringRef();
    info.continent = continent ? continent.getValue() : StringRef();
    for (auto opOp : dialectOp.getOps<irdl::OperationOp>()) {
      composite::Text full = composite::cat(dialectOp.getSymName(), '.', opOp.getSymName());
      OperationName name(full, ctx);
      if (!name.isRegistered())
        return opOp.emitError("IRDL did not register '") << llvm::StringRef(full) << "'";

      auto key = opOp->getAttrOfType<StringAttr>("nix.key");
      auto fxAttr = opOp->getAttrOfType<StringAttr>("nix.fx");
      if (!key || !fxAttr)
        return opOp.emitError("needs nix.key and nix.fx");
      composite::Maybe<NixDialect::PrimFx> fx = parseFx(fxAttr.getValue());
      if (!fx)
        return opOp.emitError("unknown nix.fx '") << fxAttr.getValue() << "'";

      unsigned arity = 0;
      for (auto operands : opOp.getOps<irdl::OperandsOp>())
        arity = operands.getOperands().size();
      bool foldable = opOp->hasAttr("nix.fold");
      bool fresh = opOp->hasAttr("nix.fresh");

      // nix.strict: every operand is forced before the op returns and none is kept, the modes a core op declares with NixModes.
      if (opOp->hasAttr("nix.strict"))
        core.operandModes[name.getAsOpaquePointer()] = {arity >= 32 ? ~0u : (1u << arity) - 1, 0u, arity == 1 ? 1u : 0u};
      // nix.first: the operand the primop forces before anything else it does (its own first step, every time).
      if (auto first = opOp->getAttrOfType<IntegerAttr>("nix.first")) {
        if (first.getInt() < 0 || unsigned(first.getInt()) >= arity)
          return opOp.emitError("nix.first names no operand");
        core.operandModes[name.getAsOpaquePointer()].first = unsigned(first.getInt()) + 1;
      }
      if (!core.registerPrim(key.getValue(), arity, name, *fx, foldable, fresh))
        return opOp.emitError("duplicate nix.key '") << key.getValue() << "'";
      // A result constrained by `irdl.is` has that one type: the op is made with it (devirtualizeCall, parsePrim).
      for (auto results : opOp.getOps<irdl::ResultsOp>())
        for (Value c : results.getArgs())
          if (auto is = c.getDefiningOp<irdl::IsOp>())
            if (auto t = dyn_cast<TypeAttr>(is.getExpected()))
              core.prims.find(key.getValue())->second.result = t.getValue();

      DynamicOpDefinition *def = NameAccess::definition(name);
      def->setParseFn(parsePrim);
      def->setPrintFn(printPrim);
      if (foldable)
        def->setGetCanonicalizationPatternsFn(
            [full = composite::mv(full)](RewritePatternSet &patterns, MLIRContext *c) { patterns.add<FoldPrim>(llvm::StringRef(full), c); });
      name.attachInterface<PrimEffects>();
    }
  }
  return success();
}

//===----------------------------------------------------------------------===//
// Registration: the core dialect, with the continents defined as an extension
//===----------------------------------------------------------------------===//

/// Applied by MLIR once the core dialect is loaded (a DialectExtension): the
/// continents refer to its `!nix.value` type, so they can only be defined after it.
static void defineContinents(MLIRContext *ctx, NixDialect *core) {
  if (failed(loadPrimDialects(ctx, *core)))
    llvm::report_fatal_error("cannot define the primop dialects from NixPrims.irdl.mlir");
}

void mlir::nix::registerNixDialects(DialectRegistry &registry) {
  registry.insert<NixDialect>();
  registry.insert<mlir::mlnix::MlnixDialect, mlir::kif::KifDialect, mlir::kir::KirDialect, mlir::son::SonDialect, mlir::confix::ConfixDialect, mlir::kursive::KursiveDialect,
                  mlir::LLVM::LLVMDialect>();
  registry.addExtension(defineContinents);
}

void mlir::nix::loadNixDialects(MLIRContext &ctx) {
  DialectRegistry registry;
  registerNixDialects(registry);
  ctx.appendDialectRegistry(registry);
  ctx.loadDialect<NixDialect>();
}

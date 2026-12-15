//===- ShellDialect.cpp - The dialect generated from Shell.td --------------===//

#include "NixDialect/Shell.h"

#include "mlir/IR/Builders.h"
#include "mlir/IR/DialectImplementation.h"
#include "mlir/IR/PatternMatch.h"
#include "llvm/ADT/TypeSwitch.h"

#include "NixDialect/ShellDialect.cpp.inc"

#define GET_TYPEDEF_CLASSES
#include "NixDialect/ShellTypes.cpp.inc"

#define GET_OP_CLASSES
#include "NixDialect/Shell.cpp.inc"

namespace mlir::shell {

void ShellDialect::initialize() {
  addTypes<
#define GET_TYPEDEF_LIST
#include "NixDialect/ShellTypes.cpp.inc"
      >();
  addOperations<
#define GET_OP_LIST
#include "NixDialect/Shell.cpp.inc"
      >();
}

namespace {
/// The empty plan does nothing, so a join of it and a plan is that plan.
template <typename Join>
struct DropNoop : OpRewritePattern<Join> {
  using OpRewritePattern<Join>::OpRewritePattern;
  LogicalResult matchAndRewrite(Join op, PatternRewriter &rewriter) const override {
    if (op.getLeft().template getDefiningOp<NoopOp>()) {
      rewriter.replaceOp(op, op.getRight());
      return success();
    }
    if (op.getRight().template getDefiningOp<NoopOp>()) {
      rewriter.replaceOp(op, op.getLeft());
      return success();
    }
    return failure();
  }
};
} // namespace

void PipeOp::getCanonicalizationPatterns(RewritePatternSet &patterns, MLIRContext *ctx) {
  patterns.add<DropNoop<PipeOp>>(ctx);
}

void SeqOp::getCanonicalizationPatterns(RewritePatternSet &patterns, MLIRContext *ctx) {
  patterns.add<DropNoop<SeqOp>>(ctx);
}

/// A concat of one piece is that piece, and a concat inside a concat is flattened into it.
struct FlattenConcat : OpRewritePattern<ConcatOp> {
  using OpRewritePattern<ConcatOp>::OpRewritePattern;
  LogicalResult matchAndRewrite(ConcatOp op, PatternRewriter &rewriter) const override {
    SmallVector<Value> pieces;
    bool flattened = false;
    for (Value piece : op.getPieces()) {
      if (auto inner = piece.getDefiningOp<ConcatOp>()) {
        pieces.append(inner.getPieces().begin(), inner.getPieces().end());
        flattened = true;
      } else {
        pieces.push_back(piece);
      }
    }
    if (pieces.size() == 1) {
      rewriter.replaceOp(op, pieces.front());
      return success();
    }
    if (!flattened)
      return failure();
    rewriter.replaceOpWithNewOp<ConcatOp>(op, op.getWord().getType(), pieces);
    return success();
  }
};

void ConcatOp::getCanonicalizationPatterns(RewritePatternSet &patterns, MLIRContext *ctx) {
  patterns.add<FlattenConcat>(ctx);
}

/// `fd kind target?`: a kind that writes a stream needs a word, and the one that names a
/// descriptor must not have one.
LogicalResult RedirectOp::verify() {
  StringRef kind = getKind();
  bool known = kind == "out" || kind == "append" || kind == "err" || kind == "err_append" ||
               kind == "in" || kind == "heredoc" || kind == "err_to_out";
  if (!known) return emitOpError("has an unknown kind \"") << kind << "\"";
  if (kind == "err_to_out") {
    if (getTarget()) return emitOpError("err_to_out names a descriptor and takes no target word");
  } else if (!getTarget()) {
    return emitOpError("needs the target word of an ") << kind << " redirect";
  }
  return success();
}

} // namespace mlir::shell

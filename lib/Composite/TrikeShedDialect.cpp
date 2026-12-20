//===- TrikeShedDialect.cpp - The dialect generated from TrikeShed.td ------===//
//
// The generated classes of borg.trikeshed.lib as IR (see Composite/TrikeShed.td for the laws, and Composite/Series.h for
// the C++ that interprets them).  This file is only the dialect's plumbing: the generated definitions, and registration.
//
//===----------------------------------------------------------------------===//

#include "Composite/TrikeShed.h"

#include "mlir/IR/Builders.h"
#include "mlir/IR/DialectImplementation.h"
#include "mlir/IR/IRMapping.h"
#include "llvm/ADT/TypeSwitch.h"

#include "Composite/TrikeShedDialect.cpp.inc"

#define GET_TYPEDEF_CLASSES
#include "Composite/TrikeShedTypes.cpp.inc"

#define GET_OP_CLASSES
#include "Composite/TrikeShedOps.cpp.inc"

#define GET_ATTRDEF_CLASSES
#include "Composite/TrikeShedAttrDefs.cpp.inc"

namespace composite {

// The laws of j (TrikeShed.td): first(a j b) = a; second(a j b) = b; first(p) j second(p) = p.
mlir::OpFoldResult FirstOp::fold(FoldAdaptor) {
  auto j = getJoin().getDefiningOp<JOp>();
  return j && j.getA().getType() == getA().getType() ? mlir::OpFoldResult(j.getA()) : nullptr;
}

mlir::OpFoldResult SecondOp::fold(FoldAdaptor) {
  auto j = getJoin().getDefiningOp<JOp>();
  return j && j.getB().getType() == getB().getType() ? mlir::OpFoldResult(j.getB()) : nullptr;
}

mlir::OpFoldResult JOp::fold(FoldAdaptor) {
  auto a = getA().getDefiningOp<FirstOp>();
  auto b = getB().getDefiningOp<SecondOp>();
  return a && b && a.getJoin() == b.getJoin() && a.getJoin().getType() == getType() ? mlir::OpFoldResult(a.getJoin()) : nullptr;
}

// A ring's room is a power of two of rows, so that a row's place is a mask (collections/RingSeries.kt's rule).
mlir::LogicalResult LaneType::verify(llvm::function_ref<mlir::InFlightDiagnostic()> emitError, llvm::ArrayRef<mlir::Type>,
                                     unsigned ring) {
  if (ring && !llvm::isPowerOf2_32(ring)) return emitError() << "a ring holds a power of two of rows, not " << ring;
  return mlir::success();
}

// size and at (TrikeShed.td): pure of a series; of a lane, a read of what an append or an anchor changes.
using Effects = llvm::SmallVectorImpl<mlir::MemoryEffects::EffectInstance>;
static void readsLane(mlir::Type rows, Effects &effects) {
  if (llvm::isa<LaneType>(rows)) effects.emplace_back(mlir::MemoryEffects::Read::get());
}
void SizeOp::getEffects(Effects &effects) { readsLane(getSeries().getType(), effects); }
void AtOp::getEffects(Effects &effects) { readsLane(getSeries().getType(), effects); }
void DrainedOp::getEffects(Effects &effects) { readsLane(getRing().getType(), effects); }

// fold(size(xs) j {k -> k}, z) {acc, k -> f(acc, xs[k])} = fold(xs, z) {acc, x -> f(acc, x)} (TrikeShed.td, fold's law).
mlir::LogicalResult FoldOp::canonicalize(FoldOp op, mlir::PatternRewriter &rw) {
  using namespace mlir;
  auto range = op.getSeries().getDefiningOp<SeriesOp>();
  if (!range) return failure();
  // the range is its own index: it yields its argument
  Block &at = range.getAt().front();
  auto yielded = cast<YieldOp>(at.getTerminator());
  if (&at.front() != at.getTerminator() || yielded.getValues().size() != 1 || yielded.getValues()[0] != at.getArgument(0)) return failure();
  // the counter is read only as the index of one series
  Block &combine = op.getCombine().front();
  Value counter = combine.getArgument(1), xs;
  for (Operation *user : counter.getUsers()) {
    auto read = dyn_cast<AtOp>(user);
    if (!read || read.getIndex() != counter || (xs && read.getSeries() != xs)) return failure();
    xs = read.getSeries();
  }
  // and the range is the whole of that series: its size, said by trikeshed.size or by the series op itself
  if (!xs || !isa<SeriesType>(xs.getType())) return failure();
  auto sized = range.getSize().getDefiningOp<SizeOp>();
  auto made = xs.getDefiningOp<SeriesOp>();
  if (!(sized && sized.getSeries() == xs) && !(made && made.getSize() == range.getSize())) return failure();
  auto raised = FoldOp::create(rw, op.getLoc(), op.getResult().getType(), xs, op.getZero());
  {
    OpBuilder::InsertionGuard guard(rw);
    Block *over = rw.createBlock(&raised.getCombine(), {}, TypeRange{combine.getArgument(0).getType(), cast<SeriesType>(xs.getType()).getElement()},
                                 {op.getLoc(), op.getLoc()});
    IRMapping map;
    map.map(combine.getArgument(0), over->getArgument(0));
    for (Operation &inner : combine) {
      auto read = dyn_cast<AtOp>(&inner);
      if (read && read.getIndex() == counter) map.map(read.getResult(), over->getArgument(1));
      else rw.clone(inner, map);
    }
  }
  rw.replaceOp(op, raised.getResult());
  return success();
}

mlir::LogicalResult ClusterOrderOp::verify() {
  for (auto type : {getKeys().getType(), getOrder().getType()}) {
    auto memref = llvm::cast<mlir::MemRefType>(type);
    if (memref.getRank() != 1 || !memref.getElementType().isSignlessInteger(64) ||
        memref.getMemorySpaceAsInt() != 0)
      return emitOpError("requires rank-one signless i64 memrefs in host memory");
    mlir::SmallVector<int64_t> strides;
    int64_t offset;
    if (mlir::failed(memref.getStridesAndOffset(strides, offset)))
      return emitOpError("requires strided memrefs");
  }
  return mlir::success();
}

mlir::LogicalResult PartsOp::verify() {
  auto s = llvm::dyn_cast<SeriesType>(getSeries().getType());
  if (!s || s.getElement() != getDelimiter().getType() || !s.getElement().isSignlessInteger())
    return emitOpError("splits a series of integers at a delimiter of the same type");
  if (!isPairsOf(getParts().getType(), 32))
    return emitOpError("gives the parts as a !trikeshed.series<!trikeshed.twinpacked<i32>> (start, length)");
  return mlir::success();
}

mlir::LogicalResult CombineOp::verify() {
  auto r = llvm::cast<SeriesType>(getResult().getType());
  for (mlir::Type t : getParts().getTypes())
    if (llvm::cast<SeriesType>(t).getElement() != r.getElement())
      return emitOpError("combines series of the result's element type");
  return mlir::success();
}

mlir::LogicalResult CombineAllOp::verify() {
  mlir::Block &body = getPart().front();
  if (body.getNumArguments() != 1 || !body.getArgument(0).getType().isIndex())
    return emitOpError("has a region of one index argument, k");
  auto yield = llvm::dyn_cast<YieldOp>(body.getTerminator());
  if (!yield || yield.getValues().size() != 1 || yield.getValues()[0].getType() != getResult().getType())
    return emitOpError("has a region that yields part k, a series of the result's type");
  if (!isPairsOf(getCoordinates().getType(), 32))
    return emitOpError("gives the coordinates as a !trikeshed.series<!trikeshed.twinpacked<i32>> (start, length)");
  return mlir::success();
}

mlir::LogicalResult AdjacencyOp::verify() {
  if (!isSeriesOf(getFrom().getType(), 32) || !isSeriesOf(getTo().getType(), 32) || !isSeriesOf(getEnds().getType(), 32))
    return emitOpError("takes the edges' ends and gives the far ends as !trikeshed.series<i32>");
  if (!isPairsOf(getIndex().getType(), 32))
    return emitOpError("gives each node's (first, count) as a !trikeshed.series<!trikeshed.twinpacked<i32>>");
  return mlir::success();
}

mlir::LogicalResult ClosureOp::verify() {
  if (!isPairsOf(getParents().getType(), 32) || !isPairsOf(getAncestors().getType(), 32))
    return emitOpError("takes and gives each node's (first, count) as a !trikeshed.series<!trikeshed.twinpacked<i32>>");
  if (!isSeriesOf(getAbove().getType(), 32) || !isSeriesOf(getMembers().getType(), 32))
    return emitOpError("takes and gives the nodes they count as a !trikeshed.series<i32>");
  return mlir::success();
}

void TrikeShedDialect::initialize() {
  addTypes<
#define GET_TYPEDEF_LIST
#include "Composite/TrikeShedTypes.cpp.inc"
      >();
  addAttributes<
#define GET_ATTRDEF_LIST
#include "Composite/TrikeShedAttrDefs.cpp.inc"
      >();
  addOperations<
#define GET_OP_LIST
#include "Composite/TrikeShedOps.cpp.inc"
      >();
}

void registerTrikeShedDialect(mlir::DialectRegistry &registry) {
  registry.insert<TrikeShedDialect>();
}

} // namespace composite

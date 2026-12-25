//===- UringLease.td - a ring's window and a value's loan, each given back once -*- tablegen -*-===//
//
// Two dialects of linear values (G0 of TrikeShed's docs/oasis/02-deontic-ods.md):
//
//   uring   `!uring.lease<ring q, T...>` is the one claim on the rows a ring holds (!trikeshed.lane<ring q, T...>).  Its
//           windows read them where they lie; its release lets them go, in O(1)
//   mvs     `!mvs.borrow<T>` is a value lent to be changed.  An SSA value does not change, so what the loan made of it is
//           what the end of the loan gives back: Hylo's inout, said in SSA
//
// A lease and a borrow are linear (LinearTraits.h): consumed exactly once, in the block that made them, after every read
// of them and of what a view of them gave.  So a ring's head moves when all that was read of its window has been read, and
// the verifier says so before anything runs.  linear-to-trikeshed lowers both whole:
//
//   uring.acquire    trikeshed.size: how many rows the lease is of
//   uring.window     trikeshed.take, a column; an `at` of the window is an `at` of the ring, and its `size` the lease's,
//                    with no copy.  Whatever else takes the window (a fold, a call) takes a trikeshed.series of its rows,
//                    which the lowering of that op fills once
//   uring.release    trikeshed.drain to nowhere
//   mvs.borrow       a ring with room for one row in the function's frame, and an append: a cell
//   mvs.read, write  trikeshed.at 0; trikeshed.append, which displaces the row before it
//   mvs.end          trikeshed.at 0
//
//===----------------------------------------------------------------------===//

#ifndef URING_LEASE_TD
#define URING_LEASE_TD

include "mlir/IR/OpBase.td"
include "mlir/IR/AttrTypeBase.td"
include "mlir/Interfaces/SideEffectInterfaces.td"

class Linear_Trait<string name> : NativeOpTrait<name> { let cppNamespace = "::mlir::linear"; }
def Linear_MustConsumeOnce : Linear_Trait<"MustConsumeOnce">;
def Linear_Consumes : Linear_Trait<"Consumes">;

//===----------------------------------------------------------------------===//
// uring: the rows of a ring, leased
//===----------------------------------------------------------------------===//

def Uring_Dialect : Dialect {
  let name = "uring";
  let cppNamespace = "::mlir::uring";
  let summary = "The rows a ring holds, leased, read where they lie and let go";
  let useDefaultTypePrinterParser = 1;
}

def Uring_LeaseType : TypeDef<Uring_Dialect, "Lease"> {
  let mnemonic = "lease";
  let summary = "the one claim on the rows a ring held when it was acquired";
  let parameters = (ins "unsigned":$room, ArrayRefParameter<"::mlir::Type">:$cells);
  let assemblyFormat = "`<` `ring` $room `,` $cells `>`";
  let genVerifyDecl = 1;
}

def Uring_Ring : Type<CPred<"::llvm::isa<::composite::LaneType>($_self) && ::llvm::cast<::composite::LaneType>($_self).getRing()">,
                      "a ring, !trikeshed.lane<ring q, ...>">;

class Uring_Op<string mnemonic, list<Trait> traits = []> : Op<Uring_Dialect, mnemonic, traits>;

def Uring_AcquireOp : Uring_Op<"acquire", [Linear_MustConsumeOnce,
    TypesMatchWith<"the lease is of its ring's room and cells", "ring", "lease",
                   "::mlir::uring::LeaseType::get($_self.getContext(), ::llvm::cast<::composite::LaneType>($_self).getRing(), "
                   "::llvm::cast<::composite::LaneType>($_self).getColumns())">]> {
  let summary = "claim the rows a ring holds";
  let arguments = (ins Uring_Ring:$ring);
  let results = (outs Uring_LeaseType:$lease);
  let assemblyFormat = "$ring attr-dict `:` type($ring) `->` type($lease)";
  let hasVerifier = 1;
  let description = [{
    Law: until the release the rows are the lease's.  An append would displace one of them where the ring is full, and
    the release would let go of a row nobody read where it is not; a drain would let them go; a second lease would claim
    them twice.  So between the two the ring is only read (size, at, drained, take), by whatever column it is named, and
    is handed to no one.  Of a ring that a caller hands over under two names the verifier sees two.
  }];
}

def Uring_WindowOp : Uring_Op<"window", [Pure]> {
  let summary = "the leased rows, a read-only series a column, the oldest first";
  let arguments = (ins Uring_LeaseType:$lease);
  let results = (outs Variadic<AnyType>:$columns);
  let assemblyFormat = "$lease attr-dict `:` type($lease) `->` type($columns)";
  let hasVerifier = 1;
}

def Uring_ReleaseOp : Uring_Op<"release", [Linear_Consumes]> {
  let summary = "let the leased rows go; how many went";
  let arguments = (ins Uring_LeaseType:$lease);
  let results = (outs Index:$went);
  let assemblyFormat = "$lease attr-dict `:` type($lease) `->` type($went)";
  let description = [{ Laws: `went` is the size of the lease's windows; the ring's `drained` is that many more, and its size 0. }];
}

//===----------------------------------------------------------------------===//
// mvs: a value, lent
//===----------------------------------------------------------------------===//

def Mvs_Dialect : Dialect {
  let name = "mvs";
  let cppNamespace = "::mlir::mvs";
  let summary = "Mutable value semantics: a value lent for a scope and given back";
  let useDefaultTypePrinterParser = 1;
}

def Mvs_BorrowType : TypeDef<Mvs_Dialect, "Borrow"> {
  let mnemonic = "borrow";
  let summary = "a loan of a value of type T, which does not leave its scope";
  let parameters = (ins "::mlir::Type":$element);
  let assemblyFormat = "`<` $element `>`";
}

def Mvs_Value : AnyTypeOf<[AnySignlessInteger, AnyFloat], "an integer or a float">;
class Mvs_Lends<string value> : TypesMatchWith<"the borrow is of the value's type", "borrow", value,
                                               "::llvm::cast<::mlir::mvs::BorrowType>($_self).getElement()">;
class Mvs_Op<string mnemonic, list<Trait> traits = []> : Op<Mvs_Dialect, mnemonic, traits>;

def Mvs_BorrowOp : Mvs_Op<"borrow", [Linear_MustConsumeOnce, Mvs_Lends<"owner">]> {
  let summary = "lend a value";
  let arguments = (ins Mvs_Value:$owner);
  let results = (outs Mvs_BorrowType:$borrow);
  let assemblyFormat = "$owner attr-dict `:` type($owner) `->` type($borrow)";
  let description = [{ Laws: a read gives what was written last, and `owner` before any write; `owner` itself is what it was. }];
}

def Mvs_ReadOp : Mvs_Op<"read", [MemoryEffects<[MemRead]>, Mvs_Lends<"value">]> {
  let summary = "the borrowed value, as it is now";
  let arguments = (ins Mvs_BorrowType:$borrow);
  let results = (outs Mvs_Value:$value);
  let assemblyFormat = "$borrow attr-dict `:` type($borrow) `->` type($value)";
}

def Mvs_WriteOp : Mvs_Op<"write", [MemoryEffects<[MemWrite]>, Mvs_Lends<"value">]> {
  let summary = "make the borrowed value another";
  let arguments = (ins Mvs_BorrowType:$borrow, Mvs_Value:$value);
  let assemblyFormat = "$borrow `,` $value attr-dict `:` type($borrow) `,` type($value)";
}

def Mvs_EndOp : Mvs_Op<"end", [Linear_Consumes, Mvs_Lends<"value">]> {
  let summary = "end the loan: the value as the loan left it";
  let arguments = (ins Mvs_BorrowType:$borrow);
  let results = (outs Mvs_Value:$value);
  let assemblyFormat = "$borrow attr-dict `:` type($borrow) `->` type($value)";
}

#endif // URING_LEASE_TD

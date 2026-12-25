//===- DeonticOps.td - who may act, and what a refusal is, as IR -*- tablegen -*-===//
//
// The policy point of TrikeShed's docs/oasis (02-deontic-ods.md, 04-ring1-xacml-gate.md).  Its nouns are XACML 3.0's
// (OASIS Standard, 22 January 2013): a policy decides, and the place that acts on the decision enforces it.
//
//   !deontic.cap<T>              the authority to act over T, a CCEK element (TrikeShed's PRELOAD.md)
//   deontic.with_layer           the handler of a scope: T is given, and the scope holds the cap of it
//   deontic.policy               a PolicySet, by name
//   deontic.gate                 the enforcement point: link credit first, then the policy; an outcome, never a wait
//   !deontic.outcome<Ok, Fail>   the value admitted, or a !deontic.failure: drop, escalate_to_pony or channel_full
//   deontic.outcomeFold          its two sides, a region each; deontic.failure_kind says which refusal
//
// A cap is the lexical scope's.  It is what deontic.with_layer gives its body or a function is handed, and nothing an op
// made, so who may act where is read off the IR, as with a mach right (Mach.td).
//
// Not here yet: a reader of the policy's XACML and the lowering of a gate that needs it.  A policy's text is carried
// unread, and no pass lowers a gate, so nothing runs on a policy that nobody checked.  A gate sees its own function: a
// cap that an op made and a call handed on is for the lowering to refuse, as mach-to-trikeshed refuses such a right.
//
//===----------------------------------------------------------------------===//

#ifndef DEONTIC_OPS_TD
#define DEONTIC_OPS_TD

include "mlir/IR/OpBase.td"
include "mlir/IR/AttrTypeBase.td"
include "mlir/IR/EnumAttr.td"
include "mlir/IR/SymbolInterfaces.td"
include "mlir/Interfaces/SideEffectInterfaces.td"

def Deontic_Dialect : Dialect {
  let name = "deontic";
  let cppNamespace = "::mlir::deontic";
  let summary = "Authority by lexical scope, a policy's enforcement point, and refusals as values";
  let useDefaultTypePrinterParser = 1;
}

def Deontic_FailureKind : I32EnumAttr<"FailureKind", "why a value was not admitted", [
    I32EnumAttrCase<"Drop", 0, "drop">, I32EnumAttrCase<"EscalateToPony", 1, "escalate_to_pony">, I32EnumAttrCase<"ChannelFull", 2, "channel_full">]> {
  let cppNamespace = "::mlir::deontic";
}

def Deontic_CapType : TypeDef<Deontic_Dialect, "Cap"> {
  let mnemonic = "cap";
  let summary = "the authority to act over the CCEK element T, which its scope gives";
  let parameters = (ins "::mlir::Type":$element);
  let assemblyFormat = "`<` $element `>`";
}

def Deontic_FailureType : TypeDef<Deontic_Dialect, "Failure"> {
  let mnemonic = "failure";
  let summary = "a refusal, one of FailureKind's";
}

def Deontic_OutcomeType : TypeDef<Deontic_Dialect, "Outcome"> {
  let mnemonic = "outcome";
  let summary = "Ok or a refusal, one value; Ok is no cap, for authority does not come out of a gate";
  let parameters = (ins "::mlir::Type":$ok, "::mlir::Type":$fail);
  let assemblyFormat = "`<` $ok `,` $fail `>`";
  let genVerifyDecl = 1;
}

class Deontic_Op<string mnemonic, list<Trait> traits = []> : Op<Deontic_Dialect, mnemonic, traits>;

def Deontic_PolicyOp : Deontic_Op<"policy", [Symbol]> {
  let summary = "an XACML 3.0 PolicySet, by name";
  let arguments = (ins SymbolNameAttr:$sym_name, StrAttr:$document);
  let assemblyFormat = "$sym_name $document attr-dict";
}

def Deontic_GateOp : Deontic_Op<"gate", [Pure, DeclareOpInterfaceMethods<SymbolUserOpInterface>,
    TypesMatchWith<"what is admitted is the value", "outcome", "value", "::llvm::cast<::mlir::deontic::OutcomeType>($_self).getOk()">]> {
  let summary = "admit a value or refuse it: the policy's decision, enforced";
  let arguments = (ins Deontic_CapType:$cap, AnyType:$value, Index:$credit, FlatSymbolRefAttr:$policy, Deontic_FailureKind:$on_deny);
  let results = (outs Deontic_OutcomeType:$outcome);
  let assemblyFormat = "$cap `,` $value `,` $credit `by` $policy `else` $on_deny attr-dict `:` type($cap) `,` type($value) `->` type($outcome)";
  let hasVerifier = 1;
  let description = [{
    Laws, in this order.  `credit` is signed: a receiver may lower the limit below what was sent.
      credit <= 0                    channel_full, and the policy is not asked.  AMQP 1.0 Part 2, 2.6.7: "If the
                                     link-credit is less than or equal to zero ... a sender MUST NOT send more messages."
      Permit                         the value, admitted
      Deny, NotApplicable            `on_deny`: drop or escalate_to_pony
      Indeterminate                  escalate_to_pony
    Only Permit admits, which is XACML 3.0's deny-biased enforcement point (7.2.2).
  }];
}

def Deontic_OutcomeFoldOp : Deontic_Op<"outcomeFold", [Pure, SingleBlockImplicitTerminator<"YieldOp">]> {
  let summary = "fold an outcome: one region takes the value admitted, the other the refusal";
  let arguments = (ins Deontic_OutcomeType:$outcome);
  let results = (outs Variadic<AnyType>:$results);
  let regions = (region SizedRegion<1>:$ifOk, SizedRegion<1>:$ifFail);
  let assemblyFormat = "$outcome attr-dict `:` type($outcome) (`->` type($results)^)? $ifOk `,` $ifFail";
  let hasVerifier = 1;
}

def Deontic_FailureKindOp : Deontic_Op<"failure_kind", [Pure]> {
  let summary = "which refusal: 0 drop, 1 escalate_to_pony, 2 channel_full";
  let arguments = (ins Deontic_FailureType:$failure);
  let results = (outs Index:$kind);
  let assemblyFormat = "$failure attr-dict `:` type($failure) `->` type($kind)";
}

def Deontic_WithLayerOp : Deontic_Op<"with_layer", [SingleBlockImplicitTerminator<"YieldOp">]> {
  let summary = "give a scope its handler: the body holds the cap of the element it is given";
  let arguments = (ins AnyType:$element);
  let results = (outs Variadic<AnyType>:$results);
  let regions = (region SizedRegion<1>:$body);
  let assemblyFormat = "$element attr-dict `:` type($element) (`->` type($results)^)? $body";
  let hasVerifier = 1;
  let description = [{ Law: the cap is the body's alone.  It is handed down in a call; no result of the op is one. }];
}

def Deontic_YieldOp : Deontic_Op<"yield", [Terminator, Pure, ParentOneOf<["WithLayerOp", "OutcomeFoldOp"]>]> {
  let summary = "what a region of the dialect gives";
  let arguments = (ins Variadic<AnyType>:$values);
  let assemblyFormat = "($values^ `:` type($values))? attr-dict";
  let builders = [OpBuilder<(ins), [{ /* yields nothing */ }]>];
}

#endif // DEONTIC_OPS_TD

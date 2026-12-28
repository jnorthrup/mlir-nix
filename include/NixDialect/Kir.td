//===- Kir.td - Kotlin backend IR (IrModuleFragment and below) as a dialect -*- tablegen -*-===//
//
// kir is the Kotlin compiler's backend IR, imported 1:1 from the IrModuleFragment a compiler plugin hands over after Fir2Ir
// (the importer is the compiler plugin; nothing here invokes K2).  Every op carries the origin the IR gave its node as an
// `origin` attribute, so an IR -> kir -> IR round trip keeps IrStatementOrigin.  Callees are IdSignature-like strings: a
// callee outside the module is not a symbol of it.  Types are the IR's own: `!kir.type<"kotlin.Int">`.
//
// The ops: func, const, call, lambda, return, throw, try/catch, when, while, branch, yield, continue, break,
// unreachable, the cell (a mutable local) with get/set, the class ops (class, field, static, object, field/static
// get/set), funcRef, stringConcat, spread/vararg and defaultArg.
//
//===----------------------------------------------------------------------===//

#ifndef KIR_TD
#define KIR_TD

include "mlir/IR/OpBase.td"
include "mlir/IR/AttrTypeBase.td"
include "mlir/IR/SymbolInterfaces.td"
include "mlir/Interfaces/ControlFlowInterfaces.td"
include "mlir/Interfaces/SideEffectInterfaces.td"

def Kir_Dialect : Dialect {
  let name = "kir";
  let cppNamespace = "::mlir::kir";
  let summary = "Kotlin backend IR";
  let useDefaultTypePrinterParser = 1;
}

def Kir_TypeType : TypeDef<Kir_Dialect, "Type"> {
  let mnemonic = "type";
  let summary = "an IrType, by its rendered Kotlin name";
  let parameters = (ins "::mlir::StringAttr":$name);
  let assemblyFormat = "`<` $name `>`";
}

def Kir_CellType : TypeDef<Kir_Dialect, "Cell"> {
  let mnemonic = "cell";
  let summary = "the storage of a mutable local (`var`), by the name of the value in it; a cell that does not escape is SSA again after son promotion";
  let parameters = (ins "::mlir::StringAttr":$name);
  let assemblyFormat = "`<` $name `>`";
}

class Kir_Op<string mnemonic, list<Trait> traits = []> : Op<Kir_Dialect, mnemonic, traits>;

def Kir_FuncOp : Kir_Op<"func", [Symbol, IsolatedFromAbove, SingleBlock, NoTerminator]> {
  let summary = "an IrSimpleFunction with a body; `suspend` is IrSimpleFunction.isSuspend";
  let description = [{ An `abstract` function (an abstract or interface member with no body) has an empty block; any other ends in a terminator.  `bounds`
    are its type parameters' erased upper bounds, `T of f: kotlin.Comparable`, for those bounded by more than Any?.
    `access` is the DescriptorVisibility when it is not public; `default_accessor` marks a property accessor the compiler
    wrote (IrDeclarationOrigin.DEFAULT_PROPERTY_ACCESSOR); `overrides` names the declared (not fake) functions it overrides.  `open` marks a function an override may replace (the rest are final, Kotlin's default); `published_api` marks an internal function, or an internal
    property's accessor, annotated @PublishedApi: public on the JVM under its plain name.
    `tailrec` is IrSimpleFunction.isTailrec: its self calls in tail position are jumps.  `facade` names the JVM class a top-level function lives in (its file's facade, `<File>Kt`, as an
    internal name); a member function has none. }];
  let arguments = (ins SymbolNameAttr:$sym_name, TypeAttrOf<FunctionType>:$function_type, UnitAttr:$suspend,
                       OptionalAttr<StrAttr>:$facade, UnitAttr:$tailrec, UnitAttr:$abstract,
                       OptionalAttr<StrArrayAttr>:$bounds, OptionalAttr<StrAttr>:$access, UnitAttr:$default_accessor,
                       OptionalAttr<StrArrayAttr>:$overrides, UnitAttr:$published_api, UnitAttr:$open, UnitAttr:$static_init, OptionalAttr<StrAttr>:$jvm_name, UnitAttr:$inline_fun, UnitAttr:$default_stub, UnitAttr:$static_stub, UnitAttr:$static_member);
  let regions = (region SizedRegion<1>:$body);
  let assemblyFormat = "$sym_name $function_type attr-dict-with-keyword $body";
  let hasVerifier = 1;
}

def Kir_ConstOp : Kir_Op<"const", [Pure]> {
  let summary = "an IrConst";
  let arguments = (ins AnyAttr:$value);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$value `->` type($result) attr-dict";
}

def Kir_CallOp : Kir_Op<"call"> {
  let summary = "an IrCall: arguments are positional, the dispatch receiver first; `type_args` are the instantiation's types, which the JVM erases";
  let arguments = (ins StrAttr:$callee, Variadic<AnyType>:$args, OptionalAttr<StrArrayAttr>:$type_args);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$callee `(` $args `)` `:` functional-type($args, $result) attr-dict";
}

def Kir_LambdaOp : Kir_Op<"lambda", [Pure, SingleBlock]> {
  let summary = "an IrFunctionExpression: a local function as a value; what its body reads of the enclosing function it captures.  `label` names it for the returns out of the lambdas in it, where there are any";
  let arguments = (ins TypeAttrOf<FunctionType>:$function_type, OptionalAttr<StrAttr>:$label);
  let regions = (region SizedRegion<1>:$body);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$function_type `as` type($result) attr-dict-with-keyword $body";
  let hasVerifier = 1;
}

def Kir_TypeOp : Kir_Op<"type_op", [DeclareOpInterfaceMethods<MemoryEffectsOpInterface>]> {
  let summary = "an IrTypeOperatorCall: `kind` is the IrTypeOperator, `operand_type` its typeOperand; CAST, IMPLICIT_CAST and IMPLICIT_NOTNULL check and so can throw: that is the op's one effect";
  let arguments = (ins StrAttr:$kind, StrAttr:$operand_type, AnyType:$operand);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$kind $operand `:` type($operand) `to` $operand_type `->` type($result) attr-dict";
}

def Kir_CellOp : Kir_Op<"cell"> {
  let summary = "the storage of a mutable local: `var` is read and written through it, so a write is never confused with the old value";
  let arguments = (ins AnyType:$init);
  let results = (outs Res<AnyType, "a cell of its own, though another begins with the same value", [MemAlloc]>:$result);
  let assemblyFormat = "$init `:` type($init) `->` type($result) attr-dict";
  let hasVerifier = 1;
}

def Kir_CellGetOp : Kir_Op<"cell_get"> {
  let summary = "the value in a cell as it is now: a read, so one before a write and one after are two";
  let arguments = (ins Arg<AnyType, "the cell read", [MemRead]>:$cell);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$cell `:` type($cell) `->` type($result) attr-dict";
  let hasVerifier = 1;
}

def Kir_CellSetOp : Kir_Op<"cell_set"> {
  let summary = "write a cell; an effect, so it is neither removed nor moved across";
  let arguments = (ins AnyType:$cell, AnyType:$value);
  let assemblyFormat = "$cell `,` $value `:` type($cell) `,` type($value) attr-dict";
  let hasVerifier = 1;
}

def Kir_GetFieldOp : Kir_Op<"get_field"> {
  let summary = "an IrGetField: read a field of a receiver as it is now, so one before a call and one after are two; the field is its owner and name";
  let arguments = (ins StrAttr:$field, Arg<AnyType, "the receiver read", [MemRead]>:$receiver);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$field $receiver attr-dict `:` type($receiver) `->` type($result)";
}

def Kir_SetFieldOp : Kir_Op<"set_field"> {
  let summary = "an IrSetField: write a field of a receiver; an effect, so it is neither removed nor moved across";
  let arguments = (ins StrAttr:$field, AnyType:$receiver, AnyType:$value);
  let assemblyFormat = "$field $receiver `,` $value attr-dict `:` type($receiver) `,` type($value)";
}

def Kir_GetStaticOp : Kir_Op<"get_static"> {
  let summary = "an IrGetField of a static field: no receiver; the field is its owner and name";
  let arguments = (ins StrAttr:$field);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$field attr-dict `:` type($result)";
}

def Kir_SetStaticOp : Kir_Op<"set_static"> {
  let summary = "an IrSetField of a static field: no receiver; an effect";
  let arguments = (ins StrAttr:$field, AnyType:$value);
  let assemblyFormat = "$field $value attr-dict `:` type($value)";
}

def Kir_SpreadOp : Kir_Op<"spread", [Pure]> {
  let summary = "an IrSpreadElement: a whole array passed where a vararg's elements go";
  let arguments = (ins AnyType:$array);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$array attr-dict `:` type($array) `->` type($result)";
}

def Kir_VarargOp : Kir_Op<"vararg"> {
  let summary = "an IrVararg: the elements and the array type they make";
  let arguments = (ins Variadic<AnyType>:$elements);
  let results = (outs Res<AnyType, "an array of its own, though another has the same elements", [MemAlloc]>:$result);
  let assemblyFormat = "$elements attr-dict `:` type($elements) `->` type($result)";
}

def Kir_TryOp : Kir_Op<"try", [SingleBlock, NoTerminator, RecursiveMemoryEffects]> {
  let summary = "an IrTry: the body's value, or the first catch whose type takes the exception, and the finally region run after either";
  let regions = (region SizedRegion<1>:$body, SizedRegion<1>:$catches, VariadicRegion<SizedRegion<1>>:$finally);
  let results = (outs AnyType:$result);
  let assemblyFormat = "attr-dict `:` type($result) $body $catches $finally";
}

// kir.catch, kir.while and kir.branch say nothing of their effects, and MLIR keeps an op of which it knows none.  With their
// regions' effects for their own, a catch or a branch that only yields a value would be dead for having no result, and so
// would a loop that waits on a read.
def Kir_CatchOp : Kir_Op<"catch", [SingleBlock, NoTerminator]> {
  let summary = "an IrCatch: the exception type it takes and the handler region; its parameter is kir.catch_param there";
  let arguments = (ins StrAttr:$type);
  let regions = (region SizedRegion<1>:$body);
  let assemblyFormat = "$type $body attr-dict";
}

def Kir_CatchParamOp : Kir_Op<"catch_param", [MemoryEffects<[MemRead]>, HasParent<"CatchOp">]> {
  let summary = "the caught exception, bound in a kir.catch region: a read of what that catch took, so a catch inside another has its own";
  let results = (outs AnyType:$result);
  let assemblyFormat = "attr-dict `:` type($result)";
}

def Kir_ClassOp : Kir_Op<"class", [Symbol, SymbolTable, IsolatedFromAbove, SingleBlock, NoTerminator]> {
  let summary = "an IrClass: its name, its supertypes, and its members - fields, functions, accessors and nested classes";
  let description = [{ `kind` is the ClassKind (CLASS, INTERFACE, OBJECT, ENUM_CLASS, ENUM_ENTRY, ANNOTATION_CLASS); `superclass`
    names the one supertype that is a class, when there is one - the rest of `supertypes` are interfaces.  `bounds` are its
    type parameters' erased upper bounds, as kir.func's.  `companion` marks a companion object (its instance is a static of the
    outer class, by the companion's own name); `value` marks a value class, whose parameters mangle a JVM method name.  `open` and `abstract` are its
    modality (a sealed class is abstract; neither, it is final); `access` its visibility when not public. }];
  let arguments = (ins SymbolNameAttr:$sym_name, StrArrayAttr:$supertypes, OptionalAttr<StrAttr>:$kind,
                       OptionalAttr<StrAttr>:$superclass, OptionalAttr<StrArrayAttr>:$bounds, UnitAttr:$companion,
                       UnitAttr:$value, UnitAttr:$open, UnitAttr:$abstract, OptionalAttr<StrAttr>:$access);
  let regions = (region SizedRegion<1>:$body);
  let assemblyFormat = "$sym_name $supertypes $body attr-dict";
}

def Kir_FieldOp : Kir_Op<"field", [HasParent<"ClassOp">]> {
  let summary = "an IrField: a storage slot, by name and type; reads and writes are kir.get_field/set_field, or kir.get_static/set_static when static";
  let description = [{ `carrier` is the type a non-null value class is stored as (its underlying type, value classes unwrapped);
    `final` marks a slot written once, at construction (a `val`'s). }];
  let arguments = (ins StrAttr:$name, TypeAttr:$type, UnitAttr:$isStatic, OptionalAttr<TypeAttr>:$carrier, UnitAttr:$final, UnitAttr:$capture, UnitAttr:$enum_entry);
  let assemblyFormat = "$name `:` $type (`static` $isStatic^)? attr-dict";
}

def Kir_StaticOp : Kir_Op<"static", []> {
  let summary = "a top-level property's storage: a static of its file's facade class, by name and type";
  let description = [{ `facade` names the file class that holds it; `final` marks a `val`'s, written once by the facade's static
    initializer (the kir.func `<facade>.<clinit>()`, marked `static_init`, which sets each static in declaration order); `constant` a
    constant's; `access` its visibility when not public.  Reads and writes are kir.get_static and kir.set_static. }];
  let arguments = (ins StrAttr:$name, TypeAttr:$type, StrAttr:$facade, UnitAttr:$final, UnitAttr:$constant, OptionalAttr<StrAttr>:$access);
  let assemblyFormat = "$name `:` $type attr-dict";
}

def Kir_ObjectOp : Kir_Op<"object"> {
  let summary = "an IrGetObjectValue: an object's singleton instance, by its class name; the first one runs its initializer, which is an effect";
  let arguments = (ins StrAttr:$name);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$name attr-dict `:` type($result)";
}

def Kir_WhenOp : Kir_Op<"when", [SingleBlock, NoTerminator, RecursiveMemoryEffects]> {
  let summary = "an IrWhen: the value of the first branch whose condition holds";
  let regions = (region SizedRegion<1>:$branches);
  let results = (outs AnyType:$result);
  let assemblyFormat = "attr-dict `:` type($result) $branches";
  let hasVerifier = 1;
}

def Kir_WhileOp : Kir_Op<"while", [SingleBlock, NoTerminator]> {
  let summary = "an IrWhileLoop: while the condition holds, the body runs; the loop's value is Unit";
  let regions = (region SizedRegion<1>:$condition, SizedRegion<1>:$body);
  let results = (outs AnyType:$result);
  let assemblyFormat = "attr-dict `:` type($result) `cond` $condition `body` $body";
}

def Kir_BranchOp : Kir_Op<"branch", [HasParent<"WhenOp">]> {
  let summary = "an IrBranch: the condition is evaluated, and when it holds so is the result";
  let regions = (region SizedRegion<1>:$condition, SizedRegion<1>:$then);
  let assemblyFormat = "`cond` $condition `then` $then attr-dict";
  let hasVerifier = 1;
}

def Kir_YieldOp : Kir_Op<"yield", [Terminator, Pure, ParentOneOf<["BranchOp", "WhileOp", "TryOp", "CatchOp"]>]> {
  let summary = "the value a branch's condition or result region produces";
  let arguments = (ins AnyType:$value);
  let assemblyFormat = "$value `:` type($value) attr-dict";
}

def Kir_DefaultArgOp : Kir_Op<"default_arg", [Pure]> {
  let summary = "an argument the call left to the callee's default: the value is the callee's to supply";
  let results = (outs AnyType:$result);
  let assemblyFormat = "attr-dict `:` type($result)";
}

def Kir_UnreachableOp : Kir_Op<"unreachable", [Terminator]> {
  let summary = "the end of a block whose last op jumped through a region-holding op: nothing follows";
  let assemblyFormat = "attr-dict";
}

def Kir_ContinueOp : Kir_Op<"continue", [Terminator]> {
  let summary = "an IrContinue: the rest of the loop body is skipped and the condition is tested again.  `depth` counts the loops inside the one it is of, which is the nearest without it";
  let arguments = (ins OptionalAttr<I32Attr>:$depth);
  let assemblyFormat = "attr-dict";
}

def Kir_BreakOp : Kir_Op<"break", [Terminator]> {
  let summary = "an IrBreak: the loop ends.  `depth` counts the loops inside the one it is of, which is the nearest without it";
  let arguments = (ins OptionalAttr<I32Attr>:$depth);
  let assemblyFormat = "attr-dict";
}

def Kir_FuncRefOp : Kir_Op<"func_ref", [Pure]> {
  let summary = "an IrRichFunctionReference: a function reference by its target, with the receiver it is bound to";
  let arguments = (ins StrAttr:$target, Optional<AnyType>:$bound);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$target ($bound^ `:` type($bound))? attr-dict `->` type($result)";
}

def Kir_StringConcatOp : Kir_Op<"string_concat"> {
  let summary = "an IrStringConcatenation: its arguments' strings joined in order; it calls their toString, and has the effects of a call";
  let arguments = (ins Variadic<AnyType>:$parts);
  let results = (outs AnyType:$result);
  let assemblyFormat = "$parts attr-dict `:` type($parts) `->` type($result)";
}

def Kir_ThrowOp : Kir_Op<"throw", [Terminator]> {
  let summary = "an IrThrow: the value is raised and control does not continue";
  let arguments = (ins AnyType:$value);
  let assemblyFormat = "$value `:` type($value) attr-dict";
}

def Kir_ReturnOp : Kir_Op<"return", [Terminator, ReturnLike]> {
  let summary = "an IrReturn, from the nearest enclosing kir.func or kir.lambda, however deep in when regions; it ends the function, which is an effect (a `when` holding one is not dead for its unused result).  `target` names an outer function, or an outer lambda by its label, for a non-local return";
  let arguments = (ins Variadic<AnyType>:$values, OptionalAttr<StrAttr>:$target);
  let assemblyFormat = "($values^ `:` type($values))? attr-dict";
  let hasVerifier = 1;
}

#endif // KIR_TD

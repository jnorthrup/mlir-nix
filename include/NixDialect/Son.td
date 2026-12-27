//===- Son.td - The sea of nodes: when a lambda body exists -------*- tablegen -*-===//
//
// The layer between the nix dialect and TrikeShed's series. A nix.lambda is a node whose body is a graph region of
// nodes; most of those nodes are never evaluated (docs/SEA-OF-NODES.md: 89-90% on nixos-toplevel). The schedule decides
// when they exist. The evaluator does it in memory: `nix.lambda` carries a pool row (`body_index`, `file j row`) and
// the body is minted on the first call from the retained source (MLNIX_DEFER). That deferred shell cannot be printed,
// parsed or verified. This dialect gives it an IR form that can:
//
//   son.pool @bodies { son.body @row0 captures 2 {..} { ^bb0(%c0, %c1, %x): .. } .. }
//   %f = son.defer @bodies::@row0(%a, %b)
//
//   son.body    a lambda body closed over its captures: IsolatedFromAbove, the captures are the first block
//               arguments and the lambda's own argument is the last. The idiom 77de09c:docs/MLIR.md names for the gap that
//               nix.lambda is not isolated: a pass manager can run on a body, on several threads, loaded on demand.
//   son.defer   the lambda as a node that holds no body, only the row it is minted from and the values it captures.
//   nix-defer   nix.lambda -> son.defer + son.body   (the demand schedule, as a rewrite)
//   son-mint    son.defer -> nix.lambda               (the eager schedule; the inverse: a round trip is the identity)
//   kir-defer   kir.lambda -> son.defer + son.body   (the identity schedule of kir, Kotlin's and TypeScript's IR: every body a
//               row; son-mint restores the kir.lambda, as `origin` names it)
//   son.release what a call's frame may keep when it returns: the Graal arm's frame (graal/, BodyRoot.release),
//               made by son-release from the schedule's must-force set (what is forced on every path that returns)
//
// The pool rows are TrikeShed's PoolCol columns (TrikeShed.td).  The arms keep the pool in that form: the native
// evaluator's FilePool is the Cursor, and the Graal arm's Module holds the rows in son.pool's order (a row is its
// index: trikeshed.append) with each body an anchor (trikeshed.anchor: minted by the first call, a constant after).
// Writing them as trikeshed ops in this IR waits for a consumer that reads them here.
//
// The graph itself (Cliff Click's IR as the SeaOfNodes/Simple compiler builds it; its node names): control is a value of
// `!son.ctrl`, made by son.start, an if's two projections, son.region and son.loop, and dead (Simple's XCONTROL) where
// son.xctrl makes it.  Data nodes are arith's.  A son.fun holds one graph region: no op order, every edge a use.
//
//   son.fun @f : (i64) -> i64 {
//   ^bb0(%n: i64):
//     %s = son.start
//     %l = son.loop %s, %b
//     %i = son.phi %l, %c0, %i1 : i64
//     ..
//   }
//
//   peepholes   the ops' canonicalizers (an if on a constant, a region's dead inputs, a phi of one value, a loop that never
//               goes round), run to a fixpoint by the greedy driver (Simple's IterPeeps); arith's folders do the arithmetic
//   idioms      where a peephole can say a subgraph in TrikeShed's algebra it does, and the control goes: a loop that
//               counts from 0 by 1 below a bound and carries one value round is `trikeshed.fold` over the range, a
//               series (SonGraph.cpp).  The counter is coerced to the series' index and back.  What reaches the schedule
//               is then TrikeShed's ops, and trikeshed-lower-cursors makes the loop of them
//   GVN         stock cse: son.phi is Pure, the control nodes have identity and are never merged
//   son-schedule  global code motion into func and cf (SonGraph.cpp): each data node placed between its earliest and latest
//               block on the dominator tree, in the shallowest loop
//
//===----------------------------------------------------------------------===//

#ifndef SON_TD
#define SON_TD

include "mlir/IR/OpBase.td"
include "mlir/IR/AttrTypeBase.td"
include "mlir/IR/EnumAttr.td"
include "mlir/IR/RegionKindInterface.td"
include "mlir/IR/SymbolInterfaces.td"
include "mlir/Interfaces/SideEffectInterfaces.td"
include "NixBase.td"

def Son_Dialect : Dialect {
  let name = "son";
  let cppNamespace = "::mlir::son";
  let summary = "The sea of nodes: its control and data graph, and the schedule of deferred lambda bodies";
  let dependentDialects = ["::mlir::nix::NixDialect", "::mlir::arith::ArithDialect", "::composite::TrikeShedDialect"];
  let useDefaultTypePrinterParser = 1;
}

class Son_Op<string mnemonic, list<Trait> traits = []> : Op<Son_Dialect, mnemonic, traits>;

def Son_CtrlType : TypeDef<Son_Dialect, "Ctrl"> {
  let mnemonic = "ctrl";
  let summary = "control: a point the program reaches (Simple's Type.CONTROL)";
}

// The kind of a node of a son graph (TrikeShed.td's SonNodeCol::Kind)
def Son_NodeKind_Start : I32EnumAttrCase<"Start", 0, "start">;
def Son_NodeKind_XCtrl : I32EnumAttrCase<"XCtrl", 1, "xctrl">;
def Son_NodeKind_If : I32EnumAttrCase<"If", 2, "if">;
def Son_NodeKind_Region : I32EnumAttrCase<"Region", 3, "region">;
def Son_NodeKind_Loop : I32EnumAttrCase<"Loop", 4, "loop">;
def Son_NodeKind_Phi : I32EnumAttrCase<"Phi", 5, "phi">;
def Son_NodeKind_Return : I32EnumAttrCase<"Return", 6, "return">;
def Son_NodeKind_Data : I32EnumAttrCase<"Data", 7, "data">;
def Son_NodeKind : I32EnumAttr<"NodeKind", "the kind of a node of a son graph", [
    Son_NodeKind_Start, Son_NodeKind_XCtrl, Son_NodeKind_If, Son_NodeKind_Region,
    Son_NodeKind_Loop, Son_NodeKind_Phi, Son_NodeKind_Return, Son_NodeKind_Data]> {
  let cppNamespace = "::mlir::son";
}

def Son_FunOp : Son_Op<"fun", [Symbol, IsolatedFromAbove, SingleBlock, NoTerminator,
    DeclareOpInterfaceMethods<RegionKindInterface>]> {
  let summary = "one function as a graph: its parameters are the block's arguments, its nodes are unordered";
  let description = [{
    The graph holds one son.start, and each path it reaches ends in a son.return of the function's result types.
  }];
  let arguments = (ins SymbolNameAttr:$sym_name, TypeAttrOf<FunctionType>:$function_type);
  let regions = (region SizedRegion<1>:$graph);
  let assemblyFormat = "$sym_name `:` $function_type attr-dict-with-keyword $graph";
  let hasVerifier = 1;
}

def Son_StartOp : Son_Op<"start", [HasParent<"FunOp">]> {
  let summary = "where the function's control begins (Simple's StartNode)";
  let results = (outs Son_CtrlType:$ctrl);
  let assemblyFormat = "attr-dict";
}

def Son_XCtrlOp : Son_Op<"xctrl", [Pure]> {
  let summary = "control no path reaches (Simple's XCONTROL): the peepholes make it, and remove what it reaches";
  let results = (outs Son_CtrlType:$ctrl);
  let assemblyFormat = "attr-dict";
}

def Son_IfOp : Son_Op<"if"> {
  let summary = "a branch on an i1: its two results are the true and the false projection (Simple's IfNode and CProjs)";
  let arguments = (ins Son_CtrlType:$ctrl, I1:$pred);
  let results = (outs Son_CtrlType:$then_ctrl, Son_CtrlType:$else_ctrl);
  let assemblyFormat = "$ctrl `,` $pred attr-dict";
  let hasCanonicalizeMethod = 1;
}

def Son_RegionOp : Son_Op<"region"> {
  let summary = "where control merges (Simple's RegionNode); a phi on it takes one value for each input, in order";
  let arguments = (ins Variadic<Son_CtrlType>:$preds);
  let results = (outs Son_CtrlType:$ctrl);
  let assemblyFormat = "$preds attr-dict";
  let hasCanonicalizeMethod = 1;
}

def Son_LoopOp : Son_Op<"loop"> {
  let summary = "a loop's head (Simple's LoopNode): control from before the loop, and from the end of its body";
  let arguments = (ins Son_CtrlType:$entry, Son_CtrlType:$back);
  let results = (outs Son_CtrlType:$ctrl);
  let assemblyFormat = "$entry `,` $back attr-dict";
  let hasCanonicalizeMethod = 1;
}

def Son_PhiOp : Son_Op<"phi", [Pure]> {
  let summary = "the value that arrives with each input of a region or loop (Simple's PhiNode)";
  let description = [{
    `son.phi %r, %a, %b : T` takes %a when control comes from the region's first input and %b from its second.  On a
    son.xctrl it takes no value: it is dead, and goes with its last use.
  }];
  let arguments = (ins Son_CtrlType:$region, Variadic<AnyType>:$values);
  let results = (outs AnyType:$result);
  let hasCustomAssemblyFormat = 1;
  let hasVerifier = 1;
  let hasFolder = 1;
}

def Son_ReturnOp : Son_Op<"return", [HasParent<"FunOp">]> {
  let summary = "the function's result where control reaches it (Simple's ReturnNode)";
  let arguments = (ins Son_CtrlType:$ctrl, Variadic<AnyType>:$values);
  let assemblyFormat = "$ctrl (`,` $values^ `:` type($values))? attr-dict";
  let hasCanonicalizeMethod = 1;
}

def Son_GraphOp : Son_Op<"graph", [Pure]> {
  let summary = "a son.fun's graph projected as TrikeShed's cursor of its nodes and series of its edges";
  let description = [{
    The nodes of `fun`'s graph as a `!trikeshed.cursor<"SonNode", [i32, i32, i32]>` (TrikeShed.td's SonNodeCol:
    kind, inputs, users), in the order the graph holds them (a nested region's ops after their owner), and the graph's
    edges as two `!trikeshed.series<i32>` of node row indices (from, to): one per use of a node's result by another
    node.  Feed the series to `trikeshed.adjacency` for each node's successors, to `trikeshed.closure` for its
    ancestors, or project the cursor with `trikeshed.column`.  Lowered in trikeshed-lower-cursors, through
    CursorLoweringInterface (lib/Dialect/SonDialect.cpp), to constant columns of the module.
  }];
  let arguments = (ins FlatSymbolRefAttr:$fun);
  let results = (outs AnyType:$nodes, AnyType:$from, AnyType:$to);
  let assemblyFormat = "$fun attr-dict `:` `->` type($nodes) `,` type($from) `,` type($to)";
  let hasVerifier = 1;
}

def Son_PoolOp : Son_Op<"pool", [Symbol, SymbolTable, SingleBlock, NoTerminator, IsolatedFromAbove]> {
  let summary = "the lambda bodies that wait for their first call";
  let arguments = (ins SymbolNameAttr:$sym_name);
  let regions = (region SizedRegion<1>:$rows);
  let assemblyFormat = "$sym_name attr-dict-with-keyword $rows";
}

def Son_BodyOp : Son_Op<"body", [Symbol, HasParent<"PoolOp">, SingleBlock, IsolatedFromAbove,
    DeclareOpInterfaceMethods<RegionKindInterface>]> {
  let summary = "one lambda body, closed over its captures";
  let description = [{
    The entry block takes `captures` arguments, then the lambda's argument, all `!nix.value`. `lambda` holds the
    properties of the `nix.lambda` it came from (formals, arg_name, name, positions), so `son-mint` restores it exactly.

    `arg_forced`, derived by `son-release` as `son.release` is: the body forces its argument on every path on which it
    returns, and returns on some path (its must-force set, SonDialect.cpp MustForce); a pattern's body always does, as a
    call checks the set before the body runs. It is a lifetime fact, not permission to move work before the call.

    `forced_captures`, derived the same way: the captures, by index, that the body forces on every path on which it
    returns. With `arg_forced` it gives the must-force set over the block arguments.

    `first_demand` names a block argument (captures first, then the lambda's argument) whose force is the call's
    first demand. The proof follows just the first strict edge, before any other operand or operation can run.
    It can be absent even when `arg_forced` is true. The Graal arm may compute the named argument before a call;
    it can follow captures through directly returned defers, but not through an effect, check or branch it does not know.

    `origin` names the lambda op the body came from when it is not `nix.lambda`: a `kir.lambda` row (kir-defer) takes its
    captures and then the lambda's parameters, of their own types, and `lambda` holds its `function_type`.
  }];
  let arguments = (ins SymbolNameAttr:$sym_name, ConfinedAttr<I32Attr, [IntMinValue<0>]>:$captures, AnyAttr:$lambda,
                       UnitAttr:$arg_forced, OptionalAttr<DenseI32ArrayAttr>:$forced_captures,
                       OptionalAttr<ConfinedAttr<I32Attr, [IntMinValue<0>]>>:$first_demand, OptionalAttr<StrAttr>:$origin);
  let regions = (region SizedRegion<1>:$body);
  let assemblyFormat = "$sym_name `captures` $captures `lambda` $lambda (`arg_forced` $arg_forced^)? "
                       "(`forced_captures` $forced_captures^)? (`first_demand` $first_demand^)? attr-dict-with-keyword $body";
  let hasVerifier = 1;
}

def Son_DeferOp : Son_Op<"defer", [DeclareOpInterfaceMethods<SymbolUserOpInterface>]> {
  let summary = "a lambda that holds no body yet";
  let description = [{
    Evaluating a call of the value mints the row's body with the captures bound to the operands. The value has an
    identity of its own (two defers of one row are two functions), so the result is a fresh value.
  }];
  let arguments = (ins SymbolRefAttr:$row, Variadic<AnyType>:$captures);
  // the lambda it stands for: a Nix function, or (a kir row) the kir.lambda's own type, written after `->`
  let results = (outs Res<AnyType, "a fresh closure with observable identity", [MemAlloc]>:$result);
  let assemblyFormat = "$row `(` custom<NixValues>($captures, type($captures)) `)` custom<SonResult>(type($result)) attr-dict";
}

def Son_ReleaseOp : Son_Op<"release", [ParentOneOf<["BodyOp", "::mlir::nix::ExprOp"]>]> {
  let summary = "what a call's frame may keep when the call returns";
  let description = [{
    The Graal arm's frame, in the IR (graal/: BodyRoot.release).  A call of a body is a frame of slots, one per block
    argument and per op result; an op runs when its value is first forced, and an op result passed on without forcing (a
    list element, an attribute's value, an argument of an apply or a primop, a capture of a defer or of a lambda not
    deferred yet) is a cell that holds the frame until it is forced.  An argument passed on is the caller's cell, as it
    came, and holds no frame.  When the call returns, the frame keeps what its unforced cells can read and releases the
    rest.  Which cells are still unforced is known only then; `kept` is what the IR knows before.  The schedule knows the
    values forced on every path on which the call returns (the must-force set, SonDialect.cpp: the return value, what a
    forced op always forces, what both arms of an if force, a callee's argument where the callee is a defer of the frame
    that forces it; a throw returns on no path): a cell among them is a value by the return and reads nothing.  So `kept`
    is the other cells and their operands, followed through the operands not forced either (a forced one is kept as the
    value it is).  Every value of the frame not in `kept` is released when the call returns, on every path.  The
    verifier checks that no value a cell can read is released; `kept` may hold more (a release that keeps the whole
    frame is sound).  `son-release` makes it; `son-mint` drops it (it is derived, and a minted lambda is not a frame).
  }];
  let arguments = (ins Variadic<NixAny>:$kept);
  let assemblyFormat = "`(` custom<NixValues>($kept, type($kept)) `)` attr-dict";
  let hasVerifier = 1;
}

def Son_LiveOp : Son_Op<"live"> {
  let summary = "the values a suspension point keeps: those live when the coroutine resumes after the call that follows";
  let description = [{
    Placed by `kir-suspend-live` (stage 1 of kir's ladder, lifecycle and async) before each `kir.call` marked `suspend`.  A
    value is live there when a use of it follows the call, or when a loop holding the call (but not the definition) uses it:
    its next iteration reads it after the resume.  The JVM backend keeps these in the coroutine's frame across the call and
    no others; without the op it keeps every value in scope (stage 0).  `son-mint` drops it (it is derived).
  }];
  let arguments = (ins Variadic<AnyType>:$values);
  let assemblyFormat = "`(` ($values^ `:` type($values))? `)` attr-dict";
}

#endif // SON_TD

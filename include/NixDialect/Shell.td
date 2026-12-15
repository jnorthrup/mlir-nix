//===- Shell.td - The nix-std shell line as IR -*- tablegen -*-===//
//
// The shell dialect is the plan a bash line becomes before anything runs: a command with its
// words, and the operators that join commands. It is the IR twin of utils/mlnix/shell.nix in
// TrikeShed and of NixStd's lowering (borg.trikeshed.host): a pipeline is a plan, not a process,
// and nothing here makes a syscall. Redirections, and the lowering to the nix dialect, come next.
//
//===----------------------------------------------------------------------===//

#ifndef SHELL_TD
#define SHELL_TD

include "mlir/IR/OpBase.td"
include "mlir/IR/AttrTypeBase.td"
include "mlir/IR/EnumAttr.td"
include "mlir/Interfaces/SideEffectInterfaces.td"

def Shell_Dialect : Dialect {
  let name = "shell";
  let cppNamespace = "::mlir::shell";
  let summary = "The nix-std shell line as a plan";
  let description = [{
    A line read by the bash grammar, before any command runs: `shell.run` is one command and
    its words, `shell.pipe`, `shell.and`, `shell.or` and `shell.seq` join plans the way `|`,
    `&&`, `||` and `;` do, and `shell.eval` / `shell.var` are the pieces of a word that only a
    session can decide. The plan is a value; the host binding decides what it means.
  }];
  let useDefaultTypePrinterParser = 1;
}

def Shell_PlanType : TypeDef<Shell_Dialect, "Plan"> {
  let mnemonic = "plan";
  let summary = "a shell line as a plan: what runs, not what it prints";
}

class Shell_Op<string mnemonic, list<Trait> traits = []> : Op<Shell_Dialect, mnemonic, traits>;

def Shell_WordType : TypeDef<Shell_Dialect, "Word"> {
  let mnemonic = "word";
  let summary = "one word of a command, after quote removal, before expansion";
}

def Shell_RunOp : Shell_Op<"run", [Pure]> {
  let summary = "one command: a program and its words";
  let arguments = (ins Variadic<Shell_WordType>:$words);
  let results = (outs Shell_PlanType:$plan);
  let assemblyFormat = "$words attr-dict `:` type($plan)";
}

def Shell_LitOp : Shell_Op<"lit", [Pure]> {
  let summary = "a literal piece of a word";
  let arguments = (ins StrAttr:$text);
  let results = (outs Shell_WordType:$word);
  let assemblyFormat = "$text attr-dict `:` type($word)";
}

def Shell_EvalOp : Shell_Op<"eval", [Pure]> {
  let summary = "a command substitution's text, evaluated by the session";
  let arguments = (ins StrAttr:$text);
  let results = (outs Shell_WordType:$word);
  let assemblyFormat = "$text attr-dict `:` type($word)";
}

def Shell_VarOp : Shell_Op<"var", [Pure]> {
  let summary = "a variable the session decides";
  let arguments = (ins StrAttr:$name);
  let results = (outs Shell_WordType:$word);
  let assemblyFormat = "$name attr-dict `:` type($word)";
}

def Shell_ConcatOp : Shell_Op<"concat", [Pure]> {
  let summary = "the pieces of one word, in order";
  let arguments = (ins Variadic<Shell_WordType>:$pieces);
  let results = (outs Shell_WordType:$word);
  let assemblyFormat = "$pieces attr-dict `:` type($word)";
  let hasCanonicalizer = 1;
}

def Shell_Out : I32EnumAttrCase<"Out", 0, "out">;
def Shell_Append : I32EnumAttrCase<"Append", 1, "append">;
def Shell_Err : I32EnumAttrCase<"Err", 2, "err">;
def Shell_ErrAppend : I32EnumAttrCase<"ErrAppend", 3, "err_append">;
def Shell_In : I32EnumAttrCase<"In", 4, "in">;
def Shell_Heredoc : I32EnumAttrCase<"Heredoc", 5, "heredoc">;
def Shell_ErrToOut : I32EnumAttrCase<"ErrToOut", 6, "err_to_out">;
def Shell_Kind : I32EnumAttr<"Kind", "what a redirect does with a stream",
    [Shell_Out, Shell_Append, Shell_Err, Shell_ErrAppend, Shell_In, Shell_Heredoc, Shell_ErrToOut]> {
  let cppNamespace = "::mlir::shell";
}
def Shell_KindAttr : EnumAttr<Shell_Dialect, Shell_Kind, "kind">;

def Shell_RedirectOp : Shell_Op<"redirect"> {
  let summary = "where one stream of the plan goes";
  let description = [{
    `fd` is the descriptor and `kind` is what happens to it: `out`, `append`, `err`, `err_append`,
    `in`, `heredoc` (the body is the session's, the target is the delimiter) or `err_to_out`, which
    names another descriptor and takes no target. The ops are chained in the order written, so
    `> f 2>&1` and `2>&1 > f` differ as they do in bash.
  }];
  let arguments = (ins Shell_PlanType:$plan, Optional<Shell_WordType>:$target, I32Attr:$fd, Shell_Kind:$kind);
  let results = (outs Shell_PlanType:$out);
  let assemblyFormat = "$plan $fd $kind ($target^)? attr-dict `:` type($out)";
  let hasVerifier = 1;
}

def Shell_NoopOp : Shell_Op<"noop", [Pure]> {
  let summary = "an empty line";
  let results = (outs Shell_PlanType:$plan);
  let assemblyFormat = "attr-dict `:` type($plan)";
}

def Shell_PrintOp : Shell_Op<"print"> {
  let summary = "give a plan to the host: it is what runs";
  let arguments = (ins Shell_PlanType:$plan);
  let assemblyFormat = "$plan attr-dict";
}

class Shell_Join<string mnemonic> : Shell_Op<mnemonic, [Pure]> {
  let arguments = (ins Shell_PlanType:$left, Shell_PlanType:$right);
  let results = (outs Shell_PlanType:$plan);
  let assemblyFormat = "$left `,` $right attr-dict `:` type($plan)";
}

def Shell_PipeOp : Shell_Join<"pipe"> {
  let summary = "the left plan's output is the right plan's input";
  let hasCanonicalizer = 1;
}

def Shell_AndOp : Shell_Join<"and"> {
  let summary = "the right plan runs when the left succeeded";
}

def Shell_OrOp : Shell_Join<"or"> {
  let summary = "the right plan runs when the left failed";
}

def Shell_SeqOp : Shell_Join<"seq"> {
  let summary = "the right plan runs whatever the left did";
  let hasCanonicalizer = 1;
}

#endif // SHELL_TD

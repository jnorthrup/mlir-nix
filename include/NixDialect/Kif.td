//===- Kif.td - SUO-KIF as an MLIR dialect ----------------------*- tablegen -*-===//
//
// The layers of the solver, top to bottom (each lowers to the one below):
//
//   kif       this file: KIF terms, facts and rules as ops; the ontology's relations
//             (subclass, instance, domain, range, holds) as typed ops    kif-relations-to-facts ends here
//   nix       the language the solver runs in: a theory becomes `nix.list`s of `nix.str`  kif-to-nix ends here
//   son       the sea of nodes: the schedule of when a node exists                  (not declared yet)
//   trikeshed Join, Series, Cursor: the data the nodes are made of                  (TrikeShed.td)
//
// A KIF term is a node. `kif.atom`, `kif.var` and `kif.list` are pure and live in a graph region, so stock `cse` makes
// equal terms ONE node: hash-consing, the way a sea of nodes shares them, and a fact that two rules mention is one
// value both read. A `kif.theory` holds terms, the facts and rules that use them, and the relation ops that stand for facts.
//
// Mirrors sumo-nix/kif.nix (the reader: an atom is a string, a list is a list) and sumo-nix/datalog.nix (the solver
// for the Horn rules: `(=> antecedent consequent)`), which are the oracle for what the lowering must give.
//
//===----------------------------------------------------------------------===//

#ifndef KIF_TD
#define KIF_TD

include "mlir/IR/OpBase.td"
include "mlir/IR/AttrTypeBase.td"
include "mlir/IR/RegionKindInterface.td"
include "mlir/IR/SymbolInterfaces.td"
include "mlir/Interfaces/SideEffectInterfaces.td"

def Kif_Dialect : Dialect {
  let name = "kif";
  let cppNamespace = "::mlir::kif";
  let summary = "SUO-KIF terms, facts and rules";
  let description = [{
    S-expressions of the Knowledge Interchange Format as pure nodes of a graph region: an atom, a variable (`?x`) and
    a list. A fact asserts a term; a rule says that when its antecedent term holds its consequent term holds.
  }];
  let useDefaultTypePrinterParser = 1;
}

def Kif_TermType : TypeDef<Kif_Dialect, "Term"> {
  let mnemonic = "term";
  let summary = "a KIF term";
}

def Kif_Term : Type<CPred<"::llvm::isa<::mlir::kif::TermType>($_self)">, "a KIF term", "::mlir::kif::TermType">,
    BuildableType<"$_builder.getType<::mlir::kif::TermType>()">;

class Kif_Op<string mnemonic, list<Trait> traits = []> : Op<Kif_Dialect, mnemonic, traits>;

def Kif_AtomOp : Kif_Op<"atom", [Pure]> {
  let summary = "a constant: Human, 3, \"text\"";
  let arguments = (ins StrAttr:$name);
  let results = (outs Kif_Term:$term);
  let assemblyFormat = "$name attr-dict";
}

def Kif_VarOp : Kif_Op<"var", [Pure]> {
  let summary = "a variable: its name starts with ?";
  let arguments = (ins StrAttr:$name);
  let results = (outs Kif_Term:$term);
  let assemblyFormat = "$name attr-dict";
  let hasVerifier = 1;
}

def Kif_ListOp : Kif_Op<"list", [Pure]> {
  let summary = "a parenthesized list of terms";
  let arguments = (ins Variadic<Kif_Term>:$elements);
  let results = (outs Kif_Term:$term);
  let assemblyFormat = "`(` $elements `)` attr-dict";
}

def Kif_TheoryOp : Kif_Op<"theory", [Symbol, SingleBlock, NoTerminator, IsolatedFromAbove,
    DeclareOpInterfaceMethods<RegionKindInterface>]> {
  let summary = "terms, facts and rules";
  let description = [{
    `files` names the KIF files the facts and rules were read from (a fact's or rule's `file` is an index into it: mlnix-kif
    reads a whole bag into one theory, so equal terms of different files are one node).  `ontology` names the theory whose
    top-level `(subclass Child Parent)` facts say what `(instance X Class)` means in a premise (sumo-nix/sumo.nix's isSubclass):
    an instance of a subclass of Class is an instance of Class.  Without it, `instance` is a relation like any other.
  }];
  let arguments = (ins SymbolNameAttr:$sym_name, OptionalAttr<StrArrayAttr>:$files, OptionalAttr<FlatSymbolRefAttr>:$ontology);
  let regions = (region SizedRegion<1>:$body);
  let assemblyFormat = "$sym_name attr-dict-with-keyword $body";
}

def Kif_FactOp : Kif_Op<"fact", [HasParent<"TheoryOp">]> {
  let summary = "a term that holds";
  let arguments = (ins Kif_Term:$term, OptionalAttr<I32Attr>:$file);
  let assemblyFormat = "$term attr-dict";
}

def Kif_RuleOp : Kif_Op<"rule", [HasParent<"TheoryOp">]> {
  let summary = "when the antecedent holds, the consequent holds";
  let description = [{
    The `(=> antecedent consequent)` form. The antecedent is an `and` list of premises, or one premise. The solver
    (sumo-nix/datalog.nix) chains rules forward to a fixpoint and keeps the rule and the premises of every fact it derives.
  }];
  let arguments = (ins Kif_Term:$antecedent, Kif_Term:$consequent, OptionalAttr<I32Attr>:$file);
  let assemblyFormat = "$antecedent `implies` $consequent attr-dict";
}

def Kif_DerivedOp : Kif_Op<"derived", [HasParent<"TheoryOp">]> {
  let summary = "a fact the rules give, with its proof";
  let description = [{
    What `kif-chase` adds to a theory: a fact the rules derive from its facts, the rule that gave it first (`rule`: the
    consequent's relation and the rule's place among the theory's rules, `vulnerable#3`, as sumo-nix/datalog.nix names it),
    and the facts its premises matched, in the premises' order (`from`: their terms; each is a `kif.fact` or another
    `kif.derived` of the theory).  `round` is the round of the fixpoint that found it (1: from the asserted facts alone).
  }];
  let arguments = (ins Kif_Term:$term, StrAttr:$rule, I32Attr:$round, Variadic<Kif_Term>:$from);
  let assemblyFormat = "$term `by` $rule `round` $round (`from` `(` $from^ `)`)? attr-dict";
}

// ---- a theory as TrikeShed's series and cursors (PRELOAD-DIALECTS step 6): what `kif-to-trikeshed` lowers to buffers

def Kif_TermsOp : Kif_Op<"terms", [Pure, DeclareOpInterfaceMethods<SymbolUserOpInterface>]> {
  let summary = "a theory's terms: a cursor of rows, the series of their children, the text of their names";
  let description = [{
    The terms of the theory, one row each, in the order the theory holds them (a term's row is its number):
    `!trikeshed.cursor<"KifTerm", [i8, !trikeshed.twinpacked<i32>, !trikeshed.twinpacked<i32>]>`, the shape of Confix's index:

      0 tag    i8                           0 an atom, 1 a variable, 2 a list
      1 name   !trikeshed.twinpacked<i32>   (start, length) of an atom's or a variable's text in `names` (a string literal
                                            keeps its quotes, as sumo-nix/kif.nix reads it); (0, 0) for a list
      2 kids   !trikeshed.twinpacked<i32>   (first, count) into `kids`: a list's elements, in order; (0, 0) for the others

    `kids` is a `!trikeshed.series<i32>` of term rows, `names` the `!trikeshed.series<i8>` the names are pieces of.  Equal
    terms are one row (the theory holds each once), so two terms are the same term when their rows are equal.
  }];
  let arguments = (ins FlatSymbolRefAttr:$theory);
  let results = (outs AnyType:$terms, AnyType:$kids, AnyType:$names);
  let assemblyFormat = "$theory attr-dict `:` type($terms) `,` type($kids) `,` type($names)";
  let hasVerifier = 1;
}

def Kif_FactsOp : Kif_Op<"facts", [Pure, DeclareOpInterfaceMethods<SymbolUserOpInterface>]> {
  let summary = "a theory's facts: a cursor of (term, file)";
  let description = [{
    `!trikeshed.cursor<"KifFact", [i32, i32]>`: each `kif.fact` of the theory in its order, its term's row (kif.terms) and
    the index of its file in the theory's `files` (-1 when it has none).  A fact asserted twice is two rows.
  }];
  let arguments = (ins FlatSymbolRefAttr:$theory);
  let results = (outs AnyType:$facts);
  let assemblyFormat = "$theory attr-dict `:` type($facts)";
  let hasVerifier = 1;
}

def Kif_RulesOp : Kif_Op<"rules", [Pure, DeclareOpInterfaceMethods<SymbolUserOpInterface>]> {
  let summary = "a theory's rules: a cursor of (antecedent, consequent, file)";
  let description = [{
    `!trikeshed.cursor<"KifRule", [i32, i32, i32]>`: each `kif.rule` of the theory in its order, the rows of its antecedent
    and its consequent (kif.terms), and its file's index (-1 when it has none).
  }];
  let arguments = (ins FlatSymbolRefAttr:$theory);
  let results = (outs AnyType:$rules);
  let assemblyFormat = "$theory attr-dict `:` type($rules)";
  let hasVerifier = 1;
}

def Kif_AtomRowOp : Kif_Op<"atom_row", [Pure, DeclareOpInterfaceMethods<SymbolUserOpInterface>]> {
  let summary = "the row of an atom in a theory's terms (kif.terms), or -1 when the theory has no such atom";
  let description = [{
    `kif.atom_row @kb "subclass" : i32` is the row a query compares a list's head with to find a relation's facts (a theory
    holds each atom once).  kif-to-trikeshed makes it a constant.
  }];
  let arguments = (ins FlatSymbolRefAttr:$theory, StrAttr:$name);
  let results = (outs I32:$row);
  let assemblyFormat = "$theory $name attr-dict `:` type($row)";
}

// ---- the ontology's relations as typed ops
//
// A relation op stands for a KIF fact and lowers to one (`kif-relations-to-facts`); it lives in a `kif.theory`:
//
//   kif.subclass "Human" "Hominid"      ->  (subclass Human Hominid)
//   kif.instance "nginx" "NIXService"   ->  (instance nginx NIXService)
//   kif.domain "part" 1 "Object"        ->  (domain part 1 Object)
//   kif.range  "part" 2 "Object"        ->  (range part 2 Object)
//   kif.holds "dependsOn" ["curl", "openssl"]  ->  (dependsOn curl openssl)
//
// The solver is the layers below them: the facts and the rules of the theory, chained forward by sumo-nix/datalog.nix
// on the nix dialect. Subclass reasoning (an instance of a subclass is an instance of the class) is the ontology's
// (sumo-nix/sumo.nix), read from the pinned Merge.kif.

class Kif_RelationFactOp<string mnemonic, list<Trait> traits = []>
    : Kif_Op<mnemonic, !listconcat(traits, [HasParent<"TheoryOp">])>;

def Kif_SubclassOp : Kif_RelationFactOp<"subclass"> {
  let summary = "every instance of the child is an instance of the parent";
  let arguments = (ins StrAttr:$child, StrAttr:$parent);
  let assemblyFormat = "$child $parent attr-dict";
}

def Kif_InstanceOp : Kif_RelationFactOp<"instance"> {
  let summary = "a thing belongs to a class";
  let arguments = (ins StrAttr:$thing, StrAttr:$class_name);
  let assemblyFormat = "$thing $class_name attr-dict";
}

def Kif_DomainOp : Kif_RelationFactOp<"domain"> {
  let summary = "the class the argument at a position of a relation belongs to";
  let arguments = (ins StrAttr:$relation, ConfinedAttr<I32Attr, [IntMinValue<1>]>:$position, StrAttr:$class_name);
  let assemblyFormat = "$relation $position $class_name attr-dict";
}

def Kif_RangeOp : Kif_RelationFactOp<"range"> {
  let summary = "the class the argument at a position of a relation belongs to, for the value it gives";
  let arguments = (ins StrAttr:$relation, ConfinedAttr<I32Attr, [IntMinValue<1>]>:$position, StrAttr:$class_name);
  let assemblyFormat = "$relation $position $class_name attr-dict";
}

def Kif_HoldsOp : Kif_RelationFactOp<"holds"> {
  let summary = "a relation holds between things";
  let arguments = (ins StrAttr:$relation, StrArrayAttr:$args);
  let assemblyFormat = "$relation $args attr-dict";
}

// ---- a relation of a theory as a TrikeShed cursor (PRELOAD-DIALECTS step 6): lowered in trikeshed-lower-cursors

// Not a Kif_RelationFactOp: a query over a theory's tables, used outside the theory.
def Kif_RelationOp : Op<Kif_Dialect, "relation", [Pure]> {
  let summary = "a relation's rows in a theory: the arguments of each top-level fact (relation a1 .. an), a cursor";
  let description = [{
    sumo-nix's sumo.nix reads a relation as `top name` kept to the forms of its arity whose arguments are strings (not
    lists): `parents` from (subclass Child Parent), `classOf` from (instance Thing Class), `domains` from (domain Relation
    Position Class).  TrikeShed's SumoClassifier.kt taxonomy keeps the same pairs as flat term-id pairs (`subclassEdges`,
    `instanceEdges`, the domain slots).  This op is that projection over a theory's tables (kif.terms, kif.facts):

      %sub = kif.relation %subclass of %facts in %terms, %kids
           : i32, !trikeshed.cursor<"KifFact", [i32, i32]>, !trikeshed.cursor<"KifTerm", [i8, ...]>, !trikeshed.series<i32>
             -> !trikeshed.cursor<"subclass", [i32, i32]>

    `relation` is the row of the relation's atom (kif.atom_row); the result has one i32 column per argument, its width the
    arity, and one row per fact (term rows; a fact asserted twice is two rows), in the facts' order.  A fact is kept when
    its term is a list of arity + 1 elements, the first the relation, none of the others a list.  sumo.nix's strings are
    the atoms, the variables and the string literals; SumoClassifier.kt also leaves out variables, string literals and a
    domain position that is not an integer, so on such facts the two differ, and this op follows sumo.nix.
  }];
  let arguments = (ins I32:$relation, AnyType:$facts, AnyType:$terms, AnyType:$kids);
  let results = (outs AnyType:$rows);
  let assemblyFormat = [{
    $relation `of` $facts `in` $terms `,` $kids attr-dict `:` type($facts) `,` type($terms) `,` type($kids) `->` type($rows)
  }];
  let hasVerifier = 1;
}

#endif // KIF_TD

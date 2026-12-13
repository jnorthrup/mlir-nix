//===- KirToStd.cpp - kir's numeric core in MLIR's shared dialects --------===//
//
// kir-to-std: the part of kir that MLIR's shared dialects already say -- f64 and i1 arithmetic and comparison (arith), a
// var cell (a rank-0 memref), kir.when and kir.while (cf blocks), kir.return (func.return) -- written in them.  Each
// kir.func whose body is wholly that core becomes a func.func named by its Kotlin name's last segment
// (`pkg.fib(kotlin.Double)` is @fib); a kir.func reaching anything else (an object, a call of another function, a
// lambda, a field) stays kir and is reported by name.  From the shared dialects MLIR's own conversions reach the llvm
// dialect (finalize-memref-to-llvm, convert-arith/cf/func-to-llvm), so no LLVM IR is written by hand here.  kir.func's
// only consumers that read it as kir (the JVM backend, son) run on the module before this pass.
//
//===----------------------------------------------------------------------===//

#include "NixDialect/Kir.h"

#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/ControlFlow/IR/ControlFlowOps.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/Dialect/LLVMIR/LLVMDialect.h"
#include "mlir/Dialect/MemRef/IR/MemRef.h"
#include "mlir/IR/Builders.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/IR/IRMapping.h"
#include "mlir/Pass/Pass.h"
#include "llvm/ADT/DenseSet.h"
#include "llvm/ADT/StringMap.h"
#include "llvm/ADT/StringSwitch.h"

using namespace mlir;

namespace {

/// One kir.func's body into one func.func: the builder walks kir's regions in order, each region's ops into the current
/// block, a when's branches and a while's condition and body into blocks of their own.
struct Lowering {
  OpBuilder b;
  func::FuncOp fn;
  IRMapping map;
  std::string why; // the first thing not in the core
  /// the module's functions being written, by Kotlin name: a call of one is a func.call
  const llvm::StringMap<func::FuncOp> *callees = nullptr;

  Lowering(MLIRContext *cx, func::FuncOp fn) : b(cx), fn(fn) {}

  bool fail(const Twine &w) { if (why.empty()) why = w.str(); return false; }
  /// Kotlin's primitives as the JVM holds them: Char is an unsigned 16-bit integer, the rest signed.
  Type prim(StringRef n) {
    return llvm::StringSwitch<Type>(n)
        .Case("kotlin.Double", b.getF64Type()).Case("kotlin.Float", b.getF32Type()).Case("kotlin.Boolean", b.getI1Type())
        .Case("kotlin.Long", b.getI64Type()).Case("kotlin.Int", b.getI32Type()).Case("kotlin.Short", b.getI16Type())
        .Case("kotlin.Char", b.getI16Type()).Case("kotlin.Byte", b.getI8Type()).Default(Type());
  }
  Type ty(Type t) {
    if (auto k = dyn_cast<kir::TypeType>(t)) return prim(k.getName());
    if (auto c = dyn_cast<kir::CellType>(t)) return prim(c.getName());
    return {};
  }
  static bool unit(Type t) { auto k = dyn_cast<kir::TypeType>(t); return k && k.getName() == "kotlin.Unit"; }
  bool ended() { Block *blk = b.getInsertionBlock(); return !blk->empty() && blk->back().hasTrait<OpTrait::IsTerminator>(); }
  /// After a terminator, what follows in kir's region is dead: it goes to a block of its own, which nothing reaches.
  void reopen() { if (ended()) b.setInsertionPointToEnd(b.createBlock(&fn.getBody())); }
  Value v(Value k) { return map.lookupOrNull(k); }
  Value memref(Type t, Location loc) {
    OpBuilder::InsertionGuard g(b);
    b.setInsertionPointToStart(&fn.getBody().front());
    return b.create<memref::AllocaOp>(loc, MemRefType::get({}, t));
  }

  /// A region's ops; what its kir.yield gives (null for none, or a Unit).
  bool region(Region &r, Value &yielded) {
    yielded = {};
    for (Operation &op : r.front()) {
      reopen();
      if (auto y = dyn_cast<kir::YieldOp>(op)) { yielded = v(y.getValue()); continue; }
      if (!lower(op)) return false;
    }
    return true;
  }

  bool lower(Operation &op) {
    Location loc = op.getLoc();
    if (auto c = dyn_cast<kir::ConstOp>(op)) {
      if (unit(c.getType())) return true;
      Type t = ty(c.getType());
      if (!t) return fail("a constant of " + Twine(cast<kir::TypeType>(c.getType()).getName().getValue()));
      Attribute a = c.getValue();
      if (auto f = dyn_cast<FloatAttr>(a); f && t.isF64()) { map.map(c.getResult(), Value(b.create<arith::ConstantOp>(loc, b.getF64FloatAttr(f.getValueAsDouble())))); return true; }
      if (auto x = dyn_cast<IntegerAttr>(a); x && isa<IntegerType>(t) && !t.isInteger(1)) {
        map.map(c.getResult(), Value(b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, x.getValue().sextOrTrunc(t.getIntOrFloatBitWidth()))))); return true; }
      if (auto f = dyn_cast<FloatAttr>(a); f && t.isF32()) { map.map(c.getResult(), Value(b.create<arith::ConstantOp>(loc, b.getF32FloatAttr(f.getValueAsDouble())))); return true; }
      if (auto x = dyn_cast<BoolAttr>(a); x && t.isInteger(1)) { map.map(c.getResult(), Value(b.create<arith::ConstantOp>(loc, b.getBoolAttr(x.getValue())))); return true; }
      return fail("a constant that is not a number or a Boolean");
    }
    if (auto c = dyn_cast<kir::CellOp>(op)) {
      Type t = ty(c.getType());
      if (!t || !v(c.getInit())) return fail("a cell of another type");
      Value m = memref(t, loc);
      b.create<memref::StoreOp>(loc, v(c.getInit()), m, ValueRange{});
      map.map(c.getResult(), m); return true;
    }
    if (auto g = dyn_cast<kir::CellGetOp>(op)) {
      if (!v(g.getCell())) return fail("a cell outside the core");
      map.map(g.getResult(), Value(b.create<memref::LoadOp>(loc, v(g.getCell()), ValueRange{}))); return true;
    }
    if (auto s = dyn_cast<kir::CellSetOp>(op)) {
      if (!v(s.getCell()) || !v(s.getValue())) return fail("a cell outside the core");
      b.create<memref::StoreOp>(loc, v(s.getValue()), v(s.getCell()), ValueRange{}); return true;
    }
    if (auto call = dyn_cast<kir::CallOp>(op)) return lowerCall(call);
    if (auto r = dyn_cast<kir::ReturnOp>(op)) {
      if (r.getTarget() || r.getValues().size() != 1 || !v(r.getValues()[0])) return fail("a return of no core value");
      b.create<func::ReturnOp>(loc, v(r.getValues()[0])); return true;
    }
    if (auto w = dyn_cast<kir::WhenOp>(op)) return lowerWhen(w);
    if (auto w = dyn_cast<kir::WhileOp>(op)) return lowerWhile(w);
    return fail("an op " + op.getName().getStringRef());
  }

  /// A call of a primitive's member or comparison, as the JVM computes it: integer arithmetic wraps, a shift count is
  /// taken modulo the width (ishl masks it; LLVM's shl of the width or more is poison), and what the JVM traps or saturates
  /// (integer division, a float to an integer) is refused.
  bool lowerCall(kir::CallOp call) {
    Location loc = call.getLoc();
    SmallVector<Value> a;
    for (Value x : call.getArgs()) { if (!v(x)) return fail("a call of " + call.getCallee() + " on a value outside the core"); a.push_back(v(x)); }
    StringRef n = call.getCallee();
    Type rt = ty(call.getResult().getType());
    Value r;
    // the comparisons kotlin.internal.ir names, on two values of one type
    auto head = n.substr(0, n.find('('));
    if (head.starts_with("kotlin.internal.ir.") && a.size() == 2 && a[0].getType() == a[1].getType()) {
      StringRef op = head.drop_front(strlen("kotlin.internal.ir."));
      Type t = a[0].getType();
      if (isa<FloatType>(t)) {
        auto p = llvm::StringSwitch<std::optional<arith::CmpFPredicate>>(op)
            .Case("less", arith::CmpFPredicate::OLT).Case("greater", arith::CmpFPredicate::OGT).Case("lessOrEqual", arith::CmpFPredicate::OLE)
            .Case("greaterOrEqual", arith::CmpFPredicate::OGE).Case("ieee754equals", arith::CmpFPredicate::OEQ).Default(std::nullopt);
        if (p) r = b.create<arith::CmpFOp>(loc, *p, a[0], a[1]);
      } else if (isa<IntegerType>(t)) {
        bool u = n.contains("kotlin.Char");
        auto p = llvm::StringSwitch<std::optional<arith::CmpIPredicate>>(op)
            .Case("less", u ? arith::CmpIPredicate::ult : arith::CmpIPredicate::slt).Case("greater", u ? arith::CmpIPredicate::ugt : arith::CmpIPredicate::sgt)
            .Case("lessOrEqual", u ? arith::CmpIPredicate::ule : arith::CmpIPredicate::sle).Case("greaterOrEqual", u ? arith::CmpIPredicate::uge : arith::CmpIPredicate::sge)
            .Case("EQEQ", arith::CmpIPredicate::eq).Case("EQEQEQ", arith::CmpIPredicate::eq).Default(std::nullopt);
        if (p) r = b.create<arith::CmpIOp>(loc, *p, a[0], a[1]);
      }
      if (!r) return fail("a call of " + n);
      map.map(call.getResult(), r); return true;
    }
    // a call of another function of the module being written
    if (callees) if (auto it = callees->find(n); it != callees->end()) {
      func::FuncOp callee = it->second; FunctionType ct = callee.getFunctionType();
      if (ct.getNumInputs() != a.size()) return fail("a call of " + n + " with its defaults");
      for (auto [x, t] : llvm::zip(a, ct.getInputs())) if (x.getType() != t) return fail("a call of " + n + " on another type");
      map.map(call.getResult(), b.create<func::CallOp>(loc, callee, a).getResult(0)); return true;
    }
    // a Float's or Double's bits, as the JVM's floatToRawIntBits / doubleToRawLongBits
    if ((n == "kotlin.toRawBits(kotlin.Float)" || n == "kotlin.toRawBits(kotlin.Double)") && rt && a.size() == 1) {
      map.map(call.getResult(), b.create<arith::BitcastOp>(loc, rt, a[0])); return true;
    }
    // coerceAtLeast / coerceAtMost: `if (this < min) min else this`, so a NaN receiver stays NaN, as Kotlin's
    if ((n.starts_with("kotlin.ranges.coerceAtLeast(") || n.starts_with("kotlin.ranges.coerceAtMost(")) && a.size() == 2 && rt &&
        a[0].getType() == rt && a[1].getType() == rt && !rt.isInteger(1)) {
      bool least = n.starts_with("kotlin.ranges.coerceAtLeast(");
      Value c = isa<FloatType>(rt) ? Value(b.create<arith::CmpFOp>(loc, least ? arith::CmpFPredicate::OLT : arith::CmpFPredicate::OGT, a[0], a[1]))
                                   : Value(b.create<arith::CmpIOp>(loc, least ? arith::CmpIPredicate::slt : arith::CmpIPredicate::sgt, a[0], a[1]));
      map.map(call.getResult(), b.create<arith::SelectOp>(loc, c, a[1], a[0])); return true;
    }
    if (n == "kotlin.Boolean.not()") r = b.create<arith::XOrIOp>(loc, a[0], b.create<arith::ConstantOp>(loc, b.getBoolAttr(true)));
    else if (n == "kotlin.<get-code>(kotlin.Char)") r = b.create<arith::ExtUIOp>(loc, b.getI32Type(), a[0]);
    else if (!rt || a.empty()) return fail("a call of " + n);
    else {
      // a member of a primitive: receiver.op(argument)
      StringRef m = n.substr(0, n.find('(')).rsplit('.').second;
      // Kotlin's promotion: Long.rem(Int), Double.times(Int), Int.plus(Long), ... compute in the result's type
      if (a.size() == 2 && !n.starts_with("kotlin.Char.") && (m == "plus" || m == "minus" || m == "times" || m == "div" || m == "rem") &&
          (a[0].getType() != rt || a[1].getType() != rt) && !rt.isInteger(1))
        for (Value &x : a) {
          Type xt = x.getType();
          if (xt == rt || xt.isInteger(1)) continue;
          if (isa<IntegerType>(xt) && isa<IntegerType>(rt) && xt.getIntOrFloatBitWidth() < rt.getIntOrFloatBitWidth()) x = b.create<arith::ExtSIOp>(loc, rt, x);
          else if (isa<IntegerType>(xt) && isa<FloatType>(rt)) x = b.create<arith::SIToFPOp>(loc, rt, x);
          else if (isa<FloatType>(xt) && isa<FloatType>(rt) && xt.getIntOrFloatBitWidth() < rt.getIntOrFloatBitWidth()) x = b.create<arith::ExtFOp>(loc, rt, x);
        }
      Type t = a[0].getType();
      bool fl = isa<FloatType>(t), in = isa<IntegerType>(t) && !t.isInteger(1);
      bool same = a.size() == 2 && a[1].getType() == t && rt == t;
      if (fl && same && m == "plus") r = b.create<arith::AddFOp>(loc, a[0], a[1]);
      else if (fl && same && m == "minus") r = b.create<arith::SubFOp>(loc, a[0], a[1]);
      else if (fl && same && m == "times") r = b.create<arith::MulFOp>(loc, a[0], a[1]);
      else if (fl && same && m == "div") r = b.create<arith::DivFOp>(loc, a[0], a[1]);
      else if (fl && same && m == "rem") r = b.create<arith::RemFOp>(loc, a[0], a[1]);
      else if (fl && a.size() == 1 && m == "unaryMinus") r = b.create<arith::NegFOp>(loc, a[0]);
      else if (in && (t.isInteger(32) || t.isInteger(64)) && same && m == "plus") r = b.create<arith::AddIOp>(loc, a[0], a[1]);
      else if (in && (t.isInteger(32) || t.isInteger(64)) && same && m == "minus") r = b.create<arith::SubIOp>(loc, a[0], a[1]);
      else if (in && (t.isInteger(32) || t.isInteger(64)) && same && m == "times") r = b.create<arith::MulIOp>(loc, a[0], a[1]);
      // idiv / irem: a zero divisor is the JVM's ArithmeticException (here a failed assertion, which aborts); MIN / -1 wraps
      // to MIN and MIN % -1 is 0, where LLVM's sdiv and srem are undefined, so a -1 divisor is computed apart
      else if (in && (t.isInteger(32) || t.isInteger(64)) && same && (m == "div" || m == "rem")) {
        Value zero = b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, 0)), minus1 = b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, -1));
        b.create<cf::AssertOp>(loc, b.create<arith::CmpIOp>(loc, arith::CmpIPredicate::ne, a[1], zero), "java.lang.ArithmeticException: / by zero");
        Value isM1 = b.create<arith::CmpIOp>(loc, arith::CmpIPredicate::eq, a[1], minus1);
        Value d = b.create<arith::SelectOp>(loc, isM1, b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, 1)), a[1]);
        if (m == "div") r = b.create<arith::SelectOp>(loc, isM1, b.create<arith::SubIOp>(loc, zero, a[0]), b.create<arith::DivSIOp>(loc, a[0], d));
        else r = b.create<arith::RemSIOp>(loc, a[0], d); // x % 1 is 0, as x % -1
      }
      else if (in && (t.isInteger(32) || t.isInteger(64)) && same && m == "and") r = b.create<arith::AndIOp>(loc, a[0], a[1]);
      else if (in && (t.isInteger(32) || t.isInteger(64)) && same && m == "or") r = b.create<arith::OrIOp>(loc, a[0], a[1]);
      else if (in && (t.isInteger(32) || t.isInteger(64)) && same && m == "xor") r = b.create<arith::XOrIOp>(loc, a[0], a[1]);
      else if (in && (t.isInteger(32) || t.isInteger(64)) && a.size() == 1 && rt == t && m == "unaryMinus")
        r = b.create<arith::SubIOp>(loc, b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, 0)), a[0]);
      else if ((in || fl) && a.size() == 1 && rt == t && (m == "inc" || m == "dec")) {
        Value one = fl ? Value(b.create<arith::ConstantOp>(loc, b.getFloatAttr(t, 1.0))) : Value(b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, 1)));
        r = fl ? (m == "inc" ? Value(b.create<arith::AddFOp>(loc, a[0], one)) : Value(b.create<arith::SubFOp>(loc, a[0], one)))
               : (m == "inc" ? Value(b.create<arith::AddIOp>(loc, a[0], one)) : Value(b.create<arith::SubIOp>(loc, a[0], one)));
      }
      else if (in && (t.isInteger(32) || t.isInteger(64)) && a.size() == 1 && rt == t && m == "inv")
        r = b.create<arith::XOrIOp>(loc, a[0], b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, -1)));
      else if (in && (t.isInteger(32) || t.isInteger(64)) && a.size() == 2 && a[1].getType().isInteger(32) && rt == t && (m == "shl" || m == "shr" || m == "ushr")) {
        unsigned w = t.getIntOrFloatBitWidth();
        Value cnt = b.create<arith::AndIOp>(loc, a[1], b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(w - 1)));
        if (w == 64) cnt = b.create<arith::ExtUIOp>(loc, t, cnt);
        if (m == "shl") r = b.create<arith::ShLIOp>(loc, a[0], cnt);
        else if (m == "shr") r = b.create<arith::ShRSIOp>(loc, a[0], cnt);
        else r = b.create<arith::ShRUIOp>(loc, a[0], cnt);
      }
      // conversions: to a wider integer by sign (Char by zero), to a narrower by truncation, an integer to a float exactly as i2d
      else if (a.size() == 1 && m.starts_with("to") && m.size() > 2 && prim(("kotlin." + m.drop_front(2)).str()) == rt) {
        if (rt == t) r = a[0];
        else if (in && isa<IntegerType>(rt) && !rt.isInteger(1)) {
          unsigned fw = t.getIntOrFloatBitWidth(), tw = rt.getIntOrFloatBitWidth();
          bool fromChar = n.starts_with("kotlin.Char.");
          if (tw > fw) r = fromChar ? Value(b.create<arith::ExtUIOp>(loc, rt, a[0])) : Value(b.create<arith::ExtSIOp>(loc, rt, a[0]));
          else if (tw < fw) r = b.create<arith::TruncIOp>(loc, rt, a[0]);
          else r = a[0];
        } else if (in && isa<FloatType>(rt) && !n.starts_with("kotlin.Char.")) r = b.create<arith::SIToFPOp>(loc, rt, a[0]);
        else if (fl && isa<FloatType>(rt)) r = rt.getIntOrFloatBitWidth() > t.getIntOrFloatBitWidth() ? Value(b.create<arith::ExtFOp>(loc, rt, a[0])) : Value(b.create<arith::TruncFOp>(loc, rt, a[0]));
      }
      if (!r) return fail("a call of " + n);
    }
    map.map(call.getResult(), r); return true;
  }

  bool lowerWhen(kir::WhenOp w) {
    Location loc = w.getLoc();
    Value slot;
    if (!unit(w.getType())) { Type t = ty(w.getType()); if (!t) return fail("a when of another type"); slot = memref(t, loc); }
    Block *after = new Block();
    for (Operation &o : w.getBranches().front()) {
      auto br = dyn_cast<kir::BranchOp>(o);
      if (!br) return fail("a when holding " + o.getName().getStringRef());
      Value c;
      if (!region(br.getCondition(), c)) return false;
      if (!c) return fail("a branch condition that yields nothing");
      Block *then = new Block(), *next = new Block();
      fn.getBody().push_back(then); fn.getBody().push_back(next);
      b.create<cf::CondBranchOp>(loc, c, then, next);
      b.setInsertionPointToEnd(then);
      Value y;
      if (!region(br.getThen(), y)) return false;
      if (!ended()) {
        if (slot && y) b.create<memref::StoreOp>(loc, y, slot, ValueRange{});
        b.create<cf::BranchOp>(loc, after);
      }
      b.setInsertionPointToEnd(next);
    }
    b.create<LLVM::UnreachableOp>(loc); // no branch held
    fn.getBody().push_back(after);
    b.setInsertionPointToEnd(after);
    if (slot) map.map(w.getResult(), b.create<memref::LoadOp>(loc, slot, ValueRange{}));
    return true;
  }

  bool lowerWhile(kir::WhileOp w) {
    Location loc = w.getLoc();
    Block *cond = new Block(), *body = new Block(), *exit = new Block();
    fn.getBody().push_back(cond); fn.getBody().push_back(body); fn.getBody().push_back(exit);
    b.create<cf::BranchOp>(loc, cond);
    b.setInsertionPointToEnd(cond);
    Value c;
    if (!region(w.getCondition(), c)) return false;
    if (!c) return fail("a loop condition that yields nothing");
    b.create<cf::CondBranchOp>(loc, c, body, exit);
    b.setInsertionPointToEnd(body);
    Value y;
    if (!region(w.getBody(), y)) return false;
    if (!ended()) b.create<cf::BranchOp>(loc, cond);
    b.setInsertionPointToEnd(exit);
    return true;
  }
};

struct KirToStdPass : PassWrapper<KirToStdPass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(KirToStdPass)
  KirToStdPass() = default;
  KirToStdPass(const KirToStdPass &o) : PassWrapper(o) {}
  Option<bool> dropKept{*this, "drop-kept", llvm::cl::desc("Erase what stays kir: the module holds only the shared dialects (for mlir-opt)"),
                        llvm::cl::init(false)};
  StringRef getArgument() const override { return "kir-to-std"; }
  StringRef getDescription() const override {
    return "Write each kir.func of kir's numeric core in func, cf, arith and memref (a func.func); report the rest by name";
  }
  void getDependentDialects(DialectRegistry &r) const override {
    r.insert<arith::ArithDialect, cf::ControlFlowDialect, func::FuncDialect, memref::MemRefDialect, LLVM::LLVMDialect>();
  }
  void runOnOperation() override {
    ModuleOp m = getOperation();
    MLIRContext *cx = &getContext();
    SmallVector<kir::FuncOp> fns(m.getOps<kir::FuncOp>());
    llvm::StringMap<std::string> why; // the functions that stay kir, and why
    llvm::StringMap<std::string> sym; // the candidates' func.func names
    llvm::StringMap<unsigned> taken;
    SmallVector<kir::FuncOp> live;
    Lowering lw(cx, func::FuncOp{});
    for (kir::FuncOp k : fns) {
      if (k.getBody().front().empty()) continue;
      StringRef full = k.getSymName();
      FunctionType ft = k.getFunctionType();
      if (llvm::any_of(ft.getInputs(), [&](Type t) { return !lw.ty(t); }) || ft.getNumResults() != 1 || !lw.ty(ft.getResult(0))) {
        why[full] = "a parameter or result outside the core"; continue;
      }
      std::string name = full.substr(0, full.find('(')).rsplit('.').second.str();
      for (std::string base = name; unsigned n = taken[base]++; ) { name = base + "_" + std::to_string(n); break; }
      sym[full] = name; live.push_back(k);
    }
    // rounds: every live function written, calling the others as func.call; one that fails stays kir and the round is
    // redone without it (its callers then fail in turn), until a round writes every live function
    while (true) {
      llvm::StringMap<func::FuncOp> out;
      for (kir::FuncOp k : live) {
        FunctionType ft = k.getFunctionType();
        SmallVector<Type> ins, outs;
        for (Type t : ft.getInputs()) ins.push_back(lw.ty(t));
        outs.push_back(lw.ty(ft.getResult(0)));
        OpBuilder ob(k);
        auto fn = ob.create<func::FuncOp>(k.getLoc(), sym[k.getSymName()], FunctionType::get(cx, ins, outs));
        // below 32 bits a value crosses the C ABI extended: Boolean and Char by zero, Byte and Short by sign
        auto ext = [&](Type kt, Type t) -> StringRef {
          if (!isa<IntegerType>(t) || t.getIntOrFloatBitWidth() >= 32) return "";
          StringRef kn = cast<kir::TypeType>(kt).getName().getValue();
          return t.isInteger(1) || kn == "kotlin.Char" ? "llvm.zeroext" : "llvm.signext";
        };
        for (auto [j, t] : llvm::enumerate(ins)) if (StringRef e = ext(ft.getInput(j), t); !e.empty()) fn.setArgAttr(j, e, UnitAttr::get(cx));
        if (StringRef e = ext(ft.getResult(0), outs[0]); !e.empty()) fn.setResultAttr(0, e, UnitAttr::get(cx));
        if (auto fc = k.getFacade()) fn->setAttr("kir.facade", StringAttr::get(cx, *fc));
        fn->setAttr("kir.name", StringAttr::get(cx, k.getSymName()));
        out[k.getSymName()] = fn;
      }
      SmallVector<kir::FuncOp> failed;
      for (kir::FuncOp k : live) {
        func::FuncOp fn = out[k.getSymName()];
        Lowering l(cx, fn);
        l.callees = &out;
        Block *entry = fn.addEntryBlock();
        for (auto [ka, fa] : llvm::zip(k.getBody().front().getArguments(), entry->getArguments())) l.map.map(ka, fa);
        Block *body = l.b.createBlock(&fn.getBody());
        l.b.setInsertionPointToEnd(entry);
        l.b.create<cf::BranchOp>(k.getLoc(), body);
        l.b.setInsertionPointToEnd(body);
        Value unused;
        if (!l.region(k.getBody(), unused)) { why[k.getSymName()] = l.why; failed.push_back(k); continue; }
        if (!l.ended()) l.b.create<LLVM::UnreachableOp>(k.getLoc());
      }
      if (failed.empty()) break;
      for (auto &e : out) e.second.erase();
      llvm::DenseSet<Operation *> drop;
      for (kir::FuncOp k : failed) drop.insert(k);
      llvm::erase_if(live, [&](kir::FuncOp k) { return drop.contains(k); });
    }
    for (kir::FuncOp k : fns)
      if (auto it = why.find(k.getSymName()); it != why.end()) k.emitRemark() << "kir-to-std: " << k.getSymName() << " stays kir: " << it->second;
    for (kir::FuncOp k : live) k.erase();
    if (dropKept)
      for (Operation &op : llvm::make_early_inc_range(m.getBody()->getOperations()))
        if (!isa<func::FuncOp>(op)) op.erase();
    m->setAttr("kir.to_std", StringAttr::get(cx, std::to_string(live.size()) + " written, " + std::to_string(why.size()) + " kept as kir"));
  }
};

} // namespace

namespace mlir::kir {
void registerKirToStdPass() { PassRegistration<KirToStdPass>(); }
} // namespace mlir::kir

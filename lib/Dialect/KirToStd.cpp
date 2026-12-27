//===- KirToStd.cpp - kir's numeric core and objects in MLIR's shared dialects ===//
//
// kir-to-std: the part of kir that MLIR's shared dialects already say -- f64 and i1 arithmetic and comparison (arith), a
// var cell (a rank-0 memref, or an llvm.alloca for a reference), kir.when and kir.while (cf blocks), kir.return
// (func.return), and the object model a CCEK Element and its Key need: a class's instances (class id, key slot,
// fields), field reads and writes, objects, constructors, calls of the module's functions, and the runtime calls to
// lowered/kir/CcekRuntime.mlir for Kotlin's CoroutineContext.  Each kir.func whose body is wholly that core becomes a
// func.func named by its Kotlin name's last segment (`pkg.fib(kotlin.Double)` is @fib); a kir.func reaching anything
// else stays kir and is reported by name.  From the shared dialects MLIR's own conversions reach the llvm dialect
// (finalize-memref-to-llvm, convert-arith/cf/func-to-llvm), so no LLVM IR is written by hand here.  kir.func's only
// consumers that read it as kir (the JVM backend, son) run on the module before this pass.
//
// The object model, in bytes: an instance is allocated by malloc (or the image's own, utils/mach/runtime.mlir).  Its
// i32 class id is at 0 (1 is the runtime's context node), its key at 8 (what an Element is found by), and its fields
// from 16, 8 bytes each.  A reference type is !llvm.ptr.  A suspend function whose body has no suspension point is
// lowered as a plain function: Kotlin returns its value directly when nothing suspends.
//
// A static field or property is an llvm.mlir.global named __kir_static_<name>.  The first read or write of a class's
// static calls the class's guard (__kir_clinit_<class>), which runs its <clinit> once.  An enum instance keeps its
// name at byte 8; `kir.vararg` allocates an array of its elements; `kotlin.enums.enumEntries` is the array itself.
//
// Exceptions: the pending exception is the module's @__kir_exception (null when none).  After every call a lowered
// function checks it and goes to the catch block of the try it is in, or leaves the function (in @main, prints it).
// A try's body runs with that catch as its target; a catch that matches clears the exception and binds its parameter.
// `throw`, `kotlin.check` and `kotlin.require` set the exception.  A try with finally is not lowered yet.
//
// A suspend function that may suspend is lowered as an LLVM coroutine (llvm.coro.id, coro.begin, coro.save,
// coro.suspend, coro.end; the frame is aligned_alloc'd and freed at completion).  Its completion is a trailing
// !llvm.ptr argument and its result is !llvm.ptr: the value, or the address of @__kir_suspended.  A continuation is
// 32 bytes of the runtime (lowered/kir/CoroutineRuntime.mlir): i32 kind 1, i32 padding, ptr coroutine handle, ptr
// result slot, i8 resumed, i8 armed.  A suspend block given to kotlin.coroutines.startCoroutine is lifted to its own
// coroutine function; a suspendCoroutine block is lowered in place, handed the continuation of its suspension point.
// The context runtime is lowered/kir/CcekRuntime.mlir.  A coroutine's CoroutineContext is a trailing !llvm.ptr
// argument after its completion; a startCoroutine block's context is its completion's `context`.  Inside a coroutine
// kotlinx.coroutines.currentCoroutineContext() answers that argument.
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
#include "llvm/ADT/STLExtras.h"
#include "llvm/ADT/SmallPtrSet.h"
#include "llvm/ADT/StringExtras.h"
#include "llvm/ADT/StringMap.h"
#include "llvm/ADT/StringSet.h"
#include "llvm/ADT/StringSwitch.h"
#include <functional>
#include <optional>

using namespace mlir;

namespace {

/// A class of the module: the bytes of one instance and where each field lies.  An instance starts with its i32 class
/// id (8 bytes with its padding), then the slot at byte 8 that holds its key (an Element's), then its fields, 8 bytes
/// each.  Class id 1 is the runtime's context node (lowered/kir/CcekRuntime.mlir); the module's classes are 2 upwards.
struct ClassInfo {
  std::string name;
  unsigned id = 0;
  std::string superclass;
  llvm::StringMap<int> fieldOffsets; // "Owner.field" as kir names it -> byte offset
  unsigned size = 16;
  bool concrete = true;              // can have instances: kind CLASS or OBJECT, not abstract
  std::vector<std::string> chain;    // itself, then its supertypes of the module, breadth first
  std::vector<std::string> ancestors; // chain without itself
  bool enumClass = false;            // kotlin.Enum is one of its supertypes
};
using ClassTable    = llvm::StringMap<ClassInfo>;

/// A static field or top-level property: its lowered type and the class initializer that runs before it is read.
struct StaticInfo {
  Type type;
  std::string clinit;      // full kir name of the class's static initializer, or empty
  std::string clinitGuard; // the guard function that runs it once
};

/// A valid MLIR bare identifier for a Kotlin name: alphanumerics and '_', anything else '_'.
static std::string ident(llvm::StringRef s) {
  std::string o;
  for (char c : s) o += (llvm::isAlnum(c) || c == '_') ? c : '_';
  if (o.empty() || llvm::isDigit(o[0])) o.insert(o.begin(), '_');
  return o;
}

/// The symbol of a static field or property in the lowered module.
static std::string staticSymbol(llvm::StringRef name) { return "__kir_static_" + ident(name); }

/// One kir.func's body into one func.func: the builder walks kir's regions in order, each region's ops into the current
/// block, a when's branches and a while's condition and body into blocks of their own.
struct Lowering {
  /// The signatures of the lowered member functions and lambdas, for dispatch:
  /// a lifted lambda is its class id and its function.
  llvm::DenseMap<Operation *, std::pair<unsigned, func::FuncOp>> *lambdas = nullptr;
  unsigned *nextClassId = nullptr;
  unsigned *lambdaCounter = nullptr;
  unsigned *dispatchCounter = nullptr;

  OpBuilder b;
  func::FuncOp fn;
  IRMapping map;
  std::string why; // the first thing not in the core
  /// the module's functions being written, by Kotlin name: a call of one is a func.call
  const llvm::StringMap<func::FuncOp> *callees = nullptr;
  /// the module's classes, for objects, fields and constructors
  const ClassTable *classes = nullptr;
  /// the module the lowered functions and constants are put in
  ModuleOp module;
  /// the classes whose singleton objects are made (by a helper the pass writes after the rounds)
  llvm::StringSet<> *objectsWanted = nullptr;
  unsigned *stringCounter = nullptr;
  /// while a lambda's body is lowered in place: where its `kir.return` goes (the rest of the enclosing function)
  Block *lambdaExit = nullptr;
  /// whether this function allocated an object (so the module needs @malloc)
  bool *usedMalloc = nullptr;
  /// whether any function was lowered as a coroutine (so the module needs @__kir_suspended, aligned_alloc, free)
  bool *anyCoroutine = nullptr;
  /// the kir functions lowered as LLVM coroutines, by full kir name
  const llvm::StringSet<> *coroutines = nullptr;
  /// the module's statics by the name kir gives them ("demo.Mode.FAST", "demo.counter")
  const llvm::StringMap<StaticInfo> *statics = nullptr;
  /// external functions of the runtime called by leaf name, with their lowered signatures, to declare after lowering
  llvm::StringMap<FunctionType> *externals = nullptr;
  /// the static-initializer guard of each class that has one, by class name
  const llvm::StringMap<std::string> *clinitGuards = nullptr;
  /// this function is lowered as an LLVM coroutine: its completion is the last argument, its result is !llvm.ptr
  bool coroutine = false;
  /// the completion argument of a coroutine (a !llvm.ptr)
  Value completion;
  /// the CoroutineContext of this coroutine (the last argument, a !llvm.ptr): what currentCoroutineContext() gives
  Value coroutineContext;
  /// llvm.coro.id's token and llvm.coro.begin's handle of this coroutine
  Value coroToken, coroHandle;
  /// i1 in the coroutine frame: true once the coroutine has suspended and been resumed
  Value didSuspend;
  /// the single return block of a coroutine: one llvm.coro.end is the fallthrough
  Block *coroReturn = nullptr;
  /// the `resumeWith` function a lifted startCoroutine block calls when it completes after suspending (empty: it resumes
  /// its completion through __kir_cont_resume)
  std::string completionResumeWith;
  /// while lowering a try's body: where an exception goes (its catch blocks)
  Block *exceptionTarget = nullptr;
  /// where an exception leaves this function (made on first need)
  Block *exceptionExit = nullptr;
  /// the value of kir.catch_param inside a catch region
  Value currentException;
  /// the address of @__kir_exception, once read
  Value exceptionAddr;
  /// this is the image's @main: an uncaught exception is printed
  bool entry = false;
  unsigned *blockCounter = nullptr;

  Lowering(MLIRContext *cx, func::FuncOp fn) : b(cx), fn(fn) {}

  bool fail(const Twine &w) { if (why.empty()) why = w.str(); return false; }
  /// Kotlin's primitives as the JVM holds them: Char is an unsigned 16-bit integer, the rest signed.
  Type prim(StringRef n) {
    return llvm::StringSwitch<Type>(n)
        .Case("kotlin.Double", b.getF64Type()).Case("kotlin.Float", b.getF32Type()).Case("kotlin.Boolean", b.getI1Type())
        .Case("kotlin.Long", b.getI64Type()).Case("kotlin.Int", b.getI32Type()).Case("kotlin.Short", b.getI16Type())
        .Case("kotlin.Char", b.getI16Type()).Case("kotlin.Byte", b.getI8Type()).Default(Type());
  }
  Type ptr() { return LLVM::LLVMPointerType::get(b.getContext()); }
  /// A Kotlin type in the shared dialects: a primitive as itself, Unit as no value, any other type (a class, an
  /// interface, a String, an array, a type parameter, a nullable primitive) as a reference, !llvm.ptr.
  Type ty(Type t) {
    if (auto k = dyn_cast<kir::TypeType>(t)) {
      StringRef n = k.getName().getValue();
      if (n == "kotlin.Unit") return {};
      if (Type p = prim(n)) return p;
      return ptr();
    }
    if (auto c = dyn_cast<kir::CellType>(t)) {
      StringRef n = c.getName();
      if (n == "kotlin.Unit") return {};
      if (Type p = prim(n)) return p;
      return ptr();
    }
    return {};
  }
  static bool unit(Type t) { auto k = dyn_cast<kir::TypeType>(t); return k && k.getName() == "kotlin.Unit"; }
  bool ended() { Block *blk = b.getInsertionBlock(); return !blk->empty() && blk->back().hasTrait<OpTrait::IsTerminator>(); }
  /// After a terminator, what follows in kir's region is dead: it goes to a block of its own, which nothing reaches.
  void reopen() { if (ended()) b.setInsertionPointToEnd(b.createBlock(&fn.getBody())); }
  Value v(Value k) { return map.lookupOrNull(k); }

  /// The storage for one value of a primitive type: a rank-0 memref in the entry block.
  Value memref(Type t, Location loc) {
    OpBuilder::InsertionGuard g(b);
    b.setInsertionPointToStart(&fn.getBody().front());
    return b.create<memref::AllocaOp>(loc, MemRefType::get({}, t));
  }
  /// A slot holding one value of `t` for a var or a when's result: a rank-0 memref for a primitive, an llvm.alloca
  /// for a reference (a memref cannot hold a pointer type).
  Value slot(Type t, Location loc) {
    if (t != ptr()) return memref(t, loc);
    OpBuilder::InsertionGuard g(b);
    b.setInsertionPointToStart(&fn.getBody().front());
    Value one = b.create<arith::ConstantOp>(loc, b.getI64IntegerAttr(1));
    return b.create<LLVM::AllocaOp>(loc, ptr(), ptr(), one);
  }
  /// One pointer-sized slot at the start of the function's entry block: a coroutine's LLVM frame keeps what is
  /// allocated there across a suspension, so every value that outlives a suspension point is allocated here.
  Value entrySlot(Type t, Location loc) {
    OpBuilder::InsertionGuard g(b);
    b.setInsertionPointToStart(&fn.getBody().front());
    Value one = b.create<arith::ConstantOp>(loc, b.getI64IntegerAttr(1));
    return b.create<LLVM::AllocaOp>(loc, ptr(), t, one);
  }
  void store(Value s, Value x, Location loc) {
    if (s.getType() == ptr()) b.create<LLVM::StoreOp>(loc, x, s);
    else b.create<memref::StoreOp>(loc, x, s, ValueRange{});
  }
  Value load(Value s, Type t, Location loc) {
    if (s.getType() == ptr()) return b.create<LLVM::LoadOp>(loc, t, s);
    return b.create<memref::LoadOp>(loc, s, ValueRange{});
  }

  /// A Kotlin String constant as a global: the String object's header (i32 class id 0x40000020, then its i32 length),
  /// its characters (a CharSeries window) and the NUL that terminates it, so `__kir_to_cstr` is the characters' address.
  /// The id is what lets `__kir_eq` tell a String from another object; the length is what the runtime walks.
  Value stringConstant(Location loc, llvm::StringRef s) {
    std::string bytes("\x20\x00\x00\x40", 4);
    uint32_t n = uint32_t(s.size());
    for (unsigned i = 0; i < 4; ++i) bytes.push_back(char((n >> (8 * i)) & 0xff));
    bytes += s.str();
    bytes.push_back('\0'); // the window's terminator, so the cstr projection is the characters at byte 8
    std::string name = "__kir_str_" + std::to_string((*stringCounter)++);
    LLVM::GlobalOp global;
    {
      OpBuilder::InsertionGuard guard(b);
      b.setInsertionPointToStart(module.getBody());
      auto type = LLVM::LLVMArrayType::get(b.getI8Type(), bytes.size());
      global = b.create<LLVM::GlobalOp>(loc, type, /*isConstant=*/true, LLVM::Linkage::Internal, name, b.getStringAttr(bytes));
    }
    return b.create<LLVM::AddressOfOp>(loc, global);
  }

  /// Where a field of a module class lies, by the name kir gives it ("Owner.field"), or nothing if the class is not
  /// the module's.
  std::optional<int> fieldOffset(StringRef full) const {
    if (!classes) return std::nullopt;
    auto it = classes->find(full.rsplit('.').first);
    if (it == classes->end()) return std::nullopt;
    auto off = it->second.fieldOffsets.find(full);
    if (off == it->second.fieldOffsets.end()) return std::nullopt;
    return off->second;
  }

  /// Make an instance of a class of the module: malloc its size and put its class id in it.
  Value allocate(const ClassInfo &ci, Location loc) {
    if (usedMalloc) *usedMalloc = true;
    Value size = b.create<arith::ConstantOp>(loc, b.getI64IntegerAttr(ci.size));
    Value obj = b.create<func::CallOp>(loc, "malloc", TypeRange{ptr()}, ValueRange{size}).getResult(0);
    Value id = b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(ci.id));
    b.create<LLVM::StoreOp>(loc, id, obj);
    return obj;
  }

  Value nullPtr(Location loc) { return b.create<LLVM::ZeroOp>(loc, ptr()); }
  /// The COROUTINE_SUSPENDED sentinel: the address of the module's private @__kir_suspended global.
  Value suspendedValue(Location loc) {
    return b.create<LLVM::AddressOfOp>(loc, ptr(), FlatSymbolRefAttr::get(b.getContext(), "__kir_suspended"));
  }

  /// A lambda's captures: the values its body reads that are defined outside it (not its own block arguments).
  static SmallVector<Value> capturesOf(kir::LambdaOp lam) {
    SmallVector<Value> caps;
    Region &body = lam.getBody();
    auto inside = [&](Operation *op) {
      for (Region *r = op->getParentRegion(); r; r = r->getParentRegion())
        if (r == &body) return true;
      return false;
    };
    body.walk([&](Operation *op) {
      for (Value operand : op->getOperands()) {
        if (auto ba = dyn_cast<BlockArgument>(operand); ba && ba.getParentRegion() == &body) continue;
        if (Operation *def = operand.getDefiningOp(); def && inside(def)) continue;
        if (!llvm::is_contained(caps, operand)) caps.push_back(operand);
      }
    });
    return caps;
  }

  /// Whether a body holds a call that may suspend: a call to a coroutine function or to suspendCoroutine.  A nested
  /// lambda's body is visited only when `lambdas` is true.
  static bool maySuspendIn(Operation *root, const llvm::StringSet<> *coroutines, bool lambdas) {
    bool found = false;
    std::function<void(Region &)> visit = [&](Region &r) {
      for (Operation &op : r.front()) {
        if (isa<kir::LambdaOp>(op) && !lambdas) continue;
        if (auto c = dyn_cast<kir::CallOp>(op); c && c->hasAttr("suspend")) {
          StringRef n = c.getCallee();
          if ((coroutines && coroutines->contains(n)) || n.starts_with("kotlin.coroutines.suspendCoroutine(") ||
              n.starts_with("kotlin.coroutines.suspendCoroutineUninterceptedOrReturn(") ||
              n == "kotlinx.coroutines.currentCoroutineContext()")
            found = true;
        }
        for (Region &child : op.getRegions()) visit(child);
      }
    };
    for (Region &r : root->getRegions()) visit(r);
    return found;
  }

  /// The prologue of a coroutine: llvm.coro.id, its frame (coro.size rounded up to coro.align, aligned_alloc), and
  /// llvm.coro.begin.  The i1 flag at didSuspend is false until the coroutine resumes.
  void beginCoroutine(Location loc) {
    MLIRContext *cx = b.getContext();
    if (anyCoroutine) *anyCoroutine = true;
    Value zero32 = b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(0));
    Value zero64 = b.create<arith::ConstantOp>(loc, b.getI64IntegerAttr(0));
    Value one64 = b.create<arith::ConstantOp>(loc, b.getI64IntegerAttr(1));
    Value null = nullPtr(loc);
    coroToken = b.create<LLVM::CoroIdOp>(loc, TokenType::get(cx), zero32, null, null, null);
    Value size = b.create<LLVM::CoroSizeOp>(loc, b.getI64Type());
    Value align = b.create<LLVM::CoroAlignOp>(loc, b.getI64Type());
    Value negAlign = b.create<arith::SubIOp>(loc, zero64, align);
    Value rounded = b.create<arith::AndIOp>(loc, b.create<arith::AddIOp>(loc, size, align), negAlign);
    Value mem = b.create<func::CallOp>(loc, "aligned_alloc", TypeRange{ptr()}, ValueRange{align, rounded}).getResult(0);
    coroHandle = b.create<LLVM::CoroBeginOp>(loc, ptr(), coroToken, mem);
    didSuspend = entrySlot(ptr(), loc);
    Value no = b.create<arith::ConstantOp>(loc, b.getBoolAttr(false));
    b.create<LLVM::StoreOp>(loc, no, didSuspend);
  }

  /// The return block of a coroutine: one llvm.coro.end, then the function returns its argument.
  Block *getCoroReturn(Location loc) {
    if (coroReturn) return coroReturn;
    Block *ret = new Block();
    fn.getBody().push_back(ret);
    ret->addArgument(ptr(), loc);
    OpBuilder::InsertionGuard guard(b);
    b.setInsertionPointToEnd(ret);
    Value none = b.create<LLVM::NoneTokenOp>(loc);
    Value no = b.create<arith::ConstantOp>(loc, b.getBoolAttr(false));
    b.create<LLVM::CoroEndOp>(loc, b.getI1Type(), coroHandle, no, none);
    b.create<func::ReturnOp>(loc, ret->getArgument(0));
    coroReturn = ret;
    return ret;
  }

  /// Suspend the coroutine now: llvm.coro.save and llvm.coro.suspend.  Resuming `cont` re-enters at `after`; if the
  /// coroutine really suspends, `cont` is armed (byte 25) and the coroutine returns COROUTINE_SUSPENDED.
  void suspendHere(Location loc, Block *after, Value cont) {
    Block *resumedBlock = new Block(), *suspendBlock = new Block();
    fn.getBody().push_back(resumedBlock);
    fn.getBody().push_back(suspendBlock);
    Value save = b.create<LLVM::CoroSaveOp>(loc, TokenType::get(b.getContext()), coroHandle);
    Value no = b.create<arith::ConstantOp>(loc, b.getBoolAttr(false));
    Value state = b.create<LLVM::CoroSuspendOp>(loc, b.getI8Type(), save, no);
    Value zero = b.create<arith::ConstantOp>(loc, b.getI8IntegerAttr(0));
    Value resumed = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, state, zero);
    b.create<cf::CondBranchOp>(loc, resumed, resumedBlock, ValueRange{}, suspendBlock, ValueRange{});
    // resumed: the coroutine came back once; flag it and go on
    b.setInsertionPointToEnd(resumedBlock);
    Value yes = b.create<arith::ConstantOp>(loc, b.getBoolAttr(true));
    b.create<LLVM::StoreOp>(loc, yes, didSuspend);
    b.create<cf::BranchOp>(loc, after);
    // really suspended: arm the continuation and return COROUTINE_SUSPENDED (no coro.free: the frame stays)
    b.setInsertionPointToEnd(suspendBlock);
    if (cont) {
      Value ap = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), cont, ArrayRef<LLVM::GEPArg>{25});
      Value one = b.create<arith::ConstantOp>(loc, b.getI8IntegerAttr(1));
      b.create<LLVM::StoreOp>(loc, one, ap);
    }
    Block *ret = getCoroReturn(loc);
    b.create<cf::BranchOp>(loc, ret, ValueRange{suspendedValue(loc)});
  }

  /// Return from a coroutine with `result` (null for Unit): if it had suspended, resume its completion first (or call
  /// the lifted block's completion resumeWith), free the frame, then llvm.coro.end and return.
  bool coroutineReturn(Location loc, Value result) {
    if (!result) result = nullPtr(loc);
    else if (result.getType() != ptr()) {
      // a suspend function's result crosses as a boxed reference
      Value boxed = coerce(result, ptr(), loc);
      if (!boxed) return fail("a suspend function with a result that is not a reference");
      result = boxed;
    }
    Block *notify = new Block(), *freeIt = new Block(), *ret = getCoroReturn(loc);
    fn.getBody().push_back(notify);
    fn.getBody().push_back(freeIt);
    Value had = b.create<LLVM::LoadOp>(loc, b.getI1Type(), didSuspend);
    b.create<cf::CondBranchOp>(loc, had, notify, ValueRange{}, freeIt, ValueRange{});
    b.setInsertionPointToEnd(notify);
    if (!completionResumeWith.empty()) {
      if (!callees) return fail("no " + completionResumeWith + " for the completion");
      auto it = callees->find(completionResumeWith);
      if (it == callees->end()) return fail("no " + completionResumeWith + " for the completion");
      // a startCoroutine block hands a failure to its completion (as Kotlin's coroutine machinery does): the pending
      // exception is cleared before resumeWith runs
      b.create<LLVM::StoreOp>(loc, nullPtr(loc), exceptionGlobal(loc));
      b.create<func::CallOp>(loc, it->second, ValueRange{completion, nullPtr(loc)});
    } else {
      b.create<func::CallOp>(loc, "__kir_cont_resume", TypeRange{}, ValueRange{completion, result});
    }
    b.create<cf::BranchOp>(loc, freeIt);
    b.setInsertionPointToEnd(freeIt);
    Value mem = b.create<LLVM::CoroFreeOp>(loc, ptr(), coroToken, coroHandle);
    b.create<func::CallOp>(loc, "free", TypeRange{}, ValueRange{mem});
    b.create<cf::BranchOp>(loc, ret, ValueRange{result});
    return true;
  }

  /// The kir name of the `resumeWith` of a completion object's type, in the module, if there is one.
  std::string resumeWithOf(Value completionArg) {
    auto t = dyn_cast<kir::TypeType>(completionArg.getType());
    if (!t || !callees) return {};
    std::string prefix = t.getName().getValue().str() + ".resumeWith(";
    for (auto &e : *callees)
      if (e.first().starts_with(prefix)) return e.first().str();
    return {};
  }

  /// The context of a startCoroutine call: its completion object's `<get-context>()` when the module has that
  /// function, else the empty context (null).
  Value contextOf(Value completionArg, Value completionObj, Location loc) {
    auto t = dyn_cast<kir::TypeType>(completionArg.getType());
    if (t && callees) {
      std::string prefix = t.getName().getValue().str() + ".<get-context>(";
      for (auto &e : *callees)
        if (e.first().starts_with(prefix))
          return func::CallOp::create(b, loc, e.second, ValueRange{completionObj}).getResult(0);
    }
    return nullPtr(loc);
  }

  /// A startCoroutine block that may suspend: lifted to its own coroutine function (captures as arguments, then the
  /// completion), called here with the captures and the completion object.  A block that completes synchronously
  /// resumes the completion here; a suspended one resumes it from the coroutine when it completes.
  bool liftSuspendBlock(Location loc, kir::CallOp call, kir::LambdaOp lam) {
    Value completionObj = v(call.getArgs()[1]);
    if (!completionObj) return fail("a startCoroutine with an unlowered completion");
    std::string resumeWith = resumeWithOf(call.getArgs()[1]);
    if (resumeWith.empty()) return fail("no resumeWith for the startCoroutine completion");
    SmallVector<Value> caps = capturesOf(lam);
    SmallVector<Type> ins;
    SmallVector<Value> capVals;
    for (Value cap : caps) {
      Value x = v(cap);
      if (!x) return fail("a capture of the startCoroutine block outside the core");
      ins.push_back(x.getType());
      capVals.push_back(x);
    }
    ins.push_back(ptr()); // the completion
    ins.push_back(ptr()); // the CoroutineContext
    std::string name = "__kir_block_" + std::to_string((*blockCounter)++);
    func::FuncOp lifted;
    {
      OpBuilder::InsertionGuard guard(b);
      b.setInsertionPointToEnd(module.getBody());
      lifted = b.create<func::FuncOp>(loc, name, FunctionType::get(b.getContext(), ins, {ptr()}));
    }
    lifted->setAttr("llvm.passthrough", b.getArrayAttr({b.getStringAttr("presplitcoroutine")}));
    lifted->setAttr("kir.name", b.getStringAttr("startCoroutine block"));
    Block *entry = lifted.addEntryBlock();
    Lowering ll(b.getContext(), lifted);
    ll.callees = callees; ll.classes = classes; ll.module = module; ll.objectsWanted = objectsWanted;
    ll.stringCounter = stringCounter; ll.coroutines = coroutines; ll.blockCounter = blockCounter;
    ll.usedMalloc = usedMalloc; ll.anyCoroutine = anyCoroutine;
    ll.statics = statics; ll.clinitGuards = clinitGuards;
    ll.externals = externals;
    ll.lambdas = lambdas; ll.nextClassId = nextClassId; ll.lambdaCounter = lambdaCounter; ll.dispatchCounter = dispatchCounter;
    ll.entry = false;
    ll.coroutine = true;
    ll.completionResumeWith = resumeWith;
    for (auto [cap, arg] : llvm::zip(caps, entry->getArguments())) ll.map.map(cap, arg);
    ll.completion = entry->getArgument(entry->getNumArguments() - 2);
    ll.coroutineContext = entry->getArgument(entry->getNumArguments() - 1);
    ll.b.setInsertionPointToEnd(entry);
    ll.beginCoroutine(loc);
    Block *exit = new Block();
    Block *prevExit = ll.lambdaExit;
    ll.lambdaExit = exit;
    Value yielded;
    bool ok = ll.region(lam.getBody(), yielded);
    ll.lambdaExit = prevExit;
    if (!ok) { lifted.erase(); return fail("the startCoroutine block: " + ll.why); }
    if (!ll.ended()) ll.b.create<cf::BranchOp>(loc, exit);
    lifted.getBody().push_back(exit);
    ll.b.setInsertionPointToEnd(exit);
    Value result = yielded ? ll.v(yielded) : Value();
    if (!ll.coroutineReturn(loc, result)) { lifted.erase(); return fail(ll.why); }
    // at the call site: run it; if it finished without suspending, resume the completion now
    Value context = contextOf(call.getArgs()[1], completionObj, loc);
    SmallVector<Value> args(capVals.begin(), capVals.end());
    args.push_back(completionObj);
    args.push_back(context);
    Value r = b.create<func::CallOp>(loc, lifted, args).getResult(0);
    checkException(loc);
    Value sentinel = suspendedValue(loc);
    Value isSuspended = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, r, sentinel);
    Block *notSuspended = new Block(), *after = new Block();
    fn.getBody().push_back(notSuspended);
    fn.getBody().push_back(after);
    b.create<cf::CondBranchOp>(loc, isSuspended, after, ValueRange{}, notSuspended, ValueRange{});
    b.setInsertionPointToEnd(notSuspended);
    b.create<func::CallOp>(loc, callees->find(resumeWith)->second, ValueRange{completionObj, nullPtr(loc)});
    b.create<cf::BranchOp>(loc, after);
    b.setInsertionPointToEnd(after);
    return true;
  }

  /// suspendCoroutine(block): make the continuation of this suspension point, lower the block in place with it as
  /// its parameter, and suspend here unless the block resumed the continuation synchronously.
  bool lowerSuspendCoroutine(kir::CallOp call) {
    Location loc = call.getLoc();
    if (!coroutine || !coroHandle) return fail("suspendCoroutine outside a coroutine");
    Operation *def = call.getArgs()[0].getDefiningOp();
    auto lam = def ? dyn_cast<kir::LambdaOp>(def) : kir::LambdaOp();
    if (!lam) return fail("a suspendCoroutine block that is not a lambda");
    if (lam.getBody().front().getNumArguments() != 1) return fail("a suspendCoroutine block of not one parameter");
    Value slot = entrySlot(ptr(), loc);
    Value cont = b.create<func::CallOp>(loc, "__kir_cont_new", TypeRange{ptr()}, ValueRange{coroHandle, slot}).getResult(0);
    Block *afterBody = new Block();
    Block *saved = lambdaExit;
    lambdaExit = afterBody;
    map.map(lam.getBody().front().getArgument(0), cont);
    Value yielded;
    bool ok = region(lam.getBody(), yielded);
    lambdaExit = saved;
    if (!ok) return false;
    if (!ended()) b.create<cf::BranchOp>(loc, afterBody);
    fn.getBody().push_back(afterBody);
    b.setInsertionPointToEnd(afterBody);
    // if the block resumed the continuation already, the result is in the slot; else suspend here
    Value resumedPtr = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), cont, ArrayRef<LLVM::GEPArg>{24});
    Value resumed = b.create<LLVM::LoadOp>(loc, b.getI8Type(), resumedPtr);
    Value zero = b.create<arith::ConstantOp>(loc, b.getI8IntegerAttr(0));
    Value wasResumed = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::ne, resumed, zero);
    Block *sync = new Block(), *after = new Block();
    fn.getBody().push_back(sync);
    fn.getBody().push_back(after);
    b.create<cf::CondBranchOp>(loc, wasResumed, after, ValueRange{}, sync, ValueRange{});
    b.setInsertionPointToEnd(sync);
    suspendHere(loc, after, cont);
    b.setInsertionPointToEnd(after);
    Value result = b.create<LLVM::LoadOp>(loc, ptr(), slot);
    if (!unit(call.getResult().getType())) {
      Value res = coerce(result, ty(call.getResult().getType()), loc);
      if (!res) return fail("suspendCoroutine of a type not lowered: " + call.getCallee());
      map.map(call.getResult(), res);
    }
    return true;
  }

  /// Resolve a static by the name kir gives it, running its class's initializer guard first when it has one.
  bool staticOf(Location loc, StringRef name, const StaticInfo *&info) {
    info = nullptr;
    if (!statics) return fail("a static outside the module's: " + name);
    auto it = statics->find(name);
    if (it == statics->end()) return fail("a static of no class of the module: " + name);
    if (!it->second.clinit.empty()) {
      if (!callees || !callees->contains(it->second.clinit)) return fail("a static whose class initializer stays kir: " + name);
      b.create<func::CallOp>(loc, it->second.clinitGuard, TypeRange{}, ValueRange{});
    }
    info = &it->second;
    return true;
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

  /// Whether a class is the other or a subtype of it, by the names of the module's classes.
  bool isSubtype(StringRef cls, StringRef of) const {
    if (cls == of) return true;
    auto it = classes->find(cls);
    return it != classes->end() && llvm::is_contained(it->second.ancestors, of.str());
  }

  /// A function that dispatches a call on the receiver's class id: one case per class, llvm.unreachable otherwise.
  func::FuncOp makeDispatch(ArrayRef<std::pair<unsigned, func::FuncOp>> table, ArrayRef<Value> a, Type rt, Location loc) {
    std::string name = "__kir_dispatch_" + std::to_string((*dispatchCounter)++);
    SmallVector<Type> ins;
    for (Value x : a) ins.push_back(x.getType());
    SmallVector<Type> outs;
    if (rt) outs.push_back(rt);
    func::FuncOp d;
    {
      OpBuilder::InsertionGuard g(b);
      b.setInsertionPointToEnd(module.getBody());
      d = b.create<func::FuncOp>(loc, name, FunctionType::get(b.getContext(), ins, outs));
    }
    Block *entry = d.addEntryBlock();
    Block *after = new Block();
    d.getBody().push_back(after);
    if (rt) after->addArgument(rt, loc);
    OpBuilder db = OpBuilder::atBlockEnd(entry);
    Value id = db.create<LLVM::LoadOp>(loc, db.getI32Type(), entry->getArgument(0));
    SmallVector<Value> args(entry->getArguments().begin(), entry->getArguments().end());
    for (auto &[classId, target] : table) {
      Value cid = db.create<arith::ConstantOp>(loc, db.getI32IntegerAttr(classId));
      Value eq = db.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, id, cid);
      Block *hit = new Block(), *next = new Block();
      d.getBody().push_back(hit);
      d.getBody().push_back(next);
      db.create<cf::CondBranchOp>(loc, eq, hit, ValueRange{}, next, ValueRange{});
      db.setInsertionPointToEnd(hit);
      auto c = db.create<func::CallOp>(loc, target, args);
      if (rt) db.create<cf::BranchOp>(loc, after, c.getResult(0));
      else db.create<cf::BranchOp>(loc, after);
      db.setInsertionPointToEnd(next);
    }
    db.create<LLVM::UnreachableOp>(loc); // no class of the module matches: fail closed
    db.setInsertionPointToEnd(after);
    if (rt) db.create<func::ReturnOp>(loc, after->getArgument(0));
    else db.create<func::ReturnOp>(loc);
    return d;
  }

  /// A member call on a class of the module: the one function every subtype's implementation is, or a dispatch on
  /// the receiver's class id.  `target` is null when it is not a member call of the module's.
  bool resolveMember(kir::CallOp call, ArrayRef<Value> a, Type rt, func::FuncOp &target) {
    target = func::FuncOp();
    if (!classes || !callees || a.empty() || a[0].getType() != ptr()) return true;
    StringRef n = call.getCallee();
    StringRef head = n.substr(0, n.find('('));
    StringRef owner = head.rsplit('.').first;
    if (!classes->contains(owner)) return true;
    StringRef method = head.rsplit('.').second;
    std::string methodAndArgs = (method + n.substr(n.find('('))).str();
    SmallVector<std::pair<unsigned, func::FuncOp>> table;
    for (auto &e : *classes) {
      const ClassInfo &ci = e.second;
      if (!ci.concrete) continue;
      if (ci.name != owner.str() && !llvm::is_contained(ci.ancestors, owner.str())) continue;
      bool found = false;
      for (const std::string &c : ci.chain) {
        auto it = callees->find(c + "." + methodAndArgs);
        if (it != callees->end()) { table.push_back({ci.id, it->second}); found = true; break; }
      }
      if (!found) return fail("no lowered implementation of " + n + " for " + ci.name);
    }
    if (table.empty()) return true;
    llvm::sort(table, [](const auto &x, const auto &y) { return x.first < y.first; });
    // every concrete class under the receiver calls the same function: call it directly
    if (llvm::all_of(table, [&](const auto &p) { return p.second == table[0].second; })) { target = table[0].second; return true; }
    target = makeDispatch(table, a, rt, call.getLoc());
    return true;
  }

  /// Whether a lambda is lowered where it stands rather than as a value: a startCoroutine or suspendCoroutine block.
  static bool isInlineBlock(kir::LambdaOp lam) {
    Value res = lam.getResult();
    if (!res.hasOneUse()) return false;
    auto call = dyn_cast<kir::CallOp>(*res.getUsers().begin());
    if (!call) return false;
    StringRef n = call.getCallee();
    return n.starts_with("kotlin.coroutines.startCoroutine(") || n.starts_with("kotlin.coroutines.suspendCoroutine(") ||
           n.starts_with("kotlin.coroutines.suspendCoroutineUninterceptedOrReturn(");
  }

  /// The lifted function of a lambda argument of a call (a kir.lambda lowered before the call), or null.
  func::FuncOp lambdaOf(Value kirArg) const {
    if (!lambdas) return func::FuncOp();
    Operation *def = kirArg.getDefiningOp();
    if (!def) return func::FuncOp();
    auto it = lambdas->find(def);
    return it == lambdas->end() ? func::FuncOp() : it->second.second;
  }

  /// A lambda as a value: its body lifted to a function (self first, then its parameters), and a closure instance
  /// with its class id at 0 and the values it captures from byte 16, 8 bytes each.
  bool liftLambda(kir::LambdaOp lam, Location loc) {
    SmallVector<Value> caps = capturesOf(lam);
    SmallVector<Value> capVals;
    for (Value cap : caps) {
      Value x = v(cap);
      if (!x) return fail("a lambda's capture outside the core");
      capVals.push_back(x);
    }
    unsigned id = (*nextClassId)++;
    std::string name = "__kir_lambda_" + std::to_string((*lambdaCounter)++);
    Block &lamBody = lam.getBody().front();
    SmallVector<Type> ins{ptr()};
    for (BlockArgument arg : lamBody.getArguments()) {
      Type t = ty(arg.getType());
      if (!t) return fail("a lambda parameter outside the core");
      ins.push_back(t);
    }
    Type resultType = ty(lam.getFunctionType().getResult(0));
    SmallVector<Type> outs;
    if (resultType) outs.push_back(resultType);
    func::FuncOp lifted;
    {
      OpBuilder::InsertionGuard g(b);
      b.setInsertionPointToEnd(module.getBody());
      lifted = b.create<func::FuncOp>(loc, name, FunctionType::get(b.getContext(), ins, outs));
    }
    lifted->setAttr("kir.name", b.getStringAttr("lambda " + name));
    Block *entry = lifted.addEntryBlock();
    Lowering ll(b.getContext(), lifted);
    ll.callees = callees; ll.classes = classes; ll.module = module; ll.objectsWanted = objectsWanted;
    ll.stringCounter = stringCounter; ll.usedMalloc = usedMalloc; ll.anyCoroutine = anyCoroutine;
    ll.coroutines = coroutines; ll.blockCounter = blockCounter;
    ll.statics = statics; ll.clinitGuards = clinitGuards;
    ll.externals = externals;
    ll.lambdas = lambdas; ll.nextClassId = nextClassId; ll.lambdaCounter = lambdaCounter; ll.dispatchCounter = dispatchCounter;
    ll.b.setInsertionPointToEnd(entry);
    for (auto [i, cap] : llvm::enumerate(caps)) {
      Type t = capVals[i].getType();
      Value fp = ll.b.create<LLVM::GEPOp>(loc, ptr(), ll.b.getI8Type(), entry->getArgument(0), ArrayRef<LLVM::GEPArg>{16 + 8 * int(i)});
      ll.map.map(cap, ll.b.create<LLVM::LoadOp>(loc, t, fp));
    }
    for (auto [i, arg] : llvm::enumerate(lamBody.getArguments())) ll.map.map(arg, entry->getArgument(1 + i));
    Block *body = ll.b.createBlock(&lifted.getBody());
    ll.b.setInsertionPointToEnd(entry);
    ll.b.create<cf::BranchOp>(loc, body);
    ll.b.setInsertionPointToEnd(body);
    Value yielded;
    if (!ll.region(lam.getBody(), yielded)) { lifted.erase(); return fail("the lambda: " + ll.why); }
    if (!ll.ended()) ll.b.create<LLVM::UnreachableOp>(loc);
    // the closure, on the heap: class id at 0, captures from 16
    if (usedMalloc) *usedMalloc = true;
    Value size = b.create<arith::ConstantOp>(loc, b.getI64IntegerAttr(16 + 8 * capVals.size()));
    Value obj = b.create<func::CallOp>(loc, "malloc", TypeRange{ptr()}, ValueRange{size}).getResult(0);
    Value cid = b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(id));
    b.create<LLVM::StoreOp>(loc, cid, obj);
    for (auto [i, x] : llvm::enumerate(capVals)) {
      Value fp = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), obj, ArrayRef<LLVM::GEPArg>{16 + 8 * int(i)});
      b.create<LLVM::StoreOp>(loc, x, fp);
    }
    map.map(lam.getResult(), obj);
    (*lambdas)[lam] = {id, lifted};
    return true;
  }

  /// A kir type's name without its nullable mark.
  static StringRef baseName(StringRef n) { return n.ends_with('?') ? n.drop_back() : n; }
  static StringRef kotlinTypeName(Value v) {
    if (auto t = dyn_cast<kir::TypeType>(v.getType())) return t.getName().getValue();
    return {};
  }

  /// The lowered function implementing `methodAndArgs` for a class: its own, or the nearest module ancestor's.
  func::FuncOp resolveMethod(StringRef className, StringRef methodAndArgs) const {
    if (!classes || !callees) return func::FuncOp();
    auto it = classes->find(className);
    if (it == classes->end()) return func::FuncOp();
    for (const std::string &c : it->second.chain) {
      auto f = callees->find((c + "." + methodAndArgs).str());
      if (f != callees->end()) return f->second;
    }
    return func::FuncOp();
  }

  /// `x is T`: x is not null and its class id is T's, or a module subclass's.  For a primitive T on a
  /// reference, the box's id.  Null when T names no class the image knows.
  Value instanceof(Value x, StringRef typeName, Location loc) {
    if (!isa<LLVM::LLVMPointerType>(x.getType())) return Value();
    typeName = baseName(typeName);
    SmallVector<unsigned> ids;
    if (classes) for (auto &e : *classes) {
      const ClassInfo &ci = e.second;
      if (!ci.concrete) continue;
      if (ci.name == typeName.str() || llvm::is_contained(ci.ancestors, typeName.str())) ids.push_back(ci.id);
    }
    if (ids.empty()) {
      if (typeName == "kotlin.String") ids.push_back(0x40000020u);
      else if (typeName == "kotlin.Int") ids.push_back(0x40000001u);
      else if (typeName == "kotlin.Long") ids.push_back(0x40000002u);
      else if (typeName == "kotlin.Boolean") ids.push_back(0x40000003u);
      else if (typeName == "kotlin.Any") return LLVM::ICmpOp::create(b, loc, LLVM::ICmpPredicate::ne, x, nullPtr(loc));
      else if (classes && classes->contains(typeName)) return arith::ConstantOp::create(b, loc, b.getBoolAttr(false));
      else return Value();
    }
    Value notNull = LLVM::ICmpOp::create(b, loc, LLVM::ICmpPredicate::ne, x, nullPtr(loc));
    Block *then = new Block(), *els = new Block(), *join = new Block();
    fn.getBody().push_back(then); fn.getBody().push_back(els); fn.getBody().push_back(join);
    join->addArgument(b.getI1Type(), loc);
    b.create<cf::CondBranchOp>(loc, notNull, then, ValueRange{}, els, ValueRange{});
    b.setInsertionPointToEnd(then);
    Value id = LLVM::LoadOp::create(b, loc, b.getI32Type(), x);
    Value acc;
    for (unsigned cid : ids) {
      Value c = arith::ConstantOp::create(b, loc, b.getI32IntegerAttr(int32_t(cid)));
      Value eq = LLVM::ICmpOp::create(b, loc, LLVM::ICmpPredicate::eq, id, c);
      acc = acc ?
Value(arith::OrIOp::create(b, loc, acc, eq)) : eq;
    }
    b.create<cf::BranchOp>(loc, join, ValueRange{acc});
    b.setInsertionPointToEnd(els);
    Value no = arith::ConstantOp::create(b, loc, b.getBoolAttr(false));
    b.create<cf::BranchOp>(loc, join, ValueRange{no});
    b.setInsertionPointToEnd(join);
    return join->getArgument(0);
  }

  /// A function for Kotlin's == on references of a type whose classes override equals(kotlin.Any?): true when the two
  /// are the same object, false when the left is null, else the left's class id picks its equals, and a class with
  /// none falls back to __kir_eq (Strings by bytes, boxes by value).
  func::FuncOp makeEqualsDispatch(ArrayRef<std::pair<unsigned, func::FuncOp>> table, Location loc) {
    std::string name = "__kir_equals_" + std::to_string((*dispatchCounter)++);
    func::FuncOp d;
    {
      OpBuilder::InsertionGuard g(b);
      b.setInsertionPointToEnd(module.getBody());
      d = b.create<func::FuncOp>(loc, name, FunctionType::get(b.getContext(), {ptr(), ptr()}, {b.getI1Type()}));
    }
    Block *entry = d.addEntryBlock();
    Block *same = new Block(), *notsame = new Block(), *ret = new Block();
    d.getBody().push_back(same); d.getBody().push_back(notsame); d.getBody().push_back(ret);
    ret->addArgument(b.getI1Type(), loc);
    OpBuilder db = OpBuilder::atBlockEnd(entry);
    Value left = entry->getArgument(0), right = entry->getArgument(1);
    Value null = db.create<LLVM::ZeroOp>(loc, ptr());
    Value identical = db.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, left, right);
    db.create<cf::CondBranchOp>(loc, identical, same, ValueRange{}, notsame, ValueRange{});
    db.setInsertionPointToEnd(same);
    Value trueV = db.create<arith::ConstantOp>(loc, db.getBoolAttr(true));
    db.create<cf::BranchOp>(loc, ret, ValueRange{trueV});
    db.setInsertionPointToEnd(notsame);
    Value isnull = db.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, left, null);
    Block *dispatch = new Block(), *nullret = new Block();
    d.getBody().push_back(dispatch); d.getBody().push_back(nullret);
    db.create<cf::CondBranchOp>(loc, isnull, nullret, ValueRange{}, dispatch, ValueRange{});
    db.setInsertionPointToEnd(nullret);
    Value falseV = db.create<arith::ConstantOp>(loc, db.getBoolAttr(false));
    db.create<cf::BranchOp>(loc, ret, ValueRange{falseV});
    db.setInsertionPointToEnd(dispatch);
    Value id = db.create<LLVM::LoadOp>(loc, db.getI32Type(), left);
    for (auto &[cid, f] : table) {
      Value c = db.create<arith::ConstantOp>(loc, db.getI32IntegerAttr(int32_t(cid)));
      Value eq = db.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, id, c);
      Block *hit = new Block(), *next = new Block();
      d.getBody().push_back(hit); d.getBody().push_back(next);
      db.create<cf::CondBranchOp>(loc, eq, hit, ValueRange{}, next, ValueRange{});
      db.setInsertionPointToEnd(hit);
      auto c1 = db.create<func::CallOp>(loc, f, ValueRange{left, right});
      db.create<cf::BranchOp>(loc, ret, ValueRange{c1.getResult(0)});
      db.setInsertionPointToEnd(next);
    }
    auto fallback = db.create<func::CallOp>(loc, "__kir_eq", TypeRange{db.getI1Type()}, ValueRange{left, right});
    db.create<cf::BranchOp>(loc, ret, ValueRange{fallback.getResult(0)});
    db.setInsertionPointToEnd(ret);
    db.create<func::ReturnOp>(loc, ret->getArgument(0));
    return d;
  }

  /// Kotlin's == on two references: __kir_eq when no class the left could be has a lowered equals(kotlin.Any?),
  /// else the dispatch above.
  Value equalsCall(Value left, Value right, Value kirLeft, Location loc) {
    SmallVector<std::pair<unsigned, func::FuncOp>> table;
    StringRef ta = baseName(kotlinTypeName(kirLeft));
    if (classes && callees && !ta.empty()) {
      for (auto &e : *classes) {
        const ClassInfo &ci = e.second;
        if (!ci.concrete) continue;
        if (ta != "kotlin.Any" && ci.name != ta.str() && !llvm::is_contained(ci.ancestors, ta.str())) continue;
        if (func::FuncOp f = resolveMethod(ci.name, "equals(kotlin.Any?)")) table.push_back({ci.id, f});
      }
    }
    if (table.empty())
      return func::CallOp::create(b, loc, "__kir_eq", TypeRange{b.getI1Type()}, ValueRange{left, right}).getResult(0);
    llvm::sort(table, [](const auto &x, const auto &y) { return x.first < y.first; });
    return func::CallOp::create(b, loc, makeEqualsDispatch(table, loc), ValueRange{left, right}).getResult(0);
  }

  /// Whether a kir type names a class whose supertypes include kotlin.Enum.
  bool isEnumType(StringRef name) const {
    if (!classes) return false;
    auto it = classes->find(baseName(name));
    return it != classes->end() && it->second.enumClass;
  }

  /// Convert a value to another lowered type across a boxing boundary: a primitive to its box (a reference), or a
  /// box back to its primitive.  Returns null when there is no such conversion.
  Value coerce(Value x, Type to, Location loc) {
    Type from = x.getType();
    if (from == to) return x;
    if (to == ptr()) {
      if (from.isInteger(1)) return b.create<func::CallOp>(loc, "__kir_box_bool", TypeRange{ptr()}, ValueRange{x}).getResult(0);
      if (from.isInteger(32)) return b.create<func::CallOp>(loc, "__kir_box_int", TypeRange{ptr()}, ValueRange{x}).getResult(0);
      if (from.isInteger(64)) return b.create<func::CallOp>(loc, "__kir_box_long", TypeRange{ptr()}, ValueRange{x}).getResult(0);
    }
    if (from == ptr()) {
      if (to.isInteger(1)) return b.create<func::CallOp>(loc, "__kir_unbox_bool", TypeRange{to}, ValueRange{x}).getResult(0);
      if (to.isInteger(32)) return b.create<func::CallOp>(loc, "__kir_unbox_int", TypeRange{to}, ValueRange{x}).getResult(0);
      if (to.isInteger(64)) return b.create<func::CallOp>(loc, "__kir_unbox_long", TypeRange{to}, ValueRange{x}).getResult(0);
    }
    return Value();
  }

  /// Coerce call arguments to the callee's lowered input types; false when one has no coercion.
  bool coerceArgs(SmallVectorImpl<Value> &args, TypeRange to, Location loc, StringRef what) {
    if (to.size() != args.size()) return fail("a call of " + what + " with the wrong number of arguments");
    for (auto [i, t] : llvm::enumerate(to)) {
      Value y = coerce(args[i], t, loc);
      if (!y) return fail("a call of " + what + " on another type");
      args[i] = y;
    }
    return true;
  }

  /// A value as a string pointer: an integer or a Boolean by its digits, an enum by its name, a reference as it is
  /// (a String, or a box turned into its text at run time by __kir_to_str).
  Value asString(Value x, Value kirValue, Location loc) {
    Type t = x.getType();
    if (t.isInteger(1)) return b.create<func::CallOp>(loc, "__kir_bool_to_str", TypeRange{ptr()}, ValueRange{x}).getResult(0);
    if (t.isInteger(32)) return b.create<func::CallOp>(loc, "__kir_int_to_str", TypeRange{ptr()}, ValueRange{x}).getResult(0);
    if (t.isInteger(64)) return b.create<func::CallOp>(loc, "__kir_long_to_str", TypeRange{ptr()}, ValueRange{x}).getResult(0);
    if (t == ptr()) {
      StringRef name = baseName(kotlinTypeName(kirValue));
      if (isEnumType(name))
        return b.create<func::CallOp>(loc, "__kir_enum_name", TypeRange{ptr()}, ValueRange{x}).getResult(0);
      if (func::FuncOp tos = resolveMethod(name, "toString()"))
        return b.create<func::CallOp>(loc, tos, ValueRange{x}).getResult(0);
      if (func::FuncOp dispatch = toStringDispatch(name, loc))
        return b.create<func::CallOp>(loc, dispatch, ValueRange{x}).getResult(0);
      return b.create<func::CallOp>(loc, "__kir_to_str", TypeRange{ptr()}, ValueRange{x}).getResult(0);
    }
    return Value();
  }

  /// A function that calls the right class's toString() on a reference, or __kir_to_str for a class with none (a
  /// String, a box) or an enum with no override (its name at byte 8).  Null when no class the static type could be
  /// has a toString in the module.
  func::FuncOp toStringDispatch(StringRef staticType, Location loc) {
    if (!classes || !callees) return func::FuncOp();
    SmallVector<std::pair<unsigned, func::FuncOp>> table;
    bool allClasses = staticType.empty() || staticType == "kotlin.Any";
    for (auto &e : *classes) {
      const ClassInfo &ci = e.second;
      if (!ci.concrete) continue;
      if (!allClasses && ci.name != staticType.str() && !llvm::is_contained(ci.ancestors, staticType.str())) continue;
      if (func::FuncOp f = resolveMethod(ci.name, "toString()")) table.push_back({ci.id, f});
      else if (ci.enumClass) table.push_back({ci.id, func::FuncOp()});
    }
    if (table.empty()) return func::FuncOp();
    llvm::sort(table, [](const auto &x, const auto &y) { return x.first < y.first; });
    return makeToStringDispatch(table, loc);
  }

  func::FuncOp makeToStringDispatch(ArrayRef<std::pair<unsigned, func::FuncOp>> table, Location loc) {
    std::string name = "__kir_tostring_" + std::to_string((*dispatchCounter)++);
    func::FuncOp d;
    {
      OpBuilder::InsertionGuard g(b);
      b.setInsertionPointToEnd(module.getBody());
      d = b.create<func::FuncOp>(loc, name, FunctionType::get(b.getContext(), {ptr()}, {ptr()}));
    }
    Block *entry = d.addEntryBlock();
    Block *fallback = new Block(), *dispatch = new Block(), *ret = new Block();
    d.getBody().push_back(fallback);
    d.getBody().push_back(dispatch);
    d.getBody().push_back(ret);
    ret->addArgument(ptr(), loc);
    OpBuilder db = OpBuilder::atBlockEnd(entry);
    Value p = entry->getArgument(0);
    Value null = db.create<LLVM::ZeroOp>(loc, ptr());
    Value isnull = db.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, p, null);
    db.create<cf::CondBranchOp>(loc, isnull, fallback, ValueRange{}, dispatch, ValueRange{});
    // a null projects to the "null" text through __kir_to_str
    db.setInsertionPointToEnd(fallback);
    auto fb = db.create<func::CallOp>(loc, "__kir_to_str", TypeRange{ptr()}, ValueRange{p});
    db.create<cf::BranchOp>(loc, ret, ValueRange{fb.getResult(0)});
    // otherwise the class id picks the class's toString, an enum's name, or __kir_to_str
    db.setInsertionPointToEnd(dispatch);
    Value id = db.create<LLVM::LoadOp>(loc, db.getI32Type(), p);
    for (auto &[cid, f] : table) {
      Value c = db.create<arith::ConstantOp>(loc, db.getI32IntegerAttr(int32_t(cid)));
      Value eq = db.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, id, c);
      Block *hit = new Block(), *next = new Block();
      d.getBody().push_back(hit);
      d.getBody().push_back(next);
      db.create<cf::CondBranchOp>(loc, eq, hit, ValueRange{}, next, ValueRange{});
      db.setInsertionPointToEnd(hit);
      if (f) {
        auto c1 = db.create<func::CallOp>(loc, f, ValueRange{p});
        db.create<cf::BranchOp>(loc, ret, ValueRange{c1.getResult(0)});
      } else {
        auto c1 = db.create<func::CallOp>(loc, "__kir_enum_name", TypeRange{ptr()}, ValueRange{p});
        db.create<cf::BranchOp>(loc, ret, ValueRange{c1.getResult(0)});
      }
      db.setInsertionPointToEnd(next);
    }
    auto dflt = db.create<func::CallOp>(loc, "__kir_to_str", TypeRange{ptr()}, ValueRange{p});
    db.create<cf::BranchOp>(loc, ret, ValueRange{dflt.getResult(0)});
    db.setInsertionPointToEnd(ret);
    db.create<func::ReturnOp>(loc, ret->getArgument(0));
    return d;
  }

  /// Map a call's lowered result to its kir result, converting it back to the caller's type when it is boxed.
  bool mapResult(kir::CallOp call, Value result, Type rt, Location loc) {
    if (!rt) return true;
    Value res = coerce(result, rt, loc);
    if (!res) return fail("a call of " + call.getCallee() + " on another type");
    map.map(call.getResult(), res);
    return true;
  }

  /// The address of the module's @__kir_exception global.
  Value exceptionGlobal(Location loc) {
    if (!exceptionAddr) {
      // in the entry block, so every block of the function is dominated by it
      OpBuilder::InsertionGuard g(b);
      b.setInsertionPointToStart(&fn.getBody().front());
      exceptionAddr = b.create<LLVM::AddressOfOp>(loc, ptr(), FlatSymbolRefAttr::get(b.getContext(), "__kir_exception"));
    }
    return exceptionAddr;
  }

  /// After a call that may throw: if @__kir_exception is set, branch to the catch block of the try we are in, else
  /// leave the function (or, in @main, print it).
  void checkException(Location loc) {
    Value e = b.create<LLVM::LoadOp>(loc, ptr(), exceptionGlobal(loc));
    Value thrown = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::ne, e, nullPtr(loc));
    Block *target = exceptionTarget ? exceptionTarget : getExceptionExit(loc);
    Block *cont = new Block();
    fn.getBody().push_back(cont);
    b.create<cf::CondBranchOp>(loc, thrown, target, ValueRange{}, cont, ValueRange{});
    b.setInsertionPointToEnd(cont);
  }

  /// The block an exception leaves this function from: a coroutine resumes its completion, @main prints what was not
  /// caught, and any other function returns the zero of its result type.
  Block *getExceptionExit(Location loc) {
    if (exceptionExit) return exceptionExit;
    exceptionExit = new Block();
    fn.getBody().push_back(exceptionExit);
    OpBuilder::InsertionGuard guard(b);
    b.setInsertionPointToEnd(exceptionExit);
    if (coroutine) {
      // a startCoroutine block hands its failure to its completion (as Kotlin's coroutine machinery does): clear the
      // exception, call resumeWith, and return the suspended sentinel so the call site does not call it again
      if (!completionResumeWith.empty() && callees) {
        auto it = callees->find(completionResumeWith);
        if (it != callees->end()) {
          b.create<LLVM::StoreOp>(loc, nullPtr(loc), exceptionGlobal(loc));
          b.create<func::CallOp>(loc, it->second, ValueRange{completion, nullPtr(loc)});
          Value mem = b.create<LLVM::CoroFreeOp>(loc, ptr(), coroToken, coroHandle);
          b.create<func::CallOp>(loc, "free", TypeRange{}, ValueRange{mem});
          b.create<cf::BranchOp>(loc, getCoroReturn(loc), ValueRange{suspendedValue(loc)});
          return exceptionExit;
        }
      }
      coroutineReturn(loc, nullPtr(loc));
      return exceptionExit;
    }
    if (entry) {
      b.create<func::CallOp>(loc, "__kir_uncaught", TypeRange{}, ValueRange{});
      Value one = b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(1));
      b.create<func::CallOp>(loc, "exit", TypeRange{}, ValueRange{one});
    }
    if (fn.getFunctionType().getNumResults() == 1) {
      Type t = fn.getFunctionType().getResult(0);
      Value z = isa<LLVM::LLVMPointerType>(t) ? Value(nullPtr(loc)) : Value(b.create<arith::ConstantOp>(loc, b.getZeroAttr(t)));
      b.create<func::ReturnOp>(loc, z);
    } else b.create<func::ReturnOp>(loc);
    return exceptionExit;
  }

  /// kir.try: the body runs with the catches as its exception target; a catch whose type matches clears the exception,
  /// binds kir.catch_param and runs.  A finally region runs after the body or a catch, also when an exception is
  /// pending: the pending exception is stashed while it runs, and restored (or replaced by what finally threw) after.
  bool lowerTry(kir::TryOp tr) {
    Location loc = tr.getLoc();
    if (tr.getFinally().size() > 1) return fail("a try with more than one finally region");
    bool hasFinally = tr.getFinally().size() == 1;
    auto kt = dyn_cast<kir::TypeType>(tr.getResult().getType());
    bool noResult = !kt || kt.getName() == "kotlin.Unit" || kt.getName() == "kotlin.Nothing" || kt.getName() == "kotlin.Nothing?";
    Type rt = noResult ? Type() : ty(tr.getResult().getType());
    if (!noResult && !rt) return fail("a try of another type");
    Value resultSlot = rt ? slot(rt, loc) : Value();
    Block *catchStart = new Block(), *finallyStart = new Block(), *after = new Block();
    fn.getBody().push_back(catchStart);
    if (hasFinally) fn.getBody().push_back(finallyStart);
    fn.getBody().push_back(after);
    Block *savedTarget = exceptionTarget;
    Block *normal = hasFinally ? finallyStart : after;
    exceptionTarget = catchStart;
    Value yielded;
    if (!region(tr.getBody(), yielded)) return false;
    if (!ended()) {
      if (resultSlot && yielded) store(resultSlot, yielded, loc);
      b.create<cf::BranchOp>(loc, normal);
    }
    exceptionTarget = savedTarget;
    // at the catch blocks: load the exception once and test each catch type in order
    b.setInsertionPointToEnd(catchStart);
    Value excAddr = exceptionGlobal(loc);
    Value exc = b.create<LLVM::LoadOp>(loc, ptr(), excAddr);
    SmallVector<kir::CatchOp> catches;
    if (!tr.getCatches().empty())
      for (Operation &c : tr.getCatches().front())
        if (auto co = dyn_cast<kir::CatchOp>(c)) catches.push_back(co);
    for (kir::CatchOp co : catches) {
      Value typeName = stringConstant(loc, co.getType());
      Value matched = b.create<func::CallOp>(loc, "__kir_exception_matches", TypeRange{b.getI1Type()}, ValueRange{exc, typeName}).getResult(0);
      Block *handler = new Block(), *next = new Block();
      fn.getBody().push_back(handler);
      fn.getBody().push_back(next);
      b.create<cf::CondBranchOp>(loc, matched, handler, ValueRange{}, next, ValueRange{});
      b.setInsertionPointToEnd(handler);
      b.create<LLVM::StoreOp>(loc, nullPtr(loc), excAddr);
      Value savedExc = currentException;
      currentException = exc;
      exceptionTarget = savedTarget;
      Value caught;
      if (!region(co.getBody(), caught)) return false;
      currentException = savedExc;
      if (!ended()) {
        if (resultSlot && caught) store(resultSlot, caught, loc);
        b.create<cf::BranchOp>(loc, normal);
      }
      b.setInsertionPointToEnd(next);
    }
    // no catch matched: the exception stays pending; run finally, then propagate
    b.create<cf::BranchOp>(loc, hasFinally ? finallyStart : (savedTarget ? savedTarget : getExceptionExit(loc)));
    if (hasFinally) {
      b.setInsertionPointToEnd(finallyStart);
      Value pending = b.create<LLVM::LoadOp>(loc, ptr(), excAddr);
      b.create<LLVM::StoreOp>(loc, nullPtr(loc), excAddr);
      exceptionTarget = savedTarget;
      Value fy;
      if (!region(tr.getFinally().front(), fy)) return false;
      if (!ended()) {
        Value now = b.create<LLVM::LoadOp>(loc, ptr(), excAddr);
        Value threw = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::ne, now, nullPtr(loc));
        Value isPending = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::ne, pending, nullPtr(loc));
        Block *threwBlock = new Block(), *notThrew = new Block(), *pendingBlock = new Block(), *done = new Block();
        fn.getBody().push_back(threwBlock);
        fn.getBody().push_back(notThrew);
        fn.getBody().push_back(pendingBlock);
        fn.getBody().push_back(done);
        b.create<cf::CondBranchOp>(loc, threw, threwBlock, ValueRange{}, notThrew, ValueRange{});
        b.setInsertionPointToEnd(threwBlock);
        b.create<cf::BranchOp>(loc, savedTarget ? savedTarget : getExceptionExit(loc));
        b.setInsertionPointToEnd(notThrew);
        b.create<cf::CondBranchOp>(loc, isPending, pendingBlock, ValueRange{}, done, ValueRange{});
        b.setInsertionPointToEnd(pendingBlock);
        b.create<LLVM::StoreOp>(loc, pending, excAddr);
        b.create<cf::BranchOp>(loc, savedTarget ? savedTarget : getExceptionExit(loc));
        b.setInsertionPointToEnd(done);
        b.create<cf::BranchOp>(loc, after);
      }
      exceptionTarget = savedTarget;
    }
    b.setInsertionPointToEnd(after);
    if (after->hasNoPredecessors()) b.create<LLVM::UnreachableOp>(loc);
    if (resultSlot) map.map(tr.getResult(), load(resultSlot, rt, loc));
    return true;
  }

  /// The element type of a Kotlin array type name (IntArray, ByteArray, Array<T>, ...), or null.
  Type arrayElementType(StringRef name) {
    name = baseName(name);
    if (name == "kotlin.BooleanArray") return b.getI1Type();
    if (name == "kotlin.ByteArray") return b.getI8Type();
    if (name == "kotlin.CharArray" || name == "kotlin.ShortArray") return b.getI16Type();
    if (name == "kotlin.IntArray") return b.getI32Type();
    if (name == "kotlin.LongArray") return b.getI64Type();
    if (name == "kotlin.FloatArray") return b.getF32Type();
    if (name == "kotlin.DoubleArray") return b.getF64Type();
    if (name.starts_with("kotlin.Array")) return ptr();
    return Type();
  }

  /// The address of element `index` of an array: byte 8 + 8 * index.
  Value arrayElementAddress(Value array, Value index, Location loc) {
    Value idx64 = arith::ExtSIOp::create(b, loc, b.getI64Type(), index);
    Value c8 = arith::ConstantOp::create(b, loc, b.getI64IntegerAttr(8));
    Value off = arith::AddIOp::create(b, loc, arith::MulIOp::create(b, loc, idx64, c8), c8);
    return LLVM::GEPOp::create(b, loc, ptr(), b.getI8Type(), array, ArrayRef<LLVM::GEPArg>{off});
  }

  bool lower(Operation &op) {
    Location loc = op.getLoc();
    if (auto c = dyn_cast<kir::ConstOp>(op)) {
      if (unit(c.getType())) return true;
      Type t = ty(c.getType());
      if (!t) return fail("a constant of " + Twine(cast<kir::TypeType>(c.getType()).getName().getValue()));
      Attribute a = c.getValue();
      if (t == ptr()) {
        if (auto s = dyn_cast<StringAttr>(a)) { map.map(c.getResult(), stringConstant(loc, s.getValue())); return true; }
        if (isa<UnitAttr>(a)) { map.map(c.getResult(), Value(b.create<LLVM::ZeroOp>(loc, t))); return true; }
        return fail("a constant that is not a string or null");
      }
      if (auto f = dyn_cast<FloatAttr>(a); f && t.isF64()) { map.map(c.getResult(), Value(b.create<arith::ConstantOp>(loc, b.getF64FloatAttr(f.getValueAsDouble())))); return true; }
      if (auto x = dyn_cast<IntegerAttr>(a); x && isa<IntegerType>(t) && !t.isInteger(1)) {
        map.map(c.getResult(), Value(b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, x.getValue().sextOrTrunc(t.getIntOrFloatBitWidth()))))); return true;
      }
      if (auto f = dyn_cast<FloatAttr>(a); f && t.isF32()) { map.map(c.getResult(), Value(b.create<arith::ConstantOp>(loc, b.getF32FloatAttr(f.getValueAsDouble())))); return true; }
      if (auto x = dyn_cast<BoolAttr>(a); x && t.isInteger(1)) { map.map(c.getResult(), Value(b.create<arith::ConstantOp>(loc, b.getBoolAttr(x.getValue())))); return true; }
      return fail("a constant that is not a number or a Boolean");
    }
    if (auto c = dyn_cast<kir::CellOp>(op)) {
      Type t = ty(c.getType());
      if (!t || !v(c.getInit())) return fail("a cell of another type");
      Value m = slot(t, loc);
      store(m, v(c.getInit()), loc);
      map.map(c.getResult(), m); return true;
    }
    if (auto g = dyn_cast<kir::CellGetOp>(op)) {
      if (!v(g.getCell())) return fail("a cell outside the core");
      Type t = ty(g.getType());
      if (!t) return fail("a cell of another type");
      map.map(g.getResult(), load(v(g.getCell()), t, loc)); return true;
    }
    if (auto s = dyn_cast<kir::CellSetOp>(op)) {
      if (!v(s.getCell()) || !v(s.getValue())) return fail("a cell outside the core");
      store(v(s.getCell()), v(s.getValue()), loc); return true;
    }
    if (auto call = dyn_cast<kir::CallOp>(op)) return lowerCall(call);
    if (auto r = dyn_cast<kir::ReturnOp>(op)) {
      if (r.getTarget() || r.getValues().size() != 1) return fail("a return of no core value");
      if (lambdaExit) { b.create<cf::BranchOp>(loc, lambdaExit); return true; }
      if (coroutine) {
        Value x = unit(r.getValues()[0].getType()) ? Value() : v(r.getValues()[0]);
        if (!unit(r.getValues()[0].getType()) && !x) return fail("a return of no core value");
        return coroutineReturn(loc, x);
      }
      if (unit(r.getValues()[0].getType())) { b.create<func::ReturnOp>(loc); return true; }
      if (!v(r.getValues()[0])) return fail("a return of no core value");
      b.create<func::ReturnOp>(loc, v(r.getValues()[0])); return true;
    }
    if (auto g = dyn_cast<kir::GetStaticOp>(op)) {
      const StaticInfo *info = nullptr;
      if (!staticOf(loc, g.getField(), info)) return false;
      Value addr = b.create<LLVM::AddressOfOp>(loc, ptr(), FlatSymbolRefAttr::get(b.getContext(), staticSymbol(g.getField())));
      map.map(g.getResult(), b.create<LLVM::LoadOp>(loc, info->type, addr));
      return true;
    }
    if (auto s = dyn_cast<kir::SetStaticOp>(op)) {
      const StaticInfo *info = nullptr;
      if (!staticOf(loc, s.getField(), info)) return false;
      Value x = v(s.getValue());
      if (!x) return fail("a static write of a value outside the core");
      Value addr = b.create<LLVM::AddressOfOp>(loc, ptr(), FlatSymbolRefAttr::get(b.getContext(), staticSymbol(s.getField())));
      b.create<LLVM::StoreOp>(loc, x, addr);
      return true;
    }
    // an array of the elements: [class id 0x40000030][length][elements from byte 8, 8 bytes each]
    if (auto va = dyn_cast<kir::VarargOp>(op)) {
      SmallVector<Value> els;
      for (Value x : va.getElements()) { if (!v(x)) return fail("a vararg of a value outside the core"); els.push_back(v(x)); }
      if (usedMalloc) *usedMalloc = true;
      Value bytes = b.create<arith::ConstantOp>(loc, b.getI64IntegerAttr(8 + 8 * els.size()));
      Value buf = b.create<func::CallOp>(loc, "malloc", TypeRange{ptr()}, ValueRange{bytes}).getResult(0);
      Value id = b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(0x40000030));
      b.create<LLVM::StoreOp>(loc, id, buf);
      Value len = b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(int32_t(els.size())));
      Value lp = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), buf, ArrayRef<LLVM::GEPArg>{4});
      b.create<LLVM::StoreOp>(loc, len, lp);
      for (auto [i, x] : llvm::enumerate(els)) {
        Value at = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), buf, ArrayRef<LLVM::GEPArg>{8 + 8 * int(i)});
        b.create<LLVM::StoreOp>(loc, x, at);
      }
      map.map(va.getResult(), buf);
      return true;
    }
    if (auto sc = dyn_cast<kir::StringConcatOp>(op)) {
      if (sc.getParts().empty()) return fail("a string_concat of no parts");
      Value first = v(sc.getParts()[0]);
      if (!first) return fail("a string_concat of a value outside the core");
      Value acc = asString(first, sc.getParts()[0], loc);
      if (!acc) return fail("a string_concat of a type not made text yet");
      for (Value part : llvm::drop_begin(sc.getParts())) {
        Value y = v(part);
        if (!y) return fail("a string_concat of a value outside the core");
        Value text = asString(y, part, loc);
        if (!text) return fail("a string_concat of a type not made text yet");
        acc = b.create<func::CallOp>(loc, "__kir_str_concat", TypeRange{ptr()}, ValueRange{acc, text}).getResult(0);
      }
      map.map(sc.getResult(), acc);
      return true;
    }
    if (auto t = dyn_cast<kir::TypeOp>(op)) {
      Value x = v(t.getOperand());
      if (!x) return fail("a type_op on a value outside the core");
      StringRef kind = t.getKind();
      if (kind == "IMPLICIT_CAST" || kind == "IMPLICIT_NOTNULL" || kind == "CAST") { map.map(t.getResult(), x); return true; }
      if (kind == "IMPLICIT_COERCION_TO_UNIT") return true; // the value is discarded; Unit has no lowered value
      if (kind == "INSTANCEOF" || kind == "NOT_INSTANCEOF") {
        Value is = instanceof(x, t.getOperandType(), loc);
        if (!is) return fail("an instanceof of a type the image does not name: " + t.getOperandType());
        if (kind == "NOT_INSTANCEOF") {
          Value yes = arith::ConstantOp::create(b, loc, b.getBoolAttr(true));
          is = arith::XOrIOp::create(b, loc, is, yes);
        }
        map.map(t.getResult(), is);
        return true;
      }
      return fail("a type_op " + kind);
    }
    if (auto g = dyn_cast<kir::GetFieldOp>(op)) {
      Value recv = v(g.getReceiver());
      if (!recv) return fail("a field read on a value outside the core");
      std::optional<int> off = fieldOffset(g.getField());
      if (!off) return fail("a field of a class not in the module: " + g.getField());
      Type t = ty(g.getResult().getType());
      if (!t) return fail("a field of another type");
      Value p = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), recv, ArrayRef<LLVM::GEPArg>{*off});
      map.map(g.getResult(), b.create<LLVM::LoadOp>(loc, t, p)); return true;
    }
    if (auto s = dyn_cast<kir::SetFieldOp>(op)) {
      Value recv = v(s.getReceiver()), x = v(s.getValue());
      if (!recv || !x) return fail("a field write on a value outside the core");
      std::optional<int> off = fieldOffset(s.getField());
      if (!off) return fail("a field of a class not in the module: " + s.getField());
      Value p = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), recv, ArrayRef<LLVM::GEPArg>{*off});
      b.create<LLVM::StoreOp>(loc, x, p); return true;
    }
    if (auto o = dyn_cast<kir::ObjectOp>(op)) {
      StringRef name = o.getName();
      // the empty context is the null pointer
      if (name == "kotlin.coroutines.EmptyCoroutineContext") { map.map(o.getResult(), Value(b.create<LLVM::ZeroOp>(loc, ptr()))); return true; }
      if (!classes || !classes->count(name)) return fail("an object of a class not in the module: " + name);
      if (clinitGuards) if (auto g = clinitGuards->find(name); g != clinitGuards->end()) {
        std::string full = (name + ".<clinit>()").str();
        if (!callees || !callees->contains(full)) return fail("an object whose class initializer stays kir: " + name);
        b.create<func::CallOp>(loc, g->second, TypeRange{}, ValueRange{});
      }
      objectsWanted->insert(name);
      Value r = b.create<func::CallOp>(loc, "__kir_object_" + ident(name), TypeRange{ptr()}, ValueRange{}).getResult(0);
      map.map(o.getResult(), r); return true;
    }
    if (auto lam = dyn_cast<kir::LambdaOp>(op)) {
      if (isInlineBlock(lam)) return true; // lowered where it is called: a startCoroutine or suspendCoroutine block
      return liftLambda(lam, loc);
    }
    if (auto th = dyn_cast<kir::ThrowOp>(op)) {
      Value x = v(th.getValue());
      if (!x) return fail("a throw of a value outside the core");
      b.create<LLVM::StoreOp>(loc, x, exceptionGlobal(loc));
      Block *target = exceptionTarget ? exceptionTarget : getExceptionExit(loc);
      b.create<cf::BranchOp>(loc, target);
      return true;
    }
    if (auto cp = dyn_cast<kir::CatchParamOp>(op)) {
      if (!currentException) return fail("kir.catch_param outside a catch");
      map.map(cp.getResult(), currentException);
      return true;
    }
    if (isa<kir::UnreachableOp>(op)) { b.create<LLVM::UnreachableOp>(loc); return true; }
    if (auto tr = dyn_cast<kir::TryOp>(op)) return lowerTry(tr);
    if (auto w = dyn_cast<kir::WhenOp>(op)) return lowerWhen(w);
    if (auto w = dyn_cast<kir::WhileOp>(op)) return lowerWhile(w);
    return fail("an op " + op.getName().getStringRef());
  }

  /// A call: the comparisons and operators of primitives, Kotlin's coroutine context (the CCEK lookup), printing, the
  /// constructors and functions of the module, and the primitive arithmetic, as the JVM computes it.  Integer
  /// arithmetic wraps, a shift count is taken modulo the width (ishl masks it), and what the JVM traps or saturates
  /// (integer division, a float to an integer) is refused.
  /// A call of a coroutine (a top-level function or a member, the receiver first in `a`): the arguments, then this
  /// coroutine's continuation and context; suspends here when it does, and gives the result slot after it resumes.
  bool lowerCoroutineCall(kir::CallOp call, func::FuncOp callee, ArrayRef<Value> a, Location loc, Type rt) {
    StringRef n = call.getCallee();
    if (!coroutine || !coroHandle) return fail("a suspend call outside a coroutine: " + n);
    bool unitResult = unit(call.getResult().getType());
    FunctionType ct = callee.getFunctionType();
    if (ct.getNumInputs() != a.size() + 2) return fail("a call of " + n + " with its defaults");
    Value slot = entrySlot(ptr(), loc);
    Value cont = b.create<func::CallOp>(loc, "__kir_cont_new", TypeRange{ptr()}, ValueRange{coroHandle, slot}).getResult(0);
    SmallVector<Value> args(a.begin(), a.end());
    if (!coerceArgs(args, ct.getInputs().drop_back(2), loc, n)) return false;
    args.push_back(cont);
    args.push_back(coroutineContext);
    Value r = b.create<func::CallOp>(loc, callee, args).getResult(0);
    checkException(loc);
    Value sentinel = suspendedValue(loc);
    Value isSuspended = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, r, sentinel);
    Block *goSuspend = new Block(), *sync = new Block(), *after = new Block();
    fn.getBody().push_back(goSuspend); fn.getBody().push_back(sync); fn.getBody().push_back(after);
    b.create<cf::CondBranchOp>(loc, isSuspended, goSuspend, ValueRange{}, sync, ValueRange{});
    b.setInsertionPointToEnd(sync);
    b.create<LLVM::StoreOp>(loc, r, slot);
    b.create<cf::BranchOp>(loc, after);
    b.setInsertionPointToEnd(goSuspend);
    suspendHere(loc, after, cont);
    b.setInsertionPointToEnd(after);
    Value value = b.create<LLVM::LoadOp>(loc, ptr(), slot);
    if (!unitResult && !mapResult(call, value, rt, loc)) return false;
    return true;
  }

  bool lowerCall(kir::CallOp call) {
    Location loc = call.getLoc();
    StringRef n = call.getCallee();
    auto head = n.substr(0, n.find('('));
    // kotlin.coroutines.startCoroutine(block, completion): the block is a lambda.  One that may suspend is lifted to a
    // coroutine of its own; one that does not suspends nowhere, so its body is lowered in place.
    if (head == "kotlin.coroutines.startCoroutine" && call.getArgs().size() == 2) {
      Operation *def = call.getArgs()[0].getDefiningOp();
      auto lam = def ? dyn_cast<kir::LambdaOp>(def) : kir::LambdaOp();
      if (!lam) return fail("a startCoroutine of a block that is not a lambda");
      if (lam.getBody().front().getNumArguments() != 0) return fail("a startCoroutine block with parameters");
      if (maySuspendIn(lam, coroutines, /*lambdas=*/true)) return liftSuspendBlock(loc, call, lam);
      Value completionObj = v(call.getArgs()[1]);
      if (!completionObj) return fail("a startCoroutine with an unlowered completion");
      std::string resumeWith = resumeWithOf(call.getArgs()[1]);
      if (resumeWith.empty()) return fail("no resumeWith for the startCoroutine completion");
      Block *after = new Block();
      Block *saved = lambdaExit;
      lambdaExit = after;
      Value yielded;
      bool ok = region(lam.getBody(), yielded);
      lambdaExit = saved;
      if (!ok) return false;
      if (!ended()) b.create<cf::BranchOp>(loc, after);
      fn.getBody().push_back(after);
      b.setInsertionPointToEnd(after);
      b.create<func::CallOp>(loc, callees->find(resumeWith)->second, ValueRange{completionObj, nullPtr(loc)});
      return true;
    }
    // kotlin.coroutines.suspendCoroutine(block): the continuation of this suspension point, to the block
    if (n.starts_with("kotlin.coroutines.suspendCoroutine(") && call.getArgs().size() == 1)
      return lowerSuspendCoroutine(call);
    SmallVector<Value> a;
    for (Value x : call.getArgs()) { if (!v(x)) return fail("a call of " + call.getCallee() + " on a value outside the core"); a.push_back(v(x)); }
    Type rt = ty(call.getResult().getType());
    Value r;
    // the comparisons kotlin.internal.ir names, on two values of one type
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
      } else if (isa<LLVM::LLVMPointerType>(t)) {
        // Kotlin's == on references: identity, Strings by bytes, boxes by value, and equals(kotlin.Any?) where a class
        // of the module lowers it; === is identity only
        if (op == "EQEQEQ")
          r = b.create<func::CallOp>(loc, "__kir_eq", TypeRange{b.getI1Type()}, ValueRange{a[0], a[1]}).getResult(0);
        else if (op == "EQEQ")
          r = equalsCall(a[0], a[1], call.getArgs()[0], loc);
      }
      if (!r) return fail("a call of " + n);
      map.map(call.getResult(), r); return true;
    }
    // the context of this coroutine
    if (n == "kotlinx.coroutines.currentCoroutineContext()" && a.empty()) {
      if (!coroutine || !coroutineContext) return fail("currentCoroutineContext outside a coroutine");
      map.map(call.getResult(), coroutineContext);
      return true;
    }
    // Kotlin's coroutine context: the Element found by its Key, and the context made of elements.  The runtime is
    // lowered/kir/CcekRuntime.mlir; its functions are called by name.
    if (head == "kotlin.coroutines.AbstractCoroutineContextElement.<init>" && a.size() == 2 && a[0].getType() == ptr()) {
      Value kp = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), a[0], ArrayRef<LLVM::GEPArg>{8});
      b.create<LLVM::StoreOp>(loc, a[1], kp);
      return true;
    }
    if (a.size() == 2 && n.starts_with("kotlin.coroutines.") && head.ends_with(".get") && n.contains("CoroutineContext.Key<")) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_ctx_get", TypeRange{ptr()}, ValueRange{a[0], a[1]}).getResult(0));
      return true;
    }
    if (a.size() == 2 && n.starts_with("kotlin.coroutines.") && head.ends_with(".plus") && n.contains("(kotlin.coroutines.CoroutineContext)")) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_ctx_plus", TypeRange{ptr()}, ValueRange{a[0], a[1]}).getResult(0));
      return true;
    }
    if (a.size() == 2 && n.starts_with("kotlin.coroutines.") && head.ends_with(".minusKey")) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_ctx_minus", TypeRange{ptr()}, ValueRange{a[0], a[1]}).getResult(0));
      return true;
    }
    if (a.size() == 2 && n.starts_with("kotlin.coroutines.resume(")) {
      Value x = coerce(a[1], ptr(), loc);
      if (!x) return fail("a resume of a type not lowered: " + n);
      b.create<func::CallOp>(loc, "__kir_cont_resume", TypeRange{}, ValueRange{a[0], x});
      return true;
    }
    // `x!!`: the null check, and the value
    if (head == "kotlin.internal.ir.CHECK_NOT_NULL" && a.size() == 1 && a[0].getType() == ptr()) {
      Value null = nullPtr(loc);
      Value notNull = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::ne, a[0], null);
      b.create<cf::AssertOp>(loc, notNull, "java.lang.NullPointerException");
      map.map(call.getResult(), a[0]);
      return true;
    }
    // printing: the runtime's, by the argument's type
    if (a.size() == 1 && n.starts_with("kotlin.io.println(")) {
      if (a[0].getType() == ptr()) {
        Value text = asString(a[0], call.getArgs()[0], loc);
        if (!text) return fail("a call of " + n);
        b.create<func::CallOp>(loc, "__kir_print_any", TypeRange{}, ValueRange{text});
      }
      else if (a[0].getType().isInteger(1)) {
        Value text = b.create<func::CallOp>(loc, "__kir_bool_to_str", TypeRange{ptr()}, ValueRange{a[0]}).getResult(0);
        b.create<func::CallOp>(loc, "__kir_print_any", TypeRange{}, ValueRange{text});
      }
      else if (a[0].getType().isInteger(32)) b.create<func::CallOp>(loc, "__kir_print_int", TypeRange{}, ValueRange{a[0]});
      else if (a[0].getType().isInteger(64)) b.create<func::CallOp>(loc, "__kir_print_long", TypeRange{}, ValueRange{a[0]});
      else return fail("a call of " + n);
      return true;
    }
    // String operations: + as concatenation, length, isNotBlank
    if (head == "kotlin.String.plus" && a.size() == 2 && a[0].getType() == ptr()) {
      Value text = asString(a[1], call.getArgs()[1], loc);
      if (!text) return fail("a String plus a type not made text yet: " + n);
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_concat", TypeRange{ptr()}, ValueRange{a[0], text}).getResult(0));
      return true;
    }
    if (head == "kotlin.String.<get-length>" && a.size() == 1 && a[0].getType() == ptr()) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_len", TypeRange{b.getI32Type()}, ValueRange{a[0]}).getResult(0));
      return true;
    }
    if (head == "kotlin.text.isNotBlank" && a.size() == 1 && a[0].getType() == ptr()) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_not_blank", TypeRange{b.getI1Type()}, ValueRange{a[0]}).getResult(0));
      return true;
    }
    // String operations: hashCode, isEmpty/isNotEmpty, startsWith, endsWith, contains, indexOf, substring, get, trim
    if (head == "kotlin.String.hashCode" && a.size() == 1 && a[0].getType() == ptr()) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_hash", TypeRange{b.getI32Type()}, ValueRange{a[0]}).getResult(0));
      return true;
    }
    if (head == "kotlin.Int.hashCode" && a.size() == 1 && a[0].getType().isInteger(32)) { map.map(call.getResult(), a[0]); return true; }
    if (head == "kotlin.Long.hashCode" && a.size() == 1 && a[0].getType().isInteger(64)) {
      Value hi = b.create<arith::ShRUIOp>(loc, a[0], b.create<arith::ConstantOp>(loc, b.getI64IntegerAttr(32)));
      Value x = b.create<arith::XOrIOp>(loc, a[0], hi);
      map.map(call.getResult(), Value(b.create<arith::TruncIOp>(loc, b.getI32Type(), x)));
      return true;
    }
    if (head == "kotlin.Enum.hashCode" && a.size() == 1 && a[0].getType() == ptr()) {
      Value p = b.create<LLVM::PtrToIntOp>(loc, b.getI64Type(), a[0]);
      map.map(call.getResult(), Value(b.create<arith::TruncIOp>(loc, b.getI32Type(), p)));
      return true;
    }
    if (head == "kotlin.text.isEmpty" && a.size() == 1 && a[0].getType() == ptr()) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_is_empty", TypeRange{b.getI1Type()}, ValueRange{a[0]}).getResult(0));
      return true;
    }
    if (head == "kotlin.text.isNotEmpty" && a.size() == 1 && a[0].getType() == ptr()) {
      Value e = b.create<func::CallOp>(loc, "__kir_str_is_empty", TypeRange{b.getI1Type()}, ValueRange{a[0]}).getResult(0);
      map.map(call.getResult(), Value(b.create<arith::XOrIOp>(loc, e, b.create<arith::ConstantOp>(loc, b.getBoolAttr(true)))));
      return true;
    }
    auto isFalseConst = [](Value x) {
      auto c = x.getDefiningOp<arith::ConstantOp>();
      return c && isa<BoolAttr>(c.getValue()) && !cast<BoolAttr>(c.getValue()).getValue();
    };
    if ((head == "kotlin.text.startsWith" || head == "kotlin.text.startsWith$default") && a.size() >= 2 && a[0].getType() == ptr() && a[1].getType() == ptr()) {
      if (a.size() > 2 && !isFalseConst(a[2])) return fail("startsWith with ignoreCase not lowered: " + n);
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_starts_with", TypeRange{b.getI1Type()}, ValueRange{a[0], a[1]}).getResult(0));
      return true;
    }
    if ((head == "kotlin.text.endsWith" || head == "kotlin.text.endsWith$default") && a.size() >= 2 && a[0].getType() == ptr() && a[1].getType() == ptr()) {
      if (a.size() > 2 && !isFalseConst(a[2])) return fail("endsWith with ignoreCase not lowered: " + n);
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_ends_with", TypeRange{b.getI1Type()}, ValueRange{a[0], a[1]}).getResult(0));
      return true;
    }
    if ((head == "kotlin.text.contains" || head == "kotlin.text.contains$default") && a.size() >= 2 && a[0].getType() == ptr() && a[1].getType() == ptr()) {
      if (a.size() > 2 && !isFalseConst(a[2])) return fail("contains with ignoreCase not lowered: " + n);
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_contains", TypeRange{b.getI1Type()}, ValueRange{a[0], a[1]}).getResult(0));
      return true;
    }
    if ((head == "kotlin.text.indexOf" || head == "kotlin.text.indexOf$default") && a.size() >= 2 && a[0].getType() == ptr() && a[1].getType() == ptr()) {
      Value start;
      if (head == "kotlin.text.indexOf$default") {
        if (a.size() < 6 || !a[2].getType().isInteger(32) || !isFalseConst(a[3])) return fail("indexOf of another shape: " + n);
        start = a[2];
      } else if (a.size() == 2) start = b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(0));
      else if (a.size() == 3 && a[2].getType().isInteger(32)) start = a[2];
      else return fail("indexOf of another shape: " + n);
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_index_of", TypeRange{b.getI32Type()}, ValueRange{a[0], a[1], start}).getResult(0));
      return true;
    }
    if (head == "kotlin.text.substring" && a.size() >= 2 && a.size() <= 3 && a[0].getType() == ptr() && a[1].getType().isInteger(32)) {
      Value to = a.size() == 3 ? a[2] : b.create<func::CallOp>(loc, "__kir_str_len", TypeRange{b.getI32Type()}, ValueRange{a[0]}).getResult(0);
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_substring", TypeRange{ptr()}, ValueRange{a[0], a[1], to}).getResult(0));
      return true;
    }
    if (head == "kotlin.String.get" && a.size() == 2 && a[0].getType() == ptr() && a[1].getType().isInteger(32)) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_char_at", TypeRange{b.getI16Type()}, ValueRange{a[0], a[1]}).getResult(0));
      return true;
    }
    if (head == "kotlin.text.trim" && a.size() == 1 && a[0].getType() == ptr()) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_str_trim", TypeRange{ptr()}, ValueRange{a[0]}).getResult(0));
      return true;
    }
    // Kotlin's inline scopes and guards: let, also, apply, run, with, takeIf, takeUnless, requireNotNull,
    // checkNotNull, error.  Each lambda argument is lowered to a closure before the call; the call here is direct.
    if ((head == "kotlin.let" || head == "kotlin.also" || head == "kotlin.apply" || head == "kotlin.run" || head == "kotlin.with" ||
         head == "kotlin.takeIf" || head == "kotlin.takeUnless") && (a.size() == 1 || a.size() == 2) && a.back().getType() == ptr()) {
      func::FuncOp target = lambdaOf(call.getArgs().back());
      if (!target) return fail("no lambda for " + n);
      bool noArg = a.size() == 1;
      Value result;
      if (noArg) result = b.create<func::CallOp>(loc, target, ValueRange{a[0]}).getResult(0);
      else result = b.create<func::CallOp>(loc, target, ValueRange{a[1], a[0]}).getResult(0);
      checkException(loc);
      if (head == "kotlin.also" || head == "kotlin.apply" || head == "kotlin.with") {
        Value mapped = coerce(a[0], rt, loc);
        if (!mapped) return fail("a call of " + n + " on another type");
        map.map(call.getResult(), mapped);
      } else if (head == "kotlin.takeIf" || head == "kotlin.takeUnless") {
        if (rt != ptr()) return fail("takeIf of a non-reference result: " + n);
        Value pred = result;
        if (head == "kotlin.takeUnless")
          pred = b.create<arith::XOrIOp>(loc, pred, b.create<arith::ConstantOp>(loc, b.getBoolAttr(true)));
        Value boxed = coerce(a[0], ptr(), loc);
        if (!boxed) return fail("a call of " + n + " on another type");
        Block *yes = new Block(), *no = new Block(), *join = new Block();
        fn.getBody().push_back(yes); fn.getBody().push_back(no); fn.getBody().push_back(join);
        join->addArgument(ptr(), loc);
        b.create<cf::CondBranchOp>(loc, pred, yes, ValueRange{}, no, ValueRange{});
        b.setInsertionPointToEnd(yes);
        b.create<cf::BranchOp>(loc, join, ValueRange{boxed});
        b.setInsertionPointToEnd(no);
        b.create<cf::BranchOp>(loc, join, ValueRange{nullPtr(loc)});
        b.setInsertionPointToEnd(join);
        map.map(call.getResult(), join->getArgument(0));
      } else {
        if (!mapResult(call, result, rt, loc)) return false;
      }
      return true;
    }
    if ((head == "kotlin.requireNotNull" || head == "kotlin.checkNotNull") && (a.size() == 1 || a.size() == 2) && a[0].getType() == ptr()) {
      bool isRequire = head == "kotlin.requireNotNull";
      StringRef className = isRequire ? "java.lang.IllegalArgumentException" : "java.lang.IllegalStateException";
      Value notNull = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::ne, a[0], nullPtr(loc));
      Block *ok = new Block(), *isNull = new Block();
      fn.getBody().push_back(ok); fn.getBody().push_back(isNull);
      b.create<cf::CondBranchOp>(loc, notNull, ok, ValueRange{}, isNull, ValueRange{});
      b.setInsertionPointToEnd(isNull);
      Value message;
      if (a.size() == 2) {
        func::FuncOp target = lambdaOf(call.getArgs()[1]);
        if (!target) return fail("no lambda for " + n);
        Value raw = b.create<func::CallOp>(loc, target, ValueRange{a[1]}).getResult(0);
        message = b.create<func::CallOp>(loc, "__kir_to_str", TypeRange{ptr()}, ValueRange{raw}).getResult(0);
      } else message = stringConstant(loc, "Required value was null.");
      Value nameStr = stringConstant(loc, className);
      Value obj = b.create<func::CallOp>(loc, "__kir_make_exception", TypeRange{ptr()}, ValueRange{nameStr, message}).getResult(0);
      b.create<LLVM::StoreOp>(loc, obj, exceptionGlobal(loc));
      b.create<cf::BranchOp>(loc, exceptionTarget ? exceptionTarget : getExceptionExit(loc));
      b.setInsertionPointToEnd(ok);
      if (!mapResult(call, a[0], rt, loc)) return false;
      return true;
    }
    if (head == "kotlin.error" && a.size() == 1 && a[0].getType() == ptr()) {
      Value nameStr = stringConstant(loc, "java.lang.IllegalStateException");
      Value obj = b.create<func::CallOp>(loc, "__kir_make_exception", TypeRange{ptr()}, ValueRange{nameStr, a[0]}).getResult(0);
      b.create<LLVM::StoreOp>(loc, obj, exceptionGlobal(loc));
      b.create<cf::BranchOp>(loc, exceptionTarget ? exceptionTarget : getExceptionExit(loc));
      return true;
    }
    // StringBuilder: [i32 class id 0x40000040][i32 length at 4][i32 capacity at 8][4 bytes][ptr data at 16]
    if (head == "java.lang.StringBuilder.<init>") {
      if (a.empty() || (a.size() == 1 && a[0].getType().isInteger(32))) {
        map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_sb_new", TypeRange{ptr()}, ValueRange{}).getResult(0));
        return true;
      }
      if (a.size() == 1 && a[0].getType() == ptr()) {
        Value sb = b.create<func::CallOp>(loc, "__kir_sb_new", TypeRange{ptr()}, ValueRange{}).getResult(0);
        Value text = asString(a[0], call.getArgs()[0], loc);
        if (!text) return fail("StringBuilder of a type not made text yet: " + n);
        map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_sb_append_str", TypeRange{ptr()}, ValueRange{sb, text}).getResult(0));
        return true;
      }
      return fail("StringBuilder of another shape: " + n);
    }
    if (head == "java.lang.StringBuilder.append" && a.size() == 2 && a[0].getType() == ptr()) {
      Type t = a[1].getType();
      Value res;
      if (t == ptr()) {
        Value text = asString(a[1], call.getArgs()[1], loc);
        if (!text) return fail("StringBuilder.append of a type not made text yet: " + n);
        res = b.create<func::CallOp>(loc, "__kir_sb_append_str", TypeRange{ptr()}, ValueRange{a[0], text}).getResult(0);
      } else if (t.isInteger(32)) res = b.create<func::CallOp>(loc, "__kir_sb_append_int", TypeRange{ptr()}, ValueRange{a[0], a[1]}).getResult(0);
      else if (t.isInteger(64)) res = b.create<func::CallOp>(loc, "__kir_sb_append_long", TypeRange{ptr()}, ValueRange{a[0], a[1]}).getResult(0);
      else if (t.isInteger(1)) res = b.create<func::CallOp>(loc, "__kir_sb_append_bool", TypeRange{ptr()}, ValueRange{a[0], a[1]}).getResult(0);
      else if (t.isInteger(16)) res = b.create<func::CallOp>(loc, "__kir_sb_append_char", TypeRange{ptr()}, ValueRange{a[0], a[1]}).getResult(0);
      else return fail("StringBuilder.append of another type: " + n);
      map.map(call.getResult(), res);
      return true;
    }
    if (head == "java.lang.StringBuilder.toString" && a.size() == 1 && a[0].getType() == ptr()) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_sb_to_string", TypeRange{ptr()}, ValueRange{a[0]}).getResult(0));
      return true;
    }
    if (head == "java.lang.StringBuilder.<get-length>" && a.size() == 1 && a[0].getType() == ptr()) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_sb_length", TypeRange{b.getI32Type()}, ValueRange{a[0]}).getResult(0));
      return true;
    }
    // Arrays: [i32 class id 0x40000030][i32 length at 4][elements from byte 8, 8 bytes each]
    if (head.starts_with("kotlin.") && head.ends_with("Array.<init>") && a.size() == 1 && a[0].getType().isInteger(32)) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_new_array", TypeRange{ptr()}, ValueRange{a[0]}).getResult(0));
      return true;
    }
    if ((head == "kotlin.intArrayOf" || head == "kotlin.longArrayOf" || head == "kotlin.byteArrayOf" || head == "kotlin.shortArrayOf" ||
         head == "kotlin.charArrayOf" || head == "kotlin.booleanArrayOf" || head == "kotlin.floatArrayOf" || head == "kotlin.doubleArrayOf" ||
         head == "kotlin.arrayOf") && a.size() == 1) {
      map.map(call.getResult(), a[0]);
      return true;
    }
    if (head.starts_with("kotlin.") && head.ends_with("Array.<get-size>") && a.size() == 1 && a[0].getType() == ptr()) {
      Value lp = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), a[0], ArrayRef<LLVM::GEPArg>{4});
      map.map(call.getResult(), Value(b.create<LLVM::LoadOp>(loc, b.getI32Type(), lp)));
      return true;
    }
    if (head.starts_with("kotlin.") && head.ends_with("Array.get") && a.size() == 2 && a[0].getType() == ptr() && a[1].getType().isInteger(32)) {
      Type elem = arrayElementType(kotlinTypeName(call.getArgs()[0]));
      if (!elem) return fail("an array of another element type: " + n);
      Value at = arrayElementAddress(a[0], a[1], loc);
      map.map(call.getResult(), Value(b.create<LLVM::LoadOp>(loc, elem, at)));
      return true;
    }
    if (head.starts_with("kotlin.") && head.ends_with("Array.set") && a.size() == 3 && a[0].getType() == ptr() && a[1].getType().isInteger(32)) {
      Type elem = arrayElementType(kotlinTypeName(call.getArgs()[0]));
      if (!elem) return fail("an array of another element type: " + n);
      Value value = coerce(a[2], elem, loc);
      if (!value) return fail("a store into an array of another type: " + n);
      Value at = arrayElementAddress(a[0], a[1], loc);
      b.create<LLVM::StoreOp>(loc, value, at);
      return true;
    }
    if (head.starts_with("kotlin.") && head.ends_with("Array.clone") && a.size() == 1 && a[0].getType() == ptr()) {
      map.map(call.getResult(), b.create<func::CallOp>(loc, "__kir_array_clone", TypeRange{ptr()}, ValueRange{a[0]}).getResult(0));
      return true;
    }
    if (n == "kotlin.Any.<init>()") return true;
    // an enum's base constructor: its name at byte 8 (where an Element keeps its Key)
    if (head == "kotlin.Enum.<init>" && a.size() == 3 && a[0].getType() == ptr()) {
      Value np = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), a[0], ArrayRef<LLVM::GEPArg>{8});
      b.create<LLVM::StoreOp>(loc, a[1], np);
      return true;
    }
    // enumEntries(array): the array itself (values() and entries() are not lowered yet)
    if (head == "kotlin.enums.enumEntries" && a.size() == 1) {
      map.map(call.getResult(), a[0]);
      return true;
    }
    // an exception being made: java.lang.IllegalArgumentException("...") and its like
    if (head.ends_with(".<init>") && (head.starts_with("java.lang.") || head.starts_with("kotlin.")) &&
        (head.contains("Exception") || head.contains("Error"))) {
      StringRef className = head.drop_back(strlen(".<init>"));
      Value message = a.empty() ? nullPtr(loc) : (a.size() == 1 && a[0].getType() == ptr() ? a[0] : Value());
      if (!message) return fail("an exception of another shape: " + n);
      Value nameStr = stringConstant(loc, className);
      Value obj = b.create<func::CallOp>(loc, "__kir_make_exception", TypeRange{ptr()}, ValueRange{nameStr, message}).getResult(0);
      map.map(call.getResult(), obj);
      return true;
    }
    // Throwable.message: the message at byte 16
    if (head.ends_with(".<get-message>") && (head.starts_with("java.lang.") || head.starts_with("kotlin.")) && a.size() == 1 && a[0].getType() == ptr()) {
      Value mp = b.create<LLVM::GEPOp>(loc, ptr(), b.getI8Type(), a[0], ArrayRef<LLVM::GEPArg>{16});
      map.map(call.getResult(), b.create<LLVM::LoadOp>(loc, ptr(), mp));
      return true;
    }
    // kotlin.check / kotlin.require: if false, an IllegalStateException / IllegalArgumentException; the message is
    // the second argument, a lambda called here, or the default
    if ((head == "kotlin.check" || head == "kotlin.require") && a.size() >= 1 && a.size() <= 2 && a[0].getType().isInteger(1)) {
      bool isCheck = head == "kotlin.check";
      StringRef className = isCheck ? "java.lang.IllegalStateException" : "java.lang.IllegalArgumentException";
      StringRef defaultMessage = isCheck ? "Check failed." : "Failed requirement.";
      Block *ok = new Block(), *failBlock = new Block();
      fn.getBody().push_back(ok);
      fn.getBody().push_back(failBlock);
      b.create<cf::CondBranchOp>(loc, a[0], ok, ValueRange{}, failBlock, ValueRange{});
      b.setInsertionPointToEnd(failBlock);
      Value message;
      if (a.size() == 2) {
        Operation *def = call.getArgs()[1].getDefiningOp();
        func::FuncOp target;
        if (def && lambdas) if (auto it = lambdas->find(def); it != lambdas->end()) target = it->second.second;
        if (!target) return fail("a lazy message that is not a lambda: " + n);
        Value raw = b.create<func::CallOp>(loc, target, ValueRange{a[1]}).getResult(0);
        message = b.create<func::CallOp>(loc, "__kir_to_str", TypeRange{ptr()}, ValueRange{raw}).getResult(0);
      } else message = stringConstant(loc, defaultMessage);
      Value nameStr = stringConstant(loc, className);
      Value obj = b.create<func::CallOp>(loc, "__kir_make_exception", TypeRange{ptr()}, ValueRange{nameStr, message}).getResult(0);
      b.create<LLVM::StoreOp>(loc, obj, exceptionGlobal(loc));
      Block *target = exceptionTarget ? exceptionTarget : getExceptionExit(loc);
      b.create<cf::BranchOp>(loc, target);
      b.setInsertionPointToEnd(ok);
      return true;
    }
    // a constructor of a class of the module: with the receiver first it is a call on an instance (super/this); without
    // it, it makes an instance
    if (head.ends_with(".<init>") && classes) {
      StringRef owner = head.drop_back(strlen(".<init>"));
      if (auto ci = classes->find(owner); ci != classes->end()) {
        if (!callees) return fail("a constructor outside the module's functions: " + n);
        auto it = callees->find(n);
        if (it == callees->end()) return fail("a constructor that stays kir: " + n);
        func::FuncOp ctor = it->second;
        FunctionType ct = ctor.getFunctionType();
        if (ct.getNumInputs() == a.size() + 1) {
          Value obj = allocate(ci->second, loc);
          SmallVector<Value> args{obj};
          args.append(a.begin(), a.end());
          if (!coerceArgs(args, ct.getInputs(), loc, n)) return false;
          b.create<func::CallOp>(loc, ctor, args);
          checkException(loc);
          map.map(call.getResult(), obj);
          return true;
        }
        if (ct.getNumInputs() == a.size()) {
          SmallVector<Value> args(a.begin(), a.end());
          if (!coerceArgs(args, ct.getInputs(), loc, n)) return false;
          auto c = b.create<func::CallOp>(loc, ctor, args);
          checkException(loc);
          if (c.getNumResults() == 1) map.map(call.getResult(), c.getResult(0));
          return true;
        }
        return fail("a call of " + n + " with the wrong number of arguments");
      }
    }
    // a call through a function value: dispatch on the closure's class id among the lowered lambdas of this signature
    if (head.ends_with(".invoke") && lambdas && !lambdas->empty() && !a.empty() && a[0].getType() == ptr()) {
      SmallVector<std::pair<unsigned, func::FuncOp>> table;
      for (auto &e : *lambdas) {
        func::FuncOp f = e.second.second;
        FunctionType ft = f.getFunctionType();
        if (ft.getNumInputs() != a.size()) continue;
        bool same = true;
        for (unsigned i = 0; i < a.size(); ++i) if (ft.getInput(i) != a[i].getType()) same = false;
        if (rt) same = same && ft.getNumResults() == 1 && ft.getResult(0) == rt;
        else same = same && ft.getNumResults() == 0;
        if (same) table.push_back(e.second);
      }
      if (!table.empty()) {
        llvm::sort(table, [](const auto &x, const auto &y) { return x.first < y.first; });
        func::FuncOp target = table.size() == 1 ? table[0].second : makeDispatch(table, a, rt, loc);
        SmallVector<Value> args(a.begin(), a.end());
        if (!coerceArgs(args, target.getFunctionType().getInputs(), loc, n)) return false;
        auto c = b.create<func::CallOp>(loc, target, args);
        checkException(loc);
        if (c.getNumResults() == 1 && !mapResult(call, c.getResult(0), rt, loc)) return false;
        return true;
      }
    }
    // a member call on a class of the module: the one implementation, or a dispatch on the receiver's class id
    func::FuncOp member;
    if (!resolveMember(call, a, rt, member)) return false;
    if (member) {
      if (coroutines) if (auto kn = member->getAttrOfType<StringAttr>("kir.name"); kn && coroutines->contains(kn.getValue()))
        return lowerCoroutineCall(call, member, a, loc, rt);
      SmallVector<Value> args(a.begin(), a.end());
      if (!coerceArgs(args, member.getFunctionType().getInputs(), loc, n)) return false;
      auto c = b.create<func::CallOp>(loc, member, args);
      checkException(loc);
      if (c.getNumResults() == 1 && !mapResult(call, c.getResult(0), rt, loc)) return false;
      return true;
    }
    // a call of another function of the module being written; one that is a coroutine takes this coroutine's
    // continuation as its last argument, and suspends here when it does
    if (callees) if (auto it = callees->find(n); it != callees->end()) {
      func::FuncOp callee = it->second; FunctionType ct = callee.getFunctionType();
      if (coroutines && coroutines->contains(n)) return lowerCoroutineCall(call, callee, a, loc, rt);
      SmallVector<Value> args(a.begin(), a.end());
      if (!coerceArgs(args, ct.getInputs(), loc, n)) return false;
      auto c = b.create<func::CallOp>(loc, callee, args);
      checkException(loc);
      if (c.getNumResults() == 1 && !mapResult(call, c.getResult(0), rt, loc)) return false;
      return true;
    }
    // an external function of the kernel runtime, by the last name of the call: `external fun await(): Long` is
    // @await; utils/mach/runtime.mlir defines it on the metal, HostRuntime.mlir in a hosted run
    if (module) {
      StringRef leaf = head.rsplit('.').second;
      static const llvm::StringSet<> known = {"await", "machine_start", "tick", "ticks", "sleep", "irqs_off", "irqs_on",
                                               "putchar", "virtio_mmio", "malloc", "free",
                                               "nic_mac", "nic_poll", "nic_byte", "nic_put", "nic_commit"};
      if (known.contains(leaf)) {
        func::FuncOp f = module.lookupSymbol<func::FuncOp>(leaf);
        SmallVector<Type> want;
        if (f) for (Type t : f.getFunctionType().getInputs()) want.push_back(t);
        else for (Value x : a) want.push_back(x.getType());
        SmallVector<Value> args(a.begin(), a.end());
        if (!coerceArgs(args, want, loc, n)) return false;
        if (f) {
          auto c = b.create<func::CallOp>(loc, f, args);
          checkException(loc);
          if (c.getNumResults() == 1 && !mapResult(call, c.getResult(0), rt, loc)) return false;
          return true;
        }
        SmallVector<Type> outs;
        if (rt) outs.push_back(rt);
        if (externals) (*externals)[leaf] = FunctionType::get(b.getContext(), want, outs);
        auto c = b.create<func::CallOp>(loc, leaf, outs, args);
        checkException(loc);
        if (c.getNumResults() == 1 && !mapResult(call, c.getResult(0), rt, loc)) return false;
        return true;
      }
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
    if (!unit(w.getType())) { Type t = ty(w.getType()); if (!t) return fail("a when of another type"); slot = this->slot(t, loc); }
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
        if (slot && y) store(slot, y, loc);
        b.create<cf::BranchOp>(loc, after);
      }
      b.setInsertionPointToEnd(next);
    }
    // no branch held: of a Unit when (Kotlin's `if` without `else`) the path goes on after it; a value when has an
    // else branch (its last condition is true) and nothing reaches here
    if (unit(w.getType())) b.create<cf::BranchOp>(loc, after);
    else b.create<LLVM::UnreachableOp>(loc);
    fn.getBody().push_back(after);
    b.setInsertionPointToEnd(after);
    if (slot) map.map(w.getResult(), load(slot, ty(w.getType()), loc));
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
    return "Write each kir.func of kir's numeric core and object model in func, cf, arith, memref and llvm (a func.func); report the rest by name";
  }
  void getDependentDialects(DialectRegistry &r) const override {
    r.insert<arith::ArithDialect, cf::ControlFlowDialect, func::FuncDialect, memref::MemRefDialect, LLVM::LLVMDialect>();
  }
  void runOnOperation() override {
    ModuleOp m = getOperation();
    MLIRContext *cx = &getContext();
    Type ptrType = LLVM::LLVMPointerType::get(cx);
    // the module's classes: each instance's fields, inherited ones first, from byte 16 (class id at 0, key at 8)
    ClassTable classes;
    {
      struct Raw { std::string superclass; std::vector<std::string> supertypes; std::vector<std::pair<std::string, Type>> own; unsigned id; bool concrete; bool enumClass = false; };
      llvm::StringMap<Raw> raw;
      unsigned nextId = 2;
      m.walk([&](kir::ClassOp c) {
        Raw r; r.id = 0;
        if (auto sc = c.getSuperclass()) r.superclass = sc->str();
        if (auto sups = c.getSupertypesAttr()) for (Attribute s : sups) {
          std::string base = cast<StringAttr>(s).getValue().split('<').first.str();
          r.supertypes.push_back(base);
          if (base == "kotlin.Enum") r.enumClass = true;
        }
        if (r.superclass == "kotlin.Enum") r.enumClass = true;
        for (kir::FieldOp f : c.getBody().front().getOps<kir::FieldOp>()) r.own.emplace_back(f.getName().str(), f.getType());
        StringRef kind = c.getKind().value_or("");
        r.concrete = (kind == "CLASS" || kind == "OBJECT") && !c.getAbstract();
        raw[c.getSymName()] = std::move(r);
      });
      // class ids in name order, so the lowered IR does not depend on hash order
      SmallVector<std::string> names;
      for (auto &e : raw) names.push_back(e.first().str());
      llvm::sort(names);
      for (std::string &name : names) raw.find(name)->second.id = nextId++;
      for (auto &e : raw) {
        std::vector<std::string> chain;
        std::string cur = e.first().str();
        llvm::SmallPtrSet<const void *, 8> seen;
        while (true) {
          auto it = raw.find(cur);
          if (it == raw.end() || !seen.insert(&*it).second) break;
          chain.push_back(cur);
          cur = it->second.superclass;
        }
        ClassInfo info;
        info.name = e.first().str();
        info.id = e.second.id;
        info.superclass = e.second.superclass;
        info.concrete = e.second.concrete;
        info.enumClass = e.second.enumClass;
        int count = 0;
        for (auto it = chain.rbegin(); it != chain.rend(); ++it)
          for (auto &f : raw.find(*it)->second.own) info.fieldOffsets[*it + "." + f.first] = 16 + 8 * count++;
        info.size = 16 + 8 * count;
        classes[e.first()] = std::move(info);
      }
      // each class's chain: itself, then its supertypes that are the module's, breadth first
      for (auto &e : raw) {
        ClassInfo &info = classes[e.first()];
        info.chain.push_back(info.name);
        for (size_t at = 0; at < info.chain.size(); ++at) {
          auto r = raw.find(info.chain[at]);
          if (r == raw.end()) continue;
          for (StringRef base : [&] {
                 SmallVector<StringRef> bases;
                 if (!r->second.superclass.empty()) bases.push_back(r->second.superclass);
                 for (auto &t : r->second.supertypes) bases.push_back(t);
                 return bases;
               }()) {
            std::string b = base.split('<').first.str();
            if (b == info.name || llvm::is_contained(info.chain, b)) continue;
            if (raw.find(b) != raw.end()) { info.chain.push_back(b); info.ancestors.push_back(b); }
          }
        }
      }
    }
    // every kir.func, those inside kir.class too
    SmallVector<kir::FuncOp> fns;
    m.walk([&](kir::FuncOp f) { fns.push_back(f); });
    Lowering lw(cx, func::FuncOp{});
    // which suspend functions are coroutines: one that calls suspendCoroutine, or calls a coroutine (fixed point).
    // A lambda's body does not count for the function around it; a startCoroutine block is decided at its call.
    llvm::StringSet<> coroutines;
    for (kir::FuncOp k : fns)
      if (k->hasAttr("suspend") && !k.getBody().front().empty() && Lowering::maySuspendIn(k, &coroutines, /*lambdas=*/false))
        coroutines.insert(k.getSymName());
    for (bool changed = true; changed;) {
      changed = false;
      for (kir::FuncOp k : fns) {
        if (!k->hasAttr("suspend") || k.getBody().front().empty() || coroutines.contains(k.getSymName())) continue;
        if (Lowering::maySuspendIn(k, &coroutines, /*lambdas=*/false)) { coroutines.insert(k.getSymName()); changed = true; }
      }
    }
    // the classes' static initializers, by the class they initialize
    llvm::StringMap<std::string> clinitOf;
    for (kir::FuncOp k : fns)
      if (k->hasAttr("static_init")) {
        StringRef full = k.getSymName();
        clinitOf[full.substr(0, full.find('(')).rsplit('.').first] = full.str();
      }
    llvm::StringMap<std::string> clinitGuards;
    for (auto &e : clinitOf) clinitGuards[e.first()] = "__kir_clinit_" + ident(e.first());
    // the module's statics: each class's static fields and each top-level property (kir.static)
    llvm::StringMap<StaticInfo> statics;
    auto staticInfo = [&](StringRef owner) -> StaticInfo {
      auto c = clinitOf.find(owner);
      return c == clinitOf.end() ? StaticInfo{} : StaticInfo{Type{}, c->second, clinitGuards[owner]};
    };
    m.walk([&](kir::ClassOp c) {
      for (kir::FieldOp f : c.getBody().front().getOps<kir::FieldOp>()) {
        if (!f.getIsStatic()) continue;
        Type t = lw.ty(f.getType());
        if (!t) continue;
        StaticInfo info = staticInfo(c.getSymName());
        info.type = t;
        statics[c.getSymName().str() + "." + f.getName().str()] = std::move(info);
      }
    });
    for (Operation &op : m.getBody()->getOperations()) {
      auto s = dyn_cast<kir::StaticOp>(op);
      if (!s) continue;
      Type t = lw.ty(s.getType());
      if (!t) continue;
      std::string owner = s.getFacade().str();
      std::replace(owner.begin(), owner.end(), '/', '.');
      StaticInfo info = staticInfo(owner);
      info.type = t;
      statics[s.getName().str()] = std::move(info);
    }
    // one llvm.mlir.global per static, zeroed
    for (auto &e : statics) {
      OpBuilder ob(cx);
      ob.setInsertionPointToStart(m.getBody());
      Type t = e.second.type;
      Attribute init;
      if (auto it = dyn_cast<IntegerType>(t)) init = ob.getIntegerAttr(it, 0);
      else if (auto ft = dyn_cast<FloatType>(t)) init = ob.getFloatAttr(ft, 0.0);
      else if (isa<LLVM::LLVMPointerType>(t)) init = LLVM::ZeroAttr::get(cx);
      LLVM::GlobalOp::create(ob, m.getLoc(), t, /*isConstant=*/false, LLVM::Linkage::Internal, staticSymbol(e.first()), init);
    }
    llvm::StringMap<std::string> why; // the functions that stay kir, and why
    llvm::StringMap<std::string> sym; // the candidates' func.func names
    llvm::StringMap<unsigned> taken;
    SmallVector<kir::FuncOp> live;
    for (kir::FuncOp k : fns) {
      if (k.getBody().front().empty()) continue;
      StringRef full = k.getSymName();
      FunctionType ft = k.getFunctionType();
      bool isCoro = coroutines.contains(full);
      auto outside = [&](Type t) { return !Lowering::unit(t) && !lw.ty(t); };
      if (llvm::any_of(ft.getInputs(), outside) || ft.getNumResults() != 1 || (!isCoro && outside(ft.getResult(0)))) {
        why[full] = "a parameter or result outside the core"; continue;
      }
      // the name: the last segment when it is an identifier (`t.sum` is @sum); else the class's and the member's,
      // made one (`demo.Seat.<get-name>` is @Seat___get_name_)
      StringRef head = full.substr(0, full.find('('));
      StringRef last = head.rsplit('.').second;
      std::string name;
      if (!last.empty() && (llvm::isAlpha(last[0]) || last[0] == '_') && llvm::all_of(last, [](char c) { return llvm::isAlnum(c) || c == '_'; }))
        name = last.str();
      else
        name = ident(head.rsplit('.').first.rsplit('.').second) + "_" + ident(last);
      for (std::string base = name; unsigned n = taken[base]++; ) { name = base + "_" + std::to_string(n); break; }
      sym[full] = name; live.push_back(k);
    }
    llvm::StringSet<> objectsWanted;
    unsigned stringCounter = 0;
    unsigned blockCounter = 0;
    unsigned lambdaCounter = 0;
    unsigned dispatchCounter = 0;
    unsigned nextClassId = 2 + classes.size();
    llvm::DenseMap<Operation *, std::pair<unsigned, func::FuncOp>> lambdas;
    llvm::StringMap<FunctionType> externals;
    bool usedMalloc = false;
    bool anyCoroutine = false;
    llvm::StringMap<func::FuncOp> out;
    // rounds: every live function written, calling the others as func.call; one that fails stays kir and the round is
    // redone without it (its callers then fail in turn), until a round writes every live function
    while (true) {
      out.clear();
      for (kir::FuncOp k : live) {
        FunctionType ft = k.getFunctionType();
        bool isCoro = coroutines.contains(k.getSymName());
        SmallVector<Type> ins, outs;
        for (Type t : ft.getInputs()) ins.push_back(lw.ty(t));
        if (isCoro) { ins.push_back(ptrType); ins.push_back(ptrType); outs.push_back(ptrType); }
        else if (!Lowering::unit(ft.getResult(0))) outs.push_back(lw.ty(ft.getResult(0)));
        OpBuilder ob(cx);
        if (k->getParentOp() == m) ob.setInsertionPoint(k); // in place, as before
        else ob.setInsertionPointToEnd(m.getBody());       // a member of a class: at the module's end
        auto fn = ob.create<func::FuncOp>(k.getLoc(), sym[k.getSymName()], FunctionType::get(cx, ins, outs));
        // below 32 bits a value crosses the C ABI extended: Boolean and Char by zero, Byte and Short by sign
        auto ext = [&](Type kt, Type t) -> StringRef {
          if (!isa<IntegerType>(t) || t.getIntOrFloatBitWidth() >= 32) return "";
          StringRef kn = cast<kir::TypeType>(kt).getName().getValue();
          return t.isInteger(1) || kn == "kotlin.Char" ? "llvm.zeroext" : "llvm.signext";
        };
        for (unsigned j = 0; j < ft.getNumInputs(); ++j) if (StringRef e = ext(ft.getInput(j), ins[j]); !e.empty()) fn.setArgAttr(j, e, UnitAttr::get(cx));
        if (!isCoro && !outs.empty()) if (StringRef e = ext(ft.getResult(0), outs[0]); !e.empty()) fn.setResultAttr(0, e, UnitAttr::get(cx));
        if (isCoro) fn->setAttr("llvm.passthrough", ArrayAttr::get(cx, {StringAttr::get(cx, "presplitcoroutine")}));
        if (auto fc = k.getFacade()) fn->setAttr("kir.facade", StringAttr::get(cx, *fc));
        fn->setAttr("kir.name", StringAttr::get(cx, k.getSymName()));
        out[k.getSymName()] = fn;
      }
      SmallVector<kir::FuncOp> failed;
      SmallVector<Operation *, 8> lambdasBefore;
      for (auto &e : lambdas) lambdasBefore.push_back(e.first);
      unsigned blocksBefore = blockCounter, dispatchBefore = dispatchCounter;
      for (kir::FuncOp k : live) {
        func::FuncOp fn = out[k.getSymName()];
        bool isCoro = coroutines.contains(k.getSymName());
        Lowering l(cx, fn);
        l.callees = &out;
        l.classes = &classes;
        l.module = m;
        l.objectsWanted = &objectsWanted;
        l.stringCounter = &stringCounter;
        l.usedMalloc = &usedMalloc;
        l.anyCoroutine = &anyCoroutine;
        l.coroutines = &coroutines;
        l.blockCounter = &blockCounter;
        l.statics = &statics;
        l.clinitGuards = &clinitGuards;
        l.externals = &externals;
        l.lambdas = &lambdas;
        l.nextClassId = &nextClassId;
        l.lambdaCounter = &lambdaCounter;
        l.dispatchCounter = &dispatchCounter;
        l.coroutine = isCoro;
        l.entry = sym[k.getSymName()] == "main";
        Block *entry = fn.addEntryBlock();
        for (auto [ka, fa] : llvm::zip(k.getBody().front().getArguments(), entry->getArguments())) l.map.map(ka, fa);
        l.b.setInsertionPointToEnd(entry);
        if (isCoro) {
          l.completion = entry->getArgument(entry->getNumArguments() - 2);
          l.coroutineContext = entry->getArgument(entry->getNumArguments() - 1);
          l.beginCoroutine(k.getLoc());
        }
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
      // a lambda, a startCoroutine block or a dispatch function made while a failed function was lowered goes with it
      for (Operation &op : llvm::make_early_inc_range(m.getBody()->getOperations())) {
        auto f = dyn_cast<func::FuncOp>(op);
        if (!f) continue;
        StringRef name = f.getSymName();
        bool orphan = false;
        if (name.starts_with("__kir_block_")) orphan = std::stoul(name.drop_front(strlen("__kir_block_")).str()) >= blocksBefore;
        if (name.starts_with("__kir_dispatch_")) orphan = std::stoul(name.drop_front(strlen("__kir_dispatch_")).str()) >= dispatchBefore;
        if (orphan) f.erase();
      }
      SmallVector<Operation *, 8> liftedNow;
      for (auto &e : lambdas)
        if (!llvm::is_contained(lambdasBefore, e.first)) {
          if (func::FuncOp f = e.second.second; f && f->getParentOp() == m) f.erase();
          liftedNow.push_back(e.first);
        }
      for (Operation *op : liftedNow) lambdas.erase(op);
      llvm::DenseSet<Operation *> drop;
      for (kir::FuncOp k : failed) drop.insert(k);
      llvm::erase_if(live, [&](kir::FuncOp k) { return drop.contains(k); });
    }
    // the runtime functions the module calls and does not define: lowered/kir/CcekRuntime.mlir provides the
    // __kir_* ones, and malloc/aligned_alloc/free come from the host or from the image's runtime
    auto hasSymbol = [&](StringRef name) {
      for (Operation &op : m.getBody()->getOperations())
        if (auto n = op.getAttrOfType<StringAttr>("sym_name"); n && n.getValue() == name) return true;
      return false;
    };
    auto declare = [&](StringRef name, ArrayRef<Type> ins, ArrayRef<Type> outs) {
      if (hasSymbol(name)) return;
      OpBuilder ob(cx);
      ob.setInsertionPointToStart(m.getBody());
      ob.create<func::FuncOp>(m.getLoc(), name, FunctionType::get(cx, ins, outs)).setPrivate();
    };
    llvm::StringSet<> called;
    m.walk([&](func::CallOp c) { called.insert(c.getCallee()); });
    Type i32Type = IntegerType::get(cx, 32), i64Type = IntegerType::get(cx, 64);
    if (called.contains("malloc")) declare("malloc", {i64Type}, {ptrType});
    if (called.contains("aligned_alloc")) declare("aligned_alloc", {i64Type, i64Type}, {ptrType});
    if (called.contains("free")) declare("free", {ptrType}, {});
    if (called.contains("__kir_ctx_get")) declare("__kir_ctx_get", {ptrType, ptrType}, {ptrType});
    if (called.contains("__kir_ctx_plus")) declare("__kir_ctx_plus", {ptrType, ptrType}, {ptrType});
    if (called.contains("__kir_ctx_minus")) declare("__kir_ctx_minus", {ptrType, ptrType}, {ptrType});
    if (called.contains("__kir_print_any")) declare("__kir_print_any", {ptrType}, {});
    if (called.contains("__kir_print_int")) declare("__kir_print_int", {i32Type}, {});
    if (called.contains("__kir_print_long")) declare("__kir_print_long", {i64Type}, {});
    if (called.contains("__kir_cont_new")) declare("__kir_cont_new", {ptrType, ptrType}, {ptrType});
    if (called.contains("__kir_cont_resume")) declare("__kir_cont_resume", {ptrType, ptrType}, {});
    if (called.contains("__kir_eq")) declare("__kir_eq", {ptrType, ptrType}, {IntegerType::get(cx, 1)});
    if (called.contains("__kir_make_exception")) declare("__kir_make_exception", {ptrType, ptrType}, {ptrType});
    if (called.contains("__kir_exception_matches")) declare("__kir_exception_matches", {ptrType, ptrType}, {IntegerType::get(cx, 1)});
    if (called.contains("__kir_uncaught")) declare("__kir_uncaught", {}, {});
    if (called.contains("exit")) declare("exit", {i32Type}, {});
    for (auto &e : externals) declare(e.first(), e.second.getInputs(), e.second.getResults());
    if (!hasSymbol("__kir_exception")) {
      OpBuilder ob(cx);
      ob.setInsertionPointToStart(m.getBody());
      LLVM::GlobalOp::create(ob, m.getLoc(), ptrType, /*isConstant=*/false, LLVM::Linkage::Internal, "__kir_exception", Attribute());
    }
    // the COROUTINE_SUSPENDED sentinel: the address of a private global, compared by address only
    if (anyCoroutine && !hasSymbol("__kir_suspended")) {
      OpBuilder ob(cx);
      ob.setInsertionPointToStart(m.getBody());
      LLVM::GlobalOp::create(ob, m.getLoc(), LLVM::LLVMArrayType::get(ob.getI8Type(), 1), /*isConstant=*/true,
                              LLVM::Linkage::Internal, "__kir_suspended", ob.getStringAttr(StringRef("\0", 1)));
    }
    // a declaration of a function that the lowering defines (a mixed MLIR/kir module, like a mach kernel whose
    // subscriber is Kotlin) gives way to the definition
    SmallVector<StringRef> defined;
    for (auto &e : out) defined.push_back(e.second.getSymName());
    for (Operation &op : llvm::make_early_inc_range(m.getBody()->getOperations())) {
      auto f = dyn_cast<func::FuncOp>(op);
      if (f && f.isDeclaration() && llvm::is_contained(defined, f.getSymName())) f.erase();
    }
    // a class's static initializer, run once: the guard that the first read or write of its statics calls
    for (auto &e : clinitOf) {
      auto it = out.find(e.second);
      if (it == out.end()) continue; // the initializer stays kir: the statics of this class stay kir too
      std::string guard = "__kir_clinit_" + ident(e.first());
      std::string slotName = "__kir_clinit_done_" + ident(e.first());
      OpBuilder ob(cx);
      ob.setInsertionPointToStart(m.getBody());
      Location loc = m.getLoc();
      auto slot = LLVM::GlobalOp::create(ob, loc, ob.getI8Type(), /*isConstant=*/false, LLVM::Linkage::Internal, slotName, ob.getI8IntegerAttr(0));
      auto guardFn = func::FuncOp::create(ob, loc, guard, FunctionType::get(cx, {}, {}));
      Block *entry = guardFn.addEntryBlock(), *init = new Block(), *done = new Block();
      guardFn.getBody().push_back(init);
      guardFn.getBody().push_back(done);
      OpBuilder hb = OpBuilder::atBlockBegin(entry);
      Value slotAddr = hb.create<LLVM::AddressOfOp>(loc, slot);
      Value v = hb.create<LLVM::LoadOp>(loc, hb.getI8Type(), slotAddr);
      Value zero = hb.create<arith::ConstantOp>(loc, hb.getI8IntegerAttr(0));
      Value isZero = hb.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, v, zero);
      hb.create<cf::CondBranchOp>(loc, isZero, init, ValueRange{}, done, ValueRange{});
      hb.setInsertionPointToEnd(init);
      Value one = hb.create<arith::ConstantOp>(loc, hb.getI8IntegerAttr(1));
      hb.create<LLVM::StoreOp>(loc, one, slotAddr);
      hb.create<func::CallOp>(loc, it->second, ValueRange{});
      hb.create<cf::BranchOp>(loc, done);
      hb.setInsertionPointToEnd(done);
      hb.create<func::ReturnOp>(loc);
    }
    // a singleton object's instance: its slot, a global pointer, is made on first use; its no-argument constructor runs
    // once, then
    for (const auto &name : objectsWanted) {
      auto ci = classes.find(name.getKey());
      if (ci == classes.end()) continue;
      std::string helperName = "__kir_object_" + ident(name.getKey());
      std::string slotName = "__kir_object_slot_" + ident(name.getKey());
      OpBuilder ob(cx);
      ob.setInsertionPointToStart(m.getBody());
      Location loc = m.getLoc();
      auto slot = LLVM::GlobalOp::create(ob, loc, ptrType, /*isConstant=*/false, LLVM::Linkage::Internal, slotName, Attribute());
      auto helper = func::FuncOp::create(ob, loc, helperName, FunctionType::get(cx, {}, {ptrType}));
      Block *entry = helper.addEntryBlock();
      Block *make = new Block(), *done = new Block();
      helper.getBody().push_back(make);
      helper.getBody().push_back(done);
      done->addArgument(ptrType, loc);
      OpBuilder hb = OpBuilder::atBlockBegin(entry);
      Value slotAddr = hb.create<LLVM::AddressOfOp>(loc, slot);
      Value current = hb.create<LLVM::LoadOp>(loc, ptrType, slotAddr);
      Value null = hb.create<LLVM::ZeroOp>(loc, ptrType);
      Value missing = hb.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, current, null);
      hb.create<cf::CondBranchOp>(loc, missing, make, ValueRange{}, done, ValueRange{current});
      hb.setInsertionPointToEnd(make);
      Value size = hb.create<arith::ConstantOp>(loc, hb.getI64IntegerAttr(ci->second.size));
      Value obj = hb.create<func::CallOp>(loc, "malloc", TypeRange{ptrType}, ValueRange{size}).getResult(0);
      Value id = hb.create<arith::ConstantOp>(loc, hb.getI32IntegerAttr(ci->second.id));
      hb.create<LLVM::StoreOp>(loc, id, obj);
      if (auto ctor = out.find(ci->second.name + ".<init>()"); ctor != out.end())
        hb.create<func::CallOp>(loc, ctor->second, ValueRange{obj});
      hb.create<LLVM::StoreOp>(loc, obj, slotAddr);
      hb.create<cf::BranchOp>(loc, done, ValueRange{obj});
      hb.setInsertionPointToEnd(done);
      hb.create<func::ReturnOp>(loc, done->getArgument(0));
    }
    for (kir::FuncOp k : fns)
      if (auto it = why.find(k.getSymName()); it != why.end()) k.emitRemark() << "kir-to-std: " << k.getSymName() << " stays kir: " << it->second;
    for (kir::FuncOp k : live) k.erase();
    if (dropKept)
      for (Operation &op : llvm::make_early_inc_range(m.getBody()->getOperations()))
        if (op.getName().getDialectNamespace() == "kir") op.erase();
    m->setAttr("kir.to_std", StringAttr::get(cx, std::to_string(live.size()) + " written, " + std::to_string(why.size()) + " kept as kir"));
  }
};

} // namespace

namespace mlir::kir {
void registerKirToStdPass() { PassRegistration<KirToStdPass>(); }
} // namespace mlir::kir

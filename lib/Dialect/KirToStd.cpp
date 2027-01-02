//===- KirToStd.cpp - kir's numeric core and objects in MLIR's shared dialects ===//
//
// kir-to-std: the part of kir that MLIR's shared dialects already say -- arithmetic and comparison (arith), a var cell (a
// rank-0 memref, or an llvm.alloca for a reference), kir.when and kir.while (cf blocks), kir.return (func.return) -- and
// the object model Kotlin needs: instances, fields, objects, constructors, dispatch, lambdas, boxes, exceptions and
// coroutines.  Each kir.func whose body is wholly that becomes a func.func named by its Kotlin name's last segment
// (`pkg.fib(kotlin.Double)` is @fib); a kir.func reaching anything else stays kir and is reported by name.  From the
// shared dialects MLIR's own conversions reach the llvm dialect, so no LLVM IR is written by hand here.  kir.func's only
// consumers that read it as kir (the JVM backend, son) run on the module before this pass.
//
// What Kotlin's library does is not here: lowered/kir/CcekRuntime.mlir holds it, each function under the Kotlin names it
// is, and says how every object lies in memory.  This pass carries that file (and CoroutineRuntime.mlir) and links into a
// module what the module calls of it.  What is here is what needs the module: its classes, its lambdas, its text.
//
// A reference type is !llvm.ptr.  A static field or property is an llvm.mlir.global named __kir_static_<name>.  The first
// read or write of a class's static calls the class's guard (__kir_clinit_<class>), which runs its <clinit> once.
//
// Exceptions: the pending exception is the runtime's @__kir_exception (null when none).  After every call a lowered
// function checks it and goes to the catch block of the try it is in, or leaves the function (in @main, prints it).  A
// try's body runs with that catch as its target; a catch that matches clears the exception and binds its parameter.  A
// finally region is lowered where the try's body and its catches end, and again before each return, break or continue
// that leaves the try.
//
// A suspend function that may suspend is lowered as an LLVM coroutine (llvm.coro.id, coro.begin, coro.save,
// coro.suspend, coro.end; the frame is aligned_alloc'd and freed at completion).  Its completion is a trailing
// !llvm.ptr argument and its result is !llvm.ptr: the value, or the address of @__kir_suspended.  A continuation is
// 40 bytes of the runtime (lowered/kir/CoroutineRuntime.mlir): i32 kind 1, i32 padding, ptr coroutine handle, ptr
// result slot, i8 resumed, i8 armed, ptr context.  A coroutine's CoroutineContext is a trailing !llvm.ptr argument after
// its completion; inside a coroutine kotlinx.coroutines.currentCoroutineContext() answers that argument.  A suspendCoroutine
// block is lowered in place, handed the continuation of its suspension point.
// What resumes a coroutine is a kotlin.Result, as Kotlin lays it out: the value itself, or a failure (the runtime's
// 0x40000011) that holds the exception.  A coroutine that ends in an exception after it has suspended resumes its
// completion with one, and whoever is resumed with one throws what it holds.
// A suspend lambda is a closure as every lambda is; its entry takes the closure, its parameters, a completion and a context,
// whether its body suspends or not, so startCoroutine and a call of a suspend function value need not know.
// A suspend function whose body has no suspension point is lowered as a plain function: Kotlin returns its value directly
// when nothing suspends.  One that overrides or can be overridden is a coroutine always, for a caller cannot tell which it has.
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
#include "mlir/Parser/Parser.h"
#include "mlir/Pass/Pass.h"
#include "mlir/Transforms/RegionUtils.h"
#include "llvm/ADT/STLExtras.h"
#include "llvm/ADT/StringExtras.h"
#include "llvm/ADT/StringMap.h"
#include "llvm/ADT/StringSet.h"
#include "llvm/ADT/StringSwitch.h"
#include <functional>
#include <optional>

using namespace mlir;

namespace {
/// A class of the module: the bytes of one instance and where each field lies (lowered/kir/CcekRuntime.mlir).  Class id 1 is
/// the runtime's context node; the module's classes are 2 upwards, its lambdas after them.
struct ClassInfo {
  std::string name;
  unsigned id = 0;
  std::string superclass;
  llvm::StringMap<std::pair<int, Type>> fields; // "Owner.field" as kir names it -> its byte and its lowered type
  unsigned size = 16;
  bool concrete = true;              // can have instances: not an interface, not abstract
  std::vector<std::string> chain;    // itself, then its supertypes of the module, breadth first
  std::vector<std::string> ancestors; // chain without itself
  bool enumClass = false;            // kotlin.Enum is one of its supertypes
  bool function = false;             // kotlin.FunctionN is: an instance has no entry at 8 to be called by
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

/// A function that a kir.call can be of: its lowered form, the type Kotlin gives it (none for one of the runtime's) and
/// whether it is lowered as a coroutine.
struct Callee {
  func::FuncOp fn;
  FunctionType kotlin;
  bool coroutine = false;
};

/// What the functions of one module share while they are lowered.
struct Shared {
  ModuleOp module;
  ClassTable classes;
  llvm::StringMap<StaticInfo> statics;       // by the name kir gives them ("demo.Mode.FAST", "demo.counter")
  llvm::StringMap<std::string> clinitGuards; // the static-initializer guard of each class that has one
  llvm::StringSet<> coroutines;              // the kir functions lowered as LLVM coroutines
  llvm::StringMap<func::FuncOp> library;     // the runtime's functions, by the Kotlin names they are
  // one round of the lowering, begun again without the functions that failed in it
  llvm::StringMap<Callee> callees;           // the functions being written, by Kotlin name: a call of one is a func.call
  llvm::StringMap<FunctionType> externals;   // the kernel runtime's functions called, by leaf name, to declare
  llvm::StringSet<> objects;                 // the classes whose singleton objects are made
  llvm::StringMap<LLVM::GlobalOp> strings;   // the String constants, by their text
  SmallVector<Operation *> made;             // those, the lambdas, the dispatchers and the lifted blocks
  llvm::StringMap<func::FuncOp> dispatchers; // of those the dispatchers, by what they choose between
  unsigned blocks = 0, lambdas = 0, nextClassId = 0;
};

/// The exceptions the runtime knows, each with the class it extends.
static StringRef throwableAbove(StringRef n) {
  return llvm::StringSwitch<StringRef>(n)
      .Cases({"java.lang.Exception", "java.lang.Error"}, "java.lang.Throwable")
      .Cases({"java.lang.AssertionError", "kotlin.NotImplementedError"}, "java.lang.Error")
      .Cases({"java.lang.RuntimeException", "java.lang.InterruptedException"}, "java.lang.Exception")
      .Cases({"java.lang.IllegalArgumentException", "java.lang.IllegalStateException", "java.lang.IndexOutOfBoundsException"}, "java.lang.RuntimeException")
      .Cases({"java.lang.NullPointerException", "java.lang.ArithmeticException", "java.lang.ClassCastException"}, "java.lang.RuntimeException")
      .Cases({"java.lang.UnsupportedOperationException", "java.util.NoSuchElementException", "java.util.ConcurrentModificationException"}, "java.lang.RuntimeException")
      .Cases({"java.lang.NegativeArraySizeException", "kotlin.NoWhenBranchMatchedException"}, "java.lang.RuntimeException")
      .Case("java.lang.NumberFormatException", "java.lang.IllegalArgumentException")
      .Case("java.util.concurrent.CancellationException", "java.lang.IllegalStateException")
      .Cases({"java.lang.ArrayIndexOutOfBoundsException", "java.lang.StringIndexOutOfBoundsException"}, "java.lang.IndexOutOfBoundsException")
      .Default("");
}

/// One kir.func's body into one func.func: the builder walks kir's regions in order, each region's ops into the current
/// block, a when's branches and a while's condition and body into blocks of their own.
struct Lowering {
  Shared &sh;
  OpBuilder b;
  func::FuncOp fn;
  IRMapping map;
  std::string why; // the first thing not in the core
  /// The lambdas whose bodies are being lowered where they are called, the innermost last: where a return of each goes, the
  /// slot for what it gives (none when nothing is wanted of it), and how many finallies are around it.
  struct InPlace { StringRef label; Block *exit; Value slot; Type type; size_t finallies; };
  SmallVector<InPlace> inPlace;
  /// this function is lowered as an LLVM coroutine: its completion is the last argument but one, its result !llvm.ptr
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
  /// while lowering a try: where an exception goes (its catch blocks, or its finally); null outside every try
  Block *exceptionTarget = nullptr;
  /// where an exception leaves this function (made on first need)
  Block *exceptionExit = nullptr;
  /// the value of kir.catch_param inside a catch region
  Value currentException;
  /// the address of @__kir_exception, once read
  Value exceptionAddr;
  /// this is the image's @main: an uncaught exception is printed
  bool entry = false;
  /// the finally regions that a return from here leaves, the innermost last, each with where an exception goes from it
  SmallVector<std::pair<Region *, Block *>> finallies;
  /// a tailrec function's first block, which takes its parameters: a call of itself in tail position is a jump to it
  Block *again = nullptr;
  /// what a return out of a lambda names this function by: its kir name, or its label when it is a lambda itself
  StringRef self;
  /// Returns out of a lambda.  For each function around this place that a lambda in here can return from, the address of a
  /// jump in that function's frame: the value at 16 and, at 24 where an exception has its classes, none, so that no catch
  /// takes it.  The return makes the jump the pending exception, the finallies on its way run as they do on an exception's,
  /// and the exception exit of the function it is of takes it back.
  llvm::StringMap<Value> jumps;
  /// A `for` over an Int progression or an array: its iterator is seen by the loop alone and is no object here.  `next` and
  /// `more` are slots; an array's loop has the array, its size for `last`, and no `more`.
  struct Counter { Value next, last, step, more, array; bool chars = false; };
  llvm::DenseMap<Value, Counter> counters; // by the kir value that is the iterator
  /// the loops a break or a continue can be of, the innermost last, each with the finallies that are outside it
  struct Loop { Block *condition, *after; size_t finallies; };
  SmallVector<Loop> loops;

  Lowering(Shared &sh, func::FuncOp fn) : sh(sh), b(sh.module.getContext()), fn(fn) {}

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
  Type named(StringRef n) {
    if (n == "kotlin.Unit") return {};
    if (Type p = prim(n)) return p;
    return ptr();
  }
  /// The type a kir value has here; a cell is the address of what it holds.
  Type ty(Type t) {
    if (auto k = dyn_cast<kir::TypeType>(t)) return named(k.getName().getValue());
    return isa<kir::CellType>(t) ? Type(ptr()) : Type();
  }
  /// The type of what a cell holds.
  Type held(Value cell) { return named(cast<kir::CellType>(cell.getType()).getName()); }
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

  Value int32(int64_t x, Location loc) { return arith::ConstantOp::create(b, loc, b.getI32IntegerAttr(int32_t(x))); }
  Value int64(int64_t x, Location loc) { return arith::ConstantOp::create(b, loc, b.getI64IntegerAttr(x)); }
  Value isNull(Value p, Location loc) { return LLVM::ICmpOp::create(b, loc, LLVM::ICmpPredicate::eq, p, nullPtr(loc)); }
  Value at(Value p, int byte, Location loc) { return LLVM::GEPOp::create(b, loc, ptr(), b.getI8Type(), p, ArrayRef<LLVM::GEPArg>{byte}); }
  Block *block() { Block *x = new Block(); fn.getBody().push_back(x); return x; }

  /// A call of a function of the runtime by its symbol; link() brings the function.
  Value call(StringRef name, Type result, ValueRange args, Location loc) {
    auto c = func::CallOp::create(b, loc, name, result ? TypeRange{result} : TypeRange{}, args);
    return result ? c.getResult(0) : Value();
  }

  /// A function beside this one, for the module's own use.
  func::FuncOp make(const Twine &name, TypeRange ins, TypeRange outs, Location loc) {
    OpBuilder::InsertionGuard g(b);
    b.setInsertionPointToEnd(sh.module.getBody());
    auto f = func::FuncOp::create(b, loc, name.str(), b.getFunctionType(ins, outs));
    f->setAttr("llvm.linkage", LLVM::LinkageAttr::get(b.getContext(), LLVM::Linkage::Internal));
    sh.made.push_back(f);
    return f;
  }

  /// A Kotlin String constant: a global that is the String (lowered/kir/CcekRuntime.mlir), one for each text.
  Value stringConstant(Location loc, llvm::StringRef text) {
    LLVM::GlobalOp &global = sh.strings[text];
    if (!global) {
      std::string bytes("\x20\x00\x00\x40", 4);
      uint32_t n = uint32_t(text.size());
      for (unsigned i = 0; i < 4; ++i) bytes.push_back(char((n >> (8 * i)) & 0xff));
      bytes += text.str();
      bytes.push_back('\0'); // so that its characters are a C string where they lie
      OpBuilder::InsertionGuard guard(b);
      b.setInsertionPointToStart(sh.module.getBody());
      global = LLVM::GlobalOp::create(b, loc, LLVM::LLVMArrayType::get(b.getI8Type(), bytes.size()), /*isConstant=*/true,
                                      LLVM::Linkage::Internal, "__kir_str_" + std::to_string(sh.strings.size() - 1), b.getStringAttr(bytes), /*alignment=*/8);
      sh.made.push_back(global);
    }
    return b.create<LLVM::AddressOfOp>(loc, global);
  }

  /// Where a field of a module class lies and its type, by the name kir gives it ("Owner.field"); null for another's.
  const std::pair<int, Type> *field(StringRef full) const {
    auto it = sh.classes.find(full.rsplit('.').first);
    if (it == sh.classes.end()) return nullptr;
    auto f = it->second.fields.find(full);
    return f == it->second.fields.end() ? nullptr : &f->second;
  }

  /// Make an instance of a class of the module.
  Value allocate(const ClassInfo &ci, Location loc) { return call("__kir_instance", ptr(), {int32(ci.id, loc), int64(ci.size, loc)}, loc); }

  Value nullPtr(Location loc) { return b.create<LLVM::ZeroOp>(loc, ptr()); }
  /// The COROUTINE_SUSPENDED sentinel: the address of the module's private @__kir_suspended global.
  Value suspendedValue(Location loc) {
    return b.create<LLVM::AddressOfOp>(loc, ptr(), FlatSymbolRefAttr::get(b.getContext(), "__kir_suspended"));
  }

  /// A lambda's captures: the values its body reads that are defined outside it.
  static SmallVector<Value> capturesOf(kir::LambdaOp lam) {
    llvm::SetVector<Value> read;
    getUsedValuesDefinedAbove(lam.getBody(), read);
    return read.takeVector();
  }

  /// Whether a body holds a call that may suspend: a call to a coroutine function or to suspendCoroutine.  A nested
  /// lambda's body is visited only when `lambdas` is true.
  static bool maySuspendIn(Operation *root, const llvm::StringSet<> &coroutines, bool lambdas) {
    bool found = false;
    std::function<void(Region &)> visit = [&](Region &r) {
      for (Operation &op : r.front()) {
        if (auto lam = dyn_cast<kir::LambdaOp>(op); lam && !lambdas && !isInlined(lam)) continue;
        if (auto c = dyn_cast<kir::CallOp>(op); c && c->hasAttr("suspend")) {
          StringRef n = c.getCallee();
          if (coroutines.contains(n) || n.starts_with("kotlin.coroutines.suspendCoroutine(") ||
              n.starts_with("kotlin.coroutines.suspendCoroutineUninterceptedOrReturn(") ||
              n == "kotlinx.coroutines.currentCoroutineContext()")
            found = true;
        }
        if (auto c = dyn_cast<kir::CallOp>(op); c && c.getCallee() == "kotlin.coroutines.<get-coroutineContext>()") found = true;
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
    Value zero32 = b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(0));
    Value zero64 = b.create<arith::ConstantOp>(loc, b.getI64IntegerAttr(0));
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

  /// The function of the module that hands a kotlin.coroutines.Continuation a Result: resumeWith of the class of the module
  /// that it is, or the runtime's for the continuation of a suspension point.
  bool resume(Value cont, Value result, Location loc) {
    std::string lacking;
    Table table = implementations("kotlin.coroutines.Continuation", "resumeWith(kotlin.Result<T of kotlin.coroutines.Continuation>)", &lacking);
    if (!lacking.empty()) return fail("no lowered resumeWith of the continuation " + lacking);
    if (table.empty()) call("__kir_cont_resume", {}, {cont, result}, loc);
    else b.create<func::CallOp>(loc, dispatcher(table, "resume", {ptr(), ptr()}, Type(), "__kir_cont_resume", loc), ValueRange{cont, result});
    return true;
  }

  /// The context of a continuation, in the same way.
  bool contextOf(Value cont, Value &context, Location loc) {
    std::string lacking;
    Table table = implementations("kotlin.coroutines.Continuation", "<get-context>()", &lacking);
    if (!lacking.empty()) return fail("no lowered context of the continuation " + lacking);
    if (table.empty()) context = call("__kir_cont_context", ptr(), cont, loc);
    else context = func::CallOp::create(b, loc, dispatcher(table, "context", ptr(), ptr(), "__kir_cont_context", loc), cont).getResult(0);
    return true;
  }

  /// Return from a coroutine with `result` (a reference): if it had suspended, its completion is resumed with it first; then
  /// the frame is freed, llvm.coro.end, and the function returns.  Without one it ends in the pending exception, which stays
  /// pending for a caller that is still there, and is a failure for one that has to be resumed.
  bool coroutineReturn(Location loc, Value result) {
    Block *notify = block(), *freeIt = block(), *ret = getCoroReturn(loc);
    Value had = b.create<LLVM::LoadOp>(loc, b.getI1Type(), didSuspend);
    b.create<cf::CondBranchOp>(loc, had, notify, ValueRange{}, freeIt, ValueRange{});
    b.setInsertionPointToEnd(notify);
    if (!resume(completion, result ? result : call("__kir_outcome", ptr(), nullPtr(loc), loc), loc)) return false;
    b.create<cf::BranchOp>(loc, freeIt);
    b.setInsertionPointToEnd(freeIt);
    Value mem = b.create<LLVM::CoroFreeOp>(loc, ptr(), coroToken, coroHandle);
    // the result comes out of what frees the frame: one that lived across a suspension point lies in the frame, and LLVM
    // reads it there where it is used, which the return is, after this
    b.create<cf::BranchOp>(loc, ret, ValueRange{call("__kir_coro_done", ptr(), {mem, result ? result : nullPtr(loc)}, loc)});
    return true;
  }

  /// What a suspension point was given, in `slot`: the value, or the exception of a failure, thrown here.
  bool resumedWith(kir::CallOp call, Value slot, Location loc) {
    Value x = this->call("__kir_result_get", ptr(), b.create<LLVM::LoadOp>(loc, ptr(), slot).getResult(), loc);
    checkException(loc);
    return mapResult(call, x, {}, loc);
  }

  /// A lambda's body where it is called.  Its return goes to `exit`, with what it gives in `slot`; a return of a function
  /// around it, or a jump of a loop around it, is one of ours.
  bool inlineBody(kir::LambdaOp lam, Block *exit, Value slot = {}, Type type = {}) {
    inPlace.push_back({lam.getLabel().value_or(""), exit, slot, type, finallies.size()});
    Value unused;
    bool ok = region(lam.getBody(), unused);
    inPlace.pop_back();
    return ok;
  }

  /// The lambda that a call of one of Kotlin's inline functions is given, which is lowered in place there as Kotlin inlines
  /// it: no closure is made, no value is boxed for it, and it can return from the function around it.
  static kir::LambdaOp inlined(kir::CallOp call) {
    if (call.getArgs().empty()) return {};
    auto lam = call.getArgs().back().getDefiningOp<kir::LambdaOp>();
    if (!lam || !lam.getResult().hasOneUse()) return {};
    StringRef head = call.getCallee().split('(').first;
    bool is = llvm::StringSwitch<bool>(head)
                  .Cases({"kotlin.let", "kotlin.run", "kotlin.with", "kotlin.also", "kotlin.apply", "kotlin.repeat"}, true)
                  .Cases({"kotlin.takeIf", "kotlin.takeUnless", "kotlin.require", "kotlin.check"}, true)
                  .Cases({"kotlin.requireNotNull", "kotlin.checkNotNull", "kotlin.text.buildString"}, true)
                  .Default(head.ends_with("Array.<init>") && runtimeId(head.drop_back(strlen(".<init>"))));
    return is ? lam : kir::LambdaOp();
  }
  static bool isInlined(kir::LambdaOp lam) {
    auto call = lam.getResult().hasOneUse() ? dyn_cast<kir::CallOp>(*lam.getResult().getUsers().begin()) : kir::CallOp();
    return call && inlined(call) == lam;
  }
  /// The lambda whose own frame an op runs in, null when it is the function's.
  static kir::LambdaOp frameOf(Operation *op) {
    auto lam = op->getParentOfType<kir::LambdaOp>();
    while (lam && isInlined(lam)) lam = lam->getParentOfType<kir::LambdaOp>();
    return lam;
  }

  /// Run a lambda in place on `args`, each with its Kotlin type; `given` is what it gives, as `type`.
  bool run(kir::LambdaOp lam, ArrayRef<std::pair<Value, StringRef>> args, Type type, Value &given) {
    Location loc = lam.getLoc();
    for (auto [p, a] : llvm::zip(lam.getBody().front().getArguments(), args)) {
      Value x = coerce(a.first, ty(p.getType()), a.second, loc);
      if (!x) return fail("a lambda's parameter of another type");
      map.map(p, x);
    }
    Value out = type ? slot(type, loc) : Value();
    Block *exit = block();
    if (!inlineBody(lam, exit, out, type)) return false;
    if (!ended()) b.create<cf::BranchOp>(loc, exit);
    b.setInsertionPointToEnd(exit);
    given = out ? load(out, type, loc) : Value();
    return true;
  }

  /// A call of one of Kotlin's inline functions on a lambda, as `inlined` has it.
  bool lowerInlined(kir::CallOp call, kir::LambdaOp lam) {
    Location loc = call.getLoc();
    StringRef scope = call.getCallee().split('(').first.rsplit('.').second, kt;
    SmallVector<std::pair<Value, StringRef>> args; // what it is given but the lambda: one at most
    for (Value a : call.getArgs().drop_back()) {
      if (!v(a)) return fail("a call of " + call.getCallee() + " on a value outside the core");
      args.push_back({v(a), kt = kotlinType(a)});
    }
    Value x = args.empty() ? Value() : args[0].first, r;
    Type result = lam.getFunctionType().getResult(0), gives = ty(result), i32 = b.getI32Type();
    if (scope == "let" || scope == "run" || scope == "with") return run(lam, args, gives, r) && mapResult(call, r, kotlinType(result), loc);
    if (scope == "also" || scope == "apply") return run(lam, args, {}, r) && mapResult(call, x, kt, loc);
    if (scope == "takeIf" || scope == "takeUnless") {
      if (!run(lam, args, b.getI1Type(), r)) return false;
      Value box = coerce(x, ptr(), kt, loc), none = nullPtr(loc);
      return mapResult(call, LLVM::SelectOp::create(b, loc, r, scope == "takeIf" ? box : none, scope == "takeIf" ? none : box), "", loc);
    }
    if (scope.starts_with("require") || scope.starts_with("check")) {
      Value ok = x;
      if (scope.ends_with("NotNull")) ok = LLVM::ICmpOp::create(b, loc, LLVM::ICmpPredicate::ne, coerce(x, ptr(), kt, loc), nullPtr(loc));
      bool made = true;
      guard(ok, scope.starts_with("require") ? "java.lang.IllegalArgumentException" : "java.lang.IllegalStateException", [&] {
        Value said = (made = run(lam, {}, gives, r)) && r ? asString(r, kotlinType(result), loc) : Value();
        if (!said) made = fail("a message of " + kotlinType(result));
        else checkException(loc);
        return said ? said : nullPtr(loc);
      }, loc);
      return made && (ok == x || mapResult(call, x, kt, loc));
    }
    if (scope == "buildString") {
      Value sb = x ? this->call("__kir_sb_room", ptr(), x, loc) : this->call("__kir_sb_new", ptr(), {}, loc);
      return run(lam, {{sb, ""}}, {}, r) && mapResult(call, this->call("__kir_sb_to_string", ptr(), sb, loc), "", loc);
    }
    // repeat(n), and an array of n elements: the lambda on each index
    StringRef type = kotlinType(call.getResult());
    Type element = elementOf(type);
    Value array;
    if (element) {
      array = this->call("__kir_new_array", ptr(), {x, int32(runtimeId(type), loc)}, loc);
      checkException(loc);
    }
    Value next = slot(i32, loc);
    store(next, int32(0, loc), loc);
    Block *more = block(), *body = block(), *after = block();
    b.create<cf::BranchOp>(loc, more);
    b.setInsertionPointToEnd(more);
    Value i = load(next, i32, loc);
    b.create<cf::CondBranchOp>(loc, arith::CmpIOp::create(b, loc, arith::CmpIPredicate::slt, i, x), body, after);
    b.setInsertionPointToEnd(body);
    if (!run(lam, {{i, "kotlin.Int"}}, element, r)) return false;
    if (element) b.create<LLVM::StoreOp>(loc, r, LLVM::GEPOp::create(b, loc, ptr(), element, at(array, 8, loc), ArrayRef<LLVM::GEPArg>{i}));
    store(next, arith::AddIOp::create(b, loc, i, int32(1, loc)), loc);
    b.create<cf::BranchOp>(loc, more);
    b.setInsertionPointToEnd(after);
    return mapResult(call, array, "", loc);
  }

  /// suspendCoroutine(block): make the continuation of this suspension point, lower the block in place with it as
  /// its parameter, and suspend here unless the block resumed the continuation synchronously.
  bool lowerSuspendCoroutine(kir::CallOp call) {
    Location loc = call.getLoc();
    if (!coroutine || !coroHandle) return fail("suspendCoroutine outside a coroutine");
    auto lam = call.getArgs()[0].getDefiningOp<kir::LambdaOp>();
    if (!lam) return fail("a suspendCoroutine block that is not a lambda");
    if (lam.getBody().front().getNumArguments() != 1) return fail("a suspendCoroutine block of not one parameter");
    Value slot = entrySlot(ptr(), loc);
    Value cont = this->call("__kir_cont_new", ptr(), {coroHandle, slot}, loc);
    b.create<LLVM::StoreOp>(loc, coroutineContext, at(cont, 32, loc));
    Block *afterBody = block();
    map.map(lam.getBody().front().getArgument(0), cont);
    if (!inlineBody(lam, afterBody)) return false;
    if (!ended()) b.create<cf::BranchOp>(loc, afterBody);
    b.setInsertionPointToEnd(afterBody);
    // if the block resumed the continuation already, the result is in the slot; else suspend here
    Value resumed = b.create<LLVM::LoadOp>(loc, b.getI8Type(), at(cont, 24, loc));
    Value zero = b.create<arith::ConstantOp>(loc, b.getI8IntegerAttr(0));
    Value wasResumed = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::ne, resumed, zero);
    Block *sync = block(), *after = block();
    b.create<cf::CondBranchOp>(loc, wasResumed, after, ValueRange{}, sync, ValueRange{});
    b.setInsertionPointToEnd(sync);
    suspendHere(loc, after, cont);
    b.setInsertionPointToEnd(after);
    return resumedWith(call, slot, loc);
  }

  /// Resolve a static by the name kir gives it, running its class's initializer guard first when it has one.
  bool staticOf(Location loc, StringRef name, const StaticInfo *&info) {
    auto it = sh.statics.find(name);
    if (it == sh.statics.end()) return fail("a static of no class of the module: " + name);
    if (!it->second.clinit.empty()) {
      if (!sh.callees.contains(it->second.clinit)) return fail("a static whose class initializer stays kir: " + name);
      call(it->second.clinitGuard, {}, {}, loc);
    }
    info = &it->second;
    return true;
  }
  Value staticAddress(StringRef name, Location loc) {
    return b.create<LLVM::AddressOfOp>(loc, ptr(), FlatSymbolRefAttr::get(b.getContext(), staticSymbol(name)));
  }

  /// A region's ops; the kir value its kir.yield gives (null for none).
  bool region(Region &r, Value &yielded) {
    yielded = {};
    for (Operation &op : r.front()) {
      reopen();
      if (auto y = dyn_cast<kir::YieldOp>(op)) { yielded = y.getValue(); continue; }
      if (!lower(op)) return false;
    }
    return true;
  }

  /// The end of a region that gives a value: the value into `slot`, and on to `next`.
  bool give(Value yielded, Value slot, Type t, Block *next, Location loc) {
    if (ended()) return true;
    if (slot && yielded) {
      Value x = as(yielded, t, loc);
      if (!x) return fail("a value of another type than its when's or its try's");
      store(slot, x, loc);
    }
    b.create<cf::BranchOp>(loc, next);
    return true;
  }

  //===- types ----------------------------------------------------------------===//

  /// A kir type's name without its annotations and its nullable mark.
  static StringRef baseName(StringRef n) {
    while (n.starts_with("@[")) n = n.split("] ").second;
    return n.ends_with('?') ? n.drop_back() : n;
  }
  static StringRef kotlinType(Type t) { auto k = dyn_cast<kir::TypeType>(t); return k ? k.getName().getValue() : StringRef(); }
  static StringRef kotlinType(Value v) { return kotlinType(v.getType()); }

  /// The class id of a Kotlin type that the runtime makes (lowered/kir/CcekRuntime.mlir), 0 for any other.
  static uint32_t runtimeId(StringRef n) {
    n = baseName(n).split('<').first;
    return llvm::StringSwitch<uint32_t>(n)
        .Case("kotlin.Int", 0x40000001).Case("kotlin.Long", 0x40000002).Case("kotlin.Boolean", 0x40000003)
        .Case("kotlin.Byte", 0x40000004).Case("kotlin.Short", 0x40000005).Case("kotlin.Char", 0x40000006)
        .Case("kotlin.Float", 0x40000007).Case("kotlin.Double", 0x40000008).Case("kotlin.String", 0x40000020)
        .Case("java.lang.StringBuilder", 0x40000040).Case("kotlin.Array", 0x40000303).Case("kotlin.BooleanArray", 0x40000310)
        .Case("kotlin.ByteArray", 0x40000320).Case("kotlin.CharArray", 0x40000331).Case("kotlin.ShortArray", 0x40000341)
        .Case("kotlin.IntArray", 0x40000352).Case("kotlin.LongArray", 0x40000363).Case("kotlin.FloatArray", 0x40000372)
        .Case("kotlin.DoubleArray", 0x40000383).Default(0);
  }
  /// The lowered type of an array's element, null for what is not an array.
  Type elementOf(StringRef array) {
    StringRef n = baseName(array).split('<').first;
    if (!n.consume_back("Array") || !n.starts_with("kotlin.")) return {};
    return n == "kotlin." ? ptr() : prim(n);
  }

  /// A value as another lowered type: a primitive of the Kotlin type `kt` (by default its lowered type's own) as its box, a
  /// box as its primitive.  Null when it is neither.
  Value coerce(Value x, Type to, StringRef kt, Location loc) {
    Type from = x ? x.getType() : Type();
    if (from == to) return x;
    if (!from || !to || (from != ptr() && to != ptr())) return {};
    if (from == ptr()) return b.create<LLVM::LoadOp>(loc, to, at(x, 16, loc));
    kt = baseName(kt);
    if (prim(kt) != from) {
      kt = from.isInteger(1) ? "kotlin.Boolean" : from.isInteger(8) ? "kotlin.Byte" : from.isInteger(16) ? "kotlin.Char"
         : from.isInteger(32) ? "kotlin.Int" : from.isInteger(64) ? "kotlin.Long" : from.isF32() ? "kotlin.Float" : "kotlin.Double";
    }
    Value bits = x;
    if (isa<FloatType>(from)) bits = arith::BitcastOp::create(b, loc, b.getIntegerType(from.getIntOrFloatBitWidth()), bits);
    if (from.getIntOrFloatBitWidth() < 64) {
      if (kt == "kotlin.Char" || kt == "kotlin.Boolean") bits = arith::ExtUIOp::create(b, loc, b.getI64Type(), bits);
      else bits = arith::ExtSIOp::create(b, loc, b.getI64Type(), bits);
    }
    return call("__kir_box", ptr(), {int32(runtimeId(kt), loc), bits}, loc);
  }
  /// Kotlin's Unit where a reference goes; as itself it has no lowered value.
  Value unitObject(Location loc) { return b.create<LLVM::AddressOfOp>(loc, ptr(), FlatSymbolRefAttr::get(b.getContext(), "__kir_unit")); }
  /// A kir value, lowered, as the type of where it goes.
  Value as(Value k, Type to, Location loc) {
    if (unit(k.getType()) && to == ptr()) return unitObject(loc);
    return coerce(v(k), to, kotlinType(k), loc);
  }

  /// `x is T`: x is not null and its class id is T's, or a module subclass's; a primitive T's is its box's.  Null when T
  /// names no class the image knows.
  Value instanceof(Value x, StringRef type, Location loc) {
    if (!isa<LLVM::LLVMPointerType>(x.getType())) return {};
    StringRef full = baseName(type);
    StringRef name = full.split('<').first; // Map<*, *> is Map
    Value notNull = LLVM::ICmpOp::create(b, loc, LLVM::ICmpPredicate::ne, x, nullPtr(loc));
    if (name == "kotlin.Any") return notNull;
    SmallVector<unsigned> ids;
    if (unsigned id = runtimeId(full)) ids.push_back(id);
    auto known = sh.classes.find(name);
    for (auto &e : sh.classes)
      if (e.second.concrete && (e.first() == name || llvm::is_contained(e.second.ancestors, name.str()))) ids.push_back(e.second.id);
    bool exception = !classesOf(name).empty();
    if (ids.empty() && known == sh.classes.end() && !exception) return {};
    llvm::sort(ids);
    Block *some = block(), *join = block();
    join->addArgument(b.getI1Type(), loc);
    Value no = arith::ConstantOp::create(b, loc, b.getBoolAttr(false));
    b.create<cf::CondBranchOp>(loc, notNull, some, ValueRange{}, join, ValueRange{no});
    b.setInsertionPointToEnd(some);
    Value id = LLVM::LoadOp::create(b, loc, b.getI32Type(), x), is = no;
    if (exception) is = call("__kir_is_exception", b.getI1Type(), {x, stringConstant(loc, (":" + name + ":").str())}, loc);
    for (unsigned c : ids) is = arith::OrIOp::create(b, loc, is, arith::CmpIOp::create(b, loc, arith::CmpIPredicate::eq, id, int32(c, loc)));
    b.create<cf::BranchOp>(loc, join, ValueRange{is});
    b.setInsertionPointToEnd(join);
    return join->getArgument(0);
  }

  //===- dispatch -------------------------------------------------------------===//

  using Table = SmallVector<std::pair<unsigned, Callee>>;

  /// A signature without the annotations kir writes into it (`@[UnsafeVariance]`) and with its type variables numbered by
  /// first appearance (`E of kotlin.collections.KList` -> `#0`, `K of kotlin.collections.Map` -> `#1`): a member call
  /// names the interface's variables (`add(E of kotlin.collections.MutableList)`) and its implementation its own.
  static std::string canonicalSignature(StringRef s) {
    std::string text;
    for (size_t i = 0; i < s.size();)
      if (s[i] == '@' && i + 1 < s.size() && s[i + 1] == '[') {
        size_t j = s.find(']', i + 2);
        i = j == StringRef::npos ? s.size() : j + 1;
      } else text.push_back(s[i++]);
    auto word = [](char c) { return llvm::isAlnum(c) || c == '_' || c == '.' || c == '$'; };
    std::string out;
    llvm::StringMap<unsigned> numbers;
    for (size_t i = 0; i < text.size();) {
      size_t pos = text.find(" of ", i);
      // the variable is only there when a word stands before " of " and after it
      size_t b = pos == std::string::npos ? pos : pos;
      if (pos != std::string::npos) {
        b = pos;
        while (b > 0 && word(text[b - 1]) && text[b - 1] != '.') --b;
        size_t e = pos + 4;
        while (e < text.size() && word(text[e])) ++e;
        if (b == pos || e == pos + 4) { out.append(text, i, pos + 4 - i); i = pos + 4; continue; }
        auto [it, added] = numbers.insert({text.substr(b, pos - b), numbers.size()});
        out.append(text, i, b - i);
        out += "#";
        i = e;
      } else { out.append(text, i, std::string::npos); break; }
    }
    std::string tight;
    for (char c : out) if (!llvm::isSpace(c)) tight.push_back(c);
    return tight;
  }

  /// Whether a canonical signature (`#` for a type variable) names the same method as a candidate's canonical one: a `#`
  /// in the wanted one matches whatever type stands there (`kotlin.Comparator.compare(#,#)` finds a compare of Any?).
  static bool sameSignature(StringRef want, StringRef have) {
    size_t i = 0, j = 0;
    while (i < want.size()) {
      if (want[i] == '#') {
        if (j < have.size() && have[j] == '#') { ++i, ++j; continue; }
        // one type: a name, with any <...> after it, and a trailing ?
        size_t t = j;
        while (j < have.size() && (llvm::isAlnum(have[j]) || have[j] == '_' || have[j] == '.' || have[j] == '?' || have[j] == '*')) ++j;
        int depth = 0;
        if (j < have.size() && have[j] == '<') do {
          depth += have[j] == '<'; depth -= have[j] == '>'; ++j;
        } while (j < have.size() && depth > 0);
        if (j == t) return false;
        if (j < have.size() && have[j] == '?') ++j;
        ++i;
        continue;
      }
      if (j >= have.size() || want[i] != have[j]) return false;
      ++i, ++j;
    }
    return j == have.size();
  }

  /// The function that is `signature` for a class: its own, or the nearest of its supertypes'.
  Callee resolveMethod(StringRef className, StringRef signature) const {
    if (auto it = sh.classes.find(className); it != sh.classes.end())
      for (const std::string &c : it->second.chain) {
        if (auto f = sh.callees.find((c + "." + signature).str()); f != sh.callees.end()) return f->second;
        std::string want = canonicalSignature(signature);
        for (auto &e : sh.callees) {
          StringRef name = e.first();
          if (name.starts_with(c + ".") && sameSignature(want, canonicalSignature(name.drop_front(c.size() + 1)))) return e.second;
        }
      }
    return {};
  }

  /// The classes that something of the Kotlin type `of` can be, each with its `signature`; those that have none are let go,
  /// and named when there is a `lacking` to name them in.
  Table implementations(StringRef of, StringRef signature, std::string *lacking = nullptr) const {
    Table table;
    for (auto &e : sh.classes) {
      const ClassInfo &ci = e.second;
      if (!ci.concrete || (of != "kotlin.Any" && ci.name != of.str() && !llvm::is_contained(ci.ancestors, of.str()))) continue;
      if (Callee c = resolveMethod(ci.name, signature); c.fn) table.push_back({ci.id, c});
      else if (lacking) *lacking = ci.name;
    }
    llvm::sort(table, [](const auto &x, const auto &y) { return x.first < y.first; });
    return table;
  }

  /// The one function that a call by class id comes to when every class has the same.
  static bool oneFunction(const Table &t) {
    return !t.empty() && llvm::all_of(t, [&](const auto &e) { return func::FuncOp(e.second.fn) == func::FuncOp(t[0].second.fn); });
  }

  /// A function that hands its arguments to the function of its first one's class.  `other` is the runtime's function for a
  /// null and for an object of no class of the table; without one neither can come, and it traps.  Calls that choose
  /// between the same functions share one.
  func::FuncOp dispatcher(const Table &table, StringRef what, TypeRange ins, Type result, StringRef other, Location loc) {
    std::string choice = (what + (result == ptr() ? " of a reference" : "")).str();
    for (auto &[id, c] : table) choice += (" " + Twine(id) + ":" + func::FuncOp(c.fn).getSymName()).str();
    auto [known, added] = sh.dispatchers.try_emplace(choice);
    if (!added) return known->second;
    func::FuncOp f = known->second =
        make("__kir_" + what + "_" + Twine(sh.dispatchers.size() - 1), ins, result ? TypeRange{result} : TypeRange{}, loc);
    Block *entry = f.addEntryBlock();
    Lowering d(sh, f);
    d.b.setInsertionPointToEnd(entry);
    Block *none = d.block(), *some = d.block();
    Value self = entry->getArgument(0);
    d.b.create<cf::CondBranchOp>(loc, d.isNull(self, loc), none, ValueRange{}, some, ValueRange{});
    SmallVector<int32_t> ids;
    SmallVector<Block *> targets;
    for (auto &[id, c] : table) {
      ids.push_back(int32_t(id));
      targets.push_back(d.block());
      d.b.setInsertionPointToEnd(targets.back());
      Callee callee = c;
      auto r = func::CallOp::create(d.b, loc, callee.fn.getSymName(), callee.fn.getFunctionType().getResults(), entry->getArguments());
      if (!result) { d.b.create<func::ReturnOp>(loc); continue; }
      Value x = r.getNumResults() ? d.coerce(r.getResult(0), result, callee.kotlin ? kotlinType(callee.kotlin.getResult(0)) : "", loc) : d.unitObject(loc);
      d.b.create<func::ReturnOp>(loc, x);
    }
    d.b.setInsertionPointToEnd(some);
    Value id = d.b.create<LLVM::LoadOp>(loc, d.b.getI32Type(), self);
    d.b.create<cf::SwitchOp>(loc, id, none, ValueRange{}, ArrayRef<int32_t>(ids), BlockRange(targets), SmallVector<ValueRange>(targets.size()));
    d.b.setInsertionPointToEnd(none);
    if (other.empty()) {
      LLVM::Trap::create(d.b, loc);
      d.b.create<LLVM::UnreachableOp>(loc);
    } else {
      Value x = d.call(other, result, entry->getArguments(), loc);
      d.b.create<func::ReturnOp>(loc, result ? ValueRange{x} : ValueRange{});
    }
    return f;
  }

  /// A member call on a class of the module: the one function that every class its receiver can be has, or a dispatcher.
  /// `target` is none when it is not a member call of the module's.
  bool resolveMember(StringRef n, ArrayRef<Value> a, Callee &target, Location loc) {
    target = {};
    size_t open = n.find('(');
    auto [owner, method] = n.substr(0, open).rsplit('.');
    if (a.empty() || a[0].getType() != ptr()) return true;
    std::string lacking;
    bool ours = sh.classes.contains(owner);
    Table table = implementations(owner, (method + n.substr(open)).str(), ours ? &lacking : nullptr);
    if (ours && !lacking.empty()) return fail("no lowered implementation of " + n + " for " + lacking);
    if (table.empty()) return true;
    target = table[0].second;
    if (oneFunction(table)) return true;
    // each answers as its own result has it: one type for all, or a reference
    SmallVector<Type> ins = llvm::to_vector(ValueRange(a).getTypes());
    if (target.coroutine) ins.append(2, ptr());
    auto resultOf = [](Callee c) { auto r = c.fn.getFunctionType().getResults(); return r.empty() ? Type() : r[0]; };
    Type result = resultOf(target);
    for (auto &[id, c] : table) {
      Callee callee = c;
      if (callee.coroutine != target.coroutine) return fail("implementations of " + n + " that suspend and that do not");
      if (callee.fn.getFunctionType().getInputs() != ArrayRef<Type>(ins)) return fail("implementations of " + n + " on other types");
      if (resultOf(callee) != result) result = ptr();
    }
    target.fn = dispatcher(table, "dispatch", ins, result, "", loc);
    if (result == ptr()) target.kotlin = {};
    return true;
  }

  /// Kotlin's == on two references: the runtime's, or an equals(Any?) of the module's where the left can have one.
  Value equalsCall(Value left, Value right, StringRef leftType, Location loc) {
    Table table = implementations(baseName(leftType), "equals(kotlin.Any?)");
    if (table.empty()) return call("__kir_eq", b.getI1Type(), {left, right}, loc);
    return func::CallOp::create(b, loc, dispatcher(table, "equals", {ptr(), ptr()}, b.getI1Type(), "__kir_eq", loc), ValueRange{left, right}).getResult(0);
  }

  /// A value as a String: a number's digits, a Boolean, a Char, a String itself, and what else it is by its toString(): a
  /// class's of the module, an enum's name, or the runtime's.  Null for a Float or a Double, whose text is not written yet.
  Value asString(Value x, StringRef kt, Location loc) {
    Type t = x.getType();
    StringRef name = baseName(kt).split('<').first; // a List<String> is a List
    if (isa<FloatType>(t)) return {};
    if (t.isInteger(1)) return call("__kir_bool_to_str", ptr(), x, loc);
    if (name == "kotlin.Char" && t.isInteger(16)) return call("__kir_char_to_str", ptr(), x, loc);
    if (t.isInteger(32)) return call("__kir_int_to_str", ptr(), x, loc);
    if (t != ptr()) {
      if (!t.isInteger(64)) x = arith::ExtSIOp::create(b, loc, b.getI64Type(), x);
      return call("__kir_long_to_str", ptr(), x, loc);
    }
    if (kt == "kotlin.String") return x;
    Table table = implementations(name, "toString()");
    for (auto &e : sh.classes) // an enum that has none is its name
      if (const ClassInfo &ci = e.second; ci.concrete && ci.enumClass && !resolveMethod(ci.name, "toString()").fn &&
                                          (name == "kotlin.Any" || ci.name == name.str() || llvm::is_contained(ci.ancestors, name.str())))
        table.push_back({ci.id, Callee{sh.library.lookup("kotlin.Enum.<get-name>()"), {}, false}});
    for (auto &e : sh.classes) // an exception that has none is its name and message
      if (const ClassInfo &ci = e.second; ci.concrete && moduleThrowable(ci.name) && !resolveMethod(ci.name, "toString()").fn &&
                                          (name == "kotlin.Any" || ci.name == name.str() || llvm::is_contained(ci.ancestors, name.str()) || !classesOf(name).empty()))
        table.push_back({ci.id, Callee{sh.library.lookup("kotlin.Throwable.toString()"), {}, false}});
    if (table.empty()) return call("__kir_to_str", ptr(), x, loc);
    llvm::sort(table, [](const auto &p, const auto &q) { return p.first < q.first; });
    // a type that is no other's and is not null has one toString
    if (!kt.ends_with('?') && name != "kotlin.Any" && oneFunction(table)) return call(table[0].second.fn.getSymName(), ptr(), x, loc);
    return func::CallOp::create(b, loc, dispatcher(table, "tostring", ptr(), ptr(), "__kir_to_str", loc), ValueRange{x}).getResult(0);
  }

  //===- calls ----------------------------------------------------------------===//

  /// Arguments as the callee's lowered types; false when one cannot be.
  bool coerceArgs(SmallVectorImpl<Value> &args, ArrayRef<StringRef> kts, TypeRange to, Location loc, StringRef what) {
    if (to.size() != args.size()) return fail("a call of " + what + " with the wrong number of arguments");
    for (auto [i, t] : llvm::enumerate(to))
      if (Value y = coerce(args[i], t, kts[i], loc)) args[i] = y;
      else return fail("a call of " + what + " on another type");
    return true;
  }

  /// Whether an op's value is what the function answers, with nothing left to do after it: a return takes it, or a when that
  /// is in that place itself.
  static bool inTail(Operation *op) {
    for (Operation *next = op->getNextNode(); next; next = next->getNextNode()) {
      if (auto c = dyn_cast<kir::ConstOp>(next); c && unit(c.getType())) continue;
      if (!isa<kir::ReturnOp, kir::YieldOp>(next) || next->getNumOperands() != 1) return false;
      Value given = next->getOperand(0);
      if (given != op->getResult(0) && !unit(given.getType())) return false;
      if (isa<kir::ReturnOp>(next)) return true;
      break;
    }
    auto branch = dyn_cast<kir::BranchOp>(op->getParentOp());
    return branch && op->getParentRegion() == &branch.getThen() && inTail(branch->getParentOp());
  }

  /// A call's kir result: the lowered one, as the caller's type.  Where the caller has a reference, a function of Unit gives
  /// its object and one of Nothing, which does not come back, a null.
  bool mapResult(kir::CallOp call, Value result, StringRef kt, Location loc) {
    Type rt = ty(call.getResult().getType());
    if (!rt) return true;
    Value r = result ? coerce(result, rt, kt, loc) : rt != ptr() ? Value() : kt == "kotlin.Unit" ? unitObject(loc) : nullPtr(loc);
    if (!r) return fail("a call of " + call.getCallee() + " with a result of another type");
    map.map(call.getResult(), r);
    return true;
  }

  /// Call a function of the module or of the runtime, and look at what it threw.
  bool callTo(kir::CallOp call, Callee f, ArrayRef<Value> a, ArrayRef<StringRef> kts) {
    Location loc = call.getLoc();
    StringRef n = call.getCallee();
    FunctionType ft = f.fn.getFunctionType();
    SmallVector<Value> args(a);
    if (!coerceArgs(args, kts, ft.getInputs().drop_back(f.coroutine ? 2 : 0), loc, n)) return false;
    if (f.coroutine) return callCoroutine(call, f, args);
    auto c = func::CallOp::create(b, loc, f.fn.getSymName(), ft.getResults(), args);
    checkException(loc);
    return mapResult(call, c.getNumResults() ? c.getResult(0) : Value(), f.kotlin ? kotlinType(f.kotlin.getResult(0)) : "", loc);
  }

  /// A call of a coroutine: the arguments, then this coroutine's continuation and context; suspends here when it does, and
  /// gives the result slot after it resumes.
  bool callCoroutine(kir::CallOp call, Callee f, SmallVectorImpl<Value> &args) {
    return awaitCall(call, [&](Value cont) {
      args.push_back(cont);
      args.push_back(coroutineContext);
      return func::CallOp::create(b, call.getLoc(), f.fn, args).getResult(0);
    });
  }
  bool awaitCall(kir::CallOp call, llvm::function_ref<Value(Value)> run) {
    Location loc = call.getLoc();
    if (!coroutine || !coroHandle) return fail("a suspend call outside a coroutine: " + call.getCallee());
    Value slot = entrySlot(ptr(), loc);
    Value cont = this->call("__kir_cont_new", ptr(), {coroHandle, slot}, loc);
    Value r = run(cont);
    checkException(loc);
    Value isSuspended = b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, r, suspendedValue(loc));
    Block *goSuspend = block(), *sync = block(), *after = block();
    b.create<cf::CondBranchOp>(loc, isSuspended, goSuspend, ValueRange{}, sync, ValueRange{});
    b.setInsertionPointToEnd(sync);
    b.create<LLVM::StoreOp>(loc, r, slot);
    b.create<cf::BranchOp>(loc, after);
    b.setInsertionPointToEnd(goSuspend);
    suspendHere(loc, after, cont);
    b.setInsertionPointToEnd(after);
    return resumedWith(call, slot, loc);
  }

  /// The entry of a suspend function value called: the closure, its arguments, a completion and a context, all references.
  Value enter(ArrayRef<Value> a, Value completion, Value context, Location loc) {
    SmallVector<Value> args{b.create<LLVM::LoadOp>(loc, ptr(), at(a[0], 8, loc))};
    llvm::append_range(args, a);
    args.append({completion, context});
    SmallVector<Type> refs(args.size() - 1, ptr());
    return LLVM::CallOp::create(b, loc, LLVM::LLVMFunctionType::get(ptr(), refs), args).getResult();
  }

  static bool isSuspend(StringRef type) { return baseName(type).starts_with("kotlin.coroutines.SuspendFunction"); }

  /// Whether a lambda is lowered where it stands rather than as a value: a suspendCoroutine block.
  static bool isInlineBlock(kir::LambdaOp lam) {
    Value res = lam.getResult();
    if (!res.hasOneUse()) return false;
    auto call = dyn_cast<kir::CallOp>(*res.getUsers().begin());
    if (!call) return false;
    StringRef n = call.getCallee();
    return n.starts_with("kotlin.coroutines.suspendCoroutine(") ||
           n.starts_with("kotlin.coroutines.suspendCoroutineUninterceptedOrReturn(");
  }

  /// A lambda as a value: its body lifted to a function of the closure and its parameters, the entry by which whatever holds
  /// it calls it (the runtime's file says how), and the closure.
  bool liftLambda(kir::LambdaOp lam, Location loc) {
    SmallVector<Value> caps = capturesOf(lam), held;
    for (Value cap : caps)
      if (Value x = v(cap)) held.push_back(x);
      else return fail("a lambda's capture outside the core");
    // and the jumps of the functions that something in it returns from
    StringRef label = lam.getLabel().value_or("");
    llvm::SetVector<StringRef> left;
    lam.getBody().walk([&](kir::ReturnOp r) { if (auto t = r.getTarget(); t && *t != label) left.insert(*t); });
    lam.getBody().walk([&](kir::LambdaOp inner) { left.remove(inner.getLabel().value_or("")); });
    for (StringRef name : left)
      if (Value jump = jumps.lookup(name)) held.push_back(jump);
      else return fail("a return from " + name + " in a block that is lowered in place");
    unsigned number = sh.lambdas++, id = sh.nextClassId++;
    Block &params = lam.getBody().front();
    SmallVector<Type> ins{ptr()};
    for (BlockArgument p : params.getArguments()) {
      Type pt = ty(p.getType());
      if (!pt) { // a Unit parameter is carried as the unit object a caller (a Function1.invoke) passes
        if (baseName(kotlinType(p.getType())) != "kotlin.Unit") return fail("a lambda parameter outside the core");
        pt = ptr();
      }
      ins.push_back(pt);
    }
    Type kotlinResult = lam.getFunctionType().getResult(0), result = ty(kotlinResult);
    bool suspends = isSuspend(kotlinType(lam.getResult()));
    if (suspends) {
      ins.append(2, ptr());
      result = ptr();
    }
    func::FuncOp lifted = make("__kir_lambda_" + Twine(number), ins, result ? TypeRange{result} : TypeRange{}, loc);
    Block *entry = lifted.addEntryBlock();
    Lowering ll(sh, lifted);
    ll.b.setInsertionPointToEnd(entry);
    for (auto [i, cap] : llvm::enumerate(caps))
      ll.map.map(cap, ll.b.create<LLVM::LoadOp>(loc, held[i].getType(), ll.at(entry->getArgument(0), 16 + 8 * int(i), loc)));
    for (auto [i, name] : llvm::enumerate(left))
      ll.jumps[name] = ll.b.create<LLVM::LoadOp>(loc, ptr(), ll.at(entry->getArgument(0), 16 + 8 * int(caps.size() + i), loc));
    for (auto [i, p] : llvm::enumerate(params.getArguments())) ll.map.map(p, entry->getArgument(1 + i));
    ll.self = label;
    if (suspends && maySuspendIn(lam, sh.coroutines, /*lambdas=*/false)) {
      lifted->setAttr("llvm.passthrough", b.getArrayAttr({b.getStringAttr("presplitcoroutine")}));
      ll.coroutine = true;
      ll.completion = entry->getArgument(entry->getNumArguments() - 2);
      ll.coroutineContext = entry->getArgument(entry->getNumArguments() - 1);
      ll.beginCoroutine(loc);
    }
    if (!ll.body(lam.getBody(), loc)) return fail("the lambda: " + ll.why);
    // the entry: the lambda itself when it takes and gives references alone
    func::FuncOp door = lifted;
    SmallVector<Type> refs(ins.size(), ptr());
    if (result != ptr() || ins != refs) {
      door = make("__kir_entry_" + Twine(number), refs, ptr(), loc);
      Block *in = door.addEntryBlock();
      Lowering d(sh, door);
      d.b.setInsertionPointToEnd(in);
      SmallVector<Value> args;
      for (auto [x, t] : llvm::zip(in->getArguments(), ins)) args.push_back(d.coerce(x, t, "", loc));
      auto c = d.b.create<func::CallOp>(loc, lifted, args);
      d.b.create<func::ReturnOp>(loc, result ? d.coerce(c.getResult(0), ptr(), kotlinType(kotlinResult), loc) : d.unitObject(loc));
    }
    Value obj = call("__kir_instance", ptr(), {int32(id, loc), int64(16 + 8 * held.size(), loc)}, loc);
    Value address = func::ConstantOp::create(b, loc, door.getFunctionType(), door.getSymName());
    b.create<LLVM::StoreOp>(loc, UnrealizedConversionCastOp::create(b, loc, ptr(), address).getResult(0), at(obj, 8, loc));
    for (auto [i, x] : llvm::enumerate(held)) b.create<LLVM::StoreOp>(loc, x, at(obj, 16 + 8 * int(i), loc));
    map.map(lam.getResult(), obj);
    return true;
  }

  /// A function's body, after what its entry block holds already.
  bool body(Region &r, Location loc) {
    bool left = false; // whether a lambda in it, with a frame of its own, returns from it
    r.walk([&](kir::ReturnOp ret) {
      auto from = frameOf(ret);
      left |= !self.empty() && ret.getTarget() == self && from && from.getOperation() != r.getParentOp();
    });
    if (left) {
      Value jump = jumps[self] = b.create<LLVM::AllocaOp>(loc, ptr(), b.getI64Type(), int64(4, loc));
      b.create<LLVM::StoreOp>(loc, int32(0x40000010, loc), jump);
      b.create<LLVM::StoreOp>(loc, stringConstant(loc, ""), at(jump, 24, loc));
    }
    Block *first = block();
    b.create<cf::BranchOp>(loc, first);
    b.setInsertionPointToEnd(first);
    Value unused;
    if (!region(r, unused)) return false;
    if (!ended()) b.create<LLVM::UnreachableOp>(loc);
    return true;
  }

  //===- exceptions -----------------------------------------------------------===//

  /// The address of the runtime's @__kir_exception, read in the entry block so that it dominates every block.
  Value exceptionGlobal(Location loc) {
    if (!exceptionAddr) {
      OpBuilder::InsertionGuard g(b);
      b.setInsertionPointToStart(&fn.getBody().front());
      exceptionAddr = b.create<LLVM::AddressOfOp>(loc, ptr(), FlatSymbolRefAttr::get(b.getContext(), "__kir_exception"));
    }
    return exceptionAddr;
  }
  /// Where an exception goes from here: the try we are in, or out of the function.
  Block *thrown(Location loc) { return exceptionTarget ? exceptionTarget : getExceptionExit(loc); }

  /// After a call: what it threw goes there.
  void checkException(Location loc) {
    Value e = b.create<LLVM::LoadOp>(loc, ptr(), exceptionGlobal(loc));
    Block *on = block();
    b.create<cf::CondBranchOp>(loc, isNull(e, loc), on, ValueRange{}, thrown(loc), ValueRange{});
    b.setInsertionPointToEnd(on);
  }

  /// A class of the runtime's exceptions and all it extends, each between colons; empty for one the runtime does not know.
  static std::string classesOf(StringRef name) {
    if (name == "kotlin.Throwable") name = "java.lang.Throwable"; // one class, of two names
    if (name != "java.lang.Throwable" && throwableAbove(name).empty()) return {};
    std::string all = ":";
    for (StringRef c = name; !c.empty(); c = throwableAbove(c)) all += (c + ":").str();
    return all + "kotlin.Throwable:";
  }
  /// Whether a class of the module extends a runtime Throwable (its chain reaches java.lang.Exception or another).
  bool moduleThrowable(StringRef n) const {
    auto it = sh.classes.find(n);
    if (it == sh.classes.end()) return false;
    for (const std::string &c : it->second.chain)
      if (c != n.str() && (c == "java.lang.Throwable" || c == "kotlin.Throwable" || !throwableAbove(c).empty())) return true;
    return false;
  }
  /// The classes string of a module class that extends a runtime Throwable: its own name, its module superclasses, then
  /// the runtime ones above them, each between colons, as __kir_exception_matches reads them.
  std::string throwClassesOf(StringRef n) const {
    std::string all = ":";
    for (const std::string &c : sh.classes.find(n)->second.chain) {
      if (sh.classes.contains(c)) { all += c + ":"; continue; }
      if (c == "java.lang.Throwable" || !throwableAbove(c).empty())
        for (StringRef t = c; !t.empty(); t = throwableAbove(t)) all += (t + ":").str();
      break;
    }
    return all + "kotlin.Throwable:";
  }
  /// What the constructor of java.lang.Throwable does to an instance of a class of the module: its record, a runtime exception
  /// of its class's name, the message and all that it is, is at 8.  The class is the instance's, not the constructor's.
  func::FuncOp throwableInit(Location loc) {
    auto [known, added] = sh.dispatchers.try_emplace("throwable");
    if (!added) return known->second;
    func::FuncOp f = known->second = make("__kir_throwable_init", {ptr(), ptr()}, {}, loc);
    Block *entry = f.addEntryBlock();
    Lowering d(sh, f);
    SmallVector<int32_t> ids;
    SmallVector<Block *> targets;
    for (auto &e : sh.classes) {
      const ClassInfo &ci = e.second;
      if (!ci.concrete || !moduleThrowable(ci.name)) continue;
      ids.push_back(int32_t(ci.id));
      targets.push_back(d.block());
      d.b.setInsertionPointToEnd(targets.back());
      Value record = d.call("__kir_make_exception", ptr(), {d.stringConstant(loc, ci.name), entry->getArgument(1), d.stringConstant(loc, throwClassesOf(ci.name))}, loc);
      d.b.create<LLVM::StoreOp>(loc, record, d.at(entry->getArgument(0), 8, loc));
      d.b.create<func::ReturnOp>(loc);
    }
    Block *none = d.block();
    d.b.setInsertionPointToEnd(none);
    d.b.create<func::ReturnOp>(loc);
    d.b.setInsertionPointToEnd(entry);
    Value id = d.b.create<LLVM::LoadOp>(loc, d.b.getI32Type(), entry->getArgument(0));
    d.b.create<cf::SwitchOp>(loc, id, none, ValueRange{}, ArrayRef<int32_t>(ids), BlockRange(targets), SmallVector<ValueRange>(targets.size()));
    return f;
  }

  /// Throw a runtime exception where `ok` does not hold; its message is made there.
  void guard(Value ok, StringRef name, llvm::function_ref<Value()> message, Location loc) {
    Block *bad = block(), *on = block();
    b.create<cf::CondBranchOp>(loc, ok, on, ValueRange{}, bad, ValueRange{});
    b.setInsertionPointToEnd(bad);
    Value said = message();
    call("__kir_throw", {}, {stringConstant(loc, name), said, stringConstant(loc, classesOf(name))}, loc);
    b.create<cf::BranchOp>(loc, thrown(loc));
    b.setInsertionPointToEnd(on);
  }

  /// The block an exception leaves this function from: a coroutine resumes its completion, @main prints what was not
  /// caught, and any other function returns the zero of its result type.
  Block *getExceptionExit(Location loc) {
    if (exceptionExit) return exceptionExit;
    exceptionExit = block();
    OpBuilder::InsertionGuard guard(b);
    b.setInsertionPointToEnd(exceptionExit);
    if (Value jump = jumps.lookup(self)) { // a return from here that a lambda made
      Block *mine = block(), *thrown = block();
      Value is = LLVM::ICmpOp::create(b, loc, LLVM::ICmpPredicate::eq, b.create<LLVM::LoadOp>(loc, ptr(), exceptionGlobal(loc)), jump);
      b.create<cf::CondBranchOp>(loc, is, mine, ValueRange{}, thrown, ValueRange{});
      b.setInsertionPointToEnd(mine);
      b.create<LLVM::StoreOp>(loc, nullPtr(loc), exceptionGlobal(loc));
      Value x = b.create<LLVM::LoadOp>(loc, ptr(), at(jump, 16, loc));
      auto results = fn.getFunctionType().getResults();
      if (coroutine) coroutineReturn(loc, x);
      else b.create<func::ReturnOp>(loc, results.empty() ? ValueRange{} : ValueRange{coerce(x, results[0], "", loc)});
      b.setInsertionPointToEnd(thrown);
    }
    if (coroutine) {
      coroutineReturn(loc, Value());
      return exceptionExit;
    }
    if (entry) {
      call("__kir_uncaught", {}, {}, loc);
      call("exit", {}, int32(1, loc), loc);
    }
    if (fn.getFunctionType().getNumResults() == 1) {
      Type t = fn.getFunctionType().getResult(0);
      Value z = t == ptr() ? nullPtr(loc) : Value(b.create<arith::ConstantOp>(loc, b.getZeroAttr(t)));
      b.create<func::ReturnOp>(loc, z);
    } else b.create<func::ReturnOp>(loc);
    return exceptionExit;
  }

  /// Run the finallies that a jump out of all but the outermost `keep` of them leaves, the innermost first.
  bool leave(size_t keep) {
    auto held = finallies;
    Block *target = exceptionTarget;
    bool ok = true;
    while (ok && finallies.size() > keep) {
      auto [last, outside] = finallies.pop_back_val();
      exceptionTarget = outside;
      Value unused;
      ok = region(*last, unused);
      reopen();
    }
    finallies = held;
    exceptionTarget = target;
    return ok;
  }

  /// kir.try: the body runs with the catches as its exception target; a catch whose type matches clears the exception,
  /// binds kir.catch_param and runs.  A finally region runs after the body or a catch, also when an exception is
  /// pending: the pending exception is stashed while it runs, and restored (or replaced by what finally threw) after.
  bool lowerTry(kir::TryOp tr) {
    Location loc = tr.getLoc();
    if (tr.getFinally().size() > 1) return fail("a try with more than one finally region");
    bool hasFinally = tr.getFinally().size() == 1;
    StringRef kt = baseName(kotlinType(tr.getResult()));
    Type rt = kt == "kotlin.Nothing" ? Type() : ty(tr.getResult().getType());
    Value resultSlot = rt ? slot(rt, loc) : Value();
    Block *catchStart = block(), *finallyStart = hasFinally ? block() : nullptr, *after = block();
    Block *outside = exceptionTarget, *normal = hasFinally ? finallyStart : after;
    if (hasFinally) finallies.push_back({&tr.getFinally().front(), outside});
    exceptionTarget = catchStart;
    Value yielded;
    if (!region(tr.getBody(), yielded) || !give(yielded, resultSlot, rt, normal, loc)) return false;
    // at the catch blocks: load the exception once and test each catch type in order; what a catch throws is not theirs
    exceptionTarget = hasFinally ? finallyStart : outside;
    b.setInsertionPointToEnd(catchStart);
    Value excAddr = exceptionGlobal(loc);
    Value exc = b.create<LLVM::LoadOp>(loc, ptr(), excAddr);
    if (!tr.getCatches().empty())
      for (kir::CatchOp co : tr.getCatches().front().getOps<kir::CatchOp>()) {
        Value matched = call("__kir_exception_matches", b.getI1Type(), {exc, stringConstant(loc, (":" + baseName(co.getType()) + ":").str())}, loc);
        Block *handler = block(), *next = block();
        b.create<cf::CondBranchOp>(loc, matched, handler, ValueRange{}, next, ValueRange{});
        b.setInsertionPointToEnd(handler);
        b.create<LLVM::StoreOp>(loc, nullPtr(loc), excAddr);
        Value outer = currentException;
        currentException = exc;
        Value caught;
        if (!region(co.getBody(), caught) || !give(caught, resultSlot, rt, normal, loc)) return false;
        currentException = outer;
        b.setInsertionPointToEnd(next);
      }
    // no catch matched: the exception stays pending; run finally, then propagate
    b.create<cf::BranchOp>(loc, thrown(loc));
    if (hasFinally) {
      finallies.pop_back();
      exceptionTarget = outside;
      b.setInsertionPointToEnd(finallyStart);
      Value pending = b.create<LLVM::LoadOp>(loc, ptr(), excAddr);
      b.create<LLVM::StoreOp>(loc, nullPtr(loc), excAddr);
      Value unused;
      if (!region(tr.getFinally().front(), unused)) return false;
      if (!ended()) { // what it threw itself has gone already: after each call and throw of its own
        Block *again = block();
        b.create<cf::CondBranchOp>(loc, isNull(pending, loc), after, ValueRange{}, again, ValueRange{});
        b.setInsertionPointToEnd(again);
        b.create<LLVM::StoreOp>(loc, pending, excAddr);
        b.create<cf::BranchOp>(loc, thrown(loc));
      }
    }
    exceptionTarget = outside;
    b.setInsertionPointToEnd(after);
    if (after->hasNoPredecessors()) b.create<LLVM::UnreachableOp>(loc);
    else if (rt) map.map(tr.getResult(), load(resultSlot, rt, loc));
    return true;
  }

  /// The address of an array's element, past either end of which the JVM throws.
  Value elementAt(Value array, Value index, Type element, Location loc) {
    Value n = b.create<LLVM::LoadOp>(loc, b.getI32Type(), at(array, 4, loc));
    Block *bad = block(), *on = block();
    b.create<cf::CondBranchOp>(loc, arith::CmpIOp::create(b, loc, arith::CmpIPredicate::ult, index, n), on, ValueRange{}, bad, ValueRange{});
    b.setInsertionPointToEnd(bad);
    call("__kir_throw_index", {}, {index, n}, loc);
    b.create<cf::BranchOp>(loc, thrown(loc));
    b.setInsertionPointToEnd(on);
    return LLVM::GEPOp::create(b, loc, ptr(), element, at(array, 8, loc), ArrayRef<LLVM::GEPArg>{index});
  }

  /// kir.return of `value` (null for Unit), its finallies run first.
  bool lowerReturn(kir::ReturnOp r) {
    Location loc = r.getLoc();
    if (r.getValues().size() != 1) return fail("a return of no value");
    for (InPlace from : llvm::reverse(inPlace)) // of a lambda that is lowered in place here
      if (!r.getTarget() || *r.getTarget() == from.label) {
        Value x = from.slot ? as(r.getValues()[0], from.type, loc) : Value();
        if (from.slot && !x) return fail("a return of another type than the lambda's");
        if (x) store(from.slot, x, loc);
        if (!leave(from.finallies)) return false;
        b.create<cf::BranchOp>(loc, from.exit);
        return true;
      }
    if (r.getTarget() && r.getTarget() != self) { // out of a function around this lambda
      Value jump = jumps.lookup(*r.getTarget()), x = as(r.getValues()[0], ptr(), loc);
      if (!jump || !x) return fail("a return from " + *r.getTarget() + " in a block that is lowered in place");
      if (!leave(0)) return false;
      b.create<LLVM::StoreOp>(loc, x, at(jump, 16, loc));
      b.create<LLVM::StoreOp>(loc, jump, exceptionGlobal(loc));
      b.create<cf::BranchOp>(loc, getExceptionExit(loc));
      return true;
    }
    Type t = coroutine ? ptr() : fn.getFunctionType().getNumResults() ? fn.getFunctionType().getResult(0) : Type();
    Value x;
    if (t)
      if (x = as(r.getValues()[0], t, loc); !x) return fail("a return of another type than the function's");
    if (!leave(0)) return false;
    if (coroutine) return coroutineReturn(loc, x);
    b.create<func::ReturnOp>(loc, x ? ValueRange{x} : ValueRange{});
    return true;
  }

  //===- the ops --------------------------------------------------------------===//

  bool lower(Operation &op) {
    Location loc = op.getLoc();
    if (auto c = dyn_cast<kir::ConstOp>(op)) {
      if (unit(c.getType())) return true;
      Type t = ty(c.getType());
      if (!t) return fail("a constant of " + kotlinType(c.getType()));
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
      Type t = held(c.getResult());
      Value init = t ? as(c.getInit(), t, loc) : Value();
      if (!init) return fail("a cell of another type");
      // one that a lambda or another function is given can outlive this frame
      auto home = frameOf(&op);
      bool shared = llvm::any_of(c.getResult().getUsers(), [&](Operation *u) {
        return !isa<kir::CellGetOp, kir::CellSetOp>(u) || frameOf(u) != home;
      });
      Value m = shared ? call("malloc", ptr(), int64(8, loc), loc) : slot(t, loc);
      store(m, init, loc);
      map.map(c.getResult(), m); return true;
    }
    if (auto g = dyn_cast<kir::CellGetOp>(op)) {
      if (!v(g.getCell())) return fail("a cell outside the core");
      Type t = ty(g.getType());
      if (!t) return fail("a cell of another type");
      map.map(g.getResult(), load(v(g.getCell()), t, loc)); return true;
    }
    if (auto s = dyn_cast<kir::CellSetOp>(op)) {
      Value x = v(s.getCell()) ? as(s.getValue(), held(s.getCell()), loc) : Value();
      if (!x) return fail("a write of another type into a cell");
      store(v(s.getCell()), x, loc); return true;
    }
    if (auto call = dyn_cast<kir::CallOp>(op)) return lowerCall(call);
    if (auto fr = dyn_cast<kir::FuncRefOp>(op)) return lowerFuncRef(fr);
    if (auto r = dyn_cast<kir::ReturnOp>(op)) return lowerReturn(r);
    if (auto g = dyn_cast<kir::GetStaticOp>(op)) {
      const StaticInfo *info = nullptr;
      if (!staticOf(loc, g.getField(), info)) return false;
      map.map(g.getResult(), b.create<LLVM::LoadOp>(loc, info->type, staticAddress(g.getField(), loc)));
      return true;
    }
    if (auto s = dyn_cast<kir::SetStaticOp>(op)) {
      const StaticInfo *info = nullptr;
      if (!staticOf(loc, s.getField(), info)) return false;
      Value x = as(s.getValue(), info->type, loc);
      if (!x) return fail("a static write of a value outside the core");
      b.create<LLVM::StoreOp>(loc, x, staticAddress(s.getField(), loc));
      return true;
    }
    if (auto va = dyn_cast<kir::VarargOp>(op)) {
      StringRef array = kotlinType(va.getResult());
      Type element = elementOf(array);
      if (!element) return fail("a vararg of " + array);
      Value buf = call("__kir_new_array", ptr(), {int32(va.getElements().size(), loc), int32(runtimeId(array), loc)}, loc);
      for (auto [i, e] : llvm::enumerate(va.getElements())) {
        Value x = as(e, element, loc);
        if (!x) return fail("a vararg of a value outside the core");
        b.create<LLVM::StoreOp>(loc, x, LLVM::GEPOp::create(b, loc, ptr(), element, at(buf, 8, loc), ArrayRef<LLVM::GEPArg>{int32_t(i)}));
      }
      map.map(va.getResult(), buf);
      return true;
    }
    if (auto sc = dyn_cast<kir::StringConcatOp>(op)) {
      Value acc;
      for (Value part : sc.getParts()) {
        Value text = unit(part.getType()) ? stringConstant(loc, "kotlin.Unit") : v(part) ? asString(v(part), kotlinType(part), loc) : Value();
        if (!text) return fail("a string_concat of " + kotlinType(part));
        checkException(loc);
        acc = acc ? call("__kir_str_concat", ptr(), {acc, text}, loc) : text;
      }
      if (!acc) return fail("a string_concat of no parts");
      map.map(sc.getResult(), acc);
      return true;
    }
    if (auto t = dyn_cast<kir::TypeOp>(op)) {
      Value x = v(t.getOperand());
      StringRef kind = t.getKind(), type = t.getOperandType();
      if (kind == "IMPLICIT_COERCION_TO_UNIT") return true; // the value is discarded; Unit has no lowered value
      if (!x) return fail("a type_op on a value outside the core");
      if (kind == "INSTANCEOF" || kind == "NOT_INSTANCEOF" || kind == "SAFE_CAST") {
        Value is = instanceof(coerce(x, ptr(), kotlinType(t.getOperand()), loc), type, loc);
        if (!is) return fail("an instanceof of a type the image does not name: " + type);
        if (kind == "SAFE_CAST") is = b.create<arith::SelectOp>(loc, is, x, nullPtr(loc));
        if (kind == "NOT_INSTANCEOF") is = arith::XOrIOp::create(b, loc, is, arith::ConstantOp::create(b, loc, b.getBoolAttr(true)));
        map.map(t.getResult(), is);
        return true;
      }
      if (kind != "IMPLICIT_CAST" && kind != "IMPLICIT_NOTNULL" && kind != "CAST") return fail("a type_op " + kind);
      if (kind == "CAST" && x.getType() == ptr())
        if (Value is = instanceof(x, type, loc)) { // a type the image does not name is not checked, as an erased one is not
          if (type.ends_with('?')) is = arith::OrIOp::create(b, loc, is, isNull(x, loc));
          guard(is, "java.lang.ClassCastException", [&] { return stringConstant(loc, ("not a " + type).str()); }, loc);
        }
      Value y = coerce(x, ty(t.getResult().getType()), kotlinType(t.getOperand()), loc);
      if (!y) return fail("a " + kind + " to " + type);
      map.map(t.getResult(), y);
      return true;
    }
    if (auto g = dyn_cast<kir::GetFieldOp>(op)) {
      Value recv = v(g.getReceiver());
      const auto *f = field(g.getField());
      if (!recv || !f) return fail("a field of a class not in the module: " + g.getField());
      Value x = coerce(b.create<LLVM::LoadOp>(loc, f->second, at(recv, f->first, loc)), ty(g.getResult().getType()), "", loc);
      if (!x) return fail("a field of another type: " + g.getField());
      map.map(g.getResult(), x); return true;
    }
    if (auto s = dyn_cast<kir::SetFieldOp>(op)) {
      Value recv = v(s.getReceiver());
      const auto *f = field(s.getField());
      if (!recv || !f) return fail("a field of a class not in the module: " + s.getField());
      Value x = as(s.getValue(), f->second, loc);
      if (!x) return fail("a write of another type into the field " + s.getField());
      b.create<LLVM::StoreOp>(loc, x, at(recv, f->first, loc)); return true;
    }
    if (auto o = dyn_cast<kir::ObjectOp>(op)) {
      StringRef name = o.getName();
      // the empty context is the null pointer
      if (name == "kotlin.coroutines.EmptyCoroutineContext" || name == "kotlin.Result.Companion") { map.map(o.getResult(), nullPtr(loc)); return true; }
      if (!sh.classes.count(name)) return fail("an object of a class not in the module: " + name);
      if (!sh.callees.contains((name + ".<init>()").str())) return fail("an object whose constructor stays kir: " + name);
      if (auto g = sh.clinitGuards.find(name); g != sh.clinitGuards.end()) {
        if (!sh.callees.contains((name + ".<clinit>()").str())) return fail("an object whose class initializer stays kir: " + name);
        call(g->second, {}, {}, loc);
      }
      sh.objects.insert(name);
      map.map(o.getResult(), call("__kir_object_" + ident(name), ptr(), {}, loc)); return true;
    }
    if (auto lam = dyn_cast<kir::LambdaOp>(op)) {
      if (isInlineBlock(lam) || isInlined(lam)) return true; // lowered where it is called
      return liftLambda(lam, loc);
    }
    if (auto th = dyn_cast<kir::ThrowOp>(op)) {
      Value x = v(th.getValue());
      if (!x) return fail("a throw of " + kotlinType(th.getValue()));
      b.create<LLVM::StoreOp>(loc, x, exceptionGlobal(loc));
      b.create<cf::BranchOp>(loc, thrown(loc));
      return true;
    }
    if (isa<kir::BreakOp, kir::ContinueOp>(op)) {
      auto depth = op.getAttrOfType<IntegerAttr>("depth");
      size_t inside = depth ? depth.getInt() : 0; // the loops inside the one it is of
      if (loops.size() <= inside) return fail("a jump of a loop around a lambda");
      Loop l = loops[loops.size() - 1 - inside];
      if (!leave(l.finallies)) return false;
      b.create<cf::BranchOp>(loc, isa<kir::BreakOp>(op) ? l.after : l.condition);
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
  /// A `for`'s calls of its iterator over an Int progression or an array; false in `done` for any other's.
  bool lowerFor(kir::CallOp call, bool &done) {
    auto said = call->getAttrOfType<StringAttr>("origin");
    StringRef origin = said ? said.getValue() : "";
    Location loc = call.getLoc();
    Type i32 = b.getI32Type();
    if (!origin.starts_with("FOR_LOOP_") || call.getArgs().size() != 1) return true;
    Value of = call.getArgs()[0];
    if (origin == "FOR_LOOP_ITERATOR") {
      Value x = v(of);
      StringRef type = baseName(kotlinType(of));
      if (!x) return fail("a for over a value outside the core");
      Counter c;
      c.next = slot(i32, loc);
      if (elementOf(type)) {
        c.array = x;
        c.last = this->call("__kir_len", i32, x, loc);
        store(c.next, int32(0, loc), loc);
      } else if (type == "kotlin.ranges.IntRange" || type == "kotlin.ranges.IntProgression" ||
                 type == "kotlin.ranges.CharRange" || type == "kotlin.ranges.CharProgression") {
        c.chars = type.ends_with("CharRange") || type.ends_with("CharProgression");
        Value first = this->call("__kir_first", i32, x, loc);
        c.last = this->call("__kir_last", i32, x, loc);
        c.step = this->call("__kir_step_of", i32, x, loc);
        c.more = slot(b.getI1Type(), loc);
        store(c.next, first, loc);
        auto compare = [&](arith::CmpIPredicate p, Value l, Value r) -> Value { return arith::CmpIOp::create(b, loc, p, l, r); };
        store(c.more, arith::SelectOp::create(b, loc, compare(arith::CmpIPredicate::sgt, c.step, int32(0, loc)), compare(arith::CmpIPredicate::sle, first, c.last),
                                              compare(arith::CmpIPredicate::sge, first, c.last)), loc);
        // a range that the runtime made for the loop alone has given all it holds
        if (auto made = of.getDefiningOp<kir::CallOp>(); made && of.hasOneUse() && sh.library.contains(made.getCallee())) this->call("free", {}, x, loc);
      } else return true;
      counters[call.getResult()] = c;
      return done = true;
    }
    auto it = counters.find(of);
    if (it == counters.end()) return true;
    Counter c = it->second;
    done = true;
    if (origin == "FOR_LOOP_HAS_NEXT") {
      Value more = c.array ? Value(arith::CmpIOp::create(b, loc, arith::CmpIPredicate::slt, load(c.next, i32, loc), c.last)) : load(c.more, b.getI1Type(), loc);
      map.map(call.getResult(), more);
      return true;
    }
    Value x = load(c.next, i32, loc);
    if (c.array) {
      Type element = elementOf(kotlinType(call.getArgs()[0].getDefiningOp<kir::CallOp>().getArgs()[0]));
      store(c.next, arith::AddIOp::create(b, loc, x, int32(1, loc)), loc);
      Value p = LLVM::GEPOp::create(b, loc, ptr(), element, at(c.array, 8, loc), ArrayRef<LLVM::GEPArg>{x});
      return mapResult(call, b.create<LLVM::LoadOp>(loc, element, p), "", loc);
    }
    // the last is not stepped past, so no counter overflows
    Value on = arith::CmpIOp::create(b, loc, arith::CmpIPredicate::ne, x, c.last);
    store(c.next, arith::SelectOp::create(b, loc, on, arith::AddIOp::create(b, loc, x, c.step), x), loc);
    store(c.more, on, loc);
    if (c.chars) x = b.create<arith::TruncIOp>(loc, b.getI16Type(), x);
    return mapResult(call, x, "", loc);
  }

  /// A call: what Kotlin's compiler does itself (the comparisons and operators of primitives, as the JVM computes them; a
  /// String made of parts; an array's elements), the coroutine machinery and the CCEK lookup, the constructors, members and
  /// functions of the module, a lambda by its entry, and the runtime's functions by their Kotlin names.  Integer arithmetic
  /// wraps, a shift count is taken modulo the width (ishl masks it), and a float to an integer is refused.
  /// kir.func_ref: a closure object whose entry at 8 is a thunk to the target function.  The thunk takes the closure and
  /// each argument boxed (references), unboxes them to the target's lowered types, calls it, and boxes what it gives.  The
  /// receiver, when the reference is bound to one, is captured at 16.
  bool lowerFuncRef(kir::FuncRefOp fr) {
    Location loc = fr.getLoc();
    StringRef target = fr.getTarget();
    auto it = sh.callees.find(target);
    if (it == sh.callees.end()) return fail("a function reference to " + target + ", which stays kir");
    Callee c = it->second;
    if (c.coroutine || isSuspend(kotlinType(fr.getResult()))) return fail("a reference to the suspend function " + target);
    FunctionType kt = c.kotlin;
    if (!kt || kt.getNumResults() != 1) return fail("a function reference to " + target + " that does not give one value");
    auto inputs = kt.getInputs();
    size_t nb = fr.getBound() ? 1 : 0;
    if (nb && inputs.size() < 1) return fail("a bound function reference to " + target + " that takes no receiver");
    unsigned number = sh.lambdas++, id = sh.nextClassId++;
    SmallVector<Type> ins{ptr()};
    SmallVector<StringRef> argKt;
    for (size_t i = nb; i < inputs.size(); ++i) {
      Type t = ty(inputs[i]);
      if (!t) return fail("a function reference to " + target + " with a parameter outside the core");
      ins.push_back(ptr()); // the entry is called boxed; the thunk unboxes
      argKt.push_back(kotlinType(inputs[i]));
    }
    func::FuncOp lifted = make("__kir_fref_" + Twine(number), ins, TypeRange{ptr()}, loc);
    Block *entry = lifted.addEntryBlock();
    Lowering ll(sh, lifted);
    ll.b.setInsertionPointToEnd(entry);
    SmallVector<Value> args;
    size_t slot = 1;
    if (nb) {
      StringRef bkt = kotlinType(fr.getBound());
      Value loaded = ll.b.create<LLVM::LoadOp>(loc, ptr(), ll.at(entry->getArgument(0), 16, loc));
      Value b = ll.coerce(loaded, ty(fr.getBound().getType()), bkt, loc);
      if (!b) return fail("a bound function reference to " + target + " whose receiver is outside the core");
      args.push_back(b);
    }
    for (size_t i = nb; i < inputs.size(); ++i) {
      Value x = ll.coerce(entry->getArgument(slot++), ty(inputs[i]), argKt[i - nb], loc);
      if (!x) return fail("a function reference to " + target + " whose argument does not coerce");
      args.push_back(x);
    }
    auto called = func::CallOp::create(ll.b, loc, c.fn, args);
    StringRef rkt = kotlinType(kt.getResult(0));
    Value out;
    if (rkt == "kotlin.Unit") out = ll.unitObject(loc);
    else {
      if (called.getNumResults() != 1) return fail("a function reference to " + target + " whose result count differs");
      out = ll.coerce(called.getResult(0), ptr(), rkt, loc);
    }
    if (!out) return fail("a function reference to " + target + " whose result does not coerce");
    ll.b.create<func::ReturnOp>(loc, out);
    Value obj = call("__kir_instance", ptr(), {int32(id, loc), int64(16 + 8 * int(nb), loc)}, loc);
    Value address = func::ConstantOp::create(b, loc, lifted.getFunctionType(), lifted.getSymName());
    b.create<LLVM::StoreOp>(loc, UnrealizedConversionCastOp::create(b, loc, ptr(), address).getResult(0), at(obj, 8, loc));
    if (nb) {
      Value bv = v(fr.getBound());
      if (!bv) return fail("a bound function reference whose receiver is outside the core");
      Value stored = coerce(bv, ptr(), kotlinType(fr.getBound()), loc);
      if (!stored) return fail("a bound function reference whose receiver does not box");
      b.create<LLVM::StoreOp>(loc, stored, at(obj, 16, loc));
    }
    map.map(fr.getResult(), obj);
    return true;
  }

  bool lowerCall(kir::CallOp call) {
    Location loc = call.getLoc();
    StringRef n = call.getCallee();
    auto head = n.substr(0, n.find('('));
    bool done = false;
    if (!lowerFor(call, done)) return false;
    if (done) return true;
    if (auto lam = inlined(call)) return lowerInlined(call, lam);
    // kotlin.coroutines.suspendCoroutine(block): the continuation of this suspension point, to the block
    if (n.starts_with("kotlin.coroutines.suspendCoroutine(") && call.getArgs().size() == 1)
      return lowerSuspendCoroutine(call);
    SmallVector<Value> a;
    SmallVector<StringRef> kts;
    for (Value x : call.getArgs()) {
      Value given = unit(x.getType()) ? unitObject(loc) : v(x);
      if (!given) return fail("a call of " + n + " on a value outside the core");
      a.push_back(given);
      kts.push_back(kotlinType(x));
    }
    Type rt = ty(call.getResult().getType());
    Value r;
    auto give = [&](Value x) { map.map(call.getResult(), x); return true; };
    // the comparisons kotlin.internal.ir names, on two values of one type; == of a primitive and a reference is of two boxes
    if (head.starts_with("kotlin.internal.ir.") && a.size() == 2) {
      StringRef op = head.drop_front(strlen("kotlin.internal.ir."));
      // a comparison of two nullable primitives the front end did not cast is on the values in their boxes
      if (a[0].getType() == ptr() && a[1].getType() == ptr() && baseName(kts[0]) == baseName(kts[1]) && prim(baseName(kts[0])))
        for (unsigned i : {0, 1}) a[i] = b.create<LLVM::LoadOp>(loc, prim(baseName(kts[0])), at(a[i], 16, loc));
      // and an ordering of a primitive and a nullable one of the same type on the value in the box
      if (op != "EQEQ" && op != "EQEQEQ")
        for (unsigned i : {0, 1})
          if (Type p = a[1 - i].getType(); a[i].getType() == ptr() && p != ptr() && prim(baseName(kts[i])) == p) a[i] = coerce(a[i], p, kts[i], loc);
      if (a[0].getType() != a[1].getType())
        for (unsigned i : {0, 1}) if (!(a[i] = coerce(a[i], ptr(), kts[i], loc))) return fail("a call of " + n);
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
      } else if (t == ptr()) {
        // Kotlin's == on references: identity, Strings by bytes, boxes by value, and equals(kotlin.Any?) where a class
        // of the module lowers it; === is identity only
        if (op == "EQEQEQ") r = this->call("__kir_eq", b.getI1Type(), a, loc);
        else if (op == "EQEQ") { r = equalsCall(a[0], a[1], kts[0], loc); checkException(loc); }
      }
      return r ? give(r) : fail("a call of " + n);
    }
    // startCoroutine(block, [receiver,] completion): the block's entry, with the completion's context; the completion is
    // resumed here with what it gives when it does not suspend
    if (head == "kotlin.coroutines.startCoroutine" && a.size() >= 2 && llvm::all_of(a, [&](Value x) { return x.getType() == ptr(); })) {
      Value context;
      if (!contextOf(a.back(), context, loc)) return false;
      Value result = this->call("__kir_outcome", ptr(), enter(ArrayRef<Value>(a).drop_back(), a.back(), context, loc), loc);
      Block *now = block(), *after = block();
      b.create<cf::CondBranchOp>(loc, b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, result, suspendedValue(loc)), after, ValueRange{}, now, ValueRange{});
      b.setInsertionPointToEnd(now);
      if (!resume(a.back(), result, loc)) return false;
      b.create<cf::BranchOp>(loc, after);
      b.setInsertionPointToEnd(after);
      checkException(loc);
      return true;
    }
    if (n.starts_with("kotlin.coroutines.SuspendFunction") && head.ends_with(".invoke") && a[0].getType() == ptr()) {
      SmallVector<Type> refs(a.size(), ptr());
      if (!coerceArgs(a, kts, refs, loc, n)) return false;
      return awaitCall(call, [&](Value cont) { return enter(a, cont, coroutineContext, loc); });
    }
    if (n.starts_with("kotlin.coroutines.Continuation.resumeWith(") || n.starts_with("kotlin.coroutines.resumeWithException(")) {
      Value result = a[1];
      if (head.ends_with("Exception")) {
        result = this->call("__kir_failure", ptr(), result, loc);
      }
      if (!resume(a[0], result, loc)) return false;
      checkException(loc);
      return true;
    }
    if (n == "kotlin.coroutines.Continuation.<get-context>()") {
      Value context;
      return contextOf(a[0], context, loc) && give(context);
    }
    // the context of this coroutine
    if ((n == "kotlinx.coroutines.currentCoroutineContext()" || n == "kotlin.coroutines.<get-coroutineContext>()") && a.empty())
      return coroutine && coroutineContext ? give(coroutineContext) : fail("currentCoroutineContext outside a coroutine");
    // Kotlin's coroutine context: the Element found by its Key, and the context made of elements
    if (head == "kotlin.coroutines.AbstractCoroutineContextElement.<init>" && a.size() == 2 && a[0].getType() == ptr()) {
      b.create<LLVM::StoreOp>(loc, a[1], at(a[0], 8, loc));
      return true;
    }
    if (a.size() == 2 && n.starts_with("kotlin.coroutines.") && head.ends_with(".get") && n.contains("CoroutineContext.Key<"))
      return give(this->call("__kir_ctx_get", ptr(), a, loc));
    if (a.size() == 2 && n.starts_with("kotlin.coroutines.") && head.ends_with(".plus") && n.contains("(kotlin.coroutines.CoroutineContext)"))
      return give(this->call("__kir_ctx_plus", ptr(), a, loc));
    if (a.size() == 2 && n.starts_with("kotlin.coroutines.") && head.ends_with(".minusKey"))
      return give(this->call("__kir_ctx_minus", ptr(), a, loc));
    if (a.size() == 2 && n.starts_with("kotlin.coroutines.resume(")) {
      Value x = coerce(a[1], ptr(), kts[1], loc);
      if (!x) return fail("a resume of a type not lowered: " + n);
      if (!resume(a[0], x, loc)) return false;
      checkException(loc);
      return true;
    }
    // `x!!`: the null check, and the value
    if (head == "kotlin.internal.ir.CHECK_NOT_NULL" && a.size() == 1) {
      if (a[0].getType() == ptr())
        guard(LLVM::ICmpOp::create(b, loc, LLVM::ICmpPredicate::ne, a[0], nullPtr(loc)), "java.lang.NullPointerException", [&] { return nullPtr(loc); }, loc);
      return mapResult(call, a[0], kts[0], loc);
    }
    // what is made text: printed, given to toString(), joined to a String or appended to a StringBuilder
    bool print = a.size() == 1 && (head == "kotlin.io.println" || head == "kotlin.io.print");
    bool plus = head == "kotlin.String.plus" && a.size() == 2, append = head == "java.lang.StringBuilder.append" && a.size() == 2;
    if (print || plus || append || (a.size() == 1 && head.ends_with(".toString") && !kts[0].ends_with('?') && !n.starts_with("java."))) {
      Value text = asString(a.back(), kts.back(), loc);
      if (!text) return fail("a call of " + n);
      checkException(loc);
      if (print) {
        this->call(head.ends_with("ln") ? "__kir_print_any" : "__kir_put_chars", {}, text, loc);
        return true;
      }
      return give(plus ? this->call("__kir_str_concat", ptr(), {a[0], text}, loc) : append ? this->call("__kir_sb_append", ptr(), {a[0], text}, loc) : text);
    }
    // arrays: made empty, by a lambda or of a vararg, read and written
    if (head.ends_with("Array.<init>") && runtimeId(head.drop_back(strlen(".<init>"))) && a.size() <= 2 && a[0].getType().isInteger(32)) {
      a.push_back(int32(runtimeId(head.drop_back(strlen(".<init>"))), loc));
      r = this->call(a.size() == 2 ? "__kir_new_array" : "__kir_array_init", ptr(), a, loc);
      checkException(loc);
      return give(r);
    }
    if (n.starts_with("kotlin.") && a.size() == 1 && elementOf(kts[0]) && (head == "kotlin.arrayOf" || head.ends_with("ArrayOf"))) return give(a[0]);
    if (Type element = a.size() >= 2 && a[1].getType().isInteger(32) ? elementOf(kts[0]) : Type()) {
      if (a.size() == 2 && head.ends_with("Array.get")) return mapResult(call, b.create<LLVM::LoadOp>(loc, element, elementAt(a[0], a[1], element, loc)), "", loc);
      if (a.size() == 3 && head.ends_with("Array.set")) {
        Value x = coerce(a[2], element, kts[2], loc);
        if (!x) return fail("a store of another type into an array: " + n);
        b.create<LLVM::StoreOp>(loc, x, elementAt(a[0], a[1], element, loc));
        return true;
      }
    }
    if (n == "kotlin.Any.hashCode()" && a.size() == 1 && a[0].getType() == ptr()) {
      Table table = implementations("kotlin.Any", "hashCode()");
      if (table.empty()) return give(this->call("__kir_any_hash_base", b.getI32Type(), a, loc));
      func::FuncOp chosen = dispatcher(table, "any_hash", {ptr()}, b.getI32Type(), "__kir_any_hash_base", loc);
      return give(func::CallOp::create(b, loc, chosen, a).getResult(0));
    }
    if (n == "kotlin.Any.<init>()") return true;
    // an enum's entries are its values (the list's members are not lowered), and one of them by its name
    if (head == "kotlin.enums.enumEntries" && a.size() == 1) return give(a[0]);
    if (n == "kotlin.enumValueOf(kotlin.String)" && a.size() == 1) {
      StringRef e = kotlinType(call.getResult());
      auto values = sh.callees.find((e + ".values()").str());
      if (values == sh.callees.end()) return fail("an enum of no lowered values(): " + e);
      Value all = this->call(values->second.fn.getSymName(), ptr(), {}, loc);
      r = this->call("__kir_enum_value_of", ptr(), {all, a[0], stringConstant(loc, (e + ".").str())}, loc);
      checkException(loc);
      return give(r);
    }
    // an exception made, of a message or none and of a cause, which is not kept; and its message
    if (StringRef made = head; made.consume_back(".<init>"))
      if (a.size() >= 1 && a[0].getType() == ptr() && sh.classes.contains(baseName(kotlinType(call.getArgs()[0]))) && moduleThrowable(baseName(kotlinType(call.getArgs()[0]))))
      { // a module exception's super constructor
        bool said = a.size() > 1 && baseName(kts[1]) == "kotlin.String";
        b.create<func::CallOp>(loc, throwableInit(loc), ValueRange{a[0], said ? a[1] : nullPtr(loc)});
        return true;
      }
    if (StringRef made = head; made.consume_back(".<init>"))
      if (std::string classes = classesOf(made); !classes.empty()) {
        unsigned params = n.ends_with("()") ? 0 : 1 + n.count(',');
        if (a.size() != params || (params && baseName(n.substr(head.size() + 1).split(',').first.rtrim(')')) != "kotlin.String")) return fail("a call of " + n);
        if (made == "kotlin.Throwable") made = "java.lang.Throwable";
        return give(this->call("__kir_make_exception", ptr(), {stringConstant(loc, made), params ? a[0] : nullPtr(loc), stringConstant(loc, classes)}, loc));
      }
    if (StringRef of = head; of.consume_back(".<get-message>") && a.size() == 1 && (!classesOf(of).empty() || moduleThrowable(of)))
      return give(this->call("__kir_message", ptr(), a[0], loc));
    // a constructor of a class of the module: with the receiver first it is a call on an instance (super/this); without
    // it, it makes an instance
    if (StringRef owner = head; owner.consume_back(".<init>"))
      if (auto ci = sh.classes.find(owner); ci != sh.classes.end()) {
        auto it = sh.callees.find(n);
        if (it == sh.callees.end()) return fail("a constructor that stays kir: " + n);
        if (ci->second.function) return fail("an object that is called as a function: " + owner);
        if (it->second.fn.getFunctionType().getNumInputs() == a.size()) return callTo(call, it->second, a, kts);
        Value obj = allocate(ci->second, loc);
        a.insert(a.begin(), obj);
        kts.insert(kts.begin(), "");
        return callTo(call, it->second, a, kts) && give(obj);
      }
    // a call through a function value: by its entry, everything a reference
    if (n.starts_with("kotlin.Function") && head.ends_with(".invoke") && !a.empty() && a[0].getType() == ptr()) {
      SmallVector<Type> refs(a.size(), ptr());
      if (!coerceArgs(a, kts, refs, loc, n)) return false;
      a.insert(a.begin(), b.create<LLVM::LoadOp>(loc, ptr(), at(a[0], 8, loc)));
      Value x = LLVM::CallOp::create(b, loc, LLVM::LLVMFunctionType::get(ptr(), refs), a).getResult();
      checkException(loc);
      return mapResult(call, x, "", loc);
    }
    // a tailrec function's call of itself in tail position: a loop, as deep as it goes
    if (again && fn->getAttrOfType<StringAttr>("kir.name").getValue() == n && !exceptionTarget && inPlace.empty() && inTail(call)) {
      if (!coerceArgs(a, kts, again->getArgumentTypes(), loc, n)) return false;
      b.create<cf::BranchOp>(loc, again, a);
      reopen();
      if (rt) map.map(call.getResult(), LLVM::PoisonOp::create(b, loc, rt)); // the return after it, which nothing reaches
      return true;
    }
    // a member of a class of the module, a function of it, a function of the runtime
    Callee f;
    if (!resolveMember(n, a, f, loc)) return false;
    if (auto it = sh.callees.find(n); !f.fn && it != sh.callees.end()) f = it->second;
    if (!f.fn) f.fn = sh.library.lookup(n);
    if (f.fn) return callTo(call, f, a, kts);
    if (SymbolTable::lookupSymbolIn(sh.module, n)) return fail("a call of " + n + ", which stays kir");
    // an external function of the kernel runtime, by the last name of the call: `external fun await(): Long` of a package
    // is @await; utils/mach/runtime.mlir defines it on the metal, HostRuntime.mlir in a hosted run.  So is one that the
    // module itself has a func.func for (utils/mach/darwin/hypervisor.mlir)
    auto [owner, leaf] = head.rsplit('.');
    static const llvm::StringSet<> known = {"await", "machine_start", "tick", "ticks", "sleep", "irqs_off", "irqs_on",
                                             "putchar", "serial_poll", "serial_await", "virtio_mmio", "malloc", "free",
                                             "nic_mac", "nic_poll", "nic_byte", "nic_put", "nic_commit"};
    if ((known.contains(leaf) || sh.module.lookupSymbol<func::FuncOp>(leaf)) && !owner.starts_with("kotlin") && !owner.starts_with("java") && llvm::isLower(owner.rsplit('.').second.empty() ? owner[0] : owner.rsplit('.').second[0])) {
      if (f.fn = sh.module.lookupSymbol<func::FuncOp>(leaf); f.fn) return callTo(call, f, a, kts);
      SmallVector<Type> outs;
      if (rt) outs.push_back(rt);
      sh.externals[leaf] = FunctionType::get(b.getContext(), llvm::to_vector(ValueRange(a).getTypes()), outs);
      auto c = b.create<func::CallOp>(loc, leaf, outs, a);
      checkException(loc);
      return mapResult(call, rt ? c.getResult(0) : Value(), "", loc);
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
    else if (!rt || a.empty() || !prim(owner)) return fail("a call of " + n);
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
      // idiv / irem: a zero divisor throws; MIN / -1 wraps to MIN and MIN % -1 is 0, where LLVM's sdiv and srem are undefined,
      // so a -1 divisor is computed apart
      else if (in && (t.isInteger(32) || t.isInteger(64)) && same && (m == "div" || m == "rem")) {
        Value zero = b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, 0)), minus1 = b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, -1));
        guard(b.create<arith::CmpIOp>(loc, arith::CmpIPredicate::ne, a[1], zero), "java.lang.ArithmeticException", [&] { return stringConstant(loc, "/ by zero"); }, loc);
        Value isM1 = b.create<arith::CmpIOp>(loc, arith::CmpIPredicate::eq, a[1], minus1);
        Value d = b.create<arith::SelectOp>(loc, isM1, b.create<arith::ConstantOp>(loc, b.getIntegerAttr(t, 1)), a[1]);
        if (m == "div") r = b.create<arith::SelectOp>(loc, isM1, b.create<arith::SubIOp>(loc, zero, a[0]), b.create<arith::DivSIOp>(loc, a[0], d));
        else r = b.create<arith::RemSIOp>(loc, a[0], d); // x % 1 is 0, as x % -1
      }
      else if (in && a.size() == 1 && rt && rt.isInteger(32) && m == "hashCode" && !t.isInteger(32)) {
        r = t.isInteger(64) ? this->call("__kir_long_hash", b.getI32Type(), a, loc)
                            : (isa<IntegerType>(t) ? Value(b.create<arith::ExtUIOp>(loc, b.getI32Type(), a[0])) : Value());
        if (n.starts_with("kotlin.Char")) r = b.create<arith::ExtUIOp>(loc, b.getI32Type(), a[0]);
      }
      else if (in && a.size() == 2 && a[1].getType() == t && m == "compareTo" && rt && rt.isInteger(32)) {
        // Kotlin's compareTo: -1, 0 or 1 (Char by its code)
        bool u = n.starts_with("kotlin.Char.");
        Value lt = b.create<arith::CmpIOp>(loc, u ? arith::CmpIPredicate::ult : arith::CmpIPredicate::slt, a[0], a[1]);
        Value gt = b.create<arith::CmpIOp>(loc, u ? arith::CmpIPredicate::ugt : arith::CmpIPredicate::sgt, a[0], a[1]);
        Type i32 = b.getI32Type();
        r = b.create<arith::SelectOp>(loc, lt, b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(-1)),
                                      b.create<arith::SelectOp>(loc, gt, b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(1)), b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(0))));
        (void)i32;
        if (rt && rt != b.getI32Type()) r = b.create<arith::TruncIOp>(loc, rt, r);
      }
      else if (fl && a.size() == 2 && a[1].getType() == t && m == "compareTo" && rt && rt.isInteger(32)) {
        Value lt = b.create<arith::CmpFOp>(loc, arith::CmpFPredicate::OLT, a[0], a[1]);
        Value gt = b.create<arith::CmpFOp>(loc, arith::CmpFPredicate::OGT, a[0], a[1]);
        r = b.create<arith::SelectOp>(loc, lt, b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(-1)),
                                      b.create<arith::SelectOp>(loc, gt, b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(1)), b.create<arith::ConstantOp>(loc, b.getI32IntegerAttr(0))));
      }
      else if (isa<IntegerType>(t) && same && m == "and") r = b.create<arith::AndIOp>(loc, a[0], a[1]);
      else if (isa<IntegerType>(t) && same && m == "or") r = b.create<arith::OrIOp>(loc, a[0], a[1]);
      else if (isa<IntegerType>(t) && same && m == "xor") r = b.create<arith::XOrIOp>(loc, a[0], a[1]);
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
    Type t = unit(w.getType()) || baseName(kotlinType(w.getType())) == "kotlin.Nothing" ? Type() : ty(w.getType());
    Value slot = t ? this->slot(t, loc) : Value();
    Block *after = new Block();
    for (kir::BranchOp br : w.getBranches().front().getOps<kir::BranchOp>()) {
      Value c;
      if (!region(br.getCondition(), c)) return false;
      if (!c || !v(c)) return fail("a branch condition that yields nothing");
      Block *then = block(), *next = block();
      b.create<cf::CondBranchOp>(loc, v(c), then, next);
      b.setInsertionPointToEnd(then);
      Value y;
      if (!region(br.getThen(), y) || !give(y, slot, t, after, loc)) return false;
      b.setInsertionPointToEnd(next);
    }
    // no branch held: of a Unit when (Kotlin's `if` without `else`) the path goes on after it; a value when has an
    // else branch (its last condition is true) and nothing reaches here
    if (unit(w.getType())) b.create<cf::BranchOp>(loc, after);
    else b.create<LLVM::UnreachableOp>(loc);
    fn.getBody().push_back(after);
    b.setInsertionPointToEnd(after);
    if (after->hasNoPredecessors()) b.create<LLVM::UnreachableOp>(loc);
    else if (slot) map.map(w.getResult(), load(slot, t, loc));
    return true;
  }

  bool lowerWhile(kir::WhileOp w) {
    Location loc = w.getLoc();
    Block *cond = block(), *body = block(), *exit = block();
    b.create<cf::BranchOp>(loc, cond);
    b.setInsertionPointToEnd(cond);
    Value c;
    if (!region(w.getCondition(), c)) return false;
    if (!c || !v(c)) return fail("a loop condition that yields nothing");
    b.create<cf::CondBranchOp>(loc, v(c), body, exit);
    b.setInsertionPointToEnd(body);
    loops.push_back({cond, exit, finallies.size()});
    Value y;
    if (!region(w.getBody(), y)) return false;
    loops.pop_back();
    if (!ended()) b.create<cf::BranchOp>(loc, cond);
    b.setInsertionPointToEnd(exit);
    return true;
  }
};

/// The runtime a module links what it calls of: lowered/kir/CcekRuntime.mlir and CoroutineRuntime.mlir.
static const char runtimeText[] =
#include "KirRuntime.inc"
    ;

/// Bring what the module names and does not define from the runtime, with what that names in turn.  A module that calls the
/// runtime itself declares what it calls, and is given the definition.
static void link(ModuleOp module, ModuleOp runtime) {
  llvm::StringSet<> have;
  SymbolTable of(runtime);
  for (Operation &op : llvm::make_early_inc_range(*module.getBody()))
    if (auto n = op.getAttrOfType<StringAttr>(SymbolTable::getSymbolAttrName())) {
      auto declared = dyn_cast<func::FuncOp>(op), known = of.lookup<func::FuncOp>(n.getValue());
      if (declared && known && declared.isDeclaration() && !known.isDeclaration()) declared.erase();
      else have.insert(n.getValue());
    }
  SmallVector<Region *> from{&module.getBodyRegion()}; // the regions whose names are still to be looked at
  while (!from.empty()) {
    auto uses = SymbolTable::getSymbolUses(from.pop_back_val());
    for (SymbolTable::SymbolUse use : *uses) {
      StringRef name = use.getSymbolRef().getRootReference().getValue();
      Operation *def = of.lookup(name);
      if (!def || !have.insert(name).second) continue;
      Operation *copy = def->clone();
      module.push_back(copy);
      copy->removeAttr("kir.names");
      if (auto f = dyn_cast<func::FuncOp>(copy); f && !f.isDeclaration())
        f->setAttr("llvm.linkage", LLVM::LinkageAttr::get(module.getContext(), LLVM::Linkage::Internal));
      for (Region &r : copy->getRegions()) from.push_back(&r);
    }
  }
}

struct KirToStdPass : PassWrapper<KirToStdPass, OperationPass<ModuleOp>> {
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(KirToStdPass)
  KirToStdPass() = default;
  KirToStdPass(const KirToStdPass &o) : PassWrapper(o) {}
  Option<bool> dropKept{*this, "drop-kept", llvm::cl::desc("Erase what stays kir: the module holds only the shared dialects (for mlir-opt)"),
                        llvm::cl::init(false)};
  Option<bool> internal{*this, "internal", llvm::cl::desc("Give what is written internal linkage: an image calls the module's other functions"),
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
    OwningOpRef<ModuleOp> runtime = parseSourceString<ModuleOp>(runtimeText, cx);
    if (!runtime) return signalPassFailure();
    Shared sh;
    sh.module = m;
    for (func::FuncOp f : runtime->getOps<func::FuncOp>())
      if (auto names = f->getAttrOfType<ArrayAttr>("kir.names"))
        for (StringAttr n : names.getAsRange<StringAttr>()) sh.library[n.getValue()] = f;
    Lowering lw(sh, func::FuncOp{});
    // the module's classes: each instance's fields, inherited ones first, from byte 16 (class id at 0, key at 8)
    {
      struct Raw { std::string superclass; std::vector<std::string> supertypes; std::vector<std::pair<std::string, Type>> own; unsigned id; bool concrete; bool enumClass = false, function = false; };
      llvm::StringMap<Raw> raw;
      unsigned nextId = 2;
      m.walk([&](kir::ClassOp c) {
        Raw r; r.id = 0;
        if (auto sc = c.getSuperclass()) r.superclass = sc->str();
        if (auto sups = c.getSupertypesAttr()) for (Attribute s : sups) {
          std::string base = cast<StringAttr>(s).getValue().split('<').first.str();
          r.supertypes.push_back(base);
          if (base == "kotlin.Enum") r.enumClass = true;
          if (StringRef(base).starts_with("kotlin.Function") || StringRef(base).contains("SuspendFunction")) r.function = true;
        }
        if (r.superclass == "kotlin.Enum") r.enumClass = true;
        for (kir::FieldOp f : c.getBody().front().getOps<kir::FieldOp>())
          if (!f.getIsStatic()) r.own.emplace_back(f.getName().str(), lw.ty(f.getType()));
        StringRef kind = c.getKind().value_or("");
        r.concrete = kind != "INTERFACE" && kind != "ANNOTATION_CLASS" && !c.getAbstract();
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
        llvm::StringSet<> seen;
        while (true) {
          auto it = raw.find(cur);
          if (it == raw.end() || !seen.insert(cur).second) break;
          chain.push_back(cur);
          cur = it->second.superclass;
        }
        ClassInfo info;
        info.name = e.first().str();
        info.id = e.second.id;
        info.superclass = e.second.superclass;
        info.concrete = e.second.concrete;
        info.enumClass = e.second.enumClass;
        info.function = e.second.function;
        int count = 0;
        for (auto it = chain.rbegin(); it != chain.rend(); ++it)
          for (auto &f : raw.find(*it)->second.own) info.fields[*it + "." + f.first] = {16 + 8 * count++, f.second};
        info.size = 16 + 8 * count;
        sh.classes[e.first()] = std::move(info);
      }
      // each class's chain: itself, then its supertypes that are the module's, breadth first
      for (auto &e : raw) {
        ClassInfo &info = sh.classes[e.first()];
        info.chain.push_back(info.name);
        for (size_t at = 0; at < info.chain.size(); ++at) {
          auto r = raw.find(info.chain[at]);
          if (r == raw.end()) {
            // a supertype that is the runtime's or Kotlin's: the interfaces it extends are known here
            StringRef above = llvm::StringSwitch<StringRef>(info.chain[at])
                                  .Case("kotlin.collections.MutableMap", "kotlin.collections.Map")
                                  .Case("kotlin.collections.MutableList", "kotlin.collections.List")
                                  .Case("kotlin.collections.MutableSet", "kotlin.collections.Set")
                                  .Case("kotlin.collections.MutableCollection", "kotlin.collections.Collection")
                                  .Case("kotlin.collections.MutableIterable", "kotlin.collections.Iterable")
                                  .Case("kotlin.collections.MutableIterator", "kotlin.collections.Iterator")
                                  .Case("kotlin.collections.List", "kotlin.collections.Collection")
                                  .Case("kotlin.collections.Set", "kotlin.collections.Collection")
                                  .Case("kotlin.collections.Collection", "kotlin.collections.Iterable")
                                  .Case("kotlin.collections.MutableMap.MutableEntry", "kotlin.collections.Map.Entry")
                                  .Default("");
            if (!above.empty() && !llvm::is_contained(info.chain, above.str()) && above != info.name) {
              info.chain.push_back(above.str());
              info.ancestors.push_back(above.str());
            }
            continue;
          }
          for (StringRef base : [&] {
                 SmallVector<StringRef> bases;
                 if (!r->second.superclass.empty()) bases.push_back(r->second.superclass);
                 for (auto &t : r->second.supertypes) bases.push_back(t);
                 return bases;
               }()) {
            std::string b = base.split('<').first.str();
            if (b == info.name || llvm::is_contained(info.chain, b)) continue;
            // a supertype the module does not declare (Kotlin's List, Map) is kept too: a call on it dispatches to the
            // module's classes that have it among their ancestors, and `is` matches them by their ids
            info.chain.push_back(b);
            info.ancestors.push_back(b);
          }
        }
      }
    }
    // every kir.func, those inside kir.class too
    SmallVector<kir::FuncOp> fns;
    m.walk([&](kir::FuncOp f) { fns.push_back(f); });
    // which suspend functions are coroutines: one that calls suspendCoroutine, or calls a coroutine (fixed point), or a
    // suspend function whose body is not here: a function value's, an interface's.  So one that such a call can come to is one
    // too.  A lambda's body does not count for the function around it.
    llvm::StringSet<> bodied;
    for (kir::FuncOp k : fns) {
      if (k.getBody().front().empty()) continue;
      bodied.insert(k.getSymName());
      if (k->hasAttr("suspend") && (k->hasAttr("open") || k->hasAttr("overrides"))) sh.coroutines.insert(k.getSymName());
    }
    m.walk([&](kir::CallOp c) { if (c->hasAttr("suspend") && !bodied.contains(c.getCallee())) sh.coroutines.insert(c.getCallee()); });
    for (bool changed = true; changed;) {
      changed = false;
      for (kir::FuncOp k : fns)
        if (k->hasAttr("suspend") && !k.getBody().front().empty() && !sh.coroutines.contains(k.getSymName()) &&
            Lowering::maySuspendIn(k, sh.coroutines, /*lambdas=*/false))
          changed = sh.coroutines.insert(k.getSymName()).second;
    }
    // the classes' static initializers, by the class they initialize
    llvm::StringMap<std::string> clinitOf;
    for (kir::FuncOp k : fns)
      if (k->hasAttr("static_init")) {
        StringRef full = k.getSymName();
        clinitOf[full.substr(0, full.find('(')).rsplit('.').first] = full.str();
      }
    for (auto &e : clinitOf) sh.clinitGuards[e.first()] = "__kir_clinit_" + ident(e.first());
    // the module's statics: each class's static fields and each top-level property (kir.static)
    auto staticInfo = [&](StringRef owner) -> StaticInfo {
      auto c = clinitOf.find(owner);
      return c == clinitOf.end() ? StaticInfo{} : StaticInfo{Type{}, c->second, sh.clinitGuards[owner]};
    };
    m.walk([&](kir::ClassOp c) {
      for (kir::FieldOp f : c.getBody().front().getOps<kir::FieldOp>()) {
        if (!f.getIsStatic()) continue;
        Type t = lw.ty(f.getType());
        if (!t) continue;
        StaticInfo info = staticInfo(c.getSymName());
        info.type = t;
        sh.statics[c.getSymName().str() + "." + f.getName().str()] = std::move(info);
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
      sh.statics[s.getName().str()] = std::move(info);
    }
    // one llvm.mlir.global per static, zeroed
    for (auto &e : sh.statics) {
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
    llvm::StringMap<std::string> sym; // the candidates' func.func names; a name of the runtime's, or of the module's own, is not one
    llvm::StringMap<unsigned> taken;
    for (Operation &op : *runtime->getBody()) taken[SymbolTable::getSymbolName(&op)]++;
    for (Operation &op : *m.getBody()) // a func.func that is only declared gives way
      if (auto f = dyn_cast<func::FuncOp>(op); isa<LLVM::LLVMFuncOp>(op) || (f && !f.isDeclaration())) taken[SymbolTable::getSymbolName(&op)]++;
    // @main is where the program starts: Kotlin's top-level main(), whatever member is called main and stands before it
    auto program = llvm::find_if(fns, [](kir::FuncOp k) { return k.getFacade() && ("." + k.getSymName().str()).ends_with(".main()"); });
    if (program != fns.end()) taken["main"]++;
    SmallVector<kir::FuncOp> live;
    for (kir::FuncOp k : fns) {
      if (k.getBody().front().empty()) continue;
      StringRef full = k.getSymName();
      FunctionType ft = k.getFunctionType();
      bool isCoro = sh.coroutines.contains(full);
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
      if (program == fns.end() || k != *program)
        for (std::string base = name; unsigned n = taken[base]++; ) { name = base + "_" + std::to_string(n); break; }
      sym[full] = name; live.push_back(k);
    }
    // rounds: every live function written, calling the others as func.call; one that fails stays kir and the round is
    // redone without it (its callers then fail in turn), until a round writes every live function
    while (true) {
      sh.nextClassId = 2 + sh.classes.size();
      for (kir::FuncOp k : live) {
        FunctionType ft = k.getFunctionType();
        bool isCoro = sh.coroutines.contains(k.getSymName());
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
        if (internal) fn->setAttr("llvm.linkage", LLVM::LinkageAttr::get(cx, LLVM::Linkage::Internal));
        sh.callees[k.getSymName()] = {fn, ft, isCoro};
      }
      llvm::StringSet<> failed;
      for (kir::FuncOp k : live) {
        Callee c = sh.callees.lookup(k.getSymName());
        Lowering l(sh, c.fn);
        l.coroutine = c.coroutine;
        l.entry = sym[k.getSymName()] == "main";
        Block *entry = c.fn.addEntryBlock();
        for (auto [ka, fa] : llvm::zip(k.getBody().front().getArguments(), entry->getArguments())) l.map.map(ka, fa);
        l.b.setInsertionPointToEnd(entry);
        if (c.coroutine) {
          l.completion = entry->getArgument(entry->getNumArguments() - 2);
          l.coroutineContext = entry->getArgument(entry->getNumArguments() - 1);
          l.beginCoroutine(k.getLoc());
        }
        l.self = k.getSymName();
        if (k.getTailrec() && !c.coroutine) {
          l.again = l.block();
          for (auto [ka, fa] : llvm::zip(k.getBody().front().getArguments(), entry->getArguments()))
            l.map.map(ka, l.again->addArgument(fa.getType(), k.getLoc()));
          l.b.create<cf::BranchOp>(k.getLoc(), l.again, entry->getArguments());
          l.b.setInsertionPointToEnd(l.again);
        }
        if (l.body(k.getBody(), k.getLoc())) continue;
        why[k.getSymName()] = l.why;
        failed.insert(k.getSymName());
      }
      if (failed.empty()) break;
      for (auto &e : sh.callees) e.second.fn.erase();
      for (Operation *op : sh.made) op->erase();
      sh.callees.clear(), sh.externals.clear(), sh.objects.clear(), sh.strings.clear(), sh.made.clear(), sh.dispatchers.clear();
      sh.blocks = sh.lambdas = 0;
      llvm::erase_if(live, [&](kir::FuncOp k) { return failed.contains(k.getSymName()); });
    }
    // a declaration of a function that the lowering defines (a mixed MLIR/kir module, like a mach kernel whose
    // subscriber is Kotlin) gives way to the definition
    llvm::StringSet<> defined;
    for (auto &e : sh.callees) defined.insert(e.second.fn.getSymName());
    for (func::FuncOp f : llvm::make_early_inc_range(m.getOps<func::FuncOp>()))
      if (f.isDeclaration() && defined.contains(f.getSymName())) f.erase();
    OpBuilder ob(cx);
    Location loc = m.getLoc();
    ob.setInsertionPointToStart(m.getBody());
    for (auto &e : sh.externals)
      if (!m.lookupSymbol(e.first())) func::FuncOp::create(ob, loc, e.first(), e.second).setPrivate();
    // a function of the module that runs once: `slot`, a zero of the type `is`, says whether it has
    auto once = [&](const Twine &name, const Twine &slot, Type is, TypeRange outs, llvm::function_ref<Value(Lowering &, Value)> run) {
      ob.setInsertionPointToStart(m.getBody());
      // the zero is written: a global with no value is undefined, and LLVM may take it to be anything
      auto global = LLVM::GlobalOp::create(ob, loc, is, /*isConstant=*/false, LLVM::Linkage::Internal, slot.str(), LLVM::ZeroAttr::get(cx));
      auto f = func::FuncOp::create(ob, loc, name.str(), FunctionType::get(cx, {}, outs));
      f->setAttr("llvm.linkage", LLVM::LinkageAttr::get(cx, LLVM::Linkage::Internal));
      Block *entry = f.addEntryBlock();
      Lowering l(sh, f);
      l.b.setInsertionPointToEnd(entry);
      Block *first = l.block(), *done = l.block();
      Value slotAddr = l.b.create<LLVM::AddressOfOp>(loc, global);
      Value v = l.b.create<LLVM::LoadOp>(loc, is, slotAddr);
      Value zero = l.b.create<LLVM::ZeroOp>(loc, is);
      l.b.create<cf::CondBranchOp>(loc, l.b.create<LLVM::ICmpOp>(loc, LLVM::ICmpPredicate::eq, v, zero), first, ValueRange{}, done, ValueRange{});
      l.b.setInsertionPointToEnd(first);
      l.b.create<LLVM::StoreOp>(loc, run(l, slotAddr), slotAddr);
      l.b.create<cf::BranchOp>(loc, done);
      l.b.setInsertionPointToEnd(done);
      l.b.create<func::ReturnOp>(loc, outs.empty() ? ValueRange{} : ValueRange{l.b.create<LLVM::LoadOp>(loc, is, slotAddr)});
    };
    // a class's static initializer: the guard that the first read or write of its statics calls.  It has run once it has
    // begun, so what it calls can read the statics it has set
    for (auto &e : clinitOf)
      if (auto it = sh.callees.find(e.second); it != sh.callees.end())
        once("__kir_clinit_" + ident(e.first()), "__kir_clinit_done_" + ident(e.first()), ob.getI8Type(), {}, [&](Lowering &l, Value slot) {
          Value one = l.b.create<arith::ConstantOp>(loc, l.b.getI8IntegerAttr(1));
          l.b.create<LLVM::StoreOp>(loc, one, slot);
          l.b.create<func::CallOp>(loc, it->second.fn, ValueRange{});
          return one;
        });
    // a singleton object: made on first use, by its constructor
    for (const auto &name : sh.objects) {
      const ClassInfo &ci = sh.classes.find(name.getKey())->second;
      once("__kir_object_" + ident(name.getKey()), "__kir_object_slot_" + ident(name.getKey()), ptrType, ptrType, [&](Lowering &l, Value) {
        Value obj = l.allocate(ci, loc);
        l.b.create<func::CallOp>(loc, sh.callees.find(ci.name + ".<init>()")->second.fn, ValueRange{obj});
        return obj;
      });
    }
    link(m, *runtime);
    // what follows a jump in kir is in a block that nothing reaches, which a dialect conversion would leave as it is
    IRRewriter rewriter(cx);
    for (func::FuncOp f : m.getOps<func::FuncOp>()) (void)eraseUnreachableBlocks(rewriter, f->getRegions());
    for (kir::FuncOp k : fns)
      if (auto it = why.find(k.getSymName()); it != why.end()) k.emitRemark() << "kir-to-std: " << k.getSymName() << " stays kir: " << it->second;
    for (kir::FuncOp k : live) k.erase();
    if (dropKept)
      for (Operation &op : llvm::make_early_inc_range(m.getBody()->getOperations()))
        if (StringRef d = op.getName().getDialectNamespace(); d == "kir" || d == "son") op.erase(); // son.pool holds a schedule's lambdas
    m->setAttr("kir.to_std", StringAttr::get(cx, std::to_string(live.size()) + " written, " + std::to_string(why.size()) + " kept as kir"));
  }
};

} // namespace

namespace mlir::kir {
void registerKirToStdPass() { PassRegistration<KirToStdPass>(); }
} // namespace mlir::kir

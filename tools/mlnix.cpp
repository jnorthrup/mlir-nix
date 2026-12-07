//===- mlnix.cpp - Nix-compatible command line driver ---------------------===//
//
//   mlnix instantiate|build|eval|parse|emit-mlir|run-mlir|store|hash|derivation
//
// When invoked through a symlink named nix-instantiate, nix-build, nix-store
// or nix-hash, behaves like that command; named nix, it evaluates lib/Corepkgs/cli.nix on its arguments.
//
//===----------------------------------------------------------------------===//

#include "Composite/Mutable.h"
#include "Nix/Prefetch.h"
#include "Nix/Eval.h"
#include "Nix/MLIRGen.h"
#include "Nix/Numbers.h"

#include "llvm/Support/raw_ostream.h"

#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

using namespace nixev;
namespace nd = mlir::nix;

namespace nixev {
extern bool tomlTimestamps;
}


namespace {

/// A line to standard error.
void lineToStderr(std::string_view line) { nixsys::lineToStderr(line.data(), line.size()); }
/// A line to standard output.
void lineToStdout(std::string_view line) { nixsys::lineToStdout(line.data(), line.size()); }

/// What the standard library's stoul was: the facet's reading of the digits, and the two exceptions it threw (nothing read; out of range).
unsigned long toUnsigned(std::string_view v) { return nixsys::stoValue("stoul", nixsys::readUnsigned(v)); }

const char *usageOf = "mlnix"; // whose --help a usage error points to: the Nix command a subcommand stands for
bool nixEval = false; // `mlnix eval`, which nix eval runs: its printer (Nix's ValuePrinter: forced, derivations by path, lambdas by place)
bool nixCli = false; // `mlnix build --nix-cli`, which nix build runs: its outputs, links, output and status

[[noreturn]] void usage(std::string_view msg) {
  composite::Text t;
  t.put("error: ").put(msg).put("\nTry '").put(usageOf).put(" --help' for more information.\n");
  nixsys::toStderr(t.data(), t.size());
  exit(1);
}
/// --version, as Nix's printVersion: the command's name, then whose it is (mlnix's own, as Lix names itself), the version;
/// --help, as its showManPage: `man PROG`, or when there is no man, its error.
[[noreturn]] void about(bool help) {
  if (!help) lineToStdout(composite::cat(usageOf, " (mlnix) 2.35.4")), exit(0);
  fflush(stdout), execlp("man", "man", usageOf, (char *)nullptr);
  lineToStderr(composite::cat("error: The 'man' command was not found, but it is needed for '", usageOf, "' and some other 'nix-*' commands' help text. Perhaps you could install the 'man' command?"));
  exit(1);
}
/// --type's algorithm, refused as Nix's parseHashAlgo refuses: blake3 (its experimental feature off) and an unknown name.
nixstore::HashAlgo algoOf(std::string_view s) {
  if (s == "blake3") lineToStderr("error: experimental Nix feature 'blake3-hashes' is disabled; add '--extra-experimental-features blake3-hashes' to enable it"), exit(1);
  if (auto a = nixstore::parseHashAlgo(s)) return *a;
  usage(composite::cat("unknown hash algorithm '", s, "', expect 'blake3', 'md5', 'sha1', 'sha256', or 'sha512'"));
}
/// Nix's printGCWarning: once a process, for a result made without --add-root.
void gcWarning() {
  static bool warned = false;
  if (!warned) warned = true, lineToStderr("warning: you did not specify '--add-root'; the result might be removed by the garbage collector");
}

composite::Text absPath(std::string_view p) {
  return nixfe::canonPath(!p.empty() && p[0] == '/' ? composite::Text(p) : composite::cat(nixsys::cwd(), '/', p));
}
/// Nix's --add-root R for its nr-th path: the root R (R-N from the second on, -OUTPUT past out) made; its name.
composite::Text permRoot(nixstore::Store &store, std::string_view path, std::string_view addRoot, int nr, std::string_view output = "") {
  composite::Text root = absPath(addRoot);
  if (nr > 1) root.put('-').putInt(nr);
  if (output != "out" && !output.empty()) root.put('-').put(output);
  store.addPermRoot(path, root);
  return root;
}

/// The text algebra is lowered/tools/ToolOpts.mlir.  A text entry returns -need-2 when the room is short: size, then drain.
template <class F> composite::Text drained(F f) {
  composite::Text t;
  int64_t r = f(nullptr, 0);
  if (r < -1) { t.resize(size_t(-r - 2)); r = f(t.begin(), int64_t(t.size())); }
  t.truncate(size_t(r));
  return t;
}

extern "C" int64_t mlnix_ts_nixpath(const char *p, int64_t n, int64_t *recs, int64_t cap);
/// NIX_PATH's elements as records (prefix off/len, path off/len) into s.
composite::MutableSeries<SearchPathElem> parseNixPath(std::string_view s) {
  int64_t need = mlnix_ts_nixpath(s.data(), s.size(), nullptr, 0); // -count-2, or 0 when there is none
  composite::MutableSeries<int64_t> r(size_t(need < 0 ? -need - 2 : 0) * 4);
  composite::MutableSeries<SearchPathElem> res;
  for (int64_t k = 0, n = mlnix_ts_nixpath(s.data(), s.size(), r.data(), r.size() / 4); k < n; k++)
    res.append({composite::Text(s.substr(r[4 * k], r[4 * k + 1])), composite::Text(s.substr(r[4 * k + 2], r[4 * k + 3]))});
  return res;
}

struct Options {
  composite::MutableSeries<composite::Text> files;
  composite::MutableSeries<composite::Text> attrPaths;
  composite::MutableSeries<composite::Join<composite::Text, composite::Text>> argExprs, argStrs;
  composite::MutableSeries<composite::Text> includes;
  bool fromArgs = false, readStdin = false, evalOnly = false, parseOnly = false, strict = false;
  bool json = false, xml = false, raw = false, location = true, findFile = false;
  bool readWrite = false, readOnly = false, dryRun = false, noOutLink = false, printOutPaths = false;
  bool emitMLIR = false, noOpt = false, nixShell = false; // nixShell: nix-shell's evaluation (cli.nix's), as nix-build.cc's
  composite::Text outLink = "result", addRoot, apply; // apply: --apply's function, called on the result (nix eval's)
  EvalSettings eval;
  nixstore::StoreSettings store;
  bool storeDirSet = false, storeRootSet = false;
};

<<<<<<< HEAD
/// The option scan is lowered/tools/OptScan.mlir: the token is matched against its table and each match writes
/// records into recs.  -n asks the bridge for n values first, 0 means the token is not an option, else 1 + records.
extern "C" int64_t mlnix_ts_opt(int64_t cmd, int64_t *recs, int64_t cap, const char *arg, int64_t alen,
                               const char *v1, int64_t v1len, const char *v2, int64_t v2len, int64_t nvals);

/// The record vocabulary of OptScan.mlir's table (the kind column and the field ids it writes).
enum : int64_t {
  OS_BOOL = 1, OS_TEXT, OS_ABS_TEXT, OS_LIST, OS_PAIR, OS_LINT, OS_BADLINT, OS_MAXDEPTH, OS_CORES, OS_STOREOP,
  OS_QFLAG, OS_GCPRINT, OS_STORE, OS_EXPFEAT, OS_OPTION, OS_INC2,
};
enum : int64_t {
  OF_FROMARGS = 0, OF_READSTDIN, OF_EVALONLY, OF_PARSEONLY, OF_STRICT, OF_JSON, OF_XML, OF_RAW, OF_LOCATION,
  OF_FINDFILE, OF_READWRITE, OF_READONLY, OF_DRYRUN, OF_NOOUTLINK, OF_EMITMLIR, OF_NOOPT, OF_SHOWTRACE,
  OF_TRACEVERBOSE, OF_ABORTONWARN, OF_PUREEVAL, OF_RESTRICTEVAL, OF_PIPEOPS, OF_KEEPFAILED, OF_DUMMY,
  OF_STOREDIRSET, OF_STOREROOTSET, OF_TOMLTS,
};
enum : int64_t { OT_OUTLINK = 0, OT_ADDROOT, OT_SYSTEM, OT_STOREDIR, OT_REALROOT, OT_APPLY };
enum : int64_t { OL_FILES = 0, OL_ATTRPATHS, OL_INCLUDES };
enum : int64_t { OP_ARGEXPRS = 0, OP_ARGSTRS };
enum : int64_t { ON_ABS = 0, ON_SHORT, ON_URLS };
enum : uint64_t { OQ_REFS = 1, OQ_REQS = 2, OQ_REFERRERS = 4, OQ_DERIVER = 8, OQ_OUTPUTS = 16, OQ_HASH = 32,
                  OQ_SIZE = 64, OQ_INCLOUT = 128 };
static const char *const storeOps[] = {"--add", "--add-fixed", "--realise", "--query", "--dump", "--gc", "--delete",
                                       "--verify-path", "--print-env", "--restore", "--read-log", "--dump-db", "--verify"};

/// What a command keeps besides Options while its arguments are scanned.
struct CmdState {
  std::string_view op; // cmdStore's operation
  uint64_t q = 0;      // cmdStore's --query flags
  int gcPrint = 0;     // --gc --print-dead 1, --print-live 2
  composite::MutableSeries<composite::Text> args;
};

/// The records OptScan.mlir wrote, into o and the command's state; arg is the token (the lint message names it).
void applyRecs(Options &o, CmdState &c, const int64_t *r, int n, std::string_view arg) {
  bool *const flags[] = {&o.fromArgs, &o.readStdin, &o.evalOnly, &o.parseOnly, &o.strict, &o.json, &o.xml, &o.raw,
                         &o.location, &o.findFile, &o.readWrite, &o.readOnly, &o.dryRun, &o.noOutLink, &o.emitMLIR,
                         &o.noOpt, &o.eval.showTrace, &o.eval.traceVerbose, &o.eval.abortOnWarn, &o.eval.pureEval,
                         &o.eval.restrictEval, &o.eval.pipeOperators, &o.store.keepFailed, &o.store.dummy,
                         &o.storeDirSet, &o.storeRootSet, &nixev::tomlTimestamps};
  composite::Text *const texts[] = {&o.outLink, &o.addRoot, &o.eval.currentSystem, &o.store.storeDir, &o.store.realRoot, &o.apply};
  nixfe::Lint *const lints[] = {&o.eval.lintAbsolutePaths, &o.eval.lintShortPaths, &o.eval.lintUrls};
  composite::MutableSeries<composite::Text> *const lists[] = {&o.files, &o.attrPaths, &o.includes};
  composite::MutableSeries<composite::Join<composite::Text, composite::Text>> *const pairs[] = {&o.argExprs, &o.argStrs};
  auto w = [](const int64_t *r, int k) { return std::string_view(reinterpret_cast<const char *>(r[k]), size_t(r[k + 1])); };
  for (; n > 0; n--, r += 6) {
    switch (r[0]) {
    case OS_BOOL: *flags[r[1]] = r[2]; break;
    case OS_TEXT: *texts[r[1]] = composite::Text(w(r, 2)); break;
    case OS_ABS_TEXT: *texts[r[1]] = absPath(w(r, 2)); break;
    case OS_LIST: lists[r[1]]->append(composite::Text(w(r, 2))); break;
    case OS_PAIR: pairs[r[1]]->append({composite::Text(w(r, 2)), composite::Text(w(r, 4))}); break;
    case OS_LINT: *lints[r[1]] = nixfe::Lint(r[2]); break;
    case OS_BADLINT:
      usage(composite::cat("option '", arg.substr(2), "' has invalid value '", w(r, 2), "' (expected 'ignore', 'warn', or 'fatal')"));
      break;
    case OS_MAXDEPTH: o.eval.maxCallDepth = toUnsigned(w(r, 2)); break;
    case OS_CORES: o.store.cores = toUnsigned(w(r, 2)); break;
    case OS_STOREOP: c.op = storeOps[r[1]]; break;
    case OS_QFLAG: c.q |= uint64_t(r[1]); break;
    case OS_GCPRINT: c.gcPrint = int(r[1]); break;
    }
  }
||||||| e9dcb6a
/// Parse options shared by all evaluating commands. Returns false if `arg`
/// was not recognised.
bool parseCommon(Options &o, std::string_view arg, int &i, int argc, char **argv) {
  // A flag's values, as Nix's Args::processFlag counts them: "flag '--arg' requires 2 argument(s), but only 1 were
  // given" (-A is nix-instantiate's own, by getArg: "'-A' requires an argument")
  int took = 0, arity = arg == "--arg" || arg == "--argstr" || arg == "--option" ? 2 : 1;
  auto next = [&]() -> std::string_view {
    if (i + 1 >= argc)
      usage(arg == "-A" || arg == "--attr" ? composite::cat("'", arg, "' requires an argument")
                                           : composite::cat("flag '", arg, "' requires ", arity, " argument(s), but only ", took, " were given"));
    return took++, argv[++i];
  };
  if (arg == "-I" || arg == "--include") o.includes.append(composite::Text(next()));
  else if (arg.rfind("-I", 0) == 0 && arg.size() > 2) o.includes.append(composite::Text(arg.substr(2)));
  else if (arg == "--arg") o.argExprs.append({composite::Text(next()), composite::Text(next())}); // a braced list's order: the name, then the value
  else if (arg == "--argstr") o.argStrs.append({composite::Text(next()), composite::Text(next())});
  else if (arg == "-A" || arg == "--attr") o.attrPaths.append(composite::Text(next()));
  else if (arg == "-E" || arg == "--expr") o.fromArgs = true;
  else if (arg == "--apply") o.apply = composite::Text(next());
  else if (arg == "--version" || arg == "--help") about(arg == "--help");
  else if (arg == "--show-trace" || arg == "--no-show-trace") o.eval.showTrace = arg == "--show-trace";
  else if (arg == "--trace-verbose") o.eval.traceVerbose = true;
  else if (arg == "--abort-on-warn") o.eval.abortOnWarn = true;
  else if (arg == "--pure-eval" || arg == "--impure") o.eval.pureEval = arg == "--pure-eval";
  else if (arg == "--restrict-eval") o.eval.restrictEval = true;
  else if (arg == "--extra-experimental-features" || arg == "--experimental-features") {
    std::string_view f = next();
    composite::eachWord(f.data(), uint32_t(f.size()), [&](const char *p, uint32_t n) {
      std::string_view w(p, n);
      if (w == "pipe-operators") o.eval.pipeOperators = true;
      if (w == "parse-toml-timestamps") nixev::tomlTimestamps = true;
    });
  } else if (arg == "--option" || arg == "--max-call-depth") { // a setting as --option NAME VALUE, or as Nix also takes it
    std::string_view n = arg == "--option" ? next() : arg.substr(2), v = next();
    if (n == "max-call-depth") o.eval.maxCallDepth = toUnsigned(v);
    else if ((n == "extra-experimental-features" || n == "experimental-features") && v.find("pipe-operators") != std::string_view::npos)
      o.eval.pipeOperators = true;
    else if (n == "system") o.eval.currentSystem = composite::Text(v);
    else if (n == "pure-eval") o.eval.pureEval = v == "true";
  } else if (arg == "--lint-absolute-path-literals" || arg == "--lint-short-path-literals" || arg == "--lint-url-literals") {
    std::string_view v = next();
    nixfe::Lint l = v == "warn" ? nixfe::Lint::Warn : v == "fatal" ? nixfe::Lint::Fatal : nixfe::Lint::Ignore;
    if (v != "warn" && v != "fatal" && v != "ignore")
      usage(composite::cat("option '", arg.substr(2), "' has invalid value '", v, "' (expected 'ignore', 'warn', or 'fatal')"));
    (arg == "--lint-absolute-path-literals" ? o.eval.lintAbsolutePaths : arg == "--lint-short-path-literals" ? o.eval.lintShortPaths : o.eval.lintUrls) = l;
  } else if (arg == "--system") o.eval.currentSystem = composite::Text(next());
  else if (arg == "--store-dir") o.store.storeDir = absPath(next()), o.storeDirSet = true;
  else if (arg == "--store") {
    std::string_view s = next();
    if (s == "dummy://") o.readOnly = o.store.dummy = true;
    else if (s.rfind("local?root=", 0) == 0) { o.store.realRoot = absPath(s.substr(11)); o.storeRootSet = true; }
    else if (s != "auto" && s != "local" && s != "daemon") { o.store.realRoot = absPath(s); o.storeRootSet = true; }
  } else if (arg == "--readonly-mode") o.readOnly = true;
  else if (arg == "--read-write-mode") o.readWrite = true;
  else if (arg == "-K" || arg == "--keep-failed") o.store.keepFailed = true;
  else if (arg == "-j" || arg == "--max-jobs" || arg == "--cores") { if (std::string_view v = next(); arg == "--cores") o.store.cores = toUnsigned(v); }
  else if (arg == "--no-opt") o.noOpt = true;
  else return arg == "-v" || arg == "--verbose" || arg == "-Q" || arg == "--no-build-output" || arg == "--quiet" ||
              arg == "--no-substitute" || arg == "--fallback" || arg == "-L" || arg == "--print-build-logs"; // taken, and nothing to do
  return true;
=======
/// Parse options shared by all evaluating commands. Returns false if `arg`
/// was not recognised.
bool parseCommon(Options &o, std::string_view arg, int &i, int argc, char **argv) {
  // A flag's values, as Nix's Args::processFlag counts them: "flag '--arg' requires 2 argument(s), but only 1 were
  // given" (-A is nix-instantiate's own, by getArg: "'-A' requires an argument")
  int took = 0, arity = arg == "--arg" || arg == "--argstr" || arg == "--option" ? 2 : 1;
  auto next = [&]() -> std::string_view {
    if (i + 1 >= argc)
      usage(arg == "-A" || arg == "--attr" ? composite::cat("'", arg, "' requires an argument")
                                           : composite::cat("flag '", arg, "' requires ", arity, " argument(s), but only ", took, " were given"));
    return took++, argv[++i];
  };
  // nix-instantiate's, nix-build's and nix-store's alike (eachArg's commands); --indirect Nix's too, with no effect
  if (arg == "--dry-run") o.dryRun = true;
  else if (arg == "--add-root") { if (i + 1 >= argc) usage("'--add-root' requires an argument"); o.addRoot = argv[++i]; }
  else if (arg == "--indirect") {}
  else if (arg == "--nix-cli") nixCli = o.store.quietBuilds = true; // the nix command's: builders' output kept for a failure's report
  else if (arg == "--nix-shell") o.nixShell = true; // nix-shell's (cli.nix's): its evaluation's inNixShell, no --add-root warning
  else if (arg == "-I" || arg == "--include") o.includes.append(composite::Text(next()));
  else if (arg.rfind("-I", 0) == 0 && arg.size() > 2) o.includes.append(composite::Text(arg.substr(2)));
  else if (arg == "--arg") o.argExprs.append({composite::Text(next()), composite::Text(next())}); // a braced list's order: the name, then the value
  else if (arg == "--argstr") o.argStrs.append({composite::Text(next()), composite::Text(next())});
  else if (arg == "-A" || arg == "--attr") o.attrPaths.append(composite::Text(next()));
  else if (arg == "-E" || arg == "--expr") o.fromArgs = true;
  else if (arg == "--apply") o.apply = composite::Text(next());
  else if (arg == "--version" || arg == "--help") about(arg == "--help");
  else if (arg == "--show-trace" || arg == "--no-show-trace") o.eval.showTrace = arg == "--show-trace";
  else if (arg == "--trace-verbose") o.eval.traceVerbose = true;
  else if (arg == "--abort-on-warn") o.eval.abortOnWarn = true;
  else if (arg == "--pure-eval" || arg == "--impure") o.eval.pureEval = arg == "--pure-eval";
  else if (arg == "--restrict-eval") o.eval.restrictEval = true;
  else if (arg == "--option" || arg == "--max-call-depth" || arg == "--extra-experimental-features" || arg == "--experimental-features") {
    std::string_view n = arg == "--option" ? next() : arg.substr(2), v = next(); // a setting as --option NAME VALUE, or as --NAME VALUE
    if (n == "max-call-depth") o.eval.maxCallDepth = toUnsigned(v);
    else if (n == "extra-experimental-features" || n == "experimental-features") // the features the evaluator has, by their words
      composite::eachWord(v.data(), uint32_t(v.size()), [&](const char *p, uint32_t k) { o.eval.pipeOperators |= std::string_view(p, k) == "pipe-operators", nixev::tomlTimestamps |= std::string_view(p, k) == "parse-toml-timestamps"; });
    else if (n == "system") o.eval.currentSystem = composite::Text(v);
    else if (n == "pure-eval") o.eval.pureEval = v == "true";
  } else if (arg == "--lint-absolute-path-literals" || arg == "--lint-short-path-literals" || arg == "--lint-url-literals") {
    std::string_view v = next();
    nixfe::Lint l = v == "warn" ? nixfe::Lint::Warn : v == "fatal" ? nixfe::Lint::Fatal : nixfe::Lint::Ignore;
    if (v != "warn" && v != "fatal" && v != "ignore")
      usage(composite::cat("option '", arg.substr(2), "' has invalid value '", v, "' (expected 'ignore', 'warn', or 'fatal')"));
    (arg == "--lint-absolute-path-literals" ? o.eval.lintAbsolutePaths : arg == "--lint-short-path-literals" ? o.eval.lintShortPaths : o.eval.lintUrls) = l;
  } else if (arg == "--system") o.eval.currentSystem = composite::Text(next());
  else if (arg == "--store-dir") o.store.storeDir = absPath(next()), o.storeDirSet = true;
  else if (arg == "--store") {
    std::string_view s = next();
    if (s == "dummy://") o.readOnly = o.store.dummy = true;
    else if (s.rfind("local?root=", 0) == 0) { o.store.realRoot = absPath(s.substr(11)); o.storeRootSet = true; }
    else if (s != "auto" && s != "local" && s != "daemon") { o.store.realRoot = absPath(s); o.storeRootSet = true; }
  } else if (arg == "--readonly-mode") o.readOnly = true;
  else if (arg == "--read-write-mode") o.readWrite = true;
  else if (arg == "-K" || arg == "--keep-failed") o.store.keepFailed = true;
  else if (arg == "-j" || arg == "--max-jobs" || arg == "--cores") { if (std::string_view v = next(); arg == "--cores") o.store.cores = toUnsigned(v); }
  else if (arg == "--no-opt") o.noOpt = true;
  else return arg == "-v" || arg == "--verbose" || arg == "-Q" || arg == "--no-build-output" || arg == "--quiet" ||
              arg == "--no-substitute" || arg == "--fallback" || arg == "-L" || arg == "--print-build-logs"; // taken, and nothing to do
  return true;
>>>>>>> b6ad99612ff099d86326a59de27c21cf2c5fb1d9
}

/// Each argument from start, scanned by OptScan.mlir: f(a, i) for one that is not an option (an option's values
/// are consumed here, i past them).
template <class F> void eachArg(Options &o, CmdState &c, int64_t cmd, int argc, char **argv, int start, F &&f) {
  int64_t recs[48]; // 6 cells a record; 8 records is the most one token writes
  for (int i = start; i < argc; i++) {
    std::string_view a = argv[i];
    int64_t n = mlnix_ts_opt(cmd, recs, 8, a.data(), a.size(), nullptr, 0, nullptr, 0, 0);
    if (n < 0) {
      int64_t nv = -n;
      if (i + nv >= argc) // Nix's Args::processFlag: "flag '--arg' requires 2 argument(s), but only 1 were given"
        usage(composite::cat("flag '", a, "' requires ", nv, " argument(s), but only ", argc - 1 - i, " were given"));
      n = mlnix_ts_opt(cmd, recs, 8, a.data(), a.size(), argv[i + 1], strlen(argv[i + 1]),
                      nv > 1 ? argv[i + 2] : nullptr, nv > 1 ? strlen(argv[i + 2]) : 0, nv);
      i += nv;
    }
    if (n > 0) applyRecs(o, c, recs, int(n - 1), a);
    else f(a, i);
  }
}

void finishOptions(Options &o) {
  if (o.eval.currentSystem.empty()) {
    const char *sys = getenv("NIX_SYSTEM");
    o.eval.currentSystem = sys ? composite::Text(sys) : composite::Text(MLNIX_SYSTEM); // tools/CMakeLists.txt's, as Nix's SYSTEM
  }
  // NIX_PATH and -I: -I's entries, then NIX_PATH's.
  if (const char *np = getenv("NIX_PATH")) o.includes.append(composite::Text(np));
  for (const composite::Text &inc : o.includes)
    for (auto &e : parseNixPath(inc)) o.eval.nixPath.append(composite::mv(e));
  for (auto &e : o.eval.nixPath)
    if (e.path.find("://") == composite::npos) e.path = absPath(e.path);
  if (o.noOpt) o.eval.optimize = false;
  // Store configuration.
  if (const char *sd = getenv("NIX_STORE_DIR") ? getenv("NIX_STORE_DIR") : getenv("NIX_STORE"); sd && !o.storeDirSet) o.store.storeDir = sd;
  if (const char *r = getenv("NIX_REMOTE"); r && std::string_view(r) == "dummy://") o.readOnly = o.store.dummy = true;
  // the store directory itself where it can be written (or made), else a chroot-style store under the user's data directory
  const composite::Text &sd = o.store.storeDir;
  if (const char *r = getenv("MLNIX_STORE_ROOT"); !o.storeRootSet && r) o.store.realRoot = r;
  else if (!o.storeRootSet && access(sd.c_str(), W_OK) != 0 && (access(sd.c_str(), F_OK) == 0 || access(nixstore::dirOf(sd).c_str(), W_OK) != 0))
    o.store.realRoot = composite::cat(nixsys::home(), "/.local/share/mlnix/root");
  if (const char *sd = getenv("MLNIX_STATE_DIR")) o.store.stateDir = sd;
  o.store.readOnly = o.readOnly;
  o.store.system = o.eval.currentSystem.clone();
}

AutoArgs buildAutoArgs(EvalState &st, const Options &o) {
  AutoArgs res; // a name given twice stands for its last value
  composite::Text cwd = nixsys::cwd();
  auto set = [&](std::string_view n, Value *v) { res.set(n.data(), uint32_t(n.size()), v, [&] { return st.copyString(n); }); };
  for (auto &[n, e] : o.argExprs) set(n, st.evalString(e, cwd, "«string»"));
  for (auto &[n, s] : o.argStrs) {
    Value *v = st.allocValue();
    st.mkString(*v, s);
    set(n, v);
  }
  return res;
}

/// findAlongAttrPath
Value *findAlongAttrPath(EvalState &st, std::string_view path, const AutoArgs &autoArgs,
                         Value &root) {
  composite::MutableSeries<composite::Text> comps;
  {
    composite::Text cur;
    bool quoted = false;
    for (char c : path) {
      if (c == '"') { quoted = !quoted; continue; }
      if (c == '.' && !quoted) { comps.append(composite::mv(cur)); cur.clear(); continue; }
      cur += c;
    }
    if (quoted) throw EvalError(composite::cat("missing closing quote in selection path '", path, "'"));
    if (!path.empty()) comps.append(composite::mv(cur));
  }
  Value *v = &root;
  for (auto &c : comps) {
    if (c.empty()) throw EvalError(composite::cat("empty attribute name in selection path '", path, "'"));
    Value *vNew = st.allocValue();
    st.autoCallFunction(autoArgs, *v, *vNew);
    v = vNew;
    st.forceValue(*v);
    composite::text::Reading index = nixsys::readUnsigned(c); // a list index is digits all through: no space, no sign
    bool isIndex = !c.empty() && composite::isAsciiDigit(c[0]) && index.consumed == c.size();
    if (!isIndex) {
      if (v->type != VType::Attrs)
        throw TypeError(composite::cat("the expression selected by the selection path '", path, "' should be a set but is ",
                                       EvalState::showType(*v)));
      const Attr *a = v->attrs->get(st.symbols.create(c));
      if (!a) throw EvalError(composite::cat("attribute '", c, "' in selection path '", path, "' not found"), nullptr,
                              st.didYouMean(c, v->attrs->begin(), sizeof(Attr), v->attrs->size()));
      v = a->value;
    } else {
      if (v->type != VType::List)
        throw TypeError(composite::cat("the expression selected by the selection path '", path, "' should be a list but is ",
                                       EvalState::showType(*v)));
      size_t idx = nixsys::stoValue("stoul", index);
      if (idx >= v->listSize()) throw EvalError(composite::cat("list index ", c, " in selection path '", path, "' is out of range"));
      v = v->list.elems[idx];
    }
  }
  return v;
}

struct DrvInfo {
  composite::Text drvPath, outputName;
  composite::MutableSeries<composite::Text> installs; // the outputs built and linked, in name order: nix-build's own one,
  int64_t installable = 0;                            // the nix command's outputs to install; the installable it came from
};

/// v as Nix's getDerivation sees it: a derivation is kept (each set once) and false is returned; true for anything else.
bool getDerivation(EvalState &st, Value &v, composite::MutableSeries<DrvInfo> &drvs, composite::WordTable<bool> &done) {
  st.forceValue(v);
  if (!st.isDerivation(v)) return true;
  if (!done.insert(uint64_t(uintptr_t(v.attrs)), true)) return false;
  DrvInfo d;
  const Attr *dp = v.attrs->get(st.s.drvPath);
  if (!dp) throw EvalError("derivation does not contain a 'drvPath' attribute");
  NixStringContext ctx;
  d.drvPath = st.coerceToString(*dp->value, ctx, false, false);
  d.outputName = "out";
  if (const Attr *on = v.attrs->get(st.s.outputName)) d.outputName = composite::Text(st.forceStringNoCtx(*on->value));
  auto field = [&](Value &s, const char *n) { st.forceValue(s); const Attr *a = s.type == VType::Attrs ? s.attrs->get(st.symbols.create(n)) : nullptr; return a ? a->value : nullptr; };
  Value *specified = nixCli ? field(v, "outputSpecified") : nullptr, *meta = nixCli ? field(v, "meta") : nullptr; // Nix's queryOutputs:
  Value *list = !nixCli || (specified && st.forceBool(*specified, nullptr)) ? nullptr : meta && field(*meta, "outputsToInstall") ? field(*meta, "outputsToInstall") : field(v, "outputs");
  nixstore::SortedSet names; // the one specified, else meta.outputsToInstall, else every output
  for (size_t i = 0; list && i < list->listSize(); i++) names.insert(st.forceStringNoCtx(*list->list.elems[i]));
  if (!list) names.insert(d.outputName);
  for (auto &n : names) d.installs.append(n.clone());
  drvs.append(composite::mv(d));
  return false;
}

void getDerivations(EvalState &st, Value &vIn, const AutoArgs &autoArgs, composite::MutableSeries<DrvInfo> &drvs, composite::WordTable<bool> &done) {
  Value v;
  st.autoCallFunction(autoArgs, vIn, v);
  if (!getDerivation(st, v, drvs, done)) return;
  if (v.type == VType::Attrs) {
    if (!done.insert(uint64_t(uintptr_t(v.attrs)), true)) return;
    for (const Attr *a : v.attrs->lexicographicOrder(st.symbols)) {
      if (getDerivation(st, *a->value, drvs, done) && a->value->type == VType::Attrs) {
        const Attr *r = a->value->attrs->get(st.symbols.create("recurseForDerivations"));
        if (r && st.forceBool(*r->value, nullptr)) getDerivations(st, *a->value, autoArgs, drvs, done);
      }
    }
  } else if (v.type == VType::List) {
    for (size_t i = 0; i < v.listSize(); i++)
      if (getDerivation(st, *v.list.elems[i], drvs, done)) getDerivations(st, *v.list.elems[i], autoArgs, drvs, done);
  } else {
    throw TypeError("expression does not evaluate to a derivation (or a set or list of those)");
  }
}

/// Nix's renderSize: the bytes in KiB, then in each larger unit while the number is above 1024, one decimal ("0.0 KiB",
/// "4.9 KiB", "1.9 MiB"); the same divisions as Nix's, so the same double rounds the same way.
composite::Text renderSize(uint64_t bytes) {
  double v = double(bytes) / 1024;
  const char *unit = "KMGTPEZYR";
  while (v > 1024 && unit[1]) v /= 1024, unit++;
  char buf[48];
  return composite::Text(buf, size_t(snprintf(buf, sizeof buf, "%.1f %ciB", v, *unit)));
}

composite::Text readStdin() {
  composite::Text text;
  nixsys::readInto(STDIN_FILENO, text);
  return text;
}


/// Locate the file argument (handles <lookup> and directories).
composite::Text lookupFileArg(EvalState &st, std::string_view s) {
  if (s.size() > 2 && s.front() == '<' && s.back() == '>')
    return st.findFile(*st.baseEnvValue("__nixPath"), *st.newString(s.substr(1, s.size() - 2)), nullptr);
  return absPath(s);
}

int runEvalCommandIn(Options &o, bool build, EvalState &st, nixstore::Store *store);

/// In a handler: the error being handled, written as the command line writes each kind (with `st`'s sources and traces
/// for an evaluation's), and the exit status 1.  Any other exception goes on up.
int reportError(EvalState *st) {
  try {
    throw;
  } catch (nixfe::ParseError &e) {
    lineToStderr(formatParseError(e));
  } catch (UsageError &e) { // Nix's handleExceptions: the error, then where to read the usage
    lineToStderr(composite::cat(formatError(st, e), "\nTry '", usageOf, " --help' for more information."));
  } catch (EvalError &e) {
    lineToStderr(formatError(st, e));
  } catch (nixstore::BuildError &e) { // each failed build, then each that failed by it, as Nix reports them; its status
    composite::Text t = composite::cat("error: ", e.what());
    if (nixCli && !e.log.empty()) { // the nix command's report: the builder's last lines and where the rest is
      t.put("\n       Last ").putInt(e.log.size()).put(" log lines:");
      for (auto &l : e.log) t.put("\n       > ").put(l);
      t.put("\n       For full logs, run:\n         nix log ").put(e.drvPath);
    }
    lineToStderr(t);
    for (auto &m : e.more) lineToStderr(composite::cat("error: ", m));
    return nixCli ? 1 : 100;
  } catch (nixstore::Error &e) { // (a message that starts a line of its own: a trace first, as Nix's "error:\n       … while")
    lineToStderr(composite::cat("error:", e.what()[0] == '\n' ? "" : " ", e.what()));
  }
  return 1;
}

int runEvalCommand(Options &o, bool build) {
  finishOptions(o);
  if (o.evalOnly && !o.readWrite) o.store.readOnly = true;
  // An evaluation never destroys its state: the process exits right after, and taking a module of a
  // million ops, the attribute uniquer and the arenas apart one object at a time cost 6.6% of a NixOS
  // evaluation (77de09c:docs/PERFORMANCE.md).  The one thing the destructor did, printing the statistics, is
  // done here.  `build` keeps the ordinary teardown.  The store lives as long as the state.
  nixstore::Store *store = new nixstore::Store(o.store);
  EvalState *stp = new EvalState(std::move(o.eval), store); // the settings are the state's from here on
  struct Teardown {
    EvalState *st;
    nixstore::Store *store;
    bool leak;
    ~Teardown() {
      if (!leak) {
        delete st;
        delete store;
      } else if (st->statsEnabled) st->printStats();
    }
  } teardown{stp, store, !build};
  EvalState &st = *stp;
  try {
    return runEvalCommandIn(o, build, st, store);
  } catch (...) {
    return reportError(&st);
  }
}

int runEvalCommandIn(Options &o, bool build, EvalState &st, nixstore::Store *store) {
  auto autoArgs = buildAutoArgs(st, o);
  if (o.attrPaths.empty()) o.attrPaths.append("");


  auto handleParsed = [&](composite::Text text, std::string_view baseDir, std::string_view name,
                          std::string_view path) -> Value * {
    nixfe::Origin *origin = nixfe::newOrigin();
    origin->name = composite::Text(name);
    origin->path = composite::Text(path);
    origin->baseDir = composite::Text(baseDir);
    origin->text = nixfe::Source::fromString(composite::mv(text));
    st.origins.append(origin);
    if (o.parseOnly) {
      st.lowerToMLIR(origin); // static checks (undefined variables), like bindVars
      nixfe::ParseOptions po = st.parseOptions();
      po.lintAbsolutePaths = po.lintShortPaths = po.lintUrls = nixfe::Lint::Ignore; // warned once, above
      composite::Text shown;
      nixfe::showSource(shown, origin, po);
      shown.put('\n');
      nixsys::toStdout(shown.data(), shown.size());
      return nullptr;
    }
    // The IR is printed whole: a deferred body would print as an empty shell, which is not the program.
    if (o.emitMLIR) st.settings.deferBodies = false;
    auto op = st.lowerToMLIR(origin);
    if (o.emitMLIR) {
      mlir::OpPrintingFlags flags;
      flags.enableDebugInfo(false);
      op->print(llvm::outs(), flags);
      llvm::outs() << "\n";
      llvm::outs().flush();
      return nullptr;
    }
    return st.evalExprOp(op);
  };

  // The roots, read and evaluated in turn: stdin, or each --expr text, or each file.
  if (!o.readStdin && !o.fromArgs && o.files.empty()) o.files.append("./default.nix");
  auto rootOf = [&](uint32_t i) -> Value * {
    if (o.readStdin) return handleParsed(readStdin(), nixsys::cwd(), "«stdin»", "");
    std::string_view f = o.files[i];
    if (o.fromArgs) return handleParsed(composite::Text(f), nixsys::cwd(), "«string»", "");
    composite::Text p = lookupFileArg(st, f);
    if (o.findFile) return lineToStdout(p), nullptr;
    if (p.starts_with("/__corepkgs__/")) return st.evalFile(p); // <nix/...>: an embedded corepkg, no file to read
    composite::Text resolved = st.resolveExprPath(st.realisePath(p, nullptr));
    if (resolved.size() > 5 && resolved.substr(resolved.size() - 5) == ".mlir") return st.evalMLIRFile(resolved, "");
    composite::Text text = nixstore::readFile(resolved);
    return handleParsed(composite::mv(text), nixstore::dirOf(resolved), resolved, resolved);
  };

  AutoArgs withIn; // nix-shell's (takesNixShellAttr): a function whose formals name inNixShell gets it true as well
  autoArgs.each([&](const AutoArgs::Row &r) { withIn.set(r.key, r.len, r.v, [&] { return r.key; }); }), withIn.set("inNixShell", 10, &st.vTrue, [] { return "inNixShell"; });
  auto argsFor = [&](Value &x) -> const AutoArgs & { // (its formals: functionArgs')
    Value fa;
    return o.nixShell && (st.forceValue(x), x.type == VType::Lambda) && (st.callFunction(*st.baseEnvValue("__functionArgs"), x, fa, nullptr), fa.attrs->get(st.symbols.create("inNixShell"))) ? withIn : autoArgs;
  };
  int rootNr = 0, installNr = 0; // installNr: the installable (a root by an attribute path), as the nix command counts
  composite::MutableSeries<DrvInfo> builds; // nix-build's derivations, built together after the evaluation
  for (uint32_t i = 0, nRoots = o.readStdin ? 1 : o.files.size(); i < nRoots; i++) {
    Value *root = rootOf(i);
    if (!root) continue;
    for (auto &ap : o.attrPaths) {
      Value &v = *findAlongAttrPath(st, ap, argsFor(*root), *root);
      st.forceValue(v);
      NixStringContext ctx;
      installNr++;
      if (o.evalOnly) {
        Value vRes, applied, &arg = *st.allocValue(); // --apply's argument on the heap: its result may keep it (v: { x = v; })
        if (autoArgs.empty()) vRes = v;
        else st.autoCallFunction(autoArgs, v, vRes);
        if (!o.apply.empty()) arg = vRes, st.callFunction(*handleParsed(o.apply.clone(), nixsys::cwd(), "«string»", ""), arg, applied, nullptr), vRes = applied, st.forceValue(vRes);
        if (o.raw) {
          composite::Text raw;
          try { raw = st.coerceToString(vRes, ctx, false, true); }
          catch (EvalError &e) { if (nixEval) e.addTrace(nullptr, "while generating the eval command output"); throw; }
          nixsys::toStdout(raw.data(), raw.size());
        } else if (o.xml) {
          composite::Text xml;
          try {
            st.printValueAsXML(xml, vRes, o.strict, o.location, ctx);
          } catch (...) {
            nixsys::toStdout(xml.data(), xml.size()); // the part a stream had taken before the error stays on standard output
            throw;
          }
          nixsys::toStdout(xml.data(), xml.size());
        } else if (o.json) {
          JsonOut js;
          st.printValueAsJSON(js, vRes, o.strict, ctx, true);
          nixsys::lineToStdout(js.view().data(), js.view().size());
          fflush(stdout);
        } else {
          if (o.strict && !nixEval) st.forceValueDeep(vRes); // nix eval's printer forces as it goes, a nested error shown «error: ...»
          composite::WordTable<char> seen; // the sets and lists met, by address
          composite::Text shown;
          try {
            if (nixEval) shown = st.printValueForTrace(vRes, true);
            else st.printValue(shown, vRes, &seen);
          } catch (...) {
            nixsys::toStdout(shown.data(), shown.size()); // as above
            throw;
          }
          nixsys::lineToStdout(shown.data(), shown.size());
          fflush(stdout);
        }
      } else {
        composite::MutableSeries<DrvInfo> drvs;
        composite::WordTable<bool> done; // the sets met, by address
        getDerivations(st, v, argsFor(v), drvs, done);
        for (auto &d : drvs) {
          if (!build) {
            composite::Text out = d.drvPath.clone();
            if (!o.addRoot.empty()) out = permRoot(*store, d.drvPath, o.addRoot, ++rootNr);
            else if (!o.nixShell) gcWarning();
            if (d.outputName != "out") out.put('!').put(d.outputName);
            lineToStdout(out);
          } else d.installable = installNr - 1, builds.append(composite::mv(d)); // built together, as Nix's buildPaths
        }
      }
    }
  }
  if (!build) return 0;
  composite::MutableSeries<composite::Text> drvPaths;
  for (auto &d : builds) drvPaths.append(d.drvPath.clone());
  store->buildPaths(drvPaths, o.dryRun);
  for (uint32_t k = 0; !o.dryRun && k < builds.size(); k++) { // the links, once every build is done: nix-build's
    auto outs = store->buildDerivation(builds[k].drvPath);      // result, result-2, ...; the nix command's result,
    for (auto &name : builds[k].installs) {                     // result-1, each output not out by its name
      const composite::Text &outPath = outs.at(name);
      composite::Text link = o.outLink.clone();
      if (nixCli ? builds[k].installable > 0 : k > 0) link.put('-').putInt(nixCli ? builds[k].installable : int64_t(k) + 1);
      if (name != "out") link.put('-').put(name);
      if (!o.noOutLink) store->addPermRoot(outPath, absPath(link));
      if (!nixCli || o.printOutPaths) lineToStdout(outPath);
    }
  }
  return 0;
}

int cmdInstantiate(int argc, char **argv, int start, bool build) {
  Options o;
  CmdState c;
  usageOf = build ? "nix-build" : "nix-instantiate";
<<<<<<< HEAD
  eachArg(o, c, 1, argc, argv, start, [&](auto a, int &i) {
    if (a == "--add-root") { if (++i >= argc) usage("--add-root requires an argument"); o.addRoot = argv[i]; }
    else if (a == "-o" || a == "--out-link") { if (++i >= argc) usage("--out-link requires an argument"); o.outLink = argv[i]; }
||||||| e9dcb6a
  eachArg(o, argc, argv, start, [&](auto a, int &i) {
    if (a == "--eval" || a == "--eval-only") o.evalOnly = true;
    else if (a == "--parse" || a == "--parse-only") { o.parseOnly = true; o.evalOnly = true; }
    else if (a == "--emit-mlir") { o.emitMLIR = true; o.evalOnly = true; }
    else if (a == "--strict") o.strict = true;
    else if (a == "--json") o.json = true;
    else if (a == "--xml") o.xml = true;
    else if (a == "--raw") o.raw = true;
    else if (a == "--no-location") o.location = false;
    else if (a == "--find-file") o.findFile = true;
    else if (a == "--dry-run") o.dryRun = true;
    else if (a == "--add-root") { if (++i >= argc) usage("'--add-root' requires an argument"); o.addRoot = argv[i]; }
    else if (a == "--indirect") {}
    else if (a == "-o" || a == "--out-link") { if (++i >= argc) usage(composite::cat("'", a, "' requires an argument")); o.outLink = argv[i]; }
    else if (a == "--no-out-link") o.noOutLink = true;
    else if (a == "--nix-cli") nixCli = true, o.store.quietBuilds = true;
    else if (a == "--print-out-paths") o.printOutPaths = true;
=======
  eachArg(o, argc, argv, start, [&](auto a, int &i) {
    if (a == "--eval" || a == "--eval-only") o.evalOnly = true;
    else if (a == "--parse" || a == "--parse-only") { o.parseOnly = true; o.evalOnly = true; }
    else if (a == "--emit-mlir") { o.emitMLIR = true; o.evalOnly = true; }
    else if (a == "--strict") o.strict = true;
    else if (a == "--json") o.json = true;
    else if (a == "--xml") o.xml = true;
    else if (a == "--raw") o.raw = true;
    else if (a == "--no-location") o.location = false;
    else if (a == "--find-file") o.findFile = true;
    else if (a == "-o" || a == "--out-link") { if (++i >= argc) usage(composite::cat("'", a, "' requires an argument")); o.outLink = argv[i]; }
    else if (a == "--no-out-link") o.noOutLink = true;
    else if (a == "--print-out-paths") o.printOutPaths = true;
>>>>>>> b6ad99612ff099d86326a59de27c21cf2c5fb1d9
    else if (a == "-") o.readStdin = true;
    else if (a.size() > 1 && a[0] == '-') usage(composite::cat("unrecognised flag '", a, "'")); // an expression too (-E takes none)
    else o.files.append(composite::Text(a));
  });
  if (o.parseOnly && o.files.empty() && !o.fromArgs) o.readStdin = true;
  return runEvalCommand(o, build);
}

extern "C" int64_t mlnix_ts_printenv(const int64_t *envs, int64_t nenv, const int64_t *args, int64_t nargs, char *into, int64_t cap);
int cmdStore(int argc, char **argv, int start) {
  Options o;
<<<<<<< HEAD
  CmdState c;
  eachArg(o, c, 2, argc, argv, start, [&](auto a, int &) { c.args.append(composite::Text(a)); });
||||||| e9dcb6a
  std::string_view op;
  composite::MutableSeries<composite::Text> args;
  std::string_view q; // the --query kind, by its long name: as Nix's opQuery, the last given
  bool includeOutputs = false, recursive = false;
  int gcPrint = 0; // --gc --print-dead 1, --print-live 2
  usageOf = "nix-store";
  composite::Text bad; // the first flag no operation takes
  eachArg(o, argc, argv, start, [&](auto a, int &i) {
    if (a == "--add" || a == "--add-fixed" || a == "--realise" || a == "-r" || a == "--query" || a == "-q" ||
        a == "--dump" || a == "--gc" || a == "--delete" || a == "--verify-path" || a == "--print-env" ||
        a == "--restore" || a == "--read-log" || a == "-l" || a == "--dump-db" || a == "--verify")
      op = a == "-r" ? "--realise" : a == "-q" ? "--query" : a == "-l" ? "--read-log" : a;
    else if (a == "--references" || a == "--requisites" || a == "-R" || a == "--referrers" || a == "--deriver" || a == "-d" || a == "--outputs" || a == "--hash" || a == "--size") {
      std::string_view k = a == "-R" ? "--requisites" : a == "-d" ? "--deriver" : a;
      if (!q.empty() && q != k) usage(composite::cat("query type '", a, "' conflicts with earlier flag"));
      q = k;
    } else if (a == "--include-outputs") includeOutputs = true;
    else if (a == "--print-dead" || a == "--print-live") gcPrint = a == "--print-dead" ? 1 : 2;
    else if (a == "--recursive") recursive = true;
    else if (a == "--dry-run") o.dryRun = true;
    else if (a == "--nix-cli") nixCli = o.store.quietBuilds = true; // the nix command's: builders' output kept for a failure's report
    else if (a == "--nix-env") o.store.quietMissing = true; // nix-env's builds: Nix's buildPaths alone (no missing, no warning)
    else if (a == "--add-root") { if (++i >= argc) usage("'--add-root' requires an argument"); o.addRoot = argv[i]; }
    else if (a == "--indirect") {} // Nix's: accepted, no effect
    else if (a.size() > 1 && a[0] == '-') bad = bad.empty() ? composite::Text(a) : composite::mv(bad); // Nix: the operation first, then "unknown flag"
    else args.append(composite::Text(a));
  });
  if (op.empty()) usage("no operation specified");
  if (!bad.empty()) usage(composite::cat("unknown flag '", bad, "'"));
=======
  std::string_view op;
  composite::MutableSeries<composite::Text> args;
  std::string_view q; // the --query kind, by its long name: as Nix's opQuery, the last given
  bool includeOutputs = false, recursive = false;
  int gcPrint = 0; // --gc --print-dead 1, --print-live 2
  usageOf = "nix-store";
  composite::Text bad; // the first flag no operation takes
  eachArg(o, argc, argv, start, [&](auto a, int &i) {
    if (a == "--add" || a == "--add-fixed" || a == "--realise" || a == "-r" || a == "--query" || a == "-q" ||
        a == "--dump" || a == "--gc" || a == "--delete" || a == "--verify-path" || a == "--print-env" ||
        a == "--restore" || a == "--read-log" || a == "-l" || a == "--dump-db" || a == "--verify")
      op = a == "-r" ? "--realise" : a == "-q" ? "--query" : a == "-l" ? "--read-log" : a;
    else if (a == "--references" || a == "--requisites" || a == "-R" || a == "--referrers" || a == "--deriver" || a == "-d" || a == "--outputs" || a == "--hash" || a == "--size") {
      std::string_view k = a == "-R" ? "--requisites" : a == "-d" ? "--deriver" : a;
      if (!q.empty() && q != k) usage(composite::cat("query type '", a, "' conflicts with earlier flag"));
      q = k;
    } else if (a == "--include-outputs") includeOutputs = true;
    else if (a == "--print-dead" || a == "--print-live") gcPrint = a == "--print-dead" ? 1 : 2;
    else if (a == "--recursive") recursive = true;
    else if (a == "--nix-env") o.store.quietMissing = true; // nix-env's builds: Nix's buildPaths alone (no missing, no warning)
    else if (a.size() > 1 && a[0] == '-') bad = bad.empty() ? composite::Text(a) : composite::mv(bad); // Nix: the operation first, then "unknown flag"
    else args.append(composite::Text(a));
  });
  if (op.empty()) usage("no operation specified");
  if (!bad.empty()) usage(composite::cat("unknown flag '", bad, "'"));
>>>>>>> b6ad99612ff099d86326a59de27c21cf2c5fb1d9
  finishOptions(o);
  int gcPrint = c.gcPrint; // --gc --print-dead 1, --print-live 2
  bool queryRefs = c.q & OQ_REFS, queryReqs = c.q & OQ_REQS, queryReferrers = c.q & OQ_REFERRERS, queryDeriver = c.q & OQ_DERIVER,
       queryOutputs = c.q & OQ_OUTPUTS, queryHash = c.q & OQ_HASH, querySize = c.q & OQ_SIZE, includeOutputs = c.q & OQ_INCLOUT;
  nixstore::Store store(o.store);
  auto toStore = [&](std::string_view p) {
    composite::Text ap(p);
    if (!nixstore::isInStore(store.storeDir(), ap)) {
      ap = absPath(p);
      if (composite::Text t = nixsys::readLink(ap); !t.empty()) ap = store.toLogical(t); // a result link, into the (perhaps chroot) store
    }
    return nixstore::toStorePath(store.storeDir(), ap);
  };
  auto validInfo = [&](const composite::Text &p) { auto i = store.queryPathInfo(p); return i ? i : throw nixstore::Error(composite::cat("path '", p, "' is not valid")); };
  try {
    if (c.op == "--add") {
      for (auto &a : c.args) lineToStdout(store.addToStore(nixstore::baseNameOf(absPath(a)), absPath(a)));
    } else if (c.op == "--add-fixed") {
      if (c.args.empty()) usage("--add-fixed requires an algorithm");
      auto algo = nixstore::parseHashAlgo(c.args[0]);
      if (!algo) usage(composite::cat("unknown hash algorithm '", c.args[0], "'"));
      for (size_t i = 1; i < c.args.size(); i++)
        lineToStdout(store.addToStore(nixstore::baseNameOf(absPath(c.args[i])), absPath(c.args[i]), nixstore::FileIngestionMethod::Flat, *algo));
    } else if (c.op == "--realise") {
      for (auto &a : c.args) {
        composite::Text p = toStore(a);
        if (p.size() > 4 && p.substr(p.size() - 4) == ".drv") {
          for (auto &[n, out] : store.buildDerivation(p)) lineToStdout(out);
        } else {
          store.ensurePath(p);
          lineToStdout(p);
        }
      }
<<<<<<< HEAD
    } else if (c.op == "--query") {
||||||| e9dcb6a
    } else if (op == "--realise") { // Nix's: what will be built, the builds, the warning, then each path's outputs
      composite::MutableSeries<composite::Text> paths, drvPaths;
      for (auto &a : args) paths.append(toStore(a));
      for (auto &p : paths) if (p.ends_with(".drv")) drvPaths.append(p.clone());
      store.buildPaths(drvPaths, o.dryRun);
      for (auto &p : paths) if (!p.ends_with(".drv")) store.ensurePath(p);
      if (o.dryRun) return 0;
      if (o.addRoot.empty() && !o.store.quietMissing) gcWarning(); // Nix's realisePath: after the builds, before their paths
      int rootNr = 0; // with --add-root R: each path's root R (R-N from the second on, -OUTPUT past out), printed for it
      auto put = [&](const composite::Text &out, std::string_view output) { lineToStdout(o.addRoot.empty() ? out.clone() : permRoot(store, out, o.addRoot, rootNr, output)); };
      for (auto &p : paths)
        if (++rootNr; !p.ends_with(".drv")) put(p, "");
        else for (auto &[n, out] : store.buildDerivation(p)) put(out, n);
    } else if (op == "--query") {
=======
    } else if (op == "--realise") { // Nix's: what will be built, the builds, the warning, then each path's outputs
      composite::MutableSeries<composite::Text> paths, drvPaths;
      for (auto &a : args) paths.append(toStore(a));
      for (auto &p : paths) if (p.ends_with(".drv")) drvPaths.append(p.clone());
      store.buildPaths(drvPaths, o.dryRun);
      for (auto &p : paths) if (!p.ends_with(".drv")) store.ensurePath(p);
      if (o.dryRun) return 0;
      if (o.addRoot.empty() && !o.store.quietMissing && !o.nixShell) gcWarning(); // Nix's realisePath: after the builds, before their paths
      int rootNr = 0; // with --add-root R: each path's root R (R-N from the second on, -OUTPUT past out), printed for it
      auto put = [&](const composite::Text &out, std::string_view output) { lineToStdout(o.addRoot.empty() ? out.clone() : permRoot(store, out, o.addRoot, rootNr, output)); };
      for (auto &p : paths)
        if (++rootNr; !p.ends_with(".drv")) put(p, "");
        else for (auto &[n, out] : store.buildDerivation(p)) put(out, n);
    } else if (op == "--query") {
>>>>>>> b6ad99612ff099d86326a59de27c21cf2c5fb1d9
      nixstore::SortedSet out;
      composite::MutableSeries<composite::Text> ordered;
      for (auto &a : c.args) {
        composite::Text p = toStore(a);
        if (queryRefs) {
          for (auto info = validInfo(p); auto &r : info->references) out.insert(r);
        } else if (queryReqs) {
          auto c = store.computeFSClosure(nixstore::SortedSet::of(p), includeOutputs);
          out.insert(c.begin(), c.end());
        } else if (queryReferrers) {
          auto r = store.queryReferrers(p);
          out.insert(r.begin(), r.end());
        } else if (queryDeriver) {
          auto info = store.queryPathInfo(p);
          ordered.append(info && !info->deriver.empty() ? info->deriver.clone() : composite::Text("unknown-deriver"));
        } else if (queryOutputs) {
          const auto &d = store.readDerivation(p);
          for (auto &[n, o2] : d.outputs) ordered.append(o2.path.clone());
        } else if (queryHash || querySize) {
          auto info = validInfo(p);
          ordered.append(queryHash ? info->narHash.to_string(nixstore::HashFormat::Nix32, true)
                                      : composite::str(info->narSize));
        } else {
          ordered.append(composite::mv(p));
        }
      }
      for (auto &p : out) lineToStdout(p);
      for (auto &p : ordered) lineToStdout(p);
    } else if (c.op == "--dump") {
      for (auto &a : c.args)
        nixstore::dumpPath(absPath(a), [](std::string_view d) { nixsys::toStdout(d.data(), d.size()); });
    } else if (c.op == "--restore") {
      if (c.args.size() != 1) usage("--restore requires a path");
      nixstore::restorePath(absPath(c.args[0]), readStdin());
    } else if (c.op == "--gc") {
      composite::MutableSeries<composite::Text> deleted; // a sweep's paths, in its order; nothing is deleted when one prints
      store.collectGarbage(gcPrint != 0, deleted);
      // As nix-store prints them: --print-dead and --print-live the paths, sorted, on stdout; a sweep its paths on stderr
      // and its count on stdout (Nix adds the bytes freed, which this store does not count).
      nixstore::SortedSet dead(deleted.begin(), deleted.end()), live;
      if (gcPrint == 2) for (auto &p : store.allValidPaths()) if (!dead.count(p)) live.insert(p);
      if (gcPrint) for (auto &p : gcPrint == 2 ? live : dead) lineToStdout(p);
      else for (auto &d : deleted) lineToStderr(composite::cat("deleting '", d, "'"));
      if (!gcPrint) lineToStdout(composite::cat(deleted.size(), " store paths deleted"));
    } else if (c.op == "--delete") {
      for (auto &a : c.args) {
        composite::Text p = toStore(a);
        if (!store.deletePath(p)) throw nixstore::Error(composite::cat("cannot delete path '", p, "' since it is still alive"));
      }
    } else if (c.op == "--verify-path" || c.op == "--verify") {
      int bad = 0;
      composite::MutableSeries<composite::Text> paths = c.args.empty() ? store.allValidPaths() : composite::MutableSeries<composite::Text>{};
      for (auto &a : c.args) paths.append(toStore(a));
      for (auto &p : paths) {
        auto info = store.queryPathInfo(p);
        if (!info) { lineToStderr(composite::cat("path '", p, "' is not valid")); bad++; continue; }
        auto [h, n] = nixstore::hashPath(store.toReal(p));
        if (!(h == info->narHash)) {
          lineToStderr(composite::cat("path '", p, "' was modified! expected hash '", info->narHash.to_string(nixstore::HashFormat::Nix32, true),
                   "', got '", h.to_string(nixstore::HashFormat::Nix32, true), "'"));
          bad++;
        }
      }
      return bad ? 1 : 0;
    } else if (c.op == "--print-env") {
      for (auto &a : c.args) {
        const auto &d = store.readDerivation(toStore(a));
        composite::MutableSeries<int64_t> envs, xs; // windows: (key, value) per variable, then the arguments
        for (auto &[k, v] : d.env) for (const composite::Text *t : {&k, &v}) envs.append(int64_t(intptr_t(t->data()))), envs.append(t->size());
        for (auto &x : d.args) xs.append(int64_t(intptr_t(x.data()))), xs.append(x.size());
        nixsys::toStdout(drained([&](char *p, int64_t cap) { return mlnix_ts_printenv(envs.data(), d.env.size(), xs.data(), d.args.size(), p, cap); }));
      }
    } else if (c.op == "--read-log") { // Nix's: a derivation's build log (an output's: its deriver's), as its builder wrote it
      for (auto &a : c.args) {
        composite::Text p = toStore(a), d = p.ends_with(".drv") ? p.clone() : composite::Text(), f;
        if (d.empty()) if (auto info = store.queryPathInfo(p)) d = info->deriver.clone();
        if (d.empty() || !nixstore::pathExists(f = store.logFile(d))) throw nixstore::Error(composite::cat("build log of '", p, "' is not available"));
        if (nixCli) lineToStderr(composite::cat("got build log for '", p, "' from 'local'")); // nix log's
        nixsys::toStdout(nixstore::readFile(f));
      }
    } else {
      usage(composite::cat("operation '", c.op, "' is not supported by mlnix")); // --dump-db
    }
  } catch (...) {
    return reportError(nullptr);
  }
  return 0;
}

<<<<<<< HEAD
/// nix-hash as Nix's compatNixHash, and `nix hash path|file` (cli.nix passes `mlnix hash path|file ...`): each path's
/// hash, of its NAR serialisation or with --flat (`file`) of its bytes, in --type's algorithm (nix-hash: MD5 when none;
/// nix hash: SHA-256), in the last of --base16, --base32, --base64 and --sri given (nix-hash: base16 when none; nix hash:
/// SRI), a digest past 20 bytes XOR-folded to 20 with --truncate.  With --to-base16/32/64/sri each argument is a hash, rewritten.
int cmdHash(int argc, char **argv, int start) {
  usageOf = "nix-hash";
  std::string_view mode = start == 2 && argc > 2 && (std::string_view(argv[2]) == "path" || std::string_view(argv[2]) == "file") ? argv[start++] : "";
  composite::Maybe<nixstore::HashAlgo> algo;
  nixstore::HashFormat fmt = mode.empty() ? nixstore::HashFormat::Base16 : nixstore::HashFormat::SRI;
  bool flat = mode == "file", truncate = false, to = false;
  composite::MutableSeries<composite::Text> args;
  for (int i = start; i < argc; i++) {
    std::string_view a = argv[i], f = a.substr(a.rfind('-') + 1); // --base16, --to-base16: base16
    if (a == "--version" || a == "--help") about(a == "--help");
    else if (a == "--type") algo = i + 1 < argc ? algoOf(argv[++i]) : (usage("'--type' requires an argument"), nixstore::HashAlgo());
    else if (a == "--flat" || a == "--truncate") (a == "--flat" ? flat : truncate) = true;
    else if ((a == composite::cat("--", f) || a == composite::cat("--to-", f)) && (f == "base16" || f == "base32" || f == "base64" || f == "sri")) {
      to = to || a.rfind("--to-", 0) == 0;
      fmt = f == "base16" ? nixstore::HashFormat::Base16 : f == "base32" ? nixstore::HashFormat::Nix32 : f == "base64" ? nixstore::HashFormat::Base64 : nixstore::HashFormat::SRI;
    } else if (!a.empty() && a[0] == '-') usage(composite::cat("unrecognised flag '", a, "'"));
    else args.append(composite::Text(a));
  }
  nixstore::HashAlgo ha = algo.value_or(mode.empty() && !to ? nixstore::HashAlgo::MD5 : nixstore::HashAlgo::SHA256);
  try {
    for (auto &a : args) {
      if (to) {
        if (!algo && a.find(':') == composite::npos && a.find('-') == composite::npos)
          throw nixstore::Error(composite::cat("hash '", a, "' does not include a type, nor is the type otherwise known from context"));
        lineToStdout(nixstore::parseHash(a, ha).to_string(fmt, fmt == nixstore::HashFormat::SRI));
        continue;
      }
      composite::Text p = absPath(a); // a path's NAR: Nix opens it first (a symlink itself), its words when it is not there
      if (struct stat st; !flat && lstat(p.c_str(), &st) != 0) throw nixstore::Error(composite::cat("opening file \"", p, "\": ", strerror(errno)));
      nixstore::Hash h = flat ? nixstore::hashFile(ha, a, true) : nixstore::hashPath(p, nullptr, ha).a; // --flat: the path as given, as Nix reads it
      lineToStdout((truncate && h.size() > 20 ? nixstore::compressHash(h, 20) : h).to_string(fmt, fmt == nixstore::HashFormat::SRI));
    }
  } catch (...) {
    return reportError(nullptr);
  }
  return 0;
}

int cmdDerivationShow(int argc, char **argv, int start) {
  Options o;
  CmdState c;
  eachArg(o, c, 0, argc, argv, start, [&](auto a, int &) { c.args.append(composite::Text(a)); });
  finishOptions(o);
  nixstore::Store store(o.store);
  nixsys::toStdout("{"); // a derivation at a time, as it was: one that cannot be read leaves the ones before it on standard output
  bool first = true;
  for (auto &a : c.args) {
    composite::Text p = nixstore::isInStore(store.storeDir(), a) ? a.clone() : absPath(a);
    const auto &d = store.readDerivation(p);
    composite::Text j = nixstore::derivationToJSON(store.storeDir(), p, d);
    nixsys::toStdout(first ? "" : ",");
    nixsys::toStdout(j.data() + 1, uint32_t(j.size() - 2));
    first = false;
  }
  nixsys::toStdout("}\n");
  return 0;
}

||||||| e9dcb6a
/// nix-hash as Nix's compatNixHash, and `nix hash path|file` (cli.nix passes `mlnix hash path|file ...`): each path's
/// hash, of its NAR serialisation or with --flat (`file`) of its bytes, in --type's algorithm (nix-hash: MD5 when none;
/// nix hash: SHA-256), in the last of --base16, --base32, --base64 and --sri given (nix-hash: base16 when none; nix hash:
/// SRI), a digest past 20 bytes XOR-folded to 20 with --truncate.  With --to-base16/32/64/sri each argument is a hash, rewritten.
int cmdHash(int argc, char **argv, int start) {
  usageOf = "nix-hash";
  std::string_view mode = start == 2 && argc > 2 && (std::string_view(argv[2]) == "path" || std::string_view(argv[2]) == "file") ? argv[start++] : "";
  composite::Maybe<nixstore::HashAlgo> algo;
  nixstore::HashFormat fmt = mode.empty() ? nixstore::HashFormat::Base16 : nixstore::HashFormat::SRI;
  bool flat = mode == "file", truncate = false, to = false;
  composite::MutableSeries<composite::Text> args;
  for (int i = start; i < argc; i++) {
    std::string_view a = argv[i], f = a.substr(a.rfind('-') + 1); // --base16, --to-base16: base16
    if (a == "--version" || a == "--help") about(a == "--help");
    else if (a == "--type") algo = i + 1 < argc ? algoOf(argv[++i]) : (usage("'--type' requires an argument"), nixstore::HashAlgo());
    else if (a == "--flat" || a == "--truncate") (a == "--flat" ? flat : truncate) = true;
    else if ((a == composite::cat("--", f) || a == composite::cat("--to-", f)) && (f == "base16" || f == "base32" || f == "base64" || f == "sri")) {
      to = to || a.rfind("--to-", 0) == 0;
      fmt = f == "base16" ? nixstore::HashFormat::Base16 : f == "base32" ? nixstore::HashFormat::Nix32 : f == "base64" ? nixstore::HashFormat::Base64 : nixstore::HashFormat::SRI;
    } else if (!a.empty() && a[0] == '-') usage(composite::cat("unrecognised flag '", a, "'"));
    else args.append(composite::Text(a));
  }
  nixstore::HashAlgo ha = algo.value_or(mode.empty() && !to ? nixstore::HashAlgo::MD5 : nixstore::HashAlgo::SHA256);
  try {
    for (auto &a : args) {
      if (to) {
        if (!algo && a.find(':') == composite::npos && a.find('-') == composite::npos)
          throw nixstore::Error(composite::cat("hash '", a, "' does not include a type, nor is the type otherwise known from context"));
        lineToStdout(nixstore::parseHash(a, ha).to_string(fmt, fmt == nixstore::HashFormat::SRI));
        continue;
      }
      composite::Text p = absPath(a); // a path's NAR: Nix opens it first (a symlink itself), its words when it is not there
      if (struct stat st; !flat && lstat(p.c_str(), &st) != 0) throw nixstore::Error(composite::cat("opening file \"", p, "\": ", strerror(errno)));
      nixstore::Hash h = flat ? nixstore::hashFile(ha, a, true) : nixstore::hashPath(p, nullptr, ha).a; // --flat: the path as given, as Nix reads it
      lineToStdout((truncate && h.size() > 20 ? nixstore::compressHash(h, 20) : h).to_string(fmt, fmt == nixstore::HashFormat::SRI));
    }
  } catch (...) {
    return reportError(nullptr);
  }
  return 0;
}

=======
>>>>>>> b6ad99612ff099d86326a59de27c21cf2c5fb1d9
extern "C" int64_t mlnix_ts_help(char *into, int64_t cap);
void printHelp() { nixsys::toStdout(drained(mlnix_ts_help)); }

extern "C" int64_t mlnix_ts_nixlist(const int64_t *wins, int64_t n, char *into, int64_t cap);
extern "C" int64_t mlnix_ts_args(char **argv, int64_t argc, int64_t cmd, char **out);
int realMain(int argc, char **argv) {
  composite::Text prog = nixstore::baseNameOf(argv[0]);
  // `mlnix hash` is the nix CLI's hash (cli.nix), not a C++ command; the legacy programs are nix-X, dispatched as "__X"
  bool nixHashCmd = prog == "mlnix" && argc > 1 && std::string_view(argv[1]) == "hash";
  if (nixHashCmd || prog == "nix" || prog == "nix-collect-garbage" || prog == "nix-prefetch-url" || prog == "nix-env" || prog == "nix-shell" || prog == "nix-hash") { // Nix: lib/Corepkgs/cli.nix, on argv as a Nix list
    composite::MutableSeries<int64_t> wins;
    composite::Text first = prog == "nix" || nixHashCmd ? composite::Text() : composite::cat("__", std::string_view(prog).substr(4)); // nix-X: "__X", cli.nix's first word
    if (!first.empty()) wins.append(int64_t(intptr_t(first.data()))), wins.append(int64_t(first.size()));
    for (int i = 1; i < argc; i++) wins.append(int64_t(intptr_t(argv[i]))), wins.append(int64_t(strlen(argv[i])));
    composite::Text expr = drained([&](char *p, int64_t cap) { return mlnix_ts_nixlist(wins.data(), int64_t(wins.size() / 2), p, cap); });
    composite::MutableSeries<const char *> nargs; // the store options apply to this evaluation too (its store queries)
    for (const char *a : {(const char *)argv[0], "--eval", "--raw", "--read-write-mode"}) nargs.append(a);
    for (int i = 1; i + 1 < argc; i++) if (std::string_view a = argv[i]; a == "--store" || a == "--store-dir") nargs.append(argv[i]), nargs.append(argv[++i]);
    nargs.append("-E"), nargs.append(expr.c_str());
    return cmdInstantiate(int(nargs.size()), const_cast<char **>(nargs.data()), 1, false);
  }
  // nix-instantiate, nix-build and nix-store are `mlnix X` with X's arguments from argv[1]
  bool legacy = prog == "nix-instantiate" || prog == "nix-build" || prog == "nix-store";
  if (!legacy && argc < 2) return printHelp(), 1;
  std::string_view cmd = legacy ? std::string_view(prog).substr(4) : std::string_view(argv[1]);
  int start = legacy ? 1 : 2;
  if (cmd == "--help" || cmd == "-h" || cmd == "help" || cmd == "--version") return cmd == "--version" ? lineToStdout("mlnix (Nix-compatible) 2.35.4") : printHelp(), 0;
  if (cmd == "__usage" && argc > 2) usageOf = argc > 3 ? argv[3] : "nix", usage(argv[2]); // cli.nix's usage errors, in Nix's words (whose: the 3rd word)
  if (cmd == "__legacy" && argc > 3) usageOf = argv[2], about(std::string_view(argv[3]) == "--help"); // cli.nix's legacy --help, --version
  if (cmd == "__say" && argc > 3) return nixsys::toStdout(std::string_view(argc > 4 ? argv[4] : "")), fflush(stdout), nixsys::toStderr(std::string_view(argv[3])), atoi(argv[2]); // cli.nix's: STATUS ERR [OUT]; Nix prints a command's output before its error
  if (cmd == "instantiate" || cmd == "build") return cmdInstantiate(argc, argv, start, cmd == "build");
  if (cmd == "eval" || cmd == "parse" || cmd == "emit-mlir" || cmd == "run-mlir") { // argv[0], the command's flags, the rest
    composite::MutableSeries<char *> nargs(size_t(argc) + 1);
    int64_t n = mlnix_ts_args(argv, argc, cmd == "eval" ? 0 : cmd == "parse" ? 1 : cmd == "emit-mlir" ? 2 : 3, nargs.data());
    nixEval = cmd == "eval";
    return cmdInstantiate(int(n), nargs.data(), 1, false);
  }
  if (cmd == "primops") {
    // Dump the live primop registry ("<base-env key> <arity>"); the continent
    // dialects (include/NixDialect/NixPrims.td) must stay in sync with it.
    Options o;
    o.readOnly = true;
    finishOptions(o);
    o.store.readOnly = true;
    nixstore::Store store(o.store);
    EvalState st(std::move(o.eval), &store);
    using Entry = composite::TextTable<Value *>::Row;
    composite::MutableSeries<const Entry *> v; // the entries where they lie, ordered by name
    for (auto &e : st.baseEnv)
      if (e.v->type == VType::PrimOp) v.append(&e);
    composite::sortRows(v.data(), v.size(), [](const Entry *a, const Entry *b) {
      return composite::lessChars(composite::series(a->p, a->n), composite::series(b->p, b->n));
    });
    composite::Text rows;
    for (const Entry *e : v) rows.put(e->p, e->n).put(' ').putInt(e->v->primOp->arity).put('\n');
    nixsys::toStdout(rows.data(), rows.size());
    return 0;
  }
  if (cmd == "store") return cmdStore(argc, argv, start);
  usage(composite::cat("unknown command '", cmd, "'"));
}

} // namespace

#if defined(__linux__) && defined(__GLIBC__)
/// Ask glibc malloc for transparent huge pages (glibc 2.35+; THP in madvise or always mode).  An
/// evaluation touches ~1.8 GiB, and the first touch of a 4 KiB page costs about 4 us under WSL2: with
/// these tunables a NixOS evaluation goes from 450k page faults to 70k and runs 23% faster, user time
/// included (fewer TLB misses).  Tunables are read by the dynamic loader, so the program re-executes
/// itself once with them set; the second image removes them again so that child processes (builders)
/// do not inherit them.  MLNIX_NO_HUGEPAGES=1 opts out, and a GLIBC_TUNABLES that is already set is
/// left alone.
static void useHugePages(char **argv) {
  if (getenv("MLNIX_HUGEPAGES")) return (void)unsetenv("MLNIX_HUGEPAGES"), (void)unsetenv("GLIBC_TUNABLES"); // this is the second image
  if (getenv("MLNIX_NO_HUGEPAGES") || getenv("GLIBC_TUNABLES")) return;
  setenv("GLIBC_TUNABLES", "glibc.malloc.hugetlb=1:glibc.malloc.top_pad=268435456", 1);
  setenv("MLNIX_HUGEPAGES", "1", 1);
  execv("/proc/self/exe", argv); // returns only on failure: carry on as we are
  unsetenv("GLIBC_TUNABLES");
  unsetenv("MLNIX_HUGEPAGES");
}
#endif

int main(int argc, char **argv) {
#if defined(__linux__) && defined(__GLIBC__)
  useHugePages(argv);
#endif
  nixprefetch::init(argc, argv); // MLNIX_PREFETCH=record:FILE | replay:FILE | auto
  int rc = 1;
  try {
    rc = runWithLargeStack([&]() -> int {
      try {
        return realMain(argc, argv);
      } catch (...) {
        return reportError(nullptr);
      }
    });
  } catch (std::exception &e) {
    lineToStderr(composite::cat("error: ", e.what()));
    return 1;
  }
  return rc;
}

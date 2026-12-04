#include "mlnix-c/MlnixC.h"

#include "NixDialect/ToolDialects.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/IR/Verifier.h"
#include "mlir/Parser/Parser.h"

#include <stdlib.h>
#include <string.h>

struct MlnixSession {
  mlir::MLIRContext ctx;
  llvm::SmallString<256> error;
  explicit MlnixSession(const mlir::DialectRegistry &registry) : ctx(registry) {}
};

MlnixSession *mlnixOpen() {
  mlir::DialectRegistry registry;
  mlir::nix::registerToolDialects(registry); // the set mlnix-opt registers
  return new MlnixSession(registry);
}

void mlnixClose(MlnixSession *session) { delete session; }

char *mlnixRoundTrip(MlnixSession *session, const char *text, size_t length) {
  session->error.clear();
  llvm::raw_svector_ostream diagnostics(session->error);
  mlir::ScopedDiagnosticHandler handler(&session->ctx, [&](mlir::Diagnostic &d) {
    diagnostics << d << '\n';
    return mlir::success();
  });
  mlir::OwningOpRef<mlir::ModuleOp> module =
      mlir::parseSourceString<mlir::ModuleOp>(llvm::StringRef(text, length), mlir::ParserConfig(&session->ctx));
  if (!module || mlir::failed(mlir::verify(*module)))
    return nullptr;
  llvm::SmallString<256> printed;
  llvm::raw_svector_ostream out(printed);
  module->print(out);
  out << '\n';
  return strdup(printed.c_str());
}

const char *mlnixError(MlnixSession *session) { return session->error.c_str(); }

void mlnixFree(char *text) { free(text); }

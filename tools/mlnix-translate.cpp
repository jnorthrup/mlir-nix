// mlnix-translate: the nix dialect as Nix text (`--mlir-to-nix`), and whatever else the
// registry offers. The translation itself is registered in lib/Dialect/NixToText.cpp; this
// tool is the only place that links it, since mlnix-opt exposes no translations.
#include "NixDialect/NixDialect.h"
#include "mlir/Support/LogicalResult.h"
#include "mlir/Tools/mlir-translate/MlirTranslateMain.h"

int main(int argc, char **argv) {
  mlir::nix::registerNixTranslations();
  mlir::LogicalResult r = mlir::mlirTranslateMain(argc, argv, "Nix translation driver\n");
  return mlir::failed(r) ? 1 : 0;
}

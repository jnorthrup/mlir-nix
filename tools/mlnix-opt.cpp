#include "NixDialect/ToolDialects.h"
#include "mlir/IR/DialectRegistry.h"
#include "mlir/Tools/mlir-opt/MlirOptMain.h"
#include "mlir/Transforms/Passes.h"

int main(int argc, char **argv) {
  mlir::DialectRegistry registry;
  mlir::nix::registerToolDialects(registry);
  mlir::registerTransformsPasses();
  mlir::nix::registerNixPasses();
  composite::registerTrikeShedPasses();
  return mlir::asMainReturnCode(
      mlir::MlirOptMain(argc, argv, "Nix dialect optimizer\n", registry));
}

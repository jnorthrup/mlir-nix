# hienum-opt: the inline `hienum` dialect of the SUMO hierarchical-enum test (test/hienum/README.md), one file, an mlir-opt main.
add_executable(hienum-opt hienum-opt.cpp)
set_target_properties(hienum-opt PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${PROJECT_BINARY_DIR}/bin)
target_link_libraries(hienum-opt PRIVATE MLIROptLib MLIRFuncDialect MLIRArithDialect MLIRTransforms MLIRIR MLIRPass
  MLIRParser MLIRSupport)
llvm_update_compile_flags(hienum-opt)

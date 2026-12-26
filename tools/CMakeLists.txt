set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${PROJECT_BINARY_DIR}/bin)

add_executable(mlnix-opt mlnix-opt.cpp)
target_link_libraries(mlnix-opt PRIVATE MLIRNix MLIRLife MLIRTrikeShed MLIROptLib MLIRIR MLIRPass MLIRTransforms MLIRSupport MLIRParser)
target_link_libraries(mlnix-opt PRIVATE MLIRArithDialect MLIRAsyncDialect MLIRControlFlowDialect MLIRSCFDialect)
llvm_update_compile_flags(mlnix-opt)

add_executable(mlnix mlnix.cpp)
target_link_libraries(mlnix PRIVATE NixEval NixFrontend NixStore MLIRNix MLIRIR MLIRParser MLIRPass MLIRSupport)
llvm_update_compile_flags(mlnix)
# The system it is when neither --system nor NIX_SYSTEM says (builtins.currentSystem): Nix's SYSTEM, fixed when it is configured
string(REGEX REPLACE "^(arm64|ARM64)$" "aarch64" MLNIX_CPU "${CMAKE_SYSTEM_PROCESSOR}")
string(REGEX REPLACE "^(AMD64|amd64)$" "x86_64" MLNIX_CPU "${MLNIX_CPU}")
string(TOLOWER "${CMAKE_SYSTEM_NAME}" MLNIX_OS)
target_compile_definitions(mlnix PRIVATE MLNIX_SYSTEM="${MLNIX_CPU}-${MLNIX_OS}")
# The tool-scale fill-drain of mlnix.cpp (parseNixPath, printHelp, the nix argv-list escaping, the
# eval/parse/emit-mlir/run-mlir argv splice, cmdStore --print-env) lowered into the executable.  mlower is defined in
# lib/CMakeLists.txt; its find_program vars are cache-global, but these two are lib-directory-scoped, so mirror them
# here (the lowered objects share build/lib/lowered).
set(MLNIX_LOWERED_DIR ${PROJECT_BINARY_DIR}/lib/lowered)
set(MLNIX_TRIKESHED_PIPELINE
  --ownership-based-buffer-deallocation --canonicalize --buffer-deallocation-simplification
  --bufferization-lower-deallocations --convert-scf-to-cf --expand-strided-metadata --lower-affine
  --finalize-memref-to-llvm --convert-scf-to-cf --convert-arith-to-llvm --convert-index-to-llvm
  --convert-cf-to-llvm --convert-func-to-llvm --reconcile-unrealized-casts)
mlnix_lower_trikeshed(mlnix lowered/tools/ToolOpts.mlir ToolOpts)
# The option scan: mlnix.cpp's parseCommon and the per-command option lambdas as one table (OptScan.mlir).
mlnix_lower_trikeshed(mlnix lowered/tools/OptScan.mlir OptScan)

# KIF files into a kif.theory, and the chase (lib/Dialect/KifImport.cpp, KifChase.cpp).
add_executable(mlnix-kif mlnix-kif.cpp)
target_link_libraries(mlnix-kif PRIVATE MLIRKifTptp MLIRNix MLIRTrikeShed MLIRIR MLIRParser MLIRPass MLIRSupport MLIRBytecodeWriter)
llvm_update_compile_flags(mlnix-kif)

# Parse a list of files in one process (scripts/parse-corpus.py compares two builds with it).
add_executable(mlnix-parse mlnix-parse.cpp)
target_link_libraries(mlnix-parse PRIVATE NixFrontend)
llvm_update_compile_flags(mlnix-parse)

# The dialect as text: `--mlir-to-nix` (lib/Dialect/NixToText.cpp). mlnix-opt exposes no
# translations, so this tool is where the registration is linked.
add_executable(mlnix-translate mlnix-translate.cpp)
target_link_libraries(mlnix-translate PRIVATE MLIRNix MLIRTranslateLib MLIRSupport)
llvm_update_compile_flags(mlnix-translate)

# The C surface of the dialects (include/mlnix-c/MlnixC.h): what Kotlin/Native's cinterop links (TrikeShed's mlirMain).
add_library(mlnix-c SHARED mlnix-c.cpp)
set_target_properties(mlnix-c PROPERTIES LIBRARY_OUTPUT_DIRECTORY ${PROJECT_BINARY_DIR}/lib)
target_link_libraries(mlnix-c PRIVATE MLIRNix MLIRLife MLIRTrikeShed MLIRParser MLIRIR MLIRSupport
  MLIRArithDialect MLIRAsyncDialect MLIRControlFlowDialect MLIRSCFDialect)
llvm_update_compile_flags(mlnix-c)

# Kursive against std::regex::extended (scripts/kursive-check.cc; libstdc++ is the oracle, so it is run on Linux): the
# patterns compile through the kursive dialect (MLIRNix) and walk in NixEval's lowered KursiveOps.  Not built by default.
add_executable(kursive-check EXCLUDE_FROM_ALL ${PROJECT_SOURCE_DIR}/scripts/kursive-check.cc)
target_link_libraries(kursive-check PRIVATE NixEval MLIRNix MLIRIR MLIRPass MLIRSupport)
# -std=c++20, not gnu++20: Nix's libstdc++ regex is strict (__STRICT_ANSI__), which rejects escapes like \a and \1
set_target_properties(kursive-check PROPERTIES CXX_EXTENSIONS OFF)

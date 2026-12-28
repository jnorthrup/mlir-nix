# The builder of default.nix (cmake -P): mlnix and mlnix-opt from SRC, in the builder's directory, installed into $out/bin.
# What a file is compiled in is not in the program: the builder's directory is a new one each time.
file(REAL_PATH . here)
set(same "-ffile-prefix-map=${here}=.")
execute_process(COMMAND ${CMAKE_COMMAND} -G Ninja -S ${SRC} -B build -DCMAKE_MAKE_PROGRAM=${NINJA} -DCMAKE_BUILD_TYPE=Release
    -DCMAKE_C_COMPILER=${CC} -DCMAKE_CXX_COMPILER=${CXX} -DCMAKE_C_FLAGS=${same} -DCMAKE_CXX_FLAGS=${same}
    -DLLVM_DIR=${LLVM}/lib/cmake/llvm -DMLIR_DIR=${LLVM}/lib/cmake/mlir -DMLNIX_SHA256=${SHA256}
  COMMAND_ERROR_IS_FATAL ANY)
execute_process(COMMAND ${NINJA} -C build mlnix mlnix-opt COMMAND_ERROR_IS_FATAL ANY)
file(INSTALL build/bin/mlnix build/bin/mlnix-opt DESTINATION $ENV{out}/bin USE_SOURCE_PERMISSIONS)

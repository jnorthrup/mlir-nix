# Shared interfaces (NixBase.td)
set(LLVM_TARGET_DEFINITIONS NixBase.td)
mlir_tablegen(NixInterfaces.h.inc -gen-op-interface-decls)
mlir_tablegen(NixInterfaces.cpp.inc -gen-op-interface-defs)

# The language core
set(LLVM_TARGET_DEFINITIONS NixOps.td)
mlir_tablegen(NixOps.h.inc -gen-op-decls)
mlir_tablegen(NixOps.cpp.inc -gen-op-defs)
mlir_tablegen(NixDialect.h.inc -gen-dialect-decls -dialect=nix)
mlir_tablegen(NixDialect.cpp.inc -gen-dialect-defs -dialect=nix)
mlir_tablegen(NixTypes.h.inc -gen-typedef-decls -typedefs-dialect=nix)
mlir_tablegen(NixTypes.cpp.inc -gen-typedef-defs -typedefs-dialect=nix)

# The concentric layers of a source (NixSyntax.td): the kinds of tokens and bands the lexer and the scan use
set(LLVM_TARGET_DEFINITIONS NixSyntax.td)
mlir_tablegen(NixSyntaxEnums.h.inc -gen-enum-decls)
mlir_tablegen(NixSyntaxEnums.cpp.inc -gen-enum-defs)

# The control surface of the mlnix utility (MlnixControl.td): sessions, settings and evaluation requests
set(LLVM_TARGET_DEFINITIONS MlnixControl.td)
mlir_tablegen(MlnixControl.h.inc -gen-op-decls)
mlir_tablegen(MlnixControl.cpp.inc -gen-op-defs)
mlir_tablegen(MlnixControlDialect.h.inc -gen-dialect-decls -dialect=mlnix)
mlir_tablegen(MlnixControlDialect.cpp.inc -gen-dialect-defs -dialect=mlnix)
mlir_tablegen(MlnixControlEnums.h.inc -gen-enum-decls)
mlir_tablegen(MlnixControlEnums.cpp.inc -gen-enum-defs)
mlir_tablegen(MlnixControlAttrDefs.h.inc -gen-attrdef-decls -attrdefs-dialect=mlnix)
mlir_tablegen(MlnixControlAttrDefs.cpp.inc -gen-attrdef-defs -attrdefs-dialect=mlnix)

# The solver's layer above the nix dialect: SUO-KIF terms, facts, rules and the ontology's relations (Kif.td)
set(LLVM_TARGET_DEFINITIONS Kif.td)
mlir_tablegen(Kif.h.inc -gen-op-decls)
mlir_tablegen(Kif.cpp.inc -gen-op-defs)
mlir_tablegen(KifDialect.h.inc -gen-dialect-decls -dialect=kif)
mlir_tablegen(KifDialect.cpp.inc -gen-dialect-defs -dialect=kif)
mlir_tablegen(KifTypes.h.inc -gen-typedef-decls -typedefs-dialect=kif)
mlir_tablegen(KifTypes.cpp.inc -gen-typedef-defs -typedefs-dialect=kif)

# Kotlin's backend IR (Kir.td): imported from the IrModuleFragment by a compiler plugin
set(LLVM_TARGET_DEFINITIONS Kir.td)
mlir_tablegen(Kir.h.inc -gen-op-decls)
mlir_tablegen(Kir.cpp.inc -gen-op-defs)
mlir_tablegen(KirDialect.h.inc -gen-dialect-decls -dialect=kir)
mlir_tablegen(KirDialect.cpp.inc -gen-dialect-defs -dialect=kir)
mlir_tablegen(KirTypes.h.inc -gen-typedef-decls -typedefs-dialect=kir)
mlir_tablegen(KirTypes.cpp.inc -gen-typedef-defs -typedefs-dialect=kir)

set(LLVM_TARGET_DEFINITIONS Son.td)
mlir_tablegen(Son.h.inc -gen-op-decls)
mlir_tablegen(Son.cpp.inc -gen-op-defs)
mlir_tablegen(SonDialect.h.inc -gen-dialect-decls -dialect=son)
mlir_tablegen(SonDialect.cpp.inc -gen-dialect-defs -dialect=son)
mlir_tablegen(SonTypes.h.inc -gen-typedef-decls -typedefs-dialect=son)
mlir_tablegen(SonTypes.cpp.inc -gen-typedef-defs -typedefs-dialect=son)

# TrikeShed's Confix scanner (Confix.td): the dialect over lowered/confix/ConfixCore.mlir
set(LLVM_TARGET_DEFINITIONS Confix.td)
mlir_tablegen(Confix.h.inc -gen-op-decls)
mlir_tablegen(Confix.cpp.inc -gen-op-defs)
mlir_tablegen(ConfixDialect.h.inc -gen-dialect-decls -dialect=confix)
mlir_tablegen(ConfixDialect.cpp.inc -gen-dialect-defs -dialect=confix)
mlir_tablegen(ConfixEnums.h.inc -gen-enum-decls)
mlir_tablegen(ConfixEnums.cpp.inc -gen-enum-defs)

# TrikeShed's kursive combinators (Kursive.td): regular expressions as combinators, re2mlir and the Step program
set(LLVM_TARGET_DEFINITIONS Kursive.td)
mlir_tablegen(Kursive.h.inc -gen-op-decls)
mlir_tablegen(Kursive.cpp.inc -gen-op-defs)
mlir_tablegen(KursiveDialect.h.inc -gen-dialect-decls -dialect=kursive)
mlir_tablegen(KursiveDialect.cpp.inc -gen-dialect-defs -dialect=kursive)
mlir_tablegen(KursiveTypes.h.inc -gen-typedef-decls -typedefs-dialect=kursive)
mlir_tablegen(KursiveTypes.cpp.inc -gen-typedef-defs -typedefs-dialect=kursive)

# The nix-std shell line as a plan (Shell.td): commands, joins and the plan type
set(LLVM_TARGET_DEFINITIONS Shell.td)
mlir_tablegen(Shell.h.inc -gen-op-decls)
mlir_tablegen(Shell.cpp.inc -gen-op-defs)
mlir_tablegen(ShellDialect.h.inc -gen-dialect-decls -dialect=shell)
mlir_tablegen(ShellDialect.cpp.inc -gen-dialect-defs -dialect=shell)
mlir_tablegen(ShellTypes.h.inc -gen-typedef-decls -typedefs-dialect=shell)
mlir_tablegen(ShellTypes.cpp.inc -gen-typedef-defs -typedefs-dialect=shell)
mlir_tablegen(ShellEnums.h.inc -gen-enum-decls)
mlir_tablegen(ShellEnums.cpp.inc -gen-enum-defs)

# A microkernel's message passing (Mach.td): the two rights of a port, and the ops that queue and read its messages
set(LLVM_TARGET_DEFINITIONS Mach.td)
mlir_tablegen(Mach.h.inc -gen-op-decls)
mlir_tablegen(Mach.cpp.inc -gen-op-defs)
mlir_tablegen(MachDialect.h.inc -gen-dialect-decls -dialect=mach)
mlir_tablegen(MachDialect.cpp.inc -gen-dialect-defs -dialect=mach)
mlir_tablegen(MachTypes.h.inc -gen-typedef-decls -typedefs-dialect=mach)
mlir_tablegen(MachTypes.cpp.inc -gen-typedef-defs -typedefs-dialect=mach)

# A policy's enforcement point (DeonticOps.td): caps by lexical scope, gates and the outcomes they give
set(LLVM_TARGET_DEFINITIONS DeonticOps.td)
mlir_tablegen(Deontic.h.inc -gen-op-decls)
mlir_tablegen(Deontic.cpp.inc -gen-op-defs)
mlir_tablegen(DeonticDialect.h.inc -gen-dialect-decls -dialect=deontic)
mlir_tablegen(DeonticDialect.cpp.inc -gen-dialect-defs -dialect=deontic)
mlir_tablegen(DeonticTypes.h.inc -gen-typedef-decls -typedefs-dialect=deontic)
mlir_tablegen(DeonticTypes.cpp.inc -gen-typedef-defs -typedefs-dialect=deontic)
mlir_tablegen(DeonticEnums.h.inc -gen-enum-decls)
mlir_tablegen(DeonticEnums.cpp.inc -gen-enum-defs)

# Linear values (UringLease.td): a ring's rows leased (uring) and a value lent (mvs).  Two dialects in one file, so each
# takes its own ops by name: a dialect may register no other's.
set(LLVM_TARGET_DEFINITIONS UringLease.td)
mlir_tablegen(Uring.h.inc -gen-op-decls -op-include-regex=^uring)
mlir_tablegen(Uring.cpp.inc -gen-op-defs -op-include-regex=^uring)
mlir_tablegen(UringDialect.h.inc -gen-dialect-decls -dialect=uring)
mlir_tablegen(UringDialect.cpp.inc -gen-dialect-defs -dialect=uring)
mlir_tablegen(UringTypes.h.inc -gen-typedef-decls -typedefs-dialect=uring)
mlir_tablegen(UringTypes.cpp.inc -gen-typedef-defs -typedefs-dialect=uring)
mlir_tablegen(Mvs.h.inc -gen-op-decls -op-include-regex=^mvs)
mlir_tablegen(Mvs.cpp.inc -gen-op-defs -op-include-regex=^mvs)
mlir_tablegen(MvsDialect.h.inc -gen-dialect-decls -dialect=mvs)
mlir_tablegen(MvsDialect.cpp.inc -gen-dialect-defs -dialect=mvs)
mlir_tablegen(MvsTypes.h.inc -gen-typedef-decls -typedefs-dialect=mvs)
mlir_tablegen(MvsTypes.cpp.inc -gen-typedef-defs -typedefs-dialect=mvs)

add_public_tablegen_target(MLIRNixOpsIncGen)

# The continents' IRDL declaration, embedded in the binary as a raw string
# literal (NixPrimsIRDL.inc); editing the .irdl.mlir re-runs configure.
set(NIX_PRIMS_IRDL_FILE ${CMAKE_CURRENT_SOURCE_DIR}/NixPrims.irdl.mlir)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${NIX_PRIMS_IRDL_FILE})
file(READ ${NIX_PRIMS_IRDL_FILE} NIX_PRIMS_IRDL_TEXT)
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/NixPrimsIRDL.inc "R\"IRDL(${NIX_PRIMS_IRDL_TEXT})IRDL\"")

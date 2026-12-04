# cmake -DOUT=Corepkgs.inc -DDIR=lib/Corepkgs -P Embed.cmake
# Writes one table entry per .nix or .sh file of DIR: {"/__corepkgs__/NAME", R"NIX(text)NIX"}, so that the Nix
# sources the evaluator ships (flake.nix; get-env.sh, nix develop's) stay their own files and the binary carries them.  Each text starts with a newline, as
# Nix's own (its gen_header writes `echo 'R"__NIX_STR('`), so derivation-internal.nix and fetchurl.nix, Nix 2.35.4's
# text, number their lines as Nix does.
file(GLOB files ${DIR}/*.nix ${DIR}/*.sh)
list(SORT files)
set(body "")
foreach(f ${files})
  get_filename_component(name ${f} NAME)
  file(READ ${f} text)
  string(APPEND body "{\"/__corepkgs__/${name}\", R\"NIX(\n${text})NIX\"},\n")
endforeach()
file(WRITE ${OUT} "${body}")

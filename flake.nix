{
  description = "mlir-nix: an MLIR-based dialect and evaluator for the Nix expression language";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  # The package is default.nix's derivation, so `nix build` and `nix-build` make the same mlnix.
  outputs = { self, nixpkgs }: {
    formatter = builtins.mapAttrs (system: pkgs: pkgs.nixfmt-tree) nixpkgs.legacyPackages;

    packages = builtins.mapAttrs (system: pkgs: {
      default = import ./default.nix { inherit pkgs; };
    }) nixpkgs.legacyPackages;

    # nix flake check (or nix build .#checks.SYSTEM.kif): the kif unit's 27 cases under mlnix, each also the same as
    # nixpkgs' Nix in exit status, stdout and stderr (scripts/kif-check.py says how they are compared). The reasoner's
    # ontology directory is Git LFS, which the input's tarball holds as pointers, so the two files its pins.nix pins are
    # put in place by their SHA-256; with them there, nothing is fetched during the check.
    # Fetch the reasoner only when building this check; ordinary package builds
    # must not need access to its separate GitHub repository.
    checks = builtins.mapAttrs (system: pkgs:
      let
        kif = pkgs.fetchzip {
          url = "https://codeload.github.com/jnorthrup/sumo-nix/tar.gz/8abeeea7aa2e5caf955db742f3fefbd6a342445c";
          extension = "tar.gz";
          hash = "sha256-tuSV1kE4jnAI1DHcxR6x1R6sa5Sti9BZkhFWcmn8TgY=";
        };
        pin = name: sha256: pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/ontologyportal/sumo/25bb366fdffd8769e741d2e22f215c2785bddce1/${name}";
          inherit sha256;
        };
        merge = pin "Merge.kif" "bda2f68ce375f64134c5c58656f94a50f920444b3b17b0329ee00fd0437b3cc2";
        midLevel = pin "Mid-level-ontology.kif" "9a39696fb9e8feafcd5a3f3d10bc59a7a8257a42fefda3d5684b087036fafb49";
      in {
        kif = pkgs.runCommand "mlnix-kif-check" {
          nativeBuildInputs = [ pkgs.python3 ];
        } ''
          cp -r ${kif} kif
          chmod -R u+w kif
          cp ${merge} kif/sumo.full/Merge.kif
          cp ${midLevel} kif/sumo.full/Mid-level-ontology.kif
          export HOME=$TMPDIR
          set -o pipefail
          python3 ${./scripts/kif-check.py} --kif kif --mlnix ${self.packages.${system}.default}/bin/mlnix \
            --ref ${pkgs.nix}/bin/nix --nixpkgs ${nixpkgs} | tee $out
        '';
      }) nixpkgs.legacyPackages;

    # The package's inputs and its compiler (LLVM 23's clang: the build compiles the lowered LLVM IR with it), plus python3 for
    # scripts/.
    devShells = builtins.mapAttrs (system: pkgs: {
      default = (pkgs.mkShell.override { stdenv = pkgs.llvmPackages_23.stdenv; }) {
        inputsFrom = [ self.packages.${system}.default ];
        packages = [ pkgs.python3 ];
        MLIR_DIR = "${pkgs.llvmPackages_23.mlir.dev}/lib/cmake/mlir";
      };
    }) nixpkgs.legacyPackages;
  };
}

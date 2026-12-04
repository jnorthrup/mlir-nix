# `import` of a store derivation (a valid .drv): its outputs as the derivation value Nix gives.  The C++ import calls
# this with the .drv's path; it makes what Nix 2.35.4's derivationToValue hands its imported-drv-to-derivation.nix
# (drvPath with the derivation's deep context, each output's path with that output's, `outputs` in name order, the
# env's `name`) from the store's record of the derivation (builtins.storeDerivation), then the value as Nix's text
# makes it.  Embedded as <nix/imported-drv-to-derivation.nix>.
path:
let
  drv = (builtins.fromJSON (builtins.storeDerivation path)).${path};
  attrs = builtins.mapAttrs (o: x: builtins.appendContext x.path { ${path} = { outputs = [ o ]; }; }) drv.outputs // {
    drvPath = builtins.appendContext path { ${path} = { allOutputs = true; }; };
    outputs = builtins.attrNames drv.outputs;
    name = drv.env.name or "";
  };
  # Nix's imported-drv-to-derivation.nix, from here on
  inherit (attrs) drvPath outputs name;
  commonAttrs = (builtins.listToAttrs outputsList) // {
    all = map (x: x.value) outputsList;
    inherit drvPath name;
    type = "derivation";
  };
  outputToAttrListElement = outputName: {
    name = outputName;
    value = commonAttrs // {
      outPath = builtins.getAttr outputName attrs;
      inherit outputName;
    };
  };
  outputsList = map outputToAttrListElement outputs;
in
(builtins.head outputsList).value

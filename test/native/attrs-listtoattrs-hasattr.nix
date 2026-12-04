# listToAttrs with hasAttr and attrValues: the values in name order
let s = builtins.listToAttrs [ { name = "b"; value = 2; } { name = "a"; value = 1; } ]; in [ (builtins.hasAttr "a" s) (builtins.hasAttr "c" s) (builtins.attrValues s) ]

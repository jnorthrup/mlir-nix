# elemAt 0 of a genList whose elements may fail: Nix forces only the first
builtins.elemAt (builtins.genList (i: i * 4611686018427387904) 3) 0

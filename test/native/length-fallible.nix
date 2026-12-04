# length of a genList whose elements may fail: Nix never forces them, so the length is all there is
builtins.length (builtins.genList (i: i * 4611686018427387904) 3)

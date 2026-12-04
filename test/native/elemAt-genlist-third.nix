# elemAt of a genList whose elements may fail: only the third is forced, and it overflows
builtins.elemAt (builtins.genList (i: i * 4611686018427387904) 3) 2

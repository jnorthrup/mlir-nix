# foldl' over a genList whose elements may fail: the step that forces the third element overflows
builtins.foldl' (a: x: a + x) 0 (builtins.genList (i: i * 4611686018427387904) 3)

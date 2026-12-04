# listToAttrs: of two elements with one name, the first is kept
builtins.listToAttrs [ { name = "a"; value = 1; } { name = "a"; value = 2; } ]

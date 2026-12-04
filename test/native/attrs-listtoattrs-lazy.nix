# listToAttrs: a value is not computed until something needs it (attrNames does not)
builtins.attrNames (builtins.listToAttrs [ { name = "a"; value = 1 * 4611686018427387904 * 4; } { name = "b"; value = 3; } ])

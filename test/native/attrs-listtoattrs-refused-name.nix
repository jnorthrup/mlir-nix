# refused: listToAttrs' name is an integer, not a string
# (the name of an element must be a string; mlnix's error for an integer name is not written here)
builtins.listToAttrs [ { name = 3; value = 1; } ]

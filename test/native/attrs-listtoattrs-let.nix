# listToAttrs under a function: its name from the argument, its value the argument
let f = n: builtins.listToAttrs [ { name = n; value = 7; } { name = "z"; value = n; } ]; in f "q"

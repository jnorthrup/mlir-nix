# string interpolation of a run-time integer: mlnix's error for it, at the part
let x = builtins.elemAt (builtins.genList (i: i + 1) 3) 1; in "v${x}"

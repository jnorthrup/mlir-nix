// flake.lock (lib/Corepkgs/cli.nix's lockInputs/lockJSON/diffLocks, as Nix 2.35.4's lockFlake): a flake with a nested
// path input, a flake = false input and a follows, locked by `nix eval`: Nix's "creating lock file" warning with its
// Added inputs in path order, the lock's node names and edges, then nothing more once the lock is current, and an
// update that names what changed.  (No printf formats in RUN lines: FileCheck substitutes them.)
//
// RUN: d=$(cd $(mktemp -d) && pwd -P); export MLNIX_STORE_ROOT=$d/root; unset NIX_REMOTE; ln -s $(command -v mlnix) $d/nix; mkdir -p $d/dep $d/sub $d/raw $d/top; echo '{ outputs = { self }: { v = "sub"; }; }' > $d/sub/flake.nix; echo '{ inputs.sub.url = "path:'$d'/sub"; outputs = { self, sub }: { v = "dep+${sub.v}"; }; }' > $d/dep/flake.nix; echo data > $d/raw/file; echo '{ inputs.dep.url = "path:'$d'/dep"; inputs.raw = { url = "path:'$d'/raw"; flake = false; }; inputs.sub.follows = "dep/sub"; outputs = { self, dep, raw, sub }: { value = "${dep.v} ${sub.v}"; }; }' > $d/top/flake.nix; touch -t 202607041234.56 $d/dep/flake.nix $d/sub/flake.nix $d/raw/file $d/dep $d/sub $d/raw; cd $d && ($d/nix eval --raw ./top#value 2>&1; echo; mlnix eval --json --expr "builtins.mapAttrs (k: n: n.inputs or n.flake or null) (builtins.fromJSON (builtins.readFile $d/top/flake.lock)).nodes"; $d/nix flake lock ./top 2>&1; echo "unchanged"; touch -t 202607050000 $d/dep/flake.nix; $d/nix flake update dep --flake ./top 2>&1) | sed -e "s|$d|D|g" -e "s|narHash=[^&']*|H|g" | FileCheck %s
// CHECK: warning: creating lock file "D/top/flake.lock":
// CHECK-NEXT: • Added input 'dep':
// CHECK-NEXT:     'path:D/dep?lastModified=1783186496&H' (2026-07-04)
// CHECK-NEXT: • Added input 'dep/sub':
// CHECK-NEXT:     'path:D/sub?lastModified=1783186496&H' (2026-07-04)
// CHECK-NEXT: • Added input 'raw':
// CHECK-NEXT:     'path:D/raw?lastModified=1783186496&H' (2026-07-04)
// CHECK-NEXT: • Added input 'sub':
// CHECK-NEXT:     follows 'dep/sub'
// CHECK-NEXT: dep+sub sub
// CHECK-NEXT: {"dep":{"sub":"sub"},"raw":false,"root":{"dep":"dep","raw":"raw","sub":["dep","sub"]},"sub":null}
// CHECK-NEXT: unchanged
// CHECK-NEXT: warning: updating lock file "D/top/flake.lock":
// CHECK-NEXT: • Updated input 'dep':
// CHECK-NEXT:     'path:D/dep?lastModified=1783186496&H' (2026-07-04)
// CHECK-NEXT:   → 'path:D/dep?lastModified=1783227600&H' (2026-07-05)

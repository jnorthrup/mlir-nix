// nix key (lib/Corepkgs/cli.nix, as Nix 2.35.4's) and Ed25519 signing (lowered/nixstore/Ed25519.mlir, cryptoSign):
// RFC 8032's test 2 secret key's public key and its signature of "r", a generated key that signs what cryptoVerify
// accepts, and Nix's errors for a bad key.
//
// RUN: d=$(mktemp -d); ln -s $(command -v mlnix) $d/nix; (printf 'test-2:TM0Imyj/ltqdtsNG7BFOD1uKMZ81q6Yk2oz27U+4pvs9QBfD6EOJWpK3CqdNG368nJgszy7ElozAzVXxKvRmDA==' | $d/nix key convert-secret-to-public; echo; mlnix eval --raw --expr 'builtins.cryptoSign { key = "TM0Imyj/ltqdtsNG7BFOD1uKMZ81q6Yk2oz27U+4pvs9QBfD6EOJWpK3CqdNG368nJgszy7ElozAzVXxKvRmDA=="; message = "r"; }'; echo; k=$($d/nix key generate-secret --key-name k-1); p=$(echo -n "$k" | $d/nix key convert-secret-to-public); s=$(mlnix eval --raw --expr "builtins.cryptoSign { key = \"${k#k-1:}\"; message = \"hello\"; }"); mlnix eval --expr "builtins.cryptoVerify { sig = \"$s\"; message = \"hello\"; key = \"${p#k-1:}\"; }"; printf 'test-1:aGVsbG8=' | $d/nix key convert-secret-to-public 2>&1; printf 'nocolon' | $d/nix key convert-secret-to-public 2>&1; echo "status $?") | FileCheck %s
// CHECK: test-2:PUAXw+hDiVqStwqnTRt+vJyYLM8uxJaMwM1V8Sr0Zgw=
// CHECK-NEXT: kqAJqfDUyrhyDoILX2QlQKKye1QWUD+Ps3YiI+vbadoIWsHkPhWZbkWPNhPQ8R2MOHsurrQwKu6wDSkWErsMAA==
// CHECK-NEXT: true
// CHECK-NEXT: error: secret key is not valid
// CHECK-NEXT: error:
// CHECK-NEXT:        … while decoding key named ''
// CHECK-EMPTY:
// CHECK-NEXT:        error: key is corrupt
// CHECK-NEXT: status 1

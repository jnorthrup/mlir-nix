#!/usr/bin/env python3
"""Exercise ownership boundaries, error order and both sorted merge kernels."""
import argparse
import json
import os
from pathlib import Path
import random
import re
import subprocess
import tempfile

ap = argparse.ArgumentParser()
ap.add_argument('baseline')
ap.add_argument('candidate')
ap.add_argument('--nix', help='upstream nix-instantiate, not the mlnix alias')
ap.add_argument('--out', type=Path, required=True)
a = ap.parse_args()
a.out.mkdir(exist_ok=True, parents=True)

# None means compare the error to the baseline exactly and require that Nix also fails.
# The scalar on the right, when present, is the exact number of eliminated allocations.
cases = [
    ('left-chain', 'let x = { a = 1; b = 2; } // { a = 10; }; in x // { b = 20; }', {'a': 10, 'b': 20}, 2),
    ('right-donor', 'let x = { a = 1; }; in [ x (x // { a = 2; b = 3; }) x ]', [{'a': 1}, {'a': 2, 'b': 3}, {'a': 1}], 1),
    ('no-room', '{ a = 1; } // { b = 2; }', {'a': 1, 'b': 2}, 0),
    ('two-shared-uses', 'let s = { a = 1; b = 2; }; in [ (s // { a = 3; }) (s // { b = 4; }) s ]', [{'a': 3, 'b': 2}, {'a': 1, 'b': 4}, {'a': 1, 'b': 2}], 0),
    ('empty-not-owner', 'let s = { a = 1; b = 2; }; in [ ((s // {}) // { a = 4; }) s ]', [{'a': 4, 'b': 2}, {'a': 1, 'b': 2}], 0),
    ('empty-transfer', '({ a = 1; b = 2; } // {}) // { b = 3; }', {'a': 1, 'b': 3}, 1),
    ('callee-borrow', 'let s = { a = 1; b = 2; }; f = _: s; in [ ((f null) // { b = 3; }) (f null) s ]', [{'a': 1, 'b': 3}, {'a': 1, 'b': 2}, {'a': 1, 'b': 2}], 0),
    ('dynamic-key', 'let k = builtins.head [ "b" ]; in { a = 1; ${k} = 2; } // { b = 10; }', {'a': 1, 'b': 10}, 0),
    ('recursive-capture', 'let s = rec { a = 1; see = a; self = s; }; r = s // { a = 2; }; in [ s.a r.a r.see r.self.a ]', [1, 2, 1, 1], 0),
    ('higher-order-fix', 'let fix = f: let x = f x; in x; s = fix (self: { x = 1; y = self.x; }); in { orig = s.y; merged = (s // { x = 2; }).y; }', {'merged': 1, 'orig': 1}, 0),
    ('overrides', 'let s = rec { __overrides = { x = 8; }; x = 1; y = x; }; in [ s.x s.y ]', [8, 8], None),
    ('discarded-thunk', '{ a = builtins.trace "discarded" (throw "not forced"); b = 1; } // { a = 2; }', {'a': 2, 'b': 1}, 1),
    ('right-first', '(builtins.trace "left" { a = 1; b = 2; }) // (builtins.trace "right" { a = 3; })', {'a': 3, 'b': 2}, 0),
    ('right-error-first', '(throw "LEFT_ERROR") // (throw "RIGHT_ERROR")', None, None),
    ('blackhole', 'let s = rec { a = b; b = a; }; in (s // { b = 5; }).a', None, None),
]

# String input has no attr position in mlnix. Use a file to check that the copied row's
# position comes from the right operand and an untouched row keeps the left position.
positions = '''let
  left = { a = 1; b = 2; };
  right = { b = 3; };
  both = left // right;
  a = builtins.unsafeGetAttrPos "a" both;
  b = builtins.unsafeGetAttrPos "b" both;
in [ a.line a.column b.line b.column ]
'''


def render(attrs):
    return '{ ' + ''.join(f'{k} = {v}; ' for k, v in attrs.items()) + '}'


def chain(rng, i):
    # Dense, sparse and growing updates; large shallow tables crossed by small overrides, with an exact-fit donor on each side.
    n = rng.choice([1, 2, 9, 17, 47, 128])
    seed = {f'k{k:03d}': i * 1000 + k for k in rng.sample(range(200), n)}
    answer = dict(seed)
    expr = render(seed)
    for step in range(7):
        ks = rng.sample(list(answer), rng.randint(1, min(8, len(answer))))
        override = {k: i * 1000 + step + 1 for k in ks}
        if step % 3 == 2:
            override[f'k{200+step}'] = step
        if step % 2:
            expr = f'({render(override)} // {expr})'
            answer = {**override, **answer}
        else:
            expr = f'({expr} // {render(override)})'
            answer.update(override)
    return expr, answer


def run(exe, env, expr, ref=False):
    opts = ['--eval', '--strict', '--json']
    if not ref:
        opts = ['instantiate', '--readonly-mode', *opts]
    return subprocess.run([exe, *opts, *expr], env=env, capture_output=True, timeout=60)


def compare(name, opts, expected, reuses, schedule):
    env = dict(os.environ, MLNIX_DEFER=schedule, MLNIX_STORE_ROOT=str(a.out / 'store'), MLNIX_STATE_DIR=str(a.out / 'state'))
    for k in ('MLNIX_PERCEUS_ROWS', 'MLNIX_STATS'):
        env.pop(k, None)
    old = run(a.baseline, env, opts)
    for mode in ('measure', 'reuse'):
        new = run(a.candidate, dict(env, MLNIX_PERCEUS_ROWS=mode), opts)
        state = lambda p: (p.returncode, p.stdout, p.stderr)
        assert state(old) == state(new), (name, schedule, mode, state(old), state(new))
    if expected is None:
        assert old.returncode == 1, (name, old.returncode, old.stderr)
    else:
        assert old.returncode == 0, (name, old.returncode, old.stderr)
        assert json.loads(old.stdout) == expected, (name, old.stdout)
    if a.nix:
        ref = run(a.nix, env, opts, ref=True)
        assert old.returncode == ref.returncode, (name, old.stderr, ref.stderr)
        if not ref.returncode:
            assert json.loads(old.stdout) == json.loads(ref.stdout), (name, old.stdout, ref.stdout)
    if name == 'right-error-first':
        # The diagnostic quotes the entire source line (both tokens); only the final error identifies which ran.
        assert old.stderr.rstrip().splitlines()[-1].strip() == b'error: RIGHT_ERROR', old.stderr
    if name == 'right-first':
        assert old.stderr == b'trace: right\ntrace: left\n', old.stderr
    if name == 'discarded-thunk':
        assert not old.stderr, old.stderr
    if reuses is not None:
        stats = run(a.candidate, dict(env, MLNIX_PERCEUS_ROWS='reuse', MLNIX_STATS='1'), opts)
        hit = re.search(rb'^== perceus rows: .* reuse=(\d+) bytes=(\d+)$', stats.stderr, re.M)
        assert stats.returncode == 0 and hit and int(hit[1]) == reuses, (name, schedule, stats.stderr)

rng = random.Random(23811)
generated = [chain(rng, i) for i in range(128)]
with tempfile.TemporaryDirectory(dir=a.out) as tmp:
    source = Path(tmp) / 'chains.nix'
    source.write_text('[\n' + '\n'.join(expr for expr, _ in generated) + '\n]\n', encoding='utf-8')
    pos = Path(tmp) / 'positions.nix'
    pos.write_text(positions, encoding='utf-8')
    for schedule in ('0', '1'):
        for name, expr, expected, reuses in cases:
            compare(name, ['-E', expr], expected, reuses, schedule)
        compare('row-positions', [pos], [2, 12, 3, 13], 1, schedule)
        compare('generated-chains', [source], [ans for _, ans in generated], None, schedule)
        print(f'defer={schedule}: {len(cases)+1} edge cases + {len(generated)} generated chains passed', flush=True)

#!/usr/bin/env python3
"""Check both son schedules against native mlnix for order of effects, result and release safety."""
import argparse
import os
from pathlib import Path
import re
import subprocess

ap = argparse.ArgumentParser(description=__doc__)
ap.add_argument('bin', type=Path, help='directory containing mlnix and mlnix-opt')
ap.add_argument('truffle', type=Path, help='built nix-truffle executable')
ap.add_argument('out', type=Path, help='new directory for fixtures and logs')
ap.add_argument('--case', action='append', dest='only', help='run named cases only (repeatable)')
a = ap.parse_args()
a.out = a.out.resolve()
a.out.mkdir(parents=True)

# An independent expected value and trace order prevent an existing native error from silently
# validating the same error twice. The last field requires actual early forcing in the son arm.
cases = [
    ('callee-before-argument',
     'let f = x: builtins.seq (builtins.trace "callee" 0) x; in f (builtins.trace "argument" (1 + 2))',
     '3', ['callee', 'argument'], False),
    ('argument-never-reached',
     'let f = x: if builtins.trace "condition" false then x else throw "stop"; in (builtins.tryEval (f (builtins.trace "not reached" 3))).success',
     'false', ['condition'], False),
    ('argument-first',
     'let f = x: x + builtins.trace "tail" 4; in f (builtins.trace "argument" 3)',
     '7', ['argument', 'tail'], True),
    ('capture-first',
     'let f = x: y: x + y; in f (builtins.trace "capture" 3) (builtins.trace "later" 4)',
     '7', ['capture', 'later'], True),
    ('later-argument-first',
     'let f = x: y: y + x; in f (builtins.trace "capture" 3) (builtins.trace "later" 4)',
     '7', ['later', 'capture'], False),
    ('builtin-never-reaches-second',
     '(builtins.tryEval (builtins.seq (throw "stop") (builtins.trace "not reached" 9))).success',
     'false', [], False),
    ('has-attr-forces-name-first',
     'let f = n: s: builtins.hasAttr n s; in f (builtins.trace "name" "x") (builtins.trace "set" { x = 1; })',
     'true', ['name', 'set'], True),
    ('fold-checks-function-on-empty-list',
     "let f = g: builtins.foldl' g 1 []; in (builtins.tryEval (f (builtins.trace \"fold-function\" (throw \"stop\")))).success",
     'false', ['fold-function'], True),
    ('update-forces-right-first',
     'let f = x: x // (builtins.trace "right" { a = 5; }); in (f (builtins.trace "left" { a = 4; })).a',
     '5', ['right', 'left'], False),
    ('position-check-forces-operands',
     'let f = n: s: builtins.unsafeGetAttrPos n s; in f (builtins.trace "name" "absent") (builtins.trace "set" {})',
     'null', ['name', 'set'], True),
    ('append-context-forces-context',
     'let f = m: c: builtins.appendContext m c; in f (builtins.trace "text" "x") (builtins.trace "context" {})',
     '"x"', ['text', 'context'], True),
    ('first-exception-wins',
     'let f = x: builtins.seq (throw "CALLEE_ERROR") x; in f (throw "ARGUMENT_ERROR")',
     'error: CALLEE_ERROR', [], False),
    ('closure-and-late-force',
     'let f = x: let y = x + 1; in { g = _: y * 2; v = y * 3; }; s = f 10; in [ (s.g null) s.v (s.g null) ]',
     '[ 22 33 22 ]', [], False),
]
for size in (31, 32, 33, 63, 64, 65, 255):
    # Pass a lazily computed list over a large frame. Read two cells after return, twice;
    # the final cell reads all these slots and transitive dependencies.
    names = [f'a{i}' for i in range(size)]
    bindings = ''.join(f'{name} = x + {i}; ' for i, name in enumerate(names))
    values = ' '.join(names)
    cases.append((f'late-large-{size}',
                  f"let f = x: let {bindings} in [ ({names[-1]} + x) (builtins.foldl' (s: i: s + i) 0 [ {values} ]) ]; r = f 10; in [ (builtins.head r) (builtins.elemAt r 1) (builtins.head r) ]",
                  f'[ {size + 19} {sum(range(10, 10+size))} {size + 19} ]', [], False))

base_env = {k: v for k, v in os.environ.items() if k not in ('NIXTRUFFLE_SON_PASSES', 'NIXTRUFFLE_CHECK_RELEASE', 'MLNIX_STATS')}
base_env['JAVA_OPTS'] = base_env.get('JAVA_OPTS', '') + ' -Xss64m'

def logs(p, path):
    path.with_suffix('.stderr').write_text(p.stderr)
    path.with_suffix('.stdout').write_text(p.stdout)


def trace(stderr):
    return [s[7:] for s in stderr.splitlines() if s.startswith('trace: ')]


if a.only:
    selected = [c for c in cases if c[0] in a.only]
    if set(a.only) != {c[0] for c in selected}:
        ap.error('unknown case')
    cases = selected

failures = []
for name, expr, expected, traces, early in cases:
    work = a.out / name
    work.mkdir()
    file = work / (name + '.nix')
    file.write_text(expr + '\n')
    error = expected.startswith('error: ')
    p = subprocess.run([a.bin.resolve() / 'mlnix', 'instantiate', '--readonly-mode', '--eval', '--strict', file],
                       env=base_env, capture_output=True, text=True, timeout=60)
    logs(p, work / 'native')
    native = p.stderr.strip().splitlines()[-1].strip() if error and p.stderr else p.stdout.strip()
    if p.returncode != int(error) or native != expected or trace(p.stderr) != traces:
        failures.append(f'{name}/native: rc={p.returncode}, {native!r}, traces={trace(p.stderr)!r}, expected {expected!r}, {traces!r}')
    for arm, passes in [('plain', ''), ('son', '--son-release')]:
        dst = work / arm
        dst.mkdir()
        env = dict(base_env, NIXTRUFFLE_SON_PASSES=passes, NIXTRUFFLE_CHECK_RELEASE='1')
        p = subprocess.run([a.truffle.resolve(), '--bin', a.bin.resolve(), '--out', dst, file],
                           env=env, capture_output=True, text=True, timeout=60)
        logs(p, work / arm)
        wanted, unwanted = ('.err', '.out') if error else ('.out', '.err')
        target = dst / (name + wanted)
        if p.returncode or not target.is_file() or (dst / (name + unwanted)).exists():
            failures.append(f'{name}/{arm}: process rc={p.returncode}, expected exactly one {wanted} file; see {work}')
            continue
        got = target.read_text().strip()
        if got != expected or trace(p.stderr) != traces:
            failures.append(f'{name}/{arm}: value={got!r}, traces={trace(p.stderr)!r}, expected {expected!r}, {traces!r}')
        kept = re.search(r'^release check: .* kept outside son.release (\d+)', p.stderr, re.M)
        pending = re.search(r'^release calls: .* of which with a cell unforced (\d+)', p.stderr, re.M)
        if not kept or not pending or int(kept[1]) or int(pending[1]):
            failures.append(f'{name}/{arm}: missing or failing release census; see {work}')
        made = re.search(r'its argument computed before the call .* in (\d+), of which', p.stderr)
        if arm == 'son' and early and (not made or not int(made[1])):
            failures.append(f'{name}/{arm}: expected a first-demand early force; see {work}')
    print(f'{name}: checked plain and son', flush=True)
for failure in failures:
    print('FAIL:', failure, flush=True)
print(f'{len(cases)} cases, {len(failures)} differences')
raise SystemExit(bool(failures))

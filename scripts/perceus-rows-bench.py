#!/usr/bin/env python3
"""A/B/C of Perceus row ownership on the real evaluator; each arm uses the same workload cwd and settings."""
import hashlib
import json
import os
from pathlib import Path
import re
import statistics
import subprocess
import sys
import time

src, base, candidate, out = map(Path, sys.argv[1:5])
rounds = int(sys.argv[5]) if len(sys.argv) > 5 else 5
out.mkdir(parents=True, exist_ok=True)
sys.path.insert(0, str(src / 'scripts'))
from bench import WORKLOADS

bins = {'base': (base, ''), 'probe-off': (candidate, ''), 'reuse': (candidate, 'reuse')}
regular = dict(os.environ, MLNIX_DEFER='1', MLNIX_STORE_ROOT=str(out / 'store'), MLNIX_STATE_DIR=str(out / 'state'), LC_ALL='C')
for k in ('MLNIX_STATS', 'MLNIX_PERCEUS_ROWS'):
    regular.pop(k, None)
summary = {}
for name, args in WORKLOADS.items():
    counts = {}
    digests = set()
    for mode in ('off','measure','reuse'):
        env = dict(regular, MLNIX_STATS='1', MLNIX_PERCEUS_ROWS=mode)
        p = subprocess.run([str(candidate), *args], cwd=src, env=env, capture_output=True, check=True, timeout=60)
        (out / f'{name}-{mode}.stats').write_bytes(p.stderr)
        digests.add(hashlib.sha256(p.stdout).hexdigest())
        if mode != 'off':
            line = next(l for l in p.stderr.decode().splitlines() if l.startswith('== perceus rows:'))
            counts[mode] = {k: int(v) for k,v in re.findall(r'(\w+)=(\d+)',line)}
            print(f'{name:15s} {mode}: {line}', flush=True)
    assert counts['measure']['reuse'] == 0 and counts['measure']['bytes'] == 0, counts
    for k in ('merges', 'own_left', 'own_right', 'fit_left', 'fit_right'):
        assert counts['measure'][k] == counts['reuse'][k], (name, k, counts)
    assert counts['reuse']['reuse'] <= counts['reuse']['fit_left'] + counts['reuse']['fit_right'], counts
    assert len(digests) == 1, (name, 'stats changed output', digests)
    runs = {arm: [] for arm in bins}
    names = tuple(bins)
    for i in range(rounds):
        order = names[i % len(names):] + names[:i % len(names)]
        for arm in order:
            exe, mode = bins[arm]
            env = dict(regular, MLNIX_PERCEUS_ROWS=mode)
            part = out / f'{name}-{arm}-{i+1}'
            perf = part.with_suffix('.perf')
            start = time.monotonic()
            with part.with_suffix('.out').open('wb') as stdout, part.with_suffix('.err').open('wb') as stderr:
                cmd = ['perf','stat','--no-big-num','-x;','-o',str(perf),'-e','instructions:u','--',str(exe),*args]
                p = subprocess.Popen(cmd, env=env, cwd=src, stdout=stdout, stderr=stderr)
                _, status, ru = os.wait4(p.pid, 0)
                p.returncode = os.waitstatus_to_exitcode(status)
            wall = time.monotonic()-start
            if p.returncode:
                raise SystemExit(f'{name} {arm} failed rc={p.returncode}: {part}.err')
            insn = int(next(l.split(';')[0] for l in perf.read_text().splitlines() if ';instructions:u;' in l))
            body = part.with_suffix('.out').read_bytes()
            assert body, (name, arm, 'empty output')
            digest = hashlib.sha256(body).hexdigest()
            digests.add(digest)
            runs[arm].append((insn, wall, ru.ru_maxrss/1024, digest))
            print(f'{name:15s} run {i+1} {arm:9s}: {insn/1e9:.3f} G {wall:.3f} s {ru.ru_maxrss/1024:.0f} MiB {digest[:12]}', flush=True)
    assert len(digests) == 1, (name, 'outputs differ', digests)
    by_arm = {}
    for arm, xs in runs.items():
        insn, wall, rss = min(r[0] for r in xs), statistics.median(r[1] for r in xs), max(r[2] for r in xs)
        by_arm[arm] = (insn, wall, rss)
    print(f'{name:15s} summary (min user instructions, median wall, max peak RSS; {len(bins)*rounds} outputs identical):', flush=True)
    old = by_arm['base']
    for arm,(i,t,r) in by_arm.items():
        print(f'   {arm:9s} {i/1e9:.4f} G ({100*(i/old[0]-1):+.2f}%) {t:.3f} s ({100*(t/old[1]-1):+.2f}%) {r:.1f} MiB ({100*(r/old[2]-1):+.2f}%)', flush=True)
    hit = counts['reuse']
    print(f"   eliminated {hit['reuse']}/{hit['merges']} allocations ({100*hit['reuse']/hit['merges']:.3f}%), {hit['bytes']/2**20:.3f} MiB requested", flush=True)
    summary[name] = {'counts': counts, 'runs': runs, 'summary': by_arm}
(out/'measurements.json').write_text(json.dumps(summary, indent=2)+'\n')

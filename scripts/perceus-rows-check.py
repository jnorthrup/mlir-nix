#!/usr/bin/env python3
"""First observable slice of the optional sole-owner // probe. Exercise both schedules."""
import json
import os
import re
import subprocess
import sys


exe = sys.argv[1]
expr = 'let inner = { a = 1; b = 2; } // { a = 10; }; in inner // { b = 20; }'
for schedule in ('0', '1'):
    env = dict(os.environ, MLNIX_DEFER=schedule, MLNIX_STATS='1', MLNIX_PERCEUS_ROWS='reuse')
    p = subprocess.run([exe, 'instantiate', '--readonly-mode', '--eval', '--strict', '--json', '-E', expr],
                       env=env, capture_output=True, check=True)
    assert json.loads(p.stdout) == {'a': 10, 'b': 20}, p.stdout
    pattern = rb'^== perceus rows: merges=(\d+) own_left=(\d+) own_right=(\d+) fit_left=(\d+) fit_right=(\d+) reuse=(\d+) bytes=(\d+)$'
    line = re.search(pattern, p.stderr, re.MULTILINE)
    assert line, f'defer={schedule}: missing row reuse evidence'
    counts = tuple(map(int, line.groups()))
    assert counts == (2, 2, 2, 2, 0, 2, 96), (schedule, counts)
    print(f'defer={schedule}: byte output and actual nested reuse verified')

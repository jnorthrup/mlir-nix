#!/usr/bin/env python3
"""Check that the overlay census measures exact flat row bytes, not input length."""
import json
import os
import re
import subprocess
import sys

exe = sys.argv[1]
expr = '{ ' + ''.join(f'k{i:03d} = {i}; ' for i in range(128)) + '} // { k000 = 8; k128 = 9; }'
for schedule in ('0', '1'):
    p = subprocess.run([exe, 'instantiate', '--readonly-mode', '--eval', '--strict', '--json', '-E', expr],
                       capture_output=True, check=True,
                       env=dict(os.environ, MLNIX_DEFER=schedule, MLNIX_STATS='1', MLNIX_PERCEUS_ROWS='measure'))
    result = json.loads(p.stdout)
    assert len(result) == 129 and (result['k000'], result['k128']) == (8, 9)
    line = re.search(rb'^== perceus overlay: (.*)$', p.stderr, re.M)
    assert line, 'missing overlay census'
    stats = {k: int(v) for k, v in re.findall(rb'(\w+)=(\d+)', line[1])}
    assert stats == {b'large_small': 1, b'flat': 2080, b'patch': 48, b'covered_by_rhs': 0, b'covered_bytes': 0}, stats
    print(f'defer={schedule}: 129 output rows; exact 2080 vs 48 requested bytes')

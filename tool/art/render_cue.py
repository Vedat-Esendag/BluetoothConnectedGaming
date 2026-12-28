"""Renders assets/pool/cue.png: `python render_cue.py OUT [scale] [samples]`.

The cue lies along x with its tip at the left edge, on a clear background. The
picture is 12.2 x 0.4 table units. Keep that in step with `PoolArt`.
"""

import sys

import pool_table
from scene import *

LENGTH, HEIGHT = 12.2, 0.4

out = sys.argv[1]
pixels = float(sys.argv[2]) if len(sys.argv) > 2 else 90
samples = int(sys.argv[3]) if len(sys.argv) > 3 else 64
scene = new_scene("#c8d4e6", 0.5, transparent=True)
pool_table.cue((0, 0, 0), (1, 0), elevation=0, length=LENGTH)
for x in (2, 6, 10):
    lamp((x, 1.5, 9), (4, 2), 700)
camera(scene, (LENGTH / 2, 0, 10), ortho=LENGTH)
render(scene, out, LENGTH * pixels, HEIGHT * pixels, samples)

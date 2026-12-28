"""Renders assets/pool/table.jpg: `python render_table.py OUT [scale] [samples]`.

The picture covers 22 x 32 table units centred on the table, so there is floor
to show round it on any screen. Keep that in step with `PoolArt`.
"""

import sys

import pool_table
from scene import *

out = sys.argv[1]
pixels = float(sys.argv[2]) if len(sys.argv) > 2 else 90
samples = int(sys.argv[3]) if len(sys.argv) > 3 else 64
scene = new_scene("#c8d4e6", 0.35)
pool_table.build()
camera(scene, (5, -10, 40), ortho=32)
render(scene, out, 22 * pixels, 32 * pixels, samples)

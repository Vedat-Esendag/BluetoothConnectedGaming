"""Turns raw renders into app assets: `python finish.py IN OUT`.

Pictures on a clear background lose the renderer's faint noise and are trimmed
to what can be seen, so a screen can line them up with its text. JPEG outputs,
and pictures that fill their frame, are only compressed.
"""

import sys

import numpy as np
from PIL import Image

FILLS_FRAME = ("cue.webp", "heads.webp", "tails.webp")

source, out = sys.argv[1:3]
image = Image.open(source)
if out.endswith(".jpg"):
    image.convert("RGB").save(out, quality=86, optimize=True, progressive=False)
    sys.exit()

pixels = np.asarray(image.convert("RGBA")).astype(float)
alpha = pixels[..., 3] / 255
if not out.endswith(FILLS_FRAME):
    # Shadows fade to nothing before the edge of the frame.
    height, width = alpha.shape
    y, x = np.mgrid[0:height, 0:width]
    edge = np.minimum(np.minimum(x, width - 1 - x) / width, np.minimum(y, height - 1 - y) / height)
    alpha = np.clip((alpha - 0.05) / 0.95, 0, 1) * np.clip(edge / 0.06, 0, 1)
    pixels[..., 3] = alpha * 255
    solid = np.argwhere(alpha > 0.12)
    (top, left), (bottom, right) = solid.min(0), solid.max(0) + 1
    pixels = pixels[top:bottom, left:right]
    # What was trimmed is all shadow, so let the rest of it fade out as well.
    height, width = pixels.shape[:2]
    y, x = np.mgrid[0:height, 0:width]
    edge = np.minimum(np.minimum(x, width - 1 - x), np.minimum(y, height - 1 - y))
    fade = np.clip(edge / (0.07 * width), 0, 1)
    pixels[..., 3] *= np.where(pixels[..., 3] > 0.93 * 255, 1, fade)
Image.fromarray(pixels.astype("uint8"), "RGBA").save(out, quality=88, method=6)

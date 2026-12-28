"""Ball markings: `python ball_textures.py FONT.ttf NUMBERS_PNG [TEXTURE_DIR]`.

NUMBERS_PNG becomes assets/pool/numbers.png, a 4 x 4 sheet holding 0 to 15 that
shaders/pool_ball.frag prints on the balls. TEXTURE_DIR receives one wrapped
texture per ball for the Blender scenes, built from the same measurements.
"""

import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

# Keep these in step with shaders/pool_ball.frag. In ball radii.
STRIPE = 0.56
SPOT = 0.50
IVORY = "#f3ecd8"
INK = "#101012"
COLORS = ["#f2a600", "#123a9c", "#c8191e", "#4b1d74", "#e65a00", "#0b6b3c", "#6e1220", "#0c0c0e"]
CELL = 128


def rgb(color):
    return np.array([int(color[i : i + 2], 16) for i in (1, 3, 5)], float)


def number_cell(number, font_path):
    cell = Image.new("L", (CELL, CELL), 0)
    if number == 0:
        return cell
    draw, middle = ImageDraw.Draw(cell), CELL / 2
    font = ImageFont.truetype(font_path, 96 if number < 10 else 74)
    draw.text((middle, middle), str(number), font=font, fill=255, anchor="mm")
    if number in (6, 9):
        draw.rectangle([middle - 22, 106, middle + 22, 112], fill=255)
    return cell


def wrapped_texture(number, cell, width=2048, height=1024):
    longitude = (np.arange(width) + 0.5) / width * 2 * np.pi
    latitude = ((np.arange(height) + 0.5) / height - 0.5) * np.pi
    longitude, latitude = np.meshgrid(longitude, latitude)
    down = np.sin(latitude)
    across, towards = -np.cos(latitude) * np.cos(longitude), np.cos(latitude) * np.sin(longitude)
    out = np.empty((height, width, 3))
    out[:] = rgb(IVORY)
    if number:
        color = rgb(COLORS[(number - 1) % 8])
        out[(np.abs(down) < STRIPE) | (number < 9)] = color
        spot = np.hypot(across, down) < SPOT
        out[spot] = rgb(IVORY)
        # The number reads the right way round on both sides.
        u = ((across * np.sign(towards)) / SPOT + 1) / 2
        v = (down / SPOT + 1) / 2
        at = lambda t: np.clip(t * CELL, 0, CELL - 1).astype(int)
        ink = np.where(spot, np.asarray(cell, float)[at(v), at(u)] / 255, 0)[..., None]
        out = out * (1 - ink) + rgb(INK) * ink
    return Image.fromarray(out.astype("uint8"))


if __name__ == "__main__":
    font, sheet_path, *rest = sys.argv[1:]
    sheet = Image.new("LA", (4 * CELL, 4 * CELL), (255, 0))
    for n in range(16):
        glyph = number_cell(n, font)
        sheet.paste(Image.merge("LA", (Image.new("L", glyph.size, 255), glyph)), (n % 4 * CELL, n // 4 * CELL))
        if rest:
            wrapped_texture(n, glyph).save(f"{rest[0]}/ball{n}.png")
    sheet.save(sheet_path)

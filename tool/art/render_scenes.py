"""Renders the pictures of the games themselves.

`python render_scenes.py {lobby|rack|coins|heads|tails} TEXTURE_DIR OUT [scale] [samples]`
"""

import math
import random
import sys

import bpy
import pool_table
from scene import *

which, textures, out = sys.argv[1:4]
pixels = float(sys.argv[4]) if len(sys.argv) > 4 else 3
samples = int(sys.argv[5]) if len(sys.argv) > 5 else 64
RACK = [1, 9, 2, 10, 8, 3, 11, 7, 14, 4, 5, 13, 15, 6, 12]


def rack(x, y, radius, lean):
    """Racked balls with their numbers turned to the camera, below the lamps' glare."""
    random.seed(4)
    i = 0
    for row in range(5):
        for column in range(row + 1):
            face = (random.uniform(-0.28, 0.28), -0.9, lean + random.uniform(-0.12, 0.12))
            centre = (x + (column - row / 2) * radius * 2.01, y + row * radius * 1.742, radius)
            ball(f"{textures}/ball{RACK[i]}.png", *centre, radius, face, random.uniform(-22, 22))
            i += 1


def studio(target):
    """A clear background that only catches shadows, and two soft lights."""
    scene = new_scene("#ffffff", 0.7, transparent=True)
    bpy.ops.mesh.primitive_plane_add(size=200)
    paint(bpy.context.object, material("floor", "#ffffff", 0.6)).is_shadow_catcher = True
    x, y, z = target
    lamp((x - 5, y + 5, z + 9), (5, 5), 850, target, "#ffffff")
    lamp((x + 7, y - 3, z + 6), (2, 6), 240, target, "#ffffff")
    return scene


def orbit(scene, target, distance, elevation, azimuth):
    e, a = math.radians(elevation), math.radians(azimuth)
    x, y, z = target
    position = (x + distance * math.sin(a) * math.cos(e), y - distance * math.cos(a) * math.cos(e), z + distance * math.sin(e))
    camera(scene, position, target, lens=62)


def letter(text, height, metal):
    """A raised letter lying at `height`."""
    data = bpy.data.curves.new("letter", "FONT")
    data.body, data.size, data.align_x, data.align_y = text, 1.7, "CENTER", "CENTER"
    data.extrude, data.bevel_depth, data.bevel_resolution = 0.04, 0.02, 3
    obj = bpy.data.objects.new("letter", data)
    obj.location = (0, 0, height)
    bpy.context.collection.objects.link(obj)
    data.materials.append(metal)
    return obj


def coin(metal, radius=1.5, thickness=0.2, text=None):
    """A made-up coin: raised rim, a star or a letter, and a milled edge."""
    rim, field, half = radius * 0.9, radius * 0.87, thickness / 2
    body = [(0, half - 0.05), (field, half - 0.05), (rim, half), (radius - 0.03, half), (radius, half - 0.03)]
    parts = [lathe(body + [(r, -z) for r, z in reversed(body)], metal)]
    points = []
    for i in range(10):
        a, r = math.pi / 2 + i * math.pi / 5, radius * (0.56 if i % 2 == 0 else 0.23)
        points.append((r * math.cos(a), r * math.sin(a)))
    for side in (1, -1):
        base, peak = side * (half - 0.055), side * (half + 0.045)
        if text is None:
            star = [(x, y, base) for x, y in points] + [(0, 0, peak)]
            parts.append(mesh(star, [(i, (i + 1) % 10, 10) for i in range(10)], metal))
        elif side == 1:
            parts.append(letter(text, base, metal))
        for i in range(40):
            a = i * math.pi / 20
            bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=8, radius=0.035, location=(0.77 * radius * math.cos(a), 0.77 * radius * math.sin(a), base))
            parts.append(paint(smooth(bpy.context.object), metal))
    for i in range(120):
        a = i * math.pi / 60
        bpy.ops.mesh.primitive_cube_add(size=1, location=(radius * math.cos(a), radius * math.sin(a), 0), rotation=(0, 0, a))
        ridge = paint(bpy.context.object, metal)
        ridge.scale = (0.025, 0.035, thickness - 0.07)
        parts.append(ridge)
    bpy.context.view_layer.update()
    return parts


def place(parts, location, lean=0, turn=0):
    move = Matrix.Translation(location) @ Matrix.Rotation(math.radians(turn), 4, "Z") @ Matrix.Rotation(math.radians(lean), 4, "X")
    for part in parts:
        part.matrix_world = move @ part.matrix_world


if which == "lobby":
    scene = new_scene("#dfe6f0", 0.4)
    pool_table.build()
    rack(5, -5, pool_table.BALL, 0.42)
    ball(f"{textures}/ball0.png", 5, -10.2, pool_table.BALL, pool_table.BALL)
    # As tall as a phone, with the rack in the part no sheet covers.
    camera(scene, (5, -15.6, 7.6), (5, -6.7, 0), lens=58, shift=-0.44)
    render(scene, out, 402 * pixels, 874 * pixels, samples)
elif which == "rack":
    scene = studio((0, 1.6, 0.4))
    rack(0, 0, 0.5, 0.66)
    orbit(scene, (0, 1.5, 0.35), 12.6, 42, 14)
    render(scene, out, 402 * pixels, 330 * pixels, samples)
elif which in ("heads", "tails"):
    scene = new_scene("#ffffff", 0.5, transparent=True)
    coin(roughen(material("gold", "#e2ad45", 0.24, 1), 7, 0.04), text=which[0].upper())
    lamp((-3, 4, 6), (4, 4), 420, (0, 0, 0), "#ffffff")
    lamp((5, -3, 4), (1.5, 5), 160, (0, 0, 0), "#ffffff")
    camera(scene, (0, 0, 10), ortho=3.1)
    render(scene, out, 200 * pixels, 200 * pixels, samples)
else:
    scene = studio((0, 0, 0.9))
    gold = roughen(material("gold", "#e2ad45", 0.2, 1), 7, 0.04)
    silver = roughen(material("silver", "#cfd2d6", 0.2, 1), 7, 0.04)
    place(coin(silver), (0.55, -0.75, 0.1), turn=20)
    place(coin(gold), (-0.35, 0.72, 1.47), lean=77, turn=-16)
    orbit(scene, (0.1, -0.1, 0.95), 13.5, 32, 6)
    render(scene, out, 240 * pixels, 240 * pixels, samples)

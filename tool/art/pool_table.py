"""The pool table, in the simulation's own units: 10 x 20, y running down."""

import math

import bpy
from scene import *

BALL = 0.29
RAIL_TOP = 0.52
RAIL_WIDTH = 1.3
CUSHION = 0.46
CLOTH = "#17587f"
# Holes sit just outside the cushion line, so a ball vanishes into them.
POCKETS = [(-0.17, 0.17, 0.66), (10.17, 0.17, 0.66), (-0.17, -20.17, 0.66), (10.17, -20.17, 0.66), (-0.42, -10, 0.58), (10.42, -10, 0.58)]


def _cushion(start, end, along, edge, outward, gap_start, gap_end, m):
    # Cross-section: distance from the playing edge, height.
    profile = [(0, 0.34), (0.02, 0.40), (0.07, 0.425), (CUSHION + 0.02, 0.47), (CUSHION + 0.02, 0), (0.12, 0), (0.04, 0.28)]
    vertices = []
    for origin, sign, gap in ((start, 1, gap_start), (end, -1, gap_end)):
        for d, z in profile:
            t = origin + sign * (gap - d * (0.8 if gap > 0.75 else 0.35))
            q = edge + outward * d
            vertices.append((t, q, z) if along == "x" else (q, t, z))
    n = len(profile)
    faces = [tuple(range(n)), tuple(range(n, 2 * n))[::-1]] + [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
    obj = mesh(vertices, faces, m)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent()
    bpy.ops.object.mode_set(mode="OBJECT")
    return bevel(obj, 0.02)


def _floor():
    m = material("floor", "#936540", 0.45)
    nodes, links = m.node_tree.nodes, m.node_tree.links
    brick, coords, mapping = nodes.new("ShaderNodeTexBrick"), nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeMapping")
    mapping.inputs["Rotation"].default_value = (0, 0, math.pi / 2)
    for key, value in {"Scale": 0.35, "Mortar Size": 0.006, "Brick Width": 4, "Row Height": 0.6}.items():
        brick.inputs[key].default_value = value
    for key, value in {"Color1": "#a9794f", "Color2": "#936540", "Mortar": "#3a2415"}.items():
        brick.inputs[key].default_value = linear(value)
    links.new(coords.outputs["Object"], mapping.inputs[0])
    links.new(mapping.outputs[0], brick.inputs["Vector"])
    links.new(brick.outputs[0], nodes["Principled BSDF"].inputs["Base Color"])
    box(-60, 70, -80, 60, -9.2, -9, m)


def build():
    cloth = roughen(material("cloth", CLOTH, 0.95, Sheen_Weight=0.35, Sheen_Roughness=0.4), 60, 0.25, 4)
    cushion_cloth = roughen(material("cushion", CLOTH, 0.95, Sheen_Weight=0.05), 60, 0.2, 4)
    rail_y, rail_x = wood("rail y", "#2a130a", "#5a2f18"), wood("rail x", "#2a130a", "#5a2f18", "X")
    leather = roughen(material("leather", "#4a3a31", 0.55, coat=0.1), 9, 0.3, 6, 0.02)
    rim = material("rim", "#17120f", 0.35, coat=0.4)
    dark = material("dark", "#050404", 0.9)
    pearl = material("pearl", "#efe7d6", 0.25, coat=1)

    slab = bevel(box(-0.6, 10.6, -20.6, 0.6, -0.8, 0, cloth), 0.01)
    w, c = RAIL_WIDTH, CUSHION
    rails = [
        box(-w, -c, -20 - w, w, -1.6, RAIL_TOP, rail_y),
        box(10 + c, 10 + w, -20 - w, w, -1.6, RAIL_TOP, rail_y),
        box(-c, 10 + c, c, w, -1.6, RAIL_TOP, rail_x),
        box(-c, 10 + c, -20 - w, -20 - c, -1.6, RAIL_TOP, rail_x),
    ]
    corner, side = 0.86, 0.66
    cushions = [
        _cushion(0, 10, "x", 0, 1, corner, corner, cushion_cloth),
        _cushion(0, 10, "x", -20, -1, corner, corner, cushion_cloth),
    ]
    for edge, outward in ((0, -1), (10, 1)):
        cushions.append(_cushion(-20, -10, "y", edge, outward, corner, side, cushion_cloth))
        cushions.append(_cushion(-10, 0, "y", edge, outward, side, corner, cushion_cloth))
    playing_area = box(-0.02, 10.02, -20.02, 0.02, -3, 4, cloth)
    for x, y, r in POCKETS:
        hole = cylinder(x, y, -3, 3, r, cloth)
        for part in [slab, *rails, *cushions]:
            cut(part, hole)
        # A leather bucket narrowing to a dark drop, so the wall catches light.
        throat = [(r + 0.02, -0.02), (r - 0.01, -0.10), (r - 0.07, -0.45), (r - 0.17, -0.95), (r - 0.24, -1.5)]
        for part in (lathe(throat, leather), cylinder(0, 0, -1.6, -1.45, r, dark)):
            part.location.x += x
            part.location.y += y
        # The collar and its lining, kept off the playing surface.
        bpy.ops.mesh.primitive_torus_add(major_radius=r + 0.015, minor_radius=0.05, major_segments=128, minor_segments=16, location=(x, y, RAIL_TOP - 0.01))
        collar = paint(smooth(bpy.context.object), rim)
        lining = lathe([(r + 0.01, RAIL_TOP - 0.01), (r, 0.2), (r, -0.05)], leather)
        lining.location = (x, y, 0)
        for part in (collar, lining):
            if part is lining:
                part.modifiers.new("solid", "SOLIDIFY").thickness = 0.03
            cut(part, playing_area)
    for rail in rails:
        bevel(rail, 0.07, 4)

    for t in (2.5, 5, 7.5):
        spots = [(t, 0.9), (t, -20.9)] + [(x, y) for x in (-0.9, 10.9) for y in (-t, -10 - t)]
        for x, y in spots:
            cylinder(x, y, RAIL_TOP - 0.02, RAIL_TOP + 0.004, 0.06, pearl, vertices=32)
    _floor()
    for y in (-4, -10, -16):
        lamp((5, y, 13), (3.2, 4.6), 1500)
    # Lights the floor only: it hangs below the table top.
    lamp((5, -10, -2), (60, 70), 4500)


def cue(tip, back, elevation=3.5, length=12.2):
    """A cue whose tip is at `tip`, running off in the direction `back`."""
    e, flat = math.radians(elevation), Vector((*back, 0)).normalized()
    d = Vector((flat.x * math.cos(e), flat.y * math.cos(e), math.sin(e)))
    sections = [
        (0, 0.04, 0.072, 0.076, material("chalk", "#2f78b8", 0.95)),
        (0.04, 0.16, 0.076, 0.078, material("ferrule", "#f3efe4", 0.3)),
        (0.16, 7.4, 0.078, 0.135, wood("maple", "#d9b27a", "#c89a5e", "X", 0.28, 0.5)),
        (7.4, 7.5, 0.135, 0.136, material("ring", "#d8d8d8", 0.2, 1)),
        (7.5, length, 0.136, 0.18, material("butt", "#17110f", 0.25, coat=1)),
    ]
    for a, b, r0, r1, m in sections:
        bpy.ops.mesh.primitive_cone_add(
            vertices=64, radius1=r0, radius2=r1, depth=b - a, location=Vector(tip) + d * ((a + b) / 2), rotation=d.to_track_quat("Z", "Y").to_euler()
        )
        obj = paint(smooth(bpy.context.object), m)
        obj.modifiers.new("edges", "EDGE_SPLIT")

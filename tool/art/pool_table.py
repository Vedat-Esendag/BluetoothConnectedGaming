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
    profile = [(0, 0.30), (0.02, 0.35), (0.07, 0.38), (CUSHION + 0.02, 0.49), (CUSHION + 0.02, 0), (0.12, 0), (0.04, 0.28)]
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
    """Dark oak boards, each with its own tone and grain."""
    m = material("floor", "#5b4636", 0.42, coat=0.15)
    nodes, links = m.node_tree.nodes, m.node_tree.links
    shader, coords = nodes["Principled BSDF"], nodes.new("ShaderNodeTexCoord")

    def mapped(scale, turn=0):
        mapping = nodes.new("ShaderNodeMapping")
        mapping.inputs["Rotation"].default_value = (0, 0, turn)
        mapping.inputs["Scale"].default_value = scale
        links.new(coords.outputs["Object"], mapping.inputs[0])
        return mapping.outputs[0]

    brick = nodes.new("ShaderNodeTexBrick")
    brick.offset, brick.offset_frequency = 0.37, 2
    for key, value in {"Scale": 1, "Mortar Size": 0.012, "Mortar Smooth": 0.3, "Brick Width": 11, "Row Height": 1.15}.items():
        brick.inputs[key].default_value = value
    for key, value in {"Color1": "#6b5442", "Color2": "#4d3a2c", "Mortar": "#1c140f"}.items():
        brick.inputs[key].default_value = linear(value)
    links.new(mapped((1, 1, 1), math.pi / 2), brick.inputs["Vector"])

    grain = nodes.new("ShaderNodeTexNoise")
    grain.inputs["Scale"].default_value, grain.inputs["Detail"].default_value = 1.6, 10
    grain.inputs["Distortion"].default_value = 0.6
    links.new(mapped((5, 0.28, 1)), grain.inputs["Vector"])
    ramp = nodes.new("ShaderNodeValToRGB")
    for stop, position, shade in zip(ramp.color_ramp.elements, (0.3, 0.72), (0.55, 1.15)):
        stop.position, stop.color = position, (shade, shade, shade, 1)
    links.new(grain.outputs[0], ramp.inputs[0])
    mix = nodes.new("ShaderNodeVectorMath")
    mix.operation = "MULTIPLY"
    links.new(brick.outputs[0], mix.inputs[0])
    links.new(ramp.outputs[0], mix.inputs[1])
    links.new(mix.outputs[0], shader.inputs["Base Color"])
    box(-40, 50, -60, 40, -3.2, -3, m)


def _outline(m, radius=0.95):
    """A solid whose sides are the rounded outer edge of the table."""
    w, corners = RAIL_WIDTH, []
    for x, y, start in ((10 + w, w, 0), (-w, w, 90), (-w, -20 - w, 180), (10 + w, -20 - w, 270)):
        cx, cy = x - math.copysign(radius, x - 5), y - math.copysign(radius, y + 10)
        for i in range(25):
            a = math.radians(start + i * 90 / 24)
            corners.append((cx + radius * math.cos(a), cy + radius * math.sin(a)))
    n = len(corners)
    vertices = [(x, y, z) for z in (-4, 4) for x, y in corners]
    faces = [tuple(range(n))[::-1], tuple(range(n, 2 * n))] + [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
    return mesh(vertices, faces, m)


def _castings(m):
    """Satin black metal round the pockets, a little proud of the wood."""
    w, c, reach, low, top = RAIL_WIDTH, CUSHION, 1.02, 0.3, RAIL_TOP + 0.035
    parts = [
        box(*x, *y, low, top, m)
        for x in ((-w - 1, reach), (10 - reach, 11 + w))
        for y in ((-reach, w + 1), (-21 - w, -20 + reach))
    ]
    parts += [box(*x, -10.92, -9.08, low, top, m) for x in ((-w - 1, 0), (10, 11 + w))]
    return parts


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
    castings = _castings(material("casting", "#2b2a29", 0.38, 0.6, coat=0.2))
    outline = _outline(cloth)
    inside = box(-c, 10 + c, -20 - c, c, -3, 4, cloth)
    for part in (*rails, *castings):
        cut(part, outline, keep_inside=True)
    for part in castings:
        cut(part, inside)
    playing_area = box(-0.02, 10.02, -20.02, 0.02, -3, 4, cloth)
    for x, y, r in POCKETS:
        hole = cylinder(x, y, -3, 3, r, cloth)
        for part in [slab, *rails, *cushions, *castings]:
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
        bevel(rail, 0.13, 5)
    for casting in castings:
        bevel(casting, 0.035, 3)

    for t in (2.5, 5, 7.5):
        ends = [(t, 0.88), (t, -20.88)]
        sides = [(x, y) for x in (-0.88, 10.88) for y in (-t, -10 - t)]
        for x, y in ends + sides:
            inlay = cylinder(x, y, RAIL_TOP - 0.02, RAIL_TOP + 0.004, 0.1, pearl, vertices=4)
            inlay.scale = (1.5, 0.75, 1) if (x, y) in ends else (0.75, 1.5, 1)
    cylinder(5, -5, -0.01, 0.002, 0.07, material("spot", "#0d2f45", 0.9), vertices=48)
    _floor()
    for y in (-4, -10, -16):
        lamp((5, y, 13), (3.2, 4.6), 1300)
    # The rest of the room: soft light from one side, which gives the cushions
    # and the table itself a shadow on the same side as the balls'. Kept out of
    # reflections, or it glares on the boards.
    room = lamp((-9, 6, 22), (12, 12), 5200, (5, -10, 0), "#e8eeff")
    room.visible_glossy = False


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

"""Shared Blender helpers for NearPlay's rendered artwork (see README.md)."""

import math

import bpy
from mathutils import Matrix, Vector


def linear(hex_color):
    """'#rrggbb' as the linear RGBA Blender expects."""
    out = []
    for i in (1, 3, 5):
        c = int(hex_color[i : i + 2], 16) / 255
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (*out, 1)


def new_scene(ambient, strength, transparent=False):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 6
    scene.view_settings.view_transform = "Khronos PBR Neutral"
    scene.render.film_transparent = transparent
    if transparent:
        scene.render.image_settings.color_mode = "RGBA"
    scene.world = bpy.data.worlds.new("world")
    scene.world.use_nodes = True
    background = scene.world.node_tree.nodes["Background"]
    background.inputs[0].default_value = linear(ambient)
    background.inputs[1].default_value = strength
    return scene


def material(name, color, rough=0.5, metal=0, coat=0, **inputs):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = linear(color)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    p.inputs["Coat Weight"].default_value = coat
    p.inputs["Coat Roughness"].default_value = 0.04
    for key, value in inputs.items():
        p.inputs[key.replace("_", " ")].default_value = value
    return m


def roughen(m, scale, strength, detail=6, distance=0.02, stretch=None, colors=None):
    """Bump `m` with noise, and optionally let the noise mix two colours."""
    tree, nodes = m.node_tree, m.node_tree.nodes
    shader = nodes["Principled BSDF"]
    coords = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeMapping")
    if stretch:
        mapping.inputs["Scale"].default_value = stretch
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = detail
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = strength
    bump.inputs["Distance"].default_value = distance
    tree.links.new(coords.outputs["Object"], mapping.inputs[0])
    tree.links.new(mapping.outputs[0], noise.inputs["Vector"])
    tree.links.new(noise.outputs[0], bump.inputs["Height"])
    tree.links.new(bump.outputs[0], shader.inputs["Normal"])
    if colors:
        ramp = nodes.new("ShaderNodeValToRGB")
        for stop, position, color in zip(ramp.color_ramp.elements, (0.32, 0.68), colors):
            stop.position, stop.color = position, linear(color)
        tree.links.new(noise.outputs[0], ramp.inputs[0])
        tree.links.new(ramp.outputs[0], shader.inputs["Base Color"])
    return m


def wood(name, dark, light, along="Y", rough=0.32, coat=0.35):
    stretch = (9, 0.5, 9) if along == "Y" else (0.5, 9, 9)
    return roughen(material(name, dark, rough, coat=coat), 1.4, 0.05, 10, 0.01, stretch, (dark, light))


def paint(obj, m):
    obj.data.materials.clear()
    obj.data.materials.append(m)
    return obj


def smooth(obj):
    for face in obj.data.polygons:
        face.use_smooth = True
    return obj


def bevel(obj, width, segments=3):
    b = obj.modifiers.new("bevel", "BEVEL")
    b.width, b.segments, b.limit_method = width, segments, "ANGLE"
    return obj


def cut(obj, cutter, keep_inside=False):
    b = obj.modifiers.new("cut", "BOOLEAN")
    b.operation, b.object, b.solver = "INTERSECT" if keep_inside else "DIFFERENCE", cutter, "EXACT"
    cutter.hide_render = True


def box(x0, x1, y0, y1, z0, z1, m):
    bpy.ops.mesh.primitive_cube_add(size=1, location=((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
    obj = bpy.context.object
    obj.scale = (x1 - x0, y1 - y0, z1 - z0)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return paint(obj, m)


def cylinder(x, y, z0, z1, r0, m, r1=None, vertices=128):
    bpy.ops.mesh.primitive_cone_add(
        vertices=vertices, radius1=r0, radius2=r0 if r1 is None else r1, depth=z1 - z0, location=(x, y, (z0 + z1) / 2)
    )
    return paint(bpy.context.object, m)


def mesh(vertices, faces, m):
    data = bpy.data.meshes.new("mesh")
    data.from_pydata(vertices, [], faces)
    data.validate()
    data.update()
    obj = bpy.data.objects.new("mesh", data)
    bpy.context.collection.objects.link(obj)
    return paint(obj, m)


def lathe(profile, m, steps=128):
    """Spin a list of (radius, z) round the z axis."""
    turn = [2 * math.pi * j / steps for j in range(steps)]
    vertices = [(r * math.cos(a), r * math.sin(a), z) for r, z in profile for a in turn]
    faces = [
        (i * steps + j, i * steps + (j + 1) % steps, (i + 1) * steps + (j + 1) % steps, (i + 1) * steps + j)
        for i in range(len(profile) - 1)
        for j in range(steps)
    ]
    return smooth(mesh(vertices, faces, m))


def lamp(location, size, power, target=None, color="#fff3e0"):
    """A rectangular light that shows in reflections but not to the camera."""
    light = bpy.data.lights.new("lamp", "AREA")
    light.shape, light.size, light.size_y, light.energy = "RECTANGLE", *size, power
    light.color = linear(color)[:3]
    obj = bpy.data.objects.new("lamp", light)
    obj.location = location
    obj.visible_camera = False
    if target:
        look_at(obj, target)
    bpy.context.collection.objects.link(obj)
    return obj


def look_at(obj, target):
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()


def camera(scene, location, target=None, lens=None, ortho=None, shift=0):
    data = bpy.data.cameras.new("camera")
    data.clip_end = 300
    if ortho:
        data.type, data.ortho_scale = "ORTHO", ortho
    else:
        data.lens, data.sensor_fit, data.shift_y = lens, "HORIZONTAL", shift
    obj = bpy.data.objects.new("camera", data)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    if target:
        look_at(obj, target)
    scene.camera = obj


def render(scene, path, width, height, samples):
    scene.render.resolution_x, scene.render.resolution_y = int(width), int(height)
    scene.cycles.samples = samples
    if path.endswith(".jpg"):
        scene.render.image_settings.file_format = "JPEG"
        scene.render.image_settings.quality = 90
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def ball(texture, x, y, z, radius, face=(0, 0, 1), roll=0):
    """A pool ball whose number looks along `face`, turned by `roll` degrees."""
    bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=64, radius=radius, calc_uvs=True)
    obj = smooth(bpy.context.object)
    uv = obj.data.uv_layers[0].data
    centre = min(obj.data.loops, key=lambda l: (uv[l.index].uv[0] - 0.25) ** 2 + (uv[l.index].uv[1] - 0.5) ** 2)
    number, pole = obj.data.vertices[centre.vertex_index].co.normalized(), Vector((0, 0, 1))
    start = Matrix((pole.cross(number).normalized(), pole, number)).transposed()
    f, up = Vector(face).normalized(), Vector((0, 1, 0))
    up = Matrix.Rotation(math.radians(roll), 3, f) @ (up - f * up.dot(f)).normalized()
    end = Matrix((up.cross(f).normalized(), up, f)).transposed()
    obj.matrix_world = Matrix.Translation((x, y, z)) @ (end @ start.inverted()).to_4x4()
    m = material("ball", "#ffffff", 0.09, coat=1, IOR=1.55)
    image = m.node_tree.nodes.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(texture)
    m.node_tree.links.new(image.outputs[0], m.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    return paint(obj, m)

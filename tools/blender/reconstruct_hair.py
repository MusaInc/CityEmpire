"""Generate replacement grooms on the existing WorldState Blender donors.

Run Blender with the appropriate donor open and pass -- ade|jules OUTPUT_DIR.
The exported GLB contains the replacement meshes and their rig. The guides are
also saved as editable curves in a separate Blender scene.
"""
import math
import random
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Quaternion, Vector

sys.path.insert(0, str(Path(__file__).parent))
from hero_groom import eye_centre, mesh_tree

TAU = math.tau
HEAD = "b_head"
TAIL = ("b_pony_base", "b_pony_mid", "b_pony_tip")


def atlas(path, name, filament_count, clear, seed):
    """Bake original longitudinal fibres and their analytic coverage and slope."""
    rng = np.random.default_rng(seed)
    size = 256
    v, u = np.mgrid[0:size, 0:size].astype(np.float32) / (size - 1)
    block = np.floor(u * 4)
    across = u * 4 - block
    core = np.zeros_like(u)
    pigment = np.zeros_like(u)
    gradient = np.zeros_like(u)
    for i in range(filament_count):
        centre = (i + rng.uniform(.14, .86)) / filament_count
        phase = rng.uniform(0, TAU)
        wave = v * rng.uniform(3, 10) + phase + block * 1.71
        drift = rng.uniform(.003, .024)
        width = rng.uniform(.007, .023)
        end = rng.uniform(.78, 1.10)
        separation = across - centre - np.sin(wave) * drift
        strand = np.exp(-.5 * (separation / width) ** 2)
        taper = np.clip((end - v) * 12 + .2, 0, 1)
        core = np.maximum(core, strand * taper)
        pigment += strand * rng.uniform(-.13, .17)
        gradient += -separation / width * strand * .037
    edge = np.clip(np.minimum(across - .11, .89 - across) * 18, 0, 1)
    if clear:
        # Keep each clump continuous. Fine filaments split off at the
        # margins and tips, where individual strand coverage matters.
        center = np.abs(across - .5 - .018 * np.sin(v * TAU + block))
        taper = 1 - .63 * np.clip((v - .58) / .42, 0, 1) ** 2
        support = np.clip((.31 * taper - center) / .12, 0, 1)
        support *= .76 * np.clip((1 - v) * 7.5, 0, 1)
        filaments = np.clip(core * 1.65, 0, 1)
        opacity = np.maximum(support, filaments) * edge * np.clip(v * 10, 0, 1)
    else:
        opacity = np.ones_like(v)
    value = np.clip(.73 + .59 * pigment + .058 * v, .48, .93)
    albedo = np.stack((value, value * .86, value * .73, opacity), axis=-1)
    control = np.stack((.5 + .025 * np.sin(v * 8 + across * TAU), np.ones_like(v),
                        .78 + .20 * core, v), axis=-1)
    detail = np.stack((.5 + np.clip(gradient, -.24, .24), .5 + .012 * np.sin(v * 100),
                       np.ones_like(v), .57 + .22 * (1 - core)), axis=-1)
    for suffix, values in (("albedo", albedo), ("control", control), ("detail", detail)):
        image = bpy.data.images.new(name + "_" + suffix, size, size, alpha=True)
        image.colorspace_settings.name = 'Non-Color'
        image.pixels.foreach_set(values.astype(np.float32).ravel())
        image.filepath_raw = str(path / (image.name + ".png"))
        image.file_format = "PNG"
        image.save()


class Surface:
    def __init__(self):
        self.vertices, self.faces, self.uv, self.secondary, self.weights = [], [], [], [], []
        self.guides = []

    def grid(self, rows, uv_rows, data_rows, weights):
        start = len(self.vertices)
        stride = len(rows[0])
        for row, uv, data, weight in zip(rows, uv_rows, data_rows, weights):
            self.vertices.extend(row)
            self.uv.extend(uv)
            self.secondary.extend([data] * stride)
            self.weights.extend([weight] * stride)
        for j in range(len(rows) - 1):
            for i in range(stride - 1):
                a = start + j * stride + i
                self.faces.append((a, a + 1, a + stride + 1, a + stride))

    def card(self, points, sides, widths, tile, weights=None, lod=0., across=(-1., 0., 1.)):
        self.guides.append(points)
        count = len(points)
        self.grid([[p + n * w * x for x in across] for p, n, w in zip(points, sides, widths)],
                  [[((tile + .15 + (x + 1) * .35) / 4, i / (count - 1)) for x in across]
                   for i in range(count)],
                  [(1., lod)] * count, weights or [{HEAD: 1.}] * count)

    def apply(self, obj, material_name):
        mesh = bpy.data.meshes.new(obj.name + "_reconstruction")
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        for polygon in mesh.polygons:
            polygon.use_smooth = True
        for name, coordinates in (("UVMap", self.uv), ("Coverage", self.secondary)):
            layer = mesh.uv_layers.new(name=name)
            for loop in mesh.loops:
                uv = coordinates[loop.vertex_index]
                layer.data[loop.index].uv = uv if name == "UVMap" else (uv[0], 1 - uv[1])
        mesh.uv_layers.active_index = 0
        material = bpy.data.materials.new(material_name)
        material.diffuse_color = (.045, .023, .013, 1.)
        material.roughness = .68
        mesh.materials.append(material)
        obj.data = mesh
        obj.vertex_groups.clear()
        groups = {}
        for index, weights in enumerate(self.weights):
            for name, weight in weights.items():
                if weight > 0.00001:
                    if name not in groups:
                        groups[name] = obj.vertex_groups.new(name=name)
                    groups[name].add([index], weight, 'REPLACE')
        return obj

    def save_guides(self, name):
        if not self.guides:
            return
        data = bpy.data.curves.new(name, 'CURVE')
        data.dimensions = '3D'
        for points in self.guides:
            spline = data.splines.new('POLY')
            spline.points.add(len(points) - 1)
            for point, position in zip(spline.points, points):
                point.co = (*position, 1.)
        obj = bpy.data.objects.new(name, data)
        bpy.context.collection.objects.link(obj)
        obj.hide_render = True


def direction(angle, polar):
    return Vector((math.sin(angle) * math.sin(polar), math.cos(angle) * math.sin(polar), math.cos(polar)))


def smooth(x):
    x = max(0., min(x, 1.))
    return x * x * (3 - 2 * x)


class Scalp:
    def __init__(self, face, who):
        eye = eye_centre(face)
        self.centre = Vector((0, eye.y - .071, eye.z + .035))
        self.tree = mesh_tree(face.data)
        self.ade = who == "ade"

    def edge(self, angle):
        front = math.cos(angle)
        if self.ade:
            temple = math.exp(-((abs(math.sin(angle)) - .78) / .16) ** 2) * max(0, front)
            return 1.62 - .42 * front - .08 * temple + .008 * math.sin(angle * 17)
        temple = math.exp(-((abs(math.sin(angle)) - .88) / .12) ** 2) * max(0, front)
        temple_lock = .17 * math.exp(-((front - .43) / .18) ** 2)
        nape = .21 * max(0., -front) ** 1.2 + .12 * math.exp(-((front + .55) / .24) ** 2)
        return 1.67 - .45 * front - .07 * temple + temple_lock + nape + .012 * math.sin(angle * 11)

    def sample(self, ray, lift):
        hit, _, _, _ = self.tree.ray_cast(self.centre + ray * .30, -ray)
        if hit is None:
            hit = self.centre + ray * .068
        return hit + ray * lift

    def backing(self):
        surface = Surface()
        rows, uvs, data = [], [], []
        for j in range(25):
            t = j / 24
            row = []
            for i in range(81):
                angle = TAU * i / 80
                polar = .003 + t * (self.edge(angle) - .003)
                ray = direction(angle, polar)
                lift = (.0043 + .0012 * math.cos(angle * 3 + t * 5)) * (1 - .82 * t ** 6)
                row.append(self.sample(ray, lift))
            rows.append(row)
            uvs.append([(i / 80, t) for i in range(81)])
            data.append((1., 0.))
        surface.grid(rows, uvs, data, [{HEAD: 1.}] * len(rows))
        # UV2.x carries the density taper across the hairline and fade.
        for j, row in enumerate(rows):
            t = j / (len(rows) - 1)
            for i in range(len(row)):
                angle = TAU * i / 80
                width = .082 + .018 * math.cos(angle * 2)
                surface.secondary[j * len(row) + i] = (smooth((1 - t) / width), 0.)
        surface.guides.extend([list(column) for column in zip(*rows)][::8])
        return surface


def curls(scalp):
    rng = random.Random(4201)
    surface = Surface()
    for i in range(515):
        angle = i * 2.39996323 + rng.uniform(-.11, .11)
        polar = math.acos(1. - .99 * (i + .5) / 515) * 1.02
        boundary = min(1.38, scalp.edge(angle) * (.88 if math.cos(angle) > .3 else .81))
        if polar > boundary:
            continue
        normal = direction(angle, polar)
        axis = normal.cross(Vector((0, 1, .2))).normalized()
        axis.rotate(Quaternion(normal, rng.uniform(-math.pi, math.pi)))
        other = normal.cross(axis)
        root = scalp.sample(normal, .0030)
        size = rng.uniform(.0029, .0060) * (1. - .48 * smooth((polar / boundary - .81) / .19))
        handed = rng.choice((-1, 1))
        loops = rng.uniform(.82, 1.46)
        phase = rng.uniform(0, TAU)
        points, sides, widths = [], [], []
        for j in range(10):
            t = j / 9
            a = phase + TAU * loops * t * handed
            curl = axis * math.cos(a) + other * math.sin(a)
            rise = size * (1.65 * math.sin(t * math.pi * .84) + .43 * t)
            points.append(root + curl * size * (.64 + .40 * math.sin(t * math.pi)) +
                          normal * rise + axis * size * (t - .34) * .85)
            sides.append((curl * .83 + normal * .58).normalized())
            widths.append(size * rng.uniform(.29, .45) * (.22 + .78 * math.sin(math.pi * (.1 + .83 * t))))
        surface.card(points, sides, widths, i % 4, lod=.52 if size <= .0048 else 0., across=(-1., 1.))
    return surface


def pony_path(scalp, t):
    return scalp.centre + Vector((.008 * math.sin(t * 3.9) * t,
                                  -.067 - .084 * smooth(t * 1.95) - .017 * t + .022 * smooth((t - .61) / .39),
                                  .029 + .019 * math.sin(t * 5.2) - .195 * t))


def tail_weights(t):
    blend = min(t * 2.9, 2.99999)
    if blend < 1:
        return {HEAD: 1 - smooth(blend), TAIL[0]: smooth(blend)}
    index = min(int(blend) - 1, 1)
    fraction = smooth(blend - int(blend))
    return {TAIL[index]: 1 - fraction, TAIL[index + 1]: fraction}


def add_tail_bones(rig, scalp):
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode='EDIT')
    parent = rig.data.edit_bones[HEAD]
    for name, t in zip(TAIL, (0., .33, .65)):
        bone = rig.data.edit_bones.new(name)
        bone.head = pony_path(scalp, t)
        bone.tail = pony_path(scalp, t + .28)
        bone.parent = parent
        parent = bone
    bpy.ops.object.mode_set(mode='OBJECT')


def pony_shell(scalp):
    surface = scalp.backing()
    # Use a separate continuous tube for the packed mass under the outer cards.
    rows, uvs, data, weights = [], [], [], []
    for j in range(22):
        t = .98 * j / 21
        p = pony_path(scalp, t)
        axis = (pony_path(scalp, t + .01) - p).normalized()
        right = Vector((1, 0, 0))
        back = axis.cross(right).normalized()
        radius = (.017 + .014 * math.sin(t * math.pi)) * (1 - .84 * smooth((t - .61) / .39))
        radius *= 1 - .98 * smooth((t - .86) / .12)
        row = []
        for i in range(17):
            a = TAU * i / 16
            row.append(p + radius * (right * math.cos(a) + back * .74 * math.sin(a)))
        rows.append(row)
        uvs.append([(i / 16, t) for i in range(17)])
        data.append((1., 0.))
        weights.append(tail_weights(t))
    surface.grid(rows, uvs, data, weights)
    # A small wrapped band closes the gap between the gathered scalp and tail.
    rows, uvs = [], []
    for j in range(5):
        t = j * .009 + .014
        p = pony_path(scalp, t)
        tangent = (pony_path(scalp, t + .01) - p).normalized()
        back = tangent.cross(Vector((1, 0, 0))).normalized()
        radius = .019 + .0013 * math.sin(math.pi * j / 4)
        rows.append([p + radius * (Vector((1, 0, 0)) * math.cos(i * TAU / 16)
                      + back * .86 * math.sin(i * TAU / 16)) for i in range(17)])
        uvs.append([(i / 16, j / 4) for i in range(17)])
    band = Surface()
    band.grid(rows, uvs, [(1., 0.)] * 5, [{HEAD: 1.}] * 5)
    start = len(surface.vertices)
    surface.vertices.extend(band.vertices)
    surface.weights.extend(band.weights)
    surface.uv.extend(band.uv)
    surface.secondary.extend(band.secondary)
    surface.faces.extend(tuple(start + i for i in q) for q in band.faces)
    return surface, len(band.faces)


def pony_cards(scalp):
    rng = random.Random(7902)
    surface = Surface()
    gather = Vector((0, -1, .38)).normalized()
    for i in range(54):
        angle = TAU * i / 54 + rng.uniform(-.026, .026)
        start = direction(angle, scalp.edge(angle) - rng.uniform(.002, .074))
        points, sides, widths = [], [], []
        for j in range(13):
            t = j / 12
            ray = start.lerp(gather, t * .94)
            ray.z += .27 * math.sin(t * math.pi)
            ray.normalize()
            if points:
                forward = scalp.sample(ray, .004) - points[-1]
            else:
                forward = gather - ray
            sides.append(ray.cross(forward).normalized())
            points.append(scalp.sample(ray, .0009 + .0060 * math.sin(t * math.pi * .85)))
            widths.append((.0017 + .0031 * math.sin(t * math.pi)) * rng.uniform(.74, 1.24))
        surface.card(points, sides, widths, i % 4, lod=.36)
    # Fine, shorter perimeter hairs overlap the packed root surface.
    for i in range(80):
        a = TAU * (i + rng.uniform(-.3, .3)) / 80
        if math.cos(a) < -.63 and i % 2:
            continue
        length = rng.uniform(.044, .124)
        points, sides, widths = [], [], []
        for j in range(6):
            t = j / 5
            ray = direction(a + .046 * t * math.sin(a), scalp.edge(a) - .07 + length * t)
            points.append(scalp.sample(ray, .0015 + math.sin(t * math.pi) * .0016))
            sides.append(ray.cross(Vector((0, 0, 1))).normalized())
            widths.append(rng.uniform(.00065, .00125) * (1 - .84 * t))
        surface.card(points, sides, widths, i % 4, lod=.9, across=(-1., 1.))
    for i in range(43):
        a = i * 2.39996323
        # Give adjacent cards related endpoints so the edge reads as
        # a few locks instead of a ring of equally separated ends.
        length = .965 + .048 * math.cos(a * 2 - .35) + rng.uniform(-.041, .041)
        start = rng.uniform(-.025, .21)
        bulk = rng.uniform(.86, 1.20)
        points, sides, widths, weights = [], [], [], []
        for j in range(15):
            f = j / 14
            t = start + (length - start) * f
            p = pony_path(scalp, t)
            tangent = (pony_path(scalp, t + .01) - p).normalized()
            right = Vector((1, 0, 0))
            back = tangent.cross(right).normalized()
            twist = a + .31 * math.sin(t * 6 + a)
            radius = (.018 + .015 * math.sin(t * math.pi)) * (1 - .84 * smooth((t - .58) / .47))
            radial = right * math.cos(twist) + back * .78 * math.sin(twist)
            width = (.0008 + .0049 * math.sin(math.pi * (.12 + .88 * f))) * bulk
            spread = .0052 * math.cos(a - .35) * smooth((t - .68) / .37)
            points.append(p + radial * (radius * (.78 + .20 * bulk) + .0016) + right * spread)
            sides.append(tangent.cross(radial).normalized())
            widths.append(width)
            weights.append(tail_weights(max(0., t)))
        surface.card(points, sides, widths, i % 4, weights, lod=.28 if i % 3 == 0 else 0.)
    return surface


def authoring_materials(targets, who):
    """Connect the baked images in the editable Blender file."""
    pigment = (.053, .025, .012) if who == "jules" else (.025, .013, .008)
    for obj in targets:
        kind = "base" if obj.name.startswith("Hair_") else "cards"
        material = obj.data.materials[0]
        material.use_nodes = True
        nodes = material.node_tree.nodes
        links = material.node_tree.links
        bsdf = nodes.get("Principled BSDF")
        images = {}
        for channel in ("albedo", "control", "detail"):
            image = bpy.data.images[f"rebuilt_{who}_{kind}_{channel}"]
            image.pack()
            sampler = nodes.new("ShaderNodeTexImage")
            sampler.image = image
            images[channel] = sampler
        mix = nodes.new("ShaderNodeMixRGB")
        mix.blend_type = 'MULTIPLY'
        mix.inputs[0].default_value = 1.
        mix.inputs[2].default_value = (*pigment, 1.)
        links.new(images["albedo"].outputs["Color"], mix.inputs[1])
        links.new(mix.outputs["Color"], bsdf.inputs["Base Color"])
        links.new(images["detail"].outputs["Alpha"], bsdf.inputs["Roughness"])
        if kind == "cards":
            links.new(images["albedo"].outputs["Alpha"], bsdf.inputs["Alpha"])
        normal = nodes.new("ShaderNodeNormalMap")
        normal.inputs["Strength"].default_value = .18
        links.new(images["detail"].outputs["Color"], normal.inputs["Color"])
        links.new(normal.outputs["Normal"], bsdf.inputs["Normal"])


def main():
    who, output = sys.argv[sys.argv.index("--") + 1:]
    output = Path(output).resolve()
    output.mkdir(parents=True, exist_ok=True)
    style = "crop" if who == "ade" else "ponytail"
    face = bpy.data.objects["Face_" + who]
    scalp = Scalp(face, who)
    rig = next(obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE")
    if who == "ade":
        base, cards = None, curls(scalp)
    else:
        add_tail_bones(rig, scalp)
        base, band_faces = pony_shell(scalp)
        cards = pony_cards(scalp)
    targets = []
    for part, surface, kind in (("Hair", base, "base"), ("Groom", cards, "cards")):
        if surface is None:
            continue
        name = f"{part}_{style}_{who}"
        obj = surface.apply(bpy.data.objects[name], "hero_hair_rebuilt_" + kind + "_" + who)
        targets.append(obj)
        surface.save_guides(name + "_guides")
    if who == "jules":
        band = bpy.data.materials.new("hero_hair_tie_reconstruction")
        band.diffuse_color = (.021, .015, .012, 1.)
        band.roughness = .79
        targets[0].data.materials.append(band)
        for polygon in list(targets[0].data.polygons)[-band_faces:]:
            polygon.material_index = 1
    if base is not None:
        atlas(output, "rebuilt_" + who + "_base", 24, False, 32)
    atlas(output, "rebuilt_" + who + "_cards", 12 if who == "ade" else 16, True, 73 if who == "ade" else 71)
    bpy.ops.object.select_all(action='DESELECT')
    rig.select_set(True)
    for obj in targets:
        obj.hide_set(False)
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(output / (who + "_hair.glb")), export_format='GLB',
                              use_selection=True, export_materials='EXPORT', export_skins=True,
                              export_animations=False, export_tangents=True)
    authoring_materials(targets, who)
    bpy.ops.wm.save_as_mainfile(filepath=str(output / (who + "_hair.blend")), compress=True)


if __name__ == "__main__":
    main()

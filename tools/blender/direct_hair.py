"""Build Ade's groom from his fitted face donor.

blender -b DONOR.blend -P tools/blender/direct_hair.py -- ade OUTPUT
"""
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

sys.path.insert(0, str(Path(__file__).parent))
from reconstruct_hair import HEAD, TAU, Scalp, Surface, atlas, direction, smooth


def make_chains(rig, chains):
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for chain in chains:
        parent = rig.data.edit_bones[HEAD]
        for name, start, end in chain:
            if name in rig.data.edit_bones:
                rig.data.edit_bones.remove(rig.data.edit_bones[name])
            bone = rig.data.edit_bones.new(name)
            bone.head, bone.tail, bone.parent = start, end, parent
            parent = bone
    bpy.ops.object.mode_set(mode="OBJECT")


def ade_groom(scalp):
    rng = random.Random(90142)
    base = scalp.backing()
    # Follow the existing forehead registration while filling the upper silhouette
    # with a diagonal, asymmetric coil field.
    for index, position in enumerate(base.vertices):
        ray = (position - scalp.centre).normalized()
        height = smooth((ray.z - .10) / .64)
        base.vertices[index] += ray * height * (.002 + .002 * ray.x + .001 * ray.y)
        # The fitted stubble follows the painted facial hairline. Blend this
        # new crown into it along an irregular, feathered boundary.
        line = .16 + .025 * math.sin(math.atan2(ray.x, ray.y) * 13)
        base.secondary[index] = (smooth((ray.z - line) / .32), 0.)
    cards = Surface()
    roots = [scalp.sample(direction(a, .51), .006) for a in (-1.9, 0.6, 2.4)]
    names = [f"b_direct_coil_{i}" for i in range(len(roots))]
    for i in range(604):
        angle = i * 2.39996323
        polar = math.acos(1 - 1.36 * (i + .5) / 604)
        boundary = min(1.63, scalp.edge(angle) * (.96 if math.cos(angle) > .25 else .89))
        if polar >= boundary:
            continue
        normal = direction(angle, polar)
        sweep = Vector((.66, -.23, 0))
        forward = (sweep - normal * normal.dot(sweep)).normalized()
        sideways = normal.cross(forward).normalized()
        fade = 1 - .78 * smooth((polar / boundary - .68) / .32)
        lift = (.0026 + .005 * max(0, normal.z) ** 2) * fade
        start = scalp.sample(normal, lift)
        size = rng.uniform(.0028, .0067) * fade
        height = rng.uniform(1.10, 1.99) * size
        phase = rng.uniform(-.45, .45)
        revolutions = rng.uniform(.71, 1.19)
        sign = rng.choice((-1, 1))
        bone = names[min(range(len(roots)), key=lambda j: (roots[j] - start).length_squared)]
        points, sides, widths, weights = [], [], [], []
        for j in range(11):
            t = j / 10
            a = phase + sign * t * revolutions * TAU
            radial = sideways * math.cos(a) + normal * math.sin(a)
            rise = height * (math.sin(math.pi * .78 * t) + .20 * t)
            points.append(start + forward * size * (2.5 * t) + normal * rise +
                          (radial - sideways * math.cos(phase) - normal * math.sin(phase))
                          * size * (.37 + .18 * math.sin(math.pi * t)))
            sides.append((radial * .79 + normal * .33).normalized())
            widths.append(size * (.62 - .44 * t ** 3))
            blend = .60 * smooth(t) * smooth((fade - .56) / .44)
            weights.append({HEAD: 1 - blend, bone: blend})
        cards.card(points, sides, widths, i % 4, weights, lod=.53 if fade < .52 else .05,
                   across=(-1., 1.))
    # Small forward-facing curls soften the edge of the higher crop without
    # covering the fitted fade or moving the painted line on the face.
    for i in range(49):
        angle = -1.60 + 3.20 * (i + rng.uniform(-.35, .35)) / 48
        polar = scalp.edge(angle) * rng.uniform(.87, .96)
        ray = direction(angle, polar)
        root = scalp.sample(ray, .0011)
        lateral = Vector((math.cos(angle), -math.sin(angle), 0))
        scale = rng.uniform(.0018, .0039)
        points, sides, widths = [], [], []
        for j in range(8):
            t = j / 7
            curl = math.sin(TAU * t + i * .45)
            points.append(root + lateral * scale * (.78 * t + .30 * curl)
                          + ray * scale * (.86 * math.sin(math.pi * t) + .08 * t))
            sides.append((lateral + ray * .32).normalized())
            widths.append(scale * (.36 - .24 * t))
        cards.card(points, sides, widths, i % 4, lod=.68, across=(-1., 1.))
    chains = [[(name, root, root + Vector((.008, -.003, .013)))]
              for name, root in zip(names, roots)]
    return base, cards, chains


def main():
    who, output = sys.argv[sys.argv.index("--") + 1:]
    if who != "ade":
        raise ValueError("This groom is for Ade.")
    output = Path(output).resolve()
    output.mkdir(parents=True, exist_ok=True)
    scalp = Scalp(bpy.data.objects["Face_" + who], who)
    rig = next(obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE")
    base, cards, chains = ade_groom(scalp)
    make_chains(rig, chains)
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    for kind, surface in (("base", base), ("cards", cards)):
        name = f"Hair_direct_{kind}_{who}"
        obj = bpy.data.objects.new(name, bpy.data.meshes.new(name))
        bpy.context.collection.objects.link(obj)
        surface.apply(obj, f"hero_hair_direct_{kind}_{who}")
        modifier = obj.modifiers.new("Armature", "ARMATURE")
        modifier.object = rig
        obj.parent = rig
        obj.select_set(True)
        surface.save_guides(name + "_guides")
        print(f"{name}: {len(surface.faces) * 2} triangles, {len(surface.guides)} guides")
    atlas(output, f"direct_{who}_base", 29, False, 611)
    atlas(output, f"direct_{who}_cards", 17, True, 805)
    bpy.ops.export_scene.gltf(filepath=str(output / (who + ".glb")), export_format="GLB",
                              use_selection=True, export_materials="EXPORT", export_skins=True,
                              export_animations=False, export_tangents=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(output / (who + ".blend")), compress=True)


if __name__ == "__main__":
    main()

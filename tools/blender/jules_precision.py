"""Small corrective edits on Jules's fitted face and existing wardrobe."""
import math
import random

import bmesh
import numpy as np
from mathutils import Vector
from mathutils.kdtree import KDTree

from build_b_surface import falloff, packed_image, pixels
from garment_kit import _dilate, raster_uv
from portrait_project import _blur
from hero_realism import eye_centres, material_vertices, surface, visible_lid
from wardrobe_quality import adjust_basis, smooth


def _bell(value, width):
    return math.exp(-(value / width) ** 2)


def _face_and_lids(face, eyes):
    mesh = face.data
    basis = mesh.shape_keys.key_blocks[0]
    blink = mesh.shape_keys.key_blocks['Blink']
    p_eye = (eyes[0] + eyes[1]) * .5
    skin_slot = mesh.materials.find('hero_skin_face_jules')
    eye_slot = mesh.materials.find('hero_eye')
    skin, globe = surface(face, skin_slot), surface(face, eye_slot)

    # Measure each eyelid's own outline before changing its resting aperture.
    lids = []
    for eye in eyes:
        curve = []
        for step in range(25):
            x = eye.x + .001 * (step - 12)
            high = visible_lid(skin, globe, x, eye, True)
            low = visible_lid(skin, globe, x, eye, False)
            if high is not None and low is not None:
                curve.append((x, high.z, low.z))
        lids.append(np.array(curve))

    for i in material_vertices(face, ('hero_skin_face_jules',)):
        x, y, z = basis.data[i].co
        eye, curve = (eyes[0], lids[0]) if x < 0 else (eyes[1], lids[1])
        frontal = smooth(p_eye.y - .043, p_eye.y + .008, y)
        side = abs(x)
        dz = z - p_eye.z
        cheek = _bell(side - .028, .015) * _bell(dz + .033, .018)
        ala = _bell(side - .013, .006) * _bell(dz + .042, .0065)
        mouth_corner = _bell(side - .021, .006) * _bell(dz + .064, .010)
        chin = _bell(x, .031) * _bell(dz + .096, .015)
        scm = _bell(side - .031, .014) * _bell(dz + .132, .023) * smooth(p_eye.y - .064, p_eye.y - .031, y)
        tissue = frontal * (.0008 * cheek - .00045 * ala + .0007 * mouth_corner - .00065 * chin)
        jaw_d = Vector((0, tissue - .00065 * scm, 0))
        lid_d = Vector()
        if len(curve) > 2 and curve[0, 0] < x < curve[-1, 0]:
            high = float(np.interp(x, curve[:, 0], curve[:, 1]))
            low = float(np.interp(x, curve[:, 0], curve[:, 2]))
            if abs(z - eye.z) < .017:
                envelope = _bell((x-eye.x), .0105) * smooth(eye.y + .004, eye.y + .009, y)
                upper = -.00075 * _bell(z - high, .0045)
                lower = .00032 * _bell(z - low, .0030)
                lid_d.z = envelope * (upper + lower)
                # Recess the lid fold a fraction above the upper margin.
                lid_d.y = -.00050 * envelope * _bell(z - high - .0045, .0017)
        for key in mesh.shape_keys.key_blocks:
            key.data[i].co += jaw_d
            if key != blink:
                key.data[i].co += lid_d
        mesh.vertices[i].co = basis.data[i].co

    # Seat the closed globe behind the intersection of the lid surfaces.
    # This leaves the open eye and the other expression keys intact.
    for i in material_vertices(face, ('hero_eye', 'hero_tear_duct')):
        blink.data[i].co.y -= .0025
    mesh.update()


def _lashes(face, eyes):
    mesh = face.data
    skin_slot = mesh.materials.find('hero_skin_face_jules')
    eye_slot = mesh.materials.find('hero_eye')
    lash_slot = mesh.materials.find('hero_brow')
    wet_slot = mesh.materials.find('hero_tear_duct')
    wet_material = mesh.materials[wet_slot]
    wet_material.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (.31, .155, .123, 1)

    skin, globe = surface(face, skin_slot), surface(face, eye_slot)
    blink = mesh.shape_keys.key_blocks['Blink']
    closed = surface(face, skin_slot, [v.co for v in blink.data])
    edit = bmesh.new()
    edit.from_mesh(mesh)
    former = [p for p in edit.faces if p.material_index == lash_slot]
    bmesh.ops.delete(edit, geom=former, context='FACES')
    keys = list(edit.verts.layers.shape.values())
    shut = edit.verts.layers.shape.get('Blink')
    weights = edit.verts.layers.deform.verify()
    head = face.vertex_groups['b_head'].index
    rng = random.Random(18091)
    for eye in eyes:
        side = 1 if eye.x > 0 else -1
        for index in range(22):
            t = (index + rng.uniform(.14, .88)) / 22
            x = eye.x + side * (.022 * t - .0104)
            lid = visible_lid(skin, globe, x, eye, True)
            if lid is None:
                continue
            shut_hit = closed.ray_cast(Vector((x, eye.y + .065, eye.z - .0015)),
                                       Vector((0, -1, 0)), .12)[0]
            movement = shut_hit - lid if shut_hit is not None else Vector((0, 0, -.006))
            length = (.0011 + .0015 * math.sin(math.pi * t) ** .68) * (.76 + .30 * t)
            length *= rng.uniform(.80, 1.18)
            width = rng.uniform(.000075, .00013)
            rings = []
            for row in range(4):
                v = row / 3
                p = lid + Vector((side * length * (.15 + .65*t) * v, -.00010 + length * v * (1 - .20*v),
                                  -.00026 + length * (.13*v + .43*v*v)))
                span = Vector((width * (1 - .88*v), 0, 0))
                ends = (edit.verts.new(p - span), edit.verts.new(p + span))
                for vert in ends:
                    vert[weights][head] = 1.0
                    for key in keys:
                        vert[key] = vert.co
                    vert[shut] = vert.co + movement - Vector((0, .00040 + length*.52*v, length*.6*v))
                rings.append(ends)
            for a, b in zip(rings, rings[1:]):
                poly = edit.faces.new((a[0], b[0], b[1], a[1]))
                poly.material_index = lash_slot
                poly.smooth = True
    edit.to_mesh(mesh)
    edit.free()
    mesh.update()


def _skin_texture(face, eyes, output):
    material_slot = face.data.materials.find('hero_skin_face_jules')
    material = face.data.materials[material_slot]
    shader = material.node_tree.nodes['Principled BSDF']
    colour = shader.inputs['Base Color'].links[0].from_node
    size = colour.image.size[0]
    xyz, normals, used = raster_uv(face, size, material_index=material_slot)
    rgb = pixels(colour.image)[..., :3].copy()
    eye = (eyes[0] + eyes[1]) * .5
    x, y, z = xyz[used].T
    dz = z - eye.z
    ax = abs(x)
    front = falloff(eye.y-.052, eye.y-.011, y) * falloff(.04, .62, normals[used, 1])
    v = rgb[used]
    orbital = np.exp(-((ax - .027) / .022) ** 2 - ((dz + .005) / .014) ** 2)
    midface = np.exp(-(x / .026) ** 2 - ((dz + .030) / .027) ** 2)
    neutralize = front * (.36 * orbital + .46 * midface)
    luminance = v @ np.array((.2126, .7152, .0722))
    v += (luminance[:, None] - v) * neutralize[:, None] * .34
    brow = np.exp(-((ax - .029) / .021) ** 4 - ((dz - .013 - .08 * (ax-.027)) / .009) ** 2)
    brow_soft = front * brow * (1 - falloff(.07, .35, luminance))
    v += brow_soft[:, None] * np.array((.033, .027, .021))
    corners = np.exp(-((ax-.0215)/.006)**2 - ((dz+.064)/.008)**2)
    nostril = np.exp(-((ax-.0115)/.0048)**2 - ((dz+.043)/.0048)**2)
    v += (front * (corners * .025 + nostril * .022))[:, None] * np.array((1.0, .82, .73))
    lip = front * np.exp(-(x/.021)**4 - ((dz+.065)/.0075)**4)
    grooves = .0065 * np.sin(x * 1990 + .52 * np.sin(dz * 920))
    v += (lip * grooves)[:, None] * np.array((1.0, .75, .61))
    rgb[used] = v
    colour.image = packed_image(output / 'face_jules_albedo.png', _dilate(rgb, used, 12))


def _body_complexion(torso, output):
    slot = torso.data.materials.find('hero_skin_body')
    bsdf = torso.data.materials[slot].node_tree.nodes['Principled BSDF']
    colour = bsdf.inputs['Base Color'].links[0].from_node
    size = colour.image.size[0]
    xyz, _, used = raster_uv(torso, size, material_index=slot)
    rgb = pixels(colour.image)[..., :3].copy()
    chest = used & (xyz[..., 2] > 1.28) & (xyz[..., 1] > .02) & (np.abs(xyz[..., 0]) < .16)
    weight = falloff(1.28, 1.43, xyz[chest, 2]) * (1 - falloff(.10, .16, abs(xyz[chest, 0])))
    # Ease the abrupt change in baked skin grain around the lower neck.
    low = np.stack([_blur(rgb[..., ch], 4.0) for ch in range(3)], axis=-1)
    rgb[chest] += (low[chest] - rgb[chest]) * (.72 * weight[:, None])
    colour.image = packed_image(output / 'skin_albedo.png', rgb)


def _blend_neck_normals(face, torso):
    """Match the lower neck normals to adjoining torso skin at their overlap."""
    mesh = face.data
    torso_skin = surface(torso, 0)
    slot = mesh.materials.find('hero_skin_face_jules')
    normals = [n.vector.copy() for n in mesh.corner_normals]
    for poly in mesh.polygons:
        if poly.material_index != slot:
            continue
        for index in poly.loop_indices:
            p = mesh.vertices[mesh.loops[index].vertex_index].co
            if p.z > 1.454:
                continue
            _, normal, _, distance = torso_skin.find_nearest(p, .018)
            own = normals[index]
            if normal is None or own.dot(normal) < .64:
                continue
            reach = (1 - smooth(1.405, 1.454, p.z)) * (1 - smooth(.002, .018, distance))
            normals[index] = own.lerp(normal, reach * .64).normalized()
    mesh.normals_split_custom_set(normals)


def _neckline(top, torso, face, output):
    mesh = top.data
    edit = bmesh.new()
    edit.from_mesh(mesh)
    rim = {vert.co.copy().freeze() for edge in edit.edges if edge.is_boundary for vert in edge.verts
           if abs(vert.co.x) < .184 and ((vert.co.z > 1.27 and vert.co.y > .046)
                                        or (vert.co.z > 1.40 and vert.co.y < .030))}
    edit.free()
    if not rim:
        return
    points = np.array(list(rim), dtype=np.float32)
    rim_tree = KDTree(len(rim))
    for i, p in enumerate(rim):
        rim_tree.insert(p, i)
    rim_tree.balance()
    skin = surface(torso, 0)
    neck = surface(face, face.data.materials.find('hero_skin_face_jules'))

    def lip(p):
        if p.z < 1.27 or abs(p.x) > .184:
            return Vector()
        rim_point, _, distance = rim_tree.find(p)
        if distance > .012:
            return Vector()
        weight = 1 - smooth(0, .012, distance)
        delta = Vector()
        if p.y < .030:
            ax = abs(rim_point.x)
            target_z = 1.436 - .008 * smooth(.012, .073, ax) + .002 * smooth(.085, .13, ax)
            delta.z = (target_z - rim_point.z) * .68 * weight * (1 - smooth(.0, .03, p.y))
        projected, normal, _, skin_distance = skin.find_nearest(p + delta)
        if p.y < .030:
            neck_point, neck_normal, _, neck_distance = neck.find_nearest(p + delta, .021)
            if neck_point is not None and (projected is None or neck_distance < skin_distance):
                projected, normal = neck_point, neck_normal
        if projected is None:
            return delta
        clearance = (p + delta - projected).dot(normal)
        binding = .00075 * _bell(distance - .0028, .0021)
        opening = max(0, min(.0042, .0022 - clearance)) * weight
        return delta + normal * (opening + binding)

    adjust_basis(top, lip)
    material = mesh.materials[0]
    bsdf = material.node_tree.nodes['Principled BSDF']
    colour = bsdf.inputs['Base Color'].links[0].from_node
    size = colour.image.size[0]
    xyz, _, used = raster_uv(top, size, material_index=0)
    rgb = pixels(colour.image)[..., :3].copy()
    front = (xyz[..., 2] > 1.27) & (xyz[..., 1] > .046)
    back = (xyz[..., 2] > 1.39) & (xyz[..., 1] < .035)
    seam = used & (front | back) & (np.abs(xyz[..., 0]) < .19)
    z = xyz[seam]
    dist = np.empty(len(z), np.float32)
    for start in range(0, len(z), 4096):
        chunk = z[start:start+4096, None, :] - points[None, :, :]
        dist[start:start+4096] = np.einsum('ijk,ijk->ij', chunk, chunk).min(axis=1) ** .5
    fold = np.exp(-((dist-.0025)/.0028)**2)
    stitch = np.sin(z[:, 0]*2300 + z[:, 2]*1930) * np.exp(-((dist-.0065)/.0019)**2)
    rgb[seam] *= (1 - .105 * fold + .029 * stitch)[:, None]
    name = 'jules_top_fashion_ribcrop_albedo.png'
    colour.image = packed_image(output / name, _dilate(rgb, used, 10))


def finish_jules_precision(meshes, output):
    by_name = {obj.name: obj for obj in meshes}
    face = by_name['Face_jules']
    eyes = eye_centres(face)
    _face_and_lids(face, eyes)
    _lashes(face, eyes)
    _skin_texture(face, eyes, output)
    _body_complexion(by_name['Fashion_Crop_Skin'], output)
    _blend_neck_normals(face, by_name['Fashion_Crop_Skin'])
    _neckline(by_name['Top_Fashion_Ribcrop'], by_name['Fashion_Crop_Skin'], face, output)

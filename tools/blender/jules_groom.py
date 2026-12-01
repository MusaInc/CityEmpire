"""Finish Jules's playable grooms against the final portrait mesh."""

import math
import random

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.kdtree import KDTree

from hero_groom import eye_centre, mesh_tree, ribbon
from hero_polish import hairline_cards
from wardrobe_quality import smooth


def _edit(obj):
    edit = bmesh.new()
    edit.from_mesh(obj.data)
    return edit


def _save(edit, obj):
    edit.to_mesh(obj.data)
    edit.free()
    obj.data.update()


def _clone(obj, name):
    new = obj.copy()
    new.data = obj.data.copy()
    new.name = name
    bpy.context.collection.objects.link(new)
    return new


def _remove_lengths(edit, obj):
    slots = {i for i, material in enumerate(obj.data.materials) if i > 0
             and material.name.startswith(('hero_hair_lengths', 'hero_hair_tie'))}
    vertices = {v for face in edit.faces if face.material_index in slots for v in face.verts}
    if vertices:
        bmesh.ops.delete(edit, geom=list(vertices), context='VERTS')


def _remove_old_knot_cards(shell, groom, centre, eye):
    scalp = mesh_tree(shell.data)
    edit = _edit(groom)
    pending = set(edit.verts)
    remove = []
    while pending:
        island = [pending.pop()]
        for vertex in island:
            for edge in vertex.link_edges:
                neighbour = edge.other_vert(vertex)
                if neighbour in pending:
                    pending.remove(neighbour)
                    island.append(neighbour)
        p = sum((v.co for v in island), Vector()) / len(island)
        if p.z > eye.z + .027 and p.y < eye.y - .042 and (p - centre).length < .112:
            lift = max(scalp.find_nearest(v.co)[3] for v in island)
            if lift > .008:
                remove.extend(island)
    if remove:
        bmesh.ops.delete(edit, geom=remove, context='VERTS')
    _save(edit, groom)


def _append(edit, obj, data, material_slot, mask, sway, shoulder=None):
    points, faces, coords = data
    head = obj.vertex_groups['b_head'].index
    weights = edit.verts.layers.deform.verify()
    uv = edit.loops.layers.uv.get('SurfaceUV') or edit.loops.layers.uv.active
    motion = edit.loops.layers.uv.get('ClothFreedom')
    verts = [edit.verts.new(p) for p in points]
    ids = {v: i for i, v in enumerate(verts)}
    chest = None
    if shoulder is not None:
        chest = obj.vertex_groups.get('b_chest') or obj.vertex_groups.new(name='b_chest')
    for index, v in enumerate(verts):
        blend = shoulder(coords[index][1]) if chest is not None else 0.0
        v[weights][head] = 1.0 - blend
        if blend > 0:
            v[weights][chest.index] = blend
    made = []
    for ring in faces:
        face = edit.faces.new([verts[i] for i in ring])
        face.material_index = material_slot
        face.smooth = True
        made.append(face)
        for loop in face.loops:
            i = ids[loop.vert]
            u, v = coords[i]
            loop[uv].uv = (u, v)
            loop[motion].uv = (sway(v), mask(u, v) if callable(mask) else mask)
    return made


def _gather(source, groom, centre, radii, seed):
    rng = random.Random(seed)
    length_slot = next(i for i, mat in enumerate(source.data.materials)
                       if mat.name.startswith('hero_hair_lengths'))

    def surface(u, v):
        pitch = -math.pi / 2 + math.pi * v
        angle = math.tau * u + 2.45 * v
        lifted = math.cos(pitch)
        radial = Vector((math.cos(angle) * lifted, math.sin(angle) * lifted, math.sin(pitch)))
        ripple = (.042 * math.cos(angle * 3 + v * 8.0)
                  + .033 * math.cos(angle * 6 - v * 6.0)
                  + .013 * math.sin(angle * 19 + v * 4.5)) * lifted
        p = Vector((radii.x * radial.x, radii.y * radial.y - .24 * radii.z * radial.z, radii.z * radial.z))
        return centre + p * (1 + ripple), radial

    shell = _edit(source)
    _remove_lengths(shell, source)
    across, rows = 40, 18
    points, faces, coords = [], [], []
    for y in range(rows + 1):
        v = .001 + .998 * y / rows
        for x in range(across + 1):
            u = x / across
            points.append(surface(u, v)[0])
            coords.append((u, v))
    for y in range(rows):
        for x in range(across):
            i = y * (across + 1) + x
            faces.append((i, i + 1, i + across + 2, i + across + 1))
    added = _append(shell, source, (points, faces, coords), length_slot, 1.0, lambda v: 0.0)
    bmesh.ops.recalc_face_normals(shell, faces=added)
    _save(shell, source)

    details = ([], [], [])
    for i in range(84):
        u = rng.random()
        start = rng.uniform(.14, .74)
        length = rng.uniform(.08, .27)
        flyaway = .0040 if i % 8 == 0 else .00075
        points, normals = [], []
        for row in range(8):
            t = row / 7
            p, normal = surface(u + .024 * math.sin(math.pi * t), min(.96, start + t * length))
            lift = .00035 + flyaway * math.sin(math.pi * t) + flyaway * .36 * t
            points.append(p + normal * lift)
            normals.append(normal)
        ribbon(details, points, normals, rng.uniform(.0015, .0030), i % 8)
    cards = _edit(groom)
    _append(cards, groom, details, 0, 0.9, lambda v: 0.016 * v)
    _save(cards, groom)


def _loose_strand_atlas(output):
    """Eight strips: continuous crown coverage, layered locks and fine ends."""
    size = 512
    span = size // 8
    u = (np.arange(span)[None, :] + .5) / span
    v = (np.arange(size)[:, None] + .5) / size
    atlas = np.zeros((size, size, 4), dtype=np.float32)
    rng = np.random.default_rng(7633)
    for strip in range(8):
        tile = atlas[:, strip * span:(strip + 1) * span]
        colour, alpha = tile[:, :, 0], tile[:, :, 3]
        colour[:] = .62 + .062 * math.sin(strip * 2.4)
        colour[:] += .028 * np.sin(u * 23 + v * 3.2 + strip) * np.sin(v * 7.3 + strip)
        if strip == 0:
            alpha[:] = 1
        else:
            centre = .5 + .040 * np.sin(v * 7.7 + strip)
            spread = (.322 - .12 * v) * (1 if strip < 6 else .69)
            edge = np.exp(-((u - centre) / spread) ** 4)
            # Several uneven tips keep the lock readable as a continuous
            # shape as the atlas mips down. Fine fibres supply the colour.
            tip = .91 + .022 * np.sin(u * 23 + strip) + .009 * np.cos(u * 47)
            ends = np.clip((tip - v) / .108, 0, 1)
            root = np.clip(v / .12, 0, 1)
            alpha[:] = edge * ends * root * (.96 if strip < 4 else .83)
        fibres = 49 if strip < 5 else 27
        for i in range(fibres):
            root = (i + rng.uniform(.14, .86)) / fibres
            tip = .5 + (root - .5) * rng.uniform(.48, .82)
            path = root + (tip - root) * v * (strip > 0)
            path += rng.uniform(.006, .035) * np.sin(v * rng.uniform(4, 9) + i) * np.sin(math.pi * v)
            width = rng.uniform(.006, .014) * (1 - .38 * v)
            fibre = np.exp(-((u - path) / width) ** 2)
            if strip:
                fibre *= np.clip((rng.uniform(.72, 1.03) - v) / .13, 0, 1)
                alpha[:] *= 1 - .043 * fibre
            colour[:] += (rng.uniform(.46, .81) - colour) * fibre * .72
        if strip:
            alpha[:] *= np.clip(np.minimum(u, 1 - u) / .075, 0, 1)
        tile[:, :, 1] = colour * .90
        tile[:, :, 2] = colour * .82

    image = bpy.data.images.new('hair_jules_loose', size, size, alpha=True)
    image.alpha_mode = 'STRAIGHT'
    image.pixels.foreach_set(atlas.ravel())
    image.filepath_raw = str(output / 'hair_jules_loose.png')
    image.file_format = 'PNG'
    image.save()
    image.pack()
    return image


def _shoulder_length(shell, groom, face, eye, output):
    """Grow the loose cut from a side part on the fitted scalp."""
    rng = random.Random(788)
    skin = mesh_tree(face.data, face.data.materials.find('hero_skin_face_jules'))
    centre = Vector((0, eye.y - .066, eye.z - .005))
    front, rear = 1.07, -1.50
    material = groom.data.materials[0].copy()
    material.name = 'hero_hair_cards_jules'
    atlas = _loose_strand_atlas(output)
    for node in material.node_tree.nodes:
        if node.type == 'TEX_IMAGE':
            node.image = atlas

    def scalp(side, along, cross, loft):
        part = (-.019 + .006 * math.sin(along * 2.3)) * (1 - .70 * smooth(-.48, -1.38, along))
        crown = smooth(-.23, -.76, along)
        separation = (.00038 + .00011 * math.sin(along * 17)) * (1 - crown) - .0013 * crown
        offset = part * (1 - smooth(.02, .78, cross)) + side * separation
        edge_drift = .013 * math.sin(cross * 5 + side * 1.4) + .003 * math.sin(cross * 31 + side * 2)
        along += smooth(.79, front, along) * edge_drift
        span = side * .081 * math.sin(cross) * math.cos(along)
        ray = Vector((span + offset, .074 * math.sin(along), .099 * math.cos(cross) * math.cos(along))).normalized()
        hit, _, _, _ = skin.ray_cast(centre + ray * .18, -ray, .16)
        p = hit if hit is not None else centre + ray * .078
        hairline = 1 - .79 * smooth(.84, front, along) * (1 - smooth(.48, 1.03, cross))
        part_feather = smooth(.0, .30, cross)
        lift = .00075 + (loft * (.16 + .84 * part_feather) + .0021 * math.sin(cross * 2.6)) * hairline
        lift += .0011 * crown * (1 - part_feather) * (side == 1)
        return p + ray * lift

    def clear(obj):
        edit = _edit(obj)
        bmesh.ops.delete(edit, geom=edit.verts[:], context='VERTS')
        obj.data.materials.clear()
        obj.data.materials.append(material)
        return edit

    def blend_normals(obj):
        mesh = obj.data
        normals = []
        for loop, corner in zip(mesh.loops, mesh.corner_normals):
            p = mesh.vertices[loop.vertex_index].co - centre
            crown = smooth(-.010, .077, p.z)
            # Adjacent strands follow the same scalp shading at the roots.
            # The hanging waves retain the normals of their own curvature.
            outside = Vector((p.x, p.y, max(-.008, p.z) * .66)).normalized()
            normals.append(corner.vector.lerp(outside, .12 + .73 * crown).normalized())
        mesh.normals_split_custom_set(normals)

    # Short continuous layers at the roots cover the scalp under the locks.
    # Both sides follow the same part as the visible strands.
    edit = clear(shell)
    for side in (-1, 1):
        for band in range(12):
            start = rear + (front - rear) * band / 12
            end = rear + (front - rear) * (band + 1) / 12
            batch = ([], [], [])
            points, faces, coords = batch
            columns = 6 if band == 11 else 4
            for row in range(10):
                v = row / 9
                for col in range(columns):
                    u = col / (columns - 1)
                    theta = start + (end - start) * u
                    limit = 1.44 - .41 * smooth(.62, front, theta)
                    points.append(scalp(side, theta, v * limit, .008))
                    coords.append(((.07 + .86 * u) / 8, v))
            for row in range(9):
                for col in range(columns - 1):
                    i = row * columns + col
                    ring = (i, i + 1, i + columns + 1, i + columns)
                    faces.append(ring[::-1] if side == 1 else ring)
            def root_density(u, v):
                part = .65 + .35 * smooth(0, .13, v)
                if band == 11:
                    along = (u * 8 - .07) / .86
                    jag = .035 * math.sin(v * 37 + side)
                    part *= 1 - .86 * smooth(.59 + jag, 1.0, along)
                return part
            _append(edit, shell, batch, 0, root_density, lambda v: 0.0)
    # A thin scalp-following foundation fills the occipital gaps between
    # the hanging cards without reaching the collar or defining the outline.
    points, faces, coords = [], [], []
    columns, rows = 21, 17
    for row in range(rows):
        v = row / (rows - 1)
        tilt = .75 - 1.48 * v
        for column in range(columns):
            u = column / (columns - 1)
            angle = (u - .5) * 1.98
            direction = Vector((.082 * math.sin(angle) * math.cos(tilt),
                                -.087 * math.cos(angle) * math.cos(tilt),
                                .096 * math.sin(tilt))).normalized()
            hit, _, _, _ = skin.ray_cast(centre + direction * .18, -direction, .16)
            base = hit if hit is not None else centre + direction * .080
            points.append(base + direction * .0024)
            coords.append(((.07 + u * .86) / 8, v))
    for row in range(rows - 1):
        for column in range(columns - 1):
            i = row * columns + column
            faces.append((i, i + 1, i + 1 + columns, i + columns))

    def backing_density(u, v):
        across = (u * 8 - .07) / .86
        return (1 - smooth(.34, .50, abs(across - .5))) * (1 - smooth(.83, 1, v))

    _append(edit, shell, (points, faces, coords), 0, backing_density, lambda v: 0.0)
    bmesh.ops.remove_doubles(edit, verts=edit.verts[:], dist=.00001)
    _save(edit, shell)
    blend_normals(shell)

    def lock(batch, side, theta, layer, width, end_z, sweep, strip):
        points, faces, coords = batch
        base = len(points)
        root_cross = rng.uniform(.09, .24) if layer == 1 else rng.uniform(.29, .57)
        lift = (.006, .013, .018)[layer]
        theta_end = theta - (.10 if side == 1 else .043) + rng.uniform(-.035, .035)
        fringe = smooth(.51, .99, theta)
        join_cross = 1.37 - fringe * .36
        rim = math.pi - (theta - rear) / (front - rear) * 2.11
        back_flow = smooth(-.85, -1.38, theta)

        def crown_path(s, lateral=0.0):
            cross = root_cross + (join_cross - root_cross) * s
            t = theta + (theta_end - theta) * smooth(0, 1, s)
            ordinary = scalp(side, t + lateral, cross, lift)
            if back_flow < .001:
                return ordinary
            # At the back of the part, guide roots down the occiput. A
            # sideways path here folds the two crown layers over one another.
            angle = rim - lateral * .8
            tilt = .92 - 1.14 * s
            ray = Vector((side * .081 * math.sin(angle) * math.cos(tilt),
                          .089 * math.cos(angle) * math.cos(tilt),
                          .099 * math.sin(tilt))).normalized()
            point, _, _, _ = skin.ray_cast(centre + ray * .18, -ray, .16)
            base = point if point is not None else centre + ray * .078
            return ordinary.lerp(base + ray * (lift + .006), back_flow)

        join = crown_path(1.0)
        before = crown_path(.86)
        tangent = (join - before).normalized()
        bend = sweep + side * rng.uniform(-.12, .13)
        end_x = side * (.111 + .006 * layer) * math.sin(rim + bend)
        end_y = centre.y + (.100 + .006 * layer) * math.cos(rim + bend)
        end_y -= .010 * (1 - fringe)
        tip = Vector((end_x, end_y, eye.z - end_z))
        handle = join + tangent * min(.057, (join - tip).length * .44)
        tip_handle = tip + Vector((.018 * side * math.sin(rim), .017 * math.cos(rim), .051))
        for row in range(14):
            v = row / 13
            if row <= 5:
                s = row / 5
                p = crown_path(s)
                across = (crown_path(s, .022) - crown_path(s, -.022)).normalized()
                normal = (p - centre).normalized()
            else:
                s = (row - 5) / 8
                inv = 1 - s
                p = join * inv**3 + handle * (3 * s * inv**2) + tip_handle * (3 * s**2 * inv) + tip * s**3
                normal = Vector((side * math.sin(rim + bend * s), math.cos(rim + bend * s), .10 * inv)).normalized()
                across = Vector((-normal.y * side, normal.x * side, 0)).normalized()
                crown_across = (crown_path(1.0, .022) - crown_path(1.0, -.022)).normalized()
                across = crown_across.lerp(across, smooth(0, .32, s)).normalized()
                wave = (.0065 + .0025 * math.sin(theta * 5 + layer)) * math.sin(s * 6.7 + theta * 2.1 + .38 * side)
                p += normal * ((.008 + wave) * math.sin(math.pi * s))
                p += across * (.004 * math.sin(theta * 7 + s * 4) * smooth(.20, .92, s))
                # Lift the tips as they reach the shoulder line. The rear
                # layers clear the collar while the outer ones can curl in.
                shoulder = smooth(.44, .96, s) * smooth(eye.z - .09, eye.z - .16, p.z)
                p += normal * shoulder * (.013 - .002 * layer)
                # Round the perimeter over the shoulder before the ends
                # turn slightly inward below the visible bend.
                p -= normal * (.0044 * smooth(.73, 1.0, s))
            span = width * (.63 + .37 * smooth(.03, .34, v)) * (1 - .31 * smooth(.66, 1, v))
            for col in range(3):
                u = col / 2
                points.append(p + across * ((u - .5) * span) + normal * (span * .065 * (1 - abs(2 * u - 1))))
                coords.append(((strip + .04 + .92 * u) / 8, v))
        for row in range(13):
            for col in range(2):
                i = base + row * 3 + col
                ring = (i, i + 1, i + 4, i + 3)
                faces.append(ring[::-1] if side == 1 else ring)

    edit = clear(groom)
    for layer, count, width, strips, sway in (
        (0, 14, .066, (1, 3), .040), (1, 15, .048, (1, 5), .069), (2, 8, .026, (4, 5), .083),
    ):
        batch = ([], [], [])
        for side in (-1, 1):
            for i in range(count):
                theta = rear + (front - rear) * (i + rng.uniform(.16, .83)) / count
                end_z = rng.uniform(.141, .149) + .010 * layer + .010 * smooth(.45, front, theta)
                end_z += .010 * smooth(-.25, rear, theta) + .004 * math.sin(theta * 4.3 + .8 * side)
                lock(batch, side, theta, layer, width * rng.uniform(.85, 1.15), end_z,
                     rng.uniform(-.12, .12), rng.randint(*strips))
        _append(edit, groom, batch, 0, 1.0, lambda v: sway * smooth(.42, 1, v),
                shoulder=lambda v: .39 * smooth(.66, 1, v))

    wisps = ([], [], [])
    for side in (-1, 1):
        for index in range(24):
            cross = (index + rng.uniform(.08, .95)) * .96 / 24
            reach = rng.uniform(.0015, .012) * (1 - .39 * cross)
            points, normals = [], []
            for row in range(6):
                v = row / 5
                t = front - .055 + (.044 + reach) * v
                p = scalp(side, t, cross + .024 * v + .036 * v * v, .0011)
                points.append(p)
                normals.append((p - centre).normalized())
            ribbon(wisps, points, normals, rng.uniform(.00034, .00078), rng.choice((5, 6, 7)))
    for side in (-1, 1):
        for index in range(13):
            along = -.22 + 1.24 * (index + rng.uniform(.12, .94)) / 13
            path, normals = [], []
            for row in range(5):
                v = row / 4
                p = scalp(side, along - .019 * v, -.015 + .108 * v, .0028)
                path.append(p)
                normals.append((p - centre).normalized())
            ribbon(wisps, path, normals, rng.uniform(.00032, .00073), rng.choice((5, 6, 7)))
    _append(edit, groom, wisps, 0, .84, lambda v: 0.0)
    _save(edit, groom)
    blend_normals(groom)


def _edge_blend(shell, face, eye):
    skin_slot = face.data.materials.find('hero_skin_face_jules')
    skin = mesh_tree(face.data, skin_slot)
    mesh = shell.data
    density = mesh.uv_layers['ClothFreedom']
    contour = {}
    for polygon in mesh.polygons:
        if polygon.material_index != 0:
            continue
        for loop, i in zip(polygon.loop_indices, polygon.vertices):
            contour[i] = max(contour.get(i, 0.0), density.data[loop].uv.y)
    for i, value in contour.items():
        p = mesh.vertices[i].co
        near_ear = smooth(.043, .070, abs(p.x)) * (1 - smooth(eye.z+.018, eye.z+.070, p.z))
        if value < .91 and p.y > eye.y - .125:
            hit, normal, _, distance = skin.find_nearest(p)
            if hit is not None and distance < .017:
                depth = .00045 + .0012 * value
                p = (hit + normal * depth).lerp(p, smooth(.18, .92, value) * (1 - .34 * near_ear))
                mesh.vertices[i].co = p
    edge = [mesh.vertices[i].co for i, value in contour.items()
            if value < .20 and mesh.vertices[i].co.y > eye.y - .124]
    roots = KDTree(len(edge))
    for i, p in enumerate(edge):
        roots.insert(p, i)
    roots.balance()
    for polygon in mesh.polygons:
        if polygon.material_index != 0:
            continue
        for loop, i in zip(polygon.loop_indices, polygon.vertices):
            p = mesh.vertices[i].co
            temple = smooth(.045, .075, abs(p.x)) * (1 - smooth(eye.z+.016, eye.z+.064, p.z))
            density.data[loop].uv.y **= 1.15 + .35 * temple
            if edge:
                _, _, distance = roots.find(p)
                breakup = .0014 * math.sin(p.x * 719 + p.z * 411) + .0007 * math.sin(p.z * 1351)
                fade = smooth(0, .009 + .006 * temple, distance + breakup)
                density.data[loop].uv.y = min(density.data[loop].uv.y, .025 + .975 * fade)
    mesh.update()


def finish_jules_grooms(meshes, output):
    names = {obj.name: obj for obj in meshes}
    face = names['Face_jules']
    if 'Hair_loosebun_jules' in names:
        return
    eye = eye_centre(face)
    cap, cards = names['Hair_bun_jules'], names['Groom_bun_jules']
    _edge_blend(cap, face, eye)
    old = [v.co for poly in cap.data.polygons if cap.data.materials[poly.material_index].name.startswith('hero_hair_lengths')
           for v in (cap.data.vertices[i] for i in poly.vertices)]
    centre = sum(old, Vector()) / len(old)
    _remove_old_knot_cards(cap, cards, centre, eye)
    loose, loose_cards = (_clone(obj, obj.name.replace('_bun_', '_loosebun_')) for obj in (cap, cards))
    shoulder, shoulder_cards = (_clone(obj, obj.name.replace('_bun_', '_shoulder_')) for obj in (cap, cards))
    _gather(cap, cards, centre + Vector((0, -.006, .002)), Vector((.045, .039, .035)), 932)
    _gather(loose, loose_cards, centre + Vector((.012, -.022, -.047)), Vector((.047, .035, .034)), 960)
    _shoulder_length(shoulder, shoulder_cards, face, eye, output)
    pony, pony_cards = names['Hair_ponytail_jules'], names['Groom_ponytail_jules']
    _edge_blend(pony, face, eye)
    hairline_cards(face, pony, pony_cards, (eye, eye), rows=2, spacing=.0042, seed=186)
    meshes.extend((loose, loose_cards, shoulder, shoulder_cards))

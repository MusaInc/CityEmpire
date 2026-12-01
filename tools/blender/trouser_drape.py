"""Fit long trousers and their sewn pieces after the character-specific tailoring."""

import math

from mathutils import Vector

from wardrobe_quality import TUCKED_TOPS, adjust_basis, smooth, surface_tree


# Width and depth ease below the knee, finished hem height, fold depth.
PROFILES = {
    'Courier_Cargo': (.37, .31, .122, .0070),
    'Courier_Chinos': (.32, .27, .117, .0052),
    'Lower_tailored': (.38, .32, .109, .0040),
    'Lower_jeans': (.35, .29, .113, .0064),
    'Lower_fitjeans': (.31, .27, .144, .0054),
    'Lower_widejeans': (.21, .19, .112, .0045),
    'Lower_relaxeddenim': (.29, .24, .117, .0060),
    'Lower_joggers': (.40, .37, .137, .0084),
    'Lower_track': (.36, .31, .132, .0070),
}


def fit_trousers(rig, meshes, waist):
    models = {ob.name: ob for ob in meshes}
    bones = rig.data.bones
    ankles = {side: bones['b_foot_' + side].head_local.copy() for side in ('l', 'r')}
    knees = {side: bones['b_shin_' + side].head_local.copy() for side in ankles}

    def raise_waist(p):
        rise = smooth(waist - .145, waist - .014, p.z)
        return Vector((-.019 * p.x, -.023 * (p.y - .030), .041)) * rise

    for name, (width, depth, hem_height, fold_depth) in PROFILES.items():
        shell = models.get(name)
        if shell is None:
            continue
        hem = min(v.co.z for v in shell.data.vertices)

        def drape(p):
            x, y, z = p
            side = 'l' if x < 0 else 'r'
            ankle, knee = ankles[side], knees[side]
            t = smooth(ankle.z, knee.z + .18, z)
            axis = ankle.lerp(knee, max(0, min(1, (z - ankle.z) / (knee.z - ankle.z))))
            radial = Vector((x - axis.x, y - axis.y, 0))
            if radial.length_squared < 1e-10:
                return raise_waist(p)
            front = smooth(-.055, .052, radial.y)
            drift = radial.x * (1 if side == 'r' else -1)
            cuff = 1 - smooth(hem + .035, hem + .16, z)
            compression = math.exp(-((z - hem - .061 - drift * .52) / .062) ** 2)
            knee_fold = math.exp(-((z - knee.z - .019 + drift * .34) / .061) ** 2)
            fold = math.sin((z - hem - drift * .52) * 98) * compression
            fold += .55 * math.sin((z - knee.z + drift * .34) * 92) * knee_fold
            fold *= (.43 + .57 * front) * fold_depth
            leg = (1 - t) ** 1.15
            delta = Vector((radial.x * width * leg, radial.y * depth * leg, (hem_height - hem) * cuff))
            delta += radial.normalized() * fold
            return raise_waist(p) + delta

        for obj in meshes:
            matching_trim = obj.name.startswith(name + '_')
            cargo_trim = name == 'Courier_Cargo' and obj.name.startswith('Cargo_gusset')
            if obj == shell or matching_trim or cargo_trim:
                adjust_basis(obj, drape)

    if 'Courier_Waistband' in models:
        adjust_basis(models['Courier_Waistband'], raise_waist)


def crease_ade_trousers(rig, meshes, waist):
    """Continue the outer seam and pocket tension into the knee folds."""
    knees = {side: rig.data.bones['b_shin_' + side].head_local.copy() for side in ('l', 'r')}

    def tension(p):
        side = 'l' if p.x < 0 else 'r'
        knee = knees[side]
        radial = Vector((p.x - knee.x, p.y - knee.y, 0))
        drift = radial.x * (1 if side == 'r' else -1)
        front = smooth(-.055, .052, radial.y)
        thigh = smooth(knee.z - .028, knee.z + .08, p.z) * (1 - smooth(waist - .18, waist - .06, p.z))
        seam = smooth(.012, .075, drift)
        crease_z = p.z - knee.z - .038 + drift * .55
        fold = (.0015 + .0013 * seam) * math.sin(crease_z * 65) * math.exp(-(crease_z / .080) ** 2)
        fold += .0022 * thigh * front * math.cos(drift * 46 + p.z * 9)
        return radial.normalized() * fold

    for obj in meshes:
        if obj.name.startswith(('Courier_Cargo', 'Courier_Chinos', 'Cargo_gusset')):
            adjust_basis(obj, tension)


def polish_trouser_joins(rig, meshes, waist):
    """Seat hem breaks on the shoe and blend shirts through the waistband overlap."""
    models = {ob.name: ob for ob in meshes}
    ankles = {side: rig.data.bones['b_foot_' + side].head_local for side in ('l', 'r')}
    torso = models.get('Fashion_Crop_Skin')
    skin = surface_tree(torso.data) if torso is not None else None
    boots = models.get('Footwear_boots')
    boot_tree = surface_tree(boots.data) if boots is not None else None
    if boots is not None:
        if boots.data.shape_keys is None:
            boots.shape_key_add(name='Basis')
        tucked_boot = boots.shape_key_add(name='Under_Trousers')
        for vertex in boots.data.vertices:
            p = vertex.co
            ankle = ankles['l' if p.x < 0 else 'r']
            shaft = smooth(.094, .171, p.z)
            tucked_boot.data[vertex.index].co = p + Vector((ankle.x - p.x, ankle.y - p.y, 0)) * (.24 * shaft)
    bands = []
    for name in PROFILES:
        shell = models.get(name)
        if shell is None:
            continue
        hem = min(v.co.z for v in shell.data.vertices)
        short = name in ('Lower_fitjeans', 'Lower_joggers', 'Lower_track')
        length = .032 if short else .047

        def finish_hem(p):
            ankle = ankles['l' if p.x < 0 else 'r']
            strength = 1 - smooth(hem + .020, hem + .122, p.z)
            front = smooth(ankle.y - .019, ankle.y + .063, p.y)
            delta = Vector(((p.x - ankle.x) * .074 * strength, (p.y - ankle.y) * .091 * strength,
                            -min(length + front * .008, max(0.0, p.z - .070)) * strength))
            if boot_tree is not None and .09 < p.z < .25 and strength > 0.02:
                center = Vector((ankle.x, ankle.y, p.z))
                offset = p + delta - center
                toward = Vector((offset.x, offset.y, 0)).normalized()
                hit, _, _, _ = boot_tree.ray_cast(center + toward * .15, -toward, .14)
                if hit is not None:
                    needed = (hit - p - delta).dot(toward) + .010
                    delta += toward * max(0, min(.018, needed)) * smooth(.09, .125, p.z) * strength
            return delta

        def finish_waist(p):
            if skin is None or not waist - .085 < p.z < waist + .077:
                return Vector()
            center = Vector((0, .026, p.z))
            radial = p - center
            if radial.length < .048:
                return Vector()
            direction = radial.normalized()
            hit, _, _, _ = skin.ray_cast(center + direction * .30, -direction, .28)
            if hit is None:
                return Vector()
            spacing = (hit - p).dot(direction) + .010
            return direction * max(0, min(.028, spacing)) * smooth(waist - .085, waist - .024, p.z)

        for obj in meshes:
            if obj == shell or obj.name.startswith(name + '_'):
                adjust_basis(obj, lambda p: finish_hem(p) + finish_waist(p))
                if torso is not None:
                    from garment_kit import weights_from
                    weights_from(obj, torso, lambda p: .91 * smooth(waist - .037, waist + .037, p.z))
        bands.append((surface_tree(shell.data), max(v.co.z for v in shell.data.vertices)))

    def layer_fit(p, tucked):
        if not waist - .095 < p.z < waist + .085 or abs(p.x) > .235:
            return Vector()
        centre = Vector((0, .027, p.z))
        radial = p - centre
        if radial.length < .035:
            return Vector()
        axis = radial.normalized()
        radii = []
        for tree, height in bands:
            if p.z > height + .029:
                continue
            ray = Vector((0, centre.y, min(height - .007, p.z)))
            hit, _, _, _ = tree.ray_cast(ray + axis * .34, -axis, .31)
            if hit is not None:
                radii.append((hit - ray).dot(axis))
        if not radii:
            return Vector()
        if tucked:
            correction = min(0, min(radii) - .014 - radial.length)
        else:
            correction = max(0, max(radii) + .008 - radial.length)
        stop = (1 - smooth(waist + .037, waist + .082, p.z)) * smooth(waist - .095, waist - .051, p.z)
        return axis * max(-.032, min(.034, correction)) * stop

    outer = {'Top_Polo', 'Top_Tee', 'Top_Jumper', 'Top_Qzip', 'Top_Oversize', 'Top_Hoodie', 'Top_Track', 'Top_Linen'}
    for obj in meshes:
        cut = obj.name.split('_')[1] if obj.name.startswith('Topx_') else ''
        if obj.name in TUCKED_TOPS:
            adjust_basis(obj, lambda p: layer_fit(p, True))
        elif obj.name in outer or 'Top_' + cut in outer:
            adjust_basis(obj, lambda p: layer_fit(p, False))


def fit_jules_motion_silhouette(rig, meshes, waist):
    """Refine the silhouette and carry the same fit through sewn parts and pose keys."""
    bones = rig.data.bones
    hip = bones['b_thigh_r'].head_local
    knee = bones['b_shin_r'].head_local
    ankle = bones['b_foot_r'].head_local

    def bell(delta, width):
        return math.exp(-(delta / width) ** 2)

    def torso(p):
        x, y, z = p
        side = abs(x)
        sign = math.copysign(1, x)
        # Lower the outer shoulder arc and blend back into the clavicle.
        bridge = bell(side - .131, .049) * bell(z - 1.437, .047)
        deltoid = bell(side - .193, .060) * bell(z - 1.384, .072)
        seam = bell(z - (waist + .035), .117)
        # Ease out the abrupt waist pinch across the base of the ribcage.
        return Vector((sign * (-.0022 * deltoid + .0045 * seam * smooth(.050, .105, side)),
                       .0014 * bridge * smooth(-.018, .077, y),
                       -.0046 * bridge - .0020 * deltoid))

    def pelvis(p):
        x, y, z = p
        side = abs(x)
        sign = math.copysign(1, x)
        waist_fit = bell(z - (waist + .035), .117)
        high_hip = bell(z - (waist - .145), .123)
        outer = smooth(.075, .14, side)
        rear = bell(side - abs(hip.x), .087) * bell(z - (waist - .173), .088) * smooth(.008, -.063, y)
        return Vector((sign * (.0045 * waist_fit * smooth(.050, .105, side) - .0065 * high_hip * outer),
                       .0052 * rear - .0014 * high_hip * smooth(.08, .135, y),
                       .0022 * rear))

    def denim(p):
        q = pelvis(p)
        if p.z >= hip.z or p.z <= ankle.z + .07:
            return q
        side = -1 if p.x < 0 else 1
        segment_start, segment_end = (ankle, knee) if p.z < knee.z else (knee, hip)
        t = smooth(segment_start.z, segment_end.z, p.z)
        axis = segment_start.lerp(segment_end, t)
        radial = Vector((p.x - side * axis.x, p.y - axis.y, 0))
        calf = bell(p.z - (knee.z - .155), .121) * smooth(ankle.z + .070, ankle.z + .17, p.z)
        thigh = bell(p.z - (knee.z + .157), .116)
        lower = smooth(ankle.z + .085, ankle.z + .17, p.z)
        flare = bell(p.z - (knee.z - .22), .156)
        # Let denim fall from the thigh, narrow through the lower calf and
        # gather into soft oblique folds at the knee instead of uniform rings.
        front = smooth(-.06, .058, radial.y)
        fold = .0038 * math.sin((p.z - knee.z + side * radial.x * .58) * 92)
        fold *= bell(p.z - knee.z + .024, .061) * (.37 + .63 * front)
        q += Vector((-radial.x * (.067 * calf + .047 * thigh),
                     radial.y * (.054 * calf - .035 * thigh - .041 * flare * lower), 0))
        return q + radial.normalized() * fold

    for obj in meshes:
        name = obj.name
        if name.startswith(('Top_', 'Topx_', 'Skin_Arms_', 'JulesSkin_')) or name in (
                'Fashion_Crop_Skin', 'Fashion_Torso_Skin', 'Face_jules'):
            adjust_basis(obj, torso)
        elif name.startswith('Lower_relaxeddenim'):
            adjust_basis(obj, denim)
        elif name.startswith(('Lower_', 'Courier_Cargo', 'Courier_Chinos', 'Courier_Waistband')):
            adjust_basis(obj, pelvis)

        if not name.startswith('Lower_relaxeddenim') or obj.data.shape_keys is None:
            continue
        keys = obj.data.shape_keys.key_blocks
        for side in ('l', 'r'):
            key = keys.get('Bend_Knee_' + side)
            if key is None:
                continue
            pivot = bones['b_shin_' + side].head_local
            for vertex in obj.data.vertices:
                p = vertex.co
                if (p.x < 0) != (side == 'l'):
                    continue
                radial = Vector((p.x - pivot.x, p.y - pivot.y, 0))
                bend_area = bell(p.z - pivot.z, .054)
                if radial.length > .12 or bend_area < .015:
                    continue
                front = smooth(-.019, .064, radial.y)
                tension = .0028 * front - .0022 * (1 - front) * bell(p.z - pivot.z + .018, .022)
                key.data[vertex.index].co += radial.normalized() * (tension * bend_area)


    crop_skin = next(obj for obj in meshes if obj.name == 'Fashion_Crop_Skin')
    relaxed_denim = next(obj for obj in meshes if obj.name == 'Lower_relaxeddenim')
    denim_rim = max(vertex.co.z for vertex in relaxed_denim.data.vertices)
    skin_surface = surface_tree(crop_skin.data)
    denim_surface = surface_tree(relaxed_denim.data)

    def follow_waist(p):
        # Keep the sewn waistband thickness by moving both faces by the
        # same radial distance. Ease the correction into the upper seat.
        blend = smooth(denim_rim - .090, denim_rim - .018, p.z)
        if blend <= 0.0:
            return Vector()
        center = Vector((0, .027, p.z))
        radial = (p - center).normalized()
        skin_hit, _, _, _ = skin_surface.ray_cast(center + radial * .30, -radial, .29)
        if skin_hit is None:
            return Vector()
        # At a sloped edge the ray can miss the outer layer. Sample just
        # below the edge in that case, preserving the original folded rim.
        sample = center
        cloth_hit, _, _, _ = denim_surface.ray_cast(sample + radial * .30, -radial, .29)
        if cloth_hit is None:
            sample = center - Vector((0, 0, .006))
            cloth_hit, _, _, _ = denim_surface.ray_cast(sample + radial * .30, -radial, .29)
        if cloth_hit is None:
            return Vector()
        gap = (cloth_hit - sample).dot(radial) - (skin_hit - center).dot(radial)
        return radial * min(0, .0075 - gap) * blend

    from garment_kit import weights_from
    for obj in meshes:
        if obj.name.startswith('Lower_relaxeddenim'):
            adjust_basis(obj, follow_waist)
            weights_from(obj, crop_skin, lambda co: .96 * smooth(denim_rim - .075, denim_rim - .014, co.z))

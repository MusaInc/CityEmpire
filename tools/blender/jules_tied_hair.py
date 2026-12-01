"""Small, vertex-coloured bun and strand meshes for Jules's photographic scalp."""

import numpy as np


SCALP_CENTER = np.array([0., 1.577, -.045])
BUN_Y = 1.580
BUN_X = .004


def unit(vector):
    return vector / np.maximum(np.linalg.norm(vector, axis=-1, keepdims=True), 1e-10)


def direction(azimuth, elevation):
    return np.array([np.sin(azimuth) * np.cos(elevation), np.sin(elevation),
                     -np.cos(azimuth) * np.cos(elevation)])


class Scalp:
    def __init__(self, points, original, uv, faces, albedo, region):
        faces = faces[(points[faces, 1] > 1.510).any(axis=1)]
        a, b, c = points[faces].transpose(1, 0, 2)
        edge_a, edge_b = b - a, c - a
        self.cross_edges = np.cross(edge_a, edge_b)
        self.distance = np.einsum("ij,ij->i", a - SCALP_CENTER, self.cross_edges)
        self.original = original[faces]
        self.uv = uv[faces]
        self.cross_a = np.cross(a - SCALP_CENTER, edge_a)
        self.cross_b = np.cross(a - SCALP_CENTER, edge_b)
        self.albedo = albedo
        self.region = region

    def trace(self, rays):
        # Ray/triangle intersection on the corrected mesh, with the original
        # barycentric positions and UVs for the hairline and local strand colour.
        determinant = rays @ self.cross_edges.T
        numerator_u = rays @ self.cross_b.T
        numerator_v = rays @ self.cross_a.T
        safe = np.where(abs(determinant) > 1e-12, determinant, 1.)
        u, v = -numerator_u / safe, numerator_v / safe
        distance = self.distance / safe
        hit = (abs(determinant) > 1e-12) & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1.000001)
        # Ears can sit outside the scalp along near-horizontal side rays.
        # The nearest outward-facing hit avoids those disconnected surfaces.
        distance = np.where(hit & (distance > 0) & (determinant > 0), distance, np.inf)
        ids = np.argmin(distance, axis=1)
        row = np.arange(len(rays))
        depth = distance[row, ids]
        bary = np.column_stack((1 - u[row, ids] - v[row, ids], u[row, ids], v[row, ids]))
        original = np.einsum("ni,nij->nj", bary, self.original[ids])
        uv = np.einsum("ni,nij->nj", bary, self.uv[ids])
        texel = np.clip((uv * len(self.albedo)).astype(int), 0, len(self.albedo) - 1)
        color = self.albedo[texel[:, 1], texel[:, 0]]
        _, rise = self.region(original)
        return SCALP_CENTER + rays * np.where(np.isfinite(depth), depth, 0.)[:, None], rise, color, np.isfinite(depth)


class Geometry:
    def __init__(self):
        self.positions, self.normals, self.colors, self.faces = [], [], [], []
        self.uv = []

    def ribbon(self, path, outward, widths, colors):
        side = unit(np.cross(np.gradient(path, axis=0), outward)) * widths[:, None] * .5
        offset = len(self.positions)
        self.positions.extend(np.stack((path - side, path + side), axis=1).reshape(-1, 3))
        self.normals.extend(np.repeat(outward, 2, axis=0))
        self.colors.extend(np.repeat(colors, 2, axis=0))
        for a in range(offset, offset + 2 * len(path) - 2, 2):
            self.faces.extend(((a, a + 1, a + 2), (a + 1, a + 3, a + 2)))


def scalp_strands(scalp):
    rng = np.random.default_rng(746)
    geometry = Geometry()
    gather = unit(np.array([BUN_X, BUN_Y, .035]) - SCALP_CENTER)
    tint = np.array([.8*.963, .5*1.062, .355*1.126]) ** 2.2
    for _ in range(90):
        side = rng.choice([-1, 1])
        azimuth = side * rng.uniform(.14, 2.78)
        elevation = rng.uniform(.40, 1.34)
        start = direction(azimuth, elevation)
        t = np.linspace(0, rng.uniform(.14, .65), 14)
        drift = .17 * np.sin(np.pi*t) + .022 * np.sin(2*np.pi*t + rng.uniform(0, 6))
        rays = unit((1-t[:, None])*start + t[:, None]*gather + np.c_[side*drift, .19*np.sin(np.pi*t), drift*.2])
        points, rise, pigment, hit = scalp.trace(rays)
        if not np.all(hit & (rise > .009)):
            continue
        if np.any((abs(points[:, 0] - .0025 - .055*(points[:, 2] + .06)) < .004)
                  & (points[:, 2] < -.046)):
            continue
        s = np.linspace(0., 1., len(t))
        taper = np.maximum(.06, np.sin(np.pi*s)**.67)
        outward = unit(points - SCALP_CENTER)
        offset = .00026 + .0013 * taper * rng.uniform(.75, 1.)
        rgb = pigment ** 2.2 * tint * rng.uniform(.65, 1.02)
        rgb = np.clip(rgb, [.0015, .0007, .0003], [.045, .025, .013])
        geometry.ribbon(points + outward * offset[:, None], outward,
                        rng.uniform(.00028, .00066) * taper, rgb)

    for sign in (-1, 1):
        for azimuth in np.r_[rng.uniform(.22, 1.20, 12), rng.uniform(1.33, 2.30, 11)] * sign:
            # Find this strand's root on the photographed transition and sweep
            # briefly over the underlying skin. Keep the fine ends tapered.
            elevations = np.linspace(-.32, .91, 48)
            probes = np.array([direction(azimuth, e) for e in elevations])
            _, rises, _, valid = scalp.trace(probes)
            edges = np.flatnonzero(valid & (rises > .003))
            if not len(edges):
                continue
            edge = elevations[edges[0]]
            t = np.linspace(0., 1., 8)
            span = rng.uniform(.045, .139)
            rays = np.array([direction(azimuth + sign * span * (.58*q + .46*np.sin(np.pi*q)),
                                       edge + .043 - q * span)
                             for q in t])
            points, rise, _, hit = scalp.trace(rays)
            if not np.all(hit) or rise[0] < -.003 or np.max(np.linalg.norm(np.diff(points, axis=0), axis=1)) > .006:
                continue
            outward = unit(points - SCALP_CENTER)
            arch = .00032 + rng.uniform(.00028, .00078) * np.sin(np.pi*t)
            color = np.array([.071, .034, .017]) * rng.uniform(.65, 1.19)
            colors = color * (1. - .12*t[:, None])
            geometry.ribbon(points + outward * arch[:, None], outward,
                            rng.uniform(.00032, .00053) * (1.-.88*t)**.75, colors)
    return geometry


def tied_bun(scalp):
    geometry = Geometry()
    rear, _, pigment, hit = scalp.trace(unit(np.array([[BUN_X, BUN_Y, .036]]) - SCALP_CENTER))
    assert hit[0]
    anchor = rear[0]
    # The hidden front closes inside the skull. The rear surface winds inward
    # through irregular ridges around a tucked end, like a small coil of hair.
    angle_steps, depth_steps = 48, 16
    stride = angle_steps + 1
    color = np.clip(pigment[0] ** 2.2 * [.8**2.2, .5**2.2, .355**2.2],
                    [.038, .016, .009], [.057, .024, .014])
    for ring in range(depth_steps + 1):
        v = .025 + (np.pi - .05) * ring / depth_steps
        for segment in range(stride):
            angle = 2*np.pi*segment / angle_steps
            twist = angle + .41*v
            wave = .58*np.sin(3*twist + .5) + .23*np.sin(6*twist - 1.7)
            fold = np.cos(8.7*v + 2.0*angle + .8*np.sin(2*angle))
            roll = np.sin(v)**.77 * (1. + .085*wave + .038*fold)
            x = .028 * np.cos(twist) * roll
            y = .025 * np.sin(twist) * roll
            z = .014 - .029*np.cos(v) + .0016*fold*np.sin(v)
            geometry.positions.append(anchor + [x + .004*np.sin(v)**2, y - .005*x/.029, z])
            shade = .84 + .14*fold + .16*wave
            geometry.colors.append(color * shade)
            geometry.uv.append([segment / angle_steps, v / np.pi])
    for ring in range(depth_steps):
        for segment in range(angle_steps):
            a = ring*stride + segment
            b = a + 1
            c, d = a + stride, b + stride
            geometry.faces.extend(((a, b, c), (b, d, c)))
    for ring, front in ((0, True), (depth_steps, False)):
        first = ring * stride
        geometry.faces.extend((first, first+i+1, first+i) if front else (first, first+i, first+i+1)
                              for i in range(1, angle_steps-1))
    vertices, faces = np.array(geometry.positions), np.array(geometry.faces)
    normals = np.zeros_like(vertices)
    a, b, c = vertices[faces].transpose(1, 0, 2)
    for i in range(3):
        np.add.at(normals, faces[:, i], np.cross(b-a, c-a))
    seam = np.arange(0, len(vertices), stride)
    normals[seam] += normals[seam+angle_steps]
    normals[seam+angle_steps] = normals[seam]
    geometry.normals = unit(normals)
    return geometry


def append_geometry(doc, binary, face, name, geometry, material):
    def store(values, dtype, kind, component, target, limits=False, normalized=False):
        values = np.asarray(values, dtype=dtype)
        binary.extend(b"\0" * (-len(binary) % 4))
        payload = values.tobytes()
        doc["bufferViews"].append({"buffer": 0, "byteOffset": len(binary),
                                   "byteLength": len(payload), "target": target})
        binary.extend(payload)
        entry = {"bufferView": len(doc["bufferViews"]) - 1, "componentType": component,
                 "type": kind, "count": len(values)}
        if limits:
            entry.update(min=values.min(axis=0).tolist(), max=values.max(axis=0).tolist())
        if normalized:
            entry["normalized"] = True
        doc["accessors"].append(entry)
        return len(doc["accessors"]) - 1

    count = len(geometry.positions)
    skin = doc["skins"][face["skin"]]
    joint = next(i for i, index in enumerate(skin["joints"]) if doc["nodes"][index]["name"] == "b_head")
    colors = np.round(np.c_[geometry.colors, np.ones(count)] * 65535)
    primitive = {
        "attributes": {
            "POSITION": store(geometry.positions, "<f4", "VEC3", 5126, 34962, limits=True),
            "NORMAL": store(geometry.normals, "<f4", "VEC3", 5126, 34962),
            "COLOR_0": store(colors, "<u2", "VEC4", 5123, 34962, normalized=True),
            "JOINTS_0": store(np.tile([joint, 0, 0, 0], (count, 1)), "u1", "VEC4", 5121, 34962),
            "WEIGHTS_0": store(np.tile([255, 0, 0, 0], (count, 1)), "u1", "VEC4", 5121, 34962, normalized=True),
        },
        "indices": store(np.ravel(geometry.faces), "<u2", "SCALAR", 5123, 34963),
        "material": material,
    }
    if geometry.uv:
        primitive["attributes"]["TEXCOORD_0"] = store(geometry.uv, "<f4", "VEC2", 5126, 34962)
    doc["meshes"].append({"name": name, "primitives": [primitive]})
    idx = doc["nodes"].index(face)
    parent = next(node for node in doc["nodes"] if idx in node.get("children", []))
    parent["children"].append(len(doc["nodes"]))
    doc["nodes"].append({"mesh": len(doc["meshes"]) - 1, "name": name, "skin": face["skin"]})
    print(name, count, "vertices,", len(geometry.faces), "triangles")


def add_hair(doc, binary, face, points, original, uv, faces, albedo, region):
    scalp = Scalp(points, original, uv, faces, albedo, region)
    for name, builder, two_sided in (("JulesHair_Bun", tied_bun, False),
                                    ("JulesHair_Detail", scalp_strands, True)):
        material = len(doc["materials"])
        doc["materials"].append({"name": name, "doubleSided": two_sided,
                                 "pbrMetallicRoughness": {"metallicFactor": 0., "roughnessFactor": .79}})
        append_geometry(doc, binary, face, name, builder(scalp), material)

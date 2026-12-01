"""Refine the shipped skinned heads in place, preserving their facial morphs.

Run with Python, NumPy, Pillow and SciPy:
python refine_photographic_heads.py ORIGINAL_MODELS PROJECT_ROOT OUTPUT
"""
import argparse
import io
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter, map_coordinates

from install_hair_gltf import load_glb, save_glb
from jules_tied_hair import add_hair


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, w):
    return a * (1 - w[..., None]) + b * w[..., None]


def linear(rgb):
    return np.where(rgb < .04045, rgb / 12.92, ((rgb + .055) / 1.055) ** 2.4)


def srgb(rgb):
    return np.where(rgb < .0031308, rgb * 12.92, 1.055 * np.maximum(rgb, 0) ** (1 / 2.4) - .055)


def accessor(doc, data, index):
    info = doc["accessors"][index]
    view = doc["bufferViews"][info["bufferView"]]
    dtype = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[info["componentType"]]
    count = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[info["type"]]
    assert "sparse" not in info and "byteStride" not in view
    return np.frombuffer(data, dtype, info["count"] * count,
                         view.get("byteOffset", 0) + info.get("byteOffset", 0)).reshape(-1, count)


def rasterize(vertices, uvs, faces, size):
    """Sample bind positions at the existing, top-left GLB texture coordinates."""
    position = np.zeros((size, size, 3), dtype=np.float32)
    used = np.zeros((size, size), dtype=bool)
    pixels = uvs * size - .5
    for ids in faces:
        a, b, c = pixels[ids]
        lo = np.maximum(0, np.ceil(np.minimum(np.minimum(a, b), c)).astype(int))
        hi = np.minimum(size - 1, np.floor(np.maximum(np.maximum(a, b), c)).astype(int))
        if np.any(hi < lo):
            continue
        u, v = b - a, c - a
        det = u[0] * v[1] - u[1] * v[0]
        if abs(det) < 1e-8:
            continue
        yy, xx = np.ogrid[lo[1]:hi[1] + 1, lo[0]:hi[0] + 1]
        alpha = ((xx - a[0]) * v[1] - (yy - a[1]) * v[0]) / det
        beta = (u[0] * (yy - a[1]) - u[1] * (xx - a[0])) / det
        valid = (alpha >= -1e-6) & (beta >= -1e-6) & (alpha + beta <= 1.000001)
        i, j = np.nonzero(valid)
        pos = vertices[ids]
        position[lo[1] + i, lo[0] + j] = pos[0] + alpha[valid, None] * (pos[1] - pos[0]) + beta[valid, None] * (pos[2] - pos[0])
        used[lo[1] + i, lo[0] + j] = True
    return position[used], used


def vertex_normals(points, faces, weld):
    normals = np.zeros((int(weld.max()) + 1, 3), np.float64)
    tri = points[faces]
    n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    for corner in range(3):
        np.add.at(normals, weld[faces[:, corner]], n)
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    return normals[weld]


def jules_region(points):
    x, y, z = points.T
    angle = np.arctan2(x, -z - .046)
    a = np.abs(angle)
    # Centre-parted hairline, temple recession, tops of the ears, then the nape.
    line = np.interp(a, [0, .28, .63, .99, 1.26, 1.51, 1.70, 2.01, 2.34, 2.75, np.pi],
                     [1.617, 1.623, 1.621, 1.601, 1.592, 1.602, 1.593, 1.572, 1.549, 1.535, 1.534])
    line += .0022 * np.sin(angle * 2.05) + .0007 * np.sin(angle * 21)
    # Keep the separate ear pinnae and side of the face in the original skin region.
    line += .027 * smooth(.066, .078, np.abs(x)) * (1 - smooth(1.602, 1.626, y))
    return angle, y - line


def shape_jules(points):
    angle, rise = jules_region(points)
    x, y, z = points.T
    scalp = smooth(-.002, .030, rise)
    top = smooth(1.565, 1.681, y)
    back = smooth(.92, 2.35, np.abs(angle))
    # Shape the photographic scalp and taper the correction to zero at the hairline.
    lift = (.006 + .011 * top + .007 * back * np.sin(np.pi * np.clip((y - 1.52) / .16, 0, 1))) * scalp
    radial = points - np.array([0., 1.574, -.045])
    radial[:, 0] *= .61
    radial /= np.maximum(np.linalg.norm(radial, axis=1, keepdims=True), 1e-8)
    offset = radial * lift[:, None]
    ridge = (x - .0025 - .055 * (z + .06))
    offset[:, 1] -= .0016 * np.exp(-(ridge / .0055) ** 2) * scalp * top
    # Retain the contour right at the photographed edge. Recover the native
    # cranial shape under the crown, upper back and sides with room for close hair.
    interior = smooth(.006, .031, rise)
    offset *= (1. - interior * (.63 + .16 * np.maximum(top, back)))[:, None]
    return points + offset


def ade_region(points):
    x, y, z = points.T
    depth = -z
    edit = smooth(.075, .103, depth) * (1 - smooth(1.624, 1.650, y))
    edit *= smooth(1.553, 1.591, y) * (1 - smooth(.035, .066, np.abs(x)))
    return depth, edit


def shape_ade(points):
    x, y, _ = points.T
    depth, edit = ade_region(points)
    # Keep the anterior chin and jaw angles. Lift the splayed submental middle
    # and blend the upper neck forward over a broad height interval.
    out = points.copy()
    shelf = np.exp(-((depth - .117) / .037) ** 2 - ((y - 1.601) / .026) ** 2)
    out[:, 1] += .0072 * shelf * edit
    chin_corner = smooth(.126, .156, depth) * np.exp(-((y - 1.606) / .016) ** 2)
    out[:, 2] += (.0044 * chin_corner - .0014 * shelf) * edit
    return out


def sample(photo, xx, yy):
    return np.stack([map_coordinates(photo[..., c], (yy, xx), order=1, mode="nearest")
                     for c in range(3)], axis=-1)


def jules_photo(points, photo, colours, normal, orm):
    x, y, z = points.T
    theta, rise = jules_region(points)
    a = np.abs(theta)
    # The hairline is measured independently of the face UVs. Map the source's
    # natural part and temples onto this contour without resampling the identity.
    dx = np.interp(a, [0, .28, .63, .99, 1.26, 1.51, 1.95, np.pi],
                   [0, 118, 258, 378, 453, 508, 535, 466])
    px = 627 + np.sign(theta) * dx
    lower = np.interp(dx, [0, 90, 160, 230, 300, 360, 410, 470, 520, 545],
                      [137, 133, 138, 158, 191, 237, 273, 304, 332, 345])
    upper = np.interp(dx, [0, 55, 100, 175, 270, 380, 455, 510, 550],
                      [94, 60, 38, 40, 25, 30, 52, 94, 150])
    run = 1 - np.exp(-np.maximum(rise, 0) / .026)
    py = lower - (lower - upper) * run + np.maximum(-rise, 0) * 2950
    edge_photo = sample(photo, px, py)

    # Reproject the side of the actual photo around the nape. A Cartesian crown
    # sample avoids the angular singularity at the top and the rear UV seam.
    rear_x = 198 + np.clip((x + .09) / .18, 0, 1) * 192 + (z + .01) * 200
    rear_y = 138 - 66 * smooth(1.532, 1.687, y) + 7 * np.cos(x * 24)
    rear_photo = sample(photo, rear_x, rear_y)
    lightness = rear_photo @ np.array([.2126, .7152, .0722])
    # Lift the photographed shadow floor and compress its warm highlights so
    # individual strands stay visible on the unlit nape as well as the crown.
    tone = .043 + .90 * lightness / (1 + 2.3 * lightness)
    chroma = rear_photo / np.maximum(lightness[:, None], .014)
    rear_photo = tone[:, None] * (.78 * chroma + .22 * np.array([1.37, .90, .64]))
    rear = smooth(1.26, 2.46, a)
    crown = smooth(1.649, 1.673, y)
    rgb = mix(edge_photo, rear_photo, np.maximum(rear, crown))
    # Extend the source's true centre part over the photographed frontal region.
    part = np.exp(-((x - .0025 - .055 * (z + .06)) / .0019) ** 2)
    part *= smooth(1.631, 1.661, y) * (1 - smooth(-.067, -.026, z))
    rgb = mix(rgb, np.array([.50, .315, .20]), part * .19)
    coverage = smooth(-.004, .011, rise)
    # Preserve the forehead and align the skin-tinted stored albedo to the
    # original portrait's actual dark brown colour.
    encoded = srgb(np.clip(linear(rgb) / linear(np.array([.8*.963, .5*1.062, .355*1.126])), 0, 1))
    colours[:] = mix(colours, encoded, coverage)
    normal[:] = mix(normal, np.array([.5, .5, 1.]), .97 * coverage)
    orm[:, 0] = orm[:, 0] * (1 - coverage) + (.95 - .13 * part) * coverage
    strand_roughness = np.clip(.73 - .47 * (rgb @ np.array([.2126, .7152, .0722])), .63, .74)
    orm[:, 1] = orm[:, 1] * (1 - coverage) + strand_roughness * coverage
    orm[:, 2] = coverage
    return coverage > .0001


def ade_photo(points, photo, colours, normal, orm):
    x, y, _ = points.T
    depth, edit = ade_region(points)
    # Recover clean skin from the lower-jaw patches of the same photograph.
    # Preserve the moustache, soul patch and central projection above the strip.
    left_x = 378 - np.abs(x) * 2200
    right_x = 746 + np.abs(x) * 2200
    row = 754 + (1.627 - y) * 1170 + (.156 - depth) * 1120
    reference_skin = sample(photo, np.where(x < 0, left_x, right_x), row + 30)
    skin_encoded = srgb(np.clip(linear(reference_skin * np.array([1.028, 1.026, 1.015])) /
                               linear(np.array([.72, .44, .30])), 0, 1))
    shape_weight = smooth(.085, .111, depth) * (1 - smooth(1.621, 1.642, y))
    shape_weight *= smooth(1.557, 1.591, y) * (1 - smooth(.033, .066, np.abs(x)))
    projected = sample(photo, 563 + x * 4680, row)
    lum = np.array([.2126, .7152, .0722])
    ratio = (projected @ lum) / np.maximum(reference_skin @ lum, .10)
    # Use the photograph's follicle breakup and taper, but lift the photo's
    # baked darkest shadow so it can be shaded by the runtime lights.
    dark = 1 - np.clip(ratio, .06, 1)
    width = 1 - smooth(.021, .034, np.abs(x))
    density = smooth(.105, .128, depth) * width * smooth(1.591, 1.611, y) * dark
    revised = skin_encoded * (1 - .72 * density[:, None])
    colours[:] = mix(colours, revised, shape_weight)
    normal[:] = mix(normal, np.array([.5, .5, 1.]), shape_weight * .81)
    orm[:, 0] = orm[:, 0] * (1 - edit) + .96 * edit
    orm[:, 1] = np.maximum(orm[:, 1], .64 * edit)
    orm[:, 2] = np.maximum(shape_weight * density, .27 * edit)
    return shape_weight > .0001


def read_image(doc, binary, index):
    view = doc["bufferViews"][doc["images"][index]["bufferView"]]
    offset = view.get("byteOffset", 0)
    return Image.open(io.BytesIO(binary[offset:offset + view["byteLength"]])).convert("RGB")


def replace_image(doc, binary, index, image, path):
    with io.BytesIO() as output:
        image.save(output, format="PNG", optimize=True)
        payload = output.getvalue()
    binary.extend(b"\0" * (-len(binary) % 4))
    view = doc["bufferViews"][doc["images"][index]["bufferView"]]
    view["byteOffset"], view["byteLength"] = len(binary), len(payload)
    binary.extend(payload)
    path.write_bytes(payload)


def prune(doc, binary, remove_nodes):
    def retain(key, ids):
        ids = sorted(set(ids))
        old = doc[key]
        doc[key] = [old[i] for i in ids]
        return {old_id: i for i, old_id in enumerate(ids)}

    nodes = retain("nodes", set(range(len(doc["nodes"]))) - set(remove_nodes))
    for node in doc["nodes"]:
        if "children" in node:
            node["children"] = [nodes[i] for i in node["children"] if i in nodes]
    for scene in doc["scenes"]:
        scene["nodes"] = [nodes[i] for i in scene["nodes"] if i in nodes]
    for skin in doc["skins"]:
        skin["joints"] = [nodes[i] for i in skin["joints"]]
        if "skeleton" in skin:
            skin["skeleton"] = nodes[skin["skeleton"]]

    meshes = retain("meshes", [n["mesh"] for n in doc["nodes"] if "mesh" in n])
    for node in doc["nodes"]:
        if "mesh" in node:
            node["mesh"] = meshes[node["mesh"]]
    primitives = [p for mesh in doc["meshes"] for p in mesh["primitives"]]
    mats = retain("materials", [p["material"] for p in primitives if "material" in p])
    for p in primitives:
        if "material" in p:
            p["material"] = mats[p["material"]]

    def texture_slots(value):
        if isinstance(value, dict):
            for key, child in value.items():
                if key.endswith("Texture") and isinstance(child, dict) and "index" in child:
                    yield child
                else:
                    yield from texture_slots(child)

    slots = [slot for material in doc["materials"] for slot in texture_slots(material)]
    tex = retain("textures", [s["index"] for s in slots])
    for s in slots:
        s["index"] = tex[s["index"]]
    images = retain("images", [t["source"] for t in doc["textures"]])
    for t in doc["textures"]:
        t["source"] = images[t["source"]]

    dictionaries = [p["attributes"] for p in primitives] + [t for p in primitives for t in p.get("targets", [])]
    refs = [(d, k) for d in dictionaries for k in d]
    refs += [(p, "indices") for p in primitives if "indices" in p]
    refs += [(s, "inverseBindMatrices") for s in doc["skins"] if "inverseBindMatrices" in s]
    access = retain("accessors", [d[k] for d, k in refs])
    for d, k in refs:
        d[k] = access[d[k]]

    view_owners = [a for a in doc["accessors"] + doc["images"] if "bufferView" in a]
    view_owners += [block for a in doc["accessors"] for block in a.get("sparse", {}).values()
                    if isinstance(block, dict) and "bufferView" in block]
    views = retain("bufferViews", [x["bufferView"] for x in view_owners])
    for item in view_owners:
        item["bufferView"] = views[item["bufferView"]]
    output = bytearray()
    for view in doc["bufferViews"]:
        offset = view.get("byteOffset", 0)
        output.extend(b"\0" * (-len(output) % 4))
        view["byteOffset"] = len(output)
        output.extend(binary[offset:offset + view["byteLength"]])
    return output


def bake(source, root, output, hero):
    stem = "character_b" if hero == "jules" else "character"
    doc, binary = load_glb(source / (stem + ".glb"))
    assert not doc.get("animations") and len(doc["buffers"]) == 1
    face = next(n for n in doc["nodes"] if n.get("name") == "Face_" + hero)
    primitive = next(p for p in doc["meshes"][face["mesh"]]["primitives"]
                     if doc["materials"][p["material"]]["name"] == "hero_skin_face_" + hero)
    attrs = primitive["attributes"]
    origin = accessor(doc, binary, attrs["POSITION"]).copy()
    texcoords = accessor(doc, binary, attrs["TEXCOORD_0"]).copy()
    triangles = accessor(doc, binary, primitive["indices"]).reshape(-1, 3).copy()
    _, weld = np.unique(np.round(origin, 6), axis=0, return_inverse=True)
    shape = shape_jules(origin) if hero == "jules" else shape_ade(origin)
    shading = accessor(doc, binary, attrs["NORMAL"])
    delta = vertex_normals(shape, triangles, weld) - vertex_normals(origin, triangles, weld)
    changed = np.linalg.norm(delta, axis=1) > 1e-7
    shading[changed] += delta[changed]
    shading[changed] /= np.maximum(np.linalg.norm(shading[changed], axis=1, keepdims=True), 1e-8)
    accessor(doc, binary, attrs["POSITION"])[:] = shape
    del shading
    position = doc["accessors"][attrs["POSITION"]]
    position["min"], position["max"] = shape.min(axis=0).tolist(), shape.max(axis=0).tolist()

    mat = doc["materials"][primitive["material"]]
    pbr = mat["pbrMetallicRoughness"]
    images = [doc["textures"][item["index"]]["source"] for item in
              [pbr["baseColorTexture"], mat["normalTexture"], pbr["metallicRoughnessTexture"]]]
    albedo, normal, orm = [np.asarray(read_image(doc, binary, i), dtype=np.float32) / 255 for i in images]
    size = len(albedo)
    orm_size = len(orm)
    if orm_size != size:
        orm = np.asarray(Image.fromarray(np.uint8(orm * 255)).resize((size, size), Image.Resampling.BILINEAR),
                         dtype=np.float32) / 255
    P, used = rasterize(origin, texcoords, triangles, size)
    photo = np.asarray(Image.open(root / "art/hero/sources" /
                       ("jules-portrait-reference.jpeg" if hero == "jules" else "ade-face-unwrap.jpeg")).convert("RGB"),
                       dtype=np.float32) / 255
    a, n, o = [image[used].copy() for image in (albedo, normal, orm)]
    o[:, 2] = 0
    edit = (jules_photo if hero == "jules" else ade_photo)(P, photo, a, n, o)
    # Turn a little photographic strand/follicle contrast into texture relief.
    height = np.zeros(used.shape, np.float32)
    height[used] = a @ np.array([.2126, .7152, .0722])
    micro = height - gaussian_filter(height, 1.1)
    field = np.zeros_like(height)
    field[used] = o[:, 2]
    strength = np.minimum(field[used], 1) * (2.85 if hero == "jules" else 1.1)
    for channel, slope in enumerate(np.gradient(micro)[::-1]):
        n[edit, channel] = np.clip(n[edit, channel] - slope[used][edit] * strength[edit], .29, .71)
    pad, nearest = distance_transform_edt(~used, return_indices=True)
    nearby = (~used) & (pad <= 7)
    for i, pixels, values in zip(images, (albedo, normal, orm), (a, n, o)):
        pixels[used] = values
        pixels[nearby] = pixels[nearest[0][nearby], nearest[1][nearby]]
        name = f'{stem}_{doc["images"][i]["name"]}.png'
        image = Image.fromarray(np.uint8(np.clip(pixels * 255 + .5, 0, 255)))
        if i == images[2] and orm_size != size:
            image = image.resize((orm_size, orm_size), Image.Resampling.BILINEAR)
        replace_image(doc, binary, i, image, output / name)

    removed_nodes = {}
    if hero == "jules":
        removed_nodes = {i: node for i, node in enumerate(doc["nodes"])
                         if node.get("name", "").startswith(("Hair_", "Groom_"))
                         and node["name"].endswith("_jules")}
    before = len(binary)
    removed_triangles = sum(doc["accessors"][p["indices"]]["count"] // 3
                            for node in removed_nodes.values() for p in doc["meshes"][node["mesh"]]["primitives"])
    binary = prune(doc, binary, removed_nodes)
    if hero == "jules":
        add_hair(doc, binary, face, shape, origin, texcoords, triangles, albedo, jules_region)
    save_glb(output / (stem + ".glb"), doc, binary)
    print(hero, "edited texels", edit.sum(), "max vertex shift (mm)",
          round(1000 * np.linalg.norm(shape - origin, axis=1).max(), 2),
          "removed meshes", len(removed_nodes), "removed triangles", removed_triangles,
          "packed mesh/texture bytes", before, "→", len(binary))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("source", "root", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--hero", choices=("ade", "jules"), help="Rebuild one character")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    heroes = (args.hero,) if args.hero else ("ade", "jules")
    for hero in heroes:
        bake(args.source, args.root, args.output, hero)

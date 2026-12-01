"""Final figure correction: one smooth rest-pose warp applied to EVERY mesh of a
playable character GLB (body, face, all outfits, footwear, accessories; base
positions, normals and every morph target), so garments keep their exact fit
over the corrected body. Joints, skin weights, UVs and topology are untouched.

    python tools/blender/final_figure.py <src character_b.glb> assets/models/character_b.glb --hero jules
    python tools/blender/final_figure.py <src character.glb> assets/models/character.glb --hero ade

Operates on the GLB directly (numpy), like refine_photographic_heads.py, so
the photographic heads, groom and wardrobe bakes are preserved byte-for-byte
outside the warped vertex data. Character frame: +Y up, forward = -Z.
"""
import argparse
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from install_hair_gltf import load_glb, save_glb  # noqa: E402

COMPONENTS = {5126: np.float32}
WIDTH = {"VEC3": 3}


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def view(doc, binary, index):
    acc = doc["accessors"][index]
    bv = doc["bufferViews"][acc["bufferView"]]
    assert acc["componentType"] == 5126 and acc["type"] == "VEC3" and not acc.get("sparse")
    assert bv.get("byteStride", 12) == 12
    start = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    return np.frombuffer(binary, dtype=np.float32, count=acc["count"] * 3, offset=start).reshape(-1, 3)


def jules_warp(p):
    """Soften the seat shelf: the rear of the hips/glutes protruded ~13 cm behind
    the hip line with a sharp gluteal fold and a hollow lumbar curve, reading
    as a caricature in profile. Pull the rear surface in toward the body's
    coronal centre (max ~2 cm at the fullest point), fading out over the
    lower back, the upper thigh and the sides, so the silhouette keeps a
    natural feminine curve without the ledge."""
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    centre = 0.0
    rear = smooth(centre + 0.005, centre + 0.075, z)           # only behind the hip line
    band = np.exp(-((y - 0.915) / 0.095) ** 2)                 # glute height, fades over lumbar + thigh
    fold = np.exp(-((y - 0.835) / 0.05) ** 2) * 0.35           # extra softening of the under-curve ledge
    side = 1.0 - smooth(0.15, 0.24, np.abs(x))                 # leave the hip width / arms alone
    k = (0.165 * band + 0.07 * fold) * side * rear
    out = p.copy()
    out[:, 2] = centre + (z - centre) * (1.0 - k)
    # The lumbar hollow just above: ease the deepest point out a few mm.
    lumbar = np.exp(-((y - 1.045) / 0.045) ** 2) * smooth(-0.02, 0.03, z) * side
    out[:, 2] += 0.008 * lumbar
    return out


def ade_coat_warp(p):
    """Ade's overcoat sat 4-13 mm off the trousers over the hips and thighs (and
    under them in places), so any stance or stride pushed the trouser legs out
    through the coat's sides and vents. Give the skirt of the coat real ease:
    radially out from the body axis, nothing above the waist, full below the
    hips, a little more toward the hem so it hangs rather than hugs."""
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    axis_z = -0.02
    r = np.maximum(np.hypot(x, z - axis_z), 1e-6)
    ease = 0.016 * (1.0 - smooth(0.96, 1.08, y)) + 0.006 * (1.0 - smooth(0.66, 0.86, y))
    out = p.copy()
    out[:, 0] += x / r * ease
    out[:, 2] += (z - axis_z) / r * ease
    return out


# hero -> (warp, mesh-name filter or None for every mesh)
WARPS = {"jules": (jules_warp, None), "ade": (ade_coat_warp, ("Top_Coat",))}


def jacobian_normals(warp, pts, normals, eps=1e-4):
    cols = []
    for axis in range(3):
        d = np.zeros(3, np.float32)
        d[axis] = eps
        cols.append((warp(pts + d) - warp(pts - d)) / (2 * eps))
    J = np.stack(cols, axis=2)  # [n, out, in]
    # n' = J^{-T} n
    JT_inv = np.linalg.inv(np.transpose(J, (0, 2, 1)))
    out = np.einsum("nij,nj->ni", JT_inv, normals)
    return out / np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-9)


def apply(src, dst, hero):
    warp, only = WARPS[hero]
    doc, binary = load_glb(Path(src))
    names = {n["mesh"]: n.get("name", "") for n in doc["nodes"] if "mesh" in n}
    for node in doc["nodes"]:
        if "mesh" in node:
            assert not any(k in node for k in ("translation", "rotation", "scale", "matrix")), node["name"]
    seen = set()
    moved = 0
    peak = 0.0
    for mi, mesh in enumerate(doc["meshes"]):
        if only and names.get(mi) not in only:
            continue
        for prim in mesh["primitives"]:
            a = prim["attributes"]
            if a["POSITION"] in seen:
                continue
            seen.add(a["POSITION"])
            P = view(doc, binary, a["POSITION"])
            base = P.copy()
            W = warp(base)
            delta = np.linalg.norm(W - base, axis=1)
            if delta.max() < 1e-6:
                continue
            moved += int((delta > 1e-5).sum())
            peak = max(peak, float(delta.max()))
            N = view(doc, binary, a["NORMAL"])
            ch = delta > 1e-7
            N[ch] = jacobian_normals(warp, base[ch], N[ch].copy())
            for t in prim.get("targets", []):
                # (No bufferView = an all-zero target: warp(p+0)-warp(p) stays 0.)
                if "POSITION" in t and "bufferView" in doc["accessors"][t["POSITION"]]:
                    D = view(doc, binary, t["POSITION"])
                    D[:] = warp(base + D) - W
                    acc = doc["accessors"][t["POSITION"]]
                    acc["min"], acc["max"] = D.min(0).tolist(), D.max(0).tolist()
            P[:] = W
            acc = doc["accessors"][a["POSITION"]]
            acc["min"], acc["max"] = W.min(0).tolist(), W.max(0).tolist()
    save_glb(Path(dst), doc, binary)
    print(f"{hero}: warped {moved} vertices, peak shift {peak * 1000:.1f} mm -> {dst}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--hero", choices=sorted(WARPS), required=True)
    args = ap.parse_args()
    apply(args.src, args.dst, args.hero)

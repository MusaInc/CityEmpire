"""Even out low-frequency skin tone on a photographic face albedo.

The photo projection leaves a paler, pinker strip between the cheek and the
ear (and smaller blotches around the jaw) where the photographed skin meets
the generated surround. Under daylight that reads as a vertical seam down the
side of the face. This applies a smooth, skin-only gain field (normalised
convolution: broad tone / local tone, measured on skin pixels only) so
patches a few centimetres across take the surrounding tone, while pores,
freckles, brows, lips, eyes and hair keep their exact detail.

    python tools/blender/face_tone.py assets/models/character_b.glb jules [--dry out.png]

Updates the GLB's embedded image and the extracted PNG Godot imports
(assets/models/<stem>_face_<hero>_albedo.png) together.
"""
import argparse
import io
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, label, binary_dilation, distance_transform_edt

sys.path.insert(0, str(Path(__file__).resolve().parent))
from install_hair_gltf import load_glb, save_glb  # noqa: E402


def norm_blur(x, m, sigma):
    num = gaussian_filter(x * m[..., None], (sigma, sigma, 0))
    den = gaussian_filter(m, sigma)[..., None]
    return num / np.maximum(den, 1e-4)


def even_tone(a, strength=0.7, mid=36.0, broad=None):
    luma = a @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    chroma_r = a[..., 0] / np.maximum(a[..., 1], 1e-3)
    sat = a.max(-1) - a.min(-1)
    # Skin: bright, low saturation, not lips/eyelid red, not hair/brows, not
    # the white background outside the UV islands.
    skin = (luma > 0.55) & (luma < 0.985) & (chroma_r < 1.22) & (sat < 0.30)
    # The face island = the largest connected skin region (the photo face,
    # cheeks, jaw and the strip in front of the ears).
    lab, n = label(binary_dilation(skin, iterations=2))
    sizes = np.bincount(lab.ravel())
    sizes[0] = 0
    island = lab == sizes.argmax()
    m = (skin & island).astype(np.float32)
    local = norm_blur(a, m, mid)
    if broad is None:
        # One reference tone: the photographed interior of the face (the
        # skin texels whose local tone is most typical of the island).
        lum = local[..., :] @ np.array([0.2126, 0.7152, 0.0722], np.float32)
        lo, hi = np.percentile(lum[m > 0], [25, 75])
        core = (m > 0) & (lum >= lo) & (lum <= hi)
        broad_tone = a[core].mean(0)[None, None, :]
    else:
        broad_tone = norm_blur(a, m, broad)
    gain = np.clip(broad_tone / np.maximum(local, 1e-3), 0.80, 1.20)
    # Keep the island's rim (the mesh border that meets the body skin at the
    # neck) exactly as it is, and fade the correction in over ~5 cm so the
    # face meets the neck through a gradient, never a step.
    edge = distance_transform_edt(island)
    rim = np.clip((edge - 8.0) / 52.0, 0.0, 1.0)
    rim = rim * rim * (3.0 - 2.0 * rim)
    weight = (gaussian_filter(m, 3.0) * rim)[..., None] * strength
    out = a * (1.0 + (gain - 1.0) * weight)
    return np.clip(out, 0.0, 1.0), m


def compact(doc, binary):
    """Rewrite the binary chunk with only the bytes some bufferView uses (an
    image replaced in place leaves its old payload behind otherwise)."""
    out = bytearray()
    for view in doc["bufferViews"]:
        off = view.get("byteOffset", 0)
        out.extend(b"\0" * (-len(out) % 4))
        chunk = binary[off:off + view["byteLength"]]
        view["byteOffset"] = len(out)
        out.extend(chunk)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("glb", type=Path)
    ap.add_argument("hero")
    ap.add_argument("--strength", type=float, default=0.7)
    ap.add_argument("--dry", type=Path, help="only write the corrected texture here")
    ap.add_argument("--compact-only", action="store_true", help="just drop unreferenced bytes")
    args = ap.parse_args()
    doc, binary = load_glb(args.glb)
    if args.compact_only:
        before = len(binary)
        binary = compact(doc, binary)
        save_glb(args.glb, doc, binary)
        print(f"compacted {before} -> {len(binary)} bytes")
        return
    name = f"face_{args.hero}_albedo"
    idx = next(i for i, im in enumerate(doc["images"]) if im.get("name") == name)
    view = doc["bufferViews"][doc["images"][idx]["bufferView"]]
    off = view.get("byteOffset", 0)
    src = Image.open(io.BytesIO(binary[off:off + view["byteLength"]])).convert("RGB")
    a = np.asarray(src, np.float32) / 255.0
    out, m = even_tone(a, args.strength)
    img = Image.fromarray(np.uint8(out * 255.0 + 0.5))
    print(f"{name}: skin texels {int(m.sum())}, mean |change| {np.abs(out - a)[m > 0].mean() * 255:.2f}/255, "
          f"max {np.abs(out - a).max() * 255:.0f}/255")
    if args.dry:
        img.save(args.dry)
        return
    with io.BytesIO() as buf:
        img.save(buf, format="PNG", optimize=True)
        payload = buf.getvalue()
    binary.extend(b"\0" * (-len(binary) % 4))
    view["byteOffset"], view["byteLength"] = len(binary), len(payload)
    binary.extend(payload)
    binary = compact(doc, binary)
    save_glb(args.glb, doc, binary)
    stem = args.glb.stem
    (args.glb.parent / f"{stem}_{name}.png").write_bytes(payload)


if __name__ == "__main__":
    main()

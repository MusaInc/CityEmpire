"""Install rebuilt hair meshes into a playable GLB while preserving other meshes."""
import argparse
import copy
import json
import struct
from pathlib import Path


def load_glb(path):
    raw = path.read_bytes()
    magic, version, length, json_length, kind = struct.unpack_from("<4s4I", raw)
    assert (magic, version, length, kind) == (b"glTF", 2, len(raw), 0x4E4F534A)
    binary_length, binary_kind = struct.unpack_from("<2I", raw, 20 + json_length)
    assert binary_kind == 0x004E4942
    return json.loads(raw[20:20 + json_length]), bytearray(raw[28 + json_length:28 + json_length + binary_length])


def save_glb(path, doc, binary):
    binary.extend(b"\0" * ((-len(binary)) % 4))
    doc["buffers"][0]["byteLength"] = len(binary)
    tree = json.dumps(doc, separators=(",", ":"), ensure_ascii=False).encode()
    tree += b" " * ((-len(tree)) % 4)
    header = struct.pack("<4s4I", b"glTF", 2, 28 + len(tree) + len(binary), len(tree), 0x4E4F534A)
    path.write_bytes(header + tree + struct.pack("<2I", len(binary), 0x004E4942) + binary)


def accessor_range(doc, index, stride):
    accessor = doc["accessors"][index]
    view = doc["bufferViews"][accessor["bufferView"]]
    assert view.get("byteStride", stride) == stride and not accessor.get("sparse")
    start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    return start, start + accessor["count"] * stride


def install(baseline, rebuilt, destination):
    old, binary = load_glb(baseline)
    new, incoming = load_glb(rebuilt)
    assert len(new["skins"]) == len(old["skins"]) == 1
    old_skin, new_skin = old["skins"][0], new["skins"][0]
    old_nodes = {node["name"]: i for i, node in enumerate(old["nodes"]) if "name" in node}
    joint_map = {}
    added = {}
    for i, node_index in enumerate(new_skin["joints"]):
        donor_node = new["nodes"][node_index]
        name = donor_node["name"]
        if name in old_nodes:
            joint_map[i] = old_skin["joints"].index(old_nodes[name])
            continue
        assert name.startswith("b_pony_")
        added[node_index] = len(old["nodes"])
        old["nodes"].append({k: v for k, v in donor_node.items() if k != "children"})
        joint_map[i] = len(old_skin["joints"])
        old_skin["joints"].append(added[node_index])
    for new_parent_index, parent in enumerate(new["nodes"]):
        for child in parent.get("children", []):
            if child in added:
                parent_name = parent["name"]
                parent_index = old_nodes.get(parent_name)
                if parent_index is None:
                    parent_index = added[new_parent_index]
                old["nodes"][parent_index].setdefault("children", []).append(added[child])
    if added:
        start, end = accessor_range(old, old_skin["inverseBindMatrices"], 64)
        rebuilt_start, _ = accessor_range(new, new_skin["inverseBindMatrices"], 64)
        matrices = binary[start:end]
        for i, node_index in enumerate(new_skin["joints"]):
            if node_index in added:
                offset = rebuilt_start + 64 * i
                matrices.extend(incoming[offset:offset + 64])
        binary.extend(b"\0" * ((-len(binary)) % 4))
        old["bufferViews"].append({"buffer": 0, "byteOffset": len(binary), "byteLength": len(matrices)})
        binary.extend(matrices)
        old["accessors"].append({"bufferView": len(old["bufferViews"]) - 1, "componentType": 5126,
                                 "type": "MAT4", "count": len(old_skin["joints"])})
        old_skin["inverseBindMatrices"] = len(old["accessors"]) - 1

    assert not new.get("textures"), "Hair textures are bound as separate runtime assets"
    rewritten = set()
    for mesh in new["meshes"]:
        for primitive in mesh["primitives"]:
            index = primitive["attributes"]["JOINTS_0"]
            if index in rewritten:
                continue
            rewritten.add(index)
            accessor = new["accessors"][index]
            fmt = {5121: "B", 5123: "H"}[accessor["componentType"]]
            stride = struct.calcsize("<4" + fmt)
            start, end = accessor_range(new, index, stride)
            for pos in range(start, end, stride):
                ids = struct.unpack_from("<4" + fmt, incoming, pos)
                struct.pack_into("<4" + fmt, incoming, pos, *(joint_map[i] for i in ids))

    binary.extend(b"\0" * ((-len(binary)) % 4))
    buffer_offset = len(binary)
    binary.extend(incoming)
    views, accessors, materials = (len(old[k]) for k in ("bufferViews", "accessors", "materials"))
    for source in new["bufferViews"]:
        assert source["buffer"] == 0
        old["bufferViews"].append({**source, "byteOffset": source.get("byteOffset", 0) + buffer_offset})
    for source in new["accessors"]:
        old["accessors"].append({**source, "bufferView": source["bufferView"] + views})
    old["materials"].extend(new["materials"])
    replaced = []
    for node in new["nodes"]:
        if "mesh" not in node:
            continue
        name = node["name"]
        assert name.startswith(("Hair_", "Groom_"))
        original = old["nodes"][old_nodes[name]]
        assert original["skin"] == 0
        mesh = copy.deepcopy(new["meshes"][node["mesh"]])
        for item in mesh["primitives"]:
            item["indices"] += accessors
            item["material"] += materials
            item["attributes"] = {key: value + accessors for key, value in item["attributes"].items()}
        old["meshes"][original["mesh"]] = mesh
        replaced.append(name)
    assert set(replaced) in (
        {"Groom_crop_ade"}, {"Groom_ponytail_jules", "Hair_ponytail_jules"}), replaced
    save_glb(destination, old, binary)
    print(destination, ", ".join(replaced), f"{len(added)} new joints")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("baseline", "rebuilt", "destination"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    install(args.baseline, args.rebuilt, args.destination)

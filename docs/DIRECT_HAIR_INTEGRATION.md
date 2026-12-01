# WorldState character heads

Ade’s approved swept coil crop is his default bare-head hairstyle. The groom GLB and its six textures retain the exact approved asset bytes. Fitted hats and other headwear still use the corresponding stock fits. Ade’s revised face lifts and rounds the submental shelf and softens the transition into the upper neck. The photograph supplies the beard breakup and under-chin color. The existing face ORM carries the revised roughness and beard mask.

Jules’s permanent scalp is baked into her skinned head. The bake reprojects the center part, swept strands and temples from `art/hero/sources/jules-portrait-reference.jpeg`. The photo covers the front and sides. The crown and nape use a continuation sampled from the photographed strands. The cranial correction reduces the crown, upper back and sides with a smooth taper above the existing hairline. The approved albedo and packed coverage stay identical. Hair roughness and normal detail use the existing face maps.

A small low bun and a few raised ribbons follow the swept-back flow of the scalp. The ribbons include tapered baby hairs at the hairline, temples and around the ears. Both additions are skinned to the head and use vertex colors with no additional textures. Fine strands are close-range geometry. The old wardrobe hairstyle keys are discarded when loading a saved look. Outfit and identity fields still load.

Both heads retain their original mesh topology, index buffers, UV islands, skin weights, and expression morphs. Jules’s facial and hairline vertex positions match the approved photographic head.

## Source and licence record

All review clones live under `upstream/` beside the WorldState worktree. Ade’s approved crop uses GDScript and spatial shader source. The upstream hairstyle models, sample textures and sample geometry were kept in their respective clones.

| Repository and revision | Licence | Source paths and use |
| --- | --- | --- |
| [GodotHair](https://github.com/2Retr0/GodotHair/tree/763bb304503b5f76774d9dd175217b97c6f9bca5) | MIT, Ethan Truong | Adapted the vectorized Gaussian in `assets/hair/materials/shaders/hair.gdshaderinc` into `src/player/third_party/hair_shading/direct_hair_bsdf.gdshaderinc`. The CT2Hair-derived sample meshes are CC BY-NC 4.0. The clone ran on Godot 4.5.1 after replacing the ImGui autoload UID with its scene path locally. |
| [Godot Hair Shading](https://github.com/LiveTrower/Godot-Hair-Shading/tree/3cec6da629acc780cbc7e2cfed12ebdeb1ac6332) | MIT, AlfonsoGrimaldo | Adapted the R/TT/TRT scattering in `Shaders/MarschnerBSDF.gdshaderinc` and the Fresnel/constants math in `Shaders/common.gdshaderinc` into `direct_hair_bsdf.gdshaderinc`. Ran `Scenes/HairDemo.tscn` on Godot 4.5.1 Forward+. |
| [frostbitten-hair-webgpu](https://github.com/Scthe/frostbitten-hair-webgpu/tree/4478dd129525ff7db92978178b55f760716cbd72) | MIT, Marcin Matuszczyk | `src/passes/hairShadingPass/marschner.wgsl.ts` is the antecedent credited in the Godot Hair Shading include. Its MIT notice is retained with the port. The adapted source is from the Godot port. |
| [wigglebone](https://github.com/detomon/wigglebone/tree/d45042dd05680149b4c1174771f1f666f262057d) | MIT, Simon Schoenenberger | Copied `addons/wigglebone/functions.gd`, `wiggle_rotation_properties_3d.gd`, `wiggle_rotation_modifier_3d.gd`, `icons/wiggle_rotation_modifier_3d.svg` and `icons/wiggle_rotation_properties_3d.svg` into `src/player/third_party/wigglebone/`. The modifier resets its stored direction to the current driven pose when activated or respawned. Ran the upstream rotation scene on 4.5.1 and exercised the modifier in the WorldState rig. |
| [Blender Generate Hair as Mesh](https://github.com/Greg-Aster/Blender-Generate-Hair-as-Mesh-add-on/tree/93bf88718f428839eeae4294561b0be636d38217) | MIT per README | Registered the upstream `mesh_hair_generator_v15` package in Blender 4.5.3 and ran `mesh_hair.generate` on an original sphere, producing 6,656 faces in the output object. This was an offline mesh-generation probe. The game uses fitted guide geometry authored for Ade and Jules. |
| [Hair Card Generator](https://github.com/PurgatoryMP/Hair-Card-Generator/tree/81eba808449a0bf3f138ac3bc12350f024e45837) | GPL-3.0 | Launched `main.py` and called `model/hair_style.py` and `rendering/renderer.py` through their public Python interfaces outside the game repository. The renderer internally uses `model/project.py`, `rendering/{cache,compositor,geometry,noise,rasterizer}.py` and `utils/{colors,math}.py`. The original Ade tiles contribute coverage and pigment to his card albedo. The game includes the resulting PNG pixels. |
| [strns2cards](https://github.com/kenji-tojo/strns2cards/tree/3fe23bc3062c3108562a98fd1c22bba2c415ba16) | No software licence found at this revision | Investigated the clustering, texture and mesh-fitting workflow. The implementation and dataset remain outside WorldState. Commercial integration would require permission from the rights holders. |

The full MIT texts are in `src/player/third_party` and are included by the export presets. The WorldState authoring script also reuses the fitted scalp and ribbon-building utilities in this repository's `tools/blender/reconstruct_hair.py`.

## Rebuild and review

Run the photographic bake against clean character GLBs from WorldState 0.31.1 before either head was refined.

```sh
python tools/blender/refine_photographic_heads.py /path/to/original-models . /path/to/output
```

The Python environment needs NumPy, Pillow and SciPy. Install the two output GLBs and six PNGs in `assets/models/`, then reimport them with Godot. The GLBs contain the textures and the PNG copies keep Godot's extracted image resources in sync. The tool removes Jules’s old skinned hair primitives, compacts their unused resource buffers, and builds the lightweight bun and close-range strands with `tools/blender/jules_tied_hair.py`.

```sh
godot --headless -s res://tests/run_tests.gd -- wardrobe
godot --headless -s res://tests/run_tests.gd -- test_direct_hair
godot --rendering-method mobile --resolution 520x520 --fixed-fps 30 res://tools/character_lab.tscn -- \
  /path/to/captures audit idle daylight \
  chin_underside,jaw_profile,hair_front,hair_side,hair_rear,hair_overhead,hair_three_quarter \
  /path/to/looks.json
```

The two tests exercise the production character switch, old saved looks, facial expressions and Ade’s fitted-hat fallback. Use the same looks and camera list for the indoor pass.

Jules’s 12 removed meshes accounted for 36,978 stored triangles across the legacy hairstyles. The new bun and fine strands use 4,586 triangles in total and two surfaces near the camera. The bun uses 1,628 triangles. The additional geometry loads no textures or spring joints. Compared with the experimental bob in the matched Godot 4.5.1 Mobile lab, the integrated head reduced the visible scene count from 97,937 to 78,273 triangles and from 25 to 23 draw surfaces. The lab reported texture memory falling from 110.7 to 103.5 MB. This is the Linux software Vulkan renderer’s full-viewport measurement. The newer body GLB contains the corrected 2K color and normal maps and the existing 512² packed map, with a 4 MB reduction in on-disk size relative to the stock body GLB. Physical iOS profiling requires a device runner.

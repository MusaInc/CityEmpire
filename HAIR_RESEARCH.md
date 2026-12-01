# WorldState hair reconstruction

## Scope

Ade's curly fade and Jules's sleek ponytail were rebuilt with original strand cards and textures. Ade retains the existing scalp contact mesh and its registered stubble fade underneath the new curls. The replacement scalp prototypes produced a visible seam against his baked forehead hairline in the Mobile renderer. Jules has a new fitted scalp, gathered layers, hair tie, tail core and skinned outer cards.

The updated GLBs occupy the original model slots, using their existing hairstyle names, saved-look IDs and wardrobe behavior. A binary comparison verified that every original non-target mesh record and its buffers are identical to the captured baseline. Ade's armature and skin are identical. Jules's original bind matrices and joint indices are preserved, with three joints and matrices appended beneath her head joint. Her bun, loose bun and shoulder-length options retain their existing assets.

## Reference inspection and rights

All five repositories were cloned outside the project. The references were used to evaluate methods. No third-party code, textures, models, scan data, demo content, checkpoints or runtime dependencies from the clones were copied into WorldState.

| Reference and checked revision | Source inspected and design implications | Licence and asset review |
| --- | --- | --- |
| [GodotHair](https://github.com/2Retr0/GodotHair/tree/763bb304503b5f76774d9dd175217b97c6f9bca5) | `assets/hair/materials/shaders/hair.gdshader` and `hair.gdshaderinc` separate the longitudinal and azimuthal distributions for R, TT and TRT. The shader uses per-strand direction and variation to drive roughness and tilt. WorldState uses this separation as a reference for two compact directional highlights and a low-cost backscatter approximation. | MIT source. Its CT2Hair-derived example card meshes carry CC BY-NC 4.0, per the repository's asset note. |
| [AMD TressFX](https://github.com/GPUOpen-Effects/TressFX/tree/ba0bdacdfb964e38522fda812bf23169bc5fa603) | `TressFXLighting.hlsl` evaluates tangent-dependent diffuse and two shifted specular contributions, then samples shadows. `TressFXSimulation.hlsl` performs root/global-shape integration, local shape, strand-length constraints and follower updates. `TressFXStrands.hlsl` expands curves into screen-facing geometry and the ShortCut passes resolve transparency through several render passes. The Maya exporter writes guide vertices and root UVs. These costs favor cards, local ambient occlusion and skeletal motion for two mobile characters. | MIT source. Sample assets stay separate and were excluded. |
| [BlenderGBHTool](https://github.com/GixoXYZ/BlenderGBHTool/tree/f347e7d509e2f255c10b60cfd7bbdef14326c41c) | `operators/convert_ops.py` handles surface attachment and strand conversion. `operators/hair_card_ops.py` builds bake scenes and routes dedicated compositor passes. The bundled Simple Curly Hair preset contains the GBH Curls geometry-node graph. WorldState produces editable native splines, then builds ribbons and packs analytically baked maps. | GPL-2.0-or-later per the project README. Add-on scripts and authored library assets were excluded. |
| [TressFX-Godot](https://github.com/ismailivanov/TressFX-Godot/tree/a5cc2b133370154723ce97f6dbfd3b4b9815a3fd) | `tressfx_sim.glsl` uses compute passes with skinned rest guides, length constraints and global/local shape restoration. `tressfx_sdf.glsl` implements collision against a distance field. The Blender exporter resamples guide curves and binds roots to the source skin weights. This informed WorldState's attachment and clearance checks. The add-on itself requires Godot 4.7 and lists iOS as unsupported. | MIT port and upstream source. The bundled ponytail has an AMD MIT notice and the Blender demo bust has a separate CC BY 3.0 notice. Port binaries, demonstrations and all their assets were excluded. |
| [HairDeck](https://github.com/hyz317/HairDeck/tree/2f954d5cc13185709af45dfa0940d4b9310b838c) | `hairdeck/cards/frames.py` propagates card frames along guide tangents and `mesh.py` turns curves into skinnable strips. `hairdeck/spring/sim.py` evaluates bent chains and blended skin weights on bound cards. The source informed the choice of curved layered strips and overlapping weights on a short chain. | Apache-2.0 for the project's own code and checkpoints. SAM 3, DINOv3, CHARM and other dependencies or datasets retain their own terms. All models and weights were excluded. |

## Blender to Godot

- `tools/blender/reconstruct_hair.py` casts onto the input avatar's scalp, creates original guide curves and builds curved, tapered ribbons. Ade's 354 curl guides vary handedness, diameter, phase, pitch, height and length. Density and curl size decrease toward his temple and side transitions. The short curls are single ribbons with an angled cross-section and share the existing shaded scalp backing.
- Jules uses a fitted scalp, a perimeter-to-tie groom, fine independent perimeter cards, a packed tail core and staggered outer clumps. Tail lengths and guide offsets taper independently, while roots follow the same gather. The tie is its own material.
- Each original 256 × 256 set packs sRGB albedo and opacity, a linear direction/AO/root-to-tip map, and a linear micro-normal/roughness map. Filament pigment variation is baked into the albedo. Texture margins, trilinear filtering and lossless mipmapped imports support coverage at distance.
- `tools/blender/install_hair_gltf.py` replaces the selected mesh records and remaps bone indices into the existing skin. This avoids re-exporting faces, wardrobe, blend shapes and the base rig from older Blender source files.
- `src/player/shaders/hero_hair_rebuilt.gdshader` samples three textures. Light evaluation uses a Kajiya–Kay-style tangent factor, a narrow shifted lobe, a broader warm shifted lobe and modest transmission. Godot's normal shadow/ambient path and baked AO supply depth. The material uses alpha scissor with alpha-to-coverage when MSAA is enabled. Existing Groom objects suppress fine-card shadow casting. Jules's core can still cast a shadow.
- Import-generated mesh LODs remain enabled. The card shader ramps detail coverage between 4 and 9 m, with fine pieces fading first, before an additional 10.5 m geometry visibility cutoff. The scalp and tail cores continue to carry the hairstyle.
- Jules's three tail joints use overlapping skin weights. A closed-form critically damped spring reacts to horizontal acceleration and head rotation after the character pose is set. The base is stiffer than the tip. The posed torso frame and two lower tail-bundle radii reduce bend and velocity when the bundle approaches the rear neck/shoulder envelope. This is a conservative proxy for ordinary gameplay, with the original vertex rig and appearance available to every other outfit and hairstyle.

The shader uses [Godot 4.5 spatial shader features](https://docs.godotengine.org/en/4.5/tutorials/shaders/shader_reference/spatial_shader.html). There are no new render passes, compute kernels, native libraries or changes to project-wide anti-aliasing.

## Reproduce the assets and captures

Run the Blender script with the editable Ade or Jules donor open, for example:

```sh
blender -b final-courier_b.blend -P tools/blender/reconstruct_hair.py -- jules /path/to/output
python3 tools/blender/install_hair_gltf.py /path/to/baseline/character_b.glb /path/to/output/jules_hair.glb assets/models/character_b.glb
```

For Ade, use the Ade donor, `ade`, `ade_hair.glb` and `character.glb`. Copy the matching texture PNGs to `assets/models/hero_hair/` and import in Godot 4.5.1. The Blender script also writes an editable `.blend` with curves, the existing fitted rig, the replacement meshes and packed maps.

```sh
godot --rendering-method mobile --resolution 640x640 --fixed-fps 30 res://tools/character_lab.tscn -- /path/to/portraits audit idle daylight hair_front,hair_side,hair_rear,hair_overhead,hair_three_quarter /path/to/looks.json
godot --rendering-method mobile --resolution 448x352 --fixed-fps 30 res://tools/locomotion_lab.tscn -- /path/to/frames --hair-review --scenarios=walk,sprint,turns
```

The look JSON maps outfit labels to normal wardrobe inputs. Use `"body":"b","hairstyle":"ponytail"` for Jules and `"body":"a"` for Ade. Light presets are `daylight`, `overcast`, `sunset`, `indoor` and `street_night`. Append `--hair-profile` to the portrait command for warmed viewport timings and a diagnostic layer count.

## Verification and budgets

Test environment was Godot 4.5.1 Forward Mobile, Linux/Vulkan llvmpipe. The comparison portraits are unretouched native 640 × 640 captures. Daylight has all five matched views for each character. Overcast, sunset, interior and street lighting each have two matched views per character. The gameplay recordings use the normal runtime rig with scripted walking, sprinting and sharp turns. Ade was captured at 60 FPS and Jules at 30 FPS, both at native 448 × 352. The reviewed clips show the ponytail clearing the neck and cardigan, with driven bend peaks of 1.48° walking, 2.00° sprinting and 10.35° turning. Additional daylight captures at approximately 1, 3.5 and 8.5 m exercised standard and no-MSAA modes. Some fine outer strands still alias in the no-MSAA close-ups. The wardrobe regression suite passed both tests.

| Metric | Ade before → after | Jules before → after |
| --- | ---: | ---: |
| Hair triangles before generated mesh LOD | 22,799 → 25,451 | 5,774 → 10,320 |
| Hair surfaces | 2 → 2 | 3 → 3 |
| New original map storage, RGBA8 full mip chains | 1.00 MiB | 2.00 MiB |
| Added spring joints | 0 | 3 |

The texture figures are allocation estimates from the imported map dimensions and format. The meshes use the original two or three surfaces, and existing hidden styles share their previous materials. The projected-overdraw pass counts the actual double-sided hair fragments in an isolated render. A second channel counts fragments after the material's coverage test, excluding depth rejection and per-sample MSAA. The close three-quarter results are overdraw estimates before depth rejection.

| Profile at 640 × 640 | Ade | Jules |
| --- | ---: | ---: |
| Projected layers per covered pixel, before coverage test (mean / max) | 2.21 / 15 | 5.04 / 21 |
| Projected layers per covered pixel, after coverage test (mean / max) | 2.17 / 14 | 4.73 / 16 |
| Software Vulkan viewport timing with hair hidden / shown | 314.25 / 334.32 ms | 284.14 / 301.74 ms |

The last row comes from alternating warmed hair-visible and hair-hidden blocks via [RenderingServer viewport timers](https://docs.godotengine.org/en/4.5/classes/class_renderingserver.html#class-renderingserver-method-viewport-get-measured-render-time-gpu). It measures the full viewport on a CPU Vulkan implementation, including the interaction of hair with the rest of the scene. The resulting deltas of 20.07 and 17.60 ms describe that software run.

No physical Metal device was available. Mobile rendering compatibility was exercised on Linux. Metal performance, thermal behavior, and collision across every combination of garment and gameplay pose still require device verification.

## Follow-up strand coverage and tail silhouette

The card bake now combines a continuous, tapered lock mask with the original individual filaments. This keeps small gaps inside the lock from showing as bright speckles. Fibres still separate near the sides and ends. The shader remaps opacity around the cutout threshold using the local pixel footprint for alpha-to-coverage. The no-MSAA path still uses the depth-tested cutout. Jules's solid tail core closes into the tip, and the outer card ends are grouped by their position around the tail. Texture dimensions, map count, mesh triangle counts and spring bind matrices are identical to the first pass.

Matched Godot 4.5.1 Mobile portraits at 640 × 640 show less speckling across the two crowns and the ponytail. Some fine edges remain visible at extreme close range. At the close three-quarter camera, mean alpha-covered projected layers rose from 2.17 to 2.21 for Ade and from 4.73 to 4.84 for Jules. The metric excludes depth rejection. The follow-up no-MSAA turn capture consists of 289 frames at 60 FPS. The ponytail cleared the neck and cardigan in the reviewed frames, with a peak driven bend of 10.27°. Both wardrobe regression tests passed. Device-side Metal profiling remains pending.

# WorldState 0.29.1 visual recovery

The comparison baseline is 0.27.0 at `5dad4d7`, the TestFlight branch immediately before the three engine optimisation commits. This recovery builds on `e3a68a3` and includes the compatible work from `f4b4690` and `81b0c40`.

| Regression | Cause | Recovery |
| --- | --- | --- |
| Openings and railings could change as sectors streamed in | The offline world lacked the gameplay flags for shop shells, Skyport and the landforms. The baked arrays also captured live furniture, foliage and lamp pools at the baker's settings. The blocking and staged paths could produce different chunks. | Bake only static geometry with the gameplay flags enabled. Rebuild preset- and damage-dependent data on workers. Use the same staging code for travel and blocking loads, and generate a low mesh if FarCity has yet to supply one. |
| Storefronts could vanish early or obscure interiors across a street | The 62 m cutoff moved from each shopfront fragment to one instance spanning a chunk. Shopfront MultiMeshes grew to 200 m cells and lost their own shadows. | Restore the per-fragment cutoff and 50 m shadow-casting façade cells. Keep the longer shopfront visibility range. |
| Near vegetation looked sparse and its silhouette changed during a drive | Phase 3 selected the far tree model even beside the player and enlarged the LOD cells. | Restore detailed crowns and trunks for city and Skyport trees. Use 96 m cells and a wider dither band, carrying the 3D trees to the distant impostors. |
| Building and lamp shadows were softer or missing | Phase 1 reduced atlas resolution and filtering, disabled split blending on Medium, and disabled the local Medium streetlight shadow. | Restore the baseline shadow atlas by preset, filter and split blending, and the single local streetlight shadow on Medium and High. |
| Colour and lighting differed from the previous release | The gamma approximation changed the input and output of the cinematic grade. The Low preset bypassed the default grade and atmosphere updates fell to 10 Hz. | Restore the baseline grade, including Low, and continuous weather and lighting transitions. Keep suppression of redundant night-state updates. |
| Distant reflections could drop or lag behind the player | Reflection probes moved every 120 m on the street. The water mirror used reduced distances and sampled physics occlusion as a proxy for the rendered water view. | Restore the baseline probe spacing, refresh cadence and mirror coverage. Keep live quality updates and suspend inactive probe layers. |
| Nearby traffic and characters could animate unevenly or show the wrong silhouette | Driving tightened pedestrian simulation tiers, seated animation skipped pose side effects, and the traffic buffer and ambient motion used fixed cadences. Parked cars shared one far silhouette. | Restore baseline nearby motion, class-specific parked vehicle silhouettes and the original crowd basis scaling. Keep instance-buffer caches, squared-distance checks and staggered distant culling. |
| A streamed room could leave its probe scheduled after it was detached | Staggered teardown kept a detached renderer instance alive while freeing unrelated room nodes first. | Queue the room probe for the current frame's cleanup and stagger the remaining teardown. |
| A deferred first-impact dent could use the wrong position | The asynchronous callback held a world-space impact even as the vehicle moved. | Snapshot the impact in body space and reapply it to the moving body. Retain async cache preparation and the local normal update. |

## Retained optimisation work

- Predictive streaming, staged chunk construction, atomic FarCity handoffs, shared low meshes and memory-pressure cache eviction remain in use. The static bakes now total 17.7 MiB compressed, down from 60.7 MiB reported for 0.29.0.
- Retain lookahead and the longer feature, furniture and shopfront ranges. Keep staggered teardown, queued interiors and venue preloading.
- Retain shader prewarming, the iOS Metal driver, the frame governor, save locking, reusable allocations and material caches. The performance overlay remains available for device testing.

## Verification

- The offline sector audit compared every stored array and placement to the live generator. All 69 Commercial Island and 56 Westbank sectors matched. A blocking live load recorded six bake hits and checked that a detailed mesh, low mesh and ground were present.
- The road audit produced identical results for 0.27.0 and the recovery, covering 306 Commercial Island lanes and 154 Westbank lanes plus the Skyport network. The two known shoreline channels also matched. The audit's pre-existing flags include two orphan lane starts and one Skyport approach overlap.
- The Mobile renderer captures include matched day and night CBD views. The nighttime storefront walk exercised the real controller and collision through the entry and back onto the pavement. Bridge driving crossed both deck joints under acceleration and stayed within 0.15 m below the expected road height.
- The headless driving benchmark covered 4,997 m across Skyport, Westbank and the city centre. All route legs passed, with 129 baked-sector loads and all requested chunks ready at the sample endpoints. There was a 109 ms peak during the centre leg, attributed mostly to vehicle physics.
- The full headless suite reported 141 passes and one wall-clock economy benchmark failure during concurrent rendering. The economy benchmark passed on an isolated rerun. Test logs and rendered screenshots accompany the recovery review.

## iOS preparation

Godot exported the 0.29.1 Xcode project and package with the native startup memory helper used by the TestFlight workflow. Signing and archiving require Xcode on macOS. The Linux renders use Vulkan Mobile on llvmpipe. iPhone and iPad Metal rendering, memory pressure and thermal behaviour still require a physical-device pass.

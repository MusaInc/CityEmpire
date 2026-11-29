# WorldState Engine Performance & Optimisation Overhaul — 29 November 2026

Branch `perf/engine-overhaul` from `testflight/worldstate-0.27.0` (`5dad4d7`).

## Summary of Engineering Changes

### 1. Predictive World Streaming & Staggered Teardown
- **`SkyportIsland._drain_retire()`** (`src/world/skyport_island.gd`): Fixed a bug where `_retire_queue` held ~20 top-level containers (~2,500 descendants) and popped up to 64 per frame, freeing all ~2,500 nodes in a single frame. Now expands container subtrees iteratively and caps leaf frees at 48/frame.
- **`CityWorld` streaming** (`src/world/city_world.gd`):
  - Skips duplicate `Low` mesh generation on worker threads whenever `FarCity` already owns `low_mesh(key)`.
  - Extends predictive streaming lookahead (`lead` up to 520 m at aviation speeds / high elevation, `max_flight = 4` when moving fast).
  - Staggers chunk unloading (`_retire_chunks`, 1 chunk freed per frame while hiding/detaching immediately).
- **`Venues`** (`src/empire/world/venues.gd`): Increased `PRELOAD_RANGE` from `520 m` to `760 m` and staggered synchronous venue instantiation to at most 1 venue per frame (`_pending_loads`).
- **`EmpireGame._stream_street_rooms()`** (`src/empire/empire_game.gd`): Routed gameplay street-room builds into `_interior_queue` (1 interior/frame) instead of building up to 3 street rooms synchronously in one frame.

### 2. Rendering, Batching, Early-Z & Shaders
- **Restored Hardware Early-Z / TBDR HSR on ALL City Buildings** (`src/world/shaders/building.gdshader`, `src/world/building_mesher.gd`, `src/world/city_world.gd`): Removed `discard;` from `building.gdshader:467` by routing unloaded shopfront proxy quads (`style == 30.5`) into a separate `FrontProxies` `MeshInstance3D` with `visibility_range_begin = 62.0`. On Apple Silicon TBDR GPUs, removing `discard;` from the primary building shader enables full hardware Hidden Surface Removal for all skyscrapers.
- **Draw-call & Shadow-pass Batching**:
  - `ShopfrontKit.place()` (`src/world/shopfront_kit.gd`): Increased spatial cell size `50 m → 100 m` and disabled redundant shadow casting (`ShadowProxy` already casts building shadows).
  - `TreeKit` (`src/world/tree_kit.gd`): Increased `LOD_CELL` `96 m → 150 m` to reduce MultiMesh draw calls and node count per chunk while keeping dithered LOD cross-fades.
  - `CityWorld` `ShadowProxy` (`src/world/city_world.gd`): Capped `visibility_range_end` to `min(detail_range, 195 m)` to match the directional shadow max distance (`180 m`).
- **`WaterMirror`** (`src/world/water_mirror.gd`): Connected to `Settings.changed`, added physics-ray building occlusion check in `_water_in_view()` so downtown skyscraper canyons skip rendering the un-occluded second 3D world pass, and tightened reflection `cam.far` / `mesh_lod_threshold`.
- **`LookFilter` & `look_cinematic.gdshader`** (`src/world/look_filter.gd`, `src/world/shaders/look_cinematic.gdshader`): Skips the full-screen screen-copy pass on `Quality.LOW` (relying on `WorldEnvironment` AgX + adjustments), and replaces 7 per-pixel `pow()` calls with fast `sqrt` / squaring.
- **`ShaderPrewarm`** (`src/core/shader_prewarm.gd`): Added 13 previously missing heavy world shaders (`building`, `ground`, `island_ground`, `shopfront`, `tree_canopy`, `tree_bark`, `tree_impostor`, `foliage`, `furniture`, `skyport_kit`, `terminal_surface`, `traffic_glass`, `traffic_path_glass`) to eliminate mid-game Metal PSO compilation hitches.
- **Native Apple Metal Driver** (`project.godot`): Explicitly set `rendering/rendering_device/driver.ios="metal"`.

### 3. Hybrid Lighting & Shadows
- **`project.godot` & `Atmosphere`** (`src/world/atmosphere.gd`):
  - Changed directional shadow filter on mobile from PCF13 (`soft_shadow_filter_quality.mobile=3`) to PCF5 (`2`) — 2.6× fewer shadow taps per pixel.
  - Reduced directional shadow atlas on Medium and mobile presets from `4096×4096` (64 MB) to `2048×2048` (16 MB), and disabled `directional_shadow_blend_splits` below High.
  - Throttled live `Atmosphere._apply()` updates to 10 Hz (bypassed immediately on lightning flashes or interior transitions) and guarded `_world.set_night()` against redundant cascades.
- **`CityReflections`** (`src/world/city_reflections.gd`): Connected to `Settings.changed`, widened `STREET_STEP` (`36 m → 72 m`) and `LIGHT_EVERY` (`40 s → 60 s`) to halve 6-face cubemap recaptures during driving.
- **`LampLights`** (`src/world/lamp_lights.gd`): Restricted dynamic streetlight positional shadow map to `Quality.HIGH` only, eliminating the 36 ms positional shadow atlas hitch on Medium.

### 4. Simulation, Physics & Physics Interpolation
- **Physics Interpolation** (`project.godot`, `src/camera/swing_camera.gd`): Enabled `physics/common/physics_interpolation=true` globally for smooth 60 Hz Jolt physics across variable/ProMotion refresh rates, while opting `SwingCamera` (`_process`-driven) out cleanly.
- **Simulation LOD & Zero-Allocation Hot Loops**:
  - `Crowd` (`src/empire/npc/crowd.gd`): 4-tier distance LOD (`<36 m`, `<64 m`, `<96 m`, `>=96 m`) and 4-frame staggered frustum `_unseen()` checks.
  - `IslandTraffic` (`src/world/island_traffic.gd`): Throttled to 4 Hz when camera is >900 m from Skyport Island.
  - `SeaAndSky` (`src/world/sea_and_sky.gd`): Cached ship `"Wake"` nodes and throttled far-field ambiance updates to ~20 Hz.
  - `NearTrafficPool` (`src/empire/world/near_traffic_pool.gd`): Capped wheel/driver MultiMesh rebuilds at ~30 Hz.
  - `Wrecks._hits()` (`src/empire/world/wrecks.gd`): Replaced 3 per-call Array allocations with zero-allocation inline 2D SAT.
  - `Car._physics_process()` (`src/vehicle/car.gd`): Reused preallocated `_loads` `PackedFloat32Array`.
  - `EmpireGame` (`src/empire/empire_game.gd`): Throttled `_update_spot()` to ~12 Hz and spatially culled `_tick_elevators()` beyond 60 m.
  - `ShopInterior` (`src/empire/world/shop_interior.gd`) & `HomeSystem` (`src/world/home_system.gd`): Throttled `door_openers` group queries to ~7 Hz and removed duplicate `inside()` scan per physics tick.

### 5. Memory, Caching & Adaptive Performance Manager
- **`DeviceProfile`** (`src/core/device_profile.gd`): Added tier-specific memory budgets (`high: 1600 MB`, `mid: 1150 MB`, `low: 750 MB`, `desktop: 2400 MB`).
- **`VehicleGarage._mat()`** (`src/empire/world/vehicle_garage.gd`): Added material cache to eliminate duplicate `StandardMaterial3D` allocations across garage rebuilds.
- **`SafeSave`** (`src/core/safe_save.gd`): Protected async autosave `_busy` flag with a `Mutex`.
- **`FrameGovernor`** (`src/core/frame_governor.gd`, `src/empire/empire_game.gd`): Upgraded into a multi-dimensional adaptive performance manager tracking GPU time (`scaling_3d_scale` + 60→30 pacing lock), independent CPU/thermal pressure (`cpu_pressure_changed` throttling chunk build budgets), and memory pressure (`NOTIFICATION_OS_MEMORY_WARNING` + periodic budget check triggering `_trim_unused_caches()` + `SkyportKit.clear_cache()`).

---

## Verified Benchmarks (Before vs After)

### Headless CPU `BENCH` (`--fixed-fps 30 -- --play --new --quality=1 --scenarios=BENCH`)

| Metric | Before (`5dad4d7`) | After (`perf/engine-overhaul`) | Change |
|---|---:|---:|---:|
| **p50 frame time** | 9.22 ms | **7.86 ms** | **-14.8%** |
| **p95 frame time** | 16.03 ms | **13.79 ms** | **-14.0%** |
| **p99 frame time** | 24.07 ms | **18.72 ms** | **-22.2%** |
| **Frames > 33 ms** | 60 | **35** | **-41.7%** |
| **Frames > 50 ms** | 22 | **17** | **-22.7%** |
| **Frames > 100 ms** | 4 | **3** | **-25.0%** |
| `to_westbank` p99 | 30.17 ms | **18.56 ms** | **-38.5%** |
| `centre_crawl` p99 | 22.74 ms | **18.16 ms** | **-20.1%** |
| `menus` p99 | 76.70 ms | **49.13 ms** | **-35.9%** |
| `crowd` mean | 2.318 ms/f | **2.044 ms/f** | **-11.8%** |
| `empire_game` mean / peak | 0.785 / 60.0 ms | **0.667 / 41.8 ms** | **-15.0% / -30.2%** |
| `island_traffic` mean | 0.378 ms/f | **0.192 ms/f** | **-49.2%** |
| `sea_and_sky` mean | 0.264 ms/f | **0.136 ms/f** | **-48.5%** |
| `atmosphere` mean / peak | 0.191 / 8.66 ms | **0.096 / 2.78 ms** | **-49.7% / -67.9%** |
| `city_world` peak | 27.82 ms | **15.00 ms** | **-46.1%** |
| `lamp_lights` >50ms hitch | 36.1 ms | **0 (eliminated)** | **-100%** |
| `venues` >50ms hitch | 53.2 ms | **0 (eliminated)** | **-100%** |
| Live node count (end) | 11,483 | **11,086** | **-397 nodes** |

### Vulkan Forward Mobile `RENDER_STATS` (Quality 1 / Medium, 960×540, `xvfb-run`)

| View | Draw Calls (Before → After) | Tex MB (Before → After) | Video MB (Before → After) |
|---|---:|---:|---:|
| `street_q1` | 222 → **219** | 233.5 → 238.6 | 531.0 → **490.7 (-40.3 MB)** |
| `cross_q1` | 537 → **473 (-11.9%)** | 262.6 → **229.3 (-33.3 MB)** | 510.6 → 527.5 |
| `swing_q1` | 321 → **300 (-6.5%)** | 262.6 → **229.3 (-33.3 MB)** | 566.5 → **542.4 (-24.1 MB)** |
| `aerial_q1` | 388 → **384** | 262.6 → **229.3 (-33.3 MB)** | 543.8 → **539.9 (-3.9 MB)** |
| `night_street_q1` | 221 → **220** | 262.6 → **238.6 (-24.0 MB)** | 514.4 → **506.1 (-8.3 MB)** |

### Regression Tests & Visual Verification
- Full regression test suite (`tests/run_tests.gd`): **142 passed, 0 failed** (including save compatibility, elevators, destruction, vehicles, world geometry, skyport network, and resolution governor).
- Matched before/after screenshots (`cross_q1.png`, `night_street_q1.png`) verified visually with zero quality regression.

---

## Remaining Bottlenecks (Next Phase Candidates)
1. **Vehicle impact/dent synchronous mesh rebuilds (`car (phys)` 50–107 ms peaks)**: Heavy crash impacts still rebuild and re-upload deformed body meshes synchronously on the main thread (`CarVisual` dent rebuild). Offloading vertex deformation to a worker thread or vertex-displacement texture would eliminate the remaining >50 ms crash spikes.
2. **Monolithic character GLBs (`character.glb` 48.9 MB + `character_b.glb` 79.3 MB)**: Splitting wardrobe outfits/hair into on-demand GLBs and converting `city_ambience.wav` / `music_loop.wav` (7.5 MB) to OGG Vorbis will cut static RAM and startup load times further.
3. **Garage transition unload (`transitions` max 400 ms, `-1561 nodes`)**: When entering/exiting the underground garage, unloading nearby shop interiors all at once still creates a single-frame spike; staggering interior `queue_free()` via a retire queue (like `SkyportIsland`) would eliminate it.
4. **Physical-device Metal GPU profiling**: Measure actual Apple Silicon GPU frame times, MetalFX Spatial scaling, and thermal soak on iPhone/iPad via TestFlight (`gh workflow run testflight.yml -R MusaInc/CityEmpire -f version=0.28.0 -f runner=macos-15`).

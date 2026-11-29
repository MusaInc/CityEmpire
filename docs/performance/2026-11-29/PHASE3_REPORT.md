# WorldState — Phase 2 & Phase 3 Seamless Streaming & Engine Overhaul (`0.29.0`)

Branches:
- **Original Baseline**: `testflight/worldstate-0.27.0` (`5dad4d7`)
- **Phase 1 (`0.28.0`)**: `perf/engine-overhaul` (`f4b4690`, TestFlight build triggered)
- **Phase 2**: `perf/engine-overhaul-phase2` (`81b0c40`)
- **Phase 3 (`0.29.0`)**: `perf/phase3-seamless-streaming` (instrumented TestFlight build with on-device `PerfOverlay` & 125 pre-baked world sectors)

---

## Root Causes of Physical iPad Stutter & Pop-in (0.28.0) Fixed in Phases 2 & 3

1. **Monolithic Chunk Upload Stutters on Apple Metal (`CityWorld._instantiate`)**
   - Previously, every 200 m of driving created 40+ Metal vertex/index/instance buffers, `ArrayOccluder3D`s, and Jolt Physics bodies in a single synchronous frame.
   - **Fix**: Replaced monolithic live uploads with a **4-stage time-sliced staging pipeline** (`_staging`, `upload_budget_ms = 2.2 ms` mobile / `3.0 ms` desktop) with an **atomic `FarCity` swap** — `FarCity` stays visible until Stage 3 completes, eliminating both frame spikes and disappearing geometry.
2. **Runtime Procedural World Meshing During High-Speed Driving**
   - **Fix**: Built `tools/bake_world_sectors.gd` and pre-baked all **125 static world sectors** (`69` Commercial + `56` Westbank = **60.7 MB compressed** under `assets/world/sectors/`). `CityWorld._try_load_sector()` loads pre-baked binary sector data directly on worker threads (`123/123` sector hits across 5 km `DRIVE_BENCH`).
3. **Visible Tree Switching at 82 m & Pop-in at 300 m**
   - Previously, trees switched between `world_tree_*_near.glb` (1.5–2.2 MB), `world_tree_*_far.glb` (84–325 KB) via screen-door stipple at 82 m right in front of the windshield, and 2-card impostors at 300 m.
   - **Fix**: Standardized on a **single consistent 3D tree model** (`world_tree_*_far.glb`) from `0 m` to **`460 m`** (`FADE = 28 m` handoff to impostors deep in atmospheric haze). Eliminates 82 m tree morphing/fizzling, cuts tree draw calls in half, and saves **5.6 MB** of GLB VRAM.
4. **Building / Feature / Shopfront Pop-in & U-Turn Chunk Thrashing**
   - **Fix**: Extended `detail_stream` (`detail_range + 160 m`), predictive lookahead (`lead` up to `620 m`, corridor `CHUNK * 1.45`), `feature_range` (`190 → 280 m`), `FURNITURE_RANGE` (`190 → 260 m`), `ShopfrontKit.RANGE` (`135 → 210 m`), and added an **LRU Chunk Cache** (`MAX_CACHED_CHUNKS = 8`, `0.05 ms` restore on U-turns/bridge crossings, evicted on `memory_pressure`). Widened `CityReflections.STREET_STEP` (`72 → 120 m`).
5. **Vehicle Impact & Tear-Down Stalls (Phase 2)**
   - **Fix**: Offloaded first-impact `CarVisual` dent/part/triangle cache construction to `WorkerThreadPool` (`warm_dent_cache_async`) with O(|moved|) normal recomputation; staggered `ShopInterior` & `CityWorld` chunk teardown across frames; cached `Glass.shared_box()` StyleBoxes; added speed-aware `Crowd` LOD and 20 Hz seated `CharacterRig` updates.
6. **On-Device iOS / iPadOS Performance Diagnostics (`PerfOverlay`)**
   - Added [perf_overlay.gd](../../../src/empire/ui/perf_overlay.gd) accessible directly in **Phone → Settings → Performance overlay** (works in release TestFlight builds) with live FPS + 90-frame sparkline, Metal CPU/GPU times, memory vs budget, active/cached/queued/staging world sectors, readiness %, prebaked hits, draw calls, internal 3D resolution, attributed recent stalls (>33 ms), and **one-tap JSON report export** to `user://perf_reports/` (accessible via iOS Files app).

---

## 3-Way Benchmark Comparison (Desktop Linux Headless & Vulkan Mobile)

> **Important distinction**: The CPU/frame-time numbers below are measured on the Linux workstation (headless dummy renderer, strictly isolated per run, `--fixed-fps 30 --quality=1`). Draw calls & VRAM are measured on Vulkan Forward Mobile (`llvmpipe`). **Real Apple Metal GPU timings, thermal throttling, and physical-device traversal smoothness must be verified on iPad using the instrumented `0.29.0` TestFlight build with Performance Overlay enabled.**

### Isolated Full `BENCH` (Original vs Phase 1 vs Phase 2) & Phase 3 `DRIVE_BENCH`

| Metric | Original (`5dad4d7`) | Phase 1 Isolated (`0.28.0`) | Phase 2 Isolated | Phase 3 `DRIVE_BENCH` (5 km @ 32 m/s) |
|---|---:|---:|---:|---:|
| **p50 frame time** | 9.22 ms | 8.48 ms | **7.31 ms (-20.7%)** | **6.63 ms** |
| **p95 frame time** | 16.03 ms | 14.21 ms | **12.52 ms (-21.9%)** | **11.91 ms** |
| **p99 frame time** | 24.07 ms | 19.05 ms | **17.00 ms (-29.4%)** | **18.05 ms** |
| **`centre_crawl` p99** | 22.74 ms | 18.52 ms | **15.98 ms (<16.67 ms)** | — |
| **Frames > 33 ms** | 60 | 35 | **26 (-56.7%)** | **16** |
| **Frames > 50 ms** | 22 | 17 | **11 (-50.0%)** | **6** (`to_centre`: **0**) |
| **Gameplay frames > 100 ms** | 3 | 3 | **0 (-100%)** | **0 (-100%)** |
| **`car (phys)` peak** | 97.77 ms | 115.15 ms | **49.41 ms** | **38.20 ms (-60.9%)** |
| **`city_world` peak** | 27.82 ms | 21.04 ms | 19.84 ms | **10.33 ms (-62.9%)** |
| **`crowd` mean** | 2.318 ms/f | 2.169 ms/f | **1.788 ms/f (-22.9%)** | **0.649 ms/f** (driving) |
| **`character_rig` mean** | 0.564 ms/f | 0.543 ms/f | **0.240 ms/f (-57.4%)** | **0.228 ms/f** |
| **Streaming readiness / Baked hits** | — | — | — | **100.0% / 123 hits** |

### Vulkan Forward Mobile `cross_q1.png` (Quality 1, 960×540)

| Metric | Original (`5dad4d7`) | Phase 1 (`0.28.0`) | Phase 3 (`0.29.0`, wider LODs) |
|---|---:|---:|---:|
| **Static RAM** | 589.4 MB | 576.3 MB | **538.0 MB (-51.4 MB)** |
| **Texture RAM** | 262.6 MB | 229.3 MB | **202.3 MB (-60.3 MB / -23.0%)** |
| **Video RAM** | 510.6 MB | 527.5 MB | **449.6 MB (-61.0 MB)** |

- **Regression Test Suite (`tests/run_tests.gd`)**: **142 passed, 0 failed**.

---

## Physical iPad Verification Checklist (`0.29.0` TestFlight)
1. Enable **Phone → Settings → Performance overlay**.
2. Drive at full speed across Commercial Island → Skyport Bridge → Skyport → Westbank → back to Centre.
3. Verify:
   - Trees stay consistent (zero 82 m model switch / stipple fizzle, zero 300 m pop-in).
   - Buildings/shopfronts/features stay stable with `Ready` near `100%` and `BakedHits` incrementing.
   - Check `Stalls>33ms` and `GPU ms` vs `CPU ms` in the overlay.
4. Tap **Export JSON** on the overlay and pull `perf_reports/worldstate_perf_*.json` from the iPad Files app for any further physical-device tuning.

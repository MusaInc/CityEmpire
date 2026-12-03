# WorldState (Musa Studios)

Third-person open-world business game for iPhone and iPad (landscape only).
Start with one corner shop on Westbank, run it by hand, hire staff, open
branches and a supply chain, and climb the City500 across three islands:
Commercial Island, Westbank and Skyport.

Godot 4.5.1 · GDScript · Mobile renderer · Jolt physics. Bundle id
`com.musastudios.cityempire` (the project started as "City Empire"; the
code, save migration and a few comments still use that name).

## Run

| What | Command |
| --- | --- |
| Play (title → New game / Continue) | `godot res://scenes/boot.tscn` |
| Unit tests | `godot --headless -s res://tests/run_tests.gd` |
| Scripted playthrough (46 checks) | `godot --headless -- --play --new --quality=0 --autoplay` |
| Player journeys | `godot --headless -- --play --new --quality=0 --scenarios=VD,SM,GA,CR,BZ,UI,K` |
| Rendered views | `tools/visual/shoot.sh <out> clear 14` (one rendered Godot at a time on the VPS) |

Scenario letters are listed in `src/empire/dev/scenarios.gd` (`_run`). Most
run headless; ST and the Skyport X* journeys need a renderer (xvfb).

Capture flags: `--shot=<png> --shot-at=<s>`, `--hour=H`, `--weather=clear|rain|…`,
`--at=x,z[,yaw]`, `--cam=x,y,z,lx,ly,lz`, `--tour=<file>`, `--phone-shots=<dir>`,
`--title-tour=<dir>`, `--demo=staff|commerce`, `--goto=start|firm|rival`,
`--inside`, `--roomcam[=front|shelf|back|till]`, `--drive[=m/s]`, `--touch`.

## Release

1. Bump `config/version` in `project.godot` and `application/short_version`
   in `export_presets.cfg`.
2. Commit "WorldState x.y.z", push `main` and `testflight/worldstate-x.y.z`.
3. `gh workflow run testflight.yml -R MusaInc/CityEmpire --ref testflight/worldstate-x.y.z -f version=x.y.z`
   (add `-f runner=macos-15-intel` when the arm64 queue is long).

## Layout

- `src/empire` – the game: economy (`sim`, no nodes), shops and premises
  (`world`), shop staff and customers (`npc`), phone and HUD (`ui`), dev
  harnesses (`dev`).
- `src/world` – the islands, roads, traffic, crowds, weather and lighting.
- `src/player`, `src/vehicle`, `src/camera` – the hero, cars and cameras.
- `config/empire/*.json` – products, business types, staff, events, vehicles.
- `tools/` – asset pipelines (Blender, brand, catalogue) and audits.

See `docs/STATUS.md` for what is finished and what is open, and
`docs/ARCHITECTURE.md`, `docs/COMMERCE.md`, `docs/LOADING.md` for detail.

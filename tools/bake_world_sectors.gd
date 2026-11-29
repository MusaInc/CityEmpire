extends Node
## Offline world sector baker (Phase 3 streaming overhaul):
## Pre-builds static chunk geometry (detailed buildings, features, ground,
## shopfront placements, and human collision boxes) into compressed per-sector .res files under
## res://assets/world/sectors/ so CityWorld can stream pre-baked sectors without
## procedurally meshing static city geometry during high-speed driving.
##
## Usage:
##   godot --headless --path . res://tools/bake_world_sectors.tscn

const OUT_DIR := "res://assets/world/sectors"


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	SkyportIsland.enabled = true
	Landforms.enabled = true
	var world := CityWorld.new()
	world.street_interiors_enabled = true
	add_child(world)
	if not world.is_built:
		await world.built
	var count := 0
	var bytes_total := 0
	for w: CityWorld in [world, world.mainland]:
		if w == null:
			continue
		var tag := "westbank" if (w.layout != null and w.layout.is_mainland) else "city"
		for key: Vector2i in w._all_keys:
			var res := w.generate_sector_arrays(key)
			var holder := Resource.new()
			holder.set_meta("sector_format", CityWorld.SECTOR_FORMAT)
			holder.set_meta("sector_data", res)
			var path := "%s/%s_%d_%d.res" % [OUT_DIR, tag, key.x, key.y]
			var err := ResourceSaver.save(holder, path, ResourceSaver.FLAG_COMPRESS)
			if err != OK:
				push_error("BakeSector failed for %s: %d" % [path, err])
				continue
			count += 1
			var f := FileAccess.open(path, FileAccess.READ)
			if f:
				bytes_total += f.get_length()
	var elapsed := (Time.get_ticks_msec() - t0) / 1000.0
	print("BAKE_SECTORS ok: %d sectors written (%.1f MB compressed) in %.1f s" % [count, bytes_total / 1048576.0, elapsed])
	get_tree().quit(0 if count == world._all_keys.size() + world.mainland._all_keys.size() else 1)

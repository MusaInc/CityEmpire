class_name Venues
extends Node
## Walk-in venues on Skyport Island: the car showrooms and the clothes shops
## are real rooms you walk into (assets/venues/<id>.glb, designed in
## tools/blender/build_venues.py). SkyportIsland carves each room's footprint
## out of its building (SkyportIsland.venues, set by register() before the
## island builds); this node streams the rooms in and out, gives them
## collision, lights, sliding doors, the showroom turntable, display cars you
## inspect (SkyportPlay.displays) and walk-up points that open the dealer /
## clothes screens.
##
## GLB contract: a static "Venue" mesh; moving nodes Door_L/Door_R (slide
## apart), Turntable (turns), RollerDoor; empties car_* (display cars),
## spot_* (walk-up points) and npc_* (staff positions).

## aisle: x (m, right of the door) of a clear walk from the entrance to
## mid-floor (the walk-through check follows it).
const DEFS := {
	"aviation": {"site": "aviation", "w": 74.0, "d": 42.0, "h": 10.0, "aisle": 1.8},
	"marina": {"site": "marina", "w": 27.0, "d": 46.0, "h": 8.7, "aisle": 0.0},
	"meridian": {"site": "dealer_luxury", "w": 60.0, "d": 28.0, "h": 8.5, "aisle": 0.0},
	"kestrel": {"site": "dealer_budget", "w": 40.0, "d": 20.0, "h": 6.0, "aisle": 2.2},
	"arden": {"site": "clothes_premium", "w": 24.0, "d": 16.0, "h": 5.0, "aisle": 7.0},
	"threadline": {"site": "clothes_everyday", "w": 22.0, "d": 14.0, "h": 4.6, "aisle": 2.5},
}
const SIGNS := {
	"aviation": ["SKYPORT AVIATION", "AIRCRAFT SALES", "21303a", "e4cfa0", false],
	"marina": ["SKYPORT MARINA", "BOAT SALES", "213944", "d7e9ed", false],
	"meridian": ["MERIDIAN PRESTIGE", "MOTOR CARS", "181e23", "dfc394", true],
	"kestrel": ["KESTREL MOTORS", "USED CARS", "10464a", "e7f0eb", false],
	"arden": ["MAISON ARDEN", "CLOTHING & ACCESSORIES", "352921", "f7d9a8", true],
	"threadline": ["THREADLINE", "CLOTHING", "243543", "f4f2e9", false],
	"commercial": ["SKYPORT COMMERCIALS", "VANS & WORK VEHICLES", "1c3245", "e4ebef", false],
}
## The car on the turntable (Meridian's hypercar).
const STAR := {"meridian": "stiletto"}
const FLOOR_LIFT := 0.04
const LOAD_RANGE := 260.0
const FREE_RANGE := 340.0
const REACH := 1.7
const DOOR_OPEN := 4.5

var game: EmpireGame
var rooms := {}            # id -> {node, xf, marks, doors, turntable, cars, spots, ceiling}
var _t := 0.0
var _commercial_sign: Node3D
const PRELOAD_RANGE := 760.0
var _requested := {}          # id -> threaded load requested
var _car_queue: Array = []    # [id, room, mark name, model]
var _pending_loads: Array = [] # [id, xf] queued at most 1 venue per frame
static var _finishes := {}
static var _display_shadow: ShaderMaterial


## Before the island builds: tell it which rooms to carve.
static func register() -> void:
	var out: Array = []
	for id in DEFS:
		if ResourceLoader.exists("res://assets/venues/%s.glb" % id):
			var d: Dictionary = DEFS[id].duplicate()
			d["id"] = id
			out.append(d)
	SkyportIsland.venues = out


func setup(g: EmpireGame) -> void:
	game = g


## Quitting: background loads still running are collected first (a pending
## threaded load at teardown is not something to leave behind).
func _exit_tree() -> void:
	for t in _shape_tasks:
		WorkerThreadPool.wait_for_task_completion(t)
	_shape_tasks.clear()
	for id in _requested.keys():
		if _requested[id]:
			ResourceLoader.load_threaded_get("res://assets/venues/%s.glb" % id)
	_requested.clear()


## World transform of a venue's front-centre floor point (the GLB's origin).
func venue_xf(id: String) -> Transform3D:
	var v: Dictionary = (game.skyport.plan_data.get("venues", {}) as Dictionary).get(id, {})
	if v.is_empty():
		return Transform3D()
	var o: Vector3 = v["origin"]
	# (4 cm up: the island's paving runs on under the room, flush with its
	# floor, and showed through it as dark slate tiles.)
	return Transform3D(Basis(Vector3.UP, SkyportIsland.wyaw(float(v["yaw"]))), SkyportIsland.w(o) + Vector3.UP * FLOOR_LIFT)


func has_venue(site_id: String) -> bool:
	for id in rooms:
		if DEFS[id]["site"] == site_id:
			return true
	return false


func _process(dt: float) -> void:
	if game == null or game.skyport == null:
		return
	var p := game.player.global_position
	if game.vehicle_node():
		p = game.vehicle_node().global_position
	_t -= dt
	if _t <= 0.0:
		_t = 0.5
		_update_commercial_sign(p)
		for id in (game.skyport.plan_data.get("venues", {}) as Dictionary):
			var xf := venue_xf(id)
			var d := xf.origin.distance_to(p)
			var path := "res://assets/venues/%s.glb" % id
			if d < PRELOAD_RANGE and not rooms.has(id) and not _requested.has(id):
				# (2026-11-27 engine pass) The GLB loads on a worker thread
				# well before you get there; the room is put in the world when
				# it's ready – not a 50–110 ms load on the main thread.
				_requested[id] = ResourceLoader.load_threaded_request(path) == OK
			if d < LOAD_RANGE and not rooms.has(id):
				if not _requested.get(id, false) or ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
					var already := false
					for pl: Array in _pending_loads:
						if pl[0] == id:
							already = true
							break
					if not already:
						_pending_loads.append([id, xf])
			elif d > FREE_RANGE and rooms.has(id):
				_free(id)
	# Instantiate at most one ready venue per frame so crossing multiple
	# showrooms never stacks synchronous GLB setups in a single frame.
	if not _pending_loads.is_empty():
		var next_load: Array = _pending_loads.pop_front()
		var nid: String = next_load[0]
		if not rooms.has(nid):
			_load(nid, next_load[1])
	# Display cars arrive one per frame (each is a car, its body and glass).
	if not _car_queue.is_empty():
		var job: Array = _car_queue.pop_front()
		if rooms.has(job[0]) and rooms[job[0]] == job[1]:
			_display_car(job[1], job[2], job[3])
	for id in rooms:
		_animate(rooms[id], dt, game.player.global_position)


## Load now if the hero is at / inside one (teleports, new games).
func load_near_now(p: Vector3) -> void:
	if game.skyport == null:
		return
	_sync_collide = true
	for id in (game.skyport.plan_data.get("venues", {}) as Dictionary):
		var xf := venue_xf(id)
		if xf.origin.distance_to(p) < LOAD_RANGE and not rooms.has(id):
			_load(id, xf)
	_sync_collide = false


# ---------------------------------------------------------------- building a room
func _load(id: String, xf: Transform3D) -> void:
	Prof.begin("venue_get")
	var path := "res://assets/venues/%s.glb" % id
	var ps: PackedScene
	if _requested.get(id, false):
		ps = ResourceLoader.load_threaded_get(path) as PackedScene
		_requested.erase(id)
	if ps == null:
		ps = load(path)
	Prof.end("venue_get")
	if ps == null:
		return
	Prof.begin("venue_instantiate")
	var root: Node3D = ps.instantiate()
	root.name = "Venue_" + id
	game.add_child(root)
	root.global_transform = xf
	var R := {"id": id, "node": root, "xf": xf, "marks": {}, "doors": [], "turntable": null, "cars": [], "spots": [],
		"ceiling": xf.origin.y + float(DEFS[id]["h"]) - 0.4, "door_t": 0.0}
	Prof.end("venue_instantiate")
	Prof.begin("venue_parts")
	for n in root.get_children():
		var nm := String(n.name)
		if n is MeshInstance3D:
			_fix_materials(n as MeshInstance3D)
			(n as MeshInstance3D).visibility_range_end = FREE_RANGE
		if nm == "Venue" and n is MeshInstance3D:
			_collide(root, n as MeshInstance3D)
		elif nm.begins_with("Door_"):
			var door_col := _add_door_collision(n as Node3D)
			R["doors"].append([n, (n as Node3D).position, -1.0 if nm.ends_with("L") else 1.0, door_col])
		elif nm == "Turntable":
			R["turntable"] = n
		elif not (n is MeshInstance3D):
			R["marks"][nm] = (n as Node3D).global_transform
	Prof.end("venue_parts")
	var defs: Dictionary = DEFS[id]
	var panel_width := minf(float(defs["w"]) * 0.88, 26.0)
	Prof.begin("venue_sign")
	_sign(root, id, Vector3(0, float(defs["h"]) - 0.84, 0.43), panel_width, 1.70)
	Prof.end("venue_sign")
	Prof.begin("venue_lights")
	_lights(root, id)
	Prof.end("venue_lights")
	_cars(R)
	if _sync_collide:
		_craft(R)
	else:
		_craft.call_deferred(R)
	for nm: String in R["marks"]:
		if nm.begins_with("spot_") and not nm.begins_with("spot_car_"):
			R["spots"].append([nm, (R["marks"][nm] as Transform3D).origin])
	rooms[id] = R
	_stock_perimeter.call_deferred(id, root)


## The Blender shell already has fixed displays. Only use unoccupied solid
## walls and check the whole standing aisle in the loaded physics world.
func _stock_perimeter(id: String, root: Node3D) -> void:
	await get_tree().physics_frame
	await get_tree().process_frame
	if not is_instance_valid(root) or root.is_queued_for_deletion():
		return
	var defs: Dictionary = DEFS[id]
	var width := float(defs["w"])
	var depth := float(defs["d"])
	var transform_in_room := Transform3D(Basis.IDENTITY, Vector3(-width * 0.5, 0, 0))
	var frame := root.global_transform * transform_in_room
	var blocked: Array[Rect2] = []
	for key: String in rooms[id]["marks"]:
		var mark: Transform3D = rooms[id]["marks"][key]
		var point := frame.affine_inverse() * mark.origin
		var reach := 4.0 if key.begins_with("craft_") or key.begins_with("car_") else 1.6
		blocked.append(Rect2(point.x - reach, point.z - reach, reach * 2.0, reach * 2.0))
	var clothing := id in ["arden", "threadline"]
	var bays := InteriorKit.plan(width, depth, float(defs["h"]), blocked, 4.0, 0.06,
		[not clothing, not clothing, true])
	var clear: Array[Transform3D] = []
	var body := StaticBody3D.new()
	body.collision_layer = CityWorld.HUMAN_LAYER | 1
	body.collision_mask = 0
	body.transform = transform_in_room
	var space := root.get_world_3d().direct_space_state
	for bay in bays:
		var box := InteriorKit.footprint(bay)
		var query_box := BoxShape3D.new()
		query_box.size = Vector3(1.22, box.size.y - 0.30, 1.10)
		var direction := bay.basis.z.normalized()
		var params := PhysicsShapeQueryParameters3D.new()
		params.shape = query_box
		params.collision_mask = body.collision_layer
		params.transform = frame * Transform3D(Basis(bay.basis.x.normalized(), Vector3.UP, direction),
			box.get_center() + Vector3.UP * 0.05 + direction * 0.38)
		if not space.intersect_shape(params, 1).is_empty():
			continue
		clear.append(bay)
		var fixture := CollisionShape3D.new()
		var collider := BoxShape3D.new()
		collider.size = box.size
		fixture.shape = collider
		fixture.position = box.get_center()
		body.add_child(fixture)
		if clear.size() >= (4 if clothing else 8):
			break
	if clear.is_empty():
		body.free()
		return
	body.name = "PerimeterDisplays"
	root.add_child(body)
	InteriorKit.dress(body, clear, InteriorKit.profile(id), hash(id))


func _update_commercial_sign(p: Vector3) -> void:
	var world := SkyportIsland.w(Vector3(2399, SkyportIsland.LAND_Y + 10.1, -81.2))
	if p.distance_to(world) < LOAD_RANGE and not is_instance_valid(_commercial_sign):
		_commercial_sign = Node3D.new()
		_commercial_sign.name = "SkyportCommercialsSign"
		game.add_child(_commercial_sign)
		_commercial_sign.position = world
		_commercial_sign.rotation.y = SkyportIsland.wyaw(0.0)
		_sign(_commercial_sign, "commercial", Vector3.ZERO, 34.0, 2.8)
	elif p.distance_to(world) > FREE_RANGE and is_instance_valid(_commercial_sign):
		_commercial_sign.queue_free()
		_commercial_sign = null


func _sign(root: Node3D, id: String, at: Vector3, width: float, height: float) -> void:
	var style: Array = SIGNS[id]
	var panel := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = Vector3(width, height, 0.16)
	var finish := StandardMaterial3D.new()
	finish.albedo_color = Color(String(style[2]))
	finish.metallic = 0.36
	finish.roughness = 0.4
	slab.material = finish
	panel.mesh = slab
	panel.position = at
	panel.visibility_range_end = 300.0
	root.add_child(panel)
	var font: Font = preload("res://assets/fonts/brand/PlayfairDisplay.ttf") if style[4] else preload("res://assets/fonts/brand/Oswald.ttf")
	_lettering(panel, String(style[0]), Vector3(0, height * 0.16, 0.105), font, Color(String(style[3])), height * 0.65, width * 0.91)
	_lettering(panel, String(style[1]), Vector3(0, -height * 0.26, 0.105), font, Color(String(style[3])), height * 0.24, width * 0.83)


func _lettering(root: Node3D, value: String, at: Vector3, font: Font, ink: Color, height: float, max_width: float) -> void:
	var text := Label3D.new()
	text.text = value
	text.font = font
	text.font_size = 144
	text.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	text.outline_size = 0
	text.modulate = ink
	var size := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, text.font_size)
	text.pixel_size = minf(height / float(text.font_size), max_width / maxf(size.x, 1.0))
	text.position = at
	text.visibility_range_end = 220.0
	root.add_child(text)


func _craft(room: Dictionary) -> void:
	var sid := String(DEFS[room["id"]]["site"])
	if sid not in ["aviation", "marina"]:
		return
	var root := room["node"] as Node3D
	var marks: Dictionary = room["marks"]
	for model: String in SkyportPlay.STOCK[sid]:
		var model_xf: Transform3D = marks["craft_" + model]
		var inspect_xf: Transform3D = marks["inspect_" + model]
		var cls := SkyportPlay.vclass(model)
		var spec := SkyportPlay.craft_spec(model)
		var visual := CraftModels.build(cls, model, spec)
		root.add_child(visual)
		visual.global_transform = model_xf
		room["spots"].append(["inspect_" + model, inspect_xf.origin])
		var board := Node3D.new()
		root.add_child(board)
		board.global_transform = inspect_xf
		var holder := MeshInstance3D.new()
		var slab := BoxMesh.new()
		slab.size = Vector3(1.28, 0.77, 0.13)
		var painted := StandardMaterial3D.new()
		painted.albedo_color = Color("172933")
		painted.roughness = 0.48
		slab.material = painted
		holder.mesh = slab
		holder.position = Vector3(0, 0.40, -0.32)
		board.add_child(holder)
		var model_name := String(EmpireData.vehicle_model(model)["name"]).to_upper()
		_lettering(holder, model_name, Vector3(0, 0.07, 0.08), preload("res://assets/fonts/brand/Oswald.ttf"), Color("eee3d1"), 0.22, 1.14)
		_lettering(holder, "VIEW DETAILS", Vector3(0, -0.18, 0.08), preload("res://assets/fonts/brand/Oswald.ttf"), Color("b6cad2"), 0.115, 1.12)
		# The plinth and hull stay static. Only the walk-up marker has an action.
		var sz: Vector3 = spec["size"]
		_craft_contact(root, model_xf, sz, cls)
		var body := StaticBody3D.new()
		body.collision_layer = CityWorld.HUMAN_LAYER | 1
		body.collision_mask = 0
		visual.add_child(body)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(minf(sz.x * 0.75, 4.5), sz.y * 0.60, sz.z * 0.83)
		shape.shape = box
		shape.position.y = box.size.y * 0.5
		body.add_child(shape)


func _craft_contact(root: Node3D, exhibit: Transform3D, size: Vector3, cls: String) -> void:
	if _display_shadow == null:
		_display_shadow = ShaderMaterial.new()
		_display_shadow.shader = preload("res://src/world/shaders/traffic_ao.gdshader")
		_display_shadow.set_shader_parameter("strength", 0.52)
	var shadow := MeshInstance3D.new()
	var quad := PlaneMesh.new()
	quad.size = Vector2(minf(size.x, 4.5) * 1.4, size.z * 0.97)
	shadow.mesh = quad
	shadow.material_override = _display_shadow
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shadow)
	exhibit.origin.y = root.global_position.y + 0.038
	exhibit.origin += exhibit.basis.z * (-0.4 if cls != "boat" else 0.0)
	shadow.global_transform = exhibit


func _free(id: String) -> void:
	var R: Dictionary = rooms[id]
	for key in R["cars"]:
		if game.skyport_play.displays.has(key):
			game.skyport_play.displays[key].queue_free()
			game.skyport_play.displays.erase(key)
	(R["node"] as Node).queue_free()
	rooms.erase(id)
	if rooms.is_empty() and game and game.empire:
		var keep: Array = []
		for v in game.empire.vehicles:
			var m: Dictionary = EmpireData.vehicle_model(String(v.get("model", "")))
			var b := String(m.get("body", ""))
			if b != "" and b not in keep:
				keep.append(b)
		CarVisual.trim_caches(keep)


static var _glass_mat: StandardMaterial3D
static var _tint_mat: StandardMaterial3D


## glTF transmission doesn't import: glass becomes a light alpha pane.
func _fix_materials(mi: MeshInstance3D) -> void:
	if _glass_mat == null:
		_glass_mat = StandardMaterial3D.new()
		_glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass_mat.albedo_color = Color(0.78, 0.86, 0.9, 0.16)
		_glass_mat.roughness = 0.04
		_glass_mat.metallic_specular = 0.8
		_glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_tint_mat = _glass_mat.duplicate()
		_tint_mat.albedo_color = Color(0.4, 0.46, 0.5, 0.3)
	for i in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(i)
		if m == null:
			continue
		var rn := String(m.resource_name)
		if rn.begins_with("floor_") and m is BaseMaterial3D and (m as BaseMaterial3D).roughness < 0.45:
			# (No reflection probe indoors: a mirror floor reflects the sky and
			# turns dark blue. Satin reads as polished under the room lights.)
			var fm := (m as BaseMaterial3D).duplicate() as BaseMaterial3D
			fm.roughness = 0.45
			mi.set_surface_override_material(i, fm)
		if rn in ["floor_stone", "floor_oak", "floor_polished_dark", "floor_tile", "floor_polished_light", "wall_plaster"]:
			mi.set_surface_override_material(i, _premium_finish(rn, m as StandardMaterial3D))
		match rn:
			"glass_clear":
				mi.set_surface_override_material(i, _glass_mat)
			"glass_tint":
				mi.set_surface_override_material(i, _tint_mat)


static func _premium_finish(id: String, gltf: StandardMaterial3D) -> StandardMaterial3D:
	if not _finishes.has(id):
		var finish := gltf.duplicate() as StandardMaterial3D
		var file := String({"floor_oak": "oak", "wall_plaster": "plaster"}.get(id, "terrazzo"))
		finish.albedo_texture = load("res://assets/textures/pbr/showroom_%s.jpg" % file)
		finish.albedo_color = gltf.albedo_color.lightened(0.16)
		finish.uv1_triplanar = true
		finish.uv1_scale = Vector3.ONE * (0.60 if id == "floor_oak" else 0.76)
		finish.roughness = 0.45 if id in ["floor_stone", "floor_tile"] else 0.58
		finish.metallic_specular = 0.34
		finish.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_finishes[id] = finish
	return _finishes[id]


## Walls, floor, counters and stock collide like the shops (hero + people).
func _collide(root: Node3D, mi: MeshInstance3D) -> void:
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = CityWorld.HUMAN_LAYER | 1
	body.collision_mask = 0
	root.add_child(body)
	Prof.begin("venue_collide")
	# (2026-11-27) The surfaces are read here; the faces and the shape (its
	# BVH) are built on a worker and attached when ready – this was a
	# 50–120 ms stall each time a venue streamed in, 260 m before you could
	# reach it.
	Prof.begin("venue_readback")
	var parts: Array = []
	for i in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(i)
		var nm := String(m.resource_name) if m else ""
		# Lights flush with ceilings / floors and glass doors' panes aside, everything is solid.
		if nm.begins_with("led") or nm == "screen":
			continue
		var arr := mi.mesh.surface_get_arrays(i)
		parts.append([arr[Mesh.ARRAY_VERTEX], arr[Mesh.ARRAY_INDEX]])
	Prof.end("venue_readback")
	var xf := mi.transform
	var build := func():
		var faces := PackedVector3Array()
		for pt: Array in parts:
			var vs: PackedVector3Array = pt[0]
			var ix = pt[1]
			if ix == null or (ix as PackedInt32Array).is_empty():
				faces.append_array(vs)
			else:
				var idx: PackedInt32Array = ix
				var start := faces.size()
				faces.resize(start + idx.size())
				for k in idx.size():
					faces[start + k] = vs[idx[k]]
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		return shape
	if _sync_collide:
		# (arriving inside or at the door: solid now)
		_attach_shape(body, build.call(), xf)
	else:
		_shape_tasks.append(WorkerThreadPool.add_task(func():
			_attach_shape.call_deferred(body, build.call(), xf), false, "venue collision"))
	Prof.end("venue_collide")


var _shape_tasks: Array = []
var _sync_collide := false


func _attach_shape(body: StaticBody3D, shape: ConcavePolygonShape3D, xf: Transform3D) -> void:
	_reap_shape_tasks()
	if not is_instance_valid(body):
		return
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xf
	body.add_child(cs)


func _reap_shape_tasks() -> void:
	var keep: Array = []
	for t in _shape_tasks:
		if WorkerThreadPool.is_task_completed(t):
			WorkerThreadPool.wait_for_task_completion(t)
		else:
			keep.append(t)
	_shape_tasks = keep


## Adds a solid collider to a sliding door leaf so closed doors feel physical;
## disabled smoothly once the leaves slide clear.
func _add_door_collision(door_node: Node3D) -> CollisionShape3D:
	var body := StaticBody3D.new()
	body.name = "DoorCollision"
	body.collision_layer = CityWorld.HUMAN_LAYER | 1
	body.collision_mask = 0
	door_node.add_child(body)
	var aabb := AABB(Vector3(-0.7, 0.0, -0.08), Vector3(1.4, 2.6, 0.16))
	if door_node is MeshInstance3D and (door_node as MeshInstance3D).mesh != null:
		aabb = (door_node as MeshInstance3D).mesh.get_aabb()
	else:
		for c in door_node.get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).mesh != null:
				aabb = (c as MeshInstance3D).mesh.get_aabb()
				break
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(aabb.size.x, 0.16), maxf(aabb.size.y, 2.0), maxf(aabb.size.z, 0.16))
	var cs := CollisionShape3D.new()
	cs.shape = box
	cs.position = aabb.get_center()
	body.add_child(cs)
	return cs


func _lights(root: Node3D, id: String) -> void:
	var d: Dictionary = DEFS[id]
	var W := float(d["w"])
	var D := float(d["d"])
	var H := float(d["h"])
	var nx := clampi(int(W / 14.0), 2, 4)
	var nz := clampi(int(D / 12.0), 1, 2)
	var warm := id in ["arden", "meridian", "aviation", "marina"]
	var zone := InteriorKit.add_lighting_zone(root, AABB(Vector3(-W * 0.5, 0.0, -D), Vector3(W, H, D)))
	InteriorKit.room_probe(zone, Color(1.0, 0.93, 0.84) if warm else Color(0.96, 0.98, 1.0), 0.67, 0.42)
	for i in nx:
		for k in nz:
			var o := OmniLight3D.new()
			o.position = Vector3(-W * 0.5 + W * (i + 0.5) / nx, H - 0.8, -D * (k + 0.5) / nz)
			o.light_color = Color(1.0, 0.94, 0.85) if warm else Color(0.96, 0.98, 1.0)
			InteriorKit.tune_light(o, 4.0, maxf(W / nx, D / nz) * 1.1 + 2.0)
			o.distance_fade_begin = 80.0
			o.distance_fade_length = 30.0
			root.add_child(o)


## Display cars on the car_* marks (inspect = the usual vehicle card).
func _cars(R: Dictionary) -> void:
	var id := String(R["id"])
	var sid := String(DEFS[id]["site"])
	var stock: Array = SkyportPlay.STOCK.get(sid, [])
	if stock.is_empty():
		return
	var names: Array = (R["marks"] as Dictionary).keys().filter(func(n: String) -> bool:
		return n.begins_with("car_") and n != "car_handover")
	names.sort()
	var k := 0
	for nm: String in names:
		var model := String(STAR.get(id, "")) if nm == "car_turntable" and STAR.has(id) else String(stock[k % stock.size()])
		if nm != "car_turntable":
			k += 1
		_car_queue.append([id, R, nm, model])


func _display_car(R: Dictionary, nm: String, model: String) -> void:
		var sid := String(DEFS[String(R["id"])]["site"])
		var xf: Transform3D = R["marks"][nm]
		var c := Car.new()
		c.name = "Showroom_" + model
		c.setup(game._car_spec(model), "display")
		game.add_child(c)
		var vis := CarVisual.new()
		c.add_child(vis)
		vis.setup(c)
		vis.set_showroom()
		c.visual = vis
		# Markers sit on the plinth or floor. Align the bottom of the
		# frozen suspension's tyres to that plane.
		var tyre_bottom := c.wheel_local(0).y - float(c.spec["wheel_r"])
		c.place(Transform3D(xf.basis, xf.origin - xf.basis.y * tyre_bottom))
		c.freeze = true
		c.set_meta("site", sid)
		c.set_meta("model", model)
		var key := "%s/in/%s" % [sid, nm]
		game.skyport_play.displays[key] = c
		R["cars"].append(key)
		if nm == "car_turntable":
			R["star"] = c


# ---------------------------------------------------------------- life
func _animate(R: Dictionary, dt: float, hero: Vector3) -> void:
	var xf: Transform3D = R["xf"]
	# Doors: slide apart while anyone (the hero) is near the entrance.
	var near := false
	if not (R["doors"] as Array).is_empty():
		var dc: Vector3 = xf * Vector3(((R["doors"][0][1] as Vector3).x + (R["doors"][-1][1] as Vector3).x) * 0.5, 0.0, 0.0)
		near = Vector2(dc.x - hero.x, dc.z - hero.z).length() < DOOR_OPEN and absf(dc.y - hero.y) < 3.0
	R["door_t"] = move_toward(float(R["door_t"]), 1.0 if near else 0.0, dt * 1.6)
	var e := float(R["door_t"])
	e = e * e * (3.0 - 2.0 * e)
	for dd: Array in R["doors"]:
		var n: Node3D = dd[0]
		var base: Vector3 = dd[1]
		var leaf := absf(base.x - ((R["doors"][0][1] as Vector3).x + (R["doors"][-1][1] as Vector3).x) * 0.5) * 2.0
		n.position = base + Vector3(float(dd[2]) * leaf * 0.95 * e, 0.0, 0.0)
		if dd.size() > 3 and dd[3] is CollisionShape3D and is_instance_valid(dd[3]):
			(dd[3] as CollisionShape3D).disabled = e > 0.55
	var tt: Node3D = R["turntable"]
	if tt:
		tt.rotate_y(dt * 0.18)
		var star: Car = R.get("star")
		if star and is_instance_valid(star):
			var c := tt.global_position
			var off := star.global_position - c
			var rot := Basis(Vector3.UP, dt * 0.18)
			star.global_transform = Transform3D(rot * star.global_basis, c + rot * Vector3(off.x, 0.0, off.z) + Vector3(0, off.y, 0))


## Inside a room: the ceiling height (camera + indoor walking), else INF.
func ceiling_at(p: Vector3) -> float:
	for id in rooms:
		var R: Dictionary = rooms[id]
		var q: Vector3 = (R["xf"] as Transform3D).affine_inverse() * p
		var d: Dictionary = DEFS[id]
		if absf(q.x) < float(d["w"]) * 0.5 and q.z < 0.2 and q.z > -float(d["d"]) and q.y > -1.0 and q.y < float(d["h"]):
			return float(R["ceiling"])
	return INF


## Walk-up points inside (sales desks, configurator, till, fitting rooms...):
## they open the site's own screens through SkyportPlay ("sky_site").
func spot_near(p: Vector3) -> Dictionary:
	var best := {}
	var bd := REACH
	for id in rooms:
		for s: Array in rooms[id]["spots"]:
			var q: Vector3 = s[1]
			var d := Vector2(q.x - p.x, q.z - p.z).length()
			if d < bd and absf(q.y - p.y + 0.95) < 2.0:
				bd = d
				var spot := String(s[0])
				if spot.begins_with("inspect_"):
					best = {"kind": "sky_display", "site": DEFS[id]["site"], "model": spot.trim_prefix("inspect_"), "world": q, "d": d}
				else:
					best = {"kind": "sky_site", "site": DEFS[id]["site"], "venue_spot": spot, "world": q, "d": d}
	return best


static func spot_label(spot: String) -> String:
	if spot.begins_with("spot_sales"):
		return "TALK TO SALES"
	if spot.begins_with("spot_look"):
		return "SHOP THIS LOOK"
	return {"spot_turntable": "SEE THE STAR CAR", "spot_configurator": "CONFIGURATOR", "spot_handover": "COLLECT YOUR CAR",
		"spot_till": "PAY AT THE TILL", "spot_fitting": "FITTING ROOM", "spot_shoes": "SHOES", "spot_watches": "WATCHES & JEWELLERY"
		}.get(spot, "BROWSE") as String

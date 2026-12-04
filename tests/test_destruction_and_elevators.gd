extends Node
## Automated verification for the vehicle destruction refinement pass
## and the elevator overhaul (apartments, hotels, offices, HQ, garage).


func test_detached_panels_recentered_and_internals_anchored(t) -> void:
	var host := Node3D.new()
	add_child(host)
	var spec := CarCatalog.spec("kestrel")
	var car := Car.new()
	car.setup(spec)
	host.add_child(car)
	var vis := CarVisual.new()
	car.add_child(vis)
	vis.setup(car)
	car.visual = vis
	var body_aabb := vis.body.mesh.get_aabb()

	# Detach front bumper, hood, and left door.
	CarVisual._debris.clear()
	vis.detach("bumper_f", car.global_position + Vector3(0, 0.4, -2.0), Vector3.FORWARD)
	vis.detach("hood", car.global_position + Vector3(0, 0.9, -1.5), Vector3.UP)
	vis.detach("door_l", car.global_position + Vector3(-0.9, 0.7, 0.0), Vector3.LEFT)

	# 1. No legacy floating Frame_* ghost shells; solid Internals_* anchored inside body AABB.
	var has_old_frame := false
	var internals_count := 0
	for ch in vis.get_children():
		if String(ch.name).begins_with("Frame_"):
			has_old_frame = true
		if String(ch.name).begins_with("Internals_"):
			internals_count += 1
			for sub in ch.get_children():
				if sub is MeshInstance3D:
					var iaabb := (sub as MeshInstance3D).mesh.get_aabb()
					var expanded := body_aabb.grow(0.15)
					t.check(expanded.encloses(iaabb), "%s fits inside vehicle chassis bounds" % ch.name)
	t.check(not has_old_frame, "no floating normal-offset Frame_* ghost shells")
	t.check(internals_count == 3, "exposed internal components spawned for all 3 detached parts (%d)" % internals_count)

	# 2. Detaching left door shattered left side glass so no floating window remains.
	t.check(float(car.glass.get("left", 0.0)) >= 1.0, "left door detachment shatters left window glass")

	# 3. Every detached debris RigidBody3D has a recentered mesh (pivot at true centroid) and tight collider.
	t.check(CarVisual._debris.size() == 3, "3 detached debris panels spawned (%d)" % CarVisual._debris.size())
	for d: Dictionary in CarVisual._debris:
		var rb := d["body"] as RigidBody3D
		t.check(rb != null and is_instance_valid(rb), "debris body is valid")
		var mi: MeshInstance3D = null
		var cs: CollisionShape3D = null
		for ch in rb.get_children():
			if ch is MeshInstance3D:
				mi = ch
			elif ch is CollisionShape3D:
				cs = ch
		t.check(mi != null and cs != null, "debris has mesh and collider")
		if mi and mi.mesh:
			var c := mi.mesh.get_aabb().get_center()
			t.check(c.length() < 0.06, "%s mesh is recentered at centroid (offset %.3f)" % [rb.name, c.length()])
		if cs and cs.shape is BoxShape3D:
			var bsz := (cs.shape as BoxShape3D).size
			t.check(bsz.x > 0.05 and bsz.y > 0.05 and bsz.z > 0.05, "%s collider has valid extents" % rb.name)

	# 4. Settled debris freezes to 0 physics CPU.
	for d: Dictionary in CarVisual._debris:
		var rb := d["body"] as RigidBody3D
		rb.linear_velocity = Vector3.ZERO
		rb.angular_velocity = Vector3.ZERO
	CarVisual._debris_frame = -1
	CarVisual._tick_debris(0.7, null)
	var all_frozen := true
	for d: Dictionary in CarVisual._debris:
		var rb := d["body"] as RigidBody3D
		if not rb.freeze or rb.collision_layer != 0:
			all_frozen = false
	t.check(all_frozen, "settled debris panels freeze and disable collision to save iOS physics CPU")

	# Clean up debris and host.
	for d: Dictionary in CarVisual._debris:
		if is_instance_valid(d["body"]):
			(d["body"] as Node).queue_free()
	CarVisual._debris.clear()
	host.queue_free()
	await get_tree().process_frame


func test_crumpling_stiffness_and_normal_recompute(t) -> void:
	var host := Node3D.new()
	add_child(host)
	var spec := CarCatalog.spec("kestrel")
	var car := Car.new()
	car.setup(spec)
	host.add_child(car)
	var vis := CarVisual.new()
	car.add_child(vis)
	vis.setup(car)
	car.visual = vis

	# Heavy frontal dent near nose/windscreen.
	vis._dent_local(Vector3(0.0, 0.75, -1.8), Vector3(0.0, 0.0, 1.0), 0.25, 1.3)
	var max_glass_disp := 0.0
	var max_paint_disp := 0.0
	for s in vis._arrays.size():
		var kind: String = vis._surf_kinds[s]
		var v: PackedVector3Array = vis._arrays[s][Mesh.ARRAY_VERTEX]
		var r: PackedVector3Array = vis._rest[s]
		for i in v.size():
			var d := v[i].distance_to(r[i])
			if kind in ["glass", "glass_clear"]:
				max_glass_disp = maxf(max_glass_disp, d)
			elif kind == "paint":
				max_paint_disp = maxf(max_paint_disp, d)
	t.check(max_paint_disp > 0.04 and max_paint_disp <= 0.281, "paint panel crumpled realistically (%.3f m)" % max_paint_disp)
	t.check(max_glass_disp <= 0.056, "brittle glass resisted taffy stretching (%.3f m)" % max_glass_disp)
	host.queue_free()
	await get_tree().process_frame


func test_elevators_across_building_styles_and_garage(t) -> void:
	var host := Node3D.new()
	add_child(host)
	for style in ["hotel", "office", "hq"]:
		var el := ApartmentElevator.build_commercial_stop(style, "u_" + style, style.to_upper() + " TOWER", "F12")
		host.add_child(el)
		t.check(el.commercial_stop and el.building_style == style, "%s commercial elevator initialized" % style)
		t.check(el._cabin != null and el._cabin.get_node_or_null("CabinMirror") != null, "%s cabin has reflective mirror" % style)
		t.check(el._cabin.get_node_or_null("CabinMetal") != null and el._cabin.get_node_or_null("CabinWood") != null, "%s cabin has distinct metallic & wood PBR layers" % style)
		t.check(el._btn_top_mat != null and el._btn_g_mat != null and el._btn_gar_mat != null, "%s cabin has full COP floor buttons" % style)
		t.check(el.is_inside_cabin(el.safe_cabin_world()), "%s safe_cabin_world is inside cabin bounds" % style)

	# Garage stop matching hotel style + sealed arrival sequence.
	var gl := ApartmentElevator.build_garage_stop(3, VehicleGarage.BAY_LEVEL, "hotel")
	host.add_child(gl)
	t.check(gl.garage_stop and gl.building_style == "hotel", "garage lift matches source building style")
	gl.arrive_sealed(false, VehicleGarage.BAY_LEVEL)
	t.check(gl.state == "arriving" and gl._g_door_open == 0.0, "garage lift arrives sealed before opening")
	t.check(gl.is_inside_cabin(gl.safe_cabin_world()), "garage safe_cabin_world is inside cabin bounds")

	host.queue_free()
	await get_tree().process_frame


func test_garage_repairs_the_owned_collection(t) -> void:
	var game := EmpireGame.new()
	game.empire = Empire.new()
	game.empire.vehicles.clear()
	var live := {"id": "owned", "model": "kestrel", "condition": 0.3}
	var away := {"id": "hire", "model": "kestrel", "condition": 0.4,
		"hire": true, "damage": {"engine": 0.3}, "dent_state": {"hits": [1]}}
	var borrowed := {"id": "loan", "model": "kestrel", "condition": 0.5, "test": true}
	game.empire.vehicles.append_array([live, away, borrowed])
	var car := Car.new()
	car.setup(CarCatalog.spec("kestrel"))
	add_child(car)
	var visual := CarVisual.new()
	car.add_child(visual)
	car.visual = visual
	visual.setup(car)
	car.engine = 0.25
	car.glass["front"] = 1.0
	car.parts["door_l"] = 0.0
	visual.apply_visual_state({"dents": [[0.0, 0.75, -1.8, 0.0, 0.0, 1.0, 0.25, 1.3]], "lost": ["door_l"]})
	car.nitro_amount = 0.2
	t.check(visual._deformed, "the damaged car starts with deformed bodywork")
	game.cars["owned"] = car
	var garage := VehicleGarage.new()
	garage.game = game
	t.check(garage._repair_collection().size() == 1, "only the live owned car gets a parking bay")
	t.check(car.engine == 1.0 and car.glass["front"] == 0.0 and car.parts["door_l"] == 1.0,
		"garage repairs engine, smashed glass and detached parts")
	t.check(live["condition"] == 1.0 and live["damage"]["engine"] == 1.0
		and live["dent_state"]["dents"].is_empty() and live["dent_state"]["lost"].is_empty()
		and not visual._deformed, "garage clears dents and updates the save record")
	t.near(car.nitro_amount, 0.2, 0.001, "repairs preserve the car's nitro charge")
	t.check(away["condition"] == 1.0 and not away.has("damage") and not away.has("dent_state") and away["hire"],
		"a car out on hire is repaired in its save record")
	t.check(borrowed["condition"] == 0.5, "test cars are outside the collection")
	garage.free()
	game.free()
	car.queue_free()
	await get_tree().process_frame


func test_sealed_elevator_keeps_the_camera_and_rendered_geometry_inside(t) -> void:
	var el := ApartmentElevator.build_garage_stop(1, VehicleGarage.BAY_LEVEL, "apartment")
	add_child(el)
	el.rotation.y = 1.2
	el.position = Vector3(8, 12, 14)
	var player := Player.new()
	add_child(player)
	player.set_physics_process(false)
	var camera := SwingCamera.new()
	add_child(camera)
	camera.set_process(false)
	camera.set_target(player)
	camera.elevator = el
	var world_mask := camera.cam.cull_mask
	el.arrive_sealed(false, VehicleGarage.BAY_LEVEL)
	player.respawn(el.safe_cabin_world())
	camera.snap()
	for y in [12.0, 9.0, 6.0]:
		el.position.y = y
		player.global_position = el.safe_cabin_world()
		player.s.position = player.global_position
		camera._process(1.0 / 60.0)
		t.check(el.clamp_cabin_camera(camera.global_position).is_equal_approx(camera.global_position),
			"the lens stays in the car as it travels")
		t.check(camera.cam.cull_mask == (ApartmentElevator.CABIN_RENDER_LAYER | CharacterRig.HERO_LIGHT_LAYER),
			"tower slabs and floors are outside the sealed camera's visible layers")
	for mesh: GeometryInstance3D in el._cabin.find_children("*", "GeometryInstance3D", true, false):
		t.check(mesh.layers & ApartmentElevator.CABIN_RENDER_LAYER != 0, "%s is visible inside the sealed cabin" % mesh.name)
	el._g_door_open = 0.5
	el.state = "opening"
	camera._process(1.0 / 60.0)
	t.check(camera.cam.cull_mask == world_mask, "the arrival lobby is visible as soon as the doors open")
	camera.queue_free()
	player.queue_free()
	el.queue_free()
	await get_tree().process_frame


func test_apartment_floor_finish_leaves_the_lift_core_open(t) -> void:
	var room := HomeInteriors.new()
	room.W = 9.0
	room.D = 12.0
	room._core = Rect2(3.0, 8.0, 3.5, 4.3)
	var arr := room._floor_mesh().surface_get_arrays(0)
	var vertices: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var cut := Rect2(0, 0, room.W, room.D).intersection(room._core.grow(-0.10))
	var area := 0.0
	for i in range(0, vertices.size(), 3):
		var a := vertices[i]
		var b := vertices[i + 1]
		var c := vertices[i + 2]
		var cross := (b - a).cross(c - a)
		area += cross.length() * 0.5
		t.check(cross.y < 0.0, "floor triangles face the room")
		var point := (a + b + c) / 3.0
		t.check(not cut.has_point(Vector2(point.x, -point.z)), "the floor finish stays outside the lift core")
	for i in vertices.size():
		var vertex := vertices[i]
		t.check(uvs[i].is_equal_approx(Vector2(vertex.x / room.W, 1.0 + vertex.z / room.D)),
			"the finish uses the same UV grid on every side of the hall")
	t.near(area, room.W * room.D - cut.get_area(), 0.001, "the finish covers the rest of the apartment floor")

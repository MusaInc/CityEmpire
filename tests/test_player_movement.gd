extends RefCounted
## Exercise the capsule and ordinary on-foot steering at the fixed physics rate.

class Walk:
	extends RefCounted
	var human_steer := true
	var move := Vector3.ZERO

	func drive(_player, _dt: float) -> Dictionary:
		return {"move": move, "aim": Vector3.RIGHT, "jump": false}


func test_early_touchdown_keeps_the_foot_planted(t) -> void:
	var gait := Gait.new()
	gait.everyday = true
	var ground := func(at: Vector3) -> Dictionary:
		return {"position": Vector3(at.x, 0.0, at.z), "normal": Vector3.UP}
	var hips := {"l": Vector3(-0.09, 0.88, 0.0), "r": Vector3(0.09, 0.88, 0.0)}
	var ankles := {"l": Vector3(-0.06, 0.05, 0.02), "r": Vector3(0.06, 0.05, 0.0)}
	var travel := Vector3.FORWARD * 1.4
	gait.begin(ankles, Vector3.FORWARD, ground, travel)
	gait.phase = 0.78
	var foot: Gait.Foot = gait.feet["l"]
	foot.planted = false
	foot.from = ankles["l"]
	foot.from_heading = Vector3.FORWARD
	foot.last_u = gait.phase
	foot.rush = 0.016
	# Late in its swing (a rush comes with a stop or a wrap, not at lift-off:
	# a swing that has only just left the ground still needs real time to
	# travel – the gait never jumps a foot 30 cm in one frame).
	foot.w = 0.9
	gait.update(1.0 / 60.0, travel, Vector3.FORWARD, Vector3.ZERO, hips, ground, 0.017)
	t.check(foot.planted, "a rushed step makes contact early")
	var contact := foot.pos
	for frame in 15:
		var centre := travel * ((frame + 1) / 60.0)
		var moved_hips := {"l": hips["l"] + centre, "r": hips["r"] + centre}
		gait.update(1.0 / 60.0, travel, Vector3.FORWARD, centre, moved_hips, ground, 0.017)
		if not foot.planted:
			break
	t.check(foot.planted and foot.pos.is_equal_approx(contact), "early contact stays locked as the clock wraps")


func test_turning_step_stays_on_its_side_of_the_landing_track(t) -> void:
	var gait := Gait.new()
	gait.everyday = true
	var ground := func(at: Vector3) -> Dictionary:
		return {"position": Vector3(at.x, 0.0, at.z), "normal": Vector3.UP}
	var hips := {"l": Vector3(-0.09, 0.88, 0.0), "r": Vector3(0.09, 0.88, 0.0)}
	var ankles := {"l": Vector3(-0.06, 0.05, 0.02), "r": Vector3(0.06, 0.05, 0.0)}
	var travel := Vector3(1.35, 0.0, -0.5)
	gait.begin(ankles, Vector3.FORWARD, ground, travel)
	gait.phase = 0.74
	var left: Gait.Foot = gait.feet["l"]
	left.planted = false
	left.from = ankles["l"]
	left.from_heading = Vector3.FORWARD
	left.last_u = gait.phase
	gait.update(1.0 / 60.0, travel, Vector3.FORWARD, Vector3.ZERO, hips, ground, 0.017)
	# At this point in the turn the projected landing heading is about 38° right.
	var landing_right := Vector3(0.79, 0.0, 0.61)
	t.check(left.target_valid and left.target.dot(landing_right) < -0.035,
		"the left foot keeps its lane while the capsule is travelling right")



func test_jules_pivots_around_her_planted_contact(t) -> void:
	var gait := Gait.new()
	gait.everyday = true
	gait.body_type = "b"
	for direction in [-1.0, 1.0]:
		var foot := Gait.Foot.new("l")
		foot.pos = Vector3(2.0, Gait.ANKLE_H, 1.0)
		var heading := foot.heading
		var facing := heading.rotated(Vector3.UP, 1.65 * direction)
		if direction < 0:
			foot.heel = 0.18
		else:
			foot.toe = 0.23
		var offset := -Gait.HEEL if foot.heel > 0 else Gait.BALL
		var contact := foot.pos + heading * offset
		gait._pivot(foot, facing, 1.0 / 60.0)
		var rotation := heading.signed_angle_to(foot.heading, Vector3.UP)
		# 1.65 rad is past the ankle/hip twist range: the shoe catches up on
		# its heel or ball briskly but smoothly (≤ 5 rad/s) instead of being
		# left behind for the rig to spin flat under the shin.
		t.check(rotation * direction > 0.0 and absf(rotation) <= 5.0 / 60.0 + 1e-4, "a sharp turn rotates the shoe smoothly toward the new heading")
		t.check((foot.pos + foot.heading * offset).is_equal_approx(contact), "the heel or ball stays fixed during a planted pivot")
		# Inside the twist range the shoe keeps the gentle loaded-pivot pace.
		var calm := Gait.Foot.new("l")
		calm.pos = foot.pos
		calm.toe = 0.23
		var calm_heading := calm.heading
		gait._pivot(calm, calm_heading.rotated(Vector3.UP, 0.6 * direction), 1.0 / 60.0)
		t.check(absf(calm_heading.signed_angle_to(calm.heading, Vector3.UP)) < 0.04, "within the twist range the shoe pivots gently")

func test_slow_stairs_keep_the_stride(t) -> void:
	var tree: SceneTree = t
	var stage := Node3D.new()
	tree.root.add_child(stage)
	PrototypeWorld.add_box(stage, Vector3(0, -0.5, 0), Vector3(32, 1, 8), Color.GRAY, false)
	for i in 8:
		var height := (i + 1) * 0.165
		PrototypeWorld.add_box(stage, Vector3(i * 0.34, height * 0.5, 0), Vector3(0.34, height, 3), Color.GRAY, false)
		PrototypeWorld.add_box(stage, Vector3(6.0 - i * 0.34, height * 0.5, 0), Vector3(0.34, height, 3), Color.GRAY, false)
	PrototypeWorld.add_box(stage, Vector3(3, 0.66, 0), Vector3(1, 1.32, 3), Color.GRAY, false)
	var player := Player.new()
	player.everyday = true
	player.swing_enabled = false
	player.params = preload("res://config/empire_params.tres")
	var walk := Walk.new()
	player.bot = walk
	stage.add_child(player)
	player.respawn(Vector3(-1.90, 0.92, 0.4))
	for i in 24:
		await tree.physics_frame
	var rises: Array[float] = []
	player.stepped_up.connect(func(height: float): rises.append(height))
	walk.move = Vector3.RIGHT * 0.42
	var top := player.position.y
	var largest_advance := 0.0
	for i in 430:
		var before := player.position
		await tree.physics_frame
		top = maxf(top, player.position.y)
		largest_advance = maxf(largest_advance, player.position.x - before.x)
	t.check(top > 2.15 and rises.size() == 8, "the capsule clears each riser once at a walk")
	t.check(player.position.x > 6.4 and player.is_on_floor(), "the same stride returns to the ground on the far side")
	t.check(largest_advance < 0.07, "stair clearance never adds a forward jump")
	stage.queue_free()
	await tree.process_frame


func test_sharp_turns_keep_both_ankles_on_their_own_side(t) -> void:
	var tree: SceneTree = t
	var stage := Node3D.new()
	tree.root.add_child(stage)
	PrototypeWorld.add_box(stage, Vector3(0, -0.5, 0), Vector3(60, 1, 60), Color.GRAY, false)
	var player := Player.new()
	player.everyday = true
	player.swing_enabled = false
	player.params = preload("res://config/empire_params.tres")
	var driver := Walk.new()
	player.bot = driver
	stage.add_child(player)
	var rig := CharacterRig.new()
	player.add_child(rig)
	rig.set_player(player)
	for body in ["a", "b"]:
		rig.apply_look(HeroLook.build({"body": body}))
		driver.move = Vector3.ZERO
		player.respawn(Vector3(-5.0, 0.92, 0.0))
		for frame in 20:
			await tree.physics_frame

		var narrowest := INF
		var knee_twist := 0.0
		for frame in 246:
			match frame:
				0: driver.move = Vector3.RIGHT * 0.62
				66: driver.move = Vector3.FORWARD * 0.62
				126: driver.move = Vector3.BACK * 0.70
				201: driver.move = Vector3.LEFT * 0.64
			await tree.physics_frame
			await rig.posed
			var right_hip := (rig.bones["thigh_r"] as Node3D).global_position
			var left_hip := (rig.bones["thigh_l"] as Node3D).global_position
			var pelvis_right := Vector2(right_hip.x - left_hip.x, right_hip.z - left_hip.z).normalized()
			var right_ankle := (rig.bones["foot_r"] as Node3D).global_position
			var left_ankle := (rig.bones["foot_l"] as Node3D).global_position
			var ankle_span := Vector2(right_ankle.x - left_ankle.x, right_ankle.z - left_ankle.z)
			narrowest = minf(narrowest, ankle_span.dot(pelvis_right))
			for side in ["l", "r"]:
				var shin := rig.bones["shin_" + side] as Node3D
				knee_twist = maxf(knee_twist, absf(shin.rotation.y))
		t.check(narrowest > 0.025, "%s keeps each ankle in its lane through 90° and 180° cuts (%.3f m)" % [body, narrowest])
		t.check(knee_twist < 0.10, "%s knees flex about their hinge through the turns" % body)
		t.check(rig._facing.dot(Vector3.LEFT) > 0.90, "%s finishes aligned with the final movement direction" % body)
	stage.queue_free()
	await tree.process_frame


func test_overdue_swing_never_jumps_to_its_landing(t) -> void:
	# A hard cut can release a support foot just as the gait clock wraps
	# (touchdown "overdue"). The swing must still travel at a human pace:
	# before the fix the ankle reached its landing spot ~1 m away in one frame.
	var gait := Gait.new()
	gait.everyday = true
	var ground := func(at: Vector3) -> Dictionary:
		return {"position": Vector3(at.x, 0.0, at.z), "normal": Vector3.UP}
	var hips := {"l": Vector3(-0.09, 0.88, 0.0), "r": Vector3(0.09, 0.88, 0.0)}
	var ankles := {"l": Vector3(-0.06, 0.05, 0.45), "r": Vector3(0.06, 0.05, 0.0)}
	var travel := Vector3.FORWARD * 2.2
	gait.begin(ankles, Vector3.FORWARD, ground, travel)
	gait.phase = 0.97
	var foot: Gait.Foot = gait.feet["l"]
	foot.planted = false
	foot.from = ankles["l"]
	foot.from_heading = Vector3.FORWARD
	foot.last_u = 0.99
	foot.due = true
	var worst := 0.0
	var prev := foot.from
	for frame in 20:
		var centre := travel * ((frame + 1) / 30.0)
		var moved := {"l": hips["l"] + centre, "r": hips["r"] + centre}
		gait.update(1.0 / 30.0, travel, Vector3.FORWARD, centre, moved, ground, 0.017)
		var step := Vector2(foot.cur.x - prev.x, foot.cur.z - prev.z).length()
		worst = maxf(worst, step)
		prev = foot.cur
	t.check(worst < 0.35, "an overdue swing moves at most ~10 m/s for one frame at 30 fps (worst %.2f m)" % worst)

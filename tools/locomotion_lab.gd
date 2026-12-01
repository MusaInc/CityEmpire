extends Node
## WorldState Locomotion Lab: captures gameplay-faithful everyday locomotion
## videos, contact sheets, and biomechanical metrics for both Ade and Jules
## across flat ground, slopes, stairs, kerbs, turns, starts/stops, circles,
## and indoor spaces.
##
## Usage:
##   xvfb-run -a -s "-screen 0 1280x720x24 -nolisten tcp" godot --rendering-method mobile \
##     --resolution 640x480 --fixed-fps 30 res://tools/locomotion_lab.tscn -- \
##     <out_dir> [--body=a|b|both] [--scenarios=walk,sprint,...] [--metrics-only] [--hair-review] [--no-msaa]

const MotionAudit := preload("res://tools/motion_audit_core.gd")

const ALL_SCENARIOS := [
	"idle", "slow_walk", "walk", "jog", "sprint",
	"start_stop", "turns", "circles", "slope", "stairs", "indoor"
]

var player: Player
var rig: CharacterRig
var cam: Camera3D
var out_dir := ""
var metrics_only := false
var hair_review := false
var trace := false
var time_rig := false  # drive CharacterRig._process by hand and time each call
var _cam_off := Vector3(0.0, 0.25, 3.6)
var _cam_pos := Vector3.ZERO
var _cam_lerp := 0.28
var _look_y := 0.05

@onready var root := get_tree().root


class ScriptDriver:
	extends RefCounted
	var move := Vector3.ZERO
	var jump := false
	var human_steer := true

	func drive(_p, _dt) -> Dictionary:
		var j := jump
		jump = false
		return {"move": move, "aim": Vector3.FORWARD, "grapple": false, "reel": 0.0, "jump": j}


func _ready() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	if "--no-msaa" in args:
		root.msaa_3d = Viewport.MSAA_DISABLED
	out_dir = args[0] if args.size() > 0 else "/tmp/ws_locomotion_lab"
	var body_arg := "both"
	var scenarios: Array = ALL_SCENARIOS.duplicate()
	for a in args.slice(1):
		if a.begins_with("--body="):
			body_arg = a.substr(7)
		elif a.begins_with("--scenarios="):
			scenarios = Array(a.substr(12).split(","))
		elif a == "--hair-review":
			hair_review = true
		elif a == "--metrics-only":
			metrics_only = true
		elif a == "--time-rig":
			time_rig = true
		elif a == "--trace":
			trace = true

	DirAccess.make_dir_recursive_absolute(out_dir)
	_build_stage()
	await get_tree().physics_frame

	var bodies: Array = ["a", "b"] if body_arg == "both" else [body_arg]
	var report := {}
	for body in bodies:
		var label := "ade" if body == "a" else "jules"
		_apply_hero(body)
		await get_tree().process_frame
		await get_tree().process_frame
		report[label] = {}
		for sc in scenarios:
			var r: Dictionary = await _run_scenario(label, sc)
			report[label][sc] = r
			print("LOCO %-5s %-16s | slide avg %.3f max %.2f | snap %4.0f pops %3d | sink %.3f float %.3f | joints %2d | bob %.1fmm" % [
				label, sc, r["slide_avg"], r["slide"], r["snap"], r["pops"],
				r["sink"], r["float"], r["joint_bad"], r["bob_mm"]])

	var f := FileAccess.open(out_dir + "/metrics.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("LOCOMOTION_LAB_DONE %s" % out_dir)
	get_tree().quit()


func _build_stage() -> void:
	var atmo := Atmosphere.new()
	root.add_child(atmo)
	var stage := Node3D.new()
	root.add_child(stage)

	# Flat ground with subtle checker strips so foot-locking / skating is visually unmistakable.
	PrototypeWorld.add_box(stage, Vector3(0, -0.5, 0), Vector3(400, 1, 400), Color(0.42, 0.44, 0.47), false, true)
	for i in range(-30, 31):
		var col := Color(0.32, 0.34, 0.37) if (i % 2 == 0) else Color(0.50, 0.52, 0.55)
		PrototypeWorld.add_box(stage, Vector3(i * 1.0, -0.04, 0.0), Vector3(0.08, 0.085, 80.0), col, false, true)
		PrototypeWorld.add_box(stage, Vector3(0.0, -0.04, i * 1.0), Vector3(80.0, 0.085, 0.08), col, false, true)

	# Sloped street ramp at z = 25 (12 deg up, flat plateau, 12 deg down).
	var slope_len := 10.0
	var slope_ang := deg_to_rad(12.0)
	var rise := slope_len * sin(slope_ang)
	var run := slope_len * cos(slope_ang)
	_add_ramp(stage, Vector3(-6.0 + run * 0.5, rise * 0.5 - 0.1, 25.0), Vector3(slope_len, 0.2, 5.0), slope_ang, Color(0.48, 0.46, 0.43))
	PrototypeWorld.add_box(stage, Vector3(-6.0 + run + 2.5, rise - 0.1, 25.0), Vector3(5.0, 0.2, 5.0), Color(0.48, 0.46, 0.43), false, true)
	_add_ramp(stage, Vector3(-6.0 + run + 5.0 + run * 0.5, rise * 0.5 - 0.1, 25.0), Vector3(slope_len, 0.2, 5.0), -slope_ang, Color(0.48, 0.46, 0.43))

	# Realistic stairs at z = 45: 8 risers of 0.17m height, 0.34m tread, plateau, then 8 steps down.
	var sx := -8.0
	for i in 8:
		var h := 0.17 * (i + 1)
		PrototypeWorld.add_box(stage, Vector3(sx + i * 0.34, h * 0.5, 45.0), Vector3(0.34, h, 3.6), Color(0.54, 0.52, 0.49), false, true)
	var top_h := 0.17 * 8
	var plat_x := sx + 8 * 0.34 + 1.2
	PrototypeWorld.add_box(stage, Vector3(plat_x, top_h * 0.5, 45.0), Vector3(2.4, top_h, 3.6), Color(0.52, 0.50, 0.47), false, true)
	var down_x := plat_x + 1.2 + 0.17
	for i in 8:
		var h := 0.17 * (8 - i)
		PrototypeWorld.add_box(stage, Vector3(down_x + i * 0.34, h * 0.5, 45.0), Vector3(0.34, h, 3.6), Color(0.54, 0.52, 0.49), false, true)

	# Indoor room & doorway at z = -25.
	PrototypeWorld.add_box(stage, Vector3(0.0, 1.5, -28.0), Vector3(8.0, 3.0, 0.3), Color(0.68, 0.66, 0.62), false, true)
	PrototypeWorld.add_box(stage, Vector3(-4.0, 1.5, -25.0), Vector3(0.3, 3.0, 6.0), Color(0.68, 0.66, 0.62), false, true)
	PrototypeWorld.add_box(stage, Vector3(4.0, 1.5, -25.0), Vector3(0.3, 3.0, 6.0), Color(0.68, 0.66, 0.62), false, true)

	player = Player.new()
	player.params = load("res://config/empire_params.tres").duplicate()
	player.swing_enabled = false
	player.everyday = true
	root.add_child(player)

	rig = CharacterRig.new()
	player.add_child(rig)
	rig.set_player(player)

	cam = Camera3D.new()
	cam.fov = 44.0
	cam.far = 500.0
	root.add_child(cam)
	cam.make_current()


func _add_ramp(parent: Node3D, pos: Vector3, sz: Vector3, rot_z: float, col: Color) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.z = rot_z
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = sz
	cs.shape = bx
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	bm.material = mat
	mi.mesh = bm
	body.add_child(mi)
	parent.add_child(body)


func _apply_hero(body: String) -> void:
	var sel := HeroLook.DEFAULT.duplicate()
	sel["body"] = body
	if body == "b":
		sel["top"] = "top_fashion_ribcrop"
		sel["trousers"] = "relaxeddenim"
		sel["footwear"] = "streettrainers"
		sel["top_col"] = "#5091d8" if hair_review else "#d9cbb9"
		sel["pants_col"] = "#365172"
		sel["shoes"] = "shoes_classic"
	rig.apply_look(HeroLook.build(sel))


func _reset(at: Vector3, face_dir := Vector3.RIGHT, indoors := false) -> ScriptDriver:
	var drv := ScriptDriver.new()
	player.bot = drv
	player.indoors = indoors
	player.respawn(at)
	player.s.velocity = Vector3.ZERO
	rig._prev_vel = Vector3.ZERO
	rig.set_facing(face_dir.normalized())
	return drv


func _run_scenario(label: String, sc: String) -> Dictionary:
	var drv: ScriptDriver
	var secs := 3.0
	var events := {}
	var per_frame_cb: Callable = Callable()
	_cam_lerp = 0.25
	_look_y = 0.02

	if sc.begins_with("cut:"):
		# cut:<degrees>:<stick 0..1>:<delay s>  – travel +X, then change direction
		# by <degrees> (positive = to the left) after <delay>; the stride
		# phase at the cut varies with the delay (sweeps cover every phase).
		var parts := sc.split(":")
		var deg := float(parts[1])
		var stick := float(parts[2]) if parts.size() > 2 else 0.62
		var delay := float(parts[3]) if parts.size() > 3 else 1.2
		drv = _reset(Vector3(-6.0, 0.92, 0.0), Vector3.RIGHT)
		_cam_off = Vector3(-1.8, 1.35, 3.2)
		secs = delay + 1.6
		var to := Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(deg))
		events = {
			0.1: func(): drv.move = Vector3.RIGHT * stick,
			delay: func(): drv.move = to * stick,
		}
	match "" if sc.begins_with("cut:") else sc:
		"":
			pass
		"idle":
			drv = _reset(Vector3(0.0, 0.92, 0.0), Vector3.BACK)
			_cam_off = Vector3(0.85, 0.12, 2.35)
			secs = 3.2
		"slow_walk":
			drv = _reset(Vector3(-4.0, 0.92, 0.0), Vector3.RIGHT)
			_cam_off = Vector3(0.0, 0.15, 3.1)
			secs = 3.2
			events = {0.15: func(): drv.move = Vector3.RIGHT * 0.26}
		"walk":
			drv = _reset(Vector3(-6.0, 0.92, 0.0), Vector3.RIGHT)
			_cam_off = Vector3(0.55, 0.18, 3.1)
			secs = 3.2
			events = {0.15: func(): drv.move = Vector3.RIGHT * 0.50}
		"jog":
			drv = _reset(Vector3(-10.0, 0.92, 0.0), Vector3.RIGHT)
			_cam_off = Vector3(0.65, 0.22, 3.4)
			secs = 3.0
			events = {0.15: func(): drv.move = Vector3.RIGHT * 0.78}
		"sprint":
			drv = _reset(Vector3(-15.0, 0.92, 0.0), Vector3.RIGHT)
			_cam_off = Vector3(0.75, 0.24, 3.6)
			secs = 3.0
			events = {0.15: func(): drv.move = Vector3.RIGHT * 1.0}
		"start_stop":
			drv = _reset(Vector3(-8.0, 0.92, 0.0), Vector3.RIGHT)
			_cam_off = Vector3(0.3, 0.18, 3.4)
			secs = 4.6
			events = {
				0.2: func(): drv.move = Vector3.RIGHT * 0.52,
				1.3: func(): drv.move = Vector3.ZERO,
				2.1: func(): drv.move = Vector3.RIGHT * 0.95,
				3.4: func(): drv.move = Vector3.ZERO,
			}
		"turns":
			drv = _reset(Vector3(-6.0, 0.92, 0.0), Vector3.RIGHT)
			_cam_off = Vector3(-1.8, 1.35, 3.2)
			secs = 4.8
			events = {
				0.1: func(): drv.move = Vector3.RIGHT * 0.62,
				1.2: func(): drv.move = Vector3.FORWARD * 0.62,
				2.2: func(): drv.move = Vector3.BACK * 0.85,
				3.5: func(): drv.move = Vector3.LEFT * 0.85,
			}
		"circles":
			drv = _reset(Vector3(0.0, 0.92, 0.0), Vector3.RIGHT)
			_cam_off = Vector3(0.0, 1.85, 3.6)
			secs = 4.0
			per_frame_cb = func(t: float):
				var ang := t * 1.65
				drv.move = Vector3(cos(ang), 0.0, sin(ang)) * 0.55
		"slope":
			drv = _reset(Vector3(-9.0, 0.92, 25.0), Vector3.RIGHT)
			_cam_off = Vector3(0.4, 0.35, 3.8)
			secs = 5.5
			events = {0.1: func(): drv.move = Vector3.RIGHT * 0.55}
		"stairs":
			drv = _reset(Vector3(-10.0, 0.92, 45.0), Vector3.RIGHT)
			_cam_off = Vector3(0.3, 0.45, 3.8)
			secs = 5.2
			events = {0.1: func(): drv.move = Vector3.RIGHT * 0.48}
		"indoor":
			drv = _reset(Vector3(-2.5, 0.92, -25.0), Vector3.RIGHT, true)
			_cam_off = Vector3(-0.4, 0.95, 2.8)
			secs = 3.8
			events = {
				0.2: func(): drv.move = Vector3.RIGHT * 0.35,
				1.3: func(): drv.move = Vector3.FORWARD * 0.30,
				2.3: func(): drv.move = Vector3.LEFT * 0.32,
				3.1: func(): drv.move = Vector3.ZERO,
			}
		_:
			push_error("Unknown scenario: " + sc)
			return {}

	if hair_review:
		var direction := Vector3.RIGHT
		if sc == "turns":
			direction = Vector3(1.0, 0.0, -0.5).normalized()
		_cam_off = -direction * 0.90 + Vector3.BACK * 1.15 + Vector3.UP * 0.46
		_look_y = 0.50
		cam.fov = 43.0
	await get_tree().physics_frame
	await get_tree().process_frame

	var meter := MotionAudit.Meter.new(rig, player, get_tree().root.get_world_3d().direct_space_state)
	meter.trace = trace
	var frame_dir := "%s/%s_%s" % [out_dir, label, sc]
	if not metrics_only:
		DirAccess.make_dir_recursive_absolute(frame_dir)

	var t := 0.0
	var frame_i := 0
	var hip_y_min := INF
	var hip_y_max := -INF
	_cam_pos = player.global_position + _cam_off
	var spring_peaks := {}
	var spring_signals := {}
	var cut_to := Vector3.ZERO
	var cut_at := -1.0
	var turn_time := -1.0
	var td_seen := -1
	var td_prev := Vector3.INF
	var step_max := 0.0
	var steps_log := []
	var drop_max := 0.0
	var proc_samples: Array[float] = []
	var rig_us: Array[float] = []
	if sc.begins_with("cut:"):
		var cp := sc.split(":")
		cut_to = Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(float(cp[1])))
		cut_at = float(cp[3]) if cp.size() > 3 else 1.2
	if hair_review:
		for spring: DMWBWiggleRotationModifier3D in rig._direct_groom.get("springs", []):
			if not spring.active:
				continue
			var name := spring.bone_name
			var bone := rig.skeleton.find_bone(name)
			var rest := rig.skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
			spring_peaks[name] = 0.0
			var measure := func() -> void:
				var pose := rig.skeleton.get_bone_pose_rotation(bone)
				spring_peaks[name] = maxf(spring_peaks[name], rad_to_deg(rest.angle_to(pose)))
			spring.modification_processed.connect(measure)
			spring_signals[spring] = measure

	while t < secs:
		for at in events.keys():
			if t >= float(at):
				(events[at] as Callable).call()
				events.erase(at)
		if per_frame_cb.is_valid():
			per_frame_cb.call(t)
		var dt: float
		if time_rig:
			rig.set_process(false)
			await get_tree().process_frame
			dt = player.get_process_delta_time()
			var t0 := Time.get_ticks_usec()
			rig._process(dt)
			rig_us.append(float(Time.get_ticks_usec() - t0))
		else:
			await rig.posed
			dt = player.get_process_delta_time()
		t += dt
		meter.sample(t, dt)
		proc_samples.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		if t > 0.6:
			var gt = rig._gait
			drop_max = maxf(drop_max, rig._hip_drop)
			if gt.touchdowns != td_seen:
				if td_seen >= 0 and td_prev != Vector3.INF:
					var sl := Vector2(gt.last_touchdown.x - td_prev.x, gt.last_touchdown.z - td_prev.z).length()
					step_max = maxf(step_max, sl)
					steps_log.append("%.2f@%.2f(v%.1f)" % [sl, t, player.speed()])
				td_prev = gt.last_touchdown
				td_seen = gt.touchdowns
		if cut_at >= 0.0 and t > cut_at and turn_time < 0.0:
			var fc: Vector3 = rig._facing
			if absf(rad_to_deg(Vector2(fc.x, fc.z).angle_to(Vector2(cut_to.x, cut_to.z)))) < 15.0:
				turn_time = t - cut_at
		if trace:
			var g = rig._gait
			for sd in ["l", "r"]:
				var gf = g.feet[sd]
				var ank: Vector3 = (rig.bones["foot_" + sd] as Node3D).global_position
				var hp: Vector3 = (rig.bones["thigh_" + sd] as Node3D).global_position
				var fbz: Vector3 = -(rig.bones["foot_" + sd] as Node3D).global_basis.orthonormalized().z
				if sd == "l":
					print("  D%.2f drop %.3f hipsY %.3f crouch? loco %.2f" % [t, rig._hip_drop, (rig.bones["hips"] as Node3D).position.y, rig._loco])
				print("  R%.2f %s ank-out %.3f hip-out %.3f hip-ank %.3f footfwd %s yaw-vs-heading %.1f°" % [t, sd, ank.distance_to(gf.out), hp.distance_to(gf.out), hp.distance_to(ank),
					fbz.snapped(Vector3.ONE * 0.01), rad_to_deg(Vector2(fbz.x, fbz.z).angle_to(Vector2(gf.heading.x, gf.heading.z)))])
				print("  T%.2f %s planted %s w %.2f rush %.2f due %s pos %s cur %s out %s tgt %s turn %.2f req %.2f mv %s hd %s toe %.2f heel %.2f pitch %.2f wk %.2f" % [t, sd, gf.planted, gf.w,
					gf.rush if gf.rush < 1e9 else -1.0, gf.due, gf.pos.snapped(Vector3.ONE * 0.01), gf.cur.snapped(Vector3.ONE * 0.01),
					gf.out.snapped(Vector3.ONE * 0.01), gf.target.snapped(Vector3.ONE * 0.01), g.turn, g.turn_request, g.moving,
					gf.heading.snapped(Vector3.ONE * 0.01), gf.toe, gf.heel, gf.pitch, gf.world_k])
		if t > 0.5:
			var hy: float = (rig.bones["hips"] as Node3D).position.y
			hip_y_min = minf(hip_y_min, hy)
			hip_y_max = maxf(hip_y_max, hy)

		var target := player.global_position + Vector3(0.0, _look_y, 0.0)
		_cam_pos = _cam_pos.lerp(target + _cam_off, _cam_lerp)
		cam.global_position = _cam_pos
		cam.look_at(target, Vector3.UP)

		if not metrics_only:
			await RenderingServer.frame_post_draw
			get_tree().root.get_texture().get_image().save_png("%s/f_%04d.png" % [frame_dir, frame_i])
		frame_i += 1

	var res := meter.result()
	res["bob_mm"] = snappedf((hip_y_max - hip_y_min) * 1000.0 if hip_y_max > hip_y_min else 0.0, 0.1)
	res["frames"] = frame_i
	res["turn_time"] = snappedf(turn_time, 0.001)
	res["step_max"] = snappedf(step_max, 0.001)
	rig_us.sort()
	if not rig_us.is_empty():
		res["rig_us_median"] = rig_us[rig_us.size() / 2]
		res["rig_us_p95"] = rig_us[int(rig_us.size() * 0.95)]
	rig.set_process(true)
	proc_samples.sort()
	if not proc_samples.is_empty():
		res["process_ms_median"] = snappedf(proc_samples[proc_samples.size() / 2], 0.001)
		res["process_ms_p95"] = snappedf(proc_samples[int(proc_samples.size() * 0.95)], 0.001)
	res["drop_max"] = snappedf(drop_max, 0.001)
	if trace:
		print("STEPS ", " ".join(steps_log))
	if hair_review:
		res["direct_hair_peak_deg"] = spring_peaks
		for spring in spring_signals:
			spring.modification_processed.disconnect(spring_signals[spring])
	return res

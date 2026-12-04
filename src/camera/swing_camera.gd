class_name SwingCamera
extends Node3D
## Stable third-person follow camera: sits behind the player, faces the
## direction of travel, lags slightly during swings – and never orbits, flips
## or swings off on its own.
##  * Yaw follows the smoothed horizontal travel heading, rate-limited
##    (max 120°/s). It holds when standing or moving mostly vertically.
##  * Heading reversals (e.g. the back-swing of a pendulum) are ignored unless
##    they persist for over a second – no 180° spins.
##  * Pitch is fixed with a gentle, rate-limited tilt for dives.
##  * Near the street it tilts up so the buildings to swing from are in view.
##  * Free look (touch drag on the right, mouse, stick): a manual offset that
##    turns a full 360° (pitch clamped). While the player is looking – and
##    for LOOK_HOLD s after – every automatic yaw/pitch change is cancelled
##    out of the view, so the follow never fights the finger. After that it
##    eases back behind the player, but only while they are moving.
##  * Critically damped position follow, speed-based FOV, sphere-cast
##    collision that pulls in smoothly and never leaves the camera in a wall.
##  * Swing framing: big arcs get a wider shot and the view lifts toward the
##    line; the camera dips with the down-swing and looks up out of a
##    release toward the next anchor (biased a little toward the web pick).
##  * Feel: landings dip the view, catching a web gives a small tug, a
##    gentle bank (max 2.5°) leans into sustained turns at speed – the
##    horizon stays readable at 200 km/h.
##  * Facade clearance: walls up to 6 m beside the line slide the lens away,
##    and walls ahead-side turn the view a little (≤10°) toward the open
##    street, so a tower never fills half the frame.

@export var base_fov := 72.0
@export var max_fov := 88.0  # the lens moved ~28% closer (2026-11-11): a little wider keeps the city ahead in view
@export var fov_speed_full := 50.0
@export var follow_smooth := 0.09
@export var aim_smooth := 0.08
@export var yaw_follow_rate := 3.2        # 1/s, exponential approach to the travel heading
@export var steer_follow_rate := 5.5      # 1/s, the same while the player steers in the air
@export var max_yaw_speed := deg_to_rad(120.0)
@export var reversal_hold := 1.0          # s a >110° heading change must persist before following
@export var recenter_delay := 1.6
## Total view pitch limits (follow pitch + manual look).
const LOOK_PITCH_MIN := deg_to_rad(-65.0)
const LOOK_PITCH_MAX := deg_to_rad(45.0)
@export var base_pitch := deg_to_rad(-12.0)
@export var collision_margin := 0.35

var target: Player
var _sweep: PhysicsShapeQueryParameters3D
var _point: PhysicsPointQueryParameters3D
var cam: Camera3D
var look: LookFilter
var yaw := 0.0
var pitch := deg_to_rad(-12.0)
## Manual look offset (radians); decays back to zero after recenter_delay.
var look_yaw := 0.0
var look_pitch := 0.0
var _focus := Vector3.ZERO
var _pos := Vector3.ZERO
var _damp_vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _dist := 6.0
var _height := 1.6
var _since_look := 10.0
var _look_pending := Vector2.ZERO  # touch look not yet applied (smoothed in)
var _reverse_time := 0.0
var _heading := 0.0       # filtered travel heading
var _col_dist := -1.0
var _fov_kick := 0.0
var _punch := 0.0  # 1 → 0 after a perfect release; FOV snaps out fast, eases back
var _last_subject := Vector3.ZERO
var _snapped := false
var _bump := 0.0           # landing / catch impulse (m, spring-damped)
var _bump_v := 0.0
var _step_height := 0.0
var _tug := 0.0            # web-catch pull-back (m, spring-damped)
var _tug_v := 0.0
var _roll := 0.0
var _prev_heading := 0.0
var _turn_rate := 0.0
var _lift := 0.0           # smoothed framing lift toward the line
var _pick_bias := Vector3.ZERO
var _crane := 0.0          # 0..1 lift over the shoulder when squeezed
var _side := 0.0           # m the lens slides sideways away from a close facade
var _side_t := 0.0
var _clear_yaw := 0.0      # rad the view turns away from a facade close ahead-side
var _clear_t := 0.0
var _aim_q := Quaternion.IDENTITY  # smoothed view rotation (no frame-to-frame snaps)
var _aim_init := false
var _shake := 0.0          # metres of positional shake (decays)
var _shake_t := 0.0
var _body: Node3D          # the character, hidden if the lens gets inside it
## Overrides for close-up captures (--closeup).
var distance_scale := 1.0
## Gameplay follow distance relative to the pre-2026-11-11 framing: ~27%
## closer in flight (measured, incl. follow lag) makes the hero bigger; the wider FOV and lens fisheye (LensFx) keep
## the street ahead visible. Indoors keeps its own, already tight, distances.
const CLOSE := 0.65
## Screen-space fisheye/edge layer (LensFx), driven by speed like the FOV.
var lens: Node
## Title-screen drone shot: callable(pos) -> [point on the avenue's centre
## line, unit direction of travel]. The camera faces down the avenue and
## stays near its middle (never against a facade). Empty = normal follow.
var rail: Callable
## Title cinematics (CinematicDirector.camera_xf): callable(dt) -> [Transform3D, fov];
## while set it places the camera outright.
var cine: Callable
## Extra downward tilt (radians), eased: indoors at a home's window the city
## is below the horizon (HomeSystem sets it while the hero is inside).
var look_down := 0.0
var _look_down := 0.0
## Scripted shots (cine) that frame something other than the hero hide it.
var hide_body := false
var _handoff := 0.0
var _handoff_from := Transform3D.IDENTITY
var _handoff_fov := 70.0
## Indoors (set by HomeSystem): the room's ceiling height (world y), else INF.
## A home is a box a few metres across: the lens comes in closer and lower,
## never cranes into the ceiling, and treats partitions and big furniture
## (HUMAN_LAYER, ignored outdoors) as walls.
var indoor_ceiling := INF
var elevator: ApartmentElevator
var _prev_elevator: ApartmentElevator
var _prev_cabin_y := 0.0
var _world_cull_mask: int
var _indoor := 0.0         # 0 outdoors → 1 indoors (eased)
var _elev := 0.0           # 0 outside cabin → 1 inside cabin (eased)
var _ease_yaw := NAN       # smooth orientation target (set by ease_face)
var _mask := 1 | (1 << 1)


func _ready() -> void:
	cam = Camera3D.new()
	cam.name = "Camera"
	cam.fov = base_fov
	cam.near = 0.15
	_world_cull_mask = cam.cull_mask
	cam.far = 6500.0  # the mountains round the bay are 2-5 km out (reversed-Z: no precision cost)
	add_child(cam)
	cam.make_current()
	look = LookFilter.new()
	look.name = "Look"
	cam.add_child(look)


func set_target(p: Player) -> void:
	target = p
	_body = p.get_node_or_null("Rig")
	p.view = self
	snap()
	p.respawned.connect(snap)
	p.rope_snapped.connect(func(spd: float): _fov_kick = minf(_fov_kick + spd * 0.2, 3.0))
	# Perfect release: a quick widening punch that sells the burst of speed.
	p.perfect_release.connect(func(_n): _fov_kick = minf(_fov_kick + 7.0, 10.0); _punch = 1.0)
	p.landed.connect(func(spd: float, _street: bool):
		_bump_v -= clampf((spd - 1.4) * 0.07, 0.0, 0.85) if p.everyday else clampf(spd * 0.09, 0.0, 2.6))
	if p.everyday:
		p.stepped_up.connect(func(h: float): _step_height = clampf(_step_height - h, -0.27, 0.27))
		p.stepped_down.connect(func(h: float): _step_height = clampf(_step_height + h, -0.27, 0.27))
	p.attached.connect(func(_a: Vector3): _tug_v += clampf(p.speed() * 0.04, 0.4, 1.6))


## A jolt (knockouts): decaying, low-frequency shake plus a FOV punch-in.
func shake(amount: float) -> void:
	if Settings.reduce_motion:
		return
	_shake = maxf(_shake, amount)
	_fov_kick -= amount * 6.0


## A steady low tremor (a lift travelling): positional only, no FOV kick.
func vibrate(amount: float) -> void:
	if Settings.reduce_motion:
		return
	_shake = maxf(_shake, amount)


func snap() -> void:
	_snapped = true
	_handoff = 0.0


func blend_from(from: Transform3D, lens_fov: float) -> void:
	_handoff_from = from
	_handoff_fov = lens_fov
	_handoff = 0.42


## Point the camera along a heading (spawns).
func face(heading_yaw: float) -> void:
	yaw = heading_yaw
	_heading = heading_yaw
	look_yaw = 0.0
	look_pitch = 0.0
	pitch = base_pitch
	_ease_yaw = NAN
	snap()


## Smoothly orient the camera toward `heading_yaw` without a jarring snap.
func ease_face(heading_yaw: float) -> void:
	_ease_yaw = heading_yaw
	_since_look = recenter_delay


## Look input in radians (already sensitivity-scaled). Called by touch/mouse/stick.
func add_look(delta: Vector2) -> void:
	look_yaw = wrapf(look_yaw - delta.x, -PI, PI)
	look_pitch = clampf(pitch + look_pitch - delta.y, LOOK_PITCH_MIN, LOOK_PITCH_MAX) - pitch
	_since_look = 0.0


## Touch look: a finger drag in pixels across a view `width` px wide. Eased
## in over a few frames (smooth, still tight to the finger).
func add_touch_look(drag_px: Vector2, width: float) -> void:
	var k: float = PI * 1.15 / maxf(width, 1.0) * get_node("/root/Settings").look_sensitivity
	_look_pending += drag_px * Vector2(k, k * 0.8)
	_since_look = 0.0


## A look finger is down (even if still): hold the view where it is.
func hold_look() -> void:
	_since_look = 0.0


## Effective view yaw (follow yaw + manual offset).
func view_yaw() -> float:
	return yaw + look_yaw


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		add_look(event.relative * 0.0025 * get_node("/root/Settings").look_sensitivity * Vector2(1, -1 if get_node("/root/Settings").invert_y else 1))


func _process(dt: float) -> void:
	if target == null:
		return
	dt = minf(dt, 0.1)
	var in_elevator := is_instance_valid(elevator) and not cine.is_valid()
	var sealed := in_elevator and elevator.cabin_sealed()
	cam.cull_mask = (ApartmentElevator.CABIN_RENDER_LAYER | CharacterRig.HERO_LIGHT_LAYER) if sealed else _world_cull_mask
	cam.near = 0.06 if sealed else 0.15
	if in_elevator:
		var cabin_y := elevator.cabin_xf().origin.y
		if elevator == _prev_elevator and not _snapped:
			# Track the cabin's travel outside the normal camera damping.
			var dy := cabin_y - _prev_cabin_y
			_focus.y += dy
			_pos.y += dy
			_last_subject.y += dy
			global_position.y += dy
		_prev_cabin_y = cabin_y
	_prev_elevator = elevator if in_elevator else null
	if cine.is_valid():
		var c: Array = cine.call(dt)
		global_transform = c[0]
		cam.fov = c[1]
		if _body:
			_body.visible = not hide_body
		return
	var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if stick.length() > 0.05:
		add_look(stick * dt * 2.6 * get_node("/root/Settings").look_sensitivity)
	if _look_pending.length_squared() > 1e-8:
		var take := _look_pending * (1.0 - exp(-32.0 * dt))
		_look_pending -= take
		add_look(take)
	_since_look += dt
	var manual := _since_look < recenter_delay
	var yaw_before := yaw
	var pitch_before := pitch

	var v := target.s.velocity
	var vh := Vector3(v.x, 0.0, v.z)
	var spd := v.length()
	var t := clampf(spd / fov_speed_full, 0.0, 1.0)
	var grounded := target.has_footing() and not target.s.attached

	# --- yaw: follow the travel heading, smoothly and without flips ----------
	var rail_at: Array = rail.call(target.global_position) if rail.is_valid() else []
	if not rail_at.is_empty():
		var rd: Vector3 = rail_at[1]
		_heading = atan2(-rd.x, -rd.z)
	elif target.wall_hold > 0.0 and target.wall_run_along < 0.5 or target.wall_kick:
		pass  # running up a wall, or drifting back off one: keep facing on
	elif vh.length() > 3.0 and vh.length() > absf(v.y) * 0.35:
		var travel := atan2(-vh.x, -vh.z)
		var diff := wrapf(travel - _heading, -PI, PI)
		if absf(diff) > deg_to_rad(110.0):
			_reverse_time += dt  # a back-swing, or a real turnaround?
		else:
			_reverse_time = 0.0
		if absf(diff) <= deg_to_rad(110.0) or _reverse_time > reversal_hold:
			_heading = wrapf(_heading + diff * (1.0 - exp(-4.0 * dt)), -PI, PI)
	var ydiff := wrapf(_heading - yaw, -PI, PI)
	# Steering a turn: keep up with it, so the view shows where you're going
	# (at the assisted turn rate the normal follow trails ~30° behind).
	var follow := yaw_follow_rate
	if target.controls.turn_assist and not grounded and target.controls.move.length() > 0.3:
		follow = steer_follow_rate
	var step := ydiff * (1.0 - exp(-follow * dt))
	yaw = wrapf(yaw + clampf(step, -max_yaw_speed * dt, max_yaw_speed * dt), -PI, PI)

	# --- pitch: fixed, gently tilted down in dives --------------------------
	var dive := clampf(-v.y / 35.0, 0.0, 1.0) if not grounded else 0.0
	var want_pitch := base_pitch - deg_to_rad(12.0) * dive
	if not grounded:
		if target.s.attached:
			# Ride the arc: tip down into the down-swing, level out climbing.
			want_pitch -= deg_to_rad(5.0) * clampf(-v.y / 20.0, 0.0, 1.0)
		else:
			# Flying out of a release: look up toward where the next web goes.
			want_pitch += deg_to_rad(9.0) * clampf(v.y / 18.0, 0.0, 1.0)
	if target.height_above_ground() < 15.0 and not target.s.attached:
		# Down at street level: look up at the facades you can swing from.
		want_pitch = deg_to_rad(6.0)
	if target.wall_run:
		# Running up a facade: look up the wall.
		want_pitch = lerpf(deg_to_rad(20.0), want_pitch, target.wall_run_along)
	_look_down = lerpf(_look_down, look_down, 1.0 - exp(-2.5 * dt))
	want_pitch -= _look_down
	pitch = move_toward(pitch, want_pitch, deg_to_rad(55.0 if target.wall_run else 25.0) * dt)

	if manual:
		_ease_yaw = NAN
		# The player is aiming the view: the follow keeps tracking underneath
		# but none of it reaches the screen (no fighting the finger).
		look_yaw = wrapf(look_yaw - wrapf(yaw - yaw_before, -PI, PI), -PI, PI)
		look_pitch -= pitch - pitch_before
		look_pitch = clampf(pitch + look_pitch, LOOK_PITCH_MIN, LOOK_PITCH_MAX) - pitch
	elif not is_nan(_ease_yaw):
		var ek := 1.0 - exp(-6.5 * dt)
		var ed := wrapf(_ease_yaw - yaw, -PI, PI)
		yaw = wrapf(yaw + ed * ek, -PI, PI)
		_heading = yaw
		look_yaw = lerpf(look_yaw, 0.0, ek)
		look_pitch = lerpf(look_pitch, 0.0, ek)
		if absf(ed) < 0.015 and absf(look_yaw) < 0.015:
			yaw = _ease_yaw
			_heading = _ease_yaw
			look_yaw = 0.0
			_ease_yaw = NAN
	elif vh.length() > 2.0 or not grounded:
		# Moving again after looking: ease back behind the player, gently.
		var k := 1.0 - exp(-1.8 * dt)
		look_yaw = lerpf(look_yaw, 0.0, k)
		look_pitch = lerpf(look_pitch, 0.0, k)

	# --- distance / framing ---------------------------------------------------
	# Tighter in flight than it used to be (8 m + 2.2 for long ropes left the
	# hero ~10% of the screen): the hero is the show; the FOV sells the speed.
	var want_dist := lerpf(5.0, 6.6, t) if not grounded else lerpf(4.8, 6.2, clampf(vh.length() / 11.0, 0.0, 1.0))
	if not grounded:
		# Real speed (well past a jog through the air): ease the lens back so
		# the city streams past around the hero instead of the hero filling it.
		want_dist += 1.6 * smoothstep(24.0, 45.0, spd)
	if target.wall_run:
		want_dist += 1.0
	want_dist *= CLOSE
	var indoors := indoor_ceiling < INF
	_indoor = move_toward(_indoor, 1.0 if indoors else 0.0, dt * 1.5)
	_elev = move_toward(_elev, 1.0 if in_elevator else 0.0, dt * 4.0)
	_mask = 1 | (1 << 1) | (CityWorld.HUMAN_LAYER if indoors else 0)
	if _sweep:
		_sweep.collision_mask = _mask
		_point.collision_mask = _mask
	want_dist = lerpf(want_dist, lerpf(3.5, 4.2, clampf(vh.length() / 9.0, 0.0, 1.0)), _indoor)
	want_dist = lerpf(want_dist, 0.94, _elev)
	if _elev > 0.01 and not manual:
		pitch = lerpf(pitch, deg_to_rad(-5.0), _elev * (1.0 - exp(-5.0 * dt)))
	var lift_goal := 0.0
	if target.s.attached and target.s.taut:
		# Long lines swing big arcs: frame more of them.
		var rope := target.s.rope_length
		want_dist += clampf((rope - 15.0) * 0.045, 0.0, 1.3) * CLOSE
		lift_goal = clampf(rope * 0.04, 0.0, 1.4) * CLOSE  # same framing angle at the closer distance
	_lift = lerpf(_lift, lift_goal, 1.0 - exp(-2.5 * dt))
	_dist = lerpf(_dist, want_dist * distance_scale, 1.0 - exp(-2.6 * dt))
	# Running: the lens rises a little with pace so the hero sits lower in frame
	# and more of the street ahead shows.
	var run_h := 1.4 + 0.25 * clampf(vh.length() / 11.0, 0.0, 1.0)
	run_h = lerpf(run_h, 1.3, _indoor)
	# Lower in step with the closer lens, so the look-down angle stays the same.
	var close_h := lerpf(0.76, 1.0, _indoor)
	_height = lerpf(_height, (run_h if grounded else 1.6) * close_h * minf(distance_scale * 1.2, 1.0), 1.0 - exp(-3.0 * dt))
	var ahead := (vh * 0.12).limit_length(minf(3.5, _dist * 0.35))
	if target.everyday:
		ahead = (vh * lerpf(0.10, 0.045, _indoor)).limit_length(0.63)
	# In flight, lean the framing a little toward the web you'd get next.
	var bias_goal := Vector3.ZERO
	var tg := target.targeting
	if not grounded and not target.s.attached and tg.pick_ok:
		var to_pick := tg.pick - target.global_position
		bias_goal = Vector3(to_pick.x, 0.0, to_pick.z).limit_length(1.5) * 0.6
	_pick_bias = _pick_bias.lerp(bias_goal, 1.0 - exp(-2.0 * dt))
	# Impulses: spring-damped, so they settle without wobble.
	_bump_v += (-_bump * 140.0 - _bump_v * 17.0) * dt
	_bump += _bump_v * dt
	_tug_v += (-_tug * 90.0 - _tug_v * 14.0) * dt
	_tug += _tug_v * dt
	_step_height = 0.0 if _snapped else _step_height * exp((-7.5 if target.everyday else -9.5) * dt)
	var focus_goal := target.global_position + Vector3.UP * (_height + _lift + _step_height) + ahead + _pick_bias
	var clear_before := _clear_yaw
	if rail_at.is_empty() and _indoor < 0.5:
		_clear_view(focus_goal, yaw + look_yaw, dt)
	else:
		_clear_yaw = lerpf(_clear_yaw, 0.0, 1.0 - exp(-3.0 * dt))
	if manual:
		look_yaw -= _clear_yaw - clear_before  # never moves the view under a finger
	var basis := Basis.from_euler(Vector3(clampf(pitch + look_pitch, deg_to_rad(-70.0), LOOK_PITCH_MAX), yaw + look_yaw + _clear_yaw, 0.0))
	var snapped_this_frame := _snapped
	if _snapped:
		_bump = 0.0
		_bump_v = 0.0
		_tug = 0.0
		_tug_v = 0.0
		_roll = 0.0
		_crane = 0.0
		_side = 0.0
		_side_t = 0.0
		_clear_yaw = 0.0
		_clear_t = 0.0
		_aim_init = false
		_prev_heading = _heading
		_turn_rate = 0.0
		_focus = focus_goal
		_pos = focus_goal + basis.z * _dist
		_damp_vel[0] = Vector3.ZERO
		_damp_vel[1] = Vector3.ZERO
		_col_dist = -1.0
		_snapped = false
	_focus = _smooth_damp(0, _focus, focus_goal, aim_smooth, dt)
	var pos_goal := _focus + basis.z * _dist
	if not rail_at.is_empty():
		# Drone: further back and higher, slid most of the way to the centre line.
		var rd: Vector3 = rail_at[1]
		var side := rd.cross(Vector3.UP).normalized()
		pos_goal = _focus + basis.z * (_dist + 1.0) + Vector3.UP * 1.2
		pos_goal -= side * (pos_goal - (rail_at[0] as Vector3)).dot(side) * 0.75
	if rail_at.is_empty():
		pos_goal += basis.x * _side_offset(_focus, pos_goal, basis.x, dt) * (1.0 - _elev)
	_pos = _smooth_damp(1, _pos, pos_goal, follow_smooth * (1.3 if not rail_at.is_empty() else 1.0), dt)
	var off := _pos - _focus
	var max_off := _dist * 1.2 if rail_at.is_empty() else _dist + 3.0
	if off.length() > max_off:
		_pos = _focus + off.normalized() * max_off
	var shaken := _focus + Vector3.UP * _bump * 0.5
	# The focus leads/lags the body; hugging a facade it can end up inside the
	# wall, and every wall check from there passes. Keep it on the body's side.
	shaken = _ray_clear(target.global_position + Vector3.UP * 0.6, shaken)
	var cam_goal := _pos + Vector3.UP * _bump + (_pos - _focus).normalized() * _tug
	var placed := _avoid_walls(shaken, cam_goal, dt)
	# A wall right behind would push the lens into the body: crane up and
	# look over the shoulder instead (the crane is collision-checked too).
	var squeeze := clampf((2.4 - placed.distance_to(shaken)) / 2.0, 0.0, 1.0)
	if indoor_ceiling < INF:
		# Rooms are close quarters by design: only crane when really pinned.
		squeeze = clampf((1.5 - placed.distance_to(shaken)) / 1.3, 0.0, 1.0)
	squeeze *= (1.0 - _elev)
	_crane = lerpf(_crane, squeeze, 1.0 - exp(-(10.0 if squeeze > _crane else 2.5) * dt))
	if _crane > 0.01:
		var reach := 2.2
		if indoor_ceiling < INF:
			reach = clampf(indoor_ceiling - 0.6 - placed.y, 0.0, 0.7)
		var up := _ray_clear(placed, placed + Vector3.UP * reach * _crane)
		placed = up
	if indoor_ceiling < INF:
		placed.y = minf(placed.y, indoor_ceiling - 0.45)
		# Round a door frame the focus can see the lens while the body can't:
		# keep the chest in sight too (rooms are small; a cut-in reads fine).
		placed = _ray_clear(target.global_position + Vector3.UP * 0.4, placed)
	if _shake > 0.002:
		# Real time, so the shake still reads while the game is in slow motion.
		var rt := dt / maxf(Engine.time_scale, 0.05)
		_shake_t += rt
		var n := Vector3(sin(_shake_t * 37.0), sin(_shake_t * 29.0 + 1.3), sin(_shake_t * 41.0 + 2.1))
		placed += n * _shake
		shaken += n * _shake * 0.35
		_shake *= exp(-4.5 * rt)
	# Limit collision recovery speed only when the intermediate lens position
	# remains visible and outside geometry. Respawns still snap deliberately.
	if not snapped_this_frame:
		var step_limit := target.global_position.distance_to(_last_subject) + 42.0 * dt
		var candidate := global_position.move_toward(placed, step_limit)
		if candidate.distance_squared_to(placed) > 0.0001:
			_point.position = candidate
			if get_world_3d().direct_space_state.intersect_point(_point).is_empty() and _ray_clear(global_position, candidate).distance_to(candidate) < 0.05:
				placed = candidate
	if sealed:
		placed = elevator.clamp_cabin_camera(placed)
	_last_subject = target.global_position
	global_position = placed
	var aim := shaken + Vector3.DOWN * 0.4 * _crane * (1.0 - 0.6 * _indoor)
	if _indoor > 0.0:
		# Pinned close behind the hero in a room: look past them into the room
		# (over the head) rather than down at the top of it.
		var close := clampf((2.4 - global_position.distance_to(shaken)) / 1.8, 0.0, 1.0) * _indoor
		var ahead_dir := -Basis(Vector3.UP, yaw + look_yaw + _clear_yaw).z
		aim += (ahead_dir * 1.5 + Vector3.DOWN * 1.0) * close
	if target.everyday:
		# Aim between shoulders and feet. Keep the existing close-wall framing
		# when the camera is pinned inches from the player.
		var full_body := smoothstep(1.30, 2.35, global_position.distance_to(shaken))
		aim.y -= lerpf(0.15, 0.47, _indoor) * full_body
	if aim.distance_squared_to(global_position) > 0.01:
		look_at(aim, Vector3.UP)
		# Pinned close to the hero (scrambles, wall bumps at street level) a
		# few cm of focus motion swing the aim a lot: ease the rotation. Close
		# = heavy smoothing, normal follow distance = barely any (it stays
		# tight to the hero at speed), a finger on the view = none.
		var q := global_transform.basis.get_rotation_quaternion()
		var near := clampf((4.5 - global_position.distance_to(shaken)) / 2.0, 0.0, 1.0)
		if _aim_init and not manual:
			var rate := lerpf(30.0, 9.0, near)
			q = _aim_q.slerp(q, 1.0 - exp(-rate * dt))
		_aim_q = q
		_aim_init = true
		global_transform.basis = Basis(q)
	# Never film the inside of the character.
	if _body:
		_body.visible = global_position.distance_to(target.global_position + Vector3.UP * 0.3) > 0.85
	# Bank into sustained turns at speed (never during reversals).
	_turn_rate = lerpf(_turn_rate, wrapf(_heading - _prev_heading, -PI, PI) / maxf(dt, 1e-4), 1.0 - exp(-3.0 * dt))
	_prev_heading = _heading
	# Smooth bank: a soft-limited lean (tanh, no hard stop at the cap) eased
	# in slowly and out a bit faster, so turns lean in and straighten cleanly.
	var bank_cap := deg_to_rad(4.0)
	var roll_goal := bank_cap * tanh(-_turn_rate * vh.length() * 0.004 / bank_cap) if not grounded else 0.0
	var bank_rate := 1.6 if absf(roll_goal) > absf(_roll) else 2.4
	_roll = lerpf(_roll, roll_goal, 1.0 - exp(-bank_rate * dt))
	rotate_object_local(Vector3.FORWARD, _roll)

	_fov_kick = move_toward(_fov_kick, 0.0, 5.0 * dt / maxf(Engine.time_scale, 0.05))
	_punch = move_toward(_punch, 0.0, dt * 2.5)
	var fov_goal := lerpf(base_fov, max_fov, t * t * (3.0 - 2.0 * t)) + _fov_kick
	cam.fov = lerpf(cam.fov, fov_goal, 1.0 - exp(-(3.0 + 9.0 * _punch) * dt))
	look.set_speed(clampf((spd - 22.0) / 30.0, 0.0, 1.0) + _punch * 0.5, dt)
	if lens:
		lens.set_speed(t * t * (3.0 - 2.0 * t) + _punch * 0.4, dt)
	if _handoff > 0.0:
		var k := smoothstep(0.0, 0.42, _handoff)
		var blended := global_transform.interpolate_with(_handoff_from, k)
		blended.origin = _ray_clear(target.global_position + Vector3.UP * 0.33, blended.origin)
		if sealed:
			blended.origin = elevator.clamp_cabin_camera(blended.origin)
		global_transform = blended
		cam.fov = lerpf(cam.fov, _handoff_fov, k)
		_handoff = maxf(0.0, _handoff - dt)


## Hugging a facade (wall runs, swings close to a tower) the lens used to sit
## a metre off the wall, which then filled half the frame. Probe sideways from
## the hero and from halfway back to the lens and slide away from the nearer
## wall (centre between both in a narrow gap). Smoothed, so it never pops.
func _side_offset(focus: Vector3, goal: Vector3, right: Vector3, dt: float) -> float:
	right = Vector3(right.x, 0.0, right.z).normalized()
	const REACH := 6.0
	var mid := _ray_clear(focus, focus.lerp(goal, 0.6))
	var dl := REACH
	var dr := REACH
	for o: Vector3 in [focus, mid]:
		dr = minf(dr, _side_hit(o, right, REACH))
		dl = minf(dl, _side_hit(o, -right, REACH))
	# Each wall pushes by how far it is inside REACH: continuous, and in a
	# gap the pushes cancel toward its middle.
	# Close walls push hardest (squared falloff): a facade at 5 m nudges, one
	# at 1.5 m shoves the lens a good 2.5 m out.
	var push_r := pow(1.0 - dr / REACH, 1.5) * 3.0
	var push_l := pow(1.0 - dl / REACH, 1.5) * 3.0
	var want := clampf(push_l - push_r, -2.6, 2.6)
	# Slide away fast-ish, drift back slowly (no see-saw past window ledges).
	var rate := 2.5 if absf(want) > absf(_side_t) else 0.8
	_side_t = lerpf(_side_t, want, 1.0 - exp(-rate * dt))
	_side = _side_t
	return _side


## Facades ahead-left / ahead-right of the hero (within 14 m): turn the view
## a few degrees toward the open side so the street you fly along takes the
## middle of the frame instead of a wall. Limited and slow – it never steers
## the shot, it only keeps the lens from staring into a tower.
func _clear_view(focus: Vector3, view_yaw_now: float, dt: float) -> void:
	const R := 14.0
	const MAX := deg_to_rad(10.0)
	var fwd := -Basis(Vector3.UP, view_yaw_now).z
	var dl := R
	var dr := R
	for ang: float in [deg_to_rad(28.0), deg_to_rad(55.0)]:
		dl = minf(dl, _side_hit(focus, fwd.rotated(Vector3.UP, ang), R))
		dr = minf(dr, _side_hit(focus, fwd.rotated(Vector3.UP, -ang), R))
	# + yaw turns the view left: a wall on the left (small dl) turns it right.
	var want := clampf((dl - dr) / R, -1.0, 1.0) * MAX
	var rate := 1.6 if absf(want) > absf(_clear_t) else 0.7
	_clear_t = lerpf(_clear_t, want, 1.0 - exp(-rate * dt))
	_clear_yaw = _clear_t


func _side_hit(from: Vector3, dir: Vector3, reach: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * reach, _mask)
	q.exclude = [target.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return reach if hit.is_empty() else from.distance_to(hit.position)


func _avoid_walls(from: Vector3, to: Vector3, dt: float) -> Vector3:
	var space := get_world_3d().direct_space_state
	# Query objects are reused every frame (no per-frame allocations).
	if _sweep == null:
		var shape := SphereShape3D.new()
		shape.radius = collision_margin
		_sweep = PhysicsShapeQueryParameters3D.new()
		_sweep.shape = shape
		_sweep.collision_mask = _mask
		_point = PhysicsPointQueryParameters3D.new()
		_point.collision_mask = _mask
	_sweep.exclude = [target.get_rid()]
	var q := _sweep
	q.transform = Transform3D(Basis(), from)
	q.motion = to - from
	var res := space.cast_motion(q)
	var full := (to - from).length()
	if full < 0.001:
		return to
	var allowed := full if res.is_empty() or res[0] >= 1.0 else full * maxf(res[0], 0.0)
	if _col_dist < 0.0:
		_col_dist = allowed
	# Pull in quickly (≈0.15 s) and ease back out slowly – no pops either way.
	# Only if the camera would otherwise sit inside a building does it jump.
	var dir := (to - from).normalized()
	if allowed < _col_dist:
		_col_dist = lerpf(_col_dist, allowed, 1.0 - exp(-10.0 * dt))
		var pq := _point
		pq.position = from + dir * minf(_col_dist, full)
		if not space.intersect_point(pq).is_empty() and _push_out(space, pq.position, from) == Vector3.INF:
			_col_dist = allowed  # can't slide along the face: cut in
	else:
		_col_dist = lerpf(_col_dist, allowed, 1.0 - exp(-3.0 * dt))
	var out := from + dir * minf(_col_dist, full)
	# The sweep ignores walls the sphere starts against (grazing a facade):
	# a lens that ends up inside a box is pushed out through its nearest side
	# (a few cm, so no visible jump).
	var pushed := _push_out(space, out, from)
	return pushed if pushed != Vector3.INF else _ray_clear(from, out)


## `p` moved just outside the box it is in, through a side facing `fallback_from`
## (the focus); INF if that isn't possible (not a box, or round a corner).
func _push_out(space: PhysicsDirectSpaceState3D, p: Vector3, fallback_from: Vector3) -> Vector3:
	var pq := _point
	for attempt in 3:
		pq.position = p
		var hits := space.intersect_point(pq, 1)
		if hits.is_empty():
			return p
		var col = hits[0]["collider"]
		var owner_id: int = col.shape_find_owner(hits[0]["shape"]) if col is CollisionObject3D else -1
		var cs = col.shape_owner_get_owner(owner_id) if owner_id >= 0 else null
		if not (cs is CollisionShape3D and (cs as CollisionShape3D).shape is BoxShape3D):
			return Vector3.INF
		var xf := (cs as CollisionShape3D).global_transform
		var ext: Vector3 = ((cs as CollisionShape3D).shape as BoxShape3D).size * 0.5
		var local := xf.affine_inverse() * p
		var lf := xf.affine_inverse() * fallback_from
		var best_axis := -1
		var best_d := INF
		for a in 3:
			# Only through a side the focus is outside of: going round a corner
			# would put the building between the lens and the hero.
			if absf(lf[a]) <= ext[a] or signf(lf[a]) != signf(local[a]):
				continue
			var d := ext[a] - absf(local[a])
			if d < best_d:
				best_d = d
				best_axis = a
		if best_axis < 0:
			return Vector3.INF
		local[best_axis] = signf(local[best_axis]) * (ext[best_axis] + 0.08)
		p = xf * local
	return Vector3.INF


## The furthest point from `from` toward `to` that is clear of buildings.
func _ray_clear(from: Vector3, to: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(from, to, _mask)
	q.exclude = [target.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return to
	return from + (hit.position - from) * 0.8


## Unity-style critically damped spring (Game Programming Gems 4).
func _smooth_damp(slot: int, cur: Vector3, goal: Vector3, smooth: float, dt: float) -> Vector3:
	var vel := _damp_vel[slot]
	var omega := 2.0 / maxf(smooth, 0.0001)
	var x := omega * dt
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := cur - goal
	var temp := (vel + omega * change) * dt
	vel.x = (vel.x - omega * temp.x) * e
	vel.y = (vel.y - omega * temp.y) * e
	vel.z = (vel.z - omega * temp.z) * e
	_damp_vel[slot] = vel
	return goal + (change + temp) * e

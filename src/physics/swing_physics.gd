class_name SwingPhysics
extends RefCounted
## Pure, deterministic traversal model: gravity, drag, limited steering,
## ground running and an inextensible rope that can go slack.
## No scene access – the Player node feeds it state and resolves collisions,
## and tests drive it directly.


class State:
	extends RefCounted
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO
	var grounded := false
	var attached := false
	var anchor := Vector3.ZERO
	var rope_length := 0.0
	## True while the rope is at full length and carrying load.
	var taut := false
	## Rope load per unit mass (m/s²): centripetal + gravity component. Drives audio/visuals.
	var tension := 0.0
	## Set for one step when a slack rope snaps tight; value is the radial speed lost.
	var snap_speed := 0.0


const INDOOR_SPEED := 4.6  # m/s top speed walking about inside a home


class Controls:
	extends RefCounted
	## Desired direction in world space, horizontal, length 0..1.
	var move := Vector3.ZERO
	## +1 reel in, -1 reel out.
	var reel := 0.0
	var jump := false
	## Game-layer gravity multiplier (apex hang time). Model tests leave it at 1.
	var gravity_scale := 1.0
	## Human steering: sideways stick also turns the velocity (air/swing_turn_rate).
	## The autopilot and the model tests leave it off.
	var turn_assist := false
	## A human is running (player_run_speed). Bots and the model tests leave it off.
	var human := false
	## Inside a home: a calm, precise walk/jog (rooms are ~15 m across –
	## city sprint speed and wide momentum turns overshoot the furniture).
	var indoors := false
	## Ordinary on-foot traversal, with a walk range and weight-bearing turns.
	var everyday := false
	var walk_speed_scale := 1.0


static func attach(s: State, anchor: Vector3, p: SwingParams) -> bool:
	var dist := s.position.distance_to(anchor)
	if dist > p.grapple_range or dist < 0.5:
		return false
	s.attached = true
	s.anchor = anchor
	s.rope_length = clampf(dist * p.attach_length_factor, p.min_rope_length, p.max_rope_length)
	s.taut = false
	s.tension = 0.0
	return true


## Releasing never touches velocity: the player flies off with exactly the
## momentum the swing gave them.
static func release(s: State) -> void:
	s.attached = false
	s.taut = false
	s.tension = 0.0


static func step(s: State, c: Controls, p: SwingParams, dt: float) -> void:
	s.snap_speed = 0.0
	if c.jump and s.grounded:
		s.velocity.y = maxf(s.velocity.y, 0.0) + p.jump_speed
		s.grounded = false
	var n := maxi(1, p.substeps)
	var h := dt / n
	for i in n:
		_substep(s, c, p, h)


static func _substep(s: State, c: Controls, p: SwingParams, h: float) -> void:
	var v := s.velocity
	var on_ground := s.grounded and not s.attached
	if on_ground:
		v = _ground_move(v, c, p, h)
	else:
		v.y -= p.gravity * c.gravity_scale * h
		if s.attached and s.taut:
			v = _swing_steer(s, v, c, p, h)
			if c.human:
				v = _flow(v, p, h)
		else:
			v = _air_steer(v, c, p, h)

	var spd := v.length()
	if spd > 0.0001:
		var drag := p.air_drag * (p.flow_drag_scale if c.human else 1.0)
		var dec := (drag * spd * spd + p.linear_drag * spd) * h
		v -= v / spd * minf(dec, spd)
	v.y = maxf(v.y, -p.max_fall_speed)

	if s.attached and c.reel != 0.0:
		v = _reel(s, v, c.reel, p, h, c.human)

	var moved_on_arc := false
	if s.attached and s.taut:
		var d := s.position - s.anchor
		var dist := d.length()
		if dist > 0.0001:
			var nrm := d / dist
			var vr := v.dot(nrm)
			if vr > 0.0:
				# Tension cancels any outward velocity (gravity's radial share).
				v -= nrm * vr
				vr = 0.0
			if vr > -0.001:
				# Taut: advance along the circle itself rather than a chord, so the
				# rope does no work and swings neither leak nor gain energy.
				var vt_len := v.length()
				if vt_len > 0.0001:
					var axis := d.cross(v).normalized()
					var ang := vt_len * h / dist
					d = d.rotated(axis, ang)
					v = v.rotated(axis, ang)
				s.position = s.anchor + d
				moved_on_arc = true
	if not moved_on_arc:
		s.position += v * h

	if s.attached:
		var d := s.position - s.anchor
		var dist := d.length()
		if dist >= s.rope_length - 0.0005 and dist > 0.0001:
			var nrm := d / dist
			s.position = s.anchor + nrm * minf(dist, s.rope_length)
			var vr := v.dot(nrm)
			if vr > 0.0:
				var lost := vr * (p.taut_inelasticity if not s.taut else 1.0)
				# Slack rope snapping tight is an inelastic jerk...
				v -= nrm * lost
				if not s.taut:
					s.snap_speed = maxf(s.snap_speed, vr)
					# ...but part of its energy carries on along the swing, so a
					# web caught mid-flight keeps your momentum (never a gain).
					var vt := v - nrm * v.dot(nrm)
					var vt_len := vt.length()
					if vt_len > 1.0:
						var keep := sqrt(vt_len * vt_len + p.snap_redirect * lost * lost)
						v += vt / vt_len * (keep - vt_len)
			s.taut = true
			var vt2 := (v - nrm * v.dot(nrm)).length_squared()
			s.tension = maxf(0.0, vt2 / s.rope_length - p.gravity * nrm.y)
		else:
			s.taut = false
			s.tension = 0.0
	s.velocity = v


static func _reel(s: State, v: Vector3, reel: float, p: SwingParams, h: float, carry_pull := false) -> Vector3:
	var old_len := s.rope_length
	var rate := p.reel_in_speed if reel > 0.0 else p.reel_out_speed
	var new_len := clampf(old_len - reel * rate * h, p.min_rope_length, p.max_rope_length)
	if new_len < old_len and s.taut:
		# Pulling yourself in along the rope conserves angular momentum about
		# the anchor (L·v_t = const) – reeling in at the bottom of an arc pumps
		# energy into the swing, exactly like a playground swing.
		var d := s.position - s.anchor
		var dist := d.length()
		if dist > 0.0001:
			var nrm := d / dist
			var vr := v.dot(nrm)
			var vt := v - nrm * vr
			var vt_len := vt.length()
			var target := minf(vt_len * old_len / new_len, maxf(vt_len, p.reel_speed_cap))
			if vt_len > 0.0001:
				vt = vt / vt_len * target
			# The winch's upward motion must remain in release velocity, rather
			# than existing only as a positional constraint correction.
			var radial := minf(vr, 0.0)
			if carry_pull:
				var pull := -(old_len - new_len) / maxf(h, 0.0001)
				if radial > pull:
					radial = move_toward(radial, pull, p.auto_climb_accel * h)
			v = vt + nrm * radial
	s.rope_length = new_len
	return v


## Player flow assist on a taut web: a push along the direction of travel,
## strongest through the low, fast part of the arc and fading on a steep climb
## (so it carries you through the swing without winching you up the wall),
## easing off towards the cruise speed.
static func _flow(v: Vector3, p: SwingParams, h: float) -> Vector3:
	var spd := v.length()
	if spd < 2.0 or p.flow_accel <= 0.0:
		return v
	var dir := v / spd
	var climb := clampf(dir.y / 0.55, 0.0, 1.0)  # 0 level/descending .. 1 at ~33° up
	var ease := clampf(1.0 - (spd / p.flow_cruise_speed) * (spd / p.flow_cruise_speed), 0.0, 1.0)
	return v + dir * p.flow_accel * ease * (1.0 - climb) * h


static func _swing_steer(s: State, v: Vector3, c: Controls, p: SwingParams, h: float) -> Vector3:
	if c.move.length_squared() < 0.0001:
		return v
	var nrm := (s.position - s.anchor).normalized()
	var m := c.move - nrm * c.move.dot(nrm)
	var ml := m.length()
	if ml < 0.0001:
		return v
	var dir := m / ml
	if c.turn_assist:
		v = _turn(v, c.move, p.swing_turn_rate, h)
	var accel := p.swing_steer_accel
	if v.length_squared() > 0.01:
		accel *= 1.0 + p.swing_pump_bonus * maxf(0.0, dir.dot(v.normalized()))
	return v + dir * accel * minf(c.move.length(), 1.0) * h


static func _air_steer(v: Vector3, c: Controls, p: SwingParams, h: float) -> Vector3:
	var m := Vector3(c.move.x, 0.0, c.move.z)
	var ml := m.length()
	if ml < (0.035 if c.everyday else 0.0001):
		return v
	if c.everyday:
		# A hop keeps its takeoff momentum, with only a small correction in flight.
		var limit := INDOOR_SPEED if c.indoors else p.player_run_speed
		var target_speed := _everyday_target_speed(
			ml, limit, c.walk_speed_scale
		)
		var flat := Vector3(v.x, 0.0, v.z).move_toward(
			m.normalized() * target_speed, 3.15 * h
		)
		return Vector3(flat.x, v.y, flat.z)
	if c.turn_assist:
		v = _turn(v, m, p.air_turn_rate, h)
	var dir := m / ml
	var along := Vector3(v.x, 0.0, v.z).dot(dir)
	if along >= p.air_steer_speed_limit:
		return v
	var dv := minf(p.air_steer_accel * minf(ml, 1.0) * h, p.air_steer_speed_limit - along)
	return v + dir * dv


## Rotates the horizontal velocity toward the stick, keeping its speed: the
## sideways part of the stick sets the rate (deg/s at full deflection), and
## it never turns past the stick's direction. Pulling back doesn't turn.
static func _turn(v: Vector3, move: Vector3, rate_deg: float, h: float) -> Vector3:
	var vh := Vector3(v.x, 0.0, v.z)
	var spd := vh.length()
	var m := Vector3(move.x, 0.0, move.z)
	if spd < 4.0 or m.length_squared() < 0.0001:
		return v
	var want := atan2(-m.x, -m.z)
	var have := atan2(-vh.x, -vh.z)
	var diff := wrapf(want - have, -PI, PI)
	if absf(diff) > deg_to_rad(150.0):
		return v  # stick held backward: that's braking, not a turn
	var side := absf(sin(diff)) if absf(diff) < PI * 0.5 else 1.0
	var step := deg_to_rad(rate_deg) * minf(m.length(), 1.0) * side * h
	var ang := clampf(diff, -step, step)
	vh = vh.rotated(Vector3.UP, ang)
	return Vector3(vh.x, v.y, vh.z)


static func _ground_move(v: Vector3, c: Controls, p: SwingParams, h: float) -> Vector3:
	var vh := Vector3(v.x, 0.0, v.z)
	var m := Vector3(c.move.x, 0.0, c.move.z).limit_length(1.0)
	if c.everyday:
		vh = _everyday_move(vh, m, INDOOR_SPEED if c.indoors else p.player_run_speed, c.indoors, h, c.walk_speed_scale)
		return Vector3(vh.x, minf(v.y, 0.0), vh.z)
	if c.indoors:
		# Indoors: speed follows the stick directly (top 4.6 m/s, a brisk
		# jog), turns are immediate and letting go stops within a step.
		var goal := m * INDOOR_SPEED
		var rate := 34.0 if m.length_squared() > 0.01 else 30.0
		var spd := vh.length()
		if spd > INDOOR_SPEED + 0.05 and m.length_squared() > 0.01:
			# Coming in through a door at a jog: ease down to indoor pace over
			# a couple of strides instead of stopping short on the threshold.
			goal = m.normalized() * maxf(INDOOR_SPEED * m.length(), spd - 9.0 * h)
		vh = vh.move_toward(goal, rate * h)
		return Vector3(vh.x, minf(v.y, 0.0), vh.z)
	var speed := vh.length()
	var run_speed := p.player_run_speed if c.human else p.run_speed
	var run_accel := p.player_run_accel if c.human else p.run_accel
	if speed > run_speed and m.length_squared() > 0.01 and m.dot(vh) > 0.0:
		# Carrying swing momentum onto a rooftop: keep flowing, bleed slowly, steer.
		var new_speed := maxf(run_speed, speed - p.ground_overspeed_decel * h)
		var dir := vh.normalized().slerp(m.normalized(), clampf(4.0 * h, 0.0, 1.0))
		vh = dir * new_speed
	elif m.length_squared() > 0.01:
		var want := m.normalized()
		var want_speed := run_speed * m.length()
		if speed < 0.5:
			vh = vh.move_toward(m * run_speed, run_accel * h)
		elif (vh / speed).dot(want) < -0.25:
			# Reversing: plant and brake first (the body leans back), then go.
			vh = vh.move_toward(Vector3.ZERO, run_accel * 1.3 * h)
		else:
			# Turns keep momentum: the heading swings round at a rate that
			# drops with speed, instead of the velocity cutting across.
			var dir := vh / speed
			var ang := dir.signed_angle_to(want, Vector3.UP)
			var turn := lerpf(14.0, 7.0, clampf(speed / run_speed, 0.0, 1.0)) * h
			if absf(ang) <= turn:
				vh = vh.move_toward(m * run_speed, run_accel * h)
			else:
				dir = dir.rotated(Vector3.UP, signf(ang) * turn)
				vh = dir * move_toward(speed, want_speed, run_accel * h)
	else:
		vh = vh.move_toward(Vector3.ZERO, (p.ground_friction + speed * 2.0) * h)
	return Vector3(vh.x, minf(v.y, 0.0), vh.z)


## The inner stick range is a walk. A fast change of direction spends
## some forward speed on turning, and an about-face needs a braking step.
static func _everyday_target_speed(
		strength: float, top: float, pace: float) -> float:
	strength = clampf(strength, 0.0, 1.0)

	if strength <= 0.035:
		return 0.0

	var walk_t := clampf(
		(strength - 0.035) / 0.545, 0.0, 1.0
	)

	var walk_speed := lerpf(
		0.42, 1.85, pow(walk_t, 1.08)
	)

	var run_input := smoothstep(0.54, 1.0, strength)
	var onset := smoothstep(0.035, 0.12, strength)

	return minf(
		lerpf(walk_speed, top, run_input), top
	) * maxf(pace, 0.0) * onset


## Everyday traversal: responsive analogue control with speed-dependent
## acceleration, braking, turning and lateral acceleration limits.
static func _everyday_move(
		v: Vector3, m: Vector3, top: float,
		indoors: bool, dt: float, pace: float) -> Vector3:

	if dt <= 0.0:
		return v

	var speed := v.length()
	var strength := clampf(m.length(), 0.0, 1.0)
	var running := smoothstep(1.6, 5.0, speed)

	# Controlled braking when the stick is released.
	if strength <= 0.035 or pace <= 0.0:
		var braking := 9.5 + speed * 1.9

		if indoors:
			braking *= 1.12

		return v.move_toward(
			Vector3.ZERO, braking * dt
		)

	var wish := m.normalized()
	var desired := _everyday_target_speed(
		strength, top, pace
	)

	# Lower initial acceleration makes the first step
	# feel weighted without adding an input delay.
	var first_step := smoothstep(0.0, 0.65, speed)
	var acceleration := lerpf(6.5 + 2.5 * first_step, 14.2, running)

	if indoors:
		acceleration *= 1.08

	if speed < 0.20:
		return v.move_toward(
			wish * desired, acceleration * dt
		)

	var heading := v / speed
	var angle := heading.signed_angle_to(
		wish, Vector3.UP
	)
	var turn_size := absf(angle)

	# Brake progressively for major direction reversals.
	# Never accelerate backwards through an existing stride.
	var reverse := smoothstep(
		deg_to_rad(100.0),
		deg_to_rad(155.0),
		turn_size
	)

	# Walking turns remain quick; running turns carry weight.
	var turn_rate := lerpf(
		8.8, 4.8,
		smoothstep(1.4, 5.5, speed)
	)

	if indoors:
		turn_rate = lerpf(11.0, 4.8, running)

	# Limit lateral acceleration at higher speeds.
	var lateral_limit := lerpf(11.0, 17.0, running)
	turn_rate = minf(
		turn_rate,
		lateral_limit / maxf(speed, 0.25)
	)

	# Spend forward momentum before negotiating a sharp corner.
	var corner := smoothstep(
		deg_to_rad(20.0),
		deg_to_rad(110.0),
		turn_size
	)

	var corner_loss := lerpf(0.22, 0.53, running)
	desired *= 1.0 - corner * corner_loss
	var brake_turn := reverse * smoothstep(0.35, 1.10, speed)
	desired *= 1.0 - brake_turn
	turn_rate *= 1.0 - brake_turn

	heading = heading.rotated(
		Vector3.UP,
		clampf(angle, -turn_rate * dt, turn_rate * dt)
	).normalized()

	var deceleration := lerpf(
		11.0, 18.0, corner
	)
	deceleration = lerpf(deceleration, 14.0 + speed * 2.0, brake_turn)

	# Entering a building should not abruptly destroy momentum.
	if speed > top * pace + 0.15 and turn_size < 0.45:
		deceleration = 9.5

	var change_rate := acceleration if desired > speed else deceleration

	var next_speed := move_toward(
		speed, desired, change_rate * dt
	)

	return heading * next_speed


## Automatic web pull (fraction of reel_in_speed) – there are no reel buttons.
## The taut line tightens through the bottom of the arc, where tension peaks:
## shortening it there conserves angular momentum, so the pull does real work
## and the swing gains speed and lifts the body. It never pulls the line below
## auto_tighten_min_fraction of its attach length, and it winches harder when
## the lowest point of the arc would come too close to the street.
static func auto_tighten(s: State, p: SwingParams, attach_length: float, assisted := false) -> float:
	var pump := _arc_tighten(s, p, attach_length)
	if not assisted or not s.attached:
		return pump
	var delta := s.anchor - s.position
	var stop := maxf(p.min_rope_length, p.auto_climb_stop_distance)
	var end_ease := smoothstep(stop, stop + 5.0, s.rope_length)
	var above := smoothstep(0.0, 5.0, delta.y)
	var rising := smoothstep(0.0, 10.0, s.velocity.y)
	var rate := (p.auto_climb_speed + p.auto_climb_upswing_bonus * rising) / maxf(p.reel_in_speed, 0.01)
	# Even a stationary hang climbs; slack is taken up, and approaching the
	# anchor eases to a safe standoff. Never winch down toward a lower anchor.
	return maxf(pump, rate * above) * end_ease


static func _arc_tighten(s: State, p: SwingParams, attach_length: float) -> float:
	if not (s.attached and s.taut):
		return 0.0
	var shortfall := p.swing_ground_clearance - (s.anchor.y - s.rope_length)
	if shortfall > 0.0:
		return clampf(1.0 + shortfall / 6.0, 1.0, 2.5)
	if s.rope_length <= attach_length * p.auto_tighten_min_fraction:
		return 0.0
	var r := (s.position - s.anchor).normalized()
	var vt := (s.velocity - r * s.velocity.dot(r)).length()
	if vt < 4.0:
		return 0.0
	var below := r.angle_to(Vector3.DOWN)
	return pow(clampf(1.0 - below / deg_to_rad(55.0), 0.0, 1.0), 1.5)


## Mechanical energy per unit mass – used by tests and the debug overlay.
static func energy(s: State, p: SwingParams) -> float:
	return 0.5 * s.velocity.length_squared() + p.gravity * s.position.y

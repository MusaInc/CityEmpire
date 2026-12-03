extends RefCounted
## Reduce Motion: no camera shake or vibration, no speed streaks. (Settings
## are restored afterwards and nothing is saved.)


func test_reduce_motion_silences_the_swing_camera(t) -> void:
	var was: bool = Settings.reduce_motion
	var cam := SwingCamera.new()
	Settings.reduce_motion = false
	cam.shake(0.5)
	var shaken: float = cam._shake
	cam._shake = 0.0
	Settings.reduce_motion = true
	cam.shake(0.5)
	cam.vibrate(0.02)
	var still: float = cam._shake
	Settings.reduce_motion = was
	cam.free()
	t.check(shaken > 0.4, "a knock shakes the camera when motion is not reduced (%f)" % shaken)
	t.check(still == 0.0, "no shake or vibration with Reduce Motion (%f)" % still)


func test_reduce_motion_hides_speed_streaks(t) -> void:
	var was: bool = Settings.reduce_motion
	var fx := SpeedFx.new()
	t.root.add_child(fx)
	var car := Car.new()
	fx.player = car
	Settings.reduce_motion = true
	fx.visible = true
	fx._process(0.1)
	var hidden: bool = not fx.visible
	Settings.reduce_motion = was
	fx.player = null
	car.free()
	fx.queue_free()
	t.check(hidden, "speed streaks are hidden with Reduce Motion")

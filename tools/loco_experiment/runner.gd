extends SceneTree
func _initialize():
	_run.call_deferred()
func _run():
	var script = load("res://tools/loco_experiment/lab.gd")
	if script == null:
		quit(1)
		return
	root.add_child(script.new())

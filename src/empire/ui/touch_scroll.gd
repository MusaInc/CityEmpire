class_name TouchScroll
extends ScrollContainer
## A list you drag like a phone list: a drag that starts anywhere – on a
## button too – scrolls it, with momentum, and the finger lifting at the
## end of a drag never counts as a tap on the button under it. A nested
## sideways strip and its vertical page can track the same touch until it
## moves far enough to choose a direction.

const DEADZONE := 12.0
const FRICTION := 4.5

var _finger_id := -1
var _dragging := false
var _start_pos := Vector2.ZERO
var _axis := 0
var _scroll_pos := 0.0
var _suppress_tap := false
var _vel := 0.0
var _last_t := 0


func _ready() -> void:
	scroll_deadzone = 1000  # (the built-in touch drag is replaced by ours)


## True if a modal sheet or higher opaque/interactive sibling sits above this
## scroll container at `pos` (e.g. a Phone sheet over a background page).
func _is_occluded(pos: Vector2) -> bool:
	var n: Node = self
	var child_branch: Node = self
	while n != null:
		var p := n.get_parent()
		if p == null or p is Viewport:
			break
		if p is Phone:
			var ph := p as Phone
			if ph.has_sheet() and ph._sheet != child_branch and not ph._sheet.is_ancestor_of(self):
				return true
		if p is Control:
			if p.clip_contents and not p.get_global_rect().has_point(pos):
				return true
			var idx := n.get_index()
			for i in range(idx + 1, p.get_child_count()):
				var sib := p.get_child(i)
				if sib is Control:
					var sc := sib as Control
					if sc.is_visible_in_tree() and sc.mouse_filter == Control.MOUSE_FILTER_STOP and sc.get_global_rect().has_point(pos):
						return true
		child_branch = n
		n = p
	return false


func _block_tap() -> void:
	EmpireStyle.tap_block_until = Time.get_ticks_msec() + 180


func _begin(index: int, pos: Vector2) -> void:
	if _finger_id != -1 or not get_global_rect().has_point(pos) or _is_occluded(pos):
		return
	_finger_id = index
	_suppress_tap = absf(_vel) > 20.0
	_dragging = false
	_start_pos = pos
	_axis = 0
	_vel = 0.0
	_last_t = Time.get_ticks_msec()
	if _suppress_tap:
		_block_tap()


func _end(index: int, cancelled: bool) -> void:
	if index != _finger_id:
		return
	if _dragging or _suppress_tap:
		_block_tap()
	if cancelled or Time.get_ticks_msec() - _last_t > 100:
		_vel = 0.0
	_finger_id = -1
	_dragging = false
	_suppress_tap = false


func _bar() -> ScrollBar:
	return get_h_scroll_bar() if _axis == 2 else get_v_scroll_bar()


func _drag(pos: Vector2, relative: Vector2) -> void:
	if _axis == 0:
		var displacement := pos - _start_pos
		if displacement.length() <= DEADZONE:
			return
		_axis = 1 if absf(displacement.y) >= absf(displacement.x) else 2
		var mode := vertical_scroll_mode if _axis == 1 else horizontal_scroll_mode
		var bar := _bar()
		if mode == SCROLL_MODE_DISABLED or bar.max_value <= bar.page:
			return
		_dragging = true
		_scroll_pos = bar.value
		propagate_notification(Control.NOTIFICATION_SCROLL_BEGIN)
	if not _dragging:
		return
	_block_tap()
	var delta := -relative.x if _axis == 2 else -relative.y
	_scroll_by(delta)
	var now := Time.get_ticks_msec()
	var dt := maxf(float(now - _last_t) / 1000.0, 0.008)
	_vel = clampf(lerpf(_vel, delta / dt, 0.5), -2400.0, 2400.0)
	_last_t = now
	get_viewport().set_input_as_handled()


func _scroll_by(delta: float) -> void:
	var bar := _bar()
	_scroll_pos = clampf(_scroll_pos + delta, 0.0, maxf(bar.max_value - bar.page, 0.0))
	bar.value = _scroll_pos


func _input(e: InputEvent) -> void:
	if not is_visible_in_tree() or is_queued_for_deletion():
		_end(_finger_id, true)
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			_begin(e.index, e.position)
		else:
			# Let every nested scroller and the pressed control receive release.
			_end(e.index, e.canceled)
	elif e is InputEventScreenDrag and e.index == _finger_id:
		_drag(e.position, e.relative)
	elif e is InputEventMouseButton and e.device != InputEvent.DEVICE_ID_EMULATION and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			var over_bar := false
			for bar in [get_h_scroll_bar(), get_v_scroll_bar()]:
				if bar.is_visible_in_tree() and bar.get_global_rect().has_point(e.position):
					over_bar = true
			if not over_bar:
				_begin(-2, e.position)
		else:
			_end(-2, false)
	elif e is InputEventMouseMotion and e.device != InputEvent.DEVICE_ID_EMULATION and _finger_id == -2:
		if e.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_drag(e.position, e.relative)
		else:
			_end(-2, true)


func _process(dt: float) -> void:
	if _finger_id != -1:
		return
	if not is_visible_in_tree() or absf(_vel) < 8.0:
		_vel = 0.0
		return
	_scroll_by(_vel * dt)
	_vel *= exp(-FRICTION * dt)


## A finger that has started scrolling must never activate a button.
func blocks_tap() -> bool:
	return _finger_id != -1 and (_dragging or _suppress_tap)

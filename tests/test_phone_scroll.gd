extends Node


func test_phone_carousel_drag_keeps_its_axis_and_cancels_the_tap(t) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 240)
	add_child(viewport)
	var outer := TouchScroll.new()
	outer.size = Vector2(320, 240)
	outer.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	viewport.add_child(outer)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_child(page)
	var parts := PhonePages.carousel(8, 60.0)
	var strip: ScrollContainer = parts[0]
	var row: HBoxContainer = parts[1]
	page.add_child(strip)
	var taps := [0]
	var first := Button.new()
	first.custom_minimum_size = Vector2(140, 50)
	first.text = "First"
	Glass.feedback(first, func(): taps[0] += 1, false)
	row.add_child(first)
	var more := Control.new()
	more.custom_minimum_size.x = 600.0
	row.add_child(more)
	var tail := Control.new()
	tail.custom_minimum_size.y = 500.0
	page.add_child(tail)
	await get_tree().process_frame
	await get_tree().process_frame

	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = Vector2(105, 26)
	viewport.push_input(press, true)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(35, 29)
	drag.relative = drag.position - press.position
	viewport.push_input(drag, true)
	var release := InputEventScreenTouch.new()
	release.position = drag.position
	viewport.push_input(release, true)
	t.check(strip.scroll_horizontal >= 60 and outer.scroll_vertical == 0, "sideways touch scrolls the carousel alone")
	t.check(not strip.blocks_tap() and not outer.blocks_tap(), "both scrollers release the finger")

	# Both endpoints stay on the same button. A drag still must not activate it.
	strip._vel = 0.0
	strip.scroll_horizontal = 0
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	mouse.position = Vector2(90, 26)
	viewport.push_input(mouse, true)
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = Vector2(55, 26)
	motion.relative = motion.position - mouse.position
	viewport.push_input(motion, true)
	mouse.pressed = false
	mouse.position = motion.position
	viewport.push_input(mouse, true)
	t.check(strip.scroll_horizontal >= 35 and taps[0] == 0, "mouse drag over a button scrolls without activating it")
	strip._vel = 0.0
	strip.scroll_horizontal = 0
	EmpireStyle.tap_block_until = 0
	mouse.pressed = true
	viewport.push_input(mouse, true)
	mouse.pressed = false
	viewport.push_input(mouse, true)
	t.check(taps[0] == 1, "a regular button tap still activates")

	press.position = Vector2(100, 45)
	viewport.push_input(press, true)
	drag.position = Vector2(99, 14)
	drag.relative = drag.position - press.position
	viewport.push_input(drag, true)
	release.position = drag.position
	viewport.push_input(release, true)
	t.check(outer.scroll_vertical >= 30 and strip.scroll_horizontal == 0, "vertical swipe over the carousel scrolls the page")
	EmpireStyle.tap_block_until = 0
	viewport.queue_free()
	await get_tree().process_frame


func test_phone_gallery_touch_releases_the_parent_scroller(t) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 240)
	add_child(viewport)
	var outer := TouchScroll.new()
	outer.size = Vector2(320, 240)
	outer.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	viewport.add_child(outer)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_child(page)
	var gallery := CatalogArt.Gallery.new([func(): return Control.new(), func(): return Control.new()])
	page.add_child(gallery)
	var tail := Control.new()
	tail.custom_minimum_size.y = 500.0
	page.add_child(tail)
	await get_tree().process_frame
	await get_tree().process_frame

	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = Vector2(175, 60)
	viewport.push_input(press, true)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(60, 59)
	drag.relative = drag.position - press.position
	viewport.push_input(drag, true)
	var release := InputEventScreenTouch.new()
	release.position = drag.position
	viewport.push_input(release, true)
	t.check(gallery.index == 1 and outer.scroll_vertical == 0, "a sideways swipe changes the photograph")

	press.index = 1
	press.position = Vector2(110, 75)
	viewport.push_input(press, true)
	drag.index = 1
	drag.position = Vector2(110, 40)
	drag.relative = drag.position - press.position
	viewport.push_input(drag, true)
	release.index = 1
	release.position = drag.position
	viewport.push_input(release, true)
	t.check(outer.scroll_vertical >= 35 and gallery.index == 1, "the page can scroll after a gallery swipe has ended")
	EmpireStyle.tap_block_until = 0
	viewport.queue_free()
	await get_tree().process_frame

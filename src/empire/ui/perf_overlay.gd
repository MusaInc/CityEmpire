class_name PerfOverlay
extends Control
## On-device iOS/iPadOS & desktop developer performance overlay (Phase 3):
## Toggled from Phone -> Settings -> Performance overlay (or `--perf-hud`),
## works in both debug and TestFlight release builds.
## Displays live FPS + frame-time sparkline, CPU/GPU times, memory vs budget,
## world streaming queues/readiness/sector hits, draw calls, internal 3D res,
## recent stalls (>33 ms) with attributed causes, and one-tap JSON report export
## to user://perf_reports/ (accessible via iOS Files app).

const HIST_MAX := 90
const STALL_MS := 33.3
const MAX_STALLS := 40

var game: EmpireGame
var _panel: PanelContainer
var _graph: _FrameGraph
var _label: Label
var _stalls_label: Label
var _export_btn: Button

var _hist: PackedFloat32Array = PackedFloat32Array()
var _hist_idx := 0
var _hist_count := 0
var _last_us := 0
var _ui_acc := 0.0
var _session_t := 0.0
var _stalls: Array[Dictionary] = []
var _stall_count := 0
var _vp_rid: RID
var _last_mem_mb := 0.0


func _ready() -> void:
	name = "PerfOverlay"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_hist.resize(HIST_MAX)
	_vp_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	_build_ui()
	_sync_visibility()
	var st := get_node_or_null("/root/Settings")
	if st and not st.changed.is_connected(_sync_visibility):
		st.changed.connect(_sync_visibility)
	_last_us = Time.get_ticks_usec()


func _exit_tree() -> void:
	var st := get_node_or_null("/root/Settings")
	if st and st.changed.is_connected(_sync_visibility):
		st.changed.disconnect(_sync_visibility)


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 0.0
	_panel.offset_left = -336.0
	_panel.offset_right = -12.0
	_panel.offset_top = 56.0
	_panel.offset_bottom = 360.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 0.84)
	sb.border_color = Color(0.35, 0.45, 0.62, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	_panel.add_child(vbox)

	var hdr := HBoxContainer.new()
	var title := Label.new()
	title.text = "WORLDSTATE PERF"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color(0.95, 0.78, 0.36))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)
	_export_btn = Button.new()
	_export_btn.text = "Export JSON"
	_export_btn.add_theme_font_size_override("font_size", 11)
	_export_btn.pressed.connect(export_report)
	hdr.add_child(_export_btn)
	vbox.add_child(hdr)

	_graph = _FrameGraph.new()
	_graph.custom_minimum_size = Vector2(310, 44)
	vbox.add_child(_graph)

	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 11)
	_label.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98))
	_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	vbox.add_child(_label)

	_stalls_label = Label.new()
	_stalls_label.add_theme_font_size_override("font_size", 10)
	_stalls_label.add_theme_color_override("font_color", Color(1.0, 0.62, 0.52))
	_stalls_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_stalls_label)


func _sync_visibility() -> void:
	var st := get_node_or_null("/root/Settings")
	visible = st != null and bool(st.show_perf)


func _process(dt: float) -> void:
	if not visible:
		_last_us = Time.get_ticks_usec()
		return
	var now := Time.get_ticks_usec()
	var frame_ms := clampf((now - _last_us) / 1000.0, 0.1, 500.0)
	_last_us = now
	_session_t += dt
	_hist[_hist_idx] = frame_ms
	_hist_idx = (_hist_idx + 1) % HIST_MAX
	_hist_count = mini(_hist_count + 1, HIST_MAX)
	if frame_ms >= STALL_MS and not get_tree().paused:
		_stall_count += 1
		var cause := _attribute_stall(frame_ms)
		_stalls.append({"t": snappedf(_session_t, 0.1), "ms": snappedf(frame_ms, 0.1), "cause": cause})
		if _stalls.size() > MAX_STALLS:
			_stalls.pop_front()
	_ui_acc += dt
	if _ui_acc < 0.25:
		return
	_ui_acc = 0.0
	_refresh_text()


func _attribute_stall(frame_ms: float) -> String:
	var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)
	if gpu_ms > frame_ms * 0.65:
		return "gpu_bound(%.1fms)" % gpu_ms
	if game and game.world:
		var up_ms := game.world.last_upload_ms
		if game.world.mainland:
			up_ms += game.world.mainland.last_upload_ms
		if up_ms > 4.0:
			return "chunk_upload(%.1fms)" % up_ms
		if not game._interior_queue.is_empty() or not game._retire_interiors.is_empty():
			return "interior_stream"
	return "main_thread"


func _percentiles() -> Dictionary:
	if _hist_count == 0:
		return {"cur": 0.0, "p95": 0.0, "max": 0.0}
	var vals: Array[float] = []
	vals.resize(_hist_count)
	for i in _hist_count:
		vals[i] = _hist[i]
	var cur := _hist[(_hist_idx - 1 + HIST_MAX) % HIST_MAX]
	vals.sort()
	return {
		"cur": cur,
		"p95": vals[mini(int(vals.size() * 0.95), vals.size() - 1)],
		"max": vals[-1],
	}


func _combined_stream() -> Dictionary:
	var out := {"loaded": 0, "cached": 0, "pending": 0, "staging": 0, "retiring": 0,
		"want": 0, "ready_pct": 100.0, "upload_ms": 0.0, "lod_swaps": 0, "sector_hits": 0}
	if game == null or game.world == null:
		return out
	var ready_total := 0.0
	var want_total := 0
	for w in [game.world, game.world.mainland]:
		if w == null or not w.has_method("stream_stats"):
			continue
		var s: Dictionary = w.stream_stats()
		out["loaded"] += int(s["loaded"])
		out["cached"] += int(s["cached"])
		out["pending"] += int(s["pending"])
		out["staging"] += int(s["staging"])
		out["retiring"] += int(s["retiring"])
		out["want"] += int(s["want"])
		out["upload_ms"] += float(s["upload_ms"])
		out["lod_swaps"] += int(s["lod_swaps"])
		out["sector_hits"] += int(s["sector_hits"])
		want_total += int(s["want"])
		ready_total += float(s["ready_pct"]) * int(s["want"])
	if want_total > 0:
		out["ready_pct"] = ready_total / want_total
	return out


func _refresh_text() -> void:
	var pct := _percentiles()
	var fps := Engine.get_frames_per_second()
	var cpu_ms := RenderingServer.viewport_get_measured_render_time_cpu(_vp_rid)
	var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)
	var static_mb := OS.get_static_memory_usage() / 1048576.0
	var video_mb := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	var st := get_node_or_null("/root/Settings")
	var budget_mb := DeviceProfile.memory_budget_mb(String(st.device_tier) if st else "")
	_last_mem_mb = static_mb
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var prims_k := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0
	var vp := get_viewport()
	var sc := vp.scaling_3d_scale if vp else 1.0
	var vsz := vp.get_visible_rect().size if vp else Vector2.ZERO
	var iw := int(round(vsz.x * sc))
	var ih := int(round(vsz.y * sc))
	var ss := _combined_stream()
	var gov := game.get_node_or_null("FrameGovernor") as FrameGovernor if game else null
	var gov_txt := "tgt=%d %s cpuT=%d" % [Engine.max_fps, "LOCK30" if (gov and gov.pacing_locked) else "free", gov.cpu_tier if gov else 0]
	_label.text = (
		"FPS %d | cur %.1f p95 %.1f max %.1f ms\n" % [fps, pct["cur"], pct["p95"], pct["max"]]
		+ "CPU %.1f ms | GPU %.1f ms | %s\n" % [cpu_ms, gpu_ms, gov_txt]
		+ "Mem %.0f/%.0f MB | VRAM %.0f MB | Nodes %d\n" % [static_mb, budget_mb, video_mb, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))]
		+ "Draws %d | Tris %.0fk | 3D %dx%d (%.0f%%)\n" % [draws, prims_k, iw, ih, sc * 100.0]
		+ "Sectors %d+%dc | Q %d+%d | Rdy %.0f%% | Up %.1fms\n" % [ss["loaded"], ss["cached"], ss["pending"], ss["staging"], ss["ready_pct"], ss["upload_ms"]]
		+ "BakedHits %d | LODSwaps %d | Stalls>33ms %d" % [ss["sector_hits"], ss["lod_swaps"], _stall_count]
	)
	var tail: Array[String] = []
	var start_i := maxi(0, _stalls.size() - 3)
	for i in range(start_i, _stalls.size()):
		var s: Dictionary = _stalls[i]
		tail.append("t=%.0fs %.0fms %s" % [s["t"], s["ms"], s["cause"]])
	_stalls_label.text = "Recent stalls: " + (", ".join(tail) if not tail.is_empty() else "none")
	_graph.update_data(_hist, _hist_idx, _hist_count)


func export_report() -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://perf_reports"))
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := "user://perf_reports/worldstate_perf_%s.json" % stamp
	var st := get_node_or_null("/root/Settings")
	var payload := {
		"version": ProjectSettings.get_setting("application/config/version", "0.29.0"),
		"timestamp": stamp,
		"device": OS.get_model_name(),
		"os": OS.get_name(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"quality": int(st.quality) if st else -1,
		"device_tier": String(st.device_tier) if st else "",
		"fps": Engine.get_frames_per_second(),
		"frame_ms": _percentiles(),
		"cpu_ms": RenderingServer.viewport_get_measured_render_time_cpu(_vp_rid),
		"gpu_ms": RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid),
		"static_mb": snappedf(OS.get_static_memory_usage() / 1048576.0, 0.1),
		"video_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"scaling_3d": get_viewport().scaling_3d_scale if get_viewport() else 1.0,
		"streaming": _combined_stream(),
		"stall_count": _stall_count,
		"recent_stalls": _stalls,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(payload, "  "))
		f.close()
		if game and game.ui:
			game.ui.toast("Perf report saved: perf_reports/worldstate_perf_%s.json" % stamp, "good")
	return path


class _FrameGraph extends Control:
	var _vals: PackedFloat32Array = PackedFloat32Array()
	var _idx := 0
	var _cnt := 0

	func update_data(vals: PackedFloat32Array, idx: int, cnt: int) -> void:
		_vals = vals
		_idx = idx
		_cnt = cnt
		queue_redraw()

	func _draw() -> void:
		var sz := size
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.03, 0.05, 0.9), true)
		var max_ms := 50.0
		var y16 := sz.y * (1.0 - 16.67 / max_ms)
		var y33 := sz.y * (1.0 - 33.33 / max_ms)
		draw_line(Vector2(0, y16), Vector2(sz.x, y16), Color(0.25, 0.8, 0.45, 0.35), 1.0)
		draw_line(Vector2(0, y33), Vector2(sz.x, y33), Color(0.95, 0.65, 0.25, 0.35), 1.0)
		if _cnt <= 0 or _vals.is_empty():
			return
		var n := _vals.size()
		var bw := sz.x / float(n)
		for i in _cnt:
			var k := (_idx - _cnt + i + n) % n
			var ms := _vals[k]
			var h := clampf(ms / max_ms, 0.02, 1.0) * sz.y
			var col := Color(0.28, 0.88, 0.48) if ms <= 16.7 else (Color(0.96, 0.72, 0.22) if ms <= 33.3 else Color(0.96, 0.3, 0.28))
			draw_rect(Rect2(i * bw, sz.y - h, maxf(bw - 0.5, 1.0), h), col, true)

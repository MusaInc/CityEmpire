extends Node
## Character review rig: the WorldState hero dressed through the real
## in-game path (HeroLook.build → CharacterRig.apply_look), under the game's
## own atmosphere, on a neutral stage, from FIXED cameras keyed to the
## skeleton (so every milestone is shot identically and comparable).
##
##   xvfb-run -a -s "-screen 0 1280x1024x24" godot --rendering-method mobile \
##     --resolution 800x1000 --fixed-fps 30 res://tools/character_lab.tscn -- <outdir> [outfits] [poses]
##
## outfits: comma list of OUTFITS keys (default: all), or catalog for both builds' tops
##          "audit" reads a JSON map of outfit names to look overrides in argument 6.
## poses:   comma list of idle,walk,run,sit,drive,reach,bent,collar,neck_turn,blink,idle_clip
## light:   "daylight", "sunset", "night", "indoor", "game" (the game's atmosphere, default) or "neutral" (flat grey
##          studio: soft key from the camera side, strong ambient, so no
##          shadow can hide a defect; files get a __neutral suffix)
##          "city" opens the actual WorldState wardrobe and captures its views.
##          Add --play and --save=<temporary path> to capture a fresh city.
## views: optional comma list, e.g. three_quarter,face,collar,shoes.
## Files: <outdir>/<outfit>__<pose>__<view>.png and stats.json (triangles,
## draw surfaces, visible meshes, frame-time from the renderer).

const OUTFITS := {
	"b_shoulders": {"body": "b", "face": "hero_noa", "hair": "hair_bun", "top": "top_vest", "top_col": "#6f6570",
		"trousers": "jeans", "pants_col": "#34465d", "shoes": "shoes_classic"},
	"a_shoulders": {"face": "hero_theo", "hair": "hair_crop", "top": "top_vest", "top_col": "#6f6570",
		"trousers": "jeans", "pants_col": "#34465d", "shoes": "shoes_classic"},
	# The baseline in-game outfit (screenshot 2026-11-17): orange shirt, shades.
	"orange_shirt": {"face": "hero_ade", "hair": "hair_crop", "top": "top_shirt", "top_col": "#d9822b",
		"pants_col": "#3d4530", "shoes": "shoes_classic", "head": "head_bare", "eyewear": "face_shades"},
	"tee_cap": {"face": "hero_theo", "hair": "hair_crop", "top": "top_tee", "top_col": "#3f6db3",
		"pants_col": "#c9bc9c", "shoes": "shoes_gum", "head": "head_cap", "eyewear": "face_none"},
	"polo_phones": {"face": "hero_kai", "hair": "hair_fade", "top": "top_polo", "top_col": "#f2f1ec",
		"pants_col": "#1f2d4a", "shoes": "shoes_blackout", "head": "head_phones", "eyewear": "face_none"},
	"blazer": {"face": "hero_malik", "hair": "hair_crop", "top": "top_blazer", "top_col": "#1a1c20",
		"pants_col": "#1a1c20", "shoes": "shoes_blackout", "head": "head_bare", "eyewear": "face_shades"},
	"hoodie": {"face": "hero_ren", "hair": "hair_curls", "top": "top_hoodie", "top_col": "#5d1f2a",
		"pants_col": "#3b3f46", "shoes": "shoes_volt", "head": "head_bare", "eyewear": "face_none"},
	"ade_bare": {"face": "hero_ade", "hair": "hair_natural", "top": "top_jumper", "top_col": "#e8e2d8",
		"pants_col": "#2a2c30", "shoes": "shoes_classic", "head": "head_bare", "eyewear": "face_none"},
	"ade_tee": {"face": "hero_ade", "hair": "hair_natural", "top": "top_tee", "top_col": "#c96f92",
		"pants_col": "#1f2d4a", "shoes": "shoes_classic", "head": "head_bare", "eyewear": "face_none"},
	"rio_skin": {"body": "b", "face": "hero_rio", "hair": "hair_natural", "top": "top_long", "top_col": "#c96f92",
		"pants_col": "#1f2d4a", "shoes": "shoes_classic", "head": "head_bare", "eyewear": "face_none"},
	"rio_bare": {"body": "b", "face": "hero_rio", "hair": "hair_natural", "top": "top_tee", "top_col": "#c96f92",
		"pants_col": "#1f2d4a", "shoes": "shoes_classic", "head": "head_bare", "eyewear": "face_none"},
	"sam_shirt": {"body": "b", "face": "hero_sam", "hair": "hair_pixie", "top": "top_shirt", "top_col": "#3b3f46",
		"pants_col": "#25304a", "shoes": "shoes_blackout", "head": "head_bare", "eyewear": "face_none"},
	"noa_hood": {"body": "b", "face": "hero_noa", "hair": "hair_ponytail", "top": "top_hoodie", "top_col": "#c9c4b8",
		"pants_col": "#3b3f46", "shoes": "shoes_gum", "head": "head_bare", "eyewear": "face_none"},
	"sam_bare": {"body": "b", "face": "hero_sam", "hair": "hair_natural", "top": "top_jumper", "top_col": "#2f4a33",
		"pants_col": "#c9bc9c", "shoes": "shoes_gum", "head": "head_bare", "eyewear": "face_none"},
	"a_workshirt": {"face": "hero_theo", "hair": "hair_crop", "top": "top_shirt", "top_col": "#e7e3d9",
		"trousers": "chinos", "pants_col": "#3a414c", "shoes": "shoes_gum"},
	"b_workshirt": {"body": "b", "face": "hero_rio", "hair": "hair_fade", "top": "top_shirt", "top_col": "#e7e3d9",
		"trousers": "cargo", "pants_col": "#3e463c", "shoes": "shoes_blackout"},
	"a_denim": {"face": "hero_malik", "hair": "hair_fade", "top": "top_bomber", "top_col": "#3e584b",
		"trousers": "jeans", "pants_col": "#355a82", "shoes": "shoes_classic"},
	"a_shorts": {"face": "hero_kai", "hair": "hair_buzz", "top": "top_tee", "top_col": "#8a4645",
		"trousers": "shorts", "pants_col": "#596050", "shoes": "shoes_gum"},
	"a_joggers": {"face": "hero_ren", "hair": "hair_pixie", "top": "top_hoodie", "top_col": "#2e4563",
		"trousers": "joggers", "pants_col": "#515561", "shoes": "shoes_classic"},
	"b_denim": {"body": "b", "face": "hero_jules", "hair": "hair_bun", "top": "top_bomber", "top_col": "#b27e52",
		"trousers": "jeans", "pants_col": "#345275", "shoes": "shoes_blackout"},
	"b_shorts": {"body": "b", "face": "hero_remy", "hair": "hair_pixie", "top": "top_polo", "top_col": "#d6c59a",
		"trousers": "shorts", "pants_col": "#2b343e", "shoes": "shoes_classic"},
	"b_joggers": {"body": "b", "face": "hero_noa", "hair": "hair_ponytail", "top": "top_hoodie", "top_col": "#6c697f",
		"trousers": "joggers", "pants_col": "#58555c", "shoes": "shoes_gum"},
	"jumper": {"face": "hero_ade", "hair": "hair_natural", "top": "top_jumper", "top_col": "#2f4a33",
		"pants_col": "#8a7a5a", "shoes": "shoes_classic", "head": "head_beanie", "eyewear": "face_none"},
}

## Views: [right, up, forward] camera offset in the hero's own frame, the
## joint (or point) aimed at, fov. Full-body views aim at the pelvis.
const CATALOG_COLORS := ["#c96f92", "#3f6db3", "#d9822b", "#2f4a33", "#5d1f2a", "#3b3f46", "#c9c4b8", "#426355"]

const FULL := {
	"front": [Vector3(0, 0.05, 3.9), "pelvis", 30.0],
	"three_quarter": [Vector3(2.6, 0.25, 2.9), "pelvis", 30.0],
	"side": [Vector3(3.9, 0.05, 0), "pelvis", 30.0],
	"rear": [Vector3(0, 0.15, -3.9), "pelvis", 30.0],
	"opposite": [Vector3(-2.6, 0.25, 2.9), "pelvis", 30.0],
}
const CLOSE := {
	"product_top": [Vector3(0.28, 0.06, 1.86), "product_top", 32.0],
	"product_bottom": [Vector3(0.72, 0.11, 2.43), "product_bottom", 28.0],
	"product_footwear": [Vector3(0.36, 0.26, 0.68), "feet", 34.0],
	"product_hair": [Vector3(1.02, 0.17, 0.51), "product_hair", 28.0],
	"upper_front": [Vector3(0.0, 0.06, 1.42), "upper", 31.0],
	"upper_side": [Vector3(1.42, 0.06, 0), "upper", 31.0],
	"upper_rear": [Vector3(0.0, 0.06, -1.42), "upper", 31.0],
	"upper_three_quarter": [Vector3(0.94, 0.06, 1.07), "upper", 31.0],
	"face_front": [Vector3(0, 0.03, .95), "face", 24.0],
	"eyes_close": [Vector3(.048, .012, .40), "brow", 17.0],
	"mouth_close": [Vector3(.11, .0, .42), "mouth", 20.0],
	"gameplay": [Vector3(.43, .95, -3.4), "pelvis", 58.0],
	"face": [Vector3(0.18, 0.04, 0.95), "face", 24.0],
	"face_side": [Vector3(0.95, 0.04, 0.12), "face", 24.0],
	"face_34": [Vector3(0.62, 0.06, 0.72), "face", 24.0],
	"collar": [Vector3(0.12, 0.1, 0.9), "collar", 30.0],
	"chest": [Vector3(0.0, 0.0, 1.25), "chest_mid", 32.0],
	"shoulder": [Vector3(0.75, 0.15, 0.55), "sh_r", 32.0],
	"cuff": [Vector3(0.55, 0.05, 0.45), "wr_r", 28.0],
	"back_collar": [Vector3(0.1, 0.12, -0.9), "collar", 30.0],
	"brows": [Vector3(0.06, 0.06, 0.55), "brow", 24.0],
	"brows_34": [Vector3(0.38, 0.05, 0.42), "brow", 24.0],
	"collar_34": [Vector3(0.45, 0.12, 0.65), "collar", 30.0],
	"collar_side": [Vector3(0.8, 0.08, 0.05), "collar", 30.0],
	"hem_back": [Vector3(0.2, 0.1, -1.0), "hem", 32.0],
	"hem_front": [Vector3(0.25, 0.1, 1.0), "hem", 32.0],
	"lower": [Vector3(0.12, 0.04, 1.58), "lower", 33.0],
	"shoes": [Vector3(0.44, 0.25, 0.77), "feet", 31.0],
	"shoe_back": [Vector3(0.49, 0.22, -0.71), "feet", 31.0],
	"hair_back": [Vector3(0.39, 0.13, -0.75), "face", 27.0],
	"head_left": [Vector3(-0.95, 0.04, 0.12), "face", 24.0],
	"chin_underside": [Vector3(.28, -.34, .58), "jaw_fit", 25.0],
	"jaw_profile": [Vector3(.63, -.08, .045), "jaw_fit", 25.0],
	"hair_front": [Vector3(0, 0.035, 0.94), "hair_fit", 27.0],
	"hair_side": [Vector3(0.94, 0.035, 0), "hair_fit", 27.0],
	"hair_rear": [Vector3(0, 0.035, -0.94), "hair_fit", 27.0],
	"hair_overhead": [Vector3(0.06, 0.84, 0.12), "hair_fit", 32.0],
	"hair_three_quarter": [Vector3(.66, .16, .64), "hair_fit", 28.0],
	"hair_gameplay": [Vector3(1.7, .84, -2.95), "hair_fit", 52.0],
	"hair_distance": [Vector3(4.0, 1.65, -7.5), "hair_fit", 52.0],
}
const POSE_VIEWS := {
	"idle": ["upper_front", "upper_side", "upper_rear", "upper_three_quarter", "front", "three_quarter", "side", "rear", "face", "face_side", "collar", "chest", "shoulder", "cuff", "back_collar", "hem_back", "hem_front", "lower", "shoes", "hair_back"],
	"collar": ["collar", "collar_34", "collar_side", "back_collar", "chest", "shoulder"],
	"head": ["brows", "brows_34", "face", "face_side"],
	"portrait": ["face", "face_side", "face_34"],
	"walk": ["three_quarter", "side", "upper_side", "upper_three_quarter"],
	"run": ["three_quarter", "side", "upper_side", "upper_three_quarter"],
	"walk_pass": ["front", "side"],
	"run_pass": ["front", "side"],
	"drive": ["front", "three_quarter", "side", "rear", "shoulder"],
	"sit": ["front", "three_quarter", "side", "rear"],
	"reach": ["front", "three_quarter", "shoulder"],
	"bent": ["front", "three_quarter", "shoulder", "cuff"],
	"neck_turn": ["hair_front", "hair_side"],
	"blink": ["eyes_close"],
}

@onready var root := get_tree().root
var player: Player
var rig: CharacterRig
var cam: Camera3D
var out := ""
var stats := {}
var neutral := false
var key: DirectionalLight3D
var view_filter := PackedStringArray()
var audit_look: Dictionary
var hair_profile := false


class Bot:
	extends RefCounted
	var move := Vector3.ZERO
	var human_steer := true
	func drive(_p, _dt) -> Dictionary:
		return {"move": move, "aim": Vector3.FORWARD, "grapple": false, "reel": 0.0, "jump": false}


func _ready() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	hair_profile = "--hair-profile" in args
	out = args[0] if args.size() > 0 else "art/character_review/scratch"
	var outfits: Array = Array(args[1].split(",")) if args.size() > 1 and args[1] != "all" else OUTFITS.keys()
	if outfits == ["audit"]:
		var file := FileAccess.open(args[5], FileAccess.READ) if args.size() > 5 else null
		var data = JSON.parse_string(file.get_as_text()) if file != null else null
		if not data is Dictionary or data.is_empty():
			push_error("Expected a JSON object mapping wardrobe audit outfits to look dictionaries")
			get_tree().quit(1)
			return
		audit_look = data
		outfits = audit_look.keys()
	if outfits == ["catalog"]:
		outfits.clear()
		for body in ["a", "b"]:
			for top in HeroLook.tops_for(body):
				outfits.append(body + "_" + top[0])
	if outfits == ["wardrobe_items"]:
		audit_look = _wardrobe_items()
		outfits = audit_look.keys()
	var poses: Array = Array(args[2].split(",")) if args.size() > 2 and args[2] != "all" else POSE_VIEWS.keys().filter(func(k): return k not in ["collar", "head", "portrait", "neck_turn"])
	var lighting := args[3] if args.size() > 3 else "game"
	neutral = lighting == "neutral"
	var indoor := lighting == "indoor"
	if args.size() > 4:
		view_filter = args[4].split(",")
	DirAccess.make_dir_recursive_absolute(out)
	if args.size() > 3 and args[3] == "city":
		await _city_review(outfits)
		return
	if neutral or indoor:
		var we := WorldEnvironment.new()
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.55, 0.56, 0.58)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.75, 0.78, 0.83) if indoor else Color(0.82, 0.82, 0.84)
		env.ambient_light_energy = 0.53 if indoor else 0.9
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		we.environment = env
		root.add_child(we)
		key = DirectionalLight3D.new()
		key.light_energy = 0.63 if indoor else 0.75
		key.light_color = Color(1.0, 0.89, 0.76) if indoor else Color.WHITE
		key.shadow_enabled = true
		root.add_child(key)
	else:
		var atmo := Atmosphere.new()
		root.add_child(atmo)
		if lighting in ["daylight", "overcast", "sunset", "night", "street_night"]:
			var hour: float = {"daylight": 14.0, "overcast": 14.0, "sunset": 19.8, "night": 23.0, "street_night": 23.0}[lighting]
			atmo.configure({"time": hour, "weather": "cloudy" if lighting == "overcast" else "clear"}, null)
		if lighting == "street_night":
			var lamp := OmniLight3D.new()
			lamp.light_color = Color(1.0, .79, .53)
			lamp.light_energy = 1.65
			lamp.omni_range = 6.0
			lamp.position = Vector3(1.05, 2.85, .55)
			root.add_child(lamp)
	if "--no-msaa" in args:
		root.msaa_3d = Viewport.MSAA_DISABLED
	var stage := Node3D.new()
	root.add_child(stage)
	PrototypeWorld.add_box(stage, Vector3(0, -0.5, 0), Vector3(400, 1, 400), Color(0.42, 0.43, 0.45), false, true)
	# A soft, distant backdrop so silhouettes read (same for every milestone).
	PrototypeWorld.add_box(stage, Vector3(0, 20, -60), Vector3(120, 40, 2), Color(0.62, 0.64, 0.67))
	PrototypeWorld.add_box(stage, Vector3(0, 20, 60), Vector3(120, 40, 2), Color(0.62, 0.64, 0.67))
	player = Player.new()
	player.params = load("res://config/empire_params.tres")
	player.swing_enabled = false
	player.everyday = true
	root.add_child(player)
	rig = CharacterRig.new()
	player.add_child(rig)
	rig.set_player(player)
	cam = Camera3D.new()
	cam.near = 0.02
	root.add_child(cam)
	cam.make_current()
	await get_tree().physics_frame
	for o: String in outfits:
		rig.apply_look(HeroLook.build(_look(o)))
		for p: String in poses:
			await _pose(o, p)
	if not stats.is_empty():  # (pose sets without idle, e.g. the neutral collar pass, keep the idle stats)
		var f := FileAccess.open(out + "/stats.json", FileAccess.WRITE)
		f.store_string(JSON.stringify(stats, "  "))
		f.close()
	print("CHARACTER_LAB done ", out)
	get_tree().quit()


func _wardrobe_items() -> Dictionary:
	var result := {}
	var tones := ["#b5b7ad", "#6f879c", "#b8a78d", "#8d7a80", "#777c67", "#e0d9c9"]
	for body in ["a", "b"]:
		var jacket := "top_shirt" if body == "a" else "top_fashion_ribcrop"
		var trousers := "jeans" if body == "a" else "widejeans"
		var shoe := "trainers" if body == "a" else "streettrainers"
		var groups := {"top": HeroLook.tops_for(body), "trousers": HeroLook.bottoms_for(body), "footwear": HeroLook.footwear_for(body)}
		for slot in groups:
			for i in groups[slot].size():
				var id: String = groups[slot][i][0]
				if id == "auto":
					continue
				var bottom_tint := "#3f576e" if "jeans" in id or "denim" in id else ("#877d61" if id in ["chinos", "tailored", "cargo"] else "#404852")
				var view: String = {"top": "product_top", "trousers": "product_bottom",
					"footwear": "product_footwear"}[slot]
				if HeroLook.is_dress(id):
					view = "three_quarter"
				result["%s_%s_%s" % [body, slot, id]] = {"body": body, "top": jacket, "trousers": trousers, "footwear": shoe,
					"top_col": tones[i % tones.size()] if slot == "top" else "#c9c4b8", "pants_col": bottom_tint,
					"shoes": "shoes_gum", "lab_view": view}
				result["%s_%s_%s" % [body, slot, id]][slot] = id
	return result


func _look(o: String) -> Dictionary:
	var l: Dictionary = HeroLook.DEFAULT.duplicate()
	if audit_look.has(o):
		return l.merged(audit_look[o], true)
	if o.begins_with("b_fashion_"):
		l["body"] = "b"
		l["face"] = "hero_noa"
		l["hair"] = "hair_bun"
		var style := o.trim_prefix("b_fashion_").capitalize()
		if style == "Street":
			style = "Streetwear"
		for outfit in HeroLook.FASHION_LOOKS:
			if outfit[0] == style:
				return l.merged(outfit[1], true)
		if style == "Midi":
			return l.merged({"top": "top_fashion_cardigan", "trousers": "midiskirt", "footwear": "boots",
				"top_col": "#775c63", "pants_col": "#414951", "shoes": "shoes_blackout"}, true)
		if style == "Vest":
			return l.merged({"top": "top_fashion_vest", "trousers": "tailoredshorts", "footwear": "boots",
				"top_col": "#bfa88b", "pants_col": "#686657", "shoes": "shoes_gum"}, true)
		if style == "Bodysuit":
			return l.merged({"top": "top_fashion_bodysuit", "trousers": "leggings", "footwear": "streettrainers",
				"top_col": "#67748e", "pants_col": "#343440", "shoes": "shoes_classic"}, true)
		return l.merged({"top": "top_fashion_crop", "trousers": "miniskirt", "footwear": "streettrainers",
			"top_col": "#e2c4c2", "pants_col": "#374d6c"}, true)
	if o.get_slice("_", 1) == "top":
		l["body"] = o.left(1)
		l["face"] = "hero_rio" if l["body"] == "b" else "hero_ade"
		l["top"] = o.substr(2)
		for i in HeroLook.TOPS.size():
			if HeroLook.TOPS[i][0] == l["top"]:
				l["top_col"] = CATALOG_COLORS[i]
				break
		return l
	for k in OUTFITS[o]:
		l[k] = OUTFITS[o][k]
	return l


func _city_review(outfits: Array) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var game := (load("res://scenes/main.tscn") as PackedScene).instantiate() as EmpireGame
	root.add_child(game)
	while not game.startup_ready:
		await get_tree().process_frame
	if game.state == "title":
		game._play()
	game.ui.close_panel(true)
	if not audit_look.is_empty():
		var owned := Wardrobe.owned(game.empire.flags)
		for outfit: Dictionary in audit_look.values():
			for key in ["top", "trousers", "footwear", "shoes", "accessory"]:
				if outfit.has(key) and outfit[key] not in owned:
					owned.append(outfit[key])
	for i in 15:
		await get_tree().physics_frame
	game.ui.open_style()
	for o: String in outfits:
		if audit_look.has(o):
			game.ui._style_tab = String(audit_look[o].get("lab_tab", "looks"))
		else:
			game.ui._style_tab = "tops" if o.begins_with("a_") or o.begins_with("b_") else "character"
		game.ui._style_set(_look(o))
		for view in [["portrait", true, 0.24], ["outfit", false, -0.22], ["rear", false, PI - 0.3]]:
			if not view_filter.is_empty() and not view[0] in view_filter:
				continue
			game.ui._style_portrait = view[1]
			game.ui._style_orbit = view[2]
			game.ui._style_frame()
			game.ui._update_style_zoom()
			for i in 10:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/%s__wardrobe_%s.png" % [out, o, view[0]])
	game.ui._close_style()
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + "/street.png")
	print("CHARACTER_LAB city done ", out)
	get_tree().quit()


func _freeze(on: bool) -> void:
	var m := Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT
	player.process_mode = m
	rig.process_mode = m


func _pose(o: String, p: String) -> void:
	RenderingServer.render_loop_enabled = false
	_freeze(false)
	var bot := Bot.new()
	player.bot = bot
	player.respawn(Vector3(0, 1.0, 0))
	player.s.velocity = Vector3.ZERO
	rig.set_facing(Vector3.FORWARD)
	match p:
		"walk", "run", "walk_pass", "run_pass":
			bot.move = Vector3.FORWARD * (0.24 if p.begins_with("walk") else 0.76)
			# Settle into the stride, then stop on a passing-contact frame
			# (one foot well ahead): the most legible stride pose.
			for i in 75:
				await get_tree().process_frame
			var best := -1.0
			for i in 40:
				await get_tree().process_frame
				var j := rig.joint_positions()
				var spread: float = absf((j["an_l"] - j["an_r"]).dot(rig._facing))
				if p.ends_with("_pass"):
					if spread < 0.10:
						break
				elif spread > best * 0.97 and i > 20:
					break
				best = maxf(best, spread)
		_:
			for i in 50:
				await get_tree().process_frame
	if p == "idle_clip":
		await _capture_idle_clip(o)
		player.bot = null
		return
	_freeze(true)
	if p == "blink" and rig._blink_index >= 0:
		rig._face_mesh.set_blend_shape_value(rig._blink_index, 1.0)
	if p in ["drive", "sit", "reach", "bent", "neck_turn"]:
		_set_pose(p)
	RenderingServer.render_loop_enabled = true
	await get_tree().process_frame
	var views: Array = Array(view_filter) if audit_look.has(o) and not view_filter.is_empty() else POSE_VIEWS[p]
	if audit_look.get(o, {}).has("lab_view"):
		views = [audit_look[o]["lab_view"]]
	for v: String in views:
		if not view_filter.is_empty() and v not in view_filter:
			continue
		_aim(v)
		for i in (2 if audit_look.has(o) else 3):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s__%s__%s%s.png" % [out, o, p, v, "__neutral" if neutral else ""])
	if p == "idle":
		stats[o] = _measure()
		if hair_profile:
			stats[o]["hair_profile"] = await _profile_hair(o)
	player.bot = null


func _capture_idle_clip(outfit: String) -> void:
	var frames := "%s/%s_idle_clip" % [out, outfit]
	DirAccess.make_dir_recursive_absolute(frames)
	rig._next_blink = 0.62
	rig._gaze_next = 0.40
	_aim("eyes_close")
	RenderingServer.render_loop_enabled = true
	for frame in 82:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/f_%04d.png" % [frames, frame])


## Static test poses (pivot rotations, as the gameplay animation sets them).
func _set_pose(p: String) -> void:
	var q := {}
	for b in CharacterRig.BONES:
		q[b] = Quaternion.IDENTITY
	match p:
		"neck_turn":
			q["neck"] = CharacterRig._ry(deg_to_rad(12.0)) * CharacterRig._rx(deg_to_rad(-4.0))
			q["head"] = CharacterRig._ry(deg_to_rad(25.0)) * CharacterRig._rx(deg_to_rad(-6.0))
		"drive":  # seated at a wheel: thighs level, shins down, hands at 10-and-2
			for sd in ["l", "r"]:
				var sx := -1.0 if sd == "l" else 1.0
				q["thigh_" + sd] = CharacterRig._rx(deg_to_rad(88.0)) * CharacterRig._rz(sx * deg_to_rad(6.0))
				q["shin_" + sd] = CharacterRig._rx(deg_to_rad(-80.0))
				q["upper_arm_" + sd] = CharacterRig._rx(deg_to_rad(42.0)) * CharacterRig._rz(sx * deg_to_rad(12.0))
				q["forearm_" + sd] = CharacterRig._rx(deg_to_rad(48.0))
			q["spine"] = CharacterRig._rx(deg_to_rad(-6.0))
			rig.bones["hips"].position = CharacterRig.BONES["hips"][1] - Vector3(0, 0.9 + 0.42, 0)
		"sit":
			for sd in ["l", "r"]:
				var sx := -1.0 if sd == "l" else 1.0
				q["thigh_" + sd] = CharacterRig._rx(deg_to_rad(91.0)) * CharacterRig._rz(sx * deg_to_rad(3.0))
				q["shin_" + sd] = CharacterRig._rx(deg_to_rad(-90.0))
				q["upper_arm_" + sd] = CharacterRig._rx(deg_to_rad(19.0)) * CharacterRig._rz(sx * deg_to_rad(8.0))
				q["forearm_" + sd] = CharacterRig._rx(deg_to_rad(58.0))
			rig.bones["hips"].position = CharacterRig.BONES["hips"][1] - Vector3(0, 0.9 + 0.42, 0)
		"reach":  # left arm straight out to the side, right arm reaching forward
			q["upper_arm_l"] = CharacterRig._rz(deg_to_rad(-88.0))
			q["upper_arm_r"] = CharacterRig._rx(deg_to_rad(92.0)) * CharacterRig._rz(deg_to_rad(8.0))
			q["chest"] = CharacterRig._ry(deg_to_rad(-6.0))
		"bent":  # elbows hard bent: left hand to the shoulder, right hand raised (phone / wave)
			q["upper_arm_l"] = CharacterRig._rx(deg_to_rad(25.0)) * CharacterRig._rz(deg_to_rad(-14.0))
			q["forearm_l"] = CharacterRig._rx(deg_to_rad(130.0))
			q["upper_arm_r"] = CharacterRig._rz(deg_to_rad(75.0))
			q["forearm_r"] = CharacterRig._rz(deg_to_rad(105.0))
	for b in q:
		(rig.bones[b] as Node3D).quaternion = q[b]
	rig._sync_skeleton()


func _aim(v: String) -> void:
	var spec: Array = FULL[v] if FULL.has(v) else CLOSE[v]
	var j := rig.joint_positions()
	var fwd: Vector3 = rig._facing
	fwd.y = 0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	var target: Vector3
	match spec[1]:
		"upper":
			target = (j["chest"] as Vector3).lerp(j["neck"], 0.22)
		"face":
			target = (j["neck"] as Vector3).lerp(j["head"], 0.5) + fwd * 0.05
		"jaw_fit":
			target = (j["neck"] as Vector3).lerp(j["head"], 0.28) + fwd * .062
		"hair_fit":
			target = (j["neck"] as Vector3).lerp(j["head"], 0.48) + fwd * 0.027
		"collar":
			target = (j["neck"] as Vector3) + Vector3(0, -0.03, 0)
		"chest_mid":
			target = (j["chest"] as Vector3).lerp(j["neck"], 0.45)
		"product_top":
			target = (j["pelvis"] as Vector3).lerp(j["neck"], 0.55)
		"product_bottom":
			target = (j["pelvis"] as Vector3).lerp((j["an_l"] as Vector3).lerp(j["an_r"], 0.5), 0.49)
		"product_hair":
			target = (j["neck"] as Vector3).lerp(j["head"], 0.52) - Vector3.UP * .005 - fwd * .012
		"mouth":
			target = (j["neck"] as Vector3).lerp(j["head"], 0.32) + fwd * 0.082
		"brow":
			target = (j["neck"] as Vector3).lerp(j["head"], 0.62) + fwd * 0.07
		"hem":
			target = (j["pelvis"] as Vector3) + Vector3(0, -0.06, 0)
		"lower":
			target = (j["pelvis"] as Vector3).lerp((j["an_l"] as Vector3).lerp(j["an_r"], 0.5), 0.50)
		"feet":
			target = (j["an_l"] as Vector3).lerp(j["an_r"], 0.5) + fwd * 0.08
		"pelvis":
			# Full-body views frame the whole figure: aim at mid-height.
			target = Vector3((j["pelvis"] as Vector3).x, lerpf(player.global_position.y, (j["pelvis"] as Vector3).y, 0.5), (j["pelvis"] as Vector3).z)
		_:
			target = j[spec[1]]
	var off: Vector3 = spec[0]
	if spec[1] == "feet":
		var spread := (j["an_l"] as Vector3).distance_to(j["an_r"])
		off *= 1.0 + clampf((spread - 0.28) * 1.8, 0.0, 0.95)
	cam.fov = spec[2]
	cam.global_position = target + right * off.x + Vector3.UP * off.y + fwd * off.z
	cam.look_at(target, Vector3.UP)
	if key:
		# key light from just above and beside the camera: everything the camera sees is lit
		var from := (cam.global_position - target).normalized() + Vector3.UP * 0.6 + right * 0.25
		key.look_at_from_position(target + from, target, Vector3.UP)


func _profile_hair(outfit: String) -> Dictionary:
	_aim("hair_three_quarter")
	var hairs: Array[MeshInstance3D] = []
	for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
		if mesh.is_visible_in_tree() and (mesh.name.begins_with("Hair_") or mesh.name.begins_with("Groom_")):
			hairs.append(mesh)
	var viewport := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	var times := {}
	for shown in [true, false, false, true]:
		var label := "shown" if shown else "hidden"
		if not times.has(label):
			times[label] = []
		for mesh in hairs:
			mesh.visible = shown
		for i in 18:
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			if i >= 6:
				times[label].append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
	var result := {}
	for label in times:
		times[label].sort()
		result["viewport_ms_" + label] = times[label][times[label].size() / 2]
	for mesh in hairs:
		mesh.visible = true
	result["geometry_overdraw"] = await _hair_overdraw(outfit, hairs)
	return result


func _hair_overdraw(outfit: String, hairs: Array[MeshInstance3D]) -> Dictionary:
	# Red counts submitted fragments. Green counts fragments surviving the
	# coverage test, before early depth and per-sample MSAA rejection.
	const TEST_LAYER := 1 << 19
	const INCREMENT := 0.02
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_add, fog_disabled;
uniform sampler2D strand_map : filter_linear_mipmap, repeat_enable;
uniform int coverage_mode = 0;
uniform float cutoff = 0.0;
void fragment() {
	float retained = 1.0;
	if (coverage_mode == 1) {
		retained = step(cutoff, texture(strand_map, UV).a * UV2.x);
	} else if (coverage_mode == 2) {
		retained = step(0.015, smoothstep(0.015, 0.76, 1.0 - UV2.y));
	} else if (coverage_mode == 3) {
		retained = step(0.27, texture(strand_map, UV).a * (1.0 - UV2.y));
	}
	ALBEDO = vec3(0.02, 0.02 * retained, 0.0);
	ALPHA = 1.0;
}
"""
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var old_mask := cam.cull_mask
	var old_env := cam.environment
	var old_msaa: int = root.msaa_3d
	var mesh_states := []
	for mesh in hairs:
		var old_surfaces: Array[Material] = []
		mesh_states.append([mesh.layers, old_surfaces])
		mesh.layers = TEST_LAYER
		for surface in mesh.mesh.get_surface_count():
			var original := mesh.get_surface_override_material(surface) as ShaderMaterial
			old_surfaces.append(original)
			var counter := ShaderMaterial.new()
			counter.shader = shader
			if original != null:
				match original.shader.resource_path.get_file():
					"hero_hair_direct.gdshader":
						counter.set_shader_parameter("coverage_mode", 1)
						counter.set_shader_parameter("strand_map", original.get_shader_parameter("albedo_map"))
						counter.set_shader_parameter("cutoff", original.get_shader_parameter("coverage_cutoff"))
					"hero_hair_rebuilt.gdshader":
						counter.set_shader_parameter("coverage_mode", 1)
						counter.set_shader_parameter("strand_map", original.get_shader_parameter("albedo_map"))
						counter.set_shader_parameter("cutoff", 0.30 if original.get_shader_parameter("strand_cards") else 0.15)
					"hero_scalp_fade.gdshader":
						counter.set_shader_parameter("coverage_mode", 2)
					"hero_hair_cards.gdshader":
						counter.set_shader_parameter("coverage_mode", 3)
						counter.set_shader_parameter("strand_map", original.get_shader_parameter("albedo_map"))
			mesh.set_surface_override_material(surface, counter)
	root.msaa_3d = Viewport.MSAA_DISABLED
	cam.cull_mask = TEST_LAYER
	cam.environment = environment
	for i in 5:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	var frame: Image = root.get_texture().get_image()
	frame.save_png("%s/%s__projected_hair_layers.png" % [out, outfit])
	var n := 0
	var sum := 0
	var peak := 0
	var covered_pixels := 0
	var covered_sum := 0
	var covered_peak := 0
	for y in frame.get_height():
		for x in frame.get_width():
			var colour := frame.get_pixel(x, y).srgb_to_linear()
			var layers := roundi(colour.r / INCREMENT)
			var covered := roundi(colour.g / INCREMENT)
			if layers > 0:
				n += 1
				sum += layers
				peak = maxi(peak, layers)
			if covered > 0:
				covered_pixels += 1
				covered_sum += covered
				covered_peak = maxi(covered_peak, covered)
	for i in hairs.size():
		var mesh := hairs[i]
		mesh.layers = mesh_states[i][0]
		for surface in mesh.mesh.get_surface_count():
			mesh.set_surface_override_material(surface, mesh_states[i][1][surface])
	root.msaa_3d = old_msaa
	cam.cull_mask = old_mask
	cam.environment = old_env
	return {"pixels": n, "mean_layers": float(sum) / maxi(1, n), "max_layers": peak,
		"covered_pixels": covered_pixels, "mean_covered_layers": float(covered_sum) / maxi(1, covered_pixels),
		"max_covered_layers": covered_peak}


func _measure() -> Dictionary:
	var tris := 0
	var surfaces := 0
	var meshes := []
	for mi in rig.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.is_visible_in_tree() or m.mesh == null:
			continue
		meshes.append(String(m.name))
		for s in m.mesh.get_surface_count():
			surfaces += 1
			var a := m.mesh.surface_get_arrays(s)
			var idx = a[Mesh.ARRAY_INDEX]
			tris += (idx.size() if idx != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return {"triangles": tris, "draw_surfaces": surfaces, "meshes": meshes,
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"texture_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1)}

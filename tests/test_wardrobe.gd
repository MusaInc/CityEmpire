extends RefCounted


func test_legacy_and_saved_looks_keep_their_identity(t) -> void:
	var flags := {"look": {"body": "b", "top": "top_fashion_ribcrop", "trousers": "fitjeans",
		"footwear": "streettrainers", "top_col": "#c9c4b8", "pants_col": "#25304a"}}
	var old := HeroLook.current(flags)
	t.check(old["hairstyle"] == "bun" and old["trousers"] == "fitjeans", "legacy Jules outfit keeps its garments and default hair")
	HeroLook.change(flags, {"hairstyle": "ponytail"})
	Wardrobe.save_outfit(flags, HeroLook.current(flags))
	HeroLook.change(flags, {"body": "a", "trousers": "cargo"})
	HeroLook.change(flags, {"body": "b"})
	var restored := HeroLook.current(flags)
	var saved: Dictionary = flags["outfits"][0]
	t.check(restored["hairstyle"] == "ponytail" and restored["pants_col"] == old["pants_col"], "switching heroes restores Jules's hair and colour")
	t.check(HeroLook.build(saved)["hair_style"] == "ponytail" and HeroLook.build(saved)["hero"] == "jules", "saved look selects the rig's intended hair and face")


func test_playable_jules_includes_each_hair_mesh(t) -> void:
	var scene := load("res://assets/models/character_b.glb") as PackedScene
	var character := scene.instantiate()
	for item in HeroLook.JULES_HAIR:
		var style: String = item[0]
		t.check(character.find_child("Hair_%s_jules" % style, true, false) != null, style + " has a scalp support mesh")
		t.check(character.find_child("Groom_%s_jules" % style, true, false) != null, style + " has close-range strands")
	var boots := character.find_child("Footwear_boots", true, false) as MeshInstance3D
	t.check(boots != null and boots.find_blend_shape_by_name("Under_Trousers") >= 0, "boots have a fitted trouser shaft")
	character.free()

	var rig := CharacterRig.new()
	t.root.add_child(rig)
	rig.apply_look(HeroLook.build({"body": "b", "hairstyle": "shoulder"}))
	var scalp := rig.find_child("Hair_shoulder_jules", true, false) as MeshInstance3D
	var locks := rig.find_child("Groom_shoulder_jules", true, false) as MeshInstance3D
	t.check(scalp != null and locks != null and scalp.visible and locks.visible, "the loose style shows its crown and locks")
	if scalp != null and locks != null:
		var cutout := locks.get_surface_override_material(0) as ShaderMaterial
		t.check(cutout != null and cutout.shader.resource_path.ends_with("/hero_hair_cards.gdshader"),
			"the loose locks use the strand cutout shader")
		t.check(cutout == scalp.get_surface_override_material(0), "the loose crown and locks share their strand material")
		t.check(is_zero_approx(locks.visibility_range_end), "gameplay camera zoom keeps the full shoulder-length silhouette")
		t.check(rig._eye_material != null, "the visible face registers its paired eye material")
		if rig._eye_material != null:
			rig._standing = true
			rig._gaze_goal = Vector2(.31, -.09)
			rig._update_eye_gaze(1.0 / 30.0)
			var glance: Vector2 = rig._eye_material.get_shader_parameter("eye_gaze")
			t.check(glance.length() > 0.005 and glance.length() < 0.075, "idle gaze reaches the eye shader with bounded motion")
		var crown_uv: PackedVector2Array = scalp.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
		var has_feathered_edge := false
		for uv in crown_uv:
			if uv.y > 0.6:
				has_feathered_edge = true
				break
		t.check(has_feathered_edge, "the crown exports its feathered hairline opacity")
		var weights: PackedFloat32Array = locks.mesh.surface_get_arrays(0)[Mesh.ARRAY_WEIGHTS]
		var tip_blend := false
		for weight in weights:
			if weight > 0.20 and weight < 0.40:
				tip_blend = true
				break
		t.check(weights.count(1.0) > 0 and tip_blend, "the roots stay fully head-weighted and the ends blend toward the shoulders")
		if cutout != null:
			var turned := Basis(Vector3.UP, 0.38)
			rig._update_loose_hair(1.0 / 60.0, Basis.IDENTITY, 0.0)
			rig._update_loose_hair(1.0 / 60.0, turned, 0.0)
			var drag: Vector3 = cutout.get_shader_parameter("cloth_drag")
			t.check(drag.length() > 0.001 and drag.length() <= 0.22, "a head turn drives bounded hair lag")
			for frame in 100:
				rig._update_loose_hair(1.0 / 60.0, turned, 0.0)
			drag = cutout.get_shader_parameter("cloth_drag")
			t.check(drag.length() < 0.001, "hair settles when the head stops turning")
	rig.apply_look(HeroLook.build({"body": "b", "trousers": "chinos", "footwear": "boots"}))
	boots = rig.find_child("Footwear_boots", true, false) as MeshInstance3D
	var ankles := rig.find_child("Fashion_Cropped_Ankles", true, false) as MeshInstance3D
	var shaft := boots.find_blend_shape_by_name("Under_Trousers")
	t.check(boots.visible and boots.get_blend_shape_value(shaft) > 0.99 and not ankles.visible, "trousers show the fitted boot without the overlapping ankle mesh")
	rig.apply_look(HeroLook.build({"body": "b", "trousers": "utilitymini", "footwear": "boots"}))
	t.near(boots.get_blend_shape_value(shaft), 0.0, 0.001, "skirts keep the full boot shaft")
	rig.free()

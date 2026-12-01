extends RefCounted


func test_legacy_saved_looks_keep_their_wardrobe(t) -> void:
	var flags := {"look": {"body": "b", "top": "top_fashion_ribcrop", "trousers": "fitjeans",
		"footwear": "streettrainers", "top_col": "#c9c4b8", "pants_col": "#25304a", "hairstyle": "ponytail"}}
	var old := HeroLook.current(flags)
	t.check(old["trousers"] == "fitjeans" and not old.has("hairstyle"), "legacy style is discarded and garments are preserved")
	Wardrobe.save_outfit(flags, old)
	HeroLook.change(flags, {"body": "a", "trousers": "cargo"})
	HeroLook.change(flags, {"body": "b"})
	var restored := HeroLook.current(flags)
	var saved: Dictionary = flags["outfits"][0]
	t.check(restored["pants_col"] == old["pants_col"] and not saved.has("hairstyle"), "stored looks keep clothing colours")
	t.check(HeroLook.build(saved)["hair_style"] == "integrated" and HeroLook.build(saved)["hero"] == "jules",
		"saved look selects Jules's integrated head")


func test_jules_head_has_integrated_hair_and_preserves_expression(t) -> void:
	var rig := CharacterRig.new()
	t.root.add_child(rig)
	rig.apply_look(HeroLook.build({"body": "b", "hairstyle": "shoulder"}))
	var face := rig.find_child("Face_jules", true, false) as MeshInstance3D
	t.check(face != null and face.visible and face.skin != null, "Jules has one visible skinned head")
	for mesh: MeshInstance3D in rig.skeleton.find_children("*_jules", "MeshInstance3D", true, false):
		t.check(not mesh.name.begins_with("Hair_") and not mesh.name.begins_with("Groom_"),
			"Jules has no legacy hair mesh: " + String(mesh.name))
	var bun := rig.find_child("JulesHair_Bun", true, false) as MeshInstance3D
	var strands := rig.find_child("JulesHair_Detail", true, false) as MeshInstance3D
	for piece in [bun, strands]:
		t.check(piece != null and piece.visible and piece.skin != null,
			"Jules's tied hair is visible and follows the head skeleton")
		if piece != null:
			var material := piece.get_surface_override_material(0) as ShaderMaterial
			t.check(material != null and material.shader != null, "tied hair uses its strand material")
	if strands != null:
		t.check(strands.visibility_range_end > 0.0 and strands.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"fine strands are limited to close views")
	var covered := HeroLook.build({"body": "b"})
	covered["mask"] = "courier"
	rig.apply_look(covered)
	if bun != null and strands != null:
		t.check(not bun.visible and not strands.visible, "the full mask hides the hair additions")
	rig.apply_look(HeroLook.build({"body": "b"}))
	if bun != null and strands != null:
		t.check(bun.visible and strands.visible, "the bare head restores the tied hair")
	t.check(rig._direct_groom.is_empty(), "Jules has no experimental groom or spring load")
	if face != null:
		t.check(face.find_blend_shape_by_name("Blink") >= 0 and face.find_blend_shape_by_name("Smile") >= 0,
			"the head keeps its facial expressions")
		var material := face.get_surface_override_material(0) as ShaderMaterial
		t.check(material != null and material.get_shader_parameter("photo_head_surface") == 1
			and material.get_shader_parameter("roughness_map") != null, "the head uses the integrated scalp mask")
	t.check(rig._eye_material != null, "the face registers its paired eye material")
	if rig._eye_material != null:
		rig._standing = true
		rig._gaze_goal = Vector2(.31, -.09)
		rig._update_eye_gaze(1.0 / 30.0)
		var glance: Vector2 = rig._eye_material.get_shader_parameter("eye_gaze")
		t.check(glance.length() > 0.005 and glance.length() < 0.075, "idle gaze reaches the eye shader")
	rig.apply_look(HeroLook.build({"body": "b", "trousers": "chinos", "footwear": "boots"}))
	var boots = rig.find_child("Footwear_boots", true, false) as MeshInstance3D
	var ankles := rig.find_child("Fashion_Cropped_Ankles", true, false) as MeshInstance3D
	var shaft := boots.find_blend_shape_by_name("Under_Trousers")
	t.check(boots.visible and boots.get_blend_shape_value(shaft) > 0.99 and not ankles.visible, "trousers show the fitted boot without the overlapping ankle mesh")
	rig.apply_look(HeroLook.build({"body": "b", "trousers": "utilitymini", "footwear": "boots"}))
	t.near(boots.get_blend_shape_value(shaft), 0.0, 0.001, "skirts keep the full boot shaft")
	rig.free()

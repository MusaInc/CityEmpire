extends RefCounted


func test_ade_approved_groom_is_default_and_respects_hat_fit(t) -> void:
	var rig := CharacterRig.new()
	t.root.add_child(rig)
	rig.apply_look(HeroLook.build({"body": "a"}))
	for kind in ["base", "cards"]:
		var mesh := rig.find_child("Hair_direct_%s_ade" % kind, true, false) as MeshInstance3D
		t.check(mesh != null and mesh.visible and mesh.skin != null, "Ade loads his approved " + kind)
	var original := rig.find_child("Groom_crop_ade", true, false) as MeshInstance3D
	t.check(original != null and not original.visible, "Ade shows the approved groom by default")
	t.check(_active_springs(rig) == 3, "the approved crop uses its three spring joints")

	rig.apply_look(HeroLook.build({"body": "a", "head": "head_cap"}))
	var ade := rig.find_child("Hair_direct_cards_ade", true, false) as MeshInstance3D
	t.check(ade != null and not ade.visible and _active_springs(rig) == 0, "a fitted cap uses fitted hair")
	rig.apply_look(HeroLook.build({"body": "a"}))
	t.check(ade != null and ade.visible and _active_springs(rig) == 3, "removing the cap restores the approved groom")
	rig.free()


func _active_springs(rig: CharacterRig) -> int:
	var count := 0
	for spring in rig._direct_groom.get("springs", []):
		count += int(spring.active)
	return count

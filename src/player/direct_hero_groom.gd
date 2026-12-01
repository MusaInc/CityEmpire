extends RefCounted

const Wiggle := preload("res://src/player/third_party/wigglebone/wiggle_rotation_modifier_3d.gd")
const WiggleProperties := preload("res://src/player/third_party/wigglebone/wiggle_rotation_properties_3d.gd")
const ROOT := "res://assets/models/direct_hair/"


static func install(target: Skeleton3D, light_layer: int) -> Dictionary:
	var packed := load(ROOT + "ade.glb") as PackedScene
	if packed == null:
		return {}
	var asset := packed.instantiate()
	var donors := asset.find_children("*", "Skeleton3D", true, false)
	if donors.size() != 1 or target.find_bone("b_head") < 0:
		asset.free()
		return {}
	var donor := donors[0] as Skeleton3D
	var meshes: Array[MeshInstance3D] = []
	for mesh: MeshInstance3D in donor.find_children("Hair_direct_*", "MeshInstance3D", true, false):
		if mesh.skin != null and mesh.mesh != null:
			meshes.append(mesh)
	if meshes.size() != 2:
		asset.free()
		return {}

	var springs: Array[SkeletonModifier3D] = []
	for index in donor.get_bone_count():
		var bone_name := donor.get_bone_name(index)
		if not bone_name.begins_with("b_direct_"):
			continue
		var parent_index := target.find_bone(donor.get_bone_name(donor.get_bone_parent(index)))
		var bone := target.add_bone(bone_name)
		target.set_bone_parent(bone, parent_index)
		target.set_bone_rest(bone, donor.get_bone_rest(index))
		target.reset_bone_pose(bone)
		var settings := WiggleProperties.new()
		settings.spring_freq = 8.0
		settings.angular_damp = 13.0
		settings.linear_scale = 70.0
		settings.swing_span = deg_to_rad(4.0)
		var spring := Wiggle.new()
		spring.properties = settings
		spring.bone_name = bone_name
		spring.active = false
		target.add_child(spring)
		springs.append(spring)

	for mesh in meshes:
		# glTF imports can use indexed or named binds. Resolve indexed binds
		# before moving the mesh from its authoring skeleton.
		var skin := mesh.skin.duplicate() as Skin
		for i in skin.get_bind_count():
			if skin.get_bind_name(i).is_empty():
				skin.set_bind_name(i, donor.get_bone_name(skin.get_bind_bone(i)))
		mesh.skin = skin
		mesh.get_parent().remove_child(mesh)
		mesh.owner = null
		target.add_child(mesh)
		mesh.skeleton = NodePath("..")
		mesh.hide()
		mesh.layers |= light_layer
		if mesh.name.begins_with("Hair_direct_cards"):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mesh.visibility_range_end = 10.5
			mesh.visibility_range_end_margin = 0.65
	asset.free()
	return {"meshes": meshes, "springs": springs}

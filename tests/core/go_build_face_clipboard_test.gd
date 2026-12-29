## Tests for [GoBuildFaceClipboard].
@tool
extends GdUnitTestSuite

const _CLIPBOARD_SCRIPT := preload("res://addons/go_build/core/go_build_face_clipboard.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")

var _clipboard: GoBuildFaceClipboard


func before_test() -> void:
	_clipboard = GoBuildFaceClipboard.new()


func _node(uv_mode := GoBuildFace.UvMode.NONE) -> GoBuildMeshInstance:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	node.auto_uv_mode = uv_mode
	add_child(node)
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	return node


func _paste(node: GoBuildMeshInstance) -> Array[int]:
	return GoBuildFaceClipboard.add_to(node.go_build_mesh, _clipboard.faces_for(node))


func _corners(node: GoBuildMeshInstance, face: int) -> Array:
	return node.go_build_mesh.faces[face].vertex_indices.map(
			func(index: int) -> Vector3: return node.go_build_mesh.vertices[index])


func test_pasted_faces_are_loose_and_together() -> void:
	var node := _node()
	var mesh: GoBuildMesh = node.go_build_mesh
	assert_bool(_clipboard.is_empty()).is_true()
	# Two faces that share an edge.
	var pair: Array[int] = mesh.edges[0].face_indices.duplicate()
	var corners: Array = _corners(node, pair[0])
	_clipboard.copy(node, pair)
	assert_bool(_clipboard.is_empty()).is_false()
	assert_int(mesh.faces.size()).is_equal(6)
	assert_array(_paste(node)).contains_exactly([6, 7])
	assert_int(mesh.vertices.size()).is_equal(14)
	assert_bool(_corners(node, 6) == corners or _corners(node, 7) == corners).is_true()
	# In the same place, but moving one does not move the other.
	var old: Dictionary = {}
	for face: int in 6:
		for index: int in mesh.faces[face].vertex_indices:
			old[mesh.coincident_groups[index]] = true
	for face: int in [6, 7]:
		for index: int in mesh.faces[face].vertex_indices:
			assert_bool(old.has(mesh.coincident_groups[index])).is_false()
	# Each paste is loose from the last one too.
	assert_array(_paste(node)).contains_exactly([8, 9])
	assert_int(mesh.faces[8].part).is_not_equal(mesh.faces[6].part)


func test_the_copy_does_not_change_with_what_it_is_from() -> void:
	var node := _node()
	_clipboard.copy(node, [0])
	var corners: Array = _corners(node, 0)
	node.go_build_mesh.vertices.fill(Vector3.ZERO)
	node.free()
	var other := _node()
	_paste(other)
	assert_array(_corners(other, 6)).contains_exactly(corners)


func test_materials_textures_and_size_are_kept_in_another_node() -> void:
	var red := StandardMaterial3D.new()
	var blue := StandardMaterial3D.new()
	var node := _node(GoBuildFace.UvMode.PLANAR)
	node.auto_uv_scale = 3.0
	node.go_build_mesh.material_slots.assign([blue, red])
	node.go_build_mesh.faces[2].material_index = 1
	node._apply_auto_uv()
	node.scale = Vector3(2.0, 2.0, 2.0)
	node.position = Vector3(50, 0, 0)
	_clipboard.copy(node, [2])
	var other := _node(GoBuildFace.UvMode.PLANAR)
	other.go_build_mesh.material_slots.assign([blue])
	_paste(other)
	var mesh: GoBuildMesh = other.go_build_mesh
	assert_object(mesh.material_slots[mesh.faces[6].material_index]).is_same(red)
	assert_float(mesh.faces[6].uv_scale).is_equal(3.0)
	assert_int(mesh.faces[6].uv_projection_mode).is_equal(GoBuildFace.UvMode.PLANAR)
	assert_int(mesh.faces[0].uv_projection_mode).is_equal(GoBuildFace.UvMode.NONE)
	# Twice as big as in the mesh, as it was in the scene, and near the other node.
	for i: int in 4:
		assert_vector(_corners(other, 6)[i]).is_equal_approx(
				_corners(node, 2)[i] * 2.0, Vector3.ONE * 1e-4)


func test_keys_work_only_with_something_to_copy_or_paste() -> void:
	var drawer: GoBuildFaceDrawer = auto_free(GoBuildFaceDrawer.new())
	add_child(drawer)
	var node := _node()
	drawer.set_target(node)
	node.selection.set_mode(SelectionManager.Mode.FACE)
	drawer.trigger_copy()
	assert_bool(drawer.can_paste()).is_false()
	node.selection.select_face(1)
	drawer.trigger_copy()
	assert_bool(drawer.can_paste()).is_true()
	assert_bool(drawer._paste_btn.disabled).is_false()
	node.selection.set_mode(SelectionManager.Mode.EDGE)
	assert_bool(drawer.can_paste()).is_false()

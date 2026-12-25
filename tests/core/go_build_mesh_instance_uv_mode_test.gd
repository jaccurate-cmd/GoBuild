## Smoke tests for GoBuildMeshInstance auto UV mode routing.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _SEL_MGR_SCRIPT       := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")


func _make_single_quad_mesh() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 1.0),
		Vector3(1.0, 0.0, 1.0),
		Vector3(1.0, 0.0, 0.0),
	]
	var face := GoBuildFace.new()
	face.vertex_indices = [0, 1, 2, 3]
	mesh.faces = [face]
	return mesh


func _make_two_quad_mesh() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		# left quad (x in [0..1])
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 1.0),
		Vector3(1.0, 0.0, 1.0),
		Vector3(1.0, 0.0, 0.0),
		# right quad (x in [10..11])
		Vector3(10.0, 0.0, 0.0),
		Vector3(10.0, 0.0, 1.0),
		Vector3(11.0, 0.0, 1.0),
		Vector3(11.0, 0.0, 0.0),
	]
	var left := GoBuildFace.new()
	left.vertex_indices = [0, 1, 2, 3]
	var right := GoBuildFace.new()
	right.vertex_indices = [4, 5, 6, 7]
	mesh.faces = [left, right]
	return mesh


func test_needs_world_space_uv_refresh_false_when_global_mode_none() -> void:
	var node := GoBuildMeshInstance.new()
	auto_free(node)
	node.auto_uv_mode = GoBuildFace.UvMode.NONE
	node.go_build_mesh = _make_single_quad_mesh()
	assert_bool(node.needs_world_space_uv_refresh()).is_false()


func test_needs_world_space_uv_refresh_true_when_global_mode_box() -> void:
	var node := GoBuildMeshInstance.new()
	auto_free(node)
	node.auto_uv_mode = GoBuildFace.UvMode.BOX
	node.go_build_mesh = _make_single_quad_mesh()
	assert_bool(node.needs_world_space_uv_refresh()).is_true()


func test_needs_world_space_uv_refresh_false_when_global_planar_and_no_box_override() -> void:
	var node := GoBuildMeshInstance.new()
	auto_free(node)
	node.auto_uv_mode = GoBuildFace.UvMode.PLANAR
	node.go_build_mesh = _make_single_quad_mesh()
	node.go_build_mesh.faces[0].uv_projection_mode = GoBuildFace.UvMode.NONE
	assert_bool(node.needs_world_space_uv_refresh()).is_false()


func test_needs_world_space_uv_refresh_true_when_planar_global_has_box_override() -> void:
	var node := GoBuildMeshInstance.new()
	auto_free(node)
	node.auto_uv_mode = GoBuildFace.UvMode.PLANAR
	node.go_build_mesh = _make_single_quad_mesh()
	node.go_build_mesh.faces[0].uv_projection_mode = GoBuildFace.UvMode.BOX
	assert_bool(node.needs_world_space_uv_refresh()).is_true()


func test_apply_auto_uv_respects_face_override_vs_global_mode() -> void:
	var node := GoBuildMeshInstance.new()
	add_child(node)
	auto_free(node)
	node.auto_uv_mode = GoBuildFace.UvMode.NONE
	node.go_build_mesh = _make_two_quad_mesh()
	node.global_transform = Transform3D(Basis.IDENTITY, Vector3(5.0, 0.0, 7.0))

	# Global mode is BOX, but second face is explicitly PLANAR override.
	node.auto_uv_mode = GoBuildFace.UvMode.BOX
	node.go_build_mesh.faces[0].uv_projection_mode = GoBuildFace.UvMode.NONE
	node.go_build_mesh.faces[1].uv_projection_mode = GoBuildFace.UvMode.PLANAR
	node._apply_auto_uv()

	var box_uv0: Vector2 = node.go_build_mesh.faces[0].uvs[0]
	var planar_face: GoBuildFace = node.go_build_mesh.faces[1]

	# Face 0 (box/global) uses world-space transform: local (0,0,0) -> world (5,0,7) -> UV (5,7)
	assert_float(box_uv0.x).is_equal_approx(5.0, 0.001)
	assert_float(box_uv0.y).is_equal_approx(7.0, 0.001)

	# Face 1 (manual planar override) is projected in local space, so the node's
	# transform does not affect it: x 10..11 → U 10..11, z 0..1 → V 0..1.
	var min_u: float = INF
	var max_u: float = -INF
	var min_v: float = INF
	var max_v: float = -INF
	for uv: Vector2 in planar_face.uvs:
		min_u = minf(min_u, uv.x)
		max_u = maxf(max_u, uv.x)
		min_v = minf(min_v, uv.y)
		max_v = maxf(max_v, uv.y)
	assert_float(min_u).is_equal_approx(10.0, 0.001)
	assert_float(min_v).is_equal_approx(0.0, 0.001)
	assert_float(max_u - min_u).is_equal_approx(1.0, 0.001)
	assert_float(max_v - min_v).is_equal_approx(1.0, 0.001)


func test_auto_uv_leaves_hand_edited_faces_alone() -> void:
	var node := GoBuildMeshInstance.new()
	auto_free(node)
	node.go_build_mesh = _make_two_quad_mesh()
	var drag := UvVertexTransform.begin(node.go_build_mesh, Vector2.ZERO)
	UvVertexTransform.apply(node.go_build_mesh, [Vector2i(0, 0)], drag, Vector2(7.0, 7.0))
	var edited: Vector2 = node.go_build_mesh.faces[0].uvs[0]
	node._do_operation(func() -> void: pass)
	assert_vector(node.go_build_mesh.faces[0].uvs[0]).is_equal(edited)


func test_loading_a_scene_keeps_saved_uvs() -> void:
	var node := GoBuildMeshInstance.new()
	auto_free(node)
	node.go_build_mesh = _make_single_quad_mesh()
	node.auto_uv_mode = GoBuildFace.UvMode.NONE
	node.go_build_mesh.faces[0].uvs[0] = Vector2(7.0, 7.0)
	var packed := PackedScene.new()
	packed.pack(node)
	var path := "user://go_build_uv_load_test.tscn"
	ResourceSaver.save(packed, path)
	var loaded: GoBuildMeshInstance = auto_free(ResourceLoader.load(
			path, "", ResourceLoader.CACHE_MODE_IGNORE).instantiate())
	DirAccess.remove_absolute(path)
	assert_vector(loaded.go_build_mesh.faces[0].uvs[0]).is_equal(Vector2(7.0, 7.0))

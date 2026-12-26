## GdUnit4 tests for hiding faces: [member GoBuildFace.hidden] and what respects it.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _SEL_MGR_SCRIPT := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INSTANCE_SCRIPT := preload(
		"res://addons/go_build/core/go_build_mesh_instance.gd")

var _node: GoBuildMeshInstance


func before_test() -> void:
	_node = auto_free(GoBuildMeshInstance.new())
	_node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_node.go_build_mesh.rebuild_edges()


func _hide(faces: Array[int]) -> void:
	for fi: int in faces:
		_node.go_build_mesh.faces[fi].hidden = true


func test_hidden_faces_are_not_drawn() -> void:
	_node.go_build_mesh.faces[1].material_index = 1
	_hide([0, 1])
	_node.bake()
	assert_int(_node.mesh.get_surface_count()).is_equal(1)
	assert_int(_node.mesh.surface_get_array_len(0)).is_equal(4 * 6)
	assert_int(_node.go_build_mesh.build_vertex_position_buffers().size()).is_equal(1)
	_hide([2, 3, 4, 5])
	_node.bake()
	assert_int(_node.mesh.get_surface_count()).is_equal(0)


func test_edges_and_vertices_hide_with_all_their_faces() -> void:
	var mesh: GoBuildMesh = _node.go_build_mesh
	var ei: int = mesh.edges_of_face(0)[0]
	var vi: int = mesh.faces[0].vertex_indices[0]
	_hide([0])
	assert_bool(mesh.is_edge_hidden(ei)).is_false()
	assert_bool(mesh.is_vertex_hidden(vi)).is_false()
	_hide([1, 2, 3, 4, 5])
	assert_bool(mesh.is_edge_hidden(ei)).is_true()
	assert_bool(mesh.is_vertex_hidden(vi)).is_true()


func test_hidden_elements_cannot_be_selected() -> void:
	_hide([0])
	_node.selection.set_mode(SelectionManager.Mode.FACE)
	_node.selection.select_face(0)
	assert_bool(_node.selection.is_empty()).is_true()
	_node.selection.set_selected_faces([0, 1, 2])
	assert_array(_node.selection.get_selected_faces()).is_equal([1, 2])
	_hide([1])
	_node.selection.drop_unselectable()
	assert_array(_node.selection.get_selected_faces()).is_equal([2])
	assert_bool(_node.selection.is_face_selected(1)).is_false()


func test_snapshots_keep_faces_hidden() -> void:
	_hide([3])
	_node.go_build_mesh.restore_snapshot(_node.go_build_mesh.take_snapshot())
	assert_bool(_node.go_build_mesh.is_face_hidden(3)).is_true()


func test_hidden_is_never_saved() -> void:
	_hide([3])
	ResourceSaver.save(_node.go_build_mesh, "user://hidden_test.tres")
	var loaded: GoBuildMesh = ResourceLoader.load(
			"user://hidden_test.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_int(loaded.faces.size()).is_equal(6)
	assert_bool(loaded.has_hidden_faces()).is_false()


func test_elements_that_an_undo_removes_are_deselected() -> void:
	var before: Dictionary = _node.go_build_mesh.take_snapshot()
	var count: int = _node.go_build_mesh.edges.size()
	EdgeExtrudeOperation.apply(_node.go_build_mesh, [0], 1.0)
	_node.bake()
	_node.selection.set_mode(SelectionManager.Mode.EDGE)
	_node.selection.set_selected_edges([0, count])
	assert_array(_node.selection.get_selected_edges()).is_equal([0, count])
	_node.restore_and_bake(before)
	assert_array(_node.selection.get_selected_edges()).is_equal([0])

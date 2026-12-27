## Tests for [GoBuildAlign] and for selecting the rest.
@tool
extends GdUnitTestSuite

const _ALIGN_SCRIPT := preload("res://addons/go_build/core/go_build_align.gd")
const _SELECTION_HELPERS := preload("res://addons/go_build/core/selection_helpers.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
## An undo history that works in tests.
const _FAKE_UNDO := preload("res://tests/core/go_build_object_tools_test.gd").FakeUndo

var _node: GoBuildMeshInstance
var _undo: _FAKE_UNDO
var _history: UndoRedo


func before_test() -> void:
	_node = auto_free(GoBuildMeshInstance.new())
	add_child(_node)
	_node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_undo = _FAKE_UNDO.new()
	_history = auto_free(_undo.history)


func _select_all(mode: SelectionManager.Mode) -> void:
	_node.selection.set_mode(mode)
	_node.selection.set_selected_elements(
			SelectionHelpers.all_elements(_node.go_build_mesh, mode))


func test_snaps_to_the_grid_of_the_world() -> void:
	_node.transform = Transform3D(Basis(Vector3.UP, 0.3).scaled(Vector3(1, 3, 1)),
			Vector3(0.1, 0.2, 0.3))
	_select_all(SelectionManager.Mode.FACE)
	GoBuildAlign.snap_to_grid(_node, 0.25, _undo)
	for vertex: Vector3 in _node.go_build_mesh.vertices:
		var point: Vector3 = _node.global_transform * vertex
		assert_vector(point).is_equal_approx(
				point.snapped(Vector3.ONE * 0.25), Vector3.ONE * 1e-4)
	assert_int(_history.get_history_count()).is_equal(1)
	# Everything is there already.
	GoBuildAlign.snap_to_grid(_node, 0.25, _undo)
	assert_int(_history.get_history_count()).is_equal(1)
	_history.undo()
	assert_vector(_node.go_build_mesh.compute_aabb().size).is_equal_approx(
			Vector3.ONE * 2.0, Vector3.ONE * 1e-4)


func test_lines_up_with_the_furthest_vertex() -> void:
	_node.position = Vector3(5, 0, 0)
	_node.scale = Vector3(2, 1, 1)
	_select_all(SelectionManager.Mode.VERTEX)
	GoBuildAlign.line_up(_node, Vector3.LEFT, _undo)
	var box: AABB = _node.go_build_mesh.compute_aabb()
	assert_vector(box.position).is_equal_approx(-Vector3.ONE, Vector3.ONE * 1e-4)
	assert_vector(box.size).is_equal_approx(Vector3(0, 2, 2), Vector3.ONE * 1e-4)
	_history.undo()
	assert_float(_node.go_build_mesh.compute_aabb().size.x).is_equal_approx(2.0, 1e-4)


func test_inverting_leaves_out_vertices_that_move_along() -> void:
	var mesh: GoBuildMesh = _node.go_build_mesh
	# A second vertex in the same place as the first.
	mesh.vertices.append(mesh.vertices[0])
	mesh.rebuild_coincident_groups()
	_node.selection.set_mode(SelectionManager.Mode.VERTEX)
	_node.selection.select_vertex(0)
	var rest: Array[int] = SelectionHelpers.unselected_elements(mesh, _node.selection)
	assert_bool(rest.has(mesh.vertices.size() - 1)).is_false()
	for vertex: int in rest:
		assert_vector(mesh.vertices[vertex]).is_not_equal(mesh.vertices[0])
	var places: Dictionary = {}
	for vertex: int in rest:
		places[mesh.vertices[vertex]] = true
	assert_int(places.size()).is_equal(7)


func test_inverting_faces_skips_hidden_ones() -> void:
	_node.go_build_mesh.faces[5].hidden = true
	_node.selection.set_mode(SelectionManager.Mode.FACE)
	_node.selection.set_selected_faces([0, 1] as Array[int])
	_node.selection.set_selected_elements(
			SelectionHelpers.unselected_elements(_node.go_build_mesh, _node.selection))
	assert_array(_node.selection.get_selected_faces()).is_equal([2, 3, 4] as Array[int])

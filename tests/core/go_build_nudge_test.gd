## Tests for [GoBuildNudge].
@tool
extends GdUnitTestSuite

const _NUDGE_SCRIPT := preload("res://addons/go_build/core/go_build_nudge.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PLANE_SCRIPT := preload("res://addons/go_build/mesh/generators/plane_generator.gd")
## An undo history that works in tests.
const _FAKE_UNDO := preload("res://tests/core/go_build_object_tools_test.gd").FakeUndo
const _NEAR := Vector3.ONE * 1e-4

var _node: GoBuildMeshInstance
var _undo: _FAKE_UNDO
var _history: UndoRedo


func before_test() -> void:
	_node = auto_free(GoBuildMeshInstance.new())
	add_child(_node)
	_node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_undo = _FAKE_UNDO.new()
	_history = auto_free(_undo.history)


func _select_top() -> void:
	_node.selection.set_mode(SelectionManager.Mode.FACE)
	for i: int in _node.go_build_mesh.faces.size():
		var face: GoBuildFace = _node.go_build_mesh.faces[i]
		if _node.go_build_mesh.compute_face_normal(face).y > 0.9:
			_node.selection.select_face(i)


func _box() -> AABB:
	return _node.go_build_mesh.compute_aabb()


func test_arrows_follow_the_view() -> void:
	var front := GoBuildNudge.view_axes(Basis(), Basis(Vector3.UP, 0.3))
	assert_vector(front[0]).is_equal(Vector3.RIGHT)
	assert_vector(front[1]).is_equal(Vector3.UP)
	var behind := GoBuildNudge.view_axes(Basis(), Basis(Vector3.UP, PI))
	assert_vector(behind[0]).is_equal(Vector3.LEFT)
	var above := GoBuildNudge.view_axes(Basis(), Basis(Vector3.RIGHT, -PI / 2.0))
	assert_vector(above[1]).is_equal(Vector3.FORWARD)
	# Tilted sideways, both directions of the view are nearest to the same axis.
	var turned := GoBuildNudge.view_axes(
			Basis(), Basis(Vector3.BACK, 0.7) * Basis(Vector3.UP, 0.75))
	assert_float(turned[0].dot(turned[1])).is_equal_approx(0.0, 1e-4)
	assert_float(turned[0].length() * turned[1].length()).is_equal_approx(1.0, 1e-4)


func test_a_move_is_one_step_in_the_world_and_undoes() -> void:
	_node.scale = Vector3(1, 4, 1)
	_select_top()
	_node.selection.pivot = Vector3(1, 1, 1)
	GoBuildNudge.move(_node, Vector3.UP, false, _undo)
	assert_vector(_box().end).is_equal_approx(Vector3(1, 1.25, 1), _NEAR)
	assert_vector(_box().position).is_equal_approx(-Vector3.ONE, _NEAR)
	assert_vector(_node.selection.pivot).is_equal_approx(Vector3(1, 1.25, 1), _NEAR)
	assert_int(_node.go_build_mesh.faces.size()).is_equal(6)
	_history.undo()
	assert_vector(_box().end).is_equal_approx(Vector3.ONE, _NEAR)
	_history.redo()
	assert_vector(_box().end).is_equal_approx(Vector3(1, 1.25, 1), _NEAR)


func test_extruding_faces_adds_sides() -> void:
	_select_top()
	var selected: Array[int] = _node.selection.get_selected_faces()
	GoBuildNudge.move(_node, Vector3.UP, true, _undo)
	assert_int(_node.go_build_mesh.faces.size()).is_equal(10)
	assert_vector(_box().end).is_equal_approx(Vector3(1, 2, 1), _NEAR)
	assert_array(_node.selection.get_selected_faces()).is_equal(selected)
	_history.undo()
	assert_int(_node.go_build_mesh.faces.size()).is_equal(6)


func test_extruding_an_edge_selects_the_new_one() -> void:
	_node.go_build_mesh = PlaneGenerator.generate(2.0, 2.0)
	_node.selection.set_mode(SelectionManager.Mode.EDGE)
	var mesh: GoBuildMesh = _node.go_build_mesh
	for i: int in mesh.edges.size():
		if mesh.vertices[mesh.edges[i].vertex_a].x > 0.9 \
				and mesh.vertices[mesh.edges[i].vertex_b].x > 0.9:
			_node.selection.select_edge(i)
	for step: int in 2:
		GoBuildNudge.move(_node, Vector3.RIGHT, true, _undo)
	assert_int(_node.go_build_mesh.faces.size()).is_equal(3)
	assert_float(_box().end.x).is_equal_approx(3.0, 1e-4)
	_history.undo()
	_history.undo()
	_history.redo()
	assert_int(_node.go_build_mesh.faces.size()).is_equal(2)


func test_rotates_around_the_pivot_without_bending_on_a_stretched_node() -> void:
	_node.scale = Vector3(1, 3, 1)
	_select_top()
	_node.selection.pivot = Vector3(-1, 1, 0)
	var corner: Vector3 = _node.global_transform * Vector3(1, 1, 1)
	var pivot: Vector3 = _node.global_transform * _node.selection.pivot
	GoBuildNudge.rotate(_node, Vector3.BACK, PI / 6.0, _undo)
	var expected: Vector3 = _node.global_transform.affine_inverse() \
			* (pivot + (corner - pivot).rotated(Vector3.BACK, PI / 6.0))
	assert_bool(_node.go_build_mesh.vertices.any(
			func(vertex: Vector3) -> bool: return vertex.is_equal_approx(expected))).is_true()


func test_object_mode_moves_and_rotates_the_node() -> void:
	GoBuildNudge.move(_node, Vector3(0.25, 0, 0), false, _undo)
	GoBuildNudge.move(_node, Vector3(0.25, 0, 0), true, _undo)
	assert_vector(_node.position).is_equal_approx(Vector3(0.25, 0, 0), _NEAR)
	GoBuildNudge.rotate(_node, Vector3.UP, 0.5, _undo)
	assert_float(_node.rotation.y).is_equal_approx(0.5, 1e-4)
	assert_vector(_box().size).is_equal_approx(Vector3.ONE * 2.0, _NEAR)
	_history.undo()
	_history.undo()
	assert_vector(_node.position).is_equal_approx(Vector3.ZERO, _NEAR)
	_node.set_meta("_edit_lock_", true)
	GoBuildNudge.move(_node, Vector3.RIGHT, false, _undo)
	assert_vector(_node.position).is_equal_approx(Vector3.ZERO, _NEAR)

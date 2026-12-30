## Tests for [GoBuildLastMove].
@tool
extends GdUnitTestSuite

const _LAST_MOVE_SCRIPT := preload("res://addons/go_build/core/go_build_last_move.gd")
const _DRAG_SCRIPT := preload("res://addons/go_build/core/go_build_drag_controller.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _NEAR := Vector3.ONE * 1e-4


class Manager:
	extends "res://tests/core/go_build_object_tools_test.gd".FakeUndo

	signal history_changed
	signal version_changed

	func commit_action(execute: bool = true) -> void:
		super(execute)
		history_changed.emit()

	func undo() -> void:
		history.undo()
		version_changed.emit()


var _undo: Manager
var _last_move: GoBuildLastMove


func before_test() -> void:
	_undo = Manager.new()
	auto_free(_undo.history)
	_last_move = GoBuildLastMove.new(_undo)


func _node() -> GoBuildMeshInstance:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	return node


## As the handles of the editor do it, which have moved the node already.
func _place(node: Node3D, to: Transform3D) -> void:
	_undo.create_action("Transform")
	_undo.add_do_property(node, "global_transform", to)
	_undo.add_undo_property(node, "global_transform", node.global_transform)
	node.global_transform = to
	_undo.commit_action()


func test_a_node_and_its_copy_move_again() -> void:
	var node := _node()
	_last_move.watch(node)
	_place(node, Transform3D(Basis(), Vector3(3, 0, 1)))
	assert_vector(_last_move.move).is_equal_approx(Vector3(3, 0, 1), _NEAR)
	_last_move.repeat(false)
	assert_vector(node.global_position).is_equal_approx(Vector3(6, 0, 2), _NEAR)
	# Undo is not a move.
	_undo.undo()
	assert_vector(node.global_position).is_equal_approx(Vector3(3, 0, 1), _NEAR)
	assert_vector(_last_move.move).is_equal_approx(Vector3(3, 0, 1), _NEAR)
	var copy := _node()
	copy.global_position = Vector3(10, 0, 0)
	_last_move.watch(copy)
	_last_move.repeat(false)
	assert_vector(copy.global_position).is_equal_approx(Vector3(13, 0, 1), _NEAR)


func test_turning_and_moving_the_origin_are_not_moves() -> void:
	var node := _node()
	_last_move.watch(node)
	_place(node, Transform3D(Basis(Vector3.UP, 0.5), Vector3(3, 0, 1)))
	assert_vector(_last_move.move).is_equal(Vector3.ZERO)
	_undo.create_action("Origin")
	for vi: int in node.go_build_mesh.vertices.size():
		node.go_build_mesh.vertices[vi] -= Vector3.UP
	node.bake()
	node.global_position += Vector3.UP
	_undo.commit_action()
	assert_vector(_last_move.move).is_equal(Vector3.ZERO)


func test_the_selection_moves_in_world_space_and_undoes() -> void:
	var node := _node()
	node.global_transform = Transform3D(Basis(Vector3.UP, PI / 2).scaled(Vector3.ONE * 2), Vector3.ONE)
	_last_move.watch(node)
	node.selection.set_mode(SelectionManager.Mode.FACE)
	node.selection.select_face(0)
	_last_move.move = Vector3(1, 0, 0)
	var vertex: int = node.go_build_mesh.faces[0].vertex_indices[0]
	var from: Vector3 = node.to_global(node.go_build_mesh.vertices[vertex])
	for i: int in [1, 2]:
		_last_move.repeat(false)
		assert_vector(node.to_global(node.go_build_mesh.vertices[vertex])).is_equal_approx(
				from + Vector3(i, 0, 0), _NEAR)
	assert_int(node.go_build_mesh.faces.size()).is_equal(6)
	assert_vector(node.global_position).is_equal(Vector3.ONE)
	_undo.undo()
	assert_vector(node.to_global(node.go_build_mesh.vertices[vertex])).is_equal_approx(
			from + Vector3(1, 0, 0), _NEAR)


func test_a_drag_tells_how_far_it_moved_in_the_world() -> void:
	var node := _node()
	node.scale = Vector3(1, 4, 1)
	var moves: Array[Vector3] = []
	var controller := GoBuildDragController.new()
	controller.moved.connect(func(by: Vector3) -> void: moves.append(by))
	var vertices: Dictionary = {0: node.go_build_mesh.vertices[0]}
	for by: Vector3 in [Vector3(0, 0.5, 0), Vector3.ZERO]:
		var op: GoBuildDragOperation = GoBuildDragOperation.create_for_gizmo_handle(
				node, GoBuildDragOperation.AXIS_HANDLE_OFFSET + 1, vertices,
				node.go_build_mesh.take_snapshot(), "Move Elements", 1.0, 15.0, 0.1,
				GoBuildDragOperation.SnapMode.WORLD_GRID, true, true)
		controller.begin(op)
		op._gizmo_cumulative_translate = by
		controller.commit()
	assert_array(moves).contains_exactly([Vector3(0, 2, 0)])

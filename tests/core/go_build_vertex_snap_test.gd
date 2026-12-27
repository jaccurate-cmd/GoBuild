## Tests for [GoBuildVertexSnap] and for drags that snap to vertices with Alt.
@tool
extends GdUnitTestSuite

const _SNAP_SCRIPT := preload("res://addons/go_build/core/go_build_vertex_snap.gd")
const _OP := preload("res://addons/go_build/core/go_build_drag_operation.gd")
const _CONTROLLER_SCRIPT := preload("res://addons/go_build/core/go_build_drag_controller.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")

var _viewport: SubViewport
var _camera: Camera3D
var _node: GoBuildMeshInstance
var _other: GoBuildMeshInstance


func before_test() -> void:
	_viewport = auto_free(SubViewport.new())
	_viewport.size = Vector2i(1200, 800)
	add_child(_viewport)
	_camera = Camera3D.new()
	_viewport.add_child(_camera)
	_camera.look_at_from_position(Vector3(4, 5, 12), Vector3(2, 0, 0))
	_node = _add_cube(Vector3.ZERO)
	_other = _add_cube(Vector3(4.13, 0.37, 0.21))


func after_test() -> void:
	_hold_alt(false)


func _add_cube(at: Vector3) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	_viewport.add_child(node)
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	node.position = at
	return node


func _hold_alt(down: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_ALT
	key.pressed = down
	Input.parse_input_event(key)
	Input.flush_buffered_events()


func _find(at: Vector3, moved: Dictionary = {}) -> Vector3:
	return GoBuildVertexSnap.find(
			_camera, _camera.unproject_position(at), [_node, _other], _node, moved)


## Drag [param handle] from the middle of the cube to where [param to] is seen.
func _drag(handle: int, to: Vector3) -> Vector3:
	var initial: Dictionary = {}
	for vi: int in _node.go_build_mesh.vertices.size():
		initial[vi] = _node.go_build_mesh.vertices[vi]
	var op := GoBuildDragOperation.create_for_gizmo_handle(
			_node, handle, initial, _node.go_build_mesh.take_snapshot(), "",
			0.25, 15.0, 0.1, GoBuildDragOperation.SnapMode.WORLD_GRID, {}, 0.0, true, false)
	op.press_position = _camera.unproject_position(_node.position)
	op.snap_to_grid = true
	op.snap_meshes = [_node, _other]
	var controller := GoBuildDragController.new()
	controller.begin(op)
	var way: Vector2 = _camera.unproject_position(to) - op.press_position
	for i: int in 10:
		controller.handle_motion_raw(way / 10.0, false, false, _camera)
	var move: Vector3 = _node.global_basis * op._gizmo_cumulative_translate
	controller.cancel()
	return move


func test_finds_vertices_of_other_meshes_but_not_those_that_move() -> void:
	var there: Vector3 = _other.position + Vector3(1, 1, 1)
	assert_vector(_find(there)).is_equal(there)
	assert_vector(_find(Vector3.ONE)).is_equal(Vector3.ONE)
	var all: Dictionary = {}
	for vi: int in _node.go_build_mesh.vertices.size():
		all[vi] = true
	assert_bool(_find(Vector3.ONE, all).is_finite()).is_false()
	assert_bool(_find(Vector3(0.5, 0.1, 1)).is_finite()).is_false()
	_other.visible = false
	assert_bool(_find(there).is_finite()).is_false()


func test_the_front_one_counts_of_vertices_behind_each_other() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 12.0
	_camera.look_at_from_position(Vector3(0, 0, 12), Vector3.ZERO)
	assert_vector(_find(Vector3(1, 1, -1))).is_equal(Vector3(1, 1, 1))


func test_moves_end_level_with_the_vertex() -> void:
	_hold_alt(true)
	_node.rotation.y = 0.4
	_node.scale = Vector3(2, 1, 1)
	var to: Vector3 = _other.position + Vector3(1, 1, 1)
	var axis: Vector3 = _node.global_basis.x.normalized()
	var near := Vector3.ONE * 1e-3
	assert_vector(_drag(_OP.VIEW_PLANE_HANDLE_ID, to)).is_equal_approx(to, near)
	assert_vector(_drag(_OP.AXIS_HANDLE_OFFSET, to)).is_equal_approx(to.project(axis), near)
	assert_vector(_drag(_OP.PLANE_HANDLE_OFFSET + 2, to)).is_equal_approx(
			Vector3(to.x, 0, to.z), near)


func test_without_alt_or_a_vertex_the_grid_counts() -> void:
	var to: Vector3 = _other.position + Vector3(1, 1, 1)
	assert_float(fposmod(_drag(_OP.AXIS_HANDLE_OFFSET, to).x + 1e-4, 0.25)).is_less(1e-3)
	_hold_alt(true)
	assert_float(fposmod(_drag(_OP.AXIS_HANDLE_OFFSET, Vector3(2.1, 0, 0)).x + 1e-4, 0.25)) \
			.is_less(1e-3)

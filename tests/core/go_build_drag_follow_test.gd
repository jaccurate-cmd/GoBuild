## Tests that what is dragged with [GoBuildDragController] stays under the mouse.
@tool
extends GdUnitTestSuite

const _OP := preload("res://addons/go_build/core/go_build_drag_operation.gd")
const _VIEWS: Array[Vector3] = [
	Vector3(1, 2, 9), Vector3(5, 5, 6), Vector3(8, 2, 2.5), Vector3(20, 20, 24)]

var _camera: Camera3D
var _node: GoBuildMeshInstance
var _controller: GoBuildDragController


func before_test() -> void:
	var viewport: SubViewport = auto_free(SubViewport.new())
	viewport.size = Vector2i(1200, 800)
	add_child(viewport)
	_camera = Camera3D.new()
	viewport.add_child(_camera)
	_node = GoBuildMeshInstance.new()
	viewport.add_child(_node)
	_node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_controller = GoBuildDragController.new()


func _begin(handle_id: int, press: Vector2) -> GoBuildDragOperation:
	var initial: Dictionary = {}
	for vi: int in _node.go_build_mesh.vertices.size():
		initial[vi] = _node.go_build_mesh.vertices[vi]
	var op := GoBuildDragOperation.create_for_gizmo_handle(
			_node, handle_id, initial, _node.go_build_mesh.take_snapshot(), "",
			0.25, 15.0, 0.1, GoBuildDragOperation.SnapMode.WORLD_GRID, {}, 0.0, true, false)
	op.press_position = press
	_controller.begin(op)
	return op


func _move(by: Vector2, shift: bool = false) -> void:
	for i: int in 20:
		_controller.handle_motion_raw(by / 20.0, shift, false, _camera)


## Press where [param from] is seen, and move the mouse to where [param to] is seen.
func _drag(handle_id: int, from: Vector3, to: Vector3) -> GoBuildDragOperation:
	var press: Vector2 = _camera.unproject_position(from)
	var op: GoBuildDragOperation = _begin(handle_id, press)
	_move(_camera.unproject_position(to) - press)
	return op


func test_moves_follow_the_mouse_whatever_way_the_axis_points() -> void:
	for view: Vector3 in _VIEWS:
		_camera.look_at_from_position(view, Vector3.ZERO)
		for axis: int in 3:
			var way: Vector3 = GoBuildTransformHelpers.get_local_axis(axis)
			var op := _drag(_OP.AXIS_HANDLE_OFFSET + axis, way, way * 2.0)
			assert_vector(op._gizmo_cumulative_translate).is_equal_approx(
					way, Vector3.ONE * 0.05)
			_controller.cancel()


func test_a_plane_handle_follows_the_mouse() -> void:
	for view: Vector3 in _VIEWS:
		_camera.look_at_from_position(view, Vector3.ZERO)
		var op := _drag(_OP.PLANE_HANDLE_OFFSET + 2, Vector3(0.3, 0, 0.3), Vector3(-0.7, 0, 0.8))
		assert_vector(op._gizmo_cumulative_translate).is_equal_approx(
				Vector3(-1, 0, 0.5), Vector3.ONE * 0.05)
		_controller.cancel()


func test_the_side_of_what_is_scaled_follows_the_mouse() -> void:
	_node.scale = Vector3.ONE * 0.5
	for view: Vector3 in _VIEWS:
		_camera.look_at_from_position(view, Vector3.ZERO)
		for axis: int in 3:
			var side: Vector3 = GoBuildTransformHelpers.get_local_axis(axis) * 0.5
			var op := _drag(_OP.SCALE_HANDLE_OFFSET + axis, side, side * 2.0)
			assert_float(op._gizmo_cumulative_scale).is_equal_approx(2.0, 0.1)
			_controller.cancel()


func test_a_ring_follows_the_mouse_at_any_distance() -> void:
	for distance: float in [4.0, 40.0]:
		# From the front, all the way around a corner.
		_camera.look_at_from_position(Vector3(0, 0, distance), Vector3.ZERO)
		var press: Vector2 = _camera.unproject_position(Vector3.RIGHT)
		var op := _begin(_OP.ROT_HANDLE_OFFSET + 2, press)
		for step: int in range(1, 121):
			var next: Vector2 = _camera.unproject_position(
					Vector3.RIGHT.rotated(Vector3.BACK, deg_to_rad(step)))
			_controller.handle_motion_raw(next - press, false, false, _camera)
			press = next
		assert_float(rad_to_deg(op._gizmo_cumulative_angle)).is_equal_approx(120.0, 3.0)
		_controller.cancel()


func test_a_ring_seen_from_the_side_does_not_get_stuck() -> void:
	_camera.look_at_from_position(Vector3(0, 0, 6), Vector3.ZERO)
	var op := _begin(_OP.ROT_HANDLE_OFFSET + 1, Vector2(600, 400))
	_move(Vector2(200, 0))
	var once: float = op._gizmo_cumulative_angle
	assert_float(once).is_greater(0.5)
	_move(Vector2(200, 0))
	assert_float(op._gizmo_cumulative_angle).is_equal_approx(once * 2.0, 0.01)


func test_shift_that_began_an_extrude_does_not_slow_it() -> void:
	_camera.look_at_from_position(_VIEWS[0], Vector3.ZERO)
	var op := _begin(_OP.AXIS_HANDLE_OFFSET, _camera.unproject_position(Vector3.ZERO))
	op.is_shift_taken = true
	_move(Vector2(50, 0), true)
	var fast: float = op._gizmo_cumulative_translate.x
	_move(Vector2.ZERO)
	_move(Vector2(50, 0), true)   # Pressed again, it does.
	assert_float(op._gizmo_cumulative_translate.x - fast).is_less(fast * 0.2)


func test_a_flick_towards_the_camera_can_be_taken_back() -> void:
	_camera.look_at_from_position(Vector3(8, 2, 2.5), Vector3.ZERO)
	var op := _begin(_OP.AXIS_HANDLE_OFFSET, _camera.unproject_position(Vector3.RIGHT))
	var way: Vector2 = _camera.unproject_position(Vector3.RIGHT * 1.1) \
			- _camera.unproject_position(Vector3.RIGHT)
	_controller.handle_motion_raw(way.normalized() * 3000.0, false, false, _camera)
	var far: float = op._gizmo_cumulative_translate.x
	assert_bool(_camera.is_position_behind(Vector3.RIGHT * (1.0 + far))).is_false()
	_move(way.normalized() * -3000.0)
	assert_float(op._gizmo_cumulative_translate.x).is_less(far)

## Tests for [GoBuildCutController], with a camera in a viewport.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT          := preload(
		"res://addons/go_build/mesh/generators/cube_generator.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _PLANE_SCRIPT         := preload(
		"res://addons/go_build/mesh/generators/plane_generator.gd")
const _CUT_CTRL_SCRIPT      := preload("res://addons/go_build/core/go_build_cut_controller.gd")

var _camera: Camera3D
var _node: GoBuildMeshInstance
var _controller: GoBuildCutController
var _commits: Array = []


func before_test() -> void:
	_commits.clear()
	var viewport: SubViewport = auto_free(SubViewport.new())
	viewport.size = Vector2i(1200, 800)
	add_child(viewport)
	_camera = Camera3D.new()
	viewport.add_child(_camera)
	_camera.look_at_from_position(Vector3(3, 4, 6), Vector3.ZERO)
	_node = GoBuildMeshInstance.new()
	viewport.add_child(_node)
	_node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_controller = GoBuildCutController.new()
	_controller.grid.chosen_size = 0.25
	_controller.start(_node, func(mesh: GoBuildMesh, edges: Array[int]) -> void:
		_commits.append([mesh, edges]))


func _click(at: Vector3, ctrl: bool = false, shift: bool = false) -> void:
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.ctrl_pressed = ctrl
		event.shift_pressed = shift
		event.position = _camera.unproject_position(_node.global_transform * at)
		assert_int(_controller.handle_input(_camera, event)).is_equal(1)


func _press(keycode: Key, ctrl: bool = false) -> int:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.ctrl_pressed = ctrl
	event.pressed = true
	return _controller.handle_input(_camera, event)


func _path() -> PackedVector3Array:
	return _controller._knife.path


func test_points_go_onto_corners_edges_and_the_grid() -> void:
	_click(Vector3(0.02, 0.1, 1))  # Not near an edge, so the cut cannot start here.
	assert_int(_path().size()).is_equal(0)
	_click(Vector3(-0.98, 0.98, 1))
	assert_vector(_path()[0]).is_equal(Vector3(-1, 1, 1))
	_click(Vector3(0.3, 0.2, 1))
	assert_vector(_path()[1]).is_equal_approx(Vector3(0.25, 0.25, 1), Vector3.ONE * 1e-3)
	_click(Vector3(0.99, 0.55, 1))
	assert_vector(_path()[2]).is_equal_approx(Vector3(1, 0.5, 1), Vector3.ONE * 1e-3)
	_click(Vector3(1, 0.3, 0.33), true)
	assert_vector(_path()[3]).is_equal_approx(Vector3(1, 0.3, 0.33), Vector3.ONE * 1e-2)


func test_the_real_mesh_only_changes_when_the_cut_is_applied() -> void:
	_click(Vector3(-1, 0, 1))
	_click(Vector3(1, 0, 1))
	assert_int(_node.go_build_mesh.faces.size()).is_equal(6)
	assert_int(_press(KEY_SPACE)).is_equal(1)
	assert_int(_commits.size()).is_equal(1)
	assert_int(_commits[0][0].faces.size()).is_equal(7)
	assert_int(_commits[0][1].size()).is_equal(1)
	assert_bool(_controller.is_active()).is_true()
	assert_int(_path().size()).is_equal(0)
	_press(KEY_ENTER)
	assert_int(_commits.size()).is_equal(1)
	_click(Vector3(-1, 0, 1))
	_click(Vector3(1, 0, -1))
	_press(KEY_ENTER)
	assert_int(_commits[1][0].faces.size()).is_equal(8)
	assert_bool(_controller.is_active()).is_false()


func test_backspace_and_ctrl_z_take_back_points() -> void:
	assert_int(_press(KEY_Z, true)).is_equal(0)
	_click(Vector3(-1, 0, 1))
	_click(Vector3(1, 0, 1))
	_click(Vector3(1, 0, -1))
	assert_int(_press(KEY_BACKSPACE)).is_equal(1)
	var held := InputEventKey.new()
	held.keycode = KEY_Z
	held.ctrl_pressed = true
	held.pressed = true
	held.echo = true
	assert_int(_controller.handle_input(_camera, held)).is_equal(1)
	assert_int(_controller._knife.mesh.faces.size()).is_equal(7)
	assert_int(_press(KEY_Z, true)).is_equal(1)
	assert_int(_controller._knife.mesh.faces.size()).is_equal(6)
	_press(KEY_BACKSPACE)
	assert_bool(_controller._knife.has_begun()).is_false()
	assert_int(_controller._knife.mesh.vertices.size()).is_equal(
			_node.go_build_mesh.vertices.size())


func test_escape_drops_the_cut_then_leaves() -> void:
	_click(Vector3(-1, 0, 1))
	assert_int(_press(KEY_ESCAPE)).is_equal(1)
	assert_bool(_controller._knife.has_begun()).is_false()
	assert_bool(_controller.is_active()).is_true()
	_press(KEY_ESCAPE)
	assert_bool(_controller.is_active()).is_false()
	assert_int(_controller.handle_input(_camera, InputEventMouseMotion.new())).is_equal(0)


func test_camera_buttons_and_motion_pass_through() -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = true
	assert_int(_controller.handle_input(_camera, event)).is_equal(0)
	assert_int(_controller.handle_input(_camera, InputEventMouseMotion.new())).is_equal(0)
	assert_int(_controller.grid_spot().size()).is_equal(0)


func test_works_on_a_moved_turned_and_scaled_node() -> void:
	_node.transform = Transform3D(Basis.from_euler(Vector3(0.2, 0.4, 0.1)).scaled(
			Vector3(1.5, 0.7, 1.2)), Vector3(0.4, -0.3, 0.2))
	_click(Vector3(-1, 0, 1), true)
	_click(Vector3(1, 0, -1), true)
	_press(KEY_ENTER)
	assert_int(_commits[0][0].faces.size()).is_equal(8)


func test_works_in_an_orthogonal_view() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 6.0
	_camera.look_at_from_position(Vector3(0, 0, 10), Vector3.ZERO)
	_click(Vector3(-1, 0, 1))
	_click(Vector3(1, 0.5, 1))
	_press(KEY_ENTER)
	assert_int(_commits[0][0].faces.size()).is_equal(7)


func test_shift_lines_up_with_the_last_point() -> void:
	_click(Vector3(-1, 0.25, 1))
	_click(Vector3(0.3, 0.33, 1), false, true)
	assert_vector(_path()[1]).is_equal_approx(Vector3(0.25, 0.25, 1), Vector3.ONE * 1e-3)
	_click(Vector3(0.31, -0.3, 1), true, true)
	assert_vector(_path()[2]).is_equal_approx(Vector3(0.25, -0.3, 1), Vector3.ONE * 1e-2)
	# Near the edge it goes onto it.
	_click(Vector3(0.96, -0.2, 1), true, true)
	assert_vector(_path()[3]).is_equal_approx(Vector3(1, _path()[2].y, 1), Vector3.ONE * 1e-3)
	# And straight on around the corner.
	_click(Vector3(1, -0.2, -0.97), true, true)
	assert_vector(_path()[4]).is_equal_approx(Vector3(1, _path()[2].y, -1), Vector3.ONE * 1e-3)
	assert_bool(_controller.overlay_data()["valid"]).is_true()


func test_shift_goes_level_over_several_faces() -> void:
	_click(Vector3(-1, 0.25, 1))
	var shift := InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.pressed = true
	_controller._mouse = _camera.unproject_position(Vector3(1, 0.4, -0.95))
	assert_int(_controller.handle_input(_camera, shift)).is_equal(0)
	assert_int(_controller.overlay_data()["way"].size()).is_equal(3)
	_click(Vector3(1, 0.4, -0.95), false, true)
	assert_int(_path().size()).is_equal(3)
	for point: Vector3 in _path():
		assert_float(point.y).is_equal_approx(0.25, 1e-3)
	# Keys still work while Shift is held.
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.shift_pressed = true
	enter.pressed = true
	assert_int(_controller.handle_input(_camera, enter)).is_equal(1)
	assert_int(_commits[0][0].faces.size()).is_equal(8)


func test_shift_lines_up_from_a_face_beside_the_line() -> void:
	_node.go_build_mesh = PlaneGenerator.generate(4.0, 4.0, 40, 40)
	_controller.reset_cut()
	_click(Vector3(-2, 0, -0.95), true)
	_click(Vector3(1.23, 0, -0.7), true, true)
	assert_vector(_path()[-1]).is_equal_approx(
			Vector3(1.23, 0, _path()[0].z), Vector3(0.05, 1e-3, 1e-3))


func test_shift_does_not_flicker_along_edges() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 6.0
	_node.go_build_mesh = PlaneGenerator.generate(4.0, 4.0, 3, 3)
	_controller.reset_cut()
	_click(Vector3(-1, 0, 2), true)
	var from: Vector2 = _camera.unproject_position(Vector3(0.3, 0, 1.8))
	var to: Vector2 = _camera.unproject_position(Vector3(0.3, 0, -1.8))
	var switches: int = 0
	var before := Vector3.ZERO
	for i: int in int(from.distance_to(to)):
		_controller._mouse = from.move_toward(to, i)
		_controller._point_at_mouse(true, true)
		assert_object(_controller._hover).is_not_null()
		switches += int(i > 0 and absf(before.dot(_controller._line_up_normal)) < 0.5)
		before = _controller._line_up_normal
	assert_int(switches).is_less(2)


func test_shift_skips_the_plane_of_the_face_that_the_point_is_in() -> void:
	_click(Vector3(-1, 1, 1))
	_click(Vector3(0, 1, 0.25))
	_controller._mouse = _camera.unproject_position(Vector3(1, 0.8, 0.5))
	_controller._point_at_mouse(false, true)
	assert_vector(_controller._hover.position).is_equal_approx(
			Vector3(1, 0.75, 0.25), Vector3.ONE * 1e-3)
	assert_bool(_controller.overlay_data()["valid"]).is_true()


## How far from the mouse, on the screen, a point goes that is lined up with the last one.
func _lined_up_px(at: Vector2) -> float:
	_controller._mouse = at
	_controller._point_at_mouse(true, true)
	if _controller._hover == null or _controller._steps.is_empty():
		return INF
	return at.distance_to(_camera.unproject_position(_controller._hover.position))


func test_shift_does_not_jump_beside_an_edge() -> void:
	_click(Vector3(1, -1, 1), true)
	var edge: Vector2 = _camera.unproject_position(Vector3(-0.5, 1, 1))
	for y: int in range(-4, 8):
		assert_float(_lined_up_px(edge + Vector2(0, y))).is_less(9.0)


func test_shift_finds_the_end_of_the_line_from_outside_the_mesh() -> void:
	_node.go_build_mesh = PlaneGenerator.generate(4.0, 4.0, 16, 16)
	_controller.reset_cut()
	_click(Vector3(-1.0588, 0, -2), true)
	var rim: Vector2 = _camera.unproject_position(Vector3(-0.85, 0, 2))
	for y: int in [-4, 2, 5, 8]:
		assert_float(_lined_up_px(rim + Vector2(0, y))).is_less(40.0)


func test_shift_is_level_in_the_world_and_square_to_the_edge() -> void:
	_node.transform = Transform3D(Basis.from_euler(Vector3(0, 0.3, 0.2)).scaled(
			Vector3(1.5, 0.7, 1.2)), Vector3(0.4, -0.3, 0.2))
	_click(Vector3(-0.2, 1, 1), true)
	var start: Vector3 = _node.global_transform * _path()[0]
	var edge: Vector3 = _node.global_basis * Vector3.RIGHT
	for square: bool in [false, true]:
		var down: Vector3 = Vector3.DOWN
		if square:
			down = edge.cross((_node.global_transform * Plane(Vector3.BACK)).normal)
			down *= -signf(down.y)
		var target: Vector3 = _node.global_transform.affine_inverse() * (start + down * 0.5)
		target.z = 1.0
		_click(target, true, true)
		assert_int(_path().size()).is_equal(2)
		var way: Vector3 = _node.global_transform * _path()[1] - start
		if square:
			assert_float(way.normalized().dot(edge.normalized())).is_equal_approx(0.0, 1e-3)
		else:
			assert_float(minf(absf(way.x), absf(way.z))).is_equal_approx(0.0, 1e-3)
		_press(KEY_BACKSPACE)


func test_corners_at_the_back_are_not_picked() -> void:
	_camera.look_at_from_position(Vector3(0, 0, 40), Vector3.ZERO)
	var center: Vector2 = _camera.unproject_position(Vector3.ZERO)
	for x: int in range(-32, 33, 2):
		for y: int in range(-32, 33, 2):
			var spot: KnifeOperation.Spot = _controller._pick(
					_camera, center + Vector2(x, y), 0.0)
			assert_bool(spot == null or spot.position.z > 0.999).is_true()


func test_edges_snap_to_grid_lines_and_the_middle() -> void:
	var a := Vector3(0.1, 0, 0)
	var b := Vector3(1.0, 0, 0)
	assert_vector(GoBuildCutController.snap_to_edge(Vector3(0.7, 0, 0), a, b, 0.25)) \
			.is_equal_approx(Vector3(0.75, 0, 0), Vector3.ONE * 1e-4)
	assert_vector(GoBuildCutController.snap_to_edge(Vector3(0.56, 0, 0), a, b, 0.25)) \
			.is_equal_approx(Vector3(0.55, 0, 0), Vector3.ONE * 1e-4)


func test_overlay_shows_the_cut_and_turns_red_where_it_cannot_go() -> void:
	_click(Vector3(-1, 0, 1))
	_click(Vector3(1, 0, -1))
	assert_bool(_controller.overlay_data()["valid"]).is_true()
	var motion := InputEventMouseMotion.new()
	motion.position = _camera.unproject_position(Vector3(0, 1, 0))
	_controller.handle_input(_camera, motion)
	var data: Dictionary = _controller.overlay_data()
	assert_int(data["path"].size()).is_equal(4)
	assert_vector(_controller.grid_spot()[1]).is_equal_approx(Vector3.UP, Vector3.ONE * 1e-3)
	assert_bool(data["valid"]).is_true()
	_click(Vector3(0, 1, 0))
	# Back over the line that leads here.
	motion.position = _camera.unproject_position(Vector3(1, 0, -1))
	_controller.handle_input(_camera, motion)
	assert_bool(_controller.overlay_data()["valid"]).is_false()

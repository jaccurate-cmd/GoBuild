## GdUnit4 tests for [GoBuildGrid] and for how drags snap to it.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _HELPERS_SCRIPT := preload("res://addons/go_build/core/go_build_transform_helpers.gd")
const _GRID_SCRIPT := preload("res://addons/go_build/core/go_build_grid.gd")
const _DRAG_OP_SCRIPT := preload("res://addons/go_build/core/go_build_drag_operation.gd")
const _CTRL_SCRIPT := preload("res://addons/go_build/core/go_build_drag_controller.gd")
const _VIEW_SCRIPT := preload("res://addons/go_build/core/go_build_grid_view.gd")

const _NEAR := Vector3.ONE * 1e-4


func _make_op(
		node: GoBuildMeshInstance, handle_id: int, space: int = 0,
		mode := GoBuildDragOperation.SnapMode.WORLD_GRID) -> GoBuildDragOperation:
	# One and a half wide, so its middle is between grid lines when its sides are on them.
	var verts: Dictionary = {0: Vector3(0, 0.3, 0.1), 1: Vector3(1.5, 0.3, 0.1)}
	return GoBuildDragOperation.create_for_gizmo_handle(
			node, handle_id, verts, {}, "Move", 0.5, 15.0, 0.1, mode, {}, 0.0, true, false, space)


func test_ctrl_does_the_opposite() -> void:
	var grid := GoBuildGrid.new()
	assert_float(grid.step(false)).is_equal(GoBuildGrid.DEFAULT_SIZE)
	assert_float(grid.step(true)).is_equal(0.0)
	grid.is_on = false
	assert_float(grid.step(false)).is_equal(0.0)
	assert_float(grid.step(true)).is_equal(GoBuildGrid.DEFAULT_SIZE)


func test_each_size_is_half_of_the_next() -> void:
	assert_bool(GoBuildGrid.SIZES.has(GoBuildGrid.DEFAULT_SIZE)).is_true()
	for i: int in range(2, GoBuildGrid.SIZES.size()):
		assert_float(GoBuildGrid.SIZES[i]).is_equal(GoBuildGrid.SIZES[i - 1] * 2.0)
	assert_str(GoBuildGrid.format_size(GoBuildGrid.SIZES[1])).is_equal("0.015625 m")


func test_a_move_along_an_axis_does_not_move_sideways() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.position = Vector3(0.1, 0.2, 0.3)
	node.scale = Vector3(2, 1, 1)
	var op := _make_op(node, GoBuildDragOperation.AXIS_HANDLE_OFFSET)
	# The left end starts at 0.1, and 0.6 further on the nearest line is 0.5.
	var moved: Vector3 = GoBuildDragController._snap_translate(
			Vector3(0.3, 0, 0), node.global_transform, op)
	assert_vector(moved).is_equal_approx(Vector3(0.2, 0, 0), _NEAR)


func test_a_move_in_a_plane_stays_in_it() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	# X and Z, on the plane with its normal up.
	var op := _make_op(node, GoBuildDragOperation.PLANE_HANDLE_OFFSET + 2)
	var moved: Vector3 = GoBuildDragController._snap_translate(
			Vector3(0.9, 0, 0.6), node.global_transform, op)
	assert_vector(moved).is_equal_approx(Vector3(1.0, 0, 0.4), _NEAR)


func test_what_is_on_the_grid_stays_on_it() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	var op := _make_op(node, GoBuildDragOperation.AXIS_HANDLE_OFFSET)
	for distance: float in [0.1, 0.3, 0.8, -0.7]:
		var moved: Vector3 = GoBuildDragController._snap_translate(
				Vector3(distance, 0, 0), node.global_transform, op)
		assert_float(moved.x).is_equal_approx(snappedf(distance, 0.5), 1e-4)


func test_a_turned_axis_snaps_the_distance() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.position.x = 0.13
	node.rotation.y = 0.5
	var op := _make_op(node, GoBuildDragOperation.AXIS_HANDLE_OFFSET)
	var moved: Vector3 = GoBuildDragController._snap_translate(
			Vector3(0.8, 0, 0), node.global_transform, op)
	assert_vector(moved).is_equal_approx(Vector3(1.0, 0, 0), _NEAR)
	# In world space the axis is not turned.
	op = _make_op(node, GoBuildDragOperation.AXIS_HANDLE_OFFSET, 1)
	moved = GoBuildDragController._snap_translate(
			node.global_transform.basis.inverse() * Vector3(0.8, 0, 0), node.global_transform, op)
	var end: Vector3 = node.global_transform.basis * moved
	assert_float(fposmod(op.snap_start.x + end.x + 0.25, 0.5)).is_equal_approx(0.25, 1e-4)
	assert_float(Vector2(end.y, end.z).length()).is_less(1e-4)


func test_delta_grid_moves_by_whole_steps() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.position.x = 0.1
	var op := _make_op(node, GoBuildDragOperation.AXIS_HANDLE_OFFSET, 0,
			GoBuildDragOperation.SnapMode.DELTA_GRID)
	var moved: Vector3 = GoBuildDragController._snap_translate(
			Vector3(0.6, 0, 0), node.global_transform, op)
	assert_vector(moved).is_equal_approx(Vector3(0.5, 0, 0), _NEAR)


func test_uniform_scale_uses_the_scale_step() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	var op := _make_op(node, GoBuildDragOperation.UNIFORM_SCALE_HANDLE_ID)
	assert_float(op.snap_step).is_equal(0.1)


func test_a_distance_snaps_unless_ctrl_is_held_and_keeps_its_limits() -> void:
	var controller := GoBuildDragController.new()
	var op := GoBuildDragOperation.new()
	op.param_start = 0.6
	op.param_min = 0.1
	op.snap_step = 0.25
	op.snap_to_grid = true
	controller.begin(op)
	controller._update_param_drag(false)
	assert_float(op.param).is_equal_approx(0.5, 1e-5)
	controller._update_param_drag(true)
	assert_float(op.param).is_equal_approx(0.6, 1e-5)
	op.param_start = 0.11
	controller._update_param_drag(false)
	assert_float(op.param).is_equal_approx(0.1, 1e-5)
	controller.cancel()


func test_the_grid_of_a_move_is_on_a_plane_that_contains_it() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	var controller := GoBuildDragController.new()
	var view := Vector3(0.9, 0.3, 0.4)
	assert_array(controller.grid_spot(view)).is_empty()
	# Along X, the axis that faces the camera most, so the next one it is.
	controller.begin(_make_op(node, GoBuildDragOperation.AXIS_HANDLE_OFFSET))
	assert_array(controller.grid_spot(view)).is_equal([Vector3(0, 0.3, 0.1), Vector3.BACK])
	controller = GoBuildDragController.new()
	controller.begin(_make_op(node, GoBuildDragOperation.PLANE_HANDLE_OFFSET + 2))
	assert_vector(controller.grid_spot(view)[1].abs()).is_equal(Vector3.UP)


func test_moves_that_do_not_end_on_grid_lines_show_no_grid() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	var controller := GoBuildDragController.new()
	controller.begin(_make_op(node, GoBuildDragOperation.ROT_HANDLE_OFFSET))
	assert_array(controller.grid_spot(Vector3.BACK)).is_empty()
	controller = GoBuildDragController.new()
	controller.begin(_make_op(node, GoBuildDragOperation.AXIS_HANDLE_OFFSET, 0,
			GoBuildDragOperation.SnapMode.DELTA_GRID))
	assert_array(controller.grid_spot(Vector3.BACK)).is_empty()
	controller = GoBuildDragController.new()
	node.rotation.y = 0.5
	controller.begin(_make_op(node, GoBuildDragOperation.AXIS_HANDLE_OFFSET))
	assert_array(controller.grid_spot(Vector3.BACK)).is_empty()


func test_the_view_is_shown_and_hidden() -> void:
	var view := GoBuildGridView.new()
	assert_bool(view.is_shown()).is_false()
	for normal: Vector3 in [Vector3.UP, Vector3.DOWN, Vector3(1, 1, 0).normalized()]:
		view.show(get_tree().root.find_world_3d(), Vector3.ONE, normal, 0.25)
		assert_bool(view.is_shown()).is_true()
	view.hide()
	assert_bool(view.is_shown()).is_false()

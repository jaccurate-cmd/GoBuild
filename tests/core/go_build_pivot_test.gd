## Tests for [GoBuildPivot] and the pivot of [SelectionManager].
@tool
extends GdUnitTestSuite

const _PIVOT_SCRIPT := preload("res://addons/go_build/core/go_build_pivot.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _DRAG_SCRIPT := preload("res://addons/go_build/core/go_build_drag_operation.gd")
const _CONTROLLER_SCRIPT := preload("res://addons/go_build/core/go_build_drag_controller.gd")
const _TOOLS_SCRIPT := preload("res://addons/go_build/core/go_build_object_tools.gd")


## A cube of 2 m around the origin, with all faces selected.
func _cube() -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	add_child(node)
	auto_free(node)
	node.selection.set_mode(SelectionManager.Mode.FACE)
	node.selection.set_selected_faces([0, 1, 2, 3, 4, 5] as Array[int])
	return node


func _drag(node: GoBuildMeshInstance, handle: int) -> GoBuildDragOperation:
	var verts: Dictionary = {}
	for i: int in node.go_build_mesh.vertices.size():
		verts[i] = node.go_build_mesh.vertices[i]
	return GoBuildDragOperation.create_for_gizmo_handle(
			node, handle, verts, node.go_build_mesh.take_snapshot(), "Test", 1.0, 15.0, 0.1,
			GoBuildDragOperation.SnapMode.WORLD_GRID, {}, 0.0, true, true)


func test_selecting_something_else_resets_the_pivot() -> void:
	var sel := SelectionManager.new()
	sel.set_mode(SelectionManager.Mode.VERTEX)
	sel.set_selected_vertices([1, 2] as Array[int])
	sel.place_pivot(Vector3.ONE)
	sel.set_selected_vertices([1, 2] as Array[int])
	sel.select_vertex(2)
	assert_vector(sel.pivot).is_equal(Vector3.ONE)
	sel.select_vertex(3)
	assert_bool(sel.has_pivot()).is_false()
	sel.place_pivot(Vector3.ONE)
	sel.set_mode(SelectionManager.Mode.FACE)
	assert_bool(sel.has_pivot()).is_false()


func test_state_brings_the_pivot_back() -> void:
	var sel := SelectionManager.new()
	sel.set_mode(SelectionManager.Mode.VERTEX)
	sel.select_vertex(1)
	sel.place_pivot(Vector3.ONE)
	var state: Dictionary = sel.get_state()
	sel.clear()
	sel.restore(state)
	assert_vector(sel.pivot).is_equal(Vector3.ONE)


func test_handles_are_at_the_pivot() -> void:
	var node: GoBuildMeshInstance = _cube()
	assert_vector(GoBuildTransformHelpers.selection_center(node)).is_equal(Vector3.ZERO)
	node.selection.place_pivot(Vector3(1, 2, 3))
	assert_vector(GoBuildTransformHelpers.selection_center(node)).is_equal(Vector3(1, 2, 3))


func test_cycle_goes_through_each_place_and_back() -> void:
	var node: GoBuildMeshInstance = _cube()
	var places: Array[Vector3] = GoBuildPivot.positions(node)
	assert_int(places.size()).is_equal(11)
	for i: int in 11:
		GoBuildPivot.cycle(node, 1)
		assert_vector(node.selection.pivot).is_equal(places[(i + 1) % 11])
	GoBuildPivot.cycle(node, -1)
	assert_vector(node.selection.pivot).is_equal(places[10])


func test_flat_selection_has_each_place_once() -> void:
	var node: GoBuildMeshInstance = _cube()
	node.selection.set_selected_faces([0] as Array[int])
	assert_int(GoBuildPivot.positions(node).size()).is_less(8)
	node.selection.clear()
	GoBuildPivot.cycle(node, 1)
	GoBuildPivot.to_world_origin(node)
	assert_bool(node.selection.has_pivot()).is_false()


func test_world_origin_of_a_moved_node() -> void:
	var node: GoBuildMeshInstance = _cube()
	node.transform = Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(3, 0, 0))
	GoBuildPivot.to_world_origin(node)
	assert_vector(node.global_transform * node.selection.pivot) \
			.is_equal_approx(Vector3.ZERO, Vector3.ONE * 1e-4)


func test_drags_turn_and_scale_around_the_pivot() -> void:
	var node: GoBuildMeshInstance = _cube()
	node.selection.place_pivot(Vector3(1, 0, 0))
	var op: GoBuildDragOperation = _drag(node, GoBuildDragOperation.ROT_HANDLE_OFFSET + 1)
	assert_vector(op.drag_centroid).is_equal(Vector3(1, 0, 0))
	var controller := GoBuildDragController.new()
	controller._apply_vertex_scale_uniform(op, op.drag_centroid, 2.0)
	assert_vector(node.go_build_mesh.compute_aabb().position).is_equal(Vector3(-3, -2, -2))
	assert_vector(node.selection.pivot).is_equal(Vector3(1, 0, 0))


func test_pivot_follows_a_move_and_goes_back_when_cancelled() -> void:
	var node: GoBuildMeshInstance = _cube()
	node.selection.place_pivot(Vector3(1, 0, 0))
	var controller := GoBuildDragController.new()
	var op: GoBuildDragOperation = _drag(node, GoBuildDragOperation.AXIS_HANDLE_OFFSET)
	controller.begin(op)
	controller._apply_vertex_translate(node, op, Vector3(0, 5, 0))
	assert_vector(node.selection.pivot).is_equal(Vector3(1, 5, 0))
	controller.cancel()
	assert_vector(node.selection.pivot).is_equal(Vector3(1, 0, 0))


func test_moving_only_the_pivot_leaves_the_mesh() -> void:
	var node: GoBuildMeshInstance = _cube()
	node.selection.place_pivot(Vector3.ZERO)
	var before: Array = node.go_build_mesh.vertices.duplicate()
	var controller := GoBuildDragController.new()
	var op: GoBuildDragOperation = _drag(node, GoBuildDragOperation.AXIS_HANDLE_OFFSET)
	op.moves_only_pivot = true
	controller.begin(op)
	controller._apply_vertex_translate(node, op, Vector3(0, 5, 0))
	controller.commit()
	assert_vector(node.selection.pivot).is_equal(Vector3(0, 5, 0))
	assert_array(Array(node.go_build_mesh.vertices)).is_equal(Array(before))


func test_picks_corners_from_just_outside_and_surfaces_on_the_grid() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(400, 400)
	add_child(view)
	auto_free(view)
	var camera := Camera3D.new()
	view.add_child(camera)
	camera.position = Vector3(0, 0, 6)
	camera.make_current()
	var meshes: Array[GoBuildMeshInstance] = [_cube()]
	var corner: Vector2 = camera.unproject_position(Vector3(1, 1, 1))
	for offset: Vector2 in [Vector2(5, -5), Vector2(-5, 5)]:
		var target: Dictionary = GoBuildPivot.find_target(
				camera, corner + offset, Vector3.ZERO, meshes, 0.5)
		assert_bool(target["is_vertex"]).is_true()
		assert_vector(target["point"]).is_equal(Vector3(1, 1, 1))
	var inside: Dictionary = GoBuildPivot.find_target(
			camera, camera.unproject_position(Vector3(0.45, 0.1, 1)), Vector3.ZERO, meshes, 0.5)
	assert_vector(inside["point"]).is_equal_approx(Vector3(0.5, 0, 1), Vector3.ONE * 1e-3)
	assert_dict(GoBuildPivot.find_target(
			camera, Vector2(10, 10), Vector3.DOWN, meshes, 0.5)).is_empty()

## GdUnit4 tests for [GoBuildClipController].
##
## Covers the state machine, what the preview does to the node and what is handed to
## the commit callback.  Drawing with the mouse needs a camera in a viewport, so the
## tests call the drag steps the mouse handlers use.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT          := preload(
		"res://addons/go_build/mesh/generators/cube_generator.gd")
const _SELECTION_SCRIPT     := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _CLIP_CTRL_SCRIPT     := preload("res://addons/go_build/core/go_build_clip_controller.gd")
const _MIRROR_CTRL_SCRIPT   := preload(
		"res://addons/go_build/core/go_build_mirror_controller.gd")

var _commits: Array = []


func _armed(
		controller := GoBuildClipController.new()) -> GoBuildClipController:
	_commits.clear()
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	controller.grid.chosen_size = 0.25
	controller.start(node, func(
			plane: Plane, keep: int, cap: bool, faces: Array[int]) -> void:
		_commits.append([plane, keep, cap, faces]))
	return controller


## Draw a line over the top of the cube, from [param from] to [param to].
func _draw(controller: GoBuildClipController, from: Vector3, to: Vector3) -> void:
	controller._surface = Plane(Vector3.UP, 1.0)
	controller._start = from
	controller._end = from
	controller._drag = GoBuildClipController.Drag.NEW_LINE
	controller._drag_to(to, false)
	controller._drag = GoBuildClipController.Drag.NONE


func _press(controller: GoBuildClipController, keycode: Key, shift: bool = false) -> int:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	event.shift_pressed = shift
	return controller.handle_input(null, event)


func _width(node: GoBuildMeshInstance) -> float:
	return node.mesh.get_aabb().size.x


func test_preview_leaves_the_real_mesh_alone() -> void:
	var controller: GoBuildClipController = _armed()
	var node: GoBuildMeshInstance = controller._node
	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	assert_float(minf(_width(node), 2.0 - _width(node))).is_equal_approx(0.5, 1e-3)
	assert_int(node.go_build_mesh.faces.size()).is_equal(6)
	assert_float(node.go_build_mesh.compute_aabb().size.x).is_equal_approx(2.0, 1e-4)


func test_escape_drops_the_line_then_leaves() -> void:
	var controller: GoBuildClipController = _armed()
	var node: GoBuildMeshInstance = controller._node
	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	assert_int(_press(controller, KEY_ESCAPE)).is_equal(1)
	assert_bool(controller.has_line()).is_false()
	assert_float(_width(node)).is_equal_approx(2.0, 1e-3)
	assert_bool(controller.is_active()).is_true()
	_press(controller, KEY_ESCAPE)
	assert_bool(controller.is_active()).is_false()


func test_shift_x_switches_sides_then_keeps_both() -> void:
	var controller: GoBuildClipController = _armed()
	var node: GoBuildMeshInstance = controller._node
	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	var front: float = _width(node)
	_press(controller, KEY_X, true)
	assert_float(_width(node)).is_equal_approx(2.0 - front, 1e-3)
	_press(controller, KEY_X, true)
	assert_float(_width(node)).is_equal_approx(2.0, 1e-3)
	_press(controller, KEY_X, true)
	assert_int(controller._keep).is_equal(GoBuildClipController.Keep.JOINED)
	assert_float(_width(node)).is_equal_approx(2.0, 1e-3)
	_press(controller, KEY_X, true)
	assert_float(_width(node)).is_equal_approx(front, 1e-3)
	# Plain X is the delete shortcut, not ours.
	assert_int(_press(controller, KEY_X)).is_equal(0)


func test_selected_faces_are_the_only_ones_clipped() -> void:
	var controller: GoBuildClipController = _armed()
	var node: GoBuildMeshInstance = controller._node
	node.selection.set_mode(SelectionManager.Mode.FACE)
	node.selection.set_selected_faces([0])
	assert_str(controller.hint_text()).contains("selected faces")
	controller._keep = GoBuildClipController.Keep.BACK
	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	assert_float(_width(node)).is_equal_approx(2.0, 1e-3)
	# Two meshes are not offered.
	_press(controller, KEY_X, true)
	assert_int(controller._kept()).is_equal(GoBuildClipController.Keep.JOINED)
	_press(controller, KEY_SPACE)
	assert_int(_commits[0][1]).is_equal(GoBuildClipController.Keep.JOINED)
	assert_array(_commits[0][3]).is_equal([0])
	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	_press(controller, KEY_X, true)
	assert_int(controller._kept()).is_equal(GoBuildClipController.Keep.FRONT)

	# A selection in another mode does not count, nor does one of the whole mesh.
	node.selection.set_selected_faces([0, 1, 2, 3, 4, 5])
	assert_array(controller._selected_faces()).is_empty()
	node.selection.set_mode(SelectionManager.Mode.EDGE)
	assert_array(controller._selected_faces()).is_empty()


func test_c_toggles_the_cap() -> void:
	var controller: GoBuildClipController = _armed()
	var node: GoBuildMeshInstance = controller._node
	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	var capped: int = node.mesh.get_faces().size()
	_press(controller, KEY_C)
	assert_int(node.mesh.get_faces().size()).is_equal(capped - 6)


func test_enter_applies_and_leaves_space_applies_and_stays() -> void:
	var controller: GoBuildClipController = _armed()
	_press(controller, KEY_ENTER)
	assert_int(_commits.size()).is_equal(0)
	assert_bool(controller.is_active()).is_true()

	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	_press(controller, KEY_SPACE)
	assert_int(_commits.size()).is_equal(1)
	assert_bool(controller.is_active()).is_true()
	assert_bool(controller.has_line()).is_false()
	assert_float(_width(controller._node)).is_equal_approx(2.0, 1e-3)

	_draw(controller, Vector3(-0.5, 1, 1), Vector3(-0.5, 1, -1))
	_press(controller, KEY_ENTER)
	assert_int(_commits.size()).is_equal(2)
	assert_bool(controller.is_active()).is_false()
	var plane: Plane = _commits[1][0]
	assert_float(plane.distance_to(Vector3(-0.5, 7, 3))).is_equal_approx(0.0, 1e-4)
	assert_int(_commits[1][1]).is_equal(GoBuildClipController.Keep.FRONT)
	assert_bool(_commits[1][2]).is_true()


func test_line_that_misses_the_mesh_does_not_apply() -> void:
	var controller: GoBuildClipController = _armed()
	_draw(controller, Vector3(4, 1, 1), Vector3(4, 1, -1))
	assert_int(_press(controller, KEY_ENTER)).is_equal(1)
	assert_int(_commits.size()).is_equal(0)
	assert_bool(controller.has_line()).is_true()


func test_dragging_an_end_or_the_whole_line_snaps() -> void:
	var controller: GoBuildClipController = _armed()
	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	controller._drag = GoBuildClipController.Drag.END
	controller._drag_to(Vector3(0.3, 1, -0.9), false)
	assert_vector(controller._end).is_equal_approx(Vector3(0.25, 1, -1), Vector3.ONE * 1e-4)

	controller._drag = GoBuildClipController.Drag.WHOLE
	controller._grab_point = Vector3(0.4, 1, 0)
	controller._grab_start = controller._start
	controller._grab_end = controller._end
	controller._drag_to(Vector3(0.0, 1, 0), false)
	assert_vector(controller._start).is_equal_approx(Vector3(0, 1, 1), Vector3.ONE * 1e-4)
	assert_vector(controller._end).is_equal_approx(Vector3(-0.25, 1, -1), Vector3.ONE * 1e-4)


func test_undo_during_a_preview_keeps_the_undone_mesh() -> void:
	var controller: GoBuildClipController = _armed()
	var node: GoBuildMeshInstance = controller._node
	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	node.restore_and_bake(CubeGenerator.generate(3.0, 1.0, 1.0).take_snapshot())
	controller.on_mesh_changed()
	assert_bool(controller.has_line()).is_false()
	controller.cancel()
	assert_float(_width(node)).is_equal_approx(3.0, 1e-3)


func test_local_plane_follows_a_scaled_and_turned_node() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.global_transform = Transform3D(
			Basis.from_euler(Vector3(0.3, 1.1, -0.4)) * Basis.from_scale(Vector3(1, 3, 0.5)),
			Vector3(4, -2, 7))
	var world := Plane(Vector3(1, 2, -1).normalized(), 0.8)
	var local: Plane = GoBuildClipController.local_plane(
			node, world, GoBuildClipController.Keep.FRONT)
	for point: Vector3 in [Vector3(1, 0, 0), Vector3(0, 1, 5), Vector3(-3, 2, 1)]:
		var on_plane: Vector3 = node.to_local(world.project(point))
		assert_float(local.distance_to(on_plane)).is_equal_approx(0.0, 1e-3)
	var ahead: Vector3 = node.to_local(world.normal * 50.0)
	assert_bool(local.is_point_over(ahead)).is_true()
	assert_bool((GoBuildClipController.local_plane(node, world,
			GoBuildClipController.Keep.BACK)).is_point_over(ahead)).is_false()


func test_copy_with_mesh_keeps_the_settings() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.position = Vector3(1, 2, 3)
	node.auto_uv_scale = 2.5
	node.collision_layer = 4
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_to_group("walls", true)
	node.go_build_mesh = CubeGenerator.generate()
	var other: GoBuildMesh = CubeGenerator.generate(3.0, 1.0, 1.0)
	var copy: GoBuildMeshInstance = auto_free(node.copy_with_mesh(other))
	assert_vector(copy.position).is_equal(Vector3(1, 2, 3))
	assert_float(copy.auto_uv_scale).is_equal(2.5)
	assert_int(copy.collision_layer).is_equal(4)
	assert_int(copy.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_bool(copy.is_in_group("walls")).is_true()
	assert_object(copy.go_build_mesh).is_same(other)
	assert_object(node.go_build_mesh).is_not_same(other)


func test_mirror_previews_a_copy_then_each_joined_side() -> void:
	var controller: GoBuildClipController = _armed(GoBuildMirrorController.new())
	var node: GoBuildMeshInstance = controller._node
	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	assert_float(_width(node)).is_equal_approx(3.0, 1e-3)
	var widths: Array[float] = []
	for i: int in 2:
		_press(controller, KEY_X, true)
		widths.append(_width(node))
	assert_float(widths.min()).is_equal_approx(1.0, 1e-3)
	assert_float(widths.max()).is_equal_approx(3.0, 1e-3)
	assert_int(node.go_build_mesh.faces.size()).is_equal(6)
	_press(controller, KEY_ENTER)
	assert_int(_commits.size()).is_equal(1)
	assert_int(_commits[0][1]).is_equal(GoBuildClipController.Keep.BACK)
	assert_float(_width(node)).is_equal_approx(2.0, 1e-3)


func test_mirror_copy_needs_no_contact_with_the_mesh() -> void:
	var controller: GoBuildClipController = _armed(GoBuildMirrorController.new())
	_draw(controller, Vector3(3, 1, 1), Vector3(3, 1, -1))
	_press(controller, KEY_ENTER)
	assert_int(_commits.size()).is_equal(1)


func test_turning_lays_the_plane_flat_and_back() -> void:
	var controller: GoBuildClipController = _armed()
	_draw(controller, Vector3(0.5, 1, 1), Vector3(0.5, 1, -1))
	var upright: Plane = controller._turned_plane()
	_press(controller, KEY_F)
	var flat: Plane = controller._turned_plane()
	assert_float(absf(flat.normal.y)).is_equal_approx(1.0, 1e-3)
	assert_float(flat.distance_to(Vector3(0.5, 1, 0))).is_equal_approx(0.0, 1e-3)
	_press(controller, KEY_G)
	assert_bool(controller._turned_plane().is_equal_approx(upright)).is_true()

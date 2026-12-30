## Tests for editing parts of several meshes at once: [GoBuildPartners], [GoBuildDragPartner]
## and [GoBuildPartFinder].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PARTNERS_SCRIPT := preload("res://addons/go_build/core/go_build_partners.gd")
const _DRAG_PARTNER_SCRIPT := preload("res://addons/go_build/core/go_build_drag_partner.gd")
const _FINDER_SCRIPT := preload("res://addons/go_build/core/go_build_part_finder.gd")
const _NUDGE_SCRIPT := preload("res://addons/go_build/core/go_build_nudge.gd")
const _PIVOT_SCRIPT := preload("res://addons/go_build/core/go_build_pivot.gd")
const _OP := preload("res://addons/go_build/core/go_build_drag_operation.gd")
const _CONTROLLER_SCRIPT := preload("res://addons/go_build/core/go_build_drag_controller.gd")
## An undo history that works in tests.
const _FAKE_UNDO := preload("res://tests/core/go_build_object_tools_test.gd").FakeUndo
const _JOINT_SCRIPT := preload("res://addons/go_build/core/go_build_joint_edit.gd")
const _ALIGN_SCRIPT := preload("res://addons/go_build/core/go_build_align.gd")
const _DELETE_SCRIPT := preload("res://addons/go_build/mesh/operations/delete_operation.gd")
const _FACE_DRAWER_SCRIPT := preload("res://addons/go_build/core/go_build_face_drawer.gd")
const _PANEL_SCRIPT := preload("res://addons/go_build/core/go_build_panel.gd")
const _PREVIEW_SCRIPT := preload("res://addons/go_build/core/go_build_param_preview.gd")
const _NEAR := Vector3.ONE * 1e-3

var _viewport: SubViewport
var _camera: Camera3D
var _leader: GoBuildMeshInstance
## Turned, stretched and elsewhere, unlike the leader.
var _partner: GoBuildMeshInstance


func before_test() -> void:
	_viewport = auto_free(SubViewport.new())
	_viewport.size = Vector2i(1200, 800)
	add_child(_viewport)
	_camera = Camera3D.new()
	_viewport.add_child(_camera)
	_camera.look_at_from_position(Vector3(3, 5, 12), Vector3(2, 0, 0))
	_leader = _add_cube(Transform3D.IDENTITY)
	_partner = _add_cube(Transform3D(
			Basis(Vector3.UP, 0.7).scaled_local(Vector3(2.0, 1.0, 0.5)), Vector3(5, 0, 0)))
	_leader.selection.set_mode(SelectionManager.Mode.FACE)


func _add_cube(at: Transform3D) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	_viewport.add_child(node)
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	node.transform = at
	return node


## Select the top of both, or only that of the partner.
func _select_tops(also_leader: bool = true) -> void:
	_leader.partners.add(_partner)
	for node: GoBuildMeshInstance in [_leader, _partner]:
		if node == _partner or also_leader:
			node.selection.select_face(_top(node))


func _top(node: GoBuildMeshInstance) -> int:
	for i: int in node.go_build_mesh.faces.size():
		if node.go_build_mesh.compute_face_normal(node.go_build_mesh.faces[i]).y > 0.9:
			return i
	return -1


func _world_vertices(node: GoBuildMeshInstance) -> PackedVector3Array:
	return node.global_transform * PackedVector3Array(node.go_build_mesh.vertices)


## Check that the top of [param node] went from [param before] where [param change] takes it,
## and the rest stayed.
func _assert_top_moved(
		node: GoBuildMeshInstance, before: PackedVector3Array, change: Transform3D) -> void:
	var now: PackedVector3Array = _world_vertices(node)
	for i: int in before.size():
		assert_vector(now[i]).is_equal_approx(
				change * before[i] if before[i].y > 0.5 else before[i], _NEAR)


# ---------------------------------------------------------------------------
# Partners
# ---------------------------------------------------------------------------

func test_partners_follow_the_mode_and_report_their_selection() -> void:
	var reports: Array[int] = [0]
	_leader.selection.selection_changed.connect(func() -> void: reports[0] += 1)
	_leader.partners.add(_partner)
	assert_int(_partner.selection.get_mode()).is_equal(SelectionManager.Mode.FACE)
	_partner.selection.select_face(1)
	assert_int(reports[0]).is_equal(1)
	assert_bool(_leader.partners.has_selection()).is_true()
	_leader.partners.switch_mode(SelectionManager.Mode.EDGE, SelectionHelpers.Reach.WHOLE)
	assert_int(_partner.selection.get_selected_edges().size()).is_equal(4)
	_leader.partners.clear()
	assert_int(_partner.selection.get_mode()).is_equal(SelectionManager.Mode.OBJECT)
	assert_bool(_leader.partners.has_any() or _partner.partners.is_led).is_false()
	reports[0] = 0
	_partner.selection.set_mode(SelectionManager.Mode.FACE)
	assert_int(reports[0]).is_equal(0)


func test_a_deleted_partner_does_not_count_until_it_is_back() -> void:
	_select_tops(false)
	_viewport.remove_child(_partner)
	assert_bool(_leader.partners.has_selection()).is_false()
	_viewport.add_child(_partner)
	assert_bool(_leader.partners.has_selection()).is_true()
	_partner.free()
	assert_array(_leader.partners.list()).is_empty()
	_leader.partners.clear()


func test_the_center_is_that_of_everything_selected() -> void:
	_select_tops()
	assert_vector(GoBuildTransformHelpers.selection_center(_leader)).is_equal_approx(
			Vector3(2.5, 1, 0), _NEAR)
	_leader.selection.clear()
	assert_vector(GoBuildTransformHelpers.selection_center(_leader)).is_equal_approx(
			Vector3(5, 1, 0), _NEAR)
	assert_vector(GoBuildPivot.positions(_leader)[0]).is_equal_approx(Vector3(5, 1, 0), _NEAR)


func test_the_pivot_goes_back_when_the_selection_of_a_partner_changes() -> void:
	_select_tops()
	_leader.selection.place_pivot(Vector3.UP)
	_partner.selection.clear()
	assert_bool(_leader.selection.has_pivot()).is_false()


# ---------------------------------------------------------------------------
# Moving
# ---------------------------------------------------------------------------

func test_nudges_move_and_rotate_all_in_one_step() -> void:
	var undo := _FAKE_UNDO.new()
	var history: UndoRedo = auto_free(undo.history)
	_select_tops()
	var first: PackedVector3Array = _world_vertices(_leader)
	var second: PackedVector3Array = _world_vertices(_partner)
	GoBuildNudge.move(_leader, Vector3(0, 0.5, 0.25), false, undo)
	var move := Transform3D(Basis(), Vector3(0, 0.5, 0.25))
	_assert_top_moved(_leader, first, move)
	_assert_top_moved(_partner, second, move)
	assert_int(history.get_history_count()).is_equal(1)
	history.undo()
	_assert_top_moved(_partner, second, Transform3D.IDENTITY)
	GoBuildNudge.rotate(_leader, Vector3.UP, 0.3, undo)
	var center := Vector3(2.5, 1, 0)
	var turn := Basis(Vector3.UP, 0.3)
	_assert_top_moved(_leader, first, Transform3D(turn, center - turn * center))
	_assert_top_moved(_partner, second, Transform3D(turn, center - turn * center))


func _begin(handle: int, press: Vector3) -> GoBuildDragController:
	var initial: Dictionary = {}
	for index: int in GoBuildTransformHelpers.get_affected_vertex_indices(_leader):
		initial[index] = _leader.go_build_mesh.vertices[index]
	var op := GoBuildDragOperation.create_for_gizmo_handle(
			_leader, handle, initial, _leader.begin_edit(), "", 0.25, 15.0, 0.1,
			GoBuildDragOperation.SnapMode.WORLD_GRID, true, false, 1,
			GoBuildDragPartner.of(_leader))
	op.press_position = _camera.unproject_position(press)
	var controller := GoBuildDragController.new()
	controller.begin(op)
	return controller


## The change that the drag [param op] stands for, in world space.
func _change_of(op: GoBuildDragOperation) -> Transform3D:
	var basis := Basis()
	match op.delta_mode:
		GoBuildDragOperation.DeltaMode.ROTATE:
			basis = Basis(op.world_axis, op._gizmo_cumulative_angle)
		GoBuildDragOperation.DeltaMode.SCALE_UNIFORM:
			basis = Basis() * op._gizmo_cumulative_scale
	return Transform3D(basis, op.drag_centroid - basis * op.drag_centroid
			+ op._gizmo_cumulative_translate)


func test_drags_change_all_meshes_alike() -> void:
	for also_leader: bool in [true, false]:
		_leader.partners.clear()
		_leader.selection.clear()
		_select_tops(also_leader)
		for handle: int in [_OP.AXIS_HANDLE_OFFSET + 1, _OP.PLANE_HANDLE_OFFSET + 2,
				_OP.ROT_HANDLE_OFFSET + 1, _OP.UNIFORM_SCALE_HANDLE_ID]:
			var first: PackedVector3Array = _world_vertices(_leader)
			var second: PackedVector3Array = _world_vertices(_partner)
			var controller := _begin(handle, GoBuildTransformHelpers.selection_center(_leader))
			for i: int in 10:
				controller.handle_motion_raw(Vector2(6, -7), false, false, _camera)
			var change: Transform3D = _change_of(controller.get_operation())
			assert_bool(change.is_equal_approx(Transform3D.IDENTITY)).is_false()
			_assert_top_moved(_partner, second, change)
			_assert_top_moved(_leader, first, change if also_leader else Transform3D.IDENTITY)
			controller.cancel()
			_assert_top_moved(_partner, second, Transform3D.IDENTITY)
			assert_bool(_partner.is_previewing()).is_false()


func test_an_extruding_drag_extrudes_each_mesh() -> void:
	var undo := _FAKE_UNDO.new()
	var history: UndoRedo = auto_free(undo.history)
	for mode: SelectionManager.Mode in [SelectionManager.Mode.FACE, SelectionManager.Mode.EDGE]:
		_leader.partners.clear()
		_leader.selection.set_mode(mode)
		_leader.selection.clear()
		_leader.partners.add(_partner)
		var chosen: Array[int] = [_top(_partner)]
		if mode == SelectionManager.Mode.EDGE:
			chosen = [_partner.go_build_mesh.edges_of_face(chosen[0])[0]]
		_partner.selection.set_selected_elements(chosen)
		var before: Dictionary = _partner.go_build_mesh.take_snapshot()
		var parts: Array[GoBuildDragPartner] = GoBuildDragPartner.of(_leader, true)
		assert_int(parts.size()).is_equal(1)
		parts[0].begin(false)
		parts[0].apply(Transform3D(Basis(), Vector3(0, 0.5, 0)))
		parts[0].finish()
		var is_face: bool = mode == SelectionManager.Mode.FACE
		assert_int(_partner.go_build_mesh.faces.size()).is_equal(10 if is_face else 7)
		assert_float(_partner.go_build_mesh.compute_aabb().end.y).is_equal_approx(1.5, 1e-4)
		for index: int in GoBuildTransformHelpers.vertices_of(
				_partner.go_build_mesh, mode, _partner.selection.get_selected_elements()):
			assert_float(_partner.go_build_mesh.vertices[index].y).is_equal_approx(1.5, 1e-4)
		undo.create_action("Extrude")
		parts[0].add_undo(undo)
		undo.commit_action()
		history.undo()
		assert_int(_partner.go_build_mesh.faces.size()).is_equal(6)
		assert_array(_partner.go_build_mesh.vertices).contains_exactly(before["vertices"])


# ---------------------------------------------------------------------------
# Tools
# ---------------------------------------------------------------------------

func test_a_tool_works_on_the_meshes_with_a_selection() -> void:
	_leader.partners.add(_partner)
	assert_array(_leader.partners.to_change()).contains_exactly([_leader, _partner])
	_partner.selection.select_face(0)
	assert_array(_leader.partners.to_change()).contains_exactly([_partner])
	assert_array(_leader.partners.to_change(true)).contains_exactly([_leader, _partner])
	_leader.partners.switch_mode(SelectionManager.Mode.OBJECT, SelectionHelpers.Reach.WHOLE)
	assert_array(_leader.partners.to_change(true)).contains_exactly([_leader])


func test_a_joint_edit_is_one_undo_step() -> void:
	var undo := _FAKE_UNDO.new()
	var history: UndoRedo = auto_free(undo.history)
	var joint := GoBuildJointEdit.new()
	joint.commit(undo)
	assert_int(history.get_history_count()).is_equal(0)
	for node: GoBuildMeshInstance in [_leader, _partner]:
		joint.run(node, "Delete Face", func() -> void:
				DeleteOperation.apply_faces(node.go_build_mesh, [0] as Array[int]))
		assert_int(node.go_build_mesh.faces.size()).is_equal(5)
	joint.commit(undo)
	assert_int(history.get_history_count()).is_equal(1)
	assert_array(_face_counts()).contains_exactly([5, 5])
	history.undo()
	assert_array(_face_counts()).contains_exactly([6, 6])
	history.redo()
	assert_array(_face_counts()).contains_exactly([5, 5])


func _face_counts() -> Array:
	return [_leader, _partner].map(func(node: GoBuildMeshInstance) -> int:
			return node.go_build_mesh.faces.size())


func test_buttons_and_selection_tools_count_all_meshes() -> void:
	var drawer: GoBuildFaceDrawer = auto_free(GoBuildFaceDrawer.new())
	add_child(drawer)
	var panel: GoBuildPanel = auto_free(GoBuildPanel.new())
	add_child(panel)
	drawer.set_target(_leader)
	panel.set_target(_leader)
	_select_tops(false)
	drawer.refresh_buttons()
	assert_bool(drawer._flip_btn.disabled).is_false()
	assert_bool(drawer._inset_btn.disabled).is_false()
	assert_object(drawer._target).is_same(_leader)
	panel.trigger_grow()
	assert_int(_partner.selection.get_selected_faces().size()).is_equal(5)
	assert_array(_leader.selection.get_selected_faces()).is_empty()
	panel.trigger_select_all()
	assert_int(_partner.selection.get_selected_faces().size()).is_equal(6)
	assert_int(_leader.selection.get_selected_faces().size()).is_equal(6)
	assert_object(panel._target).is_same(_leader)


func test_arrows_extrude_on_all_meshes() -> void:
	var undo := _FAKE_UNDO.new()
	var history: UndoRedo = auto_free(undo.history)
	_select_tops()
	GoBuildNudge.move(_leader, Vector3.UP, true, undo)
	assert_array(_face_counts()).contains_exactly([10, 10])
	for node: GoBuildMeshInstance in [_leader, _partner]:
		assert_float((node.global_transform * node.go_build_mesh.compute_aabb()).end.y) \
				.is_equal_approx(2.0, 1e-4)
	history.undo()
	assert_array(_face_counts()).contains_exactly([6, 6])


func test_lining_up_goes_by_the_furthest_of_all_meshes() -> void:
	var undo := _FAKE_UNDO.new()
	auto_free(undo.history)
	_partner.position.y = 2.0
	_select_tops()
	GoBuildAlign.line_up(_leader, Vector3.UP, undo)
	assert_float(_leader.go_build_mesh.compute_aabb().end.y).is_equal_approx(3.0, 1e-4)
	assert_float(_partner.go_build_mesh.compute_aabb().end.y).is_equal_approx(1.0, 1e-4)


# ---------------------------------------------------------------------------
# Previews
# ---------------------------------------------------------------------------

func _inset_previews() -> Array[GoBuildParamPreview]:
	_select_tops()
	var drawer: GoBuildFaceDrawer = auto_free(GoBuildFaceDrawer.new())
	add_child(drawer)
	var previews: Array[GoBuildParamPreview] = []
	for node: GoBuildMeshInstance in [_leader, _partner]:
		drawer.set_target(node)
		previews.append(drawer.prepare_inset())
	return previews


func test_one_parameter_drives_the_previews_of_all_meshes() -> void:
	var previews: Array[GoBuildParamPreview] = _inset_previews()
	# The partner is half as deep.
	assert_float(previews[0].param_max).is_greater(previews[1].param_max)
	var committed: Array[Node] = []
	var controller := GoBuildDragController.new()
	for preview: GoBuildParamPreview in previews:
		preview.post_commit_fn = func() -> void:
				# A switch of mode cancels what is active.
				assert_bool(controller.is_active()).is_false()
				committed.append(preview.node)
	var op := GoBuildDragOperation.new()
	op.delta_mode = GoBuildDragOperation.DeltaMode.PARAM_LINEAR
	op.preview_mode = true
	op.take_previews(previews)
	op.param_start = 0.1
	assert_float(op.param_max).is_equal(previews[0].param_max)
	controller.begin_with_initial_apply(op)
	assert_array(_face_counts()).contains_exactly([10, 10])
	assert_bool(_partner.is_previewing()).is_true()
	# As wide as the leader allows, which is too wide for the partner.
	controller.set_param(op.param_max)
	controller.refresh_param()
	assert_array(_face_counts()).contains_exactly([10, 10])
	controller.commit()
	assert_array(_face_counts()).contains_exactly([10, 10])
	assert_array(committed).contains_exactly([_leader, _partner])
	assert_bool(_leader.is_previewing() or _partner.is_previewing()).is_false()


func test_cancelling_a_preview_restores_all_meshes() -> void:
	var before: Dictionary = _partner.go_build_mesh.take_snapshot()
	var op := GoBuildDragOperation.new()
	op.delta_mode = GoBuildDragOperation.DeltaMode.PARAM_LINEAR
	op.preview_mode = true
	op.take_previews(_inset_previews())
	op.param_start = 0.1
	var controller := GoBuildDragController.new()
	controller.begin_with_initial_apply(op)
	controller.cancel()
	assert_array(_face_counts()).contains_exactly([6, 6])
	assert_array(_partner.go_build_mesh.vertices).contains_exactly(before["vertices"])
	assert_bool(_partner.is_previewing()).is_false()


func test_a_preview_keeps_to_its_own_range() -> void:
	var preview := GoBuildParamPreview.new()
	var got: Array[float] = []
	preview.param_max = 1.0
	preview.apply_fn = func(param: float) -> void: got.append(param)
	preview.finish_fn = preview.apply_fn
	preview.apply(3.0)
	preview.finish(-1.0)
	assert_array(got).contains_exactly([1.0, 0.0])


func test_a_position_follows_the_mouse_where_it_goes_the_other_way() -> void:
	var first := GoBuildParamPreview.new()
	var other := GoBuildParamPreview.new()
	var got: Array[float] = []
	other.apply_fn = func(param: float) -> void: got.append(param)
	other.screen_direction = Vector2.LEFT
	other.param_min = -1.0
	other.param_max = 0.0
	other.turn_like(first)
	other.apply(-0.25)
	other.is_position = true
	other.turn_like(first)
	assert_float(other.param_max).is_equal(1.0)
	other.apply(0.25)
	other.apply(-0.5)
	assert_array(got).contains_exactly([-0.25, -0.25, 0.0])


# ---------------------------------------------------------------------------
# Finding what is clicked
# ---------------------------------------------------------------------------

func test_the_mesh_under_the_mouse_decides_between_parts_in_the_same_place() -> void:
	_partner.transform = Transform3D(Basis(), Vector3(2, 0, 0))
	_camera.look_at_from_position(Vector3(1, 5, 12), Vector3(1, 0, 0))
	var at: Vector2 = _camera.unproject_position(Vector3(1, 1, 1))
	var picks: Dictionary = {}
	for node: GoBuildMeshInstance in [_leader, _partner]:
		picks[node] = PickingHelper.find_nearest_vertex(
				_camera, at, node, node.go_build_mesh, -1.0, true)
		assert_int(picks[node]).is_not_equal(-1)
	for front: GoBuildMeshInstance in [_leader, _partner]:
		assert_object(GoBuildPartFinder.nearest(
				_camera, at, picks, SelectionManager.Mode.VERTEX, front, true)).is_same(front)


func test_a_part_behind_another_mesh_is_not_found_unless_it_is_shown() -> void:
	_partner.transform = Transform3D(Basis(), Vector3(0, 0, -4))
	_camera.look_at_from_position(Vector3(0, 0, 12), Vector3.ZERO)
	var corner := Vector3(1, 1, -3)
	var at: Vector2 = _camera.unproject_position(corner)
	var picks: Dictionary = {_partner: PickingHelper.find_nearest_vertex(
			_camera, at, _partner, _partner.go_build_mesh, -1.0, true)}
	for covered: bool in [true, false]:
		assert_object(GoBuildPartFinder.nearest(_camera, at, picks,
				SelectionManager.Mode.VERTEX, _leader, covered)).is_same(
				null if covered else _partner)


func test_visible_corners_and_edges_are_found_from_the_inside_of_a_flat_face() -> void:
	_leader.go_build_mesh = CubeGenerator.generate(20.0, 0.2, 20.0)
	_camera.look_at_from_position(Vector3(0, 3, 18), Vector3(0, 0, -4))
	var mesh: GoBuildMesh = _leader.go_build_mesh
	# At the far side a few pixels nearer to the viewer are metres on the floor.
	var corner := Vector3(-10, 0.1, -10)
	var found: int = PickingHelper.find_nearest_vertex(_camera,
			_camera.unproject_position(corner) + Vector2(4, 4), _leader, mesh, -1.0, true, true)
	assert_int(found).is_not_equal(-1)
	assert_vector(mesh.vertices[found]).is_equal_approx(corner, _NEAR)
	var edge: int = PickingHelper.find_nearest_edge(_camera,
			_camera.unproject_position(Vector3(0, 0.1, -10)) + Vector2(0, 4),
			_leader, mesh, -1.0, true, true)
	assert_int(edge).is_not_equal(-1)
	assert_float(mesh.vertices[mesh.edges[edge].vertex_a].z).is_equal_approx(-10.0, 1e-3)
	# The one below it, at the back, is hidden.
	var low := Vector3(0, -0.1, -10)
	edge = PickingHelper.find_nearest_edge(
			_camera, _camera.unproject_position(low), _leader, mesh, 1.0, true)
	assert_int(edge).is_equal(-1)

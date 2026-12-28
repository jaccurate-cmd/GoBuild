## Tests for [TextureLock], and for the drags and nudges that use it.
@tool
extends GdUnitTestSuite

const _LOCK_SCRIPT := preload("res://addons/go_build/uv/texture_lock.gd")
const _NUDGE_SCRIPT := preload("res://addons/go_build/core/go_build_nudge.gd")
const _DRAG_SCRIPT := preload("res://addons/go_build/core/go_build_drag_controller.gd")
const _FAKE_UNDO := preload("res://tests/core/go_build_object_tools_test.gd").FakeUndo
const _MODES := GoBuildFace.UvMode

var _node: GoBuildMeshInstance
var _undo: _FAKE_UNDO
var _history: UndoRedo


func before_test() -> void:
	_node = auto_free(GoBuildMeshInstance.new())
	add_child(_node)
	_node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_node._apply_auto_uv()
	_node.selection.set_mode(SelectionManager.Mode.FACE)
	_node.selection.select_face(_top())
	_undo = _FAKE_UNDO.new()
	_history = auto_free(_undo.history)


func _top() -> int:
	return range(_node.go_build_mesh.faces.size()).filter(func(index: int) -> bool:
			return _node.go_build_mesh.compute_face_normal(
					_node.go_build_mesh.faces[index]).y > 0.9)[0]


func _all_uvs() -> Array:
	return _node.go_build_mesh.faces.map(func(face: GoBuildFace) -> Array:
			return Array(face.uvs).duplicate())


func _is_same(a: Array, b: Array) -> bool:
	return range(a.size()).all(func(i: int) -> bool: return a[i].distance_to(b[i]) < 1e-3)


## Drag the top face with the handle [param id], as far as [param by] tells.
func _drag(id: int, by: Callable, locks: bool) -> GoBuildDragController:
	var initial: Dictionary = {}
	for vertex: int in GoBuildTransformHelpers.get_affected_vertex_indices(_node):
		initial[vertex] = _node.go_build_mesh.vertices[vertex]
	var op := GoBuildDragOperation.create_for_gizmo_handle(
			_node, id, initial, _node.go_build_mesh.take_snapshot(), "",
			0.25, 15.0, 0.1, GoBuildDragOperation.SnapMode.WORLD_GRID, {}, 0.0, true, false)
	op.locks_textures = locks
	var controller := GoBuildDragController.new()
	controller.begin(op)
	by.call(controller, op)
	controller._schedule_gizmo_apply(_node)
	controller._flush_gizmo_apply_deferred()
	return controller


func test_a_nudged_face_takes_its_texture_along() -> void:
	var before: Array = _all_uvs()
	GoBuildNudge.move(_node, Vector3(0.3, 0, 0), false, _undo)
	assert_bool(_is_same(_all_uvs()[_top()], before[_top()])).is_false()
	_history.undo()
	GoBuildNudge.move(_node, Vector3(0.3, 0, 0), false, _undo, true)
	assert_bool(_is_same(_all_uvs()[_top()], before[_top()])).is_true()
	# It stays there when something else is edited later.
	_node._do_operation(func() -> void: pass)
	assert_bool(_is_same(_all_uvs()[_top()], before[_top()])).is_true()
	assert_int(_node.go_build_mesh.faces[_top()].uv_projection_mode).is_equal(_MODES.AXES)
	_history.undo()
	assert_int(_node.go_build_mesh.faces[_top()].uv_projection_mode).is_equal(_MODES.NONE)
	_history.redo()
	assert_bool(_is_same(_all_uvs()[_top()], before[_top()])).is_true()


func test_a_turned_or_extruded_face_takes_its_texture_along() -> void:
	var before: Array = _all_uvs()
	GoBuildNudge.rotate(_node, Vector3.UP, 0.4, _undo, true)
	assert_bool(_is_same(_all_uvs()[_top()], before[_top()])).is_true()
	GoBuildNudge.move(_node, Vector3(0.3, 0.5, 0), true, _undo, true)
	assert_int(_node.go_build_mesh.faces.size()).is_equal(10)
	assert_bool(_is_same(_all_uvs()[_top()], before[_top()])).is_true()


func test_faces_that_move_in_part_are_projected_as_without_a_lock() -> void:
	GoBuildNudge.move(_node, Vector3(0, 1, 0), false, _undo)
	var unlocked: Array = _all_uvs()
	_history.undo()
	GoBuildNudge.move(_node, Vector3(0, 1, 0), false, _undo, true)
	for i: int in unlocked.size():
		assert_bool(i == _top() or _is_same(_all_uvs()[i], unlocked[i])).is_true()


func test_a_dragged_face_keeps_its_texture_when_scaled() -> void:
	var stretch := func(controller: GoBuildDragController, op: GoBuildDragOperation) -> void:
		controller._apply_in_world(op, Basis.from_scale(Vector3(3, 1, 0.5)))
	for locks: bool in [false, true]:
		var before: Array = _all_uvs()
		var controller := _drag(GoBuildDragOperation.UNIFORM_SCALE_HANDLE_ID, stretch, locks)
		assert_bool(_is_same(_all_uvs()[_top()], before[_top()])).is_equal(locks)
		controller.commit()
		_node._apply_auto_uv()
		assert_bool(_is_same(_all_uvs()[_top()], before[_top()])).is_equal(locks)


func test_a_cancelled_or_empty_drag_changes_nothing() -> void:
	var nothing := func(_controller: GoBuildDragController, _op: GoBuildDragOperation) -> void:
		pass
	var move := func(controller: GoBuildDragController, op: GoBuildDragOperation) -> void:
		controller._apply_vertex_translate(_node, op, Vector3.RIGHT)
	var before: Array = _all_uvs()
	_drag(GoBuildDragOperation.AXIS_HANDLE_OFFSET, move, true).cancel()
	assert_int(_node.go_build_mesh.faces[_top()].uv_projection_mode).is_equal(_MODES.NONE)
	assert_bool(_is_same(_all_uvs()[_top()], before[_top()])).is_true()
	_drag(GoBuildDragOperation.AXIS_HANDLE_OFFSET, nothing, true).commit()
	assert_int(_node.go_build_mesh.faces[_top()].uv_projection_mode).is_equal(_MODES.NONE)


func test_textures_that_axes_cannot_describe_keep_their_uvs() -> void:
	var face: GoBuildFace = _node.go_build_mesh.faces[_top()]
	face.uv_projection_mode = _MODES.SPHERICAL
	face.uvs = [Vector2(0, 0), Vector2(1, 0), Vector2(1.5, 1), Vector2(0, 1)] as Array[Vector2]
	var before: Array = Array(face.uvs).duplicate()
	GoBuildNudge.move(_node, Vector3(0.3, 0, 0), false, _undo, true)
	face = _node.go_build_mesh.faces[_top()]
	assert_int(face.uv_projection_mode).is_equal(_MODES.CUSTOM)
	assert_bool(_is_same(Array(face.uvs), before)).is_true()


func test_a_bent_face_gets_axes_too() -> void:
	var mesh: GoBuildMesh = _node.go_build_mesh
	mesh.vertices[mesh.faces[_top()].vertex_indices[0]].y += 0.25
	_node._apply_auto_uv()
	var before: Array = _all_uvs()
	GoBuildNudge.move(_node, Vector3(1, 0, 0), false, _undo, true)
	assert_int(_node.go_build_mesh.faces[_top()].uv_projection_mode).is_equal(_MODES.AXES)
	assert_bool(range(4).all(func(i: int) -> bool:
			return _all_uvs()[_top()][i].distance_to(before[_top()][i]) < 5e-3)).is_true()


func test_small_moves_far_from_the_origin_count() -> void:
	var mesh: GoBuildMesh = _node.go_build_mesh
	for i: int in mesh.vertices.size():
		mesh.vertices[i].x += 4000.0
	_node._apply_auto_uv()
	var before: Array = _all_uvs()
	for i: int in 10:
		GoBuildNudge.move(_node, Vector3(0.03125, 0, 0), false, _undo, true)
	assert_float(_all_uvs()[_top()][0].distance_to(before[_top()][0])).is_less(0.02)

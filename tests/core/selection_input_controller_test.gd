## Tests for selecting by dragging in [SelectionInputController].
##
## In edge mode only, because faces also look for other meshes in the edited scene.
@tool
extends GdUnitTestSuite

const _CENTER := Vector2(100.0, 100.0)

var _camera: Camera3D
var _node: GoBuildMeshInstance
var _input: SelectionInputController


## A square of two by two faces from above; its middle edges cross at the centre.
func before_test() -> void:
	var viewport: SubViewport = auto_free(SubViewport.new())
	viewport.size = Vector2i(200, 200)
	add_child(viewport)
	_camera = Camera3D.new()
	viewport.add_child(_camera)
	_camera.look_at_from_position(Vector3(0, 5, 0), Vector3.ZERO, Vector3.FORWARD)
	_node = GoBuildMeshInstance.new()
	viewport.add_child(_node)
	_node.go_build_mesh = PlaneGenerator.generate(4.0, 4.0, 1, 1)
	_node.selection.set_mode(SelectionManager.Mode.EDGE)
	_input = SelectionInputController.new()


## Drag from [param from] through [param to], in metres on the plane.
func _drag(from: Vector2, to: Array[Vector2], shift := false, ctrl := false) -> void:
	_input._box_select_started = true
	_input._box_select_start = _camera.unproject_position(Vector3(from.x, 0, from.y))
	_input._box_select_current = _input._box_select_start
	for spot: Vector2 in to:
		var motion := InputEventMouseMotion.new()
		motion.position = _camera.unproject_position(Vector3(spot.x, 0, spot.y))
		motion.shift_pressed = shift
		motion.ctrl_pressed = ctrl
		_input._handle_mouse_motion(_node, _camera, motion)
	_input._handle_mouse_release(_node, _camera, InputEventMouseButton.new())


func _selected() -> int:
	return _node.selection.get_selected_edges().size()


func test_a_drag_over_the_mesh_selects_the_edges_it_passes() -> void:
	_drag(Vector2(-1, -1), [Vector2(0, -1), Vector2(1, -1), Vector2(1, 0)])
	assert_int(_selected()).is_equal(2)
	assert_bool(_input._drag_select_active).is_false()


func test_a_fast_drag_does_not_jump_over_an_edge() -> void:
	_drag(Vector2(-1, -1), [Vector2(1, -1)])
	assert_int(_selected()).is_equal(1)


func test_a_drag_replaces_the_selection_unless_shift_adds_to_it() -> void:
	_drag(Vector2(-1, -1), [Vector2(0, -1)])
	_drag(Vector2(1, 1), [Vector2(0, 1)])
	assert_int(_selected()).is_equal(1)
	_drag(Vector2(-1, -1), [Vector2(0, -1)], true)
	assert_int(_selected()).is_equal(2)


func test_ctrl_deselects_but_selects_from_an_edge_that_was_not_selected() -> void:
	_drag(Vector2(-1, -1), [Vector2(0, -1), Vector2(1, 0)])
	_drag(Vector2(-1, -1), [Vector2(0, -1), Vector2(0, 1)], false, true)
	assert_int(_selected()).is_equal(1)
	_drag(Vector2(0, 1), [Vector2(1, 0), Vector2(0, -1)], false, true)
	assert_int(_selected()).is_equal(3)


## Draw a lasso along [param line], in metres on the plane, and let go.
func _draw_lasso(line: Array[Vector2], deselects := false) -> void:
	_input._lasso.clear()
	for spot: Vector2 in line:
		_input._box_select_current = _camera.unproject_position(Vector3(spot.x, 0, spot.y))
		_input._lasso.append(_input._box_select_current)
	_input._lasso_deselects = deselects
	_input._finish_box_select(_node, _camera, false, false)


func test_a_lasso_adds_or_deselects_what_is_inside_its_shape() -> void:
	_node.selection.set_mode(SelectionManager.Mode.VERTEX)
	# An L around three corners, whose bounds also hold the centre and the fourth corner.
	var around: Array[Vector2] = [Vector2(-2.2, -2.2), Vector2(-1.8, -2.2), Vector2(-1.8, 1.8),
			Vector2(2.2, 1.8), Vector2(2.2, 2.2), Vector2(-2.2, 2.2)]
	_draw_lasso(around)
	assert_int(_node.selection.get_selected_vertices().size()).is_equal(5)
	_draw_lasso([Vector2(-0.2, -0.2), Vector2(0.2, -0.2), Vector2(0, 0.2)])
	assert_int(_node.selection.get_selected_vertices().size()).is_equal(6)
	_draw_lasso(around, true)
	assert_int(_node.selection.get_selected_vertices().size()).is_equal(1)


func test_a_lasso_selects_the_faces_it_covers_partly() -> void:
	_node.selection.set_mode(SelectionManager.Mode.FACE)
	# Neither the centre nor a corner of the face is inside.
	_draw_lasso([Vector2(0.2, 0.2), Vector2(0.6, 0.2), Vector2(0.2, 0.6)])
	assert_int(_node.selection.get_selected_faces().size()).is_equal(1)
	_draw_lasso([Vector2(0.2, 0.2), Vector2(-0.2, 0.2), Vector2(-0.2, 0.6)])
	assert_int(_node.selection.get_selected_faces().size()).is_equal(2)
	# In the bounds of the other two, but not over them.
	_draw_lasso([Vector2(-1.8, 0.2), Vector2(1.8, 0.2), Vector2(1.8, -3.0), Vector2(3.0, -3.0),
			Vector2(3.0, 0.4), Vector2(-1.8, 0.4)])
	assert_int(_node.selection.get_selected_faces().size()).is_equal(3)


func test_a_face_that_goes_on_behind_the_camera_is_selected_where_it_is_seen() -> void:
	_node.selection.set_mode(SelectionManager.Mode.FACE)
	_node.go_build_mesh = PlaneGenerator.generate(40.0, 40.0, 0, 0)
	_camera.look_at_from_position(Vector3(0, 2, 0), Vector3(0, 0, -10))
	for test: Array in [[-3.0, 1], [-60.0, 0]]:   # On the floor, and beyond its end.
		_node.selection.clear()
		var z: float = test[0]
		_draw_lasso([Vector2(-0.3, z), Vector2(0.3, z), Vector2(0.3, z * 1.2)])
		assert_int(_node.selection.get_selected_faces().size()).is_equal(test[1])


func test_faces_behind_others_are_only_found_with_x_ray() -> void:
	_node.go_build_mesh = _stairs()
	var all := PackedVector2Array([Vector2.ZERO, Vector2(200, 0), Vector2(200, 200), Vector2(0, 200)])
	var find := func(area: PackedVector2Array, is_culled: bool) -> Array[int]:
			return PickingHelper.find_faces_in_area(
					_camera, area, _node, _node.go_build_mesh,
					GoBuildVisibleFaces.new(_camera, _node) if is_culled else null)
	# From above, the lower face is under the upper one except for a strip on the right.
	assert_array(find.call(all, false)).contains_exactly([0, 1, 2])
	assert_array(find.call(all, true)).contains_exactly([0, 1])
	var left := PackedVector2Array(
			[Vector2(80, 80), Vector2(100, 80), _CENTER, Vector2(80, 100)])
	assert_array(find.call(left, false)).contains_exactly([0, 1, 2])
	assert_array(find.call(left, true)).contains_exactly([1])


## A floor, a smaller one above its left side, and one between them turned down.
func _stairs() -> GoBuildMesh:
	var mesh := PlaneGenerator.generate(4.0, 4.0, 0, 0)
	for part: Array in [[Vector3(-0.5, 1, 0), false], [Vector3(-0.5, 0.5, 0), true]]:
		var plane := PlaneGenerator.generate(3.0, 4.0, 0, 0)
		var face: GoBuildFace = plane.faces[0]
		var first: int = mesh.vertices.size()
		for point: Vector3 in plane.vertices:
			mesh.vertices.append(point + part[0])
		for i: int in face.vertex_indices.size():
			face.vertex_indices[i] += first
		if part[1]:
			face.vertex_indices.reverse()
		mesh.faces.append(face)
	mesh.rebuild_edges()
	return mesh


func test_another_mesh_hides_what_is_behind_it() -> void:
	var cover := GoBuildMeshInstance.new()
	_node.get_parent().add_child(cover)
	cover.go_build_mesh = PlaneGenerator.generate(4.0, 4.0, 0, 0)
	cover.bake()
	# Two metres above, so it covers more: all but the right side, from about x = 1.2.
	cover.position = Vector3(-1.5, 2, 0)
	assert_array(_find_all(_node.get_parent())).contains_exactly([3, 5, 2])
	# Seen from behind it is not drawn, and touching is not hiding.
	cover.rotation.z = PI
	assert_array(_find_all(_node.get_parent())).contains_exactly([9, 12, 4])
	cover.transform = Transform3D.IDENTITY
	assert_array(_find_all(_node.get_parent())).contains_exactly([9, 12, 4])
	cover.position.y = 2.0
	assert_array(_find_all(_node.get_parent())).contains_exactly([0, 0, 0])
	assert_array(_find_all(null)).contains_exactly([9, 12, 4])
	cover.hide()
	assert_array(_find_all(_node.get_parent())).contains_exactly([9, 12, 4])


## How many vertices, edges and faces are seen in all of the view.
func _find_all(scene_root: Node) -> Array:
	var all := PackedVector2Array([Vector2.ZERO, Vector2(200, 0), Vector2(200, 200), Vector2(0, 200)])
	var seen := GoBuildVisibleFaces.new(_camera, _node, scene_root)
	var mesh: GoBuildMesh = _node.go_build_mesh
	return [PickingHelper.find_vertices_in_area(_camera, all, _node, mesh, seen).size(),
			PickingHelper.find_edges_in_area(_camera, all, _node, mesh, seen).size(),
			PickingHelper.find_faces_in_area(_camera, all, _node, mesh, seen).size()]


func test_menu_items_that_start_a_drag_exist_on_the_panel() -> void:
	var panel: Node = auto_free(load("res://addons/go_build/core/go_build_panel.gd").new())
	for method: String in SelectionInputController._DEFERRED_OPS.values():
		assert_bool(panel.has_method(method)).is_true()

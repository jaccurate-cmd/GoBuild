## GoBuildUvCanvas unit tests — GdUnit4
##
## Tests coordinate transforms and canvas-level integration.
## Pure-math hit-testing functions are tested in UvPicker tests.
extends GdUnitTestSuite

const _CANVAS_SCRIPT := preload("res://addons/go_build/uv/go_build_uv_canvas.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")


func test_uv_to_canvas_round_trip() -> void:
	var zoom := 100.0
	var pan := Vector2.ZERO
	var canvas_size := Vector2(400, 400)
	var centre := canvas_size * 0.5

	var uv_pos := Vector2(0.5, 0.5)
	var canvas_pos := centre + pan + uv_pos * zoom
	var round_trip := (canvas_pos - centre - pan) / zoom
	assert_float(round_trip.x).is_equal_approx(uv_pos.x, 0.001)
	assert_float(round_trip.y).is_equal_approx(uv_pos.y, 0.001)


func test_uv_to_canvas_with_pan() -> void:
	var canvas := GoBuildUvCanvas.new()
	add_child(canvas)
	canvas.size = Vector2(400, 400)
	canvas._zoom = 100.0
	canvas._pan = Vector2(50.0, -30.0)

	var uv_pos := Vector2(0.0, 0.0)
	var canvas_pos := canvas._uv_to_canvas(uv_pos)
	assert_float(canvas_pos.x).is_equal(250.0)
	assert_float(canvas_pos.y).is_equal(170.0)

	canvas.queue_free()


## A canvas that shows [param count] square faces side by side, with [param counts] counting how
## often its selection changes.
func _make_canvas(count: int, counts: Array[int]) -> GoBuildUvCanvas:
	var mesh := GoBuildMesh.new()
	for i: int in count:
		var face := GoBuildFace.new()
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			face.vertex_indices.append(mesh.vertices.size())
			mesh.vertices.append(Vector3(i + corner.x, 0, corner.y))
			face.uvs.append(Vector2(i + corner.x, corner.y))
		face.uv_projection_mode = GoBuildFace.UvMode.CUSTOM   # Keep these UVs.
		mesh.faces.append(face)
	mesh.rebuild_edges()
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	node.go_build_mesh = mesh
	add_child(node)
	var canvas: GoBuildUvCanvas = auto_free(GoBuildUvCanvas.new())
	add_child(canvas)
	canvas.set_target(node)
	node.selection.selection_changed.connect(func() -> void: counts[0] += 1)
	return canvas


## Box select the faces from [param first] to [param last].
func _box(canvas: GoBuildUvCanvas, first: int, last: int, shift: bool, ctrl: bool) -> void:
	canvas._shift_held = shift
	canvas._ctrl_held = ctrl
	canvas._box_select_start = canvas._uv_to_canvas(Vector2(first - 0.1, -0.5))
	canvas._box_select_end = canvas._uv_to_canvas(Vector2(last + 0.9, 1.5))
	canvas._finish_box_select()


func test_boxes_change_the_selection_once() -> void:
	var counts: Array[int] = [0]
	var canvas := _make_canvas(9, counts)
	var selection: SelectionManager = canvas._target.selection
	_box(canvas, 0, 3, false, false)
	assert_array(selection.get_selected_faces()).is_equal([0, 1, 2, 3])
	_box(canvas, 6, 8, true, false)
	assert_array(selection.get_selected_faces()).contains([0, 3, 6, 7, 8])
	assert_int(counts[0]).is_equal(2)
	var before: Array[int] = selection.get_selected_faces()
	_box(canvas, 0, 8, false, true)   # Toggles all of them.
	assert_int(counts[0]).is_equal(3)
	assert_int(selection.get_selected_faces().size()).is_equal(9 - before.size())
	for fi: int in before:
		assert_bool(selection.is_face_selected(fi)).is_false()


func test_boxes_add_and_toggle_corners() -> void:
	var canvas := _make_canvas(9, [0] as Array[int])
	canvas.set_uv_select_mode(GoBuildUvCanvas.UvSelectMode.VERTEX)
	_box(canvas, 0, 0, false, false)
	assert_array(canvas._selected_uv_verts).is_equal([Vector2i(0, 0), Vector2i(0, 3)])
	_box(canvas, 0, 8, true, false)
	var all: int = canvas._selected_uv_verts.size()
	assert_int(all).is_greater(30)
	assert_vector(canvas._selected_uv_verts[0]).is_equal(Vector2i(0, 0))
	_box(canvas, 0, 0, false, true)
	assert_int(canvas._selected_uv_verts.size()).is_equal(all - 2)
	assert_bool(canvas._selected_uv_verts.has(Vector2i(0, 0))).is_false()


func test_clicks_with_modifiers_change_one_face() -> void:
	var counts: Array[int] = [0]
	var canvas := _make_canvas(3, counts)
	var selection: SelectionManager = canvas._target.selection
	for step: Array in [[0, false, false, [0]], [2, true, false, [0, 2]], [2, true, false, [0, 2]],
			[0, false, true, [2]], [1, false, true, [2, 1]], [1, false, false, [1]]]:
		canvas._shift_held = step[1]
		canvas._ctrl_held = step[2]
		canvas._last_click_time = 0   # Not a double-click.
		canvas._cycle_candidates.clear()
		canvas._do_click_select(canvas._uv_to_canvas(Vector2(step[0] + 0.5, 0.5)))
		assert_array(selection.get_selected_faces()).is_equal(step[3])


func test_corners_that_are_gone_are_left_out_of_a_drag() -> void:
	var canvas := _make_canvas(2, [0] as Array[int])
	var mesh: GoBuildMesh = canvas._target.go_build_mesh
	var picked: Array[Vector2i] = [Vector2i(0, 3), Vector2i(1, 0), Vector2i(7, 0)]
	mesh.faces[0].uvs.resize(3)
	var drag := UvVertexTransform.begin(mesh, Vector2.ZERO)
	assert_bool(UvVertexTransform.apply(mesh, picked, drag, Vector2(0.5, 0))).is_true()
	assert_vector(mesh.faces[1].uvs[0]).is_equal(Vector2(1.5, 0))
	canvas._selected_uv_verts = picked
	canvas.set_target(null)
	assert_array(canvas._selected_uv_verts).is_empty()

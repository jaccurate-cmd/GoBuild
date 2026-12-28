## GoBuildVertexPaintBrush tests — GdUnit4
##
## Tests for [GoBuildVertexPaintBrush] covering:
##   - vertex selection within radius
##   - strength scaling
##   - blend modes (Mix, Add)
##   - channel masking (R-only)
##   - zero radius hits nothing
##   - stroke lifecycle (begin/end/cancel)
##   - custom channel targets (CUSTOM0–CUSTOM3)
##   - custom channel blend and mask
##   - painted_vertices dictionary with custom channels
##   - hardness, strength within and across strokes, and painting only the selection
extends GdUnitTestSuite

const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _BRUSH_SCRIPT := preload(
		"res://addons/go_build/vertex_paint/go_build_vertex_paint_brush.gd")
const _VC_OP_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/vertex_color_operation.gd")


func _make_unit_cube() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5),
		Vector3(0.5, -0.5, 0.5), Vector3(-0.5, -0.5, 0.5),
		Vector3(-0.5, 0.5, -0.5), Vector3(0.5, 0.5, -0.5),
		Vector3(0.5, 0.5, 0.5), Vector3(-0.5, 0.5, 0.5),
	]
	var colors: Array[Color] = []
	colors.resize(8)
	colors.fill(Color.WHITE)
	mesh.vertex_colors = colors
	var faces_data: Array = [
		[0, 3, 2, 1], [4, 5, 6, 7], [0, 4, 7, 3],
		[1, 2, 6, 5], [0, 1, 5, 4], [3, 7, 6, 2],
	]
	for vi_arr: Array in faces_data:
		var f := GoBuildFace.new()
		f.vertex_indices.assign(vi_arr)
		f.uvs.resize(vi_arr.size())
		mesh.faces.append(f)
	mesh.rebuild_edges()
	return mesh


func assert_color_equal(actual: Color, expected: Color, delta: float = 0.001) -> void:
	assert_float(actual.r).is_equal_approx(expected.r, delta)
	assert_float(actual.g).is_equal_approx(expected.g, delta)
	assert_float(actual.b).is_equal_approx(expected.b, delta)
	assert_float(actual.a).is_equal_approx(expected.a, delta)


## One dab of a hard brush.
func _paint(
		mesh: GoBuildMesh, at: Vector3, radius: float, color: Color, blend_mode: int,
		channel_mask: int, strength: float, painted: Dictionary = {},
		target: int = VertexColorOperation.TargetChannel.COLOR) -> bool:
	var amounts: Dictionary = GoBuildVertexPaintBrush.vertices_in_brush(mesh, at, radius)
	for vi: int in amounts:
		amounts[vi] *= strength
	return GoBuildVertexPaintBrush.paint_vertices(
			mesh, amounts, color, blend_mode, channel_mask, painted, target)


func test_paint_near_corner_selects_nearby_vertices() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3(0.5, 0.5, 0.5), 1.0,
		Color.RED, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0)
	var red_count: int = 0
	for c: Color in mesh.vertex_colors:
		if c.is_equal_approx(Color.RED):
			red_count += 1
	assert_int(red_count).is_greater(0)
	assert_int(red_count).is_less(8)


func test_paint_large_radius_covers_all() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color.BLUE, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0)
	for c: Color in mesh.vertex_colors:
		assert_color_equal(c, Color.BLUE)


func test_paint_zero_radius_hits_none() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3.ZERO, 0.0,
		Color.RED, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0)
	for c: Color in mesh.vertex_colors:
		assert_color_equal(c, Color.WHITE)


func test_paint_strength_blends_towards_the_colour() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color.GREEN, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 0.5)
	# Halfway from white to green, not a darker green.
	for c: Color in mesh.vertex_colors:
		assert_color_equal(c, Color(0.5, 1.0, 0.5))


func test_paint_blend_mode_add() -> void:
	var mesh := _make_unit_cube()
	mesh.vertex_colors[0] = Color(0.5, 0.5, 0.5, 1.0)
	_paint(
		mesh, Vector3(-0.5, -0.5, -0.5), 0.01,
		Color(0.2, 0.2, 0.2, 0.0), VertexColorOperation.BlendMode.ADD,
		VertexColorOperation.CHANNEL_ALL, 1.0)
	assert_color_equal(mesh.vertex_colors[0], Color(0.7, 0.7, 0.7, 1.0))


func test_paint_channel_mask_r_only() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color(0.25, 0.0, 0.0), VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_R, 1.0)
	# The cube starts white; only red may change.
	for c: Color in mesh.vertex_colors:
		assert_color_equal(c, Color(0.25, 1.0, 1.0))


func _make_paint_node() -> GoBuildMeshInstance:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	node.go_build_mesh = _make_unit_cube()
	return node


func test_begin_end_stroke_lifecycle() -> void:
	var brush := GoBuildVertexPaintBrush.new()
	assert_bool(brush.is_active()).is_false()
	brush.begin_stroke(_make_paint_node())
	assert_bool(brush.is_active()).is_true()
	brush.end_stroke(null)
	assert_bool(brush.is_active()).is_false()


func test_cancel_stroke_restores_the_colors() -> void:
	var brush := GoBuildVertexPaintBrush.new()
	var node := _make_paint_node()
	brush.begin_stroke(node)
	node.go_build_mesh.vertex_colors[0] = Color.RED
	brush.cancel_stroke()
	assert_bool(brush.is_active()).is_false()
	assert_color_equal(node.go_build_mesh.vertex_colors[0], Color.WHITE)


func test_begin_stroke_without_a_mesh_does_nothing() -> void:
	var brush := GoBuildVertexPaintBrush.new()
	brush.begin_stroke(null)
	assert_bool(brush.is_active()).is_false()


func test_paint_at_not_active_does_nothing() -> void:
	var brush := GoBuildVertexPaintBrush.new()
	var mesh := _make_unit_cube()
	brush.paint_at(
		null, Vector3.ZERO, 10.0,
		Color.RED, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0)
	for c: Color in mesh.vertex_colors:
		assert_color_equal(c, Color.WHITE)


func test_paint_returns_true_when_vertices_hit() -> void:
	var mesh := _make_unit_cube()
	var painted: Dictionary = {}
	var result: bool = _paint(
		mesh, Vector3.ZERO, 10.0,
		Color.RED, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0, painted)
	assert_bool(result).is_true()


func test_paint_returns_false_when_nothing_hit() -> void:
	var mesh := _make_unit_cube()
	var painted: Dictionary = {}
	var result: bool = _paint(
		mesh, Vector3(100, 100, 100), 0.01,
		Color.RED, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0, painted)
	assert_bool(result).is_false()


# ---------------------------------------------------------------------------
# Custom channel targets
# ---------------------------------------------------------------------------

func test_paint_custom0_target() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color.RED, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0, {},
		VertexColorOperation.TargetChannel.CUSTOM0)
	assert_int(mesh.custom_channel_0.size()).is_equal(8)
	for c: Color in mesh.custom_channel_0:
		assert_color_equal(c, Color.RED)


func test_paint_custom1_target() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color(0.0, 1.0, 0.0, 0.5), VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0, {},
		VertexColorOperation.TargetChannel.CUSTOM1)
	assert_int(mesh.custom_channel_1.size()).is_equal(8)
	for c: Color in mesh.custom_channel_1:
		assert_color_equal(c, Color(0.0, 1.0, 0.0, 0.5))


func test_paint_custom2_target_partial_radius() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3(-0.5, -0.5, -0.5), 0.01,
		Color.BLUE, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0, {},
		VertexColorOperation.TargetChannel.CUSTOM2)
	assert_int(mesh.custom_channel_2.size()).is_equal(8)
	assert_color_equal(mesh.custom_channel_2[0], Color.BLUE)
	for i: int in range(1, mesh.custom_channel_2.size()):
		assert_color_equal(mesh.custom_channel_2[i], Color(0, 0, 0, 0))


func test_paint_custom3_does_not_affect_vertex_colors() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color.RED, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0, {},
		VertexColorOperation.TargetChannel.CUSTOM3)
	for c: Color in mesh.vertex_colors:
		assert_color_equal(c, Color.WHITE)


func test_paint_custom_channel_add_blend() -> void:
	var mesh := _make_unit_cube()
	VertexColorOperation.fill_all(mesh, Color(0.5, 0.5, 0.5, 0.5),
		VertexColorOperation.BlendMode.MIX, VertexColorOperation.CHANNEL_ALL,
		VertexColorOperation.TargetChannel.CUSTOM0)
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color(0.3, 0.3, 0.3, 0.3), VertexColorOperation.BlendMode.ADD,
		VertexColorOperation.CHANNEL_ALL, 1.0, {},
		VertexColorOperation.TargetChannel.CUSTOM0)
	for c: Color in mesh.custom_channel_0:
		assert_color_equal(c, Color(0.8, 0.8, 0.8, 0.8))


func test_paint_custom_channel_mask_g_only() -> void:
	var mesh := _make_unit_cube()
	VertexColorOperation.fill_all(mesh, Color(0, 0, 0, 0),
		VertexColorOperation.BlendMode.MIX, VertexColorOperation.CHANNEL_ALL,
		VertexColorOperation.TargetChannel.CUSTOM0)
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color(1.0, 1.0, 1.0, 1.0), VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_G, 1.0, {},
		VertexColorOperation.TargetChannel.CUSTOM0)
	for c: Color in mesh.custom_channel_0:
		assert_float(c.g).is_equal_approx(1.0, 0.001)
		assert_float(c.r).is_equal_approx(0.0, 0.001)
		assert_float(c.b).is_equal_approx(0.0, 0.001)
		assert_float(c.a).is_equal_approx(0.0, 0.001)


func test_paint_custom_channel_strength_scales() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color.GREEN, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 0.5, {},
		VertexColorOperation.TargetChannel.CUSTOM0)
	for c: Color in mesh.custom_channel_0:
		assert_color_equal(c, Color(0.0, 0.5, 0.0, 0.5))


func test_paint_custom_channel_painted_dict_tracks_originals() -> void:
	var mesh := _make_unit_cube()
	VertexColorOperation.fill_all(mesh, Color(0.4, 0.4, 0.4, 0.4),
		VertexColorOperation.BlendMode.MIX, VertexColorOperation.CHANNEL_ALL,
		VertexColorOperation.TargetChannel.CUSTOM0)
	var painted: Dictionary = {}
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color.RED, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0, painted,
		VertexColorOperation.TargetChannel.CUSTOM0)
	assert_int(painted.size()).is_equal(8)
	for vi: int in painted:
		assert_color_equal(painted[vi][0], Color(0.4, 0.4, 0.4, 0.4))


func test_paint_color_target_default_is_vertex_colors() -> void:
	var mesh := _make_unit_cube()
	_paint(
		mesh, Vector3.ZERO, 10.0,
		Color.RED, VertexColorOperation.BlendMode.MIX,
		VertexColorOperation.CHANNEL_ALL, 1.0, {},
		VertexColorOperation.TargetChannel.COLOR)
	for c: Color in mesh.vertex_colors:
		assert_color_equal(c, Color.RED)


# ---------------------------------------------------------------------------
# Strength, hardness and selection
# ---------------------------------------------------------------------------

func test_strokes_build_up_and_dabs_of_one_do_not() -> void:
	var mesh := _make_unit_cube()
	var mix: int = VertexColorOperation.BlendMode.MIX
	var all: int = VertexColorOperation.CHANNEL_ALL
	var stroke: Dictionary = {}
	assert_bool(_paint(mesh, Vector3.ZERO, 10.0, Color.RED, mix, all, 0.5, stroke)).is_true()
	assert_bool(_paint(mesh, Vector3.ZERO, 10.0, Color.RED, mix, all, 0.5, stroke)).is_false()
	assert_color_equal(mesh.vertex_colors[0], Color(1.0, 0.5, 0.5))
	assert_bool(_paint(mesh, Vector3.ZERO, 10.0, Color.RED, mix, all, 0.5)).is_true()
	assert_color_equal(mesh.vertex_colors[0], Color(1.0, 0.25, 0.25))


func test_a_later_dab_closer_by_goes_on_from_the_original() -> void:
	var mesh := _make_unit_cube()
	var stroke: Dictionary = {}
	for strength: float in [0.25, 0.75, 0.5]:
		_paint(mesh, Vector3.ZERO, 10.0, Color.BLACK, VertexColorOperation.BlendMode.MIX,
				VertexColorOperation.CHANNEL_ALL, strength, stroke)
	assert_color_equal(mesh.vertex_colors[0], Color(0.25, 0.25, 0.25))


func test_half_strength_of_the_other_blend_modes() -> void:
	var grey := Color(0.5, 0.5, 0.5, 0.5)
	for case: Array in [
			[VertexColorOperation.BlendMode.ADD, 0.6],
			[VertexColorOperation.BlendMode.SUBTRACT, 0.4],
			[VertexColorOperation.BlendMode.MULTIPLY, 0.3]]:
		var mesh := _make_unit_cube()
		mesh.vertex_colors.fill(grey)
		_paint(mesh, Vector3.ZERO, 10.0, Color(0.2, 0.2, 0.2, 0.2), case[0],
				VertexColorOperation.CHANNEL_ALL, 0.5)
		assert_color_equal(mesh.vertex_colors[0], Color(case[1], case[1], case[1], case[1]))


func test_the_brush_fades_out_from_its_hard_part() -> void:
	var mesh := GoBuildMesh.new()
	for x: float in [0.0, 0.5, 0.75, 1.0, 1.1]:
		mesh.vertices.append(Vector3(x, 0.0, 0.0))
	var amounts: Dictionary = GoBuildVertexPaintBrush.vertices_in_brush(
			mesh, Vector3.ZERO, 1.0, 0.5)
	assert_array(amounts.keys()).is_equal([0, 1, 2, 3])
	assert_array(amounts.values()).is_equal([1.0, 1.0, 0.5, 0.0])
	# A hard brush paints up to its edge, and a soft one is only full in the middle.
	assert_array(GoBuildVertexPaintBrush.vertices_in_brush(
			mesh, Vector3.ZERO, 1.0, 1.0).values()).is_equal([1.0, 1.0, 1.0, 1.0])
	assert_array(GoBuildVertexPaintBrush.vertices_in_brush(
			mesh, Vector3.ZERO, 1.0, 0.0).values()).is_equal([1.0, 0.5, 0.25, 0.0])


func test_only_vertices_of_the_selection_are_painted() -> void:
	var node := _make_paint_node()
	node.selection.set_mode(SelectionManager.Mode.FACE)
	node.selection.select_face(1)
	var limit: Dictionary = GoBuildVertexPaintBrush.selected_vertices(node)
	assert_array(limit.keys()).contains_exactly_in_any_order([4, 5, 6, 7])
	assert_array(GoBuildVertexPaintBrush.vertices_in_brush(
			node.go_build_mesh, Vector3.ZERO, 10.0, 1.0, limit).keys()).is_equal([4, 5, 6, 7])


func test_selected_faces_leave_out_corners_in_the_same_place() -> void:
	var node := _make_paint_node()
	var mesh: GoBuildMesh = node.go_build_mesh
	mesh.vertices.append(mesh.vertices[4])
	mesh.faces[2].vertex_indices[1] = 8   # Split from the top.
	mesh.rebuild_edges()
	mesh.rebuild_coincident_groups()
	node.selection.set_mode(SelectionManager.Mode.FACE)
	node.selection.select_face(1)
	assert_bool(GoBuildVertexPaintBrush.selected_vertices(node).has(8)).is_false()
	node.selection.set_mode(SelectionManager.Mode.VERTEX)
	node.selection.select_vertex(4)
	assert_array(GoBuildVertexPaintBrush.selected_vertices(node).keys()) \
			.contains_exactly_in_any_order([4, 8])


func test_another_colour_during_a_stroke_goes_on_from_the_new_colours() -> void:
	var brush := GoBuildVertexPaintBrush.new()
	var node := _make_paint_node()
	brush.begin_stroke(node)
	for channel: int in [VertexColorOperation.CHANNEL_G, VertexColorOperation.CHANNEL_B]:
		brush.paint_at(node, Vector3.ZERO, 10.0, Color.BLACK,
				VertexColorOperation.BlendMode.MIX, channel, 0.5)
	assert_color_equal(node.go_build_mesh.vertex_colors[0], Color(1.0, 0.5, 0.5))


func test_a_stroke_beside_the_mesh_adds_no_undo_step() -> void:
	var brush := GoBuildVertexPaintBrush.new()
	var node := _make_paint_node()
	brush.begin_stroke(node)
	brush.paint_at(node, Vector3.ONE * 100.0, 0.1, Color.RED,
			VertexColorOperation.BlendMode.MIX, VertexColorOperation.CHANNEL_ALL, 1.0)
	brush.end_stroke(null)   # Would fail on the missing undo manager.
	assert_bool(brush.is_active()).is_false()
	assert_color_equal(node.go_build_mesh.vertex_colors[0], Color.WHITE)


func test_white_above_one_is_painted_as_white() -> void:
	var mesh := _make_unit_cube()
	mesh.vertex_colors.fill(Color(4.0 / 3.0, 4.0 / 3.0, 4.0 / 3.0))
	_paint(mesh, Vector3.ZERO, 10.0, Color.RED, VertexColorOperation.BlendMode.MIX,
			VertexColorOperation.CHANNEL_RGB, 0.5)
	assert_color_equal(mesh.vertex_colors[0], Color(1.0, 0.5, 0.5))


func test_a_stroke_that_paints_the_same_colour_changes_nothing() -> void:
	var mesh := _make_unit_cube()
	assert_bool(_paint(mesh, Vector3.ZERO, 10.0, Color.WHITE,
			VertexColorOperation.BlendMode.ADD, VertexColorOperation.CHANNEL_ALL, 1.0)).is_false()


func test_a_stroke_stays_on_its_node() -> void:
	var brush := GoBuildVertexPaintBrush.new()
	var node := _make_paint_node()
	var other := _make_paint_node()
	brush.begin_stroke(node)
	for each: GoBuildMeshInstance in [node, other]:
		brush.paint_at(each, Vector3.ZERO, 10.0, Color.RED,
				VertexColorOperation.BlendMode.MIX, VertexColorOperation.CHANNEL_ALL, 1.0)
	assert_color_equal(node.go_build_mesh.vertex_colors[0], Color.RED)
	assert_color_equal(other.go_build_mesh.vertex_colors[0], Color.WHITE)
	brush.cancel_stroke()
	assert_bool(node.is_previewing()).is_false()
	assert_color_equal(node.go_build_mesh.vertex_colors[0], Color.WHITE)


func test_a_mirrored_node_does_not_widen_the_brush() -> void:
	var node := _make_paint_node()
	node.scale = Vector3(-2.0, 2.0, 2.0)
	assert_float(GoBuildVertexPaintBrush.local_radius(node, 1.0)).is_equal_approx(0.5, 0.001)


# ---------------------------------------------------------------------------
# What the painter shows
# ---------------------------------------------------------------------------

func _make_painter(node: GoBuildMeshInstance) -> GoBuildVertexPainter:
	var painter: GoBuildVertexPainter = auto_free(GoBuildVertexPainter.new())
	painter._ready()
	painter.set_target(node)
	_set_painting(painter, true)
	return painter


func _set_painting(painter: GoBuildVertexPainter, on: bool) -> void:
	painter.set_paint_mode(on)
	painter._on_paint_toggled()


func _baked_color(node: GoBuildMeshInstance) -> Color:
	return node.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR][0]


func test_isolating_a_channel_leaves_the_colours_of_the_mesh_alone() -> void:
	var node := _make_paint_node()
	var mesh: GoBuildMesh = node.go_build_mesh
	mesh.vertex_colors.fill(Color.BLUE)
	mesh.custom_channel_0.resize(8)
	mesh.custom_channel_0.fill(Color.GREEN)
	var painter := _make_painter(node)
	painter.select_target_channel(VertexColorOperation.TargetChannel.CUSTOM0)
	painter.toggle_isolate()
	assert_color_equal(_baked_color(node), Color.GREEN)
	assert_color_equal(mesh.vertex_colors[0], Color.BLUE)
	painter.select_target_channel(VertexColorOperation.TargetChannel.CUSTOM1)   # Empty.
	assert_color_equal(_baked_color(node), Color(0.0, 0.0, 0.0, 0.0))
	assert_array(mesh.custom_channel_1).is_empty()
	var other := _make_paint_node()
	painter.set_target(other)
	assert_color_equal(_baked_color(node), Color.BLUE)
	painter.set_target(null)
	_set_painting(painter, false)   # Without a target.
	assert_color_equal(_baked_color(other), Color.WHITE)


func test_vertex_colours_stay_visible_during_and_after_a_stroke() -> void:
	var node := _make_paint_node()
	var painter := _make_painter(node)
	var brush := GoBuildVertexPaintBrush.new()
	brush.setup(null, painter)
	var shows := func() -> bool:
		var mat := node.get_surface_override_material(0) as BaseMaterial3D
		return mat != null and mat.vertex_color_use_as_albedo
	assert_bool(shows.call()).is_true()
	brush.begin_stroke(node)
	brush.paint_at(node, Vector3.ZERO, 10.0, Color.RED,
			VertexColorOperation.BlendMode.MIX, VertexColorOperation.CHANNEL_ALL, 1.0)
	assert_bool(shows.call()).is_true()
	painter.toggle_channel_g()
	painter.toggle_isolate()   # Goes on showing the stroke.
	assert_object(node.mesh).is_same(node._preview_mesh)
	painter.toggle_isolate()
	_set_painting(painter, false)
	assert_bool(brush.is_active()).is_false()
	assert_color_equal(node.go_build_mesh.vertex_colors[0], Color.WHITE)
	_set_painting(painter, true)
	node.bake()
	assert_bool(shows.call()).is_true()


func test_only_the_materials_for_editing_are_left_out_when_saving() -> void:
	var node := _make_paint_node()
	var mine := StandardMaterial3D.new()
	node.set_surface_override_material(0, mine)
	node.notification(Node.NOTIFICATION_EDITOR_PRE_SAVE)
	node.notification(Node.NOTIFICATION_EDITOR_POST_SAVE)
	assert_object(node.get_surface_override_material(0)).is_same(mine)
	node.go_build_mesh.custom_channel_0.resize(8)
	node.go_build_mesh.custom_channel_0.fill(Color.GREEN)
	var painter := _make_painter(node)
	painter.select_target_channel(VertexColorOperation.TargetChannel.CUSTOM0)
	for isolated: bool in [false, true]:
		var shown: Material = node.get_surface_override_material(0)
		assert_object(GoBuildMaterialDropConverter.extract_override_material(node)).is_null()
		node.notification(Node.NOTIFICATION_EDITOR_PRE_SAVE)
		assert_object(node.get_surface_override_material(0)).is_null()
		assert_color_equal(_baked_color(node), Color.WHITE)
		node.notification(Node.NOTIFICATION_EDITOR_POST_SAVE)
		assert_object(node.get_surface_override_material(0)).is_not_null()
		assert_bool(shown is ShaderMaterial).is_equal(isolated)
		assert_color_equal(_baked_color(node), Color.GREEN if isolated else Color.WHITE)
		painter.toggle_isolate()


func test_all_surfaces_keep_the_paint_look_during_a_stroke() -> void:
	var node := _make_paint_node()
	node.go_build_mesh.material_slots = [
			StandardMaterial3D.new(), StandardMaterial3D.new()] as Array[Material]
	node.go_build_mesh.faces[1].material_index = 1
	node.bake()
	node.set_edit_cull_override(true)
	_make_painter(node)
	var brush := GoBuildVertexPaintBrush.new()
	brush.begin_stroke(node)
	brush.paint_at(node, Vector3.ZERO, 10.0, Color.RED,
			VertexColorOperation.BlendMode.MIX, VertexColorOperation.CHANNEL_ALL, 1.0)
	assert_int(node.mesh.get_surface_count()).is_equal(2)
	for i: int in 2:
		var mat := node.get_surface_override_material(i) as BaseMaterial3D
		assert_bool(mat.vertex_color_use_as_albedo).is_true()
		assert_int(mat.cull_mode).is_equal(BaseMaterial3D.CULL_DISABLED)
	brush.cancel_stroke()
	node.set_edit_cull_override(false)
	assert_object(node.get_surface_override_material(1)).is_not_null()


func test_the_far_side_of_a_wall_is_left_alone() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 0.1)
	var near: Callable = func(vi: int) -> bool: return mesh.vertices[vi].z > 0.0
	for turn: Basis in [Basis.IDENTITY, Basis(Vector3(1.0, 2.0, 3.0).normalized(), 0.7)]:
		var turned: GoBuildMesh = mesh.copy()
		for vi: int in turned.vertices.size():
			turned.vertices[vi] = turn * turned.vertices[vi]
		var amounts: Dictionary = GoBuildVertexPaintBrush.vertices_in_brush(
				turned, Vector3.ZERO, 10.0)
		assert_int(amounts.size()).is_equal(8)
		GoBuildVertexPaintBrush.leave_out_turned_away(turned, amounts, turn * Vector3.BACK, {})
		assert_int(amounts.size()).is_equal(4)
		assert_bool(amounts.keys().all(near)).is_true()


func test_hidden_faces_do_not_make_a_vertex_paintable() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var amounts: Dictionary = GoBuildVertexPaintBrush.vertices_in_brush(mesh, Vector3.ZERO, 10.0)
	for face: GoBuildFace in mesh.faces:
		face.hidden = mesh.compute_face_normal(face).y > 0.9
	GoBuildVertexPaintBrush.leave_out_turned_away(mesh, amounts, Vector3.UP, {})
	assert_dict(amounts).is_empty()

## GdUnit4 tests for [WallGenerator] and [WallGraph].
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _MESH_SCRIPT  := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _GRAPH_SCRIPT := preload("res://addons/go_build/mesh/generators/wall_graph.gd")
const _WALL_SCRIPT  := preload("res://addons/go_build/mesh/generators/wall_generator.gd")

const _HEIGHT: float = 3.0
const _THICKNESS: float = 0.2


## A line from numbers: x, z, x, z, …
func _line(numbers: Array) -> PackedVector3Array:
	var result := PackedVector3Array()
	for i: int in range(0, numbers.size(), 2):
		result.append(Vector3(numbers[i], 0, numbers[i + 1]))
	return result


func _build(
		lines: Array,
		alignment: WallGenerator.Alignment = WallGenerator.Alignment.CENTER) -> GoBuildMesh:
	return WallGenerator.generate(lines, _HEIGHT, _THICKNESS, alignment)


## Checks that the walls are solid and cover [param area] on the floor.
func _check(mesh: GoBuildMesh, area: float) -> void:
	assert_bool(mesh.is_closed()).is_true()
	var volume: float = 0.0
	for fi: int in mesh.faces.size():
		var face: GoBuildFace = mesh.faces[fi]
		assert_int(face.uvs.size()).is_equal(face.vertex_indices.size())
		assert_float(mesh.compute_face_area(face)).is_greater(1e-5)
		for tri: Array in mesh.face_triangles(fi):
			volume -= mesh.vertices[face.vertex_indices[tri[0]]].dot(
					mesh.vertices[face.vertex_indices[tri[1]]].cross(
					mesh.vertices[face.vertex_indices[tri[2]]])) / 6.0
	assert_float(volume).is_equal_approx(area * _HEIGHT, 1e-3)


func test_one_wall() -> void:
	var mesh := _build([_line([0, 0, 4, 0])])
	_check(mesh, 4.0 * _THICKNESS)
	assert_int(mesh.faces.size()).is_equal(6)
	assert_that(mesh.compute_aabb().is_equal_approx(
			AABB(Vector3(0, 0, -0.1), Vector3(4, 3, 0.2)))).is_true()


func test_corners_are_mitred() -> void:
	for turn: Vector2 in [Vector2(4, 3), Vector2(4, -3), Vector2(7, 3), Vector2(1, 3)]:
		var way := Vector2(turn.x - 4.0, turn.y)
		var mesh := _build([_line([0, 0, 4, 0, turn.x, turn.y])])
		_check(mesh, (4.0 + way.length()) * _THICKNESS)
		assert_int(mesh.faces.size()).is_equal(10)


func test_a_room_is_closed_whichever_way_it_is_drawn() -> void:
	var ccw := _line([0, 0, 0, 3, 4, 3, 4, 0, 0, 0])
	var cw: PackedVector3Array = ccw.duplicate()
	cw.reverse()
	for line: PackedVector3Array in [ccw, cw]:
		var mesh := _build([line])
		_check(mesh, 14.0 * _THICKNESS)
		assert_int(mesh.faces.size()).is_equal(16)
		var outer := _build([line], WallGenerator.Alignment.OUTSIDE)
		_check(outer, 14.0 * _THICKNESS - 4.0 * _THICKNESS * _THICKNESS)
		assert_vector(outer.compute_aabb().size).is_equal_approx(
				Vector3(4, 3, 3), Vector3.ONE * 1e-4)
		var inner := _build([line], WallGenerator.Alignment.INSIDE)
		_check(inner, 14.0 * _THICKNESS + 4.0 * _THICKNESS * _THICKNESS)
		assert_vector(inner.compute_aabb().size).is_equal_approx(
				Vector3(4.4, 3, 3.4), Vector3.ONE * 1e-4)


func test_an_open_line_has_its_outside_on_the_right() -> void:
	# Right of someone who walks towards +X is +Z.
	var box: AABB = _build(
			[_line([0, 0, 4, 0])], WallGenerator.Alignment.INSIDE).compute_aabb()
	assert_float(box.position.z).is_equal_approx(0.0, 1e-5)
	assert_float(box.end.z).is_equal_approx(_THICKNESS, 1e-5)


func test_junctions() -> void:
	var t: float = _THICKNESS
	# Two walls crossing.
	_check(_build([_line([-2, 0, 2, 0]), _line([0, -2, 0, 2])]), 8.0 * t - t * t)
	# One ending on another, in either order.
	_check(_build([_line([-2, 0, 2, 0]), _line([0, 0, 0, 2])]), 6.0 * t - t * t * 0.5)
	_check(_build([_line([0, 0, 0, 2]), _line([-2, 0, 2, 0])]), 6.0 * t - t * t * 0.5)
	# A line that crosses itself.
	_check(_build([_line([0, 0, 4, 0, 4, 2, 2, 2, 2, -2])]), 12.0 * t - t * t)
	# A room divided in four, whose dividers end on its walls.
	_check(_build([_line([0, 0, 4, 0, 4, 4, 0, 4, 0, 0]),
			_line([2, 0, 2, 4]), _line([0, 2, 4, 2])]), 24.0 * t - 3.0 * t * t)


func test_a_wall_that_almost_reaches_another_is_joined() -> void:
	var graph := WallGraph.new(0.1)
	graph.add_wall(Vector3(-2, 0, 0), Vector3(2, 0, 0), 0.1)
	graph.add_wall(Vector3(0, 0, 0.05), Vector3(0, 0, 2), 0.1)
	assert_int(graph.nodes.size()).is_equal(4)
	assert_int(graph.walls.size()).is_equal(3)


func test_overlapping_walls_are_built_once() -> void:
	_check(_build([_line([0, 0, 4, 0]), _line([1, 0, 6, 0]), _line([6, 0, 0, 0])]),
			6.0 * _THICKNESS)


func test_sharp_angles_do_not_make_long_spikes() -> void:
	var mesh := _build([_line([0, 0, 4, 0, 0, 0.5])])
	assert_bool(mesh.is_closed()).is_true()
	assert_float(mesh.compute_aabb().end.x).is_less_equal(4.0 + 3.0 * _THICKNESS + 1e-4)


func test_nothing_to_build() -> void:
	assert_array(_build([]).faces).is_empty()
	assert_array(_build([_line([1, 1]), _line([2, 2, 2, 2])]).faces).is_empty()


func test_caps_can_be_left_out() -> void:
	var mesh := WallGenerator.generate([_line([0, 0, 4, 0])], _HEIGHT, _THICKNESS,
			WallGenerator.Alignment.CENTER, true, false)
	assert_int(mesh.faces.size()).is_equal(5)


func test_a_curve_is_smooth_with_an_unbroken_texture_and_a_corner_is_not() -> void:
	var numbers: Array = []
	for i: int in 9:
		numbers.append_array([sin(i * PI / 16.0) * 3.0, -cos(i * PI / 16.0) * 3.0])
	numbers.append_array([6, 0])   # Turns a corner.
	var mesh := _build([_line(numbers)])
	assert_bool(mesh.is_closed()).is_true()
	var smooth: int = 0
	for edge: GoBuildEdge in mesh.edges:
		if edge.is_boundary() or not is_equal_approx(absf(
				mesh.vertices[edge.vertex_a].y - mesh.vertices[edge.vertex_b].y), _HEIGHT):
			continue
		var a: GoBuildFace = mesh.faces[edge.face_indices[0]]
		var b: GoBuildFace = mesh.faces[edge.face_indices[1]]
		if a.smooth_group == 0 or a.smooth_group != b.smooth_group:
			continue
		smooth += 1
		for vi: int in [edge.vertex_a, edge.vertex_b]:
			assert_vector(a.uvs[a.vertex_indices.find(vi)]).is_equal_approx(
					b.uvs[b.vertex_indices.find(vi)], Vector2.ONE * 1e-3)
	# Seven bends in the curve, on both sides.
	assert_int(smooth).is_equal(14)


func test_a_wall_between_heights_is_a_ramp_that_joins_its_neighbours() -> void:
	var line := PackedVector3Array([
		Vector3(0, 0, 0), Vector3(4, 0, 0), Vector3(8, 2, 0), Vector3(12, 2, 0)])
	_check(_build([line]), 12.0 * _THICKNESS)
	line[3] = Vector3(8, 2, 4)
	var mesh := _build([line])
	assert_bool(mesh.is_closed()).is_true()
	assert_int(mesh.faces.size()).is_equal(14)
	assert_float(mesh.compute_aabb().end.y).is_equal_approx(_HEIGHT + 2.0, 1e-4)


func test_walls_only_join_where_they_are_as_high() -> void:
	var graph := WallGraph.new(0.1)
	graph.add_wall(Vector3(-2, 0, 0), Vector3(2, 0, 0), 0.1)
	graph.add_wall(Vector3(0, 1, -2), Vector3(0, 1, 2), 0.1)
	assert_int(graph.walls.size()).is_equal(2)
	# This ramp is at 1 where it crosses the second wall, and passes over the first.
	graph.add_wall(Vector3(-1, 0, 1), Vector3(1, 2, 1), 0.1)
	assert_int(graph.walls.size()).is_equal(5)
	assert_int(graph.nodes.size()).is_equal(7)


func test_a_step_has_no_wall_of_its_own() -> void:
	var mesh := _build([PackedVector3Array([
		Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(2, 1, 0), Vector3(4, 1, 0)])])
	_check(mesh, 4.0 * _THICKNESS)
	assert_int(mesh.faces.size()).is_equal(12)
	assert_array(_build([PackedVector3Array(
			[Vector3.ZERO, Vector3.UP])]).faces).is_empty()

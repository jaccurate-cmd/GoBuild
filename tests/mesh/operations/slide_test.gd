## GdUnit4 tests for [SlideOperation].
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PLANE_SCRIPT := preload("res://addons/go_build/mesh/generators/plane_generator.gd")
const _CYLINDER_SCRIPT := preload(
		"res://addons/go_build/mesh/generators/cylinder_generator.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _LOOP_CUT_SCRIPT := preload("res://addons/go_build/mesh/operations/loop_cut_operation.gd")
const _TRIANGULATE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/triangulate_operation.gd")
const _CUT_SCRIPT := preload("res://addons/go_build/mesh/operations/cut_operation.gd")
const _INSET_SCRIPT := preload("res://addons/go_build/mesh/operations/inset_operation.gd")
const _BEVEL_SCRIPT := preload("res://addons/go_build/mesh/operations/bevel_operation.gd")
const _SLIDE_SCRIPT := preload("res://addons/go_build/mesh/operations/slide_operation.gd")


## A flat sheet with lines at every whole number from -2 to 2.
func _make_grid() -> GoBuildMesh:
	var mesh: GoBuildMesh = PlaneGenerator.generate(4.0, 4.0, 3, 3)
	assert_int(mesh.faces.size()).is_equal(16)
	return mesh


## A mesh with the faces [param rings] over [param points].
func _make_mesh(points: Array[Vector3], rings: Array) -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = points
	for ring: Array in rings:
		var face := GoBuildFace.new()
		face.vertex_indices.assign(ring)
		mesh.faces.append(face)
	mesh.rebuild_edges()
	return mesh


## The edges between neighbours among [param points], where vertices have to be.
func _edges_along(mesh: GoBuildMesh, points: Array[Vector3]) -> Array[int]:
	var result: Array[int] = []
	for i: int in range(1, points.size()):
		for ei: int in mesh.edges.size():
			var a: Vector3 = mesh.vertices[mesh.edges[ei].vertex_a]
			var b: Vector3 = mesh.vertices[mesh.edges[ei].vertex_b]
			if (a.is_equal_approx(points[i - 1]) and b.is_equal_approx(points[i])) \
					or (b.is_equal_approx(points[i - 1]) and a.is_equal_approx(points[i])):
				result.append(ei)
				break
	assert_int(result.size()).is_equal(points.size() - 1)
	return result


## Slide the line through [param points] both ways, and check that one way it goes to
## [param one] and the other way to [param other].
func _check(
		mesh: GoBuildMesh, points: Array[Vector3], one: Array[Vector3],
		other: Array[Vector3]) -> void:
	var before: Array[Vector3] = mesh.vertices.duplicate()
	var rails: Array[SlideOperation.Rail] = SlideOperation.find_rails(
			mesh, _edges_along(mesh, points))
	assert_bool(rails.is_empty()).is_false()
	var results: Array = []
	for amount: float in [-1.0, 1.0]:
		SlideOperation.apply(mesh, rails, amount)
		var result: Array[Vector3] = []
		for point: Vector3 in points:
			for vi: int in before.size():
				if before[vi].is_equal_approx(point):
					result.append((mesh.vertices[vi] * 8.0).round() / 8.0)
					break
		results.append(result)
		mesh.vertices = before.duplicate()
	if results[0] != one:
		results.reverse()
	assert_array(results[0]).is_equal(one)
	assert_array(results[1]).is_equal(other)


func test_a_line_follows_the_edges_beside_it() -> void:
	_check(_make_grid(),
			[Vector3(-2, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 0), Vector3(1, 0, 0),
				Vector3(2, 0, 0)],
			[Vector3(-2, 0, 1), Vector3(-1, 0, 1), Vector3(0, 0, 1), Vector3(1, 0, 1),
				Vector3(2, 0, 1)],
			[Vector3(-2, 0, -1), Vector3(-1, 0, -1), Vector3(0, 0, -1), Vector3(1, 0, -1),
				Vector3(2, 0, -1)])


func test_a_single_edge_inside_a_sheet_slides_sideways() -> void:
	_check(_make_grid(), [Vector3(0, 0, 0), Vector3(1, 0, 0)],
			[Vector3(0, 0, 1), Vector3(1, 0, 1)], [Vector3(0, 0, -1), Vector3(1, 0, -1)])


func test_the_amount_is_a_part_of_the_way() -> void:
	var mesh := _make_grid()
	var rails: Array[SlideOperation.Rail] = SlideOperation.find_rails(
			mesh, _edges_along(mesh, [Vector3(0, 0, 0), Vector3(1, 0, 0)]))
	SlideOperation.apply(mesh, rails, 0.25)
	assert_float(absf(mesh.vertices[rails[0].vertices[0]].z)).is_equal_approx(0.25, 1e-5)
	assert_int(mesh.faces.size()).is_equal(16)


## Both sides of a corner stay parallel to where they were.
func test_corners_slide_inwards_and_outwards() -> void:
	_check(_make_grid(),
			[Vector3(-2, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 1),
				Vector3(0, 0, 2)],
			[Vector3(-2, 0, 1), Vector3(-1, 0, 1), Vector3(-1, 0, 1), Vector3(-1, 0, 1),
				Vector3(-1, 0, 2)],
			[Vector3(-2, 0, -1), Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1),
				Vector3(1, 0, 2)])


func test_the_outline_of_an_area_gets_smaller_or_larger() -> void:
	var outline: Array[Vector3] = []
	var larger: Array[Vector3] = []
	var smaller: Array[Vector3] = []
	for point: Vector3 in [Vector3(-1, 0, -1), Vector3(0, 0, -1), Vector3(1, 0, -1),
			Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1), Vector3(-1, 0, 1),
			Vector3(-1, 0, 0), Vector3(-1, 0, -1)]:
		outline.append(point)
		larger.append(point * 2.0)
		smaller.append(Vector3.ZERO)
	_check(_make_grid(), outline, larger, smaller)


func test_a_corner_in_a_face_with_many_sides_moves_in() -> void:
	# An L-shaped floor.  The line goes along two of its sides.
	var mesh := _make_mesh(
			[Vector3(0, 0, 0), Vector3(4, 0, 0), Vector3(4, 0, 1), Vector3(1, 0, 1),
				Vector3(1, 0, 3), Vector3(0, 0, 3)],
			[[0, 1, 2, 3, 4, 5]])
	_check(mesh, [Vector3(4, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 3)],
			[Vector3(4, 0, 1), Vector3(1, 0, 1), Vector3(1, 0, 3)],
			[Vector3(4, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 3)])


func test_diagonals_do_not_pull_the_line_aside() -> void:
	var mesh := _make_grid()
	var all: Array[int] = []
	all.assign(range(mesh.faces.size()))
	TriangulateOperation.apply(mesh, all)
	assert_int(mesh.faces.size()).is_equal(32)
	_check(mesh,
			[Vector3(-2, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 0), Vector3(1, 0, 0),
				Vector3(2, 0, 0)],
			[Vector3(-2, 0, 1), Vector3(-1, 0, 1), Vector3(0, 0, 1), Vector3(1, 0, 1),
				Vector3(2, 0, 1)],
			[Vector3(-2, 0, -1), Vector3(-1, 0, -1), Vector3(0, 0, -1), Vector3(1, 0, -1),
				Vector3(2, 0, -1)])


func test_a_loop_cut_slides_around_a_box() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	LoopCutOperation.apply(mesh, _edges_along(mesh, [Vector3(1, -1, 1), Vector3(1, 1, 1)]))
	_check(mesh,
			[Vector3(1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, -1), Vector3(-1, 0, 1),
				Vector3(1, 0, 1)],
			[Vector3(1, 1, 1), Vector3(1, 1, -1), Vector3(-1, 1, -1), Vector3(-1, 1, 1),
				Vector3(1, 1, 1)],
			[Vector3(1, -1, 1), Vector3(1, -1, -1), Vector3(-1, -1, -1), Vector3(-1, -1, 1),
				Vector3(1, -1, 1)])


func test_an_edge_of_a_box_slides_over_either_side() -> void:
	_check(CubeGenerator.generate(2.0, 2.0, 2.0), [Vector3(-1, 1, 1), Vector3(1, 1, 1)],
			[Vector3(-1, -1, 1), Vector3(1, -1, 1)], [Vector3(-1, 1, -1), Vector3(1, 1, -1)])


func test_faces_that_only_touch_slide_together() -> void:
	var mesh := _make_mesh(
			[Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1),
				Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 0, 3), Vector3(0, 0, 3)],
			[[0, 1, 2, 3], [4, 5, 6, 7]])
	_check(mesh, [Vector3(0, 0, 1), Vector3(1, 0, 1)],
			[Vector3(0, 0, 0), Vector3(1, 0, 0)], [Vector3(0, 0, 3), Vector3(1, 0, 3)])
	var both: Array[int] = []
	for ei: int in mesh.edges.size():
		if mesh.vertices[mesh.edges[ei].vertex_a].z == 1.0 \
				and mesh.vertices[mesh.edges[ei].vertex_b].z == 1.0:
			both.append(ei)
	assert_int(both.size()).is_equal(2)
	for edges: Array[int] in [[both[0]] as Array[int], both]:
		var rails: Array[SlideOperation.Rail] = SlideOperation.find_rails(mesh, edges)
		assert_int(rails.size()).is_equal(2)
		for rail: SlideOperation.Rail in rails:
			assert_int(rail.vertices.size()).is_equal(2)


func test_lines_slide_the_same_way() -> void:
	# Beside each other, apart, and turned the other way.
	for lines: Array in [[-1.0, 0.0], [-1.0, 1.0], [0.0, 1.0, -1.0]]:
		var mesh := _make_grid()
		var edges: Array[int] = []
		for z: float in lines:
			edges.append_array(_edges_along(mesh, [Vector3(-1, 0, z), Vector3(0, 0, z)]))
		var rails: Array[SlideOperation.Rail] = SlideOperation.find_rails(mesh, edges)
		assert_int(rails.size()).is_equal(lines.size() * 2)
		for rail: SlideOperation.Rail in rails:
			assert_vector(rail.right.move).is_equal_approx(
					rails[0].right.move, Vector3.ONE * 1e-4)
			assert_vector(rail.left.move).is_equal_approx(
					-rails[0].right.move, Vector3.ONE * 1e-4)


func test_outlines_beside_each_other_both_get_larger() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(10.0, 4.0, 9, 3)
	var edges: Array[int] = []
	for x: float in [-3.0, 3.0]:
		edges.append_array(_edges_along(mesh, [Vector3(x - 1, 0, -1), Vector3(x, 0, -1),
				Vector3(x + 1, 0, -1), Vector3(x + 1, 0, 0), Vector3(x + 1, 0, 1),
				Vector3(x, 0, 1), Vector3(x - 1, 0, 1), Vector3(x - 1, 0, 0),
				Vector3(x - 1, 0, -1)]))
	var rails: Array[SlideOperation.Rail] = SlideOperation.find_rails(mesh, edges)
	assert_int(rails.size()).is_equal(16)
	var ways: Dictionary = {}
	for rail: SlideOperation.Rail in rails:
		var at: Vector3 = mesh.vertices[rail.vertices[0]]
		ways[rail.right.move.dot(at - Vector3(3.0 * signf(at.x), 0, 0)) > 0.0] = true
	assert_int(ways.size()).is_equal(1)


func test_edges_sliding_towards_each_other_meet_halfway() -> void:
	# Three sides of one square.
	_check(_make_mesh([Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(2, 0, 2), Vector3(0, 0, 2)],
			[[0, 1, 2, 3]]),
			[Vector3(0, 0, 2), Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(2, 0, 2)],
			[Vector3(1, 0, 2), Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(1, 0, 2)],
			[Vector3(0, 0, 2), Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(2, 0, 2)])


func test_edges_that_branch_do_not_slide() -> void:
	var mesh := _make_grid()
	var edges: Array[int] = _edges_along(
			mesh, [Vector3(-1, 0, 0), Vector3(0, 0, 0), Vector3(1, 0, 0)])
	edges.append_array(_edges_along(mesh, [Vector3(0, 0, 0), Vector3(0, 0, 1)]))
	assert_array(SlideOperation.find_rails(mesh, edges)).is_empty()
	assert_array(SlideOperation.find_rails(mesh, [] as Array[int])).is_empty()


## As on a pipe without caps, where each end can only slide one way.
func test_an_open_edge_slides_over_its_only_side() -> void:
	var mesh: GoBuildMesh = CylinderGenerator.generate(1.0, 2.0, 8, false, false)
	var edges: Array[int] = []
	for ei: int in mesh.edges.size():
		if mesh.vertices[mesh.edges[ei].vertex_a].y > 0.0 \
				and mesh.vertices[mesh.edges[ei].vertex_b].y > 0.0:
			edges.append(ei)
	assert_int(edges.size()).is_equal(8)
	var ways: Array[Vector3] = []
	for rail: SlideOperation.Rail in SlideOperation.find_rails(mesh, edges):
		for side: SlideOperation.RailSide in [rail.left, rail.right]:
			if not side.move.is_zero_approx():
				ways.append(side.move)
	assert_int(ways.size()).is_equal(8)
	for way: Vector3 in ways:
		assert_vector(way).is_equal_approx(Vector3(0, -2, 0), Vector3.ONE * 1e-4)


## As where the front of a box was cut, but not its top.
func test_vertices_along_a_straight_side_keep_up_with_the_ends() -> void:
	for middle: Array in [[0.0], [-1.0, 0.0]]:
		var points: Array[Vector3] = [Vector3(-2, 0, 0)]
		for x: float in middle:
			points.append(Vector3(x, 0, 0))
		points.append_array([Vector3(2, 0, 0), Vector3(2, 0, -2), Vector3(-2, 0, -2)])
		var count: int = points.size() - 2
		var far: Array[Vector3] = []
		for point: Vector3 in points.slice(0, count):
			far.append(point + Vector3(0, 0, -2))
		_check(_make_mesh(points, [range(points.size())]), points.slice(0, count),
				far, points.slice(0, count))


func test_the_outside_of_a_frame_follows_its_mitres() -> void:
	var points: Array[Vector3] = [Vector3(-2, 0, 2), Vector3(2, 0, 2), Vector3(2, 0, -2),
			Vector3(-2, 0, -2), Vector3(-1, 0, 1), Vector3(1, 0, 1), Vector3(1, 0, -1),
			Vector3(-1, 0, -1)]
	_check(_make_mesh(points, [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7],
			[4, 5, 6, 7]]), points.slice(0, 2), points.slice(4, 6), points.slice(0, 2))


func test_a_bent_line_stays_within_its_face() -> void:
	for segments: int in [1, 4]:
		var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
		BevelOperation.apply(
				mesh, _edges_along(mesh, [Vector3(1, 1, -1), Vector3(1, 1, 1)]), 0.3, segments)
		var edges: Array[int] = []
		for ei: int in mesh.edges.size():
			var a: Vector3 = mesh.vertices[mesh.edges[ei].vertex_a]
			var b: Vector3 = mesh.vertices[mesh.edges[ei].vertex_b]
			if minf(a.z, b.z) > 0.99 and minf(a.y, b.y) > 0.5:
				edges.append(ei)
		assert_int(edges.size()).is_equal(segments + 1)
		var slid_down: int = 0
		for rail: SlideOperation.Rail in SlideOperation.find_rails(mesh, edges):
			for side: SlideOperation.RailSide in [rail.left, rail.right]:
				if side.move.y < -0.1:
					slid_down += 1
					var end: float = mesh.vertices[rail.place].y + side.move.y
					assert_float(end).is_greater(-1.001)
					assert_float(end).is_less(-0.5)
		assert_int(slid_down).is_equal(segments + 2)


func test_diagonals_of_long_faces_do_not_pull_the_line_aside() -> void:
	var mesh := _make_mesh(
			[Vector3(-8, 0, 0), Vector3(-8, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 0),
				Vector3(8, 0, 1), Vector3(8, 0, 0), Vector3(-8, 0, 2), Vector3(0, 0, 2),
				Vector3(8, 0, 2)],
			[[0, 1, 2], [0, 2, 3], [3, 2, 4], [3, 4, 5], [1, 6, 7], [1, 7, 2], [2, 7, 8],
				[2, 8, 4]])
	_check(mesh, [Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, 2)],
			[Vector3(-8, 0, 0), Vector3(-8, 0, 1), Vector3(-8, 0, 2)],
			[Vector3(8, 0, 0), Vector3(8, 0, 1), Vector3(8, 0, 2)])


func test_the_end_of_a_hook_does_not_pass_its_corner() -> void:
	var mesh := _make_grid()
	var rails: Array[SlideOperation.Rail] = SlideOperation.find_rails(mesh, _edges_along(mesh,
			[Vector3(0, 0, -1), Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, -1),
				Vector3(2, 0, -1)]))
	var before: Array[Vector3] = mesh.vertices.duplicate()
	for amount: float in [-0.9, 0.9]:
		mesh.vertices = before.duplicate()
		SlideOperation.apply(mesh, rails, amount)
		var end: int = before.find(Vector3(0, 0, -1))
		var corner: int = before.find(Vector3(1, 0, -1))
		assert_float(mesh.vertices[end].x).is_less(mesh.vertices[corner].x)


func test_the_texture_stays_still() -> void:
	for amount: float in [-0.6, 0.3]:
		var mesh := _make_grid()
		for face: GoBuildFace in mesh.faces:
			face.uvs.clear()
			for vi: int in face.vertex_indices:
				face.uvs.append(_uv_at(mesh.vertices[vi]))
		var rails: Array[SlideOperation.Rail] = SlideOperation.find_rails(mesh, _edges_along(
				mesh, [Vector3(-1, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 1)]))
		SlideOperation.apply(mesh, rails, amount)
		for face: GoBuildFace in mesh.faces:
			for i: int in face.uvs.size():
				assert_vector(face.uvs[i]).is_equal_approx(
						_uv_at(mesh.vertices[face.vertex_indices[i]]), Vector2.ONE * 1e-4)


func _uv_at(point: Vector3) -> Vector2:
	return Vector2(point.x * 0.5 + point.z * 0.1, point.z * 0.25 + 0.3)

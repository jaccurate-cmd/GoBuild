## Tests for [KnifeOperation].
@tool
extends GdUnitTestSuite

const _KNIFE_SCRIPT := preload("res://addons/go_build/mesh/operations/knife_operation.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PLANE_SCRIPT := preload("res://addons/go_build/mesh/generators/plane_generator.gd")
const _POLYGON_SCRIPT := preload("res://addons/go_build/mesh/generators/polygon_generator.gd")

var _view: KnifeOperation.View


func before_test() -> void:
	# Looks at the front, the right and the top of a cube.
	_view = KnifeOperation.View.new(Vector3(5, 6, 9), Vector3(-5, -6, -9), false)


func _cube() -> KnifeOperation:
	return KnifeOperation.new(CubeGenerator.generate(2.0, 2.0, 2.0))


## The place at [param position] on whichever face faces the camera there.
func _spot(knife: KnifeOperation, position: Vector3) -> KnifeOperation.Spot:
	var result: KnifeOperation.Spot = null
	for fi: int in knife.mesh.faces.size():
		var face: GoBuildFace = knife.mesh.faces[fi]
		var normal: Vector3 = knife.mesh.compute_face_normal(face)
		if absf(normal.dot(position - knife.mesh.vertices[face.vertex_indices[0]])) > 1e-4 \
				or normal.dot(_view.toward(position)) >= 0.0:
			continue
		var spot: KnifeOperation.Spot = knife.face_spot(fi, position)
		if spot != null:
			result = spot
	return result


## Cut through [param points].  Returns whether each could be reached.
func _cut(knife: KnifeOperation, points: Array[Vector3]) -> bool:
	for point: Vector3 in points:
		var spot: KnifeOperation.Spot = _spot(knife, point)
		if spot == null:
			return false
		if not knife.has_begun():
			knife.begin(spot)
			continue
		var steps: Array[KnifeOperation.Step] = knife.trace(_view, spot)
		if steps.is_empty():
			return false
		knife.advance(steps)
	return true


## Give each face vertices of its own.
func _open_seams(mesh: GoBuildMesh) -> void:
	var vertices: Array[Vector3] = []
	for face: GoBuildFace in mesh.faces:
		for corner: int in face.vertex_indices.size():
			vertices.append(mesh.vertices[face.vertex_indices[corner]])
			face.vertex_indices[corner] = vertices.size() - 1
	mesh.vertices = vertices
	mesh.rebuild_edges()


func _volume(mesh: GoBuildMesh) -> float:
	var volume: float = 0.0
	for fi: int in mesh.faces.size():
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for triangle: Array in mesh.face_triangles(fi):
			volume += mesh.vertices[ring[triangle[0]]].dot(mesh.vertices[ring[triangle[2]]].cross(
					mesh.vertices[ring[triangle[1]]])) / 6.0
	return absf(volume)


## The mesh is still whole, and its texture and faces still match.
func _check(knife: KnifeOperation, faces: int, volume: float = 8.0) -> void:
	var mesh: GoBuildMesh = knife.mesh
	assert_int(mesh.faces.size()).is_equal(faces)
	assert_float(_volume(mesh)).is_equal_approx(volume, 1e-3)
	assert_int(mesh.find_unjoined_edges().size()).is_equal(0)
	for face: GoBuildFace in mesh.faces:
		assert_int(face.uvs.size()).is_equal(face.vertex_indices.size())
		var seen: Dictionary = {}
		for vi: int in face.vertex_indices:
			seen[vi] = true
		assert_int(seen.size()).is_equal(face.vertex_indices.size())


func test_a_line_across_one_face_divides_it() -> void:
	var knife: KnifeOperation = _cube()
	assert_bool(_cut(knife, [Vector3(-1, 0, 1), Vector3(1, 0.5, 1)])).is_true()
	_check(knife, 7)
	assert_int(knife.cut_edges().size()).is_equal(1)


func test_a_line_goes_on_over_several_faces() -> void:
	var knife: KnifeOperation = _cube()
	# From the left end of the front face around the corner to the back of the right one.
	assert_bool(_cut(knife, [Vector3(-1, 0, 1), Vector3(1, 0, -1)])).is_true()
	_check(knife, 8)
	assert_int(knife.cut_edges().size()).is_equal(2)
	assert_int(knife.path.size()).is_equal(3)


func test_a_line_can_turn_inside_a_face() -> void:
	var knife: KnifeOperation = _cube()
	assert_bool(_cut(knife, [Vector3(-0.5, 1, 1), Vector3(-0.5, 0, 1)])).is_true()
	assert_bool(knife.is_inside_face()).is_true()
	assert_int(knife.mesh.faces.size()).is_equal(6)
	assert_bool(_cut(knife, [Vector3(0.5, 0, 1), Vector3(0.5, 1, 1)])).is_true()
	assert_bool(knife.is_inside_face()).is_false()
	_check(knife, 7)
	assert_int(knife.cut_edges().size()).is_equal(3)
	var areas: Array[float] = []
	for face: GoBuildFace in knife.mesh.faces:
		areas.append(snappedf(knife.mesh.compute_face_area(face), 1e-3))
	assert_bool(areas.has(1.0) and areas.has(3.0)).is_true()


func test_texture_and_colours_run_on_inside_a_face() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	mesh.vertex_colors.clear()
	for vertex: Vector3 in mesh.vertices:
		mesh.vertex_colors.append(Color(vertex.x * 0.5 + 0.5, vertex.y * 0.5 + 0.5, 0))
	for face: GoBuildFace in mesh.faces:
		for corner: int in face.vertex_indices.size():
			var vertex: Vector3 = mesh.vertices[face.vertex_indices[corner]]
			face.uvs[corner] = Vector2(vertex.x + vertex.z, vertex.y)
	var knife := KnifeOperation.new(mesh)
	assert_bool(_cut(knife, [
			Vector3(-0.5, 1, 1), Vector3(-0.5, 0.2, 1), Vector3(1, 0.4, 1)])).is_true()
	for face: GoBuildFace in knife.mesh.faces:
		for corner: int in face.vertex_indices.size():
			var vertex: Vector3 = knife.mesh.vertices[face.vertex_indices[corner]]
			assert_vector(face.uvs[corner]).is_equal_approx(
					Vector2(vertex.x + vertex.z, vertex.y), Vector2.ONE * 1e-3)
	for vi: int in knife.mesh.vertices.size():
		assert_float(knife.mesh.vertex_colors[vi].g).is_equal_approx(
				knife.mesh.vertices[vi].y * 0.5 + 0.5, 1e-3)


func test_from_corner_to_corner_adds_no_vertices() -> void:
	var knife: KnifeOperation = _cube()
	var before: int = knife.mesh.vertices.size()
	assert_bool(_cut(knife, [Vector3(-1, -1, 1), Vector3(1, 1, 1)])).is_true()
	assert_int(knife.mesh.vertices.size()).is_equal(before)
	_check(knife, 7)


func test_along_an_edge_cuts_nothing() -> void:
	var knife: KnifeOperation = _cube()
	assert_bool(_cut(knife, [Vector3(-1, 1, 1), Vector3(1, 1, 1)])).is_true()
	assert_bool(knife.is_changed()).is_false()
	assert_int(knife.mesh.faces.size()).is_equal(6)


func test_a_single_point_puts_a_vertex_on_the_edge() -> void:
	var knife: KnifeOperation = _cube()
	assert_bool(_cut(knife, [Vector3(0.25, 1, 1)])).is_true()
	assert_bool(knife.is_changed()).is_true()
	_check(knife, 6)


func test_cannot_start_inside_a_face() -> void:
	var knife: KnifeOperation = _cube()
	assert_bool(knife.begin(_spot(knife, Vector3(0, 0, 1)))).is_false()
	assert_bool(knife.has_begun()).is_false()


func test_a_line_can_cross_an_earlier_one() -> void:
	var knife: KnifeOperation = _cube()
	assert_bool(_cut(knife, [Vector3(-1, 0, 1), Vector3(1, 0, 1), Vector3(1, 1, 1),
			Vector3(0, 1, 1), Vector3(0, -1, 1)])).is_true()
	_check(knife, 9)


func test_a_loop_closes_where_it_began() -> void:
	var knife: KnifeOperation = _cube()
	assert_bool(_cut(knife, [Vector3(0, 1, 1), Vector3(1, 0, 1), Vector3(1, 1, 0),
			Vector3(0, 1, 1)])).is_true()
	_check(knife, 9)
	assert_int(knife.cut_edges().size()).is_equal(3)


func test_a_line_inside_a_face_may_not_cross_or_retrace_itself() -> void:
	var knife: KnifeOperation = _cube()
	assert_bool(_cut(knife, [Vector3(-0.5, 1, 1), Vector3(-0.5, 0, 1),
			Vector3(0.5, 0, 1), Vector3(0.5, 0.5, 1)])).is_true()
	assert_bool(_cut(knife, [Vector3(-1, 0.5, 1)])).is_false()
	assert_bool(_cut(knife, [Vector3(0.5, -0.5, 1)])).is_false()
	assert_bool(_cut(knife, [Vector3(-0.5, 1, 1)])).is_false()
	assert_bool(_cut(knife, [Vector3(1, 0.5, 1)])).is_true()
	_check(knife, 7)


func test_open_seams_are_crossed_and_still_match() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_open_seams(mesh)
	var open: int = mesh.find_unjoined_edges().size()
	var knife := KnifeOperation.new(mesh)
	assert_bool(_cut(knife, [Vector3(-1, 0, 1), Vector3(1, 0, -1)])).is_true()
	assert_int(knife.mesh.faces.size()).is_equal(8)
	assert_float(_volume(knife.mesh)).is_equal_approx(8.0, 1e-3)
	# Both sides of the three edges that got a vertex.
	assert_int(knife.mesh.find_unjoined_edges().size()).is_equal(open + 6)


func test_concave_faces_are_not_cut_across_the_gap() -> void:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [Vector3(0, 0, 0), Vector3(3, 0, 0), Vector3(3, 2, 0), Vector3(2, 2, 0),
			Vector3(2, 1, 0), Vector3(1, 1, 0), Vector3(1, 2, 0), Vector3(0, 2, 0)]
	var face := GoBuildFace.new()
	face.vertex_indices.assign(range(8))
	for vertex: Vector3 in mesh.vertices:
		face.uvs.append(Vector2(vertex.x, vertex.y))
	mesh.faces.append(face)
	mesh.rebuild_edges()
	var knife := KnifeOperation.new(mesh)
	assert_bool(_cut(knife, [Vector3(0, 1.5, 0), Vector3(3, 1.5, 0)])).is_false()
	assert_bool(_cut(knife, [Vector3(2, 0, 0)])).is_true()
	assert_int(knife.mesh.faces.size()).is_equal(2)


func test_does_not_go_around_to_faces_that_are_not_seen() -> void:
	var knife: KnifeOperation = _cube()
	_cut(knife, [Vector3(-1, 0, 1)])
	var behind: KnifeOperation.Spot = null
	for ei: int in knife.mesh.edges.size():
		var spot: KnifeOperation.Spot = knife.edge_spot(ei, Vector3(-1, 0, -1))
		if spot.position.is_equal_approx(Vector3(-1, 0, -1)):
			behind = spot
	assert_array(knife.trace(_view, behind)).is_empty()


func test_a_point_on_a_diagonal_keeps_its_texture() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	for face: GoBuildFace in mesh.faces:
		for corner: int in face.vertex_indices.size():
			var vertex: Vector3 = mesh.vertices[face.vertex_indices[corner]]
			face.uvs[corner] = Vector2(vertex.x + 5, vertex.y + 5)
	for from: Vector3 in [Vector3(0, -1, 1), Vector3(-1, 0, 1), Vector3(0, 1, 1)]:
		var knife := KnifeOperation.new(mesh)
		assert_bool(_cut(knife, [from, Vector3(0, 0, 1), Vector3(1, 0.5, 1)])).is_true()
		var found: int = 0
		for face: GoBuildFace in knife.mesh.faces:
			for corner: int in face.vertex_indices.size():
				if knife.mesh.vertices[face.vertex_indices[corner]] == Vector3(0, 0, 1):
					found += 1
					assert_vector(face.uvs[corner]).is_equal_approx(
							Vector2(5, 5), Vector2.ONE * 1e-3)
		assert_int(found).is_equal(2)


func test_a_cut_in_a_plane_goes_level_around_corners() -> void:
	for seams: bool in [false, true]:
		var knife: KnifeOperation = _cube()
		if seams:
			_open_seams(knife.mesh)
			knife = KnifeOperation.new(knife.mesh)
		knife.begin(_spot(knife, Vector3(-1, 0.3, 1)))
		var steps: Array[KnifeOperation.Step] = knife.trace(
				_view, _spot(knife, Vector3(1, 0.3, -1)), Vector3.UP)
		assert_int(steps.size()).is_equal(2)
		knife.advance(steps)
		assert_vector(knife.path[1]).is_equal_approx(Vector3(1, 0.3, 1), Vector3.ONE * 1e-4)
		assert_int(knife.mesh.faces.size()).is_equal(8)
		assert_float(_volume(knife.mesh)).is_equal_approx(8.0, 1e-3)


func test_a_cut_in_a_plane_goes_around_a_pyramid_seen_from_above() -> void:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [Vector3(-1, 0, 1), Vector3(1, 0, 1), Vector3(1, 0, -1),
			Vector3(-1, 0, -1), Vector3(0, 2, 0)]
	for ring: Array in [[0, 1, 4], [1, 2, 4], [2, 3, 4], [3, 0, 4], [3, 2, 1, 0]]:
		var face := GoBuildFace.new()
		face.vertex_indices.assign(ring)
		for vi: int in ring:
			face.uvs.append(Vector2(mesh.vertices[vi].x, mesh.vertices[vi].y))
		mesh.faces.append(face)
	mesh.rebuild_edges()
	if mesh.compute_face_normal(mesh.faces[4]).y > 0.0:
		for face: GoBuildFace in mesh.faces:
			face.vertex_indices.reverse()
			face.uvs.reverse()
		mesh.rebuild_edges()
	for orthogonal: bool in [false, true]:
		_view = KnifeOperation.View.new(Vector3(0, 9, 0), Vector3.DOWN, orthogonal)
		var knife := KnifeOperation.new(mesh)
		knife.begin(_spot(knife, Vector3(-0.5, 1, 0.5)))
		for corner: Vector3 in [Vector3(0.5, 1, -0.5), Vector3(-0.5, 1, 0.5)]:
			var steps: Array[KnifeOperation.Step] = knife.trace(
					_view, _spot(knife, corner), Vector3.UP)
			assert_int(steps.size()).is_equal(2)
			knife.advance(steps)
		# Both halves of the way round are as long, so it may have gone back the same way.
		assert_int(knife.mesh.faces.size()).is_greater(6)
		for point: Vector3 in knife.path:
			assert_float(point.y).is_equal_approx(1.0, 1e-4)


func test_a_cut_in_a_plane_goes_on_past_the_corner_of_a_notch() -> void:
	var outline: Array[Vector3] = []
	for point: Vector2 in [Vector2(0, 0), Vector2(3, 0), Vector2(3, 2), Vector2(2, 2),
			Vector2(2, 1), Vector2(1, 1), Vector2(1, 2), Vector2(0, 2)]:
		outline.append(Vector3(point.x, 0, point.y))
	var mesh: GoBuildMesh = PolygonGenerator.generate(
			outline, 1.0, true, true, 0, Vector3.UP)
	_view = KnifeOperation.View.new(Vector3(0, 8, 5.75), Vector3(0, -7, -6), false)
	var left := Vector3(-1.5, 1, -0.25)  # The generator puts the center at the origin.
	var right := Vector3(1.5, 1, -0.25)
	for ends: Array in [[left, right], [right, left]]:
		var knife := KnifeOperation.new(mesh)
		knife.begin(_spot(knife, ends[0]))
		var steps: Array[KnifeOperation.Step] = knife.trace(
				_view, _spot(knife, ends[1]), Vector3.BACK)
		assert_array(steps).is_not_empty()
		for step: KnifeOperation.Step in steps:
			assert_float(step.to.position.y).is_equal_approx(1.0, 1e-4)


func test_a_saved_cut_can_be_restored() -> void:
	var knife: KnifeOperation = _cube()
	_cut(knife, [Vector3(-1, 0, 1), Vector3(0.2, 0.3, 1)])
	var state: Dictionary = knife.save()
	var path: PackedVector3Array = knife.path.duplicate()
	_cut(knife, [Vector3(1, 0, 1), Vector3(1, 0, -1)])
	_check(knife, 8)
	knife.restore(state)
	assert_bool(knife.path == path).is_true()
	assert_int(knife.mesh.faces.size()).is_equal(6)
	assert_bool(knife.is_inside_face()).is_true()
	assert_bool(_cut(knife, [Vector3(1, 0, 1)])).is_true()
	_check(knife, 7)


func test_directions_are_those_of_the_edge_or_the_last_line() -> void:
	var knife: KnifeOperation = _cube()
	knife.begin(_spot(knife, Vector3(1, 1, 1)))
	assert_array(knife.directions()).is_empty()
	knife = _cube()
	_cut(knife, [Vector3(0, 1, 1)])
	assert_int(knife.directions().size()).is_equal(1)
	assert_float(absf(knife.directions()[0].x)).is_equal_approx(1.0, 1e-4)
	_cut(knife, [Vector3(0.3, 0.2, 1)])
	assert_vector(knife.directions()[0]).is_equal_approx(
			Vector3(0.3, -0.8, 0), Vector3.ONE * 1e-4)


func test_thin_triangles_do_not_spoil_the_texture() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(1.0, 1.0, 1.0)
	for face: GoBuildFace in mesh.faces:
		for corner: int in face.vertex_indices.size():
			var vertex: Vector3 = mesh.vertices[face.vertex_indices[corner]]
			face.uvs[corner] = Vector2(vertex.x, vertex.y)
	var random := RandomNumberGenerator.new()
	random.seed = 5
	for i: int in 150:
		var knife := KnifeOperation.new(mesh)
		for k: int in 2:
			knife._vertex = -1
			_cut(knife, [Vector3(random.randf_range(-0.3, 0.3), 0.5, 0.5),
					Vector3(random.randf_range(-0.3, 0.3), random.randf_range(-0.4, 0.4), 0.5),
					Vector3(random.randf_range(-0.3, 0.3), -0.5, 0.5)])
			knife._inner.clear()
		for face: GoBuildFace in knife.mesh.faces:
			if knife.mesh.compute_face_normal(face).z < 0.9:
				continue
			for corner: int in face.vertex_indices.size():
				var vertex: Vector3 = knife.mesh.vertices[face.vertex_indices[corner]]
				assert_vector(face.uvs[corner]).is_equal_approx(
						Vector2(vertex.x, vertex.y), Vector2.ONE * 1e-3)


func test_tiny_lines_may_not_cross_either() -> void:
	var knife: KnifeOperation = _cube()
	assert_bool(_cut(knife, [Vector3(0, 1, 1), Vector3(0.03, 0.97, 1),
			Vector3(-0.015, 0.97, 1)])).is_true()
	assert_bool(_cut(knife, [Vector3(0.03, 0.995, 1)])).is_false()


func test_coming_back_into_a_face_may_not_cross_the_line_in_it() -> void:
	var mesh := GoBuildMesh.new()
	# A U with its gap filled by another face.
	mesh.vertices = [Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(1, 1, 0),
			Vector3(0.4, 1, 0), Vector3(0.4, -0.5, 0), Vector3(-0.4, -0.5, 0),
			Vector3(-0.4, 1, 0), Vector3(-1, 1, 0)]
	for ring: Array in [[0, 1, 2, 3, 4, 5, 6, 7], [5, 4, 3, 6]]:
		var face := GoBuildFace.new()
		face.vertex_indices.assign(ring)
		for vi: int in ring:
			face.uvs.append(Vector2(mesh.vertices[vi].x, mesh.vertices[vi].y))
		mesh.faces.append(face)
	mesh.rebuild_edges()
	var knife := KnifeOperation.new(mesh)
	assert_bool(_cut(knife, [Vector3(0.6, 1, 0), Vector3(0.7, -0.8, 0),
			Vector3(-0.7, -0.8, 0), Vector3(-0.7, 0.5, 0)])).is_true()
	assert_bool(_cut(knife, [Vector3(1, 0.4, 0)])).is_false()
	assert_bool(_cut(knife, [Vector3(0.9, 0.4, 0)])).is_false()
	assert_bool(_cut(knife, [Vector3(-1, 0.4, 0)])).is_true()
	assert_int(knife.mesh.faces.size()).is_equal(3)


func test_far_from_the_origin_no_face_is_lost() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 3
	var away := Vector3(100, 20, -100)
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 3.0, 2.0)
	for vi: int in mesh.vertices.size():
		mesh.vertices[vi] += away
	mesh.rebuild_edges()
	_view = KnifeOperation.View.new(away + Vector3(5, 6, 9), Vector3(-5, -6, -9), false)
	var cuts: int = 0
	for i: int in 400:
		var knife := KnifeOperation.new(mesh)
		var ends: Array[Vector3] = []
		for k: int in 2:
			var edge: GoBuildEdge = mesh.edges[random.randi() % mesh.edges.size()]
			ends.append(mesh.vertices[edge.vertex_a].lerp(
					mesh.vertices[edge.vertex_b], random.randf()))
		if not _cut(knife, ends):
			continue
		cuts += 1
		var area: float = 0.0
		for face: GoBuildFace in knife.mesh.faces:
			assert_int(face.vertex_indices.size()).is_greater(2)
			area += knife.mesh.compute_face_area(face)
		assert_float(area).is_equal_approx(32.0, 1e-2)
	assert_int(cuts).is_greater(50)


func test_every_point_on_an_open_seam_can_be_reached() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_open_seams(mesh)
	var top: int = -1
	for fi: int in mesh.faces.size():
		if mesh.compute_face_normal(mesh.faces[fi]).y > 0.9:
			top = fi
	for i: int in 100:
		var knife := KnifeOperation.new(mesh)
		knife.begin(knife.face_spot(_spot(knife, Vector3(0, 0, 1)).face, Vector3(-1, 0.3, 1)))
		var spot: KnifeOperation.Spot = knife.face_spot(top, Vector3(-0.98 + i * 0.0193, 1, 1))
		assert_array(knife.trace(_view, spot)).is_not_empty()


func test_random_cuts_keep_the_mesh_whole() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	for round_index: int in 25:
		var knife: KnifeOperation = _cube()
		for i: int in 14:
			var point := Vector3(random.randf_range(-1, 1), random.randf_range(-1, 1),
					random.randf_range(-1, 1))
			point[random.randi() % 3] = 1.0
			if not knife.has_begun():
				point = Vector3(1, 1, point.z)
			var spot: KnifeOperation.Spot = _spot(knife, point)
			if spot == null:
				continue
			if not knife.has_begun():
				knife.begin(spot)
				continue
			knife.advance(knife.trace(_view, spot))
		_check(knife, knife.mesh.faces.size())
		var area: float = 0.0
		for face: GoBuildFace in knife.mesh.faces:
			area += knife.mesh.compute_face_area(face)
		assert_float(area).is_equal_approx(24.0, 1e-2)

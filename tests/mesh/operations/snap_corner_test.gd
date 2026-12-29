## Tests for [SnapCornerOperation].
@tool
extends GdUnitTestSuite

const _CORNER_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/snap_corner_operation.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _MERGE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/merge_meshes_operation.gd")
const _DELETE_SCRIPT := preload("res://addons/go_build/mesh/operations/delete_operation.gd")


## Two upright walls, 2 m high.  Each goes from its first point to its second on the ground.
## The edges that should meet are at the end of the first and the start of the second.
func _walls(points: Array[Vector3]) -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	for wall: int in 2:
		var from: Vector3 = points[wall * 2]
		var to: Vector3 = points[wall * 2 + 1]
		mesh.vertices.append_array(
				[from, to, to + Vector3.UP * 2.0, from + Vector3.UP * 2.0] as Array[Vector3])
		var face := GoBuildFace.new()
		face.vertex_indices.assign(range(wall * 4, wall * 4 + 4))
		face.uvs = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
		mesh.faces.append(face)
	mesh.rebuild_edges()
	return mesh


func _snap(mesh: GoBuildMesh) -> Array[int]:
	return SnapCornerOperation.apply(mesh, mesh.find_edge(1, 2), mesh.find_edge(4, 7))


## The edge between two places.
func _edge_at(mesh: GoBuildMesh, from: Vector3, to: Vector3) -> int:
	for ei: int in mesh.edges.size():
		var a: Vector3 = mesh.vertices[mesh.edges[ei].vertex_a]
		var b: Vector3 = mesh.vertices[mesh.edges[ei].vertex_b]
		if (a.is_equal_approx(from) and b.is_equal_approx(to)) \
				or (a.is_equal_approx(to) and b.is_equal_approx(from)):
			return ei
	return -1


func test_walls_meet_where_they_cross() -> void:
	# With a gap, crossing each other, and parallel, which meet halfway.
	for case: Array in [
			[[Vector3.ZERO, Vector3(3, 0, 0), Vector3(4, 0, 1), Vector3(4, 0, 5)], Vector3(4, 0, 0)],
			[[Vector3.ZERO, Vector3(3, 0, 0), Vector3(2, 0, -1), Vector3(2, 0, 5)], Vector3(2, 0, 0)],
			[[Vector3.ZERO, Vector3(3, 0, 0), Vector3(5, 0, 0), Vector3(9, 0, 0)], Vector3(4, 0, 0)],
	]:
		var points: Array[Vector3] = []
		points.assign(case[0])
		var mesh := _walls(points)
		var corner: Array[int] = _snap(mesh)
		assert_int(corner.size()).is_equal(1)
		assert_int(corner[0]).is_equal(_edge_at(mesh, case[1], case[1] + Vector3.UP * 2.0))
		assert_int(mesh.edges[corner[0]].face_indices.size()).is_equal(2)
		assert_int(mesh.vertices.size()).is_equal(6)
		assert_bool(mesh.is_manifold()).is_true()


func test_walls_at_different_heights_meet_in_the_middle() -> void:
	var mesh := _walls([Vector3.ZERO, Vector3(3, 0, 0), Vector3(4, 0.5, 1), Vector3(4, 0.5, 5)])
	_snap(mesh)
	assert_int(_edge_at(mesh, Vector3(4, 0.25, 0), Vector3(4, 2.25, 0))).is_not_equal(-1)


func test_walls_that_look_to_opposite_sides_meet_unjoined() -> void:
	var mesh := _walls([Vector3.ZERO, Vector3(3, 0, 0), Vector3(4, 0, 5), Vector3(4, 0, 1)])
	var picks: Array[int] = [mesh.find_edge(1, 2), mesh.find_edge(5, 6)]
	assert_array(SnapCornerOperation.apply(mesh, picks[0], picks[1])).contains_exactly(picks)
	assert_int(mesh.vertices.size()).is_equal(8)
	assert_int(mesh.find_unjoined_edges().size()).is_equal(2)


func test_nothing_happens_if_a_face_would_collapse_or_turn_over() -> void:
	# The second wall crosses the line of the first behind its other end.
	var mesh := _walls([Vector3.ZERO, Vector3(3, 0, 0), Vector3(-1, 0, 1), Vector3(-1, 0, 5)])
	var old: Array[Vector3] = mesh.vertices.duplicate()
	assert_array(_snap(mesh)).is_empty()
	assert_array(mesh.vertices).contains_exactly(old)
	# Two sides of one face, and an edge that is not open.
	assert_dict(SnapCornerOperation.targets(
			mesh, mesh.find_edge(1, 2), mesh.find_edge(2, 3))).is_empty()
	var cube: GoBuildMesh = CubeGenerator.generate(1.0, 1.0, 1.0)
	assert_dict(SnapCornerOperation.targets(cube, 0, 5)).is_empty()


func test_thick_walls_close_after_the_outer_and_the_inner_pair() -> void:
	# Along x with its open end at x = 3, and along z with its open end at z = 1.
	var mesh: GoBuildMesh = CubeGenerator.generate(3.0, 2.0, 0.2)
	TransformOperation.apply(mesh, Transform3D(Basis.IDENTITY, Vector3(1.5, 1, 0.1)))
	MergeMeshesOperation.append(mesh, CubeGenerator.generate(0.2, 2.0, 3.0),
			Transform3D(Basis.IDENTITY, Vector3(3.6, 1, 2.5)))
	mesh.rebuild_edges()
	var ends: Array[int] = []
	for fi: int in mesh.faces.size():
		var corners: Array = mesh.faces[fi].vertex_indices.map(
				func(vi: int) -> Vector3: return mesh.vertices[vi])
		if corners.all(func(p: Vector3) -> bool: return is_equal_approx(p.x, 3.0)) \
				or corners.all(func(p: Vector3) -> bool: return is_equal_approx(p.z, 1.0)):
			ends.append(fi)
	assert_int(ends.size()).is_equal(2)
	DeleteOperation.apply_faces(mesh, ends)
	var up := Vector3.UP * 2.0
	for pair: Array in [[Vector3(3, 0, 0), Vector3(3.7, 0, 1)],
			[Vector3(3, 0, 0.2), Vector3(3.5, 0, 1)]]:
		assert_int(SnapCornerOperation.apply(mesh, _edge_at(mesh, pair[0], pair[0] + up),
				_edge_at(mesh, pair[1], pair[1] + up)).size()).is_equal(1)
	assert_int(_edge_at(mesh, Vector3(3.7, 0, 0), Vector3(3.7, 2, 0))).is_not_equal(-1)
	assert_int(_edge_at(mesh, Vector3(3.5, 0, 0.2), Vector3(3.5, 2, 0.2))).is_not_equal(-1)
	assert_bool(mesh.edges.any(func(e: GoBuildEdge) -> bool: return e.is_boundary())).is_false()

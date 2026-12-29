## Tests for [ConnectOperation], [QuadSliceOperation], collapsing and welding UVs.
extends GdUnitTestSuite

const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _CUBE_GEN    := preload("res://addons/go_build/mesh/generators/cube_generator.gd")


func _cube() -> GoBuildMesh:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	WeldOperation.apply_weld_by_threshold(mesh)
	return mesh


func _area(mesh: GoBuildMesh) -> float:
	var sum: float = 0.0
	for face: GoBuildFace in mesh.faces:
		sum += mesh.compute_face_area(face)
	return sum


func test_connect_opposite_corners_divides_the_face() -> void:
	var mesh: GoBuildMesh = _cube()
	var ring: Array[int] = mesh.faces[0].vertex_indices.duplicate()
	var edges: Array[int] = ConnectOperation.connect_vertices(mesh, [ring[0], ring[2]])
	assert_int(mesh.faces.size()).is_equal(7)
	assert_int(edges.size()).is_equal(1)
	assert_int(mesh.find_edge(ring[0], ring[2])).is_equal(edges[0])
	assert_bool(mesh.is_closed()).is_true()
	assert_float(_area(mesh)).is_equal_approx(24.0, 0.001)


func test_connect_neighbours_changes_nothing() -> void:
	var mesh: GoBuildMesh = _cube()
	var ring: Array[int] = mesh.faces[0].vertex_indices.duplicate()
	assert_array(ConnectOperation.connect_vertices(mesh, [ring[0], ring[1]])).is_empty()
	assert_int(mesh.faces.size()).is_equal(6)


func test_connect_does_not_leave_a_concave_face() -> void:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [Vector3(0, 0, 0), Vector3(4, 0, 0), Vector3(4, 4, 0), Vector3(2, 1, 0),
			Vector3(0, 4, 0)]
	var face := GoBuildFace.new()
	face.vertex_indices = [0, 1, 2, 3, 4]
	mesh.faces.append(face)
	mesh.rebuild_edges()
	assert_array(ConnectOperation.connect_vertices(mesh, [2, 4])).is_empty()
	assert_int(ConnectOperation.connect_vertices(mesh, [0, 3]).size()).is_equal(1)
	assert_int(mesh.faces.size()).is_equal(2)


func test_connect_edges_joins_their_middles() -> void:
	# All four edges of one face: a smaller face inside, and four corners.
	var mesh: GoBuildMesh = _cube()
	var edges: Array[int] = ConnectOperation.connect_edges(mesh, mesh.edges_of_face(0))
	assert_int(edges.size()).is_equal(4)
	assert_int(mesh.faces.size()).is_equal(10)
	assert_bool(mesh.is_closed()).is_true()
	assert_float(_area(mesh)).is_equal_approx(24.0, 0.001)


func test_connect_edges_of_different_faces_changes_nothing() -> void:
	var mesh: GoBuildMesh = _cube()
	assert_array(ConnectOperation.connect_edges(mesh, [0])).is_empty()
	assert_int(mesh.vertices.size()).is_equal(8)


func test_connect_works_across_faces_that_only_touch() -> void:
	# Each face of this cube has corners of its own.
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var edges: Array[int] = ConnectOperation.connect_edges(mesh, mesh.edges_of_face(0))
	assert_int(edges.size()).is_equal(4)
	WeldOperation.apply_weld_by_threshold(mesh)
	assert_bool(mesh.is_closed()).is_true()


func test_slice_divides_the_face_and_its_neighbours_edges() -> void:
	var mesh: GoBuildMesh = _cube()
	var cells: Array[int] = QuadSliceOperation.apply(mesh, [0], Vector2i(3, 2))
	assert_int(cells.size()).is_equal(6)
	assert_int(mesh.faces.size()).is_equal(11)
	assert_bool(mesh.is_closed()).is_true()
	assert_float(_area(mesh)).is_equal_approx(24.0, 0.001)
	for fi: int in cells:
		assert_float(mesh.compute_face_area(mesh.faces[fi])).is_equal_approx(4.0 / 6.0, 0.001)


func test_slice_all_faces_with_different_numbers_stays_closed() -> void:
	for is_joined: bool in [true, false]:
		var mesh: GoBuildMesh = _cube() if is_joined else CubeGenerator.generate(2.0, 2.0, 2.0)
		var bounds: AABB = mesh.compute_aabb()
		QuadSliceOperation.apply(mesh, [0, 1, 2, 3, 4, 5], Vector2i(3, 2))
		WeldOperation.apply_weld_by_threshold(mesh)
		assert_bool(mesh.is_closed()).is_true()
		assert_float(_area(mesh)).is_equal_approx(24.0, 0.001)
		assert_bool(mesh.compute_aabb().is_equal_approx(bounds)).is_true()
		for face: GoBuildFace in mesh.faces:
			assert_int(face.vertex_indices.size()).is_equal(4)


func test_slice_keeps_the_normal_and_texture() -> void:
	var mesh: GoBuildMesh = _cube()
	var whole: GoBuildFace = mesh.faces[0].clone()
	var normal: Vector3 = mesh.compute_face_normal(whole)
	var cells: Array[int] = QuadSliceOperation.apply(mesh, [0], Vector2i(2, 2))
	for fi: int in cells:
		assert_float(mesh.compute_face_normal(mesh.faces[fi]).dot(normal)) \
				.is_equal_approx(1.0, 0.001)
	assert_vector(mesh.faces[cells[0]].uvs[0]).is_equal_approx(whole.uvs[0], Vector2.ONE * 0.001)
	assert_vector(mesh.faces[cells[3]].uvs[2]).is_equal_approx(whole.uvs[2], Vector2.ONE * 0.001)


func test_collapse_a_face_to_its_middle() -> void:
	for is_joined: bool in [true, false]:
		var mesh: GoBuildMesh = _cube() if is_joined else CubeGenerator.generate(2.0, 2.0, 2.0)
		var middle: Vector3 = mesh.compute_centroid(mesh.faces[0].vertex_indices)
		WeldOperation.apply_collapse(mesh, [mesh.faces[0].vertex_indices.duplicate()])
		assert_int(mesh.faces.size()).is_equal(5)
		assert_bool(mesh.vertices.any(func(vertex: Vector3) -> bool:
				return vertex.is_equal_approx(middle))).is_true()
		WeldOperation.apply_weld_by_threshold(mesh)
		assert_bool(mesh.is_closed()).is_true()


func test_collapse_keeps_separate_edges_separate() -> void:
	var mesh: GoBuildMesh = _cube()
	var ring: Array[int] = mesh.faces[0].vertex_indices.duplicate()
	WeldOperation.apply_collapse(mesh, [[ring[0], ring[1]], [ring[2], ring[3]]])
	assert_int(mesh.vertices.size()).is_equal(6)


func test_weld_uvs_gives_every_face_the_same_uv() -> void:
	var mesh: GoBuildMesh = _cube()
	var vertex: int = mesh.faces[0].vertex_indices[0]
	UvWeldVertices.apply(mesh, [vertex])
	var found: Array[Vector2] = []
	for face: GoBuildFace in mesh.faces:
		var corner: int = face.vertex_indices.find(vertex)
		if corner != -1:
			found.append(face.uvs[corner])
	assert_int(found.size()).is_equal(3)
	assert_vector(found[1]).is_equal_approx(found[0], Vector2.ONE * 0.0001)
	assert_vector(found[2]).is_equal_approx(found[0], Vector2.ONE * 0.0001)

## GdUnit4 tests for [MirrorOperation].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT   := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT   := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT   := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _MIRROR_SCRIPT := preload("res://addons/go_build/mesh/operations/mirror_operation.gd")

## Keeps the part of a 2 m cube from x = 0.25 to 1.
const _ACROSS := Plane(Vector3.RIGHT, 0.25)


func _volume(mesh: GoBuildMesh) -> float:
	var volume: float = 0.0
	for fi: int in mesh.faces.size():
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for tri: Array in mesh.face_triangles(fi):
			volume -= mesh.vertices[ring[tri[0]]].dot(mesh.vertices[ring[tri[1]]].cross(
					mesh.vertices[ring[tri[2]]])) / 6.0
	return volume


func _check_solid(mesh: GoBuildMesh, volume: float) -> void:
	assert_bool(mesh.is_closed()).is_true()
	assert_bool(mesh.is_manifold()).is_true()
	assert_float(_volume(mesh)).is_equal_approx(volume, 1e-3)


func test_cuts_and_joins_a_reflection() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	assert_bool(MirrorOperation.apply(mesh, _ACROSS)).is_true()
	assert_float(mesh.compute_aabb().position.x).is_equal_approx(-0.5, 1e-4)
	assert_float(mesh.compute_aabb().end.x).is_equal_approx(1.0, 1e-4)
	assert_int(mesh.vertices.size()).is_equal(12)
	_check_solid(mesh, 6.0)


func test_slanted_plane_gives_a_solid() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0, 2)
	assert_bool(MirrorOperation.apply(
			mesh, Plane(Vector3(1, 2, 0.5).normalized(), 0.1))).is_true()
	assert_bool(mesh.is_closed()).is_true()
	assert_bool(mesh.is_manifold()).is_true()
	assert_float(_volume(mesh)).is_greater(0.0)


func test_face_on_the_plane_is_removed() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	MirrorOperation.apply(mesh, Plane(Vector3.RIGHT, -1.0))
	assert_int(mesh.faces.size()).is_equal(10)
	_check_solid(mesh, 16.0)


func test_mesh_clear_of_the_plane() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	assert_bool(MirrorOperation.apply(mesh, Plane(Vector3.RIGHT, 3.0))).is_false()
	assert_int(mesh.faces.size()).is_equal(6)
	assert_bool(MirrorOperation.apply(mesh, Plane(Vector3.RIGHT, -3.0))).is_true()
	assert_int(mesh.faces.size()).is_equal(12)
	_check_solid(mesh, 16.0)


func test_symmetric_in_the_world_on_a_stretched_node() -> void:
	var node := Transform3D(Basis(Vector3.UP, 0.4) * Basis.from_scale(Vector3(3, 1, 0.5)),
			Vector3(2, 0, 1))
	var world := Plane(Vector3.RIGHT, 2.3)
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	MirrorOperation.apply(mesh, node.affine_inverse() * world, node)
	for vertex: Vector3 in mesh.vertices:
		var twin: Vector3 = node * vertex
		twin.x = 4.6 - twin.x
		assert_bool(mesh.vertices.any(func(other: Vector3) -> bool:
			return (node * other).distance_to(twin) < 1e-3)).is_true()


func test_face_data_and_hard_edges_carry_over() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	mesh.faces[0].material_index = 3
	for face: GoBuildFace in mesh.faces:
		face.uv_projection_mode = GoBuildFace.UvMode.AXES
		face.uv_axis_u = Vector3(0.5, 0.25, 1)
		face.uv_axis_v = Vector3(0, 1, -0.5)
		face.uv_offset = Vector2(0.3, 0.7)
		for i: int in face.uvs.size():
			var at: Vector3 = mesh.vertices[face.vertex_indices[i]]
			face.uvs[i] = Vector2(
					face.uv_axis_u.dot(at), face.uv_axis_v.dot(at)) + face.uv_offset
	for edge: GoBuildEdge in mesh.edges:
		mesh.hard_edge_pairs.append(Vector2i(
				mini(edge.vertex_a, edge.vertex_b), maxi(edge.vertex_a, edge.vertex_b)))
	mesh.rebuild_edges()
	MirrorOperation.append_reflection(mesh, Plane(Vector3.RIGHT, 3.0))
	assert_int(mesh.faces[6].material_index).is_equal(3)
	assert_int(mesh.edges.filter(func(e: GoBuildEdge) -> bool: return e.is_hard).size()) \
			.is_equal(24)
	for face: GoBuildFace in mesh.faces:
		for i: int in face.uvs.size():
			var at: Vector3 = mesh.vertices[face.vertex_indices[i]]
			assert_vector(Vector2(face.uv_axis_u.dot(at), face.uv_axis_v.dot(at))
					+ face.uv_offset).is_equal_approx(face.uvs[i], Vector2.ONE * 1e-4)


func test_copy_is_the_mirror_image_without_negative_scale() -> void:
	var node := Transform3D(Basis(Vector3.UP, 0.4) * Basis.from_scale(Vector3(3, 1, 0.5)),
			Vector3(2, 0, 1))
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var before: Array = mesh.vertices.duplicate()
	var moved: Transform3D = MirrorOperation.make_copy(
			mesh, Plane(Vector3.RIGHT, 5.0), node)
	for vi: int in before.size():
		var twin: Vector3 = node * before[vi]
		twin.x = 10.0 - twin.x
		assert_vector(moved * mesh.vertices[vi]).is_equal_approx(twin, Vector3.ONE * 1e-3)
	assert_float(moved.basis.determinant()).is_greater(0.0)
	assert_vector(moved.basis.get_scale()).is_equal_approx(
			Vector3(3, 1, 0.5), Vector3.ONE * 1e-3)
	_check_solid(mesh, 8.0)


func test_copy_of_an_unturned_node_stays_unturned() -> void:
	for axis: int in 3:
		var normal := Vector3.ZERO
		normal[axis] = -1.0
		var moved: Transform3D = MirrorOperation.make_copy(
				CubeGenerator.generate(1.0, 1.0, 1.0), Plane(normal, -2.0),
				Transform3D(Basis.IDENTITY, Vector3.ONE))
		assert_bool(moved.basis.is_equal_approx(Basis.IDENTITY)).is_true()
		assert_float(moved.origin[axis]).is_equal_approx(3.0, 1e-4)

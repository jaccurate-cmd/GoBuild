## GdUnit4 tests for [PathExtrudeOperation].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PLANE_SCRIPT := preload("res://addons/go_build/mesh/generators/plane_generator.gd")
const _PATH_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/path_extrude_operation.gd")


## Volume enclosed by the rendered triangles, which Godot winds clockwise.
func _volume(mesh: GoBuildMesh, transform := Transform3D.IDENTITY) -> float:
	var volume: float = 0.0
	for fi: int in mesh.faces.size():
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for tri: Array in mesh.face_triangles(fi):
			volume -= (transform * mesh.vertices[ring[tri[0]]]).dot(
					(transform * mesh.vertices[ring[tri[1]]]).cross(
					transform * mesh.vertices[ring[tri[2]]])) / 6.0
	return volume


func _top(mesh: GoBuildMesh) -> int:
	for fi: int in mesh.faces.size():
		if mesh.compute_face_normal(mesh.faces[fi]).y > 0.99:
			return fi
	return -1


func _check_solid(mesh: GoBuildMesh) -> void:
	assert_bool(mesh.is_closed()).is_true()
	assert_bool(mesh.is_manifold()).is_true()


func test_corner_is_mitred() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var top: int = _top(mesh)
	PathExtrudeOperation.apply(mesh, [top], [Vector3(0, 1, 0), Vector3(0, 5, 0), Vector3(6, 5, 0)])
	_check_solid(mesh)
	assert_int(mesh.faces.size()).is_equal(6 + 8)
	# A mitred pipe has the volume of its cross-section times the length of its middle.
	assert_float(_volume(mesh)).is_equal_approx(8.0 + 4.0 * (4.0 + 6.0), 1e-3)
	assert_vector(mesh.compute_face_normal(mesh.faces[top])).is_equal_approx(
			Vector3.RIGHT, Vector3.ONE * 1e-4)
	assert_vector(mesh.compute_centroid(mesh.faces[top].vertex_indices)).is_equal_approx(
			Vector3(6, 5, 0), Vector3.ONE * 1e-4)


func test_path_elsewhere_begins_at_the_faces_with_its_nearest_end() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	PathExtrudeOperation.apply(mesh, [_top(mesh)], [Vector3(9, 8, 9), Vector3(9, 5, 9)])
	assert_float(_volume(mesh)).is_equal_approx(8.0 + 4.0 * 3.0, 1e-3)
	assert_float(mesh.compute_aabb().end.y).is_equal_approx(4.0, 1e-4)


func test_works_in_world_space_on_a_stretched_node() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var transform := Transform3D(
			Basis(Vector3.UP, 0.5) * Basis.from_scale(Vector3(3, 1, 0.5)), Vector3(5, 6, 7))
	var out: Vector3 = (transform.basis.x).normalized()
	PathExtrudeOperation.apply(mesh, [_top(mesh)], [
			Vector3(5, 7, 7), Vector3(5, 17, 7), Vector3(5, 17, 7) + out * 10.0], transform)
	_check_solid(mesh)
	assert_float(_volume(mesh, transform)).is_equal_approx(12.0 + 6.0 * 20.0, 1e-2)


func test_loose_face_is_turned_and_becomes_solid() -> void:
	for direction: Vector3 in [Vector3.RIGHT, Vector3.DOWN, Vector3(1, 1, 1).normalized()]:
		var mesh: GoBuildMesh = PlaneGenerator.generate(2.0, 1.0, 0, 0)
		PathExtrudeOperation.apply(mesh, [0], [Vector3.ZERO, direction * 5.0])
		_check_solid(mesh)
		assert_int(mesh.faces.size()).is_equal(6)
		assert_float(_volume(mesh)).is_equal_approx(10.0, 1e-3)


func test_closed_path_makes_a_frame() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(1.0, 1.0, 1, 0)
	PathExtrudeOperation.apply(mesh, [0, 1], [
			Vector3(0, 0, 0), Vector3(8, 0, 0), Vector3(8, 0, 6), Vector3(0, 0, 6), Vector3.ZERO])
	_check_solid(mesh)
	assert_int(mesh.faces.size()).is_equal(4 * 6)
	assert_int(mesh.vertices.size()).is_equal(4 * 6)
	assert_float(_volume(mesh)).is_equal_approx(28.0, 1e-3)
	assert_vector(mesh.compute_aabb().size).is_equal_approx(
			Vector3(9, 1, 7), Vector3.ONE * 1e-4)


func test_bent_faces_keep_their_shape_at_the_end() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var top: int = _top(mesh)
	var side: int = mesh.face_across_edge(top, mesh.edges_of_face(top)[0])
	var out: Vector3 = mesh.compute_face_normal(mesh.faces[side]) + Vector3.UP
	PathExtrudeOperation.apply(mesh, [top, side], [Vector3.ZERO, out * 2.0])
	_check_solid(mesh)
	assert_vector(mesh.compute_face_normal(mesh.faces[top])).is_equal_approx(
			Vector3.UP, Vector3.ONE * 1e-4)
	assert_float(mesh.compute_aabb().end.y).is_equal_approx(3.0, 1e-4)


func test_problems_leave_the_mesh_alone() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var top: Array[int] = [_top(mesh)]
	var loop: PackedVector3Array = [
			Vector3.ZERO, Vector3.UP, Vector3.RIGHT, Vector3.BACK, Vector3.ZERO]
	for path: PackedVector3Array in [
			PackedVector3Array(), PackedVector3Array([Vector3.ZERO, Vector3.ZERO]),
			PackedVector3Array([Vector3(0, 1, 0), Vector3(0, 0, 0)]),
			PackedVector3Array([Vector3(0, 1, 0), Vector3(4, 1, 0)]), loop]:
		assert_str(PathExtrudeOperation.find_problem(mesh, top, path)).is_not_empty()
		PathExtrudeOperation.apply(mesh, top, path)
	assert_str(PathExtrudeOperation.find_problem(mesh, [], loop)).is_not_empty()
	assert_int(mesh.faces.size()).is_equal(6)

## GdUnit4 tests for [EdgeArchOperation].
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _CYLINDER_SCRIPT := preload(
		"res://addons/go_build/mesh/generators/cylinder_generator.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _BOOLEAN_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/boolean_operation.gd")
const _ARCH_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/edge_arch_operation.gd")

const _TOP: int = 0
const _SIDE: int = 1


## A 4 × 2 wall that faces +Z, with the texture at half scale.
func _make_wall() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [Vector3(2, 2, 0), Vector3(-2, 2, 0), Vector3(-2, 0, 0), Vector3(2, 0, 0)]
	var face := GoBuildFace.new()
	face.vertex_indices = [0, 1, 2, 3]
	for vertex: Vector3 in mesh.vertices:
		face.uvs.append(_uv_at(vertex))
	mesh.faces.append(face)
	mesh.rebuild_edges()
	return mesh


func _uv_at(point: Vector3) -> Vector2:
	return Vector2(point.x, -point.y) * 0.5


func test_half_the_length_makes_a_round_arch() -> void:
	var mesh := _make_wall()
	assert_vector(mesh.compute_face_normal(mesh.faces[0])).is_equal(Vector3.BACK)
	var edges: Array[int] = EdgeArchOperation.apply(mesh, [_TOP], 8, 2.0)
	assert_int(edges.size()).is_equal(8)
	assert_int(mesh.faces.size()).is_equal(1)
	assert_int(mesh.vertices.size()).is_equal(11)
	for ei: int in edges:
		var edge: GoBuildEdge = mesh.edges[ei]
		assert_bool(edge.is_boundary()).is_true()
		for vi: int in [edge.vertex_a, edge.vertex_b]:
			assert_float(mesh.vertices[vi].distance_to(Vector3(0, 2, 0))) \
					.is_equal_approx(2.0, 0.04)   # As close as a single curve gets.
			assert_float(mesh.vertices[vi].y).is_greater_equal(2.0)
	assert_float(mesh.compute_aabb().end.y).is_equal_approx(4.0, 1e-4)


func test_a_negative_height_goes_into_the_face() -> void:
	var mesh := _make_wall()
	EdgeArchOperation.apply(mesh, [_TOP], 4, -1.0)
	assert_float(mesh.compute_aabb().end.y).is_equal(2.0)
	assert_float(mesh.vertices[5].y).is_equal_approx(1.0, 1e-4)
	assert_vector(mesh.compute_face_normal(mesh.faces[0])).is_equal(Vector3.BACK)


func test_offset_widens_but_never_folds_over() -> void:
	var wide := _make_wall()
	EdgeArchOperation.apply(wide, [_TOP], 8, 1.0, 3.0)
	assert_float(wide.compute_aabb().end.x).is_greater(2.0)
	var narrow := _make_wall()
	var most := _make_wall()
	EdgeArchOperation.apply(narrow, [_TOP], 4, 1.0, -50.0)
	EdgeArchOperation.apply(most, [_TOP], 4, 1.0, -3.0)
	assert_array(narrow.vertices).is_equal(most.vertices)


func test_the_texture_runs_on() -> void:
	var mesh := _make_wall()
	EdgeArchOperation.apply(mesh, [_TOP, _SIDE], 5, 1.5, 0.5)
	var face: GoBuildFace = mesh.faces[0]
	assert_int(face.uvs.size()).is_equal(12)
	for i: int in face.uvs.size():
		var expected: Vector2 = _uv_at(mesh.vertices[face.vertex_indices[i]])
		assert_float(face.uvs[i].distance_to(expected)).is_less(1e-4)


## Bending the first edge must not change the direction the second one bends in.
func test_edges_do_not_affect_each_other() -> void:
	var mesh := _make_wall()
	assert_int(EdgeArchOperation.apply(mesh, [_TOP, _SIDE], 4, 1.0).size()).is_equal(8)
	var box: AABB = mesh.compute_aabb()
	assert_float(box.position.x).is_equal_approx(-3.0, 1e-4)
	assert_float(box.end.y).is_equal_approx(3.0, 1e-4)
	assert_float(box.size.z).is_equal(0.0)


## A 6 × 4 × 0.5 wall with a doorway, 2 wide and 2.6 high.
func _make_doorway() -> GoBuildMesh:
	var wall: GoBuildMesh = CubeGenerator.generate(6.0, 4.0, 0.5)
	BooleanOperation.apply(wall, CubeGenerator.generate(2.0, 2.6, 2.0),
			Transform3D(Basis(), Vector3(0, -1, 0)), BooleanOperation.Mode.SUBTRACT)
	wall.rebuild_edges()
	return wall


## The edges along X at the given place.
func _find_edges(mesh: GoBuildMesh, y: float, z_values: Array) -> Array[int]:
	var result: Array[int] = []
	for ei: int in mesh.edges.size():
		var a: Vector3 = mesh.vertices[mesh.edges[ei].vertex_a]
		var b: Vector3 = mesh.vertices[mesh.edges[ei].vertex_b]
		if is_equal_approx(a.y, y) and is_equal_approx(b.y, y) \
				and a.z == b.z and z_values.has(a.z):
			result.append(ei)
	return result


func _volume(mesh: GoBuildMesh) -> float:
	var sum: float = 0.0
	for fi: int in mesh.faces.size():
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for tri: Array in mesh.face_triangles(fi):
			sum -= mesh.vertices[ring[tri[0]]].dot(
					mesh.vertices[ring[tri[1]]].cross(mesh.vertices[ring[tri[2]]])) / 6.0
	return sum


func test_a_thick_doorway() -> void:
	var mesh := _make_doorway()
	var faces: int = mesh.faces.size()
	var volume: float = _volume(mesh)
	var top: Array[int] = _find_edges(mesh, 0.3, [0.25, -0.25])
	assert_int(top.size()).is_equal(2)
	var edges: Array[int] = EdgeArchOperation.apply(mesh, top, 8, -1.0)
	assert_int(edges.size()).is_equal(16)
	assert_bool(mesh.is_closed()).is_true()
	assert_int(mesh.faces.size()).is_equal(faces + 7)

	# What the arch takes out of the wall is the area under it, all the way through.
	var area: float = 0.0
	for ei: int in edges:
		var a: Vector3 = mesh.vertices[mesh.edges[ei].vertex_a]
		var b: Vector3 = mesh.vertices[mesh.edges[ei].vertex_b]
		if a.z > 0.0:
			area += absf(a.x - b.x) * ((a.y + b.y) * 0.5 - 0.3)
	assert_float(area).is_greater(1.4)
	assert_float(volume - _volume(mesh)).is_equal_approx(area * 0.5, 1e-3)


func test_the_texture_follows_the_underside() -> void:
	for mode: GoBuildFace.UvMode in [GoBuildFace.UvMode.NONE, GoBuildFace.UvMode.AXES]:
		var mesh := _make_doorway()
		var every: Array[int] = []
		every.assign(range(mesh.faces.size()))
		TextureAxes.align_to_face(mesh, every, Transform3D.IDENTITY)
		for face: GoBuildFace in mesh.faces:
			face.uv_projection_mode = mode
		var first_new: int = mesh.faces.size()
		var start: int = mesh.vertices.size()
		EdgeArchOperation.apply(mesh, _find_edges(mesh, 0.3, [0.25, -0.25]), 8, -1.0)
		var uvs: Dictionary = {}
		for fi: int in range(first_new, mesh.faces.size()):
			var face: GoBuildFace = mesh.faces[fi]
			assert_int(face.uv_projection_mode).is_equal(mode)
			for k: int in 4:
				var vi: int = face.vertex_indices[k]
				# Not stretched, and joined to the strip next to it.
				var length: float = mesh.vertices[vi].distance_to(
						mesh.vertices[face.vertex_indices[k - 1]])
				assert_float(face.uvs[k].distance_to(face.uvs[k - 1])) \
						.is_equal_approx(length, 1e-3)
				if vi >= start and uvs.has(vi):
					assert_float(face.uvs[k].distance_to(uvs[vi])).is_less(1e-3)
				uvs[vi] = face.uvs[k]


func test_one_side_of_a_doorway() -> void:
	var mesh := _make_doorway()
	var volume: float = _volume(mesh)
	EdgeArchOperation.apply(mesh, _find_edges(mesh, 0.3, [0.25]), 6, -1.0)
	assert_bool(mesh.is_closed()).is_true()
	assert_float(_volume(mesh)).is_less(volume - 0.2)
	for vertex: Vector3 in mesh.vertices:
		if vertex.z < 0.0 and vertex.y > 0.3:
			assert_float(vertex.y).is_equal(2.0)


func test_any_edges_of_a_solid_leave_it_closed() -> void:
	for count: int in [1, 2, 3, 5, 12]:
		for height: float in [0.4, -0.4]:
			var cube: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
			var edges: Array[int] = []
			edges.assign(range(count))
			assert_int(EdgeArchOperation.apply(cube, edges, 5, height).size()) \
					.is_equal(count * 5)
			assert_bool(cube.is_closed()).is_true()
			for fi: int in cube.faces.size():
				var ring: Array[int] = cube.faces[fi].vertex_indices
				assert_int(cube.faces[fi].uvs.size()).is_equal(ring.size())
				assert_float(cube.compute_face_area(cube.faces[fi])).is_greater(1e-4)


func test_a_cylinder_cap_edge() -> void:
	var mesh: GoBuildMesh = CylinderGenerator.generate(1.0, 2.0, 6)
	var ei: int = -1
	for i: int in mesh.edges.size():
		if mesh.edges[i].face_indices.any(func(fi: int) -> bool:
				return mesh.faces[fi].vertex_indices.size() == 6):
			ei = i
	EdgeArchOperation.apply(mesh, [ei, 9999, -1], 4, -0.2)
	assert_bool(mesh.is_closed()).is_true()


func test_hard_edges_stay_hard() -> void:
	var mesh := _make_wall()
	mesh.hard_edge_pairs = [Vector2i(0, 1)]
	mesh.rebuild_edges()
	for ei: int in EdgeArchOperation.apply(mesh, [_TOP], 4, 1.0):
		assert_bool(mesh.edges[ei].is_hard).is_true()
	assert_int(mesh.hard_edge_pairs.size()).is_equal(4)

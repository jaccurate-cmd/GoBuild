## GdUnit4 tests for [ClipOperation].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _MESH_SCRIPT  := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FACE_SCRIPT  := preload("res://addons/go_build/mesh/go_build_face.gd")
const _CUBE_SCRIPT  := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _TORUS_SCRIPT := preload("res://addons/go_build/mesh/generators/torus_generator.gd")
const _STAIR_SCRIPT := preload(
		"res://addons/go_build/mesh/generators/staircase_generator.gd")
const _HARD_SCRIPT  := preload(
		"res://addons/go_build/mesh/operations/hard_edge_operation.gd")
const _CLIP_SCRIPT  := preload("res://addons/go_build/mesh/operations/clip_operation.gd")

const _ACROSS := Plane(Vector3.RIGHT, 0.25)


## Volume enclosed by the rendered triangles, which Godot winds clockwise.
## Negative when inside out.
func _volume(mesh: GoBuildMesh) -> float:
	var volume: float = 0.0
	for fi: int in mesh.faces.size():
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for tri: Array in mesh.face_triangles(fi):
			volume -= mesh.vertices[ring[tri[0]]].dot(mesh.vertices[ring[tri[1]]].cross(
					mesh.vertices[ring[tri[2]]])) / 6.0
	return volume


func _copy(mesh: GoBuildMesh) -> GoBuildMesh:
	var copy := GoBuildMesh.new()
	copy.restore_snapshot(mesh.take_snapshot())
	return copy


## Append [param extra] to [param mesh], turned inside out if [param flip] is set.
func _append(mesh: GoBuildMesh, extra: GoBuildMesh, flip: bool) -> void:
	var first: int = mesh.vertices.size()
	mesh.vertices.append_array(extra.vertices)
	for face: GoBuildFace in extra.faces:
		for i: int in face.vertex_indices.size():
			face.vertex_indices[i] += first
		if flip:
			face.vertex_indices.reverse()
			face.uvs.reverse()
		mesh.faces.append(face)
	mesh.rebuild_edges()


func test_keeps_the_part_in_front() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	assert_bool(ClipOperation.apply(mesh, _ACROSS)).is_true()
	assert_float(mesh.compute_aabb().position.x).is_equal_approx(0.25, 1e-4)
	assert_float(mesh.compute_aabb().end.x).is_equal_approx(1.0, 1e-4)
	assert_int(mesh.faces.size()).is_equal(5)
	assert_bool(mesh.is_closed()).is_false()


func test_flipped_plane_keeps_the_other_part() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	ClipOperation.apply(mesh, -_ACROSS)
	assert_float(mesh.compute_aabb().position.x).is_equal_approx(-1.0, 1e-4)
	assert_float(mesh.compute_aabb().end.x).is_equal_approx(0.25, 1e-4)


func test_plane_that_misses_changes_nothing() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	for plane: Plane in [Plane(Vector3.RIGHT, 5.0), Plane(Vector3.RIGHT, 1.0)]:
		assert_bool(ClipOperation.apply(mesh, plane, true)).is_false()
	assert_int(mesh.faces.size()).is_equal(6)
	assert_bool(ClipOperation.apply(null, _ACROSS)).is_false()


func test_cut_divides_the_faces_and_keeps_everything_in_one_mesh() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	assert_bool(ClipOperation.cut(mesh, Plane(Vector3.RIGHT, 0.25))).is_true()
	assert_int(mesh.faces.size()).is_equal(10)
	assert_float(_volume(mesh)).is_equal_approx(8.0, 1e-4)
	var line: int = 0
	for edge: GoBuildEdge in mesh.edges:
		line += int(is_equal_approx(mesh.vertices[edge.vertex_a].x, 0.25)
				and is_equal_approx(mesh.vertices[edge.vertex_b].x, 0.25))
	assert_int(line).is_equal(4)
	assert_bool(ClipOperation.cut(mesh, Plane(Vector3.RIGHT, 5.0))).is_false()
	assert_int(mesh.faces.size()).is_equal(10)


func test_capped_halves_are_solid_and_add_up() -> void:
	var tilted := Plane(Vector3(1.0, 0.7, -0.4).normalized(), 0.13)
	for whole: GoBuildMesh in [
			CubeGenerator.generate(2.0, 2.0, 2.0),
			CubeGenerator.generate(2.0, 2.0, 2.0, 3),
			StaircaseGenerator.generate()]:
		var volume: float = _volume(whole)
		for plane: Plane in [Plane(tilted.normal,
				tilted.normal.dot(whole.compute_aabb().get_center()) + 0.03)]:
			var front: GoBuildMesh = _copy(whole)
			var back: GoBuildMesh = _copy(whole)
			assert_bool(ClipOperation.apply(front, plane, true)).is_true()
			assert_bool(ClipOperation.apply(back, -plane, true)).is_true()
			for half: GoBuildMesh in [front, back]:
				assert_bool(half.is_closed()).is_true()
				assert_bool(half.is_manifold()).is_true()
				assert_float(_volume(half)).is_greater(0.0)
			assert_float(_volume(front) + _volume(back)).is_equal_approx(volume, 1e-3)


func test_concave_face_is_cut_in_every_place_it_crosses() -> void:
	# A U shape seen from above; the cut goes through both arms.
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		Vector3(0, 0, 0), Vector3(0, 0, 3), Vector3(1, 0, 3), Vector3(1, 0, 1),
		Vector3(2, 0, 1), Vector3(2, 0, 3), Vector3(3, 0, 3), Vector3(3, 0, 0),
	]
	var face := GoBuildFace.new()
	face.vertex_indices = [0, 1, 2, 3, 4, 5, 6, 7]
	for vertex: Vector3 in mesh.vertices:
		face.uvs.append(Vector2(vertex.x, vertex.z))
	mesh.faces.append(face)
	mesh.rebuild_edges()

	var arms: GoBuildMesh = _copy(mesh)
	ClipOperation.apply(arms, Plane(Vector3.BACK, 2.0))
	assert_int(arms.faces.size()).is_equal(2)
	ClipOperation.apply(mesh, Plane(Vector3.FORWARD, -2.0))
	var area: float = 0.0
	for part: GoBuildFace in mesh.faces:
		area += mesh.compute_face_area(part)
	assert_float(area).is_equal_approx(5.0, 1e-4)
	# UVs were set to the position, so the new corners have to match theirs.
	for part: GoBuildFace in mesh.faces + arms.faces:
		var source: GoBuildMesh = mesh if mesh.faces.has(part) else arms
		for i: int in part.uvs.size():
			var at: Vector3 = source.vertices[part.vertex_indices[i]]
			assert_vector(part.uvs[i]).is_equal_approx(
					Vector2(at.x, at.z), Vector2.ONE * 1e-4)


func test_cut_along_existing_edges_adds_no_slivers() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0, 1)
	var vertices: int = mesh.vertices.size()
	ClipOperation.apply(mesh, Plane(Vector3.RIGHT, 0.00001), true)
	assert_int(mesh.vertices.size()).is_less(vertices)
	assert_bool(mesh.is_closed()).is_true()
	for face: GoBuildFace in mesh.faces:
		assert_float(mesh.compute_face_area(face)).is_greater(0.1)


func test_unwelded_mesh_can_be_capped() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var loose := GoBuildMesh.new()
	for face: GoBuildFace in mesh.faces:
		for i: int in face.vertex_indices.size():
			loose.vertices.append(mesh.vertices[face.vertex_indices[i]])
			face.vertex_indices[i] = loose.vertices.size() - 1
		loose.faces.append(face)
	loose.rebuild_edges()
	ClipOperation.apply(loose, _ACROSS, true)
	assert_int(loose.faces.size()).is_equal(6)
	assert_float(_volume(loose)).is_equal_approx(3.0, 1e-3)


func test_two_openings_get_two_caps() -> void:
	# Cutting a ring lengthways leaves two separate round openings.
	var mesh: GoBuildMesh = TorusGenerator.generate()
	ClipOperation.apply(mesh, Plane(Vector3.RIGHT, 0.0131), true)
	assert_bool(mesh.is_closed()).is_true()
	assert_float(_volume(mesh)).is_greater(0.0)


func test_ring_opening_stays_open() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_append(mesh, CubeGenerator.generate(1.0, 1.0, 1.0), true)
	ClipOperation.apply(mesh, _ACROSS, true)
	assert_int(mesh.faces.size()).is_equal(10)
	assert_bool(mesh.is_closed()).is_false()


func test_solid_inside_a_hollow_is_still_capped() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_append(mesh, CubeGenerator.generate(1.5, 1.5, 1.5), true)
	_append(mesh, CubeGenerator.generate(1.0, 1.0, 1.0), false)
	ClipOperation.apply(mesh, _ACROSS, true)
	assert_int(mesh.faces.size()).is_equal(16)


func test_inside_out_room_is_capped_facing_inwards() -> void:
	var mesh := GoBuildMesh.new()
	_append(mesh, CubeGenerator.generate(2.0, 2.0, 2.0), true)
	ClipOperation.apply(mesh, _ACROSS, true)
	assert_bool(mesh.is_closed()).is_true()
	assert_float(_volume(mesh)).is_equal_approx(-3.0, 1e-3)


func test_cap_takes_the_neighbours_material_and_an_upright_texture() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	for face: GoBuildFace in mesh.faces:
		face.material_index = 2
	var moved := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.3, 0.0))
	ClipOperation.apply(mesh, _ACROSS, true, moved)
	var cap: GoBuildFace = mesh.faces[-1]
	assert_int(cap.material_index).is_equal(2)
	assert_bool(cap.is_valid()).is_true()
	assert_vector(mesh.compute_face_normal(cap)).is_equal_approx(
			Vector3.LEFT, Vector3.ONE * 1e-4)
	for i: int in cap.uvs.size():
		var height: float = mesh.vertices[cap.vertex_indices[i]].y + 0.3
		assert_float(cap.uvs[i].y).is_equal_approx(-height, 1e-4)


func test_hard_edges_stay_hard() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var crossing: Array[int] = []
	for ei: int in mesh.edges.size():
		var edge: GoBuildEdge = mesh.edges[ei]
		if mesh.vertices[edge.vertex_a].x * mesh.vertices[edge.vertex_b].x < 0.0:
			crossing.append(ei)
	HardEdgeOperation.apply(mesh, crossing, true)
	ClipOperation.apply(mesh, _ACROSS)
	var hard: int = 0
	for edge: GoBuildEdge in mesh.edges:
		hard += int(edge.is_hard)
	assert_int(hard).is_equal(4)


func test_only_the_given_faces_are_cut_and_the_rest_stays_closed() -> void:
	for welded: bool in [false, true]:
		var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
		if not welded:
			for face: GoBuildFace in mesh.faces:
				for i: int in 4:
					mesh.vertices.append(mesh.vertices[face.vertex_indices[i]])
					face.vertex_indices[i] = mesh.vertices.size() - 1
			mesh.rebuild_edges()
		var top: int = _top(mesh)
		var faces: Array[int] = [top]
		assert_bool(ClipOperation.cut(mesh, _ACROSS, faces)).is_true()
		assert_int(mesh.faces.size()).is_equal(7)
		assert_array(faces).is_equal([top, 6])
		assert_float(_volume(mesh)).is_equal_approx(8.0, 1e-4)
		assert_bool(mesh.is_closed()).is_equal(welded)
		# The two walls beside the cut got its ends as corners.
		var corners: Array = mesh.faces.map(
				func(face: GoBuildFace) -> int: return face.vertex_indices.size())
		assert_int(corners.count(5)).is_equal(2)


func test_only_the_given_faces_are_removed() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0, 1)
	var faces: Array[int] = []
	for fi: int in mesh.faces.size():
		if mesh.compute_face_normal(mesh.faces[fi]).y > 0.5:
			faces.append(fi)
	var others: int = mesh.faces.size() - faces.size()
	assert_bool(ClipOperation.apply(
			mesh, _ACROSS, true, Transform3D.IDENTITY, faces)).is_true()
	assert_int(faces.size()).is_equal(2)
	assert_int(mesh.faces.size()).is_equal(others + 2)
	assert_float(mesh.compute_aabb().size.x).is_equal_approx(2.0, 1e-4)
	for fi: int in faces:
		assert_float(mesh.compute_face_normal(mesh.faces[fi]).y).is_greater(0.5)
		for vi: int in mesh.faces[fi].vertex_indices:
			assert_float(mesh.vertices[vi].x).is_greater(0.249)


func test_a_plane_that_misses_the_given_faces_changes_nothing() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var faces: Array[int] = [_top(mesh)]
	assert_bool(ClipOperation.cut(mesh, Plane(Vector3.UP, 0.0), faces)).is_false()
	assert_int(mesh.faces.size()).is_equal(6)
	assert_int(mesh.vertices.size()).is_equal(8)


func _top(mesh: GoBuildMesh) -> int:
	for fi: int in mesh.faces.size():
		if mesh.compute_face_normal(mesh.faces[fi]).y > 0.5:
			return fi
	return -1

## GdUnit4 tests for [MergeMeshesOperation], [SeparateOperation] and
## [TransformOperation].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT     := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT     := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT     := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT     := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _MERGE_SCRIPT    := preload(
		"res://addons/go_build/mesh/operations/merge_meshes_operation.gd")
const _SEPARATE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/separate_operation.gd")
const _MIRROR_SCRIPT   := preload("res://addons/go_build/mesh/operations/mirror_operation.gd")
const _CLIP_SCRIPT     := preload("res://addons/go_build/mesh/operations/clip_operation.gd")


func _cube() -> GoBuildMesh:
	return CubeGenerator.generate(2.0, 2.0, 2.0)


func _at(x: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, 0, 0))


func test_merge_keeps_both_shapes() -> void:
	var mesh: GoBuildMesh = _cube()
	var source: GoBuildMesh = _cube()
	MergeMeshesOperation.apply(mesh, source, _at(5.0))
	assert_int(mesh.faces.size()).is_equal(12)
	assert_int(mesh.vertices.size()).is_equal(16)
	assert_float(mesh.compute_aabb().end.x).is_equal_approx(6.0, 1e-4)
	assert_bool(mesh.is_closed()).is_true()
	assert_int(source.vertices.size()).is_equal(8)
	assert_float(source.compute_aabb().end.x).is_equal_approx(1.0, 1e-4)


func test_merge_joins_open_edges_that_meet() -> void:
	# Two halves of a cube, open where they were cut.
	var left: GoBuildMesh = _cube()
	var right: GoBuildMesh = _cube()
	ClipOperation.apply(left, Plane(Vector3.LEFT, 0.0))
	ClipOperation.apply(right, Plane(Vector3.RIGHT, 0.0))
	MergeMeshesOperation.apply(left, right, Transform3D.IDENTITY)
	assert_int(left.vertices.size()).is_equal(12)
	assert_bool(left.is_closed()).is_true()
	assert_bool(left.is_manifold()).is_true()


func test_merge_does_not_join_closed_shapes() -> void:
	var mesh: GoBuildMesh = _cube()
	MergeMeshesOperation.apply(mesh, _cube(), _at(2.0))
	assert_int(mesh.vertices.size()).is_equal(16)
	assert_int(SeparateOperation.find_parts(mesh).size()).is_equal(2)


func test_merge_with_a_reflection_faces_outwards() -> void:
	var mesh: GoBuildMesh = _cube()
	MergeMeshesOperation.apply(
			mesh, _cube(), Transform3D(Basis.from_scale(Vector3(-1, 1, 1)), Vector3(5, 0, 0)))
	for fi: int in range(6, 12):
		var face: GoBuildFace = mesh.faces[fi]
		var out: Vector3 = mesh.compute_centroid(face.vertex_indices) - Vector3(5, 0, 0)
		assert_float(mesh.compute_face_normal(face).dot(out)).is_greater(0.0)


func test_merge_combines_materials_and_vertex_data() -> void:
	var red := StandardMaterial3D.new()
	var blue := StandardMaterial3D.new()
	var mesh: GoBuildMesh = _cube()
	mesh.material_slots = [red]
	mesh.vertex_colors.clear()
	var source: GoBuildMesh = _cube()
	source.material_slots = [blue, red]
	source.faces[0].material_index = 1
	source.faces[1].material_index = 7  # No such slot: shows no material.
	source.vertex_colors.fill(Color.GREEN)
	source.hard_edge_pairs = [Vector2i(0, 1)]
	MergeMeshesOperation.apply(mesh, source, _at(5.0))
	var materials: Array = []
	for fi: int in [0, 6, 7, 8]:
		materials.append(mesh.material_slots[mesh.faces[fi].material_index])
	assert_array(materials).is_equal([red, red, null, blue])
	assert_int(mesh.material_slots.size()).is_equal(3)
	assert_int(mesh.vertex_colors.size()).is_equal(16)
	assert_bool(mesh.vertex_colors[0] == Color.WHITE).is_true()
	assert_bool(mesh.vertex_colors[8] == Color.GREEN).is_true()
	assert_array(mesh.hard_edge_pairs).is_equal([Vector2i(8, 9)])


func test_unwelded_mesh_is_one_part() -> void:
	var welded: GoBuildMesh = _cube()
	var loose := GoBuildMesh.new()
	for face: GoBuildFace in welded.faces:
		var copy: GoBuildFace = face.clone()
		for corner: int in copy.vertex_indices.size():
			loose.vertices.append(welded.vertices[copy.vertex_indices[corner]])
			copy.vertex_indices[corner] = loose.vertices.size() - 1
		loose.faces.append(copy)
	loose.rebuild_edges()
	assert_int(SeparateOperation.find_parts(loose).size()).is_equal(1)


func test_keep_only_leaves_the_given_part() -> void:
	var mesh: GoBuildMesh = _cube()
	MergeMeshesOperation.apply(mesh, _cube(), _at(5.0))
	var parts: Array[Array] = SeparateOperation.find_parts(mesh)
	SeparateOperation.keep_only(mesh, parts[1])
	assert_int(mesh.vertices.size()).is_equal(8)
	assert_float(mesh.compute_aabb().position.x).is_equal_approx(4.0, 1e-4)

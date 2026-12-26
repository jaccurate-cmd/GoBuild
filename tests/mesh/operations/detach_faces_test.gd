## GdUnit4 tests for [DetachFacesOperation].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _DETACH_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/detach_faces_operation.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")

var _cube: GoBuildMesh


func before_test() -> void:
	_cube = CubeGenerator.generate(2.0, 2.0, 2.0)


## Whether any vertex of [param faces] is grouped with a vertex of another face.
func _sticks(mesh: GoBuildMesh, faces: Array[int]) -> bool:
	var groups: Dictionary = {}
	for fi: int in faces:
		for vi: int in mesh.faces[fi].vertex_indices:
			groups[mesh.coincident_groups[vi]] = true
	for fi: int in mesh.faces.size():
		if not faces.has(fi):
			for vi: int in mesh.faces[fi].vertex_indices:
				if groups.has(mesh.coincident_groups[vi]):
					return true
	return false


func test_detached_faces_no_longer_stick() -> void:
	assert_bool(_sticks(_cube, [0])).is_true()
	DetachFacesOperation.apply(_cube, [0])
	assert_int(_cube.faces.size()).is_equal(6)
	assert_int(_cube.vertices.size()).is_equal(12)
	assert_bool(_cube.is_closed()).is_false()
	assert_bool(_sticks(_cube, [0])).is_false()


func test_faces_detached_together_stay_together() -> void:
	var other: int = _cube.face_across_edge(0, _cube.edges_of_face(0)[0])
	DetachFacesOperation.apply(_cube, [0, other])
	assert_int(_cube.vertices.size()).is_equal(14)
	assert_int(_cube.boundary_vertex_loops().size()).is_equal(2)
	assert_bool(_sticks(_cube, [0])).is_true()
	assert_bool(_sticks(_cube, [0, other])).is_false()


func test_detaching_again_makes_another_part() -> void:
	DetachFacesOperation.apply(_cube, [0])
	DetachFacesOperation.apply(_cube, [1])
	assert_int(_cube.faces[1].part).is_not_equal(_cube.faces[0].part)


func test_part_survives_saving() -> void:
	DetachFacesOperation.apply(_cube, [0])
	ResourceSaver.save(_cube, "user://detach_test.tres")
	var loaded: GoBuildMesh = ResourceLoader.load(
			"user://detach_test.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	loaded.rebuild_edges()
	assert_bool(_sticks(loaded, [0])).is_false()


func test_welding_joins_them_again() -> void:
	DetachFacesOperation.apply(_cube, [0])
	WeldOperation.apply_weld_by_threshold(_cube)
	assert_bool(_cube.is_closed()).is_true()
	assert_bool(_sticks(_cube, [0])).is_true()


func test_hard_edges_and_colours_go_along() -> void:
	var ring: Array[int] = _cube.faces[0].vertex_indices
	_cube.vertex_colors[ring[0]] = Color.RED
	_cube.hard_edge_pairs = [Vector2i(mini(ring[0], ring[1]), maxi(ring[0], ring[1]))]
	DetachFacesOperation.apply(_cube, [0])
	ring = _cube.faces[0].vertex_indices
	assert_bool(_cube.edges[_cube.find_edge(ring[0], ring[1])].is_hard).is_true()
	assert_int(_cube.hard_edge_pairs.size()).is_equal(2)
	assert_bool(_cube.vertex_colors[ring[0]] == Color.RED).is_true()


func test_duplicate_leaves_the_original() -> void:
	var before: Array[int] = _cube.faces[2].vertex_indices.duplicate()
	var copies: Array[int] = DetachFacesOperation.duplicate_faces(_cube, [2, 99])
	assert_array(copies).is_equal([6])
	assert_array(_cube.faces[2].vertex_indices).is_equal(before)
	assert_int(_cube.vertices.size()).is_equal(12)
	assert_bool(_sticks(_cube, copies)).is_false()
	for corner: int in 4:
		assert_vector(_cube.vertices[_cube.faces[6].vertex_indices[corner]]).is_equal(
				_cube.vertices[before[corner]])


func test_nothing_valid_does_nothing() -> void:
	DetachFacesOperation.apply(_cube, [-1, 6])
	assert_int(_cube.vertices.size()).is_equal(8)
	assert_int(_cube.faces[0].part).is_equal(0)

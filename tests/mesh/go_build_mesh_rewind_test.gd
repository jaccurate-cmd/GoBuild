## GdUnit4 tests for [method GoBuildMesh.rewind].
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PLANE_SCRIPT := preload("res://addons/go_build/mesh/generators/plane_generator.gd")
const _EXTRUDE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/extrude_operation.gd")


func test_rewind_gives_the_same_mesh_as_restore_snapshot_each_time() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	mesh.hard_edge_pairs = [Vector2i(0, 1)] as Array[Vector2i]
	mesh.vertex_colors.fill(Color.RED)
	mesh.rebuild_edges()
	var snapshot: Dictionary = mesh.take_snapshot()
	var expected: Array = _all_of(mesh)
	for faces: Array[int] in [[0], [1, 2], [3]] as Array[Array]:
		mesh.rewind(snapshot)
		assert_array(_all_of(mesh)).is_equal(expected)
		var other: GoBuildMesh = mesh.copy()
		ExtrudeOperation.apply(mesh, faces, 1.0)
		ExtrudeOperation.apply(other, faces, 1.0)
		assert_array(_all_of(mesh)).is_equal(_all_of(other))
		mesh.bake()
	mesh.rewind(PlaneGenerator.generate(1.0, 1.0).take_snapshot())
	assert_int(mesh.edges.size()).is_equal(4)
	mesh.rewind(snapshot)
	mesh.end_rewinding()
	assert_array(_all_of(mesh)).is_equal(expected)


## The contents of [param mesh] and all that is derived from them, as plain values.
func _all_of(mesh: GoBuildMesh) -> Array:
	var all: Array = [mesh.vertices.duplicate(), mesh.vertex_colors.duplicate(),
			mesh.hard_edge_pairs.duplicate(), mesh.coincident_groups.duplicate()]
	for face: GoBuildFace in mesh.faces:
		all.append([face.vertex_indices.duplicate(), face.uvs.duplicate()])
	for ei: int in mesh.edges.size():
		var edge: GoBuildEdge = mesh.edges[ei]
		all.append([edge.vertex_a, edge.vertex_b, edge.face_indices.duplicate(), edge.is_hard,
				mesh.find_edge(edge.vertex_a, edge.vertex_b), mesh.topology.half_edge_of(ei)])
	for half: GoBuildHalfEdge in mesh.topology.half_edges:
		all.append([half.origin, half.twin, half.next, half.face])
	for fi: int in mesh.faces.size():
		all.append(mesh.edges_of_face(fi))
	return all


func test_edges_wait_until_they_are_read_during_a_preview() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var snapshot: Dictionary = mesh.take_snapshot()
	mesh.rewind(snapshot)
	ExtrudeOperation.apply(mesh, [0] as Array[int], 1.0)
	assert_bool(mesh._is_due).is_true()
	var other: GoBuildMesh = mesh.copy()
	assert_int(mesh.edges.size()).is_equal(other.edges.size())
	assert_bool(mesh._is_due).is_false()
	mesh.rewind(snapshot)
	ExtrudeOperation.apply(mesh, [0] as Array[int], 1.0)
	mesh.end_rewinding()
	assert_bool(mesh._is_due).is_false()
	assert_array(_all_of(mesh)).is_equal(_all_of(other))
	ExtrudeOperation.apply(mesh, [1] as Array[int], 1.0)
	assert_bool(mesh._is_due).is_false()

## GdUnit4 tests for [method GoBuildMeshInstance.show_changes].
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _DRAWN_SCRIPT := preload("res://addons/go_build/mesh/go_build_drawn_faces.gd")
const _NODE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _EXTRUDE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/extrude_operation.gd")

var _node: GoBuildMeshInstance


func before_test() -> void:
	_node = auto_free(GoBuildMeshInstance.new())
	_node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0, 3)


func after_test() -> void:
	_node = null


## Show the mesh after each of [param changes], and compare with drawing all of it.
func _check(changes: Array[Callable]) -> void:
	_node.begin_preview()
	for change: Callable in changes:
		change.call(_node.go_build_mesh)
		_node.show_changes()
		var whole: GoBuildMesh = _node.go_build_mesh.copy()
		_node.apply_auto_uv_to(whole)
		var expected: ArrayMesh = whole.bake()
		assert_int(_node.mesh.get_surface_count()).is_equal(expected.get_surface_count())
		for surface: int in expected.get_surface_count():
			assert_array(_node.mesh.surface_get_arrays(surface)) \
					.is_equal(expected.surface_get_arrays(surface))


func test_moving_a_corner_and_changing_faces() -> void:
	_check([
		func(_mesh: GoBuildMesh) -> void: pass,
		func(mesh: GoBuildMesh) -> void: mesh.vertices[0] += Vector3(0.3, 0.2, 0.1),
		func(mesh: GoBuildMesh) -> void: mesh.faces[3].material_index = 1,
		func(mesh: GoBuildMesh) -> void: mesh.faces[4].hidden = true,
		func(mesh: GoBuildMesh) -> void:
			mesh.faces[5].uv_projection_mode = GoBuildFace.UvMode.CUSTOM
			mesh.faces[5].uvs[1] = Vector2(7, 7),
		func(mesh: GoBuildMesh) -> void: mesh.vertex_colors.fill(Color.RED),
		func(mesh: GoBuildMesh) -> void: mesh.vertex_colors[2] = Color.BLUE,
		func(mesh: GoBuildMesh) -> void:
			mesh.faces.remove_at(1)
			mesh.rebuild_edges(),
	] as Array[Callable])


func test_smooth_faces_follow_their_neighbours() -> void:
	for face: GoBuildFace in _node.go_build_mesh.faces:
		face.smooth_group = 1
	_check([
		func(_mesh: GoBuildMesh) -> void: pass,
		func(mesh: GoBuildMesh) -> void: mesh.vertices[5] += Vector3(0.1, 0.4, 0.3),
		func(mesh: GoBuildMesh) -> void: mesh.faces[2].smooth_group = 0,
		func(mesh: GoBuildMesh) -> void:
			for ei: int in mesh.edges_of_face(4):
				var edge: GoBuildEdge = mesh.edges[ei]
				mesh.hard_edge_pairs.append(Vector2i(
						mini(edge.vertex_a, edge.vertex_b), maxi(edge.vertex_a, edge.vertex_b)))
			mesh.rebuild_edges(),
		func(mesh: GoBuildMesh) -> void: mesh.vertices[6] += Vector3(0.2, 0.0, 0.3),
		func(mesh: GoBuildMesh) -> void:
			mesh.faces.remove_at(1)
			mesh.rebuild_edges(),
	] as Array[Callable])


func test_only_smooth_faces_beside_a_turned_one_are_drawn_again() -> void:
	for face: GoBuildFace in _node.go_build_mesh.faces:
		face.smooth_group = 1
	_node.begin_preview()
	_node.show_changes()
	var before: Array[PackedVector3Array] = \
			_node._drawn_faces.smooth_normals.by_face.duplicate()
	var corner: int = _node.go_build_mesh.faces[0].vertex_indices[0]
	_node.go_build_mesh.vertices[corner] += Vector3(0.1, 0.4, 0.3)
	_node.show_changes()
	var after: Array[PackedVector3Array] = _node._drawn_faces.smooth_normals.by_face
	var changed: int = 0
	for fi: int in after.size():
		changed += int(after[fi] != before[fi])
	assert_int(changed).is_between(1, after.size() - 1)


func test_other_projection_projects_all_faces_again() -> void:
	_check([
		func(_mesh: GoBuildMesh) -> void: pass,
		func(_mesh: GoBuildMesh) -> void: _node.auto_uv_scale = 2.0,
		func(_mesh: GoBuildMesh) -> void: _node.auto_uv_mode = GoBuildFace.UvMode.CYLINDRICAL,
		func(_mesh: GoBuildMesh) -> void: _node.position.y = 3.0,
	] as Array[Callable])


func test_operation_repeated_from_the_start() -> void:
	var snapshot: Dictionary = _node.begin_edit()
	var changes: Array[Callable] = []
	for distance: float in [0.5, 1.0, 0.25]:
		changes.append(func(mesh: GoBuildMesh) -> void:
				mesh.rewind(snapshot)
				ExtrudeOperation.apply(mesh, [0, 1, 3] as Array[int], distance))
	_check(changes)
	_node.end_preview()
	assert_object(_node._drawn_faces).is_null()

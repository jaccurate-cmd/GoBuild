## GdUnit4 tests for [FaceFlattener], and for giving connected faces one hotspot.
@tool
extends GdUnitTestSuite

const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _CYLINDER_SCRIPT := preload("res://addons/go_build/mesh/generators/cylinder_generator.gd")
const _SPHERE_SCRIPT := preload("res://addons/go_build/mesh/generators/sphere_generator.gd")
const _TORUS_SCRIPT := preload("res://addons/go_build/mesh/generators/torus_generator.gd")
const _FLAT_SCRIPT := preload("res://addons/go_build/uv/face_flattener.gd")
const _WALL_SCRIPT := preload("res://addons/go_build/mesh/generators/wall_generator.gd")
const _TRIANGULATE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/triangulate_operation.gd")
const _HOTSPOT_SCRIPT := preload("res://addons/go_build/uv/hotspot_mapping.gd")


func _flatten(mesh: GoBuildMesh, straighten := false, transform := Transform3D.IDENTITY,
		connected := true) -> Array[Dictionary]:
	var faces: Array[int] = []
	faces.assign(range(mesh.faces.size()))
	return FaceFlattener.new(mesh, faces, transform).flatten(connected, straighten)


func _smooth(mesh: GoBuildMesh) -> GoBuildMesh:
	for face: GoBuildFace in mesh.faces:
		face.smooth_group = 1
	return mesh


func _bounds(shape: Dictionary) -> Rect2:
	var result := Rect2(shape.values()[0][0], Vector2.ZERO)
	for points: PackedVector2Array in shape.values():
		for point: Vector2 in points:
			result = result.expand(point)
	return result


## A mesh from faces that share [param corners], seen from +Z.
func _mesh(corners: Array[Vector3], faces: Array) -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices.assign(corners)
	for ring: Array in faces:
		var face := GoBuildFace.new()
		face.vertex_indices.assign(ring)
		face.uvs.resize(ring.size())
		mesh.faces.append(face)
	mesh.rebuild_edges()
	for face: GoBuildFace in mesh.faces:
		assert_float(mesh.compute_face_normal(face).z).is_greater(0.0)
	return mesh


func test_a_pipe_unrolls_into_one_rectangle() -> void:
	var mesh := _smooth(CylinderGenerator.generate(1.0, 3.0, 16, false, false))
	var around: float = 16 * 2 * sin(PI / 16)
	for transform: Transform3D in [Transform3D.IDENTITY,
			Transform3D(Basis.from_scale(Vector3(1, 1, -1)), Vector3.ONE)]:
		var shapes := _flatten(mesh, false, transform)
		assert_int(shapes.size()).is_equal(1)
		assert_vector(_bounds(shapes[0]).size).is_equal_approx(
				Vector2(around, 3.0), Vector2(0.001, 0.001))


func test_flat_shaded_and_hard_edges_keep_faces_apart() -> void:
	var mesh := CylinderGenerator.generate(1.0, 3.0, 8, false, false)
	assert_int(_flatten(mesh).size()).is_equal(8)
	_smooth(mesh)
	assert_int(_flatten(mesh, false, Transform3D.IDENTITY, false).size()).is_equal(8)
	for edge: GoBuildEdge in mesh.edges:
		if edge.face_indices.has(0) and edge.face_indices.size() == 2:
			mesh.hard_edge_pairs.append(Vector2i(
					mini(edge.vertex_a, edge.vertex_b), maxi(edge.vertex_a, edge.vertex_b)))
	assert_int(_flatten(mesh).size()).is_equal(2)


func test_shapes_that_cannot_be_laid_out_fall_back_to_their_faces() -> void:
	assert_int(_flatten(_smooth(CubeGenerator.generate(1, 1, 1)), true).size()).is_equal(6)
	var ball := _smooth(SphereGenerator.generate(1.0, 8, 16))
	assert_int(_flatten(ball).size()).is_equal(ball.faces.size())


func test_a_ring_is_straightened_and_cut_along_a_line() -> void:
	var mesh := _smooth(TorusGenerator.generate(3.0, 0.5, 12, 8))
	var shapes := _flatten(mesh, true)
	assert_int(shapes.size()).is_equal(1)
	var area: float = 0.0
	for points: PackedVector2Array in shapes[0].values():
		area += absf((points[1] - points[0]).cross(points[3] - points[0]))
	# No gaps, so the cut is straight in both directions.
	assert_float(area).is_equal_approx(_bounds(shapes[0]).get_area(), 0.01)


func test_a_wall_in_pieces_is_one_flat_shape_even_with_a_corner_on_an_edge() -> void:
	#  3 --- 4 ------- 5
	#  |     6         |
	#  0 --- 1 ------- 2
	var mesh := _mesh([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(3, 0, 0), Vector3(0, 2, 0),
			Vector3(1, 2, 0), Vector3(3, 2, 0), Vector3(1, 1, 0)],
			[[3, 4, 6, 1, 0], [4, 5, 2, 1, 6]].map(
					func(ring: Array) -> Array: ring.reverse(); return ring))
	for straighten: bool in [false, true]:
		var shapes := _flatten(mesh, straighten)
		assert_int(shapes.size()).is_equal(1)
		assert_vector(_bounds(shapes[0]).size).is_equal_approx(
				Vector2(3, 2), Vector2(0.001, 0.001))


func test_a_flat_arch_becomes_a_strip_only_when_straightened() -> void:
	var corners: Array[Vector3] = []
	var faces: Array = []
	for i: int in 9:
		var out := Vector3(cos(PI * i / 8), sin(PI * i / 8), 0)
		corners.append_array([out * 2.0, out * 3.0])
		if i > 0:
			faces.append([i * 2 - 2, i * 2 - 1, i * 2 + 1, i * 2])
	var mesh := _mesh(corners, faces)
	assert_vector(_bounds(_flatten(mesh)[0]).size).is_equal_approx(
			Vector2(6, 3), Vector2(0.2, 0.2))
	var strip: Vector2 = _bounds(_flatten(mesh, true)[0]).size
	assert_float(minf(strip.x, strip.y)).is_equal_approx(1.0, 0.001)
	assert_float(maxf(strip.x, strip.y)).is_equal_approx(8 * 5 * sin(PI / 16), 0.001)


func test_connected_faces_share_one_hotspot_without_a_break() -> void:
	var mesh := _smooth(CylinderGenerator.generate(1.0, 3.0, 8, false, false))
	var layout := GoBuildHotspotLayout.new()
	var part := GoBuildHotspotRect.new()
	part.area = Rect2i(256, 0, 512, 1024)
	layout.parts = [part] as Array[GoBuildHotspotRect]
	var material := StandardMaterial3D.new()
	material.set_meta(HotspotMapping.LAYOUT_META, layout)
	mesh.material_slots = [material]
	var faces: Array[int] = []
	faces.assign(range(8))
	HotspotMapping.apply(mesh, faces, Transform3D.IDENTITY, HotspotMapping.Option.CONNECT, 1)
	var width: float = 0.0
	for face: GoBuildFace in mesh.faces:
		var xs: Array = face.uvs.map(func(uv: Vector2) -> float: return uv.x)
		assert_float(xs.max() - xs.min()).is_equal_approx(0.5 / 8, 0.001)
		assert_float(xs.min()).is_greater_equal(0.2499)
		width = maxf(width, xs.max())
	assert_float(width).is_equal_approx(0.75, 0.001)


func test_flat_areas_of_a_smooth_box_stay_whole() -> void:
	var mesh := CubeGenerator.generate(1, 1, 1, 1)
	var shapes := _flatten(_smooth(mesh), true)
	assert_int(shapes.size()).is_equal(6)
	for shape: Dictionary in shapes:
		assert_int(shape.size()).is_equal(mesh.faces.size() / 6)


func test_a_bent_ring_keeps_its_size_unless_it_is_straightened() -> void:
	var mesh := _smooth(TorusGenerator.generate(3.0, 0.5, 12, 8))
	assert_int(_flatten(mesh, false).size()).is_equal(mesh.faces.size())


func test_a_wall_stays_upright_when_the_top_comes_first() -> void:
	# A top that bends down into a wall, with the rows of the wall along X.
	var corners: Array[Vector3] = []
	for x: float in [0.0, 5.0]:
		for at: Vector2 in [Vector2(3, 0), Vector2(3, 1), Vector2(2.5, 1.5), Vector2(0, 1.5)]:
			corners.append(Vector3(x, at.x, at.y))
	var mesh := GoBuildMesh.new()
	mesh.vertices.assign(corners)
	for i: int in 3:
		var face := GoBuildFace.new()
		face.vertex_indices.assign([i, i + 1, i + 5, i + 4])
		face.uvs.resize(4)
		mesh.faces.append(face)
	mesh.rebuild_edges()
	var shapes := _flatten(_smooth(mesh), true)
	assert_int(shapes.size()).is_equal(1)
	assert_float(_bounds(shapes[0]).size.x).is_equal_approx(5.0, 0.001)


func test_a_triangulated_pipe_is_cut_along_a_bend() -> void:
	var mesh := CylinderGenerator.generate(1.0, 3.0, 7, false, false)
	var faces: Array[int] = []
	faces.assign(range(mesh.faces.size()))
	TriangulateOperation.apply(mesh, faces)
	mesh.rebuild_edges()
	var shapes := _flatten(_smooth(mesh))
	assert_int(shapes.size()).is_equal(1)
	assert_vector(_bounds(shapes[0]).size).is_equal_approx(
			Vector2(7 * 2 * sin(PI / 7), 3.0), Vector2(0.001, 0.001))


func test_turns_of_a_spiral_do_not_lie_on_each_other() -> void:
	var points := PackedVector3Array()
	for i: int in 61:
		points.append(Vector3(cos(TAU * i / 24) * 2.0, i * 0.15, sin(TAU * i / 24) * 2.0))
	var mesh := WallGenerator.generate([points], 1.0, 3.0)
	var top: Array[int] = []
	for fi: int in mesh.faces.size():
		mesh.faces[fi].smooth_group = 1
		if mesh.compute_face_normal(mesh.faces[fi]).y > 0.5:
			top.append(fi)
	for straighten: bool in [false, true]:
		for shape: Dictionary in FaceFlattener.new(
				mesh, top, Transform3D.IDENTITY).flatten(true, straighten):
			assert_bool(FaceFlattener._overlaps(shape.values())).is_false()
			if straighten:
				assert_float(_bounds(shape).size.length()).is_greater(20.0)

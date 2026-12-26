## GdUnit4 tests for [BooleanOperation].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT      := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT      := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT      := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _CYLINDER_SCRIPT  := preload(
		"res://addons/go_build/mesh/generators/cylinder_generator.gd")
const _SPHERE_SCRIPT    := preload(
		"res://addons/go_build/mesh/generators/sphere_generator.gd")
const _TORUS_SCRIPT     := preload(
		"res://addons/go_build/mesh/generators/torus_generator.gd")
const _STAIRCASE_SCRIPT := preload(
		"res://addons/go_build/mesh/generators/staircase_generator.gd")
const _BOOLEAN_SCRIPT   := preload(
		"res://addons/go_build/mesh/operations/boolean_operation.gd")

const _UNION     := BooleanOperation.Mode.UNION
const _SUBTRACT  := BooleanOperation.Mode.SUBTRACT
const _INTERSECT := BooleanOperation.Mode.INTERSECT


func _box() -> GoBuildMesh:
	return CubeGenerator.generate(2.0, 2.0, 2.0)


func _combined(
		a: GoBuildMesh, b: GoBuildMesh, transform: Transform3D,
		mode: BooleanOperation.Mode) -> GoBuildMesh:
	var mesh: GoBuildMesh = a.copy()
	BooleanOperation.apply(mesh, b, transform, mode)
	return mesh


func _at(x: float, y: float = 0.0, z: float = 0.0) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, y, z))


## Positive when the faces point outward.
func _volume(mesh: GoBuildMesh) -> float:
	var volume: float = 0.0
	for fi: int in mesh.faces.size():
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for tri: Array in mesh.face_triangles(fi):
			volume -= mesh.vertices[ring[tri[0]]].dot(
					mesh.vertices[ring[tri[1]]].cross(mesh.vertices[ring[tri[2]]])) / 6.0
	return volume


func _check(mesh: GoBuildMesh, volume: float, faces: int = -1) -> void:
	assert_bool(mesh.is_closed()).is_true()
	assert_float(_volume(mesh)).is_equal_approx(volume, 0.002)
	if faces != -1:
		assert_int(mesh.faces.size()).is_equal(faces)


func test_boxes_with_faces_on_the_same_planes() -> void:
	_check(_combined(_box(), _box(), _at(1.0), _UNION), 12.0)
	_check(_combined(_box(), _box(), _at(1.0), _SUBTRACT), 4.0, 6)
	_check(_combined(_box(), _box(), _at(1.0), _INTERSECT), 4.0, 6)


func test_boxes_that_touch() -> void:
	_check(_combined(_box(), _box(), _at(2.0), _UNION), 16.0, 10)
	_check(_combined(_box(), _box(), _at(2.0), _SUBTRACT), 8.0, 6)
	assert_int(_combined(_box(), _box(), _at(2.0), _INTERSECT).faces.size()).is_equal(0)


func test_boxes_in_the_same_place() -> void:
	_check(_combined(_box(), _box(), _at(0.0), _UNION), 8.0, 6)
	assert_int(_combined(_box(), _box(), _at(0.0), _SUBTRACT).faces.size()).is_equal(0)
	_check(_combined(_box(), _box(), _at(0.0), _INTERSECT), 8.0, 6)


func test_boxes_that_do_not_meet() -> void:
	_check(_combined(_box(), _box(), _at(5.0), _UNION), 16.0, 12)
	_check(_combined(_box(), _box(), _at(5.0), _SUBTRACT), 8.0, 6)
	assert_int(_combined(_box(), _box(), _at(5.0), _INTERSECT).faces.size()).is_equal(0)


func test_box_inside_another_makes_a_hollow() -> void:
	var small := Transform3D(Basis.from_scale(Vector3.ONE * 0.5), Vector3.ZERO)
	_check(_combined(_box(), _box(), small, _UNION), 8.0, 6)
	_check(_combined(_box(), _box(), small, _SUBTRACT), 7.0, 12)
	_check(_combined(_box(), _box(), small, _INTERSECT), 1.0, 6)


func test_hole_through_a_box() -> void:
	var post := Transform3D(Basis.from_scale(Vector3(0.5, 2.0, 0.5)), Vector3.ZERO)
	_check(_combined(_box(), _box(), post, _SUBTRACT), 6.0)


func test_every_pair_of_shapes_adds_up() -> void:
	var shapes: Array[GoBuildMesh] = [
			_box(), CylinderGenerator.generate(1.0, 2.0, 12),
			SphereGenerator.generate(1.1, 6, 12), TorusGenerator.generate(1.0, 0.4, 12, 6),
			StaircaseGenerator.generate(4, 2.0, 0.5, 0.5)]
	var placements: Array[Transform3D] = [
			_at(0.5, 0.5),
			Transform3D(Basis.from_euler(Vector3(0.4, 0.7, 0.2)), Vector3(0.6, 0.5, 0.3)),
			Transform3D(Basis.from_scale(Vector3(-1.0, 0.5, 1.5)), Vector3(0.2, 0.3, 0.1))]
	for a: GoBuildMesh in shapes:
		for b: GoBuildMesh in shapes:
			for transform: Transform3D in placements:
				var common: GoBuildMesh = _combined(a, b, transform, _INTERSECT)
				var both: float = _volume(common)
				var second: float = _volume(b) * absf(transform.basis.determinant())
				_check(common, both)
				_check(_combined(a, b, transform, _UNION), _volume(a) + second - both)
				_check(_combined(a, b, transform, _SUBTRACT), _volume(a) - both)


func test_faces_that_are_not_reached_stay_whole() -> void:
	var mesh: GoBuildMesh = _combined(
			SphereGenerator.generate(1.0, 8, 16), _box(), _at(0.0, 1.5), _SUBTRACT)
	var quads: int = 0
	for face: GoBuildFace in mesh.faces:
		quads += int(face.vertex_indices.size() == 4)
	assert_bool(mesh.is_closed()).is_true()
	assert_int(quads).is_greater_equal(48)


func test_pieces_keep_their_texture_and_material() -> void:
	var a: GoBuildMesh = _box()
	var b: GoBuildMesh = _box()
	var red := StandardMaterial3D.new()
	var blue := StandardMaterial3D.new()
	a.material_slots.assign([red])
	b.material_slots.assign([blue])
	for mesh: GoBuildMesh in [a, b]:
		for face: GoBuildFace in mesh.faces:
			for corner: int in face.vertex_indices.size():
				var at: Vector3 = mesh.vertices[face.vertex_indices[corner]]
				face.uvs[corner] = Vector2(at.x + at.y * 2.0, at.z - at.y)
	var result: GoBuildMesh = _combined(a, b, _at(1.0, 1.0, 1.0), _SUBTRACT)
	var from_b: int = 0
	for face: GoBuildFace in result.faces:
		var is_b: bool = result.material_slots[face.material_index] == blue
		from_b += int(is_b)
		assert_int(face.uvs.size()).is_equal(face.vertex_indices.size())
		for corner: int in face.vertex_indices.size():
			var at: Vector3 = result.vertices[face.vertex_indices[corner]]
			if is_b:
				at -= Vector3.ONE
			assert_vector(face.uvs[corner]).is_equal_approx(
					Vector2(at.x + at.y * 2.0, at.z - at.y), Vector2.ONE * 1e-3)
	assert_int(from_b).is_equal(3)


func test_the_other_mesh_is_left_alone() -> void:
	var other: GoBuildMesh = _box()
	var before: Array[Vector3] = other.vertices.duplicate()
	_combined(_box(), other, _at(1.0, 1.0, 1.0), _SUBTRACT)
	assert_array(other.vertices).is_equal(before)
	assert_int(other.faces.size()).is_equal(6)

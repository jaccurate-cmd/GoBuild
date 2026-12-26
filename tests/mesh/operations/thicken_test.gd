## GdUnit4 tests for [ThickenOperation].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PLANE_SCRIPT := preload("res://addons/go_build/mesh/generators/plane_generator.gd")
const _DELETE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/delete_operation.gd")
const _DETACH_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/detach_faces_operation.gd")
const _THICKEN_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/thicken_operation.gd")


## Volume enclosed by the rendered triangles, which Godot winds clockwise.
func _volume(mesh: GoBuildMesh) -> float:
	var volume: float = 0.0
	for fi: int in mesh.faces.size():
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for tri: Array in mesh.face_triangles(fi):
			volume -= mesh.vertices[ring[tri[0]]].dot(mesh.vertices[ring[tri[1]]].cross(
					mesh.vertices[ring[tri[2]]])) / 6.0
	return volume


func _all(mesh: GoBuildMesh) -> Array[int]:
	var result: Array[int] = []
	result.assign(range(mesh.faces.size()))
	return result


func test_sheet_becomes_solid_behind_it() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(4.0, 2.0, 1, 1)
	mesh.faces[0].uv_projection_mode = GoBuildFace.UvMode.AXES
	ThickenOperation.apply(mesh, _all(mesh), 0.5)
	assert_bool(mesh.is_closed()).is_true()
	assert_bool(mesh.is_manifold()).is_true()
	assert_int(mesh.faces.size()).is_equal(4 + 4 + 8)  # front, back, sides
	assert_float(_volume(mesh)).is_equal_approx(4.0, 1e-4)
	assert_float(mesh.compute_aabb().end.y).is_equal_approx(0.0, 1e-5)
	assert_float(mesh.compute_aabb().position.y).is_equal_approx(-0.5, 1e-5)
	assert_int(mesh.faces[4].uv_projection_mode).is_equal(GoBuildFace.UvMode.NONE)


func test_bent_sheet_keeps_its_thickness() -> void:
	# An open box: walls 0.25 thick, grown inwards.
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	DeleteOperation.apply_faces(mesh, [0])
	ThickenOperation.apply(mesh, _all(mesh), 0.25)
	assert_bool(mesh.is_closed()).is_true()
	assert_float(_volume(mesh)).is_equal_approx(8.0 - 1.5 * 1.5 * 1.75, 1e-4)


func test_only_sheets_are_thickened() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	assert_array(ThickenOperation.sheet_faces(mesh, [0])).is_empty()
	assert_array(ThickenOperation.sheet_faces(mesh, _all(mesh))).is_empty()
	ThickenOperation.apply(mesh, [0], 0.5)
	assert_int(mesh.faces.size()).is_equal(6)
	DetachFacesOperation.apply(mesh, [0])
	assert_array(ThickenOperation.sheet_faces(mesh, [0, 1])).is_equal([0])
	ThickenOperation.apply(mesh, [0, 1], 0.5)
	assert_int(mesh.faces.size()).is_equal(6 + 5)


func test_rim_is_not_rounded_off() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(2.0, 2.0, 1, 1)
	mesh.faces[0].smooth_group = 1
	ThickenOperation.apply(mesh, [0], 0.5)
	for normal: Vector3 in mesh.bake().surface_get_arrays(0)[Mesh.ARRAY_NORMAL]:
		assert_float(maxf(maxf(absf(normal.x), absf(normal.y)), absf(normal.z))) \
				.is_equal_approx(1.0, 1e-3)

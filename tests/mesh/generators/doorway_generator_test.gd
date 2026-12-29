## GdUnit4 tests for [DoorwayGenerator] and drawing one.
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _DOORWAY_SCRIPT := preload("res://addons/go_build/mesh/generators/doorway_generator.gd")
const _CATALOG_SCRIPT := preload(
		"res://addons/go_build/mesh/generators/shape_creation_catalog.gd")
const _MAPPING_SCRIPT := preload(
		"res://addons/go_build/mesh/generators/shape_param_mapping.gd")


## Checks that the wall is solid, and that only [param opening], in square metres, is missing
## from [param size].
func _check(mesh: GoBuildMesh, size: Vector3, opening: float) -> void:
	assert_bool(mesh.is_closed()).is_true()
	assert_that(mesh.compute_aabb().is_equal_approx(
			AABB(Vector3(-size.x / 2.0, 0, -size.z / 2.0), size))).is_true()
	var volume: float = 0.0
	for fi: int in mesh.faces.size():
		var face: GoBuildFace = mesh.faces[fi]
		assert_int(face.uvs.size()).is_equal(face.vertex_indices.size())
		assert_float(mesh.compute_face_area(face)).is_greater(1e-6)
		for tri: Array in mesh.face_triangles(fi):
			volume -= mesh.vertices[face.vertex_indices[tri[0]]].dot(
					mesh.vertices[face.vertex_indices[tri[1]]].cross(
					mesh.vertices[face.vertex_indices[tri[2]]])) / 6.0
	var thickness: float = minf(size.x, size.z)
	assert_float(volume).is_equal_approx(
			size.x * size.y * size.z - opening * thickness, 1e-3)


## Whether nothing is in the way along [param axis] at [param point].
func _is_open(mesh: GoBuildMesh, point: Vector3, axis: Vector3) -> bool:
	for fi: int in mesh.faces.size():
		for tri: Array in mesh.face_triangles(fi):
			var corners: Array[int] = mesh.faces[fi].vertex_indices
			if Geometry3D.segment_intersects_triangle(point - axis * 50.0, point + axis * 50.0,
					mesh.vertices[corners[tri[0]]], mesh.vertices[corners[tri[1]]],
					mesh.vertices[corners[tri[2]]]) != null:
				return false
	return true


func test_a_door_goes_down_to_the_floor() -> void:
	var mesh: GoBuildMesh = DoorwayGenerator.generate()
	_check(mesh, Vector3(3, 3, 0.2), 1.6 * 2.2)
	assert_bool(_is_open(mesh, Vector3(0.79, 0.01, 0), Vector3.BACK)).is_true()
	assert_bool(_is_open(mesh, Vector3(0.79, 2.19, 0), Vector3.BACK)).is_true()
	assert_bool(_is_open(mesh, Vector3(0.81, 1.0, 0), Vector3.BACK)).is_false()
	assert_bool(_is_open(mesh, Vector3(0.1, 2.21, 0), Vector3.BACK)).is_false()


func test_a_sill_makes_a_window() -> void:
	var mesh: GoBuildMesh = DoorwayGenerator.generate(4.0, 3.0, 0.3, 1.2, 1.0, 0.9)
	_check(mesh, Vector3(4, 3, 0.3), 1.2)
	assert_bool(_is_open(mesh, Vector3(0.1, 0.89, 0), Vector3.BACK)).is_false()
	assert_bool(_is_open(mesh, Vector3(0.1, 1.89, 0), Vector3.BACK)).is_true()
	assert_bool(_is_open(mesh, Vector3(0.1, 1.91, 0), Vector3.BACK)).is_false()


func test_an_arch_rounds_the_top() -> void:
	for sill: float in [0.0, 0.5]:
		for segments: int in [2, 5, 8, 32]:
			var mesh: GoBuildMesh = DoorwayGenerator.generate(
					3.0, 3.0, 0.2, 1.6, 2.2, sill, 0.8, segments)
			# Half of a regular polygon with twice as many sides.
			var top: float = segments * 0.5 * 0.8 * 0.8 * sin(PI / segments)
			_check(mesh, Vector3(3, 3, 0.2), 1.6 * 1.4 + top)


func test_the_inside_of_an_arch_is_smooth_and_the_front_is_flat() -> void:
	var mesh: GoBuildMesh = DoorwayGenerator.generate(3.0, 3.0, 0.2, 1.6, 2.2, 0.0, 0.8, 8)
	var groups: Dictionary = {}   # smooth group → whether its faces look forward or back
	for face: GoBuildFace in mesh.faces:
		var is_front: bool = absf(mesh.compute_face_normal(face).z) > 0.5
		if face.smooth_group != 0:
			assert_bool(groups.get_or_add(face.smooth_group, is_front)).is_equal(is_front)
		elif not is_front:
			assert_float(mesh.compute_face_normal(face).abs().max_axis_index()).is_not_equal(2)
	assert_bool(groups.values().has(false)).is_true()


func test_the_opening_goes_through_the_thinner_side() -> void:
	var mesh: GoBuildMesh = DoorwayGenerator.generate(0.2, 3.0, 5.0)
	_check(mesh, Vector3(0.2, 3, 5), 1.6 * 2.2)
	assert_bool(_is_open(mesh, Vector3(0, 1, 0.1), Vector3.RIGHT)).is_true()


func test_an_opening_that_does_not_fit_is_made_smaller() -> void:
	for size: Vector3 in [Vector3(1, 1, 0.2), Vector3(0.01, 0.01, 0.01), Vector3(1, 0.01, 1)]:
		for sill: float in [0.0, 0.005, 0.9, 50.0]:
			for arch: float in [0.0, 0.3, 50.0]:
				var mesh: GoBuildMesh = DoorwayGenerator.generate(
						size.x, size.y, size.z, 40.0, 40.0, sill, arch, 6)
				if size.x < 0.05 or size.y < 0.05:
					assert_int(mesh.faces.size()).is_greater(0)
					continue
				assert_bool(mesh.is_closed()).is_true()
				assert_that(mesh.compute_aabb().is_equal_approx(AABB(
						Vector3(-size.x / 2.0, 0, -size.z / 2.0), size))).is_true()


func test_the_texture_runs_on_across_the_front() -> void:
	var mesh: GoBuildMesh = DoorwayGenerator.generate(3.0, 3.0, 0.2, 1.6, 2.2, 0.0, 0.8)
	var seen: Dictionary = {}   # vertex → texture position
	for face: GoBuildFace in mesh.faces:
		if mesh.compute_face_normal(face).z < 0.5:
			continue
		for k: int in face.uvs.size():
			var uv: Vector2 = seen.get_or_add(face.vertex_indices[k], face.uvs[k])
			assert_float(uv.distance_to(face.uvs[k])).is_less(1e-3)


func test_drawing_uses_the_size_and_the_settings() -> void:
	assert_bool(ShapeCreationCatalog.all_shapes().has("Doorway")).is_true()
	var settings: Dictionary = ShapeCreationCatalog.default_non_drawable_params("Doorway")
	for spec: Dictionary in ShapeCreationCatalog.non_drawable_param_specs("Doorway"):
		assert_bool(settings.has(spec["key"])).is_true()
	settings["sill_height"] = 1.0
	settings["door_height"] = 1.0
	var mesh: GoBuildMesh = ShapeCreationCatalog.build_mesh("Doorway",
			ShapeParamMapping.build_params("Doorway", 4.0, 0.5, 2.5, settings))
	_check(mesh, Vector3(4, 2.5, 0.5), 1.6)
	_check(ShapeCreationCatalog.build_mesh("Doorway",
			ShapeCreationCatalog.default_params("Doorway")), Vector3(3, 3, 0.2), 1.6 * 2.2)

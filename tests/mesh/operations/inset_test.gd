## GdUnit4 tests for [InsetOperation], and for dragging one.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PLANE_SCRIPT := preload("res://addons/go_build/mesh/generators/plane_generator.gd")
const _INSET_SCRIPT := preload("res://addons/go_build/mesh/operations/inset_operation.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _CONTROLLER_SCRIPT := preload("res://addons/go_build/core/go_build_drag_controller.gd")


## One face that looks up, with its corners at [param points] (x and z).
func _polygon(points: Array[Vector2]) -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	var face := GoBuildFace.new()
	for i: int in points.size():
		mesh.vertices.append(Vector3(points[i].x, 0.0, points[i].y))
		face.vertex_indices.append(i)
		face.uvs.append(points[i])
	mesh.faces.append(face)
	if mesh.compute_face_normal(face).y < 0.0:
		face.vertex_indices.reverse()
		face.uvs.reverse()
	mesh.rebuild_edges()
	return mesh


func _all(mesh: GoBuildMesh) -> Array[int]:
	var result: Array[int] = []
	result.assign(range(mesh.faces.size()))
	return result


func _corners(mesh: GoBuildMesh, fi: int, transform := Transform3D.IDENTITY) -> PackedVector3Array:
	var points := PackedVector3Array()
	for vi: int in mesh.faces[fi].vertex_indices:
		points.append(transform * mesh.vertices[vi])
	return points


func _size(points: PackedVector3Array) -> Vector3:
	var box := AABB(points[0], Vector3.ZERO)
	for point: Vector3 in points:
		box = box.expand(point)
	return box.size


func _area(mesh: GoBuildMesh) -> float:
	var area: float = 0.0
	for face: GoBuildFace in mesh.faces:
		area += mesh.compute_face_area(face)
	return area


## Whether a flat face has an edge that points the other way than it does in [param before],
## or that crosses another.
func _is_folded(before: GoBuildMesh, after: GoBuildMesh) -> bool:
	for fi: int in before.faces.size():
		var old: PackedVector3Array = _corners(before, fi)
		var new: PackedVector3Array = _corners(after, fi)
		var flat: Array = Array(new).map(func(p: Vector3) -> Vector2: return Vector2(p.x, p.z))
		for k: int in old.size():
			if (old[k] - old[k - 1]).dot(new[k] - new[k - 1]) < -1e-3:
				return true
			for other: int in range(k + 2, old.size() + mini(k - 1, 0)):
				if Geometry2D.segment_intersects_segment(
						flat[k - 1], flat[k], flat[other - 1], flat[other]) != null:
					return true
	return false


## The faces of a cube that look in [param directions].
func _facing(mesh: GoBuildMesh, directions: Array[Vector3]) -> Array[int]:
	return _all(mesh).filter(func(fi: int) -> bool:
			return directions.any(mesh.compute_face_normal(mesh.faces[fi]).is_equal_approx))


func test_the_border_is_even_on_a_long_face() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(10.0, 3.0)
	InsetOperation.apply(mesh, [0], 0.5)
	assert_int(mesh.faces.size()).is_equal(5)
	assert_int(mesh.vertices.size()).is_equal(8)
	assert_vector(_size(_corners(mesh, 0))).is_equal_approx(
			Vector3(9.0, 0.0, 2.0), Vector3.ONE * 1e-4)
	assert_float(_area(mesh)).is_equal_approx(30.0, 1e-3)


func test_faces_that_touch_get_one_border() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(4.0, 2.0, 1, 0)
	assert_int(mesh.faces.size()).is_equal(2)
	InsetOperation.apply(mesh, [0, 1], 0.25)
	assert_int(mesh.faces.size()).is_equal(2 + 6)
	assert_vector(_size(_corners(mesh, 0) + _corners(mesh, 1))).is_equal_approx(
			Vector3(3.5, 0.0, 1.5), Vector3.ONE * 1e-4)
	assert_float(_area(mesh)).is_equal_approx(8.0, 1e-3)
	assert_bool(mesh.is_manifold()).is_true()


func test_separate_faces_each_get_a_border() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(4.0, 2.0, 1, 0)
	assert_float(InsetOperation.max_width(mesh, [0, 1], Transform3D.IDENTITY, true)) \
			.is_equal_approx(1.0, 0.002)
	InsetOperation.apply(mesh, [0, 1], 0.25, 1, Transform3D.IDENTITY, true)
	assert_int(mesh.faces.size()).is_equal(2 * (1 + 4 * 2))
	for fi: int in 2:
		assert_vector(_size(_corners(mesh, fi))).is_equal_approx(
				Vector3(1.5, 0.0, 1.5), Vector3.ONE * 1e-4)
	assert_float(_area(mesh)).is_equal_approx(8.0, 1e-3)
	assert_bool(mesh.is_manifold()).is_true()


func test_a_whole_box_can_be_inset_separately() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var closed: bool = mesh.is_closed()
	InsetOperation.apply(mesh, _all(mesh), 0.25, 0, Transform3D.IDENTITY, true)
	assert_int(mesh.faces.size()).is_equal(6 * 5)
	assert_float(_area(mesh)).is_equal_approx(24.0, 1e-3)
	assert_bool(mesh.is_closed()).is_equal(closed)
	for fi: int in 6:
		assert_float(mesh.compute_face_area(mesh.faces[fi])).is_equal_approx(2.25, 1e-3)


func test_a_border_around_a_corner_stays_on_both_walls() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	var faces: Array[int] = _facing(mesh, [Vector3.RIGHT, Vector3.BACK] as Array[Vector3])
	assert_int(faces.size()).is_equal(2)
	var joined: bool = mesh.is_closed()
	InsetOperation.apply(mesh, faces, 0.25)
	for vertex: Vector3 in mesh.vertices:
		assert_float(vertex.abs()[vertex.abs().max_axis_index()]).is_equal_approx(1.0, 1e-4)
	assert_float(_area(mesh)).is_equal_approx(24.0, 1e-3)
	assert_bool(mesh.is_closed()).is_equal(joined)
	if joined:
		assert_int(mesh.faces.size()).is_equal(6 + 6)
		assert_vector(_size(_corners(mesh, faces[0]) + _corners(mesh, faces[1]))) \
				.is_equal_approx(Vector3(1.75, 1.5, 1.75), Vector3.ONE * 1e-4)


func test_an_l_shape_is_even_around_its_inner_corner() -> void:
	var mesh: GoBuildMesh = _polygon([Vector2(0, 0), Vector2(4, 0), Vector2(4, 1),
			Vector2(1, 1), Vector2(1, 4), Vector2(0, 4)] as Array[Vector2])
	InsetOperation.apply(mesh, [0], 0.2)
	assert_float(_area(mesh)).is_equal_approx(7.0, 1e-3)
	var found: bool = false
	for point: Vector3 in _corners(mesh, 0):
		found = found or point.distance_to(Vector3(0.8, 0.0, 0.8)) < 1e-4
	assert_bool(found).is_true()
	assert_float(InsetOperation.max_width(mesh, [0])).is_equal_approx(0.3, 0.002)


func test_extra_rings_divide_the_border() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(4.0, 4.0)
	InsetOperation.apply(mesh, [0], 0.6, 2)
	assert_int(mesh.faces.size()).is_equal(1 + 4 * 3)
	assert_int(mesh.vertices.size()).is_equal(4 * 4)
	var reaches: Dictionary = {}
	for vertex: Vector3 in mesh.vertices:
		reaches[snappedf(absf(vertex.x), 0.01)] = true
	var sorted: Array = reaches.keys()
	sorted.sort()
	assert_str(str(sorted)).is_equal(str([1.4, 1.6, 1.8, 2.0]))
	assert_float(_area(mesh)).is_equal_approx(16.0, 1e-3)


func test_the_border_is_even_on_stretched_and_mirrored_nodes() -> void:
	for scale: Vector3 in [Vector3(3, 1, 0.5), Vector3(-2, 1, 1)]:
		var transform := Transform3D(Basis.from_euler(Vector3(0.3, 1, 0)) * Basis.from_scale(scale),
				Vector3(5, 1, 2))
		var mesh: GoBuildMesh = PlaneGenerator.generate(2.0, 4.0)
		var before: PackedVector3Array = _corners(mesh, 0, transform)
		assert_float(InsetOperation.max_width(mesh, [0], transform)).is_equal_approx(
				minf(absf(scale.x) * 2.0, scale.z * 4.0) / 2.0, 0.002)
		InsetOperation.apply(mesh, [0], 0.1, 0, transform)
		var after: PackedVector3Array = _corners(mesh, 0, transform)
		for i: int in 4:
			assert_float(before[i].distance_to(before[(i + 1) % 4])
					- after[i].distance_to(after[(i + 1) % 4])).is_equal_approx(0.2, 1e-3)


func test_the_texture_stays_still() -> void:
	for mode: GoBuildFace.UvMode in [GoBuildFace.UvMode.NONE, GoBuildFace.UvMode.AXES]:
		var mesh: GoBuildMesh = PlaneGenerator.generate(4.0, 2.0)
		TextureAxes.align_to_grid(mesh, [0], Transform3D.IDENTITY, 0.5)
		TextureAxes.rotate(mesh, [0], 30.0)
		var axes: GoBuildFace = mesh.faces[0].clone()
		mesh.faces[0].uv_projection_mode = mode
		mesh.faces[0].material_index = 2
		InsetOperation.apply(mesh, [0], 0.3, 1)
		for face: GoBuildFace in mesh.faces:
			assert_int(face.uv_projection_mode).is_equal(mode)
			assert_int(face.material_index).is_equal(2)
			for k: int in face.uvs.size():
				var at: Vector3 = mesh.vertices[face.vertex_indices[k]]
				assert_float(face.uvs[k].distance_to(Vector2(axes.uv_axis_u.dot(at),
						axes.uv_axis_v.dot(at)) + axes.uv_offset)).is_less(1e-3)


## Up to the widest border the faces keep their shape; wider, they would fold over.
func test_the_widest_border_does_not_fold() -> void:
	var shapes: Array[GoBuildMesh] = [
		PlaneGenerator.generate(10.0, 3.0), PlaneGenerator.generate(4.0, 4.0, 1, 1),
		PlaneGenerator.generate(4.0, 4.0, 3, 3),
		_polygon([Vector2(0, 0), Vector2(5, 0), Vector2(1, 3)] as Array[Vector2]),
		_polygon([Vector2(0, 0), Vector2(6, 0), Vector2(6, 4), Vector2(3, 1), Vector2(0, 4)]
				as Array[Vector2]),
	]
	var widths: Array[float] = [1.5, 2.0, 1.0, 0.0, 0.0]
	for i: int in shapes.size():
		var mesh: GoBuildMesh = shapes[i]
		var widest: float = InsetOperation.max_width(mesh, _all(mesh))
		if widths[i] > 0.0:
			assert_float(widest).is_equal_approx(widths[i], 0.002)
		var area: float = _area(mesh)
		for part: float in [0.25, 0.5, 1.0]:
			var inset: GoBuildMesh = mesh.copy()
			InsetOperation.apply(inset, _all(inset), widest * part)
			assert_float(_area(inset)).is_equal_approx(area, 1e-2)
			assert_bool(_is_folded(mesh, inset)).is_false()
		var folded: GoBuildMesh = mesh.copy()
		InsetOperation.apply(folded, _all(folded), widest * 1.2)
		assert_bool(_is_folded(mesh, folded)).is_true()


func test_what_cannot_be_inset_is_left_alone() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(2.0, 2.0)
	InsetOperation.apply(mesh, [0], 0.0)
	InsetOperation.apply(mesh, [-1, 7] as Array[int], 0.5)
	InsetOperation.apply(null, [0], 0.5)
	assert_int(mesh.faces.size()).is_equal(1)
	assert_float(InsetOperation.max_width(mesh, [] as Array[int])).is_equal(0.0)
	var cube: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	if cube.is_closed():
		assert_float(InsetOperation.max_width(cube, _all(cube))).is_equal(0.0)
		InsetOperation.apply(cube, _all(cube), 0.5)
		assert_int(cube.faces.size()).is_equal(6)
		assert_int(cube.vertices.size()).is_equal(8)


func test_a_drag_goes_there_and_back() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.go_build_mesh = PlaneGenerator.generate(4.0, 2.0)
	var faces: Array[int] = [0]
	var op := GoBuildDragOperation.new()
	op.node = node
	op.snapshot = node.go_build_mesh.take_snapshot()
	op.delta_mode = GoBuildDragOperation.DeltaMode.INSET
	op.param_max = InsetOperation.max_width(node.go_build_mesh, faces)
	op.units_per_pixel = 0.01
	op.snap_step = 0.25
	op.snap_to_grid = true
	op.apply_fn = func(width: float) -> void:
		InsetOperation.apply(node.go_build_mesh, faces, width)
	var controller := GoBuildDragController.new()
	controller.begin(op)
	for step: Array in [[60.0, false, 0.5], [500.0, false, op.param_max],
			[-66.6, true, op.param_max - 0.666], [-900.0, false, 0.0], [30.0, true, 0.3]]:
		controller.handle_motion_raw(Vector2(step[0], 0.0), false, step[1], null)
		controller._flush_gizmo_apply_sync(node)
		assert_float(op.param).is_equal_approx(step[2], 1e-4)
		assert_int(node.go_build_mesh.faces.size()).is_equal(5 if step[2] > 0.0 else 1)
	assert_vector(_size(_corners(node.go_build_mesh, 0))).is_equal_approx(
			Vector3(3.4, 0.0, 1.4), Vector3.ONE * 1e-4)
	controller.cancel()
	assert_int(node.go_build_mesh.faces.size()).is_equal(1)

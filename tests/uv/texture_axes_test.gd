## GdUnit4 tests for [TextureAxes]: stored axes, align, rotate, fit and wrap.
@tool
extends GdUnitTestSuite

const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _BOX_SCRIPT := preload("res://addons/go_build/uv/box_projection.gd")
const _PLANAR_SCRIPT := preload("res://addons/go_build/uv/planar_projection.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")

const _TOLERANCE := Vector2(0.001, 0.001)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _cube(size: Vector3 = Vector3.ONE) -> GoBuildMesh:
	return CubeGenerator.generate(size.x, size.y, size.z)


func _face_towards(mesh: GoBuildMesh, direction: Vector3) -> int:
	for fi: int in mesh.faces.size():
		if mesh.compute_face_normal(mesh.faces[fi]).dot(direction) > 0.99:
			return fi
	return -1


## UV of the corner of face [param fi] furthest along [param direction].
func _uv_towards(mesh: GoBuildMesh, fi: int, direction: Vector3) -> Vector2:
	var face: GoBuildFace = mesh.faces[fi]
	var best: int = 0
	for i: int in face.uvs.size():
		if mesh.vertices[face.vertex_indices[i]].dot(direction) \
				> mesh.vertices[face.vertex_indices[best]].dot(direction):
			best = i
	return face.uvs[best]


## Whether the texture runs on unbroken across the edge between two faces.
func _is_continuous(mesh: GoBuildMesh, a: int, b: int) -> bool:
	var matching: int = 0
	for i: int in mesh.faces[a].vertex_indices.size():
		var k: int = mesh.faces[b].vertex_indices.find(mesh.faces[a].vertex_indices[i])
		if k != -1 and mesh.faces[a].uvs[i].distance_to(mesh.faces[b].uvs[k]) < 0.001:
			matching += 1
	return matching == 2


# ---------------------------------------------------------------------------
# Stored axes
# ---------------------------------------------------------------------------

func test_taking_axes_from_existing_uvs_keeps_the_texture_in_place() -> void:
	var mesh := _cube()
	# A sheared, shifted layout.
	mesh.faces[0].uvs = [Vector2(3, 1), Vector2(5, 1.5), Vector2(5.5, 4.5), Vector2(3.5, 4)]
	mesh.faces[0].uv_projection_mode = GoBuildFace.UvMode.CUSTOM
	var before: Array[Vector2] = mesh.faces[0].uvs.duplicate()
	var offset: float = TextureAxes.get_offset(mesh, mesh.faces[0]).x
	assert_int(mesh.faces[0].uv_projection_mode).is_equal(GoBuildFace.UvMode.CUSTOM)
	TextureAxes.set_offset(mesh, [0], Vector2.AXIS_X, offset + 2.0)
	for i: int in 4:
		assert_vector(mesh.faces[0].uvs[i]).is_equal_approx(before[i] + Vector2(2, 0), _TOLERANCE)


func test_set_scale_changes_one_axis() -> void:
	var mesh := _cube()
	TextureAxes.align_to_grid(mesh, [0], Transform3D.IDENTITY)
	TextureAxes.set_scale(mesh, [0], Vector2.AXIS_X, 0.25)
	assert_vector(TextureAxes.get_scale(mesh, mesh.faces[0])) \
			.is_equal_approx(Vector2(0.25, 1.0), _TOLERANCE)


func test_face_without_uvs_gets_usable_axes() -> void:
	var mesh := _cube()
	mesh.faces[0].uvs.clear()
	TextureAxes.fit(mesh, [0])
	assert_int(mesh.faces[0].uvs.size()).is_equal(4)
	assert_vector(TextureAxes.get_scale(mesh, mesh.faces[0])) \
			.is_equal_approx(Vector2.ONE, _TOLERANCE)


func test_axes_survive_snapshots_and_auto_uv() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	node.go_build_mesh = _cube()
	TextureAxes.fit(node.go_build_mesh, [0], Vector2(3, 2))
	var fitted: Array[Vector2] = node.go_build_mesh.faces[0].uvs.duplicate()
	node.go_build_mesh.restore_snapshot(node.go_build_mesh.take_snapshot())
	node._do_operation(func() -> void: pass)
	assert_array(node.go_build_mesh.faces[0].uvs).is_equal(fitted)
	assert_int(node.go_build_mesh.faces[0].uv_projection_mode) \
			.is_equal(GoBuildFace.UvMode.AXES)


# ---------------------------------------------------------------------------
# Align
# ---------------------------------------------------------------------------

func test_align_places_textures_upright_on_walls() -> void:
	for direction: Vector3 in [Vector3.BACK, Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT]:
		for tool: Callable in [TextureAxes.align_to_grid, TextureAxes.align_to_face]:
			var mesh := _cube()
			var fi: int = _face_towards(mesh, direction)
			tool.call(mesh, [fi] as Array[int], Transform3D.IDENTITY)
			var right: Vector3 = Vector3.UP.cross(direction)   # As seen from in front.
			# U grows to the right and V grows downwards, like an image.
			assert_bool(right.is_normalized()).is_true()
			var step: Vector2 = _uv_towards(mesh, fi, right - Vector3.UP) \
					- _uv_towards(mesh, fi, Vector3.UP - right)
			assert_vector(step).is_equal_approx(Vector2.ONE, _TOLERANCE)


func test_planar_and_box_projection_match_align_to_grid() -> void:
	var mesh := _cube(Vector3(3.0, 2.0, 1.0))
	var transform := Transform3D(Basis.IDENTITY, Vector3(5, 6, 7))
	var all: Array[int] = []
	all.assign(range(mesh.faces.size()))
	for world: bool in [false, true]:
		var space: Transform3D = transform if world else Transform3D.IDENTITY
		TextureAxes.align_to_grid(mesh, all, space)
		var expected: Array = mesh.faces.map(
				func(face: GoBuildFace) -> Array: return face.uvs.duplicate())
		if world:
			BoxProjection.apply(mesh, all, 1.0, transform)
		else:
			PlanarProjection.apply(mesh, all)
		for fi: int in all:
			for i: int in 4:
				assert_vector(mesh.faces[fi].uvs[i]).is_equal_approx(expected[fi][i], _TOLERANCE)


func test_align_to_grid_lines_up_separate_objects() -> void:
	var mesh_a := _cube()
	var mesh_b := _cube()
	var fi: int = _face_towards(mesh_a, Vector3.BACK)
	# Side by side: the right edge of one is the left edge of the other.
	TextureAxes.align_to_grid(mesh_a, [fi], Transform3D(Basis.IDENTITY, Vector3(5.3, 0, 0)))
	TextureAxes.align_to_grid(mesh_b, [fi], Transform3D(Basis.IDENTITY, Vector3(6.3, 0, 0)))
	assert_vector(_uv_towards(mesh_a, fi, Vector3(1, 1, 0))) \
			.is_equal_approx(_uv_towards(mesh_b, fi, Vector3(-1, 1, 0)), _TOLERANCE)


func test_align_uses_world_size_on_scaled_nodes() -> void:
	var mesh := _cube()
	var fi: int = _face_towards(mesh, Vector3.BACK)
	TextureAxes.align_to_face(
			mesh, [fi], Transform3D(Basis.from_scale(Vector3(4, 2, 1)), Vector3.ZERO))
	var span: Vector2 = _uv_towards(mesh, fi, Vector3(1, -1, 0)) \
			- _uv_towards(mesh, fi, Vector3(-1, 1, 0))
	assert_vector(span).is_equal_approx(Vector2(4, 2), _TOLERANCE)


func test_align_to_face_does_not_stretch_on_slopes() -> void:
	var mesh := _cube()
	var top: int = _face_towards(mesh, Vector3.UP)
	for vi: int in mesh.faces[top].vertex_indices:
		mesh.vertices[vi].y += mesh.vertices[vi].x * 0.8
	TextureAxes.align_to_face(mesh, [top], Transform3D.IDENTITY)
	var ring: Array[int] = mesh.faces[top].vertex_indices
	for i: int in 4:
		assert_float(mesh.faces[top].uvs[i].distance_to(mesh.faces[top].uvs[i - 1])) \
				.is_equal_approx(mesh.vertices[ring[i]].distance_to(mesh.vertices[ring[i - 1]]), 0.001)


func test_align_to_view_matches_the_screen() -> void:
	var mesh := _cube()
	var fi: int = _face_towards(mesh, Vector3.BACK)
	TextureAxes.align_to_view(mesh, [fi], Transform3D.IDENTITY,
			Transform3D(Basis.IDENTITY, Vector3(0, 0, 5)))
	# The camera looks at the middle of a 1 x 1 face, so one tile covers it.
	assert_vector(_uv_towards(mesh, fi, Vector3(-1, 1, 0))).is_equal_approx(Vector2.ZERO, _TOLERANCE)
	assert_vector(_uv_towards(mesh, fi, Vector3(1, -1, 0))).is_equal_approx(Vector2.ONE, _TOLERANCE)


func test_rotate_turns_clockwise_around_the_middle() -> void:
	var mesh := _cube()
	var fi: int = _face_towards(mesh, Vector3.BACK)
	TextureAxes.align_to_face(mesh, [fi], Transform3D.IDENTITY)
	TextureAxes.fit(mesh, [fi])
	TextureAxes.rotate(mesh, [fi], 90.0)
	# The image's top-left corner is now at the top right.
	assert_vector(_uv_towards(mesh, fi, Vector3(1, 1, 0))).is_equal_approx(Vector2.ZERO, _TOLERANCE)
	assert_vector(_uv_towards(mesh, fi, Vector3(-1, -1, 0))).is_equal_approx(Vector2.ONE, _TOLERANCE)


func test_rotate_turns_mirrored_textures_the_same_way() -> void:
	var mesh := _cube()
	var fi: int = _face_towards(mesh, Vector3.BACK)
	TextureAxes.align_to_face(mesh, [fi], Transform3D.IDENTITY)
	mesh.faces[fi].uv_axis_v *= -1.0
	TextureAxes.apply(mesh, [fi])
	TextureAxes.rotate(mesh, [fi], 90.0)
	# The direction the image's right side points: right before, down after.
	assert_vector(mesh.faces[fi].uv_axis_u).is_equal_approx(Vector3.DOWN, Vector3.ONE * 0.001)


func test_rotate_keeps_scale_and_turns_back() -> void:
	var mesh := _cube()
	TextureAxes.fit(mesh, [0], Vector2(4, 1))
	var before: Array[Vector2] = mesh.faces[0].uvs.duplicate()
	TextureAxes.rotate(mesh, [0], 30.0)
	assert_vector(TextureAxes.get_scale(mesh, mesh.faces[0])) \
			.is_equal_approx(Vector2(0.25, 1.0), _TOLERANCE)
	TextureAxes.rotate(mesh, [0], -30.0)
	for i: int in 4:
		assert_vector(mesh.faces[0].uvs[i]).is_equal_approx(before[i], _TOLERANCE)


# ---------------------------------------------------------------------------
# Fit
# ---------------------------------------------------------------------------

func test_fit_covers_the_face_exactly() -> void:
	var mesh := _cube(Vector3(3.7, 2.2, 1.0))
	var fi: int = _face_towards(mesh, Vector3.BACK)
	TextureAxes.align_to_face(mesh, [fi], Transform3D.IDENTITY)
	TextureAxes.fit(mesh, [fi], Vector2(2, 3))
	assert_vector(_uv_towards(mesh, fi, Vector3(-1, 1, 0))).is_equal_approx(Vector2.ZERO, _TOLERANCE)
	assert_vector(_uv_towards(mesh, fi, Vector3(1, -1, 0))) \
			.is_equal_approx(Vector2(2, 3), _TOLERANCE)


func test_fit_one_axis_leaves_the_other() -> void:
	var mesh := _cube(Vector3(3.7, 2.2, 1.0))
	var fi: int = _face_towards(mesh, Vector3.BACK)
	TextureAxes.align_to_face(mesh, [fi], Transform3D.IDENTITY)
	var before: Array[Vector2] = mesh.faces[fi].uvs.duplicate()
	TextureAxes.fit(mesh, [fi], Vector2(1, 0))
	assert_float(TextureAxes.get_scale(mesh, mesh.faces[fi]).x).is_equal_approx(3.7, 0.001)
	for i: int in 4:
		assert_float(mesh.faces[fi].uvs[i].y).is_equal_approx(before[i].y, 0.001)


func test_fit_as_one_spreads_one_tile_over_the_selection() -> void:
	var mesh := _cube(Vector3(3.0, 2.0, 1.0))
	var front: int = _face_towards(mesh, Vector3.BACK)
	var side: int = _face_towards(mesh, Vector3.RIGHT)
	TextureAxes.align_to_face(mesh, [front, side], Transform3D.IDENTITY)
	# Fitting separately first must not matter.
	TextureAxes.fit(mesh, [front, side])
	TextureAxes.fit(mesh, [front, side], Vector2.ONE, true)
	assert_bool(_is_continuous(mesh, front, side)).is_true()
	assert_vector(_uv_towards(mesh, front, Vector3(-1, 1, 0))) \
			.is_equal_approx(Vector2.ZERO, _TOLERANCE)
	assert_vector(_uv_towards(mesh, side, Vector3(0, -1, -1))) \
			.is_equal_approx(Vector2(1.0, 1.0), _TOLERANCE)


# ---------------------------------------------------------------------------
# Wrap
# ---------------------------------------------------------------------------

func test_wrap_runs_on_around_a_corner_without_stretching() -> void:
	var mesh := _cube(Vector3(3.0, 2.0, 1.5))
	var front: int = _face_towards(mesh, Vector3.BACK)
	var side: int = _face_towards(mesh, Vector3.RIGHT)
	TextureAxes.align_to_face(mesh, [front], Transform3D.IDENTITY)
	TextureAxes.rotate(mesh, [front], 25.0)
	var source: Array[Vector2] = mesh.faces[front].uvs.duplicate()
	TextureAxes.wrap_faces(mesh, [front, side])
	assert_array(mesh.faces[front].uvs).is_equal(source)
	assert_bool(_is_continuous(mesh, front, side)).is_true()
	var ring: Array[int] = mesh.faces[side].vertex_indices
	for i: int in 4:
		assert_float(mesh.faces[side].uvs[i].distance_to(mesh.faces[side].uvs[i - 1])) \
				.is_equal_approx(mesh.vertices[ring[i]].distance_to(mesh.vertices[ring[i - 1]]), 0.001)


func test_wrap_around_a_box_has_one_seam() -> void:
	var mesh := _cube()
	var front: int = _face_towards(mesh, Vector3.BACK)
	var right: int = _face_towards(mesh, Vector3.RIGHT)
	var back: int = _face_towards(mesh, Vector3.FORWARD)
	var left: int = _face_towards(mesh, Vector3.LEFT)
	TextureAxes.align_to_face(mesh, [front], Transform3D.IDENTITY)
	TextureAxes.wrap_faces(mesh, [front, right, back, left])
	assert_bool(_is_continuous(mesh, front, right)).is_true()
	assert_bool(_is_continuous(mesh, front, left)).is_true()
	# The seam is on one side of the back face.
	assert_bool(_is_continuous(mesh, right, back) != _is_continuous(mesh, left, back)).is_true()


func test_wrap_connects_faces_with_separate_vertices() -> void:
	var mesh := _cube()
	var front: int = _face_towards(mesh, Vector3.BACK)
	var side: int = _face_towards(mesh, Vector3.RIGHT)
	for k: int in 4:
		var vi: int = mesh.faces[side].vertex_indices[k]
		mesh.faces[side].vertex_indices[k] = mesh.append_vertex_from(vi, mesh.vertices[vi])
	mesh.rebuild_edges()
	TextureAxes.align_to_face(mesh, [front], Transform3D.IDENTITY)
	TextureAxes.wrap_faces(mesh, [front, side])
	assert_vector(_uv_towards(mesh, side, Vector3(0, 1, 1))) \
			.is_equal_approx(_uv_towards(mesh, front, Vector3(1, 1, 0)), _TOLERANCE)


func test_wrap_leaves_unconnected_faces_alone() -> void:
	var mesh := _cube()
	var front: int = _face_towards(mesh, Vector3.BACK)
	var back: int = _face_towards(mesh, Vector3.FORWARD)
	var before: Array[Vector2] = mesh.faces[back].uvs.duplicate()
	TextureAxes.wrap_faces(mesh, [front, back])
	assert_array(mesh.faces[back].uvs).is_equal(before)


func test_bad_input_is_ignored() -> void:
	var mesh := _cube()
	var before: Array[Vector2] = mesh.faces[0].uvs.duplicate()
	for faces: Array in [[], [-1, 99]]:
		var indices: Array[int] = []
		indices.assign(faces)
		TextureAxes.wrap_faces(mesh, indices)
		TextureAxes.fit(mesh, indices, Vector2.ONE, true)
		TextureAxes.rotate(mesh, indices, 90.0)
	TextureAxes.set_scale(mesh, [0], Vector2.AXIS_X, 0.0)
	assert_array(mesh.faces[0].uvs).is_equal(before)

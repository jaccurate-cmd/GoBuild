## Tests for [GoBuildHandles]: handles have the same size everywhere, are not stretched with
## the node and are clicked where they are drawn.
@tool
extends GdUnitTestSuite

const _HANDLES_SCRIPT := preload("res://addons/go_build/core/go_build_handles.gd")
const _DRAG_SCRIPT := preload("res://addons/go_build/core/go_build_drag_operation.gd")
const _CONTROLLER_SCRIPT := preload("res://addons/go_build/core/go_build_drag_controller.gd")
const _GIZMO_SCRIPT := preload("res://addons/go_build/core/go_build_gizmo.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _STRETCHED := Basis(Vector3(0, 0, -1), Vector3(0, 1.5, 0), Vector3(3, 0, 0))


func _camera(at: Vector3, is_flat: bool = false) -> Camera3D:
	var view := SubViewport.new()
	view.size = Vector2i(1200, 800)
	add_child(view)
	auto_free(view)
	var camera := Camera3D.new()
	view.add_child(camera)
	camera.global_position = at
	camera.look_at(Vector3.ZERO)
	camera.fov = 70.0
	if is_flat:
		camera.set_orthogonal(at.length(), 0.05, 1000.0)
		camera.global_position += camera.global_basis.z * 10.0
	return camera


func _node(basis: Basis) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	add_child(node)
	auto_free(node)
	node.global_basis = basis
	return node


## Where [param point] of a handle is drawn, worked out like the shader of
## [member BaseMaterial3D.fixed_size] does.
func _drawn_at(camera: Camera3D, center: Vector3, axes: Basis, point: Vector3) -> Vector2:
	var projection: Projection = camera.get_camera_projection()
	var to_view: Transform3D = camera.get_camera_transform().affine_inverse()
	var place: Transform3D = to_view * Transform3D(
			axes * GoBuildHandles.factor(camera), center)
	var size: float = absf(1.0 / projection.y.y) if projection.w.w != 0.0 else -place.origin.z
	place.basis = place.basis * Basis.from_scale(Vector3.ONE * size)
	return camera.unproject_position(to_view.affine_inverse() * (place * point))


func test_handles_are_clicked_where_they_are_drawn() -> void:
	var meshes: Dictionary[int, ArrayMesh] = GoBuildHandles.build_meshes()
	var axes: Basis = GoBuildHandles.axes(_node(_STRETCHED), false)
	for is_flat: bool in [false, true]:
		for distance: float in [0.05, 1.0, 6.0, 200.0]:
			if distance < 0.1 and not is_flat:
				continue   # Too close for the camera to show it.
			var camera: Camera3D = _camera(Vector3(0.5, 0.7, 0.6) * distance, is_flat)
			for offset: float in [0.0, 0.25]:
				var center: Vector3 = camera.global_basis.x * offset * distance
				for mode: int in 4:
					for id: int in GoBuildHandles.ids_of(mode):
						var part: PackedVector3Array = meshes[id].surface_get_arrays(
								meshes[id].get_surface_count() - 1)[Mesh.ARRAY_VERTEX]
						# A ring is hit on it, anything else in its middle.
						var spot: Vector3 = Vector3.ZERO
						for corner: Vector3 in part:
							spot += corner / part.size()
						if mode == 1:
							spot = part[7]
						assert_int(GoBuildHandles.find(camera,
								_drawn_at(camera, center, axes, spot), center, axes, mode)) \
								.override_failure_message("%d at %s m, flat %s, offset %s" % [
										id, distance, is_flat, offset]).is_equal(id)


func test_handles_have_the_same_size_everywhere() -> void:
	var camera: Camera3D = _camera(Vector3(0, 0, 10))
	var sizes: Array[float] = []
	for center: Vector3 in [Vector3.ZERO, Vector3(8, 0, 0), Vector3(0, 0, 9), Vector3(5, 4, -90)]:
		var up: Vector3 = Vector3.UP * GoBuildHandles.scale_at(camera, center)
		sizes.append(camera.unproject_position(center).distance_to(
				camera.unproject_position(center + up)))
	for size: float in sizes:
		assert_float(size).is_equal_approx(sizes[0], 0.01)


func test_the_middle_can_be_grabbed_in_views_along_an_axis() -> void:
	for at: Vector3 in [Vector3(0, 0.0001, 6), Vector3(6, 0, 0), Vector3(-6, 0, 0)]:
		var camera: Camera3D = _camera(at, true)
		for offset: Vector2 in [Vector2.ZERO, Vector2(6, 0)]:
			assert_int(GoBuildHandles.find(camera,
					camera.unproject_position(Vector3.ZERO) + offset, Vector3.ZERO, Basis(), 0)) \
					.is_equal(GoBuildDragOperation.VIEW_PLANE_HANDLE_ID)


func test_plane_handles_move_in_the_plane_that_is_drawn() -> void:
	# What a turned child of a stretched parent has: axes that are not at right angles.
	var node: GoBuildMeshInstance = _node(
			Basis.from_scale(Vector3(3, 1, 1)) * Basis(Vector3(1, 1, 0).normalized(), 0.8))
	var axes: Basis = GoBuildHandles.axes(node, false)
	for i: int in 3:
		var op := GoBuildDragOperation.create_for_gizmo_handle(
				node, GoBuildDragOperation.PLANE_HANDLE_OFFSET + i, {0: Vector3.ZERO}, {}, "",
				0.0, 0.0, 0.0, GoBuildDragOperation.SnapMode.WORLD_GRID, {}, 0.0, false, false)
		for axis: int in [[0, 1], [1, 2], [0, 2]][i]:
			assert_float(op.world_axis.dot(axes[axis])).is_equal_approx(0.0, 1e-5)


func test_an_empty_spot_is_no_handle() -> void:
	var camera: Camera3D = _camera(Vector3(0, 0, 10))
	for mode: int in 4:
		assert_int(GoBuildHandles.find(
				camera, Vector2(5, 5), Vector3.ZERO, Basis(), mode)).is_equal(-1)
		assert_int(GoBuildHandles.find(
				camera, Vector2(600, 400), Vector3(0, 0, 20), Basis(), mode)).is_equal(-1)


func test_axes_are_not_stretched_with_the_node() -> void:
	var node: GoBuildMeshInstance = _node(_STRETCHED)
	var axes: Basis = GoBuildHandles.axes(node, false)
	for i: int in 3:
		assert_float(axes[i].length()).is_equal_approx(1.0, 1e-5)
		assert_float(axes[i].dot(node.global_basis[i])).is_greater(0.99)
	assert_bool(GoBuildHandles.axes(node, true) == Basis()).is_true()


## The corners of the stretched cube in the world, turned or scaled with [param handle].
func _dragged(handle: int, space: int, result: float) -> Array[PackedVector3Array]:
	var node: GoBuildMeshInstance = _node(_STRETCHED)
	var verts: Dictionary = {}
	for i: int in node.go_build_mesh.vertices.size():
		verts[i] = node.go_build_mesh.vertices[i]
	var before: PackedVector3Array = node.global_transform \
			* PackedVector3Array(node.go_build_mesh.vertices)
	var op: GoBuildDragOperation = GoBuildDragOperation.create_for_gizmo_handle(
			node, handle, verts, {}, "Test", 1.0, 15.0, 0.1,
			GoBuildDragOperation.SnapMode.WORLD_GRID, {}, 0.0, true, true, space)
	GoBuildDragController.new()._apply_strategy_result(
			op, GoBuildDeltaStrategy.make_result_float(result))
	return [before, node.global_transform * PackedVector3Array(node.go_build_mesh.vertices)]


func test_turning_keeps_the_shape_of_a_stretched_node() -> void:
	for space: int in 2:
		var corners: Array[PackedVector3Array] = _dragged(
				GoBuildDragOperation.ROT_HANDLE_OFFSET + 1, space, 0.7)
		for i: int in corners[0].size():
			assert_vector(corners[1][i]).is_equal_approx(
					corners[0][i].rotated(Vector3.UP, 0.7), Vector3.ONE * 1e-4)


func test_scaling_goes_along_the_axis_of_the_handle() -> void:
	# The X axis of the node points along -Z of the world.
	for case: Array in [[0, Vector3(1, 1, 2)], [1, Vector3(2, 1, 1)]]:
		var corners: Array[PackedVector3Array] = _dragged(
				GoBuildDragOperation.SCALE_HANDLE_OFFSET, case[0], 2.0)
		for i: int in corners[0].size():
			assert_vector(corners[1][i]).is_equal_approx(
					corners[0][i] * (case[1] as Vector3), Vector3.ONE * 1e-4)


func test_marks_of_far_and_near_vertices_look_equally_large() -> void:
	var camera: Camera3D = _camera(Vector3(0, 0, 10))
	var scales: PackedFloat32Array = GoBuildGizmo._scales_at(
			camera, PackedVector3Array([Vector3(0, 0, 9), Vector3(3, 0, -90)]))
	assert_float(scales[1] / scales[0]).is_equal_approx(100.0, 0.01)

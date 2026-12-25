## GdUnit4 tests for [GoBuildResizeDrag] and [ResizeOperation].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT          := preload(
		"res://addons/go_build/mesh/generators/cube_generator.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _RESIZE_SCRIPT        := preload("res://addons/go_build/core/go_build_resize_drag.gd")

const _BOX := AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))


func _make_node() -> GoBuildMeshInstance:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	return node


func _check_box(box: AABB, position: Vector3, size: Vector3) -> void:
	assert_vector(box.position).is_equal_approx(position, Vector3.ONE * 1e-4)
	assert_vector(box.size).is_equal_approx(size, Vector3.ONE * 1e-4)


func test_operation_maps_one_box_onto_the_other() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0, 1)
	var to := AABB(Vector3(-1, 0, 2), Vector3(5, 1, 2))
	ResizeOperation.apply(mesh, mesh.compute_aabb(), to)
	_check_box(mesh.compute_aabb(), to.position, to.size)


func test_operation_handles_a_flat_mesh() -> void:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 1, 1)]
	ResizeOperation.apply(mesh, mesh.compute_aabb(), AABB(Vector3(0, 1, 0), Vector3(3, 0, 1)))
	_check_box(mesh.compute_aabb(), Vector3(0, 1, 0), Vector3(3, 0, 1))


func test_flat_mesh_has_no_handles_across_its_thickness() -> void:
	assert_array(Array(GoBuildResizeDrag.sides(_BOX))).is_equal([0, 1, 2, 3, 4, 5])
	assert_array(Array(GoBuildResizeDrag.sides(
			AABB(Vector3.ZERO, Vector3(1, 0, 1))))).is_equal([0, 1, 4, 5])


func test_opposite_side_stays_put() -> void:
	_check_box(GoBuildResizeDrag.moved_side(_BOX, 1, 0.7, 0.0, Transform3D.IDENTITY),
			Vector3(-1, -1, -1), Vector3(2.7, 2, 2))
	_check_box(GoBuildResizeDrag.moved_side(_BOX, 2, 0.7, 0.0, Transform3D.IDENTITY),
			Vector3(-1, -1.7, -1), Vector3(2, 2.7, 2))


func test_side_lands_on_the_world_grid() -> void:
	# The node is off the grid, so the sides are too until they are dragged.
	var moved := Transform3D(Basis.IDENTITY, Vector3(0.1, 0, 0))
	var right: AABB = GoBuildResizeDrag.moved_side(_BOX, 1, 0.3, 0.5, moved)
	assert_float(right.end.x + 0.1).is_equal_approx(1.5, 1e-4)
	assert_float(right.position.x).is_equal_approx(-1.0, 1e-4)
	var left: AABB = GoBuildResizeDrag.moved_side(_BOX, 0, 0.3, 0.5, moved)
	assert_float(left.position.x + 0.1).is_equal_approx(-1.0, 1e-4)
	assert_float(left.end.x).is_equal_approx(1.0, 1e-4)


func test_scaled_and_turned_nodes_snap_in_world_units() -> void:
	# A quarter turn: the mesh's X now runs along the world's -Z, twice as long.
	var turned := Transform3D(
			Basis(Vector3.UP, PI / 2.0) * Basis.from_scale(Vector3(2, 1, 1)), Vector3(0, 0, 0.2))
	var box: AABB = GoBuildResizeDrag.moved_side(_BOX, 1, 0.6, 1.0, turned)
	assert_float((turned * Vector3(box.end.x, 0, 0)).z).is_equal_approx(-2.0, 1e-4)
	# Off the world axes, the size itself snaps.
	var diagonal := Transform3D(Basis(Vector3.UP, 0.5), Vector3(0.3, 0, 0))
	box = GoBuildResizeDrag.moved_side(_BOX, 1, 0.6, 1.0, diagonal)
	assert_float(box.size.x).is_equal_approx(3.0, 1e-4)


func test_box_cannot_be_turned_inside_out() -> void:
	for step: float in [0.0, 0.5]:
		var box: AABB = GoBuildResizeDrag.moved_side(
				_BOX, 1, -10.0, step, Transform3D.IDENTITY)
		assert_float(box.size.x).is_equal_approx(maxf(step, 0.01), 1e-4)
		assert_float(box.position.x).is_equal_approx(-1.0, 1e-4)


func test_cancel_restores_the_mesh() -> void:
	var node: GoBuildMeshInstance = _make_node()
	var before: Array = node.go_build_mesh.vertices.duplicate()
	var drag := GoBuildResizeDrag.new(node, 1)
	drag._show(AABB(Vector3(-1, -1, -1), Vector3(5, 2, 2)))
	assert_float(node.mesh.get_aabb().size.x).is_equal_approx(5.0, 1e-3)
	assert_float(drag.size()).is_equal_approx(5.0, 1e-4)
	drag.cancel()
	assert_array(node.go_build_mesh.vertices).is_equal(before)
	assert_float(node.mesh.get_aabb().size.x).is_equal_approx(2.0, 1e-3)


func test_texture_keeps_its_size() -> void:
	var node: GoBuildMeshInstance = _make_node()
	var drag := GoBuildResizeDrag.new(node, 1)
	drag._show(AABB(Vector3(-1, -1, -1), Vector3(6, 2, 2)))
	var widest: float = 0.0
	for face: GoBuildFace in node.go_build_mesh.faces:
		for uv: Vector2 in face.uvs:
			widest = maxf(widest, absf(uv.x - face.uvs[0].x))
	assert_float(widest).is_equal_approx(6.0, 1e-3)

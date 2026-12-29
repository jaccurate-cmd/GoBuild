## Tests for [GoBuildProjection] and [GoBuildProjectionDrawer].
@tool
extends GdUnitTestSuite

const _PROJECTION_SCRIPT := preload("res://addons/go_build/core/go_build_projection.gd")
const _DRAWER_SCRIPT := preload("res://addons/go_build/core/go_build_projection_drawer.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PLANE_SCRIPT := preload("res://addons/go_build/mesh/generators/plane_generator.gd")
## An undo history that works in tests.
const _FAKE_UNDO := preload("res://tests/core/go_build_object_tools_test.gd").FakeUndo

var _root: Node3D
var _projection: GoBuildProjection


func before_test() -> void:
	_root = auto_free(Node3D.new())
	add_child(_root)
	_projection = GoBuildProjection.new()


func after_test() -> void:
	_projection.stop()


func _node(mesh: GoBuildMesh, at: Vector3) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	node.position = at
	_root.add_child(node)
	node.go_build_mesh = mesh
	node.bake()
	return node


func _box(size: Vector3, at: Vector3) -> GoBuildMeshInstance:
	return _node(CubeGenerator.generate(size.x, size.y, size.z), at)


## A flat square of 2 by 2 m that faces up.
func _patch(at: Vector3) -> GoBuildMeshInstance:
	return _node(PlaneGenerator.generate(2.0, 2.0, 1, 1), at)


func _start(node: GoBuildMeshInstance, view := Vector3.DOWN) -> void:
	_projection.start({node: SelectionHelpers.all_elements(
			node.go_build_mesh, SelectionManager.Mode.VERTEX)}, _root, view)


## The heights in the world at which the vertices are shown, lowest first.
func _heights(node: GoBuildMeshInstance) -> Array:
	var found: Dictionary = {}
	for vertex: Vector3 in _projection._targets[0].result.vertices:
		found[snappedf((node.global_transform * vertex).y, 0.001)] = true
	var heights: Array = found.keys()
	heights.sort()
	return heights


func test_takes_on_the_shape_below_in_one_step() -> void:
	if not GoBuildProjection.can_project():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	_box(Vector3(1, 2, 10), Vector3(1, 0, 0))
	var node := _patch(Vector3(0, 3, 0))
	var before: Array[Vector3] = node.go_build_mesh.vertices.duplicate()
	_start(node)
	assert_array(_heights(node)).contains_exactly([0.0, 1.0])
	assert_int(_projection.hit_count).is_equal(9)
	assert_bool(node.go_build_mesh.vertices == before).is_true()
	assert_bool(node.is_previewing()).is_true()

	var undo := _FAKE_UNDO.new()
	var history: UndoRedo = auto_free(undo.history)
	_projection.apply(undo)
	assert_int(history.get_history_count()).is_equal(1)
	assert_bool(_projection.is_active() or node.is_previewing()).is_false()
	for vertex: Vector3 in node.go_build_mesh.vertices:
		assert_float(vertex.y).is_equal_approx(-2.0 if vertex.x > 0.5 else -3.0, 1e-4)
	history.undo()
	assert_bool(node.go_build_mesh.vertices == before).is_true()


func test_vertices_that_find_nothing_stay() -> void:
	if not GoBuildProjection.can_project():
		return
	_box(Vector3(1, 1, 10), Vector3(1, 0, 0))
	var node := _patch(Vector3(0, 3, 0))
	_start(node)
	assert_int(_projection.hit_count).is_equal(3)
	assert_int(_projection.total).is_equal(9)
	assert_array(_heights(node)).contains_exactly([0.5, 3.0])
	_projection.max_distance = 1.0
	_projection.project(_root)
	assert_int(_projection.hit_count).is_equal(0)
	var undo := _FAKE_UNDO.new()
	var history: UndoRedo = auto_free(undo.history)
	_projection.apply(undo)
	assert_int(history.get_history_count()).is_equal(0)


func test_directions() -> void:
	if not GoBuildProjection.can_project():
		return
	_box(Vector3(100, 1, 100), Vector3(0, -0.5, 0))
	_box(Vector3(1, 100, 100), Vector3(-10.5, 0, 0))
	var node := _patch(Vector3(0, 3, 0))
	# Now the patch faces to the right, so its normals and its underside point left.
	node.rotation.z = -PI / 2.0
	node.scale = Vector3(1.0, 2.0, 1.0)
	var ends: Dictionary = {
		GoBuildProjection.Direction.VIEW: Vector3(0, 0, -1),
		GoBuildProjection.Direction.WORLD_DOWN: Vector3(1, 0, 0),
		GoBuildProjection.Direction.NORMAL: Vector3(0, 1, 0),
		GoBuildProjection.Direction.LOCAL_DOWN: Vector3(0, 1, 0)}
	for direction: GoBuildProjection.Direction in ends:
		_projection.direction = direction
		_start(node, Vector3.FORWARD)
		if direction == GoBuildProjection.Direction.VIEW:
			assert_int(_projection.hit_count).is_equal(0)
			continue
		assert_int(_projection.hit_count).is_equal(9)
		for vertex: Vector3 in _projection._targets[0].result.vertices:
			var at: Vector3 = node.global_transform * vertex
			if direction == GoBuildProjection.Direction.WORLD_DOWN:
				assert_float(at.y).is_equal_approx(0.0, 1e-3)
			else:
				assert_float(at.x).is_equal_approx(-10.0, 1e-3)


func test_offsets() -> void:
	if not GoBuildProjection.can_project():
		return
	var slope := _patch(Vector3.ZERO)
	slope.scale = Vector3.ONE * 10.0
	slope.rotation.z = PI / 4.0
	var node := _patch(Vector3(0, 8, 0))
	_start(node, Vector3.DOWN)
	var middle: int = node.go_build_mesh.vertices.find(Vector3.ZERO)
	var shown := func() -> Vector3:
			return node.global_transform * _projection._targets[0].result.vertices[middle]
	assert_vector(shown.call()).is_equal_approx(Vector3.ZERO, Vector3.ONE * 1e-3)
	_projection.surface_offset = 0.5
	_projection.place_vertices()
	assert_vector(shown.call()).is_equal_approx(Vector3(0, 0.5, 0), Vector3.ONE * 1e-3)
	_projection.surface_offset = 0.0
	_projection.normal_offset = 1.0
	_projection.place_vertices()
	assert_vector(shown.call()).is_equal_approx(
			Vector3(-sqrt(0.5), sqrt(0.5), 0), Vector3.ONE * 1e-3)


func test_backs_and_what_goes_through_the_mesh() -> void:
	if not GoBuildProjection.can_project():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	_box(Vector3(10, 2, 10), Vector3(0, 1, 0))
	# In the second box, whose underside lies exactly on the first one.
	var node := _patch(Vector3(0, 1, 0))
	_start(node)
	assert_array(_heights(node)).contains_exactly([0.0])
	assert_int(_projection.hit_count).is_equal(9)
	_projection.start_offset = 2.0
	_projection.project(_root)
	assert_array(_heights(node)).contains_exactly([2.0])
	_projection.start_offset = 0.0
	_projection.hit_backs = true
	_projection.normal_offset = 0.25
	node.position.y = -3.0
	_projection.max_distance = 1.0
	_projection.project(_root)
	assert_int(_projection.hit_count).is_equal(0)


func test_what_lies_on_the_surface_stays_there() -> void:
	if not GoBuildProjection.can_project():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	_box(Vector3(10, 1, 10), Vector3(0, -5, 0))
	var node := _patch(Vector3.ZERO)
	_start(node)
	assert_array(_heights(node)).contains_exactly([0.0])


func test_no_gaps_where_vertices_are_right_above_those_of_a_hill() -> void:
	if not GoBuildProjection.can_project():
		return
	var hill: GoBuildMesh = PlaneGenerator.generate(4.0, 4.0, 7, 7)
	for i: int in hill.vertices.size():
		hill.vertices[i].y = 2.0 - hill.vertices[i].length_squared() * 0.2
	_node(hill, Vector3.ZERO)
	var node := _node(PlaneGenerator.generate(3.0, 3.0, 5, 5), Vector3(0, 5, 0))
	_start(node)
	assert_int(_projection.hit_count).is_equal(_projection.total)
	for vertex: Vector3 in _projection._targets[0].result.vertices:
		var at := Vector3(vertex.x, 0, vertex.z)
		assert_float(vertex.y + 5.0).is_equal_approx(2.0 - at.length_squared() * 0.2, 1e-3)


func test_another_change_ends_the_preview() -> void:
	if not GoBuildProjection.can_project():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	var node := _patch(Vector3(0, 3, 0))
	_start(node)
	node.bake()
	assert_bool(_projection.is_active() or node.is_previewing()).is_false()
	_start(node)
	node.free()
	assert_bool(_projection.is_active()).is_false()


func test_the_drawer_projects_the_selection_and_ends_with_it() -> void:
	if not GoBuildProjection.can_project():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	var node := _patch(Vector3(0, 3, 0))
	var drawer := GoBuildProjectionDrawer.new()
	_root.add_child(drawer)
	drawer.set_target(node)
	drawer._projection.direction = GoBuildProjection.Direction.WORLD_DOWN
	node.selection.set_mode(SelectionManager.Mode.VERTEX)
	drawer.refresh_buttons()
	assert_bool(drawer._project_btn.disabled).is_true()
	node.selection.set_selected_vertices([0, 1] as Array[int])
	drawer.refresh_buttons()
	assert_bool(drawer._project_btn.disabled).is_false()
	drawer._on_project_pressed()
	assert_int(drawer._projection.hit_count).is_equal(2)
	assert_bool(drawer._preview_bar.visible).is_true()
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_SPACE
	assert_bool(drawer.handle_preview_key(key)).is_true()
	drawer.refresh_buttons()
	assert_bool(drawer._projection.is_active()).is_true()
	node.selection.select_vertex(2)
	drawer.refresh_buttons()
	assert_bool(drawer._projection.is_active() or drawer._preview_bar.visible).is_false()
	assert_bool(drawer.handle_preview_key(key)).is_false()

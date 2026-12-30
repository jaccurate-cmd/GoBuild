## Tests for [GoBuildDrop].
@tool
extends GdUnitTestSuite

const _DROP_SCRIPT := preload("res://addons/go_build/core/go_build_drop.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PLANE_SCRIPT := preload("res://addons/go_build/mesh/generators/plane_generator.gd")
## An undo history that works in tests.
const _FAKE_UNDO := preload("res://tests/core/go_build_object_tools_test.gd").FakeUndo

var _root: Node3D
var _undo: _FAKE_UNDO
var _history: UndoRedo


func before_test() -> void:
	_root = auto_free(Node3D.new())
	add_child(_root)
	_undo = _FAKE_UNDO.new()
	_history = auto_free(_undo.history)


func _box(size: Vector3, at: Vector3, parent: Node = _root) -> GoBuildMeshInstance:
	return _node(CubeGenerator.generate(size.x, size.y, size.z), at, parent)


func _node(mesh: GoBuildMesh, at: Vector3, parent: Node = _root) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	parent.add_child(node)
	node.go_build_mesh = mesh
	node.bake()
	node.position = at
	return node


## Drops [param nodes] and returns the height of the first.
func _drop(nodes: Array[GoBuildMeshInstance]) -> float:
	GoBuildDrop.drop_nodes(nodes, _root, _undo)
	return nodes[0].global_position.y


func test_lands_on_what_is_below_and_undoes() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	_box(Vector3(10, 1, 10), Vector3(0, -5, 0))
	var box := _box(Vector3.ONE, Vector3(0.3, 4, 0.2))
	assert_float(_drop([box])).is_equal_approx(0.5, 1e-4)
	assert_int(_history.get_history_count()).is_equal(1)
	# It lies there already.
	assert_float(_drop([box])).is_equal_approx(0.5, 1e-4)
	assert_int(_history.get_history_count()).is_equal(1)
	_history.undo()
	assert_float(box.position.y).is_equal_approx(4.0, 1e-4)


func test_stays_with_nothing_below() -> void:
	_box(Vector3.ONE, Vector3(5, 0, 0))
	_box(Vector3.ONE, Vector3(0, 9, 0))
	assert_float(_drop([_box(Vector3.ONE, Vector3(0, 4, 0))])).is_equal_approx(4.0, 1e-4)
	assert_int(_history.get_history_count()).is_equal(0)


func test_rises_out_of_the_ground_but_not_to_the_floor_above() -> void:
	if not GoBuildDrop.can_drop():
		return
	# A sheet above, and another floor below.
	_node(PlaneGenerator.generate(10.0, 10.0), Vector3(0, 3, 0))
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	_box(Vector3(10, 1, 10), Vector3(0, -5, 0))
	var box := _box(Vector3.ONE, Vector3(0, 0.3, 0))
	assert_float(_drop([box])).is_equal_approx(0.5, 1e-4)
	# Sunk onto something smaller than itself.
	_box(Vector3(0.2, 1, 0.2), Vector3(0, 0.6, 0))
	box.position.y = 1.4
	assert_float(_drop([box])).is_equal_approx(1.6, 1e-4)


func test_rises_however_deep_it_is_sunk() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	var box := _box(Vector3.ONE, Vector3(0, -0.1, 0))
	assert_float(_drop([box])).is_equal_approx(0.5, 1e-4)
	# On the floor, but in something else that stands there.
	_box(Vector3(4, 0.4, 4), Vector3(0, 0.2, 0))
	assert_float(_drop([box])).is_equal_approx(0.9, 1e-4)
	# Also when it is in both.
	box.position.y = 0.4
	assert_float(_drop([box])).is_equal_approx(0.9, 1e-4)


func test_rises_with_only_edges_across_each_other() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(10, 1, 20), Vector3(0, -0.5, 0))
	_box(Vector3(0.2, 1, 10), Vector3(0, 0.5, 0))
	assert_float(_drop([_box(Vector3(4, 1, 1), Vector3(0, 1.4, 0))])).is_equal_approx(1.5, 1e-4)


func test_a_thin_panel_flush_with_a_wall_lands_beside_it() -> void:
	if not GoBuildDrop.can_drop():
		return
	for turn: float in [0.0, 0.5, 2.1]:
		for at: Vector3 in [Vector3.ZERO, Vector3(37.3, 0, 81.7), Vector3(1, 0, 1) / 3.0]:
			for size: Vector3 in [Vector3(10, 1, 0.05), Vector3(1, 1, 0.05), Vector3(120, 1, 1)]:
				var place := Node3D.new()
				_root.add_child(place)
				place.transform = Transform3D(Basis(Vector3.UP, turn), at)
				_box(Vector3(200, 1, 200), Vector3(0, -0.5, 0), place)
				_box(Vector3(size.x, 2, 1), Vector3(0, 1, 0), place)
				var panel := _box(size, Vector3(0, 5, 0.5 + size.z / 2.0), place)
				assert_float(_drop([panel])).is_equal_approx(0.5, 1e-3)
				place.free()


func test_a_locked_parent_does_not_hold_back_its_child() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	var parent := _box(Vector3.ONE, Vector3(3, 5, 0))
	parent.set_meta("_edit_lock_", true)
	var child := _box(Vector3.ONE, Vector3(-3, 0, 0), parent)
	assert_float(_drop([parent, child])).is_equal_approx(5.0, 1e-4)
	assert_float(child.global_position.y).is_equal_approx(0.5, 1e-4)


func test_a_placed_pivot_drops_with_the_selection() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	var box := _box(Vector3.ONE, Vector3(0, 5, 0))
	box.selection.set_mode(SelectionManager.Mode.VERTEX)
	box.selection.select_vertex(0)
	box.selection.pivot = box.go_build_mesh.vertices[0]
	GoBuildDrop.drop_selection(box, _root, _undo)
	assert_vector(box.selection.pivot).is_equal_approx(
			box.go_build_mesh.vertices[0], Vector3.ONE * 1e-4)
	assert_float(box.selection.pivot.y).is_equal_approx(-5.0, 1e-4)


func test_lands_on_a_point_and_across_an_edge() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(0.2, 1, 0.2), Vector3(0, 0, 0))
	assert_float(_drop([_box(Vector3.ONE, Vector3(0, 4, 0))])).is_equal_approx(1.0, 1e-4)
	# A long box on its edge, with its ends outside.
	var ridge := _box(Vector3(1, 1, 10), Vector3(20, 0, 0))
	ridge.rotation.z = PI / 4.0
	assert_float(_drop([_box(Vector3(4, 1, 1), Vector3(20, 4, 0))])).is_equal_approx(
			sqrt(0.5) + 0.5, 1e-3)


func test_what_stands_against_a_wall_does_not_land_on_it() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	_box(Vector3(1, 2, 4), Vector3(1, 1, 0))
	_box(Vector3(4, 2, 1), Vector3(0, 1, 1))
	assert_float(_drop([_box(Vector3.ONE, Vector3(0, 5, 0))])).is_equal_approx(0.5, 1e-4)


func test_a_room_does_not_rise_onto_what_is_in_it() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	var room := _box(Vector3(4, 0.2, 4), Vector3(0, 1.1, 0))
	var roof := _box(Vector3(4, 0.2, 4), Vector3(0, 3, 0), room)
	_box(Vector3.ONE, Vector3(0, 1.7, 0))
	assert_float(_drop([room])).is_equal_approx(0.1, 1e-4)
	assert_float(roof.global_position.y).is_equal_approx(3.1, 1e-4)


func test_children_come_along_and_count() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	var table := _box(Vector3(2, 0.2, 2), Vector3(0, 3, 0))
	var leg := _box(Vector3(0.2, 1, 0.2), Vector3(0, -0.6, 0), table)
	assert_float(_drop([table, leg])).is_equal_approx(1.1, 1e-4)
	assert_float(leg.position.y).is_equal_approx(-0.6, 1e-4)


func test_a_stack_stays_a_stack() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(10, 1, 10), Vector3(0, -0.5, 0))
	var upper := _box(Vector3.ONE, Vector3(0, 6, 0))
	var lower := _box(Vector3.ONE, Vector3(0.2, 3, 0))
	assert_float(_drop([upper, lower])).is_equal_approx(1.5, 1e-4)
	assert_float(lower.position.y).is_equal_approx(0.5, 1e-4)
	_history.undo()
	assert_float(upper.position.y).is_equal_approx(6.0, 1e-4)


func test_lands_on_mirrored_and_ordinary_meshes() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(4, 1, 4), Vector3.ZERO).scale = Vector3(-1, 1, 1)
	assert_float(_drop([_box(Vector3.ONE, Vector3(0, 4, 0))])).is_equal_approx(1.0, 1e-4)
	var plane := MeshInstance3D.new()
	plane.mesh = PlaneMesh.new()
	_root.add_child(plane)
	plane.position = Vector3(9, 2, 0)
	assert_float(_drop([_box(Vector3.ONE, Vector3(9, 4, 0))])).is_equal_approx(2.5, 1e-4)
	plane.hide()
	assert_float(_drop([_box(Vector3.ONE, Vector3(9, 1, 0))])).is_equal_approx(1.0, 1e-4)


func test_selected_vertices_take_on_the_shape_of_the_ground() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(20, 1, 20), Vector3(0, -0.5, 0)).rotation.z = 0.2
	var wall := _box(Vector3(4, 2, 0.2), Vector3(0, 5, 0))
	wall.selection.set_mode(SelectionManager.Mode.FACE)
	for i: int in wall.go_build_mesh.faces.size():
		if wall.go_build_mesh.compute_face_normal(wall.go_build_mesh.faces[i]).y < -0.9:
			wall.selection.select_face(i)
	GoBuildDrop.drop_selection(wall, _root, _undo)
	var slope: float = tan(0.2)
	var top: float = -0.5 + 0.5 / cos(0.2)
	for vertex: Vector3 in wall.go_build_mesh.vertices:
		assert_float(vertex.y).is_equal_approx(
				1.0 if vertex.y > 0.9 else top + vertex.x * slope - 5.0, 1e-3)
	_history.undo()
	assert_float(wall.go_build_mesh.compute_aabb().size.y).is_equal_approx(2.0, 1e-4)


func test_lies_flat_on_a_slope_and_undoes() -> void:
	if not GoBuildDrop.can_drop():
		return
	var slope: GoBuildMeshInstance = _box(Vector3(20, 1, 20), Vector3.ZERO)
	slope.rotation = Vector3(0.4, 0.0, 0.2)
	var box: GoBuildMeshInstance = _box(Vector3.ONE, Vector3(0.5, 3, 0.2))
	box.rotation = Vector3(0.0, 0.6, -0.1)
	var before: Transform3D = box.global_transform
	GoBuildDrop.lay_flat([box], _root, _undo)
	var up: Vector3 = slope.global_basis.y
	assert_float(box.global_basis.y.dot(up)).is_equal_approx(1.0, 1e-4)
	assert_float(box.global_position.dot(up)).is_equal_approx(1.0, 1e-3)
	assert_int(_history.get_history_count()).is_equal(1)
	# It lies flat already.
	GoBuildDrop.lay_flat([box], _root, _undo)
	assert_int(_history.get_history_count()).is_equal(1)
	_history.undo()
	assert_bool(box.global_transform.is_equal_approx(before)).is_true()


func test_lies_flat_on_a_wall_or_upside_down_on_the_floor() -> void:
	if not GoBuildDrop.can_drop():
		return
	_box(Vector3(20, 1, 20), Vector3(0, -0.5, 0))
	_box(Vector3(1, 20, 20), Vector3(5.5, 0, 0))
	var box: GoBuildMeshInstance = _box(Vector3(2, 1, 2), Vector3(0, 3, 0))
	box.rotation.z = deg_to_rad(80.0)
	GoBuildDrop.lay_flat([box], _root, _undo)
	assert_vector(box.global_basis.y).is_equal_approx(Vector3.LEFT, Vector3.ONE * 1e-4)
	assert_float(box.global_position.x).is_equal_approx(4.5, 1e-3)
	# Nothing above it, so what is below counts.
	box.transform = Transform3D(Basis(Vector3.RIGHT, PI), Vector3(0, 3, 0))
	GoBuildDrop.lay_flat([box], _root, _undo)
	assert_vector(box.global_basis.y).is_equal_approx(Vector3.UP, Vector3.ONE * 1e-4)
	assert_float(box.global_position.y).is_equal_approx(0.5, 1e-3)


func test_does_not_turn_with_nothing_around_or_when_locked() -> void:
	if not GoBuildDrop.can_drop():
		return
	var box: GoBuildMeshInstance = _box(Vector3.ONE, Vector3(0, 3, 0))
	box.rotation.x = 0.3
	GoBuildDrop.lay_flat([box], _root, _undo)
	_box(Vector3(10, 1, 10), Vector3.ZERO)
	box.set_meta("_edit_lock_", true)
	GoBuildDrop.lay_flat([box], _root, _undo)
	assert_int(_history.get_history_count()).is_equal(0)

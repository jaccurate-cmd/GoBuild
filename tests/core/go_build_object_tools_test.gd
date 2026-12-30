## GdUnit4 tests for [GoBuildObjectTools].
##
## What must hold for every tool: nothing moves in the world, and undo restores it all.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT          := preload(
		"res://addons/go_build/mesh/generators/cube_generator.gd")
const _TRANSFORM_SCRIPT     := preload(
		"res://addons/go_build/mesh/operations/transform_operation.gd")
const _BOOLEAN_SCRIPT       := preload(
		"res://addons/go_build/mesh/operations/boolean_operation.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _TOOLS_SCRIPT         := preload("res://addons/go_build/core/go_build_object_tools.gd")


## [UndoRedo] with the interface of [EditorUndoRedoManager], which tests cannot create.
class FakeUndo:
	extends RefCounted

	const _NONE := "<none>"
	var history := UndoRedo.new()

	func create_action(title: String, mode: int = 0) -> void:
		history.create_action(title, mode)

	func add_do_method(on: Object, name: String, a: Variant = _NONE, b: Variant = _NONE) -> void:
		history.add_do_method(_call(on, name, a, b))

	func add_undo_method(
			on: Object, name: String, a: Variant = _NONE, b: Variant = _NONE) -> void:
		history.add_undo_method(_call(on, name, a, b))

	func add_do_property(on: Object, name: String, value: Variant) -> void:
		history.add_do_property(on, name, value)

	func add_undo_property(on: Object, name: String, value: Variant) -> void:
		history.add_undo_property(on, name, value)

	func add_do_reference(on: Object) -> void:
		history.add_do_reference(on)

	func add_undo_reference(on: Object) -> void:
		history.add_undo_reference(on)

	func commit_action(execute: bool = true) -> void:
		history.commit_action(execute)

	func _call(on: Object, name: String, a: Variant, b: Variant) -> Callable:
		var args: Array = [a, b].filter(func(arg: Variant) -> bool:
			return not (arg is String and arg == _NONE))
		return Callable(on, name).bindv(args)


var _root: Node3D
var _undo: FakeUndo


func before_test() -> void:
	_root = Node3D.new()
	add_child(_root)
	_undo = FakeUndo.new()


func after_test() -> void:
	_undo.history.clear_history()
	_undo.history.free()
	_root.free()


func _add(name: String, parent: Node, transform: Transform3D) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	node.name = name
	node.transform = transform
	parent.add_child(node)
	node.owner = _root
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	return node


func _add_plain(name: String, parent: Node, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = name
	node.position = at
	parent.add_child(node)
	node.owner = _root
	return node


func _tilted(at: Vector3) -> Transform3D:
	return Transform3D(
			Basis(Vector3(1, 2, 0).normalized(), 0.6) * Basis.from_scale(Vector3(2, 1, 0.5)), at)


func _world(node: GoBuildMeshInstance) -> PackedVector3Array:
	return node.global_transform * PackedVector3Array(node.go_build_mesh.vertices)


func _check_same(actual: PackedVector3Array, expected: PackedVector3Array) -> void:
	assert_int(actual.size()).is_equal(expected.size())
	for i: int in expected.size():
		assert_vector(actual[i]).is_equal_approx(expected[i], Vector3.ONE * 1e-3)


## Every node under the root with its owner, order and transform.
func _describe() -> String:
	var text: String = ""
	for node: Node in _root.find_children("*", "", true, false):
		text += "%s owned=%s %s\n" % [
				_root.get_path_to(node), node.owner == _root, node.transform]
	return text


func test_center_origin_moves_nothing_in_the_world() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, _tilted(Vector3(3, 1, 0)))
	for vi: int in node.go_build_mesh.vertices.size():
		node.go_build_mesh.vertices[vi] += Vector3(4, 1, -2)
	var child: Node3D = _add_plain("Child", node, Vector3(1, 2, 3))
	var before: PackedVector3Array = _world(node)
	var child_before: Vector3 = child.global_position
	var tree: String = _describe()
	GoBuildObjectTools.center_origins([node], _undo)
	assert_vector(node.go_build_mesh.compute_aabb().get_center()) \
			.is_equal_approx(Vector3.ZERO, Vector3.ONE * 1e-4)
	_check_same(_world(node), before)
	assert_vector(child.global_position).is_equal_approx(child_before, Vector3.ONE * 1e-3)
	_undo.history.undo()
	_check_same(_world(node), before)
	assert_str(_describe()).is_equal(tree)


func test_centering_twice_does_nothing_more() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, Transform3D.IDENTITY)
	GoBuildObjectTools.center_origins([node], _undo)
	assert_int(_undo.history.get_history_count()).is_equal(0)


func test_move_origin_to_a_point() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, _tilted(Vector3(3, 1, 0)))
	var before: PackedVector3Array = _world(node)
	var target: Vector3 = node.global_transform * Vector3(1, 1, 1)
	GoBuildObjectTools.move_origin(node, Vector3(1, 1, 1), _undo)
	assert_vector(node.global_position).is_equal_approx(target, Vector3.ONE * 1e-4)
	_check_same(_world(node), before)


func test_bake_scale_on_parent_and_child_together() -> void:
	var parent: GoBuildMeshInstance = _add("A", _root, Transform3D(
			Basis.from_scale(Vector3(3, 3, 3)), Vector3(3, 1, 0)))
	var child: GoBuildMeshInstance = _add("B", parent, _tilted(Vector3(1, 0, 0)))
	var before: Array = [_world(parent), _world(child)]
	var tree: String = _describe()
	GoBuildObjectTools.bake_scales([child, parent], _undo)
	for node: GoBuildMeshInstance in [parent, child]:
		assert_vector(node.scale).is_equal_approx(Vector3.ONE, Vector3.ONE * 1e-4)
	_check_same(_world(parent), before[0])
	_check_same(_world(child), before[1])
	_undo.history.undo()
	assert_str(_describe()).is_equal(tree)
	_check_same(_world(child), before[1])


func test_baking_a_negative_scale_keeps_faces_outward() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, Transform3D(
			Basis.from_scale(Vector3(-2, 1, 1)), Vector3.ZERO))
	GoBuildObjectTools.bake_scales([node], _undo)
	assert_vector(node.scale).is_equal_approx(Vector3.ONE, Vector3.ONE * 1e-4)
	assert_float(node.go_build_mesh.compute_aabb().size.x).is_equal_approx(4.0, 1e-4)
	for face: GoBuildFace in node.go_build_mesh.faces:
		assert_float(node.go_build_mesh.compute_face_normal(face).dot(
				node.go_build_mesh.compute_centroid(face.vertex_indices))).is_greater(0.0)


func test_nodes_sharing_a_mesh_are_not_changed_with_it() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, _tilted(Vector3.ZERO))
	var twin: GoBuildMeshInstance = _add("B", _root, _tilted(Vector3(5, 0, 0)))
	var shared: GoBuildMesh = node.go_build_mesh
	twin.go_build_mesh = shared
	var before: PackedVector3Array = _world(twin)
	GoBuildObjectTools.bake_scales([node], _undo)
	_check_same(_world(twin), before)
	assert_bool(node.go_build_mesh == shared).is_false()
	_undo.history.undo()
	_check_same(PackedVector3Array(node.go_build_mesh.vertices),
			PackedVector3Array(shared.vertices))
	_undo.history.redo()
	GoBuildObjectTools.bake_scales([twin], _undo)
	_check_same(_world(twin), before)


func test_duplicating_keeps_the_textures_of_both() -> void:
	for mode: GoBuildFace.UvMode in [GoBuildFace.UvMode.NONE, GoBuildFace.UvMode.PLANAR,
			GoBuildFace.UvMode.BOX]:
		var node: GoBuildMeshInstance = _add_textured(mode, false)
		node.auto_uv_frame = Transform3D(Basis.IDENTITY, Vector3(0.25, 0.25, 0.25))
		if mode != GoBuildFace.UvMode.NONE:
			node._do_operation(func() -> void: pass)
		var before: PackedVector2Array = _uvs(node)
		var twin: GoBuildMeshInstance = node.duplicate()
		_root.add_child(twin)
		_check_uvs(node, before)
		twin.own_mesh()
		assert_bool(twin.go_build_mesh == node.go_build_mesh).is_false()
		_check_uvs(twin, before)
		_check_uvs(node, before)


func test_editing_a_duplicate_leaves_the_other_alone() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, Transform3D.IDENTITY)
	var twin: GoBuildMeshInstance = node.duplicate()
	_root.add_child(twin)
	var before := PackedVector3Array(node.go_build_mesh.vertices)
	var edit := func() -> void: TransformOperation.apply(
			twin.go_build_mesh, Transform3D(Basis.IDENTITY, Vector3.ONE))
	twin.apply_operation("Move", edit, _undo)
	var moved := PackedVector3Array(twin.go_build_mesh.vertices)
	assert_vector(moved[0]).is_equal_approx(before[0] + Vector3.ONE, Vector3.ONE * 1e-4)
	_undo.history.undo()
	_check_same(PackedVector3Array(twin.go_build_mesh.vertices), before)
	_undo.history.redo()
	_check_same(PackedVector3Array(twin.go_build_mesh.vertices), moved)
	_check_same(PackedVector3Array(node.go_build_mesh.vertices), before)


func test_a_mesh_is_copied_only_while_another_node_uses_it() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, Transform3D.IDENTITY)
	var mesh: GoBuildMesh = node.go_build_mesh
	node.begin_edit()
	assert_bool(node.go_build_mesh == mesh).is_true()
	var twin: GoBuildMeshInstance = node.duplicate()
	twin.begin_edit()
	node.begin_edit()
	assert_bool(node.go_build_mesh == mesh).is_true()
	twin.free()
	twin = node.duplicate()
	twin.free()
	node.begin_edit()
	assert_bool(node.go_build_mesh == mesh).is_true()


func test_merge_keeps_places_and_children_and_undoes() -> void:
	var first: GoBuildMeshInstance = _add("A", _root, _tilted(Vector3(3, 1, 0)))
	_add_plain("Between", _root, Vector3.ZERO)
	var second: GoBuildMeshInstance = _add("B", _root, _tilted(Vector3(-6, 1, 0)))
	var lamp: Node3D = _add_plain("Lamp", second, Vector3(0, 4, 0))
	_add_plain("Bulb", lamp, Vector3(0, 1, 0))
	var nested: GoBuildMeshInstance = _add("C", lamp, _tilted(Vector3(0, 0, 9)))
	_add_plain("Last", second, Vector3(1, 1, 1))
	var expected: PackedVector3Array = _world(first)
	expected.append_array(_world(nested))
	expected.append_array(_world(second))
	var lamp_at: Vector3 = lamp.global_position
	var tree: String = _describe()

	assert_object(GoBuildObjectTools.merge([first, second, nested], _undo)).is_same(first)
	_check_same(_world(first), expected)
	assert_bool(second.is_inside_tree() or nested.is_inside_tree()).is_false()
	assert_object(lamp.get_parent()).is_same(first)
	assert_object(lamp.get_node("Bulb").owner).is_same(_root)
	assert_vector(lamp.global_position).is_equal_approx(lamp_at, Vector3.ONE * 1e-3)

	_undo.history.undo()
	assert_str(_describe()).is_equal(tree)
	assert_int(first.go_build_mesh.faces.size()).is_equal(6)
	_undo.history.redo()
	_check_same(_world(first), expected)
	_undo.history.undo()
	assert_str(_describe()).is_equal(tree)


func test_merge_keeps_the_ancestor() -> void:
	var parent: GoBuildMeshInstance = _add("A", _root, Transform3D.IDENTITY)
	var child: GoBuildMeshInstance = _add("B", parent, _tilted(Vector3(5, 0, 0)))
	assert_object(GoBuildObjectTools.merge([child, parent], _undo)).is_same(parent)
	assert_int(parent.go_build_mesh.faces.size()).is_equal(12)


func test_merging_vertices_joins_them_and_their_nodes_and_undoes() -> void:
	var nodes: Array[GoBuildMeshInstance] = [
		_add("A", _root, Transform3D.IDENTITY),
		_add("B", _root, _tilted(Vector3(5, 1, 0))),
		_add("C", _root, Transform3D(Basis(), Vector3(0, 6, 1))),
	]
	var tree: String = _describe()
	var middle := Vector3.ZERO
	var picked: Array[Array] = [[0, 1], [6], [3]]
	for i: int in 3:
		nodes[i].selection.set_mode(SelectionManager.Mode.VERTEX)
		nodes[i].selection.set_selected_vertices(Array(picked[i], TYPE_INT, "", null))
		for vi: int in picked[i]:
			middle += _world(nodes[i])[vi] / 4.0
	var before: PackedVector3Array = _world(nodes[1])
	var found: Array[int] = GoBuildObjectTools.merge_vertices(nodes, nodes[0], _undo)
	assert_int(found.size()).is_equal(1)
	assert_vector(_world(nodes[0])[found[0]]).is_equal_approx(middle, Vector3.ONE * 1e-3)
	var mesh: GoBuildMesh = nodes[0].go_build_mesh
	assert_int(mesh.faces.size()).is_equal(18)
	assert_int(mesh.vertices.size()).is_equal(3 * 8 - 3)
	assert_bool(nodes[1].is_inside_tree() or nodes[2].is_inside_tree()).is_false()
	var merged: PackedVector3Array = _world(nodes[0])
	_undo.history.undo()
	assert_str(_describe()).is_equal(tree)
	_check_same(_world(nodes[1]), before)
	_undo.history.redo()
	_check_same(_world(nodes[0]), merged)
	_undo.history.undo()


func test_merging_vertices_takes_those_in_the_same_place_along() -> void:
	var a: GoBuildMeshInstance = _add("A", _root, Transform3D.IDENTITY)
	var b: GoBuildMeshInstance = _add("B", _root, Transform3D(Basis(), Vector3(4, 0, 0)))
	# One face of its own at the corner.
	var face: GoBuildFace = a.go_build_mesh.faces[0]
	var corner: int = face.vertex_indices[0]
	a.go_build_mesh.vertices.append(a.go_build_mesh.vertices[corner])
	face.vertex_indices[0] = a.go_build_mesh.vertices.size() - 1
	a.go_build_mesh.rebuild_edges()
	a.go_build_mesh.rebuild_coincident_groups()
	var middle: Vector3 = (_world(a)[corner] + _world(b)[0]) * 0.5
	for node: GoBuildMeshInstance in [a, b]:
		node.selection.set_mode(SelectionManager.Mode.VERTEX)
	a.selection.select_vertex(corner)
	b.selection.select_vertex(0)
	var found: Array[int] = GoBuildObjectTools.merge_vertices([a, b], a, _undo)
	assert_vector(_world(a)[found[0]]).is_equal_approx(middle, Vector3.ONE * 1e-4)
	assert_int(a.go_build_mesh.vertices.size()).is_equal(15)


func test_merged_faces_keep_their_own_uv_setup() -> void:
	var first: GoBuildMeshInstance = _add("A", _root, Transform3D.IDENTITY)
	var second: GoBuildMeshInstance = _add("B", _root, Transform3D.IDENTITY)
	second.auto_uv_mode = GoBuildFace.UvMode.NONE
	second.go_build_mesh.faces[0].uvs[0] = Vector2(7, 7)
	GoBuildObjectTools.merge([first, second], _undo)
	assert_vector(first.go_build_mesh.faces[6].uvs[0]).is_equal(Vector2(7, 7))
	assert_int(second.go_build_mesh.faces[0].uv_projection_mode) \
			.is_equal(GoBuildFace.UvMode.NONE)


func test_separate_undoes_a_merge() -> void:
	var first: GoBuildMeshInstance = _add("A", _root, _tilted(Vector3(3, 1, 0)))
	var second: GoBuildMeshInstance = _add("B", _root, _tilted(Vector3(-6, 1, 0)))
	var expected: Array = [_world(first), _world(second)]
	GoBuildObjectTools.merge([first, second], _undo)
	var parts: Array[GoBuildMeshInstance] = GoBuildObjectTools.separate([first], _undo)
	assert_int(parts.size()).is_equal(2)
	for i: int in 2:
		_check_same(_world(parts[i]), expected[i])
		assert_object(parts[i].owner).is_same(_root)
	assert_vector(parts[1].go_build_mesh.compute_aabb().get_center()) \
			.is_equal_approx(Vector3.ZERO, Vector3.ONE * 1e-4)
	_undo.history.undo()
	assert_int(_root.get_child_count()).is_equal(1)
	assert_int(first.go_build_mesh.faces.size()).is_equal(12)


func test_separate_faces() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, Transform3D.IDENTITY)
	var parts: Array[GoBuildMeshInstance] = \
			GoBuildObjectTools.separate_faces(node, [1, 3], _undo)
	assert_int(parts[0].go_build_mesh.faces.size()).is_equal(4)
	assert_int(parts[1].go_build_mesh.faces.size()).is_equal(2)
	# Taking every face, or a mesh in one piece, leaves nothing to separate.
	var count: int = _undo.history.get_history_count()
	GoBuildObjectTools.separate_faces(node, [0, 1, 2, 3], _undo)
	GoBuildObjectTools.separate([node], _undo)
	assert_int(_undo.history.get_history_count()).is_equal(count)


# ---------------------------------------------------------------------------
# Textures stay put
# ---------------------------------------------------------------------------

## A wedge with slanted sides, off centre, textured by [param mode].
func _add_textured(mode: GoBuildFace.UvMode, per_face: bool) -> GoBuildMeshInstance:
	var node: GoBuildMeshInstance = _add("A", _root, _tilted(Vector3(3, 1, 0)))
	node.auto_uv_mode = GoBuildFace.UvMode.PLANAR if per_face else mode
	for vi: int in node.go_build_mesh.vertices.size():
		var vertex: Vector3 = node.go_build_mesh.vertices[vi]
		if vertex.y > 0.0:
			vertex.x *= 0.3
			vertex.z *= 0.2
		node.go_build_mesh.vertices[vi] = vertex + Vector3(0.37, 0.61, -2.13)
	if per_face:
		for face: GoBuildFace in node.go_build_mesh.faces:
			face.uv_projection_mode = mode
	node._do_operation(func() -> void: pass)
	return node


func _uvs(node: GoBuildMeshInstance) -> PackedVector2Array:
	var uvs := PackedVector2Array()
	for face: GoBuildFace in node.go_build_mesh.faces:
		uvs.append_array(PackedVector2Array(face.uvs))
	return uvs


func _check_uvs(node: GoBuildMeshInstance, expected: PackedVector2Array) -> void:
	var actual: PackedVector2Array = _uvs(node)
	assert_int(actual.size()).is_equal(expected.size())
	for i: int in expected.size():
		assert_vector(actual[i]).is_equal_approx(expected[i], Vector2.ONE * 1e-3)


func test_textures_stay_put_in_every_mode() -> void:
	for mode: GoBuildFace.UvMode in [GoBuildFace.UvMode.PLANAR, GoBuildFace.UvMode.BOX,
			GoBuildFace.UvMode.CYLINDRICAL, GoBuildFace.UvMode.SPHERICAL]:
		for per_face: bool in [false, true]:
			var node: GoBuildMeshInstance = _add_textured(mode, per_face)
			var before: PackedVector2Array = _uvs(node)
			GoBuildObjectTools.center_origins([node], _undo)
			_check_uvs(node, before)
			GoBuildObjectTools.bake_scales([node], _undo)
			_check_uvs(node, before)
			GoBuildObjectTools.move_origin(node, Vector3(0.2, 0.3, 0.4), _undo)
			_check_uvs(node, before)
			# Nor when a later edit projects the textures again.
			node._do_operation(func() -> void: pass)
			_check_uvs(node, before)
			for i: int in 3:
				_undo.history.undo()
			node._do_operation(func() -> void: pass)
			_check_uvs(node, before)
			assert_bool(node.auto_uv_frame == Transform3D.IDENTITY).is_true()
			_undo.history.clear_history()
			node.free()


func test_separated_parts_keep_their_textures() -> void:
	var node: GoBuildMeshInstance = _add_textured(GoBuildFace.UvMode.PLANAR, false)
	var before: PackedVector2Array = _uvs(node)
	var parts: Array[GoBuildMeshInstance] = \
			GoBuildObjectTools.separate_faces(node, [4, 5], _undo)
	var after: PackedVector2Array = _uvs(parts[0])
	after.append_array(_uvs(parts[1]))
	for i: int in before.size():
		assert_vector(after[i]).is_equal_approx(before[i], Vector2.ONE * 1e-3)


func test_small_scales_are_baked() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, Transform3D(
			Basis.from_scale(Vector3.ONE * 0.01), Vector3.ZERO))
	GoBuildObjectTools.bake_scales([node], _undo)
	assert_vector(node.scale).is_equal_approx(Vector3.ONE, Vector3.ONE * 1e-4)
	assert_float(node.go_build_mesh.compute_aabb().size.x).is_equal_approx(0.02, 1e-5)


func test_texture_frame_is_saved_but_hidden() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, Transform3D.IDENTITY)
	for property: Dictionary in node.get_property_list():
		if property.name == "auto_uv_frame":
			assert_int(property.usage & PROPERTY_USAGE_STORAGE).is_not_equal(0)
			assert_int(property.usage & PROPERTY_USAGE_EDITOR).is_equal(0)
			return
	assert_bool(false).is_true()  # Not a property at all.


func test_subtract_cuts_the_second_node_out_of_the_first() -> void:
	var a: GoBuildMeshInstance = _add("A", _root, _tilted(Vector3(3, 1, 0)))
	var b: GoBuildMeshInstance = _add("B", _root, a.transform * _shifted(1.0))
	var child: Node3D = _add_plain("Child", b, Vector3(1, 2, 3))
	var child_before: Vector3 = child.global_position
	var before: PackedVector3Array = _world(a)
	var tree: String = _describe()
	assert_object(GoBuildObjectTools.combine(
			a, b, BooleanOperation.Mode.SUBTRACT, _undo)).is_same(a)
	assert_object(b.get_parent()).is_null()
	assert_object(child.get_parent()).is_same(a)
	assert_vector(child.global_position).is_equal_approx(child_before, Vector3.ONE * 1e-3)
	_check_box(a, Vector3(-1, -1, -1), Vector3(1, 2, 2))
	_undo.history.undo()
	_check_same(_world(a), before)
	assert_str(_describe()).is_equal(tree)
	_undo.history.redo()
	_check_box(a, Vector3(-1, -1, -1), Vector3(1, 2, 2))


## The parent stays, as removing it would take the first node along.
func test_subtract_a_parent_from_its_child_leaves_the_result_in_the_parent() -> void:
	var parent: GoBuildMeshInstance = _add("Parent", _root, _tilted(Vector3(3, 1, 0)))
	var child: GoBuildMeshInstance = _add("Child", parent, _shifted(1.0))
	var tree: String = _describe()
	assert_object(GoBuildObjectTools.combine(
			child, parent, BooleanOperation.Mode.SUBTRACT, _undo)).is_same(parent)
	_check_box(parent, Vector3(1, -1, -1), Vector3(1, 2, 2))
	_undo.history.undo()
	_check_box(parent, Vector3(-1, -1, -1), Vector3(2, 2, 2))
	assert_str(_describe()).is_equal(tree)


func test_a_boolean_that_leaves_nothing_changes_nothing() -> void:
	var a: GoBuildMeshInstance = _add("A", _root, Transform3D.IDENTITY)
	var b: GoBuildMeshInstance = _add("B", _root, _shifted(5.0))
	var tree: String = _describe()
	assert_object(GoBuildObjectTools.combine(
			a, b, BooleanOperation.Mode.INTERSECT, _undo)).is_null()
	assert_str(_describe()).is_equal(tree)
	assert_bool(_undo.history.has_undo()).is_false()


func _shifted(x: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, 0, 0))


func _check_box(node: GoBuildMeshInstance, position: Vector3, size: Vector3) -> void:
	var box: AABB = node.go_build_mesh.compute_aabb()
	assert_vector(box.position).is_equal_approx(position, Vector3.ONE * 1e-3)
	assert_vector(box.size).is_equal_approx(size, Vector3.ONE * 1e-3)


func test_replace_material_in_several_meshes_and_undo() -> void:
	var a := StandardMaterial3D.new()
	var b := StandardMaterial3D.new()
	var first: GoBuildMeshInstance = _add("First", _root, Transform3D.IDENTITY)
	var second: GoBuildMeshInstance = _add("Second", _root, Transform3D.IDENTITY)
	var other: GoBuildMeshInstance = _add("Other", _root, Transform3D.IDENTITY)
	first.go_build_mesh.material_slots = [a]
	second.go_build_mesh.material_slots = [null, a]
	second.go_build_mesh.faces[4].material_index = 1
	GoBuildObjectTools.replace_material([first, second, other], a, b, _undo)
	assert_array(first.go_build_mesh.material_slots).is_equal([b])
	assert_array(second.go_build_mesh.material_slots).is_equal([null, b])
	assert_array(other.go_build_mesh.material_slots).is_empty()
	_undo.history.undo()
	assert_array(first.go_build_mesh.material_slots).is_equal([a])
	assert_array(second.go_build_mesh.material_slots).is_equal([null, a])
	GoBuildObjectTools.replace_material([other], a, b, _undo)
	assert_bool(_undo.history.has_redo()).is_true()  # Nothing found, so nothing done.


func test_meshes_in_scene_leaves_out_placed_scenes() -> void:
	var mine: GoBuildMeshInstance = _add("Mine", _root, Transform3D.IDENTITY)
	var placed: Node3D = _add_plain("Placed", _root, Vector3.ZERO)
	var inside: GoBuildMeshInstance = _add("Inside", placed, Transform3D.IDENTITY)
	inside.owner = placed
	assert_array(GoBuildObjectTools.meshes_in_scene(_root)).is_equal([mine])
	assert_array(GoBuildObjectTools.meshes_in_scene(mine)).is_equal([mine])
	_root.set_editable_instance(placed, true)
	assert_array(GoBuildObjectTools.meshes_in_scene(_root)).is_equal([mine, inside])


func test_bake_rotation_moves_nothing_and_leaves_no_rotation() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, _tilted(Vector3(3, 1, 0)))
	var child: Node3D = _add_plain("Child", node, Vector3(1, 2, 3))
	var before: PackedVector3Array = _world(node)
	var child_before: Vector3 = child.global_position
	GoBuildObjectTools.bake_rotations([node], _undo)
	_check_same(_world(node), before)
	assert_vector(child.global_position).is_equal_approx(child_before, Vector3.ONE * 1e-3)
	assert_bool(node.basis.get_rotation_quaternion().is_equal_approx(Quaternion.IDENTITY)) \
			.is_true()
	_undo.history.undo()
	_check_same(_world(node), before)


func test_flip_mirrors_a_parent_and_its_child_in_the_world() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, _tilted(Vector3(3, 1, 0)))
	var child: GoBuildMeshInstance = _add("B", node, _tilted(Vector3(1, 2, 3)))
	var nodes: Array[GoBuildMeshInstance] = [node, child]
	var before: Array = nodes.map(_world)
	var bounds: AABB = (node.global_transform * node.go_build_mesh.compute_aabb()).merge(
			child.global_transform * child.go_build_mesh.compute_aabb())
	GoBuildObjectTools.flip(nodes, Vector3.RIGHT, _undo)
	for i: int in 2:
		var expected: PackedVector3Array = before[i].duplicate()
		for vi: int in expected.size():
			expected[vi].x = 2.0 * bounds.get_center().x - expected[vi].x
		_check_same(_world(nodes[i]), expected)
		# Mirrored, but not inside out.
		var mesh: GoBuildMesh = nodes[i].go_build_mesh
		var face: GoBuildFace = mesh.faces[0]
		assert_bool(mesh.compute_face_normal(face).dot(
				mesh.compute_centroid(face.vertex_indices)) > 0.0).is_true()
	_undo.history.undo()
	for i: int in 2:
		_check_same(_world(nodes[i]), before[i])


func test_copies_follow_each_other() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, _tilted(Vector3(3, 1, 0)))
	var tree: String = _describe()
	var copies: Array[GoBuildMeshInstance] = GoBuildObjectTools.copy_nodes([node], 3,
			func(last: Transform3D) -> Transform3D: return last.translated(Vector3.UP), _undo)
	assert_int(copies.size()).is_equal(3)
	assert_vector(copies[2].global_position).is_equal_approx(
			Vector3(3, 4, 0), Vector3.ONE * 1e-3)
	assert_object(copies[0].go_build_mesh).is_not_same(copies[1].go_build_mesh)
	_undo.history.undo()
	assert_str(_describe()).is_equal(tree)


func test_built_alike_finds_moved_and_bent_ones() -> void:
	var node: GoBuildMeshInstance = _add("A", _root, Transform3D.IDENTITY)
	var bent: GoBuildMeshInstance = _add("B", _root, _tilted(Vector3.ONE))
	bent.go_build_mesh.vertices[0] += Vector3.ONE
	var other: GoBuildMeshInstance = _add("C", _root, Transform3D.IDENTITY)
	other.go_build_mesh.faces.pop_back()
	assert_array(GoBuildObjectTools.built_alike([node], [node, bent, other])) \
			.contains_exactly([node, bent])

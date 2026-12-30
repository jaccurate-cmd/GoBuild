## Tests for tools that go from one mesh to another: [GoBuildMeshPair].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _PLANE_SCRIPT := preload("res://addons/go_build/mesh/generators/plane_generator.gd")
const _DELETE_SCRIPT := preload("res://addons/go_build/mesh/operations/delete_operation.gd")
const _PAIR_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_pair.gd")
const _DRAWER_SCRIPT := preload("res://addons/go_build/core/go_build_drawer.gd")
const _TOOLS_SCRIPT := preload("res://addons/go_build/core/go_build_object_tools.gd")
const _OP := preload("res://addons/go_build/core/go_build_drag_operation.gd")
const _CONTROLLER_SCRIPT := preload("res://addons/go_build/core/go_build_drag_controller.gd")

var _root: Node3D
var _first: GoBuildMeshInstance
var _second: GoBuildMeshInstance


func before_test() -> void:
	_root = auto_free(Node3D.new())
	add_child(_root)


func _add(mesh: GoBuildMesh, at: Transform3D) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	_root.add_child(node)
	node.go_build_mesh = mesh
	node.transform = at
	return node


## Two boxes that are open towards each other, with the edges around the openings selected.
func _add_open_boxes(second_at: Transform3D) -> void:
	_first = _add(CubeGenerator.generate(2.0, 2.0, 2.0), Transform3D.IDENTITY)
	_second = _add(CubeGenerator.generate(2.0, 2.0, 2.0), second_at)
	_first.partners.add(_second)
	_first.selection.set_mode(SelectionManager.Mode.EDGE)
	for node: GoBuildMeshInstance in [_first, _second]:
		var to: Vector3 = Vector3.RIGHT if node == _first else Vector3.LEFT
		var mesh: GoBuildMesh = node.go_build_mesh
		var facing: int = -1
		for fi: int in mesh.faces.size():
			var normal: Vector3 = node.global_basis.inverse().transposed() \
					* mesh.compute_face_normal(mesh.faces[fi])
			if normal.normalized().dot(to) > 0.7:
				facing = fi
		DeleteOperation.apply_faces(mesh, [facing] as Array[int])
		node.selection.set_selected_edges(_open_edges(mesh))


## Two level sheets with one side towards the other each selected.
func _add_sheets(second_at: Transform3D) -> void:
	_first = _add(PlaneGenerator.generate(2.0, 2.0, 0, 0), Transform3D.IDENTITY)
	_second = _add(PlaneGenerator.generate(2.0, 2.0, 0, 0), second_at)
	_first.partners.add(_second)
	_first.selection.set_mode(SelectionManager.Mode.EDGE)
	for node: GoBuildMeshInstance in [_first, _second]:
		var side: float = 1.0 if node == _first else -1.0
		for ei: int in node.go_build_mesh.edges.size():
			if _ends(node, ei).all(func(end: Vector3) -> bool:
					return is_equal_approx(node.to_local(end).x, side)):
				node.selection.select_edge(ei)
		assert_int(node.selection.get_selected_edges().size()).is_equal(1)


func _open_edges(mesh: GoBuildMesh) -> Array[int]:
	var open: Array[int] = []
	for ei: int in mesh.edges.size():
		if mesh.edges[ei].is_boundary():
			open.append(ei)
	return open


## Where the ends of edge [param ei] are in the world.
func _ends(node: GoBuildMeshInstance, ei: int) -> Array[Vector3]:
	var edge: GoBuildEdge = node.go_build_mesh.edges[ei]
	return [node.to_global(node.go_build_mesh.vertices[edge.vertex_a]),
			node.to_global(node.go_build_mesh.vertices[edge.vertex_b])]


func _is_selected_at(node: GoBuildMeshInstance, places: Array[Vector3]) -> bool:
	var ends: Array[Vector3] = _ends(node, node.selection.get_selected_edges()[0])
	return places.all(func(place: Vector3) -> bool:
			return ends.any(func(end: Vector3) -> bool: return end.distance_to(place) < 1e-3))


## Six times the volume that the faces enclose; negative if they look inwards.
func _volume(mesh: GoBuildMesh) -> float:
	var sum: float = 0.0
	for face: GoBuildFace in mesh.faces:
		var ring: Array[int] = face.vertex_indices
		for i: int in range(1, ring.size() - 1):
			sum += mesh.vertices[ring[0]].dot(
					mesh.vertices[ring[i]].cross(mesh.vertices[ring[i + 1]]))
	return sum


func _move(targets: Dictionary) -> void:
	for node: GoBuildMeshInstance in targets:
		for vi: int in targets[node]:
			node.go_build_mesh.vertices[vi] = targets[node][vi]


func test_bridge_closes_two_open_meshes_wherever_they_are() -> void:
	for basis: Basis in [Basis(), Basis(Vector3.UP, 0.6).scaled_local(Vector3(2, 1, 0.5)),
			Basis.from_scale(Vector3(1, 1, -1))]:
		_add_open_boxes(Transform3D(basis, Vector3(6, 0.5, 0)))
		var nodes := GoBuildMeshPair.find(_first, GoBuildMeshPair.count_lines)
		assert_array(nodes).contains_exactly([_first, _second])
		var pair := GoBuildMeshPair.new(nodes)
		var mesh: GoBuildMesh = _first.go_build_mesh.copy()
		var added: Array[int] = pair.bridge(mesh, 3, 0.0)
		assert_int(added.size()).is_equal(8)
		assert_int(mesh.faces.size()).is_equal(5 + 5 + 3 * 4)
		assert_array(_open_edges(mesh)).is_empty()
		# More than the two boxes, so nothing looks inwards.
		assert_float(_volume(mesh)).is_greater(6.0 * 16.0)
		assert_int(_first.go_build_mesh.faces.size()).is_equal(5)
		assert_int(_second.go_build_mesh.faces.size()).is_equal(5)


func test_pair_needs_one_line_on_two_meshes() -> void:
	_add_open_boxes(Transform3D(Basis(), Vector3(6, 0, 0)))
	assert_array(GoBuildMeshPair.find(_first, GoBuildMeshPair.count_edges)).is_empty()
	var third: GoBuildMeshInstance = _add(
			PlaneGenerator.generate(2.0, 2.0, 0, 0), Transform3D(Basis(), Vector3(0, 5, 0)))
	_first.partners.add(third)
	assert_array(GoBuildMeshPair.find(_first, GoBuildMeshPair.count_lines)).has_size(2)
	third.selection.select_edge(0)
	assert_array(GoBuildMeshPair.find(_first, GoBuildMeshPair.count_lines)).is_empty()
	_second.selection.clear()
	assert_array(GoBuildMeshPair.find(_first, GoBuildMeshPair.count_lines)) \
			.contains_exactly([_first, third])


func test_edge_snaps_onto_the_one_selected_last() -> void:
	for is_first_last: bool in [false, true]:
		_add_sheets(Transform3D(
				Basis(Vector3.UP, 0.3).scaled_local(Vector3(1, 1, 2)), Vector3(5, 1, 0)))
		if is_first_last:
			var again: Array[int] = _first.selection.get_selected_edges()
			_first.selection.clear()
			_first.selection.select_edge(again[0])
		var still: GoBuildMeshInstance = _first if is_first_last else _second
		var moving: GoBuildMeshInstance = _second if is_first_last else _first
		assert_object(_first.partners.last_selected()).is_same(still)
		var goal: Array[Vector3] = _ends(still, still.selection.get_selected_edges()[0])
		var pair := GoBuildMeshPair.new([_first, _second])
		var targets: Dictionary = pair.snap_targets(still)
		assert_array(targets.keys()).contains_exactly([moving])
		_move(targets)
		assert_bool(_is_selected_at(moving, goal)).is_true()
		assert_bool(_is_selected_at(still, goal)).is_true()


func test_edges_of_two_meshes_meet_in_a_corner() -> void:
	# The second stands upright, with its lower side selected.
	_add_sheets(Transform3D(Basis(Vector3.BACK, PI / 2.0), Vector3(3, 2, 0)))
	_move(GoBuildMeshPair.new([_first, _second]).corner_targets())
	var corner: Array[Vector3] = [Vector3(3, 0, 1), Vector3(3, 0, -1)]
	assert_bool(_is_selected_at(_first, corner)).is_true()
	assert_bool(_is_selected_at(_second, corner)).is_true()


func test_restored_selection_knows_what_was_last() -> void:
	_add_sheets(Transform3D(Basis(), Vector3(5, 0, 0)))
	var state: Dictionary = _first.partners.get_state()
	_first.partners.clear_selection()
	_first.partners.restore(state)
	assert_object(_first.partners.last_selected()).is_same(_second)
	assert_dict(_first.partners.get_state()).is_equal(state)
	_first.selection.select_edge(0 if _first.selection.get_selected_edges() != [0] else 1)
	assert_object(_first.partners.last_selected()).is_same(_first)
	assert_int(_first.partners.count_selected()).is_equal(3)


func test_preview_with_a_commit_function_is_undone_before_that_runs() -> void:
	_add_sheets(Transform3D(Basis(), Vector3(5, 0, 0)))
	var before: Array[Vector3] = _first.go_build_mesh.vertices.duplicate()
	var preview := GoBuildParamPreview.new()
	preview.node = _first
	preview.apply_fn = func(param: float) -> void: _first.go_build_mesh.vertices[0].y = param
	var controller := GoBuildDragController.new()
	var got: Array[float] = []
	preview.commit_fn = func(param: float) -> void:
			assert_bool(controller.is_active() or _first.is_previewing()).is_false()
			assert_array(_first.go_build_mesh.vertices).contains_exactly(before)
			got.append(param)
	var op := GoBuildDragOperation.new()
	op.delta_mode = GoBuildDragOperation.DeltaMode.PARAM_LINEAR
	op.preview_mode = true
	op.take_previews([preview])
	op.param_start = 0.5
	controller.begin_with_initial_apply(op)
	assert_float(_first.go_build_mesh.vertices[0].y).is_equal(0.5)
	controller.commit()
	assert_array(got).contains_exactly([0.5])


func test_merge_joins_one_edge_of_each_halfway() -> void:
	_add_sheets(Transform3D(Basis(), Vector3(3, 1, 0)))
	var nodes := GoBuildMeshPair.find_to_merge(_first)
	assert_array(nodes).contains_exactly([_first, _second])
	var pair := GoBuildMeshPair.new(nodes)
	assert_bool(pair.can_merge()).is_true()
	var mesh: GoBuildMesh = _first.go_build_mesh.copy()
	var merged: Array[int] = pair.merge(mesh)
	assert_int(merged.size()).is_equal(1)
	assert_int(mesh.edges[merged[0]].face_indices.size()).is_equal(2)
	assert_int(mesh.vertices.size()).is_equal(6)
	assert_vector((mesh.vertices[mesh.edges[merged[0]].vertex_a]
			+ mesh.vertices[mesh.edges[merged[0]].vertex_b]) * 0.5) \
			.is_equal_approx(Vector3(1.5, 0.5, 0), Vector3.ONE * 1e-4)


func test_merge_closes_openings_that_lie_on_each_other() -> void:
	_add_open_boxes(Transform3D(Basis(Vector3.UP, PI), Vector3(2, 0, 0)))
	var pair := GoBuildMeshPair.new(GoBuildMeshPair.find_to_merge(_first))
	var mesh: GoBuildMesh = _first.go_build_mesh.copy()
	assert_int(pair.merge(mesh).size()).is_equal(4)
	assert_array(_open_edges(mesh)).is_empty()
	assert_int(mesh.faces.size()).is_equal(10)
	assert_float(_volume(mesh)).is_equal_approx(6.0 * 16.0, 0.01)


func test_merge_leaves_meshes_apart_that_do_not_touch_or_are_closed() -> void:
	_add_open_boxes(Transform3D(Basis(), Vector3(6, 0, 0)))
	assert_array(GoBuildMeshPair.find_to_merge(_first)).is_empty()
	for node: GoBuildMeshInstance in [_first, _second]:
		for ei: int in node.go_build_mesh.edges.size():
			if not node.go_build_mesh.edges[ei].is_boundary():
				node.selection.set_selected_edges([ei] as Array[int])
	var pair := GoBuildMeshPair.new(GoBuildMeshPair.find_to_merge(_first))
	assert_bool(pair.can_merge()).is_false()


func test_question_names_what_goes_and_what_stays() -> void:
	_add_sheets(Transform3D.IDENTITY)
	_first.name = "Wall"
	_second.name = "Floor"
	assert_str(GoBuildDrawer.merge_question([_first, _second], _first)) \
			.starts_with("Merge \"Floor\" into \"Wall\"?")
	assert_str(GoBuildDrawer.merge_question([_first, _second, _second], _first)) \
			.starts_with("Merge 2 meshes into \"Wall\"?")


func test_merge_can_stay_where_the_edge_of_either_mesh_is() -> void:
	for weight: float in [0.0, 1.0]:
		_add_sheets(Transform3D(Basis.IDENTITY, Vector3(3, 0.5, 0)))
		var pair := GoBuildMeshPair.new([_first, _second])
		var kept: GoBuildMeshInstance = pair.base if weight == 0.0 else pair.other
		var places: Array[Vector3] = _ends(kept, kept.selection.get_selected_edges()[0])
		var joined: Array[int] = pair.merge(pair.base.go_build_mesh, weight)
		assert_int(joined.size()).is_equal(1)
		for place: Vector3 in _ends(pair.base, joined[0]):
			assert_bool(places.any(func(other: Vector3) -> bool:
					return other.is_equal_approx(place))).is_true()


func test_bridge_joins_faces_of_two_meshes() -> void:
	_first = _add(CubeGenerator.generate(2.0, 2.0, 2.0), Transform3D.IDENTITY)
	_second = _add(CubeGenerator.generate(2.0, 2.0, 2.0),
			Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(4, 0, 0)))
	_first.partners.add(_second)
	_first.selection.set_mode(SelectionManager.Mode.FACE)
	for node: GoBuildMeshInstance in [_first, _second]:
		var to: Vector3 = Vector3.RIGHT if node == _first else Vector3.LEFT
		for fi: int in node.go_build_mesh.faces.size():
			var normal: Vector3 = node.go_build_mesh.compute_face_normal(node.go_build_mesh.faces[fi])
			if (node.global_basis * normal).dot(to) > 0.9:
				node.selection.select_face(fi)
	var found: Array[GoBuildMeshInstance] = GoBuildMeshPair.find(
			_first, GoBuildMeshPair.count_face_groups)
	assert_int(found.size()).is_equal(2)
	var pair := GoBuildMeshPair.new(found)
	assert_str(pair.find_problem()).is_empty()
	assert_int(pair.bridge(pair.base.go_build_mesh).size()).is_equal(4)
	assert_int(pair.base.go_build_mesh.faces.size()).is_equal(14)
	assert_float(absf(_volume(pair.base.go_build_mesh))).is_equal_approx(
			6.0 * 24.0, 1e-2)

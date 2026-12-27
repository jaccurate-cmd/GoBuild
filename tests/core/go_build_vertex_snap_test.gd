## Tests for [GoBuildVertexSnap] and for drags that snap to vertices with Alt.
@tool
extends GdUnitTestSuite

const _SNAP_SCRIPT := preload("res://addons/go_build/core/go_build_vertex_snap.gd")
const _OP := preload("res://addons/go_build/core/go_build_drag_operation.gd")
const _CONTROLLER_SCRIPT := preload("res://addons/go_build/core/go_build_drag_controller.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")

var _viewport: SubViewport
var _camera: Camera3D
var _node: GoBuildMeshInstance
var _other: GoBuildMeshInstance


func before_test() -> void:
	_viewport = auto_free(SubViewport.new())
	_viewport.size = Vector2i(1200, 800)
	add_child(_viewport)
	_camera = Camera3D.new()
	_viewport.add_child(_camera)
	_camera.look_at_from_position(Vector3(4, 5, 12), Vector3(2, 0, 0))
	_node = _add_cube(Vector3.ZERO)
	_other = _add_cube(Vector3(4.13, 0.37, 0.21))


func after_test() -> void:
	_hold_alt(false)


func _add_cube(at: Vector3) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	_viewport.add_child(node)
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	node.position = at
	return node


func _hold_alt(down: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_ALT
	key.pressed = down
	Input.parse_input_event(key)
	Input.flush_buffered_events()


func _find(at: Vector3, moved: Dictionary = {}) -> Vector3:
	return GoBuildVertexSnap.find(
			_camera, _camera.unproject_position(at), [_node, _other], _node, moved)


## Drag [param handle] from the middle of the cube to where [param to] is seen.
func _drag(handle: int, to: Vector3) -> Vector3:
	var initial: Dictionary = {}
	for vi: int in _node.go_build_mesh.vertices.size():
		initial[vi] = _node.go_build_mesh.vertices[vi]
	var op := GoBuildDragOperation.create_for_gizmo_handle(
			_node, handle, initial, _node.go_build_mesh.take_snapshot(), "",
			0.25, 15.0, 0.1, GoBuildDragOperation.SnapMode.WORLD_GRID, {}, 0.0, true, false)
	op.press_position = _camera.unproject_position(_node.position)
	op.snap_to_grid = true
	op.snap_meshes = [_node, _other]
	var controller := GoBuildDragController.new()
	controller.begin(op)
	var way: Vector2 = _camera.unproject_position(to) - op.press_position
	for i: int in 10:
		controller.handle_motion_raw(way / 10.0, false, false, _camera)
	var move: Vector3 = _node.global_basis * op._gizmo_cumulative_translate
	controller.cancel()
	return move


func test_finds_vertices_of_other_meshes_but_not_those_that_move() -> void:
	var there: Vector3 = _other.position + Vector3(1, 1, 1)
	assert_vector(_find(there)).is_equal(there)
	assert_vector(_find(Vector3.ONE)).is_equal(Vector3.ONE)
	var all: Dictionary = {}
	for vi: int in _node.go_build_mesh.vertices.size():
		all[vi] = true
	assert_bool(_find(Vector3.ONE, all).is_finite()).is_false()
	assert_bool(_find(Vector3(0.5, 0.1, 1)).is_finite()).is_false()
	_other.visible = false
	assert_bool(_find(there).is_finite()).is_false()


func test_the_front_one_counts_of_vertices_behind_each_other() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 12.0
	_camera.look_at_from_position(Vector3(0, 0, 12), Vector3.ZERO)
	assert_vector(_find(Vector3(1, 1, -1))).is_equal(Vector3(1, 1, 1))


func test_vertices_behind_faces_do_not_count() -> void:
	assert_bool(_find(Vector3(-1, -1, -1)).is_finite()).is_false()
	var there: Vector3 = _other.position + Vector3(-1, 1, 1)
	assert_vector(_find(there)).is_equal(there)
	var wall: GoBuildMeshInstance = _add_cube(Vector3(3.5, 4, 9))
	var at: Vector2 = _camera.unproject_position(there)
	assert_bool(GoBuildVertexSnap.find(
			_camera, at, [_node, _other, wall]).is_finite()).is_false()
	wall.visible = false
	assert_vector(GoBuildVertexSnap.find(_camera, at, [_node, _other, wall])).is_equal(there)


func test_faces_turned_away_and_hidden_faces_cover_nothing() -> void:
	for fi: int in _node.go_build_mesh.faces.size():
		_node.go_build_mesh.faces[fi].hidden = true
	_node.go_build_mesh.faces[0].hidden = false
	_node.go_build_mesh.faces[0].vertex_indices.reverse()
	_node.bake()
	# Look at that face from behind, with one of its corners in front of the camera.
	var ring: Array[int] = _node.go_build_mesh.faces[0].vertex_indices
	var normal: Vector3 = _node.go_build_mesh.compute_face_normal(_node.go_build_mesh.faces[0])
	var middle: Vector3 = _node.go_build_mesh.compute_centroid(ring)
	_camera.look_at_from_position(
			middle - normal * 6.0 + Vector3(0.3, 0.2, 0.1), middle, Vector3(0.1, 1, 0.2))
	assert_bool(GoBuildVertexSnap.is_seen(_camera, middle + normal, [_node])).is_true()
	_node.set_edit_cull_override(true)
	assert_bool(GoBuildVertexSnap.is_seen(_camera, middle + normal, [_node])).is_false()


func test_what_is_dragged_does_not_cover_the_target() -> void:
	var mesh: GoBuildMesh = _node.go_build_mesh
	var all: Dictionary = {}
	for vi: int in mesh.vertices.size():
		all[vi] = mesh.vertices[vi]
	var behind := Vector3(-1, -1, -1)
	var nodes: Array[GoBuildMeshInstance] = [_node]
	# The whole mesh gets out of the way, but not when only one corner moves.
	assert_bool(GoBuildVertexSnap.is_seen(_camera, behind, nodes, _node,
			GoBuildVertexSnap.MovedCover.new(_node, all))).is_true()
	var corner: Dictionary = {}
	for vi: int in all:
		if all[vi].is_equal_approx(Vector3.ONE):
			corner[vi] = all[vi]
	var cover := GoBuildVertexSnap.MovedCover.new(_node, corner)
	for vi: int in corner:
		mesh.vertices[vi] = Vector3(1.1, 1.2, 1.1)
	assert_bool(GoBuildVertexSnap.is_seen(_camera, behind, nodes, _node, cover)).is_false()


func test_what_a_drag_uncovers_can_be_snapped_to_and_is_kept() -> void:
	_other.position = Vector3(0, 0.2, -4)
	_camera.look_at_from_position(Vector3(0.2, 0.5, 10), Vector3.ZERO)
	var there: Vector3 = _other.position + Vector3(0.9999, 1, 1)
	there.x = 1.0
	var at: Vector2 = _camera.unproject_position(there)
	var mesh: GoBuildMesh = _node.go_build_mesh
	var top: Dictionary = {}
	for vi: int in mesh.vertices.size():
		if mesh.vertices[vi].y > 0.0:
			top[vi] = mesh.vertices[vi] + Vector3(0, 3, 0)
			mesh.vertices[vi] = top[vi]
	var cover := GoBuildVertexSnap.MovedCover.new(_node, top)
	var nodes: Array[GoBuildMeshInstance] = [_node, _other]
	assert_bool(GoBuildVertexSnap.find(
			_camera, at, nodes, _node, top, cover).is_finite()).is_false()
	for vi: int in top:
		mesh.vertices[vi].y = -0.9
	assert_vector(GoBuildVertexSnap.find(
			_camera, at, nodes, _node, top, cover)).is_equal(there)
	for vi: int in top:
		mesh.vertices[vi].y = 4.0
	assert_vector(GoBuildVertexSnap.find(
			_camera, at, nodes, _node, top, cover)).is_equal(there)


func test_a_far_orthogonal_camera_sees_no_vertices_behind_thin_walls() -> void:
	_other.visible = false
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 6.0
	_camera.far = 4000.0
	_camera.look_at_from_position(Vector3(0, 0, 2000), Vector3.ZERO)
	assert_bool(GoBuildVertexSnap.is_seen(_camera, Vector3(0.5, 0.5, 0.95), [_node])).is_false()
	assert_bool(GoBuildVertexSnap.is_seen(_camera, Vector3(0.5, 0.5, 1), [_node])).is_true()


func test_a_sheet_with_two_sides_covers_from_both() -> void:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [Vector3(-2, -2, 0), Vector3(2, -2, 0), Vector3(2, 2, 0), Vector3(-2, 2, 0)]
	for ring: Array in [[0, 1, 2, 3], [3, 2, 1, 0]]:
		var face := GoBuildFace.new()
		face.vertex_indices.assign(ring)
		mesh.faces.append(face)
	mesh.rebuild_edges()
	_node.go_build_mesh = mesh
	for side: float in [-1.0, 1.0]:
		_camera.look_at_from_position(Vector3(0.4, 0.3, 5 * side), Vector3.ZERO)
		assert_bool(GoBuildVertexSnap.is_seen(
				_camera, Vector3(0.1, 0.2, -side), [_node])).is_false()


func test_a_round_sheet_with_two_sides_covers_everywhere() -> void:
	var mesh := GoBuildMesh.new()
	var ring: Array[int] = []
	for i: int in 12:
		mesh.vertices.append(Vector3(cos(i * TAU / 12), sin(i * TAU / 12), 0) * 2.0)
		ring.append(i)
	for k: int in 2:
		var face := GoBuildFace.new()
		face.vertex_indices.assign(ring)
		mesh.faces.append(face)
		ring.reverse()
	mesh.rebuild_edges()
	_node.go_build_mesh = mesh
	for side: float in [-1.0, 1.0]:
		_camera.look_at_from_position(Vector3(0.4, 0.3, 8 * side), Vector3.ZERO)
		for i: int in 200:
			var point: Vector3 = Vector3.RIGHT.rotated(Vector3.BACK, i * 0.7) * (i % 17) * 0.08
			assert_bool(GoBuildVertexSnap.is_seen(
					_camera, point - Vector3(0, 0, side * 0.3), [_node])).is_false()


func test_moves_end_level_with_the_vertex() -> void:
	_hold_alt(true)
	_node.rotation.y = 0.4
	_node.scale = Vector3(2, 1, 1)
	var to: Vector3 = _other.position + Vector3(1, 1, 1)
	var axis: Vector3 = _node.global_basis.x.normalized()
	var near := Vector3.ONE * 1e-3
	assert_vector(_drag(_OP.VIEW_PLANE_HANDLE_ID, to)).is_equal_approx(to, near)
	assert_vector(_drag(_OP.AXIS_HANDLE_OFFSET, to)).is_equal_approx(to.project(axis), near)
	assert_vector(_drag(_OP.PLANE_HANDLE_OFFSET + 2, to)).is_equal_approx(
			Vector3(to.x, 0, to.z), near)


func test_without_alt_or_a_vertex_the_grid_counts() -> void:
	var to: Vector3 = _other.position + Vector3(1, 1, 1)
	assert_float(fposmod(_drag(_OP.AXIS_HANDLE_OFFSET, to).x + 1e-4, 0.25)).is_less(1e-3)
	_hold_alt(true)
	assert_float(fposmod(_drag(_OP.AXIS_HANDLE_OFFSET, Vector3(2.1, 0, 0)).x + 1e-4, 0.25)) \
			.is_less(1e-3)

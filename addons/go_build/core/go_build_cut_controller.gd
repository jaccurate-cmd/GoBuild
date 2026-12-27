## Interactive cut (knife) tool — click points on a mesh to divide its faces along them.
##
## Modelled on the Edge Cut tool in s&box's Hammer.  The first point goes on a corner or an
## edge, the next ones also inside faces.  Between two points the cut goes in a straight line
## on the screen, across every face on the way; see [KnifeOperation].  Points go onto corners
## and edges that are near the mouse, and snap to [member grid].  With Shift they line up with
## the last point, and the cut goes straight around corners.
##
## The mesh is only changed when the cut is applied, as one undo step.
##
## Owned by [GoBuildPlugin]; armed by the Cut button in [GoBuildEdgeDrawer] or K.  The plugin
## routes viewport input here ahead of everything else.  [CutOverlay] draws the cut.
@tool
class_name GoBuildCutController
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _KNIFE_SCRIPT         := preload(
		"res://addons/go_build/mesh/operations/knife_operation.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _PICKING_SCRIPT       := preload("res://addons/go_build/core/picking_helper.gd")
const _VISIBLE_FACES_SCRIPT := preload("res://addons/go_build/core/visible_faces.gd")
const _HELPERS_SCRIPT       := preload("res://addons/go_build/core/go_build_transform_helpers.gd")
const _GRID_SCRIPT          := preload("res://addons/go_build/core/go_build_grid.gd")

## Screen distance within which a point goes onto a corner or an edge.
const _GRAB_PX: float = 10.0

var grid := GoBuildGrid.new()

var _node: GoBuildMeshInstance = null
var _commit_fn: Callable = Callable()
## Made when it is first needed, because that takes a while on a large mesh.
var _knife: KnifeOperation = null:
	get:
		if _knife == null and is_instance_valid(_node) and _node.go_build_mesh != null:
			_knife = KnifeOperation.new(_node.go_build_mesh)
		return _knife
## The cut before each of its points, to go back to.  See [method KnifeOperation.save].
var _history: Array[Dictionary] = []

## Where a click would put a point, or [code]null[/code], and the way there.
var _hover: KnifeOperation.Spot = null
var _steps: Array[KnifeOperation.Step] = []
var _hover_normal: Vector3 = Vector3.UP
## The normal, in mesh space, of the plane in which the hover is lined up with the last point.
var _line_up_normal: Vector3 = Vector3.ZERO

var _mouse: Vector2 = Vector2.ZERO
var _last_camera: Camera3D = null


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

## Arm the tool on [param node].  [param commit_fn] is called as
## [code]commit_fn(mesh, edges)[/code] when a cut is applied, with the new mesh and its edges
## along the cut; the owner is responsible for wrapping it in undo/redo.
func start(node: GoBuildMeshInstance, commit_fn: Callable) -> void:
	_node = node
	_commit_fn = commit_fn
	_last_camera = null
	reset_cut()


## Leave the tool without applying the cut.
func cancel() -> void:
	_node = null
	_commit_fn = Callable()
	_last_camera = null
	reset_cut()


## Drop the points without leaving the tool.  Also call this when the mesh was changed by
## something else, such as an undo.
func reset_cut() -> void:
	_history.clear()
	_forget_hover()
	_knife = null


func is_active() -> bool:
	return _node != null


## Where to show the grid, as a point and the normal of the plane, or empty.
func grid_spot() -> Array[Vector3]:
	if _hover == null:
		return []
	return [_node.global_transform * _hover.position, _hover_normal]


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

## Route a viewport event to the tool.  Returns 1 when it was consumed.  Mouse motion is not,
## so camera navigation keeps working.
func handle_input(camera: Camera3D, event: InputEvent) -> int:
	if not is_instance_valid(_node) or _knife == null:
		return 0
	if camera != null:
		_last_camera = camera
	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	if event is InputEventMouse:
		_mouse = event.position
	if event is InputEventMouseMotion:
		_point_at_mouse(event.ctrl_pressed, event.shift_pressed)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_point_at_mouse(event.ctrl_pressed, event.shift_pressed)
			_place_point()
		return 1
	return 0


func _handle_key(key: InputEventKey) -> int:
	# The event of a modifier does not always count the key itself.
	if key.keycode == KEY_CTRL:
		_point_at_mouse(key.pressed, key.shift_pressed)
		return 0
	if key.keycode == KEY_SHIFT:
		_point_at_mouse(key.ctrl_pressed, key.pressed)
		return 0
	if key.echo and key.get_keycode_with_modifiers() in [KEY_BACKSPACE, KEY_MASK_CTRL | KEY_Z]:
		return 1  # Or the editor would undo what was done before the cut.
	if not key.pressed or key.echo:
		return 0
	var code: int = key.get_keycode_with_modifiers()
	if key.keycode != KEY_Z:
		code &= ~KEY_MASK_SHIFT  # It may still be held from lining up.
	match code:
		KEY_ESCAPE:
			if _knife.has_begun():
				reset_cut()
			else:
				cancel()
		KEY_ENTER, KEY_KP_ENTER:
			if _commit():
				cancel()
		KEY_SPACE:
			_commit()
		KEY_BACKSPACE, KEY_MASK_CTRL | KEY_Z:
			if _history.is_empty():
				return 0  # Undoes what was done before.
			_knife.restore(_history.pop_back())
			_point_at_mouse(key.ctrl_pressed and key.keycode != KEY_Z, key.shift_pressed)
		_:
			return 0
	return 1


func _place_point() -> void:
	if _hover == null or (_knife.has_begun() and _steps.is_empty()):
		return
	_history.append(_knife.save())
	if not _knife.has_begun():
		_knife.begin(_hover)
	else:
		_knife.advance(_steps)
	_steps = []


## Hand the cut to the owner and get ready for the next one.
func _commit() -> bool:
	if not _knife.is_changed():
		return false
	var done: KnifeOperation = _knife
	reset_cut()
	if _commit_fn.is_valid():
		_commit_fn.call(done.mesh, done.cut_edges())
	# The owner changed the mesh.
	reset_cut()
	return true


# ---------------------------------------------------------------------------
# Picking
# ---------------------------------------------------------------------------

func _forget_hover() -> void:
	_hover = null
	_steps = []
	_line_up_normal = Vector3.ZERO


func _point_at_mouse(is_ctrl_held: bool, is_shift_held: bool) -> void:
	_forget_hover()
	if not is_instance_valid(_last_camera):
		return
	var step: float = grid.step(is_ctrl_held)
	_hover = _pick_lined_up(_last_camera, _mouse, step) \
			if is_shift_held and _knife.has_begun() else _pick(_last_camera, _mouse, step)
	if _hover == null or not _knife.has_begun():
		return
	_steps = _knife.trace(_view_of(_last_camera), _hover, _line_up_normal)


## How [param camera] looks at the mesh.
func _view_of(camera: Camera3D) -> KnifeOperation.View:
	var to_mesh: Transform3D = _node.global_transform.affine_inverse()
	return KnifeOperation.View.new(
			to_mesh * camera.global_position,
			to_mesh.basis * -camera.global_basis.z,
			camera.projection == Camera3D.PROJECTION_ORTHOGONAL)


## The place under the mouse: a corner or an edge near it, or else, after the first point, in
## the face there.  With [param step], places on edges and in faces snap to the grid.
func _pick(camera: Camera3D, at: Vector2, step: float) -> KnifeOperation.Spot:
	var mesh: GoBuildMesh = _knife.mesh
	var fi: int = PickingHelper.find_nearest_face(camera, at, _node, mesh, true)
	if fi != -1:
		_hover_normal = _world_normal(fi)
	var vertex: int = PickingHelper.find_nearest_vertex(
			camera, at, _node, mesh, _GRAB_PX, true)
	if vertex != -1 and _is_seen(camera, mesh.vertices[vertex]):
		return _knife.vertex_spot(vertex)
	var edge: int = PickingHelper.find_nearest_edge(camera, at, _node, mesh, _GRAB_PX, true)
	if edge != -1:
		var spot: KnifeOperation.Spot = _pick_on_edge(camera, at, edge, step)
		if _is_seen(camera, spot.position):
			return spot
	if fi == -1 or not _knife.has_begun():
		return null
	var point: Vector3 = PickingHelper.nearest_face_world_hit(camera, at, _node, mesh, true)
	var to_mesh: Transform3D = _node.global_transform.affine_inverse()
	if step > 0.0:
		var snapped: KnifeOperation.Spot = _knife.face_spot(
				fi, to_mesh * GoBuildTransformHelpers.snap_to_plane_grid(
				point, Plane(_hover_normal, point), step))
		if snapped != null:
			return snapped
	return _knife.face_spot(fi, to_mesh * point)


## The place nearest to the mouse that is lined up with the last point: along a world axis, or
## square to the edge or the line that the last point is on.
func _pick_lined_up(camera: Camera3D, at: Vector2, step: float) -> KnifeOperation.Spot:
	var last: Vector3 = _node.global_transform * _knife.path[-1]
	var normals: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	for direction: Vector3 in _knife.directions():
		normals.append((_node.global_basis * direction).normalized())
	var view: KnifeOperation.View = _view_of(camera)
	var places: Dictionary = _faces_near(camera, at)
	var nearest: float = INF
	var result: KnifeOperation.Spot = null
	for normal: Vector3 in normals:
		var plane := Plane(normal, last)
		var mesh_normal: Vector3 = (_node.global_transform.affine_inverse() * plane).normal
		if not _knife.can_go_along(view, mesh_normal):
			continue
		for fi: int in places:
			var hit: Vector3 = _hit_on_face(camera, places[fi], fi)
			var on_line: Vector3 = _onto_line(plane, hit, _world_normal(fi))
			if not on_line.is_finite() or hit.distance_to(on_line) > nearest - 1e-4:
				continue
			var there: int = fi
			if _knife.face_spot(fi, _to_mesh(on_line)) == null \
					and not camera.is_position_behind(on_line):
				# The line passes this face, so look in the one that it is on.  A ray exactly
				# at an edge can miss both of its faces, so stay a little on this side.
				var seen_at: Vector2 = camera.unproject_position(on_line).move_toward(
						places[fi], 0.5)
				var other: int = PickingHelper.find_nearest_face(
						camera, seen_at, _node, _knife.mesh, true)
				var other_line := Vector3.INF
				if other != -1:
					other_line = _onto_line(
							plane, _hit_on_face(camera, seen_at, other), _world_normal(other))
				if other_line.is_finite():
					there = other
					on_line = other_line
			var spot: KnifeOperation.Spot = _spot_on_line(camera, there, plane, on_line, step)
			if spot == null:
				continue
			# How far the mouse is from the line, or from its end if it is beyond that.
			var distance: float = hit.distance_to(on_line)
			if _knife.face_spot(there, _to_mesh(on_line)) == null:
				distance = hit.distance_to(_node.global_transform * spot.position)
			if distance < nearest - 1e-4:
				nearest = distance
				result = spot
				_line_up_normal = mesh_normal
				_hover_normal = _world_normal(there)
	return result


## The face at [param at] and those at an edge near it, as face → where to look at it on the
## screen.  The faces at an edge are looked at just beside that edge.
func _faces_near(camera: Camera3D, at: Vector2) -> Dictionary:
	var mesh: GoBuildMesh = _knife.mesh
	var result: Dictionary = {}
	var under: int = PickingHelper.find_nearest_face(camera, at, _node, mesh, true)
	if under != -1:
		result[under] = at
	var edge: int = PickingHelper.find_nearest_edge(camera, at, _node, mesh, _GRAB_PX, true)
	if edge == -1:
		return result
	var on_edge: Vector3 = _pick_on_edge(camera, at, edge, 0.0).position
	var in_world: Vector3 = _node.global_transform * on_edge
	for fi: int in mesh.edges[edge].face_indices:
		var normal: Vector3 = _world_normal(fi)
		if normal.dot(_away(camera, in_world)) >= 0.0 or result.keys().any(
				func(other: int) -> bool: return _world_normal(other).distance_to(normal) < 1e-3):
			continue  # Turned away, or in the plane of one that is there already.
		if not _is_seen(camera, on_edge):
			break
		var middle: Vector3 = _node.global_transform * mesh.compute_centroid(
				mesh.faces[fi].vertex_indices)
		if not camera.is_position_behind(middle):
			result[fi] = camera.unproject_position(in_world).move_toward(
					camera.unproject_position(middle), 1.0)
	return result


## Where the mouse at [param at] meets face [param fi], which is under it.
func _hit_on_face(camera: Camera3D, at: Vector2, fi: int) -> Vector3:
	var corner: Vector3 = _knife.mesh.vertices[_knife.mesh.faces[fi].vertex_indices[0]]
	var hit: Variant = Plane(_world_normal(fi), _node.global_transform * corner).intersects_ray(
			camera.project_ray_origin(at), camera.project_ray_normal(at))
	return hit if hit != null else Vector3.INF


## [param point] of a face with [param normal], moved over the face to where it meets
## [param plane].  Infinite if the face runs along the plane.
static func _onto_line(plane: Plane, point: Vector3, normal: Vector3) -> Vector3:
	var across: Vector3 = plane.normal.slide(normal)
	if across.length() < 1e-3:
		return Vector3.INF
	return point - across * plane.distance_to(point) / across.dot(plane.normal)


## The place for [param point], which is where face [param fi] meets [param plane]: where that
## line meets an edge if this is near or the point is outside, or else inside the face.
func _spot_on_line(camera: Camera3D, fi: int, plane: Plane, point: Vector3,
		step: float) -> KnifeOperation.Spot:
	var inside: KnifeOperation.Spot = _knife.face_spot(fi, _to_mesh(point))
	var best := Vector3.INF
	var best_edge: int = -1
	for ei: int in _knife.mesh.edges_of_face(fi):
		var edge: GoBuildEdge = _knife.mesh.edges[ei]
		var a: Vector3 = _node.global_transform * _knife.mesh.vertices[edge.vertex_a]
		var b: Vector3 = _node.global_transform * _knife.mesh.vertices[edge.vertex_b]
		# Rounding must not hide a corner on the plane.
		var from_a: float = snappedf(plane.distance_to(a), 1e-4)
		var from_b: float = snappedf(plane.distance_to(b), 1e-4)
		if from_a == from_b or from_a * from_b > 0.0:
			continue
		var crossing: Vector3 = a.lerp(b, plane.distance_to(a) \
				/ (plane.distance_to(a) - plane.distance_to(b)))
		if best_edge == -1 or crossing.distance_to(point) < best.distance_to(point):
			best = crossing
			best_edge = ei
	if best_edge != -1 and (inside == null or camera.unproject_position(best).distance_to(
			camera.unproject_position(point)) < _GRAB_PX):
		return _knife.edge_spot(best_edge, _to_mesh(best))
	if inside == null or step <= 0.0:
		return inside
	var last: Vector3 = _node.global_transform * _knife.path[-1]
	var along: Vector3 = plane.normal.cross(_world_normal(fi)).normalized()
	var middle: Vector3 = point + along * along.dot(last - point)
	var reach: Vector3 = along * (middle.distance_to(point) + step * 2.0)
	var snapped: KnifeOperation.Spot = _knife.face_spot(
			fi, _to_mesh(snap_to_edge(point, middle - reach, middle + reach, step)))
	return snapped if snapped != null else inside


func _to_mesh(point: Vector3) -> Vector3:
	return _node.global_transform.affine_inverse() * point


func _world_normal(fi: int) -> Vector3:
	return (_node.global_transform * Plane(
			_knife.mesh.compute_face_normal(_knife.mesh.faces[fi]))).normal


## The direction in which [param camera] sees [param point].
static func _away(camera: Camera3D, point: Vector3) -> Vector3:
	return -camera.global_basis.z if camera.projection == Camera3D.PROJECTION_ORTHOGONAL \
			else point - camera.global_position


func _pick_on_edge(
		camera: Camera3D, at: Vector2, ei: int, step: float) -> KnifeOperation.Spot:
	var edge: GoBuildEdge = _knife.mesh.edges[ei]
	var a: Vector3 = _node.global_transform * _knife.mesh.vertices[edge.vertex_a]
	var b: Vector3 = _node.global_transform * _knife.mesh.vertices[edge.vertex_b]
	var from: Vector3 = camera.project_ray_origin(at)
	var point: Vector3 = Geometry3D.get_closest_points_between_segments(
			a, b, from, from + camera.project_ray_normal(at) * camera.far)[0]
	if step > 0.0:
		point = snap_to_edge(point, a, b, step)
	return _knife.edge_spot(ei, _node.global_transform.affine_inverse() * point)


## The place nearest to [param point] on the line from [param a] to [param b] that is on a grid
## line or in the middle.
static func snap_to_edge(point: Vector3, a: Vector3, b: Vector3, step: float) -> Vector3:
	var best: Vector3 = (a + b) * 0.5
	for axis: int in 3:
		var length: float = b[axis] - a[axis]
		if absf(length) < 1e-3:
			continue
		var t: float = (snappedf(point[axis], step) - a[axis]) / length
		var on_grid: Vector3 = a.lerp(b, t)
		if t >= 0.0 and t <= 1.0 \
				and on_grid.distance_to(point) < best.distance_to(point):
			best = on_grid
	return best


## Whether no face of the mesh is in front of [param point], which is in mesh space.
func _is_seen(camera: Camera3D, point: Vector3) -> bool:
	var in_world: Vector3 = _node.global_transform * point
	if camera.is_position_behind(in_world):
		return false
	var at: Vector2 = camera.unproject_position(in_world)
	var hit: Vector3 = PickingHelper.nearest_face_world_hit(
			camera, at, _node, _knife.mesh, true)
	var from: Vector3 = camera.project_ray_origin(at)
	var distance: float = from.distance_to(in_world)
	return not hit.is_finite() \
			or from.distance_to(hit) > distance - GoBuildVisibleFaces.tolerance(camera, distance)


# ---------------------------------------------------------------------------
# Overlay
# ---------------------------------------------------------------------------

## Screen-space data for [method CutOverlay.draw], or [code]{}[/code] when idle.
func overlay_data() -> Dictionary:
	if not is_instance_valid(_node) or _knife == null or not is_instance_valid(_last_camera):
		return {}
	var data: Dictionary = {
		"valid": not _knife.has_begun() or not _steps.is_empty() \
				or (_hover != null and _hover.position == _knife.path[-1]),
		"hint": hint_text(),
		"path": PackedVector2Array(),
	}
	var before: Variant = null
	for point: Vector3 in _knife.path:
		var after: Variant = _on_screen(point)
		if before != null and after != null:
			data["path"].append_array([before, after])
		before = after
	if before != null:
		data["has_anchor"] = true
		data["anchor"] = before
	if _hover != null:
		data["has_cursor"] = true
		data["cursor"] = _on_screen(_hover.position)
		if data["cursor"] == null:
			data.erase("has_cursor")
			data.erase("cursor")
	if not _steps.is_empty():
		var way := PackedVector2Array([before]) if before != null else PackedVector2Array()
		for step: KnifeOperation.Step in _steps:
			var end: Variant = _on_screen(step.to.position)
			if end != null:
				way.append(end)
		data["way"] = way
	return data


## Where [param point] of the mesh is seen, or [code]null[/code] behind the camera.
func _on_screen(point: Vector3) -> Variant:
	var in_world: Vector3 = _node.global_transform * point
	return null if _last_camera.is_position_behind(in_world) \
			else _last_camera.unproject_position(in_world)


func hint_text() -> String:
	if _knife == null:
		return ""
	if not _knife.has_begun():
		return "Cut — Click an edge or a corner to start | %s | Esc: exit" % grid.hint()
	var keys: String = "Shift: line up | Enter: apply | Space: apply and continue" \
			+ " | Backspace: undo point"
	if _knife.is_inside_face():
		keys = "End on an edge to cut this face | " + keys
	return "Cut — Click the next point | %s | %s | Esc: cancel" % [keys, grid.hint()]

## Shared pure helpers for drag/gizmo math and selection expansion.
##
## This class intentionally extends RefCounted (not editor-only types) so
## static helpers are safe to call in headless tests and CI script-scan passes.
@tool
class_name GoBuildTransformHelpers
extends RefCounted

# Self-preloads (dependency order).
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _EDGE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _SEL_MGR_SCRIPT       := preload("res://addons/go_build/core/selection_manager.gd")
const _TEXTURE_LOCK_SCRIPT  := preload("res://addons/go_build/uv/texture_lock.gd")


## Return the grid-snap step: [param snap_step_override] if it is positive, otherwise
## the Translate Snap from the 3D editor's Configure Snap dialog.
## Outside the editor (headless / tests) that falls back to [code]1.0[/code].
static func get_snap_step(snap_step_override: float = -1.0) -> float:
	if snap_step_override > 0.0:
		return snap_step_override
	if not Engine.is_editor_hint():
		return 1.0
	var step: float = EditorInterface.get_node_3d_translate_snap()
	# Godot reports a tenth of the step while Shift is held.  Here Shift has other
	# jobs, such as Extrude, that must not change the grid.
	if Input.is_key_pressed(KEY_SHIFT):
		step *= 10.0
	return maxf(step, 0.001)


## Index of the grid size in [param presets] one step finer ([param direction] < 0) or
## coarser than [param current], or [code]-1[/code] at the end of the list.
## Presets are in ascending order; entries that are not positive are skipped.
static func next_snap_preset(
		presets: Array[float], current: float, direction: int) -> int:
	var found: int = -1
	for i: int in presets.size():
		if presets[i] <= 0.0 or is_equal_approx(presets[i], current):
			continue
		if direction > 0 and presets[i] > current:
			return i
		if direction < 0 and presets[i] < current:
			found = i
	return found


static func is_along_grid(direction: Vector3) -> bool:
	return absf(direction[direction.abs().max_axis_index()]) > 0.9999


## The world axis closest to [param view] of those at right angles to [param along], which has
## to follow the grid, or of all of them.  It is the normal of the plane that shows a grid best.
static func facing_axis(view: Vector3, along: Vector3 = Vector3.ZERO) -> Vector3:
	var sizes: Vector3 = view.abs()
	if along != Vector3.ZERO:
		sizes[along.abs().max_axis_index()] = -1.0
	return get_local_axis(sizes.max_axis_index())


## [param move], a move from [param start], changed so that it ends on the grid, measured along
## each of [param directions].  Nothing moves in any other direction.  Directions that do not
## follow the grid have no lines to end on, so there the distance is snapped instead.
static func snap_move(
		start: Vector3, move: Vector3, directions: Array[Vector3], step: float) -> Vector3:
	var result: Vector3 = Vector3.ZERO
	for direction: Vector3 in directions:
		var from: float = 0.0
		if is_along_grid(direction):
			from = start.dot(direction)
		result += direction * (snappedf(from + move.dot(direction), step) - from)
	return result


## Snap [param point], which lies on [param plane], to the world grid while staying on
## the plane: the nearest point where a grid line passes through it.  On a plane along
## the grid that is a grid corner.
static func snap_to_plane_grid(point: Vector3, plane: Plane, step: float) -> Vector3:
	var best: Vector3 = point
	var best_distance: float = INF
	for axis: int in 3:
		# Grid lines that run along the plane never pass through it.
		if absf(plane.normal[axis]) < 1e-3:
			continue
		var u: int = (axis + 1) % 3
		var v: int = (axis + 2) % 3
		for corner: int in 4:
			var on_line: Vector3 = point
			on_line[u] = (floorf(point[u] / step) + (corner & 1)) * step
			on_line[v] = (floorf(point[v] / step) + (corner >> 1)) * step
			on_line[axis] -= plane.distance_to(on_line) / plane.normal[axis]
			var distance: float = point.distance_squared_to(on_line)
			if distance < best_distance:
				best_distance = distance
				best = on_line
	return best


## Return the local-space unit vector for axis index 0=X, 1=Y, 2=Z.
static func get_local_axis(axis_idx: int) -> Vector3:
	match axis_idx:
		0: return Vector3.RIGHT
		1: return Vector3.UP
		2: return Vector3.BACK
	return Vector3.ZERO


## Project a screen position onto a world-space axis line through [param axis_origin]
## along [param axis_dir]. Returns the parametric t value along the axis.
## Derived from the line-to-line closest-approach formula.
static func project_to_axis(
		camera: Camera3D,
		screen_pos: Vector2,
		axis_origin: Vector3,
		axis_dir: Vector3,
) -> float:
	var cam_origin: Vector3 = camera.project_ray_origin(screen_pos)
	var cam_dir: Vector3   = camera.project_ray_normal(screen_pos)
	var r: Vector3 = axis_origin - cam_origin
	var b: float   = axis_dir.dot(cam_dir)
	var c: float   = axis_dir.dot(r)
	var f: float   = cam_dir.dot(r)
	var denom: float = 1.0 - b * b
	if absf(denom) < 1e-7:
		return 0.0
	return (b * f - c) / denom


## Project a screen position onto a world-space plane defined by [param plane_origin]
## and [param plane_normal]. Returns the 3D hit point, or [code]Vector3.INF[/code]
## if the camera ray is parallel to the plane or hits from behind.
static func project_to_plane(
		camera: Camera3D,
		screen_pos: Vector2,
		plane_origin: Vector3,
		plane_normal: Vector3,
) -> Vector3:
	return ray_plane_intersect(
			camera.project_ray_origin(screen_pos),
			camera.project_ray_normal(screen_pos),
			plane_origin,
			plane_normal)


## Pure-math ray-plane intersection (no camera dependency).
## Returns [code]Vector3.INF[/code] when the ray is parallel to the plane or
## the intersection is behind [param ray_origin].
static func ray_plane_intersect(
		ray_origin: Vector3,
		ray_dir: Vector3,
		plane_origin: Vector3,
		plane_normal: Vector3,
) -> Vector3:
	var denom: float = plane_normal.dot(ray_dir)
	if abs(denom) < 1e-7:
		return Vector3.INF   # Ray is parallel to the plane.
	var t: float = plane_normal.dot(plane_origin - ray_origin) / denom
	if t < 0.0:
		return Vector3.INF   # Intersection is behind the camera.
	return ray_origin + ray_dir * t


## The point that the selection of [param node] and its partners is transformed around, where the
## handles are: its pivot, or the average of the corners of what is selected.  In mesh space.
## [constant Vector3.INF] if nothing is selected.
static func selection_center(node: GoBuildMeshInstance) -> Vector3:
	if node.selection.has_pivot():
		return node.selection.pivot
	var corners: Array[Vector3] = _selected_corners(node)
	if node.partners.has_any():
		var from_world: Transform3D = node.global_transform.affine_inverse()
		for partner: GoBuildMeshInstance in node.partners.list():
			var to_mesh: Transform3D = from_world * partner.global_transform
			for corner: Vector3 in _selected_corners(partner):
				corners.append(to_mesh * corner)
	if corners.is_empty():
		return Vector3.INF
	var sum := Vector3.ZERO
	for corner: Vector3 in corners:
		sum += corner
	return sum / corners.size()


## The corners of all selected elements of [param node], in mesh space.  Those that elements
## share come once for each.
static func _selected_corners(node: GoBuildMeshInstance) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var sel: SelectionManager = node.selection
	var gbm: GoBuildMesh = node.go_build_mesh
	if gbm == null:
		return result
	var corners: Array[int] = []
	match sel.get_mode():
		SelectionManager.Mode.VERTEX:
			corners = sel.get_selected_vertices()
		SelectionManager.Mode.EDGE:
			for ei: int in sel.get_selected_edges():
				if ei >= 0 and ei < gbm.edges.size():
					corners.append_array([gbm.edges[ei].vertex_a, gbm.edges[ei].vertex_b])
		SelectionManager.Mode.FACE:
			for fi: int in sel.get_selected_faces():
				if fi >= 0 and fi < gbm.faces.size():
					corners.append_array(gbm.faces[fi].vertex_indices)
	for vi: int in corners:
		if vi >= 0 and vi < gbm.vertices.size():
			result.append(gbm.vertices[vi])
	return result


## The vertices that the [param elements] of a mesh consist of, each once.  They are vertices,
## edges or faces, as [param mode] tells.  Indices that do not exist are left out.
static func vertices_of(
		mesh: GoBuildMesh, mode: SelectionManager.Mode, elements: Array[int]) -> Array[int]:
	var found: Dictionary = {}
	for index: int in elements:
		match mode:
			SelectionManager.Mode.VERTEX:
				found[index] = true
			SelectionManager.Mode.EDGE:
				if index >= 0 and index < mesh.edges.size():
					found[mesh.edges[index].vertex_a] = true
					found[mesh.edges[index].vertex_b] = true
			SelectionManager.Mode.FACE:
				if index >= 0 and index < mesh.faces.size():
					for vertex: int in mesh.faces[index].vertex_indices:
						found[vertex] = true
	var result: Array[int] = []
	result.assign(found.keys())
	return result


## Put each vertex of the selection of [param node] where [param place] tells, both in mesh
## space.  Does nothing if that is where they all are.  With [param locks_textures], faces
## take their textures along; see [TextureLock].
static func place_selection(
		node: GoBuildMeshInstance, title: String, ur: Object, place: Callable,
		locks_textures: bool = false) -> void:
	var edit: Callable = _placing(node, place, locks_textures)
	if edit.is_valid():
		node.apply_operation(title, edit, ur)


## Like [method place_selection], for the selection of [param node] and of its partners, in one
## action.  [param place_for] returns the [code]place[/code] for the node that it is given.
static func place_selections(
		node: GoBuildMeshInstance, title: String, ur: Object, place_for: Callable,
		locks_textures: bool = false) -> void:
	var edits: Dictionary = {}
	for each: GoBuildMeshInstance in node.partners.all():
		var edit: Callable = _placing(each, place_for.call(each), locks_textures)
		if edit.is_valid():
			edits[each] = edit
	if edits.is_empty():
		return
	ur.create_action(title)
	for each: GoBuildMeshInstance in edits:
		ur.add_undo_method(each, "restore_and_bake", each.begin_edit())
		ur.add_do_method(each, "_do_operation", edits[each])
	ur.commit_action()


## The operation of [method place_selection], or an empty callable if nothing would move.
static func _placing(
		node: GoBuildMeshInstance, place: Callable, locks_textures: bool) -> Callable:
	var places: Dictionary = {}
	var moving: Array[int] = get_affected_vertex_indices(node)
	for index: int in moving:
		var from: Vector3 = node.go_build_mesh.vertices[index]
		var to: Vector3 = place.call(from)
		if to.distance_to(from) > 1e-5:
			places[index] = to
	if places.is_empty():
		return Callable()
	return func() -> void:
			var mesh: GoBuildMesh = node.go_build_mesh
			var lock := TextureLock.new(mesh, moving) if locks_textures else null
			for index: int in places:
				mesh.vertices[index] = places[index]
			if lock != null:
				lock.release()
			mesh.rebuild_coincident_groups()


## Like [method place_selection], and puts a pivot that the user placed where it belongs too.
static func place_selection_and_pivot(
		node: GoBuildMeshInstance, title: String, ur: Object, place: Callable) -> void:
	place_selection(node, title, ur, place)
	if node.selection.has_pivot():
		node.selection.pivot = place.call(node.selection.pivot)
		node.update_gizmos()


## Collect unique vertex indices affected by the current selection on [param node],
## then expand each to include all coincident partners from
## [member GoBuildMesh.coincident_groups].
static func get_affected_vertex_indices(node: GoBuildMeshInstance) -> Array[int]:
	var sel: SelectionManager = node.selection
	var gbm: GoBuildMesh = node.go_build_mesh
	if gbm == null:
		return []

	# Step 1: collect directly selected / implied vertex indices.
	var elements: Array[int] = []
	match sel.get_mode():
		SelectionManager.Mode.VERTEX: elements = sel.get_selected_vertices()
		SelectionManager.Mode.EDGE:   elements = sel.get_selected_edges()
		SelectionManager.Mode.FACE:   elements = sel.get_selected_faces()
	var result: Array[int] = vertices_of(gbm, sel.get_mode(), elements)

	# Step 2: expand to coincident partners.
	if gbm.coincident_groups.size() == gbm.vertices.size():
		var groups_needed: Dictionary = {}
		for idx: int in result:
			if idx >= 0 and idx < gbm.coincident_groups.size():
				groups_needed[gbm.coincident_groups[idx]] = true

		var already_included: Dictionary = {}
		for idx: int in result:
			already_included[idx] = true

		for idx: int in gbm.vertices.size():
			if gbm.coincident_groups[idx] in groups_needed and not already_included.has(idx):
				result.append(idx)
				already_included[idx] = true

	return result
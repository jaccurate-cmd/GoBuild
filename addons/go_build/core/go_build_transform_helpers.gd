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


## Collect unique vertex indices affected by the current selection on [param node],
## then expand each to include all coincident partners from
## [member GoBuildMesh.coincident_groups].
static func get_affected_vertex_indices(node: GoBuildMeshInstance) -> Array[int]:
	var sel: SelectionManager = node.selection
	var gbm: GoBuildMesh = node.go_build_mesh
	if gbm == null:
		return []

	# Step 1: collect directly selected / implied vertex indices.
	var result: Array[int] = []
	match sel.get_mode():
		SelectionManager.Mode.VERTEX:
			result.assign(sel.get_selected_vertices())
		SelectionManager.Mode.EDGE:
			for eidx: int in sel.get_selected_edges():
				if eidx < 0 or eidx >= gbm.edges.size():
					continue
				var edge: GoBuildEdge = gbm.edges[eidx]
				if not result.has(edge.vertex_a):
					result.append(edge.vertex_a)
				if not result.has(edge.vertex_b):
					result.append(edge.vertex_b)
		SelectionManager.Mode.FACE:
			for fidx: int in sel.get_selected_faces():
				if fidx < 0 or fidx >= gbm.faces.size():
					continue
				for vidx: int in gbm.faces[fidx].vertex_indices:
					if not result.has(vidx):
						result.append(vidx)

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
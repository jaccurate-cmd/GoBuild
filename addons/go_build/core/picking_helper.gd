## Screen-space and ray-cast picking utilities for the GoBuild 3D viewport.
##
## Camera-dependent methods project mesh element positions into screen space
## using the editor camera; all distances are in pixels unless noted.
##
## The two pure-math helpers ([method point_to_segment_dist] and
## [method ray_triangle_intersect]) are public so they can be unit-tested
## independently of the Godot scene tree.
@tool
class_name PickingHelper
extends RefCounted

# ---------------------------------------------------------------------------
# Self-preloads — dependency order matters.
#
# Godot's startup scan processes addons/go_build/core/ alphabetically, which
# means it reaches picking_helper.gd ('pi') BEFORE mesh/ ('me').
# GoBuildFace, GoBuildEdge, GoBuildMesh, and GoBuildMeshInstance are therefore
# not yet registered when this script is first compiled.
# Explicit preloads here force the full dependency chain to resolve regardless
# of scan order — the same pattern used by go_build_gizmo.gd and go_build_panel.gd.
# ---------------------------------------------------------------------------
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _VISIBLE_FACES_SCRIPT := preload("res://addons/go_build/core/visible_faces.gd")

## Screen-space radius (px) within which a vertex handle is selectable.
## This constant is a fixed fallback used in headless / test contexts where
## no real camera viewport is available.  Runtime code calls
## [method compute_vertex_pick_radius_from_world] instead so the hitbox matches
## the drawn cube at every viewport size.
const VERTEX_PICK_RADIUS_PX: float = 12.0

## Half-size of the vertex cube widget in local mesh space.
## Centralised in [constant GoBuildConstants.VERTEX_CUBE_HALF].
const VERTEX_CUBE_HALF: float = GoBuildConstants.VERTEX_CUBE_HALF

## Gizmo scale factors — centralised in [GoBuildConstants].
const _GIZMO_SCREEN_FACTOR: float = GoBuildConstants.GIZMO_SCREEN_FACTOR
const _GIZMO_ORTHO_SCALE:   float = GoBuildConstants.GIZMO_ORTHO_SCALE

## Ratio of edge pick half-width to vertex cube half-size.
## Centralised in [constant GoBuildConstants.EDGE_PICK_RIBBON_RATIO].
const _EDGE_RIBBON_RATIO: float = GoBuildConstants.EDGE_PICK_RIBBON_RATIO

## Screen-space radius (px) fallback for headless / test contexts where
## no camera is available.
const EDGE_PICK_RADIUS_PX: float = 8.0

## Minimum pick radius below which we fall back to a comfortable floor.
## Prevents the pick target from becoming unusably tiny at extreme zoom.
## 10 px is roughly the size of a fingertip touch target on a standard display.
const _MIN_PICK_RADIUS_PX: float = 10.0

## Multiplier applied to the projected visual half-size for vertex picking.
##
## The projection measures the screen distance from cube centre to the (1,1,1)
## corner — this is the 3D diagonal on screen.  The drawn face diagonal varies
## with viewing angle but is always ≤ the 3D diagonal, so multiplying by
## [constant _CUBE_CIRCUMSCRIBE] guarantees the hit target covers the face.
##
## A value of 2.0 gives a click target twice the 3D diagonal (≈ 2.8× the face
## diagonal), which is comfortably generous and matches common DCC tool UX where
## the click target is noticeably larger than the drawn element.
const _CUBE_CIRCUMSCRIBE: float = 2.0

## Same multiplier for edge ribbon picking.  The prism has 3 faces so the
## visual extent is wider than a single flat ribbon; the multiplier can be
## slightly smaller than for vertices.
const _RIBBON_CIRCUMSCRIBE: float = 1.5


## Compute the vertex pick radius in pixels by projecting the visual cube
## corner to screen, accounting for the node's transform.
##
## Projects a local-space offset through the full global transform so that
## non-uniform scale and rotation are correctly reflected in the pick size.
## This guarantees the pick radius stays in sync with the drawn cube at
## every viewport resolution, zoom level, and camera mode.
##
## [param camera] is the editor camera.
## [param gt] is the node's global transform (local → world).
## [param local_pos] is the vertex position in local (mesh) space.
## [param gizmo_scale] is the world-space gizmo scale factor.
##
## Falls back to [constant VERTEX_PICK_RADIUS_PX] when the camera or its
## viewport is unavailable (headless / unit-test contexts).
static func compute_vertex_pick_radius_from_local(
		camera: Camera3D,
		gt: Transform3D,
		local_pos: Vector3,
		gizmo_scale: float,
) -> float:
	if camera == null:
		return VERTEX_PICK_RADIUS_PX
	var world_pos: Vector3 = gt * local_pos
	if not camera.is_position_in_frustum(world_pos):
		return VERTEX_PICK_RADIUS_PX
	var centre_screen: Vector2 = camera.unproject_position(world_pos)
	# Project a local-space corner offset through the full global transform.
	# This correctly accounts for rotation and non-uniform scale.
	var corner_local: Vector3 = local_pos + Vector3.ONE * (VERTEX_CUBE_HALF * gizmo_scale)
	var corner_world: Vector3 = gt * corner_local
	if not camera.is_position_in_frustum(corner_world):
		return _fallback_vertex_pick_radius(camera)
	var corner_screen: Vector2 = camera.unproject_position(corner_world)
	var projected_half_px: float = centre_screen.distance_to(corner_screen)
	var pick_r: float = maxf(projected_half_px * _CUBE_CIRCUMSCRIBE, _MIN_PICK_RADIUS_PX)
	return pick_r


## Compatibility wrapper: compute pick radius from a world-space position.
## Used by callers that don't have a local position.
## Prefers [method compute_vertex_pick_radius_from_local] when the local
## position and transform are available.
static func compute_vertex_pick_radius_from_world(
		camera: Camera3D,
		world_pos: Vector3,
		gizmo_scale: float,
) -> float:
	if camera == null:
		return VERTEX_PICK_RADIUS_PX
	if not camera.is_position_in_frustum(world_pos):
		return VERTEX_PICK_RADIUS_PX
	var centre_screen: Vector2 = camera.unproject_position(world_pos)
	var corner_world: Vector3 = world_pos + Vector3.ONE * (VERTEX_CUBE_HALF * gizmo_scale)
	if not camera.is_position_in_frustum(corner_world):
		return _fallback_vertex_pick_radius(camera)
	var corner_screen: Vector2 = camera.unproject_position(corner_world)
	var projected_half_px: float = centre_screen.distance_to(corner_screen)
	var pick_r: float = maxf(projected_half_px * _CUBE_CIRCUMSCRIBE, _MIN_PICK_RADIUS_PX)
	return pick_r


## Compute the edge pick radius in pixels by projecting a local-space offset
## through the node's transform, matching the ribbon half-width.
static func compute_edge_pick_radius_from_local(
		camera: Camera3D,
		gt: Transform3D,
		local_pos: Vector3,
		gizmo_scale: float,
) -> float:
	if camera == null:
		return EDGE_PICK_RADIUS_PX
	var world_pos: Vector3 = gt * local_pos
	if not camera.is_position_in_frustum(world_pos):
		return EDGE_PICK_RADIUS_PX
	var centre_screen: Vector2 = camera.unproject_position(world_pos)
	var edge_local: Vector3 = local_pos + Vector3.ONE * (
			VERTEX_CUBE_HALF * _EDGE_RIBBON_RATIO * gizmo_scale)
	var edge_world: Vector3 = gt * edge_local
	if not camera.is_position_in_frustum(edge_world):
		return _fallback_edge_pick_radius(camera)
	var edge_screen: Vector2 = camera.unproject_position(edge_world)
	var projected_half_px: float = centre_screen.distance_to(edge_screen)
	var pick_r: float = maxf(projected_half_px * _RIBBON_CIRCUMSCRIBE, _MIN_PICK_RADIUS_PX)
	return pick_r


## Compatibility wrapper: compute edge pick radius from a world-space position.
static func compute_edge_pick_radius_from_world(
		camera: Camera3D,
		world_pos: Vector3,
		gizmo_scale: float,
) -> float:
	if camera == null:
		return EDGE_PICK_RADIUS_PX
	if not camera.is_position_in_frustum(world_pos):
		return EDGE_PICK_RADIUS_PX
	var centre_screen: Vector2 = camera.unproject_position(world_pos)
	var edge_world: Vector3 = world_pos + Vector3.ONE * (
			VERTEX_CUBE_HALF * _EDGE_RIBBON_RATIO * gizmo_scale)
	if not camera.is_position_in_frustum(edge_world):
		return _fallback_edge_pick_radius(camera)
	var edge_screen: Vector2 = camera.unproject_position(edge_world)
	var projected_half_px: float = centre_screen.distance_to(edge_screen)
	var pick_r: float = maxf(projected_half_px * _RIBBON_CIRCUMSCRIBE, _MIN_PICK_RADIUS_PX)
	return pick_r


## Formula-based fallback for headless/test contexts.
## Derived from the same constants used by the gizmo scale formula.
static func _fallback_vertex_pick_radius(camera: Camera3D) -> float:
	if camera == null:
		return VERTEX_PICK_RADIUS_PX
	var vp: Viewport = camera.get_viewport()
	if vp == null:
		return VERTEX_PICK_RADIUS_PX
	var h: float = vp.get_visible_rect().size.y
	if h < 1.0:
		return VERTEX_PICK_RADIUS_PX
	var half_px: float
	if camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		half_px = VERTEX_CUBE_HALF * _GIZMO_SCREEN_FACTOR * h * 0.5
	else:
		half_px = VERTEX_CUBE_HALF * _GIZMO_ORTHO_SCALE * h
	return maxf(half_px * _CUBE_CIRCUMSCRIBE, _MIN_PICK_RADIUS_PX)


static func _fallback_edge_pick_radius(camera: Camera3D) -> float:
	if camera == null:
		return EDGE_PICK_RADIUS_PX
	var vp: Viewport = camera.get_viewport()
	if vp == null:
		return EDGE_PICK_RADIUS_PX
	var h: float = vp.get_visible_rect().size.y
	if h < 1.0:
		return EDGE_PICK_RADIUS_PX
	var half_px: float
	if camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		half_px = VERTEX_CUBE_HALF * _EDGE_RIBBON_RATIO * _GIZMO_SCREEN_FACTOR * h * 0.5
	else:
		half_px = VERTEX_CUBE_HALF * _EDGE_RIBBON_RATIO * _GIZMO_ORTHO_SCALE * h
	return maxf(half_px * _RIBBON_CIRCUMSCRIBE, _MIN_PICK_RADIUS_PX)


## How far in front of [param camera] the nearest vertex is, or its near plane if that is
## further.
static func _nearest_depth(camera: Camera3D, gt: Transform3D, gbm: GoBuildMesh) -> float:
	if camera == null:
		return 0.0
	var ahead := Plane(-camera.global_basis.z.normalized(), camera.global_position)
	var depth: float = INF
	var bounds: AABB = gbm.get_bounds()
	for corner: int in 8:
		depth = minf(depth, ahead.distance_to(gt * bounds.get_endpoint(corner)))
	return maxf(depth, camera.near)


## At least the largest pick radius that any vertex or edge can have in this view, to rule out
## most of them before working out their own.  [param offset] is what
## [method compute_vertex_pick_radius_from_local] or the one for edges projects, in the world,
## times its multiplier, and [param fallback] what it returns when it cannot.
## [param depth] is how far in front of the camera the nearest vertex is.
static func _largest_pick_radius(
		camera: Camera3D, offset: Vector3, fallback: float, depth: float) -> float:
	if camera == null or camera.get_viewport() == null \
			or camera.projection == Camera3D.PROJECTION_FRUSTUM:
		return INF
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	# The field of view and the size count for the height or the width of the view.
	var longest: float = maxf(size.x, size.y)
	var pixels: float = longest / camera.size
	if camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		var slope: float = tan(deg_to_rad(camera.fov * 0.5))
		var to_corner: float = slope * size.length() / minf(size.x, size.y)
		pixels = longest * 0.5 / slope * (1.0 + to_corner) \
				/ maxf(depth - offset.length(), camera.near)
	return maxf(offset.length() * pixels * 1.1, maxf(fallback, VERTEX_PICK_RADIUS_PX))


# ---------------------------------------------------------------------------
# Vertex picking
# ---------------------------------------------------------------------------

## Return the index of the nearest vertex whose projected screen position is
## within [param threshold_px] pixels of [param click_pos], or [code]-1[/code].
##
## When multiple candidates are within threshold the one with the smallest
## squared screen distance wins.
##
## When [param cull_occluded] is true, vertices hidden behind the mesh surface
## are skipped.  A vertex is considered occluded if the nearest front-facing face
## along the camera ray is closer to the camera than the vertex.  This requires
## a [param gbm] with up-to-date edges (call [method GoBuildMesh.rebuild_edges]
## before using occlusion culling).
##
## When [param threshold_px] is [code]-1.0[/code] (default), each vertex gets its
## own pick radius computed from its local-space offset through the node's
## global transform.  This correctly handles perspective (closer vertices appear
## larger) and non-uniform scale / rotation on the node.
static func find_nearest_vertex(
		camera: Camera3D,
		click_pos: Vector2,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		threshold_px: float = -1.0,
		cull_occluded: bool = false,
) -> int:
	var gt: Transform3D = node.global_transform
	var gizmo_scale: float = _compute_gizmo_scale_at(camera, node.global_position)
	var use_per_vertex: bool = threshold_px < 0.0
	var global_pick_r: float
	if not use_per_vertex:
		global_pick_r = threshold_px

	# Pre-compute the nearest face distance for occlusion culling.
	var occlude_t: float = INF
	if cull_occluded:
		occlude_t = nearest_face_distance(camera, click_pos, node, gbm, true)

	var inv_gt: Transform3D = node.global_transform.affine_inverse()
	var ray_origin: Vector3 = inv_gt * camera.project_ray_origin(click_pos)
	var ray_dir: Vector3 = (inv_gt.basis * camera.project_ray_normal(click_pos)).normalized()

	var reach_sq: float = pow(threshold_px if not use_per_vertex else _largest_pick_radius(
			camera, gt.basis * Vector3.ONE * VERTEX_CUBE_HALF * gizmo_scale * _CUBE_CIRCUMSCRIBE,
			_fallback_vertex_pick_radius(camera), _nearest_depth(camera, gt, gbm)), 2.0)

	# The nearest come first, because the rest is slow.
	var candidates: Array[Array] = []
	for idx: int in gbm.vertices.size():
		var distance_sq: float = camera.unproject_position(
				gt * gbm.vertices[idx]).distance_squared_to(click_pos)
		if distance_sq <= reach_sq:
			candidates.append([distance_sq, idx])
	candidates.sort()

	for candidate: Array in candidates:
		var dist_sq: float = candidate[0]
		var idx: int = candidate[1]
		var local_pos: Vector3 = gbm.vertices[idx]
		var world_pos: Vector3 = gt * local_pos
		if not camera.is_position_in_frustum(world_pos) or gbm.is_vertex_hidden(idx):
			continue
		if cull_occluded:
			# Compute the parametric t of this vertex along the camera ray.
			# If the vertex is farther than the nearest face, it is occluded.
			var diff: Vector3 = local_pos - ray_origin
			var denom: float = ray_dir.dot(ray_dir)
			if denom > 1e-9:
				var t_v: float = diff.dot(ray_dir) / denom
				if t_v > occlude_t + 0.001:
					continue
		var pick_r: float
		if use_per_vertex:
			pick_r = compute_vertex_pick_radius_from_local(
					camera, gt, local_pos, gizmo_scale)
		else:
			pick_r = global_pick_r
		if dist_sq <= pick_r * pick_r:
			return idx
	return -1


# ---------------------------------------------------------------------------
# Edge picking
# ---------------------------------------------------------------------------

## Return the index of the nearest edge whose projected screen segment comes
## within [param threshold_px] pixels of [param click_pos], or [code]-1[/code].
##
## When [param cull_occluded] is true, edges whose midpoint is hidden behind the
## mesh surface are skipped.  An edge is considered occluded if the nearest
## front-facing face along the camera ray is closer to the camera than the
## edge's midpoint.
##
## When [param threshold_px] is [code]-1.0[/code] (default), the edge pick radius
## is computed per-edge-midpoint through the node's global transform so it
## correctly accounts for perspective and non-uniform scale.
##
## Of open edges in the same place, the one whose face is under [param click_pos] counts, so
## that each can be picked from its own side.
static func find_nearest_edge(
		camera: Camera3D,
		click_pos: Vector2,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		threshold_px: float = -1.0,
		cull_occluded: bool = false,
) -> int:
	var gt: Transform3D = node.global_transform
	var gizmo_scale: float = _compute_gizmo_scale_at(camera, node.global_position)
	var use_per_edge: bool = threshold_px < 0.0
	var global_pick_r: float
	if not use_per_edge:
		global_pick_r = threshold_px

	# Pre-compute the nearest face distance for occlusion culling.
	var occlude_t: float = INF
	var inv_gt: Transform3D
	var ray_origin: Vector3
	var ray_dir: Vector3
	var denom: float = 0.0
	if cull_occluded:
		occlude_t = nearest_face_distance(camera, click_pos, node, gbm, true)
		inv_gt = node.global_transform.affine_inverse()
		ray_origin = inv_gt * camera.project_ray_origin(click_pos)
		ray_dir = (inv_gt.basis * camera.project_ray_normal(click_pos)).normalized()
		denom = ray_dir.dot(ray_dir)

	var best_idx: int = -1
	var reach: float = threshold_px if not use_per_edge else _largest_pick_radius(
			camera, gt.basis * Vector3.ONE * VERTEX_CUBE_HALF * _EDGE_RIBBON_RATIO * gizmo_scale
			* _RIBBON_CIRCUMSCRIBE,
			_fallback_edge_pick_radius(camera), _nearest_depth(camera, gt, gbm))
	# One pixel more, for rounding.
	var low: Vector2 = click_pos - Vector2.ONE * (reach + 1.0)
	var high: Vector2 = click_pos + Vector2.ONE * (reach + 1.0)
	var on_screen := PackedVector2Array()
	# On which sides of the square around the mouse each vertex is, as one bit per side.
	var sides := PackedByteArray()
	for vertex: Vector3 in gbm.vertices:
		var at: Vector2 = camera.unproject_position(gt * vertex)
		on_screen.append(at)
		sides.append(int(at.x < low.x) | int(at.x > high.x) << 1 \
				| int(at.y < low.y) << 2 | int(at.y > high.y) << 3)

	# The nearest come first, because the rest is slow.
	var candidates: Array[Array] = []
	for idx: int in gbm.edges.size():
		var edge: GoBuildEdge = gbm.edges[idx]
		if sides[edge.vertex_a] & sides[edge.vertex_b]:
			continue  # Both ends are on the same side of the square.
		var distance: float = point_to_segment_dist(
				click_pos, on_screen[edge.vertex_a], on_screen[edge.vertex_b])
		if distance <= reach:
			candidates.append([distance, idx])
	candidates.sort()

	for candidate: Array in candidates:
		var dist: float = candidate[0]
		var idx: int = candidate[1]
		var edge: GoBuildEdge = gbm.edges[idx]
		var wa: Vector3 = gt * gbm.vertices[edge.vertex_a]
		var wb: Vector3 = gt * gbm.vertices[edge.vertex_b]
		if not camera.is_position_in_frustum(wa) and not camera.is_position_in_frustum(wb):
			continue
		if gbm.is_edge_hidden(idx):
			continue
		if cull_occluded:
			# An edge is pickable if EITHER endpoint is in front of the nearest
			# visible face.  Using just the midpoint is too aggressive — edges
			# that straddle the surface get rejected even though part is visible.
			var va_local: Vector3 = gbm.vertices[edge.vertex_a]
			var vb_local: Vector3 = gbm.vertices[edge.vertex_b]
			var t_a: float = INF
			var t_b: float = INF
			if denom > 1e-9:
				t_a = (va_local - ray_origin).dot(ray_dir) / denom
				t_b = (vb_local - ray_origin).dot(ray_dir) / denom
			var a_occluded: bool = t_a > occlude_t + 0.001
			var b_occluded: bool = t_b > occlude_t + 0.001
			if a_occluded and b_occluded:
				continue
		var pick_r: float
		if use_per_edge:
			var mid_local: Vector3 = (
					gbm.vertices[edge.vertex_a] + gbm.vertices[edge.vertex_b]) * 0.5
			pick_r = compute_edge_pick_radius_from_local(
					camera, gt, mid_local, gizmo_scale)
		else:
			pick_r = global_pick_r
		if dist < pick_r:
			best_idx = idx
			break

	if best_idx == -1 or not gbm.edges[best_idx].is_boundary():
		return best_idx
	var twins: Array[int] = gbm.find_edges_touching(best_idx)
	if twins.is_empty():
		return best_idx
	var face: int = find_nearest_face(camera, click_pos, node, gbm, cull_occluded)
	for twin: int in twins:
		if gbm.edges[twin].face_indices.has(face):
			return twin
	return best_idx


# ---------------------------------------------------------------------------
# Face picking
# ---------------------------------------------------------------------------

## Return the index of the face hit nearest to the camera by a ray cast
## through [param click_pos], or [code]-1[/code] if no face is hit.
##
## When [param cull_backfaces] is true, faces whose outward normal faces away
## from the camera (backfaces) are skipped.  This matches the visual behaviour
## when X-ray mode is off — the user can only click on faces they can see.
##
## Uses Möller–Trumbore ray–triangle intersection against the same triangles
## that are rendered, so concave faces pick correctly.  When [param cull_backfaces] is false the
## intersection is two-sided (default).
static func find_nearest_face(
		camera: Camera3D,
		click_pos: Vector2,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		cull_backfaces: bool = false,
) -> int:
	return _nearest_face_hit(camera, click_pos, node, gbm, cull_backfaces)["face"]


## Return the face seen at [param click_pos] among all [param nodes], as
## [code]{"node": GoBuildMeshInstance, "face": int, "point": Vector3}[/code], with the point in
## the mesh space of the node, or an empty dictionary.
static func find_visible_face(
		camera: Camera3D, click_pos: Vector2, nodes: Array[GoBuildMeshInstance]) -> Dictionary:
	var from: Vector3 = camera.project_ray_origin(click_pos)
	var direction: Vector3 = camera.project_ray_normal(click_pos)
	var result: Dictionary = {}
	var nearest: float = INF
	for node: GoBuildMeshInstance in nodes:
		var inverse: Transform3D = node.global_transform.affine_inverse()
		if not node.is_visible_in_tree() or node.get_aabb().intersects_ray(
				inverse * from, inverse.basis * direction) == null:
			continue
		var hit: Dictionary = _nearest_face_hit(
				camera, click_pos, node, node.go_build_mesh, not node._edit_cull_override)
		if hit["face"] == -1:
			continue
		var distance: float = from.distance_to(node.global_transform * hit["point"])
		if distance < nearest:
			nearest = distance
			result = {"node": node, "face": hit["face"], "point": hit["point"]}
	return result


## Cast the camera ray through [param click_pos] at every face of [param gbm].
##
## Returns [code]{"face": int, "t": float, "point": Vector3}[/code] for the
## nearest hit, with the point in mesh space, or face [code]-1[/code] at distance
## [constant INF] on a miss.  Shared by the three public face queries.
static func _nearest_face_hit(
		camera: Camera3D,
		click_pos: Vector2,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		cull_backfaces: bool,
) -> Dictionary:
	# Convert the camera ray to the node's local space so vertex positions
	# can be used directly without transforming every vertex.
	var inv_gt: Transform3D = node.global_transform.affine_inverse()
	var ray_origin: Vector3 = inv_gt * camera.project_ray_origin(click_pos)
	# Normalise after basis transform to handle non-uniform scale gracefully.
	var ray_dir: Vector3 = (inv_gt.basis * camera.project_ray_normal(click_pos)).normalized()

	var best_idx: int = -1
	var best_t: float = INF
	var bounds: Array[AABB] = gbm.get_face_bounds()
	for idx: int in gbm.faces.size():
		if bounds[idx].intersects_ray(ray_origin, ray_dir) == null:
			continue
		var face: GoBuildFace = gbm.faces[idx]
		if face.vertex_indices.size() < 3 or face.hidden:
			continue
		if cull_backfaces and ray_dir.dot(gbm.compute_face_normal(face)) >= 0.0:
			continue
		for tri: Array in gbm.face_triangles(idx):
			var t: float = ray_triangle_intersect(ray_origin, ray_dir,
					gbm.vertices[face.vertex_indices[tri[0]]],
					gbm.vertices[face.vertex_indices[tri[1]]],
					gbm.vertices[face.vertex_indices[tri[2]]])
			if t >= 0.0 and t < best_t:
				best_t = t
				best_idx = idx
	return {"face": best_idx, "t": best_t, "point": ray_origin + ray_dir * best_t}


## Return the parametric distance [code]t[/code] of the nearest face hit along the
## camera ray through [param click_pos], or [code]INF[/code] if no face is hit.
##
## When [param cull_backfaces] is true, backfaces are skipped (same rule as
## [method find_nearest_face]).
##
## Used for occlusion testing: a vertex or edge at distance [code]t_v[/code]
## is occluded if [code]t_v > nearest_face_t[/code].
static func nearest_face_distance(
		camera: Camera3D,
		click_pos: Vector2,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		cull_backfaces: bool = false,
) -> float:
	return _nearest_face_hit(camera, click_pos, node, gbm, cull_backfaces)["t"]


## Return the world-space hit point on the nearest face along the camera ray
## through [param click_pos], or [constant Vector3.INF] if no face is hit.
##
## When [param cull_backfaces] is true, backfaces are skipped (same rule as
## [method find_nearest_face]).
##
## This is a convenience wrapper around [method nearest_face_distance] that
## reconstructs and transforms the hit point back to world space.
static func nearest_face_world_hit(
		camera: Camera3D,
		click_pos: Vector2,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		cull_backfaces: bool = false,
) -> Vector3:
	var hit: Dictionary = _nearest_face_hit(camera, click_pos, node, gbm, cull_backfaces)
	return node.to_global(hit["point"]) if hit["face"] >= 0 else Vector3.INF


# ---------------------------------------------------------------------------
# Occlusion helper
# ---------------------------------------------------------------------------

## Return the [GoBuildMeshInstance] below [param scene_root], other than
## [param edited_node], whose face is closest to the camera at [param click_pos] and
## nearer to it than [param face_idx] on [param edited_node].
##
## Uses parametric ray distance for accurate depth comparison instead of
## centroid-to-camera distance, which can be inaccurate for large faces.
##
## Returns [code]null[/code] when no closer mesh is found.
static func find_occluding_mesh(
		camera: Camera3D,
		click_pos: Vector2,
		edited_node: GoBuildMeshInstance,
		face_idx: int,
		scene_root: Node,
) -> GoBuildMeshInstance:
	var gbm: GoBuildMesh = edited_node.go_build_mesh
	if gbm == null or face_idx < 0 or face_idx >= gbm.faces.size():
		return null

	# Use the parametric ray distance of the hit face on the edited mesh
	# as the reference depth, then check whether any other GoBuild mesh has
	# a face intersection that is closer to the camera.
	var edited_t: float = nearest_face_distance(
			camera, click_pos, edited_node, gbm, false)

	if scene_root == null:
		return null

	var best_other: GoBuildMeshInstance = null
	var best_other_t: float = INF

	for node: Node in scene_root.find_children("*", "Node3D", true, false):
		if node == edited_node or not (node is GoBuildMeshInstance):
			continue
		var mi: GoBuildMeshInstance = node as GoBuildMeshInstance
		if mi.mesh == null or mi.go_build_mesh == null:
			continue
		var inv: Transform3D = mi.global_transform.affine_inverse()
		var lf: Vector3 = inv * camera.project_ray_origin(click_pos)
		var ld: Vector3 = inv.basis * camera.project_ray_normal(click_pos)
		if mi.get_aabb().intersects_ray(lf, ld) == null:
			continue
		var other_t: float = nearest_face_distance(
				camera, click_pos, mi, mi.go_build_mesh, false)
		if other_t < edited_t and other_t < best_other_t:
			best_other_t = other_t
			best_other = mi

	return best_other


# ---------------------------------------------------------------------------
# Box / rect picking  (camera-dependent; scene-runner tests deferred)
# ---------------------------------------------------------------------------

## Return indices of all vertices whose projected screen position falls inside
## the polygon [param area] (in viewport pixels).
##
## Vertices behind the camera are skipped via [method Camera3D.is_position_in_frustum].
## With [param seen], for when X-ray mode is off, hidden vertices are skipped.
static func find_vertices_in_area(
		camera: Camera3D,
		area: PackedVector2Array,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		seen: GoBuildVisibleFaces = null,
) -> Array[int]:
	var result: Array[int] = []
	var gt: Transform3D = node.global_transform

	for idx: int in gbm.vertices.size():
		var local_pos: Vector3 = gbm.vertices[idx]
		var world_pos: Vector3 = gt * local_pos
		if not camera.is_position_in_frustum(world_pos):
			continue
		if gbm.is_vertex_hidden(idx) or not Geometry2D.is_point_in_polygon(
				camera.unproject_position(world_pos), area):
			continue
		if seen != null and not _is_point_seen(camera, node, gbm, seen, world_pos):
			continue
		result.append(idx)
	return result


## Return indices of all edges where at least one endpoint projects into the polygon [param area].
##
## This matches Blender's "touch" box-select behaviour for edges.
## With [param seen], edges are skipped if both their middle and their ends in the area are
## hidden.
static func find_edges_in_area(
		camera: Camera3D,
		area: PackedVector2Array,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		seen: GoBuildVisibleFaces = null,
) -> Array[int]:
	var result: Array[int] = []
	var gt: Transform3D = node.global_transform

	for idx: int in gbm.edges.size():
		var edge: GoBuildEdge = gbm.edges[idx]
		var wa: Vector3 = gt * gbm.vertices[edge.vertex_a]
		var wb: Vector3 = gt * gbm.vertices[edge.vertex_b]
		var in_a: bool = camera.is_position_in_frustum(wa) \
				and Geometry2D.is_point_in_polygon(camera.unproject_position(wa), area)
		var in_b: bool = camera.is_position_in_frustum(wb) \
				and Geometry2D.is_point_in_polygon(camera.unproject_position(wb), area)
		if not in_a and not in_b or gbm.is_edge_hidden(idx):
			continue
		if seen != null:
			var spots: Array[Vector3] = [(wa + wb) * 0.5]
			if in_a:
				spots.append(wa)
			if in_b:
				spots.append(wb)
			if not spots.any(func(spot: Vector3) -> bool:
					return camera.is_position_in_frustum(spot) \
							and _is_point_seen(camera, node, gbm, seen, spot)):
				continue
		result.append(idx)
	return result


## Return indices of all faces that the polygon [param area] covers at least partly.
##
## The part of a face that is behind the camera does not count.
## With [param seen], faces that are turned away, or hidden where they are covered, are skipped.
static func find_faces_in_area(
		camera: Camera3D,
		area: PackedVector2Array,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		seen: GoBuildVisibleFaces = null,
) -> Array[int]:
	var result: Array[int] = []
	var gt: Transform3D = node.global_transform
	var near: Plane = camera.get_frustum()[0]
	var area_bounds: Rect2 = _bounds(area)

	for idx: int in gbm.faces.size():
		var face: GoBuildFace = gbm.faces[idx]
		if face.vertex_indices.is_empty() or face.hidden \
				or seen != null and not seen.is_facing(idx):
			continue
		var corners := PackedVector3Array()
		for vi: int in face.vertex_indices:
			corners.append(gt * gbm.vertices[vi])
		var on_screen := PackedVector2Array()
		for corner: Vector3 in Geometry3D.clip_polygon(corners, near):
			on_screen.append(camera.unproject_position(corner))
		if on_screen.is_empty() or not area_bounds.intersects(_bounds(on_screen)):
			continue
		var covered: Array[PackedVector2Array] = Geometry2D.intersect_polygons(on_screen, area)
		if not covered.is_empty() and (seen == null or seen.is_seen(idx, covered)):
			result.append(idx)
	return result


static func _is_point_seen(
		camera: Camera3D,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		seen: GoBuildVisibleFaces,
		point: Vector3,
) -> bool:
	if GoBuildVisibleFaces.can_cast():
		return seen.is_point_seen(point)
	# Godot 4.4: slower, and only [param gbm] hides anything.
	var screen_pos: Vector2 = camera.unproject_position(point)
	var hit: Dictionary = _nearest_face_hit(camera, screen_pos, node, gbm, true)
	var from: Vector3 = camera.project_ray_origin(screen_pos)
	return hit["face"] == -1 or from.distance_to(point) \
			<= from.distance_to(node.global_transform * hit["point"]) + 0.001


static func _bounds(points: PackedVector2Array) -> Rect2:
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point: Vector2 in points:
		bounds = bounds.expand(point)
	return bounds


# ---------------------------------------------------------------------------
# Pure-math helpers (public for unit tests)
# ---------------------------------------------------------------------------

## Return the shortest Euclidean distance from point [param p] to the 2-D
## line segment [param a]→[param b].
static func point_to_segment_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 1e-9:
		return p.distance_to(a)
	var t: float = clamp((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Möller–Trumbore ray–triangle intersection (two-sided).
##
## Returns the parametric distance [code]t[/code] along [param ray_dir] at the
## intersection point, or [code]-1.0[/code] if there is no intersection.
## A small positive epsilon guards against self-intersection at [code]t ≈ 0[/code].
##
## [param ray_dir] does not need to be normalised but should have consistent
## units with [param ray_origin] and the triangle vertices.
static func ray_triangle_intersect(
		ray_origin: Vector3,
		ray_dir: Vector3,
		v0: Vector3,
		v1: Vector3,
		v2: Vector3,
) -> float:
	const EPSILON: float = 1e-7
	var edge1: Vector3 = v1 - v0
	var edge2: Vector3 = v2 - v0
	var h: Vector3     = ray_dir.cross(edge2)
	var a: float       = edge1.dot(h)
	# Two-sided: accept hits from either face direction.
	if abs(a) < EPSILON:
		return -1.0   # Ray is parallel to the triangle.
	var f: float   = 1.0 / a
	var s: Vector3 = ray_origin - v0
	var u: float   = f * s.dot(h)
	if u < 0.0 or u > 1.0:
		return -1.0
	var q: Vector3 = s.cross(edge1)
	var v: float   = f * ray_dir.dot(q)
	if v < 0.0 or u + v > 1.0:
		return -1.0
	var t: float = f * edge2.dot(q)
	return t if t >= EPSILON else -1.0


# ---------------------------------------------------------------------------
# Gizmo scale (mirrors GoBuildGizmoPlugin.compute_world_gizmo_scale)
# ---------------------------------------------------------------------------

## Compute the world-space gizmo scale factor at [param world_pos], using the
## same formula as [method GoBuildGizmoPlugin.compute_world_gizmo_scale].
##
## This makes the pick radius match the drawn gizmo size at every zoom level
## and camera mode, without requiring a reference to the gizmo plugin.
##
## Falls back to [code]1.0[/code] when no camera is available (headless/tests).
static func _compute_gizmo_scale_at(camera: Camera3D, world_pos: Vector3) -> float:
	if camera == null:
		return 1.0
	var dist: float = camera.global_position.distance_to(world_pos)
	if camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		return maxf(dist * tan(deg_to_rad(camera.fov * 0.5)) * _GIZMO_SCREEN_FACTOR, 0.01)
	return maxf(camera.size * _GIZMO_ORTHO_SCALE, 0.01)

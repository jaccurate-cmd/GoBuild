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
const _HANDLES_SCRIPT       := preload("res://addons/go_build/core/go_build_handles.gd")

## No pick radius is smaller than this, in pixels.  It is roughly the size of a fingertip.
const _MIN_PICK_RADIUS_PX: float = 10.0

## How much further than the corner of its mark a vertex can be picked, and how much further
## than the side of its mark an edge can.
const _VERTEX_REACH: float = 2.0
const _EDGE_REACH: float = 1.5


## How far from a vertex a click still picks it, in pixels.  The marks are equally large
## everywhere in the view, so this is too.
static func vertex_pick_radius(camera: Camera3D) -> float:
	return _pick_radius(camera, GoBuildConstants.VERTEX_CUBE_HALF * _VERTEX_REACH)


## Like [method vertex_pick_radius], for edges.
static func edge_pick_radius(camera: Camera3D) -> float:
	return _pick_radius(camera, GoBuildConstants.VERTEX_CUBE_HALF
			* GoBuildConstants.EDGE_PICK_RIBBON_RATIO * _EDGE_REACH)


## The length on screen of the diagonal of a cube with sides of [param size], in units of
## [method GoBuildHandles.scale_at].
static func _pick_radius(camera: Camera3D, size: float) -> float:
	var height: float = camera.get_viewport().get_visible_rect().size.y
	# From the middle to the top of the view is this many units.
	var units: float = 1.0 / GoBuildHandles.factor(camera)
	if camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		units *= tan(deg_to_rad(camera.fov * 0.5))
	return maxf(size * sqrt(3.0) * height * 0.5 / units, _MIN_PICK_RADIUS_PX)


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
## When [param cull_backfaces] is true, vertices are skipped if all their faces are turned away.
##
## When [param threshold_px] is [code]-1.0[/code] (default), it is
## [method vertex_pick_radius].
static func find_nearest_vertex(
		camera: Camera3D,
		click_pos: Vector2,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		threshold_px: float = -1.0,
		cull_occluded: bool = false,
		cull_backfaces: bool = false,
) -> int:
	var gt: Transform3D = node.global_transform
	if threshold_px < 0.0:
		threshold_px = vertex_pick_radius(camera)

	# Pre-compute the nearest face distance for occlusion culling.
	var occlude_t: float = INF
	if cull_occluded:
		occlude_t = nearest_face_distance(camera, click_pos, node, gbm, true)

	var inv_gt: Transform3D = node.global_transform.affine_inverse()
	var ray_origin: Vector3 = inv_gt * camera.project_ray_origin(click_pos)
	var ray_dir: Vector3 = (inv_gt.basis * camera.project_ray_normal(click_pos)).normalized()

	var reach_sq: float = threshold_px * threshold_px

	# The nearest come first, because the rest is slow.
	var candidates: Array[Array] = []
	for idx: int in gbm.vertices.size():
		var distance_sq: float = camera.unproject_position(
				gt * gbm.vertices[idx]).distance_squared_to(click_pos)
		if distance_sq <= reach_sq:
			candidates.append([distance_sq, idx])
	candidates.sort()

	var view: Callable = GoBuildVisibleFaces.view_from(camera, node)
	for candidate: Array in candidates:
		var idx: int = candidate[1]
		var local_pos: Vector3 = gbm.vertices[idx]
		var world_pos: Vector3 = gt * local_pos
		if not camera.is_position_in_frustum(world_pos) or gbm.is_vertex_hidden(idx):
			continue
		if cull_backfaces and _are_turned_away(gbm, gbm.faces_of_vertex(idx), view):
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
## When [param cull_backfaces] is true, edges are skipped if all their faces are turned away.
##
## When [param threshold_px] is [code]-1.0[/code] (default), it is
## [method edge_pick_radius].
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
		cull_backfaces: bool = false,
) -> int:
	var gt: Transform3D = node.global_transform
	if threshold_px < 0.0:
		threshold_px = edge_pick_radius(camera)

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
	# One pixel more, for rounding.
	var low: Vector2 = click_pos - Vector2.ONE * (threshold_px + 1.0)
	var high: Vector2 = click_pos + Vector2.ONE * (threshold_px + 1.0)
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
		if distance < threshold_px:
			candidates.append([distance, idx])
	candidates.sort()

	var view: Callable = GoBuildVisibleFaces.view_from(camera, node)
	for candidate: Array in candidates:
		var idx: int = candidate[1]
		var edge: GoBuildEdge = gbm.edges[idx]
		var wa: Vector3 = gt * gbm.vertices[edge.vertex_a]
		var wb: Vector3 = gt * gbm.vertices[edge.vertex_b]
		if not camera.is_position_in_frustum(wa) and not camera.is_position_in_frustum(wb):
			continue
		if gbm.is_edge_hidden(idx) \
				or cull_backfaces and _are_turned_away(gbm, edge.face_indices, view):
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
		best_idx = idx
		break

	if best_idx == -1 or not gbm.edges[best_idx].is_boundary():
		return best_idx
	var twins: Array[int] = gbm.find_edges_touching(best_idx)
	if twins.is_empty():
		return best_idx
	var face: int = find_nearest_face(
			camera, click_pos, node, gbm, cull_occluded or cull_backfaces)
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
## from the camera (backfaces) are skipped, as they are not drawn.
##
## Uses Möller–Trumbore ray–triangle intersection against the same triangles
## that are rendered, so concave faces pick correctly.  When [param cull_backfaces] is false the
## intersection is two-sided (default).  Of two faces in the same place, the one that is turned
## to the camera counts.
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
	# Start near the mesh: an orthogonal camera can be kilometres away, where rounding is coarse.
	var box: AABB = gbm.get_bounds()
	var ahead: float = maxf(
			(box.get_center() - ray_origin).dot(ray_dir) - box.size.length(), 0.0)
	ray_origin += ray_dir * ahead

	var best_idx: int = -1
	var best_t: float = INF
	var is_best_away: bool = false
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
			# Room for rounding, or either of two faces in the same place could be the nearest.
			var margin: float = 1e-5 * (1.0 + t)
			if t < 0.0 or t > best_t + margin:
				continue
			var is_away: bool = ray_dir.dot(gbm.compute_face_normal(face)) >= 0.0
			if t < best_t - margin or is_best_away and not is_away \
					or t < best_t and is_best_away == is_away:
				best_t = t
				best_idx = idx
				is_best_away = is_away
	return {"face": best_idx, "t": best_t + ahead, "point": ray_origin + ray_dir * best_t}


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
## When [param cull_backfaces] is true, faces that are turned away do not count.
##
## Returns [code]null[/code] when no closer mesh is found.
static func find_occluding_mesh(
		camera: Camera3D,
		click_pos: Vector2,
		edited_node: GoBuildMeshInstance,
		face_idx: int,
		scene_root: Node,
		cull_backfaces: bool = false,
) -> GoBuildMeshInstance:
	var gbm: GoBuildMesh = edited_node.go_build_mesh
	if gbm == null or face_idx < 0 or face_idx >= gbm.faces.size():
		return null

	# Use the parametric ray distance of the hit face on the edited mesh
	# as the reference depth, then check whether any other GoBuild mesh has
	# a face intersection that is closer to the camera.
	var edited_t: float = nearest_face_distance(
			camera, click_pos, edited_node, gbm, cull_backfaces)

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
				camera, click_pos, mi, mi.go_build_mesh, cull_backfaces)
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
## With [param cull_backfaces], those with all their faces turned away are.
static func find_vertices_in_area(
		camera: Camera3D,
		area: PackedVector2Array,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		seen: GoBuildVisibleFaces = null,
		cull_backfaces: bool = false,
) -> Array[int]:
	var result: Array[int] = []
	var gt: Transform3D = node.global_transform
	var view: Callable = GoBuildVisibleFaces.view_from(camera, node)

	for idx: int in gbm.vertices.size():
		var local_pos: Vector3 = gbm.vertices[idx]
		var world_pos: Vector3 = gt * local_pos
		if gbm.is_vertex_hidden(idx) or not _is_in_area(camera, world_pos, area):
			continue
		if cull_backfaces and _are_turned_away(gbm, gbm.faces_of_vertex(idx), view):
			continue
		if seen != null and not _is_point_seen(camera, node, gbm, seen, world_pos):
			continue
		result.append(idx)
	return result


## Return indices of all edges where at least one endpoint projects into the polygon [param area].
##
## This matches Blender's "touch" box-select behaviour for edges.
## With [param seen], edges are skipped if both their middle and their ends in the area are
## hidden.  With [param cull_backfaces], those with all their faces turned away are.
## With [param whole_only], both ends have to be in the area.
static func find_edges_in_area(
		camera: Camera3D,
		area: PackedVector2Array,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		seen: GoBuildVisibleFaces = null,
		cull_backfaces: bool = false,
		whole_only: bool = false,
) -> Array[int]:
	var result: Array[int] = []
	var gt: Transform3D = node.global_transform
	var view: Callable = GoBuildVisibleFaces.view_from(camera, node)

	for idx: int in gbm.edges.size():
		var edge: GoBuildEdge = gbm.edges[idx]
		var wa: Vector3 = gt * gbm.vertices[edge.vertex_a]
		var wb: Vector3 = gt * gbm.vertices[edge.vertex_b]
		var in_a: bool = _is_in_area(camera, wa, area)
		var in_b: bool = _is_in_area(camera, wb, area)
		if not in_a and not in_b or whole_only and not (in_a and in_b) or gbm.is_edge_hidden(idx):
			continue
		if cull_backfaces and _are_turned_away(gbm, edge.face_indices, view):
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
## With [param seen], faces that do not count for it, or are hidden where they are covered, are
## skipped.  With [param cull_backfaces], those that are turned away are.
## With [param whole_only], all corners have to be in the area.
static func find_faces_in_area(
		camera: Camera3D,
		area: PackedVector2Array,
		node: GoBuildMeshInstance,
		gbm: GoBuildMesh,
		seen: GoBuildVisibleFaces = null,
		cull_backfaces: bool = false,
		whole_only: bool = false,
) -> Array[int]:
	var result: Array[int] = []
	var gt: Transform3D = node.global_transform
	var view: Callable = GoBuildVisibleFaces.view_from(camera, node)
	var near: Plane = camera.get_frustum()[0]
	var area_bounds: Rect2 = _bounds(area)

	for idx: int in gbm.faces.size():
		var face: GoBuildFace = gbm.faces[idx]
		if face.vertex_indices.is_empty() or face.hidden \
				or seen != null and not seen.is_facing(idx) \
				or cull_backfaces and GoBuildVisibleFaces.is_turned_away(gbm, idx, view):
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
		if whole_only and not Array(corners).all(func(corner: Vector3) -> bool:
				return _is_in_area(camera, corner, area)):
			continue
		if not covered.is_empty() and (seen == null or seen.is_seen(idx, covered)):
			result.append(idx)
	return result


static func _is_in_area(camera: Camera3D, point: Vector3, area: PackedVector2Array) -> bool:
	return camera.is_position_in_frustum(point) \
			and Geometry2D.is_point_in_polygon(camera.unproject_position(point), area)


## Whether [param face_indices], the faces around a vertex or edge, are only seen from behind.
## Those that are hidden or seen exactly from their side do not count.  Loose elements, with no
## faces at all, are never turned away.
static func _are_turned_away(gbm: GoBuildMesh, face_indices: Array[int], view: Callable) -> bool:
	var is_any_away: bool = false
	for fi: int in face_indices:
		var face: GoBuildFace = gbm.faces[fi]
		if face.hidden:
			continue
		var way: Vector3 = view.call(gbm.vertices[face.vertex_indices[0]])
		var slope: float = gbm.compute_face_normal(face).dot(way.normalized())
		if slope < -1e-5:
			return false
		is_any_away = is_any_away or slope > 1e-5
	return is_any_away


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

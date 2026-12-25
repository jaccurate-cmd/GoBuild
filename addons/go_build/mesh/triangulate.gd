## Triangulation algorithms for polygon faces.
##
## Provides two strategies:
## - [method fan]: O(n) fan triangulation for convex polygons.
## - [method ear_clip]: O(n²) ear-clipping for arbitrary simple polygons
##   (convex or concave).
##
## [method polygon] picks between them: a fan wherever a fan is correct, which
## covers nearly every GoBuild face, and ear-clipping for concave outlines.
class_name Triangulate
extends RefCounted


## Nearly every face is a quad, so they all share one read-only result.
const _QUAD_FAN: Array = [[0, 2, 1], [0, 3, 2]]


## Fan-triangulate a convex polygon with [param vertex_count] vertices.
##
## Returns an array of triangles, each as an array of 3 local vertex indices
## in CW-from-outside winding order: [0, tri+2, tri+1]. This matches the
## convention used in [method GoBuildMesh._build_surface] for Godot 4's
## Vulkan front-face winding.
##
## For a quad (vertex_count=4), the result is [[0, 2, 1], [0, 3, 2]].
## For a triangle (vertex_count=3), the result is [[0, 2, 1]].
##
## Only correct for convex polygons. Use [method ear_clip] for concave ones.
static func fan(vertex_count: int) -> Array:
	assert(vertex_count >= 3, "Triangulate.fan: need at least 3 vertices")
	if vertex_count == 4:
		return _QUAD_FAN
	var tris: Array = []
	for tri: int in range(vertex_count - 2):
		tris.append([0, tri + 2, tri + 1])
	return tris


## Triangulate any simple polygon, convex or concave.
##
## [param points] are ordered CCW when viewed from [param normal].  Returns
## [code]points.size() - 2[/code] triangles in the same CW-from-outside winding
## as [method fan], and exactly the [method fan] result whenever that is valid.
static func polygon(points: PackedVector3Array, normal: Vector3) -> Array:
	var n: int = points.size()
	# A fan from corner 0 is valid when none of its triangles is flipped.
	var origin: Vector3 = points[0]
	var prev: Vector3 = points[1] - origin
	for i: int in range(2, n):
		var next: Vector3 = points[i] - origin
		if n > 3 and prev.cross(next).dot(normal) < -1e-6 * prev.length() * next.length():
			var corners: Array[Vector3] = []
			corners.assign(points)
			var tris: Array = ear_clip(corners, normal)
			for tri: Array in tris:
				tri.reverse()
			return tris
		prev = next
	return fan(n)


## Ear-clip triangulation for an arbitrary simple polygon.
##
## [param points] are the 3D vertices of the polygon, ordered CCW when
## viewed from [param normal]. [param normal] is used to project the
## points onto the best-fit 2D plane for the ear test.
##
## Returns an array of triangles, each as 3 original vertex indices in
## CCW order when viewed from the normal direction.
##
## Works for both convex and concave polygons. For convex polygons,
## [method fan] is faster and equivalent.
static func ear_clip(points: Array[Vector3], normal: Vector3) -> Array:
	var n: int = points.size()
	if n == 3:
		return [[0, 1, 2]]

	var projected: Array[Vector2] = _project_to_2d(points, normal)

	var signed_area: float = 0.0
	for i: int in n:
		signed_area += projected[i].cross(projected[(i + 1) % n])

	# Walk the corners CCW.  When the outline runs CW relative to the normal, walk
	# it backwards; the indices still refer to the caller's points.
	var ring: Array = range(n)
	if signed_area < 0.0:
		ring.reverse()

	var tris: Array = []
	while ring.size() > 3:
		var ear: int = _find_ear(projected, ring)
		var count: int = ring.size()
		tris.append([ring[(ear - 1 + count) % count], ring[ear], ring[(ear + 1) % count]])
		ring.remove_at(ear)
	tris.append(ring)
	return tris


## Return the position in [param ring] of the next corner to clip.
##
## Prefers a true ear.  Self-touching or degenerate outlines may have none, so
## fall back to the most convex corner: the result always has
## [code]n - 2[/code] triangles and never leaves a hole.
static func _find_ear(projected: Array[Vector2], ring: Array) -> int:
	var count: int = ring.size()
	var fallback: int = 0
	var best_cross: float = -INF
	for i: int in count:
		var a: int = ring[(i - 1 + count) % count]
		var b: int = ring[i]
		var c: int = ring[(i + 1) % count]
		var cross: float = _cross_2d(projected[a], projected[b], projected[c])
		if cross > 0.0 and _is_ear(projected, ring, a, b, c):
			return i
		if cross > best_cross:
			best_cross = cross
			fallback = i
	return fallback


static func _cross_2d(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)


static func _is_ear(
	projected: Array[Vector2],
	indices: Array,
	a: int, b: int, c: int,
) -> bool:
	var pa: Vector2 = projected[a]
	var pb: Vector2 = projected[b]
	var pc: Vector2 = projected[c]
	for idx: int in indices:
		if idx == a or idx == b or idx == c:
			continue
		if _point_in_triangle(projected[idx], pa, pb, pc):
			return false
	return true


static func _point_in_triangle(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var d1: float = _cross_2d(a, b, p)
	var d2: float = _cross_2d(b, c, p)
	var d3: float = _cross_2d(c, a, p)
	var has_neg: bool = (d1 < 0.0) or (d2 < 0.0) or (d3 < 0.0)
	var has_pos: bool = (d1 > 0.0) or (d2 > 0.0) or (d3 > 0.0)
	return not (has_neg and has_pos)


## Project 3D polygon points onto their best-fit 2D plane for ear clipping.
## The projection is chosen so that CCW-when-viewed-from-normal always maps to
## positive signed area in 2D. This requires flipping one axis when the natural
## 2D tangent cross product opposes the normal direction.
##
## Axis choices (e_u × e_v must align with normal):
##   X-dominant, nx > 0: (y, z)    — e_y × e_z = +X ✓
##   X-dominant, nx < 0: (-y, z)   — (-e_y) × e_z = -X ✓
##   Y-dominant, ny > 0: (-x, z)   — (-e_x) × e_z = +Y ✓
##   Y-dominant, ny < 0: (x, z)    — e_x × e_z = -Y ✓
##   Z-dominant, nz > 0: (x, y)    — e_x × e_y = +Z ✓
##   Z-dominant, nz < 0: (-x, y)   — (-e_x) × e_y = -Z ✓
static func _project_to_2d(points: Array[Vector3], normal: Vector3) -> Array[Vector2]:
	var result: Array[Vector2] = []
	result.resize(points.size())
	var abs_n := normal.abs()
	if abs_n.x >= abs_n.y and abs_n.x >= abs_n.z:
		var flip: bool = normal.x < 0.0
		for i: int in points.size():
			var u: float = -points[i].y if flip else points[i].y
			result[i] = Vector2(u, points[i].z)
	elif abs_n.y >= abs_n.x and abs_n.y >= abs_n.z:
		var flip: bool = normal.y > 0.0
		for i: int in points.size():
			var u: float = -points[i].x if flip else points[i].x
			result[i] = Vector2(u, points[i].z)
	else:
		var flip: bool = normal.z < 0.0
		for i: int in points.size():
			var u: float = -points[i].x if flip else points[i].x
			result[i] = Vector2(u, points[i].y)
	return result
## Removes what a mesh cannot use: faces that have no area or whose outline crosses itself, and
## vertices without a face.
@tool
class_name CleanupOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT   := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT   := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _DELETE_SCRIPT := preload("res://addons/go_build/mesh/operations/delete_operation.gd")

## Faces narrower than this many metres count as having no area.
const _MIN_WIDTH: float = 1e-5
## Outlines that overlap by less than this, for a face with sides of 1, only touch.
const _TOUCHING: float = 1e-6


## Remove the bad faces and the unused vertices of [param mesh].
static func apply(mesh: GoBuildMesh) -> void:
	DeleteOperation.apply_faces(mesh, find_bad_faces(mesh))
	mesh.compact_vertices()
	mesh.rebuild_edges()


## Not counting those that only bad faces use.
static func count_unused_vertices(mesh: GoBuildMesh) -> int:
	var used: Dictionary = {}
	for face: GoBuildFace in mesh.faces:
		for vi: int in face.vertex_indices:
			used[vi] = true
	return mesh.vertices.size() - used.size()


static func find_bad_faces(mesh: GoBuildMesh) -> Array[int]:
	var bad: Array[int] = []
	for fi: int in mesh.faces.size():
		var points := PackedVector3Array()
		for vi: int in mesh.faces[fi].vertex_indices:
			points.append(mesh.vertices[vi])
		if _is_flat(points) or _crosses_itself(points):
			bad.append(fi)
	return bad


## Whether there is no area in the outline [param points].
static func _is_flat(points: PackedVector3Array) -> bool:
	var longest: float = 0.0
	for point: Vector3 in points:
		longest = maxf(longest, point.distance_to(points[0]))
	return _area_vector(points).length() <= _MIN_WIDTH * longest


## Along the normal, with twice the area as its length.
static func _area_vector(points: PackedVector3Array) -> Vector3:
	var sum := Vector3.ZERO
	for i: int in range(2, points.size()):
		sum += (points[i - 1] - points[0]).cross(points[i] - points[0])
	return sum


## Whether two sides of the outline [param points] cross.  Sides that only touch or lie on each
## other do not, as in a face with a slit to a hole in it.
static func _crosses_itself(points: PackedVector3Array) -> bool:
	var count: int = points.size()
	if count < 4:
		return false
	var normal: Vector3 = _area_vector(points).normalized()
	var across: Vector3 = normal.cross(
			Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
	var upwards: Vector3 = normal.cross(across)
	var flat := PackedVector2Array()
	for point: Vector3 in points:
		flat.append(Vector2(across.dot(point - points[0]), upwards.dot(point - points[0])))
	for i: int in count - 2:
		for j: int in range(i + 2, count):
			if (j + 1) % count != i and _cross(
					flat[i], flat[i + 1], flat[j], flat[(j + 1) % count]):
				return true
	return false


## Whether the lines from [param a] to [param b] and from [param c] to [param d] cross.
static func _cross(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	return _lies_between(a, b, c, d) and _lies_between(c, d, a, b)


## Whether [param c] and [param d] are on different sides of the line through [param a] and
## [param b].
static func _lies_between(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var along: Vector2 = b - a
	var margin: float = _TOUCHING * along.length() * c.distance_to(d)
	var first: float = along.cross(c - a)
	var second: float = along.cross(d - a)
	return (first > margin and second < -margin) or (first < -margin and second > margin)

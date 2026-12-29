## Extends or shortens the faces of two open edges of a [GoBuildMesh], such as the ends of two
## walls, until the edges meet in a corner.
@tool
class_name SnapCornerOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT  := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT  := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT  := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MERGE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/edge_merge_operation.gd")

## Squared sine of the angle below which two lines count as parallel, about half a degree.
const _PARALLEL: float = 0.0001


## Where the vertices of edges [param first] and [param second] go, with all that is joined to
## them: vertex → position.  Empty if the edges are not open, belong to the same face, or would
## collapse or turn over one of their faces.
static func targets(mesh: GoBuildMesh, first: int, second: int) -> Dictionary:
	var a: GoBuildEdge = mesh.edges[first]
	var b: GoBuildEdge = mesh.edges[second]
	if not a.is_boundary() or not b.is_boundary() or a.face_indices[0] == b.face_indices[0]:
		return {}
	var partners: Vector2i = EdgeMergeOperation.paired_ends(mesh, a, b)
	var result: Dictionary = {}
	for pair: Vector2i in [Vector2i(a.vertex_a, partners.x), Vector2i(a.vertex_b, partners.y)]:
		var place: Vector3 = _meet(
				mesh.vertices[pair.x], _direction(mesh, a, pair.x),
				mesh.vertices[pair.y], _direction(mesh, b, pair.y))
		for end: int in [pair.x, pair.y]:
			for vi: int in mesh.get_coincident_vertices(end):
				result[vi] = place
	return result if _can_move(mesh, a, result) and _can_move(mesh, b, result) else {}


## Move the edges as [method targets] tells and join them, unless their faces look to opposite
## sides.  Returns the edges at the corner: one if they were joined.
static func apply(mesh: GoBuildMesh, first: int, second: int) -> Array[int]:
	var places: Dictionary = targets(mesh, first, second)
	if places.is_empty():
		return []
	var a: GoBuildEdge = mesh.edges[first]
	# Faces that look to the same side go along a shared edge in opposite directions.
	var can_join: bool = EdgeMergeOperation.paired_ends(
			mesh, a, mesh.edges[second]).x == mesh.edges[second].vertex_b
	var start: Vector3 = places[a.vertex_a]
	var end: Vector3 = places[a.vertex_b]
	for vi: int in places:
		mesh.vertices[vi] = places[vi]
	mesh.rebuild_edges()
	if not can_join or not EdgeMergeOperation.merge_edges(mesh, [first, second]):
		return [first, second]
	for ei: int in mesh.edges.size():
		var ends: Array[Vector3] = [
				mesh.vertices[mesh.edges[ei].vertex_a], mesh.vertices[mesh.edges[ei].vertex_b]]
		if ends == [start, end] or ends == [end, start]:
			return [ei]
	return []


## Where two lines cross, or the middle between them where they are closest.  Parallel lines meet
## halfway between [param from_a] and [param from_b].
static func _meet(
		from_a: Vector3, along_a: Vector3, from_b: Vector3, along_b: Vector3) -> Vector3:
	var normal: Vector3 = along_a.cross(along_b)
	if normal.length_squared() < _PARALLEL:
		return (from_a + from_b) * 0.5
	var offset: Vector3 = normal.cross(from_b - from_a) / normal.length_squared()
	return (from_a + along_a * offset.dot(along_b) + from_b + along_b * offset.dot(along_a)) * 0.5


## The way that the side of the face beside open [param edge] runs into its end [param vertex].
static func _direction(mesh: GoBuildMesh, edge: GoBuildEdge, vertex: int) -> Vector3:
	var ring: Array[int] = mesh.faces[edge.face_indices[0]].vertex_indices
	var count: int = ring.size()
	for i: int in count:
		if ring[i] == edge.vertex_a and ring[(i + 1) % count] == edge.vertex_b:
			var next: int = ring[i - 1] if vertex == edge.vertex_a else ring[(i + 2) % count]
			return mesh.vertices[next].direction_to(mesh.vertices[vertex])
	return Vector3.ZERO


## Whether open [param edge] can move to [param places] without collapsing its face, turning
## round, or passing the whole face.
static func _can_move(mesh: GoBuildMesh, edge: GoBuildEdge, places: Dictionary) -> bool:
	var from: Vector3 = mesh.vertices[edge.vertex_a]
	var along: Vector3 = from.direction_to(mesh.vertices[edge.vertex_b])
	var start: Vector3 = places[edge.vertex_a]
	var end: Vector3 = places[edge.vertex_b]
	if start.is_equal_approx(end) or (end - start).dot(along) <= 0.0:
		return false
	var ring: Array[int] = mesh.faces[edge.face_indices[0]].vertex_indices
	var center := Vector3.ZERO
	for vi: int in ring:
		center += mesh.vertices[vi] / ring.size()
	var inward: Vector3 = (center - from).slide(along).normalized()
	return ring.any(func(vi: int) -> bool:
			return (mesh.vertices[vi] - (start + end) * 0.5).dot(inward) > 0.0001)

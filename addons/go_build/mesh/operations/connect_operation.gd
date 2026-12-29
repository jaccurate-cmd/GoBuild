## Connect operation for [GoBuildMesh]: joins selected vertices, or the middles of selected
## edges, with new edges across the faces they share.
##
## Modelled on Connect in s&box's Hammer.  A line that would leave its face is not drawn.
@tool
class_name ConnectOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUT_SCRIPT  := preload("res://addons/go_build/mesh/operations/cut_operation.gd")
const _KNIFE_SCRIPT := preload("res://addons/go_build/mesh/operations/knife_operation.gd")


## Join the vertices at [param vertex_indices] around each face that has several of them.
## Vertices in the same place count as one.  Returns the new edges.
static func connect_vertices(mesh: GoBuildMesh, vertex_indices: Array[int]) -> Array[int]:
	var places: Dictionary = {}
	for vi: int in vertex_indices:
		if vi >= 0 and vi < mesh.coincident_groups.size():
			places[mesh.coincident_groups[vi]] = true
	var pairs: Array[Vector2i] = []
	for fi: int in mesh.faces.size():
		_connect_in_face(mesh, fi, places, pairs)
	mesh.rebuild_edges()
	var result: Array[int] = []
	for pair: Vector2i in pairs:
		result.append(mesh.find_edge(pair.x, pair.y))
	return result


## Join the middles of the edges at [param edge_indices].  Edges that share no face with
## another one of them stay whole.  Returns the new edges.
static func connect_edges(mesh: GoBuildMesh, edge_indices: Array[int]) -> Array[int]:
	var places: Dictionary = {}
	for ei: int in edge_indices:
		if ei >= 0 and ei < mesh.edges.size():
			places[mesh.edge_place(ei)] = true
	var to_split: Dictionary = {}
	for fi: int in mesh.faces.size():
		var sides: Array = mesh.edges_of_face(fi).map(mesh.edge_place).filter(
				func(side: Vector2i) -> bool: return places.has(side))
		if sides.size() >= 2:
			for side: Vector2i in sides:
				to_split[side] = true
	var middles: Array[int] = []
	for ei: int in mesh.edges.size():
		if to_split.has(mesh.edge_place(ei)):
			middles.append(CutOperation.split_edge(mesh, ei, 0.5))
	mesh.rebuild_edges()
	return connect_vertices(mesh, middles)


## Divide face [param fi] between its corners in [param places], from each to the next.
## Appends the ends of the new edges to [param pairs].
static func _connect_in_face(
		mesh: GoBuildMesh, fi: int, places: Dictionary, pairs: Array[Vector2i]) -> void:
	var corners: Array[int] = mesh.faces[fi].vertex_indices.filter(
			func(vi: int) -> bool: return places.has(mesh.coincident_groups[vi]))
	if corners.size() < 2:
		return
	var rest: int = fi
	for i: int in (corners.size() if corners.size() > 2 else 1):
		var from: int = corners[i]
		var to: int = corners[(i + 1) % corners.size()]
		if _can_divide(mesh, rest, from, to):
			CutOperation.split_face(mesh, rest, from, to)
			pairs.append(Vector2i(from, to))
			rest = mesh.faces.size() - 1  # The part with the corners that are still to come.


## Whether the line between two corners of face [param fi] runs inside it, and not along its
## outline.
static func _can_divide(mesh: GoBuildMesh, fi: int, from: int, to: int) -> bool:
	var ring: Array[int] = mesh.faces[fi].vertex_indices
	var count: int = ring.size()
	var start: int = ring.find(from)
	var steps: int = posmod(ring.find(to) - start, count)
	if steps < 2 or steps > count - 2:
		return false
	var part: Array[int] = []
	var other: Array[int] = []
	for k: int in count + 1:
		if k <= steps:
			part.append(ring[(start + k) % count])
		if k >= steps:
			other.append(ring[(start + k) % count])
	var normal: Vector3 = mesh.compute_ring_normal(ring)
	return mesh.compute_ring_normal(part).dot(normal) > 0.0 \
			and mesh.compute_ring_normal(other).dot(normal) > 0.0 \
			and KnifeOperation.is_in_face(
					mesh, fi, (mesh.vertices[from] + mesh.vertices[to]) * 0.5)

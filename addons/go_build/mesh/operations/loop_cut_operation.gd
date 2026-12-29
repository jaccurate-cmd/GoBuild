## Loop cut operation for [GoBuildMesh].
##
## Cuts through a ring of quads: from a selected edge to the opposite edge of each face beside
## it, on to the next face, and so on, in both directions.  The ring ends where it closes, at
## an open edge, at a face that is cut already, and at any face that has not four or five
## corners.  Such a face keeps its shape, and only gets the point where the cut ends.
##
## Of a face with five corners, as beside a bevel, the edge that runs most alongside the first
## one counts as the opposite one.
##
## Every edge in [param edge_indices] starts a ring of its own, unless another one has cut
## the faces beside it.
##
## [method GoBuildMesh.rebuild_edges] is called automatically inside
## [method apply].
@tool
class_name LoopCutOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUT_SCRIPT := preload("res://addons/go_build/mesh/operations/cut_operation.gd")


## Insert an edge loop seeded by the edges at [param edge_indices].
##
## [param t] is the fractional cut position along each edge (0 = vertex_a,
## 1 = vertex_b, 0.5 = midpoint).  Values outside [0, 1] are clamped.
## Invalid or out-of-range edge indices are silently skipped.
## [method GoBuildMesh.rebuild_edges] is called automatically on completion.
## Returns the edges along the cut.
static func apply(
		mesh: GoBuildMesh,
		edge_indices: Array[int],
		t: float = 0.5,
) -> Array[int]:
	var created: Array[int] = []
	if mesh == null or edge_indices.is_empty():
		return created
	t = clampf(t, 0.0, 1.0)

	# Everything is found before anything is cut, while the edges are up to date.
	var faces: Dictionary = {}   # face → the two edges to cut it between
	var cuts: Dictionary = {}    # edge → where to cut it, from its vertex_a to its vertex_b
	for ei: int in edge_indices:
		if ei < 0 or ei >= mesh.edges.size():
			continue
		for fi: int in mesh.edges[ei].face_indices:
			_walk(mesh, ei, fi, t, faces, cuts)

	var points: Dictionary = {}   # edge → its new vertex
	for ei: int in cuts:
		points[ei] = CutOperation.split_edge(mesh, ei, cuts[ei])
	for fi: int in faces:
		CutOperation.split_face(mesh, fi, points[faces[fi][0]], points[faces[fi][1]])
	mesh.rebuild_edges()
	for ends: Array in faces.values():
		created.append(mesh.find_edge(points[ends[0]], points[ends[1]]))
	return created


## Add the ring that goes from the edge [param ei] through the face [param fi] to
## [param faces] and [param cuts].
static func _walk(mesh: GoBuildMesh, ei: int, fi: int, t: float,
		faces: Dictionary, cuts: Dictionary) -> void:
	var a: int = mesh.edges[ei].vertex_a
	var b: int = mesh.edges[ei].vertex_b
	while _can_cut(mesh, fi, faces):
		var far: Array[int] = _opposite(mesh, mesh.faces[fi].vertex_indices, a, b)
		var far_ei: int = mesh.find_edge(far[0], far[1])
		if far_ei == -1 or far_ei == ei:
			return   # Not a real face: it has the same corner twice.
		_add_cut(mesh, ei, a, t, cuts)
		_add_cut(mesh, far_ei, far[0], t, cuts)
		faces[fi] = [ei, far_ei]
		ei = far_ei
		a = far[0]
		b = far[1]
		for next: int in mesh.edges[ei].face_indices:
			if _can_cut(mesh, next, faces):
				fi = next
				break


static func _can_cut(mesh: GoBuildMesh, fi: int, faces: Dictionary) -> bool:
	return mesh.faces[fi].vertex_indices.size() in [4, 5] and not faces.has(fi)


## Cut the edge [param ei] at [param t], seen from its vertex [param from].
static func _add_cut(
		mesh: GoBuildMesh, ei: int, from: int, t: float, cuts: Dictionary) -> void:
	if not cuts.has(ei):
		cuts[ei] = t if mesh.edges[ei].vertex_a == from else 1.0 - t


## The ends of the edge in [param ring] opposite the one from [param a] to [param b]: first
## the one on the side of [param a].
static func _opposite(mesh: GoBuildMesh, ring: Array[int], a: int, b: int) -> Array[int]:
	var n: int = ring.size()
	var at: int = 0
	while ring[at] != a or not b in [ring[at - 1], ring[(at + 1) % n]]:
		at += 1
	var step: int = 1 if ring[(at + 1) % n] == b else -1
	var beside_a: int = ring[posmod(at - step, n)]
	var beside_b: int = ring[posmod(at + 2 * step, n)]
	if n == 4:
		return [beside_a, beside_b]
	var tip: int = ring[posmod(at + 3 * step, n)]
	var along: Vector3 = mesh.vertices[a].direction_to(mesh.vertices[b])
	var match_a: float = along.dot(mesh.vertices[beside_a].direction_to(mesh.vertices[tip]))
	var match_b: float = along.dot(mesh.vertices[tip].direction_to(mesh.vertices[beside_b]))
	if match_b > match_a + 0.01:
		return [tip, beside_b]
	return [beside_a, tip]

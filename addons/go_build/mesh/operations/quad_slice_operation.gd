## Quad Slice operation for [GoBuildMesh]: divides four-sided faces into a grid.
##
## Modelled on Quad Slice in s&box's Hammer.  Faces beside the sliced ones get the new vertices
## on their edges too, so that no gaps can open there.
@tool
class_name QuadSliceOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")
const _CUT_SCRIPT  := preload("res://addons/go_build/mesh/operations/cut_operation.gd")


## Divide the quads among [param face_indices] into [param pieces], along the first edge of
## the first quad and across it.  Quads that share an edge are divided alike along it.
## Returns the new faces.
static func apply(
		mesh: GoBuildMesh, face_indices: Array[int], pieces: Vector2i) -> Array[int]:
	var quads: Array[int] = []
	for fi: int in face_indices:
		if fi >= 0 and fi < mesh.faces.size() and not quads.has(fi) \
				and mesh.faces[fi].vertex_indices.size() == 4:
			quads.append(fi)
	var result: Array[int] = []
	pieces = pieces.max(Vector2i.ONE)
	if quads.is_empty() or pieces == Vector2i.ONE:
		return result

	var originals: Array = quads.map(func(fi: int) -> GoBuildFace: return mesh.faces[fi].clone())
	var pieces_of: Dictionary = _pieces_by_place(mesh, quads, pieces)
	var chains: Dictionary = {}   # Vector2i(from, to) → the vertices on that edge
	for ei: int in mesh.edges.size():
		_divide_edge(mesh, mesh.edges[ei], pieces_of.get(mesh.edge_place(ei), 1), chains)
	for i: int in quads.size():
		var cells: Array[GoBuildFace] = _cells(mesh, originals[i], chains)
		mesh.faces[quads[i]] = cells.pop_front()
		result.append(quads[i])
		result.append_array(range(mesh.faces.size(), mesh.faces.size() + cells.size()))
		mesh.faces.append_array(cells)
	mesh.rebuild_edges()
	return result


## In how many pieces to divide each edge of [param quads], by its place.  Opposite edges of a
## quad are in the same row, and all edges of a row get the same number.
static func _pieces_by_place(
		mesh: GoBuildMesh, quads: Array[int], pieces: Vector2i) -> Dictionary:
	var ids: Dictionary = {}
	var parent: Array[int] = []
	var sides_of: Dictionary = {}   # quad → the ids of its edges, in order
	for fi: int in quads:
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		var sides: Array[int] = []
		for k: int in 4:
			var place: Vector2i = mesh.edge_place(mesh.find_edge(ring[k], ring[(k + 1) % 4]))
			if not ids.has(place):
				ids[place] = parent.size()
				parent.append(parent.size())
			sides.append(ids[place])
		sides_of[fi] = sides
		WeldOperation.union_roots(parent, sides[0], sides[2])
		WeldOperation.union_roots(parent, sides[1], sides[3])

	var quads_in: Dictionary = {}   # row → its quads
	for fi: int in quads:
		for k: int in 2:
			quads_in.get_or_add(WeldOperation.find_root(parent, sides_of[fi][k]), []).append(fi)
	var pieces_in: Dictionary = {}   # row → number
	var seen: Dictionary = {}
	for first: int in quads:
		var queue: Array[int] = [first]
		while not queue.is_empty():
			var fi: int = queue.pop_back()
			if seen.has(fi):
				continue
			seen[fi] = true
			var along: int = WeldOperation.find_root(parent, sides_of[fi][0])
			var across: int = WeldOperation.find_root(parent, sides_of[fi][1])
			if pieces_in.has(across) and not pieces_in.has(along):
				pieces_in[along] = pieces.x + pieces.y - pieces_in[across]
			pieces_in.get_or_add(along, pieces.x)
			pieces_in.get_or_add(across, pieces.x + pieces.y - pieces_in[along])
			queue.append_array(quads_in[along])
			queue.append_array(quads_in[across])
	var result: Dictionary = {}
	for place: Vector2i in ids:
		result[place] = pieces_in[WeldOperation.find_root(parent, ids[place])]
	return result


## Put vertices on [param edge], in all of its faces, and store it in [param chains] both ways.
static func _divide_edge(
		mesh: GoBuildMesh, edge: GoBuildEdge, count: int, chains: Dictionary) -> void:
	var ends := Vector2i(edge.vertex_a, edge.vertex_b)
	var chain: Array[int] = [ends.x]
	for left: int in range(count, 1, -1):
		chain.append(CutOperation.insert_vertex(
				mesh, chain[-1], ends.y, edge.face_indices, 1.0 / left))
	chain.append(ends.y)
	if edge.is_hard and count > 1:
		mesh.hard_edge_pairs.erase(Vector2i(mini(ends.x, ends.y), maxi(ends.x, ends.y)))
		for i: int in count:
			mesh.hard_edge_pairs.append(Vector2i(
					mini(chain[i], chain[i + 1]), maxi(chain[i], chain[i + 1])))
	chains[ends] = chain
	var reversed: Array[int] = chain.duplicate()
	reversed.reverse()
	chains[Vector2i(ends.y, ends.x)] = reversed


## The faces that [param quad] is divided into, given its edges in [param chains].
static func _cells(
		mesh: GoBuildMesh, quad: GoBuildFace, chains: Dictionary) -> Array[GoBuildFace]:
	var ring: Array[int] = quad.vertex_indices
	var low: Array[int] = chains[Vector2i(ring[0], ring[1])]
	var high: Array[int] = chains[Vector2i(ring[3], ring[2])]
	var left: Array[int] = chains[Vector2i(ring[0], ring[3])]
	var right: Array[int] = chains[Vector2i(ring[1], ring[2])]
	var size := Vector2i(low.size() - 1, left.size() - 1)
	var rows: Array[Array] = [low]
	for y: int in range(1, size.y):
		var row: Array[int] = [left[y]]
		for x: int in range(1, size.x):
			var t: float = float(x) / size.x
			row.append(mesh.append_vertex_lerp(left[y], right[y],
					mesh.vertices[left[y]].lerp(mesh.vertices[right[y]], t), t))
		row.append(right[y])
		rows.append(row)
	rows.append(high)

	var result: Array[GoBuildFace] = []
	for y: int in size.y:
		for x: int in size.x:
			var cell := GoBuildFace.new()
			cell.copy_settings_from(quad)
			for step: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.ONE, Vector2i.DOWN]:
				var at: Vector2i = Vector2i(x, y) + step
				cell.vertex_indices.append(rows[at.y][at.x])
				var place: Vector2 = Vector2(at) / Vector2(size)
				if quad.uvs.size() == 4:
					cell.uvs.append(_blend(quad.uvs, place))
				if quad.uv2s.size() == 4:
					cell.uv2s.append(_blend(quad.uv2s, place))
			result.append(cell)
	return result


## The value at [param place], from 0 to 1 both ways, between those of the four corners.
static func _blend(corners: Array[Vector2], place: Vector2) -> Vector2:
	return corners[0].lerp(corners[1], place.x).lerp(
			corners[3].lerp(corners[2], place.x), place.y)

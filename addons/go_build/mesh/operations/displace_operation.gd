## Displacement operations for [GoBuildMesh]: divide faces into a grid that can be sculpted
## without changing the mesh, and turn that grid into real faces.
##
## Modelled on displacements in s&box's Hammer.  For the sculpting, see [SculptOperation].
@tool
class_name DisplaceOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _GRID_SCRIPT := preload("res://addons/go_build/mesh/go_build_displacement.gd")
const _DISPLACED_SCRIPT := preload("res://addons/go_build/mesh/go_build_displaced_faces.gd")
const _SLICE_SCRIPT := preload("res://addons/go_build/mesh/operations/quad_slice_operation.gd")

const _VERTEX_COLORS: Array[StringName] = [&"vertex_colors", &"custom_channel_0",
		&"custom_channel_1", &"custom_channel_2", &"custom_channel_3"]


## Those of [param face_indices] that can be displaced, see
## [method GoBuildDisplacement.can_displace].
static func usable(mesh: GoBuildMesh, face_indices: Array[int]) -> Array[int]:
	return face_indices.filter(func(fi: int) -> bool:
			return fi >= 0 and fi < mesh.faces.size() \
					and GoBuildDisplacement.can_displace(mesh.points_of(mesh.faces[fi])))


## Give the faces at [param face_indices] a grid of [param level], or none if that is 0.  What
## is sculpted already is kept as well as the new grid can show it.  Hollow faces are skipped.
static func set_level(mesh: GoBuildMesh, face_indices: Array[int], level: int) -> void:
	mesh.settle_displacements()
	level = clampi(level, 0, GoBuildDisplacement.MAX_LEVEL)
	for fi: int in usable(mesh, face_indices) if level > 0 else face_indices:
		var face: GoBuildFace = mesh.faces[fi]
		if face.displacement_level == level:
			continue
		GoBuildDisplacement.hold(face)
		face.displacement_level = level
		if level == 0:
			face.displacement_sources = []
			face.displacement_offsets = PackedVector3Array()
	mesh.rebuild_edges()


## Make the faces at [param face_indices] flat again, without taking away their grid.
static func flatten(mesh: GoBuildMesh, face_indices: Array[int]) -> void:
	for fi: int in face_indices:
		mesh.faces[fi].displacement_offsets = PackedVector3Array()


## Turn the grid of all displaced faces into faces that look the same.  Returns the new faces.
static func make_real(mesh: GoBuildMesh) -> Array[int]:
	mesh.settle_displacements()
	var displaced: GoBuildDisplacedFaces = mesh.get_displaced()
	var result: Array[int] = []
	if displaced.indices().is_empty():
		return result
	var group: int = 1
	for face: GoBuildFace in mesh.faces:
		group = maxi(group, face.smooth_group + 1)
	var originals: Dictionary = {}
	for fi: int in displaced.indices():
		originals[fi] = mesh.faces[fi].clone()

	var chains: Dictionary = _divide_edges(mesh, displaced, originals)
	for fi: int in originals:
		var original: GoBuildFace = originals[fi]
		if original.smooth_group == 0:
			original.smooth_group = group
		var cells: Array[GoBuildFace] = _cells(mesh, displaced.surface(fi), original, chains)
		mesh.faces[fi] = cells.pop_front()
		result.append(fi)
		result.append_array(range(mesh.faces.size(), mesh.faces.size() + cells.size()))
		mesh.faces.append_array(cells)
	mesh.rebuild_edges()
	return result


## Put vertices on the edges of the displaced faces, in all faces there, as many as the finest of
## them has points, and move them to where these are.  Returns the vertices of each edge both
## ways, by [code]Vector2i(from, to)[/code].
static func _divide_edges(
		mesh: GoBuildMesh, displaced: GoBuildDisplacedFaces, originals: Dictionary) -> Dictionary:
	var lines: Dictionary = {}   # edge → the points of the finest face on it, from vertex_a
	for fi: int in originals:
		var of: GoBuildDisplacedFaces.Surface = displaced.surface(fi)
		var around: Array[int] = mesh.edges_of_face(fi)
		for side: int in around.size():
			var border: PackedInt32Array = GoBuildDisplacement.borders(of.sides, of.level)[side]
			if lines.has(around[side]) and lines[around[side]].size() >= border.size():
				continue
			var line := PackedVector3Array()
			for index: int in border:
				line.append(of.points[index])
			if originals[fi].vertex_indices[side] != mesh.edges[around[side]].vertex_a:
				line.reverse()
			lines[around[side]] = line
	var chains: Dictionary = {}
	for ei: int in lines:
		var edge: GoBuildEdge = mesh.edges[ei]
		var first: GoBuildDisplacedFaces.Surface = displaced.surface(edge.face_indices[0])
		for fi: int in edge.face_indices:
			var of: GoBuildDisplacedFaces.Surface = displaced.surface(fi)
			if of != null and first != null and not of.is_smooth_with(first) and not edge.is_hard:
				edge.is_hard = true   # They were not shaded as one surface.
				mesh.hard_edge_pairs.append(Vector2i(mini(edge.vertex_a, edge.vertex_b),
						maxi(edge.vertex_a, edge.vertex_b)))
		QuadSliceOperation.divide_edge(mesh, edge, lines[ei].size() - 1, chains)
	for ei: int in lines:
		var edge: GoBuildEdge = mesh.edges[ei]
		var chain: Array[int] = chains[Vector2i(edge.vertex_a, edge.vertex_b)]
		for i: int in chain.size():
			mesh.vertices[chain[i]] = lines[ei][i]
	return chains


## The faces for each cell of the grid [param of] what was [param face], whose edges are in
## [param chains].
static func _cells(
		mesh: GoBuildMesh, of: GoBuildDisplacedFaces.Surface, face: GoBuildFace,
		chains: Dictionary) -> Array[GoBuildFace]:
	var ring: Array[int] = face.vertex_indices
	var vertex_of: Dictionary = {}   # point → vertex
	var between: Dictionary = {}   # two points beside each other on an edge → vertices there
	var borders: Array[PackedInt32Array] = GoBuildDisplacement.borders(of.sides, of.level)
	for side: int in ring.size():
		var chain: Array[int] = chains[Vector2i(ring[side], ring[(side + 1) % ring.size()])]
		var border: PackedInt32Array = borders[side]
		var stride: int = (chain.size() - 1) / (border.size() - 1)
		for i: int in border.size():
			vertex_of[border[i]] = chain[i * stride]
			if i > 0:
				between[Vector2i(border[i - 1], border[i])] = \
						chain.slice((i - 1) * stride + 1, i * stride)
	var colors: Dictionary = {}
	for channel: StringName in _VERTEX_COLORS:
		var all: Array[Color] = mesh.get(channel)
		if not all.is_empty():
			colors[channel] = GoBuildDisplacement.spread(
					ring.map(func(vi: int) -> Color: return all[vi]), of.level)
	for index: int in of.points.size():
		if not vertex_of.has(index):
			vertex_of[index] = mesh.append_vertex_default(of.points[index])
			for channel: StringName in colors:
				mesh.get(channel)[vertex_of[index]] = colors[channel][index]

	var channels: Array[Array] = []   # UVs of the face, spread, and of the cell.
	for name: StringName in [&"uvs", &"uv2s"]:
		var corners: Array[Vector2] = face.get(name)
		if corners.size() == ring.size():
			channels.append([name, GoBuildDisplacement.spread(corners, of.level)])
	var result: Array[GoBuildFace] = []
	var order: PackedInt32Array = GoBuildDisplacement.cells(of.sides, of.level)
	for i: int in range(0, order.size(), 4):
		var cell := GoBuildFace.new()
		cell.copy_look_from(face)
		cell.part = face.part
		cell.hidden = face.hidden
		# The texture lies as on the flat face, which no projection does now.
		cell.uv_projection_mode = GoBuildFace.UvMode.CUSTOM
		for k: int in 4:
			var from: int = order[i + k]
			var to: int = order[i + (k + 1) % 4]
			var extra: Array = between.get(Vector2i(from, to), [])
			cell.vertex_indices.append(vertex_of[from])
			cell.vertex_indices.append_array(extra)
			for channel: Array in channels:
				for step: int in extra.size() + 1:
					cell.get(channel[0]).append((channel[1][from] as Vector2).lerp(
							channel[1][to], float(step) / (extra.size() + 1)))
		result.append(cell)
	return result

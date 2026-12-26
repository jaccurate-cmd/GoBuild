## Edge arch operation for [GoBuildMesh]: bend edges into curves, for example to make the
## top of a doorway round.
##
## An edge bends within the plane of one of its faces, such as the front of a wall.  If it
## has a second face, such as the underside of a doorway, that one is curved along with it.
##
## Modelled on the Edge Arch tool of s&box, which only bends open edges.
@tool
class_name EdgeArchOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _CUT_SCRIPT  := preload("res://addons/go_build/mesh/operations/cut_operation.gd")


## Bend each edge among [param edge_indices] into [param steps] pieces, at least 2, that
## rise [param height] away from the face it bends in, or into that face if negative.  Half
## the length of the edge makes a round arch.
##
## [param offset] widens the arch sideways if positive, and narrows it if negative.
##
## Textures run on over the new parts.  Returns the edges of the arches.
static func apply(
		mesh: GoBuildMesh, edge_indices: Array[int],
		steps: int, height: float, offset: float = 0.0) -> Array[int]:
	var result: Array[int] = []
	if mesh == null:
		return result
	steps = maxi(steps, 2)

	# Everything is measured first, because bending one edge of a face can turn its normal.
	var curves: Dictionary = {}      # edge → the control points of its curve
	var flat_faces: Dictionary = {}  # edge → the face it bends in
	var originals: Dictionary = {}   # face → a copy with the axes of its texture
	var curved_faces: Dictionary = {}
	for ei: int in edge_indices:
		if ei < 0 or ei >= mesh.edges.size() or mesh.edges[ei].face_indices.size() > 2:
			continue
		curves[ei] = _curve_of(
				mesh, mesh.edges[ei], direction_of(mesh, edge_indices, ei) * height, offset)
		flat_faces[ei] = _flat_face_of(mesh, edge_indices, ei)
		for fi: int in mesh.edges[ei].face_indices:
			originals[fi] = TextureAxes.with_axes(mesh, mesh.faces[fi]).clone()
			if fi != flat_faces[ei]:
				curved_faces[fi] = true

	var chains: Dictionary = {}      # edge → its vertices from one end to the other
	for ei: int in curves:
		chains[ei] = _split(mesh, ei, steps)
		_bend(mesh, chains[ei], curves[ei], flat_faces[ei], originals[flat_faces[ei]])
	var arches: Array = chains.values()

	# A quad becomes a row of strips, which need as many vertices on the far side.  All of
	# them have to be there before the first face is divided.
	for fi: int in curved_faces:
		var sides: Array[int] = _bent_sides(mesh, originals[fi], chains)
		if sides.size() == 1 and originals[fi].vertex_indices.size() == 4:
			var ei: int = _edge_at(mesh, originals[fi], sides[0] + 2)
			chains[ei] = _split(mesh, ei, steps)
	for fi: int in curved_faces:
		var sides: Array[int] = _bent_sides(mesh, originals[fi], chains)
		if originals[fi].vertex_indices.size() == 4 and sides.size() == 2 \
				and sides[1] - sides[0] == 2:
			_cut_into_strips(mesh, fi, originals[fi], sides[0], chains)
		else:
			_cut_into_fan(mesh, fi, originals[fi])

	mesh.rebuild_edges()
	for chain: Array[int] in arches:
		for i: int in range(1, chain.size()):
			result.append(mesh.find_edge(chain[i - 1], chain[i]))
	return result


## The direction in which the edge [param ei] rises when [method apply] bends
## [param edge_indices].
static func direction_of(mesh: GoBuildMesh, edge_indices: Array[int], ei: int) -> Vector3:
	var edge: GoBuildEdge = mesh.edges[ei]
	var face: GoBuildFace = mesh.faces[_flat_face_of(mesh, edge_indices, ei)]
	var along: Vector3 = mesh.vertices[edge.vertex_b] - mesh.vertices[edge.vertex_a]
	var ring: Array[int] = face.vertex_indices
	if ring[(ring.find(edge.vertex_a) + 1) % ring.size()] != edge.vertex_b:
		along = -along
	return along.cross(mesh.compute_face_normal(face)).normalized()


## The face in whose plane the edge [param ei] bends.  Of two, the other one is the one
## whose far side is bent as well, like the underside of a doorway, or else the smaller one.
static func _flat_face_of(mesh: GoBuildMesh, edge_indices: Array[int], ei: int) -> int:
	var faces: Array[int] = mesh.edges[ei].face_indices
	if faces.size() == 1:
		return faces[0]
	var is_between: Array = faces.map(func(fi: int) -> bool:
			return edge_indices.has(mesh.opposite_edge_in_quad(fi, ei)))
	if is_between[0] != is_between[1]:
		return faces[1] if is_between[0] else faces[0]
	var is_first_larger: bool = mesh.compute_face_area(mesh.faces[faces[0]]) \
			>= mesh.compute_face_area(mesh.faces[faces[1]])
	return faces[0] if is_first_larger else faces[1]


## The four control points of a Bézier curve.
static func _curve_of(
		mesh: GoBuildMesh, edge: GoBuildEdge, rise: Vector3, offset: float) -> PackedVector3Array:
	var start: Vector3 = mesh.vertices[edge.vertex_a]
	var end: Vector3 = mesh.vertices[edge.vertex_b]
	# The top of the curve is at three quarters of the height of its middle points.
	var lift: Vector3 = rise / 0.75
	# Moving the middle points further inwards would fold the curve back on itself.
	var spread: Vector3 = (end - start).normalized() \
			* maxf(offset, -0.75 * start.distance_to(end))
	return [start, start + lift - spread, end + lift + spread, end]


## Divide the edge [param ei] evenly.  Returns its vertices from one end to the other.
static func _split(mesh: GoBuildMesh, ei: int, steps: int) -> Array[int]:
	var edge: GoBuildEdge = mesh.edges[ei]
	var chain: Array[int] = [edge.vertex_a]
	for i: int in range(1, steps):
		chain.append(CutOperation.split_edge(mesh, ei, 1.0 / (steps - i + 1)))
		edge.vertex_a = chain[i]   # Go on with the rest of it.
	chain.append(edge.vertex_b)
	edge.vertex_a = chain[0]
	return chain


## Move [param chain] onto [param curve], and keep the texture of the face it bends in still.
static func _bend(
		mesh: GoBuildMesh, chain: Array[int], curve: PackedVector3Array,
		fi: int, texture: GoBuildFace) -> void:
	var face: GoBuildFace = mesh.faces[fi]
	for i: int in range(1, chain.size() - 1):
		var vi: int = chain[i]
		var moved: Vector3 = curve[0].bezier_interpolate(curve[1], curve[2], curve[3],
				float(i) / (chain.size() - 1)) - mesh.vertices[vi]
		mesh.vertices[vi] += moved
		if face.uvs.size() == face.vertex_indices.size():
			face.uvs[face.vertex_indices.find(vi)] += Vector2(
					texture.uv_axis_u.dot(moved), texture.uv_axis_v.dot(moved))


## The edge that was side [param side] of [param original].  The edges are still those from
## before the operation.
static func _edge_at(mesh: GoBuildMesh, original: GoBuildFace, side: int) -> int:
	var ring: Array[int] = original.vertex_indices
	return mesh.find_edge(ring[side % ring.size()], ring[(side + 1) % ring.size()])


## The sides of [param original] that were divided.
static func _bent_sides(
		mesh: GoBuildMesh, original: GoBuildFace, chains: Dictionary) -> Array[int]:
	var result: Array[int] = []
	for side: int in original.vertex_indices.size():
		if chains.has(_edge_at(mesh, original, side)):
			result.append(side)
	return result


## Divide the quad [param fi] between its opposite sides [param side] and the one after next.
static func _cut_into_strips(
		mesh: GoBuildMesh, fi: int, original: GoBuildFace, side: int, chains: Dictionary) -> void:
	var near: Array[int] = chains[_edge_at(mesh, original, side)].duplicate()
	var far: Array[int] = chains[_edge_at(mesh, original, side + 2)].duplicate()
	if near[0] != original.vertex_indices[side]:
		near.reverse()
	if far[0] != original.vertex_indices[(side + 3) % 4]:
		far.reverse()
	var strips: Array[int] = []
	var folds: Array[Vector2i] = [Vector2i(near[0], far[0])]
	for i: int in range(1, near.size() - 1):
		strips.append(mesh.faces.size())
		folds.append(Vector2i(near[i], far[i]))
		CutOperation.split_face(mesh, fi, near[i], far[i])
	strips.append(fi)
	TextureAxes.continue_over(mesh, original, strips, folds)


## Divide face [param fi] into triangles around its middle.
## ponytail: concave faces can fold over; go by their triangles if that comes up.
static func _cut_into_fan(mesh: GoBuildMesh, fi: int, original: GoBuildFace) -> void:
	var face: GoBuildFace = mesh.faces[fi]
	var corners: Array[int] = original.vertex_indices
	var middle: int = mesh.append_vertex_lerp(corners[0], corners[corners.size() / 2],
			mesh.compute_centroid(corners), 0.5)
	var count: int = face.vertex_indices.size()
	for i: int in count:
		var next: int = (i + 1) % count
		var piece := GoBuildFace.new()
		piece.copy_settings_from(face)
		piece.vertex_indices = [face.vertex_indices[i], face.vertex_indices[next], middle]
		piece.uvs = _fan_uvs(face, face.uvs, corners, i, next)
		piece.uv2s = _fan_uvs(face, face.uv2s, corners, i, next)
		if i == 0:
			mesh.faces[fi] = piece
		else:
			mesh.faces.append(piece)


## The part of [param channel] for the triangle between two corners of [param face] and the
## middle of [param corners].
static func _fan_uvs(
		face: GoBuildFace, channel: Array[Vector2], corners: Array[int],
		from: int, to: int) -> Array[Vector2]:
	if channel.size() != face.vertex_indices.size():
		return []
	var middle := Vector2.ZERO
	for vi: int in corners:
		middle += channel[face.vertex_indices.find(vi)] / corners.size()
	return [channel[from], channel[to], middle]

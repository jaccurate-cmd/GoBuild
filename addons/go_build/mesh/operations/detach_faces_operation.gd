## Detach and duplicate faces of a [GoBuildMesh], within the same mesh.
##
## Either way the faces end up as a [member GoBuildFace.part] of their own: they can be
## moved without pulling along what they came from, even though they start out in the
## same place.  Welding joins them again.
##
## Modelled on Detach Faces in s&box's Hammer.
@tool
class_name DetachFacesOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")


## Cut the faces at [param face_indices] loose from the rest of [param mesh].  They stay
## attached to each other and keep their indices.
static func apply(mesh: GoBuildMesh, face_indices: Array[int]) -> void:
	var selected: Dictionary = {}
	for fi: int in face_indices:
		if fi >= 0 and fi < mesh.faces.size():
			selected[fi] = true
	if selected.is_empty():
		return

	var shared: Dictionary = {}   # vertices that other faces use
	var part: int = 0
	for fi: int in mesh.faces.size():
		part = maxi(part, mesh.faces[fi].part)
		if not selected.has(fi):
			for vi: int in mesh.faces[fi].vertex_indices:
				shared[vi] = true

	var copy_of: Dictionary = {}
	var is_edge: Dictionary = {}   # edges of the selected faces, before the change
	for fi: int in selected:
		var face: GoBuildFace = mesh.faces[fi]
		face.part = part + 1
		var ring: Array[int] = face.vertex_indices.duplicate()
		for corner: int in ring.size():
			var vi: int = ring[corner]
			var previous: int = ring[corner - 1]
			is_edge[Vector2i(mini(vi, previous), maxi(vi, previous))] = true
			if shared.has(vi):
				if not copy_of.has(vi):
					copy_of[vi] = mesh.append_vertex_from(vi, mesh.vertices[vi])
				face.vertex_indices[corner] = copy_of[vi]

	for pair: Vector2i in mesh.hard_edge_pairs.duplicate():
		if is_edge.has(pair) and (copy_of.has(pair.x) or copy_of.has(pair.y)):
			var a: int = copy_of.get(pair.x, pair.x)
			var b: int = copy_of.get(pair.y, pair.y)
			mesh.hard_edge_pairs.append(Vector2i(mini(a, b), maxi(a, b)))
	mesh.rebuild_edges()


## Add a loose copy of the faces at [param face_indices] in the same place.
## Returns the indices of the new faces.
static func duplicate_faces(mesh: GoBuildMesh, face_indices: Array[int]) -> Array[int]:
	var copies: Array[int] = []
	var count: int = mesh.faces.size()
	for fi: int in face_indices:
		if fi >= 0 and fi < count:
			copies.append(mesh.faces.size())
			mesh.faces.append(mesh.faces[fi].clone())
	apply(mesh, copies)
	return copies

## Closes seams in the texture at chosen vertices: every face gets the same UV there.
##
## Modelled on Weld UVs in s&box's Hammer.
@tool
class_name UvWeldVertices
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")


## Give all face corners at the vertices of [param vertex_indices] the average of their UVs.
## Vertices in the same place count as one.  Faces that change keep their UVs from now on.
static func apply(mesh: GoBuildMesh, vertex_indices: Array[int]) -> void:
	var corners: Dictionary = {}   # place → its corners, each as face and position in it
	for vi: int in vertex_indices:
		if vi >= 0 and vi < mesh.coincident_groups.size():
			corners[mesh.coincident_groups[vi]] = []
	for face: GoBuildFace in mesh.faces:
		if face.uvs.size() != face.vertex_indices.size():
			continue
		for k: int in face.uvs.size():
			var place: int = mesh.coincident_groups[face.vertex_indices[k]]
			if corners.has(place):
				corners[place].append([face, k])
	for place: int in corners:
		var middle := Vector2.ZERO
		for corner: Array in corners[place]:
			middle += corner[0].uvs[corner[1]] / corners[place].size()
		for corner: Array in corners[place]:
			if not corner[0].uvs[corner[1]].is_equal_approx(middle):
				corner[0].uvs[corner[1]] = middle
				corner[0].uv_projection_mode = GoBuildFace.UvMode.CUSTOM

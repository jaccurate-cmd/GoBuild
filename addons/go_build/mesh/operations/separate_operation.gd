## Separate operation for [GoBuildMesh]: find the loose parts of a mesh, and reduce it
## to one of them.
##
## Modelled on Separate Mesh Components in s&box's Hammer.
@tool
class_name SeparateOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _DELETE_SCRIPT := preload("res://addons/go_build/mesh/operations/delete_operation.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")


## The face indices of each part of [param mesh] that is not connected to the rest.
##
## Faces are connected when they share a vertex, or have open edges in the same place.
## The latter keeps meshes that were never welded, such as imports, from falling apart
## into single faces, while closed shapes that only touch still count as separate.
static func find_parts(mesh: GoBuildMesh) -> Array[Array]:
	var parent: Array[int] = []
	parent.assign(range(mesh.vertices.size()))
	for face: GoBuildFace in mesh.faces:
		for vi: int in face.vertex_indices:
			WeldOperation.union_roots(parent, face.vertex_indices[0], vi)
	var open: Dictionary = {}
	for edge: GoBuildEdge in mesh.edges:
		if not edge.is_boundary():
			continue
		var a: int = mesh.coincident_groups[edge.vertex_a]
		var b: int = mesh.coincident_groups[edge.vertex_b]
		var key := Vector2i(mini(a, b), maxi(a, b))
		if open.has(key):
			WeldOperation.union_roots(parent, open[key], edge.vertex_a)
		else:
			open[key] = edge.vertex_a

	var parts: Dictionary = {}
	for fi: int in mesh.faces.size():
		var root: int = WeldOperation.find_root(parent, mesh.faces[fi].vertex_indices[0])
		if not parts.has(root):
			parts[root] = [] as Array[int]
		parts[root].append(fi)
	var result: Array[Array] = []
	result.assign(parts.values())
	return result


## Remove every face of [param mesh] except [param face_indices].
static func keep_only(mesh: GoBuildMesh, face_indices: Array[int]) -> void:
	var kept: Dictionary = {}
	for fi: int in face_indices:
		kept[fi] = true
	var others: Array[int] = []
	for fi: int in mesh.faces.size():
		if not kept.has(fi):
			others.append(fi)
	DeleteOperation.apply_faces(mesh, others)

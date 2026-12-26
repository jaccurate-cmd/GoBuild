## Thicken operation for [GoBuildMesh]: give open sheets of faces a back and sides, so
## they become solid.
##
## Modelled on Thicken Faces in s&box's Hammer.
@tool
class_name ThickenOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _FLIP_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/flip_normals_operation.gd")
const _EXTRUDE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/extrude_operation.gd")


## Make the sheets among [param face_indices] [param thickness] thick.  The faces stay
## where they are; the thickness goes behind them.  Faces that are not on a sheet
## ([method sheet_faces]) are left alone.
##
## The new faces are textured upright to the grid, as placed by [param transform], the
## node's global transform.
static func apply(
		mesh: GoBuildMesh, face_indices: Array[int], thickness: float,
		transform: Transform3D = Transform3D.IDENTITY) -> void:
	var first: int = mesh.faces.size()
	var backs: Array[int] = []
	for fi: int in sheet_faces(mesh, face_indices):
		var back: GoBuildFace = mesh.faces[fi].clone()
		FlipNormalsOperation.flip_face(back)
		backs.append(mesh.faces.size())
		mesh.faces.append(back)
	if backs.is_empty():
		return
	ExtrudeOperation.apply(mesh, backs, thickness)

	var added: Array[int] = []
	added.assign(range(first, mesh.faces.size()))
	TextureAxes.align_to_grid(mesh, added, transform)
	for fi: int in added:
		# Leave the new faces to the node's Auto UV, if it has one.
		mesh.faces[fi].uv_projection_mode = GoBuildFace.UvMode.NONE
		if fi >= first + backs.size():
			mesh.faces[fi].smooth_group = 0   # Do not round off the rim.


## Those of [param face_indices] that belong to a sheet: a group of joined faces with
## nothing else attached to its edges, and with at least one edge open.
## Requires an up-to-date edge list ([method GoBuildMesh.rebuild_edges]).
static func sheet_faces(mesh: GoBuildMesh, face_indices: Array[int]) -> Array[int]:
	var selected: Dictionary = {}
	for fi: int in face_indices:
		if fi >= 0 and fi < mesh.faces.size() and mesh.faces[fi].vertex_indices.size() >= 3:
			selected[fi] = true
	var result: Array[int] = []
	var seen: Dictionary = {}
	for start: int in selected:
		if seen.has(start):
			continue
		seen[start] = true
		var group: Array[int] = [start]
		var is_open: bool = false
		var is_attached: bool = false
		var next: int = 0
		while next < group.size():
			for ei: int in mesh.edges_of_face(group[next]):
				var around: Array[int] = mesh.edges[ei].face_indices
				is_open = is_open or around.size() == 1
				is_attached = is_attached or around.size() > 2
				for fi: int in around:
					if not selected.has(fi):
						is_attached = true
					elif not seen.has(fi):
						seen[fi] = true
						group.append(fi)
			next += 1
		if is_open and not is_attached:
			result.append_array(group)
	return result

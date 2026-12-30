## Normals at the corners of smooth faces, averaged over the faces around them.
##
## Faces average with those in the same region: a set of faces with the same non-zero
## [member GoBuildFace.smooth_group] that are joined by edges that are not hard.
##
## Keep one of these to update it, such as during a preview.  As long as the faces are connected
## the same way, only the corners around faces that turned are worked out again.
@tool
class_name GoBuildSmoothNormals
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")

## By face: the normal at each of its corners, empty for a flat face.
var by_face: Array[PackedVector3Array] = []

## By face: which region it is in, -1 for a flat face.
var _regions: Array[int] = []
## By vertex and region, see [method _key]: the faces there, in order.
var _faces_at: Dictionary = {}
## Like [member _faces_at], the averaged normals.
var _normals: Dictionary = {}
## The normals of the faces that these were made from.
var _face_normals: Array[Vector3] = []
## All that the regions depend on.
var _connections: Array = []


## Bring this up to date with [param mesh], whose faces have [param face_normals].
func update(mesh: GoBuildMesh, face_normals: Array[Vector3]) -> void:
	var rings: Array = []
	var groups := PackedInt32Array()
	for face: GoBuildFace in mesh.faces:
		rings.append(face.vertex_indices)
		groups.append(face.smooth_group)
	var due: Dictionary = {}   # Keys of the normals to work out.
	var connections: Array = [rings, groups, mesh.hard_edge_pairs]
	if connections != _connections:
		_connections = connections.duplicate(true)
		_connect(mesh, groups)
		due = _faces_at
	elif not _faces_at.is_empty():
		for fi: int in face_normals.size():
			if _regions[fi] != -1 and face_normals[fi] != _face_normals[fi]:
				for vi: int in mesh.faces[fi].vertex_indices:
					due[_key(vi, _regions[fi])] = true
	if due.is_empty():
		return
	_face_normals = face_normals.duplicate()

	var turned: Dictionary = {}   # Faces with a corner that is due.
	for key: int in due:
		var sum := Vector3.ZERO
		for fi: int in _faces_at[key]:
			sum += face_normals[fi]
			turned[fi] = true
		_normals[key] = sum.normalized()
	for fi: int in turned:
		var corners := PackedVector3Array()
		for vi: int in mesh.faces[fi].vertex_indices:
			corners.append(_normals[_key(vi, _regions[fi])])
		by_face[fi] = corners


static func _key(vertex: int, region: int) -> int:
	return region << 32 | vertex


## Find the regions, and which of their faces are at each vertex.
func _connect(mesh: GoBuildMesh, groups: PackedInt32Array) -> void:
	_faces_at = {}
	_normals = {}
	by_face.clear()
	by_face.resize(groups.size())
	_regions.resize(groups.size())
	_regions.fill(-1)
	if groups.count(0) == groups.size() or mesh.edges.is_empty():
		return
	var edges: Array[GoBuildEdge] = mesh.edges
	var next: int = 0
	for start: int in groups.size():
		if groups[start] == 0 or _regions[start] != -1:
			continue
		_regions[start] = next
		var queue: Array[int] = [start]
		while not queue.is_empty():
			for ei: int in mesh.edges_of_face(queue.pop_back()):
				if edges[ei].is_hard:
					continue
				for fi: int in edges[ei].face_indices:
					if _regions[fi] == -1 and groups[fi] == groups[start]:
						_regions[fi] = next
						queue.append(fi)
		next += 1
	for fi: int in groups.size():
		if _regions[fi] != -1:
			for vi: int in mesh.faces[fi].vertex_indices:
				_faces_at.get_or_add(_key(vi, _regions[fi]), []).append(fi)

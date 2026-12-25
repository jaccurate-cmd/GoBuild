## UV island detection, shared by [UvIslandSelect], [UvPackIslands] and
## [UvStitchIslands].
##
## Two faces belong to the same island when they share an edge of the mesh and
## place it at the same spot in UV space.  Sharing UV positions alone is not
## enough: faces stacked on top of each other in UV space are separate islands.
class_name UvTopology
extends RefCounted

const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")

## Positions and UVs closer than this count as the same.
const EPSILON: float = 0.0001


## Group [param face_indices] into UV islands, each an [Array[int]] of faces.
## Faces outside [param face_indices] do not connect islands.
static func build_islands(mesh: GoBuildMesh, face_indices: Array[int]) -> Array[Array]:
	var keys_of_face: Dictionary = {}
	var faces_of_key: Dictionary = {}
	for fi: int in face_indices:
		keys_of_face[fi] = _edge_keys(mesh, mesh.faces[fi])
		for key: Array in keys_of_face[fi]:
			if not faces_of_key.has(key):
				faces_of_key[key] = []
			faces_of_key[key].append(fi)

	var islands: Array[Array] = []
	var visited: Dictionary = {}
	for seed_face: int in face_indices:
		if visited.has(seed_face):
			continue
		visited[seed_face] = true
		var island: Array[int] = [seed_face]
		var next: int = 0
		while next < island.size():
			for key: Array in keys_of_face[island[next]]:
				for neighbour: int in faces_of_key[key]:
					if not visited.has(neighbour):
						visited[neighbour] = true
						island.append(neighbour)
			next += 1
		islands.append(island)
	return islands


## One key per edge of [param face], equal for faces that share the edge both in
## the mesh and in UV space.  Uses positions, so unwelded meshes work too.
static func _edge_keys(mesh: GoBuildMesh, face: GoBuildFace) -> Array[Array]:
	var keys: Array[Array] = []
	var count: int = face.vertex_indices.size()
	if face.uvs.size() != count:
		return keys
	for i: int in count:
		var a: Array = _corner_key(mesh, face, i)
		var b: Array = _corner_key(mesh, face, (i + 1) % count)
		keys.append(a + b if a < b else b + a)
	return keys


static func _corner_key(mesh: GoBuildMesh, face: GoBuildFace, corner: int) -> Array:
	return [
		Vector3i((mesh.vertices[face.vertex_indices[corner]] / EPSILON).round()),
		Vector2i((face.uvs[corner] / EPSILON).round()),
	]

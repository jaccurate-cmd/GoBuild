## Select all faces in the same UV island as a given face.
## See [UvTopology] for what counts as an island.
@tool
class_name UvIslandSelect
extends RefCounted

const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _UV_TOPO_SCRIPT := preload("res://addons/go_build/uv/uv_topology.gd")


## Return all face indices in the UV island that contains [param seed_face].
## [param mesh] is the [GoBuildMesh] to search.
static func select_island(mesh: GoBuildMesh, seed_face: int) -> Array[int]:
	for island: Array[int] in build_all_islands(mesh):
		if island.has(seed_face):
			return island
	return []


## Return all UV islands as an array of face-index arrays.
static func build_all_islands(mesh: GoBuildMesh) -> Array[Array]:
	var all_faces: Array[int] = []
	all_faces.assign(range(mesh.faces.size()))
	return UvTopology.build_islands(mesh, all_faces)

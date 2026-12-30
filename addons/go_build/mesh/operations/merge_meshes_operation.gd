## Merge operation for [GoBuildMesh]: add one mesh to another.
##
## Modelled on Merge Meshes in s&box's Hammer.
@tool
class_name MergeMeshesOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")
const _TRANSFORM_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/transform_operation.gd")

## Open edges this close together are joined.
const JOIN_DISTANCE: float = 1e-3

## Per-vertex data and what vertices without it count as having.
const _VERTEX_DATA: Dictionary = {
	"vertex_colors": Color.WHITE,
	"custom_channel_0": Color(0, 0, 0, 0),
	"custom_channel_1": Color(0, 0, 0, 0),
	"custom_channel_2": Color(0, 0, 0, 0),
	"custom_channel_3": Color(0, 0, 0, 0),
}


## Add [param source] to [param mesh], placed by [param transform].  Where open edges
## of the two meet, they are joined.  [param source] is left alone.
static func apply(mesh: GoBuildMesh, source: GoBuildMesh, transform: Transform3D) -> void:
	var first: int = mesh.vertices.size()
	append(mesh, source, transform)
	mesh.rebuild_edges()
	var open: Array[Vector2i] = []
	for edge: GoBuildEdge in mesh.edges:
		if edge.is_boundary():
			open.append(Vector2i(edge.vertex_a, edge.vertex_b))
	if join_edges(mesh, open, first):
		mesh.compact_vertices()
		mesh.rebuild_edges()


## Like [method apply], but joins nothing and leaves the mesh's edges out of date.
static func append(mesh: GoBuildMesh, source: GoBuildMesh, transform: Transform3D) -> void:
	source.settle_displacements()   # They are taken from where the corners were last.
	var first: int = mesh.vertices.size()
	for vertex: Vector3 in source.vertices:
		mesh.vertices.append(transform * vertex)
	for data: String in _VERTEX_DATA:
		var to: Array[Color] = mesh[data]
		var from: Array[Color] = source[data]
		if to.is_empty() and from.is_empty():
			continue
		while to.size() < first:
			to.append(_VERTEX_DATA[data])
		to.append_array(from)
		while to.size() < mesh.vertices.size():
			to.append(_VERTEX_DATA[data])

	# Before adding faces: it depends on which slots the mesh's own faces use.
	var slots: Dictionary = _merge_slots(mesh, source)
	for source_face: GoBuildFace in source.faces:
		var face: GoBuildFace = source_face.clone()
		for corner: int in face.vertex_indices.size():
			face.vertex_indices[corner] += first
		face.material_index = slots[face.material_index]
		TransformOperation.apply_to_face(face, transform)
		mesh.faces.append(face)
	for pair: Vector2i in source.hard_edge_pairs:
		mesh.hard_edge_pairs.append(pair + Vector2i(first, first))


## Make room for [param source]'s materials.  Returns which slot of [param mesh] each
## slot that [param source]'s faces use has become.
static func _merge_slots(mesh: GoBuildMesh, source: GoBuildMesh) -> Dictionary:
	for face: GoBuildFace in mesh.faces:
		# A slot that does not exist shows no material; give it an empty one.
		while mesh.material_slots.size() <= face.material_index:
			mesh.material_slots.append(null)
	var slots: Dictionary = {}
	for face: GoBuildFace in source.faces:
		var index: int = face.material_index
		if slots.has(index):
			continue
		var material: Material = null
		if index < source.material_slots.size():
			material = source.material_slots[index]
		slots[index] = mesh.material_slots.find(material)
		if slots[index] == -1:
			slots[index] = mesh.material_slots.size()
			mesh.material_slots.append(material)
	return slots


## Join the edges in [param open], which hold their vertices in the order that their only
## face has them, where they run along each other with the faces continuing.  With
## [param first] set, only join those of the vertices from there on to those of earlier
## ones, which must come first.  Returns whether any were joined; if so, the mesh is
## left with unused vertices and its edges out of date.
static func join_edges(mesh: GoBuildMesh, open: Array[Vector2i], first: int = -1) -> bool:
	var places: Array[int] = WeldOperation.group_by_distance(mesh.vertices, JOIN_DISTANCE)
	var unmatched: Dictionary = {}
	var parent: Array[int] = []
	parent.assign(range(mesh.vertices.size()))
	for edge: Vector2i in open:
		var key := Vector2i(places[edge.y], places[edge.x])
		var is_added: bool = edge.x >= first
		if not is_added or not unmatched.has(key):
			if not is_added or first == -1:
				unmatched[Vector2i(key.y, key.x)] = edge
			continue
		var other: Vector2i = unmatched[key]
		unmatched.erase(key)  # A third face on the same edge would be non-manifold.
		WeldOperation.union_roots(parent, edge.x, other.y)
		WeldOperation.union_roots(parent, edge.y, other.x)

	var remap: Dictionary = {}
	for vi: int in parent.size():
		var root: int = WeldOperation.find_root(parent, vi)
		if root != vi:
			remap[vi] = root
	if not remap.is_empty():
		WeldOperation.apply_remap(mesh, remap)
	return not remap.is_empty()

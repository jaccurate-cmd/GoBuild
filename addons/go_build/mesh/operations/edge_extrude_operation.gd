## Edge extrude operation for [GoBuildMesh].
##
## Extrudes each selected edge by creating two new vertices at the same
## positions as the original edge endpoints and adding a new quad face that
## connects the original edge to the new one.  Two selected edges that meet in a
## vertex share the new one, so their new faces are joined like the edges were.
##
## The new face starts as a zero-area (degenerate) quad — both pairs of
## vertices are coincident — so the caller is expected to immediately move
## the new boundary edge (the [code]na[/code]/[code]nb[/code] pair) away from
## the mesh to give the face area.
##
## Both boundary and interior edges are processed.  Extruding an interior
## edge creates a T-junction (the original edge gains a third adjacent face)
## which matches Blender's "Extrude Edges and Move" behaviour for interior edges.
##
## The new face walks the shared edge in the opposite direction to the adjacent
## face, which is the condition for two neighbouring faces to be consistently
## oriented -- so the extruded quad keeps the source face's outward side.
##
## [method GoBuildMesh.rebuild_edges] is called automatically inside
## [method apply]. The method returns the indices of all newly created edges
## that form the new boundary (the [code]na[/code]↔[code]nb[/code] pairs) so
## callers can update the selection to point at the extruded edge.
@tool
class_name EdgeExtrudeOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")


## Extrude the boundary edges at [param edge_indices] on [param mesh].
##
## Returns the new boundary edge indices (one per successfully extruded source
## edge) so callers can update the selection.
## [method GoBuildMesh.rebuild_edges] is called automatically on completion.
## [param width] offsets the new edge vertices by this distance along the
## average outward normal of the adjacent face(s).  A shared vertex goes where it is
## this far out for both edges.  0.0 creates a zero-area
## face (caller moves the vertices later, e.g. via Shift+drag).
static func apply(
		mesh: GoBuildMesh,
		edge_indices: Array[int],
		width: float = 0.0,
) -> Array[int]:
	if mesh == null or edge_indices.is_empty():
		return []

	# Collect valid edge indices (bounds-checked).  Snapshot before mutating
	# because rebuild_edges invalidates face_indices on existing edges.
	var valid_indices: Array[int] = []
	for ei: int in edge_indices:
		if ei >= 0 and ei < mesh.edges.size():
			valid_indices.append(ei)

	if valid_indices.is_empty():
		return []

	var edges_at: Dictionary = {}  # source vertex -> its extruded edges
	for ei: int in valid_indices:
		edges_at.get_or_add(mesh.edges[ei].vertex_a, []).append(ei)
		edges_at.get_or_add(mesh.edges[ei].vertex_b, []).append(ei)
	var directions: Dictionary = _directions(mesh, valid_indices, edges_at)
	var normals: Dictionary = {}
	for ei: int in valid_indices:
		normals[ei] = _edge_normal(mesh, mesh.edges[ei])

	# After rebuild_edges the returned edge indices are found by matching
	# the na/nb vertex index pairs, which are stored per-extrusion below.
	var new_vert_pairs: Array = []  # Array of [na, nb] int pairs.
	var shared: Dictionary = {}     # source vertex -> new vertex

	for ei: int in valid_indices:
		var pair: Array[int] = []
		for vi: int in directions[ei]:
			if shared.has(vi):
				pair.append(shared[vi])
				continue
			var meeting: Array = edges_at[vi]
			# Joining more than two would put more than two faces on one edge, and joining
			# two that run against each other would turn one of the faces inside out.
			var joins: bool = meeting.size() == 2 \
					and directions[meeting[0]].find(vi) != directions[meeting[1]].find(vi)
			var offset: Vector3 = normals[ei] * width
			if joins:
				offset = _shared_offset(normals[meeting[0]], normals[meeting[1]], width)
			pair.append(mesh.append_vertex_from(vi, mesh.vertices[vi] + offset))
			if joins:
				shared[vi] = pair[-1]
		_add_face(mesh, mesh.edges[ei], directions[ei], pair)
		new_vert_pairs.append(pair)

	mesh.rebuild_edges()

	# Re-locate new boundary edges by matching the na/nb pairs.
	var result: Array[int] = []
	for pair in new_vert_pairs:
		var na: int = pair[0]
		var nb: int = pair[1]
		for new_ei: int in mesh.edges.size():
			var e: GoBuildEdge = mesh.edges[new_ei]
			if e.connects(na, nb) and e.is_boundary():
				result.append(new_ei)
				break
	return result


## The vertices [code][va, vb][/code] of each edge, in the order in which the adjacent face
## walks them.  An edge between two faces can go either way, so it follows the edge before it.
static func _directions(
		mesh: GoBuildMesh,
		edge_indices: Array[int],
		edges_at: Dictionary,
) -> Dictionary:
	var result: Dictionary = {}
	# Taken from the end: edges with one face come first, as those have only one direction.
	var queue: Array[int] = edge_indices.duplicate()
	queue.sort_custom(func(a: int, b: int) -> bool:
		return not mesh.edges[a].is_boundary() and mesh.edges[b].is_boundary())
	while not queue.is_empty():
		var ei: int = queue.pop_back()
		if result.has(ei):
			continue
		var edge: GoBuildEdge = mesh.edges[ei]
		var ends: Array[int] = [edge.vertex_a, edge.vertex_b]
		if not edge.face_indices.is_empty() \
				and not _face_walks(mesh.faces[edge.face_indices[0]], ends[0], ends[1]):
			ends.reverse()
		for vi: int in [edge.vertex_a, edge.vertex_b]:
			if edges_at[vi].size() != 2:
				continue
			var other: int = edges_at[vi][0] if edges_at[vi][1] == ei else edges_at[vi][1]
			if not result.has(other):
				queue.append(other)
			elif not edge.is_boundary() and result[other].find(vi) == ends.find(vi):
				ends.reverse()
				break
		result[ei] = ends
	return result


## The average normal of the faces of [param edge].
static func _edge_normal(mesh: GoBuildMesh, edge: GoBuildEdge) -> Vector3:
	var normal := Vector3.ZERO
	for fi: int in edge.face_indices:
		normal += mesh.compute_face_normal(mesh.faces[fi])
	return normal.normalized()


## How far a shared vertex moves to be [param width] out along both normals.
static func _shared_offset(a: Vector3, b: Vector3, width: float) -> Vector3:
	# Limited, because the point is far away if the faces nearly fold onto each other.
	return (a + b) * width / maxf(1.0 + a.dot(b), 0.25)


## Add the quad between the source edge [param from] and the new edge [param to].
##
## The adjacent face walks va→vb, so the new face walks vb→va.  Faces that
## share an edge in opposite directions agree on which side is outward, so
## the extruded quad inherits the source face's normal orientation.
static func _add_face(
		mesh: GoBuildMesh,
		edge: GoBuildEdge,
		from: Array[int],
		to: Array[int],
) -> void:
	var face := GoBuildFace.new()
	face.vertex_indices = [from[1], from[0], to[0], to[1]]
	# Simple planar UV: bottom-left → bottom-right → top-right → top-left.
	face.uvs = [Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)]
	# Inherit material from the adjacent face so the new face blends in.
	if not edge.face_indices.is_empty():
		face.material_index = mesh.faces[edge.face_indices[0]].material_index
	mesh.faces.append(face)


## Returns [code]true[/code] if [param face] walks its vertex loop straight from
## [param va] to [param vb].
static func _face_walks(face: GoBuildFace, va: int, vb: int) -> bool:
	var vc: int = face.vertex_indices.size()
	for i: int in vc:
		if face.vertex_indices[i] == va and face.vertex_indices[(i + 1) % vc] == vb:
			return true
	return false

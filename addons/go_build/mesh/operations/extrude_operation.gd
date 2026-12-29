## Extrude face(s) operation for [GoBuildMesh].
##
## Selected faces that share an edge are extruded together as one region: side
## walls go up only along the region's outline, and the faces stay joined to each
## other on top.  Faces that share nothing, or only touch at a corner, extrude
## separately.
##
## Every face moves [param distance] along its own normal.  Where a region bends,
## shared vertices move along the mitre so the walls keep an even thickness.
##
## [method GoBuildMesh.rebuild_edges] is called automatically inside
## [method apply].
@tool
class_name ExtrudeOperation
extends RefCounted

# Self-preloads — dependency order.
# GoBuildFace / GoBuildEdge / GoBuildMesh live in mesh/ which is scanned
# before operations/ alphabetically, but explicit preloads are required per
# the self-preload rule whenever a class name is used as a compile-time type.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")


## Extrude the faces at [param face_indices] on [param mesh] by [param distance].
##
## Invalid (out-of-range) indices and degenerate faces are silently skipped.
## The selected faces keep their indices and UVs and end up on top.
static func apply(mesh: GoBuildMesh, face_indices: Array[int], distance: float) -> void:
	if mesh == null:
		return
	extrude(mesh, face_indices, distance)
	# Vertices in the middle of a region are no longer used by anything.
	mesh.compact_vertices()
	mesh.rebuild_edges()


## Like [method apply], but keeps the vertices that are no longer used and leaves the
## mesh's edges out of date, to extrude several times in a row.  With [param separate],
## faces that share an edge do not stay joined, and each gets walls all around.
static func extrude(
		mesh: GoBuildMesh, face_indices: Array[int], distance: float,
		separate: bool = false) -> void:
	var selected: Dictionary = {}   # face index → id of its first corner
	var corner_count: int = 0
	for fi: int in face_indices:
		if fi >= 0 and fi < mesh.faces.size() and not selected.has(fi) \
				and mesh.faces[fi].vertex_indices.size() >= 3:
			selected[fi] = corner_count
			corner_count += mesh.faces[fi].vertex_indices.size()
	if selected.is_empty():
		return

	# Work from faces rather than a possibly stale edge list.
	var edge_uses: Dictionary = {}   # edge, and its face if separate → [[face index, corner], …]
	for fi: int in selected:
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for k: int in ring.size():
			var next: int = ring[(k + 1) % ring.size()]
			var key := Vector3i(mini(ring[k], next), maxi(ring[k], next), fi if separate else -1)
			if not edge_uses.has(key):
				edge_uses[key] = []
			(edge_uses[key] as Array).append([fi, k])

	var parent: Array[int] = _join_corners(mesh, selected, corner_count, edge_uses)
	var top_of: Dictionary = _create_top_vertices(mesh, selected, parent, distance)

	for uses: Array in edge_uses.values():
		if uses.size() == 2:
			continue   # Inside the region — no wall.
		for use: Array in uses:
			_add_wall(mesh, use[0], use[1], selected[use[0]], parent, top_of)

	for fi: int in selected:
		var face: GoBuildFace = mesh.faces[fi]
		for k: int in face.vertex_indices.size():
			face.vertex_indices[k] = top_of[parent[selected[fi] + k]]


## Group the corners of the selected faces that must share one top vertex: those
## meeting at a vertex and connected through edges inside the region.  Returns the
## group id of every corner.
static func _join_corners(
		mesh: GoBuildMesh,
		selected: Dictionary,
		corner_count: int,
		edge_uses: Dictionary,
) -> Array[int]:
	var parent: Array[int] = []
	parent.assign(range(corner_count))
	for uses: Array in edge_uses.values():
		if uses.size() != 2:
			continue
		var by_vertex: Dictionary = {}   # vertex → corner id in the first face
		for use: Array in uses:
			var ring: Array[int] = mesh.faces[use[0]].vertex_indices
			for k: int in [use[1], (use[1] + 1) % ring.size()]:
				var corner: int = selected[use[0]] + k
				if by_vertex.has(ring[k]):
					WeldOperation.union_roots(parent, by_vertex[ring[k]], corner)
				else:
					by_vertex[ring[k]] = corner
	for corner: int in corner_count:
		parent[corner] = WeldOperation.find_root(parent, corner)
	return parent


## Append one moved vertex per corner group.  Returns group id → vertex index.
static func _create_top_vertices(
		mesh: GoBuildMesh,
		selected: Dictionary,
		parent: Array[int],
		distance: float,
) -> Dictionary:
	var source: Dictionary = {}    # group → original vertex index
	var normals: Dictionary = {}   # group → distinct normals of the faces around it
	for fi: int in selected:
		var normal: Vector3 = mesh.compute_face_normal(mesh.faces[fi])
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for k: int in ring.size():
			var group: int = parent[selected[fi] + k]
			source[group] = ring[k]
			if not normals.has(group):
				normals[group] = []
			# Count coplanar faces once so subdivided sides do not skew the mitre.
			if not (normals[group] as Array).any(
					func(n: Vector3) -> bool: return n.dot(normal) > 0.999):
				(normals[group] as Array).append(normal)

	var top_of: Dictionary = {}
	for group: int in source:
		var sum := Vector3.ZERO
		for n: Vector3 in normals[group]:
			sum += n
		var direction: Vector3 = sum.normalized()
		var advance: float = 0.0   # Distance gained along each normal per unit moved.
		for n: Vector3 in normals[group]:
			advance += direction.dot(n) / normals[group].size()
		# Capped so near-opposite faces cannot fling the vertex away.
		var offset: Vector3 = direction * distance / maxf(advance, 0.2)
		var vi: int = source[group]
		top_of[group] = mesh.append_vertex_from(vi, mesh.vertices[vi] + offset)
	return top_of


## Add the side wall below edge [param k] of face [param fi].
## Winding [bottom_a, bottom_b, top_b, top_a] is CCW from outside.
static func _add_wall(
		mesh: GoBuildMesh, fi: int, k: int, first_corner: int,
		parent: Array[int], top_of: Dictionary) -> void:
	var face: GoBuildFace = mesh.faces[fi]
	var k_next: int = (k + 1) % face.vertex_indices.size()
	var side := GoBuildFace.new()
	side.vertex_indices = [
		face.vertex_indices[k],
		face.vertex_indices[k_next],
		top_of[parent[first_corner + k_next]],
		top_of[parent[first_corner + k]],
	]
	side.material_index = face.material_index
	side.smooth_group   = face.smooth_group
	side.part           = face.part
	# Simple planar UV for the side quad: bottom-left → bottom-right → top-right → top-left.
	side.uvs = [Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)]
	mesh.faces.append(side)

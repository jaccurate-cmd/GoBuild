## Edge merging operations for [GoBuildMesh].
##
## Four entry points, each answering a different "these should be one edge"
## problem:
##
##   [method weld_topology]  — repair a mesh whose faces were authored as
##                             independent islands (anything from
##                             [MeshImport.from_array_mesh], for example) into
##                             one welded surface where each interior edge is
##                             shared by exactly two faces.  This is what makes
##                             a solid behave as a solid when dragged.
##
##   [method merge_edges]    — take two selected edges, pair their endpoints,
##                             pull each pair to its midpoint and weld, closing
##                             a seam without adding geometry.  Of more than two
##                             edges, join those that touch.
##
##   [method snap_targets]   — where the ends of one edge go to lie on another
##                             edge, without joining the two.
##
##   [method merge_collinear] — remove the shared vertex between two collinear
##                             edges so they become one longer edge, undoing a
##                             subdivision or cleaning up after a cut.
##
## Those that change the mesh finish through [method WeldOperation.apply_remap_and_clean] or an
## equivalent compaction, so [method GoBuildMesh.rebuild_edges] — and with it
## the [GoBuildHalfEdgeGraph] — is always current on return.
@tool
class_name EdgeMergeOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")

## Default position tolerance for [method weld_topology].  Large enough to close
## float error from generators and importers, small enough never to collapse
## deliberate detail.
const DEFAULT_WELD_EPSILON: float = 0.0001

## Default angular tolerance in degrees for [method merge_collinear].
const DEFAULT_COLLINEAR_ANGLE: float = 1.0


# ---------------------------------------------------------------------------
# Topology weld
# ---------------------------------------------------------------------------

## Weld [param mesh] into a single connected surface and report what changed.
##
## Merges every set of vertices sharing a position within [param epsilon], then
## drops faces that duplicate another face's vertex set — both of which leave an
## edge referenced by more than two faces and so cannot be expressed as a
## half-edge pair.
##
## Returns a report [Dictionary] with keys [code]vertices_before[/code],
## [code]vertices_after[/code], [code]vertices_merged[/code],
## [code]faces_before[/code], [code]faces_after[/code],
## [code]faces_removed[/code], [code]edges_after[/code],
## [code]is_manifold[/code] and [code]boundary_loops[/code].  A mesh that was
## already welded reports zeroes and is left untouched.
static func weld_topology(
		mesh: GoBuildMesh,
		epsilon: float = DEFAULT_WELD_EPSILON,
) -> Dictionary:
	if mesh == null:
		return _empty_report()

	var verts_before: int = mesh.vertices.size()
	var faces_before: int = mesh.faces.size()

	WeldOperation.apply_weld_by_threshold(mesh, epsilon)
	var removed: int = _remove_duplicate_faces(mesh)
	if removed > 0:
		mesh.compact_vertices()
		mesh.rebuild_edges()

	return {
		"vertices_before": verts_before,
		"vertices_after": mesh.vertices.size(),
		"vertices_merged": verts_before - mesh.vertices.size(),
		"faces_before": faces_before,
		"faces_after": mesh.faces.size(),
		"faces_removed": removed,
		"edges_after": mesh.edges.size(),
		"is_manifold": mesh.is_manifold(),
		"boundary_loops": mesh.boundary_vertex_loops().size(),
	}


## Drop every face whose vertex set repeats a face already kept, and return how
## many were removed.  Winding is deliberately ignored: a face and its flipped
## copy occupy the same surface and together make the edges between them
## non-manifold.
static func _remove_duplicate_faces(mesh: GoBuildMesh) -> int:
	var seen: Dictionary = {}
	var kept: Array[GoBuildFace] = []
	var removed: int = 0
	for face: GoBuildFace in mesh.faces:
		var sorted_vis: Array = face.vertex_indices.duplicate()
		sorted_vis.sort()
		var key: String = str(sorted_vis)
		if seen.has(key):
			removed += 1
			continue
		seen[key] = true
		kept.append(face)
	if removed > 0:
		mesh.faces = kept
	return removed


# ---------------------------------------------------------------------------
# Merge two edges together
# ---------------------------------------------------------------------------

## Merge two edges of [param mesh] into one and return whether it ran.  Of more than two
## edges, each is merged with the ones in the same place, and the rest stay as they are.
##
## Endpoints are paired by whichever of the two possible pairings is closer
## overall, so the edges may be selected in either direction.  A corner that both
## edges have already stays, and only the other ends are joined.  Each pair, plus
## every vertex coincident with it so that split-vertex meshes stay consistent, is
## moved to its midpoint and welded, or with another [param weight] nearer to the first
## edge, 0, or the second one, 1.
##
## Returns [code]false[/code] without touching the mesh when there are fewer than
## two distinct edges, when none of more than two touch, when the edges belong to
## the same face, or when their coincident groups overlap; in the last two cases a
## merge would collapse geometry rather than close a seam.
static func merge_edges(
		mesh: GoBuildMesh, edge_indices: Array[int], weight: float = 0.5) -> bool:
	if mesh == null:
		return false
	var valid: Array[int] = _unique_valid_edges(mesh, edge_indices)
	if valid.size() > 2:
		return _merge_touching(mesh, valid)
	if valid.size() < 2:
		return false
	if edge_indices.find(valid[0]) > edge_indices.find(valid[1]):
		valid.reverse()

	var ea: GoBuildEdge = mesh.edges[valid[0]]
	var eb: GoBuildEdge = mesh.edges[valid[1]]
	if _edges_share_face(ea, eb):
		return false

	var a0: int = ea.vertex_a
	var a1: int = ea.vertex_b
	var ends: Vector2i = paired_ends(mesh, ea, eb)
	var b0: int = ends.x
	var b1: int = ends.y

	var group_first: Array[int] = _coincident_union(mesh, a0, b0)
	var group_second: Array[int] = _coincident_union(mesh, a1, b1)
	if _arrays_intersect(group_first, group_second):
		return false

	var remap: Dictionary = {}
	_collapse_group(mesh, group_first,
			mesh.vertices[a0].lerp(mesh.vertices[b0], weight), remap)
	_collapse_group(mesh, group_second,
			mesh.vertices[a1].lerp(mesh.vertices[b1], weight), remap)
	if remap.is_empty():
		return false

	WeldOperation.apply_remap_and_clean(mesh, remap)
	return true


## Where vertices of [param mesh] go so that edge [param from] lies on edge [param to]:
## vertex → position.  Whatever is joined to [param from] comes along.  Empty if it is there
## already, or if a face between the two would collapse.
static func snap_targets(mesh: GoBuildMesh, from: int, to: int) -> Dictionary:
	var edge: GoBuildEdge = mesh.edges[from]
	var ends: Vector2i = paired_ends(mesh, edge, mesh.edges[to])
	var targets: Dictionary = {}
	for pair: Vector2i in [Vector2i(edge.vertex_a, ends.x), Vector2i(edge.vertex_b, ends.y)]:
		var place: Vector3 = mesh.vertices[pair.y]
		if mesh.vertices[pair.x].is_equal_approx(place):
			continue
		var there: Array[int] = mesh.get_coincident_vertices(pair.y)
		for vi: int in mesh.get_coincident_vertices(pair.x):
			for fi: int in mesh.faces_of_vertex(vi):
				if _arrays_intersect(mesh.faces[fi].vertex_indices, there):
					return {}
			targets[vi] = place
	return targets


## The ends of [param eb], first the one that belongs with [member GoBuildEdge.vertex_a] of
## [param ea]: a corner they share, or else whichever pairing is closer overall.
static func paired_ends(
		mesh: GoBuildMesh, ea: GoBuildEdge, eb: GoBuildEdge) -> Vector2i:
	var a0: int = ea.vertex_a
	var a1: int = ea.vertex_b
	var b0: int = eb.vertex_a
	var b1: int = eb.vertex_b
	var straight: float = mesh.vertices[a0].distance_to(mesh.vertices[b0]) \
			+ mesh.vertices[a1].distance_to(mesh.vertices[b1])
	var crossed: float = mesh.vertices[a0].distance_to(mesh.vertices[b1]) \
			+ mesh.vertices[a1].distance_to(mesh.vertices[b0])
	var shares_corner: bool = a0 == b0 or a1 == b1
	if a0 == b1 or a1 == b0 or (crossed < straight and not shares_corner):
		return Vector2i(b1, b0)
	return Vector2i(b0, b1)


## Join those of [param edge_indices] that are open and lie on each other, and return
## whether there were any.
static func _merge_touching(mesh: GoBuildMesh, edge_indices: Array[int]) -> bool:
	var spots: Array[int] = WeldOperation.group_by_distance(mesh.vertices, 0.0001)
	var edges_at: Dictionary = {}   # both spots, lowest first → Array of edges
	var joined: Dictionary = {}     # spot → its vertices
	for ei: int in edge_indices:
		var edge: GoBuildEdge = mesh.edges[ei]
		var a: int = spots[edge.vertex_a]
		var b: int = spots[edge.vertex_b]
		if a == b or not edge.is_boundary():
			continue
		var others: Array = edges_at.get_or_add(Vector2i(mini(a, b), maxi(a, b)), [])
		for other: GoBuildEdge in others:
			if not _edges_share_face(edge, other):
				joined[a] = [] as Array[int]
				joined[b] = [] as Array[int]
		others.append(edge)
	for vi: int in spots.size():
		if joined.has(spots[vi]):
			joined[spots[vi]].append(vi)

	var remap: Dictionary = {}
	for spot: int in joined:
		_collapse_group(mesh, joined[spot], mesh.vertices[spot], remap)
	if remap.is_empty():
		return false
	WeldOperation.apply_remap_and_clean(mesh, remap)
	return true


## Move [param members] to [param target], averaging their per-vertex data onto
## the lowest index in the group, and record the rest in [param remap].
static func _collapse_group(
		mesh: GoBuildMesh,
		members: Array[int],
		target: Vector3,
		remap: Dictionary,
) -> void:
	if members.is_empty():
		return
	var canonical: int = members[0]
	mesh.vertices[canonical] = target
	_average_vertex_data(mesh, members, canonical)
	for i: int in range(1, members.size()):
		remap[members[i]] = canonical


# ---------------------------------------------------------------------------
# Merge collinear edges
# ---------------------------------------------------------------------------

## Join collinear edge pairs of [param mesh] by removing the vertex between
## them, and return how many vertices were removed.
##
## A vertex qualifies when it is an endpoint of one of [param edge_indices], has
## exactly two incident edges, and its two edges turn by no more than
## [param max_angle_deg].  Vertices belonging to a triangle are skipped, since
## removing one would destroy the face rather than lengthen an edge.
##
## Returns [code]0[/code] and leaves the mesh untouched when nothing qualifies.
static func merge_collinear(
		mesh: GoBuildMesh,
		edge_indices: Array[int],
		max_angle_deg: float = DEFAULT_COLLINEAR_ANGLE,
) -> int:
	if mesh == null:
		return 0
	var valid: Array[int] = _unique_valid_edges(mesh, edge_indices)
	if valid.is_empty():
		return 0

	var candidates: Dictionary = {}
	for ei: int in valid:
		candidates[mesh.edges[ei].vertex_a] = true
		candidates[mesh.edges[ei].vertex_b] = true

	var min_dot: float = cos(deg_to_rad(maxf(max_angle_deg, 0.0)))
	var doomed: Dictionary = {}
	for vi: int in candidates:
		if _is_collinear_joint(mesh, vi, min_dot):
			doomed[vi] = true
	if doomed.is_empty():
		return 0

	_strip_vertices_from_faces(mesh, doomed)
	mesh.compact_vertices()
	mesh.rebuild_edges()
	return doomed.size()


## Returns [code]true[/code] when [param vi] sits mid-way along a straight run
## of two edges and can be removed without collapsing a face.
static func _is_collinear_joint(mesh: GoBuildMesh, vi: int, min_dot: float) -> bool:
	if mesh.vertex_valence(vi) != 2:
		return false
	var nbrs: Array[int] = mesh.topology.neighbours_of_vertex(vi)
	if nbrs.size() != 2:
		return false
	for fi: int in mesh.faces_of_vertex(vi):
		if mesh.faces[fi].vertex_indices.size() <= 3:
			return false
	var incoming: Vector3 = (mesh.vertices[vi] - mesh.vertices[nbrs[0]]).normalized()
	var outgoing: Vector3 = (mesh.vertices[nbrs[1]] - mesh.vertices[vi]).normalized()
	return incoming.dot(outgoing) >= min_dot


## Remove every vertex in [param doomed] from every face, keeping the parallel
## UV channels aligned and dropping faces that fall below three corners.
static func _strip_vertices_from_faces(mesh: GoBuildMesh, doomed: Dictionary) -> void:
	var kept: Array[GoBuildFace] = []
	for face: GoBuildFace in mesh.faces:
		var has_uvs: bool = face.uvs.size() == face.vertex_indices.size()
		var has_uv2s: bool = face.uv2s.size() == face.vertex_indices.size()
		var new_vis: Array[int] = []
		var new_uvs: Array[Vector2] = []
		var new_uv2s: Array[Vector2] = []
		for k: int in face.vertex_indices.size():
			if doomed.has(face.vertex_indices[k]):
				continue
			new_vis.append(face.vertex_indices[k])
			if has_uvs:
				new_uvs.append(face.uvs[k])
			if has_uv2s:
				new_uv2s.append(face.uv2s[k])
		if new_vis.size() < 3:
			continue
		face.vertex_indices = new_vis
		if has_uvs:
			face.uvs = new_uvs
		if has_uv2s:
			face.uv2s = new_uv2s
		kept.append(face)
	mesh.faces = kept


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Return sorted, unique, in-range entries of [param edge_indices].
static func _unique_valid_edges(mesh: GoBuildMesh, edge_indices: Array[int]) -> Array[int]:
	var seen: Dictionary = {}
	for ei: int in edge_indices:
		if ei >= 0 and ei < mesh.edges.size():
			seen[ei] = true
	var result: Array[int] = []
	result.assign(seen.keys())
	result.sort()
	return result


## Returns [code]true[/code] when the two edges border a common face.
static func _edges_share_face(ea: GoBuildEdge, eb: GoBuildEdge) -> bool:
	for fi: int in ea.face_indices:
		if eb.face_indices.has(fi):
			return true
	return false


## Return the sorted union of the coincident groups of [param va] and
## [param vb], so a merge moves every duplicate of a corner together.
static func _coincident_union(mesh: GoBuildMesh, va: int, vb: int) -> Array[int]:
	var seen: Dictionary = {}
	for vi: int in mesh.get_coincident_vertices(va):
		seen[vi] = true
	for vi: int in mesh.get_coincident_vertices(vb):
		seen[vi] = true
	var result: Array[int] = []
	result.assign(seen.keys())
	result.sort()
	return result


## Returns [code]true[/code] when the two arrays share any entry.
static func _arrays_intersect(first: Array[int], second: Array[int]) -> bool:
	for vi: int in first:
		if second.has(vi):
			return true
	return false


## Average colour and custom-channel data across [param members] onto
## [param canonical], matching how [WeldOperation] treats a merge group.
static func _average_vertex_data(
		mesh: GoBuildMesh,
		members: Array[int],
		canonical: int,
) -> void:
	var count: float = float(members.size())
	if mesh.vertex_colors.size() == mesh.vertices.size():
		var avg := Color(0.0, 0.0, 0.0, 0.0)
		for vi: int in members:
			avg += mesh.vertex_colors[vi]
		mesh.vertex_colors[canonical] = avg / count
	for cc_name in ["custom_channel_0", "custom_channel_1",
			"custom_channel_2", "custom_channel_3"]:
		var cc: Array[Color] = mesh[cc_name]
		if cc.is_empty():
			continue
		var cc_avg := Color(0.0, 0.0, 0.0, 0.0)
		for vi: int in members:
			cc_avg += cc[vi]
		cc[canonical] = cc_avg / count


## Return a zeroed [method weld_topology] report for a null mesh.
static func _empty_report() -> Dictionary:
	return {
		"vertices_before": 0,
		"vertices_after": 0,
		"vertices_merged": 0,
		"faces_before": 0,
		"faces_after": 0,
		"faces_removed": 0,
		"edges_after": 0,
		"is_manifold": true,
		"boundary_loops": 0,
	}

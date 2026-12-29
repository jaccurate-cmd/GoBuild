## Weld / Merge vertices operation for [GoBuildMesh].
##
## Four entry points cover the common workflows:
##
##   [method apply_merge]          — collapse a explicit set of selected vertices
##                                   to their geometric centroid (Blender "Merge at
##                                   Center").  Requires at least 2 vertex indices.
##
##   [method apply_weld_by_threshold] — scan every pair of vertices in the mesh;
##                                   any pair closer than [param threshold] is
##                                   merged to the midpoint of the group centroid.
##                                   For closing seams.
##
##   [method apply_merge_by_distance] — the same for a distance of any size, for
##                                   some or all vertices.
##
##   [method apply_collapse]       — shrink connected edges or faces to a point.
##
## All paths share the same post-merge clean-up:
##   1. Build a remap table (old vertex index → canonical survivor index).
##   2. Rewrite every [member GoBuildFace.vertex_indices] through the map.
##   3. Remove faces that became degenerate (< 3 distinct vertex indices).
##   4. Compact the vertex array to remove unreferenced vertices.
##   5. Call [method GoBuildMesh.rebuild_edges].
@tool
class_name WeldOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")


## Merge the vertices at [param vertex_indices] on [param mesh] to their centroid.
##
## All indices in [param vertex_indices] are remapped to the canonical vertex
## (the one with the lowest index in the set).  That vertex's position is moved
## to the mean of the group.  Requires at least 2 valid indices; invalid
## (out-of-range) indices are silently skipped.
## [method GoBuildMesh.rebuild_edges] is called automatically on completion.
static func apply_merge(mesh: GoBuildMesh, vertex_indices: Array[int]) -> void:
	if mesh == null or vertex_indices.size() < 2:
		return

	# Filter to valid, unique indices.
	var valid: Array[int] = _unique_valid(mesh, vertex_indices)
	if valid.size() < 2:
		return

	_merge_groups(mesh, [valid])


## Merge all vertex pairs on [param mesh] within [param threshold] distance.
##
## Uses a union-find structure to group all vertices that are mutually within
## range.  Each group's canonical vertex (lowest index) is repositioned to the
## group centroid before remapping.
## [method GoBuildMesh.rebuild_edges] is called automatically on completion.
## Typical threshold: 0.0001 (clean up floating-point seams).
static func apply_weld_by_threshold(mesh: GoBuildMesh, threshold: float = 0.0001) -> void:
	if mesh == null or mesh.vertices.size() < 2:
		return

	var groups: Dictionary = {}   # root → Array[int]
	var roots: Array[int] = group_by_distance(mesh.vertices, threshold)
	for vi: int in roots.size():
		groups.get_or_add(roots[vi], [] as Array[int]).append(vi)
	_merge_groups(mesh, groups.values())


## Merge the vertices of [param mesh] that are within [param distance] of each other, of
## [param vertex_indices] only unless that is empty.
##
## Unlike with [method apply_weld_by_threshold], rows of close vertices do not collapse into
## one: each group is what lies around its first vertex.  [param to_world] turns the
## vertices into the space that the distance is measured in.
static func apply_merge_by_distance(
		mesh: GoBuildMesh,
		distance: float,
		vertex_indices: Array[int] = [],
		to_world: Basis = Basis.IDENTITY,
) -> void:
	if mesh == null:
		return
	var candidates: Array[int] = _unique_valid(mesh, vertex_indices)
	if vertex_indices.is_empty():
		candidates.assign(range(mesh.vertices.size()))
	var positions: Array[Vector3] = []
	for vi: int in candidates:
		positions.append(to_world * mesh.vertices[vi])
	# With room for rounding, so that vertices exactly this far apart count.
	var roots: Array[int] = group_by_distance(positions, distance + 1e-5, false)
	var groups: Dictionary = {}   # root → Array[int]
	for i: int in roots.size():
		groups.get_or_add(roots[i], [] as Array[int]).append(candidates[i])
	_merge_groups(mesh, groups.values())


# ---------------------------------------------------------------------------
# Shared post-merge clean-up
# ---------------------------------------------------------------------------

## Shrink the edges or faces whose vertices are listed in [param parts] to a point: the middle
## of each group that is connected.
static func apply_collapse(mesh: GoBuildMesh, parts: Array) -> void:
	# Vertices in the same place go together.
	var parent: Array[int] = mesh.coincident_groups.duplicate()
	for part: Array in parts:
		for vi: int in part:
			union_roots(parent, part[0], vi)
	var groups: Dictionary = {}
	for part: Array in parts:
		groups[find_root(parent, part[0])] = [] as Array[int]
	for vi: int in mesh.vertices.size():
		var root: int = find_root(parent, vi)
		if groups.has(root):
			groups[root].append(vi)
	for group: Array[int] in groups.values():
		# Each place counts once, however many vertices are there.
		var places: Array[int] = group.filter(
				func(vi: int) -> bool: return mesh.coincident_groups[vi] == vi)
		var middle: Vector3 = mesh.compute_centroid(places)
		for vi: int in group:
			mesh.vertices[vi] = middle
	_merge_groups(mesh, groups.values())


## Merge each of [param groups], which are sorted arrays of vertex indices, into its first
## vertex, at the average position and with the average colours.
static func _merge_groups(mesh: GoBuildMesh, groups: Array) -> void:
	var channels: Array = [mesh.vertex_colors, mesh.custom_channel_0, mesh.custom_channel_1,
			mesh.custom_channel_2, mesh.custom_channel_3].filter(
			func(colors: Array[Color]) -> bool: return colors.size() == mesh.vertices.size())
	var remap: Dictionary = {}
	for group: Array[int] in groups:
		if group.size() < 2:
			continue
		var centroid := Vector3.ZERO
		for vi: int in group:
			centroid += mesh.vertices[vi]
			remap[vi] = group[0]
		mesh.vertices[group[0]] = centroid / float(group.size())
		remap.erase(group[0])
		for colors: Array[Color] in channels:
			var sum := Color(0.0, 0.0, 0.0, 0.0)
			for vi: int in group:
				sum += colors[vi]
			colors[group[0]] = sum / float(group.size())
	if remap.is_empty():
		# Nothing was merged, but edges may not have been built yet
		# (e.g. a freshly generated plane with all-unique vertices).
		mesh.rebuild_edges()
		return
	apply_remap_and_clean(mesh, remap)


## Apply [param remap] to all face vertex indices, remove degenerate faces,
## compact the vertex array, and rebuild edges.
##
## [param remap] maps old vertex index → canonical survivor index.
## Vertices not in the map are left unchanged.
##
## Public because every operation that collapses vertices together needs the
## identical clean-up; see [EdgeMergeOperation].
static func apply_remap_and_clean(mesh: GoBuildMesh, remap: Dictionary) -> void:
	apply_remap(mesh, remap)
	mesh.compact_vertices()
	mesh.rebuild_edges()


## Like [method apply_remap_and_clean], but keeps the vertices that are no longer used
## and leaves the mesh's edges out of date.
static func apply_remap(mesh: GoBuildMesh, remap: Dictionary) -> void:
	# Rewrite face indices through the remap.
	for face: GoBuildFace in mesh.faces:
		var is_changed: bool = false
		for k: int in face.vertex_indices.size():
			var old_vi: int = face.vertex_indices[k]
			if remap.has(old_vi):
				face.vertex_indices[k] = remap[old_vi]
				is_changed = true
		if is_changed:
			_drop_repeated_corners(face)

	mesh.remap_hard_edges(remap)

	# Remove degenerate faces: any face where the set of distinct vertex indices
	# has fewer than 3 elements is no longer a valid polygon.
	var new_faces: Array[GoBuildFace] = []
	for face: GoBuildFace in mesh.faces:
		if _has_enough_distinct_verts(face):
			new_faces.append(face)
	mesh.faces = new_faces


## Remove the corners of [param face] that merging left without a use: those equal to the one
## before them, and those where the outline turns straight back.
static func _drop_repeated_corners(face: GoBuildFace) -> void:
	var ring: Array[int] = face.vertex_indices
	var at: int = 0
	while at < ring.size() and ring.size() > 2:
		if ring[at] != ring[at - 1] and ring[at - 1] != ring[(at + 1) % ring.size()]:
			at += 1
			continue
		for uvs: Array[Vector2] in [face.uvs, face.uv2s]:
			if uvs.size() == ring.size():
				uvs.remove_at(at)
		ring.remove_at(at)
		at = 0


## Returns true when [param face] has at least 3 distinct vertex indices.
static func _has_enough_distinct_verts(face: GoBuildFace) -> bool:
	var seen: Dictionary = {}
	for vi: int in face.vertex_indices:
		seen[vi] = true
	return seen.size() >= 3


## Group [param positions] lying within [param threshold] of each other.
##
## Returns an array parallel to [param positions] holding, for each entry, the
## lowest index in its group.  Membership is transitive: a chain of points each
## within range of the next forms one group.  If [param is_chained] is
## [code]false[/code], a group is only what is in range of its first point.
##
## Points are bucketed into a grid so only neighbours are compared, keeping the
## cost close to linear.
static func group_by_distance(
		positions: Array[Vector3], threshold: float, is_chained: bool = true) -> Array[int]:
	var n: int = positions.size()
	var parent: Array[int] = []
	parent.assign(range(n))

	var cell: float = maxf(threshold * 4.0, 1e-3)
	# Off-round shift, so coordinates on tidy grid values do not sit exactly on a
	# cell border and have to search the cells on both sides.
	var shift := Vector3.ONE * cell * 0.37
	var reach := Vector3.ONE * threshold
	var t_sq: float = threshold * threshold
	var cells: Dictionary = {}   # Vector3i → Array[int]
	for i: int in n:
		var pos: Vector3 = positions[i]
		var lo := Vector3i(((pos + shift - reach) / cell).floor())
		var hi := Vector3i(((pos + shift + reach) / cell).floor())
		for x: int in range(lo.x, hi.x + 1):
			for y: int in range(lo.y, hi.y + 1):
				for z: int in range(lo.z, hi.z + 1):
					for j: int in cells.get(Vector3i(x, y, z), []):
						if pos.distance_squared_to(positions[j]) > t_sq:
							continue
						if is_chained:
							union_roots(parent, i, j)
						else:
							parent[i] = mini(parent[i], j)
		if not is_chained and parent[i] != i:
			continue   # Only first points take others in.
		var own := Vector3i(((pos + shift) / cell).floor())
		if cells.has(own):
			(cells[own] as Array).append(i)
		else:
			cells[own] = [i]

	for i: int in n:
		parent[i] = find_root(parent, i)
	return parent


# ---------------------------------------------------------------------------
# Union-find helpers
# ---------------------------------------------------------------------------

## Return the root (lowest index) of the group containing [param i].
static func find_root(parent: Array[int], i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]   # Path compression (halving).
		i = parent[i]
	return i


## Join the groups containing [param a] and [param b].
static func union_roots(parent: Array[int], a: int, b: int) -> void:
	var ra: int = find_root(parent, a)
	var rb: int = find_root(parent, b)
	if ra != rb:
		# Always attach the higher root to the lower so the canonical root
		# is also the lowest index in the group.
		if ra < rb:
			parent[rb] = ra
		else:
			parent[ra] = rb


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Return sorted unique valid vertex indices from [param indices].
static func _unique_valid(mesh: GoBuildMesh, indices: Array[int]) -> Array[int]:
	var seen: Dictionary = {}
	for vi: int in indices:
		if vi >= 0 and vi < mesh.vertices.size():
			seen[vi] = true
	var result: Array[int] = []
	result.assign(seen.keys())
	result.sort()
	return result

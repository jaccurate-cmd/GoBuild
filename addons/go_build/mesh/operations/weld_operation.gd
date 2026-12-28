## Weld / Merge vertices operation for [GoBuildMesh].
##
## Two entry points cover the two common workflows:
##
##   [method apply_merge]          — collapse a explicit set of selected vertices
##                                   to their geometric centroid (Blender "Merge at
##                                   Center").  Requires at least 2 vertex indices.
##
##   [method apply_weld_by_threshold] — scan every pair of vertices in the mesh;
##                                   any pair closer than [param threshold] is
##                                   merged to the midpoint of the group centroid.
##                                   Equivalent to Blender "Merge by Distance".
##
## Both paths share the same post-merge clean-up:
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

	# Compute centroid of the group.
	var centroid := Vector3.ZERO
	for vi: int in valid:
		centroid += mesh.vertices[vi]
	centroid /= float(valid.size())

	# The canonical survivor is the lowest index in the set.
	var canonical: int = valid[0]
	mesh.vertices[canonical] = centroid

	# Average vertex colours across the merge group.
	var has_colors: bool = mesh.vertex_colors.size() == mesh.vertices.size()
	if has_colors:
		var avg_color := Color(0.0, 0.0, 0.0, 0.0)
		for vi: int in valid:
			avg_color += mesh.vertex_colors[vi]
		mesh.vertex_colors[canonical] = avg_color / float(valid.size())
	for cc_name in ["custom_channel_0", "custom_channel_1", "custom_channel_2", "custom_channel_3"]:
		var cc: Array[Color] = mesh[cc_name]
		if not cc.is_empty():
			var cc_avg := Color(0.0, 0.0, 0.0, 0.0)
			for vi: int in valid:
				cc_avg += cc[vi]
			cc[canonical] = cc_avg / float(valid.size())

	# Build remap: every other index in the group → canonical.
	var remap: Dictionary = {}
	for i: int in range(1, valid.size()):
		remap[valid[i]] = canonical

	apply_remap_and_clean(mesh, remap)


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

	var canonical_of: Array[int] = group_by_distance(mesh.vertices, threshold)

	# Group members by canonical root.
	var groups: Dictionary = {}   # root → Array[int]
	for i: int in canonical_of.size():
		var root: int = canonical_of[i]
		if not groups.has(root):
			groups[root] = [] as Array
		(groups[root] as Array).append(i)

	# For groups larger than 1: move canonical to centroid, build remap.
	# Also average vertex colours if present.
	var has_colors: bool = mesh.vertex_colors.size() == mesh.vertices.size()
	var remap: Dictionary = {}
	for root: int in groups:
		var members: Array = groups[root]
		if members.size() < 2:
			continue
		# Canonical = lowest index in the group (union-find root may not be lowest).
		var sorted_m: Array = members.duplicate()
		sorted_m.sort()
		var canonical: int = sorted_m[0]
		var centroid := Vector3.ZERO
		for vi: int in sorted_m:
			centroid += mesh.vertices[vi]
		centroid /= float(sorted_m.size())
		mesh.vertices[canonical] = centroid
		if has_colors:
			var avg_color := Color(0.0, 0.0, 0.0, 0.0)
			for vi: int in sorted_m:
				avg_color += mesh.vertex_colors[vi]
			mesh.vertex_colors[canonical] = avg_color / float(sorted_m.size())
		for cc_name in ["custom_channel_0", "custom_channel_1", "custom_channel_2", "custom_channel_3"]:
			var cc: Array[Color] = mesh[cc_name]
			if not cc.is_empty():
				var cc_avg := Color(0.0, 0.0, 0.0, 0.0)
				for vi: int in sorted_m:
					cc_avg += cc[vi]
				cc[canonical] = cc_avg / float(sorted_m.size())
		for i: int in range(1, sorted_m.size()):
			remap[sorted_m[i]] = canonical

	if remap.is_empty():
		# Nothing was merged, but edges may not have been built yet
		# (e.g. a freshly generated plane with all-unique vertices).
		mesh.rebuild_edges()
		return

	apply_remap_and_clean(mesh, remap)


# ---------------------------------------------------------------------------
# Shared post-merge clean-up
# ---------------------------------------------------------------------------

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
## within range of the next forms one group.
##
## Points are bucketed into a grid so only neighbours are compared, keeping the
## cost close to linear.
static func group_by_distance(positions: Array[Vector3], threshold: float) -> Array[int]:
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
						if pos.distance_squared_to(positions[j]) <= t_sq:
							union_roots(parent, i, j)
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

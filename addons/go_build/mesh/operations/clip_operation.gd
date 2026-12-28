## Clip operation for [GoBuildMesh]: slice a mesh, or some of its faces, along a plane.
##
## [method apply] keeps the part in front of the plane and can close the opening.
## To keep the part behind it, pass the flipped plane ([code]-plane[/code]).
## To keep both, clip a copy with each, or use [method cut] to leave them joined.
##
## Modelled on the Clip tool in s&box's Hammer.  Faces the plane crosses are divided
## with [CutOperation], so the halves keep their UVs, materials and vertex colours.
@tool
class_name ClipOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _GRAPH_SCRIPT := preload("res://addons/go_build/mesh/go_build_half_edge_graph.gd")
const _CUT_SCRIPT := preload("res://addons/go_build/mesh/operations/cut_operation.gd")
const _DELETE_SCRIPT := preload("res://addons/go_build/mesh/operations/delete_operation.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")

## Vertices closer to the plane than this count as lying on it, so a cut along
## existing geometry does not leave slivers.
const _ON_PLANE: float = 1e-4


## Remove everything behind [param plane], which is in mesh space.
##
## With [param cap] set, each opening the cut leaves gets a face, textured upright
## to the world grid ([param transform] is the node's global transform).  Openings
## with a hole in them, such as a cut through a pipe, stay open.
##
## If [param faces] is not empty, only those faces are cut and removed.  It is changed to
## the faces that are left of them.
##
## Returns [code]false[/code], leaving the mesh alone, when the plane misses it.
static func apply(
		mesh: GoBuildMesh,
		plane: Plane,
		cap: bool = false,
		transform: Transform3D = Transform3D.IDENTITY,
		faces: Array[int] = [],
) -> bool:
	if not can_apply(mesh, plane, faces):
		return false
	var sides: Array[int] = vertex_sides(mesh, plane)
	var behind: Array[int] = []
	var kept: Array[int] = []
	for fi: int in _split(mesh, plane, sides, faces):
		if _is_behind(mesh, mesh.faces[fi], plane):
			behind.append(fi)
		else:
			kept.append(fi - behind.size())   # Its number once those are gone.
	if cap:
		_add_caps(mesh, plane, sides, behind, transform)
	DeleteOperation.apply_faces(mesh, behind)
	if not faces.is_empty():
		faces.assign(kept)
	return true


## Divide the faces that cross [param plane], which is in mesh space, and keep everything.
## [param faces] and the result are as in [method apply].
static func cut(mesh: GoBuildMesh, plane: Plane, faces: Array[int] = []) -> bool:
	if not can_apply(mesh, plane, faces):
		return false
	var pieces: Array[int] = _split(mesh, plane, vertex_sides(mesh, plane), faces)
	if not faces.is_empty():
		faces.assign(pieces)
	mesh.rebuild_edges()
	return true


## Whether [param plane] passes through [param mesh], or through [param faces] if there are
## any, with geometry on both sides.
static func can_apply(mesh: GoBuildMesh, plane: Plane, faces: Array[int] = []) -> bool:
	if mesh == null:
		return false
	var sides: Array[int] = vertex_sides(mesh, plane)
	if faces.is_empty():
		return sides.has(1) and sides.has(-1)
	var found: Dictionary = {}
	for fi: int in faces:
		for vi: int in mesh.faces[fi].vertex_indices:
			found[sides[vi]] = true
	return found.has(1) and found.has(-1)


# ---------------------------------------------------------------------------
# Splitting along the plane
# ---------------------------------------------------------------------------

## Divide those of [param faces], or of all faces if it is empty, that cross [param plane].
## Returns them with their new halves, in order.  Adds the new vertices to [param sides].
static func _split(
		mesh: GoBuildMesh, plane: Plane, sides: Array[int], faces: Array[int]) -> Array[int]:
	var pieces: Array[int] = faces.duplicate()
	if faces.is_empty():
		pieces.assign(range(mesh.faces.size()))
	pieces.sort()
	_split_edges(mesh, plane, sides, pieces)
	_split_faces(mesh, plane, sides, pieces)
	return pieces


## 1 in front of the plane, -1 behind it, 0 on it, for every vertex.
static func vertex_sides(mesh: GoBuildMesh, plane: Plane) -> Array[int]:
	var sides: Array[int] = []
	for vertex: Vector3 in mesh.vertices:
		sides.append(side_of(vertex, plane))
	return sides


static func side_of(point: Vector3, plane: Plane) -> int:
	var distance: float = plane.distance_to(point)
	return 0 if absf(distance) < _ON_PLANE else int(signf(distance))


## Put a vertex wherever an edge of [param faces] crosses the plane, adding it to
## [param sides].  Faces beside them get it too, so that no gap can open there.
static func _split_edges(
		mesh: GoBuildMesh, plane: Plane, sides: Array[int], faces: Array[int]) -> void:
	# By place, because faces that are not welded have edges of their own.
	var crossing: Dictionary = {}
	for fi: int in faces:
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for i: int in ring.size():
			if sides[ring[i - 1]] * sides[ring[i]] == -1:
				crossing[_place_key(mesh, ring[i - 1], ring[i])] = true
	for ei: int in mesh.edges.size():
		var edge: GoBuildEdge = mesh.edges[ei]
		if sides[edge.vertex_a] * sides[edge.vertex_b] != -1 \
				or not crossing.has(_place_key(mesh, edge.vertex_a, edge.vertex_b)):
			continue
		var from_a: float = plane.distance_to(mesh.vertices[edge.vertex_a])
		var from_b: float = plane.distance_to(mesh.vertices[edge.vertex_b])
		CutOperation.split_edge(mesh, ei, from_a / (from_a - from_b))
		sides.append(0)
	# The new vertices of unwelded edges have to be recognised as the same point.
	mesh.rebuild_coincident_groups()


static func _place_key(mesh: GoBuildMesh, va: int, vb: int) -> int:
	return GoBuildHalfEdgeGraph.edge_key(
			mesh.coincident_groups[va], mesh.coincident_groups[vb])


## Divide [param faces] until none reaches both sides, adding the new halves.  Both halves
## of a split are visited again, because a concave face can cross the plane more than once.
static func _split_faces(
		mesh: GoBuildMesh, plane: Plane, sides: Array[int], faces: Array[int]) -> void:
	var i: int = 0
	while i < faces.size():
		var corner_sides: Array[int] = []
		for vi: int in mesh.faces[faces[i]].vertex_indices:
			corner_sides.append(sides[vi])
		if split_face(mesh, faces[i], plane, corner_sides):
			faces.append(mesh.faces.size() - 1)
		else:
			i += 1


## Divide a face in two along [param plane], once; a concave face can need more.  The
## face must have a vertex wherever its outline crosses the plane.  [param sides] holds
## the side each corner is on, as in [method vertex_sides].  The second half is added at
## the end.  Returns [code]false[/code] if there is nothing to divide.
static func split_face(
		mesh: GoBuildMesh, fi: int, plane: Plane, sides: Array[int]) -> bool:
	var ring: Array[int] = mesh.faces[fi].vertex_indices
	var on_plane: Array[int] = []
	var seen: Dictionary = {}
	for corner: int in ring.size():
		seen[sides[corner]] = true
		if sides[corner] == 0:
			on_plane.append(corner)
	if not (seen.has(1) and seen.has(-1)):
		return false

	# Walk along the cut: between neighbouring points it is either all inside the
	# face or all outside it.
	var along: Vector3 = plane.normal.cross(
			mesh.compute_face_normal(mesh.faces[fi])).normalized()
	on_plane.sort_custom(func(a: int, b: int) -> bool:
		return mesh.vertices[ring[a]].dot(along) < mesh.vertices[ring[b]].dot(along))
	for i: int in on_plane.size() - 1:
		var a: int = on_plane[i]
		var b: int = on_plane[i + 1]
		if absi(a - b) == 1 or absi(a - b) == ring.size() - 1:
			continue
		var middle: Vector3 = (mesh.vertices[ring[a]] + mesh.vertices[ring[b]]) * 0.5
		if on_plane.size() == 2 or Geometry2D.is_point_in_polygon(
				_flatten(middle, along, plane.normal),
				_outline(mesh, ring, along, plane.normal)):
			CutOperation.split_face(mesh, fi, ring[a], ring[b])
			return true
	return false


## Which side a face is on, judged by its farthest corner.  A face lying on the plane
## goes with the solid it closes, which is on the other side from where it faces.
static func _is_behind(mesh: GoBuildMesh, face: GoBuildFace, plane: Plane) -> bool:
	var farthest: float = 0.0
	for vi: int in face.vertex_indices:
		var distance: float = plane.distance_to(mesh.vertices[vi])
		if absf(distance) > absf(farthest):
			farthest = distance
	if absf(farthest) < _ON_PLANE:
		return mesh.compute_face_normal(face).dot(plane.normal) > 0.0
	return farthest < 0.0


# ---------------------------------------------------------------------------
# Capping
# ---------------------------------------------------------------------------

static func _add_caps(
		mesh: GoBuildMesh, plane: Plane, sides: Array[int],
		behind: Array[int], transform: Transform3D) -> void:
	var rim: Dictionary = _rim_links(mesh, sides, behind)
	var caps: Array[int] = []
	var loops: Array[Array] = walk_loops(rim.duplicate(true))
	for loop: Array[int] in _without_rings(mesh, loops, plane.normal):
		var face := GoBuildFace.new()
		face.vertex_indices = loop
		face.material_index = rim[loop[0]]["material"]
		caps.append(mesh.faces.size())
		mesh.faces.append(face)

	TextureAxes.align_new_faces(mesh, caps, transform)


## The edges where kept faces meet removed ones, in the direction a cap walks them:
## [code]vertex → {"to": Array[int], "material": int}[/code].
##
## Vertices are identified by their coincident group, whose id is itself a vertex
## in that place, so meshes that are not welded can be capped too.
static func _rim_links(
		mesh: GoBuildMesh, sides: Array[int], behind: Array[int]) -> Dictionary:
	var removed: Dictionary = {}
	for fi: int in behind:
		removed[fi] = true
	var removed_edges: Dictionary = {}
	var kept_edges: Dictionary = {}
	for fi: int in mesh.faces.size():
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for i: int in ring.size():
			var a: int = ring[i]
			var b: int = ring[(i + 1) % ring.size()]
			if sides[a] != 0 or sides[b] != 0:
				continue
			var key := Vector2i(mesh.coincident_groups[a], mesh.coincident_groups[b])
			if removed.has(fi):
				removed_edges[key] = true
			else:
				kept_edges[key] = mesh.faces[fi].material_index

	var links: Dictionary = {}
	for key: Vector2i in kept_edges:
		var cap_edge := Vector2i(key.y, key.x)
		if not removed_edges.has(cap_edge):
			continue
		if not links.has(cap_edge.x):
			links[cap_edge.x] = {"to": [], "material": kept_edges[key]}
		links[cap_edge.x]["to"].append(cap_edge.y)
	return links


## Join edges, given as in [method _rim_links], into closed loops, using [param links]
## up.  Where they touch each other the loops are separated.  Chains that do not close
## are dropped.
static func walk_loops(links: Dictionary) -> Array[Array]:
	var loops: Array[Array] = []
	while not links.is_empty():
		var path: Array[int] = [links.keys()[0]]
		while links.has(path[-1]):
			var from: int = path[-1]
			var next: int = links[from]["to"].pop_back()
			if links[from]["to"].is_empty():
				links.erase(from)
			var start: int = path.find(next)
			if start == -1:
				path.append(next)
				continue
			if path.size() - start >= 3:
				loops.append(path.slice(start))
			path.resize(start + 1)
	return loops


## Drop every loop that is a hole, together with the loop it is a hole in: one face
## cannot fill the ring between them.
static func _without_rings(
		mesh: GoBuildMesh, loops: Array[Array], normal: Vector3) -> Array[Array]:
	var u: Vector3 = normal.cross(Vector3(1, 0, 0) if absf(normal.x) < 0.9
			else Vector3(0, 1, 0)).normalized()
	var v: Vector3 = normal.cross(u)
	var outlines: Array[PackedVector2Array] = []
	var areas: Array[float] = []
	for loop: Array[int] in loops:
		var outline: PackedVector2Array = _outline(mesh, loop, u, v)
		outlines.append(outline)
		areas.append(_signed_area(outline))

	var in_ring: Dictionary = {}
	for i: int in loops.size():
		var inside: Vector2 = (outlines[i][0] + outlines[i][1]) * 0.5
		var depth: int = 0
		var parent: int = -1
		for j: int in loops.size():
			if j == i or not Geometry2D.is_point_in_polygon(inside, outlines[j]):
				continue
			depth += int(signf(areas[j]))
			if areas[i] * areas[j] < 0.0 \
					and (parent == -1 or absf(areas[j]) < absf(areas[parent])):
				parent = j
		# A loop inside solid ground that turns the other way is a hole in it.
		if parent != -1 and depth * areas[i] < 0.0:
			in_ring[i] = true
			in_ring[parent] = true

	var result: Array[Array] = []
	for i: int in loops.size():
		if not in_ring.has(i):
			result.append(loops[i])
	return result


# ---------------------------------------------------------------------------
# 2D helpers
# ---------------------------------------------------------------------------

static func _flatten(point: Vector3, u: Vector3, v: Vector3) -> Vector2:
	return Vector2(point.dot(u), point.dot(v))


static func _outline(
		mesh: GoBuildMesh, ring: Array[int], u: Vector3, v: Vector3) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for vi: int in ring:
		outline.append(_flatten(mesh.vertices[vi], u, v))
	return outline


static func _signed_area(outline: PackedVector2Array) -> float:
	var area: float = 0.0
	for i: int in outline.size():
		area += outline[i].cross(outline[(i + 1) % outline.size()])
	return area * 0.5

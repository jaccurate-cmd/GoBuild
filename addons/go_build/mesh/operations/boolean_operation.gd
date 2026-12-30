## Boolean operation for [GoBuildMesh]: join two solids, cut one out of the other, or
## keep only what they have in common.
##
## Modelled on the Boolean tool in s&box's Hammer.  Faces of each mesh are divided with
## [ClipOperation] where they meet the other one, the pieces on the wrong side of its
## surface are dropped, and what is left is joined.  Pieces keep their UVs, materials and
## vertex colours.  Faces the other mesh does not reach stay exactly as they are.
##
## Both meshes should be closed.  An open one has no clear inside, so the result can have
## holes or be missing faces.
@tool
class_name BooleanOperation
extends RefCounted

enum Mode { UNION, SUBTRACT, INTERSECT }

## Where a piece of one mesh is relative to the other.  [constant SAME] and
## [constant OPPOSITE] lie on its surface, facing the same or the other way.
enum Place { OUTSIDE, INSIDE, SAME, OPPOSITE }

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _DISPLACEMENT_SCRIPT := preload("res://addons/go_build/mesh/go_build_displacement.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _TREE_SCRIPT := preload("res://addons/go_build/mesh/face_tree.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")
const _CUT_SCRIPT := preload("res://addons/go_build/mesh/operations/cut_operation.gd")
const _CLIP_SCRIPT := preload("res://addons/go_build/mesh/operations/clip_operation.gd")
const _FLIP_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/flip_normals_operation.gd")
const _TRIANGULATE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/triangulate_operation.gd")
const _MERGE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/merge_meshes_operation.gd")

## Surfaces closer together than this count as touching.
const _TOUCH: float = 1e-4

## A vertex this close to the line between its neighbours is not needed.
const _STRAIGHT: float = 1e-5


## The mesh that cuts, prepared for questions about where things are.
class _Solid:
	extends RefCounted

	var box: AABB
	var planes: Array[Plane] = []
	var boxes: Array[AABB] = []
	var rings: Array[PackedVector3Array] = []
	var tree: FaceTree

	func _init(mesh: GoBuildMesh) -> void:
		box = mesh.compute_aabb().grow(_TOUCH)
		var triangles: Array[PackedVector3Array] = []
		for fi: int in mesh.faces.size():
			var face: GoBuildFace = mesh.faces[fi]
			var ring: PackedVector3Array = BooleanOperation._points(mesh, face)
			var corners := PackedVector3Array()
			for tri: Array in mesh.face_triangles(fi):
				for corner: int in tri:
					corners.append(ring[corner])
			triangles.append(corners)
			planes.append(BooleanOperation._plane(mesh, face))
			boxes.append(BooleanOperation._box(ring))
			rings.append(ring)
		tree = FaceTree.new(boxes, triangles)

	func place_of(point: Vector3, normal: Vector3) -> Place:
		if not box.has_point(point):
			return Place.OUTSIDE
		for i: int in tree.faces_near(AABB(point, Vector3.ZERO)):
			if absf(planes[i].distance_to(point)) < _TOUCH \
					and absf(planes[i].normal.dot(normal)) > 0.999 and _covers(i, point):
				return Place.SAME if planes[i].normal.dot(normal) > 0.0 else Place.OPPOSITE
		return Place.INSIDE if tree.encloses(point) else Place.OUTSIDE

	## Whether [param point], which is on the plane of face [param i], is on the face.
	func _covers(i: int, point: Vector3) -> bool:
		var normal: Vector3 = planes[i].normal.abs()
		var drop: int = normal.max_axis_index()
		var x: int = (drop + 1) % 3
		var y: int = (drop + 2) % 3
		var outline := PackedVector2Array()
		for corner: Vector3 in rings[i]:
			outline.append(Vector2(corner[x], corner[y]))
		return Geometry2D.is_point_in_polygon(Vector2(point[x], point[y]), outline)


## Combine [param mesh] with [param other], placed by [param transform], and put the
## result in [param mesh].  [param other] is left alone.
##
## The result can be empty, for example when the two have nothing in common.
static func apply(
		mesh: GoBuildMesh, other: GoBuildMesh, transform: Transform3D, mode: Mode) -> void:
	if mesh.edges.is_empty():
		mesh.rebuild_edges()
	var second := GoBuildMesh.new()
	MergeMeshesOperation.append(second, other, transform)
	second.rebuild_edges()
	var closed: bool = mesh.is_closed() and second.is_closed()
	_flatten_faces(mesh, second.compute_aabb())
	_flatten_faces(second, mesh.compute_aabb())
	var first_solid := _Solid.new(mesh)
	_trim(mesh, _Solid.new(second), mode, false)
	_trim(second, first_solid, mode, true)
	if mode == Mode.SUBTRACT:
		for face: GoBuildFace in second.faces:
			FlipNormalsOperation.flip_face(face)
	MergeMeshesOperation.append(mesh, second, Transform3D.IDENTITY)
	mesh.rebuild_edges()
	_stitch(mesh)
	_remove_slivers(mesh)
	mesh.compact_vertices()
	mesh.rebuild_edges()
	if closed:
		_fill_gaps(mesh)


## Whether pieces at [param place] are part of the result.
## [param is_second] is set for the pieces of the second mesh.
static func _is_kept(place: Place, mode: Mode, is_second: bool) -> bool:
	match place:
		Place.INSIDE:
			return mode == Mode.INTERSECT or (mode == Mode.SUBTRACT and is_second)
		Place.OUTSIDE:
			return mode == Mode.UNION or (mode == Mode.SUBTRACT and not is_second)
		Place.SAME:  # Both meshes have it; the first one's is used.
			return mode != Mode.SUBTRACT and not is_second
	return mode == Mode.SUBTRACT and not is_second


# ---------------------------------------------------------------------------
# Cutting
# ---------------------------------------------------------------------------

## Triangulate the faces near [param box] that are not flat, as they have no plane.
static func _flatten_faces(mesh: GoBuildMesh, box: AABB) -> void:
	var bent: Array[int] = []
	for fi: int in mesh.faces.size():
		var points: PackedVector3Array = _points(mesh, mesh.faces[fi])
		if points.size() < 4 or not _box(points).intersects(box.grow(_TOUCH)):
			continue
		var plane: Plane = _plane(mesh, mesh.faces[fi])
		for point: Vector3 in points:
			if absf(plane.distance_to(point)) > _TOUCH * 0.5:
				bent.append(fi)
				break
	if not bent.is_empty():
		TriangulateOperation.apply(mesh, bent)


## Cut [param mesh] where it meets [param solid] and drop what is not part of the result.
## Leaves the mesh's edges out of date.
static func _trim(mesh: GoBuildMesh, solid: _Solid, mode: Mode, is_second: bool) -> void:
	var faces: Array[GoBuildFace] = []
	var away: Dictionary = {}  # The faces that do not meet the solid.
	var first_new: int = mesh.vertices.size()
	for fi: int in mesh.faces.size():
		var whole: GoBuildFace = mesh.faces[fi].clone()
		var pieces: Array[int] = [fi]
		if not _cut_face(mesh, pieces, solid):
			away[fi] = true
			continue
		var kept: Array[GoBuildFace] = []
		for pi: int in pieces:
			var place: Place = solid.place_of(_inner_point(mesh, pi),
					mesh.compute_face_normal(whole))
			if _is_kept(place, mode, is_second):
				kept.append(mesh.faces[pi])
		if kept.size() == pieces.size():
			faces.append(whole)
		else:
			_join_pieces(kept)
			for piece: GoBuildFace in kept:
				_straighten(mesh, piece, first_new)
			faces.append_array(kept)

	for group: Array in _connected(mesh, away):
		var place: Place = solid.place_of(_inner_point(mesh, group[0]),
				mesh.compute_face_normal(mesh.faces[group[0]]))
		if _is_kept(place, mode, is_second):
			for fi: int in group:
				faces.append(mesh.faces[fi])
	mesh.faces = faces
	mesh.compact_vertices()


## Divide the face in [param pieces] until no piece passes through the solid's surface,
## adding the new pieces to it.  Returns whether the face meets the surface at all.
static func _cut_face(mesh: GoBuildMesh, pieces: Array[int], solid: _Solid) -> bool:
	var ring: PackedVector3Array = _points(mesh, mesh.faces[pieces[0]])
	var box: AABB = _box(ring)
	if not box.intersects(solid.box):
		return false
	var meets: bool = false
	var plane: Plane = _plane(mesh, mesh.faces[pieces[0]])
	for i: int in solid.tree.faces_near(box):
		var cutter: Plane = solid.planes[i]
		var along: Vector3 = plane.normal.cross(cutter.normal)
		if along.length_squared() < 1e-10:
			meets = meets or absf(plane.distance_to(solid.rings[i][0])) < _TOUCH
			continue
		along = along.normalized()
		# Where on the line that the two planes share the other face is.
		var span: Vector2 = _span(solid.rings[i], plane, along)
		if span.y - span.x < _TOUCH:
			continue
		var next: int = 0
		while next < pieces.size():
			var own: Vector2 = _span(_points(mesh, mesh.faces[pieces[next]]), cutter, along)
			if minf(span.y, own.y) - maxf(span.x, own.x) < _TOUCH:
				next += 1
				continue
			meets = true
			if not _split_piece(mesh, pieces, next, cutter):
				next += 1
	return meets


## The part of the line where a face crosses [param plane], measured along
## [param along], as its start and end.  The end is before the start if it does not.
static func _span(ring: PackedVector3Array, plane: Plane, along: Vector3) -> Vector2:
	var span := Vector2(INF, -INF)
	for i: int in ring.size():
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % ring.size()]
		var side_a: int = ClipOperation.side_of(a, plane)
		var point: Vector3 = a
		if side_a * ClipOperation.side_of(b, plane) == -1:
			var from_a: float = plane.distance_to(a)
			point = a.lerp(b, from_a / (from_a - plane.distance_to(b)))
		elif side_a != 0:
			continue
		var at: float = point.dot(along)
		span = Vector2(minf(span.x, at), maxf(span.y, at))
	return span


## Divide piece [param index] of [param pieces] along [param plane], if it crosses it.
static func _split_piece(
		mesh: GoBuildMesh, pieces: Array[int], index: int, plane: Plane) -> bool:
	var fi: int = pieces[index]
	var ring: Array[int] = mesh.faces[fi].vertex_indices.duplicate()
	var sides: Array[int] = []
	for corner: int in ring.size():
		var va: int = ring[corner]
		var vb: int = ring[(corner + 1) % ring.size()]
		sides.append(ClipOperation.side_of(mesh.vertices[va], plane))
		if sides[-1] * ClipOperation.side_of(mesh.vertices[vb], plane) != -1:
			continue
		var from_a: float = plane.distance_to(mesh.vertices[va])
		var from_b: float = plane.distance_to(mesh.vertices[vb])
		_insert_vertex(mesh, va, vb, pieces, from_a / (from_a - from_b))
		sides.append(0)
	if not ClipOperation.split_face(mesh, fi, plane, sides):
		return false
	pieces.append(mesh.faces.size() - 1)
	return true


## Like [method CutOperation.insert_vertex], keeping both halves of a hard edge hard.
static func _insert_vertex(
		mesh: GoBuildMesh, va: int, vb: int, face_indices: Array[int], t: float) -> int:
	var vertex: int = CutOperation.insert_vertex(mesh, va, vb, face_indices, t)
	# The whole edge stays listed: the other face on it may not be divided.
	if mesh.hard_edge_pairs.has(Vector2i(mini(va, vb), maxi(va, vb))):
		mesh.hard_edge_pairs.append(Vector2i(va, vertex))
		mesh.hard_edge_pairs.append(Vector2i(vb, vertex))
	return vertex


## [param away]'s faces in groups that share edges.  The surface of the solid does not
## pass between those, so each group is on one side of it.
static func _connected(mesh: GoBuildMesh, away: Dictionary) -> Array:
	var parent: Array[int] = []
	parent.assign(range(mesh.faces.size()))
	for edge: GoBuildEdge in mesh.edges:
		for fi: int in edge.face_indices:
			if away.has(fi) and away.has(edge.face_indices[0]):
				WeldOperation.union_roots(parent, edge.face_indices[0], fi)
	var groups: Dictionary = {}
	for fi: int in away:
		groups.get_or_add(WeldOperation.find_root(parent, fi), []).append(fi)
	return groups.values()


# ---------------------------------------------------------------------------
# Joining
# ---------------------------------------------------------------------------

## Undo the cuts between [param pieces] of one face that are not needed after all.
static func _join_pieces(pieces: Array[GoBuildFace]) -> void:
	var i: int = 0
	while i < pieces.size():
		var joined: GoBuildFace = null
		for j: int in range(i + 1, pieces.size()):
			joined = _join_pair(pieces[i], pieces[j])
			if joined != null:
				pieces[i] = joined
				pieces.remove_at(j)
				break
		i = i + 1 if joined == null else 0


## Two faces as one, or [code]null[/code] if they do not meet along a single line, as
## when they enclose a hole.
static func _join_pair(a: GoBuildFace, b: GoBuildFace) -> GoBuildFace:
	var count_a: int = a.vertex_indices.size()
	var count_b: int = b.vertex_indices.size()
	var corner_in_b: Dictionary = {}
	for corner: int in count_b:
		corner_in_b[b.vertex_indices[corner]] = corner
	var shared: Array[bool] = []
	var common: int = 0
	for corner: int in count_a:
		var from: int = corner_in_b.get(a.vertex_indices[corner], -1)
		var to: int = corner_in_b.get(a.vertex_indices[(corner + 1) % count_a], -1)
		shared.append(from != -1 and to != -1 and (to + 1) % count_b == from)
		common += int(from != -1)
	var length: int = shared.count(true)
	if length == 0 or common != length + 1:
		return null
	var start: int = -1
	for corner: int in count_a:
		if shared[corner] and not shared[corner - 1]:
			if start != -1:
				return null
			start = corner

	var result := GoBuildFace.new()
	result.copy_settings_from(a)
	result.add_displacement_from(b)
	for step: int in count_a - length + 1:
		_copy_corner(a, (start + length + step) % count_a, result)
	for step: int in count_b - length - 1:
		_copy_corner(b, (corner_in_b[a.vertex_indices[start]] + 1 + step) % count_b, result)
	return result


static func _copy_corner(from: GoBuildFace, corner: int, to: GoBuildFace) -> void:
	to.vertex_indices.append(from.vertex_indices[corner])
	if from.uvs.size() == from.vertex_indices.size():
		to.uvs.append(from.uvs[corner])
	if from.uv2s.size() == from.vertex_indices.size():
		to.uv2s.append(from.uv2s[corner])


## Remove the vertices from [param first_new] on that lie in the middle of a straight
## part of the outline.
static func _straighten(mesh: GoBuildMesh, face: GoBuildFace, first_new: int) -> void:
	for corner: int in range(face.vertex_indices.size() - 1, -1, -1):
		var count: int = face.vertex_indices.size()
		if face.vertex_indices[corner] < first_new or count == 3:
			continue
		var before: Vector3 = mesh.vertices[face.vertex_indices[corner - 1]]
		var after: Vector3 = mesh.vertices[face.vertex_indices[(corner + 1) % count]]
		var point: Vector3 = mesh.vertices[face.vertex_indices[corner]]
		if Geometry3D.get_closest_point_to_segment(point, before, after) \
				.distance_to(point) <= _STRAIGHT:
			_remove_corner(face, corner)


static func _remove_corner(face: GoBuildFace, corner: int) -> void:
	var count: int = face.vertex_indices.size()
	GoBuildDisplacement.hold(face)
	face.vertex_indices.remove_at(corner)
	if face.uvs.size() == count:
		face.uvs.remove_at(corner)
	if face.uv2s.size() == count:
		face.uv2s.remove_at(corner)


## Close the seams between the two meshes: give edges a vertex wherever one of the other
## side's touches them, and join the edges that then match.  Leaves the mesh's edges out of
## date.
static func _stitch(mesh: GoBuildMesh) -> void:
	var reach: float = MergeMeshesOperation.JOIN_DISTANCE
	var places: Array[int] = WeldOperation.group_by_distance(mesh.vertices, reach)
	var open: Dictionary = {}
	for edge: GoBuildEdge in mesh.edges:
		if edge.is_boundary():
			open[Vector2i(places[edge.vertex_a], places[edge.vertex_b])] = edge
	var ends: Dictionary = {}
	for key: Vector2i in open:
		if not open.has(Vector2i(key.y, key.x)):
			ends[key.x] = true
			ends[key.y] = true
	var divided: Array[Vector2i] = []
	for edge: GoBuildEdge in mesh.edges:
		if not edge.is_boundary():
			continue
		var key := Vector2i(places[edge.vertex_a], places[edge.vertex_b])
		# Of several edges in the same place, only divide one.
		if open.has(Vector2i(key.y, key.x)) or open[key] != edge:
			divided.append(Vector2i(edge.vertex_a, edge.vertex_b))
			continue
		var from: Vector3 = mesh.vertices[edge.vertex_a]
		var to: Vector3 = mesh.vertices[edge.vertex_b]
		var stops: Array[Vector2] = []  # How far along, and the vertex.
		for vi: int in ends:
			if vi == key.x or vi == key.y:
				continue
			var nearest: Vector3 = Geometry3D.get_closest_point_to_segment(
					mesh.vertices[vi], from, to)
			if nearest.distance_to(mesh.vertices[vi]) < reach:
				stops.append(Vector2(from.distance_to(nearest) / from.distance_to(to), vi))
		stops.sort()
		stops.reverse()
		var last: int = edge.vertex_b
		var last_t: float = 1.0
		for stop: Vector2 in stops:
			var vertex: int = _insert_vertex(
					mesh, edge.vertex_a, last, edge.face_indices, stop.x / last_t)
			mesh.vertices[vertex] = mesh.vertices[int(stop.y)]
			divided.append(Vector2i(vertex, last))
			last = vertex
			last_t = stop.x
		divided.append(Vector2i(edge.vertex_a, last))
	MergeMeshesOperation.join_edges(mesh, divided)


## Joining vertices can leave a face with the same corner twice in a row, or with an
## outline that goes somewhere and straight back.
static func _remove_slivers(mesh: GoBuildMesh) -> void:
	var faces: Array[GoBuildFace] = []
	for face: GoBuildFace in mesh.faces:
		var ring: Array[int] = face.vertex_indices
		var corner: int = 0
		while corner < ring.size() and ring.size() > 2:
			if ring[corner] == ring[corner - 1] or ring[corner - 1] == ring[corner - 2] \
					or ring[corner] == ring[corner - 2]:
				_remove_corner(face, posmod(corner - 1, ring.size()))
				corner = 0
			else:
				corner += 1
		if ring.size() > 2:
			faces.append(face)
	mesh.faces = faces


## Fill what is still open.  Details smaller than the distance at which vertices are
## joined can disappear from one side of a seam only, which leaves a hair-thin gap.
static func _fill_gaps(mesh: GoBuildMesh) -> void:
	var links: Dictionary = {}
	var beside: Dictionary = {}
	for edge: GoBuildEdge in mesh.edges:
		if not edge.is_boundary():
			continue
		var face: GoBuildFace = mesh.faces[edge.face_indices[0]]
		var from: int = edge.vertex_b
		var to: int = edge.vertex_a
		if face.vertex_indices[face.vertex_indices.find(to) - 1] == from:
			from = edge.vertex_a
			to = edge.vertex_b
		links.get_or_add(from, {"to": []})["to"].append(to)
		beside[from] = face
	if links.is_empty():
		return
	for loop: Array[int] in ClipOperation.walk_loops(links):
		var gap := GoBuildFace.new()
		gap.copy_settings_from(beside[loop[0]])
		gap.vertex_indices = loop
		for vi: int in loop:
			var face: GoBuildFace = beside[vi]
			gap.uvs.append(face.uvs[face.vertex_indices.find(vi)])
		mesh.faces.append(gap)
	mesh.rebuild_edges()


# ---------------------------------------------------------------------------
# Geometry helpers
# ---------------------------------------------------------------------------

static func _points(mesh: GoBuildMesh, face: GoBuildFace) -> PackedVector3Array:
	var points := PackedVector3Array()
	for vi: int in face.vertex_indices:
		points.append(mesh.vertices[vi])
	return points


## The bounds of [param points], with room for others to touch it.
static func _box(points: PackedVector3Array) -> AABB:
	var box := AABB(points[0], Vector3.ZERO)
	for point: Vector3 in points:
		box = box.expand(point)
	return box.grow(_TOUCH)


static func _plane(mesh: GoBuildMesh, face: GoBuildFace) -> Plane:
	return Plane(mesh.compute_face_normal(face), mesh.compute_centroid(face.vertex_indices))


## A point well inside a face, which its centre is not if it is concave.
static func _inner_point(mesh: GoBuildMesh, fi: int) -> Vector3:
	var points: PackedVector3Array = _points(mesh, mesh.faces[fi])
	var largest: float = -1.0
	var result: Vector3 = points[0]
	for tri: Array in mesh.face_triangles(fi):
		var a: Vector3 = points[tri[0]]
		var b: Vector3 = points[tri[1]]
		var c: Vector3 = points[tri[2]]
		var area: float = (b - a).cross(c - a).length_squared()
		if area > largest:
			largest = area
			result = (a + b + c) / 3.0
	return result

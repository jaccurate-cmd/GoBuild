## The displaced faces of a mesh as they are drawn, see [GoBuildDisplacement].
##
## Where displaced faces share an edge, they meet halfway between their offsets, and along the
## points of the coarser one, so that no gaps can open.  Beside a face that is not displaced, they
## stay on the edge.
##
## Keep one of these and update it: only faces that changed are worked out again.
@tool
class_name GoBuildDisplacedFaces
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _GRID_SCRIPT := preload("res://addons/go_build/mesh/go_build_displacement.gd")

## Faces that lean further from each other than this are not shaded as one surface.
const _MIN_SMOOTH: float = 0.7


## One displaced face.  All points are in mesh space and in the order of the grid.
class Surface:
	extends RefCounted

	var sides: int
	var level: int
	var normal: Vector3   ## Of the face without its displacement.
	var frame: Basis   ## See [method GoBuildDisplacement.frame_of].
	var flat: PackedVector3Array   ## The points without their offsets.
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var bounds: AABB
	## The points on edges with a face that is not displaced, as a set.
	var pinned: Dictionary = {}

	## What it was made from: corners, level and offsets.
	var _made_from: Array = []
	var _offsets := PackedVector3Array()   # Those of the face, in mesh space.
	var _leans := PackedVector3Array()   # The normals before those of other faces were added.
	var _seams: Array = []   # What was added to _leans.
	var _expanded: Dictionary = {}   # Name → what it was made from, and the result.
	var _caster: Variant = null   # A TriangleMesh.  Untyped because Godot 4.4 cannot use it.

	## Whether this and [param other], which are joined, are shaded as one surface.
	func is_smooth_with(other: Surface) -> bool:
		return normal.dot(other.normal) > _MIN_SMOOTH


## Goes up each time a surface changes.
var revision: int = 0

## By face index.
var _surfaces: Dictionary = {}
## See [member GoBuildMesh.shape_revision].
var _seen_shape: int = -1


# ---------------------------------------------------------------------------
# Asking
# ---------------------------------------------------------------------------

## The numbers of the faces that are displaced.
func indices() -> Array:
	return _surfaces.keys()


## Face [param fi], or [code]null[/code] if it is not displaced.
func surface(fi: int) -> Surface:
	return _surfaces.get(fi)


## The corners of the triangles of face [param fi], clockwise from outside.
func corners(fi: int) -> PackedVector3Array:
	var of: Surface = _surfaces[fi]
	return _expand(of, &"points", of.points, func() -> Variant: return PackedVector3Array(
			_at_corners(of, of.points)))


func corner_normals(fi: int) -> PackedVector3Array:
	var of: Surface = _surfaces[fi]
	return _expand(of, &"normals", of.normals, func() -> Variant: return PackedVector3Array(
			_at_corners(of, of.normals)))


## The tangents, for a texture that lies on the face as [param uv_frame] tells, see
## [method GoBuildMesh._uv_frame].
func corner_tangents(fi: int, uv_frame: Array[Vector3]) -> PackedFloat32Array:
	var of: Surface = _surfaces[fi]
	return _expand(of, &"tangents", [of.normals, uv_frame], func() -> Variant:
			var each: Array[PackedFloat32Array] = []
			for normal: Vector3 in of.normals:
				each.append(GoBuildMesh._tangent(normal, uv_frame))
			var result := PackedFloat32Array()
			for tangent: PackedFloat32Array in _at_corners(of, each):
				result.append_array(tangent)
			return result)


## [param values], one per corner of face [param fi], spread over its triangles.  [param type] is
## the type of packed array to return, and [param slot] any name for what they are.
func corner_values(fi: int, slot: StringName, values: Array, type: Variant.Type) -> Variant:
	var of: Surface = _surfaces[fi]
	return _expand(of, slot, values, func() -> Variant: return type_convert(
			_at_corners(of, GoBuildDisplacement.spread(values, of.level)), type))


## How far the ray from [param from] along [param direction], which has length 1, gets to face
## [param fi], or -1.  With [param culls], it goes through what is turned away from it.
func cast(fi: int, from: Vector3, direction: Vector3, culls: bool) -> float:
	var of: Surface = _surfaces[fi]
	if not ClassDB.class_has_method("TriangleMesh", "intersect_ray"):
		return _cast_slowly(corners(fi), from, direction, culls)
	if of._caster == null:
		of._caster = TriangleMesh.new()
		of._caster.create_from_faces(corners(fi))
	var reached: float = 0.0
	# Each time through a surface that is turned away.
	for _i: int in 16:
		var hit: Dictionary = of._caster.intersect_ray(from + direction * reached, direction)
		if hit.is_empty():
			return -1.0
		reached = direction.dot(hit["position"] - from)
		var at: int = hit["face_index"] * 3
		var all: PackedVector3Array = corners(fi)
		if not culls or (all[at + 2] - all[at]).cross(all[at + 1] - all[at]).dot(direction) < 0.0:
			return reached
		reached += 1e-4 * (1.0 + of.bounds.size.length())
	return -1.0


## For Godot 4.4.
static func _cast_slowly(
		all: PackedVector3Array, from: Vector3, direction: Vector3, culls: bool) -> float:
	var nearest: float = -1.0
	for i: int in range(0, all.size(), 3):
		if culls and (all[i + 2] - all[i]).cross(all[i + 1] - all[i]).dot(direction) >= 0.0:
			continue
		var hit: Variant = Geometry3D.ray_intersects_triangle(
				from, direction, all[i], all[i + 1], all[i + 2])
		if hit != null and (nearest < 0.0 or from.distance_to(hit) < nearest):
			nearest = from.distance_to(hit)
	return nearest


## The result of [param make], kept for as long as [param made_from] stays the same.
static func _expand(
		of: Surface, slot: StringName, made_from: Variant, make: Callable) -> Variant:
	var known: Array = of._expanded.get(slot, [])
	if known.is_empty() or known[0] != made_from:
		known = [made_from.duplicate(), make.call()]
		of._expanded[slot] = known
	return known[1]


## [param values], one per point of the grid, at the corners of its triangles.
static func _at_corners(of: Surface, values: Variant) -> Array:
	var order: PackedInt32Array = GoBuildDisplacement.triangles(of.sides, of.level)
	var result: Array = []
	result.resize(order.size())
	for i: int in order.size():
		result[i] = values[order[i]]
	return result


# ---------------------------------------------------------------------------
# Updating
# ---------------------------------------------------------------------------

## Compare with [param mesh] as it is now.  Call this before anything else here.
func update(mesh: GoBuildMesh) -> void:
	var made_from: Dictionary = {}
	for fi: int in mesh.faces.size():
		var face: GoBuildFace = mesh.faces[fi]
		if face.is_displaced():
			made_from[fi] = [mesh.points_of(face), face.displacement_level,
					face.displacement_offsets]
	if made_from.is_empty() and _surfaces.is_empty():
		return
	var is_same: bool = _seen_shape == mesh.shape_revision \
			and made_from.size() == _surfaces.size()
	for fi: int in made_from:
		is_same = is_same and _surfaces.has(fi) and _surfaces[fi]._made_from == made_from[fi]
	if is_same:
		return
	if mesh.needs_edges():
		mesh.rebuild_edges()
	var is_all_new: bool = _seen_shape != mesh.shape_revision \
			or made_from.size() != _surfaces.size()
	_seen_shape = mesh.shape_revision
	revision += 1

	for fi: int in _surfaces.keys():
		if not made_from.has(fi):
			_surfaces.erase(fi)
	var changed: Dictionary = {}
	for fi: int in made_from:
		if not _surfaces.has(fi):
			_surfaces[fi] = Surface.new()
		if is_all_new or _surfaces[fi]._made_from != made_from[fi]:
			changed[fi] = true
		if _surfaces[fi]._made_from != made_from[fi]:
			_lay_out(_surfaces[fi], made_from[fi])
	# A face has an effect on the points of those around it, and these on the normals around them.
	changed = _with_neighbours(mesh, changed)
	_move_points(mesh, changed)
	_turn_normals(mesh, _with_neighbours(mesh, changed))


## The faces that are a key of [param some], and the displaced ones that share a vertex with them.
func _with_neighbours(mesh: GoBuildMesh, some: Dictionary) -> Dictionary:
	if some.size() == _surfaces.size():
		return some
	var result: Dictionary = {}
	for fi: int in some:
		for vi: int in mesh.faces[fi].vertex_indices:
			for other: int in mesh.faces_of_vertex(vi):
				if _surfaces.has(other):
					result[other] = true
	return result


## By edge of [param some] faces: each surface on it, and which of its sides that is.
func _sides_on_edges(mesh: GoBuildMesh, some: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for fi: int in some:
		for ei: int in mesh.edges_of_face(fi):
			if result.has(ei):
				continue
			var on: Array = []
			for other: int in mesh.edges[ei].face_indices:
				var around: Array[int] = mesh.edges_of_face(other)
				for side: int in around.size():
					if around[side] == ei and _surfaces.has(other) and not on.has([other, side]):
						on.append([other, side])
			result[ei] = on
	return result


static func _lay_out(of: Surface, made_from: Array) -> void:
	var cage: PackedVector3Array = made_from[0]
	var is_moved: bool = of._made_from.is_empty() \
			or of._made_from[0] != cage or of._made_from[1] != made_from[1]
	of._made_from = made_from
	if is_moved:
		of.sides = cage.size()
		of.level = made_from[1]
		of.normal = GoBuildDisplacement.normal_of(cage)
		of.frame = GoBuildDisplacement.frame_of(cage)
		of.flat = PackedVector3Array(GoBuildDisplacement.spread(Array(cage), of.level))
		of.points = PackedVector3Array()
		of._expanded.clear()
	if made_from[2].size() == of.flat.size():
		of._offsets = Transform3D(of.frame, Vector3.ZERO) * (made_from[2] as PackedVector3Array)
	else:
		of._offsets = PackedVector3Array()
		of._offsets.resize(of.flat.size())


## Work out [member Surface.points] of [param some] faces.
func _move_points(mesh: GoBuildMesh, some: Dictionary) -> void:
	var sides_on: Dictionary = _sides_on_edges(mesh, some)
	var place_of: Dictionary = {}   # vertex → where it is drawn
	var lines: Dictionary = {}   # edge → points along it, from its vertex_a
	var pinned: Dictionary = {}   # Such vertices.
	for fi: int in some:
		for vi: int in mesh.faces[fi].vertex_indices:
			if not place_of.has(vi):
				var offset: Vector3 = _corner_offset(mesh, vi)
				if not offset.is_finite():
					pinned[vi] = true
					offset = Vector3.ZERO
				place_of[vi] = mesh.vertices[vi] + offset
	for ei: int in sides_on:
		var edge: GoBuildEdge = mesh.edges[ei]
		var line := PackedVector3Array([mesh.vertices[edge.vertex_a], mesh.vertices[edge.vertex_b]])
		if _are_displaced(edge.face_indices):
			var offsets: PackedVector3Array = _sum_along(
					mesh, edge, sides_on[ei], &"_offsets")
			var count: int = offsets.size() - 1
			var from: Vector3 = line[0]
			var to: Vector3 = line[1]
			line.resize(count + 1)
			for i: int in count + 1:
				line[i] = from.lerp(to, float(i) / count) + offsets[i] / sides_on[ei].size()
			line[0] = place_of[edge.vertex_a]
			line[count] = place_of[edge.vertex_b]
		lines[ei] = line

	for fi: int in some:
		var of: Surface = _surfaces[fi]
		var points: PackedVector3Array = of.flat.duplicate()
		for i: int in points.size():
			points[i] += of._offsets[i]
		of.pinned = {}
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		var around: Array[int] = mesh.edges_of_face(fi)
		var borders: Array[PackedInt32Array] = GoBuildDisplacement.borders(of.sides, of.level)
		for side: int in around.size():
			var edge: GoBuildEdge = mesh.edges[around[side]]
			_write_along(points, borders[side], lines[around[side]], ring[side] == edge.vertex_a)
			if not _are_displaced(edge.face_indices):
				for index: int in borders[side]:
					of.pinned[index] = true
			elif pinned.has(ring[side]):
				of.pinned[borders[side][0]] = true
		if points != of.points:
			of.points = points
			of._caster = null
			of._leans = _leans_of(of)
			of._seams = [null]   # So that the normals follow.
			of.bounds = AABB(points[0], Vector3.ZERO)
			for point: Vector3 in points:
				of.bounds = of.bounds.expand(point)


## How far vertex [param vi] is moved, or [constant Vector3.INF] if it is pinned.
func _corner_offset(mesh: GoBuildMesh, vi: int) -> Vector3:
	var faces: Array[int] = mesh.faces_of_vertex(vi)
	if not _are_displaced(faces):
		return Vector3.INF
	var sum := Vector3.ZERO
	for fi: int in faces:
		var of: Surface = _surfaces[fi]
		sum += of._offsets[_corner_index(of, mesh.faces[fi], vi)]
	return sum / faces.size()


static func _corner_index(of: Surface, face: GoBuildFace, vi: int) -> int:
	return GoBuildDisplacement.point_index(
			of.sides, of.level, face.vertex_indices.find(vi), 0, 0)


func _are_displaced(faces: Array[int]) -> bool:
	return _surfaces.has_all(faces)


## Add up [param property], one value per point, of the surfaces [param on] [param edge], from its
## vertex_a on, at the points that all of them have.
func _sum_along(
		mesh: GoBuildMesh, edge: GoBuildEdge, on: Array, property: StringName) -> PackedVector3Array:
	var level: int = GoBuildDisplacement.MAX_LEVEL
	for entry: Array in on:
		level = mini(level, _surfaces[entry[0]].level)
	var count: int = 2 * GoBuildDisplacement.steps(level)
	var result := PackedVector3Array()
	result.resize(count + 1)
	for entry: Array in on:
		var of: Surface = _surfaces[entry[0]]
		var values: PackedVector3Array = of.get(property)
		var line: PackedInt32Array = \
				GoBuildDisplacement.borders(of.sides, of.level)[entry[1]]
		var stride: int = (line.size() - 1) / count
		var is_ahead: bool = \
				mesh.faces[entry[0]].vertex_indices[entry[1]] == edge.vertex_a
		for i: int in count + 1:
			result[i] += values[line[(i if is_ahead else count - i) * stride]]
	return result


## Give the points [param border] of [param values] those of [param line], evenly along it.
static func _write_along(
		values: PackedVector3Array, border: PackedInt32Array, line: PackedVector3Array,
		is_ahead: bool) -> void:
	var last: int = border.size() - 1
	var parts: int = line.size() - 1
	for i: int in last + 1:
		var along: int = i * parts
		var part: int = mini(along / last, parts - 1)
		# At the ends exactly the ends, as lerp can round.
		var value: Vector3 = line[parts] if i == last \
				else line[part].lerp(line[part + 1], float(along - part * last) / last)
		values[border[i if is_ahead else last - i]] = value


## The normal at each point of [param of] by itself, longer where the cells around are larger.
static func _leans_of(of: Surface) -> PackedVector3Array:
	var result := PackedVector3Array()
	result.resize(of.points.size())
	var points: PackedVector3Array = of.points
	var order: PackedInt32Array = GoBuildDisplacement.triangles(of.sides, of.level)
	for i: int in range(0, order.size(), 6):
		var a: int = order[i]
		var b: int = order[i + 2]
		var c: int = order[i + 1]
		var d: int = order[i + 4]
		var lean: Vector3 = (points[c] - points[a]).cross(points[d] - points[b])
		result[a] += lean
		result[b] += lean
		result[c] += lean
		result[d] += lean
	return result


## Work out [member Surface.normals] of [param some] faces.
func _turn_normals(mesh: GoBuildMesh, some: Dictionary) -> void:
	var sides_on: Dictionary = _sides_on_edges(mesh, some)
	var lines: Dictionary = {}   # edge → normals along it, from its vertex_a
	for ei: int in sides_on:
		var on: Array = sides_on[ei]
		var first: Surface = _surfaces[on[0][0]]
		if on.size() > 1 and not mesh.edges[ei].is_hard and on.all(func(entry: Array) -> bool:
				return first.is_smooth_with(_surfaces[entry[0]])):
			lines[ei] = _sum_along(mesh, mesh.edges[ei], on, &"_leans")

	for fi: int in some:
		var of: Surface = _surfaces[fi]
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		var around: Array[int] = mesh.edges_of_face(fi)
		var seams: Array = []
		for side: int in around.size():
			seams.append(lines.get(around[side], PackedVector3Array()))
			seams.append(_corner_lean(mesh, fi, ring[side],
					lines.has(around[side]) or lines.has(around[side - 1])))
		if seams == of._seams:
			continue
		of._seams = seams
		var normals: PackedVector3Array = of._leans.duplicate()
		var borders: Array[PackedInt32Array] = GoBuildDisplacement.borders(of.sides, of.level)
		for side: int in around.size():
			if lines.has(around[side]):
				_write_along(normals, borders[side], lines[around[side]],
						ring[side] == mesh.edges[around[side]].vertex_a)
		for side: int in around.size():
			normals[borders[side][0]] = seams[side * 2 + 1]
		for i: int in normals.size():
			normals[i] = normals[i].normalized() if normals[i].length_squared() > 1e-20 \
					else of.normal
		of.normals = normals


## The normal of face [param fi] at vertex [param vi], with [param is_joined] together with those
## of the faces that go on from it.
func _corner_lean(mesh: GoBuildMesh, fi: int, vi: int, is_joined: bool) -> Vector3:
	var own: Surface = _surfaces[fi]
	if not is_joined:
		return own._leans[_corner_index(own, mesh.faces[fi], vi)]
	var sum := Vector3.ZERO
	for other: int in mesh.faces_of_vertex(vi):
		var of: Surface = _surfaces.get(other)
		if of != null and own.is_smooth_with(of):
			sum += of._leans[_corner_index(of, mesh.faces[other], vi)]
	return sum

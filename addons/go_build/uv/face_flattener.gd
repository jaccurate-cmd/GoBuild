## Lays faces out flat and to scale, one by one or in groups that are smoothly joined, so
## that a texture can be placed on them.
##
## A group that can be unrolled, such as a curved wall or a pipe, keeps its proportions.
## One of four-sided faces in rows, such as a bent pipe, can also be straightened into a
## rectangle.  Closed shapes are cut open opposite the first of their steepest faces, which
## stands upright.
@tool
class_name FaceFlattener
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT  := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT  := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _GRAPH_SCRIPT := preload("res://addons/go_build/mesh/go_build_half_edge_graph.gd")
const _AXES_SCRIPT  := preload("res://addons/go_build/uv/texture_axes.gd")

## Sine of the angle below which a corner counts as straight.
const _MIN_CORNER: float = 0.1
## Faces at a smaller angle than this count as one flat surface.  In radians.
const _FLAT_ANGLE: float = 0.02
## How far, in radians and over all its vertices, a group may be from one that can be
## unrolled without stretching.
const _MAX_BEND: float = 0.05
## Lengths that differ by less than this share count as the same.
const _SAME_LENGTH: float = 0.01

var _mesh: GoBuildMesh = null
var _faces: Array[int] = []
## The corners of each face, laid flat in metres.  Upright as seen from in front.
var _flat: Dictionary = {}
var _normals: Dictionary = {}
## For each face, its smooth or flat connections to others, as (other face, corner at the
## start of the edge, corner of the other face at the end of the same edge).
var _joins: Dictionary = {}


## [param transform] is the node's global transform.
func _init(mesh: GoBuildMesh, face_indices: Array[int], transform: Transform3D) -> void:
	_mesh = mesh
	_faces = face_indices
	for fi: int in face_indices:
		_normals[fi] = TextureAxes.world_normal(mesh, mesh.faces[fi], transform)
		_flat[fi] = _flatten(fi, transform.basis)


## The flat shapes, each as face → its corners in metres.
##
## With [param connected], faces that are smoothly joined, or lie in one plane, form one
## shape if they can be laid out together.  With [param straighten], uneven four-sided
## faces, and rows of them that do not fill a rectangle, are made to.
func flatten(connected: bool, straighten: bool) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if connected:
		_find_joins()
	for group: Array[int] in _groups(_faces, false):
		var shape: Dictionary = _lay_out(group, straighten)
		if not shape.is_empty():
			result.append(shape)
			continue
		# Bent in all directions, like a ball: settle for its flat areas.
		for fi: int in group:
			_joins[fi] = _joins[fi].filter(
					func(join: Vector3i) -> bool: return _is_flat(fi, join.x))
		for area: Array[int] in _groups(group, true):
			shape = _lay_out(area, straighten)
			if not shape.is_empty():
				result.append(shape)
				continue
			for fi: int in area:
				result.append(_lay_out([fi] as Array[int], straighten))
	return result


## The flat layout of [param group], or an empty one if there is none.
func _lay_out(group: Array[int], straighten: bool) -> Dictionary:
	if group.size() == 1:
		var points: PackedVector2Array = _flat[group[0]]
		return {group[0]: _square_up(points) if straighten else points}
	# Walls show which way is up, floors do not.
	for i: int in group.size():
		if absf(_normals[group[i]].y) < absf(_normals[group[0]].y) - _FLAT_ANGLE:
			var steeper: int = group[i]
			group[i] = group[0]
			group[0] = steeper
	var around: Dictionary = _inner_vertices(group)
	var grid: Dictionary = {}
	if around.values().all(func(inner: Vector2) -> bool: return inner.x == 4.0):
		grid = _as_grid(group)
	if _keeps_shape(grid):
		return grid
	var bend: float = 0.0
	for inner: Vector2 in around.values():
		bend += absf(inner.y - TAU)
	if not straighten:
		grid = {}
	if bend > _MAX_BEND:
		return grid
	var unrolled: Dictionary = _unroll(group)
	if _overlaps(unrolled.values()) or not grid.is_empty() and not _fills_rectangle(unrolled):
		return grid
	return unrolled


# ---------------------------------------------------------------------------
# Connections
# ---------------------------------------------------------------------------

func _find_joins() -> void:
	var sides: Dictionary = {}   # edge → its (face, corner at the start)
	for fi: int in _faces:
		var ring: Array[int] = _mesh.faces[fi].vertex_indices
		_joins[fi] = [] as Array[Vector3i]
		for corner: int in ring.size():
			sides.get_or_add(_edge_at(fi, corner), []).append(Vector2i(fi, corner))
	var hard: Dictionary = {}
	for pair: Vector2i in _mesh.hard_edge_pairs:
		hard[GoBuildHalfEdgeGraph.edge_key(
				_mesh.coincident_groups[pair.x], _mesh.coincident_groups[pair.y])] = true
	for edge: int in sides:
		if sides[edge].size() != 2 or hard.has(edge):
			continue
		var a: Vector2i = sides[edge][0]
		var b: Vector2i = sides[edge][1]
		# Faces that look the same way run along their edge in opposite directions.
		if a.x == b.x or _place_of(a.x, a.y) == _place_of(b.x, b.y):
			continue
		var smooth: int = _mesh.faces[a.x].smooth_group
		if smooth != 0 and smooth == _mesh.faces[b.x].smooth_group or _is_flat(a.x, b.x):
			_joins[a.x].append(Vector3i(b.x, a.y, b.y))
			_joins[b.x].append(Vector3i(a.x, b.y, a.y))


## Split [param faces] into groups that are connected, with [param only_flat] only through
## edges where the surface does not bend.
func _groups(faces: Array[int], only_flat: bool) -> Array[Array]:
	var left: Dictionary = {}
	for fi: int in faces:
		left[fi] = true
	var result: Array[Array] = []
	for first: int in faces:
		if not left.erase(first):
			continue
		var group: Array[int] = [first]
		for fi: int in group:   # Grows while it is gone through.
			for join: Vector3i in _joins.get(fi, []):
				if (not only_flat or _is_flat(fi, join.x)) and left.erase(join.x):
					group.append(join.x)
		result.append(group)
	return result


func _is_flat(a: int, b: int) -> bool:
	return (_normals[a] as Vector3).angle_to(_normals[b]) < _FLAT_ANGLE


## The vertices with faces of [param group] all around, as place → (number of faces, sum
## of their angles).
func _inner_vertices(group: Array[int]) -> Dictionary:
	var found: Dictionary = {}
	var open_sides: Dictionary = {}
	for fi: int in group:
		var points: PackedVector2Array = _flat[fi]
		var joined: Dictionary = {}
		for join: Vector3i in _joins[fi]:
			joined[join.y] = true
		for corner: int in points.size():
			var before: int = posmod(corner - 1, points.size())
			var place: int = _place_of(fi, corner)
			var angle: float = absf((points[before] - points[corner]).angle_to(
					points[(corner + 1) % points.size()] - points[corner]))
			found[place] = found.get(place, Vector2.ZERO) + Vector2(1.0, angle)
			if not joined.has(corner) or not joined.has(before):
				open_sides[place] = true
	for place: int in open_sides:
		found.erase(place)
	return found


func _place_of(fi: int, corner: int) -> int:
	return _mesh.coincident_groups[_mesh.faces[fi].vertex_indices[corner]]


func _edge_at(fi: int, corner: int) -> int:
	return GoBuildHalfEdgeGraph.edge_key(_place_of(fi, corner),
			_place_of(fi, (corner + 1) % _mesh.faces[fi].vertex_indices.size()))


# ---------------------------------------------------------------------------
# Laying out groups
# ---------------------------------------------------------------------------

## Put the flat faces edge to edge, spreading out from the first one.  Flat parts are finished
## before going around a bend, so that a closed shape is cut open along a bend.
func _unroll(group: Array[int]) -> Dictionary:
	var result: Dictionary = {group[0]: _flat[group[0]]}
	# Pairs of a face and its join to the next one.
	var flat: Array[Array] = []
	var bent: Array[Array] = []
	_enqueue_joins(group[0], flat, bent)
	var next_bent: int = 0
	while not flat.is_empty() or next_bent < bent.size():
		var step: Array
		if flat.is_empty():
			step = bent[next_bent]
			next_bent += 1
		else:
			step = flat.pop_back()
		var join: Vector3i = step[1]
		if result.has(join.x):
			continue
		var points: PackedVector2Array = result[step[0]]
		var other: PackedVector2Array = _flat[join.x]
		var from: Vector2 = points[(join.y + 1) % points.size()]
		var to: Vector2 = points[join.y]
		var other_from: Vector2 = other[join.z]
		var other_to: Vector2 = other[(join.z + 1) % other.size()]
		var turn := Transform2D((other_to - other_from).angle_to(to - from), Vector2.ZERO)
		turn.origin = from - turn * other_from
		result[join.x] = turn * other
		_enqueue_joins(join.x, flat, bent)
	var angle: float = _straightening_angle(result.values())
	for fi: int in result:
		result[fi] = Transform2D(angle, Vector2.ZERO) * (result[fi] as PackedVector2Array)
	return result


func _enqueue_joins(fi: int, flat: Array[Array], bent: Array[Array]) -> void:
	for join: Vector3i in _joins[fi]:
		(flat if _is_flat(fi, join.x) else bent).append([fi, join])


## Whether any two of [param outlines] lie on each other, like the turns of a spiral.
static func _overlaps(outlines: Array) -> bool:
	var boxes: Array[Array] = []
	for points: PackedVector2Array in outlines:
		var box := Rect2(points[0], Vector2.ZERO)
		for point: Vector2 in points:
			box = box.expand(point)
		boxes.append([box.position.x, box, points])
	boxes.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i: int in boxes.size():
		var box: Rect2 = boxes[i][1]
		for j: int in range(i + 1, boxes.size()):
			if boxes[j][0] >= box.end.x:
				break
			var common: Rect2 = box.intersection(boxes[j][1])
			var least: float = minf(box.get_area(), boxes[j][1].get_area()) * _SAME_LENGTH
			if common.get_area() <= least:
				continue
			var area: float = 0.0
			for part: PackedVector2Array in Geometry2D.intersect_polygons(
					boxes[i][2], boxes[j][2]):
				area += absf(_area_of(part))
			if area > least:
				return true
	return false


static func _area_of(points: PackedVector2Array) -> float:
	var area: float = 0.0
	for i: int in points.size():
		area += points[i - 1].cross(points[i]) * 0.5
	return area


## Lay four-sided faces out in rows and columns, which get the average size of the faces in
## them.  Empty if the faces do not form such rows.
func _as_grid(group: Array[int]) -> Dictionary:
	var cells: Dictionary = _find_cells(group)
	# Sum and number of the lengths across each column and down each row.
	var lengths: Array[Dictionary] = [{}, {}]
	for fi: int in cells:
		for i: int in 4:
			var a: Vector2i = cells[fi][i]
			var b: Vector2i = cells[fi][(i + 1) % 4]
			var axis: int = 0 if a.x != b.x else 1
			var at: int = mini(a[axis], b[axis])
			lengths[axis][at] = lengths[axis].get(at, Vector2.ZERO) + Vector2(
					_flat[fi][i].distance_to(_flat[fi][(i + 1) % 4]), 1.0)
	# Where each line between them is.
	var lines: Array[Dictionary] = [{}, {}]
	for axis: int in 2:
		var at: float = 0.0
		var numbers: Array = lengths[axis].keys()
		numbers.sort()
		for number: int in numbers:
			lines[axis][number] = at
			at += lengths[axis][number].x / lengths[axis][number].y
			lines[axis][number + 1] = at
	var result: Dictionary = {}
	for fi: int in cells:
		var points := PackedVector2Array()
		for corner: Vector2i in cells[fi]:
			points.append(Vector2(lines[0][corner.x], lines[1][corner.y]))
		result[fi] = points
	return result


## Number the corners of the faces by column and row, as face → [Array] of [Vector2i].
func _find_cells(group: Array[int]) -> Dictionary:
	for fi: int in group:
		if not _is_four_sided(_flat[fi]):
			return {}
	var first: Array[Vector2i] = []
	var square: PackedVector2Array = _square_up(_flat[group[0]])
	for point: Vector2 in square:
		var middle: Vector2 = (square[0] + square[2]) * 0.5
		first.append(Vector2i(int(point.x > middle.x), int(point.y > middle.y)))
	var cells: Dictionary = {group[0]: first}
	var taken: Dictionary = {_cell_of(first): true}

	# First the whole row of the first face, then up and down from there, so that a closed
	# shape is cut open along a straight line.
	var across: Array[int] = [group[0]]
	var down: Array[int] = [group[0]]
	var is_first_row: bool = true
	while not (across.is_empty() and down.is_empty()):
		is_first_row = is_first_row and not across.is_empty()
		var axis: int = 0 if is_first_row or down.is_empty() else 1
		var fi: int = (across if axis == 0 else down).pop_front()
		var corners: Array[Vector2i] = cells[fi]
		for join: Vector3i in _joins[fi]:
			var step: Vector2i = corners[join.y] - corners[join.y - 1]
			if step[axis] == 0 or cells.has(join.x):
				continue
			var other: Array[Vector2i] = [Vector2i(), Vector2i(), Vector2i(), Vector2i()]
			var end: Vector2i = corners[(join.y + 1) % 4]
			other[join.z] = end
			other[(join.z + 1) % 4] = corners[join.y]
			other[(join.z + 2) % 4] = corners[join.y] + step
			other[(join.z + 3) % 4] = end + step
			if taken.has(_cell_of(other)):
				return {}
			taken[_cell_of(other)] = true
			cells[join.x] = other
			across.append(join.x)
			down.append(join.x)
	return cells


static func _cell_of(corners: Array[Vector2i]) -> Vector2i:
	return corners[0].min(corners[2])


## Whether all faces in [param shape] still have their own proportions.
func _keeps_shape(shape: Dictionary) -> bool:
	for fi: int in shape:
		var points: PackedVector2Array = _flat[fi]
		for i: int in 4:
			for next: int in [(i + 1) % 4, (i + 2) % 4]:
				var length: float = points[i].distance_to(points[next])
				if absf(shape[fi][i].distance_to(shape[fi][next]) - length) \
						> length * _SAME_LENGTH:
					return false
	return not shape.is_empty()


static func _fills_rectangle(shape: Dictionary) -> bool:
	var area: float = 0.0
	var all := Rect2(shape.values()[0][0], Vector2.ZERO)
	for points: PackedVector2Array in shape.values():
		area += _area_of(points)
		for point: Vector2 in points:
			all = all.expand(point)
	return absf(area) > all.get_area() * (1.0 - _SAME_LENGTH)


# ---------------------------------------------------------------------------
# Single faces
# ---------------------------------------------------------------------------

## The corners of face [param fi] laid flat, upright as seen from in front, and turned so
## the edge that is closest to level or plumb is exactly so.
func _flatten(fi: int, basis: Basis) -> PackedVector2Array:
	var upright: Array[Vector3] = TextureAxes.upright_directions(_normals[fi])
	var points := PackedVector2Array()
	for vi: int in _mesh.faces[fi].vertex_indices:
		var point: Vector3 = basis * _mesh.vertices[vi]
		points.append(Vector2(point.dot(upright[0]), point.dot(upright[1])))
	return Transform2D(_straightening_angle([points]), Vector2.ZERO) * points


## How far to turn [param outlines] so that the edge that is closest to level or plumb is
## exactly so.
static func _straightening_angle(outlines: Array) -> float:
	var straightest: float = 0.0
	var angle: float = 0.0
	for points: PackedVector2Array in outlines:
		for i: int in points.size():
			var edge: Vector2 = points[i].direction_to(points[(i + 1) % points.size()])
			var axis: int = edge.abs().max_axis_index()
			if absf(edge[axis]) <= straightest:
				continue
			straightest = absf(edge[axis])
			var target := Vector2.ZERO
			target[axis] = signf(edge[axis])
			angle = edge.angle_to(target)
	return angle


## Whether [param points] has four corners, none of them a dent or straight.
static func _is_four_sided(points: PackedVector2Array) -> bool:
	if points.size() != 4:
		return false
	var turns: Array[float] = []
	for i: int in 4:
		var before: Vector2 = points[i - 1].direction_to(points[i])
		turns.append(before.cross(points[i].direction_to(points[(i + 1) % 4])))
	return turns.min() >= _MIN_CORNER or turns.max() <= -_MIN_CORNER


## Turn a four-sided shape into a rectangle with sides of the same average length.  Other
## shapes, and ones with a dent or a straight corner, are returned as they are.
static func _square_up(points: PackedVector2Array) -> PackedVector2Array:
	if not _is_four_sided(points):
		return points

	var first: Vector2 = points[1] - points[0] + points[2] - points[3]
	var second: Vector2 = points[2] - points[1] + points[3] - points[0]
	var first_length: float = (points[0].distance_to(points[1])
			+ points[3].distance_to(points[2])) * 0.5
	var second_length: float = (points[1].distance_to(points[2])
			+ points[0].distance_to(points[3])) * 0.5
	var is_first_level: bool = absf(first.x * second.y) >= absf(first.y * second.x)
	if is_first_level:
		first = Vector2(signf(first.x) * first_length, 0.0)
		second = Vector2(0.0, signf(second.y) * second_length)
	else:
		first = Vector2(0.0, signf(first.y) * first_length)
		second = Vector2(signf(second.x) * second_length, 0.0)
	return PackedVector2Array([Vector2.ZERO, first, first + second, second])

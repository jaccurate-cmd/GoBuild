## The grid of a displaced face: how it is numbered, spread over the face, and carried over when
## the face is divided, joined or turned.
##
## A displaced face stays what it is.  It is only drawn as a finer grid, whose points are moved by
## [member GoBuildFace.displacement_offsets].  As in s&box's Hammer, the grid has one patch per
## corner of the face: from the corner to the middles of the two sides beside it and to the center.
## Each patch has [method steps] rows of [code]steps + 1[/code] points; its last row is the last
## column of the patch before.  The last point of all is the center.
@tool
class_name GoBuildDisplacement
extends RefCounted

const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")

## Level 5 divides each side of a face into 32.
const MAX_LEVEL: int = 5

## Faces that lean further from the one they are made of than this do not take over its shape.
const _MIN_FACING: float = 0.5
## How far outside of a patch a point still counts as on it, for rounding.
const _EDGE_ROOM: float = 1e-4

## Tables that are the same for all grids of a size, by [code]Vector2i(sides, level)[/code].
static var _triangles: Dictionary = {}
static var _borders: Dictionary = {}
static var _neighbours: Dictionary = {}


# ---------------------------------------------------------------------------
# The grid
# ---------------------------------------------------------------------------

## Into how many steps half a side is divided.
static func steps(level: int) -> int:
	return 1 << (level - 1)


static func count_points(sides: int, level: int) -> int:
	return sides * steps(level) * (steps(level) + 1) + 1


## The number of the point at [param x] towards the next corner and [param y] towards the one
## before, in the patch of corner [param patch].
static func point_index(sides: int, level: int, patch: int, x: int, y: int) -> int:
	var size: int = steps(level)
	if y == size:
		if x == size:
			return count_points(sides, level) - 1
		patch = (patch - 1 + sides) % sides
		y = x
		x = size
	return (patch * size + y) * (size + 1) + x


## The corners of each cell of the grid, four at a time and counter-clockwise from outside.
static func cells(sides: int, level: int) -> PackedInt32Array:
	var result := PackedInt32Array()
	for patch: int in sides:
		for y: int in steps(level):
			for x: int in steps(level):
				for at: Vector2i in [Vector2i(x, y), Vector2i(x + 1, y),
						Vector2i(x + 1, y + 1), Vector2i(x, y + 1)]:
					result.append(point_index(sides, level, patch, at.x, at.y))
	return result


## The triangles of the grid, clockwise from outside as Godot draws them.  Each two make a cell.
static func triangles(sides: int, level: int) -> PackedInt32Array:
	var key := Vector2i(sides, level)
	if not _triangles.has(key):
		var all: PackedInt32Array = cells(sides, level)
		var result := PackedInt32Array()
		for i: int in range(0, all.size(), 4):
			for k: int in [0, 2, 1, 0, 3, 2]:
				result.append(all[i + k])
		_triangles[key] = result
	return _triangles[key]


## The points along each side of the face, from its corner to the next, both included.
static func borders(sides: int, level: int) -> Array[PackedInt32Array]:
	var key := Vector2i(sides, level)
	if not _borders.has(key):
		var size: int = steps(level)
		var result: Array[PackedInt32Array] = []
		for side: int in sides:
			var line := PackedInt32Array()
			for i: int in size + 1:
				line.append(point_index(sides, level, side, i, 0))
			for i: int in range(size - 1, -1, -1):
				line.append(point_index(sides, level, (side + 1) % sides, 0, i))
			result.append(line)
		_borders[key] = result
	return _borders[key]


## By point: the points that a line of the grid leads to.
static func neighbours(sides: int, level: int) -> Array[PackedInt32Array]:
	var key := Vector2i(sides, level)
	if not _neighbours.has(key):
		var around: Array[Dictionary] = []
		for _i: int in count_points(sides, level):
			around.append({})
		var all: PackedInt32Array = cells(sides, level)
		for i: int in range(0, all.size(), 4):
			for k: int in 4:
				var a: int = all[i + k]
				var b: int = all[i + (k + 1) % 4]
				around[a][b] = true
				around[b][a] = true
		var result: Array[PackedInt32Array] = []
		for points: Dictionary in around:
			result.append(PackedInt32Array(points.keys()))
		_neighbours[key] = result
	return _neighbours[key]


## Spread [param corners], one value per corner of the face, evenly over its grid.  They can be
## anything with a [code]lerp[/code] method.
static func spread(corners: Array, level: int) -> Array:
	var sides: int = corners.size()
	var center: Variant = corners[0]
	for i: int in range(1, sides):
		center = center.lerp(corners[i], 1.0 / (i + 1))
	var size: int = steps(level)
	var result: Array = []
	var left: Variant = corners[-1].lerp(corners[0], 0.5)
	for i: int in sides:
		var right: Variant = corners[i].lerp(corners[(i + 1) % sides], 0.5)
		for y: int in size:
			var from: Variant = corners[i].lerp(left, float(y) / size)
			var to: Variant = right.lerp(center, float(y) / size)
			for x: int in size + 1:
				result.append(from.lerp(to, float(x) / size))
		left = right
	result.append(center)
	return result


# ---------------------------------------------------------------------------
# Faces
# ---------------------------------------------------------------------------

## The outward normal of a face with [param corners].
static func normal_of(corners: PackedVector3Array) -> Vector3:
	var sum := Vector3.ZERO
	for i: int in range(1, corners.size() - 1):
		sum += (corners[i] - corners[0]).cross(corners[i + 1] - corners[0])
	return sum.normalized() if sum.length_squared() > 1e-16 else Vector3.UP


## The directions that [member GoBuildFace.displacement_offsets] are in: along the first side of a
## face with [param corners], along its normal, and across.  So its shape turns along with it.
static func frame_of(corners: PackedVector3Array) -> Basis:
	var normal: Vector3 = normal_of(corners)
	var along := Vector3.ZERO
	for i: int in corners.size():
		along = corners[(i + 1) % corners.size()] - corners[i]
		along -= normal * normal.dot(along)
		if along.length_squared() > 1e-12:
			break
	if along.length_squared() <= 1e-12:
		along = normal.cross(Vector3.RIGHT if absf(normal.x) < 0.9 else Vector3.UP)
	along = along.normalized()
	return Basis(along, normal, along.cross(normal))


## Whether a face with [param corners] can be displaced.  The patches of hollow faces overlap.
static func can_displace(corners: PackedVector3Array) -> bool:
	var normal: Vector3 = normal_of(corners)
	var count: int = corners.size()
	for i: int in count:
		var before: Vector3 = corners[i] - corners[i - 1]
		var after: Vector3 = corners[(i + 1) % count] - corners[i]
		if before.cross(after).dot(normal) < -1e-4 * before.length() * after.length():
			return false
	return count >= 3


# ---------------------------------------------------------------------------
# Carrying shapes over
# ---------------------------------------------------------------------------

## The shape of [param face] as [member GoBuildFace.displacement_sources], which do not depend on
## its corners.
static func sources_of(face: GoBuildFace) -> Array[Array]:
	if face.displacement_level == 0 or not face.displacement_sources.is_empty():
		return face.displacement_sources
	if face.displacement_cage.is_empty():
		return []
	var moved: PackedVector3Array = face.displacement_offsets
	if not moved.is_empty():
		moved = Transform3D(frame_of(face.displacement_cage), Vector3.ZERO) * moved
	return [[face.displacement_cage, face.displacement_level, moved]]


## Let [param face] take its shape anew from where it is now, once its corners are what they will
## be.  Call this before changing which corners it has or their order.
static func hold(face: GoBuildFace) -> void:
	face.displacement_sources = sources_of(face)
	if not face.displacement_sources.is_empty():
		face.displacement_offsets = PackedVector3Array()


## Move the held shape of [param face] along with its corners.
static func transform(face: GoBuildFace, by: Transform3D) -> void:
	hold(face)
	var moved: Array[Array] = []
	for source: Array in face.displacement_sources:
		moved.append([by * (source[0] as PackedVector3Array), source[1],
				Transform3D(by.basis, Vector3.ZERO) * (source[2] as PackedVector3Array)])
	face.displacement_sources = moved


## Bring the displacement of [param face] in line with its [param corners] after an operation.
## One that has as many corners as before was only moved, and keeps its shape.  Others look up
## their shape in the faces that they were made of.
static func settle(face: GoBuildFace, corners: PackedVector3Array) -> void:
	var known: int = face.displacement_cage.size()
	if face.displacement_sources.is_empty() and known != 0 and known != corners.size():
		hold(face)
	var sources: Array[Array] = face.displacement_sources
	face.displacement_sources = []
	face.displacement_cage = corners
	if sources.is_empty():
		return

	var normal: Vector3 = normal_of(corners)
	var patches: Array[Array] = []
	for source: Array in sources:
		if absf(normal_of(source[0]).dot(normal)) > _MIN_FACING:
			patches.append(_patches_of(source))
	var points: Array = spread(Array(corners), face.displacement_level)
	var offsets := PackedVector3Array()
	offsets.resize(points.size())
	var is_moved: bool = false
	var is_on: bool = false
	for i: int in points.size():
		is_on = false   # So in the end this is about the center.
		for k: int in patches.size():
			var found: Vector3 = _sample(patches[k], points[i])
			if found.is_finite():
				offsets[i] = found
				is_on = true
				is_moved = is_moved or found != Vector3.ZERO
				break
	if not is_on:   # Beside the faces, or on their edges at most.
		face.displacement_level = 0
	elif is_moved:
		face.displacement_offsets = \
				Transform3D(frame_of(corners).transposed(), Vector3.ZERO) * offsets


## The patches of [param source], each with its corner, its two sides, how much it is bent, the
## normal, its number, and the source.
static func _patches_of(source: Array) -> Array[Array]:
	var corners: PackedVector3Array = source[0]
	var center := Vector3.ZERO
	for corner: Vector3 in corners:
		center += corner / corners.size()
	var normal: Vector3 = normal_of(corners)
	var result: Array[Array] = []
	for i: int in corners.size():
		var along: Vector3 = (corners[(i + 1) % corners.size()] - corners[i]) * 0.5
		var up: Vector3 = (corners[i - 1] - corners[i]) * 0.5
		result.append([corners[i], along, up, center - corners[i] - along - up, normal, i, source])
	return result


## The offset at [param point], seen along the normal of the face that [param patches] are of.
## [constant Vector3.INF] beside the face.
static func _sample(patches: Array[Array], point: Vector3) -> Vector3:
	for patch: Array in patches:
		var at: Vector2 = _place_in(patch, point)
		if not at.is_finite():
			continue
		var offsets: PackedVector3Array = patch[6][2]
		if offsets.is_empty():
			return Vector3.ZERO
		var sides: int = (patch[6][0] as PackedVector3Array).size()
		var level: int = patch[6][1]
		at *= steps(level)
		var cell: Vector2i = Vector2i(at).mini(steps(level) - 1)
		var part: Vector2 = at - Vector2(cell)
		var value: Callable = func(x: int, y: int) -> Vector3:
				return offsets[point_index(sides, level, patch[5], cell.x + x, cell.y + y)]
		var low: Vector3 = value.call(0, 0).lerp(value.call(1, 0), part.x)
		var high: Vector3 = value.call(0, 1).lerp(value.call(1, 1), part.x)
		return low.lerp(high, part.y)
	return Vector3.INF


## Where [param point] is in [param patch], from 0 to 1 both ways, or [constant Vector2.INF].
static func _place_in(patch: Array, point: Vector3) -> Vector2:
	var along: Vector3 = patch[1]
	var up: Vector3 = patch[2]
	var bend: Vector3 = patch[3]
	var normal: Vector3 = patch[4]
	var target: Vector3 = point - patch[0]
	target -= normal * normal.dot(target)
	# A patch with square corners takes one step, and others a few.
	var at := Vector2(0.5, 0.5)
	for _step: int in 12:
		var error: Vector3 = target - along * at.x - up * at.y - bend * at.x * at.y
		error -= normal * normal.dot(error)
		var by_x: Vector3 = along + bend * at.y
		var by_y: Vector3 = up + bend * at.x
		var size: float = by_x.cross(by_y).dot(normal)
		if error.length_squared() < 1e-12 * (along.length_squared() + up.length_squared()):
			var is_on: bool = at.x > -_EDGE_ROOM and at.x < 1.0 + _EDGE_ROOM \
					and at.y > -_EDGE_ROOM and at.y < 1.0 + _EDGE_ROOM
			return at.clamp(Vector2.ZERO, Vector2.ONE) if is_on else Vector2.INF
		if absf(size) < 1e-12:
			break
		at += Vector2(error.cross(by_y).dot(normal), by_x.cross(error).dot(normal)) / size
	return Vector2.INF

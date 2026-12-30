## Sculpting for [GoBuildMesh]: move the points of displaced faces with a brush, see
## [DisplaceOperation].
##
## Modelled on the Displacement Tool in s&box's Hammer.
@tool
class_name SculptOperation
extends RefCounted

enum Mode { RAISE, LOWER, SMOOTH, FLATTEN, FILL, SCRAPE, PINCH, SPREAD, MOVE }

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _GRID_SCRIPT := preload("res://addons/go_build/mesh/go_build_displacement.gd")
const _DISPLACED_SCRIPT := preload("res://addons/go_build/mesh/go_build_displaced_faces.gd")

## How far one dab at full strength moves the surface, as a part of the size of the brush.
const _HEIGHT: float = 0.1
## Faces nearer than this to a right angle with the one under the brush count as turned away.
const _MIN_FACING: float = 0.001


## One touch of the brush.  All of it is in mesh space.
class Dab:
	extends RefCounted

	var mode: Mode = Mode.RAISE
	var center: Vector3
	var radius: float = 1.0
	## How much of the radius works at full strength, from 0 to 1.
	var hardness: float = 0.5
	var strength: float = 0.5
	## Which way to raise, or zero for the way that the surface under the brush faces.
	var direction := Vector3.ZERO
	## What to flatten to.
	var plane := Plane()
	## How far to move, for [constant Mode.MOVE].
	var move := Vector3.ZERO
	## Unless this is zero, faces that are turned away from it are left alone.
	var facing := Vector3.ZERO
	## The only faces to change, as a set, or empty for all.
	var limit: Dictionary = {}

	## How much the brush does at [param point], from 0 to 1.
	func amount_at(point: Vector3) -> float:
		var distance: float = point.distance_to(center) / radius
		if distance >= 1.0:
			return 0.0
		return 1.0 if distance <= hardness else inverse_lerp(1.0, hardness, distance)


## Change [param mesh] by [param dab].  Returns whether that moved anything.
static func apply(mesh: GoBuildMesh, dab: Dab) -> bool:
	var displaced: GoBuildDisplacedFaces = mesh.get_displaced()
	var touched: Dictionary = _touched_by(mesh, dab)
	var direction: Vector3 = dab.direction
	if direction.is_zero_approx():
		direction = _normal_of(displaced, touched)

	var is_changed: bool = false
	for fi: int in touched:
		var of: GoBuildDisplacedFaces.Surface = displaced.surface(fi)
		# From how it is drawn, where it already meets the faces beside it.
		var offsets := PackedVector3Array()
		offsets.resize(of.points.size())
		for i: int in offsets.size():
			offsets[i] = of.points[i] - of.flat[i]
		var result: PackedVector3Array = offsets.duplicate()
		var is_moved: bool = false
		for i: int in touched[fi]:
			if of.pinned.has(i):
				continue
			var by: Vector3 = _smoothing(of, offsets, i) * dab.strength * touched[fi][i] \
					if dab.mode == Mode.SMOOTH else _step(
							dab, direction, of.points[i], touched[fi][i])
			if by != Vector3.ZERO:
				result[i] += by
				is_moved = true
		if is_moved:
			mesh.faces[fi].displacement_offsets = \
					Transform3D(of.frame.transposed(), Vector3.ZERO) * result
			is_changed = true
	return is_changed


## The way that the surface under [param dab] faces, on average.
static func normal_at(mesh: GoBuildMesh, dab: Dab) -> Vector3:
	return _normal_of(mesh.get_displaced(), _touched_by(mesh, dab))


static func _normal_of(displaced: GoBuildDisplacedFaces, touched: Dictionary) -> Vector3:
	var sum := Vector3.ZERO
	for fi: int in touched:
		var of: GoBuildDisplacedFaces.Surface = displaced.surface(fi)
		for i: int in touched[fi]:
			sum += of.normals[i] * touched[fi][i]
	return sum.normalized() if sum.length_squared() > 1e-8 else Vector3.UP


## By face: its points in [param dab], each with how much that does there.
static func _touched_by(mesh: GoBuildMesh, dab: Dab) -> Dictionary:
	var displaced: GoBuildDisplacedFaces = mesh.get_displaced()
	var touched: Dictionary = {}
	for fi: int in displaced.indices():
		var of: GoBuildDisplacedFaces.Surface = displaced.surface(fi)
		if mesh.faces[fi].hidden or not (dab.limit.is_empty() or dab.limit.has(fi)) \
				or not of.bounds.grow(dab.radius).has_point(dab.center) \
				or not dab.facing.is_zero_approx() and dab.facing.dot(of.normal) <= _MIN_FACING:
			continue
		var amounts: Dictionary = {}
		for i: int in of.points.size():
			var amount: float = dab.amount_at(of.points[i])
			if amount > 0.0:
				amounts[i] = amount
		if not amounts.is_empty():
			touched[fi] = amounts
	return touched


## How far point [param index] is from the middle of those around it, going by the offsets.  So
## the face itself keeps its shape and its size.
static func _smoothing(
		of: GoBuildDisplacedFaces.Surface, offsets: PackedVector3Array, index: int) -> Vector3:
	var around: PackedInt32Array = GoBuildDisplacement.neighbours(of.sides, of.level)[index]
	var sum := Vector3.ZERO
	for other: int in around:
		sum += offsets[other]
	return sum / around.size() - offsets[index]


static func _step(dab: Dab, direction: Vector3, point: Vector3, amount: float) -> Vector3:
	var height: float = _HEIGHT * dab.radius * dab.strength * amount
	match dab.mode:
		Mode.RAISE:
			return direction * height
		Mode.LOWER:
			return -direction * height
		Mode.MOVE:
			return dab.move * amount
		Mode.PINCH, Mode.SPREAD:
			var way: Vector3 = (dab.center - point).limit_length(height)
			return way if dab.mode == Mode.PINCH else -way
	var above: float = dab.plane.distance_to(point)
	if dab.mode == Mode.FILL and above > 0.0 or dab.mode == Mode.SCRAPE and above < 0.0:
		return Vector3.ZERO
	return -dab.plane.normal * above * dab.strength * amount

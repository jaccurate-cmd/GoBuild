## Gives each face the part of its material's texture sheet that suits its size best.
##
## The parts are marked in a [GoBuildHotspotLayout], which is kept on the material as
## metadata.  Modelled on the hotspot tool in s&box's Hammer.
@tool
class_name HotspotMapping
extends RefCounted

## Combined as flags.
enum Option {
	TILE     = 1, ## Repeat parts that allow it along the face instead of stretching them.
	CONFORM  = 2, ## Bend the texture on uneven four-sided faces, so it fills their corners.
	MIRROR_U = 4, ## Mirror half of the faces, at random, across the texture's width.
	MIRROR_V = 8, ## The same down the texture's height.
}

# Self-preloads — dependency order.
const _FACE_SCRIPT   := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT   := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _AXES_SCRIPT   := preload("res://addons/go_build/uv/texture_axes.gd")
const _LAYOUT_SCRIPT := preload("res://addons/go_build/uv/go_build_hotspot_layout.gd")
const _ASSIGN_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/material_assign_operation.gd")

## Name of the metadata on a material that holds its layout.
const LAYOUT_META: StringName = &"go_build_hotspots"

## Faces narrower than this, in metres, are left alone.
const _MIN_SIZE: float = 1e-5
## Sine of the angle below which a corner counts as straight.
const _MIN_CORNER: float = 0.1


## The layout of [param material]'s texture, or [code]null[/code].
static func layout_of(material: Material) -> GoBuildHotspotLayout:
	if material == null or not material.has_meta(LAYOUT_META):
		return null
	return material.get_meta(LAYOUT_META) as GoBuildHotspotLayout


## The faces among [param face_indices] whose material has a layout with parts.
static func faces_with_layout(mesh: GoBuildMesh, face_indices: Array[int]) -> Array[int]:
	return face_indices.filter(func(fi: int) -> bool:
		var layout: GoBuildHotspotLayout = layout_of(
				MaterialAssignOperation.material_of(mesh, fi))
		return layout != null and not layout.parts.is_empty())


## Place each of [param face_indices] on the part that suits it.  Doing it again moves on
## to the next part that suits a face equally well.
##
## [param transform] is the node's global transform, [param options] are [enum Option]
## flags, and [param random_seed] decides what is left to chance.
static func apply(
		mesh: GoBuildMesh, face_indices: Array[int], transform: Transform3D,
		options: int, random_seed: int) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = random_seed
	for fi: int in faces_with_layout(mesh, face_indices):
		_place(mesh, fi, transform, options, random)


static func _place(
		mesh: GoBuildMesh, fi: int, transform: Transform3D,
		options: int, random: RandomNumberGenerator) -> void:
	var face: GoBuildFace = mesh.faces[fi]
	var layout: GoBuildHotspotLayout = layout_of(MaterialAssignOperation.material_of(mesh, fi))
	var points: PackedVector2Array = _flatten(mesh, face, transform)
	if options & Option.CONFORM:
		points = _square_up(points)
	var bounds: Rect2 = _bounds(points)
	if not (bounds.size.x > _MIN_SIZE and bounds.size.y > _MIN_SIZE):
		return
	var part: Dictionary = layout.find_part(
			bounds.size, _bounds(PackedVector2Array(face.uvs)), options & Option.TILE)
	if part.is_empty():
		return
	if part.turned:
		for i: int in points.size():
			points[i] = points[i].orthogonal()
		bounds = _bounds(points)

	var origin: Vector2 = part.uv.position
	var scale: Vector2 = part.uv.size / bounds.size
	var along: int = part.tile_axis
	if along != -1:
		var sheet: Vector2 = layout.sheet_size
		scale[along] = scale[1 - along] * sheet[1 - along] / sheet[along]
		origin[along] = random.randf()
	for axis: int in 2:
		if options & [Option.MIRROR_U, Option.MIRROR_V][axis] and random.randf() < 0.5:
			origin[axis] += bounds.size[axis] * scale[axis]
			scale[axis] = -scale[axis]

	var uvs: Array[Vector2] = []
	for point: Vector2 in points:
		uvs.append(origin + (point - bounds.position) * scale)
	face.uvs = uvs
	face.uv_projection_mode = GoBuildFace.UvMode.CUSTOM


## The corners of [param face] laid flat, in metres, upright as seen from in front, and
## turned so the edge that is closest to level or plumb is exactly so.
static func _flatten(
		mesh: GoBuildMesh, face: GoBuildFace, transform: Transform3D) -> PackedVector2Array:
	var upright: Array[Vector3] = TextureAxes.upright_directions(
			TextureAxes.world_normal(mesh, face, transform))
	var points := PackedVector2Array()
	for vi: int in face.vertex_indices:
		var point: Vector3 = transform.basis * mesh.vertices[vi]
		points.append(Vector2(point.dot(upright[0]), point.dot(upright[1])))

	var straightest: float = 0.0
	var angle: float = 0.0
	for i: int in points.size():
		var edge: Vector2 = points[i].direction_to(points[(i + 1) % points.size()])
		var axis: int = edge.abs().max_axis_index()
		if absf(edge[axis]) <= straightest:
			continue
		straightest = absf(edge[axis])
		var target := Vector2.ZERO
		target[axis] = signf(edge[axis])
		angle = edge.angle_to(target)
	for i: int in points.size():
		points[i] = points[i].rotated(angle)
	return points


## Turn a four-sided shape into a rectangle with sides of the same average length.  Other
## shapes, and ones with a dent or a straight corner, are returned as they are.
static func _square_up(points: PackedVector2Array) -> PackedVector2Array:
	if points.size() != 4:
		return points
	var turns: Array[float] = []
	for i: int in 4:
		var before: Vector2 = points[i - 1].direction_to(points[i])
		turns.append(before.cross(points[i].direction_to(points[(i + 1) % 4])))
	if turns.min() < _MIN_CORNER and turns.max() > -_MIN_CORNER:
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


static func _bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var result := Rect2(points[0], Vector2.ZERO)
	for point: Vector2 in points:
		result = result.expand(point)
	return result

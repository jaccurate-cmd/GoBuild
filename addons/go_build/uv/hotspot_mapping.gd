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
	CONNECT  = 16, ## Give faces that are smoothly joined one part together.
}

# Self-preloads — dependency order.
const _FACE_SCRIPT   := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT   := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FLAT_SCRIPT   := preload("res://addons/go_build/uv/face_flattener.gd")
const _LAYOUT_SCRIPT := preload("res://addons/go_build/uv/go_build_hotspot_layout.gd")
const _ASSIGN_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/material_assign_operation.gd")

## Name of the metadata on a material that holds its layout.
const LAYOUT_META: StringName = &"go_build_hotspots"

## Faces narrower than this, in metres, are left alone.
const _MIN_SIZE: float = 1e-5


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


## Place each of [param face_indices], or each group of them with [constant Option.CONNECT],
## on the part that suits it.  Doing it again moves on to the next part that suits it
## equally well.
##
## [param transform] is the node's global transform, [param options] are [enum Option]
## flags, and [param random_seed] decides what is left to chance.
static func apply(
		mesh: GoBuildMesh, face_indices: Array[int], transform: Transform3D,
		options: int, random_seed: int) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = random_seed
	var by_material: Dictionary = {}
	for fi: int in faces_with_layout(mesh, face_indices):
		var faces: Array[int] = []
		faces = by_material.get_or_add(MaterialAssignOperation.material_of(mesh, fi), faces)
		faces.append(fi)
	for material: Material in by_material:
		var flattener := FaceFlattener.new(mesh, by_material[material], transform)
		for shape: Dictionary in flattener.flatten(
				options & Option.CONNECT, options & Option.CONFORM):
			_place(mesh, shape, layout_of(material), options, random)


## Place the faces in [param shape], as from [method FaceFlattener.flatten], on one part.
static func _place(
		mesh: GoBuildMesh, shape: Dictionary, layout: GoBuildHotspotLayout,
		options: int, random: RandomNumberGenerator) -> void:
	var points := PackedVector2Array()
	var shown := PackedVector2Array()
	for fi: int in shape:
		points.append_array(shape[fi])
		shown.append_array(PackedVector2Array(mesh.faces[fi].uvs))
	var bounds: Rect2 = _bounds(points)
	if not (bounds.size.x > _MIN_SIZE and bounds.size.y > _MIN_SIZE):
		return
	var part: Dictionary = layout.find_part(
			bounds.size, _bounds(shown), options & Option.TILE)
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

	var next: int = 0
	for fi: int in shape:
		var uvs: Array[Vector2] = []
		for corner: int in shape[fi].size():
			uvs.append(origin + (points[next] - bounds.position) * scale)
			next += 1
		mesh.faces[fi].uvs = uvs
		mesh.faces[fi].uv_projection_mode = GoBuildFace.UvMode.CUSTOM


static func _bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var result := Rect2(points[0], Vector2.ZERO)
	for point: Vector2 in points:
		result = result.expand(point)
	return result

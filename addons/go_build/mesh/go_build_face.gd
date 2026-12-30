## A single polygon face in a [GoBuildMesh].
##
## Stores vertex indices (referencing [member GoBuildMesh.vertices]),
## per-vertex UV channels, a material slot index, and a smooth group ID.
@tool
class_name GoBuildFace
extends Resource

## Which UV projection mode was last manually applied to this face.
##
## [constant NONE] means the face defers to the global Auto UV mode on
## [GoBuildMeshInstance].  Any other value means the user explicitly applied a
## projection to this face via the panel or right-click menu, and the global
## auto-mode will leave it untouched.
enum UvMode {
	NONE        = 0, ## No manual projection applied; respects global auto_uv_mode.
	PLANAR      = 1, ## Planar (dominant-axis) projection was manually applied.
	BOX         = 2, ## World-space box projection was manually applied.
	CYLINDRICAL = 3, ## Cylindrical projection around the Y axis was manually applied.
	SPHERICAL   = 4, ## Spherical (latitude/longitude) projection was manually applied.
	CUSTOM      = 5, ## UVs were edited by hand or imported; never re-projected.
	AXES        = 6, ## Projected along the face's own texture axes; see [TextureAxes].
}

# Self-preload — dependency order.
const _DISPLACEMENT_SCRIPT := preload("res://addons/go_build/mesh/go_build_displacement.gd")

## Indices into [member GoBuildMesh.vertices]. Minimum 3 (triangle), typically 4 (quad).
@export var vertex_indices: Array[int] = []

## Per-vertex UV0 coordinates. Must have the same count as [member vertex_indices].
@export var uvs: Array[Vector2] = []

## Per-vertex lightmap UV coordinates (UV1). May be empty; defaults to Vector2.ZERO on bake.
@export var uv2s: Array[Vector2] = []

## Index into the material slot array of the parent [GoBuildMesh]. 0 = default material.
@export var material_index: int = 0

## Smooth group ID.
## [code]0[/code] = flat shading (face normal used for every vertex).
## [code]> 0[/code] = normals are averaged with all faces sharing the same vertex and group.
@export var smooth_group: int = 0

## Records which UV projection mode was manually applied to this face.
## [constant UvMode.NONE] means the face defers to the global auto UV mode.
@export var uv_projection_mode: UvMode = UvMode.NONE

## UV tiling scale applied during the last manual projection.
## [code]1.0[/code] means one texture repeat per mesh unit; [code]2.0[/code] means two repeats.
## Only meaningful when [member uv_projection_mode] is not [constant UvMode.NONE].
@export var uv_scale: float = 1.0

## UV offset applied after the last manual projection (in UV space).
## Shifts the entire face's UVs by this amount without re-projecting.
## Only meaningful when [member uv_projection_mode] is not [constant UvMode.NONE].
@export var uv_offset: Vector2 = Vector2.ZERO

## Seam rotation offset in degrees applied during the last manual cylindrical or
## spherical projection.  Rotates the longitude seam around the Y axis.
## Only meaningful for [constant UvMode.CYLINDRICAL] and [constant UvMode.SPHERICAL].
@export var uv_seam_rotation: float = 0.0

## Texture axes in mesh space, used with [constant UvMode.AXES].  Each points the way
## U or V increases, and its length is the number of texture repeats per unit.
@export var uv_axis_u: Vector3 = Vector3.ZERO
@export var uv_axis_v: Vector3 = Vector3.ZERO

## Faces with different numbers do not stick together where their vertices are in the
## same place; see [member GoBuildMesh.coincident_groups].  Set by [DetachFacesOperation].
@export var part: int = 0

## How finely the face is divided to be displaced, up to [constant GoBuildDisplacement.MAX_LEVEL],
## or 0 if it is not.
@export var displacement_level: int = 0

## How far each point of that grid is moved, in the directions of
## [method GoBuildDisplacement.frame_of].  Empty if none are.
@export var displacement_offsets := PackedVector3Array()

## Where the corners were when [method GoBuildDisplacement.settle] last saw them.
var displacement_cage := PackedVector3Array()

## The faces that this one was made of by an operation, whose shape it is to take over: the
## corners, level and offsets of each, in mesh space.  Only filled until the operation ends.
var displacement_sources: Array[Array] = []

## Left out when drawing and picking, to get at what is behind.  Not exported on
## purpose: it is an editing aid that must never be saved or reach a game.
var hidden: bool = false


## Copy every per-face setting (material, shading, UV projection, displacement, part,
## visibility) from [param src], leaving the per-corner data alone.  Use this whenever an
## operation derives a new face from an existing one, so new per-face fields
## only need adding here.
func copy_settings_from(src: GoBuildFace) -> void:
	copy_look_from(src)
	part = src.part
	hidden = src.hidden
	displacement_level = 0
	displacement_offsets = PackedVector3Array()
	displacement_sources = []
	add_displacement_from(src)


## Take over the displacement of [param src] where this face is on it.  With several, each part
## of this face gets that of the one it is on.
func add_displacement_from(src: GoBuildFace) -> void:
	displacement_level = maxi(displacement_level, src.displacement_level)
	var sources: Array[Array] = displacement_sources.duplicate()   # Others can share it.
	for source: Array in GoBuildDisplacement.sources_of(src):
		if not sources.has(source):
			sources.append(source)
	displacement_sources = sources


func is_displaced() -> bool:
	return displacement_level > 0 and vertex_indices.size() >= 3


## Copy the material, shading and UV projection from [param src].
func copy_look_from(src: GoBuildFace) -> void:
	material_index = src.material_index
	smooth_group = src.smooth_group
	uv_projection_mode = src.uv_projection_mode
	uv_scale = src.uv_scale
	uv_offset = src.uv_offset
	uv_seam_rotation = src.uv_seam_rotation
	uv_axis_u = src.uv_axis_u
	uv_axis_v = src.uv_axis_v


## Return an independent copy of this face, per-corner data included.
func clone() -> GoBuildFace:
	var copy := GoBuildFace.new()
	copy.vertex_indices.assign(vertex_indices)
	copy.uvs.assign(uvs)
	copy.uv2s.assign(uv2s)
	copy.copy_look_from(self)
	copy.part = part
	copy.hidden = hidden
	copy.displacement_level = displacement_level
	copy.displacement_offsets = displacement_offsets
	copy.displacement_cage = displacement_cage
	copy.displacement_sources = displacement_sources.duplicate()
	return copy


## Returns [code]true[/code] if the face has the minimum required data to be valid.
func is_valid() -> bool:
	return vertex_indices.size() >= 3 and uvs.size() == vertex_indices.size()


## Returns the number of triangles produced by fan-triangulation from vertex 0.
func triangle_count() -> int:
	return vertex_indices.size() - 2


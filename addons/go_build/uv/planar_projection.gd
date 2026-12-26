## Auto UV planar projection for GoBuild faces.
##
## Projects each selected face onto the plane implied by its dominant normal
## axis, using 1 mesh unit = 1 texture tile by default. A face spanning 2 units
## across U produces a UV span of 2 and therefore repeats twice.
##
## Coordinates are measured from the mesh origin, not from each face's own corner,
## so a texture runs on unbroken across neighbouring faces and stays put when a
## face is split, extruded or resized.
class_name PlanarProjection
extends RefCounted

# Self-preloads — dependency order:
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _BOX_SCRIPT := preload("res://addons/go_build/uv/box_projection.gd")


## Reproject [param face_indices] onto their dominant axis planes.
##
## [param units_per_tile] is the mesh-space size of one texture repeat.
## A value of 1.0 means a 1 m x 1 m prototype texture repeats once per metre.
##
## [param offset] is added to every UV coordinate after projection, in UV space.
## Use this to shift the entire face's UVs without changing the scale.
##
## [param transform] maps vertices into the space to project in, by default the mesh's
## own.  See [member GoBuildMeshInstance.auto_uv_frame].
static func apply(
		mesh: GoBuildMesh,
		face_indices: Array[int],
		units_per_tile: float = 1.0,
		offset: Vector2 = Vector2.ZERO,
		transform: Transform3D = Transform3D.IDENTITY,
) -> void:
	BoxProjection.apply(mesh, face_indices, units_per_tile, transform, offset)

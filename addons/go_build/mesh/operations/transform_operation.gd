## Transform operation for [GoBuildMesh]: move, turn, scale or reflect the whole mesh.
@tool
class_name TransformOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _DISPLACEMENT_SCRIPT := preload("res://addons/go_build/mesh/go_build_displacement.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")


## Apply [param transform] to every vertex of [param mesh].  Corners keep their UVs.
static func apply(mesh: GoBuildMesh, transform: Transform3D) -> void:
	for vi: int in mesh.vertices.size():
		mesh.vertices[vi] = transform * mesh.vertices[vi]
	for face: GoBuildFace in mesh.faces:
		apply_to_face(face, transform)
	mesh.rebuild_edges()


## Update what [param face] itself stores for a [param transform] of its vertices,
## which are the caller's to move: the texture axes, the displacement, and the winding if the
## transform is a reflection.
static func apply_to_face(face: GoBuildFace, transform: Transform3D) -> void:
	GoBuildDisplacement.transform(face, transform)
	if transform.basis.determinant() < 0.0:
		face.vertex_indices.reverse()
		face.uvs.reverse()
		face.uv2s.reverse()
	if face.uv_projection_mode == GoBuildFace.UvMode.AXES:
		var axes: Basis = transform.basis.inverse().transposed()
		face.uv_axis_u = axes * face.uv_axis_u
		face.uv_axis_v = axes * face.uv_axis_v
		face.uv_offset -= Vector2(
				face.uv_axis_u.dot(transform.origin), face.uv_axis_v.dot(transform.origin))

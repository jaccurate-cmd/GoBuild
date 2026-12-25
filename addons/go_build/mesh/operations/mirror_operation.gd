## Mirror operation for [GoBuildMesh].
##
## [method apply] makes the mesh symmetric: it cuts the mesh along a plane with
## [ClipOperation] and joins a reflection of the front part to it.
## [method make_copy] turns a mesh into the reflection of the whole of itself, for a
## separate node, as the Mirror tool in s&box's Hammer does.
@tool
class_name MirrorOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _DELETE_SCRIPT := preload("res://addons/go_build/mesh/operations/delete_operation.gd")
const _CLIP_SCRIPT := preload("res://addons/go_build/mesh/operations/clip_operation.gd")


## Replace everything behind [param plane], which is in mesh space, with a reflection
## of what is in front.  The two are joined where they meet on the plane.
##
## [param transform] is the node's global transform; the result is symmetric in the
## world even when the node is stretched.
##
## Returns [code]false[/code], leaving the mesh alone, when nothing is in front.
static func apply(
		mesh: GoBuildMesh, plane: Plane,
		transform: Transform3D = Transform3D.IDENTITY) -> bool:
	if not can_apply(mesh, plane):
		return false
	ClipOperation.apply(mesh, plane)
	# Faces lying on the plane would end up inside the joined mesh.
	var sides: Array[int] = ClipOperation.vertex_sides(mesh, plane)
	var inner: Array[int] = []
	for fi: int in mesh.faces.size():
		if mesh.faces[fi].vertex_indices.all(func(vi: int) -> bool: return sides[vi] == 0):
			inner.append(fi)
	DeleteOperation.apply_faces(mesh, inner)
	append_reflection(mesh, plane, transform)
	return true


## Whether [param mesh] has anything in front of [param plane] to mirror.
static func can_apply(mesh: GoBuildMesh, plane: Plane) -> bool:
	return mesh != null and ClipOperation.vertex_sides(mesh, plane).has(1)


## Add a reflection of the whole mesh across [param plane] to it.  Vertices on the
## plane are shared.
static func append_reflection(
		mesh: GoBuildMesh, plane: Plane,
		transform: Transform3D = Transform3D.IDENTITY) -> void:
	var reflection: Transform3D = \
			transform.affine_inverse() * _reflection(transform * plane) * transform
	var twins: Array[int] = []
	var sides: Array[int] = ClipOperation.vertex_sides(mesh, plane)
	for vi: int in sides.size():
		twins.append(vi if sides[vi] == 0
				else mesh.append_vertex_from(vi, reflection * mesh.vertices[vi]))
	for fi: int in mesh.faces.size():
		var face: GoBuildFace = mesh.faces[fi].clone()
		for corner: int in face.vertex_indices.size():
			face.vertex_indices[corner] = twins[face.vertex_indices[corner]]
		_reflect_face(face, reflection)
		mesh.faces.append(face)
	for i: int in mesh.hard_edge_pairs.size():
		var pair: Vector2i = mesh.hard_edge_pairs[i]
		var a: int = twins[pair.x]
		var b: int = twins[pair.y]
		var twin := Vector2i(mini(a, b), maxi(a, b))
		if twin != pair:
			mesh.hard_edge_pairs.append(twin)
	mesh.rebuild_edges()


## Reflect [param mesh] for a node of its own, and return the global transform that
## node needs to be the mirror image, across [param world_plane], of a node at
## [param transform].
##
## The reflection is put in the mesh, because a node with a negative scale would
## cause trouble with physics.
static func make_copy(
		mesh: GoBuildMesh, world_plane: Plane, transform: Transform3D) -> Transform3D:
	# Flipping the axis that points at the plane keeps the node's rotation closest.
	var normal: Vector3 = transform.basis.orthonormalized().inverse() * world_plane.normal
	var flip := Vector3.ONE
	flip[normal.abs().max_axis_index()] = -1.0
	var reflection := Transform3D(Basis.from_scale(flip), Vector3.ZERO)
	for vi: int in mesh.vertices.size():
		mesh.vertices[vi] = reflection * mesh.vertices[vi]
	for face: GoBuildFace in mesh.faces:
		_reflect_face(face, reflection)
	mesh.rebuild_edges()
	return _reflection(world_plane) * transform * reflection


static func _reflection(plane: Plane) -> Transform3D:
	var normal: Vector3 = plane.normal
	return Transform3D(
			Vector3.RIGHT - 2.0 * normal.x * normal,
			Vector3.UP - 2.0 * normal.y * normal,
			Vector3.BACK - 2.0 * normal.z * normal,
			2.0 * plane.d * normal)


## Turn the winding round and carry the texture axes over, so that every corner keeps
## its UV.  The vertices are the caller's to move.
static func _reflect_face(face: GoBuildFace, reflection: Transform3D) -> void:
	face.vertex_indices.reverse()
	face.uvs.reverse()
	face.uv2s.reverse()
	if face.uv_projection_mode == GoBuildFace.UvMode.AXES:
		var axes: Basis = reflection.basis.inverse().transposed()
		face.uv_axis_u = axes * face.uv_axis_u
		face.uv_axis_v = axes * face.uv_axis_v
		face.uv_offset -= Vector2(
				face.uv_axis_u.dot(reflection.origin), face.uv_axis_v.dot(reflection.origin))

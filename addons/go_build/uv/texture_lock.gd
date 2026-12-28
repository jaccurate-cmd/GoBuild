## Keeps the textures of faces on them while they are moved, turned or scaled.
##
## Make one before moving the vertices and [method release] it afterwards.  It holds the faces
## that move with all their corners.  Those that only move in part keep their projection, so
## that their textures are not stretched.
@tool
class_name TextureLock
extends RefCounted

# Self-preloads — dependency order:
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")

## How far UVs can be off, as a part of the size of the face on the texture.
const _TOLERANCE: float = 1e-3

var _mesh: GoBuildMesh = null
## How each of the held faces was projected.
var _modes: Dictionary[int, GoBuildFace.UvMode] = {}
var _start: Dictionary[int, Vector3] = {}


## Hold the faces of [param mesh] that only have corners in [param moving].
func _init(mesh: GoBuildMesh, moving: Array[int]) -> void:
	_mesh = mesh
	for vertex: int in moving:
		_start[vertex] = mesh.vertices[vertex]
	for index: int in mesh.faces.size():
		var face: GoBuildFace = mesh.faces[index]
		if face.is_valid() and _start.has_all(face.vertex_indices) \
				and face.uv_projection_mode != GoBuildFace.UvMode.CUSTOM:
			_modes[index] = face.uv_projection_mode
			# Not projected again after each step, like UVs that were edited by hand.
			face.uv_projection_mode = GoBuildFace.UvMode.CUSTOM


## Give the held faces texture axes for where they are now.  Those that have a texture no axes
## can describe, such as one bent around a sphere, keep their UVs as they are.
func release() -> void:
	for index: int in _modes:
		var face: GoBuildFace = _mesh.faces[index]
		if face.vertex_indices.all(func(vertex: int) -> bool:
				# Not is_equal_approx, which allows more than a small step far from the origin.
				return _mesh.vertices[vertex].distance_to(_start[vertex]) \
						<= 1e-6 * maxf(1.0, _start[vertex].length())):
			face.uv_projection_mode = _modes[index]
			continue
		var fitted: GoBuildFace = TextureAxes.with_axes(_mesh, face)
		if not _fits(fitted):
			_lean(fitted)
		if _fits(fitted):
			face.copy_settings_from(fitted)


## Lean the axes of [param face] out of its plane, which a bent face needs.
func _lean(face: GoBuildFace) -> void:
	var normal: Vector3 = _mesh.compute_face_normal(face)
	var middle: Vector3 = _mesh.compute_centroid(face.vertex_indices)
	var spread := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	var height: float = 0.0
	var u := Vector3.ZERO
	var v := Vector3.ZERO
	for i: int in face.uvs.size():
		var arm: Vector3 = _mesh.vertices[face.vertex_indices[i]] - middle
		var off: Vector2 = face.uvs[i] - TextureAxes._uv_at(face, middle + arm)
		spread = Basis(spread.x + arm * arm.x, spread.y + arm * arm.y, spread.z + arm * arm.z)
		height += arm.dot(normal) ** 2
		u += arm * off.x
		v += arm * off.y
	if height < 1e-6 * (spread.x.x + spread.y.y + spread.z.z) or spread.determinant() == 0.0:
		return
	u = spread.inverse() * u
	v = spread.inverse() * v
	# Leaning more than a projection along an axis needs, the texture only fits by chance.
	if maxf(absf(u.dot(normal)), absf(v.dot(normal))) \
			> 2.0 * maxf(face.uv_axis_u.length(), face.uv_axis_v.length()):
		return
	face.uv_axis_u += u
	face.uv_axis_v += v
	face.uv_offset -= Vector2(u.dot(middle), v.dot(middle))


func _fits(face: GoBuildFace) -> bool:
	var bounds := Rect2(face.uvs[0], Vector2.ZERO)
	for uv: Vector2 in face.uvs:
		bounds = bounds.expand(uv)
	# Far from the origin, UVs are less exact.
	var allowed: float = bounds.size.length() * _TOLERANCE + bounds.end.abs().length() * 1e-6
	for i: int in face.uvs.size():
		if TextureAxes._uv_at(face, _mesh.vertices[face.vertex_indices[i]]) \
				.distance_to(face.uvs[i]) > allowed:
			return false
	return true

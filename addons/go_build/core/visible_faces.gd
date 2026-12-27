## What a camera sees of a mesh, and what is turned away, or hidden behind other faces of it or
## behind the other GoBuild meshes of the scene.
@tool
class_name GoBuildVisibleFaces
extends RefCounted

const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")

var _camera: Camera3D

## The faces turned towards the camera.  Others are not drawn, so they do not hide anything.
var _facing: Dictionary = {}

## Untyped because Godot 4.4 has no methods for it.  See [method can_cast].
var _triangles = TriangleMesh.new()
var _other_triangles = TriangleMesh.new()

## The face of each of [member _triangles].
var _faces := PackedInt32Array()


## Without [param scene_root], the other meshes do not count.
func _init(camera: Camera3D, node: GoBuildMeshInstance, scene_root: Node = null) -> void:
	_camera = camera
	var mesh: GoBuildMesh = node.go_build_mesh
	var view: Callable = _view_from(node)
	var corners := PackedVector3Array()
	for idx: int in mesh.faces.size():
		var face: GoBuildFace = mesh.faces[idx]
		if face.hidden or face.vertex_indices.size() < 3:
			continue
		if mesh.compute_face_normal(face).dot(
				view.call(mesh.vertices[face.vertex_indices[0]])) >= 0.0:
			continue
		_facing[idx] = true
		for triangle: Array in mesh.face_triangles(idx):
			for corner: int in triangle:
				corners.append(mesh.vertices[face.vertex_indices[corner]])
			_faces.append(idx)
	if not can_cast():
		return
	if not corners.is_empty():
		_triangles.create_from_faces(node.global_transform * corners)
	corners = PackedVector3Array()
	if scene_root != null:
		for other: Node in scene_root.find_children("*", "MeshInstance3D", true, false):
			if other != node and other is GoBuildMeshInstance:
				corners.append_array(_drawn_triangles(other))
	if not corners.is_empty():
		_other_triangles.create_from_faces(corners)


## The way the camera looks at a point of [param node], as a function in its space.
func _view_from(node: Node3D) -> Callable:
	var to_local: Transform3D = node.global_transform.affine_inverse()
	if _camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var ahead: Vector3 = to_local.basis * -_camera.global_basis.z
		return func(_point: Vector3) -> Vector3: return ahead
	var eye: Vector3 = to_local * _camera.global_position
	return func(point: Vector3) -> Vector3: return point - eye


## The triangles of [param other] that are turned towards the camera, in the world.
func _drawn_triangles(other: GoBuildMeshInstance) -> PackedVector3Array:
	var result := PackedVector3Array()
	if other.mesh == null or not other.is_visible_in_tree():
		return result
	var bounds: AABB = other.global_transform * other.get_aabb()
	for side: Plane in _camera.get_frustum():
		if side.is_point_over(bounds.get_support(-side.normal)):
			return result
	var view: Callable = _view_from(other)
	var all: PackedVector3Array = other.mesh.get_faces()
	for i: int in range(0, all.size(), 3):
		if other._edit_cull_override or (all[i + 2] - all[i]).cross(all[i + 1] - all[i]).dot(
				view.call(all[i])) < 0.0:
			result.append_array(all.slice(i, i + 3))
	return other.global_transform * result


func is_facing(face: int) -> bool:
	return _facing.has(face)


## Whether any of [param parts], polygons on the screen that lie on [param face], is seen.
## ponytail: looks at four spots per triangle, so a face seen only through a gap can be missed.
func is_seen(face: int, parts: Array[PackedVector2Array]) -> bool:
	if not can_cast():
		return true
	for part: PackedVector2Array in parts:
		var order: PackedInt32Array = Geometry2D.triangulate_polygon(part)
		for i: int in range(0, order.size(), 3):
			var middle: Vector2 = (part[order[i]] + part[order[i + 1]] + part[order[i + 2]]) / 3.0
			if _face_at(middle) == face:
				return true
			for k: int in 3:
				if _face_at(part[order[i + k]].lerp(middle, 0.1)) == face:
					return true
	return false


## Whether nothing is in front of [param point], which is in the world and on the screen.
func is_point_seen(point: Vector3) -> bool:
	var screen_pos: Vector2 = _camera.unproject_position(point)
	return not _is_before(_triangles, screen_pos, point) \
			and not _is_before(_other_triangles, screen_pos, point)


## Godot can do this since 4.5.  Before that, no face counts as hidden, and points cannot be
## looked up.
func can_cast() -> bool:
	return _triangles.has_method("intersect_ray")


func _face_at(screen_pos: Vector2) -> int:
	var hit: Dictionary = _cast(_triangles, screen_pos)
	if hit.is_empty() or _is_before(_other_triangles, screen_pos, hit["position"]):
		return -1
	return _faces[hit["face_index"]]


## Whether [param triangles] are in front of [param point] there, and not only touch it.
func _is_before(triangles: TriangleMesh, screen_pos: Vector2, point: Vector3) -> bool:
	var hit: Dictionary = _cast(triangles, screen_pos)
	if hit.is_empty():
		return false
	var from: Vector3 = _camera.project_ray_origin(screen_pos)
	var distance: float = from.distance_to(point)
	return from.distance_to(hit["position"]) < distance - 0.001 - distance * 0.0001


func _cast(triangles: Variant, screen_pos: Vector2) -> Dictionary:
	return triangles.intersect_ray(_camera.project_ray_origin(screen_pos),
			_camera.project_ray_normal(screen_pos))

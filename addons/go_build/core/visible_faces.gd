## Which faces of a mesh a camera sees, and which are turned away or hidden behind others.
@tool
class_name GoBuildVisibleFaces
extends RefCounted

var _camera: Camera3D
var _to_local: Transform3D

## The faces turned towards the camera.  Others are not drawn, so they do not hide anything.
var _facing: Dictionary = {}

## Untyped because Godot 4.4 has no methods for it.  There, no face counts as hidden.
var _triangles = TriangleMesh.new()

## The face of each triangle.
var _faces := PackedInt32Array()


func _init(camera: Camera3D, node: Node3D, mesh: GoBuildMesh) -> void:
	_camera = camera
	_to_local = node.global_transform.affine_inverse()
	var eye: Vector3 = _to_local * camera.global_position
	var ahead: Vector3 = _to_local.basis * -camera.global_basis.z
	var is_flat: bool = camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	var corners := PackedVector3Array()
	for idx: int in mesh.faces.size():
		var face: GoBuildFace = mesh.faces[idx]
		if face.hidden or face.vertex_indices.size() < 3:
			continue
		var view: Vector3 = ahead if is_flat else mesh.vertices[face.vertex_indices[0]] - eye
		if mesh.compute_face_normal(face).dot(view) >= 0.0:
			continue
		_facing[idx] = true
		for triangle: Array in mesh.face_triangles(idx):
			for corner: int in triangle:
				corners.append(mesh.vertices[face.vertex_indices[corner]])
			_faces.append(idx)
	if not corners.is_empty() and _can_cast():
		_triangles.create_from_faces(corners)


func is_facing(face: int) -> bool:
	return _facing.has(face)


## Whether any of [param parts], polygons on the screen that lie on [param face], is seen.
## ponytail: looks at four spots per triangle, so a face seen only through a gap can be missed.
func is_seen(face: int, parts: Array[PackedVector2Array]) -> bool:
	if not _can_cast():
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


func _can_cast() -> bool:
	return _triangles.has_method("intersect_ray")


func _face_at(screen_pos: Vector2) -> int:
	var hit: Dictionary = _triangles.intersect_ray(
			_to_local * _camera.project_ray_origin(screen_pos),
			_to_local.basis * _camera.project_ray_normal(screen_pos))
	return -1 if hit.is_empty() else _faces[hit["face_index"]]

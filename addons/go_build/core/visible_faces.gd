## What a camera sees of a mesh, and what is turned away, or hidden behind other faces of it or
## behind the other GoBuild meshes of the scene.
@tool
class_name GoBuildVisibleFaces
extends RefCounted

const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")

var _camera: Camera3D
var _mesh: GoBuildMesh

## The faces that count: those turned towards the camera, as the others are not drawn and so do
## not hide anything, or with [code]two_sided[/code] all.
var _facing: Dictionary = {}

## Untyped because Godot 4.4 has no methods for it.  See [method can_cast].
var _triangles = TriangleMesh.new()
var _other_triangles = TriangleMesh.new()

## The face of each of [member _triangles].
var _faces := PackedInt32Array()


## Without [param scene_root], the other meshes do not count.  With [param two_sided], the faces
## of [param node] that are turned away are seen, and hide others, too.
func _init(
		camera: Camera3D, node: GoBuildMeshInstance, scene_root: Node = null,
		two_sided: bool = false) -> void:
	_camera = camera
	var mesh: GoBuildMesh = node.go_build_mesh
	_mesh = mesh
	var view: Callable = view_from(camera, node)
	var corners := PackedVector3Array()
	var displaced: GoBuildDisplacedFaces = mesh.get_displaced()
	for idx: int in mesh.faces.size():
		var face: GoBuildFace = mesh.faces[idx]
		if face.hidden or face.vertex_indices.size() < 3:
			continue
		if not two_sided and is_turned_away(mesh, idx, view):
			continue
		_facing[idx] = true
		var drawn: PackedVector3Array = mesh.face_corners(idx, displaced)
		corners.append_array(drawn)
		for _i: int in drawn.size() / 3:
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


## The way [param camera] looks at a point of [param node], as a function in its space.
static func view_from(camera: Camera3D, node: Node3D) -> Callable:
	var to_local: Transform3D = node.global_transform.affine_inverse()
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var ahead: Vector3 = to_local.basis * -camera.global_basis.z
		return func(_point: Vector3) -> Vector3: return ahead
	var eye: Vector3 = to_local * camera.global_position
	return func(point: Vector3) -> Vector3: return point - eye


## Whether face [param fi] is seen from behind.  [param view] is from [method view_from].
static func is_turned_away(mesh: GoBuildMesh, fi: int, view: Callable) -> bool:
	var face: GoBuildFace = mesh.faces[fi]
	return mesh.compute_face_normal(face).dot(
			view.call(mesh.vertices[face.vertex_indices[0]])) >= 0.0


## The triangles of [param other] that are turned towards the camera, in the world.
func _drawn_triangles(other: GoBuildMeshInstance) -> PackedVector3Array:
	var result := PackedVector3Array()
	if other.mesh == null or not other.is_visible_in_tree():
		return result
	var bounds: AABB = other.global_transform * other.get_aabb()
	for side: Plane in _camera.get_frustum():
		if side.is_point_over(bounds.get_support(-side.normal)):
			return result
	var view: Callable = view_from(_camera, other)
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
			if _is_at(face, middle):
				return true
			for k: int in 3:
				if _is_at(face, part[order[i + k]].lerp(middle, 0.1)):
					return true
	return false


func _plane_of(face: int) -> Plane:
	var ring: GoBuildFace = _mesh.faces[face]
	return Plane(_mesh.compute_face_normal(ring), _mesh.vertices[ring.vertex_indices[0]])


## Whether nothing is in front of [param point], which is in the world and on the screen.
func is_point_seen(point: Vector3) -> bool:
	return not is_before(_camera, _triangles, point) \
			and not is_before(_camera, _other_triangles, point)


## Godot can do this since 4.5.  Before that, no face counts as hidden, and points cannot be
## looked up.
static func can_cast() -> bool:
	return ClassDB.class_has_method("TriangleMesh", "intersect_ray")


## Whether [param face] is what is seen at [param screen_pos], which has to be on it.
func _is_at(face: int, screen_pos: Vector2) -> bool:
	var hit: Dictionary = _cast(_triangles, screen_pos)
	if hit.is_empty() or is_before(_camera, _other_triangles, hit["position"]):
		return false
	var found: int = _faces[hit["face_index"]]
	return found == face or _is_same_sheet(found, face)


## Whether two faces lie in one plane.  Then neither hides the other.
func _is_same_sheet(a: int, b: int) -> bool:
	var plane: Plane = _plane_of(a)
	var other: Plane = _plane_of(b)
	if plane.normal.dot(other.normal) < 0.0:
		other = -other
	return plane.normal.is_equal_approx(other.normal) and absf(plane.d - other.d) < 1e-4


## Whether [param triangles] are in front of [param point], which is in the world, and do not
## only touch it.  [param transform] places them in the world.  With [param culls], those that
## are turned away from the camera do not count.
static func is_before(
		camera: Camera3D, triangles: Variant, point: Vector3,
		transform := Transform3D.IDENTITY, culls: bool = false) -> bool:
	var from: Vector3 = camera.project_ray_origin(camera.unproject_position(point))
	var distance: float = from.distance_to(point)
	var margin: float = tolerance(camera, distance)
	var inverse: Transform3D = transform.affine_inverse()
	var way: Vector3 = inverse.basis * (point - from)
	var direction: Vector3 = way.normalized()
	var reached: float = 0.0
	while true:
		var hit: Dictionary = triangles.intersect_ray(
				inverse * from.move_toward(point, reached), direction)
		if hit.is_empty():
			return false
		reached = maxf(reached, from.distance_to(transform * hit["position"]))
		if reached >= distance - margin:
			return false
		if not culls:
			return true
		var corners: PackedVector3Array = triangles.get_faces()
		var first: int = hit["face_index"] * 3
		if _is_drawn(corners, first, direction) \
				or _has_drawn_twin(corners, first, hit["position"],
						direction, margin * way.length() / distance):
			return true
		reached += margin
	return false


## How much nearer than a point [param distance] away something has to be to cover it.
static func tolerance(camera: Camera3D, distance: float) -> float:
	# An orthogonal camera can be kilometres away from what it shows.
	return 0.001 + 0.0001 * (camera.size
			if camera.projection == Camera3D.PROJECTION_ORTHOGONAL else distance)


## Whether the triangle that starts at [param first] is turned against [param direction].
static func _is_drawn(corners: PackedVector3Array, first: int, direction: Vector3) -> bool:
	return (corners[first + 2] - corners[first]).cross(
			corners[first + 1] - corners[first]).dot(direction) < 0.0


## Whether the triangle that starts at [param first] is the back of a sheet with two sides,
## whose other side is drawn within [param near] of [param place].
static func _has_drawn_twin(corners: PackedVector3Array, first: int, place: Vector3,
		direction: Vector3, near: float) -> bool:
	# The other side can be divided into other triangles, so go on from corner to corner.
	var sheet := Plane(corners[first], corners[first + 1], corners[first + 2])
	var ends: Array[Vector3] = [corners[first], corners[first + 1], corners[first + 2]]
	var next: int = 0
	while next < ends.size():
		var at: int = corners.find(ends[next])
		while at != -1:
			var other: int = at - at % 3
			if _is_drawn(corners, other, direction):
				var hit: Variant = Geometry3D.ray_intersects_triangle(place - direction * near * 2.0,
						direction, corners[other], corners[other + 1], corners[other + 2])
				if hit != null and place.distance_to(hit) < near:
					return true
				for corner: Vector3 in corners.slice(other, other + 3):
					if absf(sheet.distance_to(corner)) < near and not ends.has(corner):
						ends.append(corner)
			at = corners.find(ends[next], at + 1)
		next += 1
	return false


func _cast(triangles: Variant, screen_pos: Vector2) -> Dictionary:
	return triangles.intersect_ray(_camera.project_ray_origin(screen_pos),
			_camera.project_ray_normal(screen_pos))

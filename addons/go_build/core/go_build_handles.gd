## The transform handles: their shapes, where they are and which one is under the mouse.
##
## Shapes are in units of [method scale_at], around the point that is transformed.  The
## materials that they are drawn with have [member BaseMaterial3D.fixed_size] set, so the
## graphics card keeps their size on screen the same in every 3D view.
@tool
class_name GoBuildHandles
extends RefCounted

# Self-preloads (dependency order).
const _CONSTANTS_SCRIPT := preload("res://addons/go_build/core/go_build_constants.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAG_OP_SCRIPT := preload("res://addons/go_build/core/go_build_drag_operation.gd")

const ARROW_LENGTH: float = 0.8
const RING_RADIUS: float = 1.05  # Slightly larger than ARROW_LENGTH.
const _CONE_HEIGHT: float = 0.18
const _CONE_RADIUS: float = 0.07
const _CONE_SEGMENTS: int = 8
const _RING_SEGMENTS: int = 32
## From the middle to the middle of the square of a plane, along both of its axes.
const _PLANE_OFFSET: float = 0.25
const _PLANE_HALF: float = 0.10
const _CUBE_HALF: float = 0.07
const _CENTER_HALF: float = 0.07

const _AXES: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
## The axes of the planes XY, YZ and XZ.
const _PLANES: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 2), Vector2i(0, 2)]

## A handle can be clicked from this many pixels away, however small it is.
const _REACH: float = 10.0
const _SQUARE_REACH: float = 14.0


## The directions of the handles of [param node] in world space, each one unit long, however
## [param node] is stretched.
static func axes(node: GoBuildMeshInstance, is_world: bool) -> Basis:
	var basis: Basis = node.global_basis
	return Basis() if is_world else Basis(
			basis.x.normalized(), basis.y.normalized(), basis.z.normalized())


## The size of one unit of the handles and marks at [param at], in world space.
static func scale_at(camera: Camera3D, at: Vector3) -> float:
	return maxf(factor(camera) * depth_at(camera, at), 1e-5) if camera != null else 1.0


## What to scale things by that are drawn with [member BaseMaterial3D.fixed_size].
static func factor(camera: Camera3D) -> float:
	if camera != null and camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		return tan(deg_to_rad(camera.fov * 0.5)) * GoBuildConstants.GIZMO_SCREEN_FACTOR
	return 2.0 * GoBuildConstants.GIZMO_ORTHO_SCALE


## What [member BaseMaterial3D.fixed_size] scales things at [param at] by.  Not the distance,
## which would make them grow towards the edges of the view.  Negative behind the camera.
static func depth_at(camera: Camera3D, at: Vector3) -> float:
	if camera.projection != Camera3D.PROJECTION_PERSPECTIVE:
		return camera.size * 0.5
	return -camera.global_basis.z.normalized().dot(at - camera.global_position)


## The mesh of each handle by its ID.
static func build_meshes() -> Dictionary[int, ArrayMesh]:
	var meshes: Dictionary[int, ArrayMesh] = {}
	for i: int in 3:
		var axis: Vector3 = _AXES[i]
		var shaft := PackedVector3Array([Vector3.ZERO, axis * ARROW_LENGTH])
		meshes[GoBuildDragOperation.AXIS_HANDLE_OFFSET + i] = _mesh(shaft, _cone(i))
		meshes[GoBuildDragOperation.SCALE_HANDLE_OFFSET + i] = _mesh(
				shaft, _cube(axis * ARROW_LENGTH))
		meshes[GoBuildDragOperation.ROT_HANDLE_OFFSET + i] = _mesh(
				_ring_lines(i, RING_RADIUS), PackedVector3Array())
		meshes[GoBuildDragOperation.PLANE_HANDLE_OFFSET + i] = _mesh(
				PackedVector3Array(), _two_triangles(_plane_corners(i)))
	var center: ArrayMesh = _mesh(PackedVector3Array(), _two_triangles(
			_square(Vector3.ZERO, Vector3.RIGHT * _CENTER_HALF, Vector3.UP * _CENTER_HALF)))
	meshes[GoBuildDragOperation.VIEW_PLANE_HANDLE_ID] = center
	meshes[GoBuildDragOperation.UNIFORM_SCALE_HANDLE_ID] = center
	return meshes


## The rings that tell that it is the pivot that moves.
static func build_pivot_mesh() -> ArrayMesh:
	var lines := PackedVector3Array()
	for i: int in 3:
		lines.append_array(_ring_lines(i, ARROW_LENGTH * 0.5))
	return _mesh(lines, PackedVector3Array())


## The IDs of the handles that [param mode], a [enum GoBuildGizmoPlugin.TransformMode], shows.
static func ids_of(mode: int) -> Array[int]:
	var first: Array[int] = [GoBuildDragOperation.AXIS_HANDLE_OFFSET,
			GoBuildDragOperation.PLANE_HANDLE_OFFSET]
	var ids: Array[int] = [GoBuildDragOperation.VIEW_PLANE_HANDLE_ID]
	if mode == 1:  # ROTATE
		first = [GoBuildDragOperation.ROT_HANDLE_OFFSET]
		ids = []
	elif mode == 2:  # SCALE
		first = [GoBuildDragOperation.SCALE_HANDLE_OFFSET]
		ids = [GoBuildDragOperation.UNIFORM_SCALE_HANDLE_ID]
	for offset: int in first:
		ids.append_array([offset, offset + 1, offset + 2])
	return ids


## The handle under [param mouse] of those that [param mode] shows at [param center], or -1.
## [param handle_axes] are from [method axes].
static func find(
		camera: Camera3D, mouse: Vector2, center: Vector3, handle_axes: Basis, mode: int) -> int:
	if camera.is_position_behind(center):
		return -1
	var scale: float = scale_at(camera, center)
	var place := Transform3D(handle_axes * scale, center)
	var pixels: float = camera.unproject_position(center).distance_to(
			camera.unproject_position(center + camera.global_basis.x.normalized() * scale))
	var best: int = -1
	var best_distance: float = INF
	for id: int in ids_of(mode):
		var distance: float = _distance(camera, mouse, place, id, pixels)
		# Arrows go before the squares beside them.
		if id >= GoBuildDragOperation.AXIS_HANDLE_OFFSET \
				and id < GoBuildDragOperation.ROT_HANDLE_OFFSET:
			distance -= 1000.0
		if distance < best_distance:
			best_distance = distance
			best = id
	return best


## How far [param mouse] is from the handle [param id], or [constant @GDScript.INF] if it is
## not on it.  One unit is [param pixels] on screen.
static func _distance(
		camera: Camera3D, mouse: Vector2, place: Transform3D, id: int, pixels: float) -> float:
	var line := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
	var reach: float = maxf(_SQUARE_REACH, _CENTER_HALF * 1.5 * pixels)
	var i: int = id % 1_000_000
	if id < GoBuildDragOperation.ROT_HANDLE_OFFSET:
		line = [_AXES[i] * (ARROW_LENGTH - _CONE_HEIGHT), _AXES[i] * ARROW_LENGTH]
		reach = maxf(_REACH, _CONE_RADIUS * pixels)
		# One that points at the viewer cannot be dragged, and covers the middle square.
		if camera.unproject_position(place.origin).distance_to(
				camera.unproject_position(place * line[1])) < _SQUARE_REACH:
			return INF
	elif id < GoBuildDragOperation.SCALE_HANDLE_OFFSET:
		line = _ring_lines(i, RING_RADIUS)
		reach = _REACH
	elif id < GoBuildDragOperation.PLANE_HANDLE_OFFSET:
		line = [_AXES[i] * ARROW_LENGTH, _AXES[i] * ARROW_LENGTH]
	elif id < GoBuildDragOperation.VIEW_PLANE_HANDLE_ID:
		var corners: PackedVector3Array = place * _plane_corners(i)
		var on_screen := PackedVector2Array()
		for corner: Vector3 in corners:
			if camera.is_position_behind(corner):
				return INF
			on_screen.append(camera.unproject_position(corner))
		if Geometry2D.is_point_in_polygon(mouse, on_screen):
			reach = INF
		line.fill((_AXES[_PLANES[i].x] + _AXES[_PLANES[i].y]) * _PLANE_OFFSET)

	var nearest: float = INF
	line = place * line
	for k: int in range(0, line.size(), 2):
		if not camera.is_position_behind(line[k]) and not camera.is_position_behind(line[k + 1]):
			nearest = minf(nearest, mouse.distance_to(Geometry2D.get_closest_point_to_segment(mouse,
					camera.unproject_position(line[k]), camera.unproject_position(line[k + 1]))))
	return nearest if nearest <= reach else INF


static func _mesh(lines: PackedVector3Array, triangles: PackedVector3Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	if not lines.is_empty():
		arrays[Mesh.ARRAY_VERTEX] = lines
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	if not triangles.is_empty():
		arrays[Mesh.ARRAY_VERTEX] = triangles
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Godot does not know how large a fixed size gets, and would hide far ones too early.
	mesh.custom_aabb = AABB(Vector3.ONE * -1000.0, Vector3.ONE * 2000.0)
	return mesh


static func _ring_lines(axis: int, radius: float) -> PackedVector3Array:
	var a: Vector3 = _AXES[(axis + 1) % 3] * radius
	var b: Vector3 = _AXES[(axis + 2) % 3] * radius
	var lines := PackedVector3Array()
	for i: int in _RING_SEGMENTS:
		for angle: float in [TAU * i / _RING_SEGMENTS, TAU * (i + 1) / _RING_SEGMENTS]:
			lines.append(a * cos(angle) + b * sin(angle))
	return lines


static func _cone(axis: int) -> PackedVector3Array:
	var tip: Vector3 = _AXES[axis] * ARROW_LENGTH
	var base: Vector3 = _AXES[axis] * (ARROW_LENGTH - _CONE_HEIGHT)
	var a: Vector3 = _AXES[(axis + 1) % 3] * _CONE_RADIUS
	var b: Vector3 = _AXES[(axis + 2) % 3] * _CONE_RADIUS
	var triangles := PackedVector3Array()
	for i: int in _CONE_SEGMENTS:
		var from: float = TAU * i / _CONE_SEGMENTS
		var to: float = TAU * (i + 1) / _CONE_SEGMENTS
		var start: Vector3 = base + a * cos(from) + b * sin(from)
		var end: Vector3 = base + a * cos(to) + b * sin(to)
		triangles.append_array([tip, start, end, base, end, start])
	return triangles


static func _cube(center: Vector3) -> PackedVector3Array:
	var triangles := PackedVector3Array()
	for i: int in 3:
		var a: Vector3 = _AXES[(i + 1) % 3] * _CUBE_HALF
		var b: Vector3 = _AXES[(i + 2) % 3] * _CUBE_HALF
		for side: float in [-_CUBE_HALF, _CUBE_HALF]:
			triangles.append_array(_two_triangles(_square(center + _AXES[i] * side, a, b)))
	return triangles


static func _plane_corners(plane: int) -> PackedVector3Array:
	var a: Vector3 = _AXES[_PLANES[plane].x]
	var b: Vector3 = _AXES[_PLANES[plane].y]
	return _square((a + b) * _PLANE_OFFSET, a * _PLANE_HALF, b * _PLANE_HALF)


static func _square(center: Vector3, a: Vector3, b: Vector3) -> PackedVector3Array:
	return [center - a - b, center + a - b, center + a + b, center - a + b]


static func _two_triangles(square: PackedVector3Array) -> PackedVector3Array:
	return [square[0], square[1], square[2], square[0], square[2], square[3]]

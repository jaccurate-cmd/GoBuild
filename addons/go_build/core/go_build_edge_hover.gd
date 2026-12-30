## Highlights the edge under the mouse in the 3D viewport overlay.
##
## An open edge also gets short marks on the side of its face, to tell it from another
## open edge in the same place.
@tool
class_name EdgeHover
extends RefCounted

# Self-preloads — dependency order:
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")

const _COLOR := Color(0.2, 1.0, 0.3)
const _WIDTH: float = 3.0
const _MARK_LENGTH: float = 7.0
const _MARK_SPACING: float = 8.0

## Where the mouse is, and the camera it is seen through.  Without a camera there is
## nothing to highlight.
var _camera: Camera3D = null
var _mouse: Vector2 = Vector2.ZERO


func track(camera: Camera3D, mouse: Vector2) -> void:
	_camera = camera
	_mouse = mouse


func forget() -> void:
	_camera = null


## Highlight on [param overlay] the edge of [param node] that a click would pick, which
## [param pick] tells, see [method SelectionInputController._pick_edited].  Picked here, so once
## per frame however often the mouse moves, and always on the mesh as it is now.
func draw_over(overlay: Control, node: GoBuildMeshInstance, pick: Callable) -> void:
	# The other viewports are drawn too, and the mouse may have left this one.
	if not overlay.mouse_exited.is_connected(overlay.queue_redraw):
		overlay.mouse_exited.connect(overlay.queue_redraw)
	if Rect2(Vector2.ZERO, overlay.size).has_point(overlay.get_local_mouse_position()):
		draw_hovered(overlay, node, pick)


func draw_hovered(overlay: Control, node: GoBuildMeshInstance, pick: Callable) -> void:
	if not is_instance_valid(_camera) or not is_instance_valid(node) \
			or node.go_build_mesh == null \
			or node.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var part: Dictionary = pick.call(node, _camera, _mouse)
	if not part.is_empty():
		draw(overlay, _camera, part["node"], part["index"])


## Draw edge [param ei] of [param node] as [param camera] sees it.
static func draw(
		overlay: Control, camera: Camera3D, node: GoBuildMeshInstance, ei: int) -> void:
	var gbm: GoBuildMesh = node.go_build_mesh
	var edge: GoBuildEdge = gbm.edges[ei]
	var to_world: Transform3D = node.global_transform
	var ends: PackedVector3Array = in_front(camera,
			to_world * gbm.vertices[edge.vertex_a], to_world * gbm.vertices[edge.vertex_b])
	if ends.is_empty():
		return
	var a: Vector2 = camera.unproject_position(ends[0])
	var b: Vector2 = camera.unproject_position(ends[1])
	overlay.draw_line(a, b, _COLOR, _WIDTH, true)
	if not edge.is_boundary():
		return
	var middle: Vector3 = (ends[0] + ends[1]) * 0.5
	# A small step, so that it stays in front of the camera.
	var step: Vector3 = (to_world.basis * gbm.direction_into_face(edge)).normalized() \
			* camera.global_position.distance_to(middle) * 0.01
	var lines: PackedVector2Array = marks(a, b,
			camera.unproject_position(middle + step) - camera.unproject_position(middle))
	if not lines.is_empty():
		overlay.draw_multiline(lines, _COLOR, 1.0)


## The part of the line from [param a] to [param b] that is in front of [param camera],
## or nothing.
static func in_front(camera: Camera3D, a: Vector3, b: Vector3) -> PackedVector3Array:
	var forward: Vector3 = -camera.global_basis.z.normalized()
	var near: float = camera.near * 1.01
	var depth_a: float = (a - camera.global_position).dot(forward) - near
	var depth_b: float = (b - camera.global_position).dot(forward) - near
	if depth_a <= 0.0 and depth_b <= 0.0:
		return []
	if depth_a <= 0.0:
		a = a.lerp(b, depth_a / (depth_a - depth_b))
	elif depth_b <= 0.0:
		b = b.lerp(a, depth_b / (depth_b - depth_a))
	return [a, b]


## Pairs of points for marks along the line from [param a] to [param b], pointing
## [param towards] one side of it.  Nothing if that side is seen edge-on.
static func marks(a: Vector2, b: Vector2, towards: Vector2) -> PackedVector2Array:
	var result := PackedVector2Array()
	if towards.length() < 0.01:
		return result
	var mark: Vector2 = towards.normalized() * _MARK_LENGTH
	# Capped, because an edge close to the camera can be very long on screen.
	var count: int = clampi(int(a.distance_to(b) / _MARK_SPACING), 2, 256)
	for i: int in count + 1:
		var at: Vector2 = a.lerp(b, float(i) / count)
		result.append(at)
		result.append(at + mark)
	return result

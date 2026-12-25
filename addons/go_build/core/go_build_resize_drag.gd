## Resizing a mesh by dragging one side of its bounding box.
##
## Modelled on the Resize mode in s&box's Hammer.  [GoBuildGizmo] shows a handle on
## each side of the box in Object mode and makes one of these for each drag.  The
## opposite side stays where it is, and the node does not move.
##
## The dragged side snaps to the world grid unless Ctrl is held.  When the node is
## turned so the side does not move along a world axis, the size snaps instead.
@tool
class_name GoBuildResizeDrag
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _RESIZE_OP_SCRIPT     := preload(
		"res://addons/go_build/mesh/operations/resize_operation.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _HELPERS_SCRIPT       := preload("res://addons/go_build/core/go_build_transform_helpers.gd")

## The smallest size a box can be dragged to, in world units.
const _MIN_SIZE: float = 0.01

var _node: GoBuildMeshInstance = null
var _side: int = 0
var _snapshot: Dictionary = {}
var _from: AABB = AABB()
var _to: AABB = AABB()


func _init(node: GoBuildMeshInstance, side: int) -> void:
	_node = node
	_side = side
	_snapshot = node.go_build_mesh.take_snapshot()
	_from = node.go_build_mesh.compute_aabb()
	_to = _from


# ---------------------------------------------------------------------------
# Sides — numbered -X, +X, -Y, +Y, -Z, +Z, which are also the handle ids
# ---------------------------------------------------------------------------

## The sides of [param box] that can be dragged.  A flat mesh has none across its
## thickness.
static func sides(box: AABB) -> PackedInt32Array:
	var result := PackedInt32Array()
	for side: int in 6:
		if not is_zero_approx(box.size[side >> 1]):
			result.append(side)
	return result


## The middle of a side.
static func side_position(box: AABB, side: int) -> Vector3:
	var axis: int = side >> 1
	var position: Vector3 = box.get_center()
	position[axis] = box.end[axis] if side & 1 else box.position[axis]
	return position


## [param box] with [param side] moved outwards by [param distance] world units, or as
## near to that as the grid and the smallest size allow.  A [param step] of
## [code]0[/code] turns snapping off.
static func moved_side(
		box: AABB, side: int, distance: float, step: float,
		transform: Transform3D) -> AABB:
	var axis: int = side >> 1
	var direction: Vector3 = transform.basis[axis] * (1.0 if side & 1 else -1.0)
	var units: float = direction.length()
	direction /= units
	var size: float = box.size[axis] * units
	var new_size: float = maxf(size + distance, _MIN_SIZE)
	if step > 0.0:
		# Where on the grid a size of zero is, measured along the direction.
		var start: float = 0.0
		var world_axis: int = direction.abs().max_axis_index()
		if absf(direction[world_axis]) > 0.9999:
			start = (transform * side_position(box, side))[world_axis] \
					* signf(direction[world_axis]) - size
		new_size = snappedf(start + size + distance, step) - start
		if new_size < _MIN_SIZE:
			new_size = ceilf((start + _MIN_SIZE) / step) * step - start
	var result: AABB = box
	result.size[axis] = new_size / units
	if not side & 1:
		result.position[axis] = box.end[axis] - result.size[axis]
	return result


# ---------------------------------------------------------------------------
# Drag
# ---------------------------------------------------------------------------

## Move the side to the cursor and show the result.  See [method moved_side] for
## [param step].
func drag_to(camera: Camera3D, screen_pos: Vector2, step: float) -> void:
	var direction: Vector3 = _node.global_transform.basis[_side >> 1].normalized()
	if not _side & 1:
		direction = -direction
	var distance: float = GoBuildTransformHelpers.project_to_axis(
			camera, screen_pos,
			_node.global_transform * side_position(_from, _side), direction)
	_show(moved_side(_from, _side, distance, step, _node.global_transform))


## Put the mesh back and, if the size changed, resize it as one undo step on
## [param ur], an [EditorUndoRedoManager].
func commit(ur: Object) -> void:
	var node: GoBuildMeshInstance = _node
	var from: AABB = _from
	var to: AABB = _to
	cancel()
	if to != from:
		node.apply_operation("Resize", func() -> void:
			ResizeOperation.apply(node.go_build_mesh, from, to), ur)


## Put the mesh back as it was.
func cancel() -> void:
	if _to == _from:
		return
	_to = _from
	_node.end_preview()
	_node.restore_and_bake(_snapshot)


## World size along the dragged axis.
func size() -> float:
	var axis: int = _side >> 1
	return _to.size[axis] * _node.global_transform.basis[axis].length()


func _show(box: AABB) -> void:
	if box == _to:
		return
	_to = box
	# Always from the original, so nothing builds up over a long drag.
	_node.go_build_mesh.vertices.assign(_snapshot["vertices"])
	ResizeOperation.apply(_node.go_build_mesh, _from, box)
	if _node.auto_uv_mode != GoBuildFace.UvMode.NONE:
		_node._apply_auto_uv()
	_node.begin_preview()
	_node.bake_preview()
	_node.update_gizmos()

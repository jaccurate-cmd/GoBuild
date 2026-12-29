## Interactive clip tool — draw a line across a mesh to slice it with [ClipOperation].
##
## Modelled on the Clip tool in s&box's Hammer.  Drag a line over a surface; the
## clip plane runs through the line, straight into the surface.  The result is
## previewed while the line's ends, or the whole line, are dragged into place.
## Points snap to [member grid].
##
## Clicking away from the mesh draws on the last surface used, or else on the grid
## plane facing the camera.  Orthogonal views always use the plane facing the camera.
##
## With faces selected in face mode, only those are clipped.  They are then never made into
## a mesh of their own, so [constant Keep.BOTH] is left out.
##
## The preview is shown on the node without touching its [GoBuildMesh], so nothing
## is lost if the scene is saved or undone while a line is down.
##
## Owned by [GoBuildPlugin]; armed by the Clip button in [GoBuildGeneralDrawer] or
## Shift+X.  The plugin routes viewport input here ahead of everything else.
##
## [GoBuildMirrorController] is this tool with another result: it overrides
## [method _change_preview] and [method hint_text].
@tool
class_name GoBuildClipController
extends RefCounted

## Which part of the mesh to keep.  FRONT is the side the plane's normal points to.  BOTH
## makes two meshes, and JOINED only cuts the faces along the line.
enum Keep { FRONT, BACK, BOTH, JOINED }

## The part of the line being dragged.
enum Drag { NONE, NEW_LINE, START, END, WHOLE }

# Self-preloads — dependency order.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CLIP_OP_SCRIPT       := preload("res://addons/go_build/mesh/operations/clip_operation.gd")
const _SELECTION_SCRIPT     := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _PICKING_SCRIPT       := preload("res://addons/go_build/core/picking_helper.gd")
const _HELPERS_SCRIPT       := preload("res://addons/go_build/core/go_build_transform_helpers.gd")
const _GRID_SCRIPT          := preload("res://addons/go_build/core/go_build_grid.gd")

## Screen distance within which a press grabs an end of the line, or the line.
const _GRAB_PX: float = 12.0

var grid := GoBuildGrid.new()

# These two are kept from one use of the tool to the next.
var _keep: Keep = Keep.FRONT
var _cap: bool = true

## How many of [enum Keep] this tool offers.
var _keep_count: int = Keep.size()
## Whether this tool can be limited to the selected faces.
var _takes_faces: bool = true

var _node: GoBuildMeshInstance = null
var _commit_fn: Callable = Callable()
var _snapshot: Dictionary = {}
## The faces the current line is limited to, or empty for the whole mesh.
var _faces: Array[int] = []

var _has_line: bool = false
var _start: Vector3 = Vector3.ZERO
var _end: Vector3 = Vector3.ZERO
## World plane the line is drawn on.
var _surface: Plane = Plane()
var _cuts: bool = false
## Quarter turns of the plane around the line.
var _turns: int = 0

var _drag: Drag = Drag.NONE
var _grab_point: Vector3 = Vector3.ZERO
var _grab_start: Vector3 = Vector3.ZERO
var _grab_end: Vector3 = Vector3.ZERO

## Where a press would start a line, or [constant Vector3.INF].
var _hover: Vector3 = Vector3.INF
var _hover_normal: Vector3 = Vector3.UP
var _last_camera: Camera3D = null


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

## Arm the tool on [param node].  [param commit_fn] is called as
## [code]commit_fn(world_plane, keep, cap, faces)[/code] when a clip is applied; the owner
## is responsible for wrapping it in undo/redo.  [code]faces[/code] is empty for the whole
## mesh.
func start(node: GoBuildMeshInstance, commit_fn: Callable) -> void:
	cancel()
	_node = node
	_commit_fn = commit_fn


## Leave the tool and put the node's real mesh back.
func cancel() -> void:
	drop_line()
	_node = null
	_commit_fn = Callable()
	_hover = Vector3.INF
	_last_camera = null


## Remove the line and its preview without leaving the tool.
func drop_line() -> void:
	if _has_line and is_instance_valid(_node):
		_node.end_preview()
		_node.bake_silently()
	_forget_line()


## Call when the mesh was changed and baked by something else, such as an undo.
## The line was drawn for the old mesh, so it goes; the new bake stays.
func on_mesh_changed() -> void:
	if _has_line and is_instance_valid(_node):
		_node.end_preview()
	_forget_line()


func is_active() -> bool:
	return _node != null


func has_line() -> bool:
	return _has_line


## Where to show the grid, as a point and the normal of the plane, or empty.
func grid_spot() -> Array[Vector3]:
	if _has_line or _drag != Drag.NONE:
		return [_end, _surface.normal]
	if _hover.is_finite():
		return [_hover, _hover_normal]
	return []


func _forget_line() -> void:
	_has_line = false
	_cuts = false
	_turns = 0
	_drag = Drag.NONE
	_snapshot = {}
	_faces = []


## The faces a new line is limited to, or empty for the whole mesh.
func _selected_faces() -> Array[int]:
	var faces: Array[int] = _node.selection.get_selected_faces()
	if not _takes_faces or _node.selection.get_mode() != SelectionManager.Mode.FACE \
			or faces.size() == _node.go_build_mesh.faces.size():
		return []
	return faces


## What is kept now.  Selected faces cannot be split into two meshes.
func _kept() -> Keep:
	return Keep.JOINED if _keep == Keep.BOTH and not _faces.is_empty() else _keep


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

## Route a viewport event to the tool.  Returns 1 when it was consumed.  Mouse motion
## only is during a drag, so camera navigation keeps working.
func handle_input(camera: Camera3D, event: InputEvent) -> int:
	if not is_instance_valid(_node) or _node.go_build_mesh == null:
		return 0
	if camera != null:
		_last_camera = camera
	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	if camera == null:
		return 0
	if event is InputEventMouseMotion:
		return _handle_motion(camera, event as InputEventMouseMotion)
	if event is InputEventMouseButton:
		return _handle_button(camera, event as InputEventMouseButton)
	return 0


func _handle_key(key: InputEventKey) -> int:
	if not key.pressed or key.echo or key.ctrl_pressed or key.alt_pressed:
		return 0
	match key.keycode:
		KEY_ESCAPE:
			if _has_line:
				drop_line()
			else:
				cancel()
		KEY_ENTER, KEY_KP_ENTER:
			if _commit():
				cancel()
		KEY_SPACE:
			_commit()
		KEY_X:
			if not key.shift_pressed:
				return 0
			if _has_line:
				_keep = ((_kept() + 1) % _keep_count) as Keep
				_refresh_preview()
		KEY_C:
			if _has_line:
				_cap = not _cap
				_refresh_preview()
		KEY_F, KEY_G:
			_turns += 1 if key.keycode == KEY_F else -1
			_refresh_preview()
		_:
			return 0
	return 1


func _handle_button(camera: Camera3D, event: InputEventMouseButton) -> int:
	if event.button_index != MOUSE_BUTTON_LEFT:
		return 0
	if event.pressed:
		_begin_drag(camera, event.position, event.ctrl_pressed)
	else:
		_drag = Drag.NONE
	return 1


func _handle_motion(camera: Camera3D, event: InputEventMouseMotion) -> int:
	if _drag != Drag.NONE and not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_drag = Drag.NONE  # The release happened outside the viewport.
	if _drag == Drag.NONE:
		var surface: Plane = _surface_at(camera, event.position)
		_hover_normal = surface.normal
		_hover = _snapped(
				_cast(camera, event.position, surface), surface, event.ctrl_pressed)
		return 0
	_drag_to(_cast(camera, event.position, _surface), event.ctrl_pressed)
	return 1


func _begin_drag(camera: Camera3D, screen_pos: Vector2, free: bool) -> void:
	if _has_line:
		_drag = _part_at(camera, screen_pos)
		if _drag != Drag.NONE:
			_grab_point = _cast(camera, screen_pos, _surface)
			_grab_start = _start
			_grab_end = _end
			return
	var surface: Plane = _surface_at(camera, screen_pos)
	var point: Vector3 = _cast(camera, screen_pos, surface)
	if not point.is_finite():
		return
	drop_line()
	_surface = surface
	_start = _snapped(point, surface, free)
	_end = _start
	_drag = Drag.NEW_LINE


## Move the grabbed part to [param point], given on the line's surface.
func _drag_to(point: Vector3, free: bool) -> void:
	if not point.is_finite():
		return
	var start: Vector3 = _start
	var end: Vector3 = _end
	match _drag:
		Drag.NEW_LINE, Drag.END:
			end = _snapped(point, _surface, free)
		Drag.START:
			start = _snapped(point, _surface, free)
		Drag.WHOLE:
			if not _grab_point.is_finite():
				return
			start = _snapped(_grab_start + point - _grab_point, _surface, free)
			end = _grab_end + start - _grab_start
	if start.is_equal_approx(end):
		return
	if _has_line and start == _start and end == _end:
		return
	_start = start
	_end = end
	_has_line = true
	_refresh_preview()


## Hand the result to the owner and get ready for the next line.
func _commit() -> bool:
	if not _has_line or not _cuts or _drag != Drag.NONE:
		return false
	var plane: Plane = _turned_plane()
	var keep: Keep = _kept()
	var faces: Array[int] = _faces
	drop_line()
	if _commit_fn.is_valid():
		_commit_fn.call(plane, keep, _cap, faces)
	return true


# ---------------------------------------------------------------------------
# Geometry
# ---------------------------------------------------------------------------

## The plane through a line that goes straight into the surface it was drawn on.
static func clip_plane(start: Vector3, end: Vector3, surface_normal: Vector3) -> Plane:
	return Plane(surface_normal.cross(end - start).normalized(), start)


## The plane of the present line, with its turns around the line.
func _turned_plane() -> Plane:
	return clip_plane(_start, _end,
			_surface.normal.rotated((_end - _start).normalized(), _turns * PI * 0.5))


## [param world_plane] in [param node]'s mesh space, facing the part to keep.
static func local_plane(
		node: GoBuildMeshInstance, world_plane: Plane, keep: Keep) -> Plane:
	var plane: Plane = node.global_transform.affine_inverse() * world_plane
	return -plane if keep == Keep.BACK else plane


func _snapped(point: Vector3, plane: Plane, is_ctrl_held: bool) -> Vector3:
	var step: float = grid.step(is_ctrl_held)
	if step == 0.0 or not point.is_finite():
		return point
	return GoBuildTransformHelpers.snap_to_plane_grid(point, plane, step)


static func _cast(camera: Camera3D, screen_pos: Vector2, plane: Plane) -> Vector3:
	var hit: Variant = plane.intersects_ray(
			camera.project_ray_origin(screen_pos), camera.project_ray_normal(screen_pos))
	return Vector3.INF if hit == null else hit


## World plane a line started at [param screen_pos] is drawn on.
func _surface_at(camera: Camera3D, screen_pos: Vector2) -> Plane:
	var mesh: GoBuildMesh = _node.go_build_mesh
	if camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		var fi: int = PickingHelper.find_nearest_face(camera, screen_pos, _node, mesh, true)
		if fi != -1:
			var face: GoBuildFace = mesh.faces[fi]
			return _node.global_transform * Plane(
					mesh.compute_face_normal(face), mesh.vertices[face.vertex_indices[0]])
		if _has_line:
			return _surface
	var facing: Vector3 = camera.global_basis.z
	var axis: int = facing.abs().max_axis_index()
	var normal := Vector3.ZERO
	normal[axis] = signf(facing[axis])
	return Plane(normal, _node.global_transform * mesh.compute_aabb().get_center())


## Which part of the line is under [param screen_pos].
func _part_at(camera: Camera3D, screen_pos: Vector2) -> Drag:
	if camera.is_position_behind(_start) or camera.is_position_behind(_end):
		return Drag.NONE
	var start: Vector2 = camera.unproject_position(_start)
	var end: Vector2 = camera.unproject_position(_end)
	if screen_pos.distance_to(end) <= _GRAB_PX:
		return Drag.END
	if screen_pos.distance_to(start) <= _GRAB_PX:
		return Drag.START
	if PickingHelper.point_to_segment_dist(screen_pos, start, end) <= _GRAB_PX:
		return Drag.WHOLE
	return Drag.NONE


# ---------------------------------------------------------------------------
# Preview
# ---------------------------------------------------------------------------

## Show the outcome on the node.
func _refresh_preview() -> void:
	if not _has_line:
		return
	if _snapshot.is_empty():
		_snapshot = _node.go_build_mesh.take_snapshot()
		_faces = _selected_faces()
	var plane: Plane = local_plane(
			_node, _turned_plane(), _kept())
	var preview := GoBuildMesh.new()
	preview.restore_snapshot(_snapshot)
	_cuts = _change_preview(preview, plane)
	_node.show_preview(preview)


## Turn [param preview], a copy of the mesh, into the outcome.  [param plane] is in mesh
## space, facing the part to keep.  Returns whether the line can be applied.
func _change_preview(preview: GoBuildMesh, plane: Plane) -> bool:
	# Keeping both parts looks the same as before the clip.
	if _keep == Keep.BOTH or _keep == Keep.JOINED:
		return ClipOperation.can_apply(preview, plane, _faces)
	return ClipOperation.apply(
			preview, plane, _cap, _node.global_transform, _faces.duplicate())


## Screen-space data for [method CutOverlay.draw], or [code]{}[/code] when idle.
func overlay_data() -> Dictionary:
	if not is_instance_valid(_node) or not is_instance_valid(_last_camera):
		return {}
	var data: Dictionary = {"valid": _cuts or not _has_line, "hint": hint_text()}
	if _has_line:
		if _last_camera.is_position_behind(_start) or _last_camera.is_position_behind(_end):
			return data
		data["has_anchor"] = true
		data["anchor"] = _last_camera.unproject_position(_start)
		data["has_cursor"] = true
		data["cursor"] = _last_camera.unproject_position(_end)
	elif _hover.is_finite():
		data["has_cursor"] = true
		data["cursor"] = _last_camera.unproject_position(_hover)
	return data


func hint_text() -> String:
	if not _has_line:
		return "Clip — Drag a line across the %s | %s | Esc: exit" % [
				"mesh" if _selected_faces().is_empty() else "selected faces", grid.hint()]
	return "Clip%s — Keep: %s (Shift+X)%s | %s%s" % [
			"" if _faces.is_empty() else " selected faces",
			["front", "back", "both as two meshes", "both as one mesh"][_kept()],
			"" if _kept() == Keep.JOINED else " | Cap: %s (C)" % ("on" if _cap else "off"),
			grid.hint(), " | F/G: turn | Enter: apply | Space: apply and continue | Esc: cancel"]

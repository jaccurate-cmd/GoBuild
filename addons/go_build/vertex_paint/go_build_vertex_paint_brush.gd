## Handles interactive vertex colour painting in the 3D viewport.
##
## Owned by [GoBuildPlugin]. Receives mouse events forwarded from
## [method EditorPlugin._forward_3d_gui_input] when the painter panel is
## active.  Manages brush strokes (mousedown → mousemove → mouseup) as
## single undo actions.
##
## Stroke flow:
##   1. mousedown → take snapshot, record start position
##   2. mousemove → find vertices within brush radius, apply paint
##   3. mouseup → commit undo action, restore snapshot on undo
##
## Also handles the eyedropper (Alt+click) and draws the brush cursor
## overlay in the viewport.
##
## The brush uses [class_name PickingHelper] for raycasting and
## [class_name VertexColorOperation] for applying paint.
@tool
class_name GoBuildVertexPaintBrush
extends RefCounted

## Emitted before a stroke changes the mesh.
signal stroke_starting

# Self-preloads — dependency order.
const _MESH_SCRIPT_PB       := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MESH_INST_SCRIPT_PB := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _HELPERS_SCRIPT_PB   := \
		preload("res://addons/go_build/core/go_build_transform_helpers.gd")
const _VC_OP_SCRIPT_PB      := \
		preload("res://addons/go_build/mesh/operations/vertex_color_operation.gd")

## Faces nearer than this to a right angle with the painted one count as turned away.
const _MIN_FACING := 0.001

var _plugin: EditorPlugin = null
var _painter: GoBuildVertexPainter = null
var _active: bool = false
var _node: GoBuildMeshInstance = null   # That the stroke is on.
var _snapshot: Dictionary = {}
var _painted_vertices: Dictionary = {}  # As for paint_vertices().
var _painted_way: Array = []   # Colour, blend mode, channels and target of _painted_vertices.
var _has_painted: bool = false
var _normals: Dictionary = {}   # Face → normal, as far as the stroke needed them.
var _limit: Dictionary = {}   # The vertices that the stroke may paint, or empty for all.
var _cursor_screen_pos: Vector2 = Vector2.INF
var _cursor_world_pos: Vector3 = Vector3.INF
var _mouse_2d_pos: Vector2 = Vector2.INF

# Resize/strength interaction state.
# Uses MOUSE_MODE_CAPTURED for infinite-scroll style resizing.
# Events are routed through plugin._input() (not _forward_3d_gui_input)
# because CAPTURED mode stops viewport event forwarding.
var _resizing_radius: bool = false
var _resizing_strength: bool = false
var _resize_origin: Vector2 = Vector2.INF
var _resize_warp_pending: bool = false
var _saved_mouse_mode: int = Input.MOUSE_MODE_VISIBLE


## Begin a paint stroke on [param node].  Takes a snapshot for undo and enters preview mode.
func begin_stroke(node: GoBuildMeshInstance) -> void:
	cancel_stroke()
	if node == null or node.go_build_mesh == null:
		return
	stroke_starting.emit()
	_node = node
	_snapshot = node.begin_edit()
	_has_painted = false
	_limit = selected_vertices(node) \
			if _painter != null and _painter.is_limited_to_selection() else {}
	_active = true
	node.begin_preview()
	node.bake_preview()


## Apply paint at the given world position, with the colour, blend mode, channels and
## strength of the painter panel.  [param hardness] is as for [method vertices_in_brush].
##
## Unless [param facing] is zero, only vertices with a face turned to that direction in mesh
## space, so that the far side of a thin wall is left alone.
##
## One stroke changes a vertex by no more than the strength, however often it passes over it.
## Another stroke goes on from there.
func paint_at(
		node: GoBuildMeshInstance,
		world_pos: Vector3,
		radius: float,
		color: Color,
		blend_mode: int,
		channel_mask: int,
		strength: float,
		target: int = _VC_OP_SCRIPT_PB.TargetChannel.COLOR,
		hardness: float = 1.0,
		facing: Vector3 = Vector3.ZERO,
) -> void:
	if not _active or node == null or node != _node or node.go_build_mesh == null:
		return
	var way: Array = [color, blend_mode, channel_mask, target]
	if way != _painted_way:  # Changed with a key during the stroke: go on from the new colours.
		_painted_way = way
		_painted_vertices.clear()
	var mesh: GoBuildMesh = node.go_build_mesh
	var local_pos: Vector3 = node.to_local(world_pos)
	var amounts: Dictionary = vertices_in_brush(
			mesh, local_pos, local_radius(node, radius), hardness, _limit)
	if not facing.is_zero_approx():
		leave_out_turned_away(mesh, amounts, facing, _normals)
	for vi: int in amounts:
		amounts[vi] *= strength
	if paint_vertices(
			mesh, amounts, color, blend_mode, channel_mask, _painted_vertices, target):
		_has_painted = true
		node.bake_preview()


## The brush [param radius] in the space of [param node].
static func local_radius(node: Node3D, radius: float) -> float:
	var size: Vector3 = node.scale.abs()   # Mirrored nodes have negative scales.
	var average: float = (size.x + size.y + size.z) / 3.0
	return radius / average if average > 0.001 else radius


## The vertices within [param reach] of [param local_pos], as vertex → how much the
## brush affects it.  That is 1 up to [param hardness] of the radius, from 0 to 1, and falls to
## 0 at its edge.  Unless [param limit] is empty, only vertices that are in it.
static func vertices_in_brush(
		mesh: GoBuildMesh, local_pos: Vector3, reach: float,
		hardness: float = 1.0, limit: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {}
	var hard_radius: float = reach * hardness
	for vi: int in mesh.vertices.size():
		var distance: float = mesh.vertices[vi].distance_to(local_pos)
		if distance > reach or not (limit.is_empty() or limit.has(vi)) \
				or mesh.is_vertex_hidden(vi):
			continue
		result[vi] = 1.0 if distance <= hard_radius \
				else inverse_lerp(reach, hard_radius, distance)
	return result


## Erase the vertices from [param amounts] that have no visible face turned to
## [param facing].  [param normals] keeps the normals of faces for the next call.
static func leave_out_turned_away(
		mesh: GoBuildMesh, amounts: Dictionary, facing: Vector3, normals: Dictionary) -> void:
	for vi: int in amounts.keys():
		var is_turned_to: bool = false
		for fi: int in mesh.faces_of_vertex(vi):
			if mesh.faces[fi].hidden:
				continue
			if not normals.has(fi):
				normals[fi] = mesh.compute_face_normal(mesh.faces[fi])
			if facing.dot(normals[fi]) > _MIN_FACING:
				is_turned_to = true
				break
		if not is_turned_to:
			amounts.erase(vi)


## Paint the vertices of [param amounts], which maps each to how much, from 0 to 1.
##
## [param painted_vertices] holds what the stroke did so far, as vertex → its colour before the
## stroke and the largest amount.  A vertex only changes when its amount grows.
## Returns whether any colour changed.
static func paint_vertices(
		mesh: GoBuildMesh,
		amounts: Dictionary,
		color: Color,
		blend_mode: int,
		channel_mask: int,
		painted_vertices: Dictionary = {},
		target: int = _VC_OP_SCRIPT_PB.TargetChannel.COLOR,
) -> bool:
	if amounts.is_empty():
		return false
	_VC_OP_SCRIPT_PB._ensure_channel(mesh, target as _VC_OP_SCRIPT_PB.TargetChannel)
	var colors: Array[Color] = _VC_OP_SCRIPT_PB._get_channel(
			mesh, target as _VC_OP_SCRIPT_PB.TargetChannel)
	var changed: bool = false
	for vi: int in amounts:
		var amount: float = amounts[vi]
		var before: Array = painted_vertices.get(vi, [])
		if amount <= (before[1] if before else 0.0):
			continue
		var original: Color = before[0] if before else colors[vi]
		if target == _VC_OP_SCRIPT_PB.TargetChannel.COLOR:
			original = original.clamp()   # Older meshes can have white above 1.
		painted_vertices[vi] = [original, amount]
		var blended: Color = _VC_OP_SCRIPT_PB._blend(
				original, color, blend_mode, channel_mask, amount)
		if blended != colors[vi]:
			colors[vi] = blended
			changed = true
	return changed


## The vertices that belong to the selection of [param node], as a set.  Of selected faces only
## their own corners, and of selected vertices and edges also those in the same place.
static func selected_vertices(node: GoBuildMeshInstance) -> Dictionary:
	var selection: SelectionManager = node.selection
	var result: Dictionary = {}
	for vi: int in GoBuildTransformHelpers.vertices_of(
			node.go_build_mesh, SelectionManager.Mode.FACE, selection.get_selected_faces()) \
			if selection.get_mode() == SelectionManager.Mode.FACE \
			else GoBuildTransformHelpers.get_affected_vertex_indices(node):
		result[vi] = true
	return result


## End the paint stroke.  Commits an undo action that restores the snapshot, unless nothing
## was painted.
func end_stroke(ur: EditorUndoRedoManager) -> void:
	if not (_active and _has_painted and is_instance_valid(_node)):
		cancel_stroke()
		return
	_node.end_preview()
	_node.bake()
	ur.create_action("Paint Vertex Color")
	ur.add_do_method(_node, "restore_and_bake", _node.go_build_mesh.take_snapshot())
	ur.add_undo_method(_node, "restore_and_bake", _snapshot)
	ur.commit_action()
	_forget_stroke()


## Take back the stroke without an undo action.  Does nothing without one.
func cancel_stroke() -> void:
	if _active and is_instance_valid(_node) and _node.go_build_mesh != null:
		_node.go_build_mesh.restore_snapshot(_snapshot)
		_node.end_preview()
		_node.bake()
	_forget_stroke()


func _forget_stroke() -> void:
	_active = false
	_node = null
	_snapshot = {}
	_painted_vertices.clear()
	_normals.clear()


func is_active() -> bool:
	return _active


func setup(plugin: EditorPlugin, painter: GoBuildVertexPainter) -> void:
	_plugin = plugin
	_painter = painter
	_painter.interrupted.connect(_on_interrupted)


# ---------------------------------------------------------------------------
# Input handling — called from [method EditorPlugin._forward_3d_gui_input]
# ---------------------------------------------------------------------------

## Handle a 3D viewport input event for painting.
## Returns non-zero if the event was consumed.
func handle_input(camera: Camera3D, event: InputEvent, node: GoBuildMeshInstance) -> int:
	if node == null or node.go_build_mesh == null or _painter == null:
		return 0
	if not _painter.is_paint_mode():
		_cursor_world_pos = Vector3.INF
		_cursor_screen_pos = Vector2.INF
		return 0
	if event is InputEventKey:
		return _handle_key(event)
	if event is InputEventMouseMotion:
		return _handle_motion(camera, event, node)
	if event is InputEventMouseButton:
		return _handle_click(camera, event, node)
	return 0


func _handle_key(event: InputEvent) -> int:
	var ek: InputEventKey = event as InputEventKey
	if ek.pressed and not ek.echo:
		if ek.keycode == KEY_A and ek.shift_pressed:
			_cycle_blend_mode()
			return 1
		# Alt+S = resize radius, Alt+D = resize strength.
		# Hold the key and drag mouse to adjust; release the key to confirm.
		if ek.keycode == KEY_S and ek.alt_pressed:
			_capture_mouse()
			_resizing_radius = true
			return 1
		if ek.keycode == KEY_D and ek.alt_pressed:
			_capture_mouse()
			_resizing_strength = true
			return 1
	elif not ek.pressed:
		if ek.keycode == KEY_S and _resizing_radius:
			_resizing_radius = false
			_release_mouse()
			return 1
		if ek.keycode == KEY_D and _resizing_strength:
			_resizing_strength = false
			_release_mouse()
			return 1
	return 0


func _handle_motion(camera: Camera3D, event: InputEvent, node: GoBuildMeshInstance) -> int:
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	# During resize, use relative deltas only (cursor is captured).
	# Discard the first motion after capture (warp artefact).
	if _resizing_radius or _resizing_strength:
		if _resize_warp_pending:
			_resize_warp_pending = false
			return 1
		# X axis increases value, Y axis (up) also increases value.
		var dx: float = mm.relative.x * 0.002
		var dy: float = -mm.relative.y * 0.002
		var delta: float = dx + dy
		if _resizing_radius:
			_painter.set_brush_radius(clampf(
					_painter.get_brush_radius() + delta, 0.01, 10.0))
		if _resizing_strength:
			_painter.set_brush_strength(clampf(
					_painter.get_brush_strength() + delta, 0.0, 1.0))
		return 1
	_mouse_2d_pos = mm.position
	if _active and not mm.button_mask & MOUSE_BUTTON_MASK_LEFT:   # Released elsewhere.
		end_stroke(_plugin.get_undo_redo())
	var hit: Dictionary = PickingHelper.nearest_face_hit(
			camera, mm.position, node, node.go_build_mesh, true)
	_cursor_world_pos = node.to_global(hit["point"]) if hit["face"] >= 0 else Vector3.INF
	if _active and hit["face"] >= 0:
		_paint_brush_dab(node, hit)
		return 1
	# Let camera navigation (right/middle click) pass through.
	# Left-button drag is handled by _handle_click.
	return 0


func _handle_click(camera: Camera3D, event: InputEvent, node: GoBuildMeshInstance) -> int:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return 0
	if mb.pressed:
		if is_resizing():
			return 1
		if Input.is_key_pressed(KEY_ALT):
			_eyedrop(camera, mb.position, node)
			return 1
		begin_stroke(node)
		var hit: Dictionary = PickingHelper.nearest_face_hit(
				camera, mb.position, node, node.go_build_mesh, true)
		if hit["face"] >= 0:
			_paint_brush_dab(node, hit)
	else:
		end_stroke(_plugin.get_undo_redo())
	return 1


## Clear stored cursor position (call when the edited node changes or painter hides).
func clear_cursor() -> void:
	_cursor_world_pos = Vector3.INF
	_cursor_screen_pos = Vector2.INF


func get_cursor_world_pos() -> Vector3:
	return _cursor_world_pos


func get_cursor_screen_pos() -> Vector2:
	return _cursor_screen_pos


func get_mouse_2d_pos() -> Vector2:
	# During resize, freeze the overlay at the origin so the circle stays still.
	if _resizing_radius or _resizing_strength:
		if _resize_origin != Vector2.INF:
			return _resize_origin
	return _mouse_2d_pos


# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

## Paint a single dab at [param hit], from [method PickingHelper.nearest_face_hit], using the
## current painter settings.
func _paint_brush_dab(node: GoBuildMeshInstance, hit: Dictionary) -> void:
	var mesh: GoBuildMesh = node.go_build_mesh
	paint_at(
		node, node.to_global(hit["point"]),
		_painter.get_brush_radius(),
		_painter.get_paint_color(),
		_painter.get_blend_mode(),
		_painter.get_channel_mask(),
		_painter.get_brush_strength(),
		_painter.get_target_channel(),
		_painter.get_brush_hardness(),
		Vector3.ZERO if _painter.paints_back_faces() \
				else mesh.compute_face_normal(mesh.faces[hit["face"]]),
	)


## Sample the vertex colour at the nearest vertex to [param screen_pos]
## and push it into the painter's colour picker.
func _eyedrop(camera: Camera3D, screen_pos: Vector2, node: GoBuildMeshInstance) -> void:
	if node == null or node.go_build_mesh == null:
		return
	var gbm: GoBuildMesh = node.go_build_mesh
	var vi: int = PickingHelper.find_nearest_vertex(
		camera, screen_pos, node, gbm)
	var target: int = _painter.get_target_channel() as _VC_OP_SCRIPT_PB.TargetChannel
	var arr: Array[Color] = _VC_OP_SCRIPT_PB._get_channel(gbm, target)
	if vi < 0 or vi >= arr.size():
		return
	_painter.set_paint_color(arr[vi])


## Cycle through blend modes: Mix → Add → Subtract → Multiply → Mix…
func _cycle_blend_mode() -> void:
	var current: int = _painter.get_blend_mode()
	var modes: Array[int] = [
		_VC_OP_SCRIPT_PB.BlendMode.MIX,
		_VC_OP_SCRIPT_PB.BlendMode.ADD,
		_VC_OP_SCRIPT_PB.BlendMode.SUBTRACT,
		_VC_OP_SCRIPT_PB.BlendMode.MULTIPLY,
	]
	var idx: int = modes.find(current)
	if idx < 0 or idx >= modes.size() - 1:
		_painter.set_blend_mode(modes[0])
	else:
		_painter.set_blend_mode(modes[idx + 1])


## Whether the user is currently resizing the brush radius (F held).
func is_resizing_radius() -> bool:
	return _resizing_radius


## Whether the user is currently adjusting brush strength (S held).
func is_resizing_strength() -> bool:
	return _resizing_strength


## Whether the user is currently resizing the brush radius or strength.
func is_resizing() -> bool:
	return _resizing_radius or _resizing_strength


## Keep the mouse in place while a key to adjust the brush is held.
func _capture_mouse() -> void:
	if is_resizing():   # The other key did already.
		return
	_resize_origin = _mouse_2d_pos
	_resize_warp_pending = true
	_saved_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Let go of the mouse once neither key is held.
func _release_mouse() -> void:
	if is_resizing():
		return
	_resize_origin = Vector2.INF
	Input.mouse_mode = _saved_mouse_mode


func _on_interrupted() -> void:
	cancel_stroke()
	if is_resizing():
		_resizing_radius = false
		_resizing_strength = false
		_release_mouse()

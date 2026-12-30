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
extends GoBuildBrush

# Self-preloads — dependency order.
const _BRUSH_SCRIPT_PB      := preload("res://addons/go_build/core/go_build_brush.gd")
const _MESH_SCRIPT_PB       := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MESH_INST_SCRIPT_PB := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _HELPERS_SCRIPT_PB   := \
		preload("res://addons/go_build/core/go_build_transform_helpers.gd")
const _VC_OP_SCRIPT_PB      := \
		preload("res://addons/go_build/mesh/operations/vertex_color_operation.gd")

## Faces nearer than this to a right angle with the painted one count as turned away.
const _MIN_FACING := 0.001

var _painter: GoBuildVertexPainter = null
var _painted_vertices: Dictionary = {}  # As for paint_vertices().
var _painted_way: Array = []   # Colour, blend mode, channels and target of _painted_vertices.
var _normals: Dictionary = {}   # Face → normal, as far as the stroke needed them.
var _limit: Dictionary = {}   # The vertices that the stroke may paint, or empty for all.

func _begin(node: GoBuildMeshInstance) -> void:
	_limit = selected_vertices(node) \
			if _painter != null and _painter.is_limited_to_selection() else {}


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
		_has_changed = true
		node.bake_preview()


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


func _forget_stroke() -> void:
	super()
	_painted_vertices.clear()
	_normals.clear()


func setup(plugin: EditorPlugin, painter: GoBuildVertexPainter) -> void:
	_painter = painter
	_setup_brush(plugin, painter, "Paint Vertex Color")


func is_on() -> bool:
	return _painter != null and _painter.is_paint_mode()


func handle_shortcut(key: InputEventKey) -> bool:
	if not key.alt_pressed:
		return false
	match key.keycode:
		KEY_Q: _painter.toggle_channel_r()
		KEY_W: _painter.toggle_channel_g()
		KEY_E: _painter.toggle_channel_b()
		KEY_R: _painter.toggle_channel_a()
		KEY_T: _painter.toggle_isolate()
		KEY_1: _painter.select_target_channel(0)
		KEY_2: _painter.select_target_channel(1)
		KEY_3: _painter.select_target_channel(2)
		KEY_4: _painter.select_target_channel(3)
		KEY_5: _painter.select_target_channel(4)
		_: return false
	return true


func _handle_key(event: InputEventKey) -> int:
	if event.pressed and not event.echo and event.keycode == KEY_A and event.shift_pressed:
		_cycle_blend_mode()
		return 1
	return super(event)


func _begins_at(camera: Camera3D, event: InputEventMouse, node: GoBuildMeshInstance) -> bool:
	if Input.is_key_pressed(KEY_ALT):
		_eyedrop(camera, event.position, node)
		return false
	return true


func _get_info() -> PackedStringArray:
	var line: String = "Paint | %s | %s" % [
			["Mix", "Add", "Subtract", "Multiply"][_painter.get_blend_mode()], _settings_text()]
	if _painter.is_limited_to_selection():
		line += _limit_text()
	return [line, "Alt+Click=Eyedropper  Alt+S=Size  Alt+D=Strength  Shift+A=Cycle Blend",
			"Alt+Q/W/E/R=Channels  Alt+T=Isolate  Alt+1-5=Target"]


# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

## Paint a single dab at [param hit], from [method PickingHelper.nearest_face_hit], using the
## current painter settings.
func _stroke_to(
		_camera: Camera3D, _event: InputEventMouse, node: GoBuildMeshInstance, hit: Dictionary,
) -> void:
	if hit["face"] < 0:
		return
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

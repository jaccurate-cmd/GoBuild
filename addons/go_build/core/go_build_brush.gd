## A brush that works on the edited mesh in the 3D view.
##
## Owns what all brushes have in common: the stroke, which previews its changes and is one undo
## step, the keys that change the size and the strength, and the cursor.  What a brush does is up
## to the class that extends this.
@tool
class_name GoBuildBrush
extends RefCounted

## Emitted before a stroke changes the mesh.
signal stroke_starting

# Self-preloads — dependency order.
const _MESH_INST_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _PICKING_SCRIPT := preload("res://addons/go_build/core/picking_helper.gd")

const _FONT_SIZE: int = 12
const _MARGIN: float = 8.0

var _plugin: EditorPlugin = null
## The panel with the settings of the brush.  It has [code]get_brush_radius[/code],
## [code]set_brush_radius[/code], the same for the strength, [code]get_brush_hardness[/code], and
## the signal [code]interrupted[/code] for when the brush is put away.
var _settings: Control = null
var _title: String = ""
var _active: bool = false
var _node: GoBuildMeshInstance = null   # That the stroke is on.
var _snapshot: Dictionary = {}
var _has_changed: bool = false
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


# ---------------------------------------------------------------------------
# For each kind of brush
# ---------------------------------------------------------------------------

## Whether this brush is in use.
func is_on() -> bool:
	return false


## Handle a key while the brush is in use, before the editor's own shortcuts.  Returns whether
## it meant anything.
func handle_shortcut(_key: InputEventKey) -> bool:
	return false


## Whether a click there begins a stroke.
func _begins_at(
		_camera: Camera3D, _event: InputEventMouse, _on: GoBuildMeshInstance) -> bool:
	return true


## Called when a stroke begins on [param _on].
func _begin(_on: GoBuildMeshInstance) -> void:
	pass


## Go on with the stroke to [param _hit], from [method PickingHelper.nearest_face_hit].  Its
## face is -1 beside the mesh.  Set [member _has_changed] if that changed the mesh.
func _stroke_to(
		_camera: Camera3D, _event: InputEventMouse, _on: GoBuildMeshInstance, _hit: Dictionary,
) -> void:
	pass


## The mesh to look for the surface under the mouse in.
func _get_picked_mesh(node: GoBuildMeshInstance) -> GoBuildMesh:
	return node.go_build_mesh


## The lines to show in the corner of the view.
func _get_info() -> PackedStringArray:
	return []


## Draw below the circle of the brush.
func _draw_below(_overlay: Control, _camera: Camera3D, _on: GoBuildMeshInstance) -> void:
	pass


func _get_color() -> Color:
	return Color.WHITE


# ---------------------------------------------------------------------------
# Strokes
# ---------------------------------------------------------------------------

func _setup_brush(plugin: EditorPlugin, settings: Control, title: String) -> void:
	_plugin = plugin
	_settings = settings
	_title = title
	settings.connect("interrupted", _on_interrupted)


## Begin a stroke on [param node].  Takes a snapshot for undo and enters preview mode.
func begin_stroke(node: GoBuildMeshInstance) -> void:
	cancel_stroke()
	if node == null or node.go_build_mesh == null:
		return
	stroke_starting.emit()
	_node = node
	_snapshot = node.begin_edit()
	_has_changed = false
	_begin(node)
	_active = true
	node.begin_preview()
	node.bake_preview()


## End the stroke.  Commits an undo action that restores the snapshot, unless nothing changed.
func end_stroke(ur: EditorUndoRedoManager) -> void:
	if not (_active and _has_changed and is_instance_valid(_node)):
		cancel_stroke()
		return
	_node.end_preview()
	_node.bake()
	ur.create_action(_title)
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


func is_active() -> bool:
	return _active


## The brush [param radius] in the space of [param node].
static func local_radius(node: Node3D, radius: float) -> float:
	var size: Vector3 = node.scale.abs()   # Mirrored nodes have negative scales.
	var average: float = (size.x + size.y + size.z) / 3.0
	return radius / average if average > 0.001 else radius


# ---------------------------------------------------------------------------
# Input handling — called from [method EditorPlugin._forward_3d_gui_input]
# ---------------------------------------------------------------------------

## Handle a 3D viewport input event.  Returns non-zero if the event was consumed.
func handle_input(camera: Camera3D, event: InputEvent, node: GoBuildMeshInstance) -> int:
	if node == null or node.go_build_mesh == null:
		return 0
	if not is_on():
		clear_cursor()
		return 0
	if event is InputEventKey:
		return _handle_key(event)
	if event is InputEventMouseMotion:
		return _handle_motion(camera, event, node)
	if event is InputEventMouseButton:
		return _handle_click(camera, event, node)
	return 0


# Alt+S = resize radius, Alt+D = resize strength.
# Hold the key and drag mouse to adjust; release the key to confirm.
func _handle_key(event: InputEventKey) -> int:
	if event.pressed and not event.echo and event.alt_pressed \
			and event.keycode in [KEY_S, KEY_D]:
		_capture_mouse()
		if event.keycode == KEY_S:
			_resizing_radius = true
		else:
			_resizing_strength = true
		return 1
	if not event.pressed:
		if event.keycode == KEY_S and _resizing_radius:
			_resizing_radius = false
			_release_mouse()
			return 1
		if event.keycode == KEY_D and _resizing_strength:
			_resizing_strength = false
			_release_mouse()
			return 1
	return 0


func _handle_motion(
		camera: Camera3D, event: InputEventMouseMotion, node: GoBuildMeshInstance) -> int:
	# During resize, use relative deltas only (cursor is captured).
	# Discard the first motion after capture (warp artefact).
	if is_resizing():
		if _resize_warp_pending:
			_resize_warp_pending = false
			return 1
		# X axis increases value, Y axis (up) also increases value.
		var delta: float = (event.relative.x - event.relative.y) * 0.002
		if _resizing_radius:
			_settings.set_brush_radius(clampf(
					_settings.get_brush_radius() + delta, 0.01, 10.0))
		if _resizing_strength:
			_settings.set_brush_strength(clampf(
					_settings.get_brush_strength() + delta, 0.0, 1.0))
		return 1
	_mouse_2d_pos = event.position
	if _active and not event.button_mask & MOUSE_BUTTON_MASK_LEFT:   # Released elsewhere.
		end_stroke(_plugin.get_undo_redo())
	var hit: Dictionary = _pick(camera, event, node)
	_cursor_world_pos = node.to_global(hit["point"]) if hit["face"] >= 0 else Vector3.INF
	if not _active:
		return 0
	_stroke_to(camera, event, node, hit)
	# Let camera navigation (right/middle click) pass through beside the mesh.
	return 1 if hit["face"] >= 0 else 0


func _handle_click(
		camera: Camera3D, event: InputEventMouseButton, node: GoBuildMeshInstance) -> int:
	if event.button_index != MOUSE_BUTTON_LEFT:
		return 0
	if not event.pressed:
		end_stroke(_plugin.get_undo_redo())
	elif not is_resizing() and _begins_at(camera, event, node):
		begin_stroke(node)
		_stroke_to(camera, event, node, _pick(camera, event, node))
	return 1


func _pick(camera: Camera3D, event: InputEventMouse, node: GoBuildMeshInstance) -> Dictionary:
	return PickingHelper.nearest_face_hit(
			camera, event.position, node, _get_picked_mesh(node), true)


## Whether the user is currently resizing the brush radius (Alt+S held).
func is_resizing_radius() -> bool:
	return _resizing_radius


## Whether the user is currently adjusting brush strength (Alt+D held).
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


# ---------------------------------------------------------------------------
# Cursor
# ---------------------------------------------------------------------------

## Clear stored cursor position (call when the edited node changes or the brush is put away).
func clear_cursor() -> void:
	_cursor_world_pos = Vector3.INF


func get_cursor_world_pos() -> Vector3:
	return _cursor_world_pos


func get_mouse_2d_pos() -> Vector2:
	# During resize, freeze the overlay at the origin so the circle stays still.
	if is_resizing() and _resize_origin != Vector2.INF:
		return _resize_origin
	return _mouse_2d_pos


## Draw a circle as large as the brush is on [param node].  Beside the mesh, where that is not
## known, a simpler one at the mouse.
func draw_cursor(overlay: Control, camera: Camera3D, node: GoBuildMeshInstance) -> void:
	var at: Vector2 = get_mouse_2d_pos()
	if at == Vector2.INF:
		return
	var radius: float = _settings.get_brush_radius()
	var screen_radius: float = clampf(radius * 20.0, 4.0, 60.0)
	var is_on_mesh: bool = _cursor_world_pos != Vector3.INF
	if is_on_mesh:
		_draw_below(overlay, camera, node)
		var side: Vector3 = node.to_global(node.to_local(_cursor_world_pos)
				+ Vector3(local_radius(node, radius), 0.0, 0.0))
		screen_radius = clampf(camera.unproject_position(_cursor_world_pos).distance_to(
				camera.unproject_position(side)), 4.0, 400.0)
	overlay.draw_arc(at, screen_radius, 0.0, TAU, 64,
			Color(_get_color(), 0.7 if is_on_mesh else 0.35), 1.5 if is_on_mesh else 1.0, true)
	# The part that works at full strength, or the strength while that is adjusted.
	var inner_radius: float = screen_radius * (_settings.get_brush_strength()
			if _resizing_strength else _settings.get_brush_hardness())
	if inner_radius > 1.0:
		overlay.draw_arc(at, inner_radius, 0.0, TAU, 64,
				Color(1.0, 0.85, 0.35, 0.55 if is_on_mesh else 0.35), 1.0, true)
	_draw_info(overlay)


func _draw_info(overlay: Control) -> void:
	var lines: PackedStringArray = _get_info()
	var at := Vector2(_MARGIN, overlay.size.y - _MARGIN - 18.0 * lines.size())
	for i: int in lines.size():
		var color: Color = Color(0.65, 1.0, 0.65, 0.90) if i == 0 \
				else Color(0.65, 0.85, 1.0, 0.75)
		overlay.draw_string(ThemeDB.fallback_font, at + Vector2.ONE, lines[i],
				HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_SIZE, Color(0.0, 0.0, 0.0, 0.55))
		overlay.draw_string(ThemeDB.fallback_font, at, lines[i],
				HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_SIZE, color)
		at.y += 18.0


func _settings_text() -> String:
	return "R: %.2f | S: %.0f%% | H: %.0f%%" % [_settings.get_brush_radius(),
			_settings.get_brush_strength() * 100.0, _settings.get_brush_hardness() * 100.0]


func _limit_text() -> String:
	var node: GoBuildMeshInstance = _plugin.get("_edited_node") if _plugin != null else null
	return " | Whole mesh, nothing selected" \
			if node == null or node.selection.is_empty() else " | Only selected"

## The keyboard shortcuts of GoBuild: which key does what, and when keys are meant for it.
##
## Some keys are claimed in the global input, ahead of the editor's own shortcuts, see
## [method handle_global].  The others only count in the 3D view, see [method handle_in_view].
## What they do is up to the plugin, the panel and the tools.
@tool
class_name GoBuildShortcuts
extends RefCounted

# Self-preloads — dependency order.
const _SEL_MGR_SCRIPT       := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _GRID_SCRIPT          := preload("res://addons/go_build/core/go_build_grid.gd")
const _NUDGE_SCRIPT         := preload("res://addons/go_build/core/go_build_nudge.gd")
const _LAST_MOVE_SCRIPT     := preload("res://addons/go_build/core/go_build_last_move.gd")
const _HELPERS_SCRIPT       := preload("res://addons/go_build/core/selection_helpers.gd")
const _OBJECT_TOOLS_SCRIPT  := preload("res://addons/go_build/core/go_build_object_tools.gd")
const _PIVOT_SCRIPT         := preload("res://addons/go_build/core/go_build_pivot.gd")
const _DROP_SCRIPT          := preload("res://addons/go_build/core/go_build_drop.gd")
const _GIZMO_PLUGIN_SCRIPT  := preload("res://addons/go_build/core/go_build_gizmo_plugin.gd")
const _PANEL_SCRIPT         := preload("res://addons/go_build/core/go_build_panel.gd")
const _CONTROLLER_SCRIPT    := preload(
		"res://addons/go_build/core/selection_input_controller.gd")

## EditorSettings keys for the four mode-switch shortcuts.
const _SHORTCUT_OBJECT := "gobuild/shortcuts/object_mode"
const _SHORTCUT_VERTEX := "gobuild/shortcuts/vertex_mode"
const _SHORTCUT_EDGE   := "gobuild/shortcuts/edge_mode"
const _SHORTCUT_FACE   := "gobuild/shortcuts/face_mode"

## The script plugin.gd.  Its own functions are called by name, as it has no class name.
var _plugin: EditorPlugin
var _panel: GoBuildPanel
var _gizmo_plugin: GoBuildGizmoPlugin
var _input_controller: SelectionInputController
var _grid: GoBuildGrid
var _last_move: GoBuildLastMove

var _edited_node: GoBuildMeshInstance:
	get: return _plugin.get_edited_node()

var _shortcut_object: Shortcut
var _shortcut_vertex: Shortcut
var _shortcut_edge:   Shortcut
var _shortcut_face:   Shortcut


func _init(
		plugin: EditorPlugin, panel: GoBuildPanel, gizmo_plugin: GoBuildGizmoPlugin,
		input_controller: SelectionInputController, grid: GoBuildGrid,
		last_move: GoBuildLastMove) -> void:
	_plugin = plugin
	_panel = panel
	_gizmo_plugin = gizmo_plugin
	_input_controller = input_controller
	_grid = grid
	_last_move = last_move
	var es := EditorInterface.get_editor_settings()
	_shortcut_object = _require_shortcut(es, _SHORTCUT_OBJECT, KEY_1)
	_shortcut_vertex = _require_shortcut(es, _SHORTCUT_VERTEX, KEY_2)
	_shortcut_edge   = _require_shortcut(es, _SHORTCUT_EDGE,   KEY_3)
	_shortcut_face   = _require_shortcut(es, _SHORTCUT_FACE,   KEY_4)


# ---------------------------------------------------------------------------
# Ahead of the editor
# ---------------------------------------------------------------------------

## Handle a key that has to be claimed in the global _input callback, before the editor's own
## shortcuts get a chance at it.  Returns [code]true[/code] if it was consumed.
func handle_global(key: InputEventKey) -> bool:
	if not key.pressed:
		return false
	# Only arrows repeat while they are held.
	return _handle_nudge(key) or (not key.echo and _handle_global_key(key))


func _handle_global_key(key: InputEventKey) -> bool:
	if _handle_delete(key) or _handle_grid(key) or _handle_preview(key) \
			or _handle_face(key) or _handle_texture(key) \
			or _handle_edge(key) or _handle_vertex(key) or _handle_elements(key) \
			or _handle_pivot(key) or _handle_align(key) or _handle_nodes(key):
		return true
	return _handle_mode_switch(key)


## Handle the arrows, which move the selection, with Shift extrude it, with Alt rotate it and
## with Ctrl line it up.  In Object mode, Shift moves or rotates a copy of the node instead.
## Global because they would otherwise move the focus out of the 3D view.
func _handle_nudge(key: InputEventKey) -> bool:
	if not GoBuildNudge.ARROWS.has(key.keycode) or _edited_node == null \
			or not _viewport_3d_has_focus() \
			or not _mode_takes_keys(_edited_node.selection.get_mode()):
		return false
	var arrow: Vector2i = GoBuildNudge.ARROWS[key.keycode]
	var axes: Array[Vector3] = _plugin.view_axes()
	# What is on top goes the way of the arrow, to the side or away from the viewer.
	var axis: Vector3 = axes[0].cross(axes[1]) if arrow.x != 0 else axes[0]
	var angle: float = -deg_to_rad(_gizmo_plugin.rot_snap_override) * (arrow.x + arrow.y)
	var is_object: bool = _edited_node.selection.get_mode() == SelectionManager.Mode.OBJECT
	match key.get_modifiers_mask():
		KEY_MASK_SHIFT when is_object:
			_last_move.move = (axes[0] * arrow.x + axes[1] * arrow.y) * _grid.size()
			_copy_node(key, func(from: Transform3D) -> Transform3D:
					return from.translated(_last_move.move))
		KEY_MASK_SHIFT | KEY_MASK_ALT when is_object:
			_copy_node(key, func(from: Transform3D) -> Transform3D:
					return Transform3D(from.basis.rotated(axis, angle), from.origin))
		0, KEY_MASK_SHIFT:
			# Each extrusion adds faces, so holding the key does not repeat it.
			if not (key.echo and key.shift_pressed):
				_last_move.move = (axes[0] * arrow.x + axes[1] * arrow.y) * _grid.size()
				GoBuildNudge.move(_edited_node, _last_move.move, key.shift_pressed,
						_plugin.get_undo_redo(), _gizmo_plugin.selection_options.lock_moving)
		KEY_MASK_ALT:
			GoBuildNudge.rotate(_edited_node, axis, angle, _plugin.get_undo_redo(),
					_gizmo_plugin.selection_options.lock_moving)
		KEY_MASK_CTRL when not _mode_takes_keys(SelectionManager.Mode.OBJECT):
			_plugin.line_up(arrow)
		_:
			return false
	return true


## Put a copy of the edited node where [param next] tells, and go on with that one.
func _copy_node(key: InputEventKey, next: Callable) -> void:
	if not key.echo:
		_plugin._select_node(GoBuildObjectTools.copy_nodes(
				[_edited_node], 1, next, _plugin.get_undo_redo())[0])


## Handle the Delete shortcut in the global _input callback so it never reaches
## the Scene dock's "Delete Node(s)" shortcut while a sub-element selection is
## being edited.  Only claims the key while the 3D viewport holds keyboard
## focus, so deleting nodes or files from the docks still works.
## Returns [code]true[/code] if the event was consumed.
func _handle_delete(key: InputEventKey) -> bool:
	if key.keycode != KEY_DELETE:
		return false
	if not _viewport_3d_has_focus():
		return false
	return _handle_delete_key() != 0


## Handle the keys of the grid and the measures, such as [code][[/code] and [code]][/code],
## which step the grid size.  Global so they also work while drawing a shape with nothing
## selected.
func _handle_grid(key: InputEventKey) -> bool:
	if not _viewport_3d_has_focus():
		return false
	match key.get_keycode_with_modifiers():
		KEY_BRACKETLEFT:      _plugin.step_grid(-1)
		KEY_BRACKETRIGHT:     _plugin.step_grid(1)
		KEY_SLASH:            _plugin.toggle_lengths()
		KEY_MASK_ALT | KEY_G: _plugin.toggle_snap()
		_:                    return false
	return true


## Handle the keys of the previews that the panel shows.  Global because no single node is edited
## meanwhile, and because a click on one of its buttons leaves the focus in the panel,
## where Enter would press that button again.
func _handle_preview(key: InputEventKey) -> bool:
	return panel_takes_keys() and _panel.handle_preview_key(key)


## Handle the shortcuts that only exist in Face mode.  Global because H would otherwise
## go on to the Scene dock and hide the whole node.
func _handle_face(key: InputEventKey) -> bool:
	if not _mode_takes_keys(SelectionManager.Mode.FACE):
		return false
	match key.get_keycode_with_modifiers():
		KEY_D:                  _panel.trigger_detach()
		KEY_MASK_SHIFT | KEY_D: _panel.trigger_duplicate()
		# Also without a selection, or they would copy or cut the whole node.
		KEY_MASK_CTRL | KEY_C:  _panel.trigger_copy()
		KEY_MASK_CTRL | KEY_X:  _panel.trigger_cut_out()
		KEY_MASK_CTRL | KEY_V when _panel.can_paste(): _panel.trigger_paste()
		KEY_G:                  _panel.trigger_thicken()
		KEY_MASK_SHIFT | KEY_I: _panel.trigger_inset()
		KEY_MASK_SHIFT | KEY_N: _panel.trigger_flip_normals()
		KEY_MASK_SHIFT | KEY_O: _panel.trigger("collapse")
		KEY_MASK_SHIFT | KEY_T: _panel.trigger("apply")
		KEY_MASK_SHIFT | KEY_R: _panel.show_material_tools()
		KEY_MASK_ALT | KEY_B:   _panel.trigger("bridge_faces")
		KEY_MASK_ALT | KEY_D:   _panel.trigger("slice")
		KEY_MASK_ALT | KEY_N:   _panel.trigger("separate")
		KEY_MASK_ALT | KEY_X:   _panel.trigger_extrude_along_path()
		KEY_H:                  _panel.trigger_hide()
		KEY_MASK_SHIFT | KEY_H: _panel.trigger_hide_others()
		KEY_MASK_ALT | KEY_H:   _panel.trigger_unhide()
		KEY_MASK_ALT | KEY_T:   _panel.trigger_hotspot()
		_:                      return false
	return true


## Handle the keys for the textures of selected faces.  Without any, the keys keep what they do
## in the editor.
func _handle_texture(key: InputEventKey) -> bool:
	if not _mode_takes_keys(SelectionManager.Mode.FACE) \
			or not _edited_node.partners.has_selection():
		return false
	var textures: GoBuildTextureDrawer = _panel.get_texture_drawer()
	match key.get_keycode_with_modifiers():
		KEY_MASK_CTRL | KEY_MASK_SHIFT | KEY_T: textures.trigger_align_grid()
		KEY_MASK_CTRL | KEY_MASK_SHIFT | KEY_F: textures.trigger_align_face()
		KEY_V:                                  textures.trigger_align_view()
		KEY_MASK_ALT | KEY_Q:                   textures.trigger_rotate_texture(-1.0)
		KEY_MASK_ALT | KEY_S:                   textures.trigger_rotate_texture(1.0)
		KEY_MASK_CTRL | KEY_KP_PERIOD:          textures.trigger_fit(Vector2.ONE)
		KEY_MASK_CTRL | KEY_KP_4:               textures.trigger_justify(Vector2(0.0, -1.0))
		KEY_MASK_CTRL | KEY_KP_6:               textures.trigger_justify(Vector2(1.0, -1.0))
		KEY_MASK_CTRL | KEY_KP_8:               textures.trigger_justify(Vector2(-1.0, 0.0))
		KEY_MASK_CTRL | KEY_KP_2:               textures.trigger_justify(Vector2(-1.0, 1.0))
		KEY_MASK_CTRL | KEY_KP_5:               textures.trigger_justify(Vector2(0.5, 0.5))
		_:                                      return false
	return true


## Handle the shortcuts that only exist in Edge mode.  Global because Y would otherwise
## switch the editor's own snapping, and H hide the whole node.
func _handle_edge(key: InputEventKey) -> bool:
	if not _mode_takes_keys(SelectionManager.Mode.EDGE):
		return false
	match key.get_keycode_with_modifiers():
		KEY_Y:                _panel.trigger_arch()
		KEY_G:                _panel.trigger_slide()
		KEY_I:                _panel.trigger("snap")
		KEY_MASK_ALT | KEY_L: _panel.trigger_snap_corner()
		KEY_MASK_ALT | KEY_B: _panel.trigger_bridge_steps()
		KEY_MASK_ALT | KEY_M: _panel.trigger("merge_to_last")
		KEY_C:                _panel.trigger("connect")
		KEY_H:                _panel.trigger_hard_edge()
		KEY_J:                _panel.trigger_soft_edge()
		KEY_MASK_SHIFT | KEY_O: _panel.trigger("collapse")
		KEY_MASK_CTRL | KEY_G:  _panel.trigger_select_ribs()
		_:                    return false
	return true


## Handle the shortcuts that only exist in Vertex mode.
func _handle_vertex(key: InputEventKey) -> bool:
	if not _mode_takes_keys(SelectionManager.Mode.VERTEX):
		return false
	match key.get_keycode_with_modifiers():
		KEY_C: _panel.trigger("connect")
		KEY_I: _panel.trigger("snap")
		_:     return false
	return true


## Handle the shortcuts that do the same in Vertex, Edge and Face mode.
func _handle_elements(key: InputEventKey) -> bool:
	if _edited_node == null or _mode_takes_keys(SelectionManager.Mode.OBJECT) \
			or not _mode_takes_keys(_edited_node.selection.get_mode()):
		return false
	match key.get_keycode_with_modifiers():
		KEY_BACKSPACE:          _panel.trigger_dissolve()
		KEY_L:                  _panel.trigger_select_loop()
		KEY_MASK_SHIFT | KEY_L: _panel.trigger_select_ring()
		KEY_MASK_SHIFT | KEY_U: _panel.trigger("weld_uvs")
		KEY_MASK_SHIFT | KEY_A: _plugin.frame_selection()
		_:                      return false
	return true


## Handle the keys of the pivot.  Global because T would otherwise switch the coordinates that
## the editor's own handles follow.
func _handle_pivot(key: InputEventKey) -> bool:
	if _edited_node == null or _mode_takes_keys(SelectionManager.Mode.OBJECT) \
			or not _mode_takes_keys(_edited_node.selection.get_mode()):
		return false
	match key.get_keycode_with_modifiers():
		KEY_T:                    _plugin.edit_pivot()
		KEY_HOME:                 _edited_node.selection.place_pivot(Vector3.INF)
		KEY_MASK_CTRL | KEY_HOME: GoBuildPivot.center(_edited_node)
		KEY_MASK_CTRL | KEY_END:  GoBuildPivot.to_world_origin(_edited_node)
		_:                        return false
	return true


## Handle the keys that select the rest, line up the selection or move it again.  Global because
## PgDn would otherwise go to the editor, which always drops the whole node, by its collision.
func _handle_align(key: InputEventKey) -> bool:
	if _edited_node == null or not _mode_takes_keys(_edited_node.selection.get_mode()):
		return false
	var is_object: bool = _edited_node.selection.get_mode() == SelectionManager.Mode.OBJECT
	match key.get_keycode_with_modifiers():
		KEY_PAGEDOWN when GoBuildDrop.can_drop():
			_plugin.drop_to_surface()
		KEY_MASK_CTRL | KEY_A when not is_object:
			_panel.trigger_select_all()
		KEY_MASK_CTRL | KEY_I when not is_object:
			_panel.trigger_invert()
		KEY_MASK_CTRL | KEY_B when not is_object:
			_plugin.snap_to_grid()
		KEY_MASK_CTRL | KEY_R when not _last_move.move.is_zero_approx():
			_last_move.repeat(_gizmo_plugin.selection_options.lock_moving)
		_:
			return false
	return true


## Handle the keys for whole nodes in Object mode.  With several nodes selected, none of them is
## edited.  They are left to the editor if other nodes than meshes of GoBuild are selected.
func _handle_nodes(key: InputEventKey) -> bool:
	if not panel_takes_keys() or _plugin.is_tool_active() or (_edited_node != null
			and not _mode_takes_keys(SelectionManager.Mode.OBJECT)):
		return false
	var action: StringName = &""
	match key.get_keycode_with_modifiers():
		KEY_PAGEDOWN when GoBuildDrop.can_drop():
			action = &"drop"
		KEY_MASK_SHIFT | KEY_PAGEDOWN when GoBuildDrop.can_drop():
			action = &"lay_flat"
		KEY_M when _edited_node == null: action = &"merge"
		KEY_END:                action = &"center"
		KEY_MASK_ALT | KEY_N:   action = &"separate"
		KEY_MASK_SHIFT | KEY_L: action = &"flip_sideways"
		KEY_MASK_SHIFT | KEY_I: action = &"flip_upright"
		KEY_MASK_SHIFT | KEY_N: action = &"flip_normals"
		KEY_MASK_SHIFT | KEY_O: action = &"select_alike"
	if action != &"":
		return _panel.trigger_on_nodes(action)
	return _handle_object_mode(key)


## Handle the keys of Object mode that need no selected nodes, or a single one.
func _handle_object_mode(key: InputEventKey) -> bool:
	if not _viewport_3d_has_focus():
		return false
	match key.get_keycode_with_modifiers():
		KEY_MASK_SHIFT | KEY_B: _panel.trigger("draw")
		KEY_MASK_SHIFT | KEY_R: _panel.show_material_tools()
		KEY_MASK_SHIFT | KEY_T when _edited_node != null: _panel.trigger("apply")
		_:                      return false
	return true


## Handle mode-switch shortcuts (1-4) and grow/shrink (Ctrl+=/Ctrl+-) in the
## global _input callback so they take priority over Godot's built-in viewport
## shortcuts.  Returns [code]true[/code] if the event was consumed.
func _handle_mode_switch(key: InputEventKey) -> bool:
	if _edited_node == null:
		# Starts to edit all selected meshes.
		return _plugin.can_edit_selected() and _viewport_3d_has_focus() \
				and _switch_mode_with(key, SelectionHelpers.Reach.WHOLE)
	if _text_input_has_focus():
		return false
	# Grow/Shrink: Ctrl+= / Ctrl+- (only in sub-element modes).
	if key.ctrl_pressed and _edited_node.selection.get_mode() != SelectionManager.Mode.OBJECT:
		match key.keycode:
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
				_panel.trigger_grow()
				return true
			KEY_MINUS, KEY_KP_SUBTRACT:
				_panel.trigger_shrink()
				return true
	return _switch_mode_with(key, SelectionHelpers.Reach.WHOLE) \
			or (key.get_modifiers_mask() == KEY_MASK_SHIFT
				and _switch_mode_with(key, SelectionHelpers.Reach.TOUCHING)) \
			or (key.get_modifiers_mask() == KEY_MASK_ALT
				and _switch_mode_with(key, SelectionHelpers.Reach.OUTLINE))


## Switch to the mode that [param key] is the shortcut for, if any.  For another
## [param reach] than usual, that is without Shift and Alt.
func _switch_mode_with(key: InputEventKey, reach: SelectionHelpers.Reach) -> bool:
	if reach != SelectionHelpers.Reach.WHOLE:
		key = key.duplicate()
		key.shift_pressed = false
		key.alt_pressed = false
	var shortcuts: Dictionary = {
		SelectionManager.Mode.OBJECT: _shortcut_object,
		SelectionManager.Mode.VERTEX: _shortcut_vertex,
		SelectionManager.Mode.EDGE: _shortcut_edge,
		SelectionManager.Mode.FACE: _shortcut_face}
	for mode: SelectionManager.Mode in shortcuts:
		if shortcuts[mode].matches_event(key):
			_plugin.switch_mode(mode, reach)
			return true
	return false


# ---------------------------------------------------------------------------
# In the 3D view
# ---------------------------------------------------------------------------

## Handle a key that came to the 3D view and that [method handle_global] did not take.
## Returns 1 if it was consumed, 0 if passed through.
func handle_in_view(key: InputEventKey) -> int:
	if key.echo:
		return 0
	# Refresh the overlay hint on any Shift / Ctrl / Alt state change.
	# V is consumed below in _handle_action_key so it never reaches native
	# editor physical-mode — but Alt state changes still need overlay refresh.
	match key.keycode:
		KEY_SHIFT, KEY_CTRL, KEY_ALT:
			_plugin.update_overlays()
			_plugin.refresh_panel_context()
			return 0
	if not key.pressed:
		return 0
	if key.keycode == KEY_ESCAPE:
		if _input_controller.has_active_drag() or _input_controller.has_active_press():
			_input_controller.cancel_drag(_edited_node)
			if _edited_node:
				_edited_node.update_gizmos()
			return 1
		return _handle_deselect()
	return _handle_view_shortcut(key)


## Deselect all vertices, edges or faces.  Returns 1 if there were any.
func _handle_deselect() -> int:
	if _edited_node == null or _plugin.is_tool_active() \
			or not _edited_node.partners.has_selection() \
			or _edited_node.selection.get_mode() == SelectionManager.Mode.OBJECT:
		return 0
	_edited_node.partners.clear()
	_edited_node.selection.clear()
	_edited_node.update_gizmos()
	return 1


func _handle_view_shortcut(key: InputEventKey) -> int:
	# Mode-switch (1-4) and grow/shrink (Ctrl+=/Ctrl+-) are handled in
	# _handle_mode_switch via _input so they take priority over
	# Godot's built-in viewport orthographic shortcuts (1-6).
	if _text_input_has_focus():
		return 0
	if key.keycode == KEY_X and key.shift_pressed:
		_panel.trigger_clip()
		return 1
	if key.keycode == KEY_M and key.shift_pressed:
		_panel.trigger_mirror()
		return 1
	var handled: int = _handle_action_key(key.keycode)
	if handled != -1:
		return handled
	return 0


## Handle single-key action shortcuts (W/E/R transform modes, Delete/X, M, F, B).
## Returns 1 if consumed, 0 if passed through, -1 if not matched.
func _handle_action_key(keycode: Key) -> int:
	match keycode:
		KEY_W:             return _plugin.set_transform_mode(GoBuildGizmoPlugin.TransformMode.TRANSLATE)
		KEY_E:             return _plugin.set_transform_mode(GoBuildGizmoPlugin.TransformMode.ROTATE)
		KEY_R:             return _plugin.set_transform_mode(GoBuildGizmoPlugin.TransformMode.SCALE)
		KEY_V:             return _handle_rip_key()
		KEY_K:             return _plugin.toggle_cut_tool()
		KEY_N:             return _handle_normal_vis_key()
	# Element-mode action keys — handled by helpers to keep return count low.
	var result: int = _handle_element_action_key(keycode)
	return result


## Handle Delete/X/M/F/B shortcuts that operate on the current element selection.
## Returns 1 if consumed, 0 if passed through, -1 if not matched.
func _handle_element_action_key(keycode: Key) -> int:
	match keycode:
		KEY_DELETE, KEY_X: return _handle_delete_key()
		KEY_M:             return _handle_merge_key()
		KEY_F:             return _handle_bridge_key()
		KEY_B:             return _handle_bevel_key()
	return -1  # Not a recognised action key.


## Whether [method _handle_element_action_key] and V have elements to work on.  Ends a drag
## first, or its unfinished state would go into their undo step.
func _begin_element_action() -> bool:
	if _edited_node == null or _edited_node.selection.get_mode() == SelectionManager.Mode.OBJECT:
		return false
	_input_controller.cancel_drag(_edited_node)
	return true


## Intercept Delete / X in sub-element modes; pass through in Object mode.
func _handle_delete_key() -> int:
	if _begin_element_action():
		_panel.trigger_delete()
		return 1
	return 0


## Intercept M in Vertex and Edge mode; pass through in all other modes.
func _handle_merge_key() -> int:
	if not _begin_element_action():
		return 0
	match _edited_node.selection.get_mode():
		SelectionManager.Mode.VERTEX: _panel.trigger_merge()
		SelectionManager.Mode.EDGE:   _panel.trigger_merge_edges()
		_:                            return 0
	return 1


## Intercept F in Edge mode only; triggers Bridge/Fill.  Pass through otherwise.
func _handle_bridge_key() -> int:
	if _begin_element_action() \
			and _edited_node.selection.get_mode() == SelectionManager.Mode.EDGE:
		_panel.trigger_bridge()
		return 1
	return 0


## Intercept B in Vertex and Edge mode; triggers Bevel.  Pass through otherwise.
func _handle_bevel_key() -> int:
	if _begin_element_action() \
			and _edited_node.selection.get_mode() != SelectionManager.Mode.FACE:
		_panel.trigger_bevel()
		return 1
	return 0


## Intercept V in Vertex or Edge mode; triggers Rip.  Pass through otherwise.
func _handle_rip_key() -> int:
	if _begin_element_action():
		_panel.trigger_rip()
		return 1
	return 0


## Intercept N; toggles face normal visualiser on/off.
func _handle_normal_vis_key() -> int:
	_gizmo_plugin.show_face_normals = not _gizmo_plugin.show_face_normals
	if _edited_node != null:
		_edited_node.update_gizmos()
	_panel._sync_normal_toggles()
	return 1


# ---------------------------------------------------------------------------
# Whom keys are meant for
# ---------------------------------------------------------------------------

## Whether keys are meant for the elements of the edited mesh, in [param mode].
func _mode_takes_keys(mode: SelectionManager.Mode) -> bool:
	return _edited_node != null and panel_takes_keys() and not _plugin.is_tool_active() \
			and _edited_node.selection.get_mode() == mode


## Whether keys are meant for the 3D view or the panel.  Not while a mouse button is
## down, when they fly the camera.
func panel_takes_keys() -> bool:
	if Input.get_mouse_button_mask() != 0 or _text_input_has_focus():
		return false
	var focus: Control = _plugin.get_viewport().gui_get_focus_owner()
	return focus == null or _panel.is_ancestor_of(focus) or _viewport_3d_has_focus()


## Return [code]true[/code] if keyboard focus currently sits inside one of the
## 3D editor viewports.
func _viewport_3d_has_focus() -> bool:
	return focused_3d_view(_plugin.get_viewport()) != null


## The 3D view with the keyboard focus, or [code]null[/code], in the editor window [param window].
## Its input surface is a sibling of the SubViewport's container, so the shared
## Node3DEditorViewport parent is what we test.
static func focused_3d_view(window: Viewport) -> SubViewport:
	var focus: Control = window.gui_get_focus_owner()
	if focus == null:
		return null
	for i: int in 4:
		var vp: SubViewport = EditorInterface.get_editor_viewport_3d(i)
		if vp == null:
			continue
		var container: Node = vp.get_parent()
		if container == null:
			continue
		var editor_viewport: Node = container.get_parent()
		if editor_viewport != null and editor_viewport.is_ancestor_of(focus):
			return vp
	return null


## Returns [code]true[/code] if a text-input control (LineEdit, SpinBox, TextEdit,
## or CodeEdit) currently holds keyboard focus, indicating that shortcut keys
## should not be processed.  This prevents mode switches (1-4), transform
## shortcuts (W/E/R), and action keys (Delete/X/M/F) from firing while the
## user is typing in a GoBuild spinbox, the Inspector, or any other text field.
func _text_input_has_focus() -> bool:
	var focus := _plugin.get_viewport().gui_get_focus_owner()
	if focus == null:
		return false
	if focus is LineEdit:
		return true
	if focus is SpinBox:
		return true
	if focus is TextEdit:
		return true
	if focus is CodeEdit:
		return true
	return false


## The shortcut that is set in the editor settings, or the default, which is added to them.
static func _require_shortcut(es: EditorSettings, setting: String, default_key: Key) -> Shortcut:
	if es.has_setting(setting):
		var existing: Variant = es.get_setting(setting)
		if existing is Shortcut:
			return existing as Shortcut
	var ev := InputEventKey.new()
	ev.keycode = default_key
	var sc := Shortcut.new()
	sc.events = [ev]
	es.set_setting(setting, sc)
	es.set_initial_value(setting, sc, false)
	return sc

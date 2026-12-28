## Window to mark the parts of a texture sheet in a [GoBuildHotspotLayout], by drawing them
## on the texture.  Every change is an undo step of the editor.
##
## Modelled on the Hotspot Editor of s&box.
@tool
class_name GoBuildHotspotWindow
extends Window

# Self-preloads — dependency order.
const _HOTSPOT_SCRIPT := preload("res://addons/go_build/uv/hotspot_mapping.gd")
const _CANVAS_SCRIPT := preload("res://addons/go_build/uv/go_build_hotspot_canvas.gd")

const _SNAP_STEPS: Array[int] = [0, 1, 2, 4, 8, 16, 32, 64, 128, 256]
const _DEFAULT_SNAP: int = 16
const _HINT: String = "Drag on the texture to draw a part. Middle mouse moves the view, " \
		+ "the wheel zooms, Ctrl ignores the grid."

var _undo_redo: EditorUndoRedoManager = null
var _material: Material = null
## The layout that [member _material] has now.
var _layout: GoBuildHotspotLayout = null

# Widgets — exposed for tests.
var _canvas: GoBuildHotspotCanvas = null
var _sheet_spins: Array[SpinBox] = []
var _grid_spins: Array[SpinBox] = []
var _snap_option: OptionButton = null
var _rotate_check: CheckBox = null
var _tile_check: CheckBox = null
var _delete_btn: Button = null
var _status_label: Label = null


func _init() -> void:
	visible = false
	transient = true
	min_size = Vector2i(480, 360)
	close_requested.connect(hide)
	var background := PanelContainer.new()
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var content := VBoxContainer.new()
	background.add_child(content)

	var tools := HFlowContainer.new()
	content.add_child(tools)
	_add_sheet_tools(tools)
	_add_part_tools(tools)

	_canvas = GoBuildHotspotCanvas.new()
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.changed.connect(_show_selection)
	_canvas.part_drawn.connect(_on_part_drawn)
	_canvas.parts_dragged.connect(_on_parts_dragged)
	content.add_child(_canvas)

	_status_label = Label.new()
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(_status_label)


## Set the undo history to use.  Has to be called before [method edit].
func setup(undo_redo: EditorUndoRedoManager) -> void:
	_undo_redo = undo_redo
	undo_redo.version_changed.connect(_refresh)   # Undo and redo.
	undo_redo.history_changed.connect(_refresh)   # New actions, also from the Inspector.


## Open the window for the layout of [param material], drawn over [param texture].
func edit(material: Material, texture: Texture2D, name_shown: String) -> void:
	if visible:
		for spin: SpinBox in _sheet_spins:
			spin.apply()   # A number still being typed belongs to the layout shown so far.
	_material = material
	_canvas.texture = texture
	title = "Hotspots - " + name_shown
	_refresh()
	if not visible:
		popup_centered_clamped(Vector2i(1000, 800), 0.8)
	grab_focus()
	_canvas.fit_view.call_deferred()


func _shortcut_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or _layout == null:
		return
	match key.get_keycode_with_modifiers():
		KEY_DELETE, KEY_BACKSPACE:
			_on_delete_pressed()
		KEY_ESCAPE:
			if not _canvas.cancel_drag():
				_canvas.select([] as Array[GoBuildHotspotRect])
		KEY_F:
			_canvas.fit_view()
		KEY_BRACKETLEFT:
			_step_snap(-1)
		KEY_BRACKETRIGHT:
			_step_snap(1)
		_:
			if not key.is_command_or_control_pressed():
				return
			match key.keycode:
				KEY_A:
					_canvas.select(_parts())
				KEY_Z, KEY_Y, KEY_S:
					_send_to_editor(key)
				_:
					return
	set_input_as_handled()


## Let the editor's own undo, redo and save handle [param key].
func _send_to_editor(key: InputEventKey) -> void:
	var editor: Viewport = EditorInterface.get_base_control().get_viewport()
	if is_embedded():
		# The editor would send the key back here, so skip that part.
		editor.push_unhandled_input(key)
	else:
		editor.push_input(key)


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _add_sheet_tools(tools: Control) -> void:
	_add_label(tools, "Sheet size")
	for axis: int in 2:
		var spin: SpinBox = _add_spin(tools, 0.001, 0.001,
				["Width", "Height"][axis] + " of the whole texture in the world, in metres.")
		spin.allow_greater = true
		spin.custom_arrow_step = 0.25
		spin.suffix = "m"
		spin.value_changed.connect(_on_sheet_size_changed.bind(axis))
		_sheet_spins.append(spin)
	tools.add_child(VSeparator.new())
	_add_label(tools, "Grid")
	for axis: int in 2:
		var spin: SpinBox = _add_spin(tools, 1.0, 1.0,
				["Columns", "Rows"][axis] + " for Fill From Grid.")
		spin.max_value = 64.0
		spin.value = 4.0
		_grid_spins.append(spin)
	_add_button(tools, "Fill From Grid", _on_fill_pressed,
			"Replace all parts by one for each cell of a grid.")
	tools.add_child(VSeparator.new())


func _add_part_tools(tools: Control) -> void:
	_add_label(tools, "Snap")
	_snap_option = OptionButton.new()
	for step: int in _SNAP_STEPS:
		_snap_option.add_item(str(step) if step > 0 else "Off", step)
	_snap_option.select(_SNAP_STEPS.find(_DEFAULT_SNAP))
	_snap_option.tooltip_text = "Pixels between grid lines. [ and ] change it, Ctrl ignores it."
	_snap_option.item_selected.connect(func(index: int) -> void:
			_canvas.snap_step = _SNAP_STEPS[index])
	tools.add_child(_snap_option)
	tools.add_child(VSeparator.new())
	_rotate_check = _add_check(tools, "Can rotate", "can_rotate",
			"The selected parts may be turned a quarter to fit a face better.")
	_tile_check = _add_check(tools, "Can tile", "can_tile",
			"The selected parts may repeat along a face.\n"
			+ "Only works for parts that span the whole width or height of the texture.")
	_delete_btn = _add_button(tools, "Delete", _on_delete_pressed,
			"Delete the selected parts.  Shortcut: Delete")
	_add_button(tools, "Fit View", func() -> void: _canvas.fit_view(),
			"Show the whole texture.  Shortcut: F")


func _add_label(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	parent.add_child(label)


func _add_spin(parent: Control, low: float, step: float, tooltip: String) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = low
	spin.step = step
	spin.tooltip_text = tooltip
	parent.add_child(spin)
	return spin


func _add_button(parent: Control, text: String, handler: Callable, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.pressed.connect(handler)
	parent.add_child(button)
	return button


## Add a switch for [param property] of the selected parts.
func _add_check(
		parent: Control, text: String, property: StringName, tooltip: String) -> CheckBox:
	var check := CheckBox.new()
	check.text = text
	check.tooltip_text = tooltip
	check.toggled.connect(_on_part_option_toggled.bind(property))
	parent.add_child(check)
	return check


# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

func _refresh() -> void:
	var layout: GoBuildHotspotLayout = HotspotMapping.layout_of(_material)
	if layout != _layout:
		_canvas.cancel_drag()
		_layout = layout
		_canvas.layout = layout
	if _layout == null:
		hide()   # Undone or cleared, so changes would go nowhere.
		return
	for axis: int in 2:
		_sheet_spins[axis].set_value_no_signal(_layout.sheet_size[axis])
	_canvas.refresh()


func _show_selection() -> void:
	var parts: Array[GoBuildHotspotRect] = _canvas.selected
	for control: BaseButton in [_rotate_check, _tile_check, _delete_btn]:
		control.disabled = parts.is_empty()
	_rotate_check.set_pressed_no_signal(not parts.is_empty() and parts.all(
			func(part: GoBuildHotspotRect) -> bool: return part.can_rotate))
	_tile_check.set_pressed_no_signal(not parts.is_empty() and parts.all(
			func(part: GoBuildHotspotRect) -> bool: return part.can_tile))

	var area: Rect2i = _canvas.active_area()
	if area.has_area() and _layout != null:
		var metres: Vector2 = Vector2(area.size) / Vector2(_layout.resolution) \
				* _layout.sheet_size
		_status_label.text = "%d, %d    %d × %d px    %.2f × %.2f m" % [
				area.position.x, area.position.y, area.size.x, area.size.y, metres.x, metres.y]
	else:
		_status_label.text = "%d parts selected" % parts.size() if parts.size() > 1 else _HINT


## The parts of the layout, without empty entries.
func _parts() -> Array[GoBuildHotspotRect]:
	return _layout.parts.filter(func(part: GoBuildHotspotRect) -> bool: return part != null)


func _step_snap(direction: int) -> void:
	var index: int = clampi(_snap_option.selected + direction, 0, _SNAP_STEPS.size() - 1)
	_snap_option.select(index)
	_canvas.snap_step = _SNAP_STEPS[index]


# ---------------------------------------------------------------------------
# Changes
# ---------------------------------------------------------------------------

## Set [param property] of each key of [param values] to its value, as one undo step.
func _change(
		action_name: String, property: StringName, values: Dictionary,
		merge_mode: UndoRedo.MergeMode = UndoRedo.MERGE_DISABLE) -> void:
	_undo_redo.create_action(action_name, merge_mode, _layout)
	for object: Resource in values:
		_undo_redo.add_do_property(object, property, values[object])
		_undo_redo.add_undo_property(object, property, object.get(property))
	_undo_redo.commit_action()


func _on_part_drawn(area: Rect2i) -> void:
	var part := GoBuildHotspotRect.new()
	part.area = area
	var parts: Array[GoBuildHotspotRect] = _layout.parts.duplicate()
	parts.append(part)
	_change("Draw Hotspot", &"parts", {_layout: parts})
	_canvas.select([part] as Array[GoBuildHotspotRect])


func _on_parts_dragged(areas: Dictionary) -> void:
	_change("Move Hotspots", &"area", areas)


func _on_delete_pressed() -> void:
	if _canvas.selected.is_empty():
		return
	_canvas.cancel_drag()
	_change("Delete Hotspots", &"parts", {_layout: _parts().filter(
			func(part: GoBuildHotspotRect) -> bool: return not _canvas.selected.has(part))})


func _on_part_option_toggled(is_on: bool, property: StringName) -> void:
	var values: Dictionary = {}
	for part: GoBuildHotspotRect in _canvas.selected:
		values[part] = is_on
	if not values.is_empty():
		_change("Change Hotspots", property, values)


func _on_sheet_size_changed(value: float, axis: int) -> void:
	if _layout == null:
		return
	var sheet_size: Vector2 = _layout.sheet_size
	sheet_size[axis] = value
	_change("Set Hotspot Sheet Size", &"sheet_size", {_layout: sheet_size}, UndoRedo.MERGE_ENDS)


func _on_fill_pressed() -> void:
	var cells := Vector2i(roundi(_grid_spins[0].value), roundi(_grid_spins[1].value))
	_change("Fill Hotspots From Grid", &"parts", {_layout: _layout.grid_parts(cells)})

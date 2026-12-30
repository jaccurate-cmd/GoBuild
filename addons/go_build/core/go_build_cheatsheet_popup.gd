## Scannable cheatsheet popup for all GoBuild hotkeys and gestures.
##
## Opened via the "Help" button in the panel header.
## Displays hotkeys organised by category in a balanced three-column layout.
@tool
class_name GoBuildCheatsheetPopup
extends PopupPanel

const _SECTION_COLOR := Color(0.7, 0.85, 1.0)
const _KEY_BG_COLOR := Color(0.25, 0.28, 0.32)
const _DESC_COLOR := Color(0.85, 0.85, 0.85)
const _ROW_SPACING := 2
const _SECTION_SPACING := 8
const _COLUMNS := 3
const _COL_SPACING := 24
const _FONT_SIZE := 13
const _KEY_FONT_SIZE := 12


func _ready() -> void:
	var content := _build_content()
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(content)
	add_child(scroll)
	content.minimum_size_changed.connect(_fit.bind(content))
	_fit(content)
	close_requested.connect(func() -> void: queue_free())


## Make room for all of [param content], but no more than fits on the screen.
func _fit(content: Control) -> void:
	var wanted := Vector2i(content.get_combined_minimum_size()) + Vector2i(36, 24)
	var room: int = DisplayServer.screen_get_usable_rect(
			DisplayServer.window_get_current_screen()).size.y * 9 / 10
	size = Vector2i(wanted.x, mini(wanted.y, room) if room > 0 else wanted.y)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed:
		hide()
		queue_free()


static func _build_content() -> HBoxContainer:
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", _COL_SPACING)

	var sections: Array[Dictionary] = _get_sections()
	var columns: Array[VBoxContainer] = []
	for i: int in _COLUMNS:
		columns.append(VBoxContainer.new())
		columns[i].add_theme_constant_override("separation", _SECTION_SPACING)
		root.add_child(columns[i])

	# Each one goes to the column that is shortest so far.
	var rows: Array[int] = []
	rows.resize(_COLUMNS)
	for section: Dictionary in sections:
		var shortest: int = rows.find(rows.min())
		_add_section(columns[shortest], section)
		rows[shortest] += section.rows.size()
	return root


static func _add_section(parent: VBoxContainer, section: Dictionary) -> void:
	var title_label := Label.new()
	title_label.text = section.title
	title_label.add_theme_font_size_override("font_size", _FONT_SIZE + 1)
	title_label.add_theme_color_override("font_color", _SECTION_COLOR)
	parent.add_child(title_label)

	for row: Dictionary in section.rows:
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 6)
		var key_label := Label.new()
		key_label.text = row.key
		key_label.add_theme_font_size_override("font_size", _KEY_FONT_SIZE)
		key_label.add_theme_color_override("font_color", Color.WHITE)
		key_label.add_theme_color_override("font_outline_color", Color.BLACK)
		key_label.add_theme_constant_override("outline_size", 1)
		key_label.custom_minimum_size = Vector2(170, 0)
		key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hbox.add_child(key_label)

		var desc_label := Label.new()
		desc_label.text = row.desc
		desc_label.add_theme_font_size_override("font_size", _FONT_SIZE)
		desc_label.add_theme_color_override("font_color", _DESC_COLOR)
		hbox.add_child(desc_label)
		desc_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		parent.add_child(hbox)

	var sep := HSeparator.new()
	parent.add_child(sep)


static func _get_sections() -> Array[Dictionary]:
	var sections: Array[Dictionary] = []
	sections.append({
		title = "── Mode ──",
		rows = [
			{key = "1", desc = "Object mode"},
			{key = "2", desc = "Vertex mode"},
			{key = "3", desc = "Edge mode"},
			{key = "4", desc = "Face mode"},
			{key = "Shift + 1-4", desc = "Also select what the selection touches"},
			{key = "Alt + 1-4 (Face)", desc = "Select the outline of the faces"},
		]
	})
	sections.append({
		title = "── Selection ──",
		rows = [
			{key = "LMB", desc = "Select element"},
			{key = "Shift + LMB", desc = "Add to selection"},
			{key = "Ctrl + LMB", desc = "Toggle selection"},
			{key = "Double-click (Edge)", desc = "Select the edges in a line"},
			{key = "Ctrl + Double-click (Edge)", desc = "Select the loop"},
			{key = "Double-click (Face)", desc = "Select the flat area, or up to an angle"},
			{key = "LMB Drag on mesh", desc = "Select what you pass over"},
			{key = "LMB Drag beside it", desc = "Box select"},
			{key = "Alt + LMB Drag", desc = "Box select from anywhere"},
			{key = "Alt+Shift + LMB Drag", desc = "Lasso: add to selection"},
			{key = "Alt+Ctrl + LMB Drag", desc = "Lasso: deselect"},
			{key = "Ctrl + =", desc = "Grow selection"},
			{key = "Ctrl + -", desc = "Shrink selection"},
			{key = "Ctrl + A", desc = "Select all"},
			{key = "Ctrl + I", desc = "Invert selection"},
			{key = "Esc", desc = "Deselect all"},
			{key = "L / Shift + L", desc = "Select loop / ring"},
			{key = "Ctrl + G (Edge)", desc = "Select the edges leading away"},
			{key = "Shift + A", desc = "Point the camera at the selection"},
		{key = "Alt + Click (Edge)", desc = "Cycle Loop / Path to edge"},
		{key = "Alt + Click (Face)", desc = "Select Path to face"},
			{key = "Ctrl+Alt + Click", desc = "Select Ring"},
		]
	})
	sections.append({
		title = "── Transform ──",
		rows = [
			{key = "W", desc = "Translate (Move)"},
			{key = "E", desc = "Rotate"},
			{key = "R", desc = "Scale"},
			{key = "T", desc = "Move the pivot"},
			{key = "Space + Click (Pivot)", desc = "Put the pivot on a point"},
			{key = "Shift + Wheel (Pivot)", desc = "Go through the corners"},
			{key = "Home / Ctrl + Home", desc = "Pivot: reset / center"},
			{key = "Ctrl + End", desc = "Pivot: world origin"},
			{key = "Ctrl", desc = "No snap, or snap if Snap is off"},
			{key = "Drag side (Object)", desc = "Resize mesh"},
			{key = "[ / ]", desc = "Finer / coarser grid"},
			{key = "Alt + G", desc = "Snap on / off"},
			{key = "/", desc = "Show lengths on / off"},
			{key = "Arrows", desc = "Move by one grid step"},
			{key = "Ctrl + R", desc = "Repeat the last move"},
			{key = "Shift + Arrows", desc = "Extrude faces / edges by one step"},
			{key = "Alt + Arrows", desc = "Rotate by the Rot step"},
			{key = "Ctrl + Arrows", desc = "Line up with the furthest vertex"},
			{key = "Ctrl + B", desc = "Snap the selection to the grid"},
			{key = "Page Down", desc = "Drop onto what is below"},
			{key = "Shift", desc = "Precision mode (10%)"},
			{key = "Alt + Drag", desc = "Snap to a vertex, on any mesh"},
		]
	})
	sections.append({
		title = "── Modelling ──",
		rows = [
			{key = "Shift + Drag (Face)", desc = "Extrude face"},
			{key = "Shift + Drag (Edge)", desc = "Extrude edge"},
			{key = "Shift + Scale (Face)", desc = "Inset face"},
			{key = "B (Vertex / Edge)", desc = "Bevel corners / edges"},
			{key = "Shift + I (Face)", desc = "Inset faces"},
			{key = "Alt + D (Face)", desc = "Slice faces into a grid"},
			{key = "C (Vertex / Edge)", desc = "Connect with new edges"},
			{key = "Shift + O (Edge / Face)", desc = "Collapse to a point"},
			{key = "Backspace", desc = "Dissolve"},
			{key = "Shift + N (Face)", desc = "Flip normals"},
			{key = "Alt + N (Face)", desc = "Split faces off into a new node"},
			{key = "I (Vertex)", desc = "Move vertices onto the last one selected"},
			{key = "H / J (Edge)", desc = "Hard / soft edge"},
			{key = "D / Shift + D (Face)", desc = "Detach / duplicate faces"},
			{key = "Ctrl + C / X / V (Face)", desc = "Copy / cut / paste faces"},
			{key = "Alt + X (Face)", desc = "Extrude faces along a Path3D"},
			{key = "Enter / Esc", desc = "Path preview: apply / cancel"},
			{key = "G (Face)", desc = "Thicken a sheet of faces"},
			{key = "H / Shift + H (Face)", desc = "Hide selected / other faces"},
			{key = "Alt + H (Face)", desc = "Unhide all faces"},
			{key = "Enter / Space", desc = "Walls: build / begin a new line"},
			{key = "Shift + Wheel (Walls)", desc = "Raise / lower the next points"},
			{key = "Hold Point + Shift + Wheel", desc = "Raise / lower that point"},
			{key = "LMB Drag (Walls)", desc = "Move a point / bend a wall by its middle"},
			{key = "G (Edge)", desc = "Slide edges along the faces beside them"},
			{key = "I (Edge)", desc = "Snap the first selected edge onto the second"},
			{key = "Alt + L (Edge)", desc = "Extend two open edges until they meet in a corner"},
			{key = "Y (Edge)", desc = "Bend edges into an arch"},
			{key = "F", desc = "Bridge / Fill edges"},
			{key = "Alt + B (Edge)", desc = "Bridge edges in steps along a curve"},
			{key = "V", desc = "Rip vertices / edges"},
			{key = "K", desc = "Cut tool (knife): click points, Enter to cut"},
			{key = "Shift + X", desc = "Clip tool (slice the mesh or the selected faces)"},
			{key = "Shift + M", desc = "Mirror tool (mirror across a line)"},
			{key = "Enter / Esc / X", desc = "Boolean preview: apply / cancel / swap"},
			{key = "Enter / Esc / Space", desc = "Project Mesh: apply / cancel / project again"},
			{key = "N", desc = "Toggle face normals"},
			{key = "M", desc = "Merge vertices"},
			{key = "Delete / X", desc = "Delete elements"},
		]
	})
	sections.append({
		title = "── Sculpt (Displacement) ──",
		rows = [
			{key = "LMB Drag", desc = "Sculpt displaced faces"},
			{key = "Shift + LMB Drag", desc = "Smooth"},
			{key = "Ctrl + LMB Drag", desc = "The opposite of the brush"},
			{key = "Alt + S / Alt + D + Move", desc = "Size / strength of the brush"},
		]
	})
	sections.append({
		title = "── Whole Meshes (Object) ──",
		rows = [
			{key = "Shift + B", desc = "Draw the last shape again"},
			{key = "Shift + Arrows", desc = "Move a copy by one grid step"},
			{key = "Alt + Shift + Arrows", desc = "Rotate a copy by the Rot step"},
			{key = "Shift + L / Shift + I", desc = "Flip sideways / upside down"},
			{key = "Shift + N", desc = "Flip normals"},
			{key = "Shift + O", desc = "Select meshes built alike"},
			{key = "M", desc = "Merge the selected meshes"},
			{key = "Alt + N", desc = "Separate loose parts"},
			{key = "End", desc = "Center the origin"},
		]
	})
	sections.append({
		title = "── Textures (Face) ──",
		rows = [
			{key = "Alt + T", desc = "Apply hotspots (fitting texture parts)"},
			{key = "Ctrl + Shift + T / F", desc = "Align to grid / to the face"},
			{key = "V", desc = "Align to the view"},
			{key = "Alt + Q / Alt + S", desc = "Rotate left / right"},
			{key = "Ctrl + Num .", desc = "Fit to the face"},
			{key = "Ctrl + Num 4/6/8/2/5", desc = "Shift to a side / the center"},
			{key = "Shift + U", desc = "Weld UVs, in any mode but Object"},
			{key = "Shift + T", desc = "Apply the picked material"},
			{key = "Shift + R", desc = "Find and replace a material"},
		]
	})
	sections.append({
		title = "── Context Menu ──",
		rows = [
			{key = "Right-click", desc = "Context menu"},
			{key = "Shift + Right-click", desc = "Pick the material of a face"},
			{key = "Ctrl + Right-drag", desc = "Paint the picked material"},
			{key = "Select Similar →", desc = "By material / normals / etc."},
		]
	})
	sections.append({
		title = "── General ──",
		rows = [
			{key = "Esc", desc = "Cancel operation"},
		]
	})
	return sections

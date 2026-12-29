## Scannable cheatsheet popup for all GoBuild hotkeys and gestures.
##
## Opened via the "Help" button in the panel header.
## Displays hotkeys organised by category in a balanced two-column layout.
@tool
class_name GoBuildCheatsheetPopup
extends PopupPanel

const _SECTION_COLOR := Color(0.7, 0.85, 1.0)
const _KEY_BG_COLOR := Color(0.25, 0.28, 0.32)
const _DESC_COLOR := Color(0.85, 0.85, 0.85)
const _ROW_SPACING := 2
const _SECTION_SPACING := 8
const _COL_SPACING := 24
const _FONT_SIZE := 13
const _KEY_FONT_SIZE := 12


func _ready() -> void:
	var content := _build_content()
	add_child(content)
	content.minimum_size_changed.connect(func() -> void:
			size = Vector2i(content.get_combined_minimum_size() + Vector2(24, 24))
	)
	size = Vector2i(content.get_combined_minimum_size() + Vector2(24, 24))
	close_requested.connect(func() -> void: queue_free())


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed:
		hide()
		queue_free()


static func _build_content() -> HBoxContainer:
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", _COL_SPACING)

	var sections: Array[Dictionary] = _get_sections()
	var mid_point: int = _find_midpoint(sections)

	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", _SECTION_SPACING)
	var right_col := VBoxContainer.new()
	right_col.add_theme_constant_override("separation", _SECTION_SPACING)

	for i: int in sections.size():
		var target: VBoxContainer = left_col if i < mid_point else right_col
		var section: Dictionary = sections[i]
		_add_section(target, section)

	root.add_child(left_col)
	root.add_child(right_col)
	return root


static func _find_midpoint(sections: Array[Dictionary]) -> int:
	var total_rows: int = 0
	for section: Dictionary in sections:
		total_rows += section.rows.size()
	var accum: int = 0
	for i: int in sections.size():
		accum += sections[i].rows.size()
		if accum >= total_rows / 2:
			return i + 1
	return sections.size()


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
			{key = "D / Shift + D (Face)", desc = "Detach / duplicate faces"},
			{key = "Ctrl + C / X / V (Face)", desc = "Copy / cut / paste faces"},
			{key = "Alt + X (Face)", desc = "Extrude faces along a Path3D"},
			{key = "Enter / Esc", desc = "Path preview: apply / cancel"},
			{key = "G (Face)", desc = "Thicken a sheet of faces"},
			{key = "H / Shift + H (Face)", desc = "Hide selected / other faces"},
			{key = "Alt + H (Face)", desc = "Unhide all faces"},
			{key = "Alt + T (Face)", desc = "Apply hotspots (fitting texture parts)"},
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

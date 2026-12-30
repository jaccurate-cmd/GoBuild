## Displacement drawer for the GoBuild editor panel: gives faces a grid, see
## [DisplaceOperation], and has the settings of [GoBuildSculptBrush].
@tool
class_name GoBuildDisplaceDrawer
extends GoBuildDrawer

## Emitted when a stroke of the brush has to end, because the mesh or the tool changes.
signal interrupted

## Which way the brush raises.
enum Direction { SURFACE, STROKE_START, X, Y, Z }

# Self-preloads — dependency order.
const _DRAWER_SCRIPT := preload("res://addons/go_build/core/go_build_drawer.gd")
const _GRID_SCRIPT := preload("res://addons/go_build/mesh/go_build_displacement.gd")
const _DISPLACE_SCRIPT := preload("res://addons/go_build/mesh/operations/displace_operation.gd")
const _SCULPT_SCRIPT := preload("res://addons/go_build/mesh/operations/sculpt_operation.gd")

# Exposed for tests.
var _detail_spin: SpinBox = null
var _displace_btn: Button = null
var _flatten_btn: Button = null
var _remove_btn: Button = null
var _real_btn: Button = null
var _sculpt_toggle: Button = null
var _mode_option: OptionButton = null
var _direction_option: OptionButton = null
var _radius_spin: SpinBox = null
var _strength_spin: SpinBox = null
var _hardness_spin: SpinBox = null
var _limit_check: CheckBox = null
var _back_faces_check: CheckBox = null


func _ready() -> void:
	_setup_drawer("Displacement")

	var grid := GridContainer.new()
	grid.columns = 2
	_content.add_child(grid)
	_detail_spin = _add_spin_box(grid, "Detail", 1, GoBuildDisplacement.MAX_LEVEL, 1,
			"How finely Displace divides the faces: each side into 2, 4, 8, 16 or 32.")
	_detail_spin.value = 3

	_displace_btn = _add_tool(grid, "Displace",
			"Give the selected faces, or all in Object mode, a grid that can be sculpted.\n"
			+ "The mesh itself stays as it is.  Press again after changing Detail to make the\n"
			+ "grid finer or coarser; it keeps its shape.  Hollow faces have to be cut first.",
			_on_displace_pressed, _cond_face_any_or_object)
	_flatten_btn = _add_tool(grid, "Flatten",
			"Take back all sculpting of the selected faces, or of all in Object mode.",
			_on_flatten_pressed, _cond_displaced_any)
	_remove_btn = _add_tool(grid, "Remove",
			"Make the selected faces, or all in Object mode, plain faces again.",
			_on_remove_pressed, _cond_displaced_any)
	_real_btn = _add_tool(grid, "Make Real",
			"Turn all displaced faces of the mesh into real faces that look the same, to edit\n"
			+ "them one by one.  They cannot be sculpted any more.",
			_on_make_real_pressed, _has_displaced)

	_sculpt_toggle = _op_button("Sculpt",
			"Sculpt the displaced faces with the left mouse button.\n"
			+ "Shift smooths, Ctrl does the opposite of the brush.  Turn it off to select.\n"
			+ "Needs faces with a grid, see Displace.")
	_sculpt_toggle.toggle_mode = true
	_sculpt_toggle.toggled.connect(_on_sculpt_toggled)
	_content.add_child(_sculpt_toggle)
	_register_op(_sculpt_toggle, _has_displaced)

	var brush := GridContainer.new()
	brush.columns = 2
	_content.add_child(brush)
	_mode_option = _add_option(brush, "Brush", SculptOperation.Mode.keys(),
			"Raise / Lower: push the surface out or in.\n"
			+ "Smooth: even it out.\n"
			+ "Flatten: bring it to the height where the stroke began.  Fill only raises what is\n"
			+ "below that, and Scrape only lowers what is above.\n"
			+ "Pinch / Spread: pull it to the middle of the brush, or away.\n"
			+ "Move: drag it along with the mouse.")
	_direction_option = _add_option(brush, "Direction", Direction.keys(),
			"Which way to push: where the surface faces, where it faced when the stroke began,\n"
			+ "or along an axis of the world.")
	_radius_spin = _add_spin_box(brush, "Radius", 0.01, 10.0, 0.01,
			"Size of the brush (Alt+S)")
	_radius_spin.value = 0.5
	_strength_spin = _add_spin_box(brush, "Strength", 0.0, 1.0, 0.01,
			"How much the brush does (Alt+D)")
	_strength_spin.value = 0.5
	_hardness_spin = _add_spin_box(brush, "Hardness", 0.0, 1.0, 0.01,
			"How much of the brush works at full strength, before it fades out to its edge")
	_hardness_spin.value = 0.2
	_limit_check = _add_check_box(_content, "Only selected",
			"Leave faces alone that are not selected.  With none selected, all can be sculpted.")
	_back_faces_check = _add_check_box(_content, "Back faces",
			"Also change faces that are turned away from the one under the mouse.")


# ---------------------------------------------------------------------------
# The brush
# ---------------------------------------------------------------------------

func is_sculpting() -> bool:
	return _sculpt_toggle != null and _sculpt_toggle.button_pressed


func set_sculpting(value: bool) -> void:
	if _sculpt_toggle != null:
		_sculpt_toggle.button_pressed = value


func get_mode() -> SculptOperation.Mode:
	return _mode_option.selected as SculptOperation.Mode


## Which way to raise in the space of [param node], or zero for where the surface faces.
## [param at_start] is where it faced when the stroke began.
func get_direction(node: Node3D, at_start: Vector3) -> Vector3:
	var axis := Vector3.ZERO
	match _direction_option.selected:
		Direction.STROKE_START: return at_start
		Direction.X: axis = Vector3.RIGHT
		Direction.Y: axis = Vector3.UP
		Direction.Z: axis = Vector3.BACK
		_: return axis
	return (node.global_basis.inverse() * axis).normalized()


func get_brush_radius() -> float:
	return _radius_spin.value


func set_brush_radius(value: float) -> void:
	_radius_spin.value = value


func get_brush_strength() -> float:
	return _strength_spin.value


func set_brush_strength(value: float) -> void:
	_strength_spin.value = value


func get_brush_hardness() -> float:
	return _hardness_spin.value


func is_limited_to_selection() -> bool:
	return _limit_check.button_pressed


func changes_back_faces() -> bool:
	return _back_faces_check.button_pressed


func _on_sculpt_toggled(pressed: bool) -> void:
	if not pressed:
		interrupted.emit()
	if _plugin != null:
		_plugin.call("on_sculpting_changed", pressed)


# ---------------------------------------------------------------------------
# Drawer
# ---------------------------------------------------------------------------

func set_target(target: GoBuildMeshInstance) -> void:
	if target == _target:
		return
	interrupted.emit()
	# The buttons depend on what is displaced.
	if is_instance_valid(_target):
		_target.mesh_changed.disconnect(refresh_buttons)
	super(target)
	if target != null:
		target.mesh_changed.connect(refresh_buttons)


func refresh_buttons() -> void:
	super()
	if is_sculpting() and not _has_displaced():
		set_sculpting(false)


func _add_tool(
		grid: GridContainer, text: String, tooltip: String, tool: Callable,
		condition: Callable) -> Button:
	var button: Button = _op_button(text, tooltip)
	button.pressed.connect(tool)
	grid.add_child(button)
	_register_op(button, condition, true)
	return button


## Add a choice between [param names], the keys of an enum that counts from 0.
func _add_option(
		grid: GridContainer, text: String, names: Array, tooltip: String) -> OptionButton:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 11)
	grid.add_child(label)
	var option := OptionButton.new()
	for name_of: String in names:
		option.add_item(name_of.capitalize())
	option.tooltip_text = tooltip
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(option)
	return option


func _has_displaced() -> bool:
	return _target != null and _target.go_build_mesh != null \
			and _target.go_build_mesh.faces.any(
					func(face: GoBuildFace) -> bool: return face.is_displaced())


func _cond_displaced_any() -> bool:
	return _has_displaced() and _faces().any(func(fi: int) -> bool:
			return _target.go_build_mesh.faces[fi].is_displaced())


## The faces to work on: the selected ones, or all in Object mode.
func _faces() -> Array[int]:
	var result: Array[int] = []
	if _cond_face_any():
		result.assign(_target.selection.get_selected_faces())
	elif _cond_face_any_or_object():
		result.assign(range(_target.go_build_mesh.faces.size()))
	return result


func _on_displace_pressed() -> void:
	if _spread(_on_displace_pressed):
		return
	var faces: Array[int] = DisplaceOperation.usable(_target.go_build_mesh, _faces())
	if faces.size() < _faces().size():
		_tell("%d hollow faces of %s cannot be displaced. Cut them into parts first." % [
				_faces().size() - faces.size(), _target.name])
	if faces.is_empty():
		return
	var level: int = int(_detail_spin.value)
	_run_op("Displace Faces", func(mesh: GoBuildMesh) -> void:
			DisplaceOperation.set_level(mesh, faces, level), false)


func _on_flatten_pressed() -> void:
	if _spread(_on_flatten_pressed):
		return
	var faces: Array[int] = _faces()
	_run_op("Flatten Displacement", func(mesh: GoBuildMesh) -> void:
			DisplaceOperation.flatten(mesh, faces), false)


func _on_remove_pressed() -> void:
	if _spread(_on_remove_pressed):
		return
	var faces: Array[int] = _faces()
	_run_op("Remove Displacement", func(mesh: GoBuildMesh) -> void:
			DisplaceOperation.set_level(mesh, faces, 0), false)


func _on_make_real_pressed() -> void:
	if _spread(_on_make_real_pressed, true) or not _has_displaced():
		return
	_run_op("Make Displacement Real", func(mesh: GoBuildMesh) -> void:
			DisplaceOperation.make_real(mesh))

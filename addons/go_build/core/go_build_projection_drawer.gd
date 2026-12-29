## "Project Mesh" drawer: the options of [GoBuildProjection], and buttons to use it on the
## selected vertices, edges or faces, or in Object mode on all selected nodes.
@tool
class_name GoBuildProjectionDrawer
extends GoBuildDrawer

# Self-preloads — dependency order.
const _DRAWER_SCRIPT_P     := preload("res://addons/go_build/core/go_build_drawer.gd")
const _HELPERS_SCRIPT_P    := preload(
		"res://addons/go_build/core/go_build_transform_helpers.gd")
const _PROJECTION_SCRIPT_P := preload("res://addons/go_build/core/go_build_projection.gd")
const _BAR_SCRIPT_P        := preload("res://addons/go_build/core/go_build_preview_bar.gd")

const _SECTION := "go_build_projection"
## The options that only change where vertices go, not what they find.
const _OFFSETS: Array[StringName] = [&"surface_offset", &"normal_offset"]

# Widgets — exposed for tests.
var _project_btn: Button = null
var _preview_bar: GoBuildPreviewBar = null
var _direction_option: OptionButton = null

var _projection := GoBuildProjection.new()
## What is projected.  See [method _choice].
var _projected: Dictionary = {}


func _ready() -> void:
	_setup_drawer("Project Mesh", false)
	var grid := GridContainer.new()
	grid.columns = 2
	_content.add_child(grid)
	_add_direction(grid)
	_add_number(grid, "Start offset", &"start_offset", 0.0, 25.0,
		"Start this far behind the vertices, in metres,\n"
		+ "to find surfaces that already go through the mesh.")
	_add_number(grid, "Max distance", &"max_distance", 0.0, 250.0,
		"How far to look, in metres.\n"
		+ "Vertices that find nothing stay where they are.")
	_add_number(grid, "Surface offset", &"surface_offset", -10.0, 10.0,
		"Stop this far before the surface, in metres,\n"
		+ "back the way the vertices came.")
	_add_number(grid, "Normal offset", &"normal_offset", -10.0, 10.0,
		"Lift the vertices off the surface by this much, in metres,\n"
		+ "straight away from it.")
	var backs: CheckBox = _add_check_box(_content, "Hit back-faces",
		"Also stop at the backs of faces.\n"
		+ "When off, vertices go through them to the next front.")
	backs.button_pressed = _remembered(&"hit_backs")
	backs.toggled.connect(func(is_on: bool) -> void: _change(&"hit_backs", is_on))

	_project_btn = _op_button("Project",
		"Move each selected vertex onto the surface of what else is in the scene.\n"
		+ "In Object mode, all vertices of the selected meshes.\n"
		+ "Shows the result first.")
	_project_btn.pressed.connect(_on_project_pressed)
	_content.add_child(_project_btn)
	_register_op(_project_btn, _cond_can_project)

	_preview_bar = GoBuildPreviewBar.new(
			"Move the vertices to where they are shown", "Leave the vertices as they were")
	_preview_bar.add_button("Update",
			"Project again, with the direction of the present view (Space).", _on_update_pressed)
	_preview_bar.applied.connect(_on_apply_pressed)
	_preview_bar.cancelled.connect(cancel_preview)
	_content.add_child(_preview_bar)
	_projection.stopped.connect(_sync_preview_bar)

	if Engine.is_editor_hint():
		EditorInterface.get_selection().selection_changed.connect(refresh_buttons)


func _exit_tree() -> void:
	_projection.stop()


## Also ends the preview once something else is selected.
func refresh_buttons() -> void:
	super.refresh_buttons()
	if _projection.is_active() and _choice() != _projected:
		cancel_preview()


## Apply, cancel or update the preview.  Returns whether [param key], a key press, was one of
## its shortcuts.
func handle_preview_key(key: InputEventKey) -> bool:
	if not _projection.is_active():
		return false
	if key.get_keycode_with_modifiers() == KEY_SPACE:
		_on_update_pressed()
		return true
	return _preview_bar.handle_key(key)


func _add_direction(grid: GridContainer) -> void:
	var label := Label.new()
	label.text = "Direction"
	label.add_theme_font_size_override("font_size", 11)
	grid.add_child(label)
	_direction_option = OptionButton.new()
	for text: String in ["View", "Surface normal", "World down", "Object down"]:
		_direction_option.add_item(text)
	_direction_option.tooltip_text = (
		"Which way the vertices go:\n"
		+ "View: the way you look when you press Project or Space.\n"
		+ "Surface normal: inwards, against the direction their faces point in.\n"
		+ "World down: straight down.\n"
		+ "Object down: down as the object is turned.")
	_direction_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_direction_option.selected = _remembered(&"direction")
	_direction_option.item_selected.connect(
			func(index: int) -> void: _change(&"direction", index))
	grid.add_child(_direction_option)


func _add_number(
		grid: GridContainer, text: String, option: StringName,
		low: float, high: float, tooltip: String) -> void:
	var spin_box: SpinBox = _add_spin_box(grid, text, low, high, 0.01, tooltip)
	spin_box.suffix = "m"
	spin_box.value = _remembered(option)
	spin_box.value_changed.connect(func(value: float) -> void: _change(option, value))


## Give [param option] of the projection the value it had last in this project, and return it.
func _remembered(option: StringName) -> Variant:
	if Engine.is_editor_hint():
		_projection.set(option, EditorInterface.get_editor_settings().get_project_metadata(
				_SECTION, option, _projection.get(option)))
	return _projection.get(option)


func _change(option: StringName, value: Variant) -> void:
	_projection.set(option, value)
	if Engine.is_editor_hint():
		EditorInterface.get_editor_settings().set_project_metadata(_SECTION, option, value)
	if not _projection.is_active():
		return
	if option in _OFFSETS:
		_projection.place_vertices()
	else:
		_projection.project(_scene_root())
	_sync_preview_bar()


## The vertices to project, by node: what is selected, or in Object mode everything.
func _choice() -> Dictionary:
	var choice: Dictionary = {}
	if _target != null and _target.selection.get_mode() != SelectionManager.Mode.OBJECT:
		if _cond_any_selection():
			choice[_target] = GoBuildTransformHelpers.get_affected_vertex_indices(_target)
		return choice
	for node: GoBuildMeshInstance in _selected_nodes():
		choice[node] = SelectionHelpers.all_elements(
				node.go_build_mesh, SelectionManager.Mode.VERTEX)
	return choice


func _cond_can_project() -> bool:
	if not GoBuildProjection.can_project():
		return false
	if _target != null and _target.selection.get_mode() != SelectionManager.Mode.OBJECT:
		return _cond_any_selection()
	return not _selected_nodes().is_empty()


func _scene_root() -> Node:
	return EditorInterface.get_edited_scene_root() if Engine.is_editor_hint() else get_parent()


func _view_direction() -> Vector3:
	var camera: Camera3D = _plugin.call("view_camera") if _plugin != null else null
	return -camera.global_basis.z if camera != null else Vector3.DOWN


func _sync_preview_bar() -> void:
	_preview_bar.visible = _projection.is_active()
	_project_btn.visible = not _projection.is_active()
	if _projection.is_active():
		_preview_bar.show_state("%d of %d vertices found a surface."
				% [_projection.hit_count, _projection.total], _projection.hit_count > 0)


func _on_project_pressed() -> void:
	_projected = _choice()
	# Another tool may be showing its own preview on one of them.
	if _projected.is_empty() or _projected.keys().any(
			func(node: GoBuildMeshInstance) -> bool: return node.is_previewing()):
		return
	_projection.start(_projected, _scene_root(), _view_direction())
	_sync_preview_bar()


func _on_update_pressed() -> void:
	_projection.project(_scene_root(), _view_direction())
	_sync_preview_bar()


func _on_apply_pressed() -> void:
	if _plugin == null or _projection.hit_count == 0:
		return
	_projection.apply(_plugin.get_undo_redo())
	_sync_preview_bar()


## Leave the vertices as they were.  Does nothing without a preview.
func cancel_preview() -> void:
	_projection.stop()
	_sync_preview_bar()

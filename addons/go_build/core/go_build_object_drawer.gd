## "Object" drawer: operations on whole meshes, for all selected nodes at once.
##
## The plugin only edits one node, and none while several are selected, so unlike the
## other drawers this one goes by the editor's own selection.
@tool
class_name GoBuildObjectDrawer
extends GoBuildDrawer

# Self-preloads — dependency order.
const _SEL_MGR_SCRIPT_O   := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INST_SCRIPT_O := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT_O    := preload("res://addons/go_build/core/go_build_drawer.gd")
const _HELPERS_SCRIPT_O   := preload(
		"res://addons/go_build/core/go_build_transform_helpers.gd")
const _BOOLEAN_SCRIPT_O   := preload(
		"res://addons/go_build/mesh/operations/boolean_operation.gd")
const _DROP_SCRIPT_O      := preload("res://addons/go_build/core/go_build_drop.gd")
const _TOOLS_SCRIPT_O     := preload("res://addons/go_build/core/go_build_object_tools.gd")
const _BAR_SCRIPT_O       := preload("res://addons/go_build/core/go_build_preview_bar.gd")
const _PREVIEW_SCRIPT_O   := preload(
		"res://addons/go_build/core/go_build_boolean_preview.gd")

# Widgets — exposed for tests.
var _merge_btn: Button = null
var _separate_btn: Button = null
var _center_btn: Button = null
var _origin_btn: Button = null
var _bake_scale_btn: Button = null
## The buttons that preview a boolean, by [enum BooleanOperation.Mode].
var _boolean_btns: Array[Button] = []
var _preview_bar: GoBuildPreviewBar = null

var _preview := GoBuildBooleanPreview.new()


func _ready() -> void:
	_setup_drawer("Object", true)
	var grid := GridContainer.new()
	grid.columns = 2
	_content.add_child(grid)

	_merge_btn = _add_button(grid, "Merge Meshes",
		"Merge the selected meshes into the first one selected.\n"
		+ "Where their open edges meet, they are joined.",
		_on_merge_pressed, func() -> bool: return _nodes().size() > 1)
	_separate_btn = _add_button(grid, "Separate",
		"Split the loose parts of the selected meshes into nodes of their own.\n"
		+ "With faces selected in Face mode, split those off instead.",
		_on_separate_pressed, _cond_any_node)
	_center_btn = _add_button(grid, "Center Origin",
		"Move the origin of the selected nodes to the middle of their mesh.\n"
		+ "Nothing else moves.",
		_on_center_pressed, _cond_any_node)
	_origin_btn = _add_button(grid, "Origin to Sel.",
		"Move the node's origin to the middle of the selected vertices,\n"
		+ "edges or faces, or to their pivot (T) if you placed it.\n"
		+ "Nothing else moves.",
		_on_origin_pressed, _cond_any_selection)
	_bake_scale_btn = _add_button(grid, "Bake Scale",
		"Put the scale of the selected nodes into their meshes,\n"
		+ "so that the nodes have a scale of 1.",
		_on_bake_scale_pressed, _cond_any_node)
	if GoBuildDrop.can_drop():
		_add_button(grid, "Drop to Surface",
			"Drop the selected nodes onto what is below them (Page Down).\n"
			+ "They are raised if they are partly sunk into it.",
			_on_drop_pressed, _cond_any_node)
	_add_boolean_controls(grid)

	if Engine.is_editor_hint():
		EditorInterface.get_selection().selection_changed.connect(refresh_buttons)


func _exit_tree() -> void:
	_preview.stop()


func _process(_delta: float) -> void:
	if _preview.update():
		_sync_preview_controls()


## Also ends the preview once its nodes are no longer the ones selected.
func refresh_buttons() -> void:
	super.refresh_buttons()
	if _preview.is_active() and not _preview.is_for(_nodes()):
		_preview.stop()
	_sync_preview_controls()


## Drop the selected nodes, if all of them are meshes of GoBuild.  Returns whether they are.
func trigger_drop() -> bool:
	if not GoBuildDrop.can_drop() or not _cond_any_node() \
			or _nodes().size() < EditorInterface.get_selection().get_selected_nodes().size():
		return false
	_on_drop_pressed()
	return true


## Apply, cancel or swap the boolean preview.  Returns whether [param key], a key press,
## was one of its shortcuts.
func handle_preview_key(key: InputEventKey) -> bool:
	if not _preview.is_active():
		return false
	if key.get_keycode_with_modifiers() == KEY_X:
		_on_swap_pressed()
		return true
	return _preview_bar.handle_key(key)


func _add_boolean_controls(grid: GridContainer) -> void:
	var tooltips: Array[String] = [
		"Join two selected solids into one, without the parts inside.",
		"Cut the second selected solid out of the first one.",
		"Keep only what two selected solids have in common."]
	for mode: BooleanOperation.Mode in BooleanOperation.Mode.values():
		var button: Button = _add_button(
				grid, BooleanOperation.Mode.find_key(mode).capitalize(),
				tooltips[mode] + "\nShows the result first.  Both meshes should be closed.",
				_on_boolean_pressed.bind(mode), _cond_two_nodes)
		button.toggle_mode = true
		_boolean_btns.append(button)

	_preview_bar = GoBuildPreviewBar.new(
			"Replace the two meshes with the result", "Leave the two meshes as they were")
	_preview_bar.add_button(
			"Swap", "Swap the two meshes (X).  The first one stays.", _on_swap_pressed)
	_preview_bar.applied.connect(_on_apply_pressed)
	_preview_bar.cancelled.connect(_on_cancel_pressed)
	_content.add_child(_preview_bar)
	_sync_preview_controls()


## Make the boolean controls show the state of the preview.
func _sync_preview_controls() -> void:
	if _preview_bar == null:
		return
	var active: bool = _preview.is_active()
	for mode: int in _boolean_btns.size():
		_boolean_btns[mode].set_pressed_no_signal(active and mode == _preview.mode)
	_preview_bar.visible = active
	set_process(active)
	if not active:
		return
	var text: String = "%s %s %s" % [
			_preview.first.name, ["+", "−", "∩"][_preview.mode], _preview.second.name]
	if _preview.is_empty:
		text += "\nNothing would be left."
	_preview_bar.show_state(text, not _preview.is_empty)


func _add_button(
		grid: GridContainer, text: String, tooltip: String,
		on_pressed: Callable, condition: Callable) -> Button:
	var button: Button = _op_button(text, tooltip)
	button.pressed.connect(on_pressed)
	grid.add_child(button)
	_register_op(button, condition)
	return button


## The selected nodes that have a mesh, in the order they were selected.
func _nodes() -> Array[GoBuildMeshInstance]:
	var nodes: Array[GoBuildMeshInstance] = []
	if Engine.is_editor_hint():
		for node: Node in EditorInterface.get_selection().get_selected_nodes():
			if node is GoBuildMeshInstance and node.go_build_mesh != null \
					and not node.go_build_mesh.faces.is_empty():
				nodes.append(node)
	return nodes


func _cond_any_node() -> bool:
	return not _nodes().is_empty()


func _cond_two_nodes() -> bool:
	return _nodes().size() == 2


func _on_boolean_pressed(mode: BooleanOperation.Mode) -> void:
	if _plugin == null or not _cond_two_nodes():
		return
	if _preview.is_active() and _preview.mode == mode:
		_preview.stop()
	elif _preview.is_active():
		_preview.start(_preview.first, _preview.second, mode)
	else:
		var nodes: Array[GoBuildMeshInstance] = _nodes()
		_preview.start(nodes[0], nodes[1], mode)
	_sync_preview_controls()


func _on_swap_pressed() -> void:
	if _preview.is_active():
		_preview.swap()
	_sync_preview_controls()


func _on_apply_pressed() -> void:
	if _plugin == null or not _preview.is_active() or _preview.is_empty:
		return
	_preview.update()
	var first: GoBuildMeshInstance = _preview.first
	var second: GoBuildMeshInstance = _preview.second
	var mode: BooleanOperation.Mode = _preview.mode
	var result: GoBuildMesh = _preview.result
	_on_cancel_pressed()
	var node: GoBuildMeshInstance = GoBuildObjectTools.combine(
			first, second, mode, _plugin.get_undo_redo(), result)
	if node != null:
		_select([node])


func _on_cancel_pressed() -> void:
	_preview.stop()
	_sync_preview_controls()


func _on_merge_pressed() -> void:
	if _plugin != null and _nodes().size() > 1:
		_select([GoBuildObjectTools.merge(_nodes(), _plugin.get_undo_redo())])


func _on_separate_pressed() -> void:
	if _plugin == null or not _cond_any_node():
		return
	if _cond_face_any():
		_select(GoBuildObjectTools.separate_faces(
				_target, _target.selection.get_selected_faces(), _plugin.get_undo_redo()))
	else:
		_select(GoBuildObjectTools.separate(_nodes(), _plugin.get_undo_redo()))


func _on_center_pressed() -> void:
	if _plugin != null:
		GoBuildObjectTools.center_origins(_nodes(), _plugin.get_undo_redo())


func _on_origin_pressed() -> void:
	if _plugin == null or not _cond_any_selection():
		return
	var selected: Array[int] = GoBuildTransformHelpers.get_affected_vertex_indices(_target)
	GoBuildObjectTools.move_origin(_target,
			_target.selection.pivot if _target.selection.has_pivot()
			else _target.go_build_mesh.compute_centroid(selected), _plugin.get_undo_redo())


func _on_bake_scale_pressed() -> void:
	if _plugin != null:
		GoBuildObjectTools.bake_scales(_nodes(), _plugin.get_undo_redo())


func _on_drop_pressed() -> void:
	if _plugin != null:
		# While a boolean is previewed, the nodes do not show their own meshes.
		_on_cancel_pressed()
		GoBuildDrop.drop_nodes(
				_nodes(), EditorInterface.get_edited_scene_root(), _plugin.get_undo_redo())

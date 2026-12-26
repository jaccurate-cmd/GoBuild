## "Pick & Replace Material" drawer: holds the material picked off a face, assigns it to
## others, and replaces one material by it across the scene.
##
## Modelled on Lift Material and the Find / Replace Material tool in s&box's Hammer.
@tool
class_name GoBuildMaterialToolsDrawer
extends GoBuildDrawer

## Where to look for the material to replace.
enum Scope { SCENE, SELECTION }

# Self-preloads — dependency order.
const _SEL_MGR_SCRIPT_T   := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INST_SCRIPT_T := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT_T    := preload("res://addons/go_build/core/go_build_drawer.gd")
const _ASSIGN_SCRIPT_T    := preload(
		"res://addons/go_build/mesh/operations/material_assign_operation.gd")
const _TOOLS_SCRIPT_T     := preload("res://addons/go_build/core/go_build_object_tools.gd")

## The material to assign, and to replace others by.
var picked: Material = null:
	set(value):
		picked = value
		_show_materials()
## The material to replace; [code]null[/code] stands for faces without one.
var find: Material = null:
	set(value):
		find = value
		_show_materials()

# Widgets — exposed for tests.
var _apply_btn: Button = null
var _use_picked_btn: Button = null
var _scope_option: OptionButton = null
var _match_label: Label = null
var _replace_btn: Button = null
var _select_btn: Button = null
# EditorResourcePicker, which only exists inside the editor.
var _picked_picker: Control = null
var _find_picker: Control = null

## Matching faces by node, as shown by the label.
var _matches: Dictionary = {}


func _ready() -> void:
	_setup_drawer("Pick & Replace Material")
	_content.visibility_changed.connect(refresh_buttons)

	_picked_picker = _add_picker("Picked",
		"Shift+right-click a face in the 3D view to pick its material, or choose one here.\n"
		+ "Ctrl+right-drag over faces to paint them with it.",
		func(material: Resource) -> void: picked = material)
	_apply_btn = _op_button("Apply",
		"Assign the picked material to the selected faces, or in Object mode to all.")
	_apply_btn.pressed.connect(_on_apply_pressed)
	_content.add_child(_apply_btn)
	_register_op(_apply_btn, func() -> bool: return picked != null and _cond_face_any_or_object())

	_content.add_child(HSeparator.new())
	_find_picker = _add_picker("Find",
		"The material to replace.  Leave empty to find faces without a material.",
		func(material: Resource) -> void: find = material)
	_use_picked_btn = _op_button("Find Picked", "Look for the picked material.")
	_use_picked_btn.pressed.connect(func() -> void: find = picked)
	_content.add_child(_use_picked_btn)
	_register_op(_use_picked_btn, func() -> bool: return picked != null)

	_scope_option = OptionButton.new()
	_scope_option.add_item("In the Whole Scene", Scope.SCENE)
	_scope_option.add_item("In Selected Meshes", Scope.SELECTION)
	_scope_option.tooltip_text = "Selected meshes include those below a selected node."
	_scope_option.add_theme_font_size_override("font_size", 11)
	_scope_option.item_selected.connect(func(_index: int) -> void: refresh_buttons())
	_content.add_child(_scope_option)

	_match_label = Label.new()
	_match_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_match_label.add_theme_font_size_override("font_size", 11)
	_content.add_child(_match_label)

	var row := HBoxContainer.new()
	_content.add_child(row)
	_replace_btn = _op_button("Replace with Picked",
		"Give the faces found the picked material instead.")
	_replace_btn.pressed.connect(_on_replace_pressed)
	row.add_child(_replace_btn)
	_register_op(_replace_btn, _cond_replace)
	_select_btn = _op_button("Select",
		"Select the faces found if they are all on one mesh, or else the meshes.")
	_select_btn.pressed.connect(_on_select_pressed)
	row.add_child(_select_btn)
	_register_op(_select_btn, func() -> bool: return not _matches.is_empty())

	if Engine.is_editor_hint():
		EditorInterface.get_selection().selection_changed.connect(refresh_buttons)


func set_plugin(plugin: EditorPlugin) -> void:
	super.set_plugin(plugin)
	if plugin != null:
		plugin.get_undo_redo().history_changed.connect(refresh_buttons)  # New actions.
		plugin.get_undo_redo().version_changed.connect(refresh_buttons)  # Undo and redo.


## Also searches again, but only while the drawer is open.
func refresh_buttons() -> void:
	if is_open():
		_find_matches()
	super.refresh_buttons()


## Take over the material of a face, and show it.
func pick(mesh: GoBuildMesh, face_index: int) -> void:
	picked = MaterialAssignOperation.material_of(mesh, face_index)
	set_open(true)


func _cond_replace() -> bool:
	return picked != null and not _matches.is_empty() \
			and not MaterialAssignOperation.is_same_material(find, picked)


func _add_picker(text: String, tooltip: String, on_changed: Callable) -> Control:
	if not Engine.is_editor_hint():
		return null
	var row := HBoxContainer.new()
	_content.add_child(row)
	var label := Label.new()
	label.text = text
	label.tooltip_text = tooltip
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.custom_minimum_size.x = 48
	label.add_theme_font_size_override("font_size", 11)
	row.add_child(label)
	var picker := EditorResourcePicker.new()
	picker.base_type = "Material"
	picker.tooltip_text = tooltip
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.resource_changed.connect(on_changed)
	picker.resource_selected.connect(func(material: Resource, _inspect: bool) -> void:
			EditorInterface.edit_resource(material))
	row.add_child(picker)
	return picker


func _show_materials() -> void:
	if _picked_picker != null:
		_picked_picker.set("edited_resource", picked)
	if _find_picker != null:
		_find_picker.set("edited_resource", find)
	refresh_buttons()


func _find_matches() -> void:
	_matches.clear()
	var count: int = 0
	for node: GoBuildMeshInstance in _nodes_to_search():
		var faces: Array[int] = MaterialAssignOperation.faces_with(node.go_build_mesh, find)
		if not faces.is_empty():
			_matches[node] = faces
			count += faces.size()
	_match_label.text = "%d %s%s on %d %s" % [
			count, "face" if count == 1 else "faces",
			" without a material" if find == null else "",
			_matches.size(), "mesh" if _matches.size() == 1 else "meshes"]


func _nodes_to_search() -> Array[GoBuildMeshInstance]:
	var root: Node = EditorInterface.get_edited_scene_root() if Engine.is_editor_hint() else null
	if root == null:
		return []
	var nodes: Array[GoBuildMeshInstance] = GoBuildObjectTools.meshes_in_scene(root)
	if _scope_option.get_selected_id() == Scope.SCENE:
		return nodes
	var selected: Array[Node] = EditorInterface.get_selection().get_selected_nodes()
	return nodes.filter(func(node: Node) -> bool:
			return selected.any(func(above: Node) -> bool:
					return above == node or above.is_ancestor_of(node)))


func _on_apply_pressed() -> void:
	if picked == null or not _cond_face_any_or_object():
		return
	var faces: Array[int] = _target.selection.get_selected_faces()
	if not _cond_face_any():
		faces.assign(range(_target.go_build_mesh.faces.size()))
	_run_op("Apply Material", MaterialAssignOperation.apply_material.bind(faces, picked), false)


func _on_replace_pressed() -> void:
	_find_matches()
	if _plugin == null or picked == null or _matches.is_empty():
		return
	var nodes: Array[GoBuildMeshInstance] = []
	nodes.assign(_matches.keys())
	GoBuildObjectTools.replace_material(nodes, find, picked, _plugin.get_undo_redo())
	refresh_buttons()


func _on_select_pressed() -> void:
	_find_matches()
	var matches: Dictionary = _matches.duplicate()
	var nodes: Array[GoBuildMeshInstance] = []
	nodes.assign(matches.keys())
	if nodes.is_empty():
		return
	if nodes != [_target]:
		_select(nodes)
	if nodes.size() == 1:
		# Once the plugin has taken up the node, because it carries the mode over.
		_make_select_faces_fn(nodes[0], matches[nodes[0]]).call_deferred()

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
const _TOOLS_SCRIPT_O     := preload("res://addons/go_build/core/go_build_object_tools.gd")

# Widgets — exposed for tests.
var _merge_btn: Button = null
var _separate_btn: Button = null
var _center_btn: Button = null
var _origin_btn: Button = null
var _bake_scale_btn: Button = null
var _union_btn: Button = null
var _subtract_btn: Button = null
var _intersect_btn: Button = null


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
		+ "edges or faces.  Nothing else moves.",
		_on_origin_pressed, _cond_any_selection)
	_bake_scale_btn = _add_button(grid, "Bake Scale",
		"Put the scale of the selected nodes into their meshes,\n"
		+ "so that the nodes have a scale of 1.",
		_on_bake_scale_pressed, _cond_any_node)
	_union_btn = _add_button(grid, "Union",
		"Join two selected solids into one, without the parts inside.\n"
		+ "Both meshes should be closed.",
		_on_boolean_pressed.bind(BooleanOperation.Mode.UNION), _cond_two_nodes)
	_subtract_btn = _add_button(grid, "Subtract",
		"Cut the second selected solid out of the first one.\n"
		+ "Both meshes should be closed.",
		_on_boolean_pressed.bind(BooleanOperation.Mode.SUBTRACT), _cond_two_nodes)
	_intersect_btn = _add_button(grid, "Intersect",
		"Keep only what two selected solids have in common.\n"
		+ "Both meshes should be closed.",
		_on_boolean_pressed.bind(BooleanOperation.Mode.INTERSECT), _cond_two_nodes)

	if Engine.is_editor_hint():
		EditorInterface.get_selection().selection_changed.connect(refresh_buttons)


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
	var nodes: Array[GoBuildMeshInstance] = _nodes()
	var result: GoBuildMeshInstance = GoBuildObjectTools.combine(
			nodes[0], nodes[1], mode, _plugin.get_undo_redo())
	if result == null:
		push_warning("GoBuild: nothing would be left of these meshes, so they were not changed.")
	else:
		_select([result])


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
			_target.go_build_mesh.compute_centroid(selected), _plugin.get_undo_redo())


func _on_bake_scale_pressed() -> void:
	if _plugin != null:
		GoBuildObjectTools.bake_scales(_nodes(), _plugin.get_undo_redo())


static func _select(nodes: Array[GoBuildMeshInstance]) -> void:
	var selection: EditorSelection = EditorInterface.get_selection()
	selection.clear()
	for node: GoBuildMeshInstance in nodes:
		selection.add_node(node)

## Base class for all GoBuild collapsible drawer subcomponents.
##
## Provides:
##   - A standard collapsible header (▶ / ▼ toggle button).
##   - [member _content] [VBoxContainer] — subclasses add their UI children here.
##   - Shared [method _op_button], [method _register_op] helpers.
##   - Shared [method _run_op] that wraps [method GoBuildMeshInstance.apply_operation].
##   - [method set_plugin] / [method set_target] virtual entry points.
##   - [method refresh_buttons] that iterates the [member _op_entries] registry.
##   - [method set_open] / [method is_open] for programmatic open/close.
##
## Subclasses should:
##   1. Call [method _setup_drawer] from their own [method Node._ready], passing
##      the drawer title and whether it starts open.
##   2. Add all widget children to [member _content] after calling [code]_setup_drawer[/code].
##   3. Override [method set_plugin] and [method set_target] calling [code]super[/code].
##   4. Add conditions and buttons via [method _register_op].
##   5. Override [method refresh] for extra refresh logic (e.g. slot list rebuilds);
##      default implementation just calls [method refresh_buttons].
@tool
class_name GoBuildDrawer
extends VBoxContainer

# Self-preloads — SelectionManager and GoBuildMeshInstance are referenced at
# compile time in type annotations and must be pre-registered.
const _SEL_MGR_SCRIPT       := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _PARAM_PREVIEW_SCRIPT := preload("res://addons/go_build/core/go_build_param_preview.gd")
const _JOINT_EDIT_SCRIPT    := preload("res://addons/go_build/core/go_build_joint_edit.gd")

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

var _plugin: EditorPlugin          = null
var _target: GoBuildMeshInstance   = null

## All [Button] → [Callable] condition pairs registered via [method _register_op].
## Iterated by [method refresh_buttons] to update [member Button.disabled].
var _op_entries: Array = []

## The changes of the tool that [method _spread] is running, or [code]null[/code].
var _joint: GoBuildJointEdit = null
## The previews it wants, see [method _begin_preview].
var _previews: Array[GoBuildParamPreview] = []

## Interior content container. All subclass UI children go here.
var _content: VBoxContainer = null

# Internal — header toggle button for set_open / is_open.
var _header_btn: Button = null

# Title stored so the header text can be reconstructed on toggle.
var _drawer_title: String = ""


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Provide the owning [EditorPlugin] so operations can call
## [method EditorPlugin.get_undo_redo].
## Subclasses that need the plugin reference for their own logic should
## override this and call [code]super.set_plugin(plugin)[/code] first.
func set_plugin(plugin: EditorPlugin) -> void:
	_plugin = plugin


## Point the drawer at a new mesh instance (or [code]null[/code] to clear).
## Subclasses that cache target-derived state should override this and call
## [code]super.set_target(target)[/code] first.
func set_target(target: GoBuildMeshInstance) -> void:
	_target = target


## Full refresh: update button states and any dynamic UI.
## The default implementation calls [method refresh_buttons].
## Override in subclasses that also need to rebuild dynamic children.
func refresh() -> void:
	refresh_buttons()


## Update [member Button.disabled] for every registered operation button
## based on each button's condition callable.
## Call this on selection-changed events.
func refresh_buttons() -> void:
	for entry in _op_entries:
		entry.button.disabled = _first_mesh_where(entry.condition) == null if entry.spreads \
				else not entry.condition.call()


## Expand the drawer (show its content container).
## No-op when already open.
func set_open(value: bool) -> void:
	if _content == null or _header_btn == null:
		return
	if _content.visible == value:
		return
	_content.visible = value
	_header_btn.set_pressed_no_signal(value)
	_header_btn.text = ("\u25bc  " if value else "\u25b6  ") + _drawer_title


## Return [code]true[/code] when the content container is currently visible.
func is_open() -> bool:
	return _content != null and _content.visible


# ---------------------------------------------------------------------------
# Protected UI construction helpers
# ---------------------------------------------------------------------------

## Build the collapsible header and content pair.
## Subclasses must call this from their own [method Node._ready] before
## adding any children to [member _content].
## [param title] is the human-readable section name (e.g. "Vertex").
## [param open] sets the initial visible state.
func _setup_drawer(title: String, open: bool = false) -> void:
	_drawer_title = title

	_header_btn = Button.new()
	_header_btn.text = ("\u25bc  " if open else "\u25b6  ") + title
	_header_btn.toggle_mode = true
	_header_btn.button_pressed = open
	_header_btn.flat = true
	_header_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_header_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_btn.add_theme_font_size_override("font_size", 11)
	add_child(_header_btn)

	_content = VBoxContainer.new()
	_content.visible = open
	add_child(_content)

	_header_btn.toggled.connect(func(pressed: bool) -> void:
		_content.visible = pressed
		_header_btn.text = ("\u25bc  " if pressed else "\u25b6  ") + _drawer_title
	)


## Add a labelled [EditorResourcePicker] for resources of [param base_type] to
## [member _content].  Clicking the resource opens it in the Inspector.  Returns
## [code]null[/code] outside the editor, where the picker does not exist.
func _add_picker(
		base_type: String, text: String, tooltip: String, on_changed: Callable) -> Control:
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
	picker.base_type = base_type
	picker.tooltip_text = tooltip
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.resource_changed.connect(on_changed)
	picker.resource_selected.connect(func(resource: Resource, _inspect: bool) -> void:
			EditorInterface.edit_resource(resource))
	row.add_child(picker)
	return picker


## Create a standard disabled operation [Button] with full-width sizing.
func _op_button(text: String, tooltip: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", 11)
	btn.tooltip_text = tooltip
	btn.disabled = true
	return btn


## Add a labelled [SpinBox] to [param grid], which has two columns.
func _add_spin_box(
		grid: GridContainer, text: String,
		low: float, high: float, step: float, tooltip: String) -> SpinBox:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 11)
	grid.add_child(label)
	var spin_box := SpinBox.new()
	spin_box.min_value = low
	spin_box.max_value = high
	spin_box.step = step
	spin_box.tooltip_text = tooltip
	spin_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(spin_box)
	return spin_box


## Add a [CheckBox] to [param parent].
func _add_check_box(parent: Control, text: String, tooltip: String) -> CheckBox:
	var check := CheckBox.new()
	check.text = text
	check.add_theme_font_size_override("font_size", 11)
	check.tooltip_text = tooltip
	parent.add_child(check)
	return check


## Register [param btn] so [method refresh_buttons] will enable it when
## [param condition].call() returns [code]true[/code] and disable it otherwise.
## Call once per button inside [method Node._ready], after each button is added
## to its parent container.
## With [param spreads], it is enough if the condition holds for one of the meshes that are
## edited together.  For tools that use [method _spread].
func _register_op(btn: Button, condition: Callable, spreads: bool = false) -> void:
	_op_entries.append({"button": btn, "condition": condition, "spreads": spreads})


## The first of the meshes edited together for which [param condition] holds, which looks at
## [member _target].  [code]null[/code] if there is none.
func _first_mesh_where(condition: Callable) -> GoBuildMeshInstance:
	var before: GoBuildMeshInstance = _target
	if before == null:
		return null
	var found: GoBuildMeshInstance = null
	for node: GoBuildMeshInstance in before.partners.all():
		_target = node
		if condition.call():
			found = node
			break
	_target = before
	return found


## Show [param text] for a moment in the corner of the editor.
static func _tell(text: String) -> void:
	if Engine.is_editor_hint():
		EditorInterface.get_editor_toaster().push_toast(text)


## Ask before going on with [param on_confirmed].
static func _confirm(
		title: String, message: String, ok_text: String, on_confirmed: Callable) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = title
	dialog.dialog_text = message
	dialog.ok_button_text = ok_text
	dialog.confirmed.connect(on_confirmed)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	EditorInterface.popup_dialog_centered(dialog)


## Ask before [param nodes] become the one node [param kept].
static func _confirm_merge(
		nodes: Array[GoBuildMeshInstance], kept: GoBuildMeshInstance,
		on_confirmed: Callable) -> void:
	_confirm("Merge Meshes", merge_question(nodes, kept), "Merge", on_confirmed)


## After nodes became the one node [param kept]: select [param elements] of it.
## [param leader] was [member _target] before that.
func _select_in_merged(
		leader: GoBuildMeshInstance, kept: GoBuildMeshInstance,
		mode: SelectionManager.Mode, elements: Array[int]) -> void:
	if not leader.is_inside_tree():
		# It was below the other in the scene and is gone, so go on with that one.
		EditorInterface.get_selection().add_node(kept)
	kept.selection.set_mode(mode)
	kept.selection.set_selected_elements(elements)
	kept.update_gizmos()
	refresh()


static func merge_question(
		nodes: Array[GoBuildMeshInstance], kept: GoBuildMeshInstance) -> String:
	var names := PackedStringArray()
	for node: GoBuildMeshInstance in nodes:
		if node != kept:
			names.append("\"%s\"" % node.name)
	var gone: String = names[0] if names.size() == 1 else "%d meshes" % names.size()
	return ("Merge %s into \"%s\"?\n" % [gone, kept.name]
			+ "They become one node. Undo brings them back.")


## Lets a tool work on all meshes that are edited together: if there are several, calls
## [param tool] with each of them as [member _target], makes one undo step of what it does with
## [method _run_op], or one preview with [method _begin_preview], and returns
## [code]true[/code].  So a tool starts with
## [codeblock]
## func _on_flip_pressed() -> void:
##     if _spread(_on_flip_pressed):
##         return
## [/codeblock]
## See [method GoBuildPartners.to_change] for [param whole].
func _spread(tool: Callable, whole: bool = false) -> bool:
	if _joint != null or _plugin == null or _target == null or not _target.partners.has_any():
		return false
	var leader: GoBuildMeshInstance = _target
	_joint = GoBuildJointEdit.new()
	for node: GoBuildMeshInstance in leader.partners.to_change(whole):
		_target = node
		tool.call()
	_target = leader
	_joint.commit(_plugin.get_undo_redo())
	_joint = null
	refresh()
	if not _previews.is_empty():
		var previews: Array[GoBuildParamPreview] = _previews
		_previews = []
		_plugin.call("begin_param_preview", previews)
	return true


## Let the user set the parameter of [param preview] for [member _target] with the mouse.
func _begin_preview(preview: GoBuildParamPreview) -> void:
	preview.node = _target
	if _joint != null:
		_previews.append(preview)
	else:
		_plugin.call("begin_param_preview", [preview] as Array[GoBuildParamPreview])


## [code]true[/code] with at least one vertex, edge or face selected.
func _cond_any_selection() -> bool:
	if _target == null:
		return false
	match _target.selection.get_mode():
		SelectionManager.Mode.VERTEX:
			return not _target.selection.get_selected_vertices().is_empty()
		SelectionManager.Mode.EDGE:
			return not _target.selection.get_selected_edges().is_empty()
		SelectionManager.Mode.FACE:
			return not _target.selection.get_selected_faces().is_empty()
	return false


## [code]true[/code] in Face mode with at least one face selected.
func _cond_face_any() -> bool:
	return _target != null \
			and _target.selection.get_mode() == SelectionManager.Mode.FACE \
			and not _target.selection.get_selected_faces().is_empty()


## [code]true[/code] in Face mode with at least two faces selected.
func _cond_face_multiple() -> bool:
	return _cond_face_any() and _target.selection.get_selected_faces().size() >= 2


## [code]true[/code] in Face mode with a selection, or in Object mode with a mesh.
func _cond_face_any_or_object() -> bool:
	return _cond_face_any() or (_target != null and _target.go_build_mesh != null
			and _target.selection.get_mode() == SelectionManager.Mode.OBJECT)


## Apply [param op_callable] as a single undo/redo [param action_name] on the
## active target, then optionally clear the selection and refresh gizmos.
##
## Panel-level stats and button refresh are driven by the
## [signal GoBuildMeshInstance.mesh_changed] signal emitted by
## [method GoBuildMeshInstance.bake] — no explicit call needed here.
## [param op_callable] is called with the mesh to change.  It must not use [member _target],
## because another node can be selected by the time it is redone.
## Set [param clear_selection] to [code]false[/code] for operations that should
## preserve the selection (e.g. Flip Normals, material assignment).
func _run_op(
		action_name: String,
		op_callable: Callable,
		clear_selection: bool = true,
		merge_mode: UndoRedo.MergeMode = UndoRedo.MERGE_DISABLE,
) -> void:
	if _target == null or _plugin == null:
		return
	var node: GoBuildMeshInstance = _target
	var operation: Callable = func() -> void: op_callable.call(node.go_build_mesh)
	if _joint != null:
		_joint.run(node, action_name, operation, merge_mode)
	else:
		node.apply_operation(action_name, operation, _plugin.get_undo_redo(), merge_mode)
	if clear_selection:
		_target.selection.clear()
	_target.update_gizmos()


## The direction on screen from [param from] to [param to], which are in the space of the
## mesh.  Rightwards if they are in the same place on screen.
func _screen_direction(from: Vector3, to: Vector3) -> Vector2:
	var span: Vector2 = _screen_span(from, to)
	return span.normalized() if span.length() > 1.0 else Vector2.RIGHT


## How far and which way it is on screen from [param from] to [param to], in pixels of the
## 3D view that was used last.  Zero if one of them is behind the camera.
func _screen_span(from: Vector3, to: Vector3) -> Vector2:
	var camera: Camera3D = _plugin.call("view_camera")
	var start: Vector3 = _target.global_transform * from
	var end: Vector3 = _target.global_transform * to
	if camera == null or camera.is_position_behind(start) or camera.is_position_behind(end):
		return Vector2.ZERO
	return camera.unproject_position(end) - camera.unproject_position(start)


## The selected nodes that have a mesh, in the order they were selected.
func _selected_nodes() -> Array[GoBuildMeshInstance]:
	var nodes: Array[GoBuildMeshInstance] = []
	if Engine.is_editor_hint():
		for node: Node in EditorInterface.get_selection().get_selected_nodes():
			if node is GoBuildMeshInstance and node.go_build_mesh != null \
					and not node.go_build_mesh.faces.is_empty():
				nodes.append(node)
	return nodes


## Make [param nodes] what is selected in the editor.
static func _select(nodes: Array[GoBuildMeshInstance]) -> void:
	var selection: EditorSelection = EditorInterface.get_selection()
	selection.clear()
	for node: GoBuildMeshInstance in nodes:
		selection.add_node(node)


# ---------------------------------------------------------------------------
# Post-commit selection helpers
# ---------------------------------------------------------------------------

## Returns a [Callable] that sets [param node]'s edge selection to
## [param edge_indices] and refreshes gizmos. Intended to be used as
## [member GoBuildParamPreview.post_commit_fn] or
## [member GoBuildDragOperation.post_commit_fn].
##
## Example:
##   [codeblock]
##   preview.post_commit_fn = _make_select_edges_fn(_target, new_edges)
##   [/codeblock]
static func _make_select_edges_fn(
		node: GoBuildMeshInstance,
		edge_indices: Array[int],
) -> Callable:
	return func() -> void:
		if node == null or not is_instance_valid(node):
			return
		if edge_indices.is_empty():
			return
		node.selection.set_mode(SelectionManager.Mode.EDGE)
		node.selection.set_selected_edges(edge_indices)
		node.update_gizmos()


## Returns a [Callable] that sets [param node]'s face selection to
## [param face_indices] and refreshes gizmos.
static func _make_select_faces_fn(
		node: GoBuildMeshInstance,
		face_indices: Array[int],
) -> Callable:
	return func() -> void:
		if node == null or not is_instance_valid(node):
			return
		if face_indices.is_empty():
			return
		node.selection.set_mode(SelectionManager.Mode.FACE)
		node.selection.set_selected_faces(face_indices)
		node.update_gizmos()


## Returns a [Callable] that sets [param node]'s vertex selection to
## [param vertex_indices] and refreshes gizmos.
static func _make_select_vertices_fn(
		node: GoBuildMeshInstance,
		vertex_indices: Array[int],
) -> Callable:
	return func() -> void:
		if node == null or not is_instance_valid(node):
			return
		if vertex_indices.is_empty():
			return
		node.selection.set_mode(SelectionManager.Mode.VERTEX)
		node.selection.set_selected_vertices(vertex_indices)
		node.update_gizmos()

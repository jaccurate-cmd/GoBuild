## GoBuild editor side-panel dock.
##
## Displayed in the bottom-left dock slot while the plugin is active.
## Shows the currently selected [GoBuildMeshInstance] and its mesh statistics.
## Future stages will add toolbar buttons for all modelling operations.
@tool
class_name GoBuildPanel
extends VBoxContainer

# Self-preloads: Godot's startup scan reaches go_build_panel.gd before
# selection_manager.gd and go_build_mesh_instance.gd alphabetically.
# Explicit preloads here ensure those class names are registered before
# this script's own class-level type annotations are resolved.
const _DEBUG_SCRIPT            := preload("res://addons/go_build/core/go_build_debug.gd")
const _SEL_MGR_SCRIPT          := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INSTANCE_SCRIPT    := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _SETTINGS_SCRIPT         := \
		preload("res://addons/go_build/core/go_build_project_settings.gd")
const _DRAWER_SCRIPT           := preload("res://addons/go_build/core/go_build_drawer.gd")
const _CREATE_DRAWER_SCRIPT    := \
		preload("res://addons/go_build/core/go_build_create_drawer.gd")
const _VERTEX_DRAWER_SCRIPT    := \
		preload("res://addons/go_build/core/go_build_vertex_drawer.gd")
const _EDGE_DRAWER_SCRIPT      := \
		preload("res://addons/go_build/core/go_build_edge_drawer.gd")
const _FACE_DRAWER_SCRIPT      := \
		preload("res://addons/go_build/core/go_build_face_drawer.gd")
const _DISPLACE_DRAWER_SCRIPT  := \
		preload("res://addons/go_build/core/go_build_displace_drawer.gd")
const _UV_DRAWER_SCRIPT        := \
		preload("res://addons/go_build/core/go_build_uv_drawer.gd")
const _TEXTURE_DRAWER_SCRIPT   := \
		preload("res://addons/go_build/core/go_build_texture_drawer.gd")
const _SURFACE_DRAWER_SCRIPT   := \
		preload("res://addons/go_build/core/go_build_surface_drawer.gd")
const _MATERIALS_DRAWER_SCRIPT := \
		preload("res://addons/go_build/core/go_build_materials_drawer.gd")
const _GENERAL_DRAWER_SCRIPT   := \
		preload("res://addons/go_build/core/go_build_general_drawer.gd")
const _OBJECT_DRAWER_SCRIPT    := \
		preload("res://addons/go_build/core/go_build_object_drawer.gd")
const _PROJECTION_DRAWER_SCRIPT := \
		preload("res://addons/go_build/core/go_build_projection_drawer.gd")
const _SELECTION_DRAWER_SCRIPT := \
		preload("res://addons/go_build/core/go_build_selection_drawer.gd")
const _MATERIAL_TOOLS_SCRIPT   := \
		preload("res://addons/go_build/core/go_build_material_tools_drawer.gd")
const _SHAPE_CATALOG_SCRIPT    := \
	preload("res://addons/go_build/mesh/generators/shape_creation_catalog.gd")
const _SEL_HELPERS_SCRIPT      := preload("res://addons/go_build/core/selection_helpers.gd")
const _UV_PANEL_SCRIPT         := preload("res://addons/go_build/uv/go_build_uv_panel.gd")
const _CHEATSHEET_SCRIPT       := preload("res://addons/go_build/core/go_build_cheatsheet_popup.gd")

const _PLUGIN_CFG_PATH := "res://addons/go_build/plugin.cfg"

## The drawer that has the settings of the sculpt brush.
var displace_drawer: GoBuildDisplaceDrawer = null

var _status_label: Label
var _stats_label: Label
var _context_label: Label      = null
var _mode_buttons: Array[Button] = []
var _target: GoBuildMeshInstance = null
## Whether [method _spread] is running something.
var _is_spreading: bool = false
var _plugin: EditorPlugin = null
var _auto_uv_option: OptionButton = null

## Collapsible drawer subcomponents.
var _create_drawer:   GoBuildCreateDrawer   = null
var _vertex_drawer:   GoBuildVertexDrawer   = null
var _edge_drawer:     GoBuildEdgeDrawer     = null
var _face_drawer:     GoBuildFaceDrawer     = null
var _uv_drawer:       GoBuildUvDrawer       = null
var _texture_drawer:  GoBuildTextureDrawer  = null
var _surface_drawer:  GoBuildSurfaceDrawer  = null
var _materials_drawer: GoBuildMaterialsDrawer = null
var _general_drawer:  GoBuildGeneralDrawer  = null
var _object_drawer:   GoBuildObjectDrawer   = null
var _projection_drawer: GoBuildProjectionDrawer = null
var _selection_drawer: GoBuildSelectionDrawer = null
var _material_tools_drawer: GoBuildMaterialToolsDrawer = null
var _uv_panel:        GoBuildUvPanel        = null



## All collapsible sections.  Before [method _ready] they are [code]null[/code].
func _drawers() -> Array[GoBuildDrawer]:
	return [_create_drawer, _vertex_drawer, _edge_drawer, _face_drawer,
			_uv_drawer, _texture_drawer, _surface_drawer, _materials_drawer, _general_drawer,
			_selection_drawer, _object_drawer, _projection_drawer, _material_tools_drawer,
			displace_drawer]


## Called by the owning [EditorPlugin] immediately after the panel is docked.
## Passes the plugin reference to all drawer subcomponents.
func set_plugin(plugin: EditorPlugin) -> void:
	_plugin = plugin
	for drawer: GoBuildDrawer in _drawers():
		if drawer != null:
			drawer.set_plugin(plugin)


## Called by the owning [EditorPlugin] after project settings are loaded.
## Triggers palette auto-discovery so the dropdown is populated.
func set_project_settings(settings: GoBuildProjectSettings) -> void:
	if _materials_drawer != null:
		_materials_drawer.set_project_settings(settings)


## Called by the plugin whenever the transform mode or a held modifier changes.
## Shows the active operation name in the panel; hides the label when empty.
func update_context(text: String) -> void:
	if _context_label == null:
		return
	_context_label.text = text
	_context_label.visible = not text.is_empty()


func _ready() -> void:
	name = "GoBuild"

	# ── Header ──────────────────────────────────────────────────────────
	var header_row := HBoxContainer.new()
	var header_label := Label.new()
	header_label.text = "GoBuild  v" + _get_plugin_version()
	header_label.add_theme_font_size_override("font_size", 13)
	header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(header_label)
	var help_btn := Button.new()
	help_btn.text = "Help"
	help_btn.tooltip_text = "Show keyboard shortcuts"
	help_btn.add_theme_font_size_override("font_size", 11)
	help_btn.custom_minimum_size = Vector2(40, 0)
	help_btn.pressed.connect(_on_help_pressed)
	header_row.add_child(help_btn)
	add_child(header_row)

	add_child(HSeparator.new())

	# ── Edit Mode ────────────────────────────────────────────────────────
	var mode_label := Label.new()
	mode_label.text = "── Edit Mode ──"
	mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mode_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	mode_label.add_theme_font_size_override("font_size", 11)
	add_child(mode_label)

	var mode_row := HBoxContainer.new()
	add_child(mode_row)

	var mode_names: Array[String] = ["Object", "Vertex", "Edge", "Face"]
	# Default shortcut keys shown in the tooltip.  The actual binding is stored
	# in EditorSettings and can be changed via Editor → Editor Settings → gobuild/shortcuts.
	var mode_keys: Array[String]  = ["1", "2", "3", "4"]
	for i: int in mode_names.size():
		var btn := Button.new()
		btn.text = mode_names[i]
		btn.toggle_mode = true
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 11)
		btn.tooltip_text = (
				"%s mode  (shortcut: %s)\n"
				+ "Rebind: Editor \u2192 Editor Settings \u2192 gobuild/shortcuts"
		) % [mode_names[i], mode_keys[i]]
		btn.pressed.connect(_on_mode_button_pressed.bind(i))
		mode_row.add_child(btn)
		_mode_buttons.append(btn)

	# Object mode active by default.
	_mode_buttons[SelectionManager.Mode.OBJECT].button_pressed = true

	_context_label = Label.new()
	_context_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_context_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_context_label.add_theme_font_size_override("font_size", 11)
	_context_label.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	_context_label.text = ""
	_context_label.visible = false
	add_child(_context_label)

	add_child(HSeparator.new())

	# ── Modelling Operations ──────────────────────────────────────────────
	_create_drawer = GoBuildCreateDrawer.new()
	add_child(_create_drawer)

	_object_drawer = GoBuildObjectDrawer.new()
	add_child(_object_drawer)

	_projection_drawer = GoBuildProjectionDrawer.new()
	add_child(_projection_drawer)

	_vertex_drawer = GoBuildVertexDrawer.new()
	add_child(_vertex_drawer)

	_edge_drawer = GoBuildEdgeDrawer.new()
	add_child(_edge_drawer)

	_face_drawer = GoBuildFaceDrawer.new()
	add_child(_face_drawer)

	displace_drawer = GoBuildDisplaceDrawer.new()
	add_child(displace_drawer)

	_uv_drawer = GoBuildUvDrawer.new()
	add_child(_uv_drawer)

	_texture_drawer = GoBuildTextureDrawer.new()
	add_child(_texture_drawer)

	_surface_drawer = GoBuildSurfaceDrawer.new()
	add_child(_surface_drawer)

	_materials_drawer = GoBuildMaterialsDrawer.new()
	add_child(_materials_drawer)

	_material_tools_drawer = GoBuildMaterialToolsDrawer.new()
	add_child(_material_tools_drawer)

	_selection_drawer = GoBuildSelectionDrawer.new()
	add_child(_selection_drawer)

	_general_drawer = GoBuildGeneralDrawer.new()
	add_child(_general_drawer)

	_show_drawers_for(SelectionManager.Mode.OBJECT)
	_face_drawer.preview_changed.connect(func() -> void: _show_drawers_for(
			SelectionManager.Mode.OBJECT if _target == null else _target.selection.get_mode()))
	_sync_legacy_handles()

	add_child(HSeparator.new())

	# ── Status ───────────────────────────────────────────────────────────
	_status_label = Label.new()
	_status_label.text = "No mesh selected."
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status_label)

	# ── Stats ────────────────────────────────────────────────────────────
	_stats_label = Label.new()
	_stats_label.add_theme_color_override("font_color",
			Color(0.65, 0.65, 0.65))
	_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_stats_label)

	add_child(HSeparator.new())

	# ── Hint ─────────────────────────────────────────────────────────────
	var hint := Label.new()
	hint.text = "Select a GoBuildMeshInstance\nnode to begin editing."
	hint.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	add_child(hint)


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Update the panel to reflect [param target].
## Pass [code]null[/code] to clear the selection display.
func set_target(target: GoBuildMeshInstance) -> void:
	# Cancel any active UV param preview before switching targets.
	if _uv_drawer != null:
		_uv_drawer.cancel_preview()

	# Disconnect from old target's selection signals.
	if _target != null and _target.selection.mode_changed.is_connected(_on_target_mode_changed):
		_target.selection.mode_changed.disconnect(_on_target_mode_changed)
	if _target != null and _target.selection.selection_changed.is_connected(_update_ops_buttons):
		_target.selection.selection_changed.disconnect(_update_ops_buttons)
	if _target != null and _target.mesh_changed.is_connected(_refresh):
		_target.mesh_changed.disconnect(_refresh)

	_target = target
	_sync_legacy_handles()
	for drawer: GoBuildDrawer in _drawers():
		if drawer != null:
			drawer.set_target(target)

	if _target != null:
		_target.selection.mode_changed.connect(_on_target_mode_changed)
		_target.selection.selection_changed.connect(_update_ops_buttons)
		_target.mesh_changed.connect(_refresh)
		_sync_mode_buttons(_target.selection.get_mode())
	else:
		_sync_mode_buttons(SelectionManager.Mode.OBJECT)

	_update_ops_buttons()
	_refresh()
	_sync_legacy_handles()


## Legacy bridge for tests and older call sites.
## Auto UV now lives in [GoBuildGeneralDrawer], but this panel-level field/method
## is kept as a thin wrapper so existing tests and scripts remain valid.
func _on_auto_uv_mode_selected(index: int) -> void:
	if _general_drawer == null:
		return
	_general_drawer._on_auto_uv_mode_selected(index)


## Legacy bridge for tests and older call sites.
func _supports_shape_preview(shape_name: String) -> bool:
	return ShapeCreationCatalog.supports_preview(shape_name)


## Legacy bridge for tests and older call sites.
func _default_shape_params(shape_name: String) -> Dictionary:
	return ShapeCreationCatalog.default_params(shape_name)


## Legacy bridge for tests and older call sites.
func _build_shape_mesh(shape_name: String, params: Dictionary) -> GoBuildMesh:
	return ShapeCreationCatalog.build_mesh(shape_name, params)


## Apply the mode button state that corresponds to [param new_mode].
## Called via the signal from the target's [SelectionManager].
func set_edit_mode(new_mode: SelectionManager.Mode) -> void:
	if _target != null:
		_target.switch_mode(new_mode)
	_sync_mode_buttons(new_mode)


func trigger_extrude() -> void:
	if _face_drawer != null: _face_drawer.trigger_extrude()

func trigger_extrude_edge() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_extrude_edge()

func trigger_flip_normals() -> void:
	if _face_drawer != null: _face_drawer.trigger_flip_normals()

func trigger_delete() -> void:
	if _general_drawer != null: _general_drawer.trigger_delete()

func trigger_merge() -> void:
	if _vertex_drawer != null: _vertex_drawer.trigger_merge()

func trigger_weld() -> void:
	if _vertex_drawer != null: _vertex_drawer.trigger_weld()

## Bevels the edges in Edge mode and the vertices in Vertex mode.
func trigger_bevel() -> void:
	if _vertex_drawer != null: _vertex_drawer.trigger_bevel()
	if _edge_drawer != null: _edge_drawer.trigger_bevel()

func trigger_bridge() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_bridge()

func trigger_bridge_steps() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_bridge_steps()

func trigger_loop_cut() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_loop_cut()

func trigger_cut() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_cut()

func trigger_clip() -> void:
	if _general_drawer != null: _general_drawer.trigger_clip()

func trigger_mirror() -> void:
	if _general_drawer != null: _general_drawer.trigger_mirror()

## See [method GoBuildObjectDrawer.trigger].
func trigger_on_nodes(action: StringName) -> bool:
	return _object_drawer != null and _object_drawer.trigger(action)

## Call [code]trigger_[/code] and [param action] on the drawers that have it.  They only do it
## in their own mode.
func trigger(action: String) -> void:
	for drawer: GoBuildDrawer in _drawers():
		if drawer != null and drawer.has_method("trigger_" + action):
			drawer.call("trigger_" + action)


## Open the drawer that finds and replaces a material, and scroll to it.
func show_material_tools() -> void:
	_material_tools_drawer.set_open(true)
	_material_tools_drawer.refresh_buttons()
	var scroll := get_parent() as ScrollContainer
	if scroll != null:
		# Only after the drawer has its new size.
		scroll.ensure_control_visible.call_deferred(_material_tools_drawer)

func handle_preview_key(key: InputEventKey) -> bool:
	return (_object_drawer != null and _object_drawer.handle_preview_key(key)) \
			or (_face_drawer != null and _face_drawer.handle_preview_key(key)) \
			or (_projection_drawer != null and _projection_drawer.handle_preview_key(key))

func trigger_hard_edge() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_hard_edge()

func trigger_soft_edge() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_soft_edge()

func trigger_merge_edges() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_merge()

func trigger_snap_corner() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_snap_corner()

func trigger_merge_line() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_merge_line()

func trigger_arch() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_arch()

func trigger_slide() -> void:
	if _edge_drawer != null: _edge_drawer.trigger_slide()

func trigger_rip() -> void:
	if _target == null:
		return
	match _target.selection.get_mode():
		SelectionManager.Mode.VERTEX:
			if _vertex_drawer != null:
				_vertex_drawer.trigger_rip()
		SelectionManager.Mode.EDGE:
			if _edge_drawer != null:
				_edge_drawer.trigger_rip()


func trigger_dissolve() -> void:
	if _target == null:
		return
	match _target.selection.get_mode():
		SelectionManager.Mode.VERTEX:
			if _vertex_drawer != null:
				_vertex_drawer.trigger_dissolve()
		SelectionManager.Mode.EDGE:
			if _edge_drawer != null:
				_edge_drawer.trigger_dissolve()
		SelectionManager.Mode.FACE:
			if _face_drawer != null:
				_face_drawer.trigger_dissolve()


func trigger_triangulate() -> void:
	if _face_drawer != null: _face_drawer.trigger_triangulate()


func pick_material(mesh: GoBuildMesh, face_index: int) -> void:
	if _material_tools_drawer != null: _material_tools_drawer.pick(mesh, face_index)


func get_picked_material() -> Material:
	return _material_tools_drawer.picked if _material_tools_drawer != null else null


func trigger_extrude_along_path() -> void:
	if _face_drawer != null: _face_drawer.trigger_extrude_along_path()

func trigger_detach() -> void:
	if _face_drawer != null: _face_drawer.trigger_detach()

func trigger_duplicate() -> void:
	if _face_drawer != null: _face_drawer.trigger_duplicate()

func trigger_copy() -> void:
	if _face_drawer != null: _face_drawer.trigger_copy()

func trigger_cut_out() -> void:
	if _face_drawer != null: _face_drawer.trigger_cut_out()

func trigger_paste() -> void:
	if _face_drawer != null: _face_drawer.trigger_paste()

func can_paste() -> bool:
	return _face_drawer != null and _face_drawer.can_paste()

func trigger_thicken() -> void:
	if _face_drawer != null: _face_drawer.trigger_thicken()

func trigger_hide() -> void:
	if _face_drawer != null: _face_drawer.trigger_hide()

func trigger_hide_others() -> void:
	if _face_drawer != null: _face_drawer.trigger_hide_others()

func trigger_unhide() -> void:
	if _face_drawer != null: _face_drawer.trigger_unhide()


func trigger_subdivide() -> void:
	if _face_drawer != null: _face_drawer.trigger_subdivide()


func trigger_inset() -> void:
	if _face_drawer != null: _face_drawer.trigger_inset()


## See [method GoBuildFaceDrawer.prepare_insets].
func prepare_insets() -> Array[GoBuildParamPreview]:
	return _face_drawer.prepare_insets()


## The drawer whose functions align, turn and shift textures.
func get_texture_drawer() -> GoBuildTextureDrawer:
	return _texture_drawer


func trigger_hotspot() -> void:
	if _texture_drawer != null: _texture_drawer.trigger_hotspot()

func trigger_flat() -> void:
	if _surface_drawer != null: _surface_drawer.trigger_flat()

func trigger_smooth() -> void:
	if _surface_drawer != null: _surface_drawer.trigger_smooth()

func trigger_auto_smooth() -> void:
	if _surface_drawer != null: _surface_drawer.trigger_auto_smooth()

func trigger_planar_uv() -> void:
	if _uv_drawer != null: _uv_drawer.trigger_planar_uv()

func trigger_box_uv() -> void:
	if _uv_drawer != null: _uv_drawer.trigger_box_uv()

func trigger_cylindrical_uv() -> void:
	if _uv_drawer != null: _uv_drawer.trigger_cylindrical_uv()

func trigger_spherical_uv() -> void:
	if _uv_drawer != null: _uv_drawer.trigger_spherical_uv()

func trigger_add_tex() -> void:
	if _uv_panel != null: _uv_panel.trigger_add_tex()


## Like [method GoBuildDrawer._spread], for what only changes the selection.
func _spread(tool: Callable, whole: bool = false) -> bool:
	if _is_spreading or _target == null or not _target.partners.has_any():
		return false
	var leader: GoBuildMeshInstance = _target
	_is_spreading = true
	for node: GoBuildMeshInstance in leader.partners.to_change(whole):
		_target = node
		tool.call()
	_target = leader
	_is_spreading = false
	return true


## Expand the current selection by one topological ring (grow).
## Operates on the edited node's current selection in whichever mode is active.
func trigger_grow() -> void:
	if _spread(trigger_grow):
		return
	if _target == null or _target.go_build_mesh == null:
		return
	var mesh: GoBuildMesh = _target.go_build_mesh
	if mesh.edges.is_empty():
		return
	var sel: SelectionManager = _target.selection
	match sel.get_mode():
		SelectionManager.Mode.VERTEX:
			sel.set_selected_vertices(
					SelectionHelpers.grow_vertices(mesh, sel.get_selected_vertices()))
		SelectionManager.Mode.EDGE:
			sel.set_selected_edges(
					SelectionHelpers.grow_edges(mesh, sel.get_selected_edges()))
		SelectionManager.Mode.FACE:
			sel.set_selected_faces(
					SelectionHelpers.grow_faces(mesh, sel.get_selected_faces()))
	_target.update_gizmos()


## Select everything that is not hidden.
func trigger_select_all() -> void:
	if _spread(trigger_select_all, true):
		return
	if _target != null and _target.go_build_mesh != null:
		_target.selection.set_selected_elements(SelectionHelpers.all_elements(
				_target.go_build_mesh, _target.selection.get_mode()))
		_target.update_gizmos()


## Select what is not selected instead.  Nothing if nothing is selected.
func trigger_invert() -> void:
	if _spread(trigger_invert):
		return
	if _target != null and _target.go_build_mesh != null and not _target.selection.is_empty():
		_target.selection.set_selected_elements(SelectionHelpers.unselected_elements(
				_target.go_build_mesh, _target.selection))
		_target.update_gizmos()


## Shrink the current selection by removing border elements.
## Operates on the edited node's current selection in whichever mode is active.
func trigger_shrink() -> void:
	if _spread(trigger_shrink):
		return
	if _target == null or _target.go_build_mesh == null:
		return
	var mesh: GoBuildMesh = _target.go_build_mesh
	if mesh.edges.is_empty():
		return
	var sel: SelectionManager = _target.selection
	match sel.get_mode():
		SelectionManager.Mode.VERTEX:
			sel.set_selected_vertices(
					SelectionHelpers.shrink_vertices(mesh, sel.get_selected_vertices()))
		SelectionManager.Mode.EDGE:
			sel.set_selected_edges(
					SelectionHelpers.shrink_edges(mesh, sel.get_selected_edges()))
		SelectionManager.Mode.FACE:
			sel.set_selected_faces(
					SelectionHelpers.shrink_faces(mesh, sel.get_selected_faces()))
	_target.update_gizmos()


## Select the edge loop containing the first selected edge.
## In Vertex mode, selects the vertices of the loops through edges between selected ones.
## In Face mode, selects faces in a single strip along the loop direction.
## The side of the strip is determined by the first selected face.
func trigger_select_loop() -> void:
	if _spread(trigger_select_loop):
		return
	if _target == null or _target.go_build_mesh == null:
		return
	var mesh: GoBuildMesh = _target.go_build_mesh
	if mesh.edges.is_empty():
		return
	var sel: SelectionManager = _target.selection
	var mode: int = sel.get_mode()
	match mode:
		SelectionManager.Mode.VERTEX:
			var loops: Dictionary = {}
			for ei: int in SelectionHelpers.convert_elements(mesh, sel.get_mode(),
					SelectionManager.Mode.EDGE, sel.get_selected_vertices()):
				for part: int in SelectionHelpers.edge_loop(mesh, ei):
					loops[part] = true
			if loops.is_empty():
				return
			var found: Array[int] = []
			found.assign(loops.keys())
			sel.set_selected_vertices(SelectionHelpers.convert_elements(
					mesh, SelectionManager.Mode.EDGE, sel.get_mode(), found))
		SelectionManager.Mode.EDGE:
			var edges: Array[int] = sel.get_selected_edges()
			if edges.is_empty():
				return
			if edges.size() >= 2:
				var start: int = edges[edges.size() - 2]
				var end: int = edges[edges.size() - 1]
				var result: Array[int] = SelectionHelpers.edge_path(mesh, start, end)
				if result.is_empty():
					return
				sel.set_selected_edges(result)
			else:
				var options: Array[Dictionary] = SelectionHelpers.edge_loop_options(mesh, edges[0])
				var first: Dictionary = options[0]
				sel.set_selected_edges(first["edges"])
		SelectionManager.Mode.FACE:
			var faces: Array[int] = sel.get_selected_faces()
			if faces.size() < 2:
				return
			var start: int = faces[faces.size() - 2]
			var end: int = faces[faces.size() - 1]
			var result: Array[int] = SelectionHelpers.face_path(mesh, start, end)
			if result.is_empty():
				return
			sel.set_selected_faces(result)
	_target.update_gizmos()


## Select the edge ring containing the first selected edge.
## In Face mode, selects faces in the ring strip.
func trigger_select_ring() -> void:
	if _spread(trigger_select_ring):
		return
	if _target == null or _target.go_build_mesh == null:
		return
	var mesh: GoBuildMesh = _target.go_build_mesh
	if mesh.edges.is_empty():
		return
	var sel: SelectionManager = _target.selection
	var mode: int = sel.get_mode()
	match mode:
		SelectionManager.Mode.EDGE:
			var edges: Array[int] = sel.get_selected_edges()
			if edges.is_empty():
				return
			sel.set_selected_edges(SelectionHelpers.edge_ring(mesh, edges[0]))
		SelectionManager.Mode.FACE:
			var faces: Array[int] = sel.get_selected_faces()
			if faces.is_empty():
				return
			var seed_edge: int = _first_edge_of_selected_face(mesh, sel)
			if seed_edge == -1:
				return
			var result: Array[int] = SelectionHelpers.face_ring(mesh, seed_edge, faces[0])
			sel.set_selected_faces(result)
	_target.update_gizmos()


## Select the edges that lead away from the selected ones, see
## [method SelectionHelpers.edge_ribs].
func trigger_select_ribs() -> void:
	if _spread(trigger_select_ribs):
		return
	if _target == null or _target.go_build_mesh == null:
		return
	var ribs: Array[int] = SelectionHelpers.edge_ribs(
			_target.go_build_mesh, _target.selection.get_selected_edges())
	if _target.selection.get_mode() == SelectionManager.Mode.EDGE and not ribs.is_empty():
		_target.selection.set_selected_edges(ribs)
		_target.update_gizmos()


## Find the first edge of the first selected face.  Used as a seed for
## loop/ring selection from the context menu in Face mode.
func _first_edge_of_selected_face(
		mesh: GoBuildMesh,
		sel: SelectionManager,
) -> int:
	var faces: Array[int] = sel.get_selected_faces()
	if faces.is_empty():
		return -1
	var face_edges: Array[int] = mesh.edges_of_face(faces[0])
	if face_edges.is_empty():
		return -1
	return face_edges[0]


## Select all elements similar to the current selection, using the given
## [param criterion] (one of the SelectionHelpers SimilarCriterion enums).
func trigger_select_similar(criterion: int) -> void:
	if _spread(trigger_select_similar.bind(criterion)):
		return
	if _target == null or _target.go_build_mesh == null:
		return
	var mesh: GoBuildMesh = _target.go_build_mesh
	if mesh.edges.is_empty():
		return
	var sel: SelectionManager = _target.selection
	var mode: int = sel.get_mode()
	match mode:
		SelectionManager.Mode.VERTEX:
			var indices: Array[int] = sel.get_selected_vertices()
			if indices.is_empty():
				return
			var result: Array[int] = SelectionHelpers.similar_vertices(mesh, indices, criterion)
			sel.set_selected_vertices(result)
		SelectionManager.Mode.EDGE:
			var indices: Array[int] = sel.get_selected_edges()
			if indices.is_empty():
				return
			var result: Array[int] = SelectionHelpers.similar_edges(mesh, indices, criterion)
			sel.set_selected_edges(result)
		SelectionManager.Mode.FACE:
			var indices: Array[int] = sel.get_selected_faces()
			if indices.is_empty():
				return
			var result: Array[int] = SelectionHelpers.similar_faces(mesh, indices, criterion)
			sel.set_selected_faces(result)
	_target.update_gizmos()


## Open the cheatsheet popup when the "?" button is pressed.
func _on_help_pressed() -> void:
	var popup := GoBuildCheatsheetPopup.new()
	get_viewport().add_child(popup)
	popup.popup_centered()


func get_create_drawer() -> GoBuildCreateDrawer:
	return _create_drawer


func set_uv_panel(panel: GoBuildUvPanel) -> void:
	_uv_panel = panel


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

## End the previews that go back to an older mesh later, before something else changes it.
func end_previews() -> void:
	_uv_drawer.cancel_preview()
	_projection_drawer.cancel_preview()
	_general_drawer.commit_auto_uv_params()


func _refresh() -> void:
	if _materials_drawer != null:
		_materials_drawer.refresh()
	if _texture_drawer != null:
		_texture_drawer.refresh()
	if _target == null or _target.go_build_mesh == null:
		_status_label.text = "No mesh selected."
		_stats_label.text = ""
		return

	var gbm: GoBuildMesh = _target.go_build_mesh
	_status_label.text = "Editing:  %s" % _target.name

	var vert_count: int = gbm.vertices.size()
	var face_count: int = gbm.faces.size()
	var edge_count: int = gbm.edges.size()
	_stats_label.text = "Verts: %d   Faces: %d   Edges: %d" % [
		vert_count, face_count, edge_count,
	]


## Called when one of the mode radio buttons is pressed.
##
## Routes through the plugin's [method EditorPlugin.switch_mode] so that
## [method Node3D.update_gizmos] is always called — even when the mode is
## unchanged (a no-op in SelectionManager).  Falls back to direct
## [method GoBuildMeshInstance.switch_mode] if the plugin reference is not set.
##
## The plugin's [method _on_mode_changed] handler (connected to the
## [signal SelectionManager.mode_changed] signal) takes care of the editor
## tool shortcut and gizmo refresh for all sources.
func _on_mode_button_pressed(mode_index: int) -> void:
	var new_mode: SelectionManager.Mode = mode_index as SelectionManager.Mode
	GoBuildDebug.log("[GoBuild] PANEL._on_mode_button_pressed  mode_index=%d  target_null=%s" \
			% [mode_index, str(_target == null)])
	if _plugin != null:
		_plugin.call("switch_mode", new_mode)
	elif _target != null:
		_target.switch_mode(new_mode)
	_sync_mode_buttons(new_mode)


## Called when the target's [SelectionManager] emits [signal SelectionManager.mode_changed].
func _on_target_mode_changed(new_mode: SelectionManager.Mode) -> void:
	_sync_mode_buttons(new_mode)
	_update_ops_buttons()


## Press exactly the button that corresponds to [param active_mode] and
## release all others (radio-button behaviour).
func _sync_mode_buttons(active_mode: SelectionManager.Mode) -> void:
	for i: int in _mode_buttons.size():
		_mode_buttons[i].set_pressed_no_signal(i == active_mode as int)
	_show_drawers_for(active_mode)


## Show only the drawers that have something to offer in [param mode].  Those that are not
## listed work in every mode.
func _show_drawers_for(mode: SelectionManager.Mode) -> void:
	if _create_drawer == null:
		return
	const M := SelectionManager.Mode
	var modes: Dictionary = {
		_create_drawer: [M.OBJECT],
		_object_drawer: [M.OBJECT],
		_vertex_drawer: [M.VERTEX],
		_edge_drawer: [M.EDGE],
		_face_drawer: [M.FACE],
		displace_drawer: [M.OBJECT, M.FACE],
		_uv_drawer: [M.OBJECT, M.FACE],
		_texture_drawer: [M.FACE],
		_surface_drawer: [M.OBJECT, M.FACE],
		_materials_drawer: [M.OBJECT, M.FACE],
		_material_tools_drawer: [M.OBJECT, M.FACE],
		_selection_drawer: [M.VERTEX, M.EDGE, M.FACE],
	}
	for drawer: GoBuildDrawer in modes:
		drawer.visible = mode in modes[drawer]
	if not displace_drawer.visible:
		displace_drawer.set_sculpting(false)   # There would be no button to end it.
	# While a path is shaped, the path is selected and not the mesh.
	if _face_drawer.is_previewing():
		_face_drawer.visible = true


# ---------------------------------------------------------------------------
# Button-state update
# ---------------------------------------------------------------------------

## Refresh all drawer button enabled states based on the current mode/selection.
## Called on mode change, selection change, and mesh change.
func _update_ops_buttons() -> void:
	for drawer: GoBuildDrawer in _drawers():
		if drawer != null:
			drawer.refresh_buttons()


func _sync_legacy_handles() -> void:
	_auto_uv_option = _general_drawer._auto_uv_option if _general_drawer != null else null


## Called by the plugin with the options that the viewport goes by.
func set_selection_options(options: GoBuildSelectionOptions) -> void:
	_selection_drawer.set_options(options)
	_texture_drawer.set_options(options)


## Sync the normal visualiser checkboxes with the current gizmo plugin state.
## Called after the N key toggles the normal display.
func _sync_normal_toggles() -> void:
	if _general_drawer == null or _plugin == null:
		return
	var gp = _plugin.get("_gizmo_plugin")
	if gp == null:
		return
	if _general_drawer._face_n_check != null:
		_general_drawer._face_n_check.button_pressed = gp.show_face_normals
	if _general_drawer._vtx_n_check != null:
		_general_drawer._vtx_n_check.button_pressed = gp.show_vertex_normals


## Return the plugin version from plugin.cfg so panel text stays in sync.
## Falls back to "unknown" if the config cannot be loaded.
func _get_plugin_version() -> String:
	var cfg := ConfigFile.new()
	var err: Error = cfg.load(_PLUGIN_CFG_PATH)
	if err != OK:
		return "unknown"
	var version: Variant = cfg.get_value("plugin", "version", "unknown")
	return str(version)

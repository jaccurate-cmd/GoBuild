## General-purpose operations drawer for the GoBuild editor panel.
##
## Hosts the Delete button (mode-aware across Vertex / Edge / Face modes),
## the Weld Mesh repair button, the Debug logging toggle, the Show back-faces
## toggle, and the Auto UV mode selector.
##
## Drop into any [VBoxContainer] with [method Node.add_child].  After adding:
##   - Call [method GoBuildDrawer.set_plugin] once.
##   - Call [method GoBuildDrawer.set_target] whenever the active
##     [GoBuildMeshInstance] changes.
##   - Call [method GoBuildDrawer.refresh_buttons] on selection-changed events.
@tool
class_name GoBuildGeneralDrawer
extends GoBuildDrawer

# Self-preloads — dependency order.
const _PIVOT_SCRIPT := preload("res://addons/go_build/core/go_build_pivot.gd")
const _UV_WELD_SCRIPT_G := preload("res://addons/go_build/uv/uv_weld_vertices.gd")
const _TOOLS_SCRIPT_G := preload("res://addons/go_build/core/go_build_object_tools.gd")
const _HELPERS_SCRIPT_G := preload(
		"res://addons/go_build/core/go_build_transform_helpers.gd")
const _DROP_SCRIPT_G := preload("res://addons/go_build/core/go_build_drop.gd")
const _SEL_MGR_SCRIPT_G     := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INST_SCRIPT_G   := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT_G      := preload("res://addons/go_build/core/go_build_drawer.gd")
const _FACE_SCRIPT_G        := preload("res://addons/go_build/mesh/go_build_face.gd")
const _DELETE_SCRIPT_G      := \
		preload("res://addons/go_build/mesh/operations/delete_operation.gd")
const _CLIP_SCRIPT_G        := \
		preload("res://addons/go_build/mesh/operations/clip_operation.gd")
const _CLIP_CTRL_SCRIPT_G   := preload("res://addons/go_build/core/go_build_clip_controller.gd")
const _MIRROR_SCRIPT_G      := \
		preload("res://addons/go_build/mesh/operations/mirror_operation.gd")
const _DEBUG_SCRIPT_G       := preload("res://addons/go_build/core/go_build_debug.gd")
const _EDGE_MERGE_SCRIPT_G  := \
		preload("res://addons/go_build/mesh/operations/edge_merge_operation.gd")
const _CLEANUP_SCRIPT_G     := \
		preload("res://addons/go_build/mesh/operations/cleanup_operation.gd")
const _UNDO_SPIN_SCRIPT_G   := preload("res://addons/go_build/core/go_build_undo_spin_box.gd")

# Widgets — exposed for tests where useful.
var _delete_btn:    Button    = null
var _weld_btn:      Button    = null
var _cleanup_btn:   Button    = null
var _clip_btn:      Button    = null
var _mirror_btn:    Button    = null
var _cull_check:    CheckBox  = null
var _xray_check:    CheckBox  = null
var _face_n_check:   CheckBox  = null
var _vtx_n_check:    CheckBox  = null
var _auto_uv_option: OptionButton = null
var _auto_uv_scale_spin: GoBuildUndoSpinBox = null
var _auto_uv_u_offset_spin: GoBuildUndoSpinBox = null
var _auto_uv_v_offset_spin: GoBuildUndoSpinBox = null
var _auto_uv_seam_rot_spin: GoBuildUndoSpinBox = null
var _auto_uv_param_rows: VBoxContainer = null

# Auto UV parameter live-edit state.
var _auto_uv_editing: bool = false
var _auto_uv_committing: bool = false
var _auto_uv_snapshot: Dictionary = {}
var _auto_uv_old_scale: float = 1.0
var _auto_uv_old_offset: Vector2 = Vector2.ZERO
var _auto_uv_old_seam_rot: float = 0.0
var _auto_uv_commit_timer: Timer = null


func _ready() -> void:
	_setup_drawer("General", true)

	var general_grid := GridContainer.new()
	general_grid.columns = 2
	_content.add_child(general_grid)

	_delete_btn = _op_button("Delete",
		"Delete selected vertices, edges, or faces (Del / X).\n"
		+ "Orphaned vertices are removed automatically.")
	_delete_btn.pressed.connect(_on_delete_pressed)
	general_grid.add_child(_delete_btn)
	_register_op(_delete_btn, _cond_any_selection, true)

	_weld_btn = _op_button("Weld Mesh",
		"Weld the whole mesh into one connected surface: vertices sharing a\n"
		+ "position are merged and duplicate faces dropped, so each interior\n"
		+ "edge ends up shared by exactly two faces.\n"
		+ "Use it on imported geometry, which arrives as loose triangles.")
	_weld_btn.pressed.connect(_on_weld_pressed)
	general_grid.add_child(_weld_btn)
	_register_op(_weld_btn, _cond_has_mesh, true)

	_cleanup_btn = _op_button("Clean Up",
		"Remove what the whole mesh cannot use: faces without any area or whose outline\n"
		+ "crosses itself, and vertices without a face.  Tells how many there were.")
	_cleanup_btn.pressed.connect(trigger_clean_up)
	general_grid.add_child(_cleanup_btn)
	_register_op(_cleanup_btn, _cond_has_mesh, true)

	_clip_btn = _op_button("Clip",
		"Slice the mesh along a line drawn over it (Shift+X).\n"
		+ "With faces selected in Face mode, only those are cut or removed.\n"
		+ "Shift+X switches the side to keep, or keeps both, as two meshes\n"
		+ "or as one that is only cut along the line.\n"
		+ "C closes the cut with a face.  Ring-shaped openings, such as a cut\n"
		+ "through a pipe, stay open.")
	_clip_btn.pressed.connect(_on_clip_pressed)
	general_grid.add_child(_clip_btn)
	_register_op(_clip_btn, _cond_has_mesh)

	_mirror_btn = _op_button("Mirror",
		"Mirror the mesh across a line drawn in the viewport (Shift+M).\n"
		+ "Makes a mirrored copy as a new node.  Shift+X switches to cutting the\n"
		+ "mesh at the line and joining a reflection of one side to it instead.")
	_mirror_btn.pressed.connect(_on_mirror_pressed)
	general_grid.add_child(_mirror_btn)
	_register_op(_mirror_btn, _cond_has_mesh)

	var weld_uvs_btn: Button = _op_button("Weld UVs",
		"Close seams in the texture at the selection: all faces that meet at one of its\n"
		+ "vertices get the average of their UVs there (Shift+U).")
	weld_uvs_btn.pressed.connect(trigger_weld_uvs)
	general_grid.add_child(weld_uvs_btn)
	_register_op(weld_uvs_btn, _cond_any_selection, true)

	var frame_btn: Button = _op_button("Frame Selection",
		"Point the camera of the 3D view at the selection (Shift+A).")
	frame_btn.pressed.connect(func() -> void: _plugin.call("frame_selection"))
	general_grid.add_child(frame_btn)
	_register_op(frame_btn, _cond_any_selection, true)

	_add_pivot_controls()
	_add_align_controls()

	# ── Debug logging toggle ─────────────────────────────────────────────
	var dbg_toggle := CheckBox.new()
	dbg_toggle.text = "Debug logging"
	dbg_toggle.button_pressed = GoBuildDebug.enabled
	dbg_toggle.add_theme_font_size_override("font_size", 11)
	dbg_toggle.toggled.connect(func(on: bool) -> void: GoBuildDebug.enabled = on)
	_content.add_child(dbg_toggle)

	# ── Back-face toggle ─────────────────────────────────────────────────
	_cull_check = CheckBox.new()
	_cull_check.text = "Show back-faces"
	_cull_check.button_pressed = false
	_cull_check.add_theme_font_size_override("font_size", 11)
	_cull_check.tooltip_text = (
		"Disable back-face culling on the mesh while editing.\n"
		+ "Useful for spotting flipped normals and inside-out geometry.\n"
		+ "Has no effect outside the editor."
	)
	_cull_check.toggled.connect(_on_cull_check_toggled)
	_content.add_child(_cull_check)

	# ── X-Ray mode toggle ────────────────────────────────────────────────
	_xray_check = CheckBox.new()
	_xray_check.text = "X-Ray (show through mesh)"
	_xray_check.button_pressed = false
	_xray_check.add_theme_font_size_override("font_size", 11)
	_xray_check.tooltip_text = (
		"When on, all vertices and edges are visible through the mesh, and can be clicked there.\n"
		+ "When off, only selected ones are.\n"
		+ "The tint of selected faces never shows through."
	)
	_xray_check.toggled.connect(_on_xray_check_toggled)
	_content.add_child(_xray_check)

	# ── Normal visualiser toggles ────────────────────────────────────────
	var normal_row := HBoxContainer.new()
	_content.add_child(normal_row)

	var face_n_check := CheckBox.new()
	face_n_check.text = "Normals"
	face_n_check.button_pressed = false
	face_n_check.add_theme_font_size_override("font_size", 11)
	face_n_check.tooltip_text = (
		"Show face normals as cyan lines from each face centroid.\n"
		+ "Shortcut: N"
	)
	face_n_check.toggled.connect(_on_face_normals_toggled)
	normal_row.add_child(face_n_check)
	_face_n_check = face_n_check

	var vtx_n_check := CheckBox.new()
	vtx_n_check.text = "Vtx N"
	vtx_n_check.button_pressed = false
	vtx_n_check.add_theme_font_size_override("font_size", 11)
	vtx_n_check.tooltip_text = (
		"Show vertex normals as lavender lines from each vertex.\n"
		+ "Vertex normals are the area-weighted average of adjacent face normals."
	)
	vtx_n_check.toggled.connect(_on_vertex_normals_toggled)
	normal_row.add_child(vtx_n_check)
	_vtx_n_check = vtx_n_check

	# ── Auto UV mode selector ────────────────────────────────────────────
	var uv_row := HBoxContainer.new()
	_content.add_child(uv_row)

	var uv_lbl := Label.new()
	uv_lbl.text = "Auto UV:"
	uv_lbl.add_theme_font_size_override("font_size", 11)
	uv_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	uv_row.add_child(uv_lbl)

	_auto_uv_option = OptionButton.new()
	_auto_uv_option.flat = true
	_auto_uv_option.add_item("None",     GoBuildFace.UvMode.NONE)
	_auto_uv_option.add_item("Planar",   GoBuildFace.UvMode.PLANAR)
	_auto_uv_option.add_item("Box",      GoBuildFace.UvMode.BOX)
	_auto_uv_option.add_item("Cylinder", GoBuildFace.UvMode.CYLINDRICAL)
	_auto_uv_option.add_item("Sphere",   GoBuildFace.UvMode.SPHERICAL)
	_auto_uv_option.add_theme_font_size_override("font_size", 11)
	_auto_uv_option.tooltip_text = (
		"Automatically re-project UVs after every operation.\n"
		+ "None     \u2014 disabled; preserves any hand-edited UVs.\n"
		+ "Planar   \u2014 per-face dominant-axis projection (best for simple shapes).\n"
		+ "Box      \u2014 world-space box projection; adjacent faces share UV coords.\n"
		+ "Cylinder \u2014 cylindrical wrap around Y axis; U = angle, V = height.\n"
		+ "Sphere   \u2014 equirectangular (lat/lon) projection; U = longitude, V = latitude."
	)
	_auto_uv_option.item_selected.connect(_on_auto_uv_mode_selected)
	uv_row.add_child(_auto_uv_option)

	# ── Auto UV parameters (visible when mode != NONE) ──────────────────
	_auto_uv_param_rows = VBoxContainer.new()
	_content.add_child(_auto_uv_param_rows)

	var scale_row := HBoxContainer.new()
	_auto_uv_param_rows.add_child(scale_row)
	var scale_lbl := Label.new()
	scale_lbl.text = "Scale:"
	scale_lbl.add_theme_font_size_override("font_size", 11)
	scale_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scale_row.add_child(scale_lbl)
	_auto_uv_scale_spin = GoBuildUndoSpinBox.new()
	_auto_uv_scale_spin.configure(0.01, 100.0, 0.01, 1.0)
	_auto_uv_scale_spin.add_theme_font_size_override("font_size", 11)
	_auto_uv_scale_spin.tooltip_text = "UV scale. Higher values tile smaller."
	_auto_uv_scale_spin.value_changed.connect(_on_auto_uv_param_changed)
	_auto_uv_scale_spin.spin_committed.connect(_on_auto_uv_spin_committed)
	scale_row.add_child(_auto_uv_scale_spin)

	var u_row := HBoxContainer.new()
	_auto_uv_param_rows.add_child(u_row)
	var u_lbl := Label.new()
	u_lbl.text = "U Offset:"
	u_lbl.add_theme_font_size_override("font_size", 11)
	u_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	u_row.add_child(u_lbl)
	_auto_uv_u_offset_spin = GoBuildUndoSpinBox.new()
	_auto_uv_u_offset_spin.configure(-1.0, 1.0, 0.01, 0.0)
	_auto_uv_u_offset_spin.add_theme_font_size_override("font_size", 11)
	_auto_uv_u_offset_spin.tooltip_text = "Horizontal UV offset."
	_auto_uv_u_offset_spin.value_changed.connect(_on_auto_uv_param_changed)
	_auto_uv_u_offset_spin.spin_committed.connect(_on_auto_uv_spin_committed)
	u_row.add_child(_auto_uv_u_offset_spin)

	var v_row := HBoxContainer.new()
	_auto_uv_param_rows.add_child(v_row)
	var v_lbl := Label.new()
	v_lbl.text = "V Offset:"
	v_lbl.add_theme_font_size_override("font_size", 11)
	v_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v_row.add_child(v_lbl)
	_auto_uv_v_offset_spin = GoBuildUndoSpinBox.new()
	_auto_uv_v_offset_spin.configure(-1.0, 1.0, 0.01, 0.0)
	_auto_uv_v_offset_spin.add_theme_font_size_override("font_size", 11)
	_auto_uv_v_offset_spin.tooltip_text = "Vertical UV offset."
	_auto_uv_v_offset_spin.value_changed.connect(_on_auto_uv_param_changed)
	_auto_uv_v_offset_spin.spin_committed.connect(_on_auto_uv_spin_committed)
	v_row.add_child(_auto_uv_v_offset_spin)

	var seam_row := HBoxContainer.new()
	_auto_uv_param_rows.add_child(seam_row)
	var seam_lbl := Label.new()
	seam_lbl.text = "Seam Rot:"
	seam_lbl.add_theme_font_size_override("font_size", 11)
	seam_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seam_row.add_child(seam_lbl)
	_auto_uv_seam_rot_spin = GoBuildUndoSpinBox.new()
	_auto_uv_seam_rot_spin.configure(-180.0, 180.0, 1.0, 0.0, "°")
	_auto_uv_seam_rot_spin.add_theme_font_size_override("font_size", 11)
	_auto_uv_seam_rot_spin.tooltip_text = "Seam rotation for Cylinder/Sphere modes (degrees)."
	_auto_uv_seam_rot_spin.value_changed.connect(_on_auto_uv_param_changed)
	_auto_uv_seam_rot_spin.spin_committed.connect(_on_auto_uv_spin_committed)
	seam_row.add_child(_auto_uv_seam_rot_spin)

	# Safety timer: if spin_committed is not emitted (unlikely edge case),
	# commit after 2 seconds of inactivity as a fallback.
	_auto_uv_commit_timer = Timer.new()
	_auto_uv_commit_timer.one_shot = true
	_auto_uv_commit_timer.wait_time = 2.0
	_auto_uv_commit_timer.timeout.connect(commit_auto_uv_params)
	add_child(_auto_uv_commit_timer)


## A row of buttons that place the point that the selection is rotated and scaled around.
func _add_pivot_controls() -> void:
	var row := HFlowContainer.new()
	_content.add_child(row)
	var buttons: Array[Array] = [
		["Pivot", "Show the handle that moves the pivot (T), the point that the selection is\n"
			+ "rotated and scaled around.  Hold Space to pick a point in the view, such as\n"
			+ "a vertex.  Selecting something else puts it back in the middle.",
			func() -> void: _plugin.call("edit_pivot")],
		["<", "To the previous corner of the selection (Shift+Wheel with the handle shown)",
			func() -> void: GoBuildPivot.cycle(_target, -1)],
		[">", "To the next corner of the selection (Shift+Wheel with the handle shown)",
			func() -> void: GoBuildPivot.cycle(_target, 1)],
		["Center", "To the middle of the box around the selection (Ctrl+Home)",
			func() -> void: GoBuildPivot.center(_target)],
		["World", "To the origin of the world (Ctrl+End)",
			func() -> void: GoBuildPivot.to_world_origin(_target)],
		["Reset", "Back to following the selection (Home)",
			func() -> void: _target.selection.place_pivot(Vector3.INF)],
		["Origin Here", "Move the node's origin to the pivot.  Nothing else moves.",
			_on_origin_pressed],
	]
	_add_selection_buttons(row, buttons)


func _on_origin_pressed() -> void:
	if _plugin == null or _first_mesh_where(_cond_any_selection) == null:
		return
	GoBuildObjectTools.move_origin(_target, GoBuildTransformHelpers.selection_center(_target),
			_plugin.get_undo_redo())


## Give all faces the same UV at each vertex of the selection.
func trigger_weld_uvs() -> void:
	if _spread(trigger_weld_uvs):
		return
	if _plugin == null or not _cond_any_selection():
		return
	var vertices: Array[int] = GoBuildTransformHelpers.get_affected_vertex_indices(_target)
	_run_op("Weld UVs", func(mesh: GoBuildMesh) -> void:
			UvWeldVertices.apply(mesh, vertices), false)


## Add buttons to [param row] that need a selection, each as text, tooltip and what it does.
func _add_selection_buttons(row: Container, buttons: Array[Array]) -> void:
	for entry: Array in buttons:
		var button: Button = _op_button(entry[0], entry[1])
		button.pressed.connect(entry[2])
		row.add_child(button)
		_register_op(button, _cond_any_selection, true)


## A row of buttons that line up what is selected.
func _add_align_controls() -> void:
	var row := HFlowContainer.new()
	_content.add_child(row)
	var buttons: Array[Array] = [
		["Snap to Grid", "Move each selected vertex to the nearest corner of the grid (Ctrl+B).\n"
			+ "Uses the grid size in the toolbar.",
			func() -> void: _plugin.call("snap_to_grid")],
	]
	if GoBuildDrop.can_drop():
		buttons.append(["Drop", "Drop each selected vertex onto what is below it (Page Down).",
				func() -> void: _plugin.call("drop_to_surface")])
	var arrows: Dictionary = {
		"\u2190": Vector2i.LEFT, "\u2192": Vector2i.RIGHT,
		"\u2191": Vector2i(0, 1), "\u2193": Vector2i(0, -1)}
	for text: String in arrows:
		buttons.append([text, "Line up the selection with its furthest vertex in this direction\n"
				+ "in the view (Ctrl+arrow in the 3D view).",
				func() -> void: _plugin.call("line_up", arrows[text])])
	_add_selection_buttons(row, buttons)


# ---------------------------------------------------------------------------
# set_target override — syncs per-target UI state
# ---------------------------------------------------------------------------

## Override so the back-face and Auto UV widgets track the new target.
## Commits any active Auto UV param preview before switching.
func set_target(target: GoBuildMeshInstance) -> void:
	if _auto_uv_editing:
		commit_auto_uv_params()
	# Clear the cull override on the old target before switching.
	if _target != null and is_instance_valid(_target):
		_target.set_edit_cull_override(false)
	super.set_target(target)
	if target != null:
		# Apply current checkbox state to the new target immediately.
		if _cull_check != null:
			target.set_edit_cull_override(_cull_check.button_pressed)
		# Sync Auto UV selector to reflect the new target's saved mode.
		if _auto_uv_option != null:
			_auto_uv_option.selected = target.auto_uv_mode
		# Sync Auto UV params and show/hide.
		_sync_auto_uv_params(target)


# ---------------------------------------------------------------------------
# External trigger entry points
# ---------------------------------------------------------------------------

## Equivalent to pressing the Delete button.
func trigger_delete() -> void:
	_on_delete_pressed()


## Equivalent to pressing the Clip button — arms the interactive clip tool.
func trigger_clip() -> void:
	_on_clip_pressed()


## Equivalent to pressing the Mirror button — arms the interactive mirror tool.
func trigger_mirror() -> void:
	_on_mirror_pressed()


## Equivalent to pressing the Weld Mesh button.
func trigger_weld() -> void:
	_on_weld_pressed()


# ---------------------------------------------------------------------------
# Conditions
# ---------------------------------------------------------------------------

## Weld repairs the whole mesh, so it only needs geometry to work on rather
## than a selection.
func _cond_has_mesh() -> bool:
	return _target != null and _target.go_build_mesh != null \
			and not _target.go_build_mesh.faces.is_empty()


# ---------------------------------------------------------------------------
# Operation handlers
# ---------------------------------------------------------------------------

func _on_delete_pressed() -> void:
	if _spread(_on_delete_pressed):
		return
	if _target == null or _plugin == null:
		return
	var mode: SelectionManager.Mode = _target.selection.get_mode()

	match mode:
		SelectionManager.Mode.FACE:
			var sel: Array[int] = _target.selection.get_selected_faces()
			if sel.is_empty():
				return
			var to_delete: Array[int] = []
			to_delete.assign(sel)
			_run_op(
				"Delete Face",
				func(mesh: GoBuildMesh): DeleteOperation.apply_faces(mesh, to_delete),
			)

		SelectionManager.Mode.EDGE:
			var sel: Array[int] = _target.selection.get_selected_edges()
			if sel.is_empty():
				return
			var to_delete: Array[int] = []
			to_delete.assign(sel)
			_run_op(
				"Delete Edge",
				func(mesh: GoBuildMesh): DeleteOperation.apply_edges(mesh, to_delete),
			)

		SelectionManager.Mode.VERTEX:
			var sel: Array[int] = _target.selection.get_selected_vertices()
			if sel.is_empty():
				return
			var to_delete: Array[int] = []
			to_delete.assign(sel)
			_run_op(
				"Delete Vertex",
				func(mesh: GoBuildMesh): DeleteOperation.apply_vertices(mesh, to_delete),
			)

		_:
			return  # Object mode — nothing to delete here.


func _on_cull_check_toggled(enabled: bool) -> void:
	if _target != null:
		_target.set_edit_cull_override(enabled)


func _on_xray_check_toggled(enabled: bool) -> void:
	if _plugin != null and _plugin.has_method("set_xray_mode"):
		_plugin.set_xray_mode(enabled)


func _on_face_normals_toggled(enabled: bool) -> void:
	if _plugin != null and _plugin.has_method("set_show_face_normals"):
		_plugin.set_show_face_normals(enabled)


func _on_vertex_normals_toggled(enabled: bool) -> void:
	if _plugin != null and _plugin.has_method("set_show_vertex_normals"):
		_plugin.set_show_vertex_normals(enabled)


## Write the new Auto UV mode to the active target.
## Commits any active param preview first, then triggers an immediate
## undoable re-projection of all unoverridden faces.
func _on_auto_uv_mode_selected(index: int) -> void:
	if _target == null:
		return
	if _auto_uv_editing:
		commit_auto_uv_params()
	var new_mode := _auto_uv_option.get_item_id(index) as GoBuildFace.UvMode
	_target.auto_uv_mode = new_mode
	_sync_auto_uv_params_visibility()
	if new_mode != GoBuildFace.UvMode.NONE and _plugin != null:
		# Push a no-op action so _do_operation calls _apply_auto_uv() and
		# re-projects all unoverridden faces with the new mode.
		_run_op("Set Auto UV Mode", func(_mesh: GoBuildMesh): pass, false)


## Show or hide the Auto UV parameter spinboxes based on the current mode.
## Also syncs the values from the target (without emitting signals).
func _sync_auto_uv_params(target: GoBuildMeshInstance) -> void:
	_auto_uv_scale_spin.set_value_no_signal(target.auto_uv_scale)
	_auto_uv_u_offset_spin.set_value_no_signal(target.auto_uv_offset.x)
	_auto_uv_v_offset_spin.set_value_no_signal(target.auto_uv_offset.y)
	_auto_uv_seam_rot_spin.set_value_no_signal(rad_to_deg(target.auto_uv_seam_rotation))
	_sync_auto_uv_params_visibility()


func _sync_auto_uv_params_visibility() -> void:
	var show_params: bool = _target != null and _target.auto_uv_mode != GoBuildFace.UvMode.NONE
	_auto_uv_param_rows.visible = show_params
	if show_params:
		var is_seam: bool = _target.auto_uv_mode == GoBuildFace.UvMode.CYLINDRICAL \
				or _target.auto_uv_mode == GoBuildFace.UvMode.SPHERICAL
		_auto_uv_seam_rot_spin.get_parent().visible = is_seam


## Called when any Auto UV parameter spinbox changes.
## Enters preview mode on first change, then live-updates without creating
## undo entries on every tick.  Undo is created once when the user commits
## (focus leaves the spinboxes or the drawer switches targets).
func _on_auto_uv_param_changed(_value: float) -> void:
	if _target == null or _plugin == null or _auto_uv_committing:
		return
	if not _auto_uv_editing:
		_auto_uv_editing = true
		_auto_uv_snapshot = _target.begin_edit()
		_auto_uv_old_scale = _target.auto_uv_scale
		_auto_uv_old_offset = _target.auto_uv_offset
		_auto_uv_old_seam_rot = _target.auto_uv_seam_rotation
		_target.begin_preview()
	var new_scale: float = _auto_uv_scale_spin.value
	var new_offset: Vector2 = Vector2(
			_auto_uv_u_offset_spin.value,
			_auto_uv_v_offset_spin.value)
	var new_seam_rot: float = deg_to_rad(_auto_uv_seam_rot_spin.value)
	_target.auto_uv_scale = new_scale
	_target.auto_uv_offset = new_offset
	_target.auto_uv_seam_rotation = new_seam_rot
	_target.go_build_mesh.restore_snapshot(_auto_uv_snapshot)
	_target._apply_auto_uv()
	_target.bake_preview()
	# Restart the auto-commit timer — if the user stops adjusting for 0.8s,
	# the preview is committed as a single undoable action.
	_auto_uv_commit_timer.start()


## Called when any GoBuildUndoSpinBox emits spin_committed (mouse-up after drag
## or Enter in the LineEdit).  Commits the param preview immediately.
func _on_auto_uv_spin_committed(_value: float) -> void:
	if _auto_uv_editing:
		_auto_uv_commit_timer.stop()
		commit_auto_uv_params()


## Commit the Auto UV parameter preview as a single undoable action.
## The undo path restores both the mesh snapshot and the old param values,
## then re-projects UVs and bakes.  The do path re-applies the new params,
## re-projects, and bakes.  Both paths sync the sidebar spinboxes.
func commit_auto_uv_params() -> void:
	if not _auto_uv_editing or _target == null or _plugin == null:
		_auto_uv_commit_timer.stop()
		return
	_auto_uv_editing = false
	_auto_uv_committing = true
	_auto_uv_commit_timer.stop()
	_target.end_preview()
	# Restore pre-edit mesh state from the snapshot taken at the start of editing.
	_target.go_build_mesh.restore_snapshot(_auto_uv_snapshot)
	# We already have the pre-edit snapshot — use it directly.  No need to
	# re-apply old params and bake first; the do method will apply final params.
	var snapshot: Dictionary = _auto_uv_snapshot
	_auto_uv_snapshot = {}
	var old_scale: float = _auto_uv_old_scale
	var old_offset: Vector2 = _auto_uv_old_offset
	var old_seam_rot: float = _auto_uv_old_seam_rot
	var final_scale: float = _auto_uv_scale_spin.value
	var final_offset: Vector2 = Vector2(
			_auto_uv_u_offset_spin.value,
			_auto_uv_v_offset_spin.value)
	var final_seam_rot: float = deg_to_rad(_auto_uv_seam_rot_spin.value)
	var target_ref: GoBuildMeshInstance = _target
	var ur: EditorUndoRedoManager = _plugin.get_undo_redo()
	ur.create_action("Set Auto UV Params")
	# Tell Godot's undo system about the @export property changes so they are
	# tracked correctly and undo/redo restores them in the Inspector too.
	ur.add_do_property(target_ref, "auto_uv_scale", final_scale)
	ur.add_do_property(target_ref, "auto_uv_offset", final_offset)
	ur.add_do_property(target_ref, "auto_uv_seam_rotation", final_seam_rot)
	ur.add_undo_property(target_ref, "auto_uv_scale", old_scale)
	ur.add_undo_property(target_ref, "auto_uv_offset", old_offset)
	ur.add_undo_property(target_ref, "auto_uv_seam_rotation", old_seam_rot)
	ur.add_do_method(self, "_auto_uv_do_apply",
			target_ref, snapshot)
	ur.add_undo_method(self, "_auto_uv_undo_apply",
			target_ref, snapshot)
	ur.commit_action()
	_auto_uv_committing = false


## Do-path: restore pre-edit mesh, re-apply UVs with new params, and bake.
## [param target_ref] is captured at commit time so undo/redo always targets the
## correct node even if the drawer has since switched to a different instance.
## Properties (auto_uv_scale, auto_uv_offset, auto_uv_seam_rotation) are already
## set by EditorUndoRedoManager via add_do_property before this method runs.
func _auto_uv_do_apply(
		target_ref: GoBuildMeshInstance,
		snapshot: Dictionary,
) -> void:
	if target_ref == null or not is_instance_valid(target_ref):
		return
	target_ref.own_mesh()
	target_ref.go_build_mesh.restore_snapshot(snapshot)
	if target_ref.auto_uv_mode != GoBuildFace.UvMode.NONE:
		target_ref._apply_auto_uv()
	target_ref.bake()
	target_ref.update_gizmos()
	if target_ref == _target:
		_sync_auto_uv_params(target_ref)


## Undo-path: restore pre-edit mesh, re-apply UVs with old params, and bake.
## Properties are already restored by add_undo_property before this method runs.
func _auto_uv_undo_apply(
		target_ref: GoBuildMeshInstance,
		snapshot: Dictionary,
) -> void:
	if target_ref == null or not is_instance_valid(target_ref):
		return
	target_ref.own_mesh()
	target_ref.go_build_mesh.restore_snapshot(snapshot)
	if target_ref.auto_uv_mode != GoBuildFace.UvMode.NONE:
		target_ref._apply_auto_uv()
	target_ref.bake()
	target_ref.update_gizmos()
	if target_ref == _target:
		_sync_auto_uv_params(target_ref)


## Cancel the Auto UV parameter preview and restore the pre-edit state.
func cancel_auto_uv_params() -> void:
	if not _auto_uv_editing or _target == null:
		return
	_auto_uv_editing = false
	_target.end_preview()
	_target.go_build_mesh.restore_snapshot(_auto_uv_snapshot)
	_target.auto_uv_scale = _auto_uv_old_scale
	_target.auto_uv_offset = _auto_uv_old_offset
	_target.auto_uv_seam_rotation = _auto_uv_old_seam_rot
	_target._apply_auto_uv()
	_target.bake()
	_auto_uv_snapshot = {}
	_sync_auto_uv_params(_target)


## Weld the active mesh and log what changed, so a no-op is distinguishable
## from a repair that actually merged something.
func _on_weld_pressed() -> void:
	if _spread(_on_weld_pressed, true):
		return
	if _target == null or _plugin == null or _target.go_build_mesh == null:
		return
	var op := func(mesh: GoBuildMesh) -> void:
		var report: Dictionary = EdgeMergeOperation.weld_topology(mesh)
		GoBuildDebug.log("[WeldMesh] merged=%d verts, removed=%d faces, manifold=%s" \
			% [report["vertices_merged"], report["faces_removed"], str(report["is_manifold"])])
	_run_op("Weld Mesh", op)


## Remove the bad faces and the unused vertices of the mesh.
func trigger_clean_up() -> void:
	if _spread(trigger_clean_up, true):
		return
	if _plugin == null or not _cond_has_mesh():
		return
	var mesh: GoBuildMesh = _target.go_build_mesh
	var bad: int = CleanupOperation.find_bad_faces(mesh).size()
	var unused: int = CleanupOperation.count_unused_vertices(mesh)
	if bad == 0 and unused == 0:
		_tell("Nothing to clean up in %s." % _target.name)
		return
	_run_op("Clean Up Mesh", CleanupOperation.apply)
	_tell("Removed %d bad faces and %d unused vertices from %s." % [bad, unused, _target.name])


## Arm the interactive clip tool.  Each clip is its own undo step.
func _on_clip_pressed() -> void:
	if _plugin != null and _cond_has_mesh():
		_plugin.call("begin_clip_tool", _commit_clip.bind(_target))


## Clip [param node] along [param world_plane].  Keeping both parts leaves the front
## in the node and puts the back in a new one beside it, unless they stay joined.  If
## [param faces] is not empty, only those are clipped, and what is left stays selected.
func _commit_clip(
		world_plane: Plane, keep: GoBuildClipController.Keep, cap: bool,
		faces: Array[int], node: GoBuildMeshInstance) -> void:
	if not is_instance_valid(node) or _plugin == null:
		return
	var plane: Plane = GoBuildClipController.local_plane(node, world_plane, keep)
	if not ClipOperation.can_apply(node.go_build_mesh, plane, faces):
		return
	var transform: Transform3D = node.global_transform
	var snapshot: Dictionary = node.begin_edit()
	var left: Array[int] = []
	var clip := func() -> void:
		left.assign(faces)   # Again on redo, because clipping changes it.
		if keep == GoBuildClipController.Keep.JOINED:
			ClipOperation.cut(node.go_build_mesh, plane, left)
		else:
			ClipOperation.apply(node.go_build_mesh, plane, cap, transform, left)

	var ur: EditorUndoRedoManager = _plugin.get_undo_redo()
	ur.create_action("Clip")
	ur.add_do_method(node, "_do_operation", clip)
	ur.add_undo_method(node, "restore_and_bake", snapshot)
	if keep == GoBuildClipController.Keep.BOTH:
		var back_mesh := GoBuildMesh.new()
		back_mesh.restore_snapshot(snapshot)
		ClipOperation.apply(back_mesh, -plane, cap, transform)
		node.add_copy(ur, back_mesh, transform)
	ur.commit_action()
	node.selection.clear()
	node.selection.set_selected_faces(left)
	node.update_gizmos()


## Arm the interactive mirror tool.  Each mirror is its own undo step.
func _on_mirror_pressed() -> void:
	if _plugin != null and _cond_has_mesh():
		_plugin.call("begin_mirror_tool", _commit_mirror.bind(_target))


## Mirror [param node] across [param world_plane].  Keeping both makes a mirrored copy
## beside it; keeping one side makes the mesh itself symmetric.
func _commit_mirror(
		world_plane: Plane, keep: GoBuildClipController.Keep, _cap: bool,
		_faces: Array[int], node: GoBuildMeshInstance) -> void:
	if not is_instance_valid(node) or _plugin == null:
		return
	var transform: Transform3D = node.global_transform
	var ur: EditorUndoRedoManager = _plugin.get_undo_redo()
	if keep == GoBuildClipController.Keep.BOTH:
		var copy_mesh := GoBuildMesh.new()
		copy_mesh.restore_snapshot(node.go_build_mesh.take_snapshot())
		var copy_transform: Transform3D = MirrorOperation.make_copy(
				copy_mesh, world_plane, transform)
		ur.create_action("Mirror")
		node.add_copy(ur, copy_mesh, copy_transform)
		ur.commit_action()
		return
	var plane: Plane = GoBuildClipController.local_plane(node, world_plane, keep)
	if not MirrorOperation.can_apply(node.go_build_mesh, plane):
		return
	node.apply_operation("Mirror", func() -> void:
		MirrorOperation.apply(node.go_build_mesh, plane, transform), ur)
	node.selection.clear()
	node.update_gizmos()

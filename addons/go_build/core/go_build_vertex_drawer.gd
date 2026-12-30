## Vertex-mode operations drawer for the GoBuild editor panel.
##
## Hosts the Merge, Weld, Bevel, Rip and Dissolve buttons, and the distance for Weld.
##
## Drop into any [VBoxContainer] with [method Node.add_child].  After adding:
##   - Call [method GoBuildDrawer.set_plugin] once.
##   - Call [method GoBuildDrawer.set_target] whenever the active
##     [GoBuildMeshInstance] changes.
##   - Call [method GoBuildDrawer.refresh_buttons] on selection-changed events.
@tool
class_name GoBuildVertexDrawer
extends GoBuildDrawer

# Self-preloads — dependency order.
# GoBuildDrawer already preloads SelectionManager and GoBuildMeshInstance, but
# those must be listed here too because this script is compiled independently
# and Godot's startup scan may reach it before its parent class is cached.
const _SEL_MGR_SCRIPT_V    := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INST_SCRIPT_V  := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT       := preload("res://addons/go_build/core/go_build_drawer.gd")
const _WELD_SCRIPT         := preload("res://addons/go_build/mesh/operations/weld_operation.gd")
const _BEVEL_SCRIPT_V      := preload("res://addons/go_build/mesh/operations/bevel_operation.gd")
const _CONNECT_SCRIPT_V    := \
		preload("res://addons/go_build/mesh/operations/connect_operation.gd")
const _RIP_SCRIPT          := preload("res://addons/go_build/mesh/operations/rip_operation.gd")
const _HELPERS_SCRIPT_V    := preload("res://addons/go_build/core/go_build_transform_helpers.gd")
const _OBJECT_TOOLS_SCRIPT_V := preload("res://addons/go_build/core/go_build_object_tools.gd")
const _DISSOLVE_SCRIPT_V  := preload("res://addons/go_build/mesh/operations/dissolve_operation.gd")
const _PARAM_PREVIEW_SCRIPT_V := preload("res://addons/go_build/core/go_build_param_preview.gd")

## Vertices this close count as being in the same place.
const _SAME_PLACE := 0.0001
const _BEVEL_DEFAULT_WIDTH := 0.1

# Buttons — exposed for tests.
var _merge_btn: Button = null
var _weld_btn:  Button = null
var _bevel_btn: Button = null
var _connect_btn: Button = null
var _snap_btn: Button = null
var _rip_btn:   Button = null
var _dissolve_btn: Button = null
var _weld_distance_spin: SpinBox = null


func _ready() -> void:
	_setup_drawer("Vertex", true)

	var grid := GridContainer.new()
	grid.columns = 2
	_content.add_child(grid)

	_merge_btn = _op_button("Merge",
		"Merge the selected vertices into one, halfway between them (M).\n"
		+ "Vertices of several meshes make those one node; it asks first.\n"
		+ "Requires Vertex mode with \u22652 vertices selected.")
	_merge_btn.pressed.connect(_on_merge_pressed)
	grid.add_child(_merge_btn)
	_register_op(_merge_btn, _cond_vertex_two)

	_weld_btn = _op_button("Weld",
		"Merge vertices that are within the Weld distance of each other.\n"
		+ "Only the selected ones, or those of the whole mesh if none are selected.\n"
		+ "Requires Vertex mode.")
	_weld_btn.pressed.connect(_on_weld_pressed)
	grid.add_child(_weld_btn)
	_register_op(_weld_btn, _cond_vertex_any, true)

	_bevel_btn = _op_button("Bevel",
		"Cut off the selected corners (B). Move the mouse to set how far, then click.\n"
		+ "Requires Vertex mode with \u22651 vertex selected.")
	_bevel_btn.pressed.connect(_on_bevel_pressed)
	grid.add_child(_bevel_btn)
	_register_op(_bevel_btn, _cond_vertex_selected, true)

	_connect_btn = _op_button("Connect",
		"Join selected vertices with new edges across the faces they share (C).\n"
		+ "Requires Vertex mode with \u22652 vertices selected.")
	_connect_btn.pressed.connect(trigger_connect)
	grid.add_child(_connect_btn)
	_register_op(_connect_btn, _cond_vertex_connect, true)

	_snap_btn = _op_button("Snap to Last",
		"Move the selected vertices, of all meshes, onto the one you selected last (I).\n"
		+ "They are not joined; Merge (M) does that.\n"
		+ "Requires Vertex mode with \u22652 vertices selected.")
	_snap_btn.pressed.connect(trigger_snap)
	grid.add_child(_snap_btn)
	_register_op(_snap_btn, _cond_vertex_two)

	_rip_btn = _op_button("Rip",
		"Rip selected vertices, creating an open seam, then drag to move (V).\n"
		+ "Requires Vertex mode with \u22651 vertex that shares faces with unselected geometry.")
	_rip_btn.pressed.connect(_on_rip_pressed)
	grid.add_child(_rip_btn)
	_register_op(_rip_btn, _cond_vertex_rip, true)

	_dissolve_btn = _op_button("Dissolve",
		"Dissolve selected vertices, merging adjacent faces to fill the gap (Backspace).\n"
		+ "Requires Vertex mode with \u22651 vertex selected.")
	_dissolve_btn.pressed.connect(_on_dissolve_pressed)
	grid.add_child(_dissolve_btn)
	_register_op(_dissolve_btn, _cond_vertex_any, true)

	_weld_distance_spin = _add_spin_box(grid, "Weld distance:", 0.0, 100.0, 0.001,
			"How far apart vertices can be for Weld to merge them, in the scene.\n"
			+ "0 merges only vertices in the same place.")
	_weld_distance_spin.custom_arrow_step = 0.01
	_weld_distance_spin.suffix = "m"


# ---------------------------------------------------------------------------
# External trigger entry points
# ---------------------------------------------------------------------------

## Equivalent to pressing the Merge button.
func trigger_merge() -> void:
	_on_merge_pressed()


## Equivalent to pressing the Weld button.
func trigger_weld() -> void:
	_on_weld_pressed()


## Equivalent to pressing the Bevel button.
func trigger_bevel() -> void:
	_on_bevel_pressed()


## Join the selected vertices across the faces they share.
func trigger_connect() -> void:
	if _spread(trigger_connect):
		return
	if _plugin == null or not _cond_vertex_connect():
		return
	var vertices: Array[int] = _target.selection.get_selected_vertices()
	var edges: Array[int] = []
	_run_op("Connect Vertices", func(mesh: GoBuildMesh) -> void:
			edges.assign(ConnectOperation.connect_vertices(mesh, vertices)), false)
	if edges.is_empty():
		push_warning("GoBuild: nothing connected. The vertices are not in one face, or there "
				+ "is an edge between them already")


## Move the selected vertices onto the one that was selected last.
func trigger_snap() -> void:
	if _plugin == null or not _cond_vertex_two():
		return
	var last: GoBuildMeshInstance = _target.partners.last_selected()
	var place: Vector3 = last.go_build_mesh.vertices[last.selection.get_selected_vertices()[-1]]
	var snap: Callable = func() -> void:
		# With the ones in the same place, as a click selects only one of them.
		var moving: Array[int] = GoBuildTransformHelpers.get_affected_vertex_indices(_target)
		var there: Vector3 = place if _target == last \
				else _target.to_local(last.to_global(place))
		_run_op("Snap Vertices", func(mesh: GoBuildMesh) -> void:
				for vi: int in moving:
					mesh.vertices[vi] = there
				mesh.rebuild_edges(), false)
	if not _spread(snap):
		snap.call()


## Equivalent to pressing the Rip button.
func trigger_rip() -> void:
	_on_rip_pressed()


## Equivalent to pressing the Dissolve button.
func trigger_dissolve() -> void:
	_on_dissolve_pressed()


# ---------------------------------------------------------------------------
# Conditions
# ---------------------------------------------------------------------------

func _cond_vertex_connect() -> bool:
	return _target != null \
			and _target.selection.get_mode() == SelectionManager.Mode.VERTEX \
			and _target.selection.get_selected_vertices().size() >= 2


func _cond_vertex_two() -> bool:
	return _cond_vertex_any() and _target.partners.count_selected() >= 2


func _cond_vertex_any() -> bool:
	return _target != null \
			and _target.selection.get_mode() == SelectionManager.Mode.VERTEX


func _cond_vertex_selected() -> bool:
	return _cond_vertex_any() and _target.go_build_mesh != null \
			and not _target.selection.get_selected_vertices().is_empty()


func _cond_vertex_rip() -> bool:
	if _target == null or _target.go_build_mesh == null:
		return false
	if _target.selection.get_mode() != SelectionManager.Mode.VERTEX:
		return false
	var sel_verts: Array[int] = _target.selection.get_selected_vertices()
	if sel_verts.is_empty():
		return false
	var gbm: GoBuildMesh = _target.go_build_mesh
	gbm.rebuild_edges()
	for vi: int in sel_verts:
		if vi >= gbm.vertices.size():
			continue
		if gbm.faces_of_vertex(vi).size() > 0:
			return true
	return false


# ---------------------------------------------------------------------------
# Operation handlers
# ---------------------------------------------------------------------------

func _on_merge_pressed() -> void:
	if _joint == null and _plugin != null and _cond_vertex_two():
		var nodes: Array[GoBuildMeshInstance] = []
		nodes.assign(_target.partners.to_change())
		if nodes.size() > 1:
			_merge_across(nodes)
			return
	if _spread(_on_merge_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.VERTEX:
		return
	var sel_verts: Array[int] = _target.selection.get_selected_vertices()
	if sel_verts.size() < 2:
		return
	var to_merge: Array[int] = []
	to_merge.assign(sel_verts)
	_run_op("Merge Vertices",
			func(mesh: GoBuildMesh): WeldOperation.apply_merge(mesh, to_merge))


## Merge the selected vertices of [param nodes], which makes them one node.
func _merge_across(nodes: Array[GoBuildMeshInstance]) -> void:
	var leader: GoBuildMeshInstance = _target
	var kept: GoBuildMeshInstance = GoBuildObjectTools.node_to_keep(nodes)
	_confirm_merge(nodes, kept, func() -> void:
			_select_in_merged(leader, kept, SelectionManager.Mode.VERTEX,
					GoBuildObjectTools.merge_vertices(nodes, kept, _plugin.get_undo_redo())))


func _on_weld_pressed() -> void:
	if _spread(_on_weld_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.VERTEX:
		return
	# With the ones in the same place, as a click selects only one of them.
	var chosen: Array[int] = GoBuildTransformHelpers.get_affected_vertex_indices(_target)
	var distance: float = maxf(_weld_distance_spin.value, _SAME_PLACE)
	var to_world: Basis = _target.global_transform.basis
	_run_op("Weld Vertices", func(mesh: GoBuildMesh) -> void:
			WeldOperation.apply_merge_by_distance(mesh, distance, chosen, to_world))


func _on_bevel_pressed() -> void:
	if _spread(_on_bevel_pressed):
		return
	if _plugin == null or not _cond_vertex_selected():
		return
	# With the ones in the same place, as a click selects only one of them.
	var corners: Array[int] = GoBuildTransformHelpers.get_affected_vertex_indices(_target)
	var node: GoBuildMeshInstance = _target
	var created: Array[int] = []

	var preview := GoBuildParamPreview.new()
	preview.action_name = "Bevel Vertex"
	preview.param_label = "Width"
	preview.param_start = _BEVEL_DEFAULT_WIDTH
	preview.param_min   = 0.0001
	preview.radial      = false
	preview.snap_step   = 0.05
	preview.apply_fn    = func(width: float) -> void:
		created.assign(BevelOperation.apply_to_vertices(node.go_build_mesh, corners, width))
	preview.post_commit_fn = _make_select_vertices_fn(node, created)
	_begin_preview(preview)


func _on_rip_pressed() -> void:
	if _spread(_on_rip_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.VERTEX:
		return
	var sel_verts: Array[int] = _target.selection.get_selected_vertices()
	if sel_verts.is_empty():
		return
	var to_rip: Array[int] = []
	to_rip.assign(sel_verts)
	var sel_faces: Array[int] = _target.selection.get_selected_faces()
	var faces_for_rip: Array[int] = []
	if not sel_faces.is_empty():
		faces_for_rip.assign(sel_faces)

	var gbm: GoBuildMesh = _target.go_build_mesh

	var rip_faces: Array[int] = []
	if faces_for_rip.is_empty():
		gbm.rebuild_edges()
		for vi: int in to_rip:
			for fi: int in gbm.faces_of_vertex(vi):
				rip_faces.append(fi)
	else:
		rip_faces.assign(faces_for_rip)

	var direction: Vector3 = RipOperation.compute_rip_direction(gbm, rip_faces)
	GoBuildDebug.log("[RipVertex] to_rip=%s faces_for_rip=%s direction=%s rip_faces=%s" \
			% [str(to_rip), str(faces_for_rip), str(direction), str(rip_faces)])
	var centre: Vector3 = gbm.compute_centroid(to_rip)
	var screen_dir: Vector2 = _screen_direction(centre, centre + direction)
	direction = direction.normalized()

	var preview := GoBuildParamPreview.new()
	preview.action_name = "Rip Vertex"
	preview.param_label = "Distance"
	preview.param_start = 0.5
	preview.param_min   = -100.0
	preview.param_max   = 100.0
	preview.radial      = false
	preview.snap_to_grid = true
	preview.screen_direction = screen_dir
	var target_ref: GoBuildMeshInstance = _target
	var last_ripped_verts: Array[int] = []
	preview.apply_fn    = func(p: float) -> void:
		last_ripped_verts.clear()
		var result: Array[int] = RipOperation.apply_vertex_drag(
				target_ref.go_build_mesh, to_rip, faces_for_rip, direction, p)
		last_ripped_verts.assign(result)
	preview.post_commit_fn = _make_select_vertices_fn(target_ref, last_ripped_verts)
	_begin_preview(preview)


func _on_dissolve_pressed() -> void:
	if _spread(_on_dissolve_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.VERTEX:
		return
	var sel_verts: Array[int] = _target.selection.get_selected_vertices()
	if sel_verts.is_empty():
		return
	var to_dissolve: Array[int] = []
	to_dissolve.assign(sel_verts)
	_run_op("Dissolve Vertices",
			func(mesh: GoBuildMesh): DissolveOperation.dissolve_vertices(mesh, to_dissolve))

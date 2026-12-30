## Edge-mode operations drawer for the GoBuild editor panel.
##
## Hosts Extrude, Bevel, Bridge/Fill, Bridge Steps, Loop Cut, Slide, Cut, Hard, Soft, Rip,
## Dissolve, Merge, and Merge Line buttons.
##
## Drop into any [VBoxContainer] with [method Node.add_child].  After adding:
##   - Call [method GoBuildDrawer.set_plugin] once.
##   - Call [method GoBuildDrawer.set_target] whenever the active
##     [GoBuildMeshInstance] changes.
##   - Call [method GoBuildDrawer.refresh_buttons] on selection-changed events.
@tool
class_name GoBuildEdgeDrawer
extends GoBuildDrawer

# Self-preloads — dependency order.
const _SEL_MGR_SCRIPT_E       := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INST_SCRIPT_E     := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT_E        := preload("res://addons/go_build/core/go_build_drawer.gd")
const _MESH_SCRIPT_E          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _EDGE_SCRIPT_E          := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _WELD_SCRIPT_E          := \
		preload("res://addons/go_build/mesh/operations/weld_operation.gd")
const _CONNECT_SCRIPT_E       := \
		preload("res://addons/go_build/mesh/operations/connect_operation.gd")
const _MESH_PAIR_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_pair.gd")
const _PARAM_PREVIEW_SCRIPT_E := preload("res://addons/go_build/core/go_build_param_preview.gd")
const _EDGE_EXTRUDE_SCRIPT_E  := \
		preload("res://addons/go_build/mesh/operations/edge_extrude_operation.gd")
const _BEVEL_SCRIPT_E         := \
		preload("res://addons/go_build/mesh/operations/bevel_operation.gd")
const _ARCH_SCRIPT_E          := \
		preload("res://addons/go_build/mesh/operations/edge_arch_operation.gd")
const _BRIDGE_SCRIPT_E        := \
		preload("res://addons/go_build/mesh/operations/bridge_operation.gd")
const _LOOP_CUT_SCRIPT_E      := \
		preload("res://addons/go_build/mesh/operations/loop_cut_operation.gd")
const _SLIDE_SCRIPT_E         := \
		preload("res://addons/go_build/mesh/operations/slide_operation.gd")
const _HARD_EDGE_SCRIPT_E     := \
		preload("res://addons/go_build/mesh/operations/hard_edge_operation.gd")
const _RIP_SCRIPT_E            := \
		preload("res://addons/go_build/mesh/operations/rip_operation.gd")
const _DISSOLVE_SCRIPT_E      := \
		preload("res://addons/go_build/mesh/operations/dissolve_operation.gd")
const _EDGE_MERGE_SCRIPT_E    := \
		preload("res://addons/go_build/mesh/operations/edge_merge_operation.gd")
const _SNAP_CORNER_SCRIPT_E := \
		preload("res://addons/go_build/mesh/operations/snap_corner_operation.gd")

const _NOT_SNAPPED: String = "GoBuild: nothing snapped. The edges are together already, " \
		+ "or a face between them would collapse"
const _NO_CORNER: String = "GoBuild: no corner made. The edges belong to the same face, " \
		+ "or a face would collapse or turn over"

const _EDGE_EXTRUDE_DEFAULT_WIDTH: float = 0.5
const _BEVEL_DEFAULT_WIDTH: float = 0.01
const _ARCH_DEFAULT_HEIGHT: float = 0.5
## Below this many pixels, a slide would jump at the slightest motion.
const _SLIDE_MIN_SPAN: float = 20.0

# Buttons — exposed for tests.
var _extrude_edge_btn: Button = null
var _bevel_btn:        Button = null
var _bevel_steps_spin: SpinBox = null
var _bevel_roundness_spin: SpinBox = null
var _bevel_soft_check: CheckBox = null
var _bevel_across_check: CheckBox = null
var _bridge_btn:       Button = null
var _bridge_steps_btn: Button = null
var _bridge_steps_spin: SpinBox = null
var _bridge_twist_spin: SpinBox = null
var _loop_cut_btn:     Button = null
var _slide_btn:        Button = null
var _cut_btn:          Button = null
var _hard_edge_btn:    Button = null
var _soft_edge_btn:    Button = null
var _rip_btn:          Button = null
var _dissolve_btn:     Button = null
var _merge_btn:        Button = null
var _snap_btn:         Button = null
var _snap_corner_btn:  Button = null
var _merge_line_btn:   Button = null
var _arch_btn:         Button = null
var _arch_steps_spin:  SpinBox = null
var _arch_offset_spin: SpinBox = null


func _ready() -> void:
	_setup_drawer("Edge", true)

	var grid := GridContainer.new()
	grid.columns = 2
	_content.add_child(grid)

	_extrude_edge_btn = _op_button("Extrude",
		"Extrude selected boundary edge(s) into new quad faces (Shift+drag).\n"
		+ "Requires Edge mode with \u22651 boundary edge selected.")
	_extrude_edge_btn.pressed.connect(_on_extrude_edge_pressed)
	grid.add_child(_extrude_edge_btn)
	_register_op(_extrude_edge_btn, _cond_edge_any, true)

	_bevel_btn = _op_button("Bevel",
		"Bevel selected edge(s) at 0.01 units width.\n"
		+ "Requires Edge mode with \u22651 edge selected.")
	_bevel_btn.pressed.connect(_on_bevel_pressed)
	grid.add_child(_bevel_btn)
	_register_op(_bevel_btn, _cond_edge_any, true)

	_bridge_btn = _op_button("Bridge/Fill",
		"Bridge two boundary edge loops with a quad strip, or fill a closed\n"
		+ "boundary loop with a single face (F). Auto-detects from topology.\n"
		+ "Edges of two meshes are bridged too, which makes them one node.\n"
		+ "Requires Edge mode with \u22652 boundary edges selected.")
	_bridge_btn.pressed.connect(_on_bridge_pressed)
	grid.add_child(_bridge_btn)
	_register_op(_bridge_btn, _cond_edge_bridge, true)

	_bridge_steps_btn = _op_button("Bridge Steps",
		"Bridge two lines or loops of open edges in several steps along a curve,\n"
		+ "such as a bent tunnel between two openings (Alt+B).  Drag sets the curve,\n"
		+ "the wheel the steps, Alt+wheel the twist.\n"
		+ "Edges of two meshes are bridged too, which makes them one node.\n"
		+ "Requires Edge mode with \u22652 boundary edges selected.")
	_bridge_steps_btn.pressed.connect(_on_bridge_steps_pressed)
	grid.add_child(_bridge_steps_btn)
	_register_op(_bridge_steps_btn, _cond_edge_bridge, true)

	_loop_cut_btn = _op_button("Loop Cut",
		"Insert an edge loop through a quad ring at the midpoint of the\n"
		+ "selected edge(s). Requires Edge mode with \u22651 edge selected.")
	_loop_cut_btn.pressed.connect(_on_loop_cut_pressed)
	grid.add_child(_loop_cut_btn)
	_register_op(_loop_cut_btn, _cond_edge_any, true)

	_slide_btn = _op_button("Slide",
		"Slide selected edges along the faces beside them (G), such as a loop cut\n"
		+ "along a wall.  At the end of the way they merge with the edges there.\n"
		+ "Textures stay still.  Ctrl snaps to tenths of the way.\n"
		+ "Requires Edge mode with \u22651 edge selected; at most two of them may\n"
		+ "meet in one place.")
	_slide_btn.pressed.connect(_on_slide_pressed)
	grid.add_child(_slide_btn)
	_register_op(_slide_btn, _cond_edge_any, true)

	_cut_btn = _op_button("Cut",
		"Knife: click points to cut the faces between them (K). Start on an edge or\n"
		+ "a corner; the line can cross several faces and turn inside one.\n"
		+ "Hold Shift to line up with the last point.\n"
		+ "Enter applies the cut, Backspace takes back a point, Esc cancels.")
	_cut_btn.pressed.connect(_on_cut_pressed)
	grid.add_child(_cut_btn)
	_register_op(_cut_btn, _cond_has_mesh)

	_hard_edge_btn = _op_button("Hard",
		"Mark selected edge(s) as hard: adjacent faces will not average normals\n"
		+ "across the edge even if they share the same smooth group.\n"
		+ "Requires Edge mode with \u22651 edge selected.")
	_hard_edge_btn.pressed.connect(_on_hard_edge_pressed)
	grid.add_child(_hard_edge_btn)
	_register_op(_hard_edge_btn, _cond_edge_any, true)

	_soft_edge_btn = _op_button("Soft",
		"Clear the hard-edge flag on selected edge(s): adjacent faces with the\n"
		+ "same smooth group will resume averaging normals.\n"
		+ "Requires Edge mode with \u22651 edge selected.")
	_soft_edge_btn.pressed.connect(_on_soft_edge_pressed)
	grid.add_child(_soft_edge_btn)
	_register_op(_soft_edge_btn, _cond_edge_any, true)

	_rip_btn = _op_button("Rip",
		"Rip selected edges out of unselected faces, creating an open seam (V).\n"
		+ "Requires Edge mode with \u22651 edge selected.")
	_rip_btn.pressed.connect(_on_rip_pressed)
	grid.add_child(_rip_btn)
	_register_op(_rip_btn, _cond_edge_any, true)

	_dissolve_btn = _op_button("Dissolve",
		"Dissolve selected edge(s), merging the two adjacent faces into one.\n"
		+ "Requires Edge mode with \u22651 interior edge selected.")
	_dissolve_btn.pressed.connect(_on_dissolve_pressed)
	grid.add_child(_dissolve_btn)
	_register_op(_dissolve_btn, _cond_edge_any, true)

	_merge_btn = _op_button("Merge",
		"Merge two selected edges into one (M): their endpoints are paired, pulled\n"
		+ "to the midpoint between them, and welded, closing the seam without\n"
		+ "adding geometry. With more than two selected, every pair that touches\n"
		+ "(yellow) is joined. Requires Edge mode with \u22652 edges selected;\n"
		+ "two edges of the same face cannot be merged.\n"
		+ "Edges of two meshes are merged too, which makes them one node.")
	_merge_btn.pressed.connect(_on_merge_pressed)
	grid.add_child(_merge_btn)
	_register_op(_merge_btn, _cond_edge_merge, true)

	_snap_btn = _op_button("Snap",
		"Move the edge you selected first exactly onto the one you selected second (I).\n"
		+ "The second edge stays where it is.  They are not joined; Merge (M) does that.\n"
		+ "The edges can be of two meshes.\n"
		+ "Requires Edge mode with 2 edges selected.")
	_snap_btn.pressed.connect(trigger_snap)
	grid.add_child(_snap_btn)
	_register_op(_snap_btn, _cond_edge_snap, true)

	_snap_corner_btn = _op_button("Snap to Corner",
		"Extend or shorten the faces of two open edges, such as the ends of two walls,\n"
		+ "until they meet in a corner, and join them there (Alt+L).\n"
		+ "Edges of two meshes meet too, but are not joined.\n"
		+ "Requires Edge mode with 2 open edges selected.")
	_snap_corner_btn.pressed.connect(trigger_snap_corner)
	grid.add_child(_snap_corner_btn)
	_register_op(_snap_corner_btn, _cond_edge_corner, true)

	var connect_btn: Button = _op_button("Connect",
		"Join the middles of selected edges with new edges across the faces they\n"
		+ "share (C).\n"
		+ "Requires Edge mode with \u22652 edges selected.")
	connect_btn.pressed.connect(trigger_connect)
	grid.add_child(connect_btn)
	_register_op(connect_btn, _cond_edge_several, true)

	var collapse_btn: Button = _op_button("Collapse",
		"Shrink selected edges to a point. Connected ones share it (Shift+O).\n"
		+ "Requires Edge mode with \u22651 edge selected.")
	collapse_btn.pressed.connect(trigger_collapse)
	grid.add_child(collapse_btn)
	_register_op(collapse_btn, _cond_edge_any, true)

	_merge_line_btn = _op_button("Merge Line",
		"Join collinear edges by removing the vertex between them.\n"
		+ "A vertex qualifies when it has exactly two edges running straight\n"
		+ "through it; corners and triangle vertices are left alone.\n"
		+ "Requires Edge mode with \u22651 edge selected.")
	_merge_line_btn.pressed.connect(_on_merge_line_pressed)
	grid.add_child(_merge_line_btn)
	_register_op(_merge_line_btn, _cond_edge_any, true)

	_arch_btn = _op_button("Arch",
		"Bend selected edge(s) into an arch (Y).  Drag sets the height, the wheel\n"
		+ "the steps, Alt+wheel the offset.  For a doorway in a thick wall, select\n"
		+ "its top edge on both sides of the wall.\n"
		+ "Requires Edge mode with \u22651 edge selected.")
	_arch_btn.pressed.connect(_on_arch_pressed)
	grid.add_child(_arch_btn)
	_register_op(_arch_btn, _cond_edge_any, true)
	_bevel_steps_spin = _add_spin_box(grid, "Bevel steps:", 1, 32, 1,
			"Quads across each bevelled edge. The wheel changes it in the preview.")
	_bevel_roundness_spin = _add_spin_box(grid, "Bevel roundness:", 0, 1, 0.1,
			"0 = flat, 1 = fully round. Needs 2 steps or more.\n"
			+ "Alt+wheel changes it in the preview.")
	_bevel_roundness_spin.value = 1
	_bevel_soft_check = _add_check_box(grid, "Soft bevel",
			"Shade the new faces as one smooth surface, with a crease around them.")
	_bevel_across_check = _add_check_box(grid, "Width across",
			"Measure the width of a bevel from one side to the other. Otherwise it is\n"
			+ "how far each face moves back.")
	_bridge_steps_spin = _add_spin_box(grid, "Bridge steps:", 1, 128, 1,
			"Faces from one side of a bridge with steps to the other.")
	_bridge_steps_spin.value = 4
	_bridge_twist_spin = _add_spin_box(grid, "Bridge twist:", -100, 100, 1,
			"Turns a bridge between two loops, by this many edges.")
	_bridge_twist_spin.value = 0
	_arch_steps_spin = _add_spin_box(grid, "Arch steps:", 2, 32, 1,
			"Pieces in each arch. More = rounder.")
	_arch_steps_spin.value = 8
	_arch_offset_spin = _add_spin_box(grid, "Arch offset:", -100, 100, 0.1,
			"Widens arches sideways, or narrows them if negative.")
	_arch_offset_spin.value = 0


# ---------------------------------------------------------------------------
# External trigger entry points
# ---------------------------------------------------------------------------

## Equivalent to pressing the Extrude Edge button.
func trigger_extrude_edge() -> void:
	_on_extrude_edge_pressed()


## Equivalent to pressing the Bevel button.
func trigger_bevel() -> void:
	_on_bevel_pressed()


## Equivalent to pressing the Bridge button.
func trigger_bridge() -> void:
	_on_bridge_pressed()


## Equivalent to pressing the Bridge Steps button.
func trigger_bridge_steps() -> void:
	_on_bridge_steps_pressed()


## Equivalent to pressing the Loop Cut button.
func trigger_loop_cut() -> void:
	_on_loop_cut_pressed()


## Equivalent to pressing the Slide button.
func trigger_slide() -> void:
	_on_slide_pressed()


## Equivalent to pressing the Cut button — arms the interactive cut tool.
func trigger_cut() -> void:
	_on_cut_pressed()


## Equivalent to pressing the Hard Edge button.
func trigger_hard_edge() -> void:
	_on_hard_edge_pressed()


## Equivalent to pressing the Soft Edge button.
func trigger_soft_edge() -> void:
	_on_soft_edge_pressed()


## Equivalent to pressing the Rip button.
func trigger_rip() -> void:
	_on_rip_pressed()


## Equivalent to pressing the Dissolve button.
func trigger_dissolve() -> void:
	_on_dissolve_pressed()


## Equivalent to pressing the Merge button.
func trigger_merge() -> void:
	_on_merge_pressed()


## Move the edge that was selected first onto the second one.
func trigger_snap() -> void:
	var nodes: Array[GoBuildMeshInstance] = _pair(GoBuildMeshPair.count_edges)
	if not nodes.is_empty():
		_move_vertices("Snap Edges", GoBuildMeshPair.new(nodes).snap_targets(
				_target.partners.last_selected()), _NOT_SNAPPED)
		return
	if _spread(trigger_snap):
		return
	if not _cond_edge_two() or _plugin == null:
		return
	var edges: Array[int] = _target.selection.get_selected_edges()
	var targets: Dictionary = EdgeMergeOperation.snap_targets(
			_target.go_build_mesh, edges[0], edges[1])
	if targets.is_empty():
		push_warning(_NOT_SNAPPED)
		return
	_run_op("Snap Edges", func(mesh: GoBuildMesh) -> void:
			for vi: int in targets:
				mesh.vertices[vi] = targets[vi]
			mesh.rebuild_edges(), false)


## Extend the faces of the two selected open edges until they meet in a corner.
func trigger_snap_corner() -> void:
	var nodes: Array[GoBuildMeshInstance] = _pair(GoBuildMeshPair.count_edges)
	if not nodes.is_empty():
		_move_vertices("Snap Edges to Corner", GoBuildMeshPair.new(nodes).corner_targets(),
				_NO_CORNER)
		return
	if _spread(trigger_snap_corner):
		return
	if not _cond_edge_corner() or _plugin == null:
		return
	var edges: Array[int] = _target.selection.get_selected_edges()
	if SnapCornerOperation.targets(_target.go_build_mesh, edges[0], edges[1]).is_empty():
		push_warning(_NO_CORNER)
		return
	var corner: Array[int] = []
	_run_op("Snap Edges to Corner", func(mesh: GoBuildMesh) -> void:
			corner.assign(SnapCornerOperation.apply(mesh, edges[0], edges[1])))
	_make_select_edges_fn(_target, corner).call()


## The two meshes that a tool goes between, or none.  See [method GoBuildMeshPair.find].
func _pair(count: Callable) -> Array[GoBuildMeshInstance]:
	if _target == null or _plugin == null:
		return []
	return GoBuildMeshPair.find(_target, count)


## Move vertices of several meshes in one undo step: [param targets] holds a dictionary of
## vertex → position for each node.  Warns with [param problem] if it is empty.
func _move_vertices(title: String, targets: Dictionary, problem: String) -> void:
	if targets.is_empty():
		push_warning(problem)
		return
	var joint := GoBuildJointEdit.new()
	for node: GoBuildMeshInstance in targets:
		var places: Dictionary = targets[node]
		joint.run(node, title, func() -> void:
				for vi: int in places:
					node.go_build_mesh.vertices[vi] = places[vi]
				node.go_build_mesh.rebuild_edges())
	joint.commit(_plugin.get_undo_redo())


## Join the middles of the selected edges, and select the new edges.
func trigger_connect() -> void:
	if _spread(trigger_connect):
		return
	if not _cond_edge_several() or _plugin == null:
		return
	var edges: Array[int] = _target.selection.get_selected_edges()
	var added: Array[int] = []
	_run_op("Connect Edges", func(mesh: GoBuildMesh) -> void:
			added.assign(ConnectOperation.connect_edges(mesh, edges)))
	if added.is_empty():
		push_warning("GoBuild: nothing connected. No two of the edges belong to the same face")
	_make_select_edges_fn(_target, added).call()


## Shrink each connected group of selected edges to a point.
func trigger_collapse() -> void:
	if _spread(trigger_collapse):
		return
	if not _cond_edge_any() or _plugin == null:
		return
	var ends: Array = _target.selection.get_selected_edges().map(func(ei: int) -> Array[int]:
			var edge: GoBuildEdge = _target.go_build_mesh.edges[ei]
			return [edge.vertex_a, edge.vertex_b])
	_run_op("Collapse Edges", func(mesh: GoBuildMesh) -> void:
			WeldOperation.apply_collapse(mesh, ends))


## Equivalent to pressing the Merge Line button.
func trigger_merge_line() -> void:
	_on_merge_line_pressed()


## Equivalent to pressing the Arch button.
func trigger_arch() -> void:
	_on_arch_pressed()


# ---------------------------------------------------------------------------
# Conditions
# ---------------------------------------------------------------------------

func _cond_edge_any() -> bool:
	return _target != null \
			and _target.selection.get_mode() == SelectionManager.Mode.EDGE \
			and not _target.selection.get_selected_edges().is_empty()


## The cut tool is modal and picks its own edges as the user draws, so it only
## needs a mesh to work on — unlike every other edge operation it does not read
## the selection.
func _cond_has_mesh() -> bool:
	return _target != null and _target.go_build_mesh != null \
			and not _target.go_build_mesh.faces.is_empty()


func _cond_edge_several() -> bool:
	return _target != null \
			and _target.selection.get_mode() == SelectionManager.Mode.EDGE \
			and _target.selection.get_selected_edges().size() >= 2


func _cond_edge_two() -> bool:
	return _cond_edge_several() and _target.selection.get_selected_edges().size() == 2


func _cond_edge_merge() -> bool:
	return _cond_edge_several() or _cond_edge_snap()


func _cond_edge_snap() -> bool:
	return _cond_edge_two() or not _pair(GoBuildMeshPair.count_edges).is_empty()


func _cond_edge_corner() -> bool:
	return _cond_edge_snap() and _cond_edge_bridge()


## Also with a line or loop on each of two meshes.
func _cond_edge_bridge() -> bool:
	if not _pair(GoBuildMeshPair.count_lines).is_empty():
		return true
	if _target == null or _target.go_build_mesh == null:
		return false
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return false
	var count: int = 0
	for ei: int in _target.selection.get_selected_edges():
		if ei < _target.go_build_mesh.edges.size() \
				and _target.go_build_mesh.edges[ei].is_boundary():
			count += 1
	return count >= 2


# ---------------------------------------------------------------------------
# Operation handlers
# ---------------------------------------------------------------------------

func _on_extrude_edge_pressed() -> void:
	if _spread(_on_extrude_edge_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var sel_edges: Array[int] = _target.selection.get_selected_edges()
	if sel_edges.is_empty():
		return
	var edges_to_extrude: Array[int] = []
	edges_to_extrude.assign(sel_edges)
	var target_ref: GoBuildMeshInstance = _target
	var last_new_edges: Array[int] = []

	var preview := GoBuildParamPreview.new()
	preview.action_name = "Extrude Edge"
	preview.param_label = "Distance"
	preview.param_start = _EDGE_EXTRUDE_DEFAULT_WIDTH
	preview.param_min   = -100.0
	preview.param_max   = 100.0
	preview.radial      = false
	preview.snap_to_grid = true
	preview.apply_fn    = func(p: float) -> void:
		last_new_edges.clear()
		var result: Array[int] = EdgeExtrudeOperation.apply(
				target_ref.go_build_mesh, edges_to_extrude, p)
		last_new_edges.assign(result)
	preview.post_commit_fn = _make_select_edges_fn(target_ref, last_new_edges)
	_begin_preview(preview)


func _on_bevel_pressed() -> void:
	if _spread(_on_bevel_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var sel_edges: Array[int] = _target.selection.get_selected_edges()
	if sel_edges.is_empty():
		return
	var edges_to_bevel: Array[int] = []
	edges_to_bevel.assign(sel_edges)
	var node: GoBuildMeshInstance = _target
	var new_edges: Array[int] = []

	var preview := GoBuildParamPreview.new()
	preview.action_name = "Bevel Edge"
	preview.param_label = "Width"
	preview.param_start = _BEVEL_DEFAULT_WIDTH
	preview.param_min   = 0.0001
	preview.radial      = false
	preview.snap_step   = 0.05
	preview.apply_fn    = func(p: float) -> void:
		new_edges.assign(BevelOperation.apply(node.go_build_mesh, edges_to_bevel, p,
				int(_bevel_steps_spin.value), _bevel_roundness_spin.value,
				_bevel_soft_check.button_pressed, _bevel_across_check.button_pressed))
	preview.wheel_fn    = func(direction: int, alt: bool) -> void:
		var spin_box: SpinBox = _bevel_roundness_spin if alt else _bevel_steps_spin
		spin_box.value += direction * spin_box.step
	preview.wheel_hint  = "Wheel: steps   Alt+Wheel: roundness"
	preview.post_commit_fn = _make_select_edges_fn(node, new_edges)
	_begin_preview(preview)


func _on_arch_pressed() -> void:
	if _spread(_on_arch_pressed):
		return
	if _plugin == null or not _cond_edge_any():
		return
	var edges: Array[int] = _target.selection.get_selected_edges()
	var node: GoBuildMeshInstance = _target
	var gbm: GoBuildMesh = node.go_build_mesh
	var first: GoBuildEdge = gbm.edges[edges[0]]
	var middle: Vector3 = gbm.compute_centroid([first.vertex_a, first.vertex_b])
	var arch_edges: Array[int] = []

	var preview := GoBuildParamPreview.new()
	preview.action_name = "Arch Edge"
	preview.param_label = "Height"
	# Into the wall above a doorway, but away from a loose sheet.
	preview.param_start = _ARCH_DEFAULT_HEIGHT if first.is_boundary() else -_ARCH_DEFAULT_HEIGHT
	preview.param_min   = -100.0
	preview.param_max   = 100.0
	preview.radial      = false
	preview.snap_step   = 0.1
	preview.screen_direction = _screen_direction(
			middle, middle + EdgeArchOperation.direction_of(gbm, edges, edges[0]))
	preview.apply_fn    = func(height: float) -> void:
		arch_edges.assign(EdgeArchOperation.apply(node.go_build_mesh, edges,
				int(_arch_steps_spin.value), height, _arch_offset_spin.value))
	preview.wheel_fn    = func(direction: int, alt: bool) -> void:
		var spin_box: SpinBox = _arch_offset_spin if alt else _arch_steps_spin
		spin_box.value += direction * spin_box.step
	preview.wheel_hint  = "Wheel: steps   Alt+Wheel: offset"
	preview.post_commit_fn = _make_select_edges_fn(node, arch_edges)
	_begin_preview(preview)


func _on_bridge_pressed() -> void:
	var nodes: Array[GoBuildMeshInstance] = _pair(GoBuildMeshPair.count_lines)
	if not nodes.is_empty():
		var pair: GoBuildMeshPair = _bridgeable(nodes)
		if pair != null:
			_confirm_merge(nodes, pair.base, func() -> void:
					_bridge_pair(pair, "Bridge Edge Loops", 1, 0.0, 0))
		return
	if _spread(_on_bridge_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var sel_edges: Array[int] = _target.selection.get_selected_edges()
	if sel_edges.size() < 2:
		return
	var edges_to_bridge: Array[int] = []
	edges_to_bridge.assign(sel_edges)
	# A single loop is filled instead.
	var problem: String = BridgeOperation.find_problem(_target.go_build_mesh, edges_to_bridge)
	if problem != "" and not BridgeOperation.is_hole(_target.go_build_mesh, edges_to_bridge):
		push_warning("GoBuild: cannot bridge. " + problem)
		return
	_run_op("Bridge Edge Loops",
			func(mesh: GoBuildMesh): BridgeOperation.apply(mesh, edges_to_bridge))


## [param nodes] as a pair, or [code]null[/code] with a warning if they cannot be bridged.
func _bridgeable(nodes: Array[GoBuildMeshInstance]) -> GoBuildMeshPair:
	var pair := GoBuildMeshPair.new(nodes)
	var problem: String = BridgeOperation.find_problem(pair.mesh, pair.edges)
	if problem != "":
		push_warning("GoBuild: cannot bridge. " + problem)
		return null
	return pair


## Bridge from one mesh to the other, which makes them one node.
func _bridge_pair(
		pair: GoBuildMeshPair, title: String, steps: int, curve: float, twist: int) -> void:
	_unite(pair, title, func(mesh: GoBuildMesh) -> Array[int]:
			return pair.bridge(mesh, steps, curve, twist))


## Make [param pair] one node.  [param join] changes its mesh and returns the edges to select.
func _unite(pair: GoBuildMeshPair, title: String, join: Callable) -> void:
	var leader: GoBuildMeshInstance = _target
	var new_edges: Array[int] = []
	GoBuildObjectTools.replace(title, [pair.base, pair.other], pair.base,
			_plugin.get_undo_redo(), func(mesh: GoBuildMesh) -> void:
				new_edges.assign(join.call(mesh)))
	if leader == pair.other:
		# It was below the other in the scene and is gone, so go on with that one.
		EditorInterface.get_selection().add_node(pair.base)
	pair.base.selection.set_mode(SelectionManager.Mode.EDGE)
	_make_select_edges_fn(pair.base, new_edges).call()
	refresh()


func _on_bridge_steps_pressed() -> void:
	var nodes: Array[GoBuildMeshInstance] = _pair(GoBuildMeshPair.count_lines)
	if not nodes.is_empty():
		_preview_bridge_between(nodes)
		return
	if _spread(_on_bridge_steps_pressed):
		return
	if _plugin == null or not _cond_edge_bridge():
		return
	var node: GoBuildMeshInstance = _target
	var edges: Array[int] = node.selection.get_selected_edges()
	var problem: String = BridgeOperation.find_problem(node.go_build_mesh, edges)
	if problem != "":
		push_warning("GoBuild: cannot bridge. " + problem)
		return
	var new_edges: Array[int] = []

	var preview: GoBuildParamPreview = _new_bridge_preview()
	preview.apply_fn        = func(curve: float) -> void:
		new_edges.assign(BridgeOperation.apply(node.go_build_mesh, edges,
				int(_bridge_steps_spin.value), curve, int(_bridge_twist_spin.value)))
	preview.post_commit_fn  = _make_select_edges_fn(node, new_edges)
	_begin_preview(preview)


func _new_bridge_preview() -> GoBuildParamPreview:
	var preview := GoBuildParamPreview.new()
	preview.action_name     = "Bridge Steps"
	preview.param_label     = "Curve"
	preview.param_start     = 1.0
	preview.param_max       = 5.0
	preview.scale_by_gizmo  = false
	preview.radial          = false
	preview.snap_step       = 0.1
	preview.wheel_fn        = func(direction: int, alt: bool) -> void:
		(_bridge_twist_spin if alt else _bridge_steps_spin).value += direction
	preview.wheel_hint      = "Wheel: steps   Alt+Wheel: twist"
	return preview


func _preview_bridge_between(nodes: Array[GoBuildMeshInstance]) -> void:
	var pair: GoBuildMeshPair = _bridgeable(nodes)
	if pair == null:
		return
	var preview: GoBuildParamPreview = _new_bridge_preview()
	preview.node = pair.base
	preview.apply_fn = func(curve: float) -> void:
		pair.bridge(pair.base.go_build_mesh,
				int(_bridge_steps_spin.value), curve, int(_bridge_twist_spin.value))
	# Not from the preview itself: holding on to that here would keep it forever.
	var title: String = preview.action_name
	preview.commit_fn = func(curve: float) -> void:
		_bridge_pair(pair, title,
				int(_bridge_steps_spin.value), curve, int(_bridge_twist_spin.value))
	# The first shows both meshes, so the other shows none.
	var emptied := GoBuildParamPreview.new()
	emptied.node = pair.other
	emptied.param_max = preview.param_max
	emptied.apply_fn = func(_curve: float) -> void:
		pair.other.go_build_mesh.faces = []
		pair.other.go_build_mesh.rebuild_edges()
	_confirm_merge(nodes, pair.base, func() -> void:
			_plugin.call("begin_param_preview",
					[preview, emptied] as Array[GoBuildParamPreview]))


func _on_loop_cut_pressed() -> void:
	if _spread(_on_loop_cut_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var sel_edges: Array[int] = _target.selection.get_selected_edges()
	if sel_edges.is_empty():
		return
	var edges_to_cut: Array[int] = []
	edges_to_cut.assign(sel_edges)
	var node: GoBuildMeshInstance = _target
	var new_edges: Array[int] = []

	# Dragging along the seed edge, as it is seen on screen, moves the cut that way.
	var gbm: GoBuildMesh = node.go_build_mesh
	var seed_edge: GoBuildEdge = gbm.edges[edges_to_cut[0]]

	var preview := GoBuildParamPreview.new()
	preview.action_name      = "Loop Cut"
	preview.param_label      = "Position"
	preview.is_position      = true
	preview.param_start      = 0.5
	preview.param_min        = 0.0
	preview.param_max        = 1.0
	preview.units_per_pixel  = 0.004
	preview.screen_direction = _screen_direction(
			gbm.vertices[seed_edge.vertex_a], gbm.vertices[seed_edge.vertex_b])
	preview.scale_by_gizmo   = false
	preview.snap_to_start    = true
	preview.snap_threshold   = 0.04
	preview.snap_step        = 0.1
	preview.radial           = false
	preview.apply_fn         = func(p: float) -> void:
		new_edges.assign(LoopCutOperation.apply(node.go_build_mesh, edges_to_cut, p))
	preview.post_commit_fn   = _make_select_edges_fn(node, new_edges)
	_begin_preview(preview)


func _on_slide_pressed() -> void:
	if _spread(_on_slide_pressed):
		return
	if _plugin == null or not _cond_edge_any():
		return
	var node: GoBuildMeshInstance = _target
	var gbm: GoBuildMesh = node.go_build_mesh
	var edges: Array[int] = node.selection.get_selected_edges()
	var rails: Array[SlideOperation.Rail] = SlideOperation.find_rails(gbm, edges)
	if rails.is_empty():
		push_warning("GoBuild: cannot slide, because more than two of the selected edges meet "
				+ "in one place")
		return
	var goes_left: bool = false
	var goes_right: bool = false
	for rail: SlideOperation.Rail in rails:
		goes_left = goes_left or not rail.left.move.is_zero_approx()
		goes_right = goes_right or not rail.right.move.is_zero_approx()
	if not goes_left and not goes_right:
		push_warning("GoBuild: cannot slide, because no edges lead away from the selected ones")
		return
	var span: Vector2 = _slide_span(gbm, rails)

	var preview := GoBuildParamPreview.new()
	preview.action_name      = "Slide Edges"
	preview.param_label      = "Slide"
	preview.is_position      = true
	preview.param_min        = -1.0 if goes_left else 0.0
	preview.param_max        = 1.0 if goes_right else 0.0
	preview.units_per_pixel  = 1.0 / maxf(span.length(), _SLIDE_MIN_SPAN)
	preview.screen_direction = span.normalized() if span.length() > 1.0 else Vector2.RIGHT
	preview.scale_by_gizmo   = false
	preview.snap_step        = 0.1
	preview.radial           = false
	preview.apply_fn         = func(amount: float) -> void:
		SlideOperation.apply(node.go_build_mesh, rails, amount)
		node.update_gizmos()
	# Only at the end, so that the selected edges can be shown while they slide.
	var slid_edges: Array[int] = []
	preview.finish_fn        = func(amount: float) -> void:
		slid_edges.assign(SlideOperation.join(node.go_build_mesh, rails, amount, edges))
	preview.post_commit_fn   = func() -> void:
		node.selection.set_selected_edges(slid_edges)
		node.update_gizmos()
	_begin_preview(preview)


## How far, and which way, the mouse has to go to slide all the way to the right.  Edges follow
## the mouse where they move fastest on screen, on a side that can be seen if there is one.
func _slide_span(gbm: GoBuildMesh, rails: Array[SlideOperation.Rail]) -> Vector2:
	var camera: Camera3D = _plugin.call("view_camera")
	var to_mesh: Transform3D = _target.global_transform.affine_inverse()
	var by_place: Dictionary = {}
	for rail: SlideOperation.Rail in rails:
		by_place[rail.place] = rail
	var span: Vector2 = Vector2.ZERO
	var best_rank: int = -1
	for rail: SlideOperation.Rail in rails:
		if rail.next == -1:
			continue
		var next: SlideOperation.Rail = by_place[rail.next]
		var along: Vector3 = gbm.vertices[next.place] - gbm.vertices[rail.place]
		var middle: Vector3 = gbm.vertices[rail.place] + along / 2.0
		var to_camera: Vector3 = to_mesh * camera.global_position - middle
		if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
			to_camera = to_mesh.basis * camera.global_basis.z
		var is_in_view: bool = camera.is_position_in_frustum(_target.global_transform * middle)
		for direction: int in [-1, 1]:
			var move: Vector3 = rail.right.move + next.right.move if direction == 1 \
					else rail.left.move + next.left.move
			# Measured as far as it can be seen: the far end can be behind the camera.
			var part: float = 1.0
			while part > 0.01 and not camera.is_position_in_frustum(
					_target.global_transform * (middle + move / 2.0 * part)):
				part /= 2.0
			var way: Vector2 = _screen_span(middle, middle + move / 2.0 * part) \
					/ part * direction
			if way.is_zero_approx():
				continue
			var normal: Vector3 = move.cross(along) * direction
			var rank: int = (2 if is_in_view else 0) + (1 if normal.dot(to_camera) > 0.0 else 0)
			if rank > best_rank or (rank == best_rank and way.length() > span.length()):
				best_rank = rank
				span = way
	return span


## Arm the interactive cut tool.  Each confirmed cut comes back through this
## commit callback as its own undoable action, so a run of cuts undoes one at a
## time instead of collapsing into a single step.
func _on_cut_pressed() -> void:
	if _target == null or _plugin == null:
		return
	if _target.go_build_mesh == null:
		return
	var node: GoBuildMeshInstance = _target
	var commit := func(cut: GoBuildMesh, edges: Array[int]) -> void:
		if not is_instance_valid(node) or node != _target:
			return
		var result: Dictionary = cut.take_snapshot()
		_run_op("Cut", func(mesh: GoBuildMesh) -> void: mesh.restore_snapshot(result))
		if node.selection.get_mode() == SelectionManager.Mode.EDGE:
			node.selection.set_selected_edges(edges)
	_plugin.call("begin_cut_tool", commit)


func _on_hard_edge_pressed() -> void:
	if _spread(_on_hard_edge_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var sel_edges: Array[int] = _target.selection.get_selected_edges()
	if sel_edges.is_empty():
		return
	var edges: Array[int] = []
	edges.assign(sel_edges)
	_run_op(
		"Hard Edge",
		func(mesh: GoBuildMesh): HardEdgeOperation.apply(mesh, edges, true),
		false,
	)


func _on_soft_edge_pressed() -> void:
	if _spread(_on_soft_edge_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var sel_edges: Array[int] = _target.selection.get_selected_edges()
	if sel_edges.is_empty():
		return
	var edges: Array[int] = []
	edges.assign(sel_edges)
	_run_op(
		"Soft Edge",
		func(mesh: GoBuildMesh): HardEdgeOperation.apply(mesh, edges, false),
		false,
	)


func _on_rip_pressed() -> void:
	if _spread(_on_rip_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var sel_edges: Array[int] = _target.selection.get_selected_edges()
	if sel_edges.is_empty():
		return
	var edges_to_rip: Array[int] = []
	edges_to_rip.assign(sel_edges)

	var gbm: GoBuildMesh = _target.go_build_mesh
	gbm.rebuild_edges()

	var vertex_set: Dictionary = {}
	for ei: int in edges_to_rip:
		if ei < 0 or ei >= gbm.edges.size():
			continue
		var edge: GoBuildEdge = gbm.edges[ei]
		vertex_set[edge.vertex_a] = true
		vertex_set[edge.vertex_b] = true

	var rip_verts: Array[int] = []
	for vi: int in vertex_set:
		rip_verts.append(vi)
	var rip_faces: Array[int] = RipOperation.edge_rip_faces(gbm, edges_to_rip)

	var direction: Vector3 = RipOperation.compute_rip_direction(gbm, rip_faces)
	GoBuildDebug.log("[RipEdge] edges=%s verts=%s faces=%s direction=%s" \
			% [str(edges_to_rip), str(rip_verts), str(rip_faces), str(direction)])
	var centre: Vector3 = gbm.compute_centroid(rip_verts)
	var screen_dir: Vector2 = _screen_direction(centre, centre + direction)
	direction = direction.normalized()

	var preview := GoBuildParamPreview.new()
	preview.action_name = "Rip Edge"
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
		var result: Array[int] = RipOperation.apply_edge_drag(
				target_ref.go_build_mesh, edges_to_rip, direction, p)
		last_ripped_verts.assign(result)
	var select_ripped: Callable = _make_select_vertices_fn(target_ref, last_ripped_verts)
	preview.post_commit_fn = func() -> void:
		if last_ripped_verts.is_empty():
			return
		# The first mesh takes the others along, but it may not be one that is ripped.
		_target.selection.set_mode(SelectionManager.Mode.VERTEX)
		select_ripped.call()
	_begin_preview(preview)


func _on_dissolve_pressed() -> void:
	if _spread(_on_dissolve_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var sel_edges: Array[int] = _target.selection.get_selected_edges()
	if sel_edges.is_empty():
		return
	var edges: Array[int] = []
	edges.assign(sel_edges)
	_run_op("Dissolve Edges",
			func(mesh: GoBuildMesh): DissolveOperation.dissolve_edges(mesh, edges),
			false)


func _on_merge_pressed() -> void:
	if _joint == null and _plugin != null and _target != null:
		var nodes: Array[GoBuildMeshInstance] = GoBuildMeshPair.find_to_merge(_target)
		if not nodes.is_empty():
			_merge_pair(nodes)
			return
	if _spread(_on_merge_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var sel_edges: Array[int] = _target.selection.get_selected_edges()
	if sel_edges.size() < 2:
		return
	var edges: Array[int] = []
	edges.assign(sel_edges)
	_run_op("Merge Edges",
			func(mesh: GoBuildMesh) -> void:
				if not EdgeMergeOperation.merge_edges(mesh, edges):
					push_warning("GoBuild: nothing merged. Two edges of the same face would "
							+ "collapse it, and of more than two edges only those that "
							+ "touch are joined"))


func _merge_pair(nodes: Array[GoBuildMeshInstance]) -> void:
	var pair := GoBuildMeshPair.new(nodes)
	if not pair.can_merge():
		push_warning("GoBuild: nothing merged. Edges of two meshes have to be open")
		return
	_confirm_merge(nodes, pair.base, func() -> void:
			_unite(pair, "Merge Edges", func(mesh: GoBuildMesh) -> Array[int]:
					return pair.merge(mesh)))


func _on_merge_line_pressed() -> void:
	if _spread(_on_merge_line_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.EDGE:
		return
	var sel_edges: Array[int] = _target.selection.get_selected_edges()
	if sel_edges.is_empty():
		return
	var edges: Array[int] = []
	edges.assign(sel_edges)
	_run_op("Merge Collinear Edges",
			func(mesh: GoBuildMesh): EdgeMergeOperation.merge_collinear(mesh, edges))

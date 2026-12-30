## Face-mode operations drawer for the GoBuild editor panel.
##
## Hosts Extrude, Inset, Subdivide, Flip Normals, Dissolve, Triangulate, Detach,
## Duplicate, Thicken and the hide buttons.
##
## Drop into any [VBoxContainer] with [method Node.add_child].  After adding:
##   - Call [method GoBuildDrawer.set_plugin] once.
##   - Call [method GoBuildDrawer.set_target] whenever the active
##     [GoBuildMeshInstance] changes.
##   - Call [method GoBuildDrawer.refresh_buttons] on selection-changed events.
@tool
class_name GoBuildFaceDrawer
extends GoBuildBridgeDrawer

## [method is_previewing] returns something else now.
signal preview_changed

# Self-preloads — dependency order.
const _FACE_SCRIPT_F           := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT_F           := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _SEL_MGR_SCRIPT_F       := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INST_SCRIPT_F     := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT_F        := preload("res://addons/go_build/core/go_build_bridge_drawer.gd")
const _PARAM_PREVIEW_SCRIPT_F := preload("res://addons/go_build/core/go_build_param_preview.gd")
const _EXTRUDE_SCRIPT_F       := \
		preload("res://addons/go_build/mesh/operations/extrude_operation.gd")
const _BRIDGE_SCRIPT_F        := \
		preload("res://addons/go_build/mesh/operations/bridge_operation.gd")
const _MESH_PAIR_SCRIPT_F := preload("res://addons/go_build/core/go_build_mesh_pair.gd")
const _INSET_SCRIPT_F         := \
		preload("res://addons/go_build/mesh/operations/inset_operation.gd")
const _SUBDIVIDE_SCRIPT_F     := \
		preload("res://addons/go_build/mesh/operations/subdivide_operation.gd")
const _QUAD_SLICE_SCRIPT_F    := \
		preload("res://addons/go_build/mesh/operations/quad_slice_operation.gd")
const _WELD_SCRIPT_F          := \
		preload("res://addons/go_build/mesh/operations/weld_operation.gd")
const _FNORMALS_SCRIPT_F      := \
		preload("res://addons/go_build/mesh/operations/flip_normals_operation.gd")
const _MERGE_FACES_SCRIPT_F  := \
		preload("res://addons/go_build/mesh/operations/merge_faces_operation.gd")
const _TRIANGULATE_SCRIPT_F := \
		preload("res://addons/go_build/mesh/operations/triangulate_operation.gd")
const _DETACH_SCRIPT_F := \
		preload("res://addons/go_build/mesh/operations/detach_faces_operation.gd")
const _THICKEN_SCRIPT_F := \
		preload("res://addons/go_build/mesh/operations/thicken_operation.gd")

const _PATH_EXTRUDE_SCRIPT_F := \
		preload("res://addons/go_build/mesh/operations/path_extrude_operation.gd")
const _PATH_PREVIEW_SCRIPT_F := \
		preload("res://addons/go_build/core/go_build_path_preview.gd")
const _BAR_SCRIPT_F := preload("res://addons/go_build/core/go_build_preview_bar.gd")
const _TOOLS_SCRIPT_F := preload("res://addons/go_build/core/go_build_object_tools.gd")
const _DELETE_SCRIPT_F := \
		preload("res://addons/go_build/mesh/operations/delete_operation.gd")
const _CLIPBOARD_SCRIPT_F := preload("res://addons/go_build/core/go_build_face_clipboard.gd")

const _EXTRUDE_DEFAULT_DISTANCE: float = 0.5
const _INSET_DEFAULT_WIDTH: float = 0.1
const _THICKEN_DEFAULT: float = 0.1

# Buttons — exposed for tests.
var _extrude_btn:   Button = null
var _along_path_btn: Button = null
var _bridge_btn:    Button = null
var _inset_btn:     Button = null
var _inset_rings_spin: SpinBox = null
var _inset_separate_check: CheckBox = null
var _subdivide_btn: Button = null
var _slice_x_spin: SpinBox = null
var _slice_y_spin: SpinBox = null
var _flip_btn:      Button = null
var _dissolve_btn:    Button = null
var _triangulate_btn: Button = null
var _detach_btn:      Button = null
var _duplicate_btn:   Button = null
var _copy_btn:        Button = null
var _cut_btn:         Button = null
var _paste_btn:       Button = null
var _thicken_btn:     Button = null
var _hide_btn:        Button = null
var _hide_others_btn: Button = null
var _unhide_btn:      Button = null
var _path_bar:        GoBuildPreviewBar = null

var _path_preview := GoBuildPathPreview.new()
var _clipboard := GoBuildFaceClipboard.new()


func _ready() -> void:
	_setup_drawer("Face", true)

	var grid := GridContainer.new()
	grid.columns = 2
	_content.add_child(grid)

	_extrude_btn = _op_button("Extrude",
		"Extrude selected face(s) by %.2f units along their normal.\n" % _EXTRUDE_DEFAULT_DISTANCE
		+ "Requires Face mode with \u22651 face selected.")
	_extrude_btn.pressed.connect(_on_extrude_pressed)
	grid.add_child(_extrude_btn)
	_register_op(_extrude_btn, _cond_face_any, true)

	_along_path_btn = _op_button("Along Path\u2026",
		"Extrude selected face(s) along a Path3D node of the scene (Alt+X).\n"
		+ "Shows the result while you shape the path, until you apply it.\n"
		+ "The path begins at the faces, wherever it is.  Loose faces are turned to face\n"
		+ "along it, and can also follow a closed path.")
	_along_path_btn.pressed.connect(_on_along_path_pressed)
	grid.add_child(_along_path_btn)
	_register_op(_along_path_btn, _cond_face_any)

	_bridge_btn = _op_button("Bridge",
		"Connect two groups of selected faces, such as with a tunnel through a wall or a\n"
		+ "beam between two blocks (Alt+B).  The faces make way for it, but loose sheets stay.\n"
		+ "Drag sets the curve, the wheel the steps, Alt+wheel the twist.\n"
		+ "Faces of two meshes are bridged too, which makes them one node.")
	_bridge_btn.pressed.connect(trigger_bridge_faces)
	grid.add_child(_bridge_btn)
	_register_op(_bridge_btn, _cond_bridge)

	_inset_btn = _op_button("Inset",
		"Put a border of even width around selected face(s) (Shift+I).  Faces that\n"
		+ "share an edge get one border together, unless Separate borders is on.\n"
		+ "Drag sets the width, the wheel divides the border into rings.  It stops\n"
		+ "where corners would meet.\n"
		+ "Requires Face mode with \u22651 face selected.")
	_inset_btn.pressed.connect(_on_inset_pressed)
	grid.add_child(_inset_btn)
	_register_op(_inset_btn, _cond_face_any, true)

	_subdivide_btn = _op_button("Subdivide",
		"Subdivide selected face(s): each N-gon becomes N quads.\n"
		+ "Requires Face mode with \u22651 face selected.")
	_subdivide_btn.pressed.connect(_on_subdivide_pressed)
	grid.add_child(_subdivide_btn)
	_register_op(_subdivide_btn, _cond_face_any, true)

	var slice_btn: Button = _op_button("Slice",
		"Divide selected four-sided faces into a grid (Alt+D), with as many pieces\n"
		+ "both ways as set below.\n"
		+ "Requires Face mode with \u22651 face selected.")
	slice_btn.pressed.connect(trigger_slice)
	grid.add_child(slice_btn)
	_register_op(slice_btn, _cond_face_any, true)

	var collapse_btn: Button = _op_button("Collapse",
		"Shrink selected face(s) to a point.  Connected ones share it (Shift+O).\n"
		+ "Requires Face mode with \u22651 face selected.")
	collapse_btn.pressed.connect(trigger_collapse)
	grid.add_child(collapse_btn)
	_register_op(collapse_btn, _cond_face_any, true)

	_flip_btn = _op_button("Flip Normals",
		"Turn selected face(s) to face the other way (Shift+N).\n"
		+ "Requires Face mode with \u22651 face selected.")
	_flip_btn.pressed.connect(_on_flip_normals_pressed)
	grid.add_child(_flip_btn)
	_register_op(_flip_btn, _cond_face_any, true)

	_dissolve_btn = _op_button("Dissolve",
		"Dissolve selected adjacent faces into a single N-gon face.\n"
		+ "Interior edges are removed (Backspace). Requires \u22652 adjacent selected faces.")
	_dissolve_btn.pressed.connect(_on_dissolve_pressed)
	grid.add_child(_dissolve_btn)
	_register_op(_dissolve_btn, _cond_face_multiple, true)

	_triangulate_btn = _op_button("Triangulate",
		"Convert selected N-gon face(s) into triangles.\n"
		+ "Requires Face mode with \u22651 face selected.")
	_triangulate_btn.pressed.connect(_on_triangulate_pressed)
	grid.add_child(_triangulate_btn)
	_register_op(_triangulate_btn, _cond_face_any, true)

	_detach_btn = _op_button("Detach",
		"Cut selected face(s) loose from the rest of the mesh, so they move on their\n"
		+ "own (D).")
	_detach_btn.pressed.connect(_on_detach_pressed)
	grid.add_child(_detach_btn)
	_register_op(_detach_btn, _cond_face_any, true)

	var separate_btn: Button = _op_button("To New Node",
		"Split selected face(s) off into a mesh node of their own (Alt+N).")
	separate_btn.pressed.connect(trigger_separate)
	grid.add_child(separate_btn)
	_register_op(separate_btn, _cond_face_any)

	_duplicate_btn = _op_button("Duplicate",
		"Copy selected face(s) within the mesh (Shift+D).\n"
		+ "The copy starts in the same place and is selected, ready to be moved.")
	_duplicate_btn.pressed.connect(_on_duplicate_pressed)
	grid.add_child(_duplicate_btn)
	_register_op(_duplicate_btn, _cond_face_any, true)

	_copy_btn = _op_button("Copy",
		"Copy selected face(s), to paste them into this mesh or another one (Ctrl+C).")
	_copy_btn.pressed.connect(trigger_copy)
	grid.add_child(_copy_btn)
	_register_op(_copy_btn, _cond_face_any)

	_cut_btn = _op_button("Cut",
		"Copy selected face(s) and delete them from the mesh (Ctrl+X).")
	_cut_btn.pressed.connect(trigger_cut_out)
	grid.add_child(_cut_btn)
	_register_op(_cut_btn, _cond_face_any)

	_paste_btn = _op_button("Paste",
		"Add the copied face(s) to this mesh and select them, ready to be moved (Ctrl+V).\n"
		+ "They go where they were in the mesh they are from, seen from its origin.")
	_paste_btn.pressed.connect(trigger_paste)
	grid.add_child(_paste_btn)
	_register_op(_paste_btn, can_paste)

	_thicken_btn = _op_button("Thicken",
		"Give selected flat sheets a back and sides, then drag to set the thickness (G).\n"
		+ "Needs faces with nothing else attached to their edges; Detach them first.")
	_thicken_btn.pressed.connect(_on_thicken_pressed)
	grid.add_child(_thicken_btn)
	_register_op(_thicken_btn, _cond_sheet, true)

	_hide_btn = _op_button("Hide",
		"Hide selected face(s) to get at what is behind (H).\n"
		+ "Only while editing: they are back when the scene is reopened or played.")
	_hide_btn.pressed.connect(_on_hide_pressed)
	grid.add_child(_hide_btn)
	_register_op(_hide_btn, _cond_face_any, true)

	_hide_others_btn = _op_button("Hide Others",
		"Hide every face of the mesh that is not selected (Shift+H).")
	_hide_others_btn.pressed.connect(_on_hide_others_pressed)
	grid.add_child(_hide_others_btn)
	_register_op(_hide_others_btn, _cond_face_any, true)

	_unhide_btn = _op_button("Unhide All",
		"Show all hidden faces of the mesh again (Alt+H).")
	_unhide_btn.pressed.connect(_on_unhide_pressed)
	grid.add_child(_unhide_btn)
	_register_op(_unhide_btn, _cond_hidden, true)

	_inset_rings_spin = _add_spin_box(grid, "Inset rings:", 0, 32, 1,
			"Extra rings in the border of an inset.  0 = one plain border.")
	_add_bridge_controls(grid)
	_slice_x_spin = _add_spin_box(grid, "Slice pieces:", 1, 64, 1,
			"Pieces along the first edge of the first selected face.")
	_slice_y_spin = _add_spin_box(grid, "Slice across:", 1, 64, 1,
			"Pieces the other way.")
	_slice_x_spin.value = 2
	_slice_y_spin.value = 2
	_inset_separate_check = _add_check_box(_content, "Separate borders",
			"Inset gives every selected face its own border, also where faces share an edge.")

	_path_bar = GoBuildPreviewBar.new("Extrude the faces", "Leave the mesh as it was")
	_path_bar.applied.connect(_on_path_applied)
	_path_bar.cancelled.connect(_on_path_cancelled)
	_content.add_child(_path_bar)
	set_process(false)
	if Engine.is_editor_hint():
		EditorInterface.get_selection().selection_changed.connect(
				_on_editor_selection_changed)


func _exit_tree() -> void:
	_path_preview.stop()


# ---------------------------------------------------------------------------
# External trigger entry points
# ---------------------------------------------------------------------------

## Equivalent to pressing the Extrude button.
func trigger_extrude() -> void:
	_on_extrude_pressed()


## Connect two groups of selected faces, or one on each of two meshes.
func trigger_bridge_faces() -> void:
	var nodes: Array[GoBuildMeshInstance] = []
	if _cond_bridge():
		nodes = _pair(GoBuildMeshPair.count_face_groups)
	if not nodes.is_empty():
		_preview_bridge_between(nodes, "Bridge Faces")
		return
	if _spread(trigger_bridge_faces):
		return
	if _plugin == null or not _cond_face_multiple():
		return
	var node: GoBuildMeshInstance = _target
	var faces: Array[int] = node.selection.get_selected_faces()
	var problem: String = BridgeOperation.find_face_problem(node.go_build_mesh, faces)
	if problem != "":
		push_warning("GoBuild: cannot bridge. " + problem)
		return
	var new_faces: Array[int] = []
	var preview: GoBuildParamPreview = _new_bridge_preview("Bridge Faces")
	preview.apply_fn       = func(curve: float) -> void:
		new_faces.assign(BridgeOperation.apply_to_faces(node.go_build_mesh, faces,
				int(_bridge_steps_spin.value), curve, int(_bridge_twist_spin.value)))
	preview.post_commit_fn = _make_select_faces_fn(node, new_faces)
	_begin_preview(preview)


## Equivalent to pressing the Along Path button.
func trigger_extrude_along_path() -> void:
	_on_along_path_pressed()


## Equivalent to pressing the Inset button.
func trigger_inset() -> void:
	_on_inset_pressed()


## Equivalent to pressing the Subdivide button.
func trigger_subdivide() -> void:
	_on_subdivide_pressed()


## Divide the selected quads into a grid, and select the new faces.
func trigger_slice() -> void:
	if _spread(trigger_slice):
		return
	if not _cond_face_any() or _plugin == null:
		return
	var faces: Array[int] = _target.selection.get_selected_faces()
	var pieces := Vector2i(int(_slice_x_spin.value), int(_slice_y_spin.value))
	var cells: Array[int] = []
	_run_op("Slice Faces", func(mesh: GoBuildMesh) -> void:
			cells.assign(QuadSliceOperation.apply(mesh, faces, pieces)), false)
	if cells.is_empty():
		push_warning("GoBuild: nothing sliced. None of the faces has four sides, or both "
				+ "numbers of pieces are 1")
	_make_select_faces_fn(_target, cells).call()


## Shrink each connected group of selected faces to a point.
func trigger_collapse() -> void:
	if _spread(trigger_collapse):
		return
	if not _cond_face_any() or _plugin == null:
		return
	var rings: Array = _target.selection.get_selected_faces().map(func(fi: int) -> Array[int]:
			return _target.go_build_mesh.faces[fi].vertex_indices.duplicate())
	_run_op("Collapse Faces", func(mesh: GoBuildMesh) -> void:
			WeldOperation.apply_collapse(mesh, rings))


## Split the selected faces off into a node of their own.
func trigger_separate() -> void:
	if _cond_face_any() and _plugin != null:
		_select(GoBuildObjectTools.separate_faces(
				_target, _target.selection.get_selected_faces(), _plugin.get_undo_redo()))


## Whether the drawer shows a preview, during which another node than the mesh is selected.
func is_previewing() -> bool:
	return _path_preview.is_active()


## Equivalent to pressing the Flip Normals button.
func trigger_flip_normals() -> void:
	_on_flip_normals_pressed()


## Equivalent to pressing the Dissolve button.
func trigger_dissolve() -> void:
	_on_dissolve_pressed()


## Equivalent to pressing the Triangulate button.
func trigger_triangulate() -> void:
	_on_triangulate_pressed()


## Equivalent to pressing the Detach button.
func trigger_detach() -> void:
	_on_detach_pressed()


## Equivalent to pressing the Duplicate button.
func trigger_duplicate() -> void:
	_on_duplicate_pressed()


## Copy the selected faces.
func trigger_copy() -> void:
	if _cond_face_any():
		_clipboard.copy(_target, _target.selection.get_selected_faces())
		refresh_buttons()


## Copy the selected faces and delete them.
func trigger_cut_out() -> void:
	if not _cond_face_any() or _plugin == null:
		return
	trigger_copy()
	var faces: Array[int] = _target.selection.get_selected_faces()
	_run_op("Cut Faces", func(mesh: GoBuildMesh): DeleteOperation.apply_faces(mesh, faces))


## Add the copied faces to the mesh and select them.
func trigger_paste() -> void:
	if not can_paste() or _plugin == null:
		return
	var faces: GoBuildMesh = _clipboard.faces_for(_target)
	var added: Array[int] = []
	_run_op("Paste Faces", func(mesh: GoBuildMesh):
			added.assign(GoBuildFaceClipboard.add_to(mesh, faces)))
	_make_select_faces_fn(_target, added).call()


## Whether faces were copied and there is a mesh in Face mode to add them to.
func can_paste() -> bool:
	return not _clipboard.is_empty() and _target != null and _target.go_build_mesh != null \
			and _target.selection.get_mode() == SelectionManager.Mode.FACE


## Equivalent to pressing the Thicken button.
func trigger_thicken() -> void:
	_on_thicken_pressed()


## Equivalent to pressing the Hide button.
func trigger_hide() -> void:
	_on_hide_pressed()


## Equivalent to pressing the Hide Others button.
func trigger_hide_others() -> void:
	_on_hide_others_pressed()


## Equivalent to pressing the Unhide All button.
func trigger_unhide() -> void:
	_on_unhide_pressed()


# ---------------------------------------------------------------------------
# Conditions
# ---------------------------------------------------------------------------

func _cond_sheet() -> bool:
	return _cond_face_any() and not ThickenOperation.sheet_faces(
			_target.go_build_mesh, _target.selection.get_selected_faces()).is_empty()


## Also with faces on two meshes.
func _cond_bridge() -> bool:
	return _target != null and _target.selection.get_mode() == SelectionManager.Mode.FACE \
			and _target.partners.count_selected() >= 2


func _cond_hidden() -> bool:
	return _target != null and _target.go_build_mesh != null \
			and _target.go_build_mesh.has_hidden_faces()


# ---------------------------------------------------------------------------
# Operation handlers
# ---------------------------------------------------------------------------

func _on_extrude_pressed() -> void:
	if _spread(_on_extrude_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.FACE:
		return
	var sel_faces: Array[int] = _target.selection.get_selected_faces()
	if sel_faces.is_empty():
		return
	var faces_to_extrude: Array[int] = []
	faces_to_extrude.assign(sel_faces)
	var node: GoBuildMeshInstance = _target

	var preview := GoBuildParamPreview.new()
	preview.action_name = "Extrude Face"
	preview.param_label = "Distance"
	preview.param_start = _EXTRUDE_DEFAULT_DISTANCE
	preview.param_min   = -100.0
	preview.param_max   = 100.0
	preview.radial      = false
	preview.snap_to_grid = true
	preview.screen_direction = _drag_direction(sel_faces, 1.0)
	preview.apply_fn    = func(p: float) -> void: \
			ExtrudeOperation.apply(node.go_build_mesh, faces_to_extrude, p)
	_begin_preview(preview)


## Let the user choose one of the paths in the scene, or add one.
func _on_along_path_pressed() -> void:
	if not _cond_face_any() or _plugin == null:
		return
	var root: Node = EditorInterface.get_edited_scene_root()
	var paths: Array[Node] = root.find_children("*", "Path3D")
	var popup := PopupMenu.new()
	popup.add_separator("Extrude Along")
	for path: Node in paths:
		popup.add_item(str(root.get_path_to(path)))
	popup.add_separator()
	popup.add_item("New Path from Here")
	add_child(popup)
	popup.popup_hide.connect(popup.queue_free)
	popup.index_pressed.connect(func(index: int) -> void:
			if index <= paths.size():
				_extrude_along(paths[index - 1])
			else:
				_add_path())
	popup.popup(Rect2i(DisplayServer.mouse_get_position(), Vector2i.ZERO))


## Start showing what extruding along [param path] does, and select it to be shaped.
func _extrude_along(path: Path3D) -> void:
	var node: GoBuildMeshInstance = _target
	var faces: Array[int] = node.selection.get_selected_faces()
	EditorInterface.edit_node(path)
	_path_preview.start(node, faces, path)
	set_open(true)
	_sync_path_controls()


## Add a path that leads straight out of the selected faces.
func _add_path() -> void:
	var mesh: GoBuildMesh = _target.go_build_mesh
	var faces: Array[int] = _target.selection.get_selected_faces()
	var from: Vector3 = PathExtrudeOperation.start_point(mesh, faces, _target.global_transform)
	_extrude_along(GoBuildObjectTools.add_path(_target, from,
			from + PathExtrudeOperation.facing(mesh, faces, _target.global_transform),
			_plugin.get_undo_redo()))


func _process(_delta: float) -> void:
	# It ends by itself if the path is removed, such as by an undo.
	if _path_preview.update() or not _path_preview.is_active():
		_sync_path_controls()


## Ends the preview once something else than its path is selected.
func _on_editor_selection_changed() -> void:
	if not _path_preview.is_active():
		return
	for node: Node in EditorInterface.get_selection().get_selected_nodes():
		if node != _path_preview.path:
			_path_preview.stop()
			break
	_sync_path_controls()


## Apply or cancel the path preview.  Returns whether [param key], a key press, was one of
## its shortcuts.
func handle_preview_key(key: InputEventKey) -> bool:
	return _path_preview.is_active() and _path_bar.handle_key(key)


## Make the controls show the state of the preview.
func _sync_path_controls() -> void:
	var active: bool = _path_preview.is_active()
	set_process(active)
	var is_change: bool = _path_bar.visible != active
	_path_bar.visible = active
	if is_change:
		preview_changed.emit()
	if active:
		_path_bar.show_state(
				_path_preview.problem if _path_preview.problem != "" else
				"Extruding %s along %s. Shape the path, then apply." % [
						_path_preview.node.name, _path_preview.path.name],
				_path_preview.problem == "")


func _on_path_applied() -> void:
	_path_preview.update()
	if _plugin == null or not _path_preview.is_active() or _path_preview.problem != "":
		return
	var node: GoBuildMeshInstance = _path_preview.node
	var faces: Array[int] = _path_preview.faces
	var points: PackedVector3Array = _path_preview.points
	var transform: Transform3D = _path_preview.transform
	_path_preview.stop()
	node.apply_operation("Extrude Along Path", func() -> void: PathExtrudeOperation.apply(
			node.go_build_mesh, faces, points, transform), _plugin.get_undo_redo())
	# Nothing is left of the faces on a closed path.
	var remaining: Array[int] = []
	_go_back(node, remaining if PathExtrudeOperation.is_closed(points) else faces)


func _on_path_cancelled() -> void:
	var node: GoBuildMeshInstance = _path_preview.node
	var faces: Array[int] = _path_preview.faces
	_path_preview.stop()
	_go_back(node, faces)


## Select [param node] and its [param faces] again, after the path was selected.
func _go_back(node: GoBuildMeshInstance, faces: Array[int]) -> void:
	_sync_path_controls()
	_select([node])
	# Once the plugin has taken up the node, because it carries the mode over.
	_make_select_faces_fn(node, faces).call_deferred()


## The direction on screen that leads away from the front of [param face_indices], or
## with [param side] set to -1, from their back.  Rightwards when seen head-on.
func _drag_direction(face_indices: Array[int], side: float) -> Vector2:
	var gbm: GoBuildMesh = _target.go_build_mesh
	var normal := Vector3.ZERO
	var count: int = 0
	var vertices: Array[int] = []
	for fi: int in face_indices:
		if fi < 0 or fi >= gbm.faces.size():
			continue
		normal += gbm.compute_face_normal(gbm.faces[fi])
		count += 1
		vertices.append_array(gbm.faces[fi].vertex_indices)
	if count == 0:
		return Vector2.RIGHT
	var centre: Vector3 = gbm.compute_centroid(vertices)
	return _screen_direction(centre, centre + normal / count * side)


## A preview that insets the selected faces, or [code]null[/code] if they cannot be, after
## telling the user why.
func prepare_inset() -> GoBuildParamPreview:
	if not _cond_face_any():
		return null
	var node: GoBuildMeshInstance = _target
	var faces: Array[int] = node.selection.get_selected_faces()
	# Kept for the whole preview, as the widest border depends on it.
	var separate: bool = _inset_separate_check.button_pressed
	var widest: float = InsetOperation.max_width(
			node.go_build_mesh, faces, node.global_transform, separate)
	if widest <= 0.0:
		push_warning("GoBuild: cannot inset. The selected faces are too small, or go all the "
				+ "way around, so there is no edge to inset from. Leave one of them out, or "
				+ "turn on Separate borders.")
		return null

	var preview := GoBuildParamPreview.new()
	preview.node = node
	preview.action_name = "Inset Faces"
	preview.param_label = "Border"
	preview.param_start = minf(_INSET_DEFAULT_WIDTH, widest / 2.0)
	preview.param_min   = 0.0
	preview.param_max   = widest
	preview.radial      = false
	preview.snap_to_grid = true
	preview.apply_fn    = func(width: float) -> void:
		InsetOperation.apply(node.go_build_mesh, faces, width,
				int(_inset_rings_spin.value), node.global_transform, separate)
	preview.wheel_fn    = func(direction: int, _alt: bool) -> void:
		_inset_rings_spin.value += direction
	preview.wheel_hint  = "Wheel: extra rings"
	return preview


## Those of [method prepare_inset] for all meshes that are edited together.
func prepare_insets() -> Array[GoBuildParamPreview]:
	var previews: Array[GoBuildParamPreview] = []
	var prepare: Callable = func() -> void:
		var preview: GoBuildParamPreview = prepare_inset()
		if preview != null:
			previews.append(preview)
	if not _spread(prepare):
		prepare.call()
	return previews


func _on_inset_pressed() -> void:
	if _spread(_on_inset_pressed):
		return
	if _plugin == null:
		return
	var preview: GoBuildParamPreview = prepare_inset()
	if preview != null:
		_begin_preview(preview)


func _on_subdivide_pressed() -> void:
	if _spread(_on_subdivide_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.FACE:
		return
	var sel_faces: Array[int] = _target.selection.get_selected_faces()
	if sel_faces.is_empty():
		return
	var faces_to_subdivide: Array[int] = []
	faces_to_subdivide.assign(sel_faces)
	_run_op("Subdivide Face",
			func(mesh: GoBuildMesh): SubdivideOperation.apply(mesh, faces_to_subdivide))


func _on_flip_normals_pressed() -> void:
	if _spread(_on_flip_normals_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.FACE:
		return
	var sel_faces: Array[int] = _target.selection.get_selected_faces()
	if sel_faces.is_empty():
		return
	var faces_to_flip: Array[int] = []
	faces_to_flip.assign(sel_faces)
	_run_op("Flip Normals",
			func(mesh: GoBuildMesh): FlipNormalsOperation.apply(mesh, faces_to_flip),
			false)


func _on_dissolve_pressed() -> void:
	if _spread(_on_dissolve_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.FACE:
		return
	var sel_faces: Array[int] = _target.selection.get_selected_faces()
	if sel_faces.size() < 2:
		return
	var faces_to_dissolve: Array[int] = []
	faces_to_dissolve.assign(sel_faces)
	_run_op("Dissolve Faces",
			func(mesh: GoBuildMesh): MergeFacesOperation.apply(mesh, faces_to_dissolve))


func _on_triangulate_pressed() -> void:
	if _spread(_on_triangulate_pressed):
		return
	if _target == null or _plugin == null:
		return
	if _target.selection.get_mode() != SelectionManager.Mode.FACE:
		return
	var sel_faces: Array[int] = _target.selection.get_selected_faces()
	if sel_faces.is_empty():
		return
	var faces_to_triangulate: Array[int] = []
	faces_to_triangulate.assign(sel_faces)
	_run_op("Triangulate Faces",
			func(mesh: GoBuildMesh): TriangulateOperation.apply(mesh, faces_to_triangulate))


func _on_detach_pressed() -> void:
	if _spread(_on_detach_pressed):
		return
	if not _cond_face_any():
		return
	var faces: Array[int] = _target.selection.get_selected_faces()
	_run_op("Detach Faces",
			func(mesh: GoBuildMesh): DetachFacesOperation.apply(mesh, faces), false)


func _on_duplicate_pressed() -> void:
	if _spread(_on_duplicate_pressed):
		return
	if not _cond_face_any() or _plugin == null:
		return
	var faces: Array[int] = _target.selection.get_selected_faces()
	var copies: Array[int] = []
	_run_op("Duplicate Faces", func(mesh: GoBuildMesh):
			copies.assign(DetachFacesOperation.duplicate_faces(mesh, faces)))
	_make_select_faces_fn(_target, copies).call()


func _on_thicken_pressed() -> void:
	if _spread(_on_thicken_pressed):
		return
	if not _cond_sheet() or _plugin == null:
		return
	var faces: Array[int] = _target.selection.get_selected_faces()
	var node: GoBuildMeshInstance = _target
	var preview := GoBuildParamPreview.new()
	preview.action_name = "Thicken Faces"
	preview.param_label = "Thickness"
	preview.param_start = _THICKEN_DEFAULT
	preview.param_min   = 0.01
	preview.param_max   = 100.0
	preview.radial      = false
	preview.snap_step   = 0.1
	preview.screen_direction = _drag_direction(faces, -1.0)
	preview.apply_fn    = func(p: float) -> void: \
			ThickenOperation.apply(node.go_build_mesh, faces, p, node.global_transform)
	_begin_preview(preview)


func _on_hide_pressed() -> void:
	if _spread(_on_hide_pressed):
		return
	if _cond_face_any():
		_set_hidden("Hide Faces", _target.selection.get_selected_faces(), true)


func _on_hide_others_pressed() -> void:
	if _spread(_on_hide_others_pressed):
		return
	if not _cond_face_any():
		return
	var others: Array[int] = []
	for fi: int in _target.go_build_mesh.faces.size():
		if not _target.selection.is_face_selected(fi):
			others.append(fi)
	_set_hidden("Hide Other Faces", others, true)


func _on_unhide_pressed() -> void:
	if _spread(_on_unhide_pressed, true):
		return
	if not _cond_hidden():
		return
	var all: Array[int] = []
	all.assign(range(_target.go_build_mesh.faces.size()))
	_set_hidden("Unhide All Faces", all, false)


func _set_hidden(action_name: String, face_indices: Array[int], hidden: bool) -> void:
	_run_op(action_name, func(mesh: GoBuildMesh):
			for fi: int in face_indices:
				if fi < mesh.faces.size():
					mesh.faces[fi].hidden = hidden, false)

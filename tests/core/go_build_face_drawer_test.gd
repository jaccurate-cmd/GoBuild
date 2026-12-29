## GdUnit4 tests for [GoBuildFaceDrawer] button state.
##
## Verified here:
##   - All buttons disabled when target is null.
##   - All buttons disabled in Edge mode (wrong mode).
##   - All buttons enabled in Face mode with ≥1 face selected.
##   - All buttons disabled in Face mode with no selection.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _SEL_MGR_SCRIPT       := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT        := preload("res://addons/go_build/core/go_build_drawer.gd")
const _FACE_DRAWER_SCRIPT   := preload("res://addons/go_build/core/go_build_face_drawer.gd")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _make_drawer() -> GoBuildFaceDrawer:
	var d := GoBuildFaceDrawer.new()
	add_child(d)
	auto_free(d)
	return d


func _make_node() -> GoBuildMeshInstance:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	var m := GoBuildMesh.new()
	m.vertices = [
		Vector3(-1.0, 0.0, -1.0),
		Vector3( 1.0, 0.0, -1.0),
		Vector3( 1.0, 0.0,  1.0),
		Vector3(-1.0, 0.0,  1.0),
	]
	var f := GoBuildFace.new()
	f.vertex_indices = [0, 1, 2, 3]
	f.uvs = [Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)]
	m.faces.append(f)
	m.rebuild_edges()
	node.go_build_mesh = m
	return node


# ---------------------------------------------------------------------------
# Null target
# ---------------------------------------------------------------------------

func test_all_buttons_disabled_without_target() -> void:
	var d := _make_drawer()
	d.refresh_buttons()
	assert_bool(d._extrude_btn.disabled).is_true()
	assert_bool(d._inset_btn.disabled).is_true()
	assert_bool(d._subdivide_btn.disabled).is_true()
	assert_bool(d._flip_btn.disabled).is_true()


# ---------------------------------------------------------------------------
# Wrong mode (Edge)
# ---------------------------------------------------------------------------

func test_all_buttons_disabled_in_edge_mode() -> void:
	var d := _make_drawer()
	var node := _make_node()
	d.set_target(node)
	node.selection.set_mode(SelectionManager.Mode.EDGE)
	d.refresh_buttons()
	assert_bool(d._extrude_btn.disabled).is_true()
	assert_bool(d._inset_btn.disabled).is_true()
	assert_bool(d._subdivide_btn.disabled).is_true()
	assert_bool(d._flip_btn.disabled).is_true()


# ---------------------------------------------------------------------------
# Face mode — no selection
# ---------------------------------------------------------------------------

func test_all_buttons_disabled_in_face_mode_with_no_selection() -> void:
	var d := _make_drawer()
	var node := _make_node()
	d.set_target(node)
	node.selection.set_mode(SelectionManager.Mode.FACE)
	d.refresh_buttons()
	assert_bool(d._extrude_btn.disabled).is_true()
	assert_bool(d._inset_btn.disabled).is_true()
	assert_bool(d._subdivide_btn.disabled).is_true()
	assert_bool(d._flip_btn.disabled).is_true()


# ---------------------------------------------------------------------------
# Face mode — 1 face selected
# ---------------------------------------------------------------------------

func test_all_buttons_enabled_with_one_face_selected() -> void:
	var d := _make_drawer()
	var node := _make_node()
	d.set_target(node)
	node.selection.set_mode(SelectionManager.Mode.FACE)
	node.selection.select_face(0)
	d.refresh_buttons()
	assert_bool(d._extrude_btn.disabled).is_false()
	assert_bool(d._inset_btn.disabled).is_false()
	assert_bool(d._subdivide_btn.disabled).is_false()
	assert_bool(d._flip_btn.disabled).is_false()


func test_inset_uses_separate_borders_and_rings_from_the_drawer() -> void:
	var d := _make_drawer()
	var node := _make_node()
	add_child(node)
	node.go_build_mesh = PlaneGenerator.generate(4.0, 2.0, 1, 0)
	node.selection.set_mode(SelectionManager.Mode.FACE)
	node.selection.set_selected_faces([0, 1] as Array[int])
	d.set_target(node)
	var snapshot: Dictionary = node.go_build_mesh.take_snapshot()
	for separate: bool in [false, true]:
		d._inset_separate_check.button_pressed = separate
		d._inset_rings_spin.value = 0
		var preview: GoBuildParamPreview = d.prepare_inset()
		preview.wheel_fn.call(1, false)
		preview.apply_fn.call(0.25)
		assert_int(node.go_build_mesh.faces.size()).is_equal(2 + 2 * (8 if separate else 6))
		node.go_build_mesh.restore_snapshot(snapshot)

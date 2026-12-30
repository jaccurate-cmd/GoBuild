## Tests for which sections [GoBuildPanel] shows in each mode, and for the object tools that
## have keys: [method GoBuildObjectTools.flip], copies, and baking the rotation.
extends GdUnitTestSuite

const _PANEL_SCRIPT := preload("res://addons/go_build/core/go_build_panel.gd")
const _CUBE_GEN     := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _WELD_SCRIPT  := preload("res://addons/go_build/mesh/operations/weld_operation.gd")


func _titles(panel: GoBuildPanel) -> Array:
	return panel._drawers().filter(func(drawer: GoBuildDrawer) -> bool: return drawer.visible) \
			.map(func(drawer: GoBuildDrawer) -> String: return drawer._drawer_title)


func _node(size: Vector3 = Vector3.ONE * 2.0) -> GoBuildMeshInstance:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.go_build_mesh = CubeGenerator.generate(size.x, size.y, size.z)
	return node


func test_panel_shows_the_sections_of_the_mode() -> void:
	var panel: GoBuildPanel = auto_free(GoBuildPanel.new())
	add_child(panel)
	assert_array(_titles(panel)).contains(["Create Shape", "Object", "General"])
	assert_array(_titles(panel)).not_contains(["Vertex", "Edge", "Face", "Face Texture"])
	var node: GoBuildMeshInstance = _node()
	panel.set_target(node)
	node.switch_mode(SelectionManager.Mode.VERTEX)
	assert_array(_titles(panel)).contains(["Vertex", "Selection", "General"])
	assert_array(_titles(panel)).not_contains(
			["Create Shape", "Object", "Edge", "Face", "Face UV", "Surface", "Materials"])
	node.switch_mode(SelectionManager.Mode.EDGE)
	assert_array(_titles(panel)).contains(["Edge"])
	assert_array(_titles(panel)).not_contains(["Vertex", "Face"])
	node.switch_mode(SelectionManager.Mode.FACE)
	assert_array(_titles(panel)).contains(
			["Face", "Displacement", "Face Texture", "Face UV", "Surface", "Materials"])
	assert_array(_titles(panel)).not_contains(["Create Shape", "Object", "Edge"])
	panel.set_target(null)
	assert_array(_titles(panel)).contains(["Create Shape", "Object"])
	assert_array(_titles(panel)).not_contains(["Face", "Selection"])


func test_sections_stay_as_the_user_left_them() -> void:
	var panel: GoBuildPanel = auto_free(GoBuildPanel.new())
	add_child(panel)
	var node: GoBuildMeshInstance = _node()
	panel.set_target(node)
	node.switch_mode(SelectionManager.Mode.FACE)
	assert_bool(panel._face_drawer.is_open()).is_true()
	panel._surface_drawer.set_open(false)
	node.switch_mode(SelectionManager.Mode.VERTEX)
	node.switch_mode(SelectionManager.Mode.FACE)
	assert_bool(panel._surface_drawer.is_open()).is_false()


func test_outline_and_touching_change_what_a_new_mode_selects() -> void:
	var node: GoBuildMeshInstance = _node()
	WeldOperation.apply_weld_by_threshold(node.go_build_mesh)
	node.selection.set_mode(SelectionManager.Mode.FACE)
	var mesh: GoBuildMesh = node.go_build_mesh
	var edge: GoBuildEdge = mesh.edges[0]
	node.selection.set_selected_faces(edge.face_indices)
	node.switch_mode(SelectionManager.Mode.EDGE, SelectionHelpers.Reach.OUTLINE)
	assert_int(node.selection.get_selected_edges().size()).is_equal(6)
	assert_bool(node.selection.is_edge_selected(0)).is_false()
	node.selection.set_selected_edges([0])
	node.switch_mode(SelectionManager.Mode.FACE, SelectionHelpers.Reach.TOUCHING)
	assert_int(node.selection.get_selected_faces().size()).is_equal(2)


func test_ribs_lead_away_from_the_edge() -> void:
	var node: GoBuildMeshInstance = _node()
	var mesh: GoBuildMesh = node.go_build_mesh
	WeldOperation.apply_weld_by_threshold(mesh)
	var ribs: Array[int] = SelectionHelpers.edge_ribs(mesh, [0])
	assert_int(ribs.size()).is_equal(8)
	for ei: int in SelectionHelpers.edge_ring(mesh, 0):
		assert_array(ribs).not_contains([ei])


func test_justify_puts_the_texture_at_the_side() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(3.3, 2.0, 1.7)
	TextureAxes.align_to_face(mesh, [0], Transform3D(Basis(), Vector3(0.3, 0.2, 0.1)), 1.0)
	var before: Rect2 = TextureAxes._uv_bounds(mesh, [0])
	TextureAxes.justify(mesh, [0], Vector2(1.0, -1.0))
	var after: Rect2 = TextureAxes._uv_bounds(mesh, [0])
	assert_float(after.end.x).is_equal_approx(1.0, 0.0001)
	assert_float(after.position.y).is_equal_approx(before.position.y, 0.0001)
	assert_vector(after.size).is_equal_approx(before.size, Vector2.ONE * 0.0001)
	TextureAxes.justify(mesh, [0], Vector2(0.5, 0.5))
	assert_vector(TextureAxes._uv_bounds(mesh, [0]).get_center()) \
			.is_equal_approx(Vector2.ONE * 0.5, Vector2.ONE * 0.0001)


func test_sculpting_needs_a_displaced_face_and_a_mode_with_its_section() -> void:
	var panel: GoBuildPanel = auto_free(GoBuildPanel.new())
	add_child(panel)
	var drawer: GoBuildDisplaceDrawer = panel.displace_drawer
	var node: GoBuildMeshInstance = _node()
	node.go_build_mesh.rebuild_edges()
	panel.set_target(node)
	assert_bool(drawer._sculpt_toggle.disabled).is_true()
	DisplaceOperation.set_level(node.go_build_mesh, [0] as Array[int], 2)
	panel._update_ops_buttons()
	assert_bool(drawer._sculpt_toggle.disabled).is_false()
	drawer.set_sculpting(true)
	assert_bool(drawer.is_sculpting()).is_true()
	node.switch_mode(SelectionManager.Mode.VERTEX)
	assert_bool(drawer.is_sculpting()).is_false()
	node.switch_mode(SelectionManager.Mode.FACE)
	drawer.set_sculpting(true)
	DisplaceOperation.set_level(node.go_build_mesh, [0] as Array[int], 0)
	panel._update_ops_buttons()
	assert_bool(drawer.is_sculpting()).is_false()

## GdUnit4 tests for [GoBuildTextureDrawer]: control state and shown values.
@tool
extends GdUnitTestSuite

const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _SEL_MGR_SCRIPT := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _TEXTURE_DRAWER_SCRIPT := preload("res://addons/go_build/core/go_build_texture_drawer.gd")


func _make_drawer() -> GoBuildTextureDrawer:
	var drawer := GoBuildTextureDrawer.new()
	add_child(drawer)
	auto_free(drawer)
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	node.go_build_mesh = CubeGenerator.generate(1.0, 1.0, 1.0)
	drawer.set_target(node)
	return drawer


func test_disabled_without_a_face_selection() -> void:
	var drawer := _make_drawer()
	for mode: SelectionManager.Mode in [SelectionManager.Mode.OBJECT, SelectionManager.Mode.FACE]:
		drawer._target.selection.set_mode(mode)
		drawer.refresh_buttons()
		for entry: Dictionary in drawer._op_entries:
			assert_bool(entry.button.disabled).is_true()
		assert_bool(drawer._scale_u_spin.editable).is_false()


func test_wrap_needs_two_faces() -> void:
	var drawer := _make_drawer()
	drawer._target.selection.set_mode(SelectionManager.Mode.FACE)
	drawer._target.selection.select_face(0)
	drawer.refresh_buttons()
	assert_bool(drawer._wrap_btn.disabled).is_true()
	assert_bool(drawer._op_entries[0].button.disabled).is_false()
	drawer._target.selection.select_face(1)
	drawer.refresh_buttons()
	assert_bool(drawer._wrap_btn.disabled).is_false()


func test_shows_values_of_the_first_selected_face() -> void:
	var drawer := _make_drawer()
	var mesh: GoBuildMesh = drawer._target.go_build_mesh
	TextureAxes.set_scale(mesh, [2], Vector2.AXIS_X, 0.25)
	TextureAxes.set_offset(mesh, [2], Vector2.AXIS_Y, -1.5)
	drawer._target.selection.set_mode(SelectionManager.Mode.FACE)
	drawer._target.selection.set_selected_faces([2, 0])
	drawer.refresh_buttons()
	assert_float(drawer._scale_u_spin.value).is_equal_approx(0.25, 0.001)
	assert_float(drawer._offset_v_spin.value).is_equal_approx(-1.5, 0.001)

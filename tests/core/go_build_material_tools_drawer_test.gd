## GdUnit4 tests for [GoBuildMaterialToolsDrawer].
##
## Searching the scene needs the editor, so only the buttons and picking are covered.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _CUBE_SCRIPT          := preload(
		"res://addons/go_build/mesh/generators/cube_generator.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT        := preload(
		"res://addons/go_build/core/go_build_material_tools_drawer.gd")

var _drawer: GoBuildMaterialToolsDrawer
var _node: GoBuildMeshInstance


func before_test() -> void:
	_drawer = auto_free(GoBuildMaterialToolsDrawer.new())
	add_child(_drawer)
	_node = auto_free(GoBuildMeshInstance.new())
	_node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)


func test_pick_holds_and_shows_the_material_of_the_face() -> void:
	var material := StandardMaterial3D.new()
	_node.go_build_mesh.material_slots = [null, material]
	_node.go_build_mesh.faces[3].material_index = 1
	_drawer.pick(_node.go_build_mesh, 3)
	assert_object(_drawer.picked).is_same(material)
	assert_bool(_drawer.is_open()).is_true()
	_drawer.pick(_node.go_build_mesh, 0)
	assert_object(_drawer.picked).is_null()


func test_apply_needs_a_material_and_a_target() -> void:
	_drawer.picked = StandardMaterial3D.new()
	assert_bool(_drawer._apply_btn.disabled).is_true()
	_drawer.set_target(_node)
	_drawer.refresh_buttons()
	assert_bool(_drawer._apply_btn.disabled).is_false()
	_drawer.picked = null
	assert_bool(_drawer._apply_btn.disabled).is_true()


func test_replace_needs_matches_and_another_material() -> void:
	_drawer.picked = StandardMaterial3D.new()
	assert_bool(_drawer._cond_replace()).is_false()
	_drawer._matches = {_node: [0]}
	assert_bool(_drawer._cond_replace()).is_true()
	_drawer.find = _drawer.picked
	_drawer._matches = {_node: [0]}
	assert_bool(_drawer._cond_replace()).is_false()

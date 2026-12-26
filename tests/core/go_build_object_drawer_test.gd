## GdUnit4 tests for the boolean preview's shortcuts in [GoBuildObjectDrawer].
##
## Applying needs the editor's undo and selection, so it is not covered here.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _CUBE_SCRIPT          := preload(
		"res://addons/go_build/mesh/generators/cube_generator.gd")
const _BOOLEAN_SCRIPT       := preload(
		"res://addons/go_build/mesh/operations/boolean_operation.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT        := preload("res://addons/go_build/core/go_build_object_drawer.gd")

var _drawer: GoBuildObjectDrawer
var _a: GoBuildMeshInstance
var _b: GoBuildMeshInstance


func before_test() -> void:
	_drawer = GoBuildObjectDrawer.new()
	add_child(_drawer)
	_a = _add(0.0)
	_b = _add(1.0)


func after_test() -> void:
	_drawer.free()
	_a.free()
	_b.free()


func _add(x: float) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	node.position.x = x
	add_child(node)
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	return node


func _press(keycode: Key, ctrl: bool = false) -> bool:
	var key := InputEventKey.new()
	key.keycode = keycode
	key.ctrl_pressed = ctrl
	key.pressed = true
	return _drawer.handle_preview_key(key)


func test_keys_are_left_alone_without_a_preview() -> void:
	for keycode: Key in [KEY_ENTER, KEY_ESCAPE, KEY_X]:
		assert_bool(_press(keycode)).is_false()


func test_x_swaps_and_escape_cancels() -> void:
	_drawer._preview.start(_a, _b, BooleanOperation.Mode.SUBTRACT)
	assert_bool(_press(KEY_X, true)).is_false()
	assert_bool(_press(KEY_W)).is_false()
	assert_object(_drawer._preview.first).is_same(_a)
	assert_bool(_press(KEY_X)).is_true()
	assert_object(_drawer._preview.first).is_same(_b)
	assert_bool(_press(KEY_ESCAPE)).is_true()
	assert_bool(_drawer._preview.is_active()).is_false()


## It must not reach the button that has the focus, which would end the preview.
func test_enter_is_claimed_when_there_is_nothing_to_apply() -> void:
	_b.position.x = 5.0
	_drawer._preview.start(_a, _b, BooleanOperation.Mode.INTERSECT)
	assert_bool(_press(KEY_ENTER)).is_true()
	assert_bool(_drawer._preview.is_active()).is_true()

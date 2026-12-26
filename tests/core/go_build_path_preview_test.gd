## GdUnit4 tests for [GoBuildPathPreview] and [GoBuildPreviewBar].
##
## What must hold throughout: the node's own mesh never changes.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _CUBE_SCRIPT          := preload(
		"res://addons/go_build/mesh/generators/cube_generator.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _PREVIEW_SCRIPT       := preload("res://addons/go_build/core/go_build_path_preview.gd")
const _BAR_SCRIPT           := preload("res://addons/go_build/core/go_build_preview_bar.gd")

var _node: GoBuildMeshInstance
var _path: Path3D
var _preview: GoBuildPathPreview
var _top: Array[int] = []


func before_test() -> void:
	_node = GoBuildMeshInstance.new()
	add_child(_node)
	_node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	_node.bake()
	_top = _node.selection.get_selected_faces()
	for fi: int in 6:
		if _node.go_build_mesh.compute_face_normal(_node.go_build_mesh.faces[fi]).y > 0.9:
			_top.append(fi)
	_path = Path3D.new()
	add_child(_path)
	_path.curve = Curve3D.new()
	_path.curve.add_point(Vector3(0, 1, 0))
	_path.curve.add_point(Vector3(0, 4, 0))
	_preview = GoBuildPathPreview.new()
	_preview.start(_node, _top, _path)


func after_test() -> void:
	_preview.stop()
	_node.free()
	if is_instance_valid(_path):
		_path.free()


func _drawn_height() -> float:
	assert_int(_node.go_build_mesh.faces.size()).is_equal(6)
	return _node.mesh.get_aabb().size.y


func test_follows_the_path_until_it_is_stopped() -> void:
	assert_float(_drawn_height()).is_equal_approx(5.0, 1e-3)
	assert_bool(_preview.update()).is_false()
	_path.curve.set_point_position(1, Vector3(0, 7, 0))
	assert_bool(_preview.update()).is_true()
	assert_float(_drawn_height()).is_equal_approx(8.0, 1e-3)
	_path.scale.y = 2.0
	assert_bool(_preview.update()).is_true()
	assert_float(_drawn_height()).is_equal_approx(14.0, 1e-3)
	_preview.stop()
	assert_float(_drawn_height()).is_equal_approx(2.0, 1e-3)


func test_a_path_that_does_not_work_shows_the_mesh_as_it_is() -> void:
	_path.curve.set_point_position(1, Vector3(0, 0, 0))
	_preview.update()
	assert_str(_preview.problem).is_not_empty()
	assert_float(_drawn_height()).is_equal_approx(2.0, 1e-3)
	_path.curve = null
	assert_bool(_preview.update()).is_true()
	_path.curve = Curve3D.new()
	_path.curve.add_point(Vector3(0, 1, 0))
	_path.curve.add_point(Vector3(0, 2, 0))
	_preview.update()
	assert_str(_preview.problem).is_empty()
	assert_float(_drawn_height()).is_equal_approx(3.0, 1e-3)


func test_shows_itself_again_after_the_node_was_baked() -> void:
	_node.bake()
	assert_float(_drawn_height()).is_equal_approx(2.0, 1e-3)
	assert_bool(_preview.update()).is_true()
	assert_float(_drawn_height()).is_equal_approx(5.0, 1e-3)


func test_ends_when_the_path_or_the_faces_go() -> void:
	_path.free()
	assert_bool(_preview.is_active()).is_false()
	assert_float(_drawn_height()).is_equal_approx(2.0, 1e-3)
	_path = Path3D.new()
	add_child(_path)
	_preview.start(_node, _top, _path)
	_node.go_build_mesh.faces.pop_back()
	_node.go_build_mesh.rebuild_edges()
	_node.bake()
	assert_bool(_preview.update()).is_true()
	assert_bool(_preview.is_active()).is_false()


func test_bar_keys() -> void:
	var bar: GoBuildPreviewBar = auto_free(GoBuildPreviewBar.new("Do it", "Do not"))
	var heard: Array[String] = []
	bar.applied.connect(func() -> void: heard.append("apply"))
	bar.cancelled.connect(func() -> void: heard.append("cancel"))
	var key := InputEventKey.new()
	for keycode: Key in [KEY_ENTER, KEY_ESCAPE, KEY_A]:
		key.keycode = keycode
		assert_bool(bar.handle_key(key)).is_equal(keycode != KEY_A)
	key.keycode = KEY_ENTER
	key.ctrl_pressed = true
	assert_bool(bar.handle_key(key)).is_false()
	assert_array(heard).is_equal(["apply", "cancel"])

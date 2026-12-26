## GdUnit4 tests for [GoBuildBooleanPreview].
##
## What must hold throughout: the nodes' own meshes never change.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT          := preload(
		"res://addons/go_build/mesh/generators/cube_generator.gd")
const _BOOLEAN_SCRIPT       := preload(
		"res://addons/go_build/mesh/operations/boolean_operation.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _PREVIEW_SCRIPT       := preload(
		"res://addons/go_build/core/go_build_boolean_preview.gd")

const _BOX := AABB(Vector3.ONE * -1.0, Vector3.ONE * 2.0)

var _a: GoBuildMeshInstance
var _b: GoBuildMeshInstance
var _preview: GoBuildBooleanPreview


func before_test() -> void:
	_a = _add(0.0)
	_b = _add(1.0)
	_preview = GoBuildBooleanPreview.new()


func after_test() -> void:
	_preview.stop()
	_a.free()
	if is_instance_valid(_b):
		_b.free()


func _add(x: float) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	node.position.x = x
	add_child(node)
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	node.bake()
	return node


func _check_drawn(node: GoBuildMeshInstance, x: float, width: float) -> void:
	var box: AABB = node.mesh.get_aabb()
	assert_float(box.position.x).is_equal_approx(x, 1e-3)
	assert_float(box.size.x).is_equal_approx(width, 1e-3)


func _check_not_drawn(node: GoBuildMeshInstance) -> void:
	assert_int(node.mesh.get_surface_count()).is_equal(0)


func test_shows_the_result_and_leaves_the_meshes_alone() -> void:
	_preview.start(_a, _b, BooleanOperation.Mode.SUBTRACT)
	_check_drawn(_a, -1.0, 1.0)
	_check_not_drawn(_b)
	assert_that(_a.go_build_mesh.compute_aabb()).is_equal(_BOX)
	assert_that(_b.go_build_mesh.compute_aabb()).is_equal(_BOX)
	_preview.stop()
	assert_bool(_preview.is_active()).is_false()
	_check_drawn(_a, -1.0, 2.0)
	_check_drawn(_b, -1.0, 2.0)


func test_swap_shows_it_the_other_way_around() -> void:
	_preview.start(_a, _b, BooleanOperation.Mode.SUBTRACT)
	_preview.swap()
	assert_object(_preview.first).is_same(_b)
	_check_not_drawn(_a)
	_check_drawn(_b, 0.0, 1.0)


func test_follows_the_nodes() -> void:
	_preview.start(_a, _b, BooleanOperation.Mode.UNION)
	assert_bool(_preview.update()).is_false()
	_b.position.x = 1.5
	assert_bool(_preview.update()).is_true()
	_check_drawn(_a, -1.0, 3.5)
	_b.go_build_mesh = CubeGenerator.generate(4.0, 2.0, 2.0)
	_b.bake()
	assert_bool(_preview.update()).is_true()
	_check_drawn(_a, -1.0, 4.5)
	_check_not_drawn(_b)
	assert_bool(_preview.update()).is_false()


func test_knows_when_nothing_is_left() -> void:
	_b.position.x = 5.0
	_preview.start(_a, _b, BooleanOperation.Mode.INTERSECT)
	assert_bool(_preview.is_empty).is_true()
	_b.position.x = 1.0
	_preview.update()
	assert_bool(_preview.is_empty).is_false()


func test_ends_when_a_node_is_removed() -> void:
	_preview.start(_a, _b, BooleanOperation.Mode.SUBTRACT)
	_b.free()
	assert_bool(_preview.is_active()).is_false()
	_check_drawn(_a, -1.0, 2.0)


func test_is_for_the_same_two_nodes_only() -> void:
	assert_bool(_preview.is_for([_a, _b])).is_false()
	_preview.start(_a, _b, BooleanOperation.Mode.UNION)
	assert_bool(_preview.is_for([_b, _a])).is_true()
	assert_bool(_preview.is_for([_a])).is_false()

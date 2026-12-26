## GdUnit4 tests for [GoBuildMaterialPainter].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT          := preload(
		"res://addons/go_build/mesh/generators/cube_generator.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _PAINTER_SCRIPT       := preload(
		"res://addons/go_build/core/go_build_material_painter.gd")
const _CENTER := Vector2(100.0, 100.0)

var _viewport: SubViewport
var _camera: Camera3D
var _undo: UndoRedoCalls
var _painter: GoBuildMaterialPainter
var _paint: StandardMaterial3D


## Records what a stroke adds to the undo history.
class UndoRedoCalls:
	extends RefCounted

	var actions: int = 0
	var undo: Array[Callable] = []

	func create_action(_title: String) -> void:
		actions += 1

	func add_do_method(on: Object, name: String, snapshot: Dictionary) -> void:
		on.call(name, snapshot)

	func add_undo_method(on: Object, name: String, snapshot: Dictionary) -> void:
		undo.append(Callable(on, name).bind(snapshot))

	func commit_action() -> void:
		pass


func before_test() -> void:
	_viewport = auto_free(SubViewport.new())
	_viewport.size = Vector2i(200, 200)
	add_child(_viewport)
	_camera = Camera3D.new()
	_viewport.add_child(_camera)
	_undo = UndoRedoCalls.new()
	_painter = GoBuildMaterialPainter.new()
	_paint = StandardMaterial3D.new()


func _cube(x: float) -> GoBuildMeshInstance:
	var node := GoBuildMeshInstance.new()
	_viewport.add_child(node)
	node.position.x = x
	node.go_build_mesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	node.bake()
	return node


## Paint what is seen looking at [param target] from [param offset].
func _dab(target: Vector3, offset: Vector3) -> void:
	_camera.look_at_from_position(target + offset, target, Vector3(0.1, 1.0, 0.2))
	_painter.paint_at(_camera, _CENTER)


func _painted(node: GoBuildMeshInstance) -> Array[int]:
	return MaterialAssignOperation.faces_with(node.go_build_mesh, _paint)


func test_a_stroke_over_two_meshes_is_one_undo_step() -> void:
	var a: GoBuildMeshInstance = _cube(0.0)
	var b: GoBuildMeshInstance = _cube(10.0)
	_painter.begin(_paint, [a, b])
	_dab(a.position, Vector3(0, 0, 5))
	_dab(a.position, Vector3(0, 5, 0))
	_dab(a.position, Vector3(0, 5, 0))
	_dab(b.position, Vector3(0, 0, 5))
	assert_int(_undo.actions).is_equal(0)
	_painter.finish(_undo)
	assert_bool(_painter.is_active()).is_false()
	assert_int(_painted(a).size()).is_equal(2)
	assert_int(_painted(b).size()).is_equal(1)
	assert_int(_undo.actions).is_equal(1)
	for step: Callable in _undo.undo:
		step.call()
	assert_array(_painted(a)).is_empty()
	assert_array(_painted(b)).is_empty()


func test_a_stroke_that_changes_nothing_is_not_undoable() -> void:
	var a: GoBuildMeshInstance = _cube(0.0)
	a.go_build_mesh.material_slots = [_paint]
	_painter.begin(_paint, [a])
	_dab(a.position, Vector3(0, 0, 5))
	_dab(a.position + Vector3(0, 50, 0), Vector3(0, 0, 5))
	_painter.finish(_undo)
	assert_int(_undo.actions).is_equal(0)


func test_nodes_sharing_a_mesh_are_painted_apart() -> void:
	var a: GoBuildMeshInstance = _cube(0.0)
	var b: GoBuildMeshInstance = _cube(10.0)
	b.go_build_mesh = a.go_build_mesh
	_painter.begin(_paint, [a, b])
	_dab(b.position, Vector3(0, 0, 5))
	_painter.finish(_undo)
	assert_int(_painted(b).size()).is_equal(1)
	assert_array(_painted(a)).is_empty()

## GdUnit4 tests for [FaceTree]: it must give the answers that looking at every face does.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _FACE_SCRIPT  := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT  := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _TREE_SCRIPT  := preload("res://addons/go_build/mesh/face_tree.gd")
const _TORUS_SCRIPT := preload("res://addons/go_build/mesh/generators/torus_generator.gd")

const _MAJOR: float = 1.0
const _MINOR: float = 0.4

var _boxes: Array[AABB]
var _tree: FaceTree


func before_test() -> void:
	seed(1)
	var mesh: GoBuildMesh = TorusGenerator.generate(_MAJOR, _MINOR, 48, 24)
	_boxes = []
	var triangles: Array[PackedVector3Array] = []
	for fi: int in mesh.faces.size():
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		var box := AABB(mesh.vertices[ring[0]], Vector3.ZERO)
		for vi: int in ring:
			box = box.expand(mesh.vertices[vi])
		_boxes.append(box)
		var corners := PackedVector3Array()
		for tri: Array in mesh.face_triangles(fi):
			for corner: int in tri:
				corners.append(mesh.vertices[ring[corner]])
		triangles.append(corners)
	_tree = FaceTree.new(_boxes, triangles)


func _random_point() -> Vector3:
	return Vector3(randf_range(-1.6, 1.6), randf_range(-0.6, 0.6), randf_range(-1.6, 1.6))


func test_faces_near_finds_every_face_in_order() -> void:
	for i: int in 50:
		var box := AABB(_random_point(), Vector3.ONE * randf() * 0.5)
		var expected := PackedInt32Array()
		for fi: int in _boxes.size():
			if _boxes[fi].intersects(box):
				expected.append(fi)
		assert_bool(_tree.faces_near(box) == expected).is_true()


func test_encloses_tells_inside_from_outside() -> void:
	var inside: int = 0
	for i: int in 500:
		var point: Vector3 = _random_point()
		var depth: float = _MINOR - Vector2(
				Vector2(point.x, point.z).length() - _MAJOR, point.y).length()
		if absf(depth) < 0.01:
			continue  # The mesh is not perfectly round.
		inside += int(depth > 0.0)
		assert_bool(_tree.encloses(point)).is_equal(depth > 0.0)
	assert_int(inside).is_greater(50)


func test_a_tree_without_faces_finds_nothing() -> void:
	var empty := FaceTree.new([], [])
	assert_int(empty.faces_near(AABB(Vector3.ZERO, Vector3.ONE)).size()).is_equal(0)
	assert_bool(empty.encloses(Vector3.ZERO)).is_false()

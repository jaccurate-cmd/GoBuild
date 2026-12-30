## Tests for [CleanupOperation].
@tool
extends GdUnitTestSuite

const _CLEANUP_SCRIPT := preload("res://addons/go_build/mesh/operations/cleanup_operation.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")


func _add_face(mesh: GoBuildMesh, corners: Array[Vector3]) -> void:
	var face := GoBuildFace.new()
	for corner: Vector3 in corners:
		face.vertex_indices.append(mesh.vertices.size())
		face.uvs.append(Vector2.ZERO)
		mesh.vertices.append(corner)
	mesh.faces.append(face)


func test_removes_bad_faces_and_unused_vertices() -> void:
	var mesh: GoBuildMesh = CubeGenerator.generate(1.0, 1.0, 1.0)
	var vertices: int = mesh.vertices.size()
	# A line, a point, one that crosses itself with as much area on both sides, and with more.
	_add_face(mesh, [Vector3.ZERO, Vector3(1, 1, 0), Vector3(2, 2, 0)])
	_add_face(mesh, [Vector3.ONE, Vector3.ONE, Vector3.ONE])
	_add_face(mesh, [Vector3.ZERO, Vector3(1, 1, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
	_add_face(mesh, [Vector3.ZERO, Vector3(3, 0, 1), Vector3(3, 0, 0), Vector3(0, 0, 3)])
	mesh.vertices.append(Vector3(9, 9, 9))
	mesh.rebuild_edges()
	assert_int(CleanupOperation.find_bad_faces(mesh).size()).is_equal(4)
	assert_int(CleanupOperation.count_unused_vertices(mesh)).is_equal(1)
	CleanupOperation.apply(mesh)
	assert_int(mesh.faces.size()).is_equal(6)
	assert_int(mesh.vertices.size()).is_equal(vertices)
	assert_array(CleanupOperation.find_bad_faces(mesh)).is_empty()
	assert_int(CleanupOperation.count_unused_vertices(mesh)).is_equal(0)


func test_keeps_small_hollow_and_slit_faces() -> void:
	var mesh := GoBuildMesh.new()
	_add_face(mesh, [Vector3.ZERO, Vector3(0.001, 0, 0), Vector3(0, 0.001, 0)])
	# An L.
	_add_face(mesh, [Vector3.ZERO, Vector3(2, 0, 0), Vector3(2, 1, 0), Vector3(1, 1, 0),
			Vector3(1, 2, 0), Vector3(0, 2, 0)])
	# A square with a hole, reached along a slit.
	_add_face(mesh, [Vector3.ZERO, Vector3(3, 0, 0), Vector3(3, 3, 0), Vector3(0, 3, 0),
			Vector3.ZERO, Vector3(1, 1, 0), Vector3(1, 2, 0), Vector3(2, 2, 0),
			Vector3(2, 1, 0), Vector3(1, 1, 0)])
	# Bent out of its plane, far from the origin.
	_add_face(mesh, [Vector3(500, 0, 0), Vector3(501, 0.3, 0), Vector3(501, 0, 1),
			Vector3(500, 0.3, 1)])
	assert_array(CleanupOperation.find_bad_faces(mesh)).is_empty()

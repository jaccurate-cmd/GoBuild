## Unit tests for [EdgeHover], which highlights the edge under the mouse.
@tool
extends GdUnitTestSuite


func test_marks_go_along_the_edge_and_towards_its_face() -> void:
	var lines := EdgeHover.marks(Vector2.ZERO, Vector2(80, 0), Vector2(0, -0.5))
	assert_vector(lines[0]).is_equal(Vector2.ZERO)
	assert_vector(lines[-2]).is_equal(Vector2(80, 0))
	for i: int in range(0, lines.size(), 2):
		assert_float((lines[i + 1] - lines[i]).y).is_less(0.0)


func test_marks_are_capped_and_absent_when_the_face_is_seen_edge_on() -> void:
	assert_int(EdgeHover.marks(Vector2.ZERO, Vector2(1e7, 0), Vector2.UP).size()).is_less(1000)
	assert_int(EdgeHover.marks(Vector2.ZERO, Vector2(80, 0), Vector2.ZERO).size()).is_equal(0)


func test_an_edge_that_goes_behind_the_camera_is_cut_off() -> void:
	var camera: Camera3D = auto_free(Camera3D.new())
	add_child(camera)
	var front := Vector3(0, 0, -5)
	var back := Vector3(0, 0, 5)
	assert_float(EdgeHover.in_front(camera, front, back)[1].z).is_less(0.0)
	assert_float(EdgeHover.in_front(camera, back, front)[0].z).is_less(0.0)
	assert_int(EdgeHover.in_front(camera, back, back).size()).is_equal(0)

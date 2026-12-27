## Tests for [GoBuildMeasures].
@tool
extends GdUnitTestSuite

const _MEASURES_SCRIPT := preload("res://addons/go_build/core/go_build_measures.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")


func _box() -> GoBuildMeshInstance:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.go_build_mesh = CubeGenerator.generate(2.0, 1.0, 0.5)
	return node


func _texts(lines: Array[Dictionary]) -> Array:
	return lines.map(func(line: Dictionary) -> String: return line["text"])


func test_every_mode_shows_the_size_of_the_turned_and_scaled_mesh() -> void:
	var node := _box()
	node.position = Vector3(5, 0, 0)
	node.rotation.y = 0.7
	node.scale = Vector3(1.5, 1, 1)
	for mode: int in SelectionManager.Mode.values():
		node.selection.set_mode(mode)
		assert_array(_texts(GoBuildMeasures.find(node, Vector3(9, 9, 9)))).is_equal(
				["W: 3m", "H: 1m", "D: 0.5m"])


func test_box_lines_are_on_the_side_of_the_camera() -> void:
	var lines := GoBuildMeasures.find(_box(), Vector3(-9, 9, 9))
	assert_vector(lines[0]["from"]).is_equal_approx(Vector3(-1, 0.5, 0.25), Vector3.ONE * 1e-4)
	assert_vector(lines[0]["to"]).is_equal_approx(Vector3(1, 0.5, 0.25), Vector3.ONE * 1e-4)
	assert_float(lines[1]["to"].x).is_equal_approx(-1.0, 1e-4)
	assert_float(lines[2]["to"].x).is_equal_approx(-1.0, 1e-4)


func test_edge_mode_shows_each_selected_edge_in_world_units() -> void:
	var node := _box()
	node.scale = Vector3(2, 2, 2)
	node.selection.set_mode(SelectionManager.Mode.EDGE)
	for index: int in node.go_build_mesh.edges.size():
		node.selection.select_edge(index)
	var texts: Array = _texts(GoBuildMeasures.find(node, Vector3.ZERO))
	assert_int(texts.size()).is_equal(12 + 3)
	for text: String in ["4m", "2m", "1m"]:
		assert_int(texts.count(text)).is_equal(4)


func test_visible_part_cuts_a_line_at_the_edges_of_the_view() -> void:
	var view: SubViewport = auto_free(SubViewport.new())
	view.size = Vector2i(400, 400)
	add_child(view)
	var camera := Camera3D.new()
	view.add_child(camera)
	# Runs from the middle of the view past the camera.
	var ends := GoBuildMeasures.visible_part(camera, Vector3(0, 0, -10), Vector3(1, 0, 10))
	assert_int(ends.size()).is_equal(2)
	assert_float(ends[0].distance_to(Vector2(200, 200))).is_less(1.0)
	assert_float(ends[1].x).is_equal_approx(400.0, 1.0)
	assert_int(GoBuildMeasures.visible_part(
			camera, Vector3(0, 0, 5), Vector3(1, 0, 10)).size()).is_equal(0)


func test_labels_are_beside_their_line_away_from_the_mesh() -> void:
	var center := Vector2(100, 150)
	for line: Array in [
			[Vector2(200, 100), Vector2(0, 100), Vector2.UP],
			[Vector2(50, 0), Vector2(50, 200), Vector2.LEFT]]:
		var away := GoBuildMeasures.direction_away(line[0], line[1], center)
		assert_vector(away).is_equal_approx(line[2], Vector2.ONE * 1e-4)
		var area := GoBuildMeasures.label_area(line[0], line[1], Vector2(40, 16), away)
		assert_bool(area.has_point((line[0] + line[1]) * 0.5)).is_false()
		assert_float((area.get_center() - line[0]).dot(away)).is_greater(0.0)

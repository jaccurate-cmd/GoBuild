## UvPackIslands unit tests — GdUnit4
extends GdUnitTestSuite

const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")


func _make_two_island_mesh() -> GoBuildMesh:
	var gbm := GoBuildMesh.new()
	gbm.vertices = [
		Vector3(0.0, 0.0, 0.0), Vector3(1.0, 0.0, 0.0),
		Vector3(1.0, 1.0, 0.0), Vector3(0.0, 1.0, 0.0),
		Vector3(2.0, 0.0, 0.0), Vector3(3.0, 0.0, 0.0),
		Vector3(3.0, 1.0, 0.0), Vector3(2.0, 1.0, 0.0),
	]
	var f1 := GoBuildFace.new()
	f1.vertex_indices = [0, 1, 2, 3]
	f1.uvs = [Vector2(0.0, 0.0), Vector2(0.5, 0.0), Vector2(0.5, 0.5), Vector2(0.0, 0.5)]
	var f2 := GoBuildFace.new()
	f2.vertex_indices = [4, 5, 6, 7]
	f2.uvs = [Vector2(0.6, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 0.5), Vector2(0.6, 0.5)]
	gbm.faces = [f1, f2]
	return gbm


func test_pack_returns_island_count() -> void:
	var gbm := _make_two_island_mesh()
	var count := UvPackIslands.apply(gbm)
	assert_int(count).is_equal(2)


func test_pack_uvs_within_tile() -> void:
	var gbm := _make_two_island_mesh()
	UvPackIslands.apply(gbm)
	for face: GoBuildFace in gbm.faces:
		for uv: Vector2 in face.uvs:
			assert_float(uv.x).is_greater_equal(-0.02)
			assert_float(uv.y).is_greater_equal(-0.02)
			assert_float(uv.x).is_less_equal(1.02)
			assert_float(uv.y).is_less_equal(1.02)


func test_pack_empty_mesh() -> void:
	var gbm := GoBuildMesh.new()
	var count := UvPackIslands.apply(gbm)
	assert_int(count).is_equal(0)


func test_pack_single_face() -> void:
	var gbm := GoBuildMesh.new()
	gbm.vertices = [Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 1, 0)]
	var f := GoBuildFace.new()
	f.vertex_indices = [0, 1, 2]
	f.uvs = [Vector2(5.0, 5.0), Vector2(6.0, 5.0), Vector2(5.0, 6.0)]
	gbm.faces = [f]
	var count := UvPackIslands.apply(gbm)
	assert_int(count).is_equal(1)
	for uv: Vector2 in gbm.faces[0].uvs:
		assert_float(uv.x).is_greater_equal(-0.02)
		assert_float(uv.y).is_greater_equal(-0.02)


func test_pack_shrinks_until_nothing_overlaps() -> void:
	# Six stacked 1x1 islands: they must be separated, and all fit in the tile.
	var gbm := CubeGenerator.generate()
	assert_int(UvPackIslands.apply(gbm)).is_equal(6)
	var rects: Array[Rect2] = []
	for face: GoBuildFace in gbm.faces:
		var rect := Rect2(face.uvs[0], Vector2.ZERO)
		for uv: Vector2 in face.uvs:
			rect = rect.expand(uv)
		assert_bool(Rect2(0.0, 0.0, 1.0, 1.0).encloses(rect)).is_true()
		assert_float(rect.size.x).is_greater(0.2)
		for other: Rect2 in rects:
			assert_bool(rect.intersects(other)).is_false()
		rects.append(rect)

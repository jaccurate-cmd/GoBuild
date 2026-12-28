## GdUnit4 tests for [HotspotMapping] and [GoBuildHotspotLayout].
@tool
extends GdUnitTestSuite

const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _LAYOUT_SCRIPT := preload("res://addons/go_build/uv/go_build_hotspot_layout.gd")
const _HOTSPOT_SCRIPT := preload("res://addons/go_build/uv/hotspot_mapping.gd")

const _TOLERANCE := Vector2(0.001, 0.001)
const _NOWHERE := Rect2(0.5, 0.5, 0.01, 0.01)


## A layout for a sheet of 4 × 4 metres and 1024 × 1024 units.
func _layout(
		areas: Array[Rect2i], can_rotate := false, can_tile := false) -> GoBuildHotspotLayout:
	var layout := GoBuildHotspotLayout.new()
	layout.sheet_size = Vector2(4, 4)
	for area: Rect2i in areas:
		var part := GoBuildHotspotRect.new()
		part.area = area
		part.can_rotate = can_rotate
		part.can_tile = can_tile
		layout.parts.append(part)
	return layout


## One face with [param corners], clockwise as seen from +Z, and a material with [param layout].
func _face(corners: Array[Vector3], layout: GoBuildHotspotLayout) -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices.assign(corners)
	var face := GoBuildFace.new()
	face.vertex_indices.assign(range(corners.size()))
	face.vertex_indices.reverse()   # Faces are stored the other way round.
	for corner: Vector3 in corners:
		face.uvs.append(Vector2(corner.x, corner.y) + Vector2(0.123, 0.123))
	mesh.faces = [face]
	var material := StandardMaterial3D.new()
	material.set_meta(HotspotMapping.LAYOUT_META, layout)
	mesh.material_slots = [material]
	assert_float(mesh.compute_face_normal(face).z).is_greater(0.99)
	return mesh


func _wall(width: float, height: float) -> Array[Vector3]:
	return [Vector3.ZERO, Vector3(0, height, 0),
			Vector3(width, height, 0), Vector3(width, 0, 0)]


## The new UVs of the first face, in the order the corners were given.
func _apply(
		mesh: GoBuildMesh, options: int = 0,
		transform := Transform3D.IDENTITY, random_seed: int = 1) -> Array[Vector2]:
	HotspotMapping.apply(mesh, [0], transform, options, random_seed)
	var uvs: Array[Vector2] = mesh.faces[0].uvs.duplicate()
	uvs.reverse()
	return uvs


func _assert_uvs(uvs: Array[Vector2], expected: Array[Vector2]) -> void:
	for i: int in expected.size():
		assert_vector(uvs[i]).is_equal_approx(expected[i], _TOLERANCE)


# ---------------------------------------------------------------------------
# Choosing a part
# ---------------------------------------------------------------------------

func test_unusable_parts_are_never_chosen() -> void:
	var layout := _layout([Rect2i(), Rect2i(0, 0, 0, 100), Rect2i(1000, 0, 100, 100)])
	layout.parts.append(null)
	assert_dict(layout.find_part(Vector2.ONE, _NOWHERE, false)).is_empty()


func test_the_closest_size_wins_and_equal_ones_take_turns() -> void:
	var layout := _layout([
		Rect2i(0, 0, 1024, 1024), Rect2i(0, 0, 256, 256), Rect2i(256, 0, 256, 256)])
	var first: Rect2 = layout.find_part(Vector2.ONE, _NOWHERE, false).uv
	assert_vector(first.position).is_equal(Vector2.ZERO)
	assert_vector(first.size).is_equal(Vector2(0.25, 0.25))
	var second: Rect2 = layout.find_part(Vector2.ONE, first, false).uv
	assert_vector(second.position).is_equal(Vector2(0.25, 0))
	assert_vector(layout.find_part(Vector2.ONE, second, false).uv.position).is_equal(Vector2.ZERO)


func test_a_part_is_only_turned_if_it_may_and_if_that_helps() -> void:
	var area: Array[Rect2i] = [Rect2i(0, 0, 512, 128)]
	assert_bool(_layout(area).find_part(Vector2(0.5, 2), _NOWHERE, false).turned).is_false()
	assert_bool(_layout(area, true).find_part(Vector2(0.5, 2), _NOWHERE, false).turned).is_true()
	assert_bool(_layout(area, true).find_part(Vector2(2, 0.5), _NOWHERE, false).turned).is_false()


func test_strips_are_chosen_by_their_width_alone_when_tiling() -> void:
	var layout := _layout([Rect2i(0, 0, 1024, 512), Rect2i(0, 512, 1024, 128)], false, true)
	var part: Dictionary = layout.find_part(Vector2(40, 0.5), _NOWHERE, true)
	assert_int(part.tile_axis).is_equal(0)
	assert_float(part.uv.position.y).is_equal(0.5)
	# A part that does not span the sheet cannot repeat.
	assert_int(_layout([Rect2i(0, 0, 512, 512)], false, true).find_part(
			Vector2(40, 0.5), _NOWHERE, true).tile_axis).is_equal(-1)


func test_a_strip_repeats_along_the_longer_side() -> void:
	var layout := _layout([Rect2i(0, 0, 1024, 256), Rect2i(0, 256, 1024, 64)], true, true)
	for turned: bool in [false, true]:
		var size := Vector2(0.05, 3) if turned else Vector2(3, 0.05)
		var part: Dictionary = layout.find_part(size, _NOWHERE, true)
		assert_bool(part.turned).is_equal(turned)
		assert_float(part.uv.position.y).is_equal(0.25)


func test_faces_far_from_any_part_in_size_still_get_the_closest() -> void:
	var layout := _layout([Rect2i(0, 0, 128, 128), Rect2i(0, 256, 256, 256)])
	assert_float(layout.find_part(Vector2(50, 50), _NOWHERE, false).uv.size.x).is_equal(0.25)
	layout = _layout([Rect2i(0, 0, 512, 512), Rect2i(0, 512, 256, 256)])
	assert_float(layout.find_part(Vector2(0.01, 0.01), _NOWHERE, false).uv.size.x).is_equal(0.25)
	assert_bool(_layout([Rect2i(0, 0, 1024, 256)], true).find_part(
			Vector2(0.01, 10), _NOWHERE, false).turned).is_true()


func test_every_equal_part_gets_its_turn_even_if_they_overlap() -> void:
	var piece := Rect2i(0, 0, 256, 256)
	var layout := _layout([Rect2i(0, 0, 1024, 256), piece, piece, Rect2i(0, 512, 256, 256)])
	layout.parts[0].can_tile = true
	var mesh := _face(_wall(1, 1), layout)
	var seen: Dictionary = {}
	for press: int in 6:
		var uvs := _apply(mesh, HotspotMapping.Option.TILE, Transform3D.IDENTITY, press)
		seen[uvs[1].snappedf(0.001)] = true
	# The strip starts somewhere else each time, the two other places stay the same.
	assert_bool(seen.has(Vector2.ZERO)).is_true()
	assert_bool(seen.has(Vector2(0, 0.5))).is_true()
	assert_int(seen.size()).is_equal(4)


func test_the_grid_covers_the_sheet_without_gaps() -> void:
	var layout := GoBuildHotspotLayout.new()
	layout.resolution = Vector2i(100, 70)
	layout.grid = Vector2i(3, 4)
	var area: int = 0
	for part: GoBuildHotspotRect in layout.grid_parts():
		area += part.area.get_area()
	assert_int(layout.grid_parts().size()).is_equal(12)
	assert_int(area).is_equal(7000)


# ---------------------------------------------------------------------------
# Placing faces
# ---------------------------------------------------------------------------

func test_a_wall_shows_its_part_upright() -> void:
	var mesh := _face(_wall(2, 1), _layout([Rect2i(256, 512, 512, 256)]))
	_assert_uvs(_apply(mesh),
			[Vector2(0.25, 0.75), Vector2(0.25, 0.5), Vector2(0.75, 0.5), Vector2(0.75, 0.75)])
	assert_int(mesh.faces[0].uv_projection_mode).is_equal(GoBuildFace.UvMode.CUSTOM)


func test_a_scaled_node_is_measured_in_the_world() -> void:
	var mesh := _face(_wall(1, 1), _layout([Rect2i(0, 0, 256, 256), Rect2i(0, 256, 768, 256)]))
	var uvs := _apply(mesh, 0, Transform3D(Basis.from_scale(Vector3(3, 1, 1)), Vector3(5, 5, 5)))
	assert_float(uvs[2].x).is_equal_approx(0.75, 0.001)


func test_a_turned_part_is_not_mirrored() -> void:
	var mesh := _face(_wall(1, 4), _layout([Rect2i(0, 0, 1024, 256)], true))
	var uvs := _apply(mesh)
	var turn: float = (uvs[1] - uvs[0]).cross(uvs[2] - uvs[1])
	assert_float(turn).is_equal_approx(0.25, 0.001)


func test_a_tiled_strip_keeps_its_proportions() -> void:
	var mesh := _face(_wall(10, 1), _layout([Rect2i(0, 0, 1024, 256)], false, true))
	var uvs := _apply(mesh, HotspotMapping.Option.TILE)
	assert_float(uvs[2].x - uvs[1].x).is_equal_approx(2.5, 0.001)
	assert_float(uvs[0].y - uvs[1].y).is_equal_approx(0.25, 0.001)


func test_uneven_quads_fill_the_corners_only_when_asked() -> void:
	var corners: Array[Vector3] = [
		Vector3(0, 0, 0), Vector3(0.5, 2, 0), Vector3(1.5, 2, 0), Vector3(2, 0, 0)]
	var full: Array[Rect2i] = [Rect2i(0, 0, 1024, 1024)]
	_assert_uvs(_apply(_face(corners, _layout(full)), HotspotMapping.Option.CONFORM),
			[Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)])
	_assert_uvs(_apply(_face(corners, _layout(full))),
			[Vector2(0, 1), Vector2(0.25, 0), Vector2(0.75, 0), Vector2(1, 1)])


func test_mirroring_stays_on_the_part() -> void:
	var seen: Dictionary = {}
	for attempt: int in 20:
		var mesh := _face(_wall(1, 1), _layout([Rect2i(256, 256, 256, 256)]))
		var uvs := _apply(
				mesh, HotspotMapping.Option.MIRROR_U, Transform3D.IDENTITY, attempt)
		seen[roundi(uvs[0].x * 4)] = true
		assert_float(uvs[0].x + uvs[3].x).is_equal_approx(0.75, 0.001)
		assert_float(uvs[0].y).is_equal_approx(0.5, 0.001)
	assert_array(seen.keys()).contains_exactly_in_any_order([1, 2])


func test_faces_without_a_layout_or_an_area_are_left_alone() -> void:
	for corners: Array[Vector3] in [_wall(1, 1), _wall(1, 0.0)]:
		var layout: GoBuildHotspotLayout = _layout([Rect2i(0, 0, 256, 256)])
		var mesh := CubeGenerator.generate(1, 1, 1)
		if corners[1].y == 0.0:
			mesh.vertices.fill(Vector3.ZERO)
			var material := StandardMaterial3D.new()
			material.set_meta(HotspotMapping.LAYOUT_META, layout)
			mesh.material_slots = [material]
		var before: Array[Vector2] = mesh.faces[0].uvs.duplicate()
		_apply(mesh)
		assert_array(mesh.faces[0].uvs).is_equal(before)

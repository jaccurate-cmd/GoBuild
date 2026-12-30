## Tests for displaced faces: [GoBuildDisplacement], [GoBuildDisplacedFaces],
## [DisplaceOperation] and [SculptOperation].
@tool
extends GdUnitTestSuite

const _INIT_SCRIPT := preload("res://addons/go_build/go_build_init.gd")
const TOP := Vector3.UP


## A cube of 2 m around the origin.
func _cube() -> GoBuildMesh:
	var mesh: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	mesh.rebuild_edges()
	return mesh


func _facing(mesh: GoBuildMesh, way: Vector3) -> Array[int]:
	var result: Array[int] = []
	for fi: int in mesh.faces.size():
		if mesh.compute_face_normal(mesh.faces[fi]).dot(way) > 0.9:
			result.append(fi)
	return result


func _dab(
		center: Vector3, radius: float,
		mode := SculptOperation.Mode.RAISE) -> SculptOperation.Dab:
	var dab := SculptOperation.Dab.new()
	dab.center = center
	dab.radius = radius
	dab.mode = mode
	dab.strength = 1.0
	return dab


## A cube with a hill on its top.
func _hill(level: int = 3) -> GoBuildMesh:
	var mesh: GoBuildMesh = _cube()
	DisplaceOperation.set_level(mesh, _facing(mesh, TOP), level)
	for _i: int in 5:
		SculptOperation.apply(mesh, _dab(Vector3(0.1, 1.0, 0.0), 0.8))
	return mesh


## How high the surface that is drawn is at each place of a raster.
func _heights(mesh: GoBuildMesh, by := Transform3D.IDENTITY) -> Array[float]:
	var shape := TriangleMesh.new()
	var all := PackedVector3Array()
	for fi: int in mesh.faces.size():
		all.append_array(by * mesh.face_corners(fi))
	shape.create_from_faces(all)
	var result: Array[float] = []
	for x: int in range(-4, 5):
		for z: int in range(-4, 5):
			var hit: Dictionary = shape.intersect_ray(
					Vector3(x * 0.21 + 0.013, 9.0, z * 0.21 + 0.017), Vector3.DOWN)
			result.append(hit["position"].y if not hit.is_empty() else -INF)
	return result


func _assert_same(a: Array[float], b: Array[float], allowed: float, what: String = "") -> void:
	var worst: float = 0.0
	for i: int in a.size():
		worst = maxf(worst, absf(a[i] - b[i])) if is_finite(a[i]) and is_finite(b[i]) else INF
	assert_float(worst).override_failure_message(
			"%s: off by %f, allowed %f" % [what, worst, allowed]).is_less_equal(allowed)


## Whether each edge of the triangles that are drawn is there once in both directions.
func _is_closed(mesh: GoBuildMesh) -> bool:
	var count: Dictionary = {}
	for fi: int in mesh.faces.size():
		var all: PackedVector3Array = mesh.face_corners(fi)
		for i: int in range(0, all.size(), 3):
			for k: int in 3:
				var a: Vector3 = all[i + k].snappedf(0.0001)
				var b: Vector3 = all[i + (k + 1) % 3].snappedf(0.0001)
				count[[a, b]] = count.get([a, b], 0) + 1
				count[[b, a]] = count.get([b, a], 0) - 1
	return count.values().all(func(left: int) -> bool: return left == 0)


# ---------------------------------------------------------------------------
# The grid
# ---------------------------------------------------------------------------

func test_grid_has_every_point_once() -> void:
	for sides: int in [3, 4, 5]:
		for level: int in range(1, 6):
			var corners: Array = []
			for i: int in sides:
				corners.append(Vector3.RIGHT.rotated(Vector3.UP, TAU * i / sides))
			var points: Array = GoBuildDisplacement.spread(corners, level)
			assert_int(points.size()).is_equal(GoBuildDisplacement.count_points(sides, level))
			var places: Dictionary = {}
			for point: Vector3 in points:
				places[point.snappedf(0.0001)] = true
			assert_int(places.size()).is_equal(points.size())
			var used: Dictionary = {}
			for index: int in GoBuildDisplacement.triangles(sides, level):
				used[index] = true
			assert_int(used.size()).is_equal(points.size())


func test_borders_run_along_the_sides() -> void:
	var corners: Array = [Vector3.ZERO, Vector3(2, 0, 0), Vector3(3, 2, 0), Vector3(0, 1, 0)]
	var points: Array = GoBuildDisplacement.spread(corners, 3)
	var borders: Array[PackedInt32Array] = GoBuildDisplacement.borders(4, 3)
	for side: int in 4:
		assert_int(borders[side].size()).is_equal(9)
		for i: int in 9:
			assert_vector(points[borders[side][i]]).is_equal_approx(
					(corners[side] as Vector3).lerp(corners[(side + 1) % 4], i / 8.0),
					Vector3.ONE * 1e-5)


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func test_flat_grid_looks_like_the_face() -> void:
	var mesh: GoBuildMesh = _cube()
	var before: ArrayMesh = mesh.bake()
	DisplaceOperation.set_level(mesh, _facing(mesh, TOP), 2)
	var after: ArrayMesh = mesh.bake()
	assert_vector(after.get_aabb().size).is_equal(before.get_aabb().size)
	assert_int(after.surface_get_array_len(0)).is_equal(5 * 6 + 16 * 6)
	var arrays: Array = after.surface_get_arrays(0)
	var ups: int = 0
	for i: int in arrays[Mesh.ARRAY_VERTEX].size():
		if arrays[Mesh.ARRAY_NORMAL][i].dot(TOP) > 0.999:
			ups += 1
			assert_float(arrays[Mesh.ARRAY_VERTEX][i].y).is_equal_approx(1.0, 1e-5)
	assert_int(ups).is_equal(96)
	assert_bool(_is_closed(mesh)).is_false()   # Points on edges that the sides do not have.


func test_hill_stays_on_the_edges_beside_flat_faces() -> void:
	var mesh: GoBuildMesh = _hill()
	var top: GoBuildDisplacedFaces.Surface = \
			mesh.get_displaced().surface(_facing(mesh, TOP)[0])
	assert_float(top.bounds.end.y).is_greater(1.2)
	for point: Vector3 in top.points:
		if maxf(absf(point.x), absf(point.z)) > 0.9999:
			assert_float(point.y).is_equal_approx(1.0, 1e-5)
	assert_bool(mesh.get_bounds().is_equal_approx(mesh.bake().get_aabb())).is_true()


func test_seams_are_closed_at_different_levels() -> void:
	var mesh: GoBuildMesh = _cube()
	for fi: int in mesh.faces.size():
		DisplaceOperation.set_level(mesh, [fi] as Array[int], 3)
	for at: Vector3 in [Vector3(1, 1, 1), Vector3(1, 1, 0), Vector3(-1, -1, 0.3)]:
		for _i: int in 4:
			SculptOperation.apply(mesh, _dab(at, 0.9))
	assert_bool(_is_closed(mesh)).is_true()
	# The points of the finer ones lie on the lines of the coarser ones.
	for fi: int in mesh.faces.size():
		DisplaceOperation.set_level(mesh, [fi] as Array[int], 2 + fi % 3)
	var displaced: GoBuildDisplacedFaces = mesh.get_displaced()
	for edge: GoBuildEdge in mesh.edges:
		var lines: Array = []
		for fi: int in edge.face_indices:
			var of: GoBuildDisplacedFaces.Surface = displaced.surface(fi)
			var side: int = mesh.edges_of_face(fi).find(mesh.edges.find(edge))
			var line := PackedVector3Array()
			for index: int in GoBuildDisplacement.borders(of.sides, of.level)[side]:
				line.append(of.points[index])
			if mesh.faces[fi].vertex_indices[side] != edge.vertex_a:
				line.reverse()
			lines.append(line)
		lines.sort_custom(func(a: PackedVector3Array, b: PackedVector3Array) -> bool:
				return a.size() < b.size())
		var stride: int = (lines[1].size() - 1) / (lines[0].size() - 1)
		for i: int in lines[1].size():
			var part: int = mini(i / stride, lines[0].size() - 2)
			assert_vector(lines[1][i]).is_equal_approx(lines[0][part].lerp(
					lines[0][part + 1], float(i - part * stride) / stride), Vector3.ONE * 1e-4)


func test_joined_faces_are_shaded_as_one() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(2.0, 2.0, 2, 1)
	mesh.rebuild_edges()
	DisplaceOperation.set_level(mesh, _facing(mesh, TOP), 3)
	SculptOperation.apply(mesh, _dab(Vector3(0.05, 0.0, 0.1), 0.6))
	var normal_at: Dictionary = {}
	var displaced: GoBuildDisplacedFaces = mesh.get_displaced()
	for fi: int in displaced.indices():
		var of: GoBuildDisplacedFaces.Surface = displaced.surface(fi)
		for i: int in of.points.size():
			var place: Vector3 = of.points[i].snappedf(0.0001)
			if normal_at.has(place):
				assert_vector(of.normals[i]).is_equal_approx(normal_at[place], Vector3.ONE * 1e-4)
			normal_at[place] = of.normals[i]


func test_partial_update_gives_the_same_as_a_new_one() -> void:
	var mesh: GoBuildMesh = PlaneGenerator.generate(4.0, 4.0, 4, 4)
	mesh.rebuild_edges()
	DisplaceOperation.set_level(mesh, _facing(mesh, TOP), 3)
	mesh.get_displaced()
	for i: int in 6:
		SculptOperation.apply(mesh, _dab(Vector3(i * 0.3 - 1.0, 0.0, 0.2), 0.7))
		if i == 3:
			DisplaceOperation.set_level(mesh, [7] as Array[int], 0)
		var kept: GoBuildDisplacedFaces = mesh.get_displaced()
		var anew := GoBuildDisplacedFaces.new()
		anew.update(mesh)
		for fi: int in anew.indices():
			assert_bool(kept.surface(fi).points == anew.surface(fi).points).is_true()
			assert_bool(kept.surface(fi).normals == anew.surface(fi).normals).is_true()


func test_drag_buffers_have_the_order_of_the_bake() -> void:
	var mesh: GoBuildMesh = _hill()
	var baked: PackedVector3Array = mesh.bake().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_array(mesh.build_vertex_position_buffers()[0]).is_equal(baked.to_byte_array())


func test_colors_are_spread() -> void:
	var mesh: GoBuildMesh = _cube()
	for vi: int in mesh.vertices.size():
		mesh.vertex_colors[vi] = Color.RED if mesh.vertices[vi].x > 0.0 else Color.BLUE
	DisplaceOperation.set_level(mesh, _facing(mesh, TOP), 2)
	var arrays: Array = mesh.bake().surface_get_arrays(0)
	for i: int in arrays[Mesh.ARRAY_VERTEX].size():
		var part: float = (arrays[Mesh.ARRAY_VERTEX][i].x + 1.0) * 0.5
		assert_float(arrays[Mesh.ARRAY_COLOR][i].r).is_equal_approx(part, 0.01)


# ---------------------------------------------------------------------------
# Keeping the shape
# ---------------------------------------------------------------------------

func test_level_change_keeps_the_shape() -> void:
	var mesh: GoBuildMesh = _hill(3)
	var before: Array[float] = _heights(mesh)
	DisplaceOperation.set_level(mesh, _facing(mesh, TOP), 5)
	_assert_same(before, _heights(mesh), 0.04, "finer")
	DisplaceOperation.set_level(mesh, _facing(mesh, TOP), 3)
	_assert_same(before, _heights(mesh), 0.001, "back")
	DisplaceOperation.flatten(mesh, _facing(mesh, TOP))
	assert_float(mesh.get_bounds().end.y).is_equal_approx(1.0, 1e-5)
	DisplaceOperation.set_level(mesh, _facing(mesh, TOP), 0)
	assert_array(mesh.get_displaced().indices()).is_empty()


func test_hollow_faces_are_left_out() -> void:
	var mesh := GoBuildMesh.new()
	var face := GoBuildFace.new()
	for corner: Vector3 in [Vector3.ZERO, Vector3(2, 0, 0), Vector3(2, 1, 0), Vector3(1, 1, 0),
			Vector3(1, 2, 0), Vector3(0, 2, 0)]:
		face.vertex_indices.append(mesh.vertices.size())
		face.uvs.append(Vector2.ZERO)
		mesh.vertices.append(corner)
	mesh.faces.append(face)
	mesh.rebuild_edges()
	assert_array(DisplaceOperation.usable(mesh, [0] as Array[int])).is_empty()
	DisplaceOperation.set_level(mesh, [0] as Array[int], 3)
	assert_int(face.displacement_level).is_equal(0)


func test_mesh_edits_keep_the_shape() -> void:
	var edits: Dictionary = {
		"loop cut": func(mesh: GoBuildMesh) -> void:
				var top: GoBuildFace = mesh.faces[_facing(mesh, TOP)[0]]
				LoopCutOperation.apply(mesh, [mesh.find_edge(
						top.vertex_indices[0], top.vertex_indices[1])] as Array[int]),
		"slice": func(mesh: GoBuildMesh) -> void:
				QuadSliceOperation.apply(mesh, _facing(mesh, TOP), Vector2i(3, 2)),
		"subdivide": func(mesh: GoBuildMesh) -> void:
				SubdivideOperation.apply(mesh, _facing(mesh, TOP)),
		"triangulate": func(mesh: GoBuildMesh) -> void:
				TriangulateOperation.apply(mesh, _facing(mesh, TOP)),
		"flip twice": func(mesh: GoBuildMesh) -> void:
				var all: Array[int] = []
				all.assign(range(mesh.faces.size()))
				FlipNormalsOperation.apply(mesh, all)
				FlipNormalsOperation.apply(mesh, all),
		"clip": func(mesh: GoBuildMesh) -> void:
				ClipOperation.apply(mesh, Plane(Vector3(1, 0, 0.3).normalized(), 0.1)),
		"cut": func(mesh: GoBuildMesh) -> void:
				var top: GoBuildFace = mesh.faces[_facing(mesh, TOP)[0]]
				ConnectOperation.connect_vertices(mesh, [top.vertex_indices[0], top.vertex_indices[2]]
						as Array[int]),
		"inset": func(mesh: GoBuildMesh) -> void:
				InsetOperation.apply(mesh, _facing(mesh, TOP), 0.3),
		"vertex on an edge": func(mesh: GoBuildMesh) -> void:
				var edge: GoBuildEdge = mesh.edges[mesh.edges_of_face(_facing(mesh, TOP)[0])[1]]
				CutOperation.insert_vertex(
						mesh, edge.vertex_a, edge.vertex_b, edge.face_indices, 0.3),
		"copy": func(mesh: GoBuildMesh) -> void: mesh.restore_snapshot(mesh.copy().take_snapshot()),
	}
	for title: String in edits:
		var mesh: GoBuildMesh = _hill(4)
		var before: Array[float] = _heights(mesh)
		edits[title].call(mesh)
		mesh.rebuild_edges()
		assert_bool(mesh.get_displaced().indices().is_empty()).is_false()
		var after: Array[float] = _heights(mesh)
		for i: int in after.size():
			if after[i] < 0.5:   # Clipped away.
				after[i] = before[i]
		_assert_same(before, after, 0.05, title)


func test_hole_through_a_hill() -> void:
	var mesh: GoBuildMesh = _hill(4)
	BooleanOperation.apply(mesh, CubeGenerator.generate(0.5, 4.0, 0.5), Transform3D(),
			BooleanOperation.Mode.SUBTRACT)
	assert_int(mesh.get_displaced().indices().size()).is_greater(1)
	for fi: int in mesh.get_displaced().indices():
		assert_vector(mesh.compute_face_normal(mesh.faces[fi])).is_equal_approx(
				TOP, Vector3.ONE * 1e-4)
	assert_float(mesh.get_bounds().end.y).is_greater(1.1)
	assert_float(_heights(mesh)[40]).is_equal(-INF)


func test_slice_and_merge_come_back() -> void:
	var mesh: GoBuildMesh = _hill(4)
	var before: Array[float] = _heights(mesh)
	QuadSliceOperation.apply(mesh, _facing(mesh, TOP), Vector2i(2, 2))
	assert_int(mesh.get_displaced().indices().size()).is_equal(4)
	MergeFacesOperation.apply(mesh, _facing(mesh, TOP))
	assert_int(_facing(mesh, TOP).size()).is_equal(1)
	_assert_same(before, _heights(mesh), 0.06)


func test_new_sides_are_flat() -> void:
	var mesh: GoBuildMesh = _hill()
	ExtrudeOperation.apply(mesh, _facing(mesh, TOP), 1.0)
	assert_int(mesh.get_displaced().indices().size()).is_equal(1)
	assert_float(mesh.get_bounds().end.y).is_greater(2.2)


func test_moving_turning_and_mirroring() -> void:
	for by: Transform3D in [
			Transform3D(Basis(Vector3(1, 2, 3).normalized(), 1.1), Vector3(3, 4, 5)),
			Transform3D(Basis.from_scale(Vector3(2, 3, 0.5)), Vector3.ZERO),
			Transform3D(Basis.from_scale(Vector3(-1, 1, 1)), Vector3(1, 0, 0))]:
		var mesh: GoBuildMesh = _hill()
		var before: Array[float] = _heights(mesh)
		TransformOperation.apply(mesh, by)
		_assert_same(before, _heights(mesh, by.affine_inverse()), 0.001, str(by))


func test_turned_face_takes_its_shape_along() -> void:
	var mesh: GoBuildMesh = _hill()
	var before: Array[float] = _heights(mesh)
	var turn := Transform3D(Basis(Vector3.RIGHT, 0.7), Vector3(0, 2, 1))
	for vi: int in mesh.vertices.size():
		mesh.vertices[vi] = turn * mesh.vertices[vi]
	_assert_same(before, _heights(mesh, turn.affine_inverse()), 0.001)


func test_merged_meshes_keep_both_shapes() -> void:
	var mesh: GoBuildMesh = _hill()
	var before: Array[float] = _heights(mesh)
	var other: GoBuildMesh = _hill()
	MergeMeshesOperation.apply(mesh, other, Transform3D(Basis(), Vector3(5, 0, 0)))
	assert_int(mesh.get_displaced().indices().size()).is_equal(2)
	_assert_same(before, _heights(mesh), 0.001, "own")
	_assert_same(before, _heights(mesh, Transform3D(Basis(), Vector3(-5, 0, 0))), 0.001, "other")


func test_snapshot_and_file_keep_the_shape() -> void:
	var mesh: GoBuildMesh = _hill()
	var before: Array[float] = _heights(mesh)
	var snapshot: Dictionary = mesh.take_snapshot()
	SculptOperation.apply(mesh, _dab(Vector3(0, 1, 0), 0.9))
	mesh.restore_snapshot(snapshot)
	_assert_same(before, _heights(mesh), 0.0, "snapshot")
	var path: String = "user://displace_test.tres"
	assert_int(ResourceSaver.save(mesh, path)).is_equal(OK)
	var loaded: GoBuildMesh = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	DirAccess.remove_absolute(path)
	# Drawn before anything called rebuild_edges, as when a scene is opened.
	assert_int(loaded.bake().get_surface_count()).is_equal(mesh.bake().get_surface_count())
	_assert_same(before, _heights(loaded), 0.0001, "file")


# ---------------------------------------------------------------------------
# Real faces
# ---------------------------------------------------------------------------

func test_real_faces_look_the_same_and_are_closed() -> void:
	var mesh: GoBuildMesh = _hill()
	DisplaceOperation.set_level(mesh, _facing(mesh, Vector3.RIGHT), 2)
	SculptOperation.apply(mesh, _dab(Vector3(1, 1, 0), 0.7))
	var before: Array[float] = _heights(mesh)
	var added: Array[int] = DisplaceOperation.make_real(mesh)
	assert_int(added.size()).is_equal(64 + 16)
	assert_array(mesh.get_displaced().indices()).is_empty()
	assert_bool(mesh.edges.all(func(edge: GoBuildEdge) -> bool:
			return edge.face_indices.size() == 2)).is_true()
	_assert_same(before, _heights(mesh), 0.04)


# ---------------------------------------------------------------------------
# Picking
# ---------------------------------------------------------------------------

func test_picking_hits_the_hill() -> void:
	var mesh: GoBuildMesh = _hill(4)
	var top: int = _facing(mesh, TOP)[0]
	var displaced: GoBuildDisplacedFaces = mesh.get_displaced()
	var height: float = displaced.surface(top).bounds.end.y
	# Level with the hill, above the cube.
	var from := Vector3(5, lerpf(1.0, height, 0.6), 0.03)
	assert_float(displaced.cast(top, from, Vector3.LEFT, true)).is_greater(4.0)
	assert_float(displaced.cast(top, from + Vector3.UP, Vector3.LEFT, true)).is_equal(-1.0)
	# From below, only when faces that are turned away count.
	var below := Vector3(0.05, 0.0, 0.05)
	assert_float(displaced.cast(top, below, Vector3.UP, true)).is_equal(-1.0)
	assert_float(displaced.cast(top, below, Vector3.UP, false)).is_greater(1.0)


# ---------------------------------------------------------------------------
# Sculpting
# ---------------------------------------------------------------------------

func test_lower_undoes_raise() -> void:
	var mesh: GoBuildMesh = _cube()
	DisplaceOperation.set_level(mesh, _facing(mesh, TOP), 3)
	var dab: SculptOperation.Dab = _dab(Vector3(0, 1, 0), 0.5)
	dab.direction = Vector3.UP
	assert_bool(SculptOperation.apply(mesh, dab)).is_true()
	assert_float(mesh.get_bounds().end.y).is_equal_approx(1.05, 1e-4)
	dab.mode = SculptOperation.Mode.LOWER
	SculptOperation.apply(mesh, dab)
	assert_float(mesh.get_bounds().end.y).is_equal_approx(1.0, 0.01)


func test_smooth_and_flatten_lower_the_hill() -> void:
	for mode: SculptOperation.Mode in [SculptOperation.Mode.SMOOTH,
			SculptOperation.Mode.FLATTEN, SculptOperation.Mode.SCRAPE]:
		var mesh: GoBuildMesh = _hill()
		var before: float = mesh.get_bounds().end.y
		var dab: SculptOperation.Dab = _dab(Vector3(0.1, before, 0), 2.0, mode)
		dab.plane = Plane(Vector3.UP, 1.0)
		for _i: int in 5:
			SculptOperation.apply(mesh, dab)
		assert_float(mesh.get_bounds().end.y).is_less(before - 0.05)
	var hill: GoBuildMesh = _hill()
	var fill: SculptOperation.Dab = _dab(Vector3(0.1, 1, 0), 2.0, SculptOperation.Mode.FILL)
	fill.plane = Plane(Vector3.UP, 1.0)
	assert_bool(SculptOperation.apply(hill, fill)).is_false()


func test_brush_keeps_to_its_limits() -> void:
	var mesh: GoBuildMesh = _cube()
	var all: Array[int] = []
	all.assign(range(6))
	DisplaceOperation.set_level(mesh, all, 2)
	var dab: SculptOperation.Dab = _dab(Vector3(1, 1, 0), 0.8)
	var top: int = _facing(mesh, TOP)[0]
	dab.limit = {top: true}
	SculptOperation.apply(mesh, dab)
	for fi: int in 6:
		assert_bool(mesh.faces[fi].displacement_offsets.is_empty()).is_equal(fi != top)
	dab.limit = {}
	dab.facing = Vector3.RIGHT
	SculptOperation.apply(mesh, dab)
	for fi: int in 6:
		assert_bool(mesh.faces[fi].displacement_offsets.is_empty()).is_equal(
				fi != top and fi != _facing(mesh, Vector3.RIGHT)[0])
	# Nothing to change on a mesh without displaced faces.
	assert_bool(SculptOperation.apply(_cube(), _dab(Vector3(0, 1, 0), 1.0))).is_false()

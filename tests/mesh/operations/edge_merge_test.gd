## Edge merge operation tests — GdUnit4
##
## Tests for [EdgeMergeOperation] covering:
##   weld_topology   — split-vertex input becomes one welded manifold surface,
##                     duplicate faces removed, report contents, already-welded
##                     input left alone.
##   merge_edges     — endpoint pairing in both directions, midpoint placement,
##                     guards against merging edges that share a vertex or face.
##   merge_collinear — straight runs joined, corners and triangles preserved.
##
## Test mesh conventions:
##   _make_split_quads() — two quads that occupy adjacent positions but share no
##                         vertex indices, i.e. what an importer produces.
##   _make_two_quads()   — the same pair already welded on edge v1-v2.
##   _make_gapped_quads() — two quads with a gap, for merging facing edges.
##   _make_ngon_with_collinear_vertex() — a rectangle with one redundant vertex.
##   _make_strip()       — two quads sharing a cross edge, so no vertex on the
##                         straight runs is free to be merged away.
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _MERGE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/edge_merge_operation.gd")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Append a quad spanning four corners with a full UV set.
func _add_quad(mesh: GoBuildMesh, corners: Array) -> void:
	var face := GoBuildFace.new()
	var vis: Array[int] = []
	for corner: Vector3 in corners:
		vis.append(mesh.vertices.size())
		mesh.vertices.append(corner)
	face.vertex_indices = vis
	face.uvs = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	mesh.faces.append(face)


## Two quads sitting edge to edge but authored as separate islands: 8 vertices
## where a welded version would have 6.  This is what MeshImport produces.
func _make_split_quads() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	_add_quad(mesh, [
		Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 0, 0),
	])
	_add_quad(mesh, [
		Vector3(0, 0, 1), Vector3(0, 0, 2), Vector3(1, 0, 2), Vector3(1, 0, 1),
	])
	mesh.rebuild_edges()
	return mesh


## Two adjacent quads already sharing interior edge v1-v2.
func _make_two_quads() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		Vector3(0, 0, 0), Vector3(0, 0, 1),
		Vector3(1, 0, 1), Vector3(1, 0, 0),
		Vector3(0, 0, 2), Vector3(1, 0, 2),
	]
	var f0 := GoBuildFace.new()
	f0.vertex_indices = [0, 1, 2, 3]
	f0.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	var f1 := GoBuildFace.new()
	f1.vertex_indices = [1, 4, 5, 2]
	f1.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	mesh.faces.append(f0)
	mesh.faces.append(f1)
	mesh.rebuild_edges()
	return mesh


## Two separate quads with a gap between them, so their facing edges can be
## merged to close the seam.  Face 0 spans z 0..1, face 1 spans z 2..3.
func _make_gapped_quads() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 0, 0),
		Vector3(0, 0, 2), Vector3(0, 0, 3), Vector3(1, 0, 3), Vector3(1, 0, 2),
	]
	var f0 := GoBuildFace.new()
	f0.vertex_indices = [0, 1, 2, 3]
	f0.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	var f1 := GoBuildFace.new()
	f1.vertex_indices = [4, 5, 6, 7]
	f1.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	mesh.faces.append(f0)
	mesh.faces.append(f1)
	mesh.rebuild_edges()
	return mesh


## A rectangle carrying one redundant vertex part-way along its left side:
## v1 sits exactly between v0 and v2, so edges v0-v1 and v1-v2 are collinear and
## v1 has a valence of two.  This is the shape a subdivision or a dissolve
## leaves behind, and the one merge_collinear exists to tidy up.
func _make_ngon_with_collinear_vertex() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, 2),
		Vector3(2, 0, 2), Vector3(2, 0, 0),
	]
	var f := GoBuildFace.new()
	f.vertex_indices = [0, 1, 2, 3, 4]
	f.uvs = [
		Vector2(0, 0), Vector2(0, 0.5), Vector2(0, 1),
		Vector2(1, 1), Vector2(1, 0),
	]
	mesh.faces.append(f)
	mesh.rebuild_edges()
	return mesh


## Two quads in a row along X sharing the cross edge v2-v3, so every vertex on
## the straight top and bottom runs still carries a crossing edge.
func _make_strip() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	for i: int in 3:
		mesh.vertices.append(Vector3(float(i), 0, 0))
		mesh.vertices.append(Vector3(float(i), 0, 1))
	for i: int in 2:
		var f := GoBuildFace.new()
		f.vertex_indices = [i * 2, i * 2 + 1, i * 2 + 3, i * 2 + 2]
		f.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
		mesh.faces.append(f)
	mesh.rebuild_edges()
	return mesh


# ---------------------------------------------------------------------------
# weld_topology
# ---------------------------------------------------------------------------

func test_weld_topology_collapses_split_vertices() -> void:
	var mesh := _make_split_quads()
	assert_int(mesh.vertices.size()).is_equal(8)
	EdgeMergeOperation.weld_topology(mesh)
	assert_int(mesh.vertices.size()).is_equal(6)


func test_weld_topology_produces_a_shared_interior_edge() -> void:
	var mesh := _make_split_quads()
	EdgeMergeOperation.weld_topology(mesh)
	var ei: int = mesh.find_edge(1, 2)
	assert_int(ei).is_not_equal(-1)
	assert_int(mesh.edges[ei].face_indices.size()).is_equal(2)


func test_weld_topology_makes_the_faces_reachable_across_the_seam() -> void:
	var mesh := _make_split_quads()
	EdgeMergeOperation.weld_topology(mesh)
	var interior: int = -1
	for ei: int in mesh.edges.size():
		if mesh.edges[ei].face_indices.size() == 2:
			interior = ei
	assert_int(interior).is_not_equal(-1)
	assert_int(mesh.face_across_edge(0, interior)).is_equal(1)


func test_weld_topology_keeps_the_mesh_manifold() -> void:
	var mesh := _make_split_quads()
	EdgeMergeOperation.weld_topology(mesh)
	assert_bool(mesh.is_manifold()).is_true()


func test_weld_topology_reports_how_many_vertices_merged() -> void:
	var report: Dictionary = EdgeMergeOperation.weld_topology(_make_split_quads())
	assert_int(report["vertices_before"]).is_equal(8)
	assert_int(report["vertices_after"]).is_equal(6)
	assert_int(report["vertices_merged"]).is_equal(2)


func test_weld_topology_reports_boundary_loop_count() -> void:
	var report: Dictionary = EdgeMergeOperation.weld_topology(_make_split_quads())
	assert_int(report["boundary_loops"]).is_equal(1)


func test_weld_topology_on_a_closed_cube_reports_no_boundary_loops() -> void:
	var report: Dictionary = EdgeMergeOperation.weld_topology(CubeGenerator.generate())
	assert_int(report["boundary_loops"]).is_equal(0)
	assert_bool(report["is_manifold"]).is_true()


func test_weld_topology_leaves_an_already_welded_mesh_alone() -> void:
	var mesh := _make_two_quads()
	var report: Dictionary = EdgeMergeOperation.weld_topology(mesh)
	assert_int(report["vertices_merged"]).is_equal(0)
	assert_int(report["faces_removed"]).is_equal(0)
	assert_int(mesh.faces.size()).is_equal(2)


func test_weld_topology_removes_a_duplicated_face() -> void:
	var mesh := _make_two_quads()
	var dupe := GoBuildFace.new()
	dupe.vertex_indices = [2, 1, 0, 3]
	dupe.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	mesh.faces.append(dupe)
	mesh.rebuild_edges()
	var report: Dictionary = EdgeMergeOperation.weld_topology(mesh)
	assert_int(report["faces_removed"]).is_equal(1)
	assert_int(mesh.faces.size()).is_equal(2)


func test_weld_topology_repairs_a_non_manifold_duplicate() -> void:
	var mesh := _make_two_quads()
	var dupe := GoBuildFace.new()
	dupe.vertex_indices = [0, 1, 2, 3]
	dupe.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	mesh.faces.append(dupe)
	mesh.rebuild_edges()
	assert_bool(mesh.is_manifold()).is_false()
	EdgeMergeOperation.weld_topology(mesh)
	assert_bool(mesh.is_manifold()).is_true()


func test_weld_topology_handles_a_null_mesh() -> void:
	var report: Dictionary = EdgeMergeOperation.weld_topology(null)
	assert_int(report["vertices_merged"]).is_equal(0)


# ---------------------------------------------------------------------------
# merge_edges
# ---------------------------------------------------------------------------

func test_merge_edges_closes_the_seam() -> void:
	var mesh := _make_gapped_quads()
	var ea: int = mesh.find_edge(1, 2)
	var eb: int = mesh.find_edge(4, 7)
	assert_bool(EdgeMergeOperation.merge_edges(mesh, [ea, eb])).is_true()
	assert_int(mesh.vertices.size()).is_equal(6)


func test_merge_edges_moves_endpoints_to_the_midpoint() -> void:
	var mesh := _make_gapped_quads()
	var ea: int = mesh.find_edge(1, 2)
	var eb: int = mesh.find_edge(4, 7)
	EdgeMergeOperation.merge_edges(mesh, [ea, eb])
	var found: bool = false
	for v: Vector3 in mesh.vertices:
		if v.is_equal_approx(Vector3(0, 0, 1.5)):
			found = true
	assert_bool(found).is_true()


func test_merge_edges_can_stay_where_the_second_one_is() -> void:
	for swap: bool in [false, true]:
		var mesh := _make_gapped_quads()
		var edges: Array[int] = [mesh.find_edge(1, 2), mesh.find_edge(4, 7)]
		if swap:
			edges.reverse()
		var last: GoBuildEdge = mesh.edges[edges[1]]
		var places: Array[Vector3] = [mesh.vertices[last.vertex_a], mesh.vertices[last.vertex_b]]
		assert_bool(EdgeMergeOperation.merge_edges(mesh, edges, 1.0)).is_true()
		var shared: Array = mesh.edges.filter(func(edge: GoBuildEdge) -> bool:
				return edge.face_indices.size() == 2)
		assert_int(shared.size()).is_equal(1)
		assert_bool(places.has(mesh.vertices[shared[0].vertex_a])).is_true()
		assert_bool(places.has(mesh.vertices[shared[0].vertex_b])).is_true()


func test_merge_edges_leaves_the_result_manifold() -> void:
	var mesh := _make_gapped_quads()
	EdgeMergeOperation.merge_edges(mesh, [mesh.find_edge(1, 2), mesh.find_edge(4, 7)])
	assert_bool(mesh.is_manifold()).is_true()


func test_merge_edges_joins_the_two_faces_along_one_edge() -> void:
	var mesh := _make_gapped_quads()
	EdgeMergeOperation.merge_edges(mesh, [mesh.find_edge(1, 2), mesh.find_edge(4, 7)])
	var shared: int = 0
	for edge: GoBuildEdge in mesh.edges:
		if edge.face_indices.size() == 2:
			shared += 1
	assert_int(shared).is_equal(1)


func test_merge_edges_pairs_endpoints_regardless_of_selection_order() -> void:
	var mesh := _make_gapped_quads()
	EdgeMergeOperation.merge_edges(mesh, [mesh.find_edge(4, 7), mesh.find_edge(1, 2)])
	assert_int(mesh.vertices.size()).is_equal(6)
	assert_bool(mesh.is_manifold()).is_true()


func test_merge_edges_rejects_a_single_edge() -> void:
	var mesh := _make_gapped_quads()
	assert_bool(EdgeMergeOperation.merge_edges(mesh, [mesh.find_edge(1, 2)])).is_false()
	assert_int(mesh.vertices.size()).is_equal(8)


func test_merge_edges_rejects_three_edges() -> void:
	var mesh := _make_gapped_quads()
	var picks: Array[int] = [
		mesh.find_edge(1, 2), mesh.find_edge(4, 7), mesh.find_edge(0, 1),
	]
	assert_bool(EdgeMergeOperation.merge_edges(mesh, picks)).is_false()


func test_merge_edges_joins_the_other_ends_of_edges_that_share_a_corner() -> void:
	# [vertex to drop, vertex to use instead, ends of the second edge afterwards]
	for case: Array in [[4, 1, 1, 6], [7, 2, 2, 4]]:
		var mesh := _make_gapped_quads()
		var corner: Vector3 = mesh.vertices[case[1]]
		WeldOperation.apply_remap_and_clean(mesh, {case[0]: case[1]})
		var picks: Array[int] = [mesh.find_edge(1, 2), mesh.find_edge(case[2], case[3])]
		assert_bool(EdgeMergeOperation.merge_edges(mesh, picks)).is_true()
		assert_int(mesh.vertices.size()).is_equal(6)
		assert_int(mesh.faces.size()).is_equal(2)
		assert_bool(mesh.vertices.has(corner)).is_true()
		assert_bool(mesh.is_manifold()).is_true()


func test_merge_edges_joins_every_touching_pair_and_leaves_the_rest() -> void:
	# Four unit quads in a row, each with its own corners.
	var mesh := GoBuildMesh.new()
	for i: int in 4:
		mesh.vertices.append_array([Vector3(i, 0, 0), Vector3(i, 0, 1),
				Vector3(i + 1, 0, 1), Vector3(i + 1, 0, 0)] as Array[Vector3])
		var face := GoBuildFace.new()
		face.vertex_indices = [i * 4, i * 4 + 1, i * 4 + 2, i * 4 + 3]
		face.uvs = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
		mesh.faces.append(face)
	mesh.rebuild_edges()
	# Both sides of the first two seams, one side of the third, and an outer edge.
	var picks: Array[int] = [mesh.find_edge(2, 3), mesh.find_edge(4, 5),
			mesh.find_edge(6, 7), mesh.find_edge(8, 9),
			mesh.find_edge(10, 11), mesh.find_edge(0, 1)]
	assert_bool(EdgeMergeOperation.merge_edges(mesh, picks)).is_true()
	assert_int(mesh.vertices.size()).is_equal(12)
	assert_int(mesh.faces.size()).is_equal(4)
	assert_int(mesh.find_unjoined_edges().size()).is_equal(2)
	assert_bool(mesh.is_manifold()).is_true()


func test_snapping_moves_only_the_first_edge_and_does_not_join() -> void:
	for reverse: bool in [false, true]:
		var mesh := _make_gapped_quads()
		var from: int = mesh.find_edge(4, 7)
		var to: int = mesh.find_edge(1, 2)
		if reverse:
			var edge: GoBuildEdge = mesh.edges[from]
			var end: int = edge.vertex_a
			edge.vertex_a = edge.vertex_b
			edge.vertex_b = end
		var old: Array[Vector3] = mesh.vertices.duplicate()
		var targets: Dictionary = EdgeMergeOperation.snap_targets(mesh, from, to)
		assert_array(targets.keys()).contains_exactly_in_any_order([4, 7])
		for vi: int in targets:
			# Each end goes to the closer end of the other edge.
			var other: int = 1 if old[vi].distance_to(old[1]) < old[vi].distance_to(old[2]) else 2
			assert_vector(targets[vi]).is_equal(old[other])
			mesh.vertices[vi] = targets[vi]
		mesh.rebuild_edges()
		assert_int(mesh.vertices.size()).is_equal(8)
		assert_int(mesh.find_unjoined_edges().size()).is_equal(2)
		# There already.
		assert_dict(EdgeMergeOperation.snap_targets(mesh, from, to)).is_empty()
		assert_bool(EdgeMergeOperation.merge_edges(mesh, [from, to])).is_true()
		assert_int(mesh.vertices.size()).is_equal(6)


func test_snapping_edges_that_share_a_corner_moves_the_other_end() -> void:
	var mesh := _make_gapped_quads()
	WeldOperation.apply_remap_and_clean(mesh, {4: 1})
	var targets: Dictionary = EdgeMergeOperation.snap_targets(
			mesh, mesh.find_edge(1, 2), mesh.find_edge(1, 6))
	assert_dict(targets).is_equal({2: mesh.vertices[6]})


func test_snapping_does_not_collapse_a_face() -> void:
	var mesh := _make_gapped_quads()
	# Opposite sides, and sides that share a corner.
	for to: int in [mesh.find_edge(2, 3), mesh.find_edge(1, 2)]:
		assert_dict(EdgeMergeOperation.snap_targets(mesh, mesh.find_edge(0, 1), to)).is_empty()


func test_merge_edges_rejects_edges_of_the_same_face() -> void:
	var mesh := _make_gapped_quads()
	var picks: Array[int] = [mesh.find_edge(0, 1), mesh.find_edge(2, 3)]
	assert_bool(EdgeMergeOperation.merge_edges(mesh, picks)).is_false()


func test_merge_edges_ignores_out_of_range_indices() -> void:
	var mesh := _make_gapped_quads()
	assert_bool(EdgeMergeOperation.merge_edges(mesh, [999, -4])).is_false()


func test_merge_edges_handles_a_null_mesh() -> void:
	assert_bool(EdgeMergeOperation.merge_edges(null, [0, 1])).is_false()


# ---------------------------------------------------------------------------
# merge_collinear
# ---------------------------------------------------------------------------

func test_merge_collinear_removes_the_redundant_vertex() -> void:
	var mesh := _make_ngon_with_collinear_vertex()
	var target: int = mesh.find_edge(0, 1)
	assert_int(EdgeMergeOperation.merge_collinear(mesh, [target])).is_equal(1)


func test_merge_collinear_shortens_the_vertex_list() -> void:
	var mesh := _make_ngon_with_collinear_vertex()
	EdgeMergeOperation.merge_collinear(mesh, [mesh.find_edge(0, 1)])
	assert_int(mesh.vertices.size()).is_equal(4)


func test_merge_collinear_joins_the_two_edges_into_one() -> void:
	var mesh := _make_ngon_with_collinear_vertex()
	EdgeMergeOperation.merge_collinear(mesh, [mesh.find_edge(0, 1)])
	assert_int(mesh.edges.size()).is_equal(4)


func test_merge_collinear_is_reachable_from_either_end_of_the_run() -> void:
	var mesh := _make_ngon_with_collinear_vertex()
	assert_int(EdgeMergeOperation.merge_collinear(mesh, [mesh.find_edge(1, 2)])).is_equal(1)


func test_merge_collinear_keeps_uvs_parallel_to_vertices() -> void:
	var mesh := _make_ngon_with_collinear_vertex()
	EdgeMergeOperation.merge_collinear(mesh, [mesh.find_edge(0, 1)])
	for face: GoBuildFace in mesh.faces:
		assert_int(face.uvs.size()).is_equal(face.vertex_indices.size())


func test_merge_collinear_keeps_a_real_corner() -> void:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		Vector3(0, 0, 0), Vector3(0, 0, 2), Vector3(2, 0, 2), Vector3(2, 0, 0),
	]
	var f := GoBuildFace.new()
	f.vertex_indices = [0, 1, 2, 3]
	f.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	mesh.faces.append(f)
	mesh.rebuild_edges()
	assert_int(EdgeMergeOperation.merge_collinear(mesh, [mesh.find_edge(0, 1)])).is_equal(0)
	assert_int(mesh.vertices.size()).is_equal(4)


## A triangle has no vertex to spare: removing one would leave a two-corner
## face, so the guard must refuse even though the run really is straight.
func test_merge_collinear_will_not_destroy_a_triangle() -> void:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, 2)]
	var f := GoBuildFace.new()
	f.vertex_indices = [0, 1, 2]
	f.uvs = [Vector2(0, 0), Vector2(0, 0.5), Vector2(0, 1)]
	mesh.faces.append(f)
	mesh.rebuild_edges()
	assert_int(EdgeMergeOperation.merge_collinear(mesh, [mesh.find_edge(0, 1)])).is_equal(0)


func test_merge_collinear_skips_a_junction_with_a_crossing_edge() -> void:
	var mesh := _make_strip()
	assert_int(EdgeMergeOperation.merge_collinear(mesh, [mesh.find_edge(1, 3)])).is_equal(0)


func test_merge_collinear_tightening_the_tolerance_still_accepts_a_straight_run() -> void:
	var mesh := _make_ngon_with_collinear_vertex()
	assert_int(EdgeMergeOperation.merge_collinear(mesh, [mesh.find_edge(0, 1)], 0.0)).is_equal(1)


func test_merge_collinear_returns_zero_for_an_empty_selection() -> void:
	assert_int(EdgeMergeOperation.merge_collinear(_make_strip(), [])).is_equal(0)


func test_merge_collinear_handles_a_null_mesh() -> void:
	assert_int(EdgeMergeOperation.merge_collinear(null, [0])).is_equal(0)

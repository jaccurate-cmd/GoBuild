## Half-edge topology tests — GdUnit4
##
## Tests for [GoBuildHalfEdgeGraph] as built by [method GoBuildMesh.rebuild_edges],
## covering:
##   structure    — one interior half-edge per face corner, cyclic next/prev.
##   twins        — reciprocal pairing, opposite directions, shared edge index.
##   boundary     — synthesised boundary half-edges, hole loop walking.
##   queries      — face_across_edge, vertex fans, manifold / closed reporting.
##   non-manifold — three faces on one edge degrade instead of aborting.
##
## Test mesh conventions:
##   _make_single_quad() — one quad; every edge is a boundary edge.
##   _make_two_quads()   — two quads sharing interior edge v1-v2.
##   CubeGenerator       — closed manifold solid: 8 verts, 12 edges, 6 faces.
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _HE_SCRIPT := preload("res://addons/go_build/mesh/go_build_half_edge.gd")
const _HE_GRAPH_SCRIPT := preload("res://addons/go_build/mesh/go_build_half_edge_graph.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Single quad on the XZ plane: v0=(0,0,0) v1=(0,0,1) v2=(1,0,1) v3=(1,0,0)
func _make_single_quad() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		Vector3(0, 0, 0), Vector3(0, 0, 1),
		Vector3(1, 0, 1), Vector3(1, 0, 0),
	]
	var f := GoBuildFace.new()
	f.vertex_indices = [0, 1, 2, 3]
	f.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	mesh.faces.append(f)
	mesh.rebuild_edges()
	return mesh


## Two adjacent quads sharing interior edge v1-v2.
## Face 0: [0,1,2,3]   Face 1: [1,4,5,2]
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


# ---------------------------------------------------------------------------
# Structure
# ---------------------------------------------------------------------------

func test_single_quad_has_one_interior_half_edge_per_corner() -> void:
	var mesh := _make_single_quad()
	assert_int(mesh.topology.interior_count).is_equal(4)


func test_single_quad_synthesises_a_boundary_half_edge_per_edge() -> void:
	var mesh := _make_single_quad()
	assert_int(mesh.topology.half_edges.size()).is_equal(8)


func test_two_quads_have_eight_interior_half_edges() -> void:
	var mesh := _make_two_quads()
	assert_int(mesh.topology.interior_count).is_equal(8)


func test_cube_interior_half_edge_count_is_twice_edge_count() -> void:
	var mesh := CubeGenerator.generate()
	assert_int(mesh.topology.interior_count).is_equal(mesh.edges.size() * 2)


func test_face_half_edges_walk_the_face_in_winding_order() -> void:
	var mesh := _make_single_quad()
	var his: Array[int] = mesh.half_edges_of_face(0)
	assert_int(his.size()).is_equal(4)
	var origins: Array[int] = []
	for hi: int in his:
		origins.append(mesh.topology.origin_of(hi))
	assert_array(origins).contains_exactly([0, 1, 2, 3])


func test_next_and_prev_are_inverse() -> void:
	var mesh := _make_two_quads()
	for hi: int in mesh.topology.half_edges.size():
		var nxt: int = mesh.topology.next_of(hi)
		if nxt == -1:
			continue
		assert_int(mesh.topology.prev_of(nxt)).is_equal(hi)


func test_half_edge_destination_matches_next_origin() -> void:
	var mesh := _make_single_quad()
	assert_int(mesh.half_edge_destination(mesh.half_edge_between(0, 1))).is_equal(1)


# ---------------------------------------------------------------------------
# Twins
# ---------------------------------------------------------------------------

func test_every_half_edge_has_a_twin_on_a_closed_mesh() -> void:
	var mesh := CubeGenerator.generate()
	for hi: int in mesh.topology.half_edges.size():
		assert_int(mesh.topology.twin_of(hi)).is_not_equal(-1)


func test_twin_relationship_is_reciprocal() -> void:
	var mesh := CubeGenerator.generate()
	for hi: int in mesh.topology.half_edges.size():
		var twin: int = mesh.topology.twin_of(hi)
		assert_int(mesh.topology.twin_of(twin)).is_equal(hi)


func test_twin_runs_the_opposite_direction() -> void:
	var mesh := _make_two_quads()
	var hi: int = mesh.half_edge_between(1, 2)
	var twin: int = mesh.topology.twin_of(hi)
	assert_int(mesh.topology.origin_of(twin)).is_equal(2)
	assert_int(mesh.topology.destination(twin)).is_equal(1)


func test_twins_share_the_same_undirected_edge() -> void:
	var mesh := CubeGenerator.generate()
	for hi: int in mesh.topology.half_edges.size():
		var twin: int = mesh.topology.twin_of(hi)
		assert_int(mesh.topology.edge_of(hi)).is_equal(mesh.topology.edge_of(twin))


func test_half_edge_between_is_direction_sensitive() -> void:
	var mesh := _make_two_quads()
	var forward: int = mesh.half_edge_between(1, 2)
	var backward: int = mesh.half_edge_between(2, 1)
	assert_int(forward).is_not_equal(backward)
	assert_int(mesh.topology.twin_of(forward)).is_equal(backward)


func test_half_edge_between_returns_minus_one_for_a_missing_edge() -> void:
	var mesh := _make_single_quad()
	assert_int(mesh.half_edge_between(0, 2)).is_equal(-1)


func test_edge_half_edge_points_at_an_interior_half_edge() -> void:
	var mesh := CubeGenerator.generate()
	for ei: int in mesh.edges.size():
		var hi: int = mesh.topology.half_edge_of(ei)
		assert_int(hi).is_not_equal(-1)
		assert_int(mesh.topology.edge_of(hi)).is_equal(ei)
		assert_bool(mesh.topology.half_edges[hi].is_boundary()).is_false()
	assert_int(mesh.topology.half_edge_of(mesh.edges.size())).is_equal(-1)


# ---------------------------------------------------------------------------
# Boundaries
# ---------------------------------------------------------------------------

func test_single_quad_is_not_closed() -> void:
	assert_bool(_make_single_quad().is_closed()).is_false()


func test_cube_is_closed() -> void:
	assert_bool(CubeGenerator.generate().is_closed()).is_true()


func test_cube_has_no_boundary_loops() -> void:
	assert_array(CubeGenerator.generate().boundary_vertex_loops()).is_empty()


func test_single_quad_has_one_boundary_loop_of_four_vertices() -> void:
	var loops: Array[Array] = _make_single_quad().boundary_vertex_loops()
	assert_int(loops.size()).is_equal(1)
	assert_int((loops[0] as Array).size()).is_equal(4)


func test_two_quads_have_one_boundary_loop_of_six_vertices() -> void:
	var loops: Array[Array] = _make_two_quads().boundary_vertex_loops()
	assert_int(loops.size()).is_equal(1)
	assert_int((loops[0] as Array).size()).is_equal(6)


## Vertices 1 and 2 sit on the outer rim as well as on the shared edge, so the
## loop visits all six vertices; what must not appear is the shared edge itself.
func test_boundary_loop_visits_every_rim_vertex_but_not_the_shared_edge() -> void:
	var mesh := _make_two_quads()
	var ring: Array = (mesh.boundary_vertex_loops()[0] as Array)
	assert_array(ring).contains([0, 1, 2, 3, 4, 5])
	var shared: int = mesh.find_edge(1, 2)
	for loop: Array in mesh.topology.boundary_loops():
		for hi: int in loop:
			assert_int(mesh.topology.edge_of(hi)).is_not_equal(shared)


func test_interior_edge_is_not_reported_as_a_boundary() -> void:
	var mesh := _make_two_quads()
	assert_bool(mesh.topology.is_boundary_edge(mesh.half_edge_between(1, 2))).is_false()


func test_outer_edge_is_reported_as_a_boundary() -> void:
	var mesh := _make_two_quads()
	assert_bool(mesh.topology.is_boundary_edge(mesh.half_edge_between(0, 1))).is_true()


func test_boundary_vertex_detection() -> void:
	var mesh := _make_two_quads()
	assert_bool(mesh.topology.is_boundary_vertex(0)).is_true()


func test_cube_has_no_boundary_vertices() -> void:
	var mesh := CubeGenerator.generate()
	for vi: int in mesh.vertices.size():
		assert_bool(mesh.topology.is_boundary_vertex(vi)).is_false()


# ---------------------------------------------------------------------------
# Adjacency queries
# ---------------------------------------------------------------------------

func test_face_across_edge_returns_the_neighbour() -> void:
	var mesh := _make_two_quads()
	var ei: int = mesh.find_edge(1, 2)
	assert_int(mesh.face_across_edge(0, ei)).is_equal(1)
	assert_int(mesh.face_across_edge(1, ei)).is_equal(0)


func test_face_across_a_boundary_edge_is_minus_one() -> void:
	var mesh := _make_two_quads()
	assert_int(mesh.face_across_edge(0, mesh.find_edge(0, 1))).is_equal(-1)


func test_face_across_edge_rejects_a_face_that_does_not_border_it() -> void:
	var mesh := _make_two_quads()
	assert_int(mesh.face_across_edge(1, mesh.find_edge(0, 3))).is_equal(-1)


func test_face_across_edge_handles_out_of_range_edges() -> void:
	var mesh := _make_two_quads()
	assert_int(mesh.face_across_edge(0, 999)).is_equal(-1)
	assert_int(mesh.face_across_edge(0, -1)).is_equal(-1)


func test_every_cube_edge_has_a_face_on_both_sides() -> void:
	var mesh := CubeGenerator.generate()
	for ei: int in mesh.edges.size():
		var fi: int = mesh.edges[ei].face_indices[0]
		assert_int(mesh.face_across_edge(fi, ei)).is_not_equal(-1)


func test_outgoing_half_edge_count_matches_valence_on_a_closed_mesh() -> void:
	var mesh := CubeGenerator.generate()
	for vi: int in mesh.vertices.size():
		assert_int(mesh.outgoing_half_edges(vi).size()).is_equal(mesh.vertex_valence(vi))


func test_vertex_fan_agrees_with_the_flat_face_cache() -> void:
	var mesh := CubeGenerator.generate()
	for vi: int in mesh.vertices.size():
		var from_graph: Array[int] = mesh.topology.faces_of_vertex(vi)
		assert_int(from_graph.size()).is_equal(mesh.faces_of_vertex(vi).size())


func test_neighbours_of_vertex_agrees_with_the_flat_helper() -> void:
	var mesh := CubeGenerator.generate()
	for vi: int in mesh.vertices.size():
		var from_graph: Array[int] = mesh.topology.neighbours_of_vertex(vi)
		assert_int(from_graph.size()).is_equal(mesh.vertex_neighbours(vi).size())


func test_isolated_vertex_has_an_empty_outgoing_list() -> void:
	var mesh := _make_single_quad()
	mesh.vertices.append(Vector3(9, 9, 9))
	mesh.rebuild_edges()
	assert_array(mesh.outgoing_half_edges(4)).is_empty()


# ---------------------------------------------------------------------------
# Manifold reporting
# ---------------------------------------------------------------------------

func test_cube_is_manifold() -> void:
	assert_bool(CubeGenerator.generate().is_manifold()).is_true()


func test_single_quad_is_manifold_despite_being_open() -> void:
	assert_bool(_make_single_quad().is_manifold()).is_true()


func test_three_faces_on_one_edge_are_reported_as_non_manifold() -> void:
	var mesh := _make_two_quads()
	var f2 := GoBuildFace.new()
	mesh.vertices.append(Vector3(0, 1, 1))
	mesh.vertices.append(Vector3(1, 1, 1))
	f2.vertex_indices = [1, 6, 7, 2]
	f2.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	mesh.faces.append(f2)
	mesh.rebuild_edges()
	assert_bool(mesh.is_manifold()).is_false()
	assert_int(mesh.non_manifold_edges().size()).is_greater(0)


func test_non_manifold_mesh_still_builds_a_usable_graph() -> void:
	var mesh := _make_two_quads()
	mesh.vertices.append(Vector3(0, 1, 1))
	mesh.vertices.append(Vector3(1, 1, 1))
	var f2 := GoBuildFace.new()
	f2.vertex_indices = [1, 6, 7, 2]
	f2.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	mesh.faces.append(f2)
	mesh.rebuild_edges()
	assert_int(mesh.topology.interior_count).is_equal(12)
	assert_int(mesh.half_edges_of_face(2).size()).is_equal(4)


func test_degenerate_face_contributes_no_half_edges() -> void:
	var mesh := _make_single_quad()
	var bad := GoBuildFace.new()
	bad.vertex_indices = [0, 1]
	mesh.faces.append(bad)
	mesh.rebuild_edges()
	assert_array(mesh.half_edges_of_face(1)).is_empty()


# ---------------------------------------------------------------------------
# Rebuild lifecycle
# ---------------------------------------------------------------------------

func test_graph_is_rebuilt_after_topology_changes() -> void:
	var mesh := _make_single_quad()
	assert_int(mesh.topology.interior_count).is_equal(4)
	var f1 := GoBuildFace.new()
	f1.vertex_indices = [0, 1, 2]
	f1.uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)]
	mesh.faces.append(f1)
	mesh.rebuild_edges()
	assert_int(mesh.topology.interior_count).is_equal(7)


func test_restore_snapshot_rebuilds_the_graph() -> void:
	var mesh := CubeGenerator.generate()
	var snap: Dictionary = mesh.take_snapshot()
	mesh.faces.clear()
	mesh.rebuild_edges()
	assert_int(mesh.topology.interior_count).is_equal(0)
	mesh.restore_snapshot(snap)
	assert_int(mesh.topology.interior_count).is_equal(24)
	assert_bool(mesh.is_closed()).is_true()


func test_empty_mesh_has_an_empty_graph() -> void:
	var mesh := GoBuildMesh.new()
	mesh.rebuild_edges()
	assert_int(mesh.topology.half_edges.size()).is_equal(0)
	assert_bool(mesh.is_manifold()).is_true()

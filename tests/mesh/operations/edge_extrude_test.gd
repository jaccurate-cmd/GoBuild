## Edge extrude operation tests — GdUnit4
##
## Tests for [EdgeExtrudeOperation.apply] covering vertex/face/edge counts,
## winding order, material inheritance, and edge cases (interior edges,
## empty/invalid selection, non-boundary skip).
##
## Test mesh conventions:
##   _make_plus_y_quad() — single quad in the XZ plane, all 4 edges boundary.
##     Its Newell normal is -Y (the name predates the winding being pinned down);
##     what matters is that every test compares against the face's own normal.
##   _make_two_quads() — two adjacent quads sharing an interior edge; the
##     shared edge should be skipped by edge extrude.
extends GdUnitTestSuite

# Self-preloads — needed because the test suite is compiled before the
# mesh/ scripts in Godot's alphabetical scan order.
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT         := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT         := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _EDGE_EXTRUDE_SCRIPT := \
		preload("res://addons/go_build/mesh/operations/edge_extrude_operation.gd")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Single quad in the XZ plane (Newell normal = -Y).
## Vertices: v0=(0,0,0) v1=(1,0,0) v2=(1,0,1) v3=(0,0,1).
## All 4 edges are boundary edges after rebuild_edges().
func _make_plus_y_quad() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(1.0, 0.0, 0.0),
		Vector3(1.0, 0.0, 1.0),
		Vector3(0.0, 0.0, 1.0),
	]
	var face := GoBuildFace.new()
	face.vertex_indices = [0, 1, 2, 3]
	face.uvs = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	mesh.faces.append(face)
	mesh.rebuild_edges()
	return mesh


## Two adjacent quads sharing edge 1↔4 (an interior edge).
## Layout (XZ plane, +Y normal):
##   v0=(0,0,0) v1=(1,0,0) v2=(1,0,1) v3=(0,0,1) — left quad
##   v1=(1,0,0) v4=(2,0,0) v5=(2,0,1) v2=(1,0,1) — right quad
## After rebuild_edges(): edge v1↔v2 has 2 face_indices → interior.
func _make_two_quads() -> GoBuildMesh:
	var mesh := GoBuildMesh.new()
	mesh.vertices = [
		Vector3(0.0, 0.0, 0.0),  # 0
		Vector3(1.0, 0.0, 0.0),  # 1
		Vector3(1.0, 0.0, 1.0),  # 2
		Vector3(0.0, 0.0, 1.0),  # 3
		Vector3(2.0, 0.0, 0.0),  # 4
		Vector3(2.0, 0.0, 1.0),  # 5
	]
	var f0 := GoBuildFace.new()
	f0.vertex_indices = [0, 1, 2, 3]
	f0.uvs = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	var f1 := GoBuildFace.new()
	f1.vertex_indices = [1, 4, 5, 2]
	f1.uvs = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	mesh.faces.append(f0)
	mesh.faces.append(f1)
	mesh.rebuild_edges()
	return mesh


# ---------------------------------------------------------------------------
# Helper sanity checks
# ---------------------------------------------------------------------------

func test_plus_y_quad_all_edges_are_boundary() -> void:
	var mesh := _make_plus_y_quad()
	assert_int(mesh.edges.size()).is_equal(4)
	for edge in mesh.edges:
		assert_bool((edge as GoBuildEdge).is_boundary()).is_true()


func test_two_quads_has_one_interior_edge() -> void:
	var mesh := _make_two_quads()
	var interior_count := 0
	for edge in mesh.edges:
		if not (edge as GoBuildEdge).is_boundary():
			interior_count += 1
	assert_int(interior_count).is_equal(1)


# ---------------------------------------------------------------------------
# Vertex and face counts — single boundary edge
# ---------------------------------------------------------------------------

func test_extrude_single_boundary_edge_adds_two_vertices() -> void:
	var mesh := _make_plus_y_quad()
	# 4 original vertices; extruding one edge should add 2 new ones.
	var indices: Array[int] = [0]
	EdgeExtrudeOperation.apply(mesh, indices)
	assert_int(mesh.vertices.size()).is_equal(6)


func test_extrude_single_boundary_edge_adds_one_face() -> void:
	var mesh := _make_plus_y_quad()
	# 1 original face; extruding one edge should add 1 new quad face.
	var indices: Array[int] = [0]
	EdgeExtrudeOperation.apply(mesh, indices)
	assert_int(mesh.faces.size()).is_equal(2)


# ---------------------------------------------------------------------------
# Vertex counts — multiple edges
# ---------------------------------------------------------------------------

func test_extrude_two_boundary_edges_that_meet_adds_three_vertices() -> void:
	var mesh := _make_plus_y_quad()
	var indices: Array[int] = [0, 1]
	EdgeExtrudeOperation.apply(mesh, indices)
	assert_int(mesh.vertices.size()).is_equal(7)


func test_extrude_two_boundary_edges_adds_two_faces() -> void:
	var mesh := _make_plus_y_quad()
	var indices: Array[int] = [0, 1]
	EdgeExtrudeOperation.apply(mesh, indices)
	assert_int(mesh.faces.size()).is_equal(3)


# ---------------------------------------------------------------------------
# New face starts at original edge position (degenerate / coincident)
# ---------------------------------------------------------------------------

func test_new_face_vertices_are_initially_coincident_with_source_edge() -> void:
	# After extrude the new face is a zero-area degenerate quad — both the
	# original edge verts and the new duplicate verts are at the same positions.
	var mesh := _make_plus_y_quad()
	var indices: Array[int] = [0]
	EdgeExtrudeOperation.apply(mesh, indices)
	# The new face is mesh.faces[1]; its verts 2/3 are the new na/nb clones.
	var new_face: GoBuildFace = mesh.faces[1]
	assert_int(new_face.vertex_indices.size()).is_equal(4)
	var va: Vector3 = mesh.vertices[new_face.vertex_indices[0]]
	var vb: Vector3 = mesh.vertices[new_face.vertex_indices[1]]
	var nb: Vector3 = mesh.vertices[new_face.vertex_indices[2]]
	var na: Vector3 = mesh.vertices[new_face.vertex_indices[3]]
	# vb should match nb and va should match na (coincident pairs).
	assert_float(va.distance_to(na)).is_equal_approx(0.0, 0.001)
	assert_float(vb.distance_to(nb)).is_equal_approx(0.0, 0.001)


# ---------------------------------------------------------------------------
# Winding / normal correctness
# ---------------------------------------------------------------------------

func test_new_face_normal_perpendicular_to_original_face_after_drag() -> void:
	# Simulate dragging the new edge down by -Y (as a user would after extrude).
	# The new face should then have a horizontal normal (n.y ≈ 0) and point
	# outward from the quad centroid.
	var mesh := _make_plus_y_quad()
	var edge_0_va: int = (mesh.edges[0] as GoBuildEdge).vertex_a
	var edge_0_vb: int = (mesh.edges[0] as GoBuildEdge).vertex_b
	var indices: Array[int] = [0]
	EdgeExtrudeOperation.apply(mesh, indices)

	# The new face's na and nb occupy the last two vertex slots.
	var new_face: GoBuildFace = mesh.faces[1]
	var na_idx: int = new_face.vertex_indices[3]
	var nb_idx: int = new_face.vertex_indices[2]
	# Drag the new verts down by 1 unit in Y.
	mesh.vertices[na_idx] = mesh.vertices[na_idx] + Vector3(0.0, -1.0, 0.0)
	mesh.vertices[nb_idx] = mesh.vertices[nb_idx] + Vector3(0.0, -1.0, 0.0)

	var n: Vector3 = mesh.compute_face_normal(new_face)
	# After dragging down, the new face lies in a vertical plane → n.y ≈ 0.
	assert_float(absf(n.y)).is_less(0.01)
	# Normal should be unit length.
	assert_float(n.length()).is_equal_approx(1.0, 0.001)


func test_extruded_face_normal_matches_source_face_when_coplanar() -> void:
	# Pulling the new edge outward within the source face's own plane extends
	# the surface flat, so the two faces must end up with identical normals.
	# Walking the shared edge in the same direction as the source face instead
	# of the opposite one flips the new face — the regression this guards.
	for ei: int in 4:
		var mesh := _make_plus_y_quad()
		var source_normal: Vector3 = mesh.compute_face_normal(mesh.faces[0])
		var indices: Array[int] = [ei]
		EdgeExtrudeOperation.apply(mesh, indices)

		# Push the two new verts away from the quad centre, staying in the plane.
		var new_face: GoBuildFace = mesh.faces[1]
		var centre := Vector3(0.5, 0.0, 0.5)
		for slot: int in [2, 3]:
			var vi: int = new_face.vertex_indices[slot]
			mesh.vertices[vi] = mesh.vertices[vi] + (mesh.vertices[vi] - centre)

		var new_normal: Vector3 = mesh.compute_face_normal(new_face)
		assert_float(new_normal.dot(source_normal)).is_greater(0.99)


func test_extruded_face_walks_shared_edge_opposite_to_source_face() -> void:
	# Consistent orientation means neighbouring faces traverse their shared
	# edge in opposite directions.  Assert that directly on the topology so the
	# check holds regardless of where the user drags the new edge.
	for ei: int in 4:
		var mesh := _make_plus_y_quad()
		var edge: GoBuildEdge = mesh.edges[ei]
		var va: int = edge.vertex_a
		var vb: int = edge.vertex_b
		var indices: Array[int] = [ei]
		EdgeExtrudeOperation.apply(mesh, indices)

		var source: Array = mesh.faces[0].vertex_indices
		var new_face: Array = mesh.faces[1].vertex_indices
		assert_bool(_walks(source, va, vb)).is_true()
		assert_bool(_walks(new_face, vb, va)).is_true()


## Returns true if [param loop] steps straight from [param va] to [param vb].
func _walks(loop: Array, va: int, vb: int) -> bool:
	var vc: int = loop.size()
	for i: int in vc:
		if loop[i] == va and loop[(i + 1) % vc] == vb:
			return true
	return false


# ---------------------------------------------------------------------------
# UV validity
# ---------------------------------------------------------------------------

func test_new_face_has_four_uvs() -> void:
	var mesh := _make_plus_y_quad()
	var indices: Array[int] = [0]
	EdgeExtrudeOperation.apply(mesh, indices)
	var new_face: GoBuildFace = mesh.faces[1]
	assert_int(new_face.uvs.size()).is_equal(4)


# ---------------------------------------------------------------------------
# Material inheritance
# ---------------------------------------------------------------------------

func test_new_face_inherits_material_from_adjacent_face() -> void:
	var mesh := _make_plus_y_quad()
	mesh.faces[0].material_index = 2
	var indices: Array[int] = [0]
	EdgeExtrudeOperation.apply(mesh, indices)
	assert_int(mesh.faces[1].material_index).is_equal(2)


# ---------------------------------------------------------------------------
# Return value — new boundary edge indices
# ---------------------------------------------------------------------------

func test_apply_returns_one_new_edge_index_per_extruded_edge() -> void:
	var mesh := _make_plus_y_quad()
	var indices: Array[int] = [0]
	var new_edges: Array[int] = EdgeExtrudeOperation.apply(mesh, indices)
	assert_int(new_edges.size()).is_equal(1)


func test_returned_edge_is_boundary() -> void:
	var mesh := _make_plus_y_quad()
	var indices: Array[int] = [0]
	var new_edges: Array[int] = EdgeExtrudeOperation.apply(mesh, indices)
	assert_bool(new_edges.is_empty()).is_false()
	var new_edge: GoBuildEdge = mesh.edges[new_edges[0]]
	assert_bool(new_edge.is_boundary()).is_true()


func test_apply_two_edges_returns_two_new_indices() -> void:
	var mesh := _make_plus_y_quad()
	var indices: Array[int] = [0, 1]
	var new_edges: Array[int] = EdgeExtrudeOperation.apply(mesh, indices)
	assert_int(new_edges.size()).is_equal(2)


# ---------------------------------------------------------------------------
# Interior edge extrude
# ---------------------------------------------------------------------------

func test_interior_edge_creates_face() -> void:
	# Extruding an interior edge creates a new quad face (T-junction topology).
	var mesh := _make_two_quads()
	# Find the interior edge index.
	var interior_idx: int = -1
	for ei: int in mesh.edges.size():
		if not (mesh.edges[ei] as GoBuildEdge).is_boundary():
			interior_idx = ei
			break
	assert_int(interior_idx).is_not_equal(-1)

	var indices: Array[int] = [interior_idx]
	var new_edges: Array[int] = EdgeExtrudeOperation.apply(mesh, indices)
	# One new boundary edge (na-nb), one new face, two new vertices.
	assert_int(new_edges.size()).is_equal(1)
	assert_int(mesh.faces.size()).is_equal(3)
	assert_int(mesh.vertices.size()).is_equal(8)


# ---------------------------------------------------------------------------
# Edge cases
# ---------------------------------------------------------------------------

func test_empty_selection_is_noop() -> void:
	var mesh := _make_plus_y_quad()
	var indices: Array[int] = []
	var new_edges: Array[int] = EdgeExtrudeOperation.apply(mesh, indices)
	assert_int(new_edges.size()).is_equal(0)
	assert_int(mesh.vertices.size()).is_equal(4)
	assert_int(mesh.faces.size()).is_equal(1)


func test_out_of_range_index_is_skipped() -> void:
	var mesh := _make_plus_y_quad()
	var indices: Array[int] = [999]
	var new_edges: Array[int] = EdgeExtrudeOperation.apply(mesh, indices)
	assert_int(new_edges.size()).is_equal(0)
	assert_int(mesh.faces.size()).is_equal(1)


# ---------------------------------------------------------------------------
# Edges that meet
# ---------------------------------------------------------------------------

func test_edges_that_meet_share_a_vertex_so_the_new_faces_are_joined() -> void:
	var mesh := _make_two_quads()
	var picks: Array[int] = [mesh.find_edge(0, 1), mesh.find_edge(1, 4)]
	var new_edges: Array[int] = EdgeExtrudeOperation.apply(mesh, picks)
	assert_int(new_edges.size()).is_equal(2)
	assert_int(mesh.vertices.size()).is_equal(9)
	assert_bool(mesh.edges.any(func(edge: GoBuildEdge) -> bool:
		return edge.face_indices.has(2) and edge.face_indices.has(3))).is_true()
	assert_bool(mesh.is_manifold()).is_true()


func test_a_closed_loop_stays_closed() -> void:
	var mesh := _make_plus_y_quad()
	assert_int(EdgeExtrudeOperation.apply(mesh, [0, 1, 2, 3]).size()).is_equal(4)
	assert_int(mesh.vertices.size()).is_equal(8)
	assert_int(mesh.edges.size()).is_equal(12)
	assert_bool(mesh.is_manifold()).is_true()


func test_edges_that_are_apart_do_not_share_vertices() -> void:
	var mesh := _make_plus_y_quad()
	EdgeExtrudeOperation.apply(mesh, [mesh.find_edge(0, 1), mesh.find_edge(2, 3)])
	assert_int(mesh.vertices.size()).is_equal(8)


func test_more_than_two_edges_at_a_vertex_stay_apart() -> void:
	var mesh := _make_two_quads()
	EdgeExtrudeOperation.apply(mesh,
			[mesh.find_edge(0, 1), mesh.find_edge(1, 4), mesh.find_edge(1, 2)], 1.0)
	assert_int(mesh.vertices.size()).is_equal(12)
	for vi: int in range(6, 12):
		assert_float(absf(mesh.vertices[vi].y)).is_equal_approx(1.0, 1e-4)


func test_a_shared_vertex_is_the_full_distance_out_for_both_edges() -> void:
	# A cube without its top: the rim goes out by 0.5 on every side.
	var mesh := CubeGenerator.generate(2.0, 2.0, 2.0)
	for fi: int in mesh.faces.size():
		if mesh.compute_face_normal(mesh.faces[fi]).y > 0.9:
			mesh.faces.remove_at(fi)
			break
	WeldOperation.apply_weld_by_threshold(mesh)
	var rim: Array[int] = []
	for ei: int in mesh.edges.size():
		if mesh.edges[ei].is_boundary():
			rim.append(ei)
	var before: int = mesh.vertices.size()
	EdgeExtrudeOperation.apply(mesh, rim, 0.5)
	assert_int(mesh.vertices.size()).is_equal(before + 4)
	for vi: int in range(before, before + 4):
		assert_vector(mesh.vertices[vi].abs()).is_equal_approx(
				Vector3(1.5, 1.0, 1.5), Vector3.ONE * 1e-4)


func test_a_row_of_edges_between_faces_stays_joined_and_faces_one_way() -> void:
	# The faces take turns in being first, so the edges start out running both ways.
	var mesh := GoBuildMesh.new()
	for x: int in 4:
		for z: int in 3:
			mesh.vertices.append(Vector3(x, 0, z))
	for x: int in 3:
		for z: int in ([0, 1] if x % 2 == 0 else [1, 0]):
			var face := GoBuildFace.new()
			var at: int = x * 3 + z
			face.vertex_indices = [at, at + 3, at + 4, at + 1]
			face.uvs = [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]
			mesh.faces.append(face)
	mesh.rebuild_edges()
	EdgeExtrudeOperation.apply(mesh,
			[mesh.find_edge(1, 4), mesh.find_edge(4, 7), mesh.find_edge(7, 10)], 1.0)
	assert_int(mesh.vertices.size()).is_equal(16)
	var normal: Vector3 = mesh.compute_face_normal(mesh.faces[6])
	for fi: int in [7, 8]:
		assert_vector(mesh.compute_face_normal(mesh.faces[fi])).is_equal_approx(
				normal, Vector3.ONE * 1e-4)

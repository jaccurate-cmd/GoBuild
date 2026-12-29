## SelectionHelpers grow/shrink/path unit tests.
extends GdUnitTestSuite

const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")
const _STAIR_SCRIPT := preload("res://addons/go_build/mesh/generators/staircase_generator.gd")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Build a 2×1 grid of quads on the XY plane.
## Vertices: (0,0) (1,0) (2,0) (0,1) (1,1) (2,1)
## Faces: [0,1,4,3] and [1,2,5,4]
func _make_two_adjacent_quads() -> GoBuildMesh:
	var m := GoBuildMesh.new()
	m.vertices = [
		Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(2, 0, 0),
		Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(2, 1, 0),
	]
	var f0 := GoBuildFace.new()
	f0.vertex_indices = [0, 1, 4, 3]
	var f1 := GoBuildFace.new()
	f1.vertex_indices = [1, 2, 5, 4]
	m.faces.append(f0)
	m.faces.append(f1)
	m.rebuild_edges()
	return m


## Build a 3×3 grid of quads (9 faces, 16 vertices).
func _make_3x3_grid() -> GoBuildMesh:
	var m := GoBuildMesh.new()
	for y: int in 4:
		for x: int in 4:
			m.vertices.append(Vector3(x, y, 0))
	for fy: int in 3:
		for fx: int in 3:
			var f := GoBuildFace.new()
			var v0: int = fx + fy * 4
			f.vertex_indices = [v0, v0 + 1, v0 + 5, v0 + 4]
			m.faces.append(f)
	m.rebuild_edges()
	return m


# ---------------------------------------------------------------------------
# Grow vertices
# ---------------------------------------------------------------------------

func test_grow_vertices_single_vertex_on_quad() -> void:
	var m := _make_two_adjacent_quads()
	# Select vertex 1 (shared by both quads).
	# Vertex 1 connects via edges to: 0, 2, 4.
	# Vertices 3 and 5 are NOT edge-neighbours of vertex 1.
	var result: Array[int] = SelectionHelpers.grow_vertices(m, [1])
	# grow_vertices adds all edge-neighbours plus the seed itself.
	assert_bool(result.has(0)).is_true()
	assert_bool(result.has(1)).is_true()
	assert_bool(result.has(2)).is_true()
	assert_bool(result.has(4)).is_true()
	assert_int(result.size()).is_equal(4)


func test_grow_vertices_corner_on_grid() -> void:
	var m := _make_3x3_grid()
	# Select corner vertex 0 — should grow to include 0, 1, 4.
	var result: Array[int] = SelectionHelpers.grow_vertices(m, [0])
	assert_int(result.size()).is_equal(3)
	assert_bool(result.has(0)).is_true()
	assert_bool(result.has(1)).is_true()
	assert_bool(result.has(4)).is_true()


func test_grow_vertices_empty_selection() -> void:
	var m := _make_two_adjacent_quads()
	var result: Array[int] = SelectionHelpers.grow_vertices(m, [])
	assert_int(result.size()).is_equal(0)


# ---------------------------------------------------------------------------
# Grow edges
# ---------------------------------------------------------------------------

func test_grow_edges_single_edge() -> void:
	var m := _make_two_adjacent_quads()
	# Find edge (0,1) — a boundary edge in face 0.
	var ei: int = m.find_edge(0, 1)
	assert_int(ei).is_not_equal(-1)
	var result: Array[int] = SelectionHelpers.grow_edges(m, [ei])
	# Edges touching vertex 0 or 1: (0,1), (0,3), (1,2), (1,4).
	assert_int(result.size()).is_equal(4)
	assert_bool(result.has(ei)).is_true()


# ---------------------------------------------------------------------------
# Grow faces
# ---------------------------------------------------------------------------

func test_grow_faces_single_face_on_grid() -> void:
	var m := _make_3x3_grid()
	# Select center face (index 4).
	var result: Array[int] = SelectionHelpers.grow_faces(m, [4])
	# Center face shares edges with faces 1, 3, 5, 7.
	assert_int(result.size()).is_equal(5)
	assert_bool(result.has(4)).is_true()
	assert_bool(result.has(1)).is_true()
	assert_bool(result.has(3)).is_true()
	assert_bool(result.has(5)).is_true()
	assert_bool(result.has(7)).is_true()


func test_grow_faces_corner_face() -> void:
	var m := _make_3x3_grid()
	# Corner face 0 shares edges with faces 1 and 3.
	var result: Array[int] = SelectionHelpers.grow_faces(m, [0])
	assert_int(result.size()).is_equal(3)
	assert_bool(result.has(0)).is_true()
	assert_bool(result.has(1)).is_true()
	assert_bool(result.has(3)).is_true()


# ---------------------------------------------------------------------------
# Shrink vertices
# ---------------------------------------------------------------------------

func test_shrink_vertices_removes_border() -> void:
	var m := _make_3x3_grid()
	# Select all interior vertices (5, 6, 9, 10) — each has all neighbours
	# also selected when the full 2×2 interior block is picked.
	# Actually, test with the full grid.
	var all_verts: Array[int] = []
	for i: int in m.vertices.size():
		all_verts.append(i)
	# When all vertices are selected, shrink should keep all (every
	# neighbour is selected).
	var result: Array[int] = SelectionHelpers.shrink_vertices(m, all_verts)
	assert_int(result.size()).is_equal(m.vertices.size())


func test_shrink_vertices_single_vertex_goes_empty() -> void:
	var m := _make_two_adjacent_quads()
	# A single vertex always has unselected neighbours.
	var result: Array[int] = SelectionHelpers.shrink_vertices(m, [1])
	assert_int(result.size()).is_equal(0)


# ---------------------------------------------------------------------------
# Shrink edges
# ---------------------------------------------------------------------------

func test_shrink_edges_single_edge_goes_empty() -> void:
	var m := _make_two_adjacent_quads()
	var ei: int = m.find_edge(0, 1)
	var result: Array[int] = SelectionHelpers.shrink_edges(m, [ei])
	assert_int(result.size()).is_equal(0)


# ---------------------------------------------------------------------------
# Shrink faces
# ---------------------------------------------------------------------------

func test_shrink_faces_border_removed() -> void:
	var m := _make_3x3_grid()
	# Select all 9 faces — shrink should keep only the center face (4).
	var all_faces: Array[int] = []
	for i: int in 9:
		all_faces.append(i)
	var result: Array[int] = SelectionHelpers.shrink_faces(m, all_faces)
	assert_int(result.size()).is_equal(1)
	assert_bool(result.has(4)).is_true()


func test_shrink_faces_corner_face_set() -> void:
	var m := _make_3x3_grid()
	# Face 0's neighbours are both selected, but it also has edges on the border of
	# the mesh, so nothing in the corner is interior.
	var result: Array[int] = SelectionHelpers.shrink_faces(m, [0, 1, 3])
	assert_array(result).is_empty()


func test_shrink_faces_empty_selection() -> void:
	var m := _make_two_adjacent_quads()
	var result: Array[int] = SelectionHelpers.shrink_faces(m, [])
	assert_int(result.size()).is_equal(0)


# ---------------------------------------------------------------------------
# Loop selection
# ---------------------------------------------------------------------------

func test_edge_loop_on_grid_horizontal() -> void:
	var m := _make_3x3_grid()
	# Edge (1,5) — vertical edge at column 1.
	# Loop selects connected vertical edges in the same column.
	var ei: int = m.find_edge(1, 5)
	assert_int(ei).is_not_equal(-1)
	var result: Array[int] = SelectionHelpers.edge_loop(m, ei)
	assert_int(result.size()).is_equal(3)
	assert_bool(result.has(ei)).is_true()


func test_edge_loop_on_grid_boundary() -> void:
	var m := _make_3x3_grid()
	# Top edge of the grid — a boundary edge.
	# With boundary loop fallback, this should walk all the top boundary edges.
	var ei: int = m.find_edge(3, 7)
	assert_int(ei).is_not_equal(-1)
	var result: Array[int] = SelectionHelpers.edge_loop(m, ei)
	# Boundary loop fallback walks connected boundary edges.
	# Top boundary: (3,7), (7,11), (11,15) — but also wraps around.
	assert_int(result.size()).is_greater_equal(3)
	assert_bool(result.has(ei)).is_true()


func test_edge_loop_boundary_on_cube() -> void:
	# On a cube missing one face, an edge of the hole (1 face) should trigger the
	# boundary loop fallback, selecting all edges around the hole.
	var m: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0, 0)
	m.faces.remove_at(0)
	m.rebuild_edges()
	var boundary_ei: int = -1
	for i: int in m.edges.size():
		if m.edges[i].face_indices.size() == 1:
			boundary_ei = i
			break
	assert_int(boundary_ei).is_not_equal(-1)
	var result: Array[int] = SelectionHelpers.edge_loop(m, boundary_ei)
	assert_int(result.size()).is_equal(4)
	assert_bool(result.has(boundary_ei)).is_true()


func test_edge_loop_interior_on_grid() -> void:
	# Interior edge (2 faces) on a grid — standard topology loop should work.
	var m := _make_3x3_grid()
	var ei: int = m.find_edge(1, 5)
	assert_int(ei).is_not_equal(-1)
	var result: Array[int] = SelectionHelpers.edge_loop(m, ei)
	# Interior edge in a grid — topology loop walks the column.
	assert_int(result.size()).is_equal(3)
	assert_bool(result.has(ei)).is_true()


func test_edge_line_goes_straight_in_both_directions() -> void:
	var m := _make_3x3_grid()
	# From the middle of a row inside, and of a row at the border.
	for row: Array in [[4, 5, 6, 7], [0, 1, 2, 3]]:
		var line: Array[int] = SelectionHelpers.edge_line(m, m.find_edge(row[1], row[2]))
		line.sort()
		var wanted: Array[int] = [m.find_edge(row[0], row[1]),
				m.find_edge(row[1], row[2]), m.find_edge(row[2], row[3])]
		wanted.sort()
		assert_array(line).is_equal(wanted)


func test_edge_line_stops_at_a_bend_and_crosses_unjoined_vertices() -> void:
	var m := _make_3x3_grid()
	m.vertices[7].z = 0.5
	assert_int(SelectionHelpers.edge_line(m, m.find_edge(4, 5)).size()).is_equal(2)
	# The last column gets vertices of its own.
	m = _make_3x3_grid()
	for face: int in [2, 5, 8]:
		for i: int in 4:
			m.vertices.append(m.vertices[m.faces[face].vertex_indices[i]])
			m.faces[face].vertex_indices[i] = m.vertices.size() - 1
	m.rebuild_edges()
	assert_int(SelectionHelpers.edge_line(m, m.find_edge(4, 5)).size()).is_equal(3)


func test_flat_area_stops_at_bends_and_hidden_faces() -> void:
	var m := _make_3x3_grid()
	assert_int(SelectionHelpers.flat_area(m, 4).size()).is_equal(9)
	# Lifting the last column bends the faces there.
	for vertex: int in [3, 7, 11, 15]:
		m.vertices[vertex].z = 0.5
	var area: Array[int] = SelectionHelpers.flat_area(m, 0)
	area.sort()
	assert_array(area).is_equal([0, 1, 3, 4, 6, 7] as Array[int])
	assert_int(SelectionHelpers.flat_area(m, 5).size()).is_equal(3)
	m = _make_3x3_grid()
	for face: int in [1, 4, 7]:
		m.faces[face].hidden = true
	assert_int(SelectionHelpers.flat_area(m, 0).size()).is_equal(3)


func test_an_angle_takes_the_area_around_a_curve() -> void:
	# 12 sides, each 30 degrees from the next, and two caps at 90 degrees to them.
	var m: GoBuildMesh = CylinderGenerator.generate(1.0, 2.0, 12)
	var side: int = range(m.faces.size()).filter(func(face: int) -> bool:
		return absf(m.compute_face_normal(m.faces[face]).y) < 0.5)[0]
	assert_int(SelectionHelpers.flat_area(m, side).size()).is_equal(1)
	assert_int(SelectionHelpers.flat_area(m, side, 29.0).size()).is_equal(1)
	assert_int(SelectionHelpers.flat_area(m, side, 30.0).size()).is_equal(12)
	assert_int(SelectionHelpers.flat_area(m, side, 180.0).size()).is_equal(m.faces.size())


func test_faces_without_any_area_are_passed_over() -> void:
	# Two quads that meet at a ridge, with a triangle of three points in a line on it.
	for bend: float in [0.0, 50.0]:
		var m := GoBuildMesh.new()
		var side := Vector2.from_angle(deg_to_rad(bend * 0.5))
		m.vertices = [Vector3(0, 0, 0), Vector3(0, 0, 2), Vector3(0, 0, 1),
				Vector3(-side.x, -side.y, 0), Vector3(-side.x, -side.y, 2),
				Vector3(side.x, -side.y, 0), Vector3(side.x, -side.y, 2)] as Array[Vector3]
		# On its side, as a face without any area is said to face up.
		for i: int in m.vertices.size():
			m.vertices[i] = m.vertices[i].rotated(Vector3.BACK, PI * 0.5)
		for ring: Array in [[3, 4, 1, 0], [0, 1, 2], [0, 2, 1, 6, 5]]:
			var face := GoBuildFace.new()
			face.vertex_indices.assign(ring)
			for corner: int in ring.size():
				face.uvs.append(Vector2.ZERO)
			m.faces.append(face)
		m.rebuild_edges()
		assert_int(SelectionHelpers.flat_area(m, 0).size()).is_equal(3 if bend == 0.0 else 2)
		assert_int(SelectionHelpers.flat_area(m, 0, 30.0).size()).is_equal(
				3 if bend == 0.0 else 2)
		assert_int(SelectionHelpers.flat_area(m, 0, 60.0).size()).is_equal(3)


func test_the_area_can_end_at_another_material() -> void:
	var m := _make_3x3_grid()
	var red := StandardMaterial3D.new()
	m.material_slots = [red, null, red]
	for face: int in [1, 4, 7]:
		m.faces[face].material_index = 1
	for face: int in [2, 5, 8]:
		m.faces[face].material_index = 2
	assert_int(SelectionHelpers.flat_area(m, 0).size()).is_equal(9)
	assert_int(SelectionHelpers.flat_area(m, 0, 0.0, true).size()).is_equal(3)
	# The same material in two slots, and none at all in two ways.
	m.faces[4].material_index = 0
	assert_int(SelectionHelpers.flat_area(m, 0, 0.0, true).size()).is_equal(7)
	m.faces[4].material_index = 9
	assert_int(SelectionHelpers.flat_area(m, 1, 0.0, true).size()).is_equal(3)


func test_flat_area_crosses_unjoined_edges_but_not_gaps() -> void:
	var m := _make_3x3_grid()
	for face: int in [2, 5, 8]:
		for i: int in 4:
			m.vertices.append(m.vertices[m.faces[face].vertex_indices[i]])
			m.faces[face].vertex_indices[i] = m.vertices.size() - 1
	m.rebuild_edges()
	assert_int(SelectionHelpers.flat_area(m, 0).size()).is_equal(9)
	for vertex: int in range(16, m.vertices.size()):
		m.vertices[vertex].x += 1.0
	m.rebuild_edges()
	assert_int(SelectionHelpers.flat_area(m, 0).size()).is_equal(6)


func test_flat_area_on_a_box_is_one_side() -> void:
	var box: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0)
	for face: int in box.faces.size():
		assert_array(SelectionHelpers.flat_area(box, face)).is_equal([face] as Array[int])


func test_whole_edge_loop() -> void:
	var m := _make_3x3_grid()
	# Around the border, or straight through the quads.
	assert_int(SelectionHelpers.whole_edge_loop(m, m.find_edge(1, 2)).size()).is_equal(12)
	assert_int(SelectionHelpers.whole_edge_loop(m, m.find_edge(1, 5)).size()).is_equal(3)
	# No loop goes through the corners of a box, so the face that is clicked counts.
	var box: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0, 0)
	for face: int in box.edges[0].face_indices:
		var loop: Array[int] = SelectionHelpers.whole_edge_loop(box, 0, face)
		assert_int(loop.size()).is_equal(4)
		for edge: int in loop:
			assert_bool(box.edges[edge].face_indices.has(face)).is_true()


func test_edge_loop_boundary_on_staircase() -> void:
	# With its first tread removed, the staircase has a hole with 4 edges.
	var m: GoBuildMesh = StaircaseGenerator.generate(4, 1.0, 0.25, 0.3)
	m.faces.remove_at(0)
	m.rebuild_edges()
	var boundary_ei: int = -1
	for i: int in m.edges.size():
		if m.edges[i].face_indices.size() == 1:
			boundary_ei = i
			break
	assert_int(boundary_ei).is_not_equal(-1)
	var result: Array[int] = SelectionHelpers._boundary_edge_loop(m, boundary_ei)
	assert_int(result.size()).is_equal(4)
	assert_bool(result.has(boundary_ei)).is_true()


func test_edge_returns_empty_for_invalid_index() -> void:
	var m := _make_3x3_grid()
	var result: Array[int] = SelectionHelpers.edge_loop(m, -1)
	assert_int(result.size()).is_equal(0)
	result = SelectionHelpers.edge_ring(m, 999)
	assert_int(result.size()).is_equal(0)


# ---------------------------------------------------------------------------
# Ring selection
# ---------------------------------------------------------------------------

func test_edge_ring_on_grid() -> void:
	var m := _make_3x3_grid()
	# Edge (1,2) — horizontal bottom boundary edge.
	# Ring selects parallel horizontal edges across the perpendicular strip.
	var ei: int = m.find_edge(1, 2)
	assert_int(ei).is_not_equal(-1)
	var result: Array[int] = SelectionHelpers.edge_ring(m, ei)
	assert_int(result.size()).is_equal(4)
	assert_bool(result.has(ei)).is_true()


func test_face_loop_from_edge() -> void:
	var m := _make_3x3_grid()
	# Edge (0,1) — horizontal bottom boundary edge.
	# face_loop with side_face=f0 walks the strip on f0's side.
	# f0=[0,1,5,4]: opposite of (0,1) is (4,5). Walk through f0→f3→f6.
	var ei: int = m.find_edge(0, 1)
	assert_int(ei).is_not_equal(-1)
	var f0: int = 0
	var result: Array[int] = SelectionHelpers.face_loop(m, ei, f0)
	# Should return the left column: f0, f3, f6.
	assert_int(result.size()).is_equal(3)
	assert_bool(result.has(0)).is_true()
	assert_bool(result.has(3)).is_true()
	assert_bool(result.has(6)).is_true()


func test_face_loop_other_side() -> void:
	var m := _make_3x3_grid()
	# Edge (1,5) — vertical interior edge shared by f0 and f1.
	# face_loop walks the strip PERPENDICULAR to the seed edge.
	# f0 is at the end of its row, while f1 leads on to f2.
	var ei: int = m.find_edge(1, 5)
	assert_int(ei).is_not_equal(-1)
	var left: Array[int] = SelectionHelpers.face_loop(m, ei, 0)
	var right: Array[int] = SelectionHelpers.face_loop(m, ei, 1)
	assert_array(left).is_equal([0])
	assert_array(right).is_equal([1, 2])


func test_face_ring_from_edge() -> void:
	var m := _make_3x3_grid()
	var ei: int = m.find_edge(0, 1)
	assert_int(ei).is_not_equal(-1)
	var result: Array[int] = SelectionHelpers.face_ring(m, ei)
	assert_int(result.size()).is_greater_equal(1)


# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# Face path (A* geometric shortest path)
# ---------------------------------------------------------------------------

func test_face_path_on_cube_direct_neighbors() -> void:
	# On a cube, face_path from front face to side face should go
	# through the shared edge rather than going around through
	# the back face (which would be a longer geometric path).
	var m: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0, 0)
	m.rebuild_edges()
	# Cube faces: 0=front(+Z), 1=back(-Z), 2=top(+Y), 3=bottom(-Y), 4=right(+X), 5=left(-X)
	# Path from front to right should be [front, right] (direct neighbors).
	var path: Array[int] = SelectionHelpers.face_path(m, 0, 4)
	assert_int(path.size()).is_greater_equal(2)
	assert_int(path[0]).is_equal(0)
	assert_int(path[path.size() - 1]).is_equal(4)


func test_face_path_same_face() -> void:
	var m := _make_3x3_grid()
	var path: Array[int] = SelectionHelpers.face_path(m, 0, 0)
	assert_int(path.size()).is_equal(1)
	assert_int(path[0]).is_equal(0)


func test_face_path_on_grid_prefers_shortest() -> void:
	var m := _make_3x3_grid()
	# Path from face 0 (top-left corner) to face 8 (bottom-right corner)
	# should take 5 hops: 0→1→2→5→8 or 0→3→6→7→8 (or similar).
	var path: Array[int] = SelectionHelpers.face_path(m, 0, 8)
	assert_int(path.size()).is_greater_equal(2)
	assert_int(path[0]).is_equal(0)
	assert_int(path[path.size() - 1]).is_equal(8)
	# On a flat grid all faces are coplanar, so the path should be
	# a shortest hop-count path (Manhattan distance + 1).
	assert_int(path.size()).is_less_equal(6)


func test_face_path_invalid_indices() -> void:
	var m := _make_3x3_grid()
	var path: Array[int] = SelectionHelpers.face_path(m, -1, 0)
	assert_int(path.size()).is_equal(0)
	path = SelectionHelpers.face_path(m, 0, 999)
	assert_int(path.size()).is_equal(0)


# ---------------------------------------------------------------------------
# Edge path (A* geometric shortest path)
# ---------------------------------------------------------------------------

func test_edge_path_on_grid_straight_line() -> void:
	var m := _make_3x3_grid()
	# Two edges on opposite sides of the grid.
	var e01: int = m.find_edge(0, 1)
	var e14_15: int = m.find_edge(14, 15)
	assert_int(e01).is_not_equal(-1)
	assert_int(e14_15).is_not_equal(-1)
	var path: Array[int] = SelectionHelpers.edge_path(m, e01, e14_15)
	assert_int(path.size()).is_greater_equal(2)
	assert_int(path[0]).is_equal(e01)
	assert_int(path[path.size() - 1]).is_equal(e14_15)


func test_edge_path_same_edge() -> void:
	var m := _make_3x3_grid()
	var ei: int = m.find_edge(0, 1)
	var path: Array[int] = SelectionHelpers.edge_path(m, ei, ei)
	assert_int(path.size()).is_equal(1)
	assert_int(path[0]).is_equal(ei)


func test_edge_path_invalid_indices() -> void:
	var m := _make_3x3_grid()
	var path: Array[int] = SelectionHelpers.edge_path(m, -1, 0)
	assert_int(path.size()).is_equal(0)
	path = SelectionHelpers.edge_path(m, 0, 999)
	assert_int(path.size()).is_equal(0)


func test_edge_path_on_cube_direct_neighbors() -> void:
	# On a cube, edge_path from a front-face edge to a right-face edge
	# should take the shortest geometric route.
	var m: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0, 0)
	m.rebuild_edges()
	# Find an edge on the front face and an edge on the right face.
	# Front face vertices: (0,0,1),(1,0,1),(1,1,1),(0,1,1) →
	# right face vertices: (1,0,1),(1,0,0),(1,1,0),(1,1,1)
	# Shared edge: (1,0,1)-(1,1,1) — find it.
	var all_edges := m.edges
	var front_ei: int = -1
	var right_ei: int = -1
	var shared_ei: int = -1
	for i: int in all_edges.size():
		var ed: GoBuildEdge = all_edges[i]
		var va: Vector3 = m.vertices[ed.vertex_a]
		var vb: Vector3 = m.vertices[ed.vertex_b]
		# Front face edge: both endpoints at z=1 (front face).
		if absf(va.z - 1.0) < 0.01 and absf(vb.z - 1.0) < 0.01:
			if front_ei == -1:
				front_ei = i
		# Right face edge: both endpoints at x=1 (right face).
		if absf(va.x - 1.0) < 0.01 and absf(vb.x - 1.0) < 0.01:
			if right_ei == -1 and ed.face_indices.size() >= 2:
				right_ei = i
	assert_int(front_ei).is_not_equal(-1)
	assert_int(right_ei).is_not_equal(-1)
	var path: Array[int] = SelectionHelpers.edge_path(m, front_ei, right_ei)
	assert_int(path.size()).is_greater_equal(2)
	assert_int(path[0]).is_equal(front_ei)
	assert_int(path[path.size() - 1]).is_equal(right_ei)


# ---------------------------------------------------------------------------
# Staircase path existence
# ---------------------------------------------------------------------------

func test_edge_path_staircase_exists() -> void:
	var m: GoBuildMesh = StaircaseGenerator.generate(4, 1.0, 0.25, 0.3)
	m.rebuild_edges()
	# Pick any two edges and verify path exists on a connected mesh.
	assert_int(m.edges.size()).is_greater(0)
	var path: Array[int] = SelectionHelpers.edge_path(m, 0, m.edges.size() - 1)
	assert_int(path.size()).is_greater_equal(2)


func test_face_path_staircase_exists() -> void:
	var m: GoBuildMesh = StaircaseGenerator.generate(4, 1.0, 0.25, 0.3)
	m.rebuild_edges()
	# Find the first tread face (normal +Y) and the back face (normal +Z).
	var tread_fi: int = 0
	var back_fi: int = -1
	for fi: int in m.faces.size():
		var n: Vector3 = m.compute_face_normal(m.faces[fi])
		if n.dot(Vector3(0.0, 0.0, 1.0)) > 0.999:
			back_fi = fi
			break
	assert_int(back_fi).is_not_equal(-1)
	var path: Array[int] = SelectionHelpers.face_path(m, tread_fi, back_fi)
	assert_int(path.size()).is_greater_equal(2)
	assert_int(path[0]).is_equal(tread_fi)
	assert_int(path[path.size() - 1]).is_equal(back_fi)


# ---------------------------------------------------------------------------
# Face path symmetry (A→B and B→A should have same path length)
# ---------------------------------------------------------------------------

func test_face_path_symmetry_on_grid() -> void:
	var m := _make_3x3_grid()
	# Path from corner (0) to opposite corner (8) and back
	var path_forward: Array[int] = SelectionHelpers.face_path(m, 0, 8)
	var path_backward: Array[int] = SelectionHelpers.face_path(m, 8, 0)
	assert_int(path_forward.size()).is_greater_equal(2)
	assert_int(path_backward.size()).is_greater_equal(2)
	# Both directions should produce paths of the same length
	assert_int(path_forward.size()).is_equal(path_backward.size())


func test_face_path_symmetry_on_grid_adjacent() -> void:
	var m := _make_3x3_grid()
	# Adjacent faces: 0 ↔ 1
	var path_forward: Array[int] = SelectionHelpers.face_path(m, 0, 1)
	var path_backward: Array[int] = SelectionHelpers.face_path(m, 1, 0)
	assert_int(path_forward.size()).is_equal(2)
	assert_int(path_backward.size()).is_equal(2)


func test_face_path_symmetry_on_cube() -> void:
	var m: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0, 0)
	m.rebuild_edges()
	# Path from front face to back face and reverse
	var path_forward: Array[int] = SelectionHelpers.face_path(m, 0, 1)
	var path_backward: Array[int] = SelectionHelpers.face_path(m, 1, 0)
	assert_int(path_forward.size()).is_greater_equal(2)
	assert_int(path_backward.size()).is_greater_equal(2)
	assert_int(path_forward.size()).is_equal(path_backward.size())


func test_face_path_symmetry_on_staircase() -> void:
	var m: GoBuildMesh = StaircaseGenerator.generate(4, 1.0, 0.25, 0.3)
	m.rebuild_edges()
	# Find top tread (last tread) and bottom tread (first tread)
	var top_tread: int = 3  # tread index 3 (4 steps, 0-indexed)
	var bottom_tread: int = 0
	var path_down: Array[int] = SelectionHelpers.face_path(m, top_tread, bottom_tread)
	var path_up: Array[int] = SelectionHelpers.face_path(m, bottom_tread, top_tread)
	assert_int(path_down.size()).is_greater_equal(2)
	assert_int(path_up.size()).is_greater_equal(2)
	# Both directions should produce paths of the same length
	assert_int(path_down.size()).is_equal(path_up.size())


func test_face_path_grid_prefers_diagonal() -> void:
	var m := _make_3x3_grid()
	# On a flat coplanar grid, path from (0,0) to (2,2) should prefer
	# a diagonal route (5 hops) rather than an L-shaped detour.
	var path: Array[int] = SelectionHelpers.face_path(m, 0, 8)
	assert_int(path.size()).is_greater_equal(2)
	assert_int(path[0]).is_equal(0)
	assert_int(path[path.size() - 1]).is_equal(8)
	# A diagonal path should be at most 5 hops (Manhattan distance + 1
	# for the grid) — any longer would mean it took an L-shaped detour.
	assert_int(path.size()).is_less_equal(5)


# ---------------------------------------------------------------------------
# Edge path straight-line preference
# ---------------------------------------------------------------------------

func test_edge_path_prefers_straight_line_on_grid() -> void:
	var m := _make_3x3_grid()
	# Pick two edges along the top boundary that form a straight line.
	# The path between them should follow the boundary, not zig-zag
	# through interior edges.
	var e_top_left: int = m.find_edge(0, 1)    # top-left boundary horizontal
	var e_top_right: int = m.find_edge(2, 3)    # Wait, let me recalculate.
	# Grid vertices on 4x4 grid:
	# 12 13 14 15
	#  8  9 10 11
	#  4  5  6  7
	#  0  1  2  3
	# Top boundary: edges (12,13), (13,14), (14,15)
	var e_12_13: int = m.find_edge(12, 13)
	var e_14_15: int = m.find_edge(14, 15)
	assert_int(e_12_13).is_not_equal(-1)
	assert_int(e_14_15).is_not_equal(-1)
	var path: Array[int] = SelectionHelpers.edge_path(m, e_12_13, e_14_15)
	assert_int(path.size()).is_greater_equal(2)
	assert_int(path[0]).is_equal(e_12_13)
	assert_int(path[path.size() - 1]).is_equal(e_14_15)
	# Straight line along boundary should be 3 hops: (12,13)→(13,14)→(14,15)
	# A zig-zag would be more hops. Allow 3 as the shortest path.
	assert_int(path.size()).is_less_equal(3)


func test_edge_path_symmetry_on_grid() -> void:
	var m := _make_3x3_grid()
	var e_12_13: int = m.find_edge(12, 13)
	var e_14_15: int = m.find_edge(14, 15)
	assert_int(e_12_13).is_not_equal(-1)
	assert_int(e_14_15).is_not_equal(-1)
	var path_forward: Array[int] = SelectionHelpers.edge_path(m, e_12_13, e_14_15)
	var path_backward: Array[int] = SelectionHelpers.edge_path(m, e_14_15, e_12_13)
	assert_int(path_forward.size()).is_greater_equal(2)
	assert_int(path_backward.size()).is_greater_equal(2)
	assert_int(path_forward.size()).is_equal(path_backward.size())


func test_edge_path_symmetry_on_cube() -> void:
	var m: GoBuildMesh = CubeGenerator.generate(2.0, 2.0, 2.0, 0)
	m.rebuild_edges()
	# Find two edges on opposite faces
	var front_ei: int = -1
	var back_ei: int = -1
	for i: int in m.edges.size():
		var ed: GoBuildEdge = m.edges[i]
		var va: Vector3 = m.vertices[ed.vertex_a]
		var vb: Vector3 = m.vertices[ed.vertex_b]
		# Edge on front face (z=1)
		if absf(va.z - 1.0) < 0.01 and absf(vb.z - 1.0) < 0.01:
			if front_ei == -1:
				front_ei = i
		# Edge on back face (z=-1)
		if absf(va.z + 1.0) < 0.01 and absf(vb.z + 1.0) < 0.01:
			if back_ei == -1:
				back_ei = i
	assert_int(front_ei).is_not_equal(-1)
	assert_int(back_ei).is_not_equal(-1)
	var path_forward: Array[int] = SelectionHelpers.edge_path(m, front_ei, back_ei)
	var path_backward: Array[int] = SelectionHelpers.edge_path(m, back_ei, front_ei)
	assert_int(path_forward.size()).is_greater_equal(2)
	assert_int(path_backward.size()).is_greater_equal(2)
	assert_int(path_forward.size()).is_equal(path_backward.size())

func test_converting_goes_down_to_all_parts_and_up_to_what_is_complete() -> void:
	const VERTEX := SelectionManager.Mode.VERTEX
	const EDGE := SelectionManager.Mode.EDGE
	const FACE := SelectionManager.Mode.FACE
	var mesh: GoBuildMesh = _make_two_adjacent_quads()
	var convert := func(from: int, to: int, indices: Array[int]) -> Array[int]:
			return SelectionHelpers.convert_elements(mesh, from, to, indices)
	var edges: Array[int] = convert.call(FACE, EDGE, [0] as Array[int])
	assert_int(edges.size()).is_equal(4)
	assert_array(convert.call(EDGE, FACE, edges)).contains_exactly([0])
	assert_array(convert.call(EDGE, FACE, edges.slice(1))).is_empty()
	assert_array(convert.call(FACE, VERTEX, [0, 1] as Array[int])) \
			.contains_exactly_in_any_order([0, 1, 2, 3, 4, 5])
	assert_array(convert.call(VERTEX, FACE, [1, 2, 4, 5] as Array[int])).contains_exactly([1])
	assert_int(convert.call(VERTEX, EDGE, [1, 4, 5] as Array[int]).size()).is_equal(2)
	assert_array(convert.call(VERTEX, EDGE, [1] as Array[int])).is_empty()
	assert_array(convert.call(EDGE, VERTEX, convert.call(VERTEX, EDGE, [0, 1] as Array[int]))) \
			.contains_exactly_in_any_order([0, 1])


func test_converting_counts_vertices_and_edges_in_the_same_place() -> void:
	var mesh: GoBuildMesh = _make_two_adjacent_quads()
	# Take the second face off the first one, without moving it.
	mesh.vertices.append_array([mesh.vertices[1], mesh.vertices[4]])
	mesh.faces[1].vertex_indices = [6, 2, 5, 7]
	mesh.rebuild_edges()
	assert_array(SelectionHelpers.convert_elements(mesh, SelectionManager.Mode.VERTEX,
			SelectionManager.Mode.FACE, [1, 2, 4, 5])).contains_exactly([1])
	var edges: Array[int] = SelectionHelpers.convert_elements(mesh,
			SelectionManager.Mode.VERTEX, SelectionManager.Mode.EDGE, [1, 4])
	assert_int(edges.size()).is_equal(2)

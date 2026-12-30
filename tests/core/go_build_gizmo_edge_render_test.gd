## Open-edge (boundary) rendering tests — GdUnit4
##
## Open edges only get their own colours while a face or an edge is actually selected.
## The methods tested here are static: a gizmo can only be created inside the editor.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _GIZMO_SCRIPT := preload("res://addons/go_build/core/go_build_gizmo.gd")
const _SEL_MGR_SCRIPT := preload("res://addons/go_build/core/selection_manager.gd")


func test_a_prism_is_eighteen_vertices() -> void:
	var verts: PackedVector3Array = GoBuildGizmo._edge_prism_tris(
			Vector3.ZERO, Vector3(1.0, 0.0, 0.0), 0.01, 0.02, Vector3.BACK)
	assert_int(verts.size()).is_equal(18)


func test_an_open_edge_points_into_its_face_from_both_directions() -> void:
	var mesh := PlaneGenerator.generate(2.0, 2.0)
	for edge: GoBuildEdge in mesh.edges:
		var middle: Vector3 = (mesh.vertices[edge.vertex_a] + mesh.vertices[edge.vertex_b]) * 0.5
		assert_vector(mesh.direction_into_face(edge)).is_equal_approx(
				-middle.normalized(), Vector3.ONE * 1e-4)


# ---------------------------------------------------------------------------
# Gating: only while a face or edge is selected
# ---------------------------------------------------------------------------

func _sel(mode: SelectionManager.Mode) -> SelectionManager:
	var sel := SelectionManager.new()
	sel.set_mode(mode)
	return sel


func test_object_mode_does_not_style_open_edges() -> void:
	var sel := _sel(SelectionManager.Mode.OBJECT)
	assert_bool(GoBuildGizmo._should_style_open_edges(sel)).is_false()


func test_edge_mode_with_no_selection_does_not_style_open_edges() -> void:
	var sel := _sel(SelectionManager.Mode.EDGE)
	assert_bool(GoBuildGizmo._should_style_open_edges(sel)).is_false()


func test_edge_mode_with_a_selected_edge_styles_open_edges() -> void:
	var sel := _sel(SelectionManager.Mode.EDGE)
	sel.select_edge(0)
	assert_bool(GoBuildGizmo._should_style_open_edges(sel)).is_true()


func test_face_mode_with_no_selection_does_not_style_open_edges() -> void:
	var sel := _sel(SelectionManager.Mode.FACE)
	assert_bool(GoBuildGizmo._should_style_open_edges(sel)).is_false()


func test_face_mode_with_a_selected_face_styles_open_edges() -> void:
	var sel := _sel(SelectionManager.Mode.FACE)
	sel.select_face(0)
	assert_bool(GoBuildGizmo._should_style_open_edges(sel)).is_true()


## Vertex mode has no face or edge selection to gate on, so it never styles
## open edges even with vertices selected.
func test_vertex_mode_never_styles_open_edges() -> void:
	var sel := _sel(SelectionManager.Mode.VERTEX)
	sel.select_vertex(0)
	assert_bool(GoBuildGizmo._should_style_open_edges(sel)).is_false()


## Changing mode clears every element set, so styling switches back off with it.
func test_leaving_edge_mode_stops_styling_open_edges() -> void:
	var sel := _sel(SelectionManager.Mode.EDGE)
	sel.select_edge(0)
	assert_bool(GoBuildGizmo._should_style_open_edges(sel)).is_true()
	sel.set_mode(SelectionManager.Mode.VERTEX)
	assert_bool(GoBuildGizmo._should_style_open_edges(sel)).is_false()


func test_clearing_the_selection_stops_styling_open_edges() -> void:
	var sel := _sel(SelectionManager.Mode.EDGE)
	sel.select_edge(0)
	sel.clear()
	assert_bool(GoBuildGizmo._should_style_open_edges(sel)).is_false()


# ---------------------------------------------------------------------------
# Tint of selected faces
# ---------------------------------------------------------------------------

func test_the_tint_is_nearer_to_the_camera_in_the_same_place_of_the_view() -> void:
	var camera: Camera3D = auto_free(Camera3D.new())
	add_child(camera)
	camera.look_at_from_position(Vector3(3.0, 4.0, 5.0), Vector3.ZERO)
	var points := PackedVector3Array([Vector3(1.0, 0.0, 0.5), Vector3(-2.0, 1.0, 0.0)])
	for projection: Camera3D.ProjectionType in [
			Camera3D.PROJECTION_PERSPECTIVE, Camera3D.PROJECTION_ORTHOGONAL]:
		camera.projection = projection
		var lifted: PackedVector3Array = GoBuildGizmo._lifted(points, camera)
		for i: int in points.size():
			var from: Vector3 = camera.to_local(points[i])
			var to: Vector3 = camera.to_local(lifted[i])
			assert_float(to.z).is_greater(from.z + 1e-4)
			assert_vector(camera.unproject_position(lifted[i])).is_equal_approx(
					camera.unproject_position(points[i]), Vector2.ONE * 0.01)

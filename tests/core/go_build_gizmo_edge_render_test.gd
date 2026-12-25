## Open-edge (boundary) rendering tests — GdUnit4
##
## Tests for the dashed-ribbon geometry [GoBuildGizmo] builds for open edges,
## covering:
##   dash count   — periodic segmentation, and no off-by-one on an edge whose
##                  length is an exact multiple of the dash period.
##   small edges  — an edge shorter than one dash is drawn solid rather than
##                  disappearing, which is when a hole is easiest to miss.
##   the cap      — dash size scales with the camera, so a long edge viewed
##                  close up must not emit an unbounded vertex buffer.
##   containment  — dashes stay within the edge they belong to.
##   gating       — the dashed styling only appears while a face or an edge
##                  is actually selected.
##
## The methods tested here are static: a gizmo can only be created inside the
## editor.  Each prism is 3 quads x 6 vertices = 18 vertices.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _CONSTANTS_SCRIPT := preload("res://addons/go_build/core/go_build_constants.gd")
const _GIZMO_SCRIPT := preload("res://addons/go_build/core/go_build_gizmo.gd")
const _SEL_MGR_SCRIPT := preload("res://addons/go_build/core/selection_manager.gd")

## Vertices emitted per prism by [method GoBuildGizmo._edge_prism_tris].
const _VERTS_PER_PRISM: int = 18

const _DASH: float = GoBuildConstants.EDGE_BOUNDARY_DASH_LEN
const _GAP: float = GoBuildConstants.EDGE_BOUNDARY_GAP_LEN
const _MAX_DASHES: int = GoBuildConstants.EDGE_BOUNDARY_MAX_DASHES


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Number of prisms in a dashed run of [param length] units at [param scale].
func _dash_count(length: float, scale: float = 1.0) -> int:
	var verts: PackedVector3Array = GoBuildGizmo._edge_dashed_prism_tris(
			Vector3.ZERO, Vector3(length, 0.0, 0.0), 0.01, Vector3.BACK,
			_DASH * scale, _GAP * scale)
	return verts.size() / _VERTS_PER_PRISM


# ---------------------------------------------------------------------------
# Dash segmentation
# ---------------------------------------------------------------------------

func test_a_solid_prism_is_eighteen_vertices() -> void:
	var verts: PackedVector3Array = GoBuildGizmo._edge_prism_tris(
			Vector3.ZERO, Vector3(1.0, 0.0, 0.0), 0.01, Vector3.BACK)
	assert_int(verts.size()).is_equal(_VERTS_PER_PRISM)


## A unit edge at period 0.1 is exactly ten dashes.  Accumulating the walk
## position instead of indexing it drifts by a float ulp and yields eleven.
func test_unit_edge_is_ten_dashes_with_no_off_by_one() -> void:
	assert_int(_dash_count(1.0)).is_equal(10)


func test_half_length_edge_is_half_the_dashes() -> void:
	assert_int(_dash_count(0.5)).is_equal(5)


func test_dash_output_is_always_whole_prisms() -> void:
	for length: float in [0.13, 0.5, 1.0, 3.7, 12.0]:
		var verts: PackedVector3Array = GoBuildGizmo._edge_dashed_prism_tris(
				Vector3.ZERO, Vector3(length, 0.0, 0.0), 0.01, Vector3.BACK,
				_DASH, _GAP)
		assert_int(verts.size() % _VERTS_PER_PRISM).is_equal(0)


# ---------------------------------------------------------------------------
# Small and degenerate edges
# ---------------------------------------------------------------------------

func test_a_zero_length_edge_emits_nothing() -> void:
	var verts: PackedVector3Array = GoBuildGizmo._edge_dashed_prism_tris(
			Vector3.ZERO, Vector3.ZERO, 0.01, Vector3.BACK, _DASH, _GAP)
	assert_int(verts.size()).is_equal(0)


## An open edge shorter than one dash must still be drawn, solid, rather than
## vanishing — a hole on a small edge is the easiest kind to overlook.
func test_an_edge_shorter_than_one_dash_is_drawn_solid() -> void:
	assert_int(_dash_count(_DASH * 0.5)).is_equal(1)


func test_an_edge_of_exactly_one_dash_is_drawn_solid() -> void:
	assert_int(_dash_count(_DASH)).is_equal(1)


func test_a_zero_dash_length_falls_back_to_a_solid_ribbon() -> void:
	var verts: PackedVector3Array = GoBuildGizmo._edge_dashed_prism_tris(
			Vector3.ZERO, Vector3(1.0, 0.0, 0.0), 0.01, Vector3.BACK, 0.0, _GAP)
	assert_int(verts.size()).is_equal(_VERTS_PER_PRISM)


# ---------------------------------------------------------------------------
# Dash cap
# ---------------------------------------------------------------------------

func test_a_long_edge_is_capped() -> void:
	assert_int(_dash_count(1000.0)).is_equal(_MAX_DASHES)


## Closing the camera in shrinks the gizmo scale, and with it the dash size.
## Without a ceiling this is where the vertex count runs away.
func test_a_tiny_gizmo_scale_stays_capped() -> void:
	assert_int(_dash_count(1.0, 0.01)).is_equal(_MAX_DASHES)
	assert_int(_dash_count(50.0, 0.001)).is_equal(_MAX_DASHES)


func test_no_length_and_scale_combination_exceeds_the_cap() -> void:
	for length: float in [0.5, 1.0, 50.0, 1000.0]:
		for scale: float in [0.001, 0.01, 0.25, 1.0, 4.0]:
			assert_int(_dash_count(length, scale)).is_less_equal(_MAX_DASHES)


func test_a_coarse_scale_still_produces_a_gap() -> void:
	assert_int(_dash_count(1.0, 4.0)).is_greater(1)


# ---------------------------------------------------------------------------
# Containment
# ---------------------------------------------------------------------------

## Dashes must stay inside the edge they belong to — an overshoot would poke
## past the corner into the neighbouring face.
func test_dashes_stay_within_the_edge() -> void:
	var hw: float = 0.01
	var length: float = 1.0
	var verts: PackedVector3Array = GoBuildGizmo._edge_dashed_prism_tris(
			Vector3.ZERO, Vector3(length, 0.0, 0.0), hw, Vector3.BACK, _DASH, _GAP)
	assert_int(verts.size()).is_greater(0)
	for v: Vector3 in verts:
		assert_float(v.x).is_greater_equal(-hw - 0.001)
		assert_float(v.x).is_less_equal(length + hw + 0.001)


func test_the_first_dash_starts_at_the_edge_origin() -> void:
	var verts: PackedVector3Array = GoBuildGizmo._edge_dashed_prism_tris(
			Vector3.ZERO, Vector3(1.0, 0.0, 0.0), 0.01, Vector3.BACK, _DASH, _GAP)
	var min_x: float = verts[0].x
	for v: Vector3 in verts:
		min_x = minf(min_x, v.x)
	assert_float(min_x).is_less_equal(0.001)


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

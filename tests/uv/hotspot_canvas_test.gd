## GdUnit4 tests for [GoBuildHotspotCanvas]: drawing, moving, resizing and selecting parts.
@tool
extends GdUnitTestSuite

const _LAYOUT_SCRIPT := preload("res://addons/go_build/uv/go_build_hotspot_layout.gd")
const _CANVAS_SCRIPT := preload("res://addons/go_build/uv/go_build_hotspot_canvas.gd")

var _drawn: Array[Rect2i] = []
var _dragged: Array[Dictionary] = []


## A canvas where one unit of a sheet of 400 × 400 units is one pixel, from the top left.
func _canvas(areas: Array[Rect2i] = []) -> GoBuildHotspotCanvas:
	var canvas := GoBuildHotspotCanvas.new()
	add_child(canvas)
	auto_free(canvas)
	canvas.size = Vector2(400, 400)
	canvas._zoom = 400.0
	canvas._pan = Vector2(-200, -200)
	canvas.layout = GoBuildHotspotLayout.new()
	canvas.layout.resolution = Vector2i(400, 400)
	for area: Rect2i in areas:
		var part := GoBuildHotspotRect.new()
		part.area = area
		canvas.layout.parts.append(part)
	_drawn.clear()
	_dragged.clear()
	canvas.part_drawn.connect(func(area: Rect2i) -> void: _drawn.append(area))
	canvas.parts_dragged.connect(func(moved: Dictionary) -> void: _dragged.append(moved))
	return canvas


func _button(canvas: Control, at: Vector2, pressed: bool, ctrl: bool, shift: bool,
		index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	event.position = at
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	canvas._gui_input(event)


func _move(canvas: Control, at: Vector2, ctrl: bool = false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.ctrl_pressed = ctrl
	canvas._gui_input(event)


func _drag(canvas: Control, from: Vector2, to: Vector2, ctrl: bool = false) -> void:
	_button(canvas, from, true, ctrl, false)
	_move(canvas, to, ctrl)
	_button(canvas, to, false, ctrl, false)


func _click(canvas: Control, at: Vector2, shift: bool = false) -> void:
	_button(canvas, at, true, false, shift)
	_button(canvas, at, false, false, shift)


func test_a_new_part_snaps_to_the_grid_unless_ctrl_is_held() -> void:
	var canvas := _canvas()
	_drag(canvas, Vector2(15, 99), Vector2(66, 30))
	_drag(canvas, Vector2(15, 99), Vector2(66, 30), true)
	assert_array(_drawn).is_equal([Rect2i(16, 32, 48, 64), Rect2i(15, 30, 51, 69)])


func test_a_part_can_reach_the_end_of_a_sheet_that_the_grid_does_not_divide() -> void:
	var canvas := _canvas()
	canvas.snap_step = 64
	_drag(canvas, Vector2(320, 320), Vector2(500, 397))
	assert_array(_drawn).is_equal([Rect2i(320, 320, 80, 80)])


func test_a_drag_that_covers_nothing_or_is_cancelled_draws_no_part() -> void:
	var canvas := _canvas()
	_drag(canvas, Vector2(100, 100), Vector2(200, 101))
	_button(canvas, Vector2(10, 10), true, false, false)
	_move(canvas, Vector2(200, 200))
	_button(canvas, Vector2(200, 200), true, false, false, MOUSE_BUTTON_RIGHT)
	_button(canvas, Vector2(200, 200), false, false, false)
	assert_array(_drawn).is_empty()


func test_selected_parts_move_together_and_stay_on_the_sheet() -> void:
	var canvas := _canvas([Rect2i(32, 32, 64, 64), Rect2i(200, 101, 50, 50)])
	canvas.select(canvas.layout.parts.duplicate())
	_drag(canvas, Vector2(64, 64), Vector2(84, 390))
	assert_int(_dragged.size()).is_equal(1)
	assert_that(_dragged[0][canvas.layout.parts[0]]).is_equal(Rect2i(48, 281, 64, 64))
	assert_that(_dragged[0][canvas.layout.parts[1]]).is_equal(Rect2i(216, 350, 50, 50))
	# Nothing changes before the undo step is made.
	assert_that(canvas.layout.parts[0].area).is_equal(Rect2i(32, 32, 64, 64))


func test_moving_one_way_keeps_a_part_off_the_grid_the_other_way() -> void:
	var canvas := _canvas([Rect2i(33, 35, 64, 64)])
	_drag(canvas, Vector2(64, 64), Vector2(65, 164))
	assert_that(_dragged[0][canvas.layout.parts[0]]).is_equal(Rect2i(33, 128, 64, 64))


func test_edges_and_corners_resize_but_never_turn_a_part_inside_out() -> void:
	var canvas := _canvas([Rect2i(64, 64, 128, 128)])
	var part: GoBuildHotspotRect = canvas.layout.parts[0]
	_drag(canvas, Vector2(190, 128), Vector2(255, 300))
	assert_that(_dragged[-1][part]).is_equal(Rect2i(64, 64, 192, 128))
	_drag(canvas, Vector2(66, 66), Vector2(33, 17))
	assert_that(_dragged[-1][part]).is_equal(Rect2i(32, 16, 160, 176))
	_drag(canvas, Vector2(66, 128), Vector2(390, 128))
	assert_that(_dragged[-1][part]).is_equal(Rect2i(176, 64, 16, 128))


func test_zooming_during_a_drag_keeps_its_start() -> void:
	var canvas := _canvas()
	_button(canvas, Vector2(64, 64), true, false, false)
	_move(canvas, Vector2(80, 80))
	_button(canvas, Vector2(300, 300), true, false, false, MOUSE_BUTTON_WHEEL_UP)
	var end: Vector2 = canvas._to_canvas(Rect2i(0, 0, 128, 192)).end
	_button(canvas, end, false, false, false)
	assert_array(_drawn).is_equal([Rect2i(64, 64, 64, 128)])


func test_a_new_part_can_start_right_beside_the_selected_one() -> void:
	var canvas := _canvas([Rect2i(64, 64, 64, 64)])
	canvas.select(canvas.layout.parts.duplicate())
	_drag(canvas, Vector2(130, 66), Vector2(192, 128))
	assert_array(_drawn).is_equal([Rect2i(128, 64, 64, 64)])
	assert_array(_dragged).is_empty()


func test_a_part_removed_during_a_drag_is_not_reported() -> void:
	var canvas := _canvas([Rect2i(0, 0, 100, 100), Rect2i(100, 100, 50, 50)])
	var kept: GoBuildHotspotRect = canvas.layout.parts[0]
	canvas.select(canvas.layout.parts.duplicate())
	_button(canvas, Vector2(50, 50), true, false, false)
	_move(canvas, Vector2(98, 50))
	canvas.layout.parts = [kept] as Array[GoBuildHotspotRect]
	canvas.refresh()
	_button(canvas, Vector2(98, 50), false, false, false)
	assert_array(_dragged[0].keys()).is_equal([kept])


func test_clicks_select_the_smallest_part_and_shift_adds() -> void:
	var canvas := _canvas([Rect2i(0, 0, 300, 300), Rect2i(100, 100, 50, 50)])
	_click(canvas, Vector2(125, 125))
	assert_array(canvas.selected).is_equal([canvas.layout.parts[1]])
	_click(canvas, Vector2(20, 20), true)
	assert_int(canvas.selected.size()).is_equal(2)
	_click(canvas, Vector2(20, 20), true)
	assert_array(canvas.selected).is_equal([canvas.layout.parts[1]])
	_click(canvas, Vector2(390, 390))
	assert_array(canvas.selected).is_empty()
	assert_array(_dragged).is_empty()


func test_a_removed_part_is_no_longer_selected() -> void:
	var canvas := _canvas([Rect2i(0, 0, 100, 100), Rect2i(100, 100, 50, 50)])
	canvas.select(canvas.layout.parts.duplicate())
	canvas.layout.parts = [canvas.layout.parts[1]] as Array[GoBuildHotspotRect]
	canvas.refresh()
	assert_array(canvas.selected).is_equal(canvas.layout.parts)


func test_the_whole_sheet_is_shown_in_its_own_shape() -> void:
	var canvas := _canvas()
	canvas.layout.sheet_size = Vector2(4, 1)
	canvas.fit_view()
	var sheet: Rect2 = canvas._to_canvas(Rect2i(0, 0, 400, 400))
	assert_float(sheet.size.x).is_equal_approx(376.0, 0.01)
	assert_float(sheet.size.y).is_equal_approx(94.0, 0.01)
	assert_vector(sheet.get_center()).is_equal_approx(Vector2(200, 200), Vector2(0.01, 0.01))

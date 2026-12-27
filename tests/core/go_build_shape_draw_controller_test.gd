## Tests for the click-by-click steps of [GoBuildShapeDrawController].
@tool
extends GdUnitTestSuite

const _DRAW_SCRIPT := preload("res://addons/go_build/core/go_build_shape_draw_controller.gd")

const _BASE := GoBuildShapeDrawController.DrawState.BASE
const _HEIGHT := GoBuildShapeDrawController.DrawState.HEIGHT

var _camera: Camera3D = null


func before_test() -> void:
	_camera = auto_free(Camera3D.new())
	add_child(_camera)
	_camera.look_at_from_position(Vector3(3, 6, 8), Vector3.ZERO)


func _make_controller(state: int) -> GoBuildShapeDrawController:
	var controller := GoBuildShapeDrawController.new()
	controller._shape_name = "Cube"
	controller._state = state
	return controller


func _press(
		controller: GoBuildShapeDrawController,
		button: MouseButton,
		is_pressed: bool = true,
) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = is_pressed
	assert_int(controller.handle_input(_camera, event)).is_equal(1)


func test_the_base_ends_with_a_click_and_not_with_a_release() -> void:
	var controller := _make_controller(_BASE)
	controller._drawn_width = 2.0
	controller._drawn_depth = 1.0
	_press(controller, MOUSE_BUTTON_LEFT, false)
	assert_int(controller.get_state()).is_equal(_BASE)
	_press(controller, MOUSE_BUTTON_LEFT)
	assert_int(controller.get_state()).is_equal(_HEIGHT)


func test_a_click_without_a_size_does_not_end_the_step() -> void:
	for state: int in [_BASE, _HEIGHT]:
		var controller := _make_controller(state)
		_press(controller, MOUSE_BUTTON_LEFT)
		assert_int(controller.get_state()).is_equal(state)


func test_the_height_starts_at_zero_where_it_was_clicked_and_follows_the_cursor() -> void:
	var controller := _make_controller(_BASE)
	controller._anchor_world = Vector3(-1, 0, -1)
	controller._drawn_width = 2.0
	var corner := Vector3(1, 0, 2)
	controller._click(_camera, _camera.unproject_position(corner))
	for height: float in [0.01, 0.5, 2.0]:
		assert_float(controller._project_height(_camera, _camera.unproject_position(
				corner + Vector3.UP * height))).is_equal_approx(height, 0.01)


func test_a_right_click_cancels_every_step() -> void:
	for state: int in [_BASE, _HEIGHT]:
		var controller := _make_controller(state)
		_press(controller, MOUSE_BUTTON_RIGHT)
		assert_bool(controller.is_active()).is_false()


func test_the_wheel_raises_a_wall_point_that_is_held_and_not_the_next_ones() -> void:
	var controller := _make_controller(GoBuildShapeDrawController.DrawState.PLAN)
	controller._shape_name = "Wall"
	controller._plan.add_point(Vector3(-9, 0, -9))
	controller._plan.add_point(Vector3(1, 0, 0))
	controller._held_places = controller._plan.find_point(Vector3(1, 0, 0))
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.shift_pressed = true
	wheel.pressed = true
	wheel.position = _camera.unproject_position(Vector3(1, 0, 0))
	for i: int in 2:
		controller.handle_input(_camera, wheel)
	var raised := Vector3(1, controller.grid.size() * 2.0, 0)
	assert_vector(controller._plan.last_point()).is_equal_approx(raised, Vector3.ONE * 1e-4)
	assert_float(controller._ground_offset()).is_equal(0.0)
	# The mouse is not on the point any more, but does not pull it back.
	var motion := InputEventMouseMotion.new()
	motion.position = wheel.position
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	controller._drag_plan(_camera, motion)
	assert_vector(controller._plan.last_point()).is_equal_approx(raised, Vector3.ONE * 1e-4)
	controller._plan.undo()
	assert_vector(controller._plan.last_point()).is_equal(Vector3(1, 0, 0))

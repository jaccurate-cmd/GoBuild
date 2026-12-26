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

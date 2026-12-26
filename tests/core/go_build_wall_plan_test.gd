## GdUnit4 tests for [GoBuildWallPlan].
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order, per the self-preload rule.
const _PLAN_SCRIPT := preload("res://addons/go_build/core/go_build_wall_plan.gd")

const _A := Vector3(0, 0, 0)
const _B := Vector3(4, 0, 0)
const _C := Vector3(4, 0, 4)

var _plan: GoBuildWallPlan


func before_test() -> void:
	_plan = GoBuildWallPlan.new()


func _add(points: Array) -> void:
	for point: Vector3 in points:
		_plan.add_point(point)


func test_the_first_point_closes_a_room_and_the_next_begins_a_line() -> void:
	_add([_A, _B, _C])
	assert_bool(_plan.is_drawing()).is_true()
	_add([_A])
	assert_bool(_plan.is_drawing()).is_false()
	_add([_B, Vector3(2, 0, 2)])
	assert_array(Array(_plan.lines[0])).is_equal([_A, _B, _C, _A])
	assert_array(Array(_plan.lines[1])).is_equal([_B, Vector3(2, 0, 2)])


func test_a_double_click_ends_the_line() -> void:
	_add([_A, _B, _B])
	assert_bool(_plan.is_drawing()).is_false()
	assert_array(Array(_plan.lines[0])).is_equal([_A, _B])
	# One on its own leaves nothing behind.
	_add([_C, _C])
	assert_int(_plan.lines.size()).is_equal(1)


func test_points_can_be_taken_back() -> void:
	_add([_A, _B, _C, _A])
	_plan.remove_point()
	assert_bool(_plan.is_drawing()).is_true()
	assert_vector(_plan.last_point()).is_equal(_C)
	for i: int in 5:
		_plan.remove_point()
	assert_array(_plan.lines).is_empty()
	assert_bool(_plan.is_drawing()).is_false()


func test_preview_does_not_change_the_plan() -> void:
	_add([_A])
	assert_bool(_plan.has_walls()).is_false()
	assert_array(Array(_plan.preview(_B)[0])).is_equal([_A, _B])
	assert_int(_plan.lines[0].size()).is_equal(1)
	_add([_B])
	assert_bool(_plan.has_walls()).is_true()
	_plan.end_line()
	assert_array(Array(_plan.preview(_C)[0])).is_equal([_A, _B])

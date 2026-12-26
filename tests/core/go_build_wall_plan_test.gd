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


func test_moving_a_point_keeps_rooms_and_junctions_joined() -> void:
	var to := Vector3(-1, 0, -1)
	_add([_A, _B, _C, _A, _A, Vector3(2, 0, 2)])
	var places: Array[Vector2i] = _plan.find_point(_A)
	assert_int(places.size()).is_equal(3)
	assert_int(_plan.points(places).size()).is_equal(3)
	_plan.begin_move()
	# On its way it passes another point, which must not come along.
	_plan.move_point(places, _B)
	_plan.move_point(places, to)
	assert_array(Array(_plan.lines[0])).is_equal([to, _B, _C, to])
	assert_array(Array(_plan.lines[1])).is_equal([to, Vector3(2, 0, 2)])
	_plan.undo()
	assert_array(Array(_plan.lines[0])).is_equal([_A, _B, _C, _A])
	assert_array(Array(_plan.lines[1])).is_equal([_A, Vector3(2, 0, 2)])


func test_undo_takes_back_every_kind_of_step() -> void:
	_add([_A, _B, _C])
	_plan.remove_point()
	_plan.undo()
	assert_int(_plan.lines[0].size()).is_equal(3)
	_plan.end_line()
	_plan.undo()
	assert_bool(_plan.is_drawing()).is_true()
	_add([_A])
	_plan.undo()
	assert_bool(_plan.is_drawing()).is_true()
	for i: int in 5:
		_plan.undo()
	assert_array(_plan.lines).is_empty()
	assert_bool(_plan.is_drawing()).is_false()


func test_a_bent_wall_is_a_curve_through_its_handle() -> void:
	_add([_A, _B, _C])
	var by := Vector3(0, 0, -1)
	_plan.set_bend(Vector2i(0, 0), by)
	var line: PackedVector3Array = _plan.with_curves(_plan.lines, 4)[0]
	assert_int(line.size()).is_equal(6)
	assert_vector(line[0]).is_equal(_A)
	assert_vector(line[2]).is_equal_approx(Vector3(2, 0, -1), Vector3.ONE * 1e-5)
	assert_vector(line[4]).is_equal(_B)
	assert_vector(line[5]).is_equal(_C)
	# The wall to the cursor is straight.
	assert_int(_plan.with_curves(_plan.preview(_A), 4)[0].size()).is_equal(7)


func test_bends_go_with_their_walls_and_can_be_undone() -> void:
	_add([_A, _B, _C])
	var wall := Vector2i(0, 1)
	_plan.begin_move()
	_plan.set_bend(wall, Vector3.RIGHT)
	_plan.remove_point()
	_add([_C])
	assert_vector(_plan.bend(wall)).is_equal(Vector3.ZERO)
	_plan.undo()
	_plan.undo()
	assert_vector(_plan.bend(wall)).is_equal(Vector3.RIGHT)
	_plan.undo()
	assert_vector(_plan.bend(wall)).is_equal(Vector3.ZERO)
	for i: int in 5:
		_plan.remove_point()
	assert_array(_plan.bends).is_empty()


func test_a_step_straight_up_is_not_a_wall_to_build() -> void:
	_add([_A, _A + Vector3.UP])
	assert_bool(_plan.has_walls()).is_false()
	_add([_B])
	assert_bool(_plan.has_walls()).is_true()

## The lines drawn so far with the wall tool.
@tool
class_name GoBuildWallPlan
extends RefCounted

## Every line as a [PackedVector3Array].  One that ends where it began is closed.
var lines: Array[PackedVector3Array] = []

## For each point of [member lines], how far the middle of the wall that begins there is
## bent away from the straight line.  The last one of a line is not used.
var bends: Array[PackedVector3Array] = []

var _is_drawing: bool = false

## Earlier states, each as [code][lines, bends, is_drawing][/code].
var _history: Array[Array] = []


## Whether the next point goes on with the last line.
func is_drawing() -> bool:
	return _is_drawing


## Go on with the line, or begin a new one.  A line ends at a point that was there before, so
## going back to the first one closes a room, and a double click ends the line.
func add_point(point: Vector3) -> void:
	_remember()
	if not _is_drawing:
		lines.append(PackedVector3Array([point]))
		bends.append(PackedVector3Array([Vector3.ZERO]))
		_is_drawing = true
		return
	var is_known: bool = points().has(point)
	if point != last_point():
		var line: PackedVector3Array = lines[-1]
		line.append(point)
		lines[-1] = line
		_resize_last_bends()
	if is_known:
		_end_line()


func end_line() -> void:
	_remember()
	_end_line()


func _end_line() -> void:
	if _is_drawing and lines[-1].size() < 2:
		lines.pop_back()
		bends.pop_back()
	_is_drawing = false


## Take back the last point, and go on from the one before it.
func remove_point() -> void:
	if lines.is_empty():
		return
	_remember()
	var line: PackedVector3Array = lines.pop_back()
	line.resize(line.size() - 1)
	if line.is_empty():
		bends.pop_back()
	else:
		lines.append(line)
		_resize_last_bends()
	_is_drawing = not lines.is_empty()


## Take back the last change, whatever it was.
func undo() -> void:
	if not _history.is_empty():
		var state: Array = _history.pop_back()
		lines = state[0]
		bends = state[1]
		_is_drawing = state[2]


func _remember() -> void:
	# Lines are shared otherwise.
	_history.append([lines.duplicate(true), bends.duplicate(true), _is_drawing])


## Fit the bends to the last line, whose newest wall is straight.
func _resize_last_bends() -> void:
	var bent: PackedVector3Array = bends[-1]
	bent.resize(lines[-1].size())
	bent[-1] = Vector3.ZERO
	bends[-1] = bent


## Everywhere [param point] is in the plan, as line and index.  It is there twice if it closes
## a room, for example.
func find_point(point: Vector3) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for i: int in lines.size():
		for k: int in lines[i].size():
			if lines[i][k] == point:
				result.append(Vector2i(i, k))
	return result


## The first point of every wall, as line and index.
func walls() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for i: int in lines.size():
		for k: int in lines[i].size() - 1:
			result.append(Vector2i(i, k))
	return result


## The middle of a wall from [method walls], if it were straight.
func middle(wall: Vector2i) -> Vector3:
	return (lines[wall.x][wall.y] + lines[wall.x][wall.y + 1]) * 0.5


func bend(wall: Vector2i) -> Vector3:
	return bends[wall.x][wall.y]


## Bend a wall into a curve whose middle is [param by] from where it would be if straight.
func set_bend(wall: Vector2i, by: Vector3) -> void:
	var bent: PackedVector3Array = bends[wall.x]
	bent[wall.y] = by
	bends[wall.x] = bent


## Begin moving points or bending walls, so that [method undo] takes it back at once.
func begin_move() -> void:
	_remember()


## Move all of [param places], from [method find_point], to [param to].
func move_point(places: Array[Vector2i], to: Vector3) -> void:
	for place: Vector2i in places:
		var line: PackedVector3Array = lines[place.x]
		line[place.y] = to
		lines[place.x] = line


func last_point() -> Vector3:
	return lines[-1][-1]


## All points, except those at [param without].
func points(without: Array[Vector2i] = []) -> PackedVector3Array:
	var result := PackedVector3Array()
	for i: int in lines.size():
		for k: int in lines[i].size():
			if not without.has(Vector2i(i, k)):
				result.append(lines[i][k])
	return result


## [member lines] as they would be with [param cursor] as the next point.
func preview(cursor: Vector3) -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = lines.duplicate()
	if _is_drawing:
		result[-1] = lines[-1] + PackedVector3Array([cursor])
	return result


## [param plain], which is [member lines] or a [method preview], with each bent wall as
## [param segments] straight ones.
func with_curves(plain: Array[PackedVector3Array], segments: int) -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = []
	for i: int in plain.size():
		var line := PackedVector3Array()
		for k: int in plain[i].size():
			line.append(plain[i][k])
			if k >= bends[i].size() or bends[i][k] == Vector3.ZERO:
				continue
			var from: Vector3 = plain[i][k]
			var to: Vector3 = plain[i][k + 1]
			# A quadratic curve is halfway to its control point in the middle.
			var control: Vector3 = (from + to) * 0.5 + bends[i][k] * 2.0
			for step: int in range(1, segments):
				var t: float = float(step) / segments
				line.append(from.lerp(control, t).lerp(control.lerp(to, t), t))
		result.append(line)
	return result


## Whether there is anything to build.  A step straight up is not a wall.
func has_walls() -> bool:
	return walls().any(func(wall: Vector2i) -> bool:
			var way: Vector3 = lines[wall.x][wall.y + 1] - lines[wall.x][wall.y]
			return way.x != 0.0 or way.z != 0.0)

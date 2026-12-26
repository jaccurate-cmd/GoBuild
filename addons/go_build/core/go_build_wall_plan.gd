## The lines drawn so far with the wall tool.
@tool
class_name GoBuildWallPlan
extends RefCounted

## Every line as a [PackedVector3Array].  One that ends where it began is closed.
var lines: Array[PackedVector3Array] = []

var _is_drawing: bool = false

## Earlier states, each as [code][lines, is_drawing][/code].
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
		_is_drawing = true
		return
	var is_known: bool = points().has(point)
	if point != last_point():
		var line: PackedVector3Array = lines[-1]
		line.append(point)
		lines[-1] = line
	if is_known:
		_end_line()


func end_line() -> void:
	_remember()
	_end_line()


func _end_line() -> void:
	if _is_drawing and lines[-1].size() < 2:
		lines.pop_back()
	_is_drawing = false


## Take back the last point, and go on from the one before it.
func remove_point() -> void:
	if lines.is_empty():
		return
	_remember()
	var line: PackedVector3Array = lines.pop_back()
	line.resize(line.size() - 1)
	if not line.is_empty():
		lines.append(line)
	_is_drawing = not lines.is_empty()


## Take back the last change, whatever it was.
func undo() -> void:
	if not _history.is_empty():
		var state: Array = _history.pop_back()
		lines = state[0]
		_is_drawing = state[1]


func _remember() -> void:
	_history.append([lines.duplicate(true), _is_drawing])   # Lines are shared otherwise.


## Everywhere [param point] is in the plan, as line and index.  It is there twice if it closes
## a room, for example.
func find_point(point: Vector3) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for i: int in lines.size():
		for k: int in lines[i].size():
			if lines[i][k] == point:
				result.append(Vector2i(i, k))
	return result


## Begin moving points, so that [method undo] takes back the whole move at once.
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


## Whether there is anything to build.
func has_walls() -> bool:
	return lines.any(func(line: PackedVector3Array) -> bool: return line.size() > 1)

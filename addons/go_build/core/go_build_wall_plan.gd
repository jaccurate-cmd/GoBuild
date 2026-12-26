## The lines drawn so far with the wall tool.
@tool
class_name GoBuildWallPlan
extends RefCounted

## Every line as a [PackedVector3Array].  One that ends where it began is closed.
var lines: Array[PackedVector3Array] = []

var _is_drawing: bool = false


## Whether the next point goes on with the last line.
func is_drawing() -> bool:
	return _is_drawing


## Go on with the line, or begin a new one.  A line ends at a point that was there before, so
## going back to the first one closes a room, and a double click ends the line.
func add_point(point: Vector3) -> void:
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
		end_line()


func end_line() -> void:
	if _is_drawing and lines[-1].size() < 2:
		lines.pop_back()
	_is_drawing = false


## Take back the last point, and go on from the one before it.
func remove_point() -> void:
	if lines.is_empty():
		return
	var line: PackedVector3Array = lines.pop_back()
	line.resize(line.size() - 1)
	if not line.is_empty():
		lines.append(line)
	_is_drawing = not lines.is_empty()


func last_point() -> Vector3:
	return lines[-1][-1]


func points() -> PackedVector3Array:
	var result := PackedVector3Array()
	for line: PackedVector3Array in lines:
		result.append_array(line)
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

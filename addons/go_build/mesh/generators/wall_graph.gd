## The floor plan of a [WallGenerator]: walls between nodes, seen from above.
##
## Walls that cross, touch or overlap are divided, so that they only ever meet at nodes.
## Points are [code](x, z)[/code].
class_name WallGraph
extends RefCounted

var nodes := PackedVector2Array()

## Each wall as the indices of its two nodes.
var walls: Array[Vector2i] = []

## How far each of [member walls] reaches to its right, seen along its direction.
var rights: Array[float] = []

var _tolerance: float


## Points closer than [param tolerance] to a node or a wall are taken to be on it.
func _init(tolerance: float) -> void:
	_tolerance = tolerance


func add_wall(from: Vector2, to: Vector2, right: float) -> void:
	var first: int = _node_at(from)
	var last: int = _node_at(to)
	for i: int in walls.size():
		var hit: Variant = Geometry2D.segment_intersects_segment(
				nodes[first], nodes[last], nodes[walls[i].x], nodes[walls[i].y])
		if hit != null:
			_node_at(hit)

	var start: Vector2 = nodes[first]
	var way: Vector2 = nodes[last] - start
	var stops: Array[int] = [first, last]
	for i: int in nodes.size():
		var along: float = (nodes[i] - start).dot(way)
		if i != first and i != last and along > 0.0 and along < way.length_squared() \
				and _distance(nodes[i], start, nodes[last]) < _tolerance:
			stops.append(i)
	stops.sort_custom(func(a: int, b: int) -> bool:
			return (nodes[a] - start).dot(way) < (nodes[b] - start).dot(way))
	for i: int in range(1, stops.size()):
		var wall := Vector2i(stops[i - 1], stops[i])
		if wall.x != wall.y and not walls.has(wall) and not walls.has(Vector2i(wall.y, wall.x)):
			walls.append(wall)
			rights.append(right)


## The node at [param point].  Adds one if there is none, dividing the walls it is on.
func _node_at(point: Vector2) -> int:
	for i: int in nodes.size():
		if nodes[i].distance_to(point) < _tolerance:
			return i
	var node: int = nodes.size()
	var is_on_wall: bool = false
	for i: int in walls.size():
		var wall: Vector2i = walls[i]
		if _distance(point, nodes[wall.x], nodes[wall.y]) >= _tolerance:
			continue
		if not is_on_wall:
			point = Geometry2D.get_closest_point_to_segment(point, nodes[wall.x], nodes[wall.y])
			is_on_wall = true
		walls[i] = Vector2i(wall.x, node)
		walls.append(Vector2i(node, wall.y))
		rights.append(rights[i])
	nodes.append(point)
	return node


static func _distance(point: Vector2, from: Vector2, to: Vector2) -> float:
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, from, to))

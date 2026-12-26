## The floor plan of a [WallGenerator]: walls between nodes, seen from above.
##
## Walls that cross, touch or overlap are divided, so that they only ever meet at nodes.
## Points are [code](x, z)[/code].  Walls that pass each other at different heights do not meet.
class_name WallGraph
extends RefCounted

var nodes := PackedVector2Array()

## How high the walls begin at each of [member nodes].
var heights: Array[float] = []

## Each wall as the indices of its two nodes.
var walls: Array[Vector2i] = []

## How far each of [member walls] reaches to its right, seen along its direction.
var rights: Array[float] = []

var _tolerance: float


## Points closer than [param tolerance] to a node or a wall are taken to be on it.
func _init(tolerance: float) -> void:
	_tolerance = tolerance


## Add a wall that begins at the height of [param from] and ends at that of [param to].
func add_wall(from: Vector3, to: Vector3, right: float) -> void:
	var first: int = _node_at(Vector2(from.x, from.z), from.y)
	var last: int = _node_at(Vector2(to.x, to.z), to.y)
	for i: int in walls.size():
		var hit: Variant = Geometry2D.segment_intersects_segment(
				nodes[first], nodes[last], nodes[walls[i].x], nodes[walls[i].y])
		if hit == null:
			continue
		var height: float = _height_at(hit, first, last)
		if absf(height - _height_at(hit, walls[i].x, walls[i].y)) < _tolerance:
			_node_at(hit, height)

	var start: Vector2 = nodes[first]
	var way: Vector2 = nodes[last] - start
	var stops: Array[int] = [first, last]
	for i: int in nodes.size():
		var along: float = (nodes[i] - start).dot(way)
		if i != first and i != last and along > 0.0 and along < way.length_squared() \
				and _distance(nodes[i], start, nodes[last]) < _tolerance \
				and absf(heights[i] - _height_at(nodes[i], first, last)) < _tolerance:
			stops.append(i)
	stops.sort_custom(func(a: int, b: int) -> bool:
			return (nodes[a] - start).dot(way) < (nodes[b] - start).dot(way))
	for i: int in range(1, stops.size()):
		var wall := Vector2i(stops[i - 1], stops[i])
		# A step straight up has no wall of its own.
		if nodes[wall.x].is_equal_approx(nodes[wall.y]):
			continue
		if not walls.has(wall) and not walls.has(Vector2i(wall.y, wall.x)):
			walls.append(wall)
			rights.append(right)


## The node at [param point] and [param height].  Adds one if there is none, dividing the
## walls it is on.
func _node_at(point: Vector2, height: float) -> int:
	for i: int in nodes.size():
		if nodes[i].distance_to(point) < _tolerance \
				and absf(heights[i] - height) < _tolerance:
			return i
	var node: int = nodes.size()
	var is_on_wall: bool = false
	for i: int in walls.size():
		var wall: Vector2i = walls[i]
		if _distance(point, nodes[wall.x], nodes[wall.y]) >= _tolerance \
				or absf(_height_at(point, wall.x, wall.y) - height) >= _tolerance:
			continue
		if not is_on_wall:
			point = Geometry2D.get_closest_point_to_segment(point, nodes[wall.x], nodes[wall.y])
			height = _height_at(point, wall.x, wall.y)
			is_on_wall = true
		walls[i] = Vector2i(wall.x, node)
		walls.append(Vector2i(node, wall.y))
		rights.append(rights[i])
	nodes.append(point)
	heights.append(height)
	return node


## How high a wall between two nodes begins next to [param point].
func _height_at(point: Vector2, from: int, to: int) -> float:
	var way: Vector2 = nodes[to] - nodes[from]
	if way.is_zero_approx():
		return heights[from]
	var along: float = clampf((point - nodes[from]).dot(way) / way.length_squared(), 0.0, 1.0)
	return lerpf(heights[from], heights[to], along)


static func _distance(point: Vector2, from: Vector2, to: Vector2) -> float:
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, from, to))

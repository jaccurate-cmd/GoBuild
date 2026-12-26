## Generates a [GoBuildMesh] of upright walls along lines on the floor, in one piece:
## mitred at corners and joined where walls meet, cross or touch.
##
## Modelled on the Wall tool of s&box.
class_name WallGenerator
extends RefCounted

## Which part of the walls the lines are.  The outside of a line that is not closed is on its
## right.
enum Alignment { CENTER, INSIDE, OUTSIDE }

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _SMOOTH_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/auto_smooth_operation.gd")
const _GRAPH_SCRIPT := preload("res://addons/go_build/mesh/generators/wall_graph.gd")

## The furthest a corner may be from its node, in thicknesses.  Only sharp angles get there.
const _MITRE_LIMIT: float = 3.0

## Walls that turn less than this, in degrees, are shaded as one curve.
const _SMOOTH_ANGLE: float = 40.0


## [param lines] are [PackedVector3Array]s.  A line is closed if it ends where it began.  The
## walls stand on the lines: between points of different heights they are ramps, as high
## everywhere.
##
## The mesh has no faces if there is no line with two different points.
## ponytail: walls shorter than their corners can cross themselves; merge them if it comes up.
static func generate(
		lines: Array, height: float = 3.0, thickness: float = 0.2,
		alignment: Alignment = Alignment.CENTER,
		cap_top: bool = true, cap_bottom: bool = true) -> GoBuildMesh:
	var graph := WallGraph.new(thickness * 0.5)
	for line: PackedVector3Array in lines:
		var right: float = _right_of(line, thickness, alignment)
		for i: int in range(1, line.size()):
			graph.add_wall(line[i - 1], line[i], right)

	var mesh := GoBuildMesh.new()
	# The bottom vertices at the two ends of each wall, on its left and right when seen from
	# that end.  End 2 * i is at the first node of wall i, end 2 * i + 1 at the second.  The
	# vertex above each one is the next.
	var lefts: Dictionary = {}
	var rights: Dictionary = {}
	for node: int in graph.nodes.size():
		var corners: Array[int] = _add_corners(
				mesh, graph, node, height, thickness, lefts, rights)
		if corners.size() == 2 and _ends_at(graph, node).size() == 1:
			_add_face(mesh, [corners[0], corners[1], corners[1] + 1, corners[0] + 1])
		elif corners.size() >= 3:
			_add_caps(mesh, corners, cap_top, cap_bottom)

	for i: int in graph.walls.size():
		var right_a: int = rights[i * 2]
		var left_a: int = lefts[i * 2]
		var right_b: int = lefts[i * 2 + 1]
		var left_b: int = rights[i * 2 + 1]
		_add_face(mesh, [right_a, right_b, right_b + 1, right_a + 1])
		_add_face(mesh, [left_b, left_a, left_a + 1, left_b + 1])
		_add_caps(mesh, [right_a, right_b, left_b, left_a], cap_top, cap_bottom)

	var every: Array[int] = []
	every.assign(range(mesh.faces.size()))
	TextureAxes.align_to_face(mesh, every, Transform3D.IDENTITY)
	mesh.finalize()
	_smooth_curves(mesh)
	return mesh


## Shade walls that turn a little as a curve, with a texture that runs on along it.
static func _smooth_curves(mesh: GoBuildMesh) -> void:
	AutoSmoothOperation.apply(mesh, _SMOOTH_ANGLE)
	var curves: Dictionary = {}   # smooth group → its faces
	for fi: int in mesh.faces.size():
		if mesh.faces[fi].smooth_group != 0:
			curves.get_or_add(mesh.faces[fi].smooth_group, []).append(fi)
	for group: Array in curves.values():
		var face_indices: Array[int] = []
		face_indices.assign(group)
		TextureAxes.wrap_faces(mesh, face_indices)


## How far the walls of [param line] reach to the right of it.
static func _right_of(
		line: PackedVector3Array, thickness: float, alignment: Alignment) -> float:
	if alignment == Alignment.CENTER:
		return thickness * 0.5
	var area: float = 0.0   # Positive if it runs clockwise, seen from above.
	if line.size() > 3 and line[0].is_equal_approx(line[-1]):
		for i: int in range(1, line.size()):
			area += line[i - 1].x * line[i].z - line[i].x * line[i - 1].z
	return thickness if (alignment == Alignment.INSIDE) == (area <= 0.0) else 0.0


## The ends of walls at [param node], counter-clockwise as seen from above.
static func _ends_at(graph: WallGraph, node: int) -> Array[int]:
	var ends: Array[int] = []
	for i: int in graph.walls.size():
		if graph.walls[i].x == node:
			ends.append(i * 2)
		if graph.walls[i].y == node:
			ends.append(i * 2 + 1)
	ends.sort_custom(func(a: int, b: int) -> bool:
			return _way_from(graph, a).angle() > _way_from(graph, b).angle())
	return ends


## From an end of a wall to its other end.
static func _way_from(graph: WallGraph, end: int) -> Vector2:
	var wall: Vector2i = graph.walls[end / 2]
	var way: Vector2 = graph.nodes[wall.y] - graph.nodes[wall.x]
	return way if end % 2 == 0 else -way


## Add the vertices where the sides of the walls at [param node] meet, one between each two
## walls, and note them in [param lefts] and [param rights].  Returns the bottom ones,
## counter-clockwise as seen from above.
static func _add_corners(
		mesh: GoBuildMesh, graph: WallGraph, node: int, height: float, thickness: float,
		lefts: Dictionary, rights: Dictionary) -> Array[int]:
	var ends: Array[int] = _ends_at(graph, node)
	var middle: Vector2 = graph.nodes[node]
	var floor_y: float = graph.heights[node]
	var corners: Array[int] = []
	for k: int in ends.size():
		var end: int = ends[k]
		var next: int = ends[(k + 1) % ends.size()]
		var way: Vector2 = _way_from(graph, end)
		var next_way: Vector2 = _way_from(graph, next)
		var on_left: Vector2 = way.normalized().orthogonal() \
				* (thickness - _right_at(graph, end, thickness))
		var on_right: Vector2 = -next_way.normalized().orthogonal() \
				* _right_at(graph, next, thickness)
		if ends.size() == 1:
			corners.append(_add_corner(mesh, middle + on_left, floor_y, height))
			corners.append(_add_corner(mesh, middle + on_right, floor_y, height))
			lefts[end] = corners[0]
			rights[end] = corners[1]
			break
		var offset: Vector2 = on_left
		if absf(way.normalized().cross(next_way.normalized())) > 0.001:
			offset = Geometry2D.line_intersects_line(on_left, way, on_right, next_way)
			offset = offset.limit_length(minf(
					thickness * _MITRE_LIMIT, minf(way.length(), next_way.length())))
		corners.append(_add_corner(mesh, middle + offset, floor_y, height))
		lefts[end] = corners[-1]
		rights[next] = corners[-1]
	return corners


## How far a wall reaches to the right, seen from one of its ends.
static func _right_at(graph: WallGraph, end: int, thickness: float) -> float:
	var right: float = graph.rights[end / 2]
	return right if end % 2 == 0 else thickness - right


## Add a vertex on the floor and one above it.  Returns the first.
static func _add_corner(
		mesh: GoBuildMesh, point: Vector2, floor_y: float, height: float) -> int:
	mesh.vertices.append(Vector3(point.x, floor_y, point.y))
	mesh.vertices.append(Vector3(point.x, floor_y + height, point.y))
	return mesh.vertices.size() - 2


## Close the top and bottom between [param corners], counter-clockwise as seen from above.
static func _add_caps(
		mesh: GoBuildMesh, corners: Array[int], cap_top: bool, cap_bottom: bool) -> void:
	if cap_top:
		var above: Array[int] = []
		for vi: int in corners:
			above.append(vi + 1)
		_add_face(mesh, above)
	if cap_bottom:
		var below: Array[int] = corners.duplicate()
		below.reverse()
		_add_face(mesh, below)


static func _add_face(mesh: GoBuildMesh, ring: Array[int]) -> void:
	var face := GoBuildFace.new()
	face.vertex_indices = ring
	mesh.faces.append(face)

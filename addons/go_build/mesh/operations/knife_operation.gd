## Knife operation for [GoBuildMesh]: divide faces along a line of points.
##
## Holds a cut in progress on a mesh of its own.  [method begin] at a vertex or an edge, then
## go on from point to point: [method trace] finds the way to the next one over the faces the
## camera sees, and [method advance] cuts along it.  Points may lie inside faces.  As a face
## cannot have a loose edge in it, those are only cut once the line reaches an edge again.
##
## Modelled on the Edge Cut tool in s&box's Hammer, which needs a point on every edge that is
## crossed.
@tool
class_name KnifeOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _CUT_SCRIPT := preload("res://addons/go_build/mesh/operations/cut_operation.gd")

## Points closer than this count as the same, in metres.
const _TOUCH: float = 1e-4

## The least that a crossing has to be ahead, as a part of the way to the next point.
const _AHEAD: float = 1e-5


## A place on the mesh: on a vertex, or else on an edge, or else inside a face.
class Spot:
	extends RefCounted
	var position: Vector3
	var vertex: int = -1
	var edge: int = -1
	var face: int = -1


## A straight part of the cut through one face.
class Step:
	extends RefCounted
	var face: int
	var from: Spot
	var to: Spot


## How the camera looks at the mesh, in the space of the mesh.
class View:
	extends RefCounted
	var _eye: Vector3
	var _ahead: Vector3
	var _is_orthogonal: bool

	func _init(eye: Vector3, ahead: Vector3, is_orthogonal: bool) -> void:
		_eye = eye
		_ahead = ahead.normalized()
		_is_orthogonal = is_orthogonal

	func toward(point: Vector3) -> Vector3:
		return _ahead if _is_orthogonal else point - _eye


## A way over the faces: where they meet a plane.
class Line:
	extends RefCounted
	var plane: Plane

	func _init(through: Plane) -> void:
		plane = through

	func is_valid() -> bool:
		return true

	## How far along the line [param point] is, on a face with [param normal].  Only for
	## comparing points of the same face.  The way round follows from the side that
	## [member plane] faces, and is the same on every face.
	func progress(point: Vector3, normal: Vector3) -> float:
		return point.dot(plane.normal.cross(normal).normalized())

	## The progress that the line cannot go beyond.
	func limit() -> float:
		return INF


## A line that is straight on the screen, in a plane straight away from the camera.
class ScreenLine:
	extends Line
	var _view: View
	var _start: Vector3
	var _forward: Vector3
	var _along: Vector3
	var _length: float = 1.0

	func _init(view: View, start: Vector3, end: Vector3) -> void:
		_view = view
		_start = start
		_forward = view.toward(start).normalized()
		_along = (end - start).slide(_forward).normalized()
		super(Plane(_forward.cross(_along).normalized(), start))
		_length = progress(end, Vector3.ZERO)

	func is_valid() -> bool:
		return not _along.is_zero_approx() and _length > 0.0 and is_finite(_length)

	## How far along the line [param point] is seen: 0 at its start, 1 at its end.
	## Infinite if it is behind the camera.
	func progress(point: Vector3, _normal: Vector3) -> float:
		if _view._is_orthogonal:
			return (point - _start).dot(_along) / _length
		var from_eye: Vector3 = _view.toward(point)
		var depth: float = from_eye.dot(_forward)
		return from_eye.dot(_along) / depth / _length if depth > 1e-6 else INF

	func limit() -> float:
		return 1.0


## The mesh with the cut so far.
var mesh: GoBuildMesh

## The points of the cut so far, for drawing it.
var path := PackedVector3Array()

## The vertex the cut reached last, or -1 before it begins.
var _vertex: int = -1
## The points after that, all inside [member _face].
var _inner := PackedVector3Array()
var _face: int = -1

## The ends of the edges made by the cut.
var _pairs: Array[Vector2i] = []
var _is_changed: bool = false


func _init(source: GoBuildMesh) -> void:
	mesh = GoBuildMesh.new()
	mesh.keeps_topology = false
	mesh.restore_snapshot(source.take_snapshot())


## The cut so far, for [method restore].
func save() -> Dictionary:
	return {
		"mesh": mesh.take_snapshot(),
		"path": path.duplicate(),
		"_vertex": _vertex,
		"_inner": _inner.duplicate(),
		"_face": _face,
		"_pairs": _pairs.duplicate(),
		"_is_changed": _is_changed,
	}


## Go back to [param state], as returned by [method save].  It can only be used once.
func restore(state: Dictionary) -> void:
	for key: String in state:
		if key != "mesh":
			set(key, state[key])
	mesh.restore_snapshot(state["mesh"])


func has_begun() -> bool:
	return _vertex != -1


## Whether the last points are not cut yet, because they are inside a face.
func is_inside_face() -> bool:
	return not _inner.is_empty()


## Whether [member mesh] differs from the mesh it was made from.
func is_changed() -> bool:
	return _is_changed


## The edges of [member mesh] that lie on the cut.
func cut_edges() -> Array[int]:
	var result: Array[int] = []
	for pair: Vector2i in _pairs:
		var edge: int = mesh.find_edge(pair.x, pair.y)
		if edge != -1 and not result.has(edge):
			result.append(edge)
	return result


# ---------------------------------------------------------------------------
# Places
# ---------------------------------------------------------------------------

func vertex_spot(vi: int) -> Spot:
	var spot := Spot.new()
	spot.vertex = vi
	spot.position = mesh.vertices[vi]
	return spot


## The place on edge [param ei] closest to [param position]: one of its ends if that is as near.
func edge_spot(ei: int, position: Vector3) -> Spot:
	var edge: GoBuildEdge = mesh.edges[ei]
	var a: Vector3 = mesh.vertices[edge.vertex_a]
	var b: Vector3 = mesh.vertices[edge.vertex_b]
	var spot := Spot.new()
	spot.edge = ei
	spot.position = Geometry3D.get_closest_point_to_segment(position, a, b)
	if spot.position.distance_to(a) < _TOUCH:
		return vertex_spot(edge.vertex_a)
	if spot.position.distance_to(b) < _TOUCH:
		return vertex_spot(edge.vertex_b)
	return spot


## The place at [param position] on face [param fi], or [code]null[/code] if it is outside.
func face_spot(fi: int, position: Vector3) -> Spot:
	for ei: int in mesh.edges_of_face(fi):
		var on_edge: Spot = edge_spot(ei, position)
		if on_edge.position.distance_to(position) < _TOUCH:
			return on_edge
	if not _contains(fi, position):
		return null
	var spot := Spot.new()
	spot.face = fi
	spot.position = position
	return spot


# ---------------------------------------------------------------------------
# Cutting
# ---------------------------------------------------------------------------

## Begin at [param spot], which has to be a vertex or on an edge.  Returns whether it is.
func begin(spot: Spot) -> bool:
	if spot.vertex == -1 and spot.edge == -1:
		return false
	_vertex = spot.vertex if spot.vertex != -1 else _split_edge(spot)[spot.edge]
	mesh.rebuild_edges()
	path.append(spot.position)
	return true


## The way from the last point to [param to], or an empty array if the faces in between are not
## joined or do not all face the camera, or if the line would cross itself inside a face.
##
## The way is a straight line on the screen.  With [param normal] it is where the faces meet the
## plane through the last point with that normal instead, and [param to] has to be on it.
func trace(view: View, to: Spot, normal: Vector3 = Vector3.ZERO) -> Array[Step]:
	var start: Vector3 = _last_spot().position
	if normal.is_zero_approx():
		return _follow([ScreenLine.new(view, start, to.position)], view, to)
	# It can go round either way, and turn where a corner or an edge only touches the plane.
	return _follow([Line.new(Plane(normal, start)), Line.new(Plane(-normal, start))], view, to)


## Cut along [param steps], as found by [method trace].
func advance(steps: Array[Step]) -> void:
	var first_new: int = mesh.faces.size()
	var made: Dictionary = {}  # Edge → the vertex put on it.
	for step: Step in steps:
		for spot: Spot in [step.from, step.to]:
			if spot.edge != -1 and not made.has(spot.edge):
				made.merge(_split_edge(spot))
	for step: Step in steps:
		path.append(step.to.position)
		if step.from.face == -1:
			_vertex = step.from.vertex if step.from.edge == -1 else made[step.from.edge]
		if step.to.face != -1:
			_face = _part_with(step, first_new)
			_inner.append(step.to.position)
			continue
		var end: int = step.to.vertex if step.to.edge == -1 else made[step.to.edge]
		_split_face(_part_with(step, first_new), _vertex, end)
		_vertex = end
		_inner.clear()
	mesh.rebuild_edges()


func _last_spot() -> Spot:
	if _inner.is_empty():
		return vertex_spot(_vertex)
	var spot := Spot.new()
	spot.face = _face
	spot.position = _inner[-1]
	return spot


## Whether a cut in the plane with [param normal] can go on from the last point.  It cannot if
## all the faces there that the camera sees lie in that plane.
func can_go_along(view: View, normal: Vector3) -> bool:
	for spot: Spot in _spots_at(_last_spot()):
		for fi: int in _faces_at(spot):
			var facing: Vector3 = mesh.compute_face_normal(mesh.faces[fi])
			if facing.dot(view.toward(spot.position)) < 0.0 \
					and normal.normalized().slide(facing).length() > 1e-3:
				return true
	return false


## The directions that the next part of the cut can be square to: that of the edge it is on, or
## of the last part if that ended inside a face.
func directions() -> Array[Vector3]:
	if is_inside_face():
		return [path[-1] - path[-2]]
	var ways: Array[Vector3] = []
	for ei: int in mesh.edges_of_vertex(_vertex):
		var edge: GoBuildEdge = mesh.edges[ei]
		var end: int = edge.vertex_b if edge.vertex_a == _vertex else edge.vertex_a
		ways.append((mesh.vertices[end] - mesh.vertices[_vertex]).normalized())
	var result: Array[Vector3] = []
	for i: int in ways.size():
		for k: int in i:
			if ways[i].distance_to(-ways[k]) < 1e-3:  # In the middle of an edge.
				result.append(ways[i])
	return result


# ---------------------------------------------------------------------------
# Finding the way
# ---------------------------------------------------------------------------

## The shortest way along any of [param lines].
func _follow(lines: Array[Line], view: View, to: Spot) -> Array[Step]:
	if _last_spot().position.distance_to(to.position) < _TOUCH or not lines[0].is_valid():
		return []
	var ways: Array = [[] as Array[Step]]
	var lengths: Array[float] = [0.0]
	var seen: Dictionary = {}
	var targets: Array[Spot] = _spots_at(to)
	while not ways.is_empty():
		var nearest: int = lengths.find(lengths.min())
		var way: Array[Step] = ways.pop_at(nearest)
		var length: float = lengths.pop_at(nearest)
		var here: Spot = way[-1].to if not way.is_empty() else _last_spot()
		if here.position.distance_to(to.position) < _TOUCH:
			return way
		if seen.has([here.vertex, here.edge]):
			continue
		seen[[here.vertex, here.edge]] = true
		for line: Line in lines:
			for step: Step in _next_steps(view, line, here, targets):
				var longer: Array[Step] = way.duplicate()
				longer.append(step)
				if not _crosses_itself(longer):
					ways.append(longer)
					lengths.append(length + step.from.position.distance_to(step.to.position))
	return []


## The ways on from [param here] through one more face, as far as its outline, or just the one
## to the target if that is on such a face.  [param targets] has it on every vertex or edge there.
func _next_steps(view: View, line: Line, here: Spot, targets: Array[Spot]) -> Array[Step]:
	var onward: Array[Step] = []
	for from: Spot in _spots_at(here):
		for fi: int in _faces_at(from):
			var face: GoBuildFace = mesh.faces[fi]
			var normal: Vector3 = mesh.compute_face_normal(face)
			if face.hidden or normal.dot(view.toward(from.position)) >= 0.0:
				continue
			var step := Step.new()
			step.face = fi
			step.from = from
			step.to = _way_out(fi, line, from)
			var target: Spot = _on_face(fi, targets)
			if target != null and line.progress(target.position, normal) \
					<= line.progress(from.position, normal):
				target = null  # Behind, on a line that goes round.
			# The way out can lie on the edge of the target, a little before it.
			if target != null and (step.to == null \
					or (target.edge != -1 and step.to.edge == target.edge) \
					or line.progress(step.to.position, normal) \
					> line.progress(target.position, normal) - _AHEAD):
				step.to = target
				if _is_inside(fi, from.position, target.position):
					return [step]
			elif step.to != null \
					and line.progress(step.to.position, normal) < line.limit() - _AHEAD \
					and _is_inside(fi, from.position, step.to.position):
				onward.append(step)
	return onward


## [param spot] on every vertex or edge in the same place, for meshes with open seams.
func _spots_at(spot: Spot) -> Array[Spot]:
	var result: Array[Spot] = [spot]
	if spot.vertex != -1:
		for vi: int in mesh.get_coincident_vertices(spot.vertex):
			if vi != spot.vertex:
				result.append(vertex_spot(vi))
	elif spot.edge != -1 and mesh.edges[spot.edge].is_boundary():
		for ei: int in mesh.find_edges_touching(spot.edge):
			result.append(edge_spot(ei, spot.position))
	return result


func _faces_at(spot: Spot) -> Array[int]:
	if spot.vertex != -1:
		return mesh.faces_of_vertex(spot.vertex)
	return mesh.edges[spot.edge].face_indices if spot.edge != -1 else [spot.face] as Array[int]


## The one of [param spots] that is on face [param fi], or [code]null[/code].
func _on_face(fi: int, spots: Array[Spot]) -> Spot:
	for same: Spot in spots:
		if _faces_at(same).has(fi):
			return same
	return null


## Where [param line] first meets the outline of face [param fi] after [param from].
func _way_out(fi: int, line: Line, from: Spot) -> Spot:
	var ring: Array[int] = mesh.faces[fi].vertex_indices
	var normal: Vector3 = mesh.compute_face_normal(mesh.faces[fi])
	var after: float = line.progress(from.position, normal) + _AHEAD
	var nearest: float = INF
	var result: Spot = null
	for i: int in ring.size():
		var a: Vector3 = mesh.vertices[ring[i]]
		var b: Vector3 = mesh.vertices[ring[(i + 1) % ring.size()]]
		var from_a: float = line.plane.distance_to(a)
		var from_b: float = line.plane.distance_to(b)
		var spot: Spot = null
		if absf(from_a) < _TOUCH:
			spot = vertex_spot(ring[i])
		elif absf(from_b) >= _TOUCH and from_a * from_b < 0.0:
			var ei: int = mesh.find_edge(ring[i], ring[(i + 1) % ring.size()])
			if ei != from.edge:
				spot = edge_spot(ei, a.lerp(b, from_a / (from_a - from_b)))
		if spot == null or spot.position.distance_to(from.position) < _TOUCH:
			continue
		var at: float = line.progress(spot.position, normal)
		if at > after and at < nearest:
			nearest = at
			result = spot
	return result


## Whether [param steps], which start at the last point, touch the lines that are already
## inside [member _face].
func _crosses_itself(steps: Array[Step]) -> bool:
	if _inner.is_empty():
		return false
	var points := PackedVector3Array([mesh.vertices[_vertex]]) + _inner
	var normal: Vector3 = mesh.compute_face_normal(mesh.faces[_face])
	for step: Step in steps:
		if step.face != _face:
			continue
		var from: Vector3 = step.from.position
		var to: Vector3 = step.to.position
		if to.distance_to(points[0]) < _TOUCH:
			return true
		for i: int in points.size() - 1:
			if step != steps[0] or i < points.size() - 2:
				if _do_touch(points[i], points[i + 1], from, to, normal):
					return true
			elif (points[i] - points[i + 1]).normalized().distance_to(
					(to - from).normalized()) < 1e-3:
				return true  # Straight back over the last line.
	return false


## Whether the lines from [param a] to [param b] and from [param c] to [param d] touch, in a
## face with [param normal].  Geometry3D's closest points are wrong for very short lines.
static func _do_touch(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> bool:
	for ends: Array in [[a, c, d], [b, c, d], [c, a, b], [d, a, b]]:
		if Geometry3D.get_closest_point_to_segment(ends[0], ends[1], ends[2]) \
				.distance_to(ends[0]) < _TOUCH:
			return true
	var side: Vector3 = (b - a).cross(normal)
	var other_side: Vector3 = (d - c).cross(normal)
	return side.dot(c - a) * side.dot(d - a) < 0.0 \
			and other_side.dot(a - c) * other_side.dot(b - c) < 0.0


## Whether the line between two points of the outline or the inside of a face runs through it
## or along its outline.  Nothing of the outline may lie between them.
func _is_inside(fi: int, from: Vector3, to: Vector3) -> bool:
	return face_spot(fi, (from + to) * 0.5) != null


func _contains(fi: int, point: Vector3) -> bool:
	return is_in_face(mesh, fi, point)


## Whether [param point], in the plane of face [param fi] of [param of_mesh], is inside it.
static func is_in_face(of_mesh: GoBuildMesh, fi: int, point: Vector3) -> bool:
	var normal: Vector3 = of_mesh.compute_face_normal(of_mesh.faces[fi])
	if normal.is_zero_approx():
		return false
	var to_flat: Basis = Basis.looking_at(
			normal, Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).inverse()
	var outline := PackedVector2Array()
	for vi: int in of_mesh.faces[fi].vertex_indices:
		var corner: Vector3 = to_flat * of_mesh.vertices[vi]
		outline.append(Vector2(corner.x, corner.y))
	var flat: Vector3 = to_flat * point
	return Geometry2D.is_point_in_polygon(Vector2(flat.x, flat.y), outline)


# ---------------------------------------------------------------------------
# Dividing edges and faces
# ---------------------------------------------------------------------------

## Put a vertex at [param spot] on its edge, and on others in the same place, so that open
## seams still match.  Returns the new vertex on each of these edges, which keep their index.
func _split_edge(spot: Spot) -> Dictionary:
	var result: Dictionary = {}
	for same: Spot in _spots_at(spot):
		if same.edge == -1:
			continue
		var edge: GoBuildEdge = mesh.edges[same.edge]
		var a: Vector3 = mesh.vertices[edge.vertex_a]
		var vertex: int = CutOperation.split_edge(mesh, same.edge,
				a.distance_to(same.position) / a.distance_to(mesh.vertices[edge.vertex_b]))
		var pair: int = maxi(_pairs.find(Vector2i(edge.vertex_a, edge.vertex_b)),
				_pairs.find(Vector2i(edge.vertex_b, edge.vertex_a)))
		if pair != -1:
			_pairs[pair] = Vector2i(edge.vertex_a, vertex)
			_pairs.append(Vector2i(vertex, edge.vertex_b))
		mesh.vertices[vertex] = spot.position  # Without rounding differences at a seam.
		result[same.edge] = vertex
	_is_changed = true
	return result


## The part of the face of [param step] that the step runs through.  The face may have been
## divided since the step was found; the new parts are the faces from [param first_new] on.
func _part_with(step: Step, first_new: int) -> int:
	var middle: Vector3 = (step.from.position + step.to.position) * 0.5
	if not _contains(step.face, middle):
		for fi: int in range(first_new, mesh.faces.size()):
			if mesh.faces[fi].vertex_indices.has(_vertex) and _contains(fi, middle):
				return fi
	return step.face


## Divide face [param fi] from vertex [param from] over [member _inner] to vertex [param to].
func _split_face(fi: int, from: int, to: int) -> void:
	var face: GoBuildFace = mesh.faces[fi]
	var count: int = face.vertex_indices.size()
	var chain: Array[int] = []
	var uvs: Array[Vector2] = []
	var uv2s: Array[Vector2] = []
	for point: Vector3 in _inner:
		var weights: Dictionary = _corner_weights(fi, point)
		chain.append(_append_vertex(point, weights, face.vertex_indices))
		if face.uvs.size() == count:
			uvs.append(_blend(face.uvs, weights))
		if face.uv2s.size() == count:
			uv2s.append(_blend(face.uv2s, weights))

	var stops: Array[int] = [from]
	stops.append_array(chain)
	stops.append(to)
	for i: int in stops.size() - 1:
		_pairs.append(Vector2i(stops[i], stops[i + 1]))

	var apart: int = absi(face.vertex_indices.find(from) - face.vertex_indices.find(to))
	if chain.is_empty() and (apart == 1 or apart == count - 1):
		return  # Along an edge that is there already.
	CutOperation.split_face(mesh, fi, from, to)
	# The first part ends at [param to], and the second one at [param from].
	mesh.faces[-1].vertex_indices.append_array(chain)
	mesh.faces[-1].uvs.append_array(uvs)
	mesh.faces[-1].uv2s.append_array(uv2s)
	for channel: Array in [chain, uvs, uv2s]:
		channel.reverse()
	mesh.faces[fi].vertex_indices.append_array(chain)
	mesh.faces[fi].uvs.append_array(uvs)
	mesh.faces[fi].uv2s.append_array(uv2s)
	_is_changed = true


## How much each corner of face [param fi] counts at [param point], as corner → weight.
func _corner_weights(fi: int, point: Vector3) -> Dictionary:
	var ring: Array[int] = mesh.faces[fi].vertex_indices
	var best: Dictionary = {}
	var least: float = -INF
	for triangle: Array in mesh.face_triangles(fi):
		var a: Vector3 = mesh.vertices[ring[triangle[0]]]
		var b: Vector3 = mesh.vertices[ring[triangle[1]]]
		var c: Vector3 = mesh.vertices[ring[triangle[2]]]
		var normal: Vector3 = (b - a).cross(c - a)
		# Cuts leave corners in line with each other, and so triangles without an area.
		if normal.length() < 1e-5 * maxf((b - a).length_squared(), (c - a).length_squared()):
			continue
		# Geometry3D's version is not precise enough for thin triangles.
		var weights: Vector3 = Vector3(
				(b - point).cross(c - point).dot(normal),
				(c - point).cross(a - point).dot(normal),
				(a - point).cross(b - point).dot(normal)) / normal.length_squared()
		# The triangle around the point has no negative weights.
		var smallest: float = minf(weights.x, minf(weights.y, weights.z))
		if smallest > least:
			least = smallest
			best = {triangle[0]: weights.x, triangle[1]: weights.y, triangle[2]: weights.z}
	return best


static func _blend(values: Array[Vector2], weights: Dictionary) -> Vector2:
	var result := Vector2.ZERO
	for corner: int in weights:
		result += values[corner] * weights[corner]
	return result


func _append_vertex(point: Vector3, weights: Dictionary, ring: Array[int]) -> int:
	var vertex: int = mesh.append_vertex_default(point)
	for channel: Array[Color] in [mesh.vertex_colors, mesh.custom_channel_0,
			mesh.custom_channel_1, mesh.custom_channel_2, mesh.custom_channel_3]:
		if channel.is_empty():
			continue
		var color := Color(0, 0, 0, 0)
		for corner: int in weights:
			color += channel[ring[corner]] * weights[corner]
		channel[vertex] = color
	return vertex

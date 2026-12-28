## Edge slide operation for [GoBuildMesh]: move edges along the faces beside them, for example
## to shift a loop cut along a wall.
##
## [method find_rails] works out once where each vertex can go, and [method apply] moves them
## there, as far as wanted.  Selected edges have to form lines or loops, also several.
## [method join] then merges them with the edges that they have reached.
##
## Modelled on the Edge Slide tool of s&box, where corners within a face stay behind and
## nothing is merged.
@tool
class_name SlideOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")


## How far a vertex can slide to one side.
class RailSide:
	var move: Vector3 = Vector3.ZERO
	## The place it leads to, or -1 if that is not a vertex.  All vertices with the same
	## [member GoBuildMesh.coincident_groups] are one place.
	var to: int = -1


## Where a vertex can slide, together with all others in the same place.
class Rail:
	var vertices: Array[int] = []
	var left := RailSide.new()
	var right := RailSide.new()

	# Only for finding the rails.
	var place: int = -1
	var previous: int = -1
	var next: int = -1

	func swap_sides() -> void:
		var side: RailSide = left
		left = right
		right = side

	## The side that leads to [param target], or null.
	func side_to(target: int) -> RailSide:
		if left.to == target:
			return left
		return right if right.to == target else null


## The edges at a vertex on one side of a line, in order from the next vertex of the line on.
class Fan:
	var places: Array[int] = []
	## The faces between them: one before each place, and the last one after all of them.
	var faces: Array[int] = []
	## Whether the faces reach all the way to the previous vertex.
	var is_closed: bool = false


## Where the vertices of [param edge_indices] can slide.  Empty if more than two of the edges
## meet somewhere, because there is no telling which way such a vertex goes.
static func find_rails(mesh: GoBuildMesh, edge_indices: Array[int]) -> Array[Rail]:
	var lines: Array = _find_lines(mesh, edge_indices)
	var rails: Array[Rail] = []
	if lines.is_empty():
		return rails
	var by_place: Dictionary = {}
	for line: Array in lines:
		for rail: Rail in line:
			by_place[rail.place] = rail
			rails.append(rail)
	var own: Dictionary = {}       # the vertices of the edges themselves
	for ei: int in edge_indices:
		if ei >= 0 and ei < mesh.edges.size():
			own[mesh.edges[ei].vertex_a] = true
			own[mesh.edges[ei].vertex_b] = true
	var corners: Dictionary = {}   # place → (face, position in it) of each corner there
	for fi: int in mesh.faces.size():
		var ring: Array[int] = mesh.faces[fi].vertex_indices
		for i: int in ring.size():
			var place: int = mesh.coincident_groups[ring[i]]
			if not by_place.has(place):
				continue
			# Where meshes touch, the one with the edges comes first.
			if own.has(ring[i]):
				corners.get_or_add(place, []).push_front(Vector2i(fi, i))
			else:
				corners.get_or_add(place, []).append(Vector2i(fi, i))
	for rail: Rail in rails:
		_set_sides(mesh, rail, corners.get(rail.place, []), by_place)
	_agree_on_sides(mesh, lines, by_place)
	_stop_halfway(rails, by_place)
	for vi: int in mesh.vertices.size():
		if by_place.has(mesh.coincident_groups[vi]):
			by_place[mesh.coincident_groups[vi]].vertices.append(vi)
	return rails


## Move the vertices of [param rails] by [param amount]: from -1, all the way to the left, to
## 1, all the way to the right.  The textures of the faces stay where they are.
##
## Topology is unchanged, so edges are not rebuilt.
static func apply(mesh: GoBuildMesh, rails: Array[Rail], amount: float) -> void:
	var moves: Dictionary = {}
	var faces: Dictionary = {}
	for rail: Rail in rails:
		var move: Vector3 = (rail.right if amount > 0.0 else rail.left).move * absf(amount)
		if move.is_zero_approx():
			continue
		for vi: int in rail.vertices:
			moves[vi] = move
			for fi: int in mesh.faces_of_vertex(vi):
				faces[fi] = true
	for fi: int in faces:
		var face: GoBuildFace = mesh.faces[fi]
		if face.uvs.size() != face.vertex_indices.size():
			continue
		var texture: GoBuildFace = TextureAxes.with_axes(mesh, face)
		for i: int in face.uvs.size():
			var move: Vector3 = moves.get(face.vertex_indices[i], Vector3.ZERO)
			face.uvs[i] += Vector2(texture.uv_axis_u.dot(move), texture.uv_axis_v.dot(move))
	for vi: int in moves:
		mesh.vertices[vi] += moves[vi]


## Merge the vertices of [param rails], after [method apply] with the same [param amount], with
## those that they have reached at the end of the way.  Faces that have no area left are
## removed.  Returns where [param edge_indices] are now, without those that are gone.
static func join(mesh: GoBuildMesh, rails: Array[Rail], amount: float,
		edge_indices: Array[int]) -> Array[int]:
	var remap: Dictionary = _find_reached(mesh, rails, amount) if absf(amount) >= 1.0 else {}
	if remap.is_empty():
		return edge_indices
	var by_place: Dictionary = {}
	var arrived: Dictionary = {}   # rail → all vertices in the place that it has reached
	for rail: Rail in rails:
		by_place[rail.place] = rail
		arrived[rail] = rail.vertices.duplicate()
		for vi: int in rail.vertices:
			if remap.has(vi):
				arrived[rail].append_array(mesh.get_coincident_vertices(remap[vi]))
				break
	var ends: Array = []   # the rails at both ends of each edge
	for ei: int in edge_indices:
		var a: Rail = by_place.get(mesh.coincident_groups[mesh.edges[ei].vertex_a])
		var b: Rail = by_place.get(mesh.coincident_groups[mesh.edges[ei].vertex_b])
		if a != null and b != null:
			ends.append([a, b])
	WeldOperation.apply_remap(mesh, remap)
	var compacted: Dictionary = mesh.compact_vertices()
	mesh.rebuild_edges()
	for vi: int in remap:
		compacted[vi] = compacted.get(remap[vi], -1)
	var result: Dictionary = {}
	for pair: Array in ends:
		var found: Array[int] = _edges_between(
				mesh, pair[0].vertices, pair[1].vertices, compacted)
		if found.is_empty():
			# Faces with vertices of their own took the edge with them, but not the one there.
			found = _edges_between(
					mesh, arrived[pair[0]], arrived[pair[1]], compacted).slice(0, 1)
		for ei: int in found:
			result[ei] = true
	var edges: Array[int] = []
	edges.assign(result.keys())
	return edges


## The edges from one of [param from] to one of [param to], of which [param now] tells the
## present index.
static func _edges_between(
		mesh: GoBuildMesh, from: Array, to: Array, now: Dictionary) -> Array[int]:
	var result: Array[int] = []
	for a: int in from:
		for b: int in to:
			var ei: int = mesh.find_edge(now.get(a, -1), now.get(b, -1))
			if ei != -1:
				result.append(ei)
	return result


## The vertices to merge, each with the one that it becomes.
static func _find_reached(mesh: GoBuildMesh, rails: Array[Rail], amount: float) -> Dictionary:
	var moved: Dictionary = {}   # vertex → how far it went
	for rail: Rail in rails:
		var length: float = (rail.right if amount > 0.0 else rail.left).move.length()
		if not is_zero_approx(length):
			for vi: int in rail.vertices:
				moved[vi] = length
	var parent: Array[int] = []
	parent.assign(range(mesh.vertices.size()))
	var joined: Dictionary = {}
	for vi: int in moved:
		var at: Vector3 = mesh.vertices[vi]
		# As exact as numbers are that far from the origin.
		var reach: float = maxf(1e-5, 1e-6 * (at.length() + moved[vi]))
		for fi: int in mesh.faces_of_vertex(vi):
			for other: int in mesh.faces[fi].vertex_indices:
				if mesh.coincident_groups[other] != mesh.coincident_groups[vi] \
						and at.distance_to(mesh.vertices[other]) <= reach:
					WeldOperation.union_roots(parent, vi, other)
					joined[vi] = true
					joined[other] = true
	# Those that were there already stay as they are.
	var kept: Dictionary = {}
	for vi: int in joined:
		var root: int = WeldOperation.find_root(parent, vi)
		if not kept.has(root) or not moved.has(vi):
			kept[root] = vi
	var remap: Dictionary = {}
	for vi: int in joined:
		var target: int = kept[WeldOperation.find_root(parent, vi)]
		if vi != target:
			remap[vi] = target
	return remap


# ---------------------------------------------------------------------------
# Lines
# ---------------------------------------------------------------------------

## The lines and loops that the edges form, each as rails in order.  Empty if they branch.
static func _find_lines(mesh: GoBuildMesh, edge_indices: Array[int]) -> Array:
	var ways: Dictionary = {}   # place → the places at the other ends of its edges
	for ei: int in edge_indices:
		if ei < 0 or ei >= mesh.edges.size():
			continue
		var a: int = mesh.coincident_groups[mesh.edges[ei].vertex_a]
		var b: int = mesh.coincident_groups[mesh.edges[ei].vertex_b]
		if a == b:
			continue
		# Edges that touch are both selected sometimes, and count once.
		if not ways.get_or_add(a, []).has(b):
			ways[a].append(b)
			ways.get_or_add(b, []).append(a)
	var starts: Array = []
	for place: int in ways:
		if ways[place].size() > 2:
			return []
		if ways[place].size() == 1:
			starts.append(place)
	# What is left after the lines with ends are loops, which can begin anywhere.
	starts.append_array(ways.keys())

	var lines: Array = []
	var visited: Dictionary = {}
	for start: int in starts:
		if visited.has(start):
			continue
		var line: Array[Rail] = []
		var place: int = start
		while place != -1:
			visited[place] = true
			var rail := Rail.new()
			rail.place = place
			rail.previous = line[-1].place if not line.is_empty() else -1
			line.append(rail)
			place = -1
			for way: int in ways[rail.place]:
				if not visited.has(way):
					rail.next = way
					place = way
					break
		if ways[start].size() == 2:
			line[0].previous = line[-1].place
			line[-1].next = start
		lines.append(line)
	return lines


# ---------------------------------------------------------------------------
# Sides
# ---------------------------------------------------------------------------

static func _set_sides(
		mesh: GoBuildMesh, rail: Rail, corners: Array, selected: Dictionary) -> void:
	if rail.next != -1 and rail.previous != -1:
		rail.left = _side_between(
				mesh, rail, _fan(mesh, corners, rail.next, rail.previous, 1), selected)
		rail.right = _side_between(
				mesh, rail, _fan(mesh, corners, rail.next, rail.previous, -1), selected)
		return
	# Looking back from the end of a line turns left into right.
	var from: int = rail.next if rail.next != -1 else rail.previous
	var turn: int = 1 if rail.next != -1 else -1
	var left: Fan = _open_fan(mesh, corners, from, -1, turn)
	var right: Fan = _open_fan(mesh, corners, from, -1, -turn)
	var left_to: int = _end_target(mesh, rail.place, from, left)
	var right_to: int = _end_target(mesh, rail.place, from, right)
	if left_to == right_to and left_to != -1:
		left_to = left.places[0]
		right_to = right.places[0]
	# With only one edge that goes on from here, that leads to neither side.
	if left_to != right_to:
		rail.left = _side_along(mesh, rail, left_to)
		rail.right = _side_along(mesh, rail, right_to)


## The edges from [param from] to [param to], both places next to the corners, on the side
## that [param turn] tells: 1 for the face that goes to [param from], -1 for the one that
## comes from there.
static func _fan(mesh: GoBuildMesh, corners: Array, from: int, to: int, turn: int) -> Fan:
	var fan: Fan = _open_fan(mesh, corners, from, to, turn)
	if fan.is_closed or to == -1:
		return fan
	# There is a gap, so the rest is found from the other end.
	var rest: Fan = _open_fan(mesh, corners, to, from, -turn)
	rest.places.reverse()
	rest.faces.reverse()
	for place: int in rest.places:
		if not fan.places.has(place):
			fan.places.append(place)
	fan.faces.append(-1)
	fan.faces.append_array(rest.faces)
	return fan


static func _open_fan(mesh: GoBuildMesh, corners: Array, from: int, to: int, turn: int) -> Fan:
	var fan := Fan.new()
	var vertex: int = -1   # Where meshes touch, stay on the one that the last face belongs to.
	var at: int = from
	for step: int in corners.size():
		var found := Vector2i(-1, -1)
		for corner: Vector2i in corners:
			var ring: Array[int] = mesh.faces[corner.x].vertex_indices
			if fan.faces.has(corner.x) or mesh.coincident_groups[
					ring[posmod(corner.y + turn, ring.size())]] != at:
				continue
			if found.x == -1 or ring[corner.y] == vertex:
				found = corner
		if found.x == -1:
			break
		var ring: Array[int] = mesh.faces[found.x].vertex_indices
		vertex = ring[found.y]
		at = mesh.coincident_groups[ring[posmod(found.y - turn, ring.size())]]
		fan.faces.append(found.x)
		if at == to:
			fan.is_closed = true
			break
		if at == from:
			break
		fan.places.append(at)
	return fan


## Where the end of a line at [param place] goes: along the side of the face beside the line.
## Of a triangle that can be a diagonal, so then along the edge most at right angles to
## [param from], the place before it.
static func _end_target(mesh: GoBuildMesh, place: int, from: int, fan: Fan) -> int:
	if fan.places.is_empty():
		return -1
	if mesh.faces[fan.faces[0]].vertex_indices.size() > 3:
		return fan.places[0]
	var best: int = -1
	var best_miss: float = INF
	var angle: float = 0.0
	for to: int in fan.places:
		angle += _angle(mesh, place, from, to)
		from = to
		if absf(angle - PI / 2.0) < best_miss - 0.01:
			best_miss = absf(angle - PI / 2.0)
			best = to
	return best


static func _angle(mesh: GoBuildMesh, place: int, from: int, to: int) -> float:
	var at: Vector3 = mesh.vertices[place]
	return (mesh.vertices[from] - at).angle_to(mesh.vertices[to] - at)


static func _side_along(mesh: GoBuildMesh, rail: Rail, to: int) -> RailSide:
	var side := RailSide.new()
	if to != -1:
		side.to = to
		side.move = mesh.vertices[to] - mesh.vertices[rail.place]
	return side


static func _side_towards(mesh: GoBuildMesh, rail: Rail, a: int, b: int) -> RailSide:
	var side := RailSide.new()
	side.move = (mesh.vertices[a] + mesh.vertices[b]) / 2.0 - mesh.vertices[rail.place]
	return side


## The side of a vertex in the middle of a line, which has the edges [param fan] there.
static func _side_between(
		mesh: GoBuildMesh, rail: Rail, fan: Fan, selected: Dictionary) -> RailSide:
	if fan.places.is_empty():
		return _side_into_face(mesh, rail, fan.faces[0], selected) \
				if fan.is_closed else RailSide.new()
	# Of several edges, take the one in the middle between both directions of the line.
	var angles: Array[float] = []
	var angle: float = 0.0
	var from: int = rail.next
	for to: int in fan.places + ([rail.previous] as Array[int]):
		angle += _angle(mesh, rail.place, from, to)
		angles.append(angle)
		from = to
	var before: int = 0
	while before < fan.places.size() - 1 and angles[before + 1] <= angle / 2.0:
		before += 1
	var after: int = mini(before + 1, fan.places.size() - 1)
	var miss_before: float = absf(angles[before] - angle / 2.0)
	var miss_after: float = absf(angles[after] - angle / 2.0)
	# With two equally far from it, as around the outside of a corner, go between them.
	if after != before and absf(miss_after - miss_before) < angle * 0.1 \
			and minf(miss_after, miss_before) > angle * 0.1 and fan.faces[after] != -1:
		var ring: Array[int] = _places_of(mesh, fan.faces[after])
		if ring.size() == 4:
			return _side_along(mesh, rail, ring[(ring.find(rail.place) + 2) % 4])
		return _side_towards(mesh, rail, fan.places[before], fan.places[after])
	return _side_along(mesh, rail, fan.places[after if miss_after < miss_before else before])


## The side of a vertex where the line goes on along the outline of the face [param fi].
static func _side_into_face(
		mesh: GoBuildMesh, rail: Rail, fi: int, selected: Dictionary) -> RailSide:
	var ring: Array[int] = _places_of(mesh, fi)
	var at: int = ring.find(rail.place)
	var a: int = ring[(at + 1) % ring.size()]
	var b: int = ring[at - 1]
	if ring.size() == 3:
		return _side_towards(mesh, rail, a, b) if not _is_joined(selected, a, b) \
				else RailSide.new()
	if ring.size() == 4 and _is_sharp(mesh, ring, at):
		var opposite: int = ring[(at + 2) % 4]
		return _side_along(mesh, rail, opposite) if not _is_joined(selected, a, opposite) \
				and not _is_joined(selected, b, opposite) else RailSide.new()
	var side := RailSide.new()
	side.move = _corner_move(mesh, ring, at, selected) if _is_sharp(mesh, ring, at) \
			else _move_between(mesh, ring, at, selected)
	return side


## The move of a vertex where the line hardly turns, as where the next face over was cut: in
## between those of the nearest corners, or of where the line leaves the face.
static func _move_between(
		mesh: GoBuildMesh, ring: Array[int], at: int, selected: Dictionary) -> Vector3:
	var ahead: int = _next_stop(mesh, ring, at, 1, selected)
	var behind: int = _next_stop(mesh, ring, at, -1, selected)
	if ahead == -1 or behind == -1:
		return Vector3.ZERO
	var to_ahead: float = _length_between(mesh, ring, at, ahead)
	var to_behind: float = _length_between(mesh, ring, behind, at)
	return _stop_move(mesh, ring, behind, -1, selected).lerp(
			_stop_move(mesh, ring, ahead, 1, selected), to_behind / (to_ahead + to_behind))


## The move of a corner that keeps both of its arms parallel to where they were, as far as the
## moves at their other ends take them.  Zero if one of those is a corner as well.
static func _corner_move(
		mesh: GoBuildMesh, ring: Array[int], at: int, selected: Dictionary) -> Vector3:
	var ahead: int = _next_stop(mesh, ring, at, 1, selected)
	var behind: int = _next_stop(mesh, ring, at, -1, selected)
	if ahead == -1 or behind == -1 or not _leaves_face(ring, ahead, 1, selected) \
			or not _leaves_face(ring, behind, -1, selected):
		return Vector3.ZERO
	var here: Vector3 = mesh.vertices[ring[at]]
	var u: Vector3 = here.direction_to(mesh.vertices[ring[(at + 1) % ring.size()]])
	var v: Vector3 = here.direction_to(mesh.vertices[ring[at - 1]])
	var across_u: Vector3 = v.slide(u)
	var across_v: Vector3 = u.slide(v)
	if across_u.length_squared() < 1e-6:
		return Vector3.ZERO   # Both arms lie on each other.
	return v * _stop_move(mesh, ring, ahead, 1, selected).dot(across_u) / v.dot(across_u) \
			+ u * _stop_move(mesh, ring, behind, -1, selected).dot(across_v) / u.dot(across_v)


## The move at a stop that [method _next_stop] found with the same [param step].
static func _stop_move(mesh: GoBuildMesh, ring: Array[int], at: int, step: int,
		selected: Dictionary) -> Vector3:
	if _leaves_face(ring, at, step, selected):
		return mesh.vertices[ring[posmod(at + step, ring.size())]] - mesh.vertices[ring[at]]
	return _corner_move(mesh, ring, at, selected)


## The next position in [param ring] after [param at], forwards or backwards as [param step]
## tells, where the line turns or leaves the face.  -1 if it goes all the way around.
static func _next_stop(mesh: GoBuildMesh, ring: Array[int], at: int, step: int,
		selected: Dictionary) -> int:
	for i: int in range(1, ring.size()):
		var to: int = posmod(at + i * step, ring.size())
		if _leaves_face(ring, to, step, selected) or _is_sharp(mesh, ring, to):
			return to
	return -1


static func _leaves_face(ring: Array[int], at: int, step: int, selected: Dictionary) -> bool:
	return not _is_joined(selected, ring[at], ring[posmod(at + step, ring.size())])


static func _is_sharp(mesh: GoBuildMesh, ring: Array[int], at: int) -> bool:
	return _angle(mesh, ring[at], ring[at - 1], ring[(at + 1) % ring.size()]) \
			< deg_to_rad(130.0)


## The length of the outline from position [param from] forwards to [param to].
static func _length_between(mesh: GoBuildMesh, ring: Array[int], from: int, to: int) -> float:
	var length: float = 0.0
	while from != to:
		var next: int = (from + 1) % ring.size()
		length += mesh.vertices[ring[from]].distance_to(mesh.vertices[ring[next]])
		from = next
	return length


static func _places_of(mesh: GoBuildMesh, fi: int) -> Array[int]:
	var places: Array[int] = []
	for vi: int in mesh.faces[fi].vertex_indices:
		places.append(mesh.coincident_groups[vi])
	return places


## Whether one of the edges that slide goes from [param a] to [param b].
static func _is_joined(selected: Dictionary, a: int, b: int) -> bool:
	return selected.has(a) and (selected[a].next == b or selected[a].previous == b)


# ---------------------------------------------------------------------------
# Several lines
# ---------------------------------------------------------------------------

## Swap the sides of lines so that all of them slide in the same direction: those beside each
## other follow one another, and others go the same way or both get wider.
static func _agree_on_sides(mesh: GoBuildMesh, lines: Array, by_place: Dictionary) -> void:
	var line_at: Dictionary = {}
	for line: Array[Rail] in lines:
		for rail: Rail in line:
			line_at[rail.place] = line
	var visited: Dictionary = {}
	var first: Array[Rail] = []
	for start: Array[Rail] in lines:
		if visited.has(start[0]):
			continue
		visited[start[0]] = true
		var joined: Array = [start]
		var group: Array[Rail] = []
		# Grows while it is gone through.
		for line: Array[Rail] in joined:
			group.append_array(line)
			for rail: Rail in line:
				for side: RailSide in [rail.left, rail.right]:
					var other: Rail = by_place.get(side.to)
					if other == null or visited.has(line_at[other.place][0]):
						continue
					var back: RailSide = other.side_to(rail.place)
					if back == null:
						continue
					if (side == rail.left) == (back == other.left):
						for swapped: Rail in line_at[other.place]:
							swapped.swap_sides()
					visited[line_at[other.place][0]] = true
					joined.append(line_at[other.place])
		if first.is_empty():
			first = group
		elif not _go_the_same_way(mesh, first, group):
			for rail: Rail in group:
				rail.swap_sides()


static func _go_the_same_way(mesh: GoBuildMesh, a: Array[Rail], b: Array[Rail]) -> bool:
	var drifts: Array[Vector3] = []
	var growths: Array[float] = []
	for rails: Array[Rail] in [a, b]:
		var center: Vector3 = Vector3.ZERO
		for rail: Rail in rails:
			center += mesh.vertices[rail.place] / rails.size()
		var drift: Vector3 = Vector3.ZERO
		var total: float = 0.0
		var growth: float = 0.0
		for rail: Rail in rails:
			var move: Vector3 = rail.right.move - rail.left.move
			drift += move
			total += move.length()
			growth += move.dot(mesh.vertices[rail.place] - center)
		drifts.append(drift / maxf(total, 1e-6))
		growths.append(growth)
	# A loop such as the outline of a window goes nowhere as a whole.
	var along: float = drifts[0].dot(drifts[1])
	return along > 0.0 if absf(along) > 0.1 else growths[0] * growths[1] >= 0.0


## Let vertices that slide towards each other meet in the middle, or stop before they pass.
static func _stop_halfway(rails: Array[Rail], by_place: Dictionary) -> void:
	for rail: Rail in rails:
		for is_left: bool in [true, false]:
			var side: RailSide = rail.left if is_left else rail.right
			var other: Rail = by_place.get(side.to)
			if other == null:
				continue
			var back: RailSide = other.left if is_left else other.right
			if back.to == rail.place or back.move.dot(side.move) \
					< -0.01 * side.move.length_squared():
				side.move /= 2.0
				back.move /= 2.0
				side.to = -1
				back.to = -1

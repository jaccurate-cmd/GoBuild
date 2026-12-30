## Bridge operation for [GoBuildMesh]: connect two lines or loops of open edges with faces,
## for example to make a tunnel between two openings.
##
## With several steps, the faces can follow a curve that begins and ends in the direction
## of the openings, like a bent pipe.
##
## Edges that meet in the same place count as connected, also if each has its own copy of
## the vertex there.  Of two lines with different numbers of edges, some edges of the
## longer one are connected to a single vertex.
##
## Modelled on the Bridge tool of s&box, which needs equal numbers.
@tool
class_name BridgeOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _FILL_SCRIPT := preload("res://addons/go_build/mesh/operations/fill_operation.gd")

## How far the control points of a curve are from its ends, per distance between those, to
## make a quarter of a circle.
const _QUARTER_CIRCLE: float = 0.3905


## One edge of a line, in the direction in which its face goes along it.
class Segment:
	var start: int
	var end: int
	var face: int
	## Away from the face.
	var outward: Vector3

	func reverse() -> void:
		var old_start: int = start
		start = end
		end = old_start


## Edges in a row.
class Line:
	var sides: Array[Segment] = []
	var is_loop: bool = false

	func reverse() -> void:
		sides.reverse()
		for side: Segment in sides:
			side.reverse()

	## The number of places along the line.
	func count() -> int:
		return sides.size() if is_loop else sides.size() + 1

	## The vertex at place [param at], or one of them if each side has its own.
	func vertex(at: int) -> int:
		return sides[at].start if at < sides.size() else sides[-1].end


## Bridge the two lines or loops among the open edges [param edge_indices], or fill the
## hole if they are a single loop.
##
## [param steps] is the number of faces from one side to the other.  [param curve] bends
## them: 0 is straight, 1 makes a quarter of a circle between openings at a right angle.
## [param twist] connects each edge of a loop to one that many edges further along.
##
## Textures run on from the first line.  Returns the new edges between the steps.
static func apply(
		mesh: GoBuildMesh, edge_indices: Array[int],
		steps: int = 1, curve: float = 0.0, twist: int = 0) -> Array[int]:
	var result: Array[int] = []
	if mesh == null:
		return result
	var lines: Array[Line] = _find_lines(mesh, edge_indices)
	if _is_hole(lines):
		var ring: Array[int] = _ring_of(lines[0])
		ring.reverse()   # Neighbouring faces go along their edge in opposite ways.
		FillOperation.fill_ring(mesh, ring, mesh.faces[lines[0].sides[0].face])
		return result
	if _find_problem(lines) != "":
		return result
	var from: Line = lines[0]
	var to: Line = lines[1]
	if to.sides.size() > from.sides.size():
		from = lines[1]
		to = lines[0]

	var turned_over: Array[bool] = _find_turned_over(mesh, from, to)
	var from_directions: Array[Vector3] = _directions(mesh, from, to, turned_over[0])
	var to_directions: Array[Vector3] = _directions(mesh, to, from, turned_over[1])
	if _are_opposite(mesh, from, to, turned_over):
		to.reverse()
		to_directions.reverse()
	var shift: int = _best_shift(mesh, from, to) + twist if from.is_loop else 0
	var partners: Array[int] = []
	for at: int in from.count():
		partners.append(_partner(from, to, at, shift))
	steps = maxi(steps, 1)
	var columns: Array[PackedInt32Array] = []
	for at: int in from.count():
		columns.append(_add_column(mesh, from.vertex(at), to.vertex(partners[at]),
				from_directions[at] * curve, to_directions[partners[at]] * curve,
				steps, maxf(1.0 - curve, 0.0)))
	for i: int in from.sides.size():
		_add_strip(mesh, from, to, partners, columns, i)
	mesh.rebuild_edges()

	for step: int in range(1, steps):
		for i: int in from.sides.size():
			var ei: int = mesh.find_edge(
					columns[i][step], columns[(i + 1) % columns.size()][step])
			if ei != -1:   # The lines can touch, so that there is nothing between them.
				result.append(ei)
	return result


## Connect two groups of the faces [param face_indices], as [method apply] does with edges.
## Groups with other faces all around them are taken out first, so that the bridge begins in
## the hole.  Of others, such as loose sheets, it begins at the open edges.  Returns the new
## faces, or nothing, leaving the mesh alone, if [method find_face_problem] has something to say.
static func apply_to_faces(
		mesh: GoBuildMesh, face_indices: Array[int],
		steps: int = 1, curve: float = 0.0, twist: int = 0) -> Array[int]:
	var result: Array[int] = []
	if find_face_problem(mesh, face_indices) != "":
		return result
	var ends: Array[int] = _open_groups(mesh, face_indices)
	var first: int = mesh.faces.size()
	apply(mesh, ends, steps, curve, twist)
	mesh.compact_vertices()
	mesh.rebuild_edges()
	result.assign(range(first, mesh.faces.size()))
	return result


## Like [method find_problem], for [method apply_to_faces].
static func find_face_problem(mesh: GoBuildMesh, face_indices: Array[int]) -> String:
	var opened: GoBuildMesh = mesh.copy()
	var lines: Array[Line] = _find_lines(opened, _open_groups(opened, face_indices))
	if lines.size() != 2:
		return "Select two groups of faces that do not touch each other."
	return _find_problem(lines)


## How many lines or loops [method apply_to_faces] would find around these faces.
static func count_face_lines(mesh: GoBuildMesh, face_indices: Array[int]) -> int:
	var opened: GoBuildMesh = mesh.copy()
	return count_lines(opened, _open_groups(opened, face_indices))


## Take the groups among [param face_indices] out of [param mesh] that have other faces all
## around them.  Returns the open edges where a bridge to the groups begins.
static func _open_groups(mesh: GoBuildMesh, face_indices: Array[int]) -> Array[int]:
	var unjoined: Dictionary = mesh.find_unjoined_edges()
	var selected: Dictionary = {}
	for fi: int in face_indices:
		if fi >= 0 and fi < mesh.faces.size():
			selected[fi] = true
	var ends: Array[Vector2i] = []
	var removed: Dictionary = {}
	while not selected.is_empty():
		var group: Array[int] = [selected.keys()[0]]
		selected.erase(group[0])
		var open: Array[Vector2i] = []
		var inner: Array[Vector2i] = []   # Edges of the faces around the group.
		var at: int = 0
		while at < group.size():
			for ei: int in mesh.edges_of_face(group[at]):
				var sides: Array[int] = [ei]
				if unjoined.has(ei):
					sides.append_array(mesh.find_edges_touching(ei))
				var is_open: bool = true
				for side: int in sides:
					var edge: GoBuildEdge = mesh.edges[side]
					for fi: int in edge.face_indices:
						if fi == group[at]:
							continue
						is_open = false
						if selected.has(fi):
							selected.erase(fi)
							group.append(fi)
						elif not group.has(fi):
							inner.append(Vector2i(edge.vertex_a, edge.vertex_b))
				if is_open:
					open.append(Vector2i(mesh.edges[ei].vertex_a, mesh.edges[ei].vertex_b))
			at += 1
		if open.is_empty():
			for fi: int in group:
				removed[fi] = true
			open = inner
		ends.append_array(open)

	var kept: Array[GoBuildFace] = []
	for fi: int in mesh.faces.size():
		if not removed.has(fi):
			kept.append(mesh.faces[fi])
	mesh.faces = kept
	mesh.rebuild_edges()
	var result: Array[int] = []
	for pair: Vector2i in ends:
		result.append(mesh.find_edge(pair.x, pair.y))
	return result


## Why [method apply] cannot bridge these edges, in words for the user, or an empty string
## if it can.
static func find_problem(mesh: GoBuildMesh, edge_indices: Array[int]) -> String:
	return _find_problem(_find_lines(mesh, edge_indices))


## How many lines or loops the open ones among [param edge_indices] form.
static func count_lines(mesh: GoBuildMesh, edge_indices: Array[int]) -> int:
	return _find_lines(mesh, edge_indices).size()


## Whether these edges are a single loop, which [method apply] fills.
static func is_hole(mesh: GoBuildMesh, edge_indices: Array[int]) -> bool:
	return _is_hole(_find_lines(mesh, edge_indices))


static func _is_hole(lines: Array[Line]) -> bool:
	return lines.size() == 1 and lines[0].is_loop and lines[0].sides.size() > 2


static func _find_problem(lines: Array[Line]) -> String:
	if lines.size() != 2:
		return "Select two lines or loops of open edges that do not touch each other."
	if lines[0].is_loop != lines[1].is_loop:
		return "One of the two is a closed loop and the other is not."
	return ""


# ---------------------------------------------------------------------------
# Lines
# ---------------------------------------------------------------------------

static func _find_lines(mesh: GoBuildMesh, edge_indices: Array[int]) -> Array[Line]:
	var sides_at: Dictionary = {}   # place → the sides that begin or end there
	var seen: Dictionary = {}
	for ei: int in edge_indices:
		if ei < 0 or ei >= mesh.edges.size() or seen.has(ei) \
				or not mesh.edges[ei].is_boundary():
			continue
		seen[ei] = true
		var side: Segment = _side_of(mesh, mesh.edges[ei])
		for vi: int in [side.start, side.end]:
			sides_at.get_or_add(mesh.coincident_groups[vi], []).append(side)

	# Lines have to be followed from an end, and loops that touch from where they do.
	var places: Array = sides_at.keys()
	var ends: Array = places.filter(func(place: int) -> bool:
			return sides_at[place].size() % 2 == 1)
	var crossings: Array = places.filter(func(place: int) -> bool:
			return sides_at[place].size() > 2)
	var lines: Array[Line] = []
	for place: int in ends + crossings + places:
		while not sides_at[place].is_empty():
			lines.append(_follow(mesh, sides_at, place))
	return lines


static func _side_of(mesh: GoBuildMesh, edge: GoBuildEdge) -> Segment:
	var side := Segment.new()
	side.start = edge.vertex_a
	side.end = edge.vertex_b
	side.face = edge.face_indices[0]
	side.outward = -mesh.direction_into_face(edge)
	var ring: Array[int] = mesh.faces[side.face].vertex_indices
	if ring[(ring.find(side.start) + 1) % ring.size()] != side.end:
		side.reverse()
	return side


## The line that begins at [param place].  Takes its sides out of [param sides_at].
static func _follow(mesh: GoBuildMesh, sides_at: Dictionary, place: int) -> Line:
	var line := Line.new()
	var first: int = place
	var backwards: int = 0
	while not line.is_loop and not sides_at[place].is_empty():
		var side: Segment = sides_at[place][0]
		for other: Segment in sides_at[place]:
			if mesh.coincident_groups[other.start] == place:
				side = other
				break
		sides_at[mesh.coincident_groups[side.start]].erase(side)
		sides_at[mesh.coincident_groups[side.end]].erase(side)
		if mesh.coincident_groups[side.start] != place:
			side.reverse()
			backwards += 1
		line.sides.append(side)
		place = mesh.coincident_groups[side.end]
		line.is_loop = place == first
	if backwards * 2 > line.sides.size():
		line.reverse()
	return line


# ---------------------------------------------------------------------------
# Directions
# ---------------------------------------------------------------------------

## The direction in which the bridge leaves [param line] at each of its places.
static func _directions(
		mesh: GoBuildMesh, line: Line, other: Line, is_turned_over: bool) -> Array[Vector3]:
	var way: Vector3 = _middle(mesh, line).direction_to(_middle(mesh, other))
	var result: Array[Vector3] = []
	if line.is_loop:
		var normal: Vector3 = _loop_normal(mesh, line)
		if is_turned_over:
			normal = -normal
		result.resize(line.count())
		result.fill(way if normal.is_zero_approx() else normal)
		return result
	for at: int in line.count():
		var outward: Vector3 = line.sides[maxi(at - 1, 0)].outward \
				+ line.sides[mini(at, line.sides.size() - 1)].outward
		result.append(way if outward.is_zero_approx() else outward.normalized())
	return result


static func _middle(mesh: GoBuildMesh, line: Line) -> Vector3:
	var sum := Vector3.ZERO
	for at: int in line.count():
		sum += mesh.vertices[line.vertex(at)]
	return sum / line.count()


## The direction in which a loop opens, or zero if it has no area.
static func _loop_normal(mesh: GoBuildMesh, line: Line) -> Vector3:
	# The faces around an opening go along it the other way round.
	return -mesh.compute_ring_normal(_ring_of(line))


static func _ring_of(line: Line) -> Array[int]:
	var ring: Array[int] = []
	for at: int in line.count():
		ring.append(line.vertex(at))
	return ring


## For each of the two lines, whether the bridge leaves it through the back of the surface
## around it.
static func _find_turned_over(mesh: GoBuildMesh, from: Line, to: Line) -> Array[bool]:
	var from_behind: float = _how_far_behind(mesh, from, to)
	var to_behind: float = _how_far_behind(mesh, to, from)
	if minf(from_behind, to_behind) > 0.2:
		return [true, true]   # A tunnel through a solid.
	# Only one of them means that the surfaces look in different directions, which is right
	# for two loose sheets, but turns a solid inside out.
	if maxf(from_behind, to_behind) < 0.7 or not _is_sheet(mesh, from, to):
		return [false, false]
	return [from_behind > to_behind, to_behind > from_behind]


## How much [param other] lies behind the surface around [param line], from 0 to 1.  Always 0
## for the end of a pipe, because the bridge never goes back into it.
static func _how_far_behind(mesh: GoBuildMesh, line: Line, other: Line) -> float:
	if not line.is_loop:
		return 0.0
	var normal: Vector3 = _loop_normal(mesh, line)
	var outward := Vector3.ZERO
	for side: Segment in line.sides:
		outward += side.outward / line.sides.size()
	if outward.dot(normal) > 0.5:
		return 0.0
	return maxf(-normal.dot(_middle(mesh, line).direction_to(_middle(mesh, other))), 0.0)


## Whether the mesh has other openings than these two.
# ponytail: goes by the whole mesh; follow the surface if loose parts get in the way.
static func _is_sheet(mesh: GoBuildMesh, from: Line, to: Line) -> bool:
	var closed: Dictionary = mesh.find_unjoined_edges()
	for side: Segment in from.sides + to.sides:
		closed[mesh.find_edge(side.start, side.end)] = true
	for ei: int in mesh.edges.size():
		if mesh.edges[ei].is_boundary() and not closed.has(ei):
			return true
	return false


# ---------------------------------------------------------------------------
# Pairing
# ---------------------------------------------------------------------------

## Whether the two lines run against each other.
static func _are_opposite(
		mesh: GoBuildMesh, from: Line, to: Line, turned_over: Array[bool]) -> bool:
	# Neighbouring faces go along their edge in opposite ways.
	if from.is_loop:
		return turned_over[0] == turned_over[1]
	# Faces that look in opposite directions would make the bridge cross itself.
	var from_span: Vector3 = _span(mesh, from)
	var to_span: Vector3 = _span(mesh, to)
	return from_span.dot(to_span) <= 1e-4 * from_span.length() * to_span.length()


## The place on [param to] that belongs to place [param at] on [param from], which has at
## least as many.  [param shift] turns loops against each other.
static func _partner(from: Line, to: Line, at: int, shift: int) -> int:
	if not from.is_loop:
		return roundi(float(at) * to.sides.size() / from.sides.size())
	return roundi(float(posmod(at + shift, from.count())) * to.count() / from.count()) \
			% to.count()


## From one end of the line to the other.
static func _span(mesh: GoBuildMesh, line: Line) -> Vector3:
	return mesh.vertices[line.sides[-1].end] - mesh.vertices[line.sides[0].start]


## How far to turn a loop against the other one for the shortest bridge.
static func _best_shift(mesh: GoBuildMesh, from: Line, to: Line) -> int:
	var best: int = 0
	var best_length: float = INF
	for shift: int in from.count():
		var length: float = 0.0
		for at: int in from.count():
			length += mesh.vertices[from.vertex(at)].distance_to(
					mesh.vertices[to.vertex(_partner(from, to, at, shift))])
		if length < best_length * 0.999999:
			best = shift
			best_length = length
	return best


# ---------------------------------------------------------------------------
# Faces
# ---------------------------------------------------------------------------

## Add the vertices between [param from] and [param to].  Returns those two and all between.
##
## [param pull_from] and [param pull_to] bend the way between them, and [param evenness] is
## 1 for vertices at equal distances if there is no pull.
static func _add_column(
		mesh: GoBuildMesh, from: int, to: int, pull_from: Vector3, pull_to: Vector3,
		steps: int, evenness: float) -> PackedInt32Array:
	var start: Vector3 = mesh.vertices[from]
	var end: Vector3 = mesh.vertices[to]
	var reach: float = start.distance_to(end) * _QUARTER_CIRCLE
	var third: Vector3 = (end - start) / 3.0 * evenness
	var column := PackedInt32Array([from])
	for step: int in range(1, steps):
		if mesh.coincident_groups[from] == mesh.coincident_groups[to]:
			column.append(from)
			continue
		var t: float = float(step) / steps
		column.append(mesh.append_vertex_lerp(from, to, start.bezier_interpolate(
				start + third + pull_from * reach, end - third + pull_to * reach, end, t), t))
	column.append(to)
	return column


## Add the faces between side [param i] of [param from] and its counterpart.
static func _add_strip(
		mesh: GoBuildMesh, from: Line, to: Line, partners: Array[int],
		columns: Array[PackedInt32Array], i: int) -> void:
	var next: int = (i + 1) % columns.size()
	var near: PackedInt32Array = columns[i].duplicate()
	var far: PackedInt32Array = columns[next].duplicate()
	# Each side can have its own copies of the vertices.
	near[0] = from.sides[i].start
	far[0] = from.sides[i].end
	if partners[i] != partners[next]:
		near[-1] = to.sides[partners[i]].start
		far[-1] = to.sides[partners[i]].end

	var source: GoBuildFace = mesh.faces[from.sides[i].face]
	var added: Array[int] = []
	var folds: Array[Vector2i] = []
	for step: int in near.size() - 1:
		var ring: Array[int] = []
		for vi: int in [far[step], near[step], near[step + 1], far[step + 1]]:
			if ring.all(func(other: int) -> bool: return not _is_same_place(mesh, vi, other)):
				ring.append(vi)
		if ring.size() < 3:
			continue
		var face := GoBuildFace.new()
		face.copy_settings_from(source)
		face.part = 0   # The two lines can be different parts.
		face.hidden = false
		face.vertex_indices = ring
		face.uvs.resize(ring.size())
		added.append(mesh.faces.size())
		folds.append(Vector2i(far[step], near[step]))
		mesh.faces.append(face)
	TextureAxes.continue_over(mesh, TextureAxes.with_axes(mesh, source), added, folds)


static func _is_same_place(mesh: GoBuildMesh, a: int, b: int) -> bool:
	return a == b or (maxi(a, b) < mesh.coincident_groups.size()
			and mesh.coincident_groups[a] == mesh.coincident_groups[b])

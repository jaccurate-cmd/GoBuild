## Bevel operation for the edges and the vertices of a [GoBuildMesh].
##
## Each selected edge is replaced by a strip of [param segments] quads, flat with
## one segment and rounded with more.  Any combination of edges can be bevelled
## together, and a closed mesh stays closed.
##
## Works vertex by vertex.  The faces around a vertex are visited in order and
## the vertex is replaced by a ring of points:
##   • one on every unselected edge, slid away from the vertex, and
##   • one inside every face corner lying between two selected edges.
## Neighbouring points are then joined.  Across a selected edge they are joined by
## the end of that edge's strip, and across an unselected corner by the face there.
## If the ring still encloses an area (three points or more) it gets a cap face.
## Every point is shared by all the faces that meet at it, so no gap can open.
##
## Bevelling a vertex is the same with no selected edge: a point on every edge, and a
## cap that cuts the corner off.
##
## [method GoBuildMesh.rebuild_edges] is called automatically inside
## [method apply] and [method apply_to_vertices].
@tool
class_name BevelOperation
extends RefCounted

const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _DISPLACEMENT_SCRIPT := preload("res://addons/go_build/mesh/go_build_displacement.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _HE_GRAPH_SCRIPT := preload("res://addons/go_build/mesh/go_build_half_edge_graph.gd")
const _PLANAR_SCRIPT := preload("res://addons/go_build/uv/planar_projection.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")

## How far the middle of a rounded cap sits from the original vertex, relative to
## the average of its outer points.  Exact for a cube corner, which becomes an
## eighth of a sphere: (3 - √3) / 2.
const _CAP_DEPTH: float = 0.6339746

## Sharpest slide allowed, as distance moved per unit of bevel width.
const _MAX_SLIDE: float = 10.0


## A vertex the bevel creates.  Its position is linear in the bevel width, which
## is what lets [method _limit_width] solve for the widest bevel that fits.
class BevelPoint:
	var rate: Vector3    ## Offset from the original vertex per unit of width.
	var index: int = -1  ## Index in the mesh once created.

	func _init(point_rate: Vector3) -> void:
		rate = point_rate


## The faces around one end of a bevelled edge, in order.
class Fan:
	var vertex: int
	var closed: bool
	## One half-edge leaving [member vertex] per face corner.  Consecutive corners
	## are separated by the edge of the earlier half-edge.
	var corners: Array[int] = []
	## Parallel to [member corners]: the points replacing the vertex in that face,
	## on the side of its incoming and outgoing edge.  Usually the same point.
	var starts: Array[BevelPoint] = []
	var ends: Array[BevelPoint] = []
	## Every distinct point.
	var points: Array[BevelPoint] = []
	## Unselected edge index → the point sliding along it.
	var slides: Dictionary = {}


## Bevel the edges at [param edge_indices] on [param mesh] by [param width], with
## [param segments] steps across.  [param roundness] goes from 0, flat, to 1, a quarter circle
## between square faces.
##
## [param width] is how far each face moves back, or with [param across] the distance between
## the two sides of the bevel.  With [param soft] the new faces are shaded as one smooth surface,
## with a crease around them.
##
## The width is reduced, for the whole selection, to the widest that fits.
## Boundary edges have no second face to bevel towards; they move inward.
## Returns the edges of the new faces, and the boundary edges that moved.
static func apply(
		mesh: GoBuildMesh,
		edge_indices: Array[int],
		width: float,
		segments: int = 1,
		roundness: float = 1.0,
		soft: bool = false,
		across: bool = false,
) -> Array[int]:
	var created: Array[int] = []
	if mesh == null or width <= 0.0:
		return created
	var selected: Dictionary = {}   # edge → how far its faces move back per unit of width
	for ei: int in edge_indices:
		if ei >= 0 and ei < mesh.edges.size() and mesh.topology.half_edge_of(ei) != -1:
			selected[ei] = _setback(mesh, mesh.edges[ei]) if across else 1.0
	if selected.is_empty():
		return created
	var fans: Array[Fan] = _collect_fans(mesh, selected)
	var first_new: int = mesh.faces.size()
	_replace(mesh, fans, selected, width, maxi(segments, 1), clampf(roundness, 0.0, 1.0))
	if soft:
		_smooth_together(mesh, first_new)
	var moved: Array[Vector2i] = _moved_boundary_edges(mesh, fans, selected)
	var compacted: Dictionary = mesh.compact_vertices()
	mesh.rebuild_edges()
	var unique: Dictionary = {}
	for fi: int in range(first_new, mesh.faces.size()):
		for ei: int in mesh.edges_of_face(fi):
			unique[ei] = true
	for ends: Vector2i in moved:
		unique[mesh.find_edge(compacted.get(ends.x, -1), compacted.get(ends.y, -1))] = true
	unique.erase(-1)
	created.assign(unique.keys())
	return created


## Cut off the corners at [param vertex_indices] on [param mesh], [param width] along each
## of their edges.  Returns the vertices around the cuts.
##
## The width is reduced, for the whole selection, to the widest that fits.  Cuts that then
## meet share their vertices, and so do cuts that reach the next corner.
static func apply_to_vertices(
		mesh: GoBuildMesh, vertex_indices: Array[int], width: float) -> Array[int]:
	var created: Array[int] = []
	if mesh == null or width <= 0.0:
		return created
	var fans: Array[Fan] = []
	var visited: Dictionary = {}
	for vi: int in vertex_indices:
		if vi >= 0 and vi < mesh.vertices.size():
			for h: int in mesh.topology.outgoing_half_edges(vi):
				if mesh.topology.face_of(h) != -1:
					_collect_fan(mesh, h, {}, visited, fans)
	if fans.is_empty():
		return created

	_replace(mesh, fans, {}, width, 1)
	var merged: Dictionary = _points_that_meet(mesh, fans)
	WeldOperation.apply_remap(mesh, merged)
	var compacted: Dictionary = mesh.compact_vertices()
	mesh.rebuild_edges()
	for fan: Fan in fans:
		for point: BevelPoint in fan.points:
			var vi: int = compacted.get(merged.get(point.index, point.index), -1)
			if vi != -1 and not created.has(vi):
				created.append(vi)
	return created


## Put the points of [param fans] in place of their vertices, with the strips and caps
## between them.  Leaves the unused vertices, and the mesh's edges out of date.
static func _replace(
		mesh: GoBuildMesh, fans: Array[Fan], selected: Dictionary,
		width: float, segments: int, roundness: float = 1.0) -> void:
	# topology keeps describing the original mesh until rebuild_edges() is called.
	var fan_of: Dictionary = {}      # corner half-edge → its Fan
	var slot_of: Dictionary = {}     # corner half-edge → position within that fan
	for fan: Fan in fans:
		for i: int in fan.corners.size():
			fan_of[fan.corners[i]] = fan
			slot_of[fan.corners[i]] = i

	width = _limit_width(mesh, fan_of, slot_of, width)
	var arcs: Dictionary = {}        # corner half-edge → strip end across its edge
	for fan: Fan in fans:
		_create_points(mesh, fan, width)
		_create_arcs(mesh, fan, selected, width, segments, roundness, arcs)

	var first_new: int = mesh.faces.size()
	for ei: int in selected:
		_add_strip(mesh, ei, segments, arcs)
	for fan: Fan in fans:
		_add_cap(mesh, fan, width, segments, roundness, arcs)
	_move_hard_edges(mesh, fans)
	_update_faces(mesh, first_new, fan_of, slot_of, arcs)

	var new_faces: Array[int] = []
	new_faces.assign(range(first_new, mesh.faces.size()))
	PlanarProjection.apply(mesh, new_faces)


## How far the faces beside [param edge] move back for a bevel that is one unit wide across.
static func _setback(mesh: GoBuildMesh, edge: GoBuildEdge) -> float:
	if edge.face_indices.size() != 2:
		return 1.0
	# Moving back by one unit on both sides leaves a gap as long as the sum of the normals.
	var gap: Vector3 = mesh.compute_face_normal(mesh.faces[edge.face_indices[0]]) \
			+ mesh.compute_face_normal(mesh.faces[edge.face_indices[1]])
	return 1.0 / maxf(gap.length(), 1.0 / _MAX_SLIDE)


## Give the faces from [param first_new] on a smooth group of their own.
static func _smooth_together(mesh: GoBuildMesh, first_new: int) -> void:
	var group: int = 1
	for face: GoBuildFace in mesh.faces:
		group = maxi(group, face.smooth_group + 1)
	for fi: int in range(first_new, mesh.faces.size()):
		mesh.faces[fi].smooth_group = group


## The new ends of the [param selected] edges that have a face on one side only.
static func _moved_boundary_edges(
		mesh: GoBuildMesh, fans: Array[Fan], selected: Dictionary) -> Array[Vector2i]:
	var starts: Dictionary = {}   # half-edge → the vertex it starts at now
	var ends: Dictionary = {}     # half-edge → the vertex it ends at now
	for fan: Fan in fans:
		for i: int in fan.corners.size():
			starts[fan.corners[i]] = fan.ends[i].index
			ends[mesh.topology.prev_of(fan.corners[i])] = fan.starts[i].index
	var result: Array[Vector2i] = []
	for ei: int in selected:
		var h: int = mesh.topology.half_edge_of(ei)
		if mesh.edges[ei].is_boundary():
			result.append(Vector2i(starts[h], ends[h]))
	return result


## The points of [param fans] that ended up where the other end of their edge is, each with
## the vertex there.
static func _points_that_meet(mesh: GoBuildMesh, fans: Array[Fan]) -> Dictionary:
	var ends: Dictionary = {}   # [edge, vertex] → the point that replaced the vertex there
	for fan: Fan in fans:
		for ei: int in fan.slides:
			ends[Vector2i(ei, fan.vertex)] = fan.slides[ei].index
	var merged: Dictionary = {}
	for end: Vector2i in ends:
		var edge: GoBuildEdge = mesh.edges[end.x]
		var other: int = edge.vertex_a + edge.vertex_b - end.y
		other = ends.get(Vector2i(end.x, other), other)
		if other < ends[end] \
				and mesh.vertices[other].is_equal_approx(mesh.vertices[ends[end]]):
			merged[ends[end]] = other
	return merged


# ---------------------------------------------------------------------------
# Planning — no geometry is created here
# ---------------------------------------------------------------------------

## Build one [Fan] per bevelled vertex.  A vertex where separate surfaces touch
## gets one for each surface that has a selected edge.
static func _collect_fans(mesh: GoBuildMesh, selected: Dictionary) -> Array[Fan]:
	var graph: GoBuildHalfEdgeGraph = mesh.topology
	var fans: Array[Fan] = []
	var visited: Dictionary = {}
	for ei: int in selected:
		var h: int = mesh.topology.half_edge_of(ei)
		for corner: int in [h, graph.next_of(h)]:
			_collect_fan(mesh, corner, selected, visited, fans)
	# On an edge whose faces disagree on direction, the second side is a fan of its
	# own that the loop above cannot see.  It keeps the original vertex.
	return fans


## Add the [Fan] that half-edge [param corner] is part of to [param fans], unless one of its
## corners is in [param visited] already.
static func _collect_fan(
		mesh: GoBuildMesh, corner: int, selected: Dictionary,
		visited: Dictionary, fans: Array[Fan]) -> void:
	if visited.has(corner):
		return
	var fan: Fan = _walk_fan(mesh.topology, corner)
	for c: int in fan.corners:
		visited[c] = true
	_plan_points(mesh, fan, selected)
	fans.append(fan)


## Collect the face corners around the origin of half-edge [param corner].
static func _walk_fan(graph: GoBuildHalfEdgeGraph, corner: int) -> Fan:
	var fan := Fan.new()
	fan.vertex = graph.origin_of(corner)

	# Rewind to the boundary, or all the way round when there is none.
	var first: int = corner
	while true:
		var back: int = graph.twin_of(graph.prev_of(first))
		if graph.face_of(back) == -1:
			break
		first = back
		if first == corner:
			fan.closed = true
			break

	var h: int = first
	while true:
		fan.corners.append(h)
		var across: int = graph.twin_of(h)
		if graph.face_of(across) == -1:
			break
		h = graph.next_of(across)
		if h == first:
			break
	return fan


## Decide which points replace the fan's vertex and which corner uses which.
static func _plan_points(mesh: GoBuildMesh, fan: Fan, selected: Dictionary) -> void:
	var graph: GoBuildHalfEdgeGraph = mesh.topology
	var inner: Array[BevelPoint] = []   # Per corner: its point if between two selected edges.
	var slide_rates: Dictionary = {}    # Unselected edge → distances its neighbours ask for.
	var slide_dirs: Dictionary = {}
	var setbacks: Array[float] = []     # Of the selected edges here.

	for h: int in fan.corners:
		var before: int = graph.prev_of(h)
		var normal: Vector3 = mesh.compute_face_normal(mesh.faces[graph.face_of(h)])
		var origin: Vector3 = mesh.vertices[fan.vertex]
		var dir_in: Vector3 = (mesh.vertices[graph.origin_of(before)] - origin).normalized()
		var dir_out: Vector3 = (mesh.vertices[graph.destination(h)] - origin).normalized()
		# Directions into the face, square to each of the two edges.
		var inward_in: Vector3 = dir_in.cross(normal).normalized()
		var inward_out: Vector3 = normal.cross(dir_out).normalized()
		var edge_in: int = graph.get_half_edge(before).edge
		var edge_out: int = graph.get_half_edge(h).edge

		for ei: int in [edge_in, edge_out]:
			if selected.has(ei):
				setbacks.append(selected[ei])
		var point: BevelPoint = null
		if selected.has(edge_in) and selected.has(edge_out):
			# As far from each of the two edges as that one asks for.
			var mean: float = (selected[edge_in] + selected[edge_out]) * 0.5
			var rest: float = (selected[edge_in] - selected[edge_out]) * 0.5
			var cosine: float = inward_in.dot(inward_out)
			point = BevelPoint.new(
					(inward_in + inward_out) * mean / maxf(1.0 + cosine, 1.0 / _MAX_SLIDE)
					+ (inward_in - inward_out) * rest / maxf(1.0 - cosine, 1.0 / _MAX_SLIDE))
		inner.append(point)

		for side: Array in [
				[edge_in, dir_in, edge_out, inward_out],
				[edge_out, dir_out, edge_in, inward_in]]:
			if selected.has(side[0]):
				continue
			slide_dirs[side[0]] = side[1]
			if not slide_rates.has(side[0]):
				slide_rates[side[0]] = []
			if selected.has(side[2]):
				var gain: float = (side[1] as Vector3).dot(side[3])
				# An edge running on in line with the bevel can only slide by the width.
				(slide_rates[side[0]] as Array).append(
						selected[side[2]] / (gain if gain > 1.0 / _MAX_SLIDE else 1.0))

	var usual: float = 1.0 if setbacks.is_empty() else _mean(setbacks)
	for ei: int in slide_rates:
		var asked: Array = slide_rates[ei]
		var rate: float = usual if asked.is_empty() else _mean(asked)
		fan.slides[ei] = BevelPoint.new(slide_dirs[ei] * rate)

	for i: int in fan.corners.size():
		var h: int = fan.corners[i]
		var on_in: BevelPoint = fan.slides.get(graph.get_half_edge(graph.prev_of(h)).edge)
		var on_out: BevelPoint = fan.slides.get(graph.get_half_edge(h).edge)
		var fallback: BevelPoint = inner[i]
		fan.starts.append(on_in if on_in != null else (on_out if on_out != null else fallback))
		fan.ends.append(on_out if on_out != null else (on_in if on_in != null else fallback))
		for point: BevelPoint in [fan.starts[i], fan.ends[i]]:
			if not fan.points.has(point):
				fan.points.append(point)


static func _mean(values: Array) -> float:
	return values.reduce(func(sum: float, value: float) -> float: return sum + value) / values.size()


## Return [param width], reduced if needed so no face edge shrinks past nothing.
static func _limit_width(
		mesh: GoBuildMesh, fan_of: Dictionary, slot_of: Dictionary, width: float) -> float:
	var graph: GoBuildHalfEdgeGraph = mesh.topology
	for corner: int in fan_of:
		for h: int in [corner, graph.prev_of(corner)]:
			var after: int = graph.next_of(h)
			var along: Vector3 = mesh.vertices[graph.origin_of(after)] \
					- mesh.vertices[graph.origin_of(h)]
			var length: float = along.length()
			if length < 1e-8:
				continue
			var shrink: float = 0.0
			if fan_of.has(h):
				shrink += fan_of[h].ends[slot_of[h]].rate.dot(along) / length
			if fan_of.has(after):
				shrink -= fan_of[after].starts[slot_of[after]].rate.dot(along) / length
			if shrink > 1e-6:
				width = minf(width, length / shrink)
	return width


# ---------------------------------------------------------------------------
# Building
# ---------------------------------------------------------------------------

static func _create_points(mesh: GoBuildMesh, fan: Fan, width: float) -> void:
	for point: BevelPoint in fan.points:
		point.index = mesh.append_vertex_from(
				fan.vertex, mesh.vertices[fan.vertex] + point.rate * width)


## Create the vertices across the end of every strip at this fan.
##
## [param arcs] receives, for each corner followed by a selected edge, the
## [code]segments + 1[/code] vertices leading over it to the next corner.
static func _create_arcs(
		mesh: GoBuildMesh, fan: Fan, selected: Dictionary,
		width: float, segments: int, roundness: float, arcs: Dictionary) -> void:
	var count: int = fan.corners.size()
	var first_arc: Array[int] = []
	for i: int in (count if fan.closed else count - 1):
		var h: int = fan.corners[i]
		if not selected.has(mesh.topology.get_half_edge(h).edge):
			continue
		var from: BevelPoint = fan.ends[i]
		var to: BevelPoint = fan.starts[(i + 1) % count]
		var arc: Array[int] = [from.index]
		if fan.points.size() == 2 and not first_arc.is_empty() and from != to:
			# Two strips meeting along one mitre: both must use the same vertices.
			arc.assign(first_arc)
			arc.reverse()
		else:
			# Between a straight line and a quarter ellipse, which leaves each side in line
			# with its face.  For square faces that is a true quarter circle.
			var a: Vector3 = from.rate * width
			var b: Vector3 = to.rate * width
			for step: int in range(1, segments):
				var along: float = float(step) / segments
				var angle: float = PI * 0.5 * along
				var part_a: float = lerpf(1.0 - along, 1.0 - sin(angle), roundness)
				var part_b: float = lerpf(along, 1.0 - cos(angle), roundness)
				arc.append(from.index if from == to else mesh.append_vertex_from(
						fan.vertex, mesh.vertices[fan.vertex]
						+ a * part_a + b * part_b))
			arc.append(to.index)
			first_arc = arc
		arcs[h] = arc


## Fill the gap along selected edge [param ei].
static func _add_strip(mesh: GoBuildMesh, ei: int, segments: int, arcs: Dictionary) -> void:
	var h: int = mesh.topology.half_edge_of(ei)
	var twin: int = mesh.topology.twin_of(h)
	if not arcs.has(h) or not arcs.has(twin):
		return   # Boundary edge.
	var near: Array[int] = arcs[h]
	var far: Array[int] = arcs[twin]
	for j: int in segments:
		_add_face(mesh, mesh.topology.face_of(h),
				[near[j], near[j + 1], far[segments - j - 1], far[segments - j]])


## Close the ring of points around a fan, if it encloses anything.
static func _add_cap(
		mesh: GoBuildMesh, fan: Fan, width: float, segments: int, roundness: float,
		arcs: Dictionary) -> void:
	if fan.points.size() < 3:
		return
	var ring: Array[int] = []
	var arc_count: int = 0
	for i: int in fan.corners.size():
		ring.append(fan.starts[i].index)
		ring.append(fan.ends[i].index)
		if arcs.has(fan.corners[i]):
			ring.append_array(arcs[fan.corners[i]])
			arc_count += 1
	# Corners are visited clockwise; faces wind counter-clockwise.
	ring.reverse()
	ring = _without_repeats(ring)

	var source: int = mesh.topology.face_of(fan.corners[0])
	if segments == 1 or arc_count < 2:
		_add_face(mesh, source, ring)
		return
	# ponytail: triangles to one centre point; swap for a quad grid if corners look
	# faceted at high segment counts.
	var centre := Vector3.ZERO
	for point: BevelPoint in fan.points:
		centre += point.rate * width / fan.points.size()
	var ci: int = mesh.append_vertex_from(
			fan.vertex, mesh.vertices[fan.vertex] + centre * lerpf(1.0, _CAP_DEPTH, roundness))
	for i: int in ring.size():
		_add_face(mesh, source, [ring[i], ring[(i + 1) % ring.size()], ci])


## Append a face over [param ring] that looks like face [param source].
static func _add_face(mesh: GoBuildMesh, source: int, ring: Array[int]) -> void:
	ring = _without_repeats(ring)
	if ring.size() < 3:
		return
	var face := GoBuildFace.new()
	face.vertex_indices = ring
	face.material_index = mesh.faces[source].material_index
	face.smooth_group = mesh.faces[source].smooth_group
	mesh.faces.append(face)


## Drop entries equal to the one before them, treating the ring as a loop.
static func _without_repeats(ring: Array[int]) -> Array[int]:
	var result: Array[int] = []
	for i: int in ring.size():
		if ring[i] != ring[i - 1]:
			result.append(ring[i])
	return result


## Replace the bevelled vertices in every original face.
static func _update_faces(
		mesh: GoBuildMesh, face_count: int,
		fan_of: Dictionary, slot_of: Dictionary, arcs: Dictionary) -> void:
	for fi: int in face_count:
		var half_edges: Array[int] = mesh.topology.half_edges_of_face(fi)
		if not half_edges.any(func(h: int) -> bool: return fan_of.has(h)):
			continue
		var face: GoBuildFace = mesh.faces[fi]
		var old: GoBuildFace = face.clone()
		GoBuildDisplacement.hold(face)
		var has_uvs: bool = old.uvs.size() == half_edges.size()
		var has_uv2s: bool = old.uv2s.size() == half_edges.size()
		face.vertex_indices.clear()
		face.uvs.clear()
		face.uv2s.clear()
		for k: int in half_edges.size():
			var h: int = half_edges[k]
			var replacement: Array[int] = [old.vertex_indices[k]]
			if fan_of.has(h):
				replacement = _corner_vertices(fan_of[h], slot_of[h], arcs)
			for vi: int in replacement:
				face.vertex_indices.append(vi)
				if has_uvs:
					face.uvs.append(_uv_at(mesh, old, old.uvs, k, vi))
				if has_uv2s:
					face.uv2s.append(_uv_at(mesh, old, old.uv2s, k, vi))


## Vertices replacing the fan's vertex in its face at [param slot], in face order.
static func _corner_vertices(fan: Fan, slot: int, arcs: Dictionary) -> Array[int]:
	var from: BevelPoint = fan.starts[slot]
	var to: BevelPoint = fan.ends[slot]
	if from == to:
		return [from.index]
	if fan.closed and fan.points.size() == 2:
		# No cap here: this face itself borders the end of the strip.
		for h: int in fan.corners:
			if arcs.has(h):
				var arc: Array[int] = []
				arc.assign(arcs[h])
				arc.reverse()
				return arc
	return [from.index, to.index]


## Texture coordinate of vertex [param vi], which lies near corner [param k] of
## [param face], extending the mapping the face has at that corner.
static func _uv_at(
		mesh: GoBuildMesh, face: GoBuildFace, uvs: Array[Vector2], k: int, vi: int) -> Vector2:
	var count: int = uvs.size()
	var after: int = (k + 1) % count
	var origin: Vector3 = mesh.vertices[face.vertex_indices[k]]
	var a: Vector3 = mesh.vertices[face.vertex_indices[after]] - origin
	var b: Vector3 = mesh.vertices[face.vertex_indices[k - 1]] - origin
	var offset: Vector3 = mesh.vertices[vi] - origin
	var uv_a: Vector2 = uvs[after] - uvs[k]
	var uv_b: Vector2 = uvs[k - 1] - uvs[k]
	# Solve offset = a·s + b·t, least squares.
	var ab: float = a.dot(b)
	var det: float = a.length_squared() * b.length_squared() - ab * ab
	if det <= 1e-8 * a.length_squared() * b.length_squared():
		return uvs[k] + uv_a * (offset.dot(a) / maxf(a.length_squared(), 1e-12))
	var s: float = (offset.dot(a) * b.length_squared() - offset.dot(b) * ab) / det
	var t: float = (offset.dot(b) * a.length_squared() - offset.dot(a) * ab) / det
	return uvs[k] + uv_a * s + uv_b * t


## Keep hard edges that end at a bevelled vertex attached to the moved end.
static func _move_hard_edges(mesh: GoBuildMesh, fans: Array[Fan]) -> void:
	var moved: Dictionary = {}   # edge index → {old vertex: new vertex}
	for fan: Fan in fans:
		for ei: int in fan.slides:
			if not moved.has(ei):
				moved[ei] = {}
			moved[ei][fan.vertex] = fan.slides[ei].index
	for i: int in mesh.hard_edge_pairs.size():
		var pair: Vector2i = mesh.hard_edge_pairs[i]
		var ends: Dictionary = moved.get(mesh.find_edge(pair.x, pair.y), {})
		var a: int = ends.get(pair.x, pair.x)
		var b: int = ends.get(pair.y, pair.y)
		mesh.hard_edge_pairs[i] = Vector2i(mini(a, b), maxi(a, b))

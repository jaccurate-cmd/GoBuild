## Half-edge connectivity graph for a [GoBuildMesh].
##
## This is the authoritative topology layer.  [member GoBuildMesh.vertices] and
## [member GoBuildFace.vertex_indices] remain the serialised authoring form, but
## every adjacency question — what is across this edge, what surrounds this
## vertex, where are the holes, is this mesh manifold — is answered here.
##
## [member GoBuildMesh.topology] builds the graph wholesale when it is needed; it is
## never mutated incrementally.  Operations change faces and vertices, then let
## the rebuild re-derive connectivity.
##
## [b]Structure.[/b]  Each side of each face becomes one interior half-edge,
## linked into a cyclic [member GoBuildHalfEdge.next] / [member GoBuildHalfEdge.prev]
## loop.  Twins are matched by looking for the same vertex pair traversed in the
## opposite direction, which is exactly the condition consistent CCW winding
## guarantees.  Any edge left with one adjacent face gets a synthesised boundary
## half-edge so twins are total and holes are walkable.
##
## [b]Non-manifold input.[/b]  An edge used by three or more faces, or by two
## faces wound the same way, cannot be represented by a half-edge pair.  Such
## edges are recorded in [member non_manifold_edges] and their surplus
## half-edges are treated as boundaries rather than aborting the build, so a
## partially broken mesh stays editable.
@tool
class_name GoBuildHalfEdgeGraph
extends RefCounted

# Self-preloads — dependency order.  GoBuildFace and GoBuildHalfEdge appear as
# type annotations below, so they must be registered before this file parses.
const _HALF_EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_half_edge.gd")
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")

## Every half-edge in the mesh: all interior half-edges first, then all
## synthesised boundary half-edges.
var half_edges: Array[GoBuildHalfEdge] = []

## Indices into [member GoBuildMesh.edges] that could not be represented as a
## clean half-edge pair.  Empty for a well-formed mesh; see
## [method is_manifold].
var non_manifold_edges: Array[int] = []

## Number of interior (face-backed) half-edges.  Entries at or above this index
## in [member half_edges] are boundary half-edges.
var interior_count: int = 0

## Maps vertex index → array of half-edge indices originating at that vertex.
var _vertex_outgoing: Dictionary = {}

## Maps face index → index of one half-edge belonging to that face.
## Parallel to [member GoBuildMesh.faces]; [code]-1[/code] for degenerate faces.
var _face_first: Array[int] = []

## Maps edge index → one of its half-edges.  See [method half_edge_of].
var _edge_first: Array[int] = []

## Maps directed key [code]"origin_destination"[/code] → half-edge index.
var _directed_lookup: Dictionary = {}


## Discard all connectivity.  Leaves the graph in the same state as a fresh
## instance.
func clear() -> void:
	half_edges.clear()
	non_manifold_edges.clear()
	interior_count = 0
	_vertex_outgoing.clear()
	_face_first.clear()
	_edge_first.clear()
	_directed_lookup.clear()


## Rebuild the whole graph from face data.
##
## [param faces] is [member GoBuildMesh.faces].
## [param edge_lookup] is [member GoBuildMesh._edge_lookup], mapping the
## [method edge_key] of an undirected edge to its index in
## [member GoBuildMesh.edges]; it supplies [member GoBuildHalfEdge.edge].
## [param vertex_count] is [member GoBuildMesh.vertices].size(), used to give
## isolated vertices an empty outgoing list rather than no entry at all.
func build(faces: Array[GoBuildFace], edge_lookup: Dictionary, vertex_count: int) -> void:
	clear()
	_build_interior(faces, edge_lookup)
	_match_twins()
	_build_boundary()
	_index_vertices(vertex_count)
	_index_edges(edge_lookup.size())


## Key identifying the undirected edge between two vertices, in either order.
static func edge_key(va: int, vb: int) -> int:
	return _directed_key(mini(va, vb), maxi(va, vb))


## Key identifying the direction [param from] → [param to].
## Packed into one integer: far cheaper to build and hash than a string.
static func _directed_key(from: int, to: int) -> int:
	return (from << 32) | to


# ---------------------------------------------------------------------------
# Build stages
# ---------------------------------------------------------------------------

## Create one half-edge per face corner and link each face into a cyclic loop.
## Registers each directed vertex pair; a pair seen twice means the mesh is
## non-manifold across that edge, so the duplicate is left unregistered and will
## fall through to boundary handling.
func _build_interior(faces: Array[GoBuildFace], edge_lookup: Dictionary) -> void:
	_face_first.resize(faces.size())
	for fi: int in faces.size():
		var vis: Array[int] = faces[fi].vertex_indices
		var vc: int = vis.size()
		if vc < 3:
			_face_first[fi] = -1
			continue

		var base: int = half_edges.size()
		_face_first[fi] = base
		for i: int in vc:
			var va: int = vis[i]
			var vb: int = vis[(i + 1) % vc]
			var he := GoBuildHalfEdge.new()
			he.origin = va
			he.face = fi
			he.next = base + (i + 1) % vc
			he.prev = base + (i - 1 + vc) % vc
			he.edge = int(edge_lookup.get(edge_key(va, vb), -1))
			half_edges.append(he)

			var dkey: int = _directed_key(va, vb)
			if _directed_lookup.has(dkey):
				_record_non_manifold(he.edge)
			else:
				_directed_lookup[dkey] = base + i

	interior_count = half_edges.size()


## Pair each interior half-edge with the half-edge running the same vertex pair
## in reverse.  Leaves [member GoBuildHalfEdge.twin] at [code]-1[/code] where no
## such half-edge exists — those become boundaries in [method _build_boundary].
##
## A half-edge only takes a twin if it is the one registered for its own
## direction.  On a non-manifold edge the surplus half-edges are unregistered,
## and letting them look up a reverse would hand them a partner that is already
## twinned to someone else, breaking reciprocity.  Leaving them unpaired sends
## them down the boundary path instead, which keeps the graph walkable.
func _match_twins() -> void:
	for hi: int in interior_count:
		var he: GoBuildHalfEdge = half_edges[hi]
		var dst: int = half_edges[he.next].origin
		if int(_directed_lookup.get(_directed_key(he.origin, dst), -1)) != hi:
			continue
		he.twin = int(_directed_lookup.get(_directed_key(dst, he.origin), -1))


## Synthesise a boundary half-edge for every unpaired interior half-edge, then
## link those boundary half-edges into cyclic loops around each hole.
func _build_boundary() -> void:
	for hi: int in interior_count:
		if half_edges[hi].twin != -1:
			continue
		var interior: GoBuildHalfEdge = half_edges[hi]
		var b := GoBuildHalfEdge.new()
		b.origin = half_edges[interior.next].origin
		b.face = -1
		b.edge = interior.edge
		b.twin = hi
		var bi: int = half_edges.size()
		interior.twin = bi
		half_edges.append(b)
		_directed_lookup[_directed_key(b.origin, interior.origin)] = bi

	for bi: int in range(interior_count, half_edges.size()):
		_link_boundary_next(bi)


## Find the boundary half-edge that continues the hole loop after [param bi] and
## link them.
##
## [param bi] ends at vertex [code]a[/code] (the origin of its interior twin).
## Rotating around [code]a[/code] through the face fan — step to the previous
## half-edge of the current face, then cross to its twin — reaches every edge
## incident to [code]a[/code] in order.  The first twin that is itself a
## boundary is the one leaving [code]a[/code] along the same hole.
func _link_boundary_next(bi: int) -> void:
	var cur: int = half_edges[bi].twin
	var guard: int = half_edges.size()
	while guard > 0:
		guard -= 1
		var t: int = half_edges[half_edges[cur].prev].twin
		if t == -1:
			return
		if half_edges[t].is_boundary():
			half_edges[bi].next = t
			half_edges[t].prev = bi
			return
		cur = t


## Bucket every half-edge under the vertex it leaves, giving vertices with no
## incident geometry an explicit empty entry.
func _index_vertices(vertex_count: int) -> void:
	for vi: int in vertex_count:
		_vertex_outgoing[vi] = [] as Array[int]
	for hi: int in half_edges.size():
		var origin: int = half_edges[hi].origin
		if not _vertex_outgoing.has(origin):
			_vertex_outgoing[origin] = [] as Array[int]
		(_vertex_outgoing[origin] as Array).append(hi)


## Interior half-edges come first, so they are preferred.
func _index_edges(edge_count: int) -> void:
	_edge_first.resize(edge_count)
	_edge_first.fill(-1)
	for hi: int in half_edges.size():
		var ei: int = half_edges[hi].edge
		if ei != -1 and _edge_first[ei] == -1:
			_edge_first[ei] = hi


## Record [param ei] as non-manifold, ignoring repeats and unresolved edges.
func _record_non_manifold(ei: int) -> void:
	if ei != -1 and not non_manifold_edges.has(ei):
		non_manifold_edges.append(ei)


# ---------------------------------------------------------------------------
# Element access
# ---------------------------------------------------------------------------

## Returns the half-edge at [param hi], or [code]null[/code] when [param hi] is
## out of range.
func get_half_edge(hi: int) -> GoBuildHalfEdge:
	if hi < 0 or hi >= half_edges.size():
		return null
	return half_edges[hi]


## Returns one of the two half-edges along edge [param ei] of [member GoBuildMesh.edges], one with
## a face if there is any, or [code]-1[/code].  This is where to start from a selected edge.
func half_edge_of(ei: int) -> int:
	return _edge_first[ei] if ei >= 0 and ei < _edge_first.size() else -1


## Returns the vertex index this half-edge points toward, or [code]-1[/code]
## when [param hi] is out of range.
func destination(hi: int) -> int:
	var he: GoBuildHalfEdge = get_half_edge(hi)
	if he == null:
		return -1
	if he.next != -1:
		return half_edges[he.next].origin
	if he.twin != -1:
		return half_edges[he.twin].origin
	return -1


## Returns the vertex index this half-edge points away from, or [code]-1[/code].
func origin_of(hi: int) -> int:
	var he: GoBuildHalfEdge = get_half_edge(hi)
	return -1 if he == null else he.origin


## Returns the opposing half-edge index, or [code]-1[/code].
func twin_of(hi: int) -> int:
	var he: GoBuildHalfEdge = get_half_edge(hi)
	return -1 if he == null else he.twin


## Returns the next half-edge index around this face or hole, or [code]-1[/code].
func next_of(hi: int) -> int:
	var he: GoBuildHalfEdge = get_half_edge(hi)
	return -1 if he == null else he.next


## Returns the previous half-edge index around this face or hole, or [code]-1[/code].
func prev_of(hi: int) -> int:
	var he: GoBuildHalfEdge = get_half_edge(hi)
	return -1 if he == null else he.prev


## Returns the face index this half-edge belongs to, or [code]-1[/code] when it
## is a boundary half-edge or [param hi] is out of range.
func face_of(hi: int) -> int:
	var he: GoBuildHalfEdge = get_half_edge(hi)
	return -1 if he == null else he.face


## Returns the undirected edge index this half-edge is one side of, or
## [code]-1[/code].
func edge_of(hi: int) -> int:
	var he: GoBuildHalfEdge = get_half_edge(hi)
	return -1 if he == null else he.edge


# ---------------------------------------------------------------------------
# Traversal
# ---------------------------------------------------------------------------

## Returns the half-edge running from [param va] to [param vb], or
## [code]-1[/code] if the mesh has no such directed side.
##
## Direction matters: the half-edge from [param vb] to [param va] is its twin
## and has a different index.
func half_edge_between(va: int, vb: int) -> int:
	return int(_directed_lookup.get(_directed_key(va, vb), -1))


## Returns every half-edge bordering face [param fi] in winding order, starting
## from the face's first corner.  Empty when the face is degenerate or
## [param fi] is out of range.
func half_edges_of_face(fi: int) -> Array[int]:
	var result: Array[int] = []
	if fi < 0 or fi >= _face_first.size():
		return result
	var start: int = _face_first[fi]
	if start == -1:
		return result
	var cur: int = start
	var guard: int = half_edges.size()
	while guard > 0:
		guard -= 1
		result.append(cur)
		cur = half_edges[cur].next
		if cur == -1 or cur == start:
			break
	return result


## Returns every half-edge originating at vertex [param vi], including boundary
## half-edges.  The count is the vertex's valence for a manifold mesh.
func outgoing_half_edges(vi: int) -> Array[int]:
	var result: Array[int] = []
	if _vertex_outgoing.has(vi):
		result.assign(_vertex_outgoing[vi])
	return result


## Returns the distinct vertex indices connected to [param vi] by one edge.
func neighbours_of_vertex(vi: int) -> Array[int]:
	var seen: Dictionary = {}
	for hi: int in outgoing_half_edges(vi):
		var dst: int = destination(hi)
		if dst != -1:
			seen[dst] = true
	var result: Array[int] = []
	result.assign(seen.keys())
	return result


## Returns the distinct faces touching vertex [param vi], boundaries excluded.
func faces_of_vertex(vi: int) -> Array[int]:
	var seen: Dictionary = {}
	for hi: int in outgoing_half_edges(vi):
		var fi: int = half_edges[hi].face
		if fi != -1:
			seen[fi] = true
	var result: Array[int] = []
	result.assign(seen.keys())
	return result


## Returns the face on the far side of the half-edge at [param hi], or
## [code]-1[/code] when the half-edge backs onto a hole.
func opposite_face(hi: int) -> int:
	return face_of(twin_of(hi))


# ---------------------------------------------------------------------------
# Topology queries
# ---------------------------------------------------------------------------

## Returns [code]true[/code] when vertex [param vi] lies on a hole, i.e. at
## least one of its incident half-edges is a boundary.
func is_boundary_vertex(vi: int) -> bool:
	for hi: int in outgoing_half_edges(vi):
		if half_edges[hi].is_boundary():
			return true
		if half_edges[hi].twin != -1 and half_edges[half_edges[hi].twin].is_boundary():
			return true
	return false


## Returns [code]true[/code] when the half-edge at [param hi] or its twin
## borders a hole.
func is_boundary_edge(hi: int) -> bool:
	if half_edges.is_empty() or hi < 0 or hi >= half_edges.size():
		return false
	if half_edges[hi].is_boundary():
		return true
	var t: int = half_edges[hi].twin
	return t != -1 and half_edges[t].is_boundary()


## Returns [code]true[/code] when every edge is shared by at most two
## consistently wound faces, i.e. the graph is a valid half-edge structure.
func is_manifold() -> bool:
	return non_manifold_edges.is_empty()


## Returns [code]true[/code] when the mesh has no holes: every half-edge is
## backed by a face.
func is_closed() -> bool:
	return interior_count == half_edges.size()


## Returns every boundary loop as an ordered array of boundary half-edge
## indices.  A closed mesh returns an empty array; each hole contributes one
## loop wound opposite to the faces beside it.
func boundary_loops() -> Array[Array]:
	var loops: Array[Array] = []
	var visited: Dictionary = {}
	for start: int in range(interior_count, half_edges.size()):
		if visited.has(start):
			continue
		var loop: Array[int] = []
		var cur: int = start
		var guard: int = half_edges.size()
		while guard > 0 and cur != -1 and not visited.has(cur):
			guard -= 1
			visited[cur] = true
			loop.append(cur)
			cur = half_edges[cur].next
		if not loop.is_empty():
			loops.append(loop)
	return loops


## Returns the ordered vertex ring of each boundary loop, suitable for feeding
## straight into a fill or bridge operation.
func boundary_vertex_loops() -> Array[Array]:
	var result: Array[Array] = []
	for loop: Array in boundary_loops():
		var ring: Array[int] = []
		for hi: int in loop:
			ring.append(half_edges[hi].origin)
		result.append(ring)
	return result

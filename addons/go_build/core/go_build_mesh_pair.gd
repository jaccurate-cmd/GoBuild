## Two meshes that are edited together, seen as one, for tools that go from the selected edges
## or faces of one to those of the other.
@tool
class_name GoBuildMeshPair
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _OBJECT_TOOLS_SCRIPT  := preload("res://addons/go_build/core/go_build_object_tools.gd")
const _MERGE_SCRIPT  := preload(
		"res://addons/go_build/mesh/operations/merge_meshes_operation.gd")
const _BRIDGE_SCRIPT := preload("res://addons/go_build/mesh/operations/bridge_operation.gd")
const _WELD_SCRIPT   := preload("res://addons/go_build/mesh/operations/weld_operation.gd")
const _SNAP_SCRIPT   := preload(
		"res://addons/go_build/mesh/operations/edge_merge_operation.gd")
const _CORNER_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/snap_corner_operation.gd")

## How far apart edges can be to count as lying on each other.
const _TOUCHING: float = 1e-4

## The one that stays if they become one node, see [method GoBuildObjectTools.node_to_keep].
var base: GoBuildMeshInstance
var other: GoBuildMeshInstance
## Both in one mesh, in the mesh space of [member base].
var mesh: GoBuildMesh
## The selected edges in [member mesh], first those of [member base].
var edges: Array[int] = []
## The selected faces, likewise.
var faces: Array[int] = []

var _added: GoBuildMesh
var _placement: Transform3D
## The ends of [member edges].
var _ends: Array[Vector2i] = []


## The two meshes among [param leader] and its partners for which [param count] returns 1, or
## none if it does not return 0 for all others.
static func find(leader: GoBuildMeshInstance, count: Callable) -> Array[GoBuildMeshInstance]:
	var found: Array[GoBuildMeshInstance] = []
	for node: GoBuildMeshInstance in leader.partners.all():
		var number: int = count.call(node)
		if number > 1:
			return []
		if number == 1:
			found.append(node)
	if found.size() != 2:
		found.clear()
	return found


## The two meshes whose selected edges are to be merged: those with one each, or with some that
## lie on each other.  None if edges are selected on more meshes, or on one.
static func find_to_merge(leader: GoBuildMeshInstance) -> Array[GoBuildMeshInstance]:
	var found: Array[GoBuildMeshInstance] = []
	found.assign(leader.partners.all().filter(func(node: GoBuildMeshInstance) -> bool:
			return count_edges(node) > 0))
	if found.size() != 2 or not (found.all(func(node: GoBuildMeshInstance) -> bool:
			return count_edges(node) == 1) or _touch(found[0], found[1])):
		found.clear()
	return found


## Whether a selected open edge of one lies on one of the other.
static func _touch(first: GoBuildMeshInstance, second: GoBuildMeshInstance) -> bool:
	var ends: PackedVector3Array = _open_ends(first, first)
	var from: int = ends.size()
	ends.append_array(_open_ends(second, first))
	var points: Array[Vector3] = []
	points.assign(ends)
	var spots: Array[int] = WeldOperation.group_by_distance(points, _TOUCHING)
	var places: Dictionary = {}
	for i: int in range(0, spots.size(), 2):
		var place := Vector2i(mini(spots[i], spots[i + 1]), maxi(spots[i], spots[i + 1]))
		if i < from:
			places[place] = true
		elif places.has(place):
			return true
	return false


## The two ends of each selected open edge of [param node], in the mesh space of [param to].
static func _open_ends(
		node: GoBuildMeshInstance, to: GoBuildMeshInstance) -> PackedVector3Array:
	var ends := PackedVector3Array()
	for ei: int in node.selection.get_selected_edges():
		var edge: GoBuildEdge = node.go_build_mesh.edges[ei]
		if edge.is_boundary():
			ends.append(node.go_build_mesh.vertices[edge.vertex_a])
			ends.append(node.go_build_mesh.vertices[edge.vertex_b])
	return GoBuildObjectTools.placement(node, to) * ends


## For [method find]: how many edges are selected.
static func count_edges(node: GoBuildMeshInstance) -> int:
	return node.selection.get_selected_edges().size()


## For [method find]: how many lines or loops the selected open edges form.
static func count_lines(node: GoBuildMeshInstance) -> int:
	return BridgeOperation.count_lines(node.go_build_mesh, node.selection.get_selected_edges())


## For [method find]: how many lines or loops go around the selected faces.
static func count_face_groups(node: GoBuildMeshInstance) -> int:
	return BridgeOperation.count_face_lines(
			node.go_build_mesh, node.selection.get_selected_faces())


func _init(nodes: Array[GoBuildMeshInstance]) -> void:
	base = GoBuildObjectTools.node_to_keep(nodes)
	other = nodes[1] if base == nodes[0] else nodes[0]
	_added = GoBuildObjectTools.mesh_for_merge(other, base)
	_placement = GoBuildObjectTools.placement(other, base)
	for node: GoBuildMeshInstance in [base, other]:
		var first: int = 0 if node == base else base.go_build_mesh.vertices.size()
		for ei: int in node.selection.get_selected_edges():
			var edge: GoBuildEdge = node.go_build_mesh.edges[ei]
			_ends.append(Vector2i(edge.vertex_a + first, edge.vertex_b + first))
		for fi: int in node.selection.get_selected_faces():
			faces.append(fi if node == base else base.go_build_mesh.faces.size() + fi)
	mesh = base.go_build_mesh.copy()
	edges = _add_to(mesh)


## Why [method bridge] would fail, or an empty string.
func find_problem() -> String:
	return BridgeOperation.find_problem(mesh, edges) if faces.is_empty() \
			else BridgeOperation.find_face_problem(mesh, faces)


## Bridge the selected edges or faces in [param joined], which is the mesh of [member base] as
## it was, after adding the other mesh to it.  See [method BridgeOperation.apply] and
## [method BridgeOperation.apply_to_faces].
func bridge(
		joined: GoBuildMesh, steps: int = 1, curve: float = 0.0, twist: int = 0) -> Array[int]:
	var ends: Array[int] = _add_to(joined)
	if not faces.is_empty():
		return BridgeOperation.apply_to_faces(joined, faces, steps, curve, twist)
	return BridgeOperation.apply(joined, ends, steps, curve, twist)


## Whether [method merge] can join the selected edges: only open ones can take another face.
func can_merge() -> bool:
	return edges.all(func(ei: int) -> bool: return mesh.edges[ei].is_boundary())


## Join the selected edges in [param joined], which is as for [method bridge].  Two meet halfway,
## or by [param weight] nearer to that of [member base], 0, or the other one, 1;
## of more, those that lie on each other are joined.  Returns the selected edges as they are then.
func merge(joined: GoBuildMesh, weight: float = 0.5) -> Array[int]:
	var picked: Array[int] = _add_to(joined)
	var places: Array[PackedVector3Array] = []
	for ei: int in picked:
		var edge: GoBuildEdge = joined.edges[ei]
		places.append([joined.vertices[edge.vertex_a], joined.vertices[edge.vertex_b]])
	if picked.size() == 2:
		var ends: Vector2i = EdgeMergeOperation.paired_ends(
				joined, joined.edges[picked[0]], joined.edges[picked[1]])
		places = [PackedVector3Array([
				places[0][0].lerp(joined.vertices[ends.x], weight),
				places[0][1].lerp(joined.vertices[ends.y], weight)])]
	EdgeMergeOperation.merge_edges(joined, picked, weight)
	return _edges_at(joined, places)


static func _edges_at(joined: GoBuildMesh, places: Array[PackedVector3Array]) -> Array[int]:
	var found: Array[int] = []
	for ei: int in joined.edges.size():
		var a: Vector3 = joined.vertices[joined.edges[ei].vertex_a]
		var b: Vector3 = joined.vertices[joined.edges[ei].vertex_b]
		for ends: PackedVector3Array in places:
			if maxf(a.distance_to(ends[0]), b.distance_to(ends[1])) < _TOUCHING * 2.0 \
					or maxf(a.distance_to(ends[1]), b.distance_to(ends[0])) < _TOUCHING * 2.0:
				found.append(ei)
				break
	return found


## Where vertices go so that the selected edge of the other mesh lies on that of
## [param still]: node → { vertex → position in its mesh space }.  See
## [method EdgeMergeOperation.snap_targets].
func snap_targets(still: GoBuildMeshInstance) -> Dictionary:
	var to: int = 0 if still == base else 1
	var targets: Dictionary = _by_node(
			EdgeMergeOperation.snap_targets(mesh, edges[1 - to], edges[to]))
	targets.erase(still)
	return targets


## Like [method snap_targets], for [method SnapCornerOperation.targets].
func corner_targets() -> Dictionary:
	return _by_node(SnapCornerOperation.targets(mesh, edges[0], edges[1]))


## Add the other mesh to [param to], and return where the selected edges are there.
func _add_to(to: GoBuildMesh) -> Array[int]:
	MergeMeshesOperation.append(to, _added, _placement)
	to.rebuild_edges()
	to.rebuild_coincident_groups()
	var found: Array[int] = []
	for pair: Vector2i in _ends:
		found.append(to.find_edge(pair.x, pair.y))
	return found


func _by_node(targets: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var first: int = base.go_build_mesh.vertices.size()
	for vi: int in targets:
		if vi < first:
			result.get_or_add(base, {})[vi] = targets[vi]
		else:
			result.get_or_add(other, {})[vi - first] = \
					_placement.affine_inverse() * (targets[vi] as Vector3)
	return result

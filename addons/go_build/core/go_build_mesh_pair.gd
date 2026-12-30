## Two meshes that are edited together, seen as one, for tools that go from the selected edges
## of one to those of the other.
@tool
class_name GoBuildMeshPair
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _OBJECT_TOOLS_SCRIPT  := preload("res://addons/go_build/core/go_build_object_tools.gd")
const _MERGE_SCRIPT  := preload(
		"res://addons/go_build/mesh/operations/merge_meshes_operation.gd")
const _BRIDGE_SCRIPT := preload("res://addons/go_build/mesh/operations/bridge_operation.gd")
const _SNAP_SCRIPT   := preload(
		"res://addons/go_build/mesh/operations/edge_merge_operation.gd")
const _CORNER_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/snap_corner_operation.gd")

## The one that stays if they become one node, see [method GoBuildObjectTools.node_to_keep].
var base: GoBuildMeshInstance
var other: GoBuildMeshInstance
## Both in one mesh, in the mesh space of [member base].
var mesh: GoBuildMesh
## The selected edges in [member mesh], first those of [member base].
var edges: Array[int] = []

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


## For [method find]: how many edges are selected.
static func count_edges(node: GoBuildMeshInstance) -> int:
	return node.selection.get_selected_edges().size()


## For [method find]: how many lines or loops the selected open edges form.
static func count_lines(node: GoBuildMeshInstance) -> int:
	return BridgeOperation.count_lines(node.go_build_mesh, node.selection.get_selected_edges())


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
	mesh = base.go_build_mesh.copy()
	edges = _add_to(mesh)


## Bridge the selected edges in [param joined], which is the mesh of [member base] as it was,
## after adding the other mesh to it.  See [method BridgeOperation.apply].
func bridge(
		joined: GoBuildMesh, steps: int = 1, curve: float = 0.0, twist: int = 0) -> Array[int]:
	var ends: Array[int] = _add_to(joined)
	return BridgeOperation.apply(joined, ends, steps, curve, twist)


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

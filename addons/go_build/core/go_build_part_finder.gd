## Finds which of several meshes a click on a vertex or an edge is meant for.
@tool
class_name GoBuildPartFinder
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _SEL_MGR_SCRIPT       := preload("res://addons/go_build/core/selection_manager.gd")
const _PICKING_SCRIPT       := preload("res://addons/go_build/core/picking_helper.gd")
const _VERTEX_SNAP_SCRIPT   := preload("res://addons/go_build/core/go_build_vertex_snap.gd")

## How many pixels further away a part may be on the mesh right under the mouse.  It decides
## between parts in the same place, as where two walls touch.
const _FRONT_BONUS: float = 2.0


## The node of [param picks] whose part is nearest to the mouse at [param at], or null.
## [param picks] holds the vertex or edge, as [param mode] tells, that was found on each.
## [param front] is the mesh right under the mouse, if any.  With [param skips_covered], parts
## behind another one of the meshes do not count.
static func nearest(
		camera: Camera3D, at: Vector2, picks: Dictionary, mode: SelectionManager.Mode,
		front: GoBuildMeshInstance, skips_covered: bool) -> GoBuildMeshInstance:
	var best: GoBuildMeshInstance = null
	var best_distance: float = INF
	for node: GoBuildMeshInstance in picks:
		var mesh: GoBuildMesh = node.go_build_mesh
		var point: Vector3 = node.global_transform * mesh.vertices[picks[node]] \
				if mode == SelectionManager.Mode.VERTEX \
				else PickingHelper.point_on_edge(camera, at, node, mesh, picks[node])
		var distance: float = camera.unproject_position(point).distance_to(at)
		if node == front:
			distance -= _FRONT_BONUS
		if distance >= best_distance:
			continue
		if skips_covered:
			var others: Array[GoBuildMeshInstance] = []
			others.assign(picks.keys())
			if front != null and not others.has(front):
				others.append(front)
			others.erase(node)   # What the node itself covers was not found.
			if not GoBuildVertexSnap.is_seen(camera, point, others):
				continue
		best = node
		best_distance = distance
	return best

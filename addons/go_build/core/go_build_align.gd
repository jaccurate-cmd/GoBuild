## Lines up the selected vertices, edges or faces: on the grid, or with the furthest of them.
@tool
class_name GoBuildAlign
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _HELPERS_SCRIPT       := preload("res://addons/go_build/core/go_build_transform_helpers.gd")


## Move each selected vertex of [param node] to the nearest corner of the world grid.
static func snap_to_grid(node: GoBuildMeshInstance, step: float, ur: Object) -> void:
	_place_in_world(node, "Snap to Grid", ur, func(point: Vector3) -> Vector3:
			return point.snapped(Vector3.ONE * step))


## Flatten the selection of [param node] against the vertex furthest in [param direction],
## a unit vector in the world.
static func line_up(node: GoBuildMeshInstance, direction: Vector3, ur: Object) -> void:
	var furthest: float = -INF
	for index: int in GoBuildTransformHelpers.get_affected_vertex_indices(node):
		furthest = maxf(furthest,
				(node.global_transform * node.go_build_mesh.vertices[index]).dot(direction))
	_place_in_world(node, "Line Up", ur, func(point: Vector3) -> Vector3:
			return point + direction * (furthest - point.dot(direction)))


static func _place_in_world(
		node: GoBuildMeshInstance, title: String, ur: Object, place: Callable) -> void:
	var to_world: Transform3D = node.global_transform
	# A flattened node has no way back from the world.
	if to_world.basis.determinant() == 0.0:
		return
	var to_mesh: Transform3D = to_world.affine_inverse()
	GoBuildTransformHelpers.place_selection_and_pivot(node, title, ur,
			func(vertex: Vector3) -> Vector3: return to_mesh * place.call(to_world * vertex))

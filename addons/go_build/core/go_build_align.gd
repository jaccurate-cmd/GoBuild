## Lines up the selected vertices, edges or faces: on the grid, or with the furthest of them.
@tool
class_name GoBuildAlign
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _HELPERS_SCRIPT       := preload("res://addons/go_build/core/go_build_transform_helpers.gd")


## Move each selected vertex of [param node] and its partners to the nearest corner of the
## world grid.
static func snap_to_grid(node: GoBuildMeshInstance, step: float, ur: Object) -> void:
	_place_in_world(node, "Snap to Grid", ur, func(point: Vector3) -> Vector3:
			return point.snapped(Vector3.ONE * step))


## Flatten the selection of [param node] and its partners against the vertex furthest in
## [param direction], a unit vector in the world.
static func line_up(node: GoBuildMeshInstance, direction: Vector3, ur: Object) -> void:
	var furthest: float = -INF
	for each: GoBuildMeshInstance in node.partners.all():
		for index: int in GoBuildTransformHelpers.get_affected_vertex_indices(each):
			furthest = maxf(furthest,
					(each.global_transform * each.go_build_mesh.vertices[index]).dot(direction))
	_place_in_world(node, "Line Up", ur, func(point: Vector3) -> Vector3:
			return point + direction * (furthest - point.dot(direction)))


static func _place_in_world(
		node: GoBuildMeshInstance, title: String, ur: Object, place: Callable) -> void:
	GoBuildTransformHelpers.place_selections_and_pivot(node, title, ur,
			func(each: GoBuildMeshInstance) -> Callable:
				var to_world: Transform3D = each.global_transform
				# A flattened node has no way back from the world.
				if to_world.basis.determinant() == 0.0:
					return Callable()
				var to_mesh: Transform3D = to_world.affine_inverse()
				return func(vertex: Vector3) -> Vector3:
						return to_mesh * place.call(to_world * vertex))

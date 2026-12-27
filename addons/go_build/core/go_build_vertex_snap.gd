## Finds the vertex under the mouse to snap to, on any mesh, and marks it in the view.
##
## Used by drags while [code]Alt[/code] is held, and to place the pivot.
@tool
class_name GoBuildVertexSnap
extends RefCounted

# Self-preloads — dependency order.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")

## How near to a vertex the mouse has to be, in pixels.
const DISTANCE: float = 20.0
const COLOR := Color(0.35, 0.9, 0.4)


## The vertex of [param meshes] nearest to the mouse at [param at], in world space, or
## [constant Vector3.INF] if none is near.  Of vertices behind each other the front one counts.
## The vertices of [param moved_node] in the keys of [param moved] are left out, as something
## cannot snap to itself.
## ponytail: looks at every vertex of the meshes under the mouse and also finds vertices that
## are hidden behind faces; use GoBuildVisibleFaces if that gets in the way.
static func find(
		camera: Camera3D, at: Vector2, meshes: Array[GoBuildMeshInstance],
		moved_node: GoBuildMeshInstance = null, moved: Dictionary = {}) -> Vector3:
	var best: Vector3 = Vector3.INF
	var best_score: float = INF
	for node: GoBuildMeshInstance in meshes:
		if not is_instance_valid(node) or not node.is_visible_in_tree() \
				or node.go_build_mesh == null \
				or (node != moved_node and not _is_near(camera, at, node)):
			continue
		var mesh: GoBuildMesh = node.go_build_mesh
		var transform: Transform3D = node.global_transform
		for index: int in mesh.vertices.size():
			if (node == moved_node and moved.has(index)) or mesh.is_vertex_hidden(index):
				continue
			var vertex: Vector3 = transform * mesh.vertices[index]
			if camera.is_position_behind(vertex):
				continue
			var distance: float = camera.unproject_position(vertex).distance_to(at)
			# The depth only decides between vertices in the same place of the view.
			var score: float = distance + camera.global_position.distance_to(vertex) * 1e-3
			if distance <= DISTANCE and score < best_score:
				best_score = score
				best = vertex
	return best


## Whether the box around [param node] is near the mouse, to skip most meshes quickly.
static func _is_near(camera: Camera3D, at: Vector2, node: GoBuildMeshInstance) -> bool:
	var box: AABB = node.global_transform * node.get_aabb()
	var area := Rect2()
	for i: int in 8:
		var corner: Vector3 = box.get_endpoint(i)
		if camera.is_position_behind(corner):
			return true
		var on_screen: Vector2 = camera.unproject_position(corner)
		area = Rect2(on_screen, Vector2.ZERO) if i == 0 else area.expand(on_screen)
	return area.grow(DISTANCE + 1.0).has_point(at)


## Mark [param point], in world space, as what is snapped to.
static func draw_mark(
		overlay: Control, camera: Camera3D, point: Vector3, color: Color = COLOR) -> void:
	if camera == null or not point.is_finite() or camera.is_position_behind(point):
		return
	var at: Vector2 = camera.unproject_position(point)
	overlay.draw_circle(at, 4.0, color)
	overlay.draw_arc(at, 9.0, 0.0, TAU, 24, color, 2.0)

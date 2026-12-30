## Places the pivot of a selection, the point that it is rotated and scaled around.
##
## [member SelectionManager.pivot] holds it.  The static functions put it in set places.  An
## instance handles the mouse in the pivot mode: [code]Space[/code] picks a point in the view,
## a vertex if one is near, and [code]Shift[/code]+wheel goes through the corners of the
## selection.  The handle is dragged like the one that moves the selection.
@tool
class_name GoBuildPivot
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _HELPERS_SCRIPT       := preload(
		"res://addons/go_build/core/go_build_transform_helpers.gd")
const _VERTEX_SNAP_SCRIPT   := preload("res://addons/go_build/core/go_build_vertex_snap.gd")
const _PICKING_SCRIPT       := preload("res://addons/go_build/core/picking_helper.gd")

const _COLOR_POINT := Color(1.0, 0.85, 0.2)

var _is_placing: bool = false

## What [method find_target] returned for the mouse, while a point is being picked.
var _target: Dictionary = {}


## Handle [param event] in the pivot mode.  Returns whether it was used.  [param meshes] are
## those that points can be picked on, and [param step] is the size of the grid or 0.
func handle_input(
		node: GoBuildMeshInstance, camera: Camera3D, event: InputEventMouse,
		meshes: Array[GoBuildMeshInstance], step: float) -> bool:
	_target = {}
	var button := event as InputEventMouseButton
	if button != null and button.shift_pressed \
			and button.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if button.pressed:
			cycle(node, 1 if button.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
		return true
	if _is_placing and not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_is_placing = false
		node.selection.place_pivot(node.selection.pivot)
		return true
	if not _is_placing and not Input.is_key_pressed(KEY_SPACE):
		return false
	if button != null and button.button_index != MOUSE_BUTTON_LEFT:
		return false
	_is_placing = _is_placing or (button != null and button.pressed)
	var center: Vector3 = GoBuildTransformHelpers.selection_center(node)
	_target = find_target(camera, event.position, node.global_transform * center, meshes, step)
	if _is_placing and not _target.is_empty():
		node.selection.pivot = node.global_transform.affine_inverse() * _target["point"]
		node.update_gizmos()
	return true


## Mark the point that would be picked.
func draw_over(overlay: Control, camera: Camera3D) -> void:
	if not _target.is_empty():
		GoBuildVertexSnap.draw_mark(overlay, camera, _target["point"],
				GoBuildVertexSnap.COLOR if _target["is_vertex"] else _COLOR_POINT)


## The point in the world that the mouse at [param at] picks, as
## [code]{"point": Vector3, "is_vertex": bool}[/code]: a vertex of the face under it, or beside
## the meshes, if one is near.  Otherwise it is a point of that face on the grid, or beside the
## meshes one that is level with [param pivot].  Empty if the mouse points nowhere.
static func find_target(
		camera: Camera3D, at: Vector2, pivot: Vector3,
		meshes: Array[GoBuildMeshInstance], step: float) -> Dictionary:
	var hit: Dictionary = PickingHelper.find_visible_face(camera, at, meshes)
	var plane := Plane(Vector3.UP, pivot)
	var point: Variant
	if hit.is_empty():
		# The mouse is often just outside of the corner it points at.
		var vertex: Vector3 = GoBuildVertexSnap.find(camera, at, meshes)
		if vertex.is_finite():
			return {"point": vertex, "is_vertex": true}
		if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
			plane = Plane(camera.global_basis.z, pivot)
		point = plane.intersects_ray(
				camera.project_ray_origin(at), camera.project_ray_normal(at))
		if point == null:
			return {}
	else:
		var transform: Transform3D = hit["node"].global_transform
		var mesh: GoBuildMesh = hit["node"].go_build_mesh
		var face: GoBuildFace = mesh.faces[hit["face"]]
		var nearest: float = GoBuildVertexSnap.DISTANCE
		for index: int in face.vertex_indices:
			var vertex: Vector3 = transform * mesh.vertices[index]
			if camera.is_position_behind(vertex):
				continue
			var distance: float = camera.unproject_position(vertex).distance_to(at)
			if distance < nearest and GoBuildVertexSnap.is_seen(camera, vertex, meshes):
				nearest = distance
				point = vertex
		if point != null:
			return {"point": point, "is_vertex": true}
		point = transform * hit["point"]
		plane = transform * Plane(mesh.compute_face_normal(face), hit["point"])
	if step > 0.0:
		point = GoBuildTransformHelpers.snap_to_plane_grid(point, plane, step)
	return {"point": point, "is_vertex": false}


## Go to the next of [method positions], or to the previous one with a [param direction] of -1.
static func cycle(node: GoBuildMeshInstance, direction: int) -> void:
	var places: Array[Vector3] = positions(node)
	if places.is_empty():
		return
	var current: int = 0
	for i: int in places.size():
		if places[i].is_equal_approx(node.selection.pivot):
			current = i
	node.selection.place_pivot(places[posmod(current + direction, places.size())])


## Put the pivot in the middle of the box around the selection.
static func center(node: GoBuildMeshInstance) -> void:
	var places: Array[Vector3] = positions(node)
	if not places.is_empty():
		node.selection.place_pivot(places[0])


## Put the pivot at the origin of the world.
static func to_world_origin(node: GoBuildMeshInstance) -> void:
	if node.partners.has_selection():
		node.selection.place_pivot(node.global_transform.affine_inverse().origin)


## The middle, the corners, and the middles of the bottom and top of the box around the
## selection of [param node] and its partners, in mesh space.  Each one once, as the box can be
## flat.
static func positions(node: GoBuildMeshInstance) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var selected := PackedVector3Array()
	for each: GoBuildMeshInstance in node.partners.all():
		var to_mesh := Transform3D.IDENTITY if each == node \
				else node.global_transform.affine_inverse() * each.global_transform
		for index: int in GoBuildTransformHelpers.get_affected_vertex_indices(each):
			selected.append(to_mesh * each.go_build_mesh.vertices[index])
	if selected.is_empty():
		return result
	var box := AABB(selected[0], Vector3.ZERO)
	for point: Vector3 in selected:
		box = box.expand(point)
	var middle: Vector3 = box.get_center()
	var all: Array[Vector3] = [middle]
	for corner: int in 8:
		all.append(box.position + box.size
				* Vector3(corner & 1, corner >> 2, (corner >> 1) & 1))
	all.append(Vector3(middle.x, box.position.y, middle.z))
	all.append(Vector3(middle.x, box.end.y, middle.z))
	for place: Vector3 in all:
		if not result.any(place.is_equal_approx):
			result.append(place)
	return result

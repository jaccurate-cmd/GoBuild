## Finds the vertex under the mouse to snap to, on any mesh, and marks it in the view.
##
## Used by drags while [code]Alt[/code] is held, and to place the pivot.
@tool
class_name GoBuildVertexSnap
extends RefCounted

# Self-preloads — dependency order.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _VISIBLE_FACES_SCRIPT := preload("res://addons/go_build/core/visible_faces.gd")

## How near to a vertex the mouse has to be, in pixels.
const DISTANCE: float = 20.0
const COLOR := Color(0.35, 0.9, 0.4)


## What a mesh hides while some of its vertices are dragged.
##
## Faces that move only count where they were before the drag and still are, so that they
## neither get in the way of the place they are moved to nor hide what they have uncovered.
## Parts of the mesh that move as a whole hide nothing.
class MovedCover:
	extends RefCounted

	## The vertex that is snapped to.  It stays until the mouse leaves it, even if the moved
	## faces cover it there.
	var target: Vector3 = Vector3.INF

	var _node: GoBuildMeshInstance
	var _still: TriangleMesh
	var _before: TriangleMesh
	## Like [member _before], but where the faces are now.  Only made when it is needed.
	var _now: TriangleMesh = null
	## The corners of the triangles of [member _before].
	var _moving := PackedInt32Array()

	## [param moved] holds the vertices that are dragged and where they started.
	func _init(node: GoBuildMeshInstance, moved: Dictionary) -> void:
		_node = node
		var mesh: GoBuildMesh = node.go_build_mesh
		var still := PackedInt32Array()
		for fi: int in _faces_that_stay_joined(mesh, moved):
			var ring: Array[int] = mesh.faces[fi].vertex_indices
			var is_moving: bool = ring.any(func(vi: int) -> bool: return moved.has(vi))
			for triangle: Array in mesh.face_triangles(fi):
				for corner: int in triangle:
					if is_moving:
						_moving.append(ring[corner])
					else:
						still.append(ring[corner])
		_still = _triangles(still, {})
		_before = _triangles(_moving, moved)

	## Call this when the mesh may have changed.
	func update() -> void:
		_now = null

	func hides(camera: Camera3D, point: Vector3) -> bool:
		if _covers(camera, _still, point):
			return true
		if not _covers(camera, _before, point):
			return false
		if _now == null:
			_now = _triangles(_moving, {})
		return _covers(camera, _now, point)

	func _covers(camera: Camera3D, triangles: TriangleMesh, point: Vector3) -> bool:
		return GoBuildVisibleFaces.is_before(camera, triangles, point,
				_node.global_transform, not _node._edit_cull_override)

	## The triangles between [param corners], with vertices at [param places] if they have one.
	func _triangles(corners: PackedInt32Array, places: Dictionary) -> TriangleMesh:
		var result = TriangleMesh.new()  # Untyped because Godot 4.4 has no methods for it.
		var points := PackedVector3Array()
		for vi: int in corners:
			points.append(places.get(vi, _node.go_build_mesh.vertices[vi]))
		if GoBuildVisibleFaces.can_cast() and not points.is_empty():
			result.create_from_faces(points)
		return result

	## The faces that are joined, also by others, to a vertex that does not move.
	static func _faces_that_stay_joined(mesh: GoBuildMesh, moved: Dictionary) -> Array[int]:
		var faces_at: Dictionary = {}  # By coincident group, so that open edges are joined.
		for fi: int in mesh.faces.size():
			for vi: int in mesh.faces[fi].vertex_indices:
				faces_at.get_or_add(mesh.coincident_groups[vi], []).append(fi)
		var groups: Array[int] = []
		for vi: int in mesh.vertices.size():
			if not moved.has(vi):
				groups.append(mesh.coincident_groups[vi])
		var found: Dictionary = {}
		var result: Array[int] = []
		while not groups.is_empty():
			var group: int = groups.pop_back()
			for fi: int in faces_at.get(group, []):
				if found.has(fi):
					continue
				found[fi] = true
				for vi: int in mesh.faces[fi].vertex_indices:
					groups.append(mesh.coincident_groups[vi])
				if not mesh.faces[fi].hidden:
					result.append(fi)
			faces_at.erase(group)
		return result


## The vertex of [param meshes] nearest to the mouse at [param at], in world space, or
## [constant Vector3.INF] if none is near.  Vertices behind faces of the meshes do not count.
## The vertices of [param moved_node] in the keys of [param moved] are left out, as something
## cannot snap to itself.  [param moved_cover] is what that node hides during a drag; without
## it, that is what it showed when it was last baked.
static func find(
		camera: Camera3D, at: Vector2, meshes: Array[GoBuildMeshInstance],
		moved_node: GoBuildMeshInstance = null, moved: Dictionary = {},
		moved_cover: MovedCover = null) -> Vector3:
	if moved_cover != null:
		moved_cover.update()
	var near: Array[GoBuildMeshInstance] = []
	var found: Array[Array] = []  # Score and vertex.
	for node: GoBuildMeshInstance in meshes:
		if not is_instance_valid(node) or not node.is_visible_in_tree() \
				or node.go_build_mesh == null \
				or (node != moved_node and not _is_near(camera, at, node)):
			continue
		near.append(node)
		var mesh: GoBuildMesh = node.go_build_mesh
		var transform: Transform3D = node.global_transform
		for index: int in mesh.vertices.size():
			if (node == moved_node and moved.has(index)) or mesh.is_vertex_hidden(index):
				continue
			var vertex: Vector3 = transform * mesh.vertices[index]
			if camera.is_position_behind(vertex):
				continue
			var distance: float = camera.unproject_position(vertex).distance_to(at)
			if distance <= DISTANCE:
				# The depth only decides between vertices in the same place of the view.
				var depth: float = camera.global_position.distance_to(vertex)
				found.append([distance + depth * 1e-3, vertex])
	found.sort()
	for candidate: Array in found:
		var is_kept: bool = moved_cover != null and moved_cover.target == candidate[1]
		if is_kept or is_seen(camera, candidate[1], near, moved_node, moved_cover):
			if moved_cover != null:
				moved_cover.target = candidate[1]
			return candidate[1]
	if moved_cover != null:
		moved_cover.target = Vector3.INF
	return Vector3.INF


## Whether no face of [param meshes] is in front of [param point], which is in world space.
## See [method find] for the others.
static func is_seen(
		camera: Camera3D, point: Vector3, meshes: Array[GoBuildMeshInstance],
		moved_node: GoBuildMeshInstance = null, moved_cover: MovedCover = null) -> bool:
	if not GoBuildVisibleFaces.can_cast():
		return true
	for node: GoBuildMeshInstance in meshes:
		if not is_instance_valid(node) or not node.is_visible_in_tree() or node.mesh == null:
			continue
		if node == moved_node and moved_cover != null:
			if moved_cover.hides(camera, point):
				return false
			continue
		# Godot keeps the triangles of a mesh until it changes.
		var triangles: TriangleMesh = node.mesh.generate_triangle_mesh()
		if triangles != null and GoBuildVisibleFaces.is_before(camera, triangles, point,
				node.global_transform, not node._edit_cull_override):
			return false
	return true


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

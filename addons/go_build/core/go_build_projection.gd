## Projects vertices onto what else is visible in the scene, so that a mesh takes on its shape.
##
## Shows the result without changing the nodes, until [method apply].  Goes by what is drawn,
## as [GoBuildDrop] does.  Vertices that find nothing stay where they are.
@tool
class_name GoBuildProjection
extends RefCounted

## Something else changed one of the nodes, so there is nothing to apply any more.
signal stopped

## Which way the vertices go: as the camera looks, against their normals, or down in the world
## or in the space of their node.
enum Direction { VIEW, NORMAL, WORLD_DOWN, LOCAL_DOWN }

# Self-preloads — dependency order.
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DROP_SCRIPT          := preload("res://addons/go_build/core/go_build_drop.gd")

## Vertices also find what they already lie on, up to this far behind them, in metres.
const _TOUCHING: float = 0.001
## See [member ProjectionSurface._raised].
const _RAISE: float = 0.0002


## The vertices of one node.
class ProjectedMesh:
	extends RefCounted

	var node: GoBuildMeshInstance
	## The vertices to project.  Those in the same place are together, so that they stay so.
	var places: Array[Array] = []
	## For each of [member places], where it goes, or [constant Vector3.ZERO] for nowhere.
	var directions: Array[Vector3] = []
	## For each of [member places], what it found.  See [method ProjectionSurface.find].
	var hits: Array[Dictionary] = []
	## What is shown.
	var result: GoBuildMesh

	func _init(new_node: GoBuildMeshInstance, indices: Array[int]) -> void:
		node = new_node
		result = node.go_build_mesh.copy()
		var by_group: Dictionary = {}
		for index: int in indices:
			by_group.get_or_add(result.coincident_groups[index], []).append(index)
		places.assign(by_group.values())

	func point(place: int) -> Vector3:
		return node.global_transform * node.go_build_mesh.vertices[places[place][0]]

	func find_directions(direction: Direction, view: Vector3) -> void:
		directions.clear()
		var to_world: Basis = node.global_basis
		if to_world.determinant() == 0.0:
			directions.resize(places.size())
			return
		var normals: Dictionary = _normals() if direction == Direction.NORMAL else {}
		for place: Array in places:
			match direction:
				Direction.VIEW:
					directions.append(view)
				Direction.NORMAL:
					var group: int = result.coincident_groups[place[0]]
					# This also is right for scaled and mirrored nodes.
					directions.append(-(to_world.inverse().transposed()
							* normals.get(group, Vector3.ZERO)).normalized())
				Direction.WORLD_DOWN:
					directions.append(Vector3.DOWN)
				Direction.LOCAL_DOWN:
					directions.append(-to_world.y.normalized())

	## The sum of the normals of the faces that meet in each place, by its coincident group.
	func _normals() -> Dictionary:
		var mesh: GoBuildMesh = node.go_build_mesh
		var normals: Dictionary = {}
		for face: GoBuildFace in mesh.faces:
			var normal: Vector3 = mesh.compute_face_normal(face)
			for index: int in face.vertex_indices:
				var group: int = result.coincident_groups[index]
				normals[group] = normals.get(group, Vector3.ZERO) + normal
		return normals


## Triangles in the world, clockwise from outside.
class ProjectionSurface:
	extends RefCounted

	var _corners := PackedVector3Array()
	var _normals := PackedVector3Array()
	## Untyped because Godot 4.4 has no methods for them.  See [method can_project].
	var _triangles = TriangleMesh.new()
	## The same triangles, moved a little to the outside.  Where an underside lies exactly on a
	## top, as below a box on the ground, this tells which of the two comes first.
	var _raised = TriangleMesh.new()

	func _init(triangles: PackedVector3Array) -> void:
		var raised := PackedVector3Array()
		for i: int in range(0, triangles.size(), 3):
			var normal: Vector3 = (triangles[i + 2] - triangles[i]).cross(
					triangles[i + 1] - triangles[i]).normalized()
			if normal == Vector3.ZERO:
				continue
			_normals.append(normal)
			for corner: int in range(i, i + 3):
				_corners.append(triangles[corner])
				raised.append(triangles[corner] + normal * _RAISE)
		if not _corners.is_empty():
			_triangles.create_from_faces(_corners)
			_raised.create_from_faces(raised)

	## The first triangle between two points, as [code]{"point": Vector3, "normal": Vector3}[/code]
	## with the normal towards [param from], or empty.  Goes through those that face away, unless
	## [param hits_backs].
	func find(from: Vector3, to: Vector3, hits_backs: bool) -> Dictionary:
		var way: Vector3 = from.direction_to(to)
		while not _corners.is_empty() and (to - from).dot(way) > 0.0:
			var hit: Dictionary = _triangles.intersect_segment(from, to)
			if hit.is_empty():
				break
			var face: int = hit["face_index"]
			var at: Vector3 = hit["position"]
			if not hits_backs and _normals[face].dot(way) >= 0.0:
				hit = _raised.intersect_segment(at - way * _TOUCHING, at + way * _TOUCHING)
				if hit.is_empty() or _normals[hit["face_index"]].dot(way) >= 0.0:
					from = at + way * _TOUCHING
					continue
				face = hit["face_index"]
				at = hit["position"] - _normals[face] * _RAISE
			var normal: Vector3 = _normals[face]
			return {"point": at, "normal": normal if normal.dot(way) < 0.0 else -normal}
		return {}


var direction := Direction.NORMAL
## How far behind the vertices to start, to find what already goes through the mesh.
var start_offset: float = 0.0
## How far from the vertices to look.
var max_distance: float = 25.0
## Whether vertices also stop at the backs of faces.
var hit_backs: bool = false
## How far from what they found to put the vertices, back the way they came.
var surface_offset: float = 0.0
## The same along the normal of what they found.
var normal_offset: float = 0.0

## How many places have vertices to project, and how many of them found something.
var total: int = 0
var hit_count: int = 0

var _targets: Array[ProjectedMesh] = []
var _view := Vector3.DOWN


## Godot can do this since 4.5.
static func can_project() -> bool:
	return ClassDB.class_has_method("TriangleMesh", "intersect_segment")


## Show the result for [param choice], which has the indices of the vertices to project by node.
## [param view] is where the camera looks.
func start(choice: Dictionary, root: Node, view: Vector3) -> void:
	stop()
	for node: GoBuildMeshInstance in choice:
		_targets.append(ProjectedMesh.new(node, choice[node]))
		total += _targets[-1].places.size()
		node.mesh_changed.connect(_on_node_changed)
		node.tree_exiting.connect(_on_node_changed)
	project(root, view)


## Draw the nodes as they are again.  Safe to call at any time.
func stop() -> void:
	for target: ProjectedMesh in _targets:
		if not is_instance_valid(target.node):
			continue
		target.node.mesh_changed.disconnect(_on_node_changed)
		target.node.tree_exiting.disconnect(_on_node_changed)
		target.node.end_preview()
		target.node.bake_silently()
	_targets = []
	total = 0
	hit_count = 0


func is_active() -> bool:
	return not _targets.is_empty()


## Look again for what is in the way, in the scene of [param root].
func project(root: Node, view: Vector3 = _view) -> void:
	if not is_active():
		return
	_view = view
	var rays: Array[PackedVector3Array] = []
	var box := AABB(_targets[0].point(0), Vector3.ZERO)
	for target: ProjectedMesh in _targets:
		target.find_directions(direction, view)
		var ends := PackedVector3Array()
		for place: int in target.places.size():
			var point: Vector3 = target.point(place)
			var way: Vector3 = target.directions[place]
			ends.append(point - way * (start_offset + _TOUCHING))
			ends.append(point + way * max_distance)
			box = box.expand(ends[-1]).expand(ends[-2])
		rays.append(ends)
	var own: Array = _targets.map(func(target: ProjectedMesh) -> Node: return target.node)
	# ponytail: also takes in all that is below the box, which only costs time.
	var surface := ProjectionSurface.new(GoBuildDrop.triangles_in(root, box,
			func(other: Node) -> bool: return other in own))
	hit_count = 0
	for i: int in _targets.size():
		_targets[i].hits.clear()
		for ray: int in range(0, rays[i].size(), 2):
			var hit: Dictionary = surface.find(rays[i][ray], rays[i][ray + 1], hit_backs)
			_targets[i].hits.append(hit)
			hit_count += int(not hit.is_empty())
	place_vertices()


## Show the vertices where they belong with the present offsets.
func place_vertices() -> void:
	for target: ProjectedMesh in _targets:
		var to_mesh: Transform3D = target.node.global_transform.affine_inverse()
		for place: int in target.places.size():
			var hit: Dictionary = target.hits[place]
			var first: int = target.places[place][0]
			var to: Vector3 = target.node.go_build_mesh.vertices[first]
			if not hit.is_empty():
				to = to_mesh * (hit["point"] - target.directions[place] * surface_offset
						+ hit["normal"] * normal_offset)
			for index: int in target.places[place]:
				target.result.vertices[index] = to
		if target.node.auto_uv_mode != GoBuildFace.UvMode.NONE:
			target.node.apply_auto_uv_to(target.result)
		target.node.show_preview(target.result)


## Put the vertices where they are shown, as one step of [param ur], and stop.
func apply(ur: Object) -> void:
	var places: Dictionary = {}
	for target: ProjectedMesh in _targets:
		var moved: Dictionary = {}
		for place: int in target.places.size():
			if not target.hits[place].is_empty():
				for index: int in target.places[place]:
					moved[index] = target.result.vertices[index]
		if not moved.is_empty():
			places[target.node] = moved
	stop()
	if places.is_empty():
		return
	ur.create_action("Project Mesh")
	for node: GoBuildMeshInstance in places:
		var snapshot: Dictionary = node.begin_edit()
		ur.add_do_method(node, "_do_operation", _place.bind(node, places[node]))
		ur.add_undo_method(node, "restore_and_bake", snapshot)
	ur.commit_action()


static func _place(node: GoBuildMeshInstance, places: Dictionary) -> void:
	for index: int in places:
		node.go_build_mesh.vertices[index] = places[index]
	node.go_build_mesh.rebuild_coincident_groups()


func _on_node_changed() -> void:
	stop()
	stopped.emit()

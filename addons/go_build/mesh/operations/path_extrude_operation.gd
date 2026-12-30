## Extrude faces of a [GoBuildMesh] along a path, such as for a pipe, a rail or a skirting.
##
## The path begins at the middle of the faces, wherever it was drawn, with the end that
## was nearest.  Corners are mitred, so the walls keep their width around them.
##
## Faces that are attached to others stay where they are, and the walls grow out of them.
## Loose sheets of faces ([method ThickenOperation.sheet_faces]) are turned to face along
## the path and become a solid of their own; those can also follow a closed path.
##
## Modelled on Extrude Along Path in s&box's Hammer.
@tool
class_name PathExtrudeOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")
const _FLIP_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/flip_normals_operation.gd")
const _DELETE_SCRIPT := preload("res://addons/go_build/mesh/operations/delete_operation.gd")
const _DETACH_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/detach_faces_operation.gd")
const _EXTRUDE_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/extrude_operation.gd")
const _THICKEN_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/thicken_operation.gd")

## Points of a path closer together than this count as one.
const _SAME_POINT: float = 1e-3


## Extrude the faces at [param face_indices] along [param path], given in world space.
## [param transform] is the node's global transform.  Does nothing if
## [method find_problem] finds one.
##
## The faces keep their indices and end up at the end of the path, except on a closed
## path, where nothing is left of them.
static func apply(
		mesh: GoBuildMesh, face_indices: Array[int], path: PackedVector3Array,
		transform: Transform3D = Transform3D.IDENTITY) -> void:
	if find_problem(mesh, face_indices, path, transform) != "":
		return
	var faces: Array[int] = _valid(mesh, face_indices)
	var route: PackedVector3Array = _route(mesh, faces, path, transform)
	var along: PackedVector3Array = _directions(route)
	var last: int = route.size() - 1
	var closed: bool = is_closed(path)
	var first_new: int = mesh.faces.size()
	var backs: Array[int] = []

	if _is_loose(mesh, faces):
		DetachFacesOperation.apply(mesh, faces)
		_turn(mesh, faces, route[0], along[0], transform)
		if closed:
			_slide(mesh, faces, transform, along[0],
					_corner_plane(route[0], along[last - 1], along[0]))
		for fi: int in faces:
			backs.append(mesh.faces.size())
			mesh.faces.append(mesh.faces[fi].clone())

	var depths: Array = _depths(mesh, faces, route[0], transform)
	for i: int in range(1, route.size()):
		ExtrudeOperation.extrude(mesh, faces, 0.0)
		var plane := Plane(along[i - 1], route[i])
		if i < last:
			plane = _corner_plane(route[i], along[i - 1], along[i])
		elif closed:
			plane = _corner_plane(route[i], along[i - 1], along[0])
		_slide(mesh, faces, transform, along[i - 1], plane)
	if not closed:
		_restore_depths(mesh, faces, depths, along[last - 1], transform)

	mesh.settle_displacements()   # They were moved, and flipping goes by where they were last.
	for fi: int in backs:
		FlipNormalsOperation.flip_face(mesh.faces[fi])
	var added: Array[int] = []
	added.assign(range(first_new, mesh.faces.size()))
	TextureAxes.align_new_faces(mesh, added, transform)
	if closed:
		_join_ends(mesh, faces, backs)
	else:
		mesh.compact_vertices()
		mesh.rebuild_edges()


## Why [method apply] cannot extrude these faces along this path, in words for the user,
## or an empty string if it can.
static func find_problem(
		mesh: GoBuildMesh, face_indices: Array[int], path: PackedVector3Array,
		transform: Transform3D = Transform3D.IDENTITY) -> String:
	var faces: Array[int] = _valid(mesh, face_indices)
	if faces.is_empty():
		return "Select the faces to extrude first."
	var route: PackedVector3Array = _route(mesh, faces, path, transform)
	if route.size() < 2:
		return "The path needs at least two points."
	if _is_loose(mesh, faces):
		return ""
	if is_closed(path):
		return "Only loose faces can follow a closed path. Detach them first."
	if facing(mesh, faces, transform).dot(_directions(route)[0]) < 0.05:
		return "The path has to lead away from the front of the faces."
	return ""


## Whether [param path] ends where it began.
static func is_closed(path: PackedVector3Array) -> bool:
	var points: PackedVector3Array = _distinct(path)
	return points.size() > 3 and points[0].distance_to(points[-1]) < _SAME_POINT


## The middle of the given faces in world space, where a path begins.
static func start_point(
		mesh: GoBuildMesh, face_indices: Array[int], transform: Transform3D) -> Vector3:
	return transform * mesh.compute_centroid(_vertices(mesh, _valid(mesh, face_indices)))


## The direction the given faces look in world space, or zero if that cancels out.
static func facing(
		mesh: GoBuildMesh, faces: Array[int], transform: Transform3D) -> Vector3:
	var sum := Vector3.ZERO
	for fi: int in faces:
		var face: GoBuildFace = mesh.faces[fi]
		sum += mesh.compute_face_normal(face) * mesh.compute_face_area(face)
	return (transform.basis.inverse().transposed() * sum).normalized()


static func _valid(mesh: GoBuildMesh, face_indices: Array[int]) -> Array[int]:
	return face_indices.filter(func(fi: int) -> bool: return (
			fi >= 0 and fi < mesh.faces.size() and mesh.faces[fi].vertex_indices.size() >= 3))


static func _is_loose(mesh: GoBuildMesh, faces: Array[int]) -> bool:
	return ThickenOperation.sheet_faces(mesh, faces).size() == faces.size()


## The vertices of the given faces, each once.
static func _vertices(mesh: GoBuildMesh, faces: Array[int]) -> Array[int]:
	var seen: Dictionary = {}
	for fi: int in faces:
		for vi: int in mesh.faces[fi].vertex_indices:
			seen[vi] = true
	var result: Array[int] = []
	result.assign(seen.keys())
	return result


# ---------------------------------------------------------------------------
# Path
# ---------------------------------------------------------------------------

static func _distinct(path: PackedVector3Array) -> PackedVector3Array:
	var points := PackedVector3Array()
	for point: Vector3 in path:
		if points.is_empty() or points[-1].distance_to(point) >= _SAME_POINT:
			points.append(point)
	return points


## [param path] without repeated points, moved and turned around to begin at the faces.
static func _route(
		mesh: GoBuildMesh, faces: Array[int], path: PackedVector3Array,
		transform: Transform3D) -> PackedVector3Array:
	var points: PackedVector3Array = _distinct(path)
	if points.is_empty():
		return points
	var start: Vector3 = start_point(mesh, faces, transform)
	if is_closed(path):
		points.remove_at(points.size() - 1)
		var nearest: int = 0
		for i: int in points.size():
			if points[i].distance_to(start) < points[nearest].distance_to(start):
				nearest = i
		points = points.slice(nearest) + points.slice(0, nearest)
		points.append(points[0])
	elif points[-1].distance_to(start) < points[0].distance_to(start):
		points.reverse()
	return Transform3D(Basis.IDENTITY, start - points[0]) * points


## The direction of each stretch between two points.
static func _directions(route: PackedVector3Array) -> PackedVector3Array:
	var result := PackedVector3Array()
	for i: int in range(1, route.size()):
		result.append(route[i - 1].direction_to(route[i]))
	return result


## The plane on which the walls of two stretches meet.
static func _corner_plane(point: Vector3, incoming: Vector3, outgoing: Vector3) -> Plane:
	var normal: Vector3 = (incoming + outgoing).normalized()
	# A path that doubles back has no such plane, or one nearly along the walls.
	return Plane(normal if normal.dot(incoming) > 0.1 else incoming, point)


# ---------------------------------------------------------------------------
# Moving the faces
# ---------------------------------------------------------------------------

## Move the faces along [param direction] onto [param plane], all in world space.
static func _slide(
		mesh: GoBuildMesh, faces: Array[int], transform: Transform3D,
		direction: Vector3, plane: Plane) -> void:
	var inverse: Transform3D = transform.affine_inverse()
	for vi: int in _vertices(mesh, faces):
		var point: Vector3 = transform * mesh.vertices[vi]
		point -= direction * plane.distance_to(point) / plane.normal.dot(direction)
		mesh.vertices[vi] = inverse * point


## Make loose faces look in [param direction], turning them around [param pivot].
static func _turn(
		mesh: GoBuildMesh, faces: Array[int], pivot: Vector3, direction: Vector3,
		transform: Transform3D) -> void:
	var normal: Vector3 = facing(mesh, faces, transform)
	if normal.dot(direction) < 0.0:
		normal = -normal
		for fi: int in faces:
			FlipNormalsOperation.flip_face(mesh.faces[fi])
	if normal.is_zero_approx() or normal.is_equal_approx(direction):
		return
	var turn := Quaternion(normal, direction)
	var inverse: Transform3D = transform.affine_inverse()
	for vi: int in _vertices(mesh, faces):
		mesh.vertices[vi] = inverse * (
				pivot + turn * (transform * mesh.vertices[vi] - pivot))


## How far each corner of the faces sticks out in front of [param centre], so that the
## end gets the same shape: [method _slide] makes them flat.
static func _depths(
		mesh: GoBuildMesh, faces: Array[int], centre: Vector3,
		transform: Transform3D) -> Array:
	var normal: Vector3 = facing(mesh, faces, transform)
	return faces.map(func(fi: int) -> Array:
			return mesh.faces[fi].vertex_indices.map(func(vi: int) -> float:
					return (transform * mesh.vertices[vi] - centre).dot(normal)))


static func _restore_depths(
		mesh: GoBuildMesh, faces: Array[int], depths: Array, direction: Vector3,
		transform: Transform3D) -> void:
	var offsets: Dictionary = {}
	for i: int in faces.size():
		var ring: Array[int] = mesh.faces[faces[i]].vertex_indices
		for corner: int in ring.size():
			offsets[ring[corner]] = depths[i][corner]
	for vi: int in offsets:
		mesh.vertices[vi] += transform.basis.inverse() * (direction * offsets[vi])


## Attach the end of a closed path to its beginning, and remove the faces in between.
static func _join_ends(mesh: GoBuildMesh, faces: Array[int], backs: Array[int]) -> void:
	var remap: Dictionary = {}
	for i: int in faces.size():
		var start: Array[int] = mesh.faces[backs[i]].vertex_indices.duplicate()
		start.reverse()   # The backs have been flipped.
		for corner: int in start.size():
			remap[mesh.faces[faces[i]].vertex_indices[corner]] = start[corner]
	WeldOperation.apply_remap(mesh, remap)
	DeleteOperation.apply_faces(mesh, faces + backs)

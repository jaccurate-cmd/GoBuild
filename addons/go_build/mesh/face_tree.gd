## Search tree over the faces of a mesh, for questions about places in it that would
## otherwise mean looking at every face.
##
## A snapshot: it does not follow later changes to the mesh.
@tool
class_name FaceTree
extends RefCounted

## Faces in a node that is not divided further.
const _LEAF_SIZE: int = 4

## From this many times its radius away, a node counts as one flat patch.
const _FAR: float = 3.0

var _face_boxes: Array[AABB]
var _face_triangles: Array[PackedVector3Array]

# Nodes, each directly followed by the ones below it.
var _boxes: Array[AABB] = []
## The next node that is not below this one.
var _skip: Array[int] = []
## The faces of a leaf; empty for other nodes.
var _faces: Array[PackedInt32Array] = []
## Sum of the faces' normals, each as long as the face is large.
var _areas: Array[Vector3] = []
var _centers: Array[Vector3] = []
var _far_squared: Array[float] = []


## [param boxes] holds the bounds of each face, and [param triangles] the corners of its
## triangles, three for each.
func _init(boxes: Array[AABB], triangles: Array[PackedVector3Array]) -> void:
	_face_boxes = boxes
	_face_triangles = triangles
	if not boxes.is_empty():
		_add_node(PackedInt32Array(range(boxes.size())))


## The faces whose bounds touch [param box], in ascending order.
func faces_near(box: AABB) -> PackedInt32Array:
	var result := PackedInt32Array()
	var node: int = 0
	while node < _boxes.size():
		if not _boxes[node].intersects(box):
			node = _skip[node]
			continue
		for fi: int in _faces[node]:
			if _face_boxes[fi].intersects(box):
				result.append(fi)
		node += 1
	result.sort()
	return result


## Whether the surface, which should be closed, goes around [param point].
func encloses(point: Vector3) -> bool:
	# How often it goes around, in turns: 1 inside, 0 outside.  This is the fast winding
	# number of Barill et al., 2018, which only looks closely at what is nearby.
	var angle: float = 0.0
	var node: int = 0
	while node < _boxes.size():
		var offset: Vector3 = _centers[node] - point
		var distance_squared: float = offset.length_squared()
		if distance_squared > _far_squared[node]:
			angle += _areas[node].dot(offset) / (distance_squared * sqrt(distance_squared))
			node = _skip[node]
			continue
		for fi: int in _faces[node]:
			angle += _angle_of(_face_triangles[fi], point)
		node += 1
	return absf(angle) > TAU


## The solid angle under which [param point] sees [param triangles].
static func _angle_of(triangles: PackedVector3Array, point: Vector3) -> float:
	var angle: float = 0.0
	for i: int in range(0, triangles.size(), 3):
		var a: Vector3 = triangles[i] - point
		var b: Vector3 = triangles[i + 1] - point
		var c: Vector3 = triangles[i + 2] - point
		var la: float = a.length()
		var lb: float = b.length()
		var lc: float = c.length()
		angle += 2.0 * atan2(a.dot(b.cross(c)),
				la * lb * lc + a.dot(b) * lc + b.dot(c) * la + c.dot(a) * lb)
	return angle


func _add_node(faces: PackedInt32Array) -> void:
	var node: int = _boxes.size()
	var box: AABB = _face_boxes[faces[0]]
	var area := Vector3.ZERO
	var center := Vector3.ZERO
	var weight: float = 0.0
	for fi: int in faces:
		box = box.merge(_face_boxes[fi])
		var corners: PackedVector3Array = _face_triangles[fi]
		for i: int in range(0, corners.size(), 3):
			var normal: Vector3 = (corners[i + 1] - corners[i]).cross(
					corners[i + 2] - corners[i]) * 0.5
			var size: float = normal.length()
			area += normal
			center += (corners[i] + corners[i + 1] + corners[i + 2]) * (size / 3.0)
			weight += size
	center = center / weight if weight > 0.0 else box.get_center()
	var reach: Vector3 = (box.position - center).abs().max((box.end - center).abs())
	_boxes.append(box)
	_skip.append(0)
	_faces.append(PackedInt32Array())
	_areas.append(area)
	_centers.append(center)
	_far_squared.append(reach.length_squared() * _FAR * _FAR)

	if faces.size() <= _LEAF_SIZE:
		_faces[node] = faces
	else:
		var axis: int = box.get_longest_axis_index()
		var order: Array[Vector2] = []
		for fi: int in faces:
			order.append(Vector2(_face_boxes[fi].get_center()[axis], fi))
		order.sort()
		for i: int in order.size():
			faces[i] = int(order[i].y)
		var half: int = faces.size() / 2
		_add_node(faces.slice(0, half))
		_add_node(faces.slice(half))
	_skip[node] = _boxes.size()

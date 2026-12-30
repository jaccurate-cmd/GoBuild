## What a preview drew last, face by face, so that the next update only has to work out the faces
## that changed.
##
## Faces are compared by where their corners are, not by the indices of these, as those shift when
## an operation removes vertices.
@tool
class_name GoBuildDrawnFaces
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _SMOOTH_SCRIPT := preload("res://addons/go_build/mesh/go_build_smooth_normals.gd")
const _TRIANGULATE_SCRIPT := preload("res://addons/go_build/mesh/triangulate.gd")

## By face: its normal and triangles, see [method GoBuildMesh.face_triangles].
var normals: Array[Vector3] = []
var triangles: Array = []
## The normals of smooth faces when they were drawn last.
var smooth_normals := GoBuildSmoothNormals.new()

## By face: where its corners are.
var _points: Array[PackedVector3Array] = []
## By face: the UVs that it was projected with, empty if they are not known.
var _projected: Array = []
## By face: its UVs, lightmap UVs, averaged normals and buffers when it was drawn, or nothing if
## it is to be drawn anew.
var _drawn: Array[Array] = []
## What the UVs were projected with.
var _projection: Array = []


## Compare with [param mesh] as it is now.  Call this before anything else here.
## [param projection] holds all that the projected UVs depend on besides the face.
func update(mesh: GoBuildMesh, projection: Array) -> void:
	var count: int = mesh.faces.size()
	var known: int = mini(count, _points.size())
	normals.resize(count)
	triangles.resize(count)
	_points.resize(count)
	_projected.resize(count)
	_drawn.resize(count)
	if _projection != projection:
		_projection = projection
		for fi: int in known:
			_projected[fi] = []
	for fi: int in count:
		var points := PackedVector3Array()
		for vi: int in mesh.faces[fi].vertex_indices:
			points.append(mesh.vertices[vi])
		if fi < known and points == _points[fi]:
			continue
		_points[fi] = points
		_projected[fi] = []
		_drawn[fi] = []
		normals[fi] = mesh.compute_face_normal(mesh.faces[fi])
		triangles[fi] = Triangulate.polygon(points, normals[fi]) if points.size() >= 3 else []


## Give [param face], number [param fi], the UVs that it was projected with before.
## Returns whether they are known.
func reuse_uvs(fi: int, face: GoBuildFace) -> bool:
	if _projected[fi].is_empty():
		return false
	face.uvs.assign(_projected[fi])
	return true


func keep_uvs(fi: int, face: GoBuildFace) -> void:
	_projected[fi] = face.uvs.duplicate()


## The buffers from [method keep_buffers], or none if [param face] looks different now.
## [param averaged] are the normals at its corners if it is smooth.
func buffers_of(fi: int, face: GoBuildFace, averaged: PackedVector3Array) -> Array:
	var drawn: Array = _drawn[fi]
	if drawn.is_empty() or face.uvs != drawn[0] or face.uv2s != drawn[1] or averaged != drawn[2]:
		return []
	return drawn[3]


func keep_buffers(
		fi: int, face: GoBuildFace, averaged: PackedVector3Array, buffers: Array) -> void:
	_drawn[fi] = [face.uvs.duplicate(), face.uv2s.duplicate(), averaged, buffers]

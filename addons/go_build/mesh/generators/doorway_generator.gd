## Generates a [GoBuildMesh] of a wall section with an opening in the middle: a doorway, or
## a window if it has a sill.  The top of the opening can be an arch.
##
## The origin is in the middle of the wall, on the floor.  The opening goes through the
## thinner way of the wall.
##
## Modelled on the Doorway primitive of s&box.
class_name DoorwayGenerator
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _UTILS_SCRIPT := preload("res://addons/go_build/mesh/generators/mesh_generator_utils.gd")

## The least that is left of the wall around the opening, and of the opening itself.
const _MARGIN: float = 0.01


## [param door_height] is measured from the sill, up to the top of the arch if there is one.
## With [param sill_height] 0 the opening goes down to the floor, and with
## [param arch_height] 0 its top is flat.
##
## An opening that does not fit in the wall is made smaller.
static func generate(
		width: float = 3.0, height: float = 3.0, depth: float = 0.2,
		door_width: float = 1.6, door_height: float = 2.2, sill_height: float = 0.0,
		arch_height: float = 0.0, arch_segments: int = 8) -> GoBuildMesh:
	var across: float = maxf(width, depth)
	var thickness: float = minf(width, depth)
	var side_margin: float = minf(_MARGIN, across / 4.0)
	var margin: float = minf(_MARGIN, height / 4.0)
	var half: float = clampf(door_width, side_margin, across - side_margin * 2.0) / 2.0
	var sill: float = clampf(sill_height, 0.0, height - margin * 2.0)
	if sill < margin:
		sill = 0.0
	var opening: float = clampf(door_height, margin, height - sill - margin)
	var arch: float = clampf(arch_height, 0.0, opening - margin / 2.0)
	var top: PackedVector2Array = _opening_top(half, sill + opening - arch, arch, arch_segments)

	var mesh := GoBuildMesh.new()
	_add_solid(mesh, _front_rings(across / 2.0, height, sill, top), thickness / 2.0)
	if depth > width:
		for vi: int in mesh.vertices.size():
			var vertex: Vector3 = mesh.vertices[vi]
			mesh.vertices[vi] = Vector3(vertex.z, vertex.y, -vertex.x)
	var every: Array[int] = []
	every.assign(range(mesh.faces.size()))
	TextureAxes.align_to_grid(mesh, every, Transform3D.IDENTITY)
	mesh.finalize()
	MeshGeneratorUtils.smooth_curves(mesh)
	return mesh


## The top of the opening, from left to right.  The ends are at [param level].
static func _opening_top(
		half: float, level: float, arch: float, segments: int) -> PackedVector2Array:
	var points := PackedVector2Array([Vector2(-half, level)])
	if arch > 0.0:
		for i: int in range(1, maxi(segments, 2)):
			var angle: float = PI * i / maxi(segments, 2)
			points.append(Vector2(-half * cos(angle), level + arch * sin(angle)))
	points.append(Vector2(half, level))
	return points


## The faces of the front, counter-clockwise.  They share whole edges.
static func _front_rings(
		side: float, height: float, sill: float,
		top: PackedVector2Array) -> Array[PackedVector2Array]:
	var levels: Array[float] = [0.0, top[0].y, height]
	if sill > 0.0:
		levels.insert(1, sill)
	var rings: Array[PackedVector2Array] = []
	for span: Vector2 in [Vector2(-side, top[0].x), Vector2(top[-1].x, side)]:
		for i: int in range(1, levels.size()):
			rings.append(_box(span, levels[i - 1], levels[i]))
	if sill > 0.0:
		rings.append(_box(Vector2(top[0].x, top[-1].x), 0.0, sill))
	var above: PackedVector2Array = top.duplicate()
	above.append(Vector2(top[-1].x, height))
	above.append(Vector2(top[0].x, height))
	rings.append(above)
	return rings


static func _box(span: Vector2, low: float, high: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(span.x, low), Vector2(span.y, low),
			Vector2(span.y, high), Vector2(span.x, high)])


## Add [param rings] to the front and back, and close the edges that only one of them has.
static func _add_solid(
		mesh: GoBuildMesh, rings: Array[PackedVector2Array], half_depth: float) -> void:
	var fronts: Dictionary = {}   # point → its vertex in front; the one behind is the next
	var open: Dictionary = {}     # edges whose other side has no ring yet
	for ring: PackedVector2Array in rings:
		var front: Array[int] = []
		for point: Vector2 in ring:
			if not fronts.has(point):
				fronts[point] = mesh.vertices.size()
				mesh.vertices.append(Vector3(point.x, point.y, half_depth))
				mesh.vertices.append(Vector3(point.x, point.y, -half_depth))
			front.append(fronts[point])
		var back: Array[int] = []
		back.assign(front.map(func(vi: int) -> int: return vi + 1))
		back.reverse()
		_add_face(mesh, front)
		_add_face(mesh, back)
		for k: int in front.size():
			var edge := Vector2i(front[k - 1], front[k])
			if not open.erase(Vector2i(edge.y, edge.x)):
				open[edge] = true
	for edge: Vector2i in open:
		_add_face(mesh, [edge.x, edge.x + 1, edge.y + 1, edge.y])


static func _add_face(mesh: GoBuildMesh, ring: Array[int]) -> void:
	var face := GoBuildFace.new()
	face.vertex_indices = ring
	mesh.faces.append(face)

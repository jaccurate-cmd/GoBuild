## Inset face(s) operation for [GoBuildMesh].
##
## Puts a border of even width around the selected faces, which shrink to make room.
## Selected faces that share an edge are inset together, as one area, unless told otherwise.
## The border can be divided into several rings.  Textures stay where they are.
##
## [method GoBuildMesh.rebuild_edges] is called automatically inside [method apply].
@tool
class_name InsetOperation
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _DISPLACEMENT_SCRIPT := preload("res://addons/go_build/mesh/go_build_displacement.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _AXES_SCRIPT := preload("res://addons/go_build/uv/texture_axes.gd")
const _EXTRUDE_SCRIPT := preload("res://addons/go_build/mesh/operations/extrude_operation.gd")

## Corners closer than this, in world units, count as touching.
const _TOUCHING: float = 0.001


## Inset the faces at [param face_indices] by [param width], in world units.
##
## Wider than [method max_width], the faces would fold over.  [param extra_rings] divides the
## border into that many more rings.  [param transform] is the node's global transform, so
## that the border is also even on stretched nodes.  With [param separate], every face gets
## a border of its own.
##
## The faces keep their indices.  Invalid ones are skipped, and nothing changes if
## [param width] is 0 or the faces have no outline, such as all faces of a box together.
static func apply(
		mesh: GoBuildMesh, face_indices: Array[int], width: float,
		extra_rings: int = 0, transform: Transform3D = Transform3D.IDENTITY,
		separate: bool = false) -> void:
	var faces: Array[int] = _valid(mesh, face_indices)
	if faces.is_empty() or width <= 0.0:
		return
	var textures: Dictionary = {}   # face index → a face with the texture axes it had
	for fi: int in faces:
		textures[fi] = TextureAxes.with_axes(mesh, mesh.faces[fi]).clone()

	var walls_from: int = mesh.faces.size()
	ExtrudeOperation.extrude(mesh, faces, 0.0, separate)
	var moves: Dictionary = _find_moves(mesh, faces, walls_from, transform)
	if moves.is_empty():
		mesh.compact_vertices()
		mesh.rebuild_edges()
		return
	var starts: Array = _per_corner(mesh, faces, func(vi: int) -> Vector3:
			return mesh.vertices[vi])
	var steps: Array = _per_corner(mesh, faces, func(vi: int) -> Vector3:
			return moves.get(vi, Vector3.ZERO) * width / (extra_rings + 1))

	for ring: int in extra_rings + 1:
		if ring > 0:
			walls_from = mesh.faces.size()
			ExtrudeOperation.extrude(mesh, faces, 0.0, separate)
		for i: int in faces.size():
			var corners: Array[int] = mesh.faces[faces[i]].vertex_indices
			for k: int in corners.size():
				mesh.vertices[corners[k]] = starts[i][k] + steps[i][k] * (ring + 1)
		var owners: Dictionary = _edge_owners(mesh, faces)
		for wall: GoBuildFace in mesh.faces.slice(walls_from):
			var owner: int = owners[_inner_edge(wall)]
			wall.copy_settings_from(mesh.faces[owner])
			TextureAxes.extend_onto(mesh, textures[owner], wall)
	for fi: int in faces:
		TextureAxes.extend_onto(mesh, textures[fi], mesh.faces[fi])
		# The border takes over its part of the shape, so what is left is not to shrink.
		GoBuildDisplacement.hold(mesh.faces[fi])
	mesh.compact_vertices()
	mesh.rebuild_edges()


## How wide the border can get before corners of the faces meet, in world units.  0 if the
## faces have no outline to inset from.  See [method apply] for the other parameters.
static func max_width(
		mesh: GoBuildMesh, face_indices: Array[int],
		transform: Transform3D = Transform3D.IDENTITY, separate: bool = false) -> float:
	var faces: Array[int] = _valid(mesh, face_indices)
	if faces.is_empty():
		return 0.0
	var work: GoBuildMesh = mesh.copy()
	ExtrudeOperation.extrude(work, faces, 0.0, separate)
	var moves: Dictionary = _find_moves(work, faces, mesh.faces.size(), transform)
	if moves.is_empty():
		return 0.0
	var width: float = INF
	for fi: int in faces:
		var flat: Array[Vector3] = TextureAxes.upright_directions(
				_world_front(work, work.faces[fi], transform))
		var points := PackedVector2Array()
		var speeds := PackedVector2Array()
		for vi: int in work.faces[fi].vertex_indices:
			var point: Vector3 = transform * work.vertices[vi]
			var speed: Vector3 = transform.basis * moves.get(vi, Vector3.ZERO)
			points.append(Vector2(point.dot(flat[0]), point.dot(flat[1])))
			speeds.append(Vector2(speed.dot(flat[0]), speed.dot(flat[1])))
		width = minf(width, _first_contact(points, speeds))
	return maxf(width - _TOUCHING, 0.0)


# ---------------------------------------------------------------------------
# Moving the corners
# ---------------------------------------------------------------------------

## Where the vertices on the outline of the faces go, in mesh space, per world unit of width.
## The faces have just been extruded by 0, and [param walls_from] is the first new wall.
static func _find_moves(
		mesh: GoBuildMesh, faces: Array[int], walls_from: int,
		transform: Transform3D) -> Dictionary:
	var fronts: Dictionary = {}    # face index → normal in world space
	var normals: Dictionary = {}   # vertex → distinct normals of the faces around it
	for fi: int in faces:
		var front: Vector3 = _world_front(mesh, mesh.faces[fi], transform)
		fronts[fi] = front
		for vi: int in mesh.faces[fi].vertex_indices:
			var around: Array = normals.get_or_add(vi, [])
			if not around.any(func(n: Vector3) -> bool: return n.dot(front) > 0.999):
				around.append(front)

	var owners: Dictionary = _edge_owners(mesh, faces)
	var inwards: Dictionary = {}   # vertex → directions into the faces from its two edges
	for wall: GoBuildFace in mesh.faces.slice(walls_from):
		var edge: Vector2i = _inner_edge(wall)
		var along: Vector3 = transform.basis * (mesh.vertices[edge.y] - mesh.vertices[edge.x])
		var inward: Vector3 = (fronts[owners[edge]] as Vector3).cross(along).normalized()
		for vi: int in [edge.x, edge.y]:
			(inwards.get_or_add(vi, []) as Array).append(inward)

	var to_mesh: Basis = transform.basis.inverse()
	var moves: Dictionary = {}
	for vi: int in inwards:
		moves[vi] = to_mesh * _corner_move(inwards[vi][0], inwards[vi][-1], normals[vi])
	return moves


## The move that takes a corner 1 unit away from both of its edges, given the directions
## into the faces from those.
static func _corner_move(a: Vector3, b: Vector3, normals: Array) -> Vector3:
	var sum: Vector3 = a + b
	if normals.size() == 2:
		# Where the area bends, stay on the fold so that the faces remain flat.
		var fold: Vector3 = (normals[0] as Vector3).cross(normals[1]).normalized()
		var reach: float = fold.dot(sum) / 2.0
		if absf(reach) > 0.1:
			return fold / reach
	return sum / maxf(1.0 + a.dot(b), 0.001)


## When a corner of a polygon first touches one of the edges that it is not part of, if
## [param points] move by [param speeds].
static func _first_contact(points: PackedVector2Array, speeds: PackedVector2Array) -> float:
	var first: float = INF
	var count: int = points.size()
	for i: int in count:
		var j: int = (i + 1) % count
		var edge: Vector2 = points[j] - points[i]
		var edge_speed: Vector2 = speeds[j] - speeds[i]
		for k: int in count:
			if k == i or k == j:
				continue
			var arm: Vector2 = points[k] - points[i]
			var arm_speed: Vector2 = speeds[k] - speeds[i]
			# They are in line when the cross product, a quadratic in time, is zero.
			for time: float in _roots(edge_speed.cross(arm_speed),
					edge.cross(arm_speed) + edge_speed.cross(arm), edge.cross(arm)):
				if time <= 0.0 or time >= first:
					continue
				var corner: Vector2 = points[k] + speeds[k] * time
				var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(corner,
						points[i] + speeds[i] * time, points[j] + speeds[j] * time)
				if corner.distance_to(nearest) < _TOUCHING:
					first = time
	return first


## The solutions of a·t² + b·t + c = 0.
static func _roots(a: float, b: float, c: float) -> Array[float]:
	if absf(a) < 1e-6:
		return [-c / b] as Array[float] if absf(b) > 1e-6 else [] as Array[float]
	# Opposite sides of a square meet in one solution, which rounding could turn into none.
	var root: float = sqrt(maxf(b * b - 4.0 * a * c, 0.0))
	return [(-b - root) / (2.0 * a), (-b + root) / (2.0 * a)]


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

static func _valid(mesh: GoBuildMesh, face_indices: Array[int]) -> Array[int]:
	var faces: Array[int] = []
	if mesh != null:
		for fi: int in face_indices:
			if fi >= 0 and fi < mesh.faces.size() and not faces.has(fi) \
					and mesh.faces[fi].vertex_indices.size() >= 3:
				faces.append(fi)
	return faces


## The normal of [param face] in the world, or its opposite on mirrored nodes, where the
## corners go around the other way.
static func _world_front(
		mesh: GoBuildMesh, face: GoBuildFace, transform: Transform3D) -> Vector3:
	return TextureAxes.world_normal(mesh, face, transform) \
			* signf(transform.basis.determinant())


## The edge that a wall made by [ExtrudeOperation] shares with the face it belongs to, in
## the direction of that face.
static func _inner_edge(wall: GoBuildFace) -> Vector2i:
	return Vector2i(wall.vertex_indices[3], wall.vertex_indices[2])


## The face that each edge of [param faces] belongs to, by its vertices in order.
static func _edge_owners(mesh: GoBuildMesh, faces: Array[int]) -> Dictionary:
	var owners: Dictionary = {}
	for fi: int in faces:
		var corners: Array[int] = mesh.faces[fi].vertex_indices
		for k: int in corners.size():
			owners[Vector2i(corners[k], corners[(k + 1) % corners.size()])] = fi
	return owners


## The result of [param value_of] for each corner of each face, given its vertex.
static func _per_corner(
		mesh: GoBuildMesh, faces: Array[int], value_of: Callable) -> Array:
	return faces.map(func(fi: int) -> Array:
			return mesh.faces[fi].vertex_indices.map(value_of))

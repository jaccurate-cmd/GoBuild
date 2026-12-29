## Per-face texture axes for GoBuild faces, and the tools that edit them.
##
## A face in [constant GoBuildFace.UvMode.AXES] stores two directions in mesh
## space, [member GoBuildFace.uv_axis_u] and [member GoBuildFace.uv_axis_v].  Their
## length is the number of texture repeats per unit, so a corner at [code]p[/code] has
## [code]UV = (uv_axis_u · p, uv_axis_v · p) + uv_offset[/code].
##
## The tools accept faces in any mode.  A face that has no axes yet gets the ones
## that reproduce its current UVs, so a tool only changes what it is meant to.
##
## The align tools place textures upright: V runs down the face, as it does down
## an image.
class_name TextureAxes
extends RefCounted

# Self-preloads — dependency order:
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _HE_GRAPH_SCRIPT := preload("res://addons/go_build/mesh/go_build_half_edge_graph.gd")


# ---------------------------------------------------------------------------
# Projection and values
# ---------------------------------------------------------------------------

## Recompute the UVs of [param face_indices] from their stored axes.
static func apply(mesh: GoBuildMesh, face_indices: Array[int]) -> void:
	for face: GoBuildFace in _faces(mesh, face_indices):
		face.uvs.resize(face.vertex_indices.size())
		for i: int in face.uvs.size():
			face.uvs[i] = _uv_at(face, mesh.vertices[face.vertex_indices[i]])


## [param face] itself if its axes are current, otherwise a copy that has them.
static func with_axes(mesh: GoBuildMesh, face: GoBuildFace) -> GoBuildFace:
	if _axes_match_uvs(mesh, face):
		return face
	var copy: GoBuildFace = face.clone()
	_ensure_axes(mesh, copy)
	return copy


## Units covered by one texture repeat along U and V.
static func get_scale(mesh: GoBuildMesh, face: GoBuildFace) -> Vector2:
	var axes: GoBuildFace = with_axes(mesh, face)
	return Vector2(1.0 / axes.uv_axis_u.length(), 1.0 / axes.uv_axis_v.length())


## Set the units covered by one repeat along [param axis] ([constant Vector2.AXIS_X]
## for U, [constant Vector2.AXIS_Y] for V), leaving the other axis alone.
static func set_scale(
		mesh: GoBuildMesh, face_indices: Array[int], axis: int, units_per_tile: float) -> void:
	if units_per_tile <= 0.0:
		return
	for face: GoBuildFace in _faces(mesh, face_indices):
		_ensure_axes(mesh, face)
		if axis == Vector2.AXIS_X:
			face.uv_axis_u = face.uv_axis_u.normalized() / units_per_tile
		else:
			face.uv_axis_v = face.uv_axis_v.normalized() / units_per_tile
	apply(mesh, face_indices)


## Texture offset in UV space.
static func get_offset(mesh: GoBuildMesh, face: GoBuildFace) -> Vector2:
	return with_axes(mesh, face).uv_offset


## Set the offset along [param axis], leaving the other axis alone.
static func set_offset(
		mesh: GoBuildMesh, face_indices: Array[int], axis: int, offset: float) -> void:
	for face: GoBuildFace in _faces(mesh, face_indices):
		_ensure_axes(mesh, face)
		face.uv_offset[axis] = offset
	apply(mesh, face_indices)


# ---------------------------------------------------------------------------
# Align
# ---------------------------------------------------------------------------

## Project straight along the nearest world axis, measured from the world origin.
## Textures line up across faces and across separate objects.
##
## [param transform] is the node's global transform.
static func align_to_grid(
		mesh: GoBuildMesh, face_indices: Array[int],
		transform: Transform3D, units_per_tile: float = 1.0) -> void:
	for face: GoBuildFace in _faces(mesh, face_indices):
		var facing: Vector3 = _nearest_axis(world_normal(mesh, face, transform))
		_align_upright(face, transform, facing, units_per_tile)
	apply(mesh, face_indices)


## Texture the faces an operation has made with [method align_to_grid], but leave them to
## the node's Auto UV if it has one.
static func align_new_faces(
		mesh: GoBuildMesh, face_indices: Array[int], transform: Transform3D) -> void:
	align_to_grid(mesh, face_indices, transform)
	for face: GoBuildFace in _faces(mesh, face_indices):
		face.uv_projection_mode = GoBuildFace.UvMode.NONE


## Lay the texture flat on each face, so it is not stretched on slopes.
static func align_to_face(
		mesh: GoBuildMesh, face_indices: Array[int],
		transform: Transform3D, units_per_tile: float = 1.0) -> void:
	for face: GoBuildFace in _faces(mesh, face_indices):
		_align_upright(face, transform, world_normal(mesh, face, transform), units_per_tile)
	apply(mesh, face_indices)


## Project along the view, with a tile centred on the middle of the screen.
##
## [param view] is the camera's global transform.
static func align_to_view(
		mesh: GoBuildMesh, face_indices: Array[int],
		transform: Transform3D, view: Transform3D, units_per_tile: float = 1.0) -> void:
	var right: Vector3 = view.basis.x.normalized()
	var down: Vector3 = -view.basis.y.normalized()
	var centre := Vector2(right.dot(view.origin), down.dot(view.origin)) / units_per_tile
	for face: GoBuildFace in _faces(mesh, face_indices):
		_set_world_axes(face, transform, right, down, units_per_tile)
		face.uv_offset += Vector2(0.5, 0.5) - centre
	apply(mesh, face_indices)


## Turn the texture clockwise, as seen from in front of the face, around the middle
## of the area the faces cover.  Textures that ran on across faces still do.
static func rotate(mesh: GoBuildMesh, face_indices: Array[int], degrees: float) -> void:
	for face: GoBuildFace in _faces(mesh, face_indices):
		_ensure_axes(mesh, face)
	var centre: Vector2 = _uv_bounds(mesh, face_indices).get_center()
	for face: GoBuildFace in _faces(mesh, face_indices):
		var u: Vector3 = face.uv_axis_u
		var v: Vector3 = face.uv_axis_v
		# A mirrored texture turns the other way in UV space.
		var mirrored: bool = u.cross(v).dot(mesh.compute_face_normal(face)) > 0.0
		var angle: float = deg_to_rad(-degrees if mirrored else degrees)
		# Keeps each axis' own scale when the two differ.
		var ratio: float = u.length() / v.length()
		var u_from_v: float = sin(angle) * ratio
		var v_from_u: float = -sin(angle) / ratio
		face.uv_axis_u = u * cos(angle) + v * u_from_v
		face.uv_axis_v = v * cos(angle) + u * v_from_u
		var from_centre: Vector2 = face.uv_offset - centre
		face.uv_offset = centre + from_centre * cos(angle) \
				+ Vector2(from_centre.y * u_from_v, from_centre.x * v_from_u)
	apply(mesh, face_indices)


# ---------------------------------------------------------------------------
# Fit and wrap
# ---------------------------------------------------------------------------

## Scale and shift the texture so it repeats exactly [param repeats] times across
## each face.  A component of [code]0[/code] leaves that axis alone.
##
## With [param as_one], the faces are first wrapped together (see [method wrap_faces])
## and the texture is fitted across all of them.
static func fit(
		mesh: GoBuildMesh, face_indices: Array[int],
		repeats: Vector2 = Vector2.ONE, as_one: bool = false) -> void:
	for face: GoBuildFace in _faces(mesh, face_indices):
		_ensure_axes(mesh, face)
	if as_one:
		wrap_faces(mesh, face_indices)
		_fit_group(mesh, face_indices, repeats)
	else:
		for fi: int in face_indices:
			_fit_group(mesh, [fi], repeats)


## Shift the texture until its edge or middle is at that of each face.  [param at] goes from 0,
## the left or top, to 1, the right or bottom, and is negative for a direction to leave alone.
##
## With [param as_one], the faces are treated as one.
static func justify(
		mesh: GoBuildMesh, face_indices: Array[int], at: Vector2, as_one: bool = false) -> void:
	for face: GoBuildFace in _faces(mesh, face_indices):
		_ensure_axes(mesh, face)
	var groups: Array = [face_indices] if as_one \
			else face_indices.map(func(fi: int) -> Array[int]: return [fi] as Array[int])
	for group: Array[int] in groups:
		var bounds: Rect2 = _uv_bounds(mesh, group)
		var shift: Vector2 = at - bounds.position - bounds.size * at
		for face: GoBuildFace in _faces(mesh, group):
			if at.x >= 0.0:
				face.uv_offset.x += shift.x
			if at.y >= 0.0:
				face.uv_offset.y += shift.y
	apply(mesh, face_indices)


## Continue the texture of the first face in [param face_indices] over the others,
## folding it around each shared edge so it runs on unbroken.  Where faces form a
## loop, the seam ends up on the far side.
##
## Faces not connected to the first one through the selection are left alone.
static func wrap_faces(mesh: GoBuildMesh, face_indices: Array[int]) -> void:
	if _faces(mesh, face_indices.slice(0, 1)).is_empty():
		return
	_ensure_axes(mesh, mesh.faces[face_indices[0]])

	var edge_uses: Dictionary = {}   # edge key → faces using it
	for fi: int in face_indices:
		for key: int in _edge_corners(mesh, fi):
			if not edge_uses.has(key):
				edge_uses[key] = []
			(edge_uses[key] as Array).append(fi)

	var done: Dictionary = {face_indices[0]: true}
	var queue: Array[int] = [face_indices[0]]
	while not queue.is_empty():
		var from: int = queue.pop_front()
		var corners: Dictionary = _edge_corners(mesh, from)
		for key: int in corners:
			for to: int in edge_uses[key]:
				if done.has(to):
					continue
				done[to] = true
				queue.append(to)
				_fold(mesh, mesh.faces[from], mesh.faces[to], corners[key])
	var reached: Array[int] = []
	reached.assign(done.keys())
	apply(mesh, reached)


## Continue the texture of [param from] over [param face_indices], one after the other.
## Each is folded around its edge in [param edges], which it shares with the one before.
## [param from] may be a face that is no longer in the mesh.
static func continue_over(
		mesh: GoBuildMesh, from: GoBuildFace,
		face_indices: Array[int], edges: Array[Vector2i]) -> void:
	var last: GoBuildFace = from
	for i: int in face_indices.size():
		var face: GoBuildFace = mesh.faces[face_indices[i]]
		var axes: GoBuildFace = face.clone()
		_fold(mesh, last, axes, edges[i])
		for k: int in face.uvs.size():
			face.uvs[k] = _uv_at(axes, mesh.vertices[axes.vertex_indices[k]])
		if face.uv_projection_mode == GoBuildFace.UvMode.AXES:
			axes.uvs = face.uvs
			mesh.faces[face_indices[i]] = axes
		last = axes


## Run the texture of [param from] on over [param face], as if they were one flat face.
## [param from] has texture axes, as from [method with_axes], and need not be in the mesh.
static func extend_onto(mesh: GoBuildMesh, from: GoBuildFace, face: GoBuildFace) -> void:
	face.uvs.resize(face.vertex_indices.size())
	for k: int in face.uvs.size():
		face.uvs[k] = _uv_at(from, mesh.vertices[face.vertex_indices[k]])
	if face.uv_projection_mode == GoBuildFace.UvMode.AXES:
		face.uv_axis_u = from.uv_axis_u
		face.uv_axis_v = from.uv_axis_v
		face.uv_offset = from.uv_offset


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## The usable faces among [param face_indices].
static func _faces(mesh: GoBuildMesh, face_indices: Array[int]) -> Array[GoBuildFace]:
	var result: Array[GoBuildFace] = []
	if mesh != null:
		for fi: int in face_indices:
			if fi >= 0 and fi < mesh.faces.size() and mesh.faces[fi].vertex_indices.size() >= 3:
				result.append(mesh.faces[fi])
	return result


static func _uv_at(face: GoBuildFace, point: Vector3) -> Vector2:
	return Vector2(face.uv_axis_u.dot(point), face.uv_axis_v.dot(point)) + face.uv_offset


## Whether the stored axes still describe the face's UVs.  They stop doing so when
## the UVs are edited directly, or corners move while auto UV is off.
static func _axes_match_uvs(mesh: GoBuildMesh, face: GoBuildFace) -> bool:
	if face.uv_projection_mode != GoBuildFace.UvMode.AXES \
			or face.uvs.size() != face.vertex_indices.size():
		return false
	for i: int in face.uvs.size():
		if not _uv_at(face, mesh.vertices[face.vertex_indices[i]]).is_equal_approx(face.uvs[i]):
			return false
	return true


## Switch [param face] to stored axes, keeping its texture where it is.
##
## UVs that no pair of axes can describe, such as a hand-bent layout, get the
## closest fit.  A face without a usable layout is aligned to itself.
static func _ensure_axes(mesh: GoBuildMesh, face: GoBuildFace) -> void:
	if _axes_match_uvs(mesh, face):
		return
	var count: int = face.vertex_indices.size()
	var normal: Vector3 = mesh.compute_face_normal(face)
	var x_dir: Vector3 = normal.cross(
			Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
	var y_dir: Vector3 = normal.cross(x_dir)

	# Least-squares fit of UV over the face's plane.
	var middle: Vector3 = mesh.compute_centroid(face.vertex_indices)
	var uv_middle := Vector2.ZERO
	for uv: Vector2 in face.uvs:
		uv_middle += uv / count
	var spread := Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	var u_sum := Vector2.ZERO
	var v_sum := Vector2.ZERO
	if face.uvs.size() == count:
		for i: int in count:
			var arm: Vector3 = mesh.vertices[face.vertex_indices[i]] - middle
			var flat := Vector2(arm.dot(x_dir), arm.dot(y_dir))
			var delta: Vector2 = face.uvs[i] - uv_middle
			spread.x += flat * flat.x
			spread.y += flat * flat.y
			u_sum += flat * delta.x
			v_sum += flat * delta.y

	face.uv_projection_mode = GoBuildFace.UvMode.AXES
	var size: float = spread.x.x + spread.y.y
	if absf(spread.determinant()) > 1e-8 * size * size:
		var solve: Transform2D = spread.affine_inverse()
		var u: Vector2 = solve.basis_xform(u_sum)
		var v: Vector2 = solve.basis_xform(v_sum)
		if absf(u.cross(v)) > 1e-6 * (u.length_squared() + v.length_squared()):
			face.uv_axis_u = x_dir * u.x + y_dir * u.y
			face.uv_axis_v = x_dir * v.x + y_dir * v.y
			face.uv_offset = Vector2.ZERO
			face.uv_offset = uv_middle - _uv_at(face, middle)
			return
	_align_upright(face, Transform3D.IDENTITY, normal, 1.0)


## Which way is right and which way is down on a surface, to someone looking straight at
## [param facing].  On floors, up is along -Z.
static func upright_directions(facing: Vector3) -> Array[Vector3]:
	var axis: Vector3 = _nearest_axis(facing)
	var down: Vector3 = Vector3.DOWN if axis.y == 0.0 else Vector3.BACK * axis.y
	var right: Vector3 = facing.cross(down).normalized()
	return [right, right.cross(facing)]


## Store axes that show the texture upright to someone looking straight at
## [param facing].  On floors, the top of the texture points along -Z.
static func _align_upright(
		face: GoBuildFace, transform: Transform3D,
		facing: Vector3, units_per_tile: float) -> void:
	var upright: Array[Vector3] = upright_directions(facing)
	_set_world_axes(face, transform, upright[0], upright[1], units_per_tile)


## The world axis direction closest to [param normal].
static func _nearest_axis(normal: Vector3) -> Vector3:
	var axis: int = normal.abs().max_axis_index()
	var result := Vector3.ZERO
	result[axis] = signf(normal[axis])
	return result


## Store axes given in world space.  Kept in mesh space, they follow the node when
## it moves.
static func _set_world_axes(
		face: GoBuildFace, transform: Transform3D,
		u: Vector3, v: Vector3, units_per_tile: float) -> void:
	var to_local: Basis = transform.basis.transposed()
	face.uv_projection_mode = GoBuildFace.UvMode.AXES
	face.uv_axis_u = to_local * u / units_per_tile
	face.uv_axis_v = to_local * v / units_per_tile
	face.uv_offset = Vector2(u.dot(transform.origin), v.dot(transform.origin)) / units_per_tile


## The normal of [param face] in the world, also right for scaled and mirrored nodes.
static func world_normal(
		mesh: GoBuildMesh, face: GoBuildFace, transform: Transform3D) -> Vector3:
	return (transform.basis.inverse().transposed() * mesh.compute_face_normal(face)).normalized()


static func _uv_bounds(mesh: GoBuildMesh, face_indices: Array[int]) -> Rect2:
	var low := Vector2.INF
	var high := -Vector2.INF
	for face: GoBuildFace in _faces(mesh, face_indices):
		for vi: int in face.vertex_indices:
			var uv: Vector2 = _uv_at(face, mesh.vertices[vi])
			low = low.min(uv)
			high = high.max(uv)
	return Rect2(low, high - low)


## Fit the texture across the combined UV area of [param face_indices].
static func _fit_group(mesh: GoBuildMesh, face_indices: Array[int], repeats: Vector2) -> void:
	var bounds: Rect2 = _uv_bounds(mesh, face_indices)
	for face: GoBuildFace in _faces(mesh, face_indices):
		if repeats.x > 0.0 and bounds.size.x > 1e-6:
			face.uv_axis_u *= repeats.x / bounds.size.x
			face.uv_offset.x = (face.uv_offset.x - bounds.position.x) * repeats.x / bounds.size.x
		if repeats.y > 0.0 and bounds.size.y > 1e-6:
			face.uv_axis_v *= repeats.y / bounds.size.y
			face.uv_offset.y = (face.uv_offset.y - bounds.position.y) * repeats.y / bounds.size.y
	apply(mesh, face_indices)


## The edges of face [param fi], as edge key → its two vertices.  Vertices at the
## same position count as one, so faces that merely touch still connect.
static func _edge_corners(mesh: GoBuildMesh, fi: int) -> Dictionary:
	var result: Dictionary = {}
	if _faces(mesh, [fi]).is_empty():
		return result
	var ring: Array[int] = mesh.faces[fi].vertex_indices
	for k: int in ring.size():
		var a: int = ring[k - 1]
		var b: int = ring[k]
		result[GoBuildHalfEdgeGraph.edge_key(
				mesh.coincident_groups[a], mesh.coincident_groups[b])] = Vector2i(a, b)
	return result


## Give [param to] the axes of [param from], turned around their shared edge by the
## angle between the two faces.
static func _fold(
		mesh: GoBuildMesh, from: GoBuildFace, to: GoBuildFace, edge: Vector2i) -> void:
	var pivot: Vector3 = mesh.vertices[edge.x]
	var direction: Vector3 = (mesh.vertices[edge.y] - pivot).normalized()
	var from_normal: Vector3 = mesh.compute_face_normal(from)
	var to_normal: Vector3 = mesh.compute_face_normal(to)
	var u: Vector3 = from.uv_axis_u
	var v: Vector3 = from.uv_axis_v
	if not direction.is_zero_approx():
		var angle: float = atan2(
				from_normal.cross(to_normal).dot(direction), from_normal.dot(to_normal))
		u = u.rotated(direction, angle)
		v = v.rotated(direction, angle)
	to.uv_projection_mode = GoBuildFace.UvMode.AXES
	to.uv_axis_u = u
	to.uv_axis_v = v
	# The shared edge keeps its place on the texture.
	to.uv_offset = Vector2.ZERO
	to.uv_offset = _uv_at(from, pivot) - _uv_at(to, pivot)

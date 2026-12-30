## The internal mesh data model for GoBuild.
##
## Holds a list of vertex positions, an array of [GoBuildFace] objects that
## reference those positions by index, and a derived edge list.
## Call [method bake] to convert to a Godot [ArrayMesh] for rendering.
##
## All modelling operations (extrude, bevel, etc.) operate on this resource
## and then call bake() to update the visible mesh.
@tool
class_name GoBuildMesh
extends Resource

# Self-preloads — dependency order.
# GoBuildFace, GoBuildEdge, WeldOperation, and Triangulate are referenced as
# type annotations (params, typed locals, Array[]). Without explicit preloads,
# Godot's alphabetical scan may parse this file before those classes register,
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _WELD_SCRIPT := preload("res://addons/go_build/mesh/operations/weld_operation.gd")
const _TRIANGULATE_SCRIPT := preload("res://addons/go_build/mesh/triangulate.gd")
const _SMOOTH_SCRIPT := preload("res://addons/go_build/mesh/go_build_smooth_normals.gd")
const _DRAWN_SCRIPT := preload("res://addons/go_build/mesh/go_build_drawn_faces.gd")
const _DISPLACEMENT_SCRIPT := preload("res://addons/go_build/mesh/go_build_displacement.gd")
const _DISPLACED_SCRIPT := preload("res://addons/go_build/mesh/go_build_displaced_faces.gd")
const _HE_GRAPH_SCRIPT := preload("res://addons/go_build/mesh/go_build_half_edge_graph.gd")

## What [method rebuild_edges] makes, for [method rewind].
const _DERIVED: Array[StringName] = [
	&"edges", &"coincident_groups", &"_vertex_to_faces", &"_vertex_to_edges",
	&"_face_to_edges", &"_edge_lookup", &"_topology",
]

## All vertex positions. Faces reference these by index.
@export var vertices: Array[Vector3] = []

## Per-vertex colours. Parallel to [member vertices] — same size.
## Default is white [code](1, 1, 1, 1)[/code] meaning no tinting.
## When non-empty and [code]size() == vertices.size()[/code], the bake pipeline
## emits an [code]ARRAY_COLOR[/code] channel in the [ArrayMesh].
@export var vertex_colors: Array[Color] = []

## Per-vertex custom float4 channels, parallel to [member vertices].
## Each channel is an [Array][Color] where R/G/B/A map to float4 components.
## When non-empty and [code]size() == vertices.size()[/code], the bake pipeline
## emits the corresponding [code]ARRAY_CUSTOMN[/code] channel in the [ArrayMesh].
## Default value is [code]Color(0, 0, 0, 0)[/code] (zero, not white).
@export var custom_channel_0: Array[Color] = []
@export var custom_channel_1: Array[Color] = []
@export var custom_channel_2: Array[Color] = []
@export var custom_channel_3: Array[Color] = []

## All faces. Each [GoBuildFace] references vertex positions by index.
@export var faces: Array[GoBuildFace] = []

## Material slots. [code]faces[i].material_index[/code] indexes into this array.
## Slot 0 is always the default material (may be null).
@export var material_slots: Array[Material] = []

## Persisted set of hard edges, stored as canonical vertex-index pairs.
## Each [Vector2i] is [code]Vector2i(min_vi, max_vi)[/code] where [code]min_vi[/code]
## and [code]max_vi[/code] are vertex indices from [member vertices].
## The [member GoBuildEdge.is_hard] flag on each entry in [member edges] is set
## from this array whenever [method rebuild_edges] runs.
@export var hard_edge_pairs: Array[Vector2i] = []

## Derived edge list. Rebuilt via [method rebuild_edges] after face changes.
var edges: Array[GoBuildEdge] = []:
	get:
		if _is_due:
			_derive()
		return edges

## Half-edge connectivity graph — the authoritative topology layer.
##
## [member vertices] and [member GoBuildFace.vertex_indices] are the serialised
## authoring form; this graph is what every adjacency question is answered from.
## Built when it is first used after [method rebuild_edges], as it takes longer than all else
## there and few operations need it.  So use it before changing [member faces], not halfway.
##
## Use it for traversal that the flat edge list cannot express: crossing an edge
## to the face opposite ([method GoBuildHalfEdgeGraph.opposite_face]), walking
## the fan around a vertex ([method GoBuildHalfEdgeGraph.outgoing_half_edges]),
## or walking a hole ([method GoBuildHalfEdgeGraph.boundary_loops]).
var topology: GoBuildHalfEdgeGraph:
	get:
		if _topology == null:
			_topology = GoBuildHalfEdgeGraph.new()
			_topology.build(faces, _edge_lookup, vertices.size())
		return _topology


## Coincident-vertex group map.  Parallel to [member vertices] — same size.
## [code]coincident_groups[i][/code] is the canonical group ID for vertex [code]i[/code],
## defined as the lowest vertex index in the coincident set.
## Vertices that share the same 3D position (within a small epsilon) belong to
## the same group and must be moved together during mesh editing operations,
## unless their faces have a different [member GoBuildFace.part].
##
## Generators like [CubeGenerator] create per-face vertex grids (via
## [MeshGeneratorUtils.add_quad_grid]) resulting in duplicate vertex positions
## at shared corners (e.g. 24 verts for a cube that has 8 unique corners).
## This map is how the drag system knows to move all copies of a corner together.
##
## Rebuilt automatically by [method rebuild_edges].  Empty until that call.
var coincident_groups: Array[int] = []:
	get:
		if _is_due:
			_derive()
		return coincident_groups

## Instance ids of the nodes that use this mesh, as keys.  Duplicated nodes share one
## mesh until it is edited.  Kept up to date by [GoBuildMeshInstance].
var users: Dictionary = {}

## Adjacency caches — rebuilt by [method rebuild_edges] alongside [member edges].
##
## These provide O(1) lookups for topology queries that would otherwise require
## O(n) linear scans.  They are invalidated whenever faces change and must be
## rebuilt via [method rebuild_edges] before use.

## Goes up when the faces may be others or connected differently.
var shape_revision: int = 0

## Maps vertex index → array of face indices containing that vertex.
var _vertex_to_faces: Dictionary = {}:
	get:
		if _is_due:
			_derive()
		return _vertex_to_faces

## Maps vertex index → array of edge indices incident to that vertex.
var _vertex_to_edges: Dictionary = {}:
	get:
		if _is_due:
			_derive()
		return _vertex_to_edges

## Maps face index → array of edge indices bordering that face.
## Parallel to [member faces]; [code]_face_to_edges[fi][/code] has the same
## count as [code]faces[fi].vertex_indices[/code] (one edge per side).
var _face_to_edges: Array = []:
	get:
		if _is_due:
			_derive()
		return _face_to_edges

## Maps [method GoBuildHalfEdgeGraph.edge_key] → edge index.
## Provides O(1) lookup for [method find_edge] instead of O(E) scan.
var _edge_lookup: Dictionary = {}:
	get:
		if _is_due:
			_derive()
		return _edge_lookup

## Whether [method rebuild_edges] is still to be done, see there.
var _is_due: bool = false

## [member topology], or null if that is still to be built.
var _topology: GoBuildHalfEdgeGraph = null

## The snapshot of the last [method rewind], and what was derived from it, by property.
var _rewind_snapshot: Dictionary = {}
var _rewind_derived: Dictionary = {}

## Triangulation of each face as of the last bake, parallel to [member faces].
## Position-only updates must reuse it: dragging a vertex can turn a face concave
## and so change its triangulation, which would no longer line up with the UVs
## and normals already on the GPU.  Emptied by [method rebuild_edges].
var _baked_triangles: Array = []

## Get it with [method get_displaced].
var _displaced := GoBuildDisplacedFaces.new()

## A box around each face, and the vertices that they were made from.  See
## [method get_face_bounds].
var _face_bounds: Array[AABB] = []
var _bounds: AABB
var _bounded_vertices: Array[Vector3] = []
var _bounded_revision: int = -1


# ---------------------------------------------------------------------------
# Bake
# ---------------------------------------------------------------------------

## Convert this [GoBuildMesh] into a Godot [ArrayMesh].
##
## Each unique [code]material_index[/code] found in [member faces] becomes a
## separate surface on the returned mesh. Smooth groups are used to compute
## per-vertex normals; faces with [code]smooth_group == 0[/code] use their
## flat face normal for every vertex.
##
## Returns an empty [ArrayMesh] if there are no faces.
func bake() -> ArrayMesh:
	var array_mesh := ArrayMesh.new()
	_bake_into(array_mesh)
	return array_mesh


## Like [method bake] but clears and repopulates [param target] in place rather
## than allocating a new [ArrayMesh].  The caller retains the same object
## reference, so no property-setter notification fires on the owning node.
## Used by [method GoBuildMeshInstance.bake_preview] to avoid the Godot
## inspector update that re-assigning [member MeshInstance3D.mesh] causes.
## With [param drawn], which has to be up to date, faces that look the same as in its last bake
## are taken from there.
func bake_into(target: ArrayMesh, drawn: GoBuildDrawnFaces = null) -> void:
	target.clear_surfaces()
	_bake_into(target, drawn)


func _bake_into(array_mesh: ArrayMesh, drawn: GoBuildDrawnFaces = null) -> void:
	if faces.is_empty():
		return
	get_displaced()   # First, as it can need the edges.

	# Pre-compute face normals for all faces once.
	var face_normals: Array[Vector3] = []
	if drawn != null:
		face_normals = drawn.normals
		_baked_triangles = drawn.triangles.duplicate()
	else:
		face_normals.resize(faces.size())
		_baked_triangles.resize(faces.size())
		for i in faces.size():
			face_normals[i] = compute_face_normal(faces[i])
			_baked_triangles[i] = _triangulate_face(faces[i], face_normals[i])

	# Hard edges and the borders of smooth groups act as seams, see there.
	var smooth: GoBuildSmoothNormals = \
			drawn.smooth_normals if drawn != null else GoBuildSmoothNormals.new()
	smooth.update(self, face_normals)

	# One surface per material index.
	var has_cc0: bool = custom_channel_0.size() == vertices.size()
	var has_cc1: bool = custom_channel_1.size() == vertices.size()
	var has_cc2: bool = custom_channel_2.size() == vertices.size()
	var has_cc3: bool = custom_channel_3.size() == vertices.size()

	for mat_idx in _collect_material_indices():
		var surface_arrays := _build_surface(mat_idx, face_normals, smooth.by_face, drawn)
		if surface_arrays.is_empty():
			continue
		# Build format flags from what the surface actually contains.
		# Presence bits for custom channels (RGBA8_UNORM = format 0, no shift bits needed).
		var has_colors: bool = vertex_colors.size() == vertices.size()
		var flags: int = Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL \
				| Mesh.ARRAY_FORMAT_TANGENT \
				| Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TEX_UV2
		if has_colors:
			flags |= Mesh.ARRAY_FORMAT_COLOR
		if has_cc0:
			flags |= Mesh.ARRAY_FORMAT_CUSTOM0
		if has_cc1:
			flags |= Mesh.ARRAY_FORMAT_CUSTOM1
		if has_cc2:
			flags |= Mesh.ARRAY_FORMAT_CUSTOM2
		if has_cc3:
			flags |= Mesh.ARRAY_FORMAT_CUSTOM3
		array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface_arrays, [], {}, flags)
		var surf_idx: int = array_mesh.get_surface_count() - 1
		if mat_idx < material_slots.size() and material_slots[mat_idx] != null:
			array_mesh.surface_set_material(surf_idx, material_slots[mat_idx])


## Build packed vertex-position byte arrays for all material surfaces, in the
## same triangle order as [method _build_surface].
##
## Returns one [PackedByteArray] per surface (ordered by material index —
## same order as the surfaces in an [ArrayMesh] produced by [method bake]).
## Each byte array contains the raw float32 data for the triangle vertex
## positions ([code]PackedVector3Array.to_byte_array()[/code] layout: 12 bytes
## per [Vector3], x/y/z as little-endian float32).
##
## Used by [method GoBuildMeshInstance.bake_vertex_positions] to update only
## the vertex buffer of an existing [ArrayMesh] surface during a drag, avoiding
## the full mesh rebuild that [method bake] performs.  Normals, UVs, and the
## surface count are left unchanged — call [method bake] on commit to restore
## correct normals.
##
## Returns an empty array if there are no faces.
func build_vertex_position_buffers() -> Array[PackedByteArray]:
	var result: Array[PackedByteArray] = []
	if faces.is_empty():
		return result
	var displaced: GoBuildDisplacedFaces = get_displaced()

	for mat_idx in _collect_material_indices():
		var verts := PackedVector3Array()
		for fi in faces.size():
			var face: GoBuildFace = faces[fi]
			if face.material_index != mat_idx or face.hidden:
				continue
			verts.append_array(face_corners(fi, displaced))
		result.append(verts.to_byte_array())

	return result


## Return the sorted list of material indices present on visible [member faces].
## Extracted so [method bake] and [method build_vertex_position_buffers]
## iterate surfaces in the same deterministic order.
func _collect_material_indices() -> Array[int]:
	var mat_indices: Array[int] = []
	for face in faces:
		if not face.hidden and not mat_indices.has(face.material_index):
			mat_indices.append(face.material_index)
	mat_indices.sort()
	return mat_indices


## Build the packed vertex/normal/UV arrays for a single material surface.
## Returns an empty Array if no faces use this material index.
## [param smooth_normals] is [member GoBuildSmoothNormals.by_face].
func _build_surface(
		mat_idx: int,
		face_normals: Array[Vector3],
		smooth_normals: Array[PackedVector3Array],
		drawn: GoBuildDrawnFaces = null,
) -> Array:
	var verts  := PackedVector3Array()
	var norms  := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs_p  := PackedVector2Array()
	var uv2s_p := PackedVector2Array()
	var colors_p := PackedColorArray()
	var has_colors: bool = vertex_colors.size() == vertices.size()

	# ponytail: custom channels are RGBA8_UNORM — must be PackedByteArray for Godot.
	var cc_arrays: Array[PackedByteArray] = []
	cc_arrays.resize(4)
	var cc_active: Array[bool] = []
	cc_active.resize(4)
	cc_active[0] = custom_channel_0.size() == vertices.size()
	cc_active[1] = custom_channel_1.size() == vertices.size()
	cc_active[2] = custom_channel_2.size() == vertices.size()
	cc_active[3] = custom_channel_3.size() == vertices.size()
	var any_cc: bool = cc_active.has(true)
	# One colour everywhere, as most meshes have, can be filled in at the end.
	var one_color: bool = has_colors and not vertex_colors.is_empty() \
			and vertex_colors.count(vertex_colors[0]) == vertex_colors.size()
	# ponytail: painted meshes are always drawn anew.  Compare the colours too if that gets slow.
	var reuses: bool = drawn != null and not any_cc and (one_color or not has_colors)

	for fi in faces.size():
		var face: GoBuildFace = faces[fi]
		if face.material_index != mat_idx or face.hidden:
			continue

		var ring: Array[int] = face.vertex_indices
		if face.is_displaced():
			verts.append_array(_displaced.corners(fi))
			norms.append_array(_displaced.corner_normals(fi))
			tangents.append_array(
					_displaced.corner_tangents(fi, _uv_frame(face, face_normals[fi])))
			uvs_p.append_array(_displaced.corner_values(fi, &"uvs",
					_per_corner(face.uvs, ring.size()), TYPE_PACKED_VECTOR2_ARRAY))
			uv2s_p.append_array(_displaced.corner_values(fi, &"uv2s",
					_per_corner(face.uv2s, ring.size()), TYPE_PACKED_VECTOR2_ARRAY))
			if has_colors and not one_color:
				colors_p.append_array(_displaced_colors(fi, &"vertex_colors"))
			for i: int in 4:
				if cc_active[i]:
					for color: Color in _displaced_colors(
							fi, StringName("custom_channel_%d" % i)):
						_color_to_rgba8(color, cc_arrays[i])
			continue
		var averaged: PackedVector3Array = smooth_normals[fi]
		if reuses:
			var buffers: Array = drawn.buffers_of(fi, face, averaged)
			if not buffers.is_empty():
				verts.append_array(buffers[0])
				norms.append_array(buffers[1])
				tangents.append_array(buffers[2])
				uvs_p.append_array(buffers[3])
				uv2s_p.append_array(buffers[4])
				continue

		var first: int = verts.size()
		var fn: Vector3 = face_normals[fi]
		var frame: Array[Vector3] = _uv_frame(face, fn)
		# Faces without averaged normals share one tangent across all corners.
		var tangent: PackedFloat32Array = _tangent(fn, frame)
		var uvs: Array[Vector2] = face.uvs
		var uv2s: Array[Vector2] = face.uv2s

		# Triangles are CW-from-outside, the front-facing convention in Godot 4.
		# face.vertex_indices deliberately remains CCW-from-outside so that
		# compute_face_normal() (Newell) returns the correct outward normal.
		for tri: Array in _baked_triangles[fi]:
			for li: int in tri:
				var vi: int = ring[li]
				verts.append(vertices[vi])

				# Normal: smooth average, or flat face normal.
				if averaged.is_empty():
					norms.append(fn)
				else:
					var normal: Vector3 = averaged[li]
					norms.append(normal)
					tangent = _tangent(normal, frame)
				tangents.append_array(tangent)

				# UV0 and UV1 (lightmap) — default Vector2.ZERO if not set.
				uvs_p.append(uvs[li] if li < uvs.size() else Vector2.ZERO)
				uv2s_p.append(uv2s[li] if li < uv2s.size() else Vector2.ZERO)

				# Vertex colour — white if not set.
				if has_colors and not one_color:
					colors_p.append(vertex_colors[vi])

				# Custom channels — per-vertex float4, encoded as RGBA8 bytes.
				if any_cc:
					if cc_active[0]:
						_color_to_rgba8(custom_channel_0[vi], cc_arrays[0])
					if cc_active[1]:
						_color_to_rgba8(custom_channel_1[vi], cc_arrays[1])
					if cc_active[2]:
						_color_to_rgba8(custom_channel_2[vi], cc_arrays[2])
					if cc_active[3]:
						_color_to_rgba8(custom_channel_3[vi], cc_arrays[3])

		if reuses:
			drawn.keep_buffers(fi, face, averaged, [verts.slice(first), norms.slice(first),
					tangents.slice(first * 4), uvs_p.slice(first), uv2s_p.slice(first)])

	if verts.is_empty():
		return []
	if one_color:
		colors_p.resize(verts.size())
		colors_p.fill(vertex_colors[0])

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]   = verts
	arrays[Mesh.ARRAY_NORMAL]   = norms
	arrays[Mesh.ARRAY_TANGENT]  = tangents
	arrays[Mesh.ARRAY_TEX_UV]  = uvs_p
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s_p
	if has_colors:
		arrays[Mesh.ARRAY_COLOR] = colors_p
	if cc_active[0]:
		arrays[Mesh.ARRAY_CUSTOM0] = cc_arrays[0]
	if cc_active[1]:
		arrays[Mesh.ARRAY_CUSTOM1] = cc_arrays[1]
	if cc_active[2]:
		arrays[Mesh.ARRAY_CUSTOM2] = cc_arrays[2]
	if cc_active[3]:
		arrays[Mesh.ARRAY_CUSTOM3] = cc_arrays[3]
	return arrays


static func _per_corner(uvs: Array[Vector2], count: int) -> Array[Vector2]:
	var result: Array[Vector2] = uvs.duplicate()
	result.resize(count)
	return result


func _displaced_colors(fi: int, channel: StringName) -> PackedColorArray:
	var colors: Array[Color] = get(channel)
	return _displaced.corner_values(fi, channel, faces[fi].vertex_indices.map(
			func(vi: int) -> Color: return colors[vi]), TYPE_PACKED_COLOR_ARRAY)


## Return the directions in which U and V increase across [param face], as
## [code][u_dir, v_dir][/code].
##
## Fits one affine UV mapping to the whole face, so every triangle of an n-gon
## agrees on its tangent.  Falls back to arbitrary directions in the plane of
## [param normal] when the UVs are missing or collapsed.
func _uv_frame(face: GoBuildFace, normal: Vector3) -> Array[Vector3]:
	var u_dir := Vector3.ZERO
	var v_dir := Vector3.ZERO
	var vc: int = face.vertex_indices.size()
	if face.uvs.size() == vc:
		var p0: Vector3 = vertices[face.vertex_indices[0]]
		var uv0: Vector2 = face.uvs[0]
		for i: int in range(1, vc - 1):
			var e1: Vector3 = vertices[face.vertex_indices[i]] - p0
			var e2: Vector3 = vertices[face.vertex_indices[i + 1]] - p0
			var d1: Vector2 = face.uvs[i] - uv0
			var d2: Vector2 = face.uvs[i + 1] - uv0
			# Weighted by UV area; the sign keeps mirrored UVs pointing the right way.
			var facing: float = signf(d1.cross(d2))
			u_dir += (e1 * d2.y - e2 * d1.y) * facing
			v_dir += (e2 * d1.x - e1 * d2.x) * facing
	if u_dir.is_zero_approx() or v_dir.is_zero_approx():
		u_dir = normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT)
		v_dir = u_dir.cross(normal)
	return [u_dir, v_dir]


## Return the tangent at a corner: [param frame]'s U direction made perpendicular
## to [param normal], plus the binormal sign Godot expects.
static func _tangent(normal: Vector3, frame: Array[Vector3]) -> PackedFloat32Array:
	var t: Vector3 = (frame[0] - normal * normal.dot(frame[0])).normalized()
	# Godot rebuilds the binormal as cross(normal, tangent) * w and expects it to
	# point towards the top of the texture, which is where V decreases.
	var w: float = 1.0 if normal.cross(t).dot(frame[1]) <= 0.0 else -1.0
	return PackedFloat32Array([t.x, t.y, t.z, w])


## Encode a [Color] as 4 bytes (RGBA8) appended to [param buf].
## Godot's [constant Mesh.ARRAY_CUSTOM0]–[constant Mesh.ARRAY_CUSTOM3] with
## RGBA8_UNORM format require [PackedByteArray], not [PackedColorArray].
static func _color_to_rgba8(c: Color, buf: PackedByteArray) -> void:
	buf.append_array(PackedByteArray([
		roundi(c.r * 255.0),
		roundi(c.g * 255.0),
		roundi(c.b * 255.0),
		roundi(c.a * 255.0),
	]))


# ---------------------------------------------------------------------------
# Normals
# ---------------------------------------------------------------------------

## Compute the face normal using Newell's method.
## Robust for quads and convex n-gons; handles coplanar vertex sets.
func compute_face_normal(face: GoBuildFace) -> Vector3:
	return compute_ring_normal(face.vertex_indices)


## Return the triangles of face [param fi] as local corner indices, CW from
## outside.  Correct for concave faces.  Everything that needs a face as triangles
## should ask here, so that what is drawn, picked and highlighted always agrees.
func face_triangles(fi: int) -> Array:
	if _baked_triangles.size() == faces.size():
		return _baked_triangles[fi]
	return _triangulate_face(faces[fi], compute_face_normal(faces[fi]))


## The corners of the triangles that face [param fi] is drawn with, CW from outside.  Unlike
## [method face_triangles], this is with its displacement.  Pass [method get_displaced] when
## asking for many faces.
func face_corners(fi: int, displaced: GoBuildDisplacedFaces = null) -> PackedVector3Array:
	if faces[fi].is_displaced():
		return (get_displaced() if displaced == null else displaced).corners(fi)
	var result := PackedVector3Array()
	for tri: Array in face_triangles(fi):
		for li: int in tri:
			result.append(vertices[faces[fi].vertex_indices[li]])
	return result


## The displaced faces as they are now.
func get_displaced() -> GoBuildDisplacedFaces:
	_displaced.update(self)
	return _displaced


## Whether [method rebuild_edges] was never called.
func needs_edges() -> bool:
	return _face_to_edges.size() != faces.size()


## Bring all displacements in line with where the corners are, see
## [method GoBuildDisplacement.settle].  Faces that an operation made hollow, or gave a hole,
## become triangles, as only those that are not can be displaced.  The first triangle takes the
## place of the face and the others come last, so no other face gets another number.
func settle_displacements() -> void:
	for fi: int in faces.size():
		var face: GoBuildFace = faces[fi]
		if not face.is_displaced():
			continue
		var points: PackedVector3Array = points_of(face)
		var is_new: bool = not face.displacement_sources.is_empty() \
				or face.displacement_cage.size() not in [0, points.size()]
		if not is_new or GoBuildDisplacement.can_displace(points):
			GoBuildDisplacement.settle(face, points)
			continue
		var parts: Array[GoBuildFace] = _triangles_of(face)
		for part: GoBuildFace in parts:
			GoBuildDisplacement.settle(part, points_of(part))
		if not parts.is_empty():
			faces[fi] = parts.pop_front()
			faces.append_array(parts)


## A face for each triangle of [param face].
func _triangles_of(face: GoBuildFace) -> Array[GoBuildFace]:
	var result: Array[GoBuildFace] = []
	for corners: Array in _triangulate_face(face, compute_face_normal(face)):
		var part := GoBuildFace.new()
		for corner: int in [corners[0], corners[2], corners[1]]:   # From CW to CCW.
			part.vertex_indices.append(face.vertex_indices[corner])
			if face.uvs.size() == face.vertex_indices.size():
				part.uvs.append(face.uvs[corner])
			if face.uv2s.size() == face.vertex_indices.size():
				part.uv2s.append(face.uv2s[corner])
		part.copy_settings_from(face)
		result.append(part)
	return result


## Where the corners of [param face] are.
func points_of(face: GoBuildFace) -> PackedVector3Array:
	var points := PackedVector3Array()
	for vi: int in face.vertex_indices:
		points.append(vertices[vi])
	return points


func _triangulate_face(face: GoBuildFace, normal: Vector3) -> Array:
	var points: PackedVector3Array = points_of(face)
	return Triangulate.polygon(points, normal) if points.size() >= 3 else []


## Like [method compute_aabb], but kept as long as [method get_face_bounds].
func get_bounds() -> AABB:
	get_face_bounds()
	return _bounds


## A box around each face, with some room, to rule out most faces before a closer look.
## Kept until [method rebuild_edges] or until a vertex or a displaced face has moved.
func get_face_bounds() -> Array[AABB]:
	var displaced: GoBuildDisplacedFaces = get_displaced()
	# Vertices are moved from many places, and comparing them all takes next to no time.
	if _face_bounds.size() == faces.size() and _bounded_vertices == vertices \
			and _bounded_revision == displaced.revision:
		return _face_bounds
	_bounded_vertices = vertices.duplicate()
	_bounded_revision = displaced.revision
	_bounds = compute_aabb()
	_face_bounds.clear()
	for face: GoBuildFace in faces:
		var ring: Array[int] = face.vertex_indices
		var box := AABB(vertices[ring[0]] if not ring.is_empty() else Vector3.ZERO, Vector3.ZERO)
		for vi: int in ring:
			box = box.expand(vertices[vi])
		# Room for rounding, as most of these boxes are flat.
		_face_bounds.append(box.grow(box.get_longest_axis_size() * 0.1 + 1e-4))
	for fi: int in displaced.indices():
		_face_bounds[fi] = _face_bounds[fi].merge(displaced.surface(fi).bounds.grow(1e-4))
		_bounds = _bounds.merge(displaced.surface(fi).bounds)
	return _face_bounds


## Compute the area of a face, convex or concave.
func compute_face_area(face: GoBuildFace) -> float:
	return _ring_area_vector(face.vertex_indices).length() * 0.5


# ---------------------------------------------------------------------------
# Edge derivation
# ---------------------------------------------------------------------------

## Rebuild [member edges] from the current [member faces] data, then rebuild
## [member coincident_groups] so the two derived structures stay in sync.
## Call this after any operation that adds, removes, or modifies faces.
##
## Between [method rewind] and [method end_rewinding] it waits until something needs the result,
## because a preview only draws the faces most of the time.
func rebuild_edges() -> void:
	_topology = null
	_forget_bake()
	_sync_vertex_colors()
	settle_displacements()
	_is_due = true
	if _rewind_derived.is_empty():
		_derive()


func _derive() -> void:
	_is_due = false
	# New ones each time, because [method rewind] keeps those of its snapshot.
	# In local variables, as reading the properties is slower.
	var all: Array[GoBuildEdge] = []
	var by_ends: Dictionary = {}
	var faces_at: Dictionary = {}
	var edges_at: Dictionary = {}
	var edges_around: Array = []

	# Build a fast lookup for persisted hard edges.
	var hard_set: Dictionary = {}
	for pair: Vector2i in hard_edge_pairs:
		hard_set[pair] = true

	for vi: int in vertices.size():
		faces_at[vi] = []
		edges_at[vi] = []

	edges_around.resize(faces.size())
	for fi: int in faces.size():
		var ring: Array[int] = faces[fi].vertex_indices
		var vc: int = ring.size()
		var face_edges: Array = []
		for i: int in vc:
			var va: int = ring[i]
			var vb: int = ring[(i + 1) % vc]
			faces_at[va].append(fi)
			var key: int = GoBuildHalfEdgeGraph.edge_key(va, vb)
			var ei: int = by_ends.get(key, -1)
			if ei == -1:
				ei = all.size()
				var edge := GoBuildEdge.new()
				edge.vertex_a = va
				edge.vertex_b = vb
				edge.is_hard = hard_set.has(Vector2i(mini(va, vb), maxi(va, vb)))
				edge.face_indices.append(fi)
				all.append(edge)
				by_ends[key] = ei
				edges_at[va].append(ei)
				if vb != va:
					edges_at[vb].append(ei)
			else:
				var sides: Array[int] = all[ei].face_indices
				if not sides.has(fi):
					sides.append(fi)
			face_edges.append(ei)
		edges_around[fi] = face_edges

	edges = all
	_edge_lookup = by_ends
	_vertex_to_faces = faces_at
	_vertex_to_edges = edges_at
	_face_to_edges = edges_around
	rebuild_coincident_groups()


## Forget what was kept of the last bake, because the faces are others now.
func _forget_bake() -> void:
	_baked_triangles.clear()
	_face_bounds.clear()
	shape_revision += 1


# ---------------------------------------------------------------------------
# Vertex colour maintenance
# ---------------------------------------------------------------------------

## Ensure [member vertex_colors] is parallel to [member vertices].
## If colours exist but are shorter, pad with white.  If longer, truncate.
## Called automatically by [method rebuild_edges] so every operation that
## mutates vertices and calls rebuild_edges stays in sync.
func _sync_vertex_colors() -> void:
	if vertex_colors.is_empty():
		return
	_pad_or_trim_per_vertex_data(vertex_colors, Color.WHITE)
	for cc_name in ["custom_channel_0", "custom_channel_1", "custom_channel_2", "custom_channel_3"]:
		if self[cc_name].is_empty():
			continue
		_pad_or_trim_per_vertex_data(self[cc_name], Color(0.0, 0.0, 0.0, 0.0))


## Pad [param arr] with [param default_val] to match [member vertices].size(),
## or trim it if it's too long.  Used for vertex_colors and custom channels.
func _pad_or_trim_per_vertex_data(arr: Array[Color], default_val: Color) -> void:
	var n: int = vertices.size()
	if arr.size() < n:
		for i: int in range(arr.size(), n):
			arr.append(default_val)
	elif arr.size() > n:
		arr.resize(n)


## Whether any vertex colour has alpha below 1.0.
## Used to decide whether to enable transparency on material overrides.
func has_alpha_below_one() -> bool:
	for c: Color in vertex_colors:
		if c.a < 0.999:
			return true
	return false


## Copy the colour and custom-channel data from vertex [param src_vi] to a
## newly appended vertex.  Call this after [code]vertices.append()[/code] in any
## operation that creates new vertices so per-vertex data stays parallel.
## Returns the index of the new vertex (i.e. [code]vertices.size() - 1[/code]).
func append_vertex_from(src_vi: int, position: Vector3) -> int:
	vertices.append(position)
	if not vertex_colors.is_empty():
		vertex_colors.append(vertex_colors[src_vi])
	for cc_name in ["custom_channel_0", "custom_channel_1", "custom_channel_2", "custom_channel_3"]:
		var cc: Array[Color] = self[cc_name]
		if not cc.is_empty():
			cc.append(cc[src_vi])
	return vertices.size() - 1


## Interpolate colour and custom-channel data between two vertices and append
## a new vertex at the lerp [param position].  [param t] is 0–1, 0 = src_a, 1 = src_b.
## Returns the index of the new vertex.
func append_vertex_lerp(src_a: int, src_b: int, position: Vector3, t: float) -> int:
	vertices.append(position)
	if not vertex_colors.is_empty():
		vertex_colors.append(vertex_colors[src_a].lerp(vertex_colors[src_b], t))
	for cc_name in ["custom_channel_0", "custom_channel_1", "custom_channel_2", "custom_channel_3"]:
		var cc: Array[Color] = self[cc_name]
		if not cc.is_empty():
			cc.append(cc[src_a].lerp(cc[src_b], t))
	return vertices.size() - 1


## Append a new vertex at [param position] with default per-vertex data
## (white for colour, zero for custom channels).
## Returns the index of the new vertex.
func append_vertex_default(position: Vector3) -> int:
	vertices.append(position)
	if not vertex_colors.is_empty():
		vertex_colors.append(Color.WHITE)
	for cc_name in ["custom_channel_0", "custom_channel_1", "custom_channel_2", "custom_channel_3"]:
		var cc: Array[Color] = self[cc_name]
		if not cc.is_empty():
			cc.append(Color(0.0, 0.0, 0.0, 0.0))
	return vertices.size() - 1


# ---------------------------------------------------------------------------
# Coincident vertex groups
# ---------------------------------------------------------------------------

## Rebuild [member coincident_groups] by detecting all vertex pairs that share
## the same 3D position (within [param epsilon]).
##
## The canonical group ID for each group is the lowest vertex index in that
## group, so [code]coincident_groups[i] == i[/code] means vertex [code]i[/code]
## is either unique or is the canonical representative of its group.
##
## Called automatically at the end of [method rebuild_edges].
func rebuild_coincident_groups(epsilon: float = 1e-5) -> void:
	coincident_groups = WeldOperation.group_by_distance(vertices, epsilon)
	var part_of: Dictionary = {}   # vertex → highest part of its faces, if not 0
	for face: GoBuildFace in faces:
		if face.part != 0:
			for vi: int in face.vertex_indices:
				part_of[vi] = maxi(face.part, part_of.get(vi, 0))
	if part_of.is_empty():
		return
	var lowest: Dictionary = {}   # (group, part) → lowest vertex
	for vi: int in vertices.size():
		var key := Vector2i(coincident_groups[vi], part_of.get(vi, 0))
		if not lowest.has(key):
			lowest[key] = vi
		coincident_groups[vi] = lowest[key]


## Return all vertex indices that share the same coincident group as
## [param vertex_index], including [param vertex_index] itself.
##
## Returns a single-element array if the vertex has no coincident partners,
## or if [member coincident_groups] has not yet been built.
func get_coincident_vertices(vertex_index: int) -> Array[int]:
	var result: Array[int] = []
	if coincident_groups.size() != vertices.size() or vertex_index >= vertices.size():
		result.append(vertex_index)
		return result
	var group_id: int = coincident_groups[vertex_index]
	var i: int = coincident_groups.find(group_id)
	while i != -1:
		result.append(i)
		i = coincident_groups.find(group_id, i + 1)
	return result


## The open edges that lie on another open edge without being joined to it, as a set of
## edge indices.  Welding the mesh with the same [param distance] joins them.
# ponytail: edges of different lengths that lie on each other are not found; compare
# segments if T-junctions need marking too.
func find_unjoined_edges(distance: float = 0.0001) -> Dictionary:
	var open: Array[int] = []
	var ends: Array[Vector3] = []
	for ei: int in edges.size():
		if edges[ei].is_boundary():
			open.append(ei)
			ends.append(vertices[edges[ei].vertex_a])
			ends.append(vertices[edges[ei].vertex_b])
	var spots: Array[int] = WeldOperation.group_by_distance(ends, distance)
	var first_at: Dictionary = {}   # both ends, lowest first → edge
	var result: Dictionary = {}
	for i: int in open.size():
		var a: int = spots[i * 2]
		var b: int = spots[i * 2 + 1]
		if a == b:
			continue
		var key := Vector2i(mini(a, b), maxi(a, b))
		if first_at.has(key):
			result[first_at[key]] = true
			result[open[i]] = true
		else:
			first_at[key] = open[i]
	return result


## The other open edges between the same two places as edge [param ei].
func find_edges_touching(ei: int, distance: float = 0.0001) -> Array[int]:
	var a: Vector3 = vertices[edges[ei].vertex_a]
	var b: Vector3 = vertices[edges[ei].vertex_b]
	var result: Array[int] = []
	for other: int in edges.size():
		if other == ei or not edges[other].is_boundary():
			continue
		var c: Vector3 = vertices[edges[other].vertex_a]
		var d: Vector3 = vertices[edges[other].vertex_b]
		if maxf(a.distance_to(c), b.distance_to(d)) <= distance \
				or maxf(a.distance_to(d), b.distance_to(c)) <= distance:
			result.append(other)
	return result


## The direction from open edge [param edge] into its face.
func direction_into_face(edge: GoBuildEdge) -> Vector3:
	var face: GoBuildFace = faces[edge.face_indices[0]]
	var along: Vector3 = vertices[edge.vertex_b] - vertices[edge.vertex_a]
	var at: int = face.vertex_indices.find(edge.vertex_a)
	# The ring goes counter-clockwise around the normal, so the face is on its left.
	if face.vertex_indices[(at + 1) % face.vertex_indices.size()] != edge.vertex_b:
		along = -along
	return compute_face_normal(face).cross(along).normalized()


# ---------------------------------------------------------------------------
# Hidden faces
# ---------------------------------------------------------------------------

func is_face_hidden(fi: int) -> bool:
	return fi >= 0 and fi < faces.size() and faces[fi].hidden


## Return [code]true[/code] when every face on edge [param ei] is hidden.
func is_edge_hidden(ei: int) -> bool:
	return ei >= 0 and ei < edges.size() and _are_hidden(edges[ei].face_indices)


## Return [code]true[/code] when every face around vertex [param vi] is hidden.
func is_vertex_hidden(vi: int) -> bool:
	return _are_hidden(_vertex_to_faces.get(vi, []))


func has_hidden_faces() -> bool:
	return faces.any(func(face: GoBuildFace) -> bool: return face.hidden)


## Loose elements, with no faces at all, are never hidden.
func _are_hidden(face_indices: Array) -> bool:
	for fi: int in face_indices:
		if not is_face_hidden(fi):
			return false
	return not face_indices.is_empty()


# ---------------------------------------------------------------------------
# Mesh operations
# ---------------------------------------------------------------------------

## Translate a set of vertices by [param delta] in local mesh space.
## [param vertex_indices] may contain duplicates — each unique index is moved once.
## Does not rebuild edges (topology is unchanged by translation).
func translate_vertices(vertex_indices: Array[int], delta: Vector3) -> void:
	for idx: int in vertex_indices:
		vertices[idx] += delta


## Return the mean position of [param vertex_indices] in local mesh space.
## Returns [constant Vector3.ZERO] if the array is empty.
func compute_centroid(vertex_indices: Array[int]) -> Vector3:
	if vertex_indices.is_empty():
		return Vector3.ZERO
	var sum := Vector3.ZERO
	for idx: int in vertex_indices:
		sum += vertices[idx]
	return sum / vertex_indices.size()


## Return the axis-aligned bounding box of all vertices in local mesh space.
## Returns a zero-size [AABB] at the origin if there are no vertices.
func compute_aabb() -> AABB:
	if vertices.is_empty():
		return AABB()
	var mn := vertices[0]
	var mx := vertices[0]
	for v: Vector3 in vertices:
		mn = mn.min(v)
		mx = mx.max(v)
	return AABB(mn, mx - mn)


## Take a deep copy of the mesh state for undo/redo.
#
# ---------------------------------------------------------------------------
# Topology helpers
# ---------------------------------------------------------------------------

## Return the edge index of the edge connecting [param va] and [param vb],
## or -1 if no such edge exists.  Uses the O(1) [member _edge_lookup] cache.
func find_edge(va: int, vb: int) -> int:
	return _edge_lookup.get(GoBuildHalfEdgeGraph.edge_key(va, vb), -1)


## Where edge [param ei] is: the same for all edges between the same two places, such as those
## of faces that touch without being joined.
func edge_place(ei: int) -> Vector2i:
	var a: int = coincident_groups[edges[ei].vertex_a]
	var b: int = coincident_groups[edges[ei].vertex_b]
	return Vector2i(mini(a, b), maxi(a, b))


## Return the indices of all faces that contain [param vi].
## Uses the O(1) [member _vertex_to_faces] cache.
func faces_of_vertex(vi: int) -> Array[int]:
	if _vertex_to_faces.has(vi):
		var arr: Array = _vertex_to_faces[vi]
		var result: Array[int] = []
		result.assign(arr)
		return result
	var result: Array[int] = []
	for fi: int in faces.size():
		if faces[fi].vertex_indices.has(vi):
			result.append(fi)
	return result


## Return the indices of all faces that contain both [param va] and [param vb].
## Uses the O(1) [member _edge_lookup] to find the edge, then returns its faces.
func faces_of_edge(va: int, vb: int) -> Array[int]:
	var ei: int = find_edge(va, vb)
	if ei != -1:
		var result: Array[int] = []
		result.assign(edges[ei].face_indices)
		return result
	var result: Array[int] = []
	for fi: int in faces.size():
		var vis: Array[int] = faces[fi].vertex_indices
		if vis.has(va) and vis.has(vb):
			result.append(fi)
	return result


## Return the edge indices bordering face [param fi].
## Uses the O(1) [member _face_to_edges] cache.
## Returns an empty array if the cache is not built.
func edges_of_face(fi: int) -> Array[int]:
	if fi >= 0 and fi < _face_to_edges.size():
		var arr: Array = _face_to_edges[fi]
		var result: Array[int] = []
		result.assign(arr)
		return result
	return []


## Return edge indices incident to vertex [param vi].
## Uses the O(1) [member _vertex_to_edges] cache.
func edges_of_vertex(vi: int) -> Array[int]:
	if _vertex_to_edges.has(vi):
		var arr: Array = _vertex_to_edges[vi]
		var result: Array[int] = []
		result.assign(arr)
		return result
	return []


## Return the valence (number of incident edges) of vertex [param vi].
## Uses the O(1) [member _vertex_to_edges] cache.
func vertex_valence(vi: int) -> int:
	if _vertex_to_edges.has(vi):
		return (_vertex_to_edges[vi] as Array).size()
	return 0


# ---------------------------------------------------------------------------
# Half-edge topology
# ---------------------------------------------------------------------------

## Return the half-edge running from [param va] to [param vb], or [code]-1[/code].
## Direction matters — the reverse traversal is its twin and a different index.
func half_edge_between(va: int, vb: int) -> int:
	return topology.half_edge_between(va, vb)


## Return the half-edges bordering face [param fi] in winding order.
func half_edges_of_face(fi: int) -> Array[int]:
	return topology.half_edges_of_face(fi)


## Return every half-edge originating at vertex [param vi], boundaries included.
func outgoing_half_edges(vi: int) -> Array[int]:
	return topology.outgoing_half_edges(vi)


## Return the vertex the half-edge at [param hi] points toward, or [code]-1[/code].
func half_edge_destination(hi: int) -> int:
	return topology.destination(hi)


## Return the face on the far side of edge [param ei] from face [param fi].
##
## Returns [code]-1[/code] when [param ei] is a boundary edge, when [param fi]
## does not border it, or when either index is out of range.  This is the
## adjacency step that the flat edge list can only express by scanning
## [member GoBuildEdge.face_indices] and excluding [param fi] by hand.
func face_across_edge(fi: int, ei: int) -> int:
	if ei < 0 or ei >= edges.size():
		return -1
	var hi: int = topology.half_edge_of(ei)
	if hi == -1:
		return -1
	if topology.face_of(hi) == fi:
		return topology.opposite_face(hi)
	var twin: int = topology.twin_of(hi)
	if topology.face_of(twin) == fi:
		return topology.opposite_face(twin)
	return -1


## Return [code]true[/code] when every edge is shared by at most two
## consistently wound faces.  A [code]false[/code] result means some edges could
## not be paired; they are listed by [method non_manifold_edges].
func is_manifold() -> bool:
	return topology.is_manifold()


## Return [code]true[/code] when the mesh has no holes.
func is_closed() -> bool:
	return topology.is_closed()


## Return the indices of edges that could not be represented as a half-edge
## pair — used by three or more faces, or by two faces wound the same way.
func non_manifold_edges() -> Array[int]:
	var result: Array[int] = []
	result.assign(topology.non_manifold_edges)
	return result


## Return each hole in the mesh as an ordered ring of vertex indices.
## Empty for a closed mesh.
func boundary_vertex_loops() -> Array[Array]:
	return topology.boundary_vertex_loops()


## Given a face that is a quad (4 vertices) and an edge index
## [param edge_idx] that belongs to that face, return the edge index
## of the opposite edge in the quad.  Returns -1 if the face is not
## a quad or the edge is not in the face.
##
## For a quad face with vertices [A, B, C, D] wound CCW and edge AB,
## the opposite edge is CD.  This is the key primitive for both
## loop walks and ring walks.
func opposite_edge_in_quad(fi: int, edge_idx: int) -> int:
	if fi < 0 or fi >= faces.size():
		return -1
	var face: GoBuildFace = faces[fi]
	if face.vertex_indices.size() != 4:
		return -1
	var ed: GoBuildEdge = edges[edge_idx]
	var vis: Array[int] = face.vertex_indices
	var pa: int = vis.find(ed.vertex_a)
	var pb: int = vis.find(ed.vertex_b)
	if pa == -1 or pb == -1:
		return -1
	if pa > pb:
		var tmp: int = pa
		pa = pb
		pb = tmp
	if (pa == 0 and pb == 1) or (pa == 1 and pb == 2) \
			or (pa == 2 and pb == 3):
		return find_edge(vis[(pa + 2) % 4], vis[(pb + 2) % 4])
	if pa == 0 and pb == 3:
		return find_edge(vis[1], vis[2])
	return -1


## Return the two ring-neighbours of [param vi] in [param face_idx],
## as [code][prev_vi, next_vi][/code] in the face's winding order.
## Returns [code][-1, -1][/code] if [param vi] is not in the face.
func face_neighbours_of(face_idx: int, vi: int) -> Array[int]:
	var vis: Array[int] = faces[face_idx].vertex_indices
	var k: int = vis.find(vi)
	if k == -1:
		return [-1, -1]
	var vc: int = vis.size()
	return [vis[(k - 1 + vc) % vc], vis[(k + 1) % vc]]


## Remove unreferenced vertices and remap [member GoBuildFace.vertex_indices]
## accordingly. After faces are deleted, some vertices may no longer be
## referenced by any face. This method:
##   1. Finds all vertex indices still referenced by [member faces].
##   2. Builds a remap table [code]old_vi → new_vi[/code].
##   3. Rebuilds [member vertices] with only the referenced vertices,
##      preserving their relative order.
##   4. Updates every [member GoBuildFace.vertex_indices] using the remap table.
##
## Returns the remap [Dictionary] mapping old vertex indices to new ones,
## useful for callers that need to track where specific vertices moved.
func compact_vertices() -> Dictionary:
	var used: Dictionary = {}
	for face: GoBuildFace in faces:
		for vi: int in face.vertex_indices:
			used[vi] = true

	var old_indices: Array = used.keys()
	old_indices.sort()

	var remap: Dictionary = {}
	var new_verts: Array[Vector3] = []
	var new_colors: Array[Color] = []
	var has_colors: bool = vertex_colors.size() == vertices.size()
	var new_ch0: Array[Color] = []
	var new_ch1: Array[Color] = []
	var new_ch2: Array[Color] = []
	var new_ch3: Array[Color] = []
	var has_ch0: bool = custom_channel_0.size() == vertices.size()
	var has_ch1: bool = custom_channel_1.size() == vertices.size()
	var has_ch2: bool = custom_channel_2.size() == vertices.size()
	var has_ch3: bool = custom_channel_3.size() == vertices.size()
	for new_vi: int in old_indices.size():
		var old_vi: int = old_indices[new_vi]
		remap[old_vi] = new_vi
		new_verts.append(vertices[old_vi])
		if has_colors:
			new_colors.append(vertex_colors[old_vi])
		if has_ch0:
			new_ch0.append(custom_channel_0[old_vi])
		if has_ch1:
			new_ch1.append(custom_channel_1[old_vi])
		if has_ch2:
			new_ch2.append(custom_channel_2[old_vi])
		if has_ch3:
			new_ch3.append(custom_channel_3[old_vi])

	for face: GoBuildFace in faces:
		for k: int in face.vertex_indices.size():
			face.vertex_indices[k] = remap[face.vertex_indices[k]]

	var kept_pairs: Array[Vector2i] = []
	for pair: Vector2i in hard_edge_pairs:
		if remap.has(pair.x) and remap.has(pair.y):
			kept_pairs.append(pair)
	hard_edge_pairs = kept_pairs
	remap_hard_edges(remap)

	vertices = new_verts
	if has_colors:
		vertex_colors = new_colors
	else:
		vertex_colors.clear()
	if has_ch0:
		custom_channel_0 = new_ch0
	else:
		custom_channel_0.clear()
	if has_ch1:
		custom_channel_1 = new_ch1
	else:
		custom_channel_1.clear()
	if has_ch2:
		custom_channel_2 = new_ch2
	else:
		custom_channel_2.clear()
	if has_ch3:
		custom_channel_3 = new_ch3
	else:
		custom_channel_3.clear()
	return remap


## Follow vertices that were renumbered or merged, so hard edges stay on the edge
## they were set on.  [param remap] maps old vertex index → new; vertices not in
## it are unchanged.  Edges whose two ends merged are dropped.
func remap_hard_edges(remap: Dictionary) -> void:
	var moved: Dictionary = {}
	for pair: Vector2i in hard_edge_pairs:
		var a: int = remap.get(pair.x, pair.x)
		var b: int = remap.get(pair.y, pair.y)
		if a != b:
			moved[Vector2i(mini(a, b), maxi(a, b))] = true
	hard_edge_pairs.assign(moved.keys())


## Finalise the mesh after construction: fill default vertex colours if empty,
## weld coincident vertices, and rebuild the edge list.  All generators should
## call this (or [code]WeldOperation.apply_weld_by_threshold[/code]) as the last
## step before returning the mesh.  This is a convenience wrapper.
func finalize() -> void:
	# ponytail: ensure vertex_colors is populated before weld merges vertices,
	# otherwise weld can't average colours of merged groups.
	if vertex_colors.is_empty() and not vertices.is_empty():
		vertex_colors.resize(vertices.size())
		vertex_colors.fill(Color.WHITE)
	WeldOperation.apply_weld_by_threshold(self)


## Compute the Newell normal of a raw vertex index ring (CCW from outside =
## outward). This is the same algorithm as [method compute_face_normal] but
## accepts a raw [Array][int] of vertex indices instead of a [GoBuildFace].
func compute_ring_normal(ring: Array[int]) -> Vector3:
	var n: Vector3 = _ring_area_vector(ring)
	if n.length_squared() < 1e-16:
		return Vector3.UP
	return n.normalized()


## Newell sum of a vertex ring: along the outward normal, with twice the ring's
## area as its length.  Measured from the first corner so small faces far from
## the origin keep their precision.
func _ring_area_vector(ring: Array[int]) -> Vector3:
	var sum := Vector3.ZERO
	if ring.size() < 3:
		return sum
	var origin: Vector3 = vertices[ring[0]]
	var prev: Vector3 = vertices[ring[1]] - origin
	for i: int in range(2, ring.size()):
		var next: Vector3 = vertices[ring[i]] - origin
		sum += prev.cross(next)
		prev = next
	return sum


## Return all distinct ring-neighbours of [param vi] across all faces that
## contain it, optionally restricted to [param face_indices] when non-empty.
func vertex_neighbours(vi: int, face_indices: Array[int] = []) -> Array[int]:
	var result_set: Dictionary = {}
	var check_set: bool = not face_indices.is_empty()
	for fi: int in faces.size():
		if check_set and not face_indices.has(fi):
			continue
		var vis: Array[int] = faces[fi].vertex_indices
		var k: int = vis.find(vi)
		if k == -1:
			continue
		var vc: int = vis.size()
		result_set[vis[(k - 1 + vc) % vc]] = true
		result_set[(vis[(k + 1) % vc])]     = true
	var result: Array[int] = []
	for nb: int in result_set:
		result.append(nb)
	return result


## Return all distinct ring-neighbours of [param vi] that appear as a neighbour
## in EVERY face in [param face_indices].  Useful for finding a "shared edge"
## vertex at a T-junction.
func shared_vertex_neighbours(vi: int, face_indices: Array[int]) -> Array[int]:
	if face_indices.is_empty():
		return []
	# Count how many faces each neighbour appears in.
	var counts: Dictionary = {}
	for fi: int in face_indices:
		var vis: Array[int] = faces[fi].vertex_indices
		var k: int = vis.find(vi)
		if k == -1:
			continue
		var vc: int = vis.size()
		for delta: int in [-1, 1]:
			var nb: int = vis[(k + delta + vc) % vc]
			counts[nb] = counts.get(nb, 0) + 1
	var required: int = face_indices.size()
	var result: Array[int] = []
	for nb: int in counts:
		if counts[nb] >= required:
			result.append(nb)
	return result


# ---------------------------------------------------------------------------
# Undo / Redo snapshots
# ---------------------------------------------------------------------------
## Store the returned Dictionary and pass it to [method restore_snapshot] to revert.
func take_snapshot() -> Dictionary:
	settle_displacements()
	var verts_copy: Array[Vector3] = []
	verts_copy.assign(vertices)

	var faces_copy: Array[GoBuildFace] = []
	for face in faces:
		faces_copy.append(face.clone())

	var slots_copy: Array[Material] = []
	slots_copy.assign(material_slots)

	var pairs_copy: Array[Vector2i] = []
	pairs_copy.assign(hard_edge_pairs)

	var colors_copy: Array[Color] = []
	colors_copy.assign(vertex_colors)

	var cc0_copy: Array[Color] = []
	cc0_copy.assign(custom_channel_0)
	var cc1_copy: Array[Color] = []
	cc1_copy.assign(custom_channel_1)
	var cc2_copy: Array[Color] = []
	cc2_copy.assign(custom_channel_2)
	var cc3_copy: Array[Color] = []
	cc3_copy.assign(custom_channel_3)

	return {
		"vertices": verts_copy,
		"faces": faces_copy,
		"material_slots": slots_copy,
		"hard_edge_pairs": pairs_copy,
		"vertex_colors": colors_copy,
		"custom_channel_0": cc0_copy,
		"custom_channel_1": cc1_copy,
		"custom_channel_2": cc2_copy,
		"custom_channel_3": cc3_copy,
	}


## A separate mesh with the same contents.  Unlike [method Resource.duplicate], it does
## not share its arrays and faces with this one.
func copy() -> GoBuildMesh:
	var result := GoBuildMesh.new()
	result.restore_snapshot(take_snapshot())
	return result


## Restore the mesh from a snapshot produced by [method take_snapshot].
## Deep-copies face objects from the snapshot so subsequent operations cannot
## corrupt the snapshot's face references.  Automatically rebuilds the edge list.
func restore_snapshot(snapshot: Dictionary) -> void:
	_restore_data(snapshot)
	rebuild_edges()


## Like [method restore_snapshot], for going back to the same [param snapshot] again and again, as
## previews do: from the second time on, the edges and such are not derived anew.  Call
## [method end_rewinding] afterwards.
func rewind(snapshot: Dictionary) -> void:
	if not is_same(_rewind_snapshot, snapshot):
		end_rewinding()
		restore_snapshot(snapshot)
		_rewind_snapshot = snapshot
		for property: StringName in _DERIVED:
			_rewind_derived[property] = get(property)
		_rewind_derived[&"_topology"] = topology   # Built now, so that it is kept as well.
		return
	_restore_data(snapshot)
	_is_due = false
	for property: StringName in _DERIVED:
		set(property, _rewind_derived[property])
	_forget_bake()
	_sync_vertex_colors()


## Free what [method rewind] keeps.
func end_rewinding() -> void:
	_rewind_snapshot = {}
	_rewind_derived = {}
	if _is_due:
		_derive()


func _restore_data(snapshot: Dictionary) -> void:
	vertices.assign(snapshot["vertices"])
	var restored_pairs: Array[Vector2i] = []
	restored_pairs.assign(snapshot.get("hard_edge_pairs", []))
	hard_edge_pairs = restored_pairs
	var fresh_faces: Array[GoBuildFace] = []
	for f: GoBuildFace in snapshot["faces"]:
		fresh_faces.append(f.clone())
	faces.assign(fresh_faces)
	material_slots.assign(snapshot["material_slots"])
	if snapshot.has("vertex_colors"):
		vertex_colors.assign(snapshot["vertex_colors"])
	else:
		vertex_colors.clear()
	for cc_name in ["custom_channel_0", "custom_channel_1", "custom_channel_2", "custom_channel_3"]:
		if snapshot.has(cc_name):
			self[cc_name].assign(snapshot[cc_name])
		else:
			self[cc_name].clear()

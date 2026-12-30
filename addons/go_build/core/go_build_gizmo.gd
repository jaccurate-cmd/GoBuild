## Per-node viewport overlay for a [GoBuildMeshInstance].
##
## Created by [GoBuildGizmoPlugin._create_gizmo]. Draws vertices, edges, and
## face centres as coloured overlays driven by the node's [SelectionManager].
##
## [b]Drawing rules:[/b]
## - OBJECT mode — a handle on each side of the bounding box, to resize the mesh.
## - VERTEX mode — faint context edges + vertex handle dots.
## - EDGE mode   — edge lines only (selected = orange, unselected = white).
## - FACE mode   — faint context edges + face-centre handle dots.
##
## While a face or an edge is selected, open (boundary) edges — those with a
## single adjacent face — are drawn in pink, and in yellow where they lie on another
## one without being joined to it.  With nothing selected they look like any other
## edge; see [method _should_style_open_edges].  Selected edges are always orange.
##
## Redraw is triggered from [code]plugin.gd[/code] via [method Node3D.update_gizmos]
## whenever the [SelectionManager] emits a signal.
##
## [b]Note:[/b] [method EditorPlugin.update_overlays] only repaints the 2D
## screen-space overlay ([method EditorPlugin._forward_3d_draw_over_viewport]).
## To repaint these gizmo handles you must call [method Node3D.update_gizmos]
## on the [GoBuildMeshInstance] node directly.
##
## [b]Note:[/b] The plugin is accessed via the untyped [method get_plugin] call
## (no [code]GoBuildGizmoPlugin[/code] type annotation here) to avoid a circular
## script-load dependency between the two gizmo files.
@tool
class_name GoBuildGizmo
extends EditorNode3DGizmo

# Self-preloads: Godot's startup scan processes core/ before mesh/ alphabetically.
# GoBuildMesh, GoBuildEdge, and GoBuildFace are used as compile-time type
# annotations (function parameters, typed for-loop variables) so they must be
# registered before this script is compiled.
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
# SelectionManager: same scan-order issue within core/ ('go' < 'se').
const _SEL_MGR_SCRIPT := preload("res://addons/go_build/core/selection_manager.gd")
const _HELPERS_SCRIPT := preload("res://addons/go_build/core/go_build_transform_helpers.gd")
const _RESIZE_SCRIPT := preload("res://addons/go_build/core/go_build_resize_drag.gd")
const _HANDLES_SCRIPT := preload("res://addons/go_build/core/go_build_handles.gd")

## How far the tint of selected faces is drawn in front of them, as a part of the distance to
## the camera.
const _LIFT: float = 0.001

## Half-size coefficient for the solid filled cube drawn at each vertex handle.
## This value is multiplied by the gizmo scale factor (camera-distance-dependent)
## in [method _draw_vertices] so the cubes appear at a roughly constant screen
## size regardless of zoom level.
## Calibrated at half the previous wireframe value — the solid fill reads more
## clearly at smaller sizes than the wireframe did.
##
## [b]Public[/b] so [PickingHelper] can derive a matching pick radius from the
## same value — both must stay in sync.
## Centralised in [constant GoBuildConstants.VERTEX_CUBE_HALF].
const VERTEX_CUBE_HALF: float = GoBuildConstants.VERTEX_CUBE_HALF
## Half-width ratio for selected-edge ribbons (relative to VERTEX_CUBE_HALF).
## Centralised in [constant GoBuildConstants.EDGE_SELECTED_RIBBON_RATIO].
const _EDGE_SELECTED_RIBBON_RATIO: float = GoBuildConstants.EDGE_SELECTED_RIBBON_RATIO
## Half-width ratio for unselected-edge ribbons (relative to VERTEX_CUBE_HALF).
## Unselected edges are drawn thinner so they're visible but subordinate.
const _EDGE_UNSELECTED_RIBBON_RATIO: float = 0.13


## Which colours the last redraw used, for the legend in the viewport.
var shows_open_edges: bool = false
var shows_unjoined_edges: bool = false

## Direct plugin reference — set only when the gizmo is created via the
## manual [method Node3D.add_gizmo] path in [code]plugin.gd[/code].
## When Godot creates the gizmo through the normal [method _create_gizmo]
## pipeline it sets the plugin reference internally, so [method get_plugin]
## works.  When we call [method Node3D.add_gizmo] directly (bypassing the
## C++ pipeline), [method get_plugin] returns null — this field is the
## fallback.  Left null for the engine-managed creation path.
##
## Untyped to avoid a circular script-load dependency with GoBuildGizmoPlugin.
var _manual_plugin_ref = null

## Set by each redraw: each vertex in world space, the size of the marks there, and the way back
## to mesh space.
var _positions: PackedVector3Array
var _scales: PackedFloat32Array
var _from_world := Transform3D()

## The resize in progress, or [code]null[/code].
var _resize: GoBuildResizeDrag = null


## Rebuild all viewport overlays for the attached [GoBuildMeshInstance].
## Called by the editor when [method Node3D.update_gizmos] is invoked.
func _redraw() -> void:
	clear()
	GoBuildDebug.log("[GoBuild] GIZMO._redraw  called")

	var node := get_node_3d() as GoBuildMeshInstance
	if node == null:
		GoBuildDebug.log("[GoBuild] GIZMO._redraw  EARLY RETURN — node is null")
		return

	var gbm: GoBuildMesh = node.go_build_mesh
	if gbm == null or gbm.vertices.is_empty():
		GoBuildDebug.log("[GoBuild] GIZMO._redraw  EARLY RETURN — gbm null=%s  verts=%d" \
				% [str(gbm == null), gbm.vertices.size() if gbm else -1])
		return

	# Access the plugin without a type annotation — GoBuildGizmoPlugin is the
	# runtime type, but importing it here would create a circular script dependency.
	# _manual_plugin_ref is set when the gizmo was attached via Node3D.add_gizmo()
	# directly (bypassing Godot's internal pipeline which normally sets this).
	var plugin = _manual_plugin_ref if _manual_plugin_ref != null else get_plugin()
	if plugin == null:
		GoBuildDebug.log("[GoBuild] GIZMO._redraw  EARLY RETURN — plugin is null")
		return

	var sel: SelectionManager = node.selection
	GoBuildDebug.log("[GoBuild] GIZMO._redraw  mode=%d  verts=%d  faces=%d  sel_empty=%s" \
			% [sel.get_mode(), gbm.vertices.size(), gbm.faces.size(), str(sel.is_empty())])

	# Marks are laid out in world space, so that they are not stretched with the node.
	var started: int = Time.get_ticks_usec()
	var cam: Camera3D = plugin.call("get_editor_camera")
	_from_world = node.global_transform.affine_inverse()
	_positions = node.global_transform * PackedVector3Array(gbm.vertices)
	_scales = _scales_at(cam, _positions)
	var cam_forward: Vector3 = -cam.global_basis.z.normalized() if cam != null else Vector3.BACK

	# Nothing is to cover what is painted or sculpted.
	var is_brushed: bool = plugin.show_vertex_colors or plugin.is_sculpting
	var open_mat: Material = null
	var unjoined_mat: Material = null
	if _should_style_open_edges(sel):
		open_mat = plugin.mat_edge_boundary if plugin.xray_mode \
				else plugin.mat_edge_boundary_depth
		unjoined_mat = plugin.mat_edge_unjoined if plugin.xray_mode \
				else plugin.mat_edge_unjoined_depth
	var had_legend := [shows_open_edges, shows_unjoined_edges]
	shows_open_edges = false
	shows_unjoined_edges = false

	match sel.get_mode():
		SelectionManager.Mode.OBJECT:
			_draw_resize_handles(gbm, plugin.mat_resize_handle)

		SelectionManager.Mode.VERTEX:
			var edge_mat: Material = plugin.mat_edge_context_depth \
					if not plugin.xray_mode else plugin.mat_edge_context
			_draw_edges(gbm, sel, edge_mat, plugin.mat_edge_selected_ribbon,
					cam_forward)
			var vert_norm: Material = plugin.mat_vertex_normal_depth \
					if not plugin.xray_mode else plugin.mat_vertex_normal
			_draw_vertices(gbm, sel, vert_norm, plugin.mat_vertex_selected)

		SelectionManager.Mode.EDGE:
			var edge_norm: Material = plugin.mat_edge_normal_depth \
					if not plugin.xray_mode else plugin.mat_edge_normal
			_draw_edges(gbm, sel, edge_norm, plugin.mat_edge_selected_ribbon,
					cam_forward, open_mat, unjoined_mat)

		SelectionManager.Mode.FACE:
			var edge_mat: Material = plugin.mat_edge_context_depth \
					if not plugin.xray_mode else plugin.mat_edge_context
			_draw_edges(gbm, sel, edge_mat, plugin.mat_edge_selected_ribbon,
					cam_forward, open_mat, unjoined_mat)
			_draw_face_centres(gbm, sel, cam, plugin.mat_face_normal,
					plugin.mat_face_fill if plugin.selection_options.tint_faces \
					and not is_brushed else null)

	if had_legend != [shows_open_edges, shows_unjoined_edges]:
		plugin.request_redraw()

	# Normal visualiser overlay (drawn in all sub-element modes when toggled on).
	if plugin.show_face_normals:
		_draw_face_normals(gbm, plugin.mat_normal_face, cam)
	if plugin.show_vertex_normals:
		_draw_vertex_normals(gbm, plugin.mat_normal_vertex)

	# Draw the 3-axis translate handle whenever any sub-element is selected.
	# Not while painting, when it cannot be dragged and would cover the colours.
	# Those of partners are the handles of the node that leads them.
	if sel.get_mode() != SelectionManager.Mode.OBJECT and node.partners.has_selection() \
			and not node.partners.is_led and not is_brushed:
		var centroid: Vector3 = GoBuildTransformHelpers.selection_center(node)
		if centroid.is_finite():
			_draw_transform_handles(node.global_transform * centroid, cam, plugin)
	plugin.redraw_usec = Time.get_ticks_usec() - started


## The size of one unit of the marks at each of [param points], in world space.  Negative
## behind [param camera], so that an edge that passes it looks equally thick all along.
static func _scales_at(camera: Camera3D, points: PackedVector3Array) -> PackedFloat32Array:
	var scales := PackedFloat32Array()
	scales.resize(points.size())
	scales.fill(GoBuildHandles.scale_at(camera, Vector3.ZERO))
	if camera != null and camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		# All of [method GoBuildHandles.depth_at] at once, because there can be thousands.
		var seen: PackedVector3Array = camera.global_transform.affine_inverse() * points
		var factor: float = -GoBuildHandles.factor(camera)
		for i: int in points.size():
			scales[i] = factor * seen[i].z
	return scales


# ---------------------------------------------------------------------------
# Resize handles
#
# Dragged by Godot itself.  It never gets to the sub-element handles, because
# SelectionInputController takes those clicks first.  Implemented here rather than on
# the plugin, which a gizmo added through _manual_plugin_ref does not have.
# ---------------------------------------------------------------------------

func _draw_resize_handles(gbm: GoBuildMesh, material: Material) -> void:
	var box: AABB = gbm.compute_aabb()
	var ids: PackedInt32Array = GoBuildResizeDrag.sides(box)
	var points := PackedVector3Array()
	for side: int in ids:
		points.append(GoBuildResizeDrag.side_position(box, side))
	if not points.is_empty():
		add_handles(points, material, ids)


func _begin_handle_action(id: int, _secondary: bool) -> void:
	var node := get_node_3d() as GoBuildMeshInstance
	if id < 6 and node.selection.get_mode() == SelectionManager.Mode.OBJECT:
		_resize = GoBuildResizeDrag.new(node, id)


func _get_handle_name(id: int, secondary: bool) -> String:
	if id < 6:
		return ["Width", "Height", "Depth"][id >> 1]
	var plugin = _manual_plugin_ref if _manual_plugin_ref != null else get_plugin()
	return plugin._get_handle_name(self, id, secondary)


## Godot shows this next to the name during a drag.
func _get_handle_value(_id: int, _secondary: bool) -> Variant:
	return "%.3f m" % _resize.size() if _resize != null else ""


func _set_handle(_id: int, _secondary: bool, camera: Camera3D, point: Vector2) -> void:
	if _resize == null:
		return
	var plugin = _manual_plugin_ref if _manual_plugin_ref != null else get_plugin()
	_resize.drag_to(camera, point, plugin.grid.step(Input.is_key_pressed(KEY_CTRL)))


func _commit_handle(_id: int, _secondary: bool, _restore: Variant, cancel: bool) -> void:
	if _resize == null:
		return
	if cancel:
		_resize.cancel()
	else:
		_resize.commit(EditorInterface.get_editor_undo_redo())
	_resize = null


# ---------------------------------------------------------------------------
# Drawing sub-routines
# ---------------------------------------------------------------------------

## Returns [code]true[/code] when open (boundary) edges should be drawn in their own
## colours.
##
## Gated on an actual face or edge selection.  The colours exist to answer "where
## are the holes" while working on a specific element; shown unconditionally they
## are permanent viewport noise on any mesh that is legitimately open.
##
## Vertex and Object mode never qualify: [method SelectionManager.set_mode]
## clears every element set on a mode change, so a selected edge can only exist
## in Edge mode and a selected face only in Face mode.
static func _should_style_open_edges(sel: SelectionManager) -> bool:
	match sel.get_mode():
		SelectionManager.Mode.EDGE:
			return not sel.get_selected_edges().is_empty()
		SelectionManager.Mode.FACE:
			return not sel.get_selected_faces().is_empty()
	return false


## Batch [param verts], in world space, into a single triangle [ArrayMesh] and hand it to
## the gizmo under [param mat].  No-op when there is nothing to draw.
##
## Every edge and handle pass funnels through here so each material costs
## exactly one [method EditorNode3DGizmo.add_mesh] call per redraw.
func _add_ribbon_mesh(
		verts: PackedVector3Array, mat: Material, colors := PackedColorArray()) -> void:
	if verts.is_empty() or mat == null:
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	add_mesh(m, mat, _from_world)


## Draw all edges as thin prisms, thicker and orange when selected, which wins over the
## other colours.
##
## [param mat_open] is for edges with a face on one side only, and [param mat_unjoined] for
## those of them that lie on another one.  Without them all are drawn as normal edges.
## [param cam_forward] is the view direction in world space.
func _draw_edges(
		gbm: GoBuildMesh,
		sel: SelectionManager,
		mat_normal: Material,
		mat_selected: Material,
		cam_forward: Vector3,
		mat_open: Material = null,
		mat_unjoined: Material = null,
) -> void:
	var normal := PackedVector3Array()
	var selected := PackedVector3Array()
	var open := PackedVector3Array()
	var unjoined := PackedVector3Array()
	var hw: float = VERTEX_CUBE_HALF * _EDGE_UNSELECTED_RIBBON_RATIO
	var hw_selected: float = VERTEX_CUBE_HALF * _EDGE_SELECTED_RIBBON_RATIO
	var to_world: Basis = _from_world.basis.inverse()
	var unjoined_edges: Dictionary = gbm.find_unjoined_edges() if mat_open != null else {}

	var edges: Array[GoBuildEdge] = gbm.edges   # Faster than through the mesh each time.
	for idx: int in edges.size():
		if gbm.is_edge_hidden(idx):
			continue
		var edge: GoBuildEdge = edges[idx]
		var va: Vector3 = _positions[edge.vertex_a]
		var vb: Vector3 = _positions[edge.vertex_b]
		var size_a: float = _scales[edge.vertex_a]
		var size_b: float = _scales[edge.vertex_b]
		if unjoined_edges.has(idx):
			# Beside each other, each on its own face, to tell which one is selected.
			var inward: Vector3 = (to_world * gbm.direction_into_face(edge)).normalized() \
					* hw_selected * 1.5
			va += inward * absf(size_a)
			vb += inward * absf(size_b)
		if sel.is_edge_selected(idx):
			selected.append_array(_edge_prism_tris(
					va, vb, hw_selected * size_a, hw_selected * size_b, cam_forward))
		elif unjoined_edges.has(idx):
			unjoined.append_array(_edge_prism_tris(
					va, vb, hw * size_a, hw * size_b, cam_forward))
		elif mat_open != null and edge.is_boundary():
			open.append_array(_edge_prism_tris(
					va, vb, hw * size_a, hw * size_b, cam_forward))
		else:
			normal.append_array(_edge_prism_tris(
					va, vb, hw * size_a, hw * size_b, cam_forward))

	_add_ribbon_mesh(normal, mat_normal)
	_add_ribbon_mesh(open, mat_open)
	_add_ribbon_mesh(unjoined, mat_unjoined)
	_add_ribbon_mesh(selected, mat_selected)
	shows_open_edges = not open.is_empty()
	shows_unjoined_edges = not unjoined.is_empty()


## Build the 36 triangle vertices (12 triangles, 6 faces × 2 tris) for a solid
## axis-aligned cube of half-size [param half] centred on [param pos].
##
## Used to batch multiple vertex cubes into a single [ArrayMesh] so [method _draw_vertices]
## calls [method EditorNode3DGizmo.add_mesh] exactly twice per redraw (once for
## unselected, once for selected) rather than once per vertex group.
func _solid_cube_tris_at(pos: Vector3, half: float) -> PackedVector3Array:
	var h: float = half
	return PackedVector3Array([
		# +X face
		pos + Vector3(h,-h,-h), pos + Vector3(h, h,-h), pos + Vector3(h, h, h),
		pos + Vector3(h,-h,-h), pos + Vector3(h, h, h), pos + Vector3(h,-h, h),
		# -X face
		pos + Vector3(-h,-h, h), pos + Vector3(-h, h, h), pos + Vector3(-h, h,-h),
		pos + Vector3(-h,-h, h), pos + Vector3(-h, h,-h), pos + Vector3(-h,-h,-h),
		# +Y face
		pos + Vector3(-h, h,-h), pos + Vector3(-h, h, h), pos + Vector3(h, h, h),
		pos + Vector3(-h, h,-h), pos + Vector3(h, h, h), pos + Vector3(h, h,-h),
		# -Y face
		pos + Vector3(-h,-h, h), pos + Vector3(-h,-h,-h), pos + Vector3(h,-h,-h),
		pos + Vector3(-h,-h, h), pos + Vector3(h,-h,-h), pos + Vector3(h,-h, h),
		# +Z face
		pos + Vector3(-h,-h, h), pos + Vector3(h,-h, h), pos + Vector3(h, h, h),
		pos + Vector3(-h,-h, h), pos + Vector3(h, h, h), pos + Vector3(-h, h, h),
		# -Z face
		pos + Vector3(h,-h,-h), pos + Vector3(-h,-h,-h), pos + Vector3(-h, h,-h),
		pos + Vector3(h,-h,-h), pos + Vector3(-h, h,-h), pos + Vector3(h, h,-h),
	])


## Build 18 triangle vertices (6 triangles, 3 ribbon quads) forming a 3-face
## prism along [param va]→[param vb], [param hw_a] and [param hw_b] wide on each side there.
##
## Three flat ribbon quads are oriented at 0°, 60°, and 120° rotations around
## the edge axis, creating a hexagonal cross-section appearance.  This looks
## more "spherical" than a single flat quad — there are always at least two
## faces visible from any viewing angle, avoiding the flat-sided look.
##
## The first ribbon is oriented towards [param cam_forward] so the most visible
## face always faces the camera.
##
## Returns an empty array when the edge is degenerate (zero length).
static func _edge_prism_tris(
		va: Vector3,
		vb: Vector3,
		hw_a: float,
		hw_b: float,
		cam_forward: Vector3 = Vector3.FORWARD,
) -> PackedVector3Array:
	var d: Vector3 = vb - va
	if d.length_squared() < 1e-9:
		return PackedVector3Array()
	d = d.normalized()
	var up: Vector3 = Vector3.UP
	if abs(d.dot(up)) > 0.9:
		up = Vector3.RIGHT
	var perp: Vector3
	if cam_forward.length_squared() > 1e-6:
		perp = d.cross(cam_forward.normalized())
		if perp.length_squared() < 1e-9:
			perp = d.cross(up).normalized()
		else:
			perp = perp.normalized()
	else:
		perp = d.cross(up).normalized()
	perp = perp.normalized()
	var perp2: Vector3 = d.cross(perp).normalized()
	var result := PackedVector3Array()
	var offsets: Array[Vector3] = [
		perp,
		perp * -0.5 + perp2 * 0.86602540378,   # cos(60°) = 0.5, sin(60°) ≈ 0.866
		perp * -0.5 - perp2 * 0.86602540378,
	]
	for offset: Vector3 in offsets:
		var pa: Vector3 = va + offset * hw_a
		var pb: Vector3 = va - offset * hw_a
		var pc: Vector3 = vb + offset * hw_b
		var pd: Vector3 = vb - offset * hw_b
		result.append(pa)
		result.append(pb)
		result.append(pc)
		result.append(pb)
		result.append(pd)
		result.append(pc)
	return result


## Draw all vertices as solid filled cube handles.
##
## Unselected vertices use a near-black solid cube; selected vertices use an
## orange solid cube matching the face-selection colour.  Selected ones are
## visible through the mesh, the others only with X-ray on.
##
## All vertex cubes for a given state are batched into one [ArrayMesh] so
## [method EditorNode3DGizmo.add_mesh] is called exactly twice per redraw.
##
## Deduplicates by [member GoBuildMesh.coincident_groups] so that split vertices
## at the same 3D position (e.g. the three copies of each cube corner produced by
## [CubeGenerator]) are drawn as a single handle rather than three overlapping ones.
## A group is considered selected if [b]any[/b] of its member indices is selected.
func _draw_vertices(
		gbm: GoBuildMesh,
		sel: SelectionManager,
		mat_normal: Material,
		mat_selected: Material,
) -> void:
	var fill_normal   := PackedVector3Array()
	var fill_selected := PackedVector3Array()
	# Turned with the node.  Moving and resizing one is faster than making each.
	var axes := Transform3D(GoBuildHandles.axes(get_node_3d(), false), Vector3.ZERO)
	var cube: PackedVector3Array = axes * _solid_cube_tris_at(Vector3.ZERO, VERTEX_CUBE_HALF)

	# Determine whether the coincident-group map is ready.
	var has_groups: bool = gbm.coincident_groups.size() == gbm.vertices.size()

	# When paint mode is active, tint unselected vertex cubes by their vertex colour.
	var plugin = _manual_plugin_ref if _manual_plugin_ref != null else get_plugin()
	var paint_mode: bool = plugin != null and plugin.show_vertex_colors
	var colors: Array[Color] = []
	if paint_mode:
		colors = (get_node_3d() as GoBuildMeshInstance).shown_colors()
	var has_colors: bool = paint_mode and colors.size() == gbm.vertices.size()
	var colors_normal := PackedColorArray()

	# group_id → { "pos": Vector3, "selected": bool, "color": Color, "count": int }
	var group_data: Dictionary = {}

	for idx: int in gbm.vertices.size():
		if gbm.is_vertex_hidden(idx):
			continue
		var group_id: int = gbm.coincident_groups[idx] if has_groups else idx
		var is_sel: bool = sel.is_vertex_selected(idx)
		var vert_color: Color = colors[idx] if has_colors else Color.WHITE
		if group_data.has(group_id):
			if is_sel and not group_data[group_id]["selected"]:
				group_data[group_id]["selected"] = true
			# ponytail: average colours of coincident vertices for a representative tint
			if has_colors:
				var prev: Color = group_data[group_id]["color"]
				var count: int = group_data[group_id]["count"]
				group_data[group_id]["color"] = prev.lerp(vert_color, 1.0 / (count + 1))
				group_data[group_id]["count"] = count + 1
		else:
			group_data[group_id] = {
				"index": idx,
				"selected": is_sel,
				"color": vert_color,
				"count": 1,
			}

	for entry: Dictionary in group_data.values():
		var place := Transform3D(Basis() * absf(_scales[entry["index"]]), _positions[entry["index"]])
		if entry["selected"]:
			fill_selected.append_array(place * cube)
		else:
			fill_normal.append_array(place * cube)
			if has_colors:
				var c: Color = entry["color"]
				for _i: int in range(36):
					colors_normal.append(c)

	var mat: Material = mat_normal
	if has_colors:
		mat = plugin.mat_vertex_colored if plugin.xray_mode else plugin.mat_vertex_colored_depth
	_add_ribbon_mesh(fill_normal, mat, colors_normal)
	_add_ribbon_mesh(fill_selected, mat_selected)
	GoBuildDebug.log("[GoBuild] GIZMO._draw_vertices  n=%d  sel=%d  colors=%s" \
			% [fill_normal.size(), fill_selected.size(), str(has_colors)])


## Draw face overlays in Face mode.
##
## - Unselected faces: a billboard centre dot (teal) so the user can see all
##   faces even when none are selected.
## - Selected faces: a semi-transparent filled mesh so the
##   entire face surface is highlighted, plus no centre dot (the fill is
##   visually sufficient).  Never seen through other faces, as several layers of it
##   look like one that is not there.
##
## [param mat_normal] — billboard dot material for unselected face centres.
## [param mat_fill]   — alpha-transparent surface material for selected faces, or null for none.
func _draw_face_centres(
		gbm: GoBuildMesh,
		sel: SelectionManager,
		camera: Camera3D,
		mat_normal: Material,
		mat_fill: Material,
) -> void:
	var pts_normal := PackedVector3Array()
	var ids_normal := PackedInt32Array()
	var fill_verts := PackedVector3Array()
	var to_world: Transform3D = _from_world.affine_inverse()
	var displaced: GoBuildDisplacedFaces = gbm.get_displaced()

	var id_offset: int = gbm.vertices.size()

	for idx: int in gbm.faces.size():
		var face: GoBuildFace = gbm.faces[idx]
		if face.vertex_indices.size() < 3 or face.hidden:
			continue

		if sel.is_face_selected(idx) and face.is_displaced():
			fill_verts.append_array(to_world * gbm.face_corners(idx, displaced))
		elif sel.is_face_selected(idx):
			for tri: Array in gbm.face_triangles(idx):
				for li: int in tri:
					fill_verts.append(_positions[face.vertex_indices[li]])
		else:
			# Centre dot for unselected faces.
			var centre := Vector3.ZERO
			for vi: int in face.vertex_indices:
				centre += gbm.vertices[vi]
			centre /= face.vertex_indices.size()
			pts_normal.append(centre)
			ids_normal.append(id_offset + idx)

	if not pts_normal.is_empty():
		add_handles(pts_normal, mat_normal, ids_normal, true)

	_add_ribbon_mesh(_lifted(fill_verts, camera), mat_fill)


## [param points], in world space, a little nearer to [param camera].  They look the same from
## there, but are not lost in the surface that they lie on.
static func _lifted(points: PackedVector3Array, camera: Camera3D) -> PackedVector3Array:
	if camera == null:
		return points
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return Transform3D(Basis(), camera.global_basis.z.normalized() * camera.size * _LIFT) \
				* points
	return Transform3D(Basis().scaled(Vector3.ONE * (1.0 - _LIFT)),
			camera.global_position * _LIFT) * points


# ---------------------------------------------------------------------------
# Normal visualiser
# ---------------------------------------------------------------------------

## Draw face normals as lines from each face centroid along its outward normal.
## They look equally long everywhere in the view of [param camera].
func _draw_face_normals(gbm: GoBuildMesh, mat: Material, camera: Camera3D) -> void:
	if gbm.faces.is_empty():
		return
	var to_world: Transform3D = _from_world.affine_inverse()
	var lines := PackedVector3Array()
	lines.resize(gbm.faces.size() * 2)
	var i := 0
	for face: GoBuildFace in gbm.faces:
		if face.vertex_indices.size() < 3 or face.hidden:
			continue
		var centre := Vector3.ZERO
		for vi: int in face.vertex_indices:
			centre += gbm.vertices[vi]
		centre /= face.vertex_indices.size()
		var normal: Vector3 = gbm.compute_face_normal(face)
		lines[i]     = centre
		lines[i + 1] = centre + _normal_line(
				normal, 0.3 * GoBuildHandles.scale_at(camera, to_world * centre))
		i += 2
	if i > 0:
		lines = lines.slice(0, i)
		add_lines(lines, mat)


## Draw vertex normals (averaged from adjacent face normals) as lines from each
## vertex along its averaged normal direction.
func _draw_vertex_normals(gbm: GoBuildMesh, mat: Material) -> void:
	if gbm.vertices.is_empty() or gbm.faces.is_empty():
		return
	# Pre-compute face normals.
	var face_normals: Array[Vector3] = []
	face_normals.resize(gbm.faces.size())
	for fi: int in gbm.faces.size():
		face_normals[fi] = gbm.compute_face_normal(gbm.faces[fi])
	# Accumulate per-vertex normal (area-weighted average).
	var vert_normals: PackedVector3Array = []
	vert_normals.resize(gbm.vertices.size())
	var lines := PackedVector3Array()
	for vi: int in gbm.vertices.size():
		if gbm.is_vertex_hidden(vi):
			continue
		var n := Vector3.ZERO
		for fi: int in gbm.faces_of_vertex(vi):
			n += face_normals[fi]
		if n.length_squared() > 1e-8:
			lines.append(gbm.vertices[vi])
			lines.append(gbm.vertices[vi] + _normal_line(n, 0.25 * absf(_scales[vi])))
	if not lines.is_empty():
		add_lines(lines, mat)


## [param normal], in mesh space, as a line there that is [param length] long in the world and
## at right angles to the surface, also if the node is stretched.
func _normal_line(normal: Vector3, length: float) -> Vector3:
	var in_world: Vector3 = (_from_world.basis.transposed() * normal).normalized()
	return _from_world.basis * in_world * length


# ---------------------------------------------------------------------------
# Transform handles
# ---------------------------------------------------------------------------

## Draw the handles of the active mode at [param center], in world space.
##
## The mode is read via [method Object.get] to avoid a circular preload dependency
## with [GoBuildGizmoPlugin].
func _draw_transform_handles(
		center: Vector3, camera: Camera3D, plugin: EditorNode3DGizmoPlugin) -> void:
	var mode: int = int(plugin.get("transform_mode"))
	var is_world: bool = int(plugin.get("transform_space")) == 1
	var axes: Basis = GoBuildHandles.axes(get_node_3d(), is_world)
	var place: Transform3D = _from_world * Transform3D(
			axes * GoBuildHandles.factor(camera), center)
	if mode == 3:  # GoBuildGizmoPlugin.TransformMode.PIVOT
		add_mesh(plugin.get("pivot_mesh"), plugin.get("mat_pivot"), place)
	var hovered: int = int(plugin.get("_hovered_handle_id"))
	for id: int in GoBuildHandles.ids_of(mode):
		var materials: Dictionary = plugin.get("mats_handle_hover") if id == hovered \
				else plugin.get("mats_handle")
		add_mesh(plugin.get("handle_meshes")[id], materials[id], place)

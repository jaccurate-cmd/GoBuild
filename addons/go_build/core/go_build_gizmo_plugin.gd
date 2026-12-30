## Gizmo plugin — creates [GoBuildGizmo] instances and owns shared materials.
##
## Register with [method EditorPlugin.add_node_3d_gizmo_plugin] in [code]plugin.gd[/code].
## Materials are created once in [method setup] and reused by every gizmo instance.
@tool
class_name GoBuildGizmoPlugin
extends EditorNode3DGizmoPlugin

## Transform mode enum — controls which handles are drawn and which drag is applied.
## Switched by W (Translate), E (Rotate), R (Scale), T (Pivot) handled by GoBuildShortcuts.
## Declared before all const to satisfy gdlint class-definitions-order (enum < const).
enum TransformMode { TRANSLATE = 0, ROTATE = 1, SCALE = 2, PIVOT = 3 }

## Transform coordinate space — controls whether gizmo handles follow the
## object's local rotation (LOCAL) or stay aligned to world axes (WORLD).
enum TransformSpace { LOCAL = 0, WORLD = 1 }

# Self-preloads (dependency order):
# go_build_gizmo.gd transitively loads the mesh types; explicit preloads here
# make this file self-sufficient per the self-preload rule.
const _GIZMO_SCRIPT_PATH = "res://addons/go_build/core/go_build_gizmo.gd";
const _MESH_INSTANCE_SCRIPT_PATH = "res://addons/go_build/core/go_build_mesh_instance.gd";

const _GIZMO_SCRIPT         := preload(_GIZMO_SCRIPT_PATH)
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _EDGE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_edge.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _SEL_MGR_SCRIPT       := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INSTANCE_SCRIPT  := preload(_MESH_INSTANCE_SCRIPT_PATH)
const _DRAG_OP_SCRIPT        := preload("res://addons/go_build/core/go_build_drag_operation.gd")
const _HELPERS_SCRIPT        := preload(
		"res://addons/go_build/core/go_build_transform_helpers.gd")
const _GRID_SCRIPT           := preload("res://addons/go_build/core/go_build_grid.gd")
const _SEL_OPTIONS_SCRIPT    := \
		preload("res://addons/go_build/core/go_build_selection_options.gd")
const _HANDLES_SCRIPT        := preload("res://addons/go_build/core/go_build_handles.gd")

## Must match [constant GoBuildDragOperation.AXIS_HANDLE_OFFSET].
const AXIS_HANDLE_OFFSET: int = 1_000_000
## Must match [constant GoBuildDragOperation.ROT_HANDLE_OFFSET].
const ROT_HANDLE_OFFSET: int  = 2_000_000
## Must match [constant GoBuildDragOperation.SCALE_HANDLE_OFFSET].
const SCALE_HANDLE_OFFSET:  int   = 3_000_000
## Must match [constant GoBuildDragOperation.PLANE_HANDLE_OFFSET].
## Planes: 0=XY (normal=Z, blue), 1=YZ (normal=X, red), 2=XZ (normal=Y, green).
const PLANE_HANDLE_OFFSET:  int   = 4_000_000
## Must match [constant GoBuildDragOperation.VIEW_PLANE_HANDLE_ID].
const VIEW_PLANE_HANDLE_ID: int   = 5_000_000
## Centre handle for uniform (all-axis) scale.
## Must match [constant GoBuildDragOperation.UNIFORM_SCALE_HANDLE_ID].
const UNIFORM_SCALE_HANDLE_ID: int = 6_000_000
# ── Colour palette ────────────────────────────────────────────────────────
const COLOR_UNSELECTED  := Color(0.85, 0.85, 0.85, 1.0)
const COLOR_SELECTED    := Color(1.0,  0.55, 0.0,  1.0)
const COLOR_FACE_HINT   := Color(0.4,  0.8,  1.0,  1.0)
const COLOR_CONTEXT     := Color(0.55, 0.55, 0.55, 0.5)
const COLOR_AXIS_X      := Color(1.0,  0.2,  0.2,  1.0)   ## Red — X axis.
const COLOR_AXIS_Y      := Color(0.2,  0.9,  0.2,  1.0)   ## Green — Y axis.
const COLOR_AXIS_Z      := Color(0.2,  0.4,  1.0,  1.0)   ## Blue — Z axis.

## Magenta — open (boundary) edges, i.e. edges with only one adjacent face.
## Deliberately clear of orange (selection), red/green/blue (axis handles) and
## the light blue face hint, so a hole never reads as any of them.
const COLOR_EDGE_BOUNDARY := Color(1.0, 0.25, 0.75, 1.0)

## Yellow — open edges that lie on another one but are not joined to it.
const COLOR_EDGE_UNJOINED := Color(0.9, 1.0, 0.15, 1.0)

# ── Shared materials ──────────────────────────────────────────────────────
var mat_edge_normal:     StandardMaterial3D
var mat_edge_context:    StandardMaterial3D
var mat_edge_boundary:   StandardMaterial3D
var mat_edge_unjoined:   StandardMaterial3D
var mat_vertex_normal:   StandardMaterial3D
var mat_vertex_selected: StandardMaterial3D
var mat_face_normal:     StandardMaterial3D
var mat_face_selected:   StandardMaterial3D
## Filled semi-transparent overlay for selected faces (Face mode).
var mat_face_fill:        StandardMaterial3D
## The materials of the transform handles by their ID, and those for under the mouse.
var mats_handle: Dictionary[int, StandardMaterial3D] = {}
var mats_handle_hover: Dictionary[int, StandardMaterial3D] = {}
## Handles that resize the mesh in Object mode, in Godot's own handle style.
var mat_resize_handle: StandardMaterial3D
## The rings that mark the handle of the pivot.
var mat_pivot: StandardMaterial3D
## Solid mesh material for selected-edge ribbon quads (flat quad per edge).
## Used instead of add_lines for selected edges to achieve a visually thicker
## appearance; Godot 4 / Vulkan does not support line width > 1 px via add_lines.
var mat_edge_selected_ribbon: StandardMaterial3D

## Face-normal visualiser line material (bright cyan, no depth test).
var mat_normal_face: StandardMaterial3D

## Vertex-normal visualiser line material (bright blue, no depth test).
var mat_normal_vertex: StandardMaterial3D

## Depth-tested variants for X-Ray off mode — unselected elements are occluded
## by the mesh.  Selected vertices and edges always use the no_depth_test versions.
var mat_edge_normal_depth:     StandardMaterial3D
var mat_edge_context_depth:    StandardMaterial3D
var mat_edge_boundary_depth:   StandardMaterial3D
var mat_edge_unjoined_depth:   StandardMaterial3D
var mat_vertex_normal_depth:   StandardMaterial3D

## Vertex-coloured material for paint mode: vertex colours drive albedo.
var mat_vertex_colored:        StandardMaterial3D
var mat_vertex_colored_depth:  StandardMaterial3D

## When true, all gizmo elements but the tint of selected faces are drawn with no_depth_test
## (always visible on top of geometry) and picking ignores occlusion — the user can select any
## element regardless of whether it is behind the mesh surface.
## When false (default), unselected elements use depth-tested materials (occluded by the
## mesh surface) with brighter colours so they remain visible against the surface,
## and picking skips what is behind the surface.
var xray_mode: bool = false

## What is selected, and how it is shown.
var selection_options := GoBuildSelectionOptions.new()

## When true, face normals are drawn as lines from each face centroid along its
## normal direction.  Toggled via the panel "Normals" button or N key.
var show_face_normals: bool = false

## When true, vertex normals (averaged from adjacent face normals) are drawn as
## lines from each vertex along its normal direction.  Toggled via the panel
## "Vtx N" button.
var show_vertex_normals: bool = false

## When true, unselected vertex cubes are tinted by their vertex colour.
## Set by plugin.gd when paint mode is active.
var show_vertex_colors: bool = false

## Set by plugin.gd while the sculpt brush is in use.
var is_sculpting: bool = false

## Length of normal-visualiser lines in local mesh units (before gizmo scaling).
var normal_display_length: float = 0.3

## Active transform mode.  Defaults to TRANSLATE on plugin load.
## Written by plugin.gd when W/E/R is pressed; read by GoBuildGizmo via Object.get().
var transform_mode: TransformMode = TransformMode.TRANSLATE

## Current transform coordinate space (LOCAL or WORLD).
## When LOCAL, gizmo handles follow the object's rotation.
## When WORLD, handles stay aligned to world X/Y/Z axes.
var transform_space: TransformSpace = TransformSpace.LOCAL

## From [method GoBuildHandles.build_meshes].
var handle_meshes: Dictionary[int, ArrayMesh] = {}
var pivot_mesh: ArrayMesh

## How long the last redraw took.
var redraw_usec: int = 0

## What moves snap to, and whether rotating and scaling snap.
var grid := GoBuildGrid.new()
## Snap step for rotation (degrees).
var rot_snap_override: float = 15.0
## Snap step for scale ratio.
var scale_snap_override: float = 0.1
## Snap mode: world-grid (absolute) vs delta-grid (incremental).
var snap_mode_override: int = GoBuildDragOperation.SnapMode.WORLD_GRID

## Currently hovered transform handle ID, or [code]-1[/code] when no handle is
## under the cursor.  Written by [code]plugin.gd[/code] via [method _update_hover]
## during idle mouse motion; read by [GoBuildGizmo._draw_transform_handles] via
## [method Object.get] to select the hover highlight materials for that handle.
var _hovered_handle_id: int = -1

var _editor_plugin: EditorPlugin = null

## Deferred-gizmo-redraw state — coalesces multiple per-motion-event requests
## into a single [method Node3D.update_gizmos] call per rendered frame.
var _gizmo_redraw_pending_node: GoBuildMeshInstance = null
var _gizmo_redraw_scheduled: bool = false

func setup(plugin: EditorPlugin) -> void:
	_editor_plugin      = plugin
	# Unselected elements are drawn with no_depth_test so they are always visible
	# on top of the mesh surface.  Without this the vertex cubes and edge lines
	# are z-fighting with (or occluded by) the opaque mesh geometry — the vertex
	# positions are exactly ON the surface, so depth-testing makes them invisible.
	mat_edge_normal     = _line_mat_nodepth(Color(0.05, 0.05, 0.05, 1.0))   # near-black
	mat_edge_context    = _line_mat_nodepth(Color(0.2, 0.2, 0.2, 1.0))    # dark grey: context edges
	mat_edge_boundary   = _line_mat_nodepth(COLOR_EDGE_BOUNDARY)
	mat_edge_unjoined   = _line_mat_nodepth(COLOR_EDGE_UNJOINED)
	# Vertex handles are now solid filled cubes — use _cone_mat (solid, no_depth_test,
	# double-sided) instead of _line_mat_nodepth.  Near-black for unselected, orange for selected.
	mat_vertex_normal   = _cone_mat(Color(0.05, 0.05, 0.05, 1.0))
	mat_vertex_selected = _cone_mat(COLOR_SELECTED)
	mat_face_normal     = _point_mat(COLOR_FACE_HINT)
	mat_face_selected   = _point_mat(COLOR_SELECTED)
	mat_face_fill       = _face_fill_mat()
	_setup_handles()
	create_handle_material("resize")
	mat_resize_handle = get_material("resize")
	# Selected-edge ribbon material — solid orange, same as vertex/face selected colour.
	# Used for flat quad ribbons that give selected edges a visually thicker appearance.
	mat_edge_selected_ribbon = _cone_mat(COLOR_SELECTED)
	# Normal visualiser materials — bright, always on top.
	mat_normal_face   = _line_mat_nodepth(Color(0.2, 0.85, 1.0, 1.0))   # cyan
	mat_normal_vertex = _line_mat_nodepth(Color(0.5, 0.5, 1.0, 1.0))     # lavender
	# Depth-tested material variants — used for unselected elements when xray_mode
	# is off.  Brighter than the no_depth_test versions so they remain visible
	# against the mesh surface even with depth testing.  Occluded elements
	# (behind the surface) are hidden by depth, and picking also culls them.
	mat_edge_normal_depth   = _line_mat_depth(Color(0.05, 0.05, 0.05, 1.0))
	mat_edge_context_depth  = _line_mat_depth(Color(0.2, 0.2, 0.2, 1.0))
	mat_edge_boundary_depth = _line_mat_depth(COLOR_EDGE_BOUNDARY)
	mat_edge_unjoined_depth = _line_mat_depth(COLOR_EDGE_UNJOINED)
	mat_vertex_normal_depth = _cone_mat_depth(Color(0.05, 0.05, 0.05, 1.0))
	mat_vertex_colored      = _cone_mat_vertex_color()
	mat_vertex_colored_depth = _cone_mat_vertex_color_depth()


func _setup_handles() -> void:
	handle_meshes = GoBuildHandles.build_meshes()
	pivot_mesh = GoBuildHandles.build_pivot_mesh()
	mat_pivot = _handle_mat(Color(1.0, 0.85, 0.2))
	var colors: Array[Color] = [COLOR_AXIS_X, COLOR_AXIS_Y, COLOR_AXIS_Z]
	for i: int in 3:
		var color: Color = colors[i]
		for offset: int in [AXIS_HANDLE_OFFSET, ROT_HANDLE_OFFSET, SCALE_HANDLE_OFFSET]:
			mats_handle[offset + i] = _handle_mat(color)
		# XY, YZ and XZ have the colour of the axis that they do not move along.
		color = colors[(i + 2) % 3]
		mats_handle[PLANE_HANDLE_OFFSET + i] = _handle_mat(Color(color, 0.4))
	for id: int in [VIEW_PLANE_HANDLE_ID, UNIFORM_SCALE_HANDLE_ID]:
		mats_handle[id] = _handle_mat(Color(0.9, 0.9, 0.9, 0.4), true)
	for id: int in mats_handle:
		mats_handle_hover[id] = _handle_mat(Color.WHITE, id >= VIEW_PLANE_HANDLE_ID)
		mats_handle_hover[id].render_priority = 4


func _get_gizmo_name() -> String:
	return "GoBuild"


func _get_name() -> String:
	return "GoBuildMeshInstance"


func _get_priority() -> int:
	return 1


func _has_gizmo(for_node_3d: Node3D) -> bool:
	# Path-based check: comparing resource_path strings is hot-reload-safe.
	# After a script reload the cached preload constant and the node's attached
	# script are logically the same file but different GDScript object instances,
	# so identity comparison (== or `is`) silently returns false.
	var s: Script = for_node_3d.get_script()
	var result: bool = s != null \
			and s.resource_path == _MESH_INSTANCE_SCRIPT_PATH
	if s != null and "go_build" in s.resource_path.to_lower():
		GoBuildDebug.log("[GoBuild] GIZMO_PLUGIN._has_gizmo  node=%s  script=%s  result=%s" \
				% [for_node_3d.name, s.resource_path, str(result)])
	elif "GoBuild" in for_node_3d.name:
		GoBuildDebug.log("[GoBuild] GIZMO_PLUGIN._has_gizmo  node=%s  script_null=%s  result=%s" \
				% [for_node_3d.name, str(s == null), str(result)])
	return result


func _create_gizmo(for_node_3d: Node3D) -> EditorNode3DGizmo:
	var s: Script = for_node_3d.get_script()
	var is_match: bool = s != null \
			and s.resource_path == _MESH_INSTANCE_SCRIPT_PATH
	if not is_match:
		return null
	if has_our_gizmo(for_node_3d):
		GoBuildDebug.log(
				"[GoBuild] GIZMO._create_gizmo SKIP (manual gizmo already attached) node=%s" \
				% for_node_3d.name)
		return null
	GoBuildDebug.log("[GoBuild] GIZMO_PLUGIN._create_gizmo  node=%s  CREATING" % for_node_3d.name)
	return _GIZMO_SCRIPT.new()


## Return [code]true[/code] if [param for_node_3d] already has a [GoBuildGizmo]
## in its gizmo list — used to prevent duplicate gizmos when the manual
## [method Node3D.add_gizmo] path and the engine-managed creation path race.
func has_our_gizmo(for_node_3d: Node3D) -> bool:
	for g: Node3DGizmo in for_node_3d.get_gizmos():
		var s: Script = g.get_script()
		if s != null and s.resource_path == _GIZMO_SCRIPT_PATH:
			return true
	return false


func request_redraw() -> void:
	if _editor_plugin:
		_editor_plugin.update_overlays()


# ---------------------------------------------------------------------------
# Axis handle name (shown in the Godot handle tooltip)
# ---------------------------------------------------------------------------

func _get_handle_name(
		_gizmo: EditorNode3DGizmo,
		handle_id: int,
		_secondary: bool,
) -> String:
	if handle_id >= VIEW_PLANE_HANDLE_ID:
		return "Move (View Plane)" if handle_id == VIEW_PLANE_HANDLE_ID else ""
	var idx: int
	if handle_id >= PLANE_HANDLE_OFFSET:
		idx = handle_id - PLANE_HANDLE_OFFSET
		const PLANE_NAMES = ["Move XY", "Move YZ", "Move XZ"]
		return PLANE_NAMES[idx] if idx < 3 else ""
	if handle_id >= SCALE_HANDLE_OFFSET:
		idx = handle_id - SCALE_HANDLE_OFFSET
		const SCALE_NAMES = ["Scale X", "Scale Y", "Scale Z"]
		return SCALE_NAMES[idx] if idx < 3 else ""
	if handle_id >= ROT_HANDLE_OFFSET:
		idx = handle_id - ROT_HANDLE_OFFSET
		const ROT_NAMES = ["Rotate X", "Rotate Y", "Rotate Z"]
		return ROT_NAMES[idx] if idx < 3 else ""
	idx = handle_id - AXIS_HANDLE_OFFSET
	if idx >= 0 and idx < 3:
		const MOVE_NAMES = ["Move X", "Move Y", "Move Z"]
		return MOVE_NAMES[idx]
	return ""


# ---------------------------------------------------------------------------
# Drag: capture initial state
# ---------------------------------------------------------------------------

## Schedule a deferred gizmo redraw for [param node], coalescing multiple
## per-motion-event requests into a single [method Node3D.update_gizmos] call
## per rendered frame.
func schedule_gizmo_redraw(node: GoBuildMeshInstance) -> void:
	_gizmo_redraw_pending_node = node
	if not _gizmo_redraw_scheduled:
		_gizmo_redraw_scheduled = true
		call_deferred("_flush_pending_gizmo_redraw")


func _flush_pending_gizmo_redraw() -> void:
	_gizmo_redraw_scheduled = false
	if _gizmo_redraw_pending_node != null and is_instance_valid(_gizmo_redraw_pending_node):
		_gizmo_redraw_pending_node.update_gizmos()
	_gizmo_redraw_pending_node = null


## Compatibility passthrough for tests and legacy callers.
## The implementation lives in [GoBuildTransformHelpers].
func _get_affected_vertex_indices(node: GoBuildMeshInstance) -> Array[int]:
	return GoBuildTransformHelpers.get_affected_vertex_indices(node)


## Compatibility passthrough for tests and legacy callers.
## The implementation lives in [GoBuildTransformHelpers].
func _get_local_axis(axis_idx: int) -> Vector3:
	return GoBuildTransformHelpers.get_local_axis(axis_idx)


## Compatibility passthrough for tests and legacy callers.
static func _ray_plane_intersect(
		ray_origin: Vector3,
		ray_dir: Vector3,
		plane_origin: Vector3,
		plane_normal: Vector3,
) -> Vector3:
	return GoBuildTransformHelpers.ray_plane_intersect(
		ray_origin, ray_dir, plane_origin, plane_normal)


## Compatibility passthrough for tests and legacy callers.
## Mirrors [method GoBuildTransformHelpers.get_snap_step] default behavior.
static func _get_snap_step() -> float:
	return GoBuildTransformHelpers.get_snap_step()


# ---------------------------------------------------------------------------
# Camera / scale helpers
# ---------------------------------------------------------------------------

## Return the [Camera3D] of the 3D editor viewport that was used last.
## Returns [code]null[/code] during plugin load or if the viewport is unavailable.
func get_editor_camera() -> Camera3D:
	if _editor_plugin != null:
		return _editor_plugin.call("view_camera")
	var vp: SubViewport = EditorInterface.get_editor_viewport_3d(0)
	if vp == null:
		return null
	return vp.get_camera_3d()


## How far dragging a value should go in world space, by how far away the selection of
## [param node] is.  Works from inside a room too, where that may be behind the camera.
func compute_drag_scale(node: GoBuildMeshInstance) -> float:
	var camera: Camera3D = get_editor_camera()
	var at: Vector3 = node.global_transform * get_selection_local_centroid(node)
	if camera == null or camera.projection != Camera3D.PROJECTION_PERSPECTIVE:
		return GoBuildHandles.scale_at(camera, at)
	return maxf(GoBuildHandles.factor(camera) * camera.global_position.distance_to(at), 0.01)


## Where the transform handles of [param node] are, in mesh space, or
## [code]Vector3.ZERO[/code] when nothing is selected.
func get_selection_local_centroid(node: GoBuildMeshInstance) -> Vector3:
	var center: Vector3 = GoBuildTransformHelpers.selection_center(node)
	return center if center.is_finite() else Vector3.ZERO


## Create a material for a transform handle: on top of everything, and with the same size on
## screen in every view.  See [GoBuildHandles].
func _handle_mat(color: Color, faces_camera: bool = false) -> StandardMaterial3D:
	var mat: StandardMaterial3D = _cone_mat(color)
	mat.fixed_size = true
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.render_priority = 3
	if faces_camera:
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
	return mat


## Create an unshaded billboard point material rendered on top of geometry.
func _point_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode    = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color    = color
	mat.no_depth_test   = true
	mat.render_priority = 2
	return mat

## Create an unshaded line material that ignores depth — always drawn on top.
## Used for selected-element highlights so they are never hidden by geometry.
## Double-sided (CULL_DISABLED) because it may be used for ribbon quads that
## need to be visible from both sides.
func _line_mat_nodepth(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode    = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color    = color
	mat.cull_mode       = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test   = true
	mat.render_priority = 3
	return mat


## Create a semi-transparent filled surface material for face selection overlays.
## Uses the same hue as [constant COLOR_SELECTED] at 30 % opacity, rendered
## double-sided.  Faces in front hide it, or the layers of both sides of a mesh would mix.
func _face_fill_mat() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode    = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color    = Color(COLOR_SELECTED.r, COLOR_SELECTED.g, COLOR_SELECTED.b, 0.3)
	mat.transparency    = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode       = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 2
	return mat


## Depth-tested line material — same as [method _line_mat_nodepth] but with
## depth test enabled so unselected edges are occluded by the mesh surface.
## Double-sided (CULL_DISABLED) because it may be used for ribbon quads that
## need to be visible from both sides.
func _line_mat_depth(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode    = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color    = color
	mat.cull_mode       = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 0
	return mat


## Depth-tested solid material — same as [method _cone_mat] but with depth test
## enabled so unselected vertex cubes are occluded by the mesh surface.
func _cone_mat_depth(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode    = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color    = color
	mat.cull_mode       = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 0
	return mat


## Create an unshaded solid-cone material.
## Double-sided (CULL_DISABLED) so the cone is visible regardless of viewing angle.
## Drawn on top of geometry (no_depth_test) at the same priority as handle dots.
func _cone_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode    = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color    = color
	mat.cull_mode       = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test   = true
	mat.render_priority = 2
	return mat


func _cone_mat_vertex_color() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode           = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color           = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode              = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test          = true
	mat.render_priority        = 2
	return mat


func _cone_mat_vertex_color_depth() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode           = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color           = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode              = BaseMaterial3D.CULL_DISABLED
	mat.render_priority        = 0
	return mat

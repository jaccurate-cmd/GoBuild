@tool
class_name GoBuildDragOperation
extends RefCounted

## Data object describing a single interactive drag/parameter operation.
##
## Created by whatever code initiates the interaction (panel button, context menu,
## gizmo handle press) and handed to [GoBuildDragController] which owns the
## lifecycle: begin → update → commit/cancel.
##
## The controller reads the strategy, apply function, and configuration from this
## object; it never mutates it except for [member param] which is updated each frame.

enum DeltaMode {
	AXIS_PROJECT,
	PLANE_PROJECT,
	VIEWPORT_PLANE_PROJECT,
	ROTATE,
	SCALE_AXIS,
	SCALE_UNIFORM,
	INSET,
	PARAM_RADIAL,
	PARAM_LINEAR,
}

enum SnapMode { WORLD_GRID, DELTA_GRID }

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _TRANSFORM_HELPERS_SCRIPT := preload(
		"res://addons/go_build/core/go_build_transform_helpers.gd")
const _PARTNER_SCRIPT := preload("res://addons/go_build/core/go_build_drag_partner.gd")
const _PARAM_PREVIEW_SCRIPT := preload("res://addons/go_build/core/go_build_param_preview.gd")
const _PREVIEW_PARTNER_SCRIPT := preload(
		"res://addons/go_build/core/go_build_preview_partner.gd")

# Handle-ID range constants — must stay in sync with GoBuildGizmoPlugin.
const AXIS_HANDLE_OFFSET: int = 1_000_000
const ROT_HANDLE_OFFSET: int = 2_000_000
const SCALE_HANDLE_OFFSET: int = 3_000_000
const PLANE_HANDLE_OFFSET: int = 4_000_000
const VIEW_PLANE_HANDLE_ID: int = 5_000_000
const UNIFORM_SCALE_HANDLE_ID: int = 6_000_000

var node: GoBuildMeshInstance = null

## What changes along on other meshes.
var partners: Array[GoBuildDragPartner] = []
var snapshot: Dictionary = {}
var apply_fn: Callable = Callable()

## See [member GoBuildParamPreview.finish_fn].
var finish_fn: Callable = Callable()

## See [member GoBuildParamPreview.commit_fn].
var commit_fn: Callable = Callable()

var action_name: String = ""
var overlay_label: String = "Value"

var delta_mode: DeltaMode = DeltaMode.PARAM_RADIAL

var param: float = 0.0
var param_start: float = 0.0
var param_min: float = 0.0
var param_max: float = INF

var units_per_pixel: float = 0.005
var scale_by_gizmo: bool = true

## Whether the drag snaps.  Ctrl does the opposite while it is held.
var snap_to_grid: bool = false
var snap_step: float = 1.0
var snap_mode: SnapMode = SnapMode.WORLD_GRID
var snap_to_start: bool = false
var snap_threshold: float = 0.04
## World directions that a move is snapped along.
var snap_directions: Array[Vector3] = []
## The lowest corner of what is moved, in world space.  Moves are snapped so that it ends on
## the grid: the middle would put the corners of things of an odd size between grid lines.
var snap_start: Vector3 = Vector3.ZERO

var screen_direction: Vector2 = Vector2(1.0, 0.0)

var axis_index: int = 0
var plane_index: int = 0
var rotation_axis: Vector3 = Vector3.UP
var world_axis: Vector3 = Vector3.ZERO

## Transform coordinate space used for this drag (0 = LOCAL, 1 = WORLD).
## Set by [method create_for_gizmo_handle] from the gizmo plugin's
## [member GoBuildGizmoPlugin.transform_space].
var transform_space: int = 0

var preview_mode: bool = false
var vertex_update_mode: bool = false

var vertex_indices: Array[int] = []
var initial_vertex_positions: Dictionary = {}

var drag_centroid: Vector3 = Vector3.ZERO

## Whether faces keep their textures; see [TextureLock].
var locks_textures: bool = false

## Whether only the pivot is dragged, and the mesh stays as it is.
var moves_only_pivot: bool = false
## [member SelectionManager.pivot] before the drag, to go back to.
var pivot_before: Vector3 = Vector3.INF

## Optional callback invoked after a successful commit (LMB accept).
## Signature: [code]() -> void[/code].
## Used to update the selection (e.g. select the new edges after extrude).
var post_commit_fn: Callable = Callable()

var handle_id: int = -1

## How far what is scaled reaches from the centroid in world space at drag start, along
## [member world_axis] if it is scaled along one.
var scale_reach: float = 1.0

## Moves can snap to the vertices of these.
var snap_meshes: Array[GoBuildMeshInstance] = []

## Where the handle was pressed, in the viewport.
var press_position: Vector2 = Vector2.INF

## Whether Shift chose this operation.  It does not slow the drag until it is pressed again.
var is_shift_taken: bool = false

## Those of [method take_previews].  Kept here because callables do not keep their object.
var _previews: Array[GoBuildParamPreview] = []

var _gizmo_cumulative_translate: Vector3 = Vector3.ZERO
var _gizmo_cumulative_angle: float = 0.0
var _gizmo_cumulative_scale: float = 1.0


## Let one parameter drive [param previews], of which each is for another mesh.  This operation
## is about the first; the others are [member partners].
func take_previews(previews: Array[GoBuildParamPreview]) -> void:
	_previews = previews
	var first: GoBuildParamPreview = previews[0]
	node = first.node
	snapshot = node.begin_edit()
	action_name = first.action_name
	apply_fn = first.apply
	finish_fn = first.finish
	commit_fn = first.commit_fn
	param_min = first.param_min
	param_max = first.param_max
	for preview: GoBuildParamPreview in previews.slice(1):
		preview.turn_like(first)
		partners.append(GoBuildPreviewPartner.new(preview))
		param_min = minf(param_min, preview.param_min)
		param_max = maxf(param_max, preview.param_max)
	post_commit_fn = func() -> void:
		for preview: GoBuildParamPreview in previews:
			if preview.post_commit_fn.is_valid():
				preview.post_commit_fn.call()


## Return a default undo/redo action name for [param handle_id].
static func action_name_for_handle(handle_id: int) -> String:
	if handle_id >= UNIFORM_SCALE_HANDLE_ID:
		return "Scale Elements (Uniform)"
	if handle_id >= SCALE_HANDLE_OFFSET and handle_id < PLANE_HANDLE_OFFSET:
		return "Scale Elements"
	if handle_id >= ROT_HANDLE_OFFSET and handle_id < SCALE_HANDLE_OFFSET:
		return "Rotate Elements"
	return "Move Elements"


## Factory: create a [GoBuildDragOperation] for a gizmo handle drag.
##
## Populates delta_mode, world_axis, axis_index, snap_step and all other fields from the
## given handle ID and drag state.
## [param initial_verts] maps vertex indices to their local-space positions at
## drag start.  [param snapshot] is the full mesh snapshot for undo/redo.
## [param action_name_override] overrides the auto-generated action name.
## [param snap_step_default] is the default snap step (from editor settings).
## [param snap_step_rotate] is the snap step for rotate handles.
## [param snap_step_scale] is the snap step for scale handles.
## [param snap_mode] determines whether translate snap is world-grid (absolute)
## or delta-grid (incremental). See [enum SnapMode].
## [param vertex_update_mode] enables the fast vertex-only bake path.
## [param preview_mode] enables bake_preview instead of full bake during drag.
## [param transform_space] selects LOCAL (object-aligned) or WORLD (global axes)
## orientation for the drag.  When WORLD, axes use identity basis.
## [param moved_partners] is for [member partners].
static func create_for_gizmo_handle(
		node: GoBuildMeshInstance,
		handle_id: int,
		initial_verts: Dictionary,
		snapshot: Dictionary,
		action_name_override: String,
		snap_step_default: float,
		snap_step_rotate: float,
		snap_step_scale: float,
		snap_mode: SnapMode,
		vertex_update_mode: bool,
		preview_mode: bool,
		transform_space: int = 0,
		moved_partners: Array[GoBuildDragPartner] = [],
) -> GoBuildDragOperation:
	if node == null or (initial_verts.is_empty() and moved_partners.is_empty()):
		return null
	var op := GoBuildDragOperation.new()
	op.node = node
	op.partners = moved_partners
	op.snapshot = snapshot
	op.handle_id = handle_id
	op.initial_vertex_positions = initial_verts.duplicate()
	op.action_name = action_name_override
	op.vertex_update_mode = vertex_update_mode
	op.preview_mode = preview_mode
	op.snap_step = snap_step_default
	op.snap_mode = snap_mode
	op.transform_space = transform_space

	var local_axes: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var use_basis: Basis = node.global_transform.basis
	if transform_space == 1:  # TransformSpace.WORLD
		use_basis = Basis()
	if handle_id >= UNIFORM_SCALE_HANDLE_ID:
		op.delta_mode = DeltaMode.SCALE_UNIFORM
		op.snap_step = snap_step_scale
	elif handle_id >= VIEW_PLANE_HANDLE_ID:
		op.delta_mode = DeltaMode.VIEWPORT_PLANE_PROJECT
		op.snap_directions = local_axes
	elif handle_id >= PLANE_HANDLE_OFFSET:
		var plane_idx: int = handle_id - PLANE_HANDLE_OFFSET
		op.delta_mode = DeltaMode.PLANE_PROJECT
		op.plane_index = plane_idx
		var in_plane: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 2), Vector2i(0, 2)]
		op.snap_directions = [
			(use_basis * local_axes[in_plane[plane_idx].x]).normalized(),
			(use_basis * local_axes[in_plane[plane_idx].y]).normalized(),
		]
		# Not the third axis, which can be at another angle under a stretched parent.
		op.world_axis = op.snap_directions[0].cross(op.snap_directions[1]).normalized()
	elif handle_id >= SCALE_HANDLE_OFFSET:
		var axis_idx: int = handle_id - SCALE_HANDLE_OFFSET
		op.delta_mode = DeltaMode.SCALE_AXIS
		op.world_axis = (use_basis * local_axes[axis_idx]).normalized()
		op.axis_index = axis_idx
		op.snap_step = snap_step_scale
	elif handle_id >= ROT_HANDLE_OFFSET:
		var axis_idx: int = handle_id - ROT_HANDLE_OFFSET
		op.delta_mode = DeltaMode.ROTATE
		var local_axis: Vector3 = local_axes[axis_idx]
		op.world_axis = (use_basis * local_axis).normalized()
		op.axis_index = axis_idx
		op.snap_step = snap_step_rotate
	else:
		var axis_idx: int = handle_id - AXIS_HANDLE_OFFSET
		op.delta_mode = DeltaMode.AXIS_PROJECT
		op.world_axis = (use_basis * local_axes[axis_idx]).normalized()
		op.snap_directions = [op.world_axis]
		op.axis_index = axis_idx

	op.pivot_before = node.selection.pivot
	op.drag_centroid = op.pivot_before if node.selection.has_pivot() \
			else GoBuildTransformHelpers.selection_center(node) if not moved_partners.is_empty() \
			else _compute_centroid_from_verts(initial_verts)
	op.snap_start = Vector3.INF
	for vertex: Vector3 in initial_verts.values():
		op.snap_start = op.snap_start.min(node.global_transform * vertex)
	for partner: GoBuildDragPartner in moved_partners:
		for start: Vector3 in partner.starts():
			op.snap_start = op.snap_start.min(start)
	return op


static func _compute_centroid_from_verts(verts: Dictionary) -> Vector3:
	if verts.is_empty():
		return Vector3.ZERO
	var sum: Vector3 = Vector3.ZERO
	for idx: int in verts:
		sum += verts[idx]
	return sum / verts.size()

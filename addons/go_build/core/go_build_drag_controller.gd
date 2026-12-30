## Unified drag / operation controller for GoBuild.
##
## Owns the full begin → update → commit/cancel lifecycle for both gizmo-handle
## drags and param-preview operations.  Replaces the duplicated logic that was
## spread across [SelectionInputController].
##
## Each interaction creates a [GoBuildDragOperation] and passes it to [method begin].
## The controller drives the [GoBuildMouseTracker], selects the correct
## [GoBuildDeltaStrategy] function, applies the result, manages deferred baking,
## and wires undo/redo on commit.
##
## This controller is intentionally a [RefCounted] — it has no scene-tree
## dependency and can be unit-tested without a running editor.
@tool
class_name GoBuildDragController
extends RefCounted

## A drag ended that moved something by [param move] in world space.
signal moved(move: Vector3)

# Self-preloads (dependency order).
const _DRAG_OP_SCRIPT     := preload("res://addons/go_build/core/go_build_drag_operation.gd")
const _PARTNER_SCRIPT     := preload("res://addons/go_build/core/go_build_drag_partner.gd")
const _DELTA_STRAT_SCRIPT := preload("res://addons/go_build/core/go_build_delta_strategy.gd")
const _MOUSE_TRACKER_SCRIPT := preload("res://addons/go_build/core/go_build_mouse_tracker.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _TRANSFORM_HELPERS_SCRIPT := preload(
		"res://addons/go_build/core/go_build_transform_helpers.gd")
const _VERTEX_SNAP_SCRIPT := preload("res://addons/go_build/core/go_build_vertex_snap.gd")
const _HANDLES_SCRIPT := preload("res://addons/go_build/core/go_build_handles.gd")
const _TEXTURE_LOCK_SCRIPT := preload("res://addons/go_build/uv/texture_lock.gd")

## Precision multiplier applied when Shift is held during a drag.
const _PRECISION_MULTIPLIER_VAL: float = 0.1

var _op: GoBuildDragOperation = null
var _tracker: GoBuildMouseTracker = GoBuildMouseTracker.new()

var _active: bool = false

## When true, the controller only drives overlay display — the SIC or legacy
## handler owns mesh mutation, deferred bakes, and undo wiring.  The controller
## must NOT restore snapshots, call apply_fn, or schedule bakes.
var _overlay_only: bool = false

var _apply_scheduled: bool = false
var _apply_node: GoBuildMeshInstance = null
var _apply_target_param: float = 0.0
## The parameter that the mesh was last made with.  With snapping, most mouse movements do not
## change it, and then there is nothing to do.
var _shown_param: float = NAN
var _apply_target_vec: Vector3 = Vector3.ZERO

var _cached_camera: Camera3D = null

## Raw cumulative deltas — always accumulate, never snap.  These are the source
## of truth for the total displacement since drag start.
var _raw_translate: Vector3 = Vector3.ZERO
var _raw_angle: float = 0.0
var _raw_scale: float = 1.0
var _raw_inset: float = 0.0

## From the centroid to where the handle was grabbed, in world space, or [constant
## Vector3.INF] before the first motion.  That point stays under the mouse.
var _grab: Vector3 = Vector3.INF

## Where the mouse would be in the viewport.  It is captured and hidden during a drag.
var _mouse: Vector2 = Vector2.INF

## The vertex that the move snaps to while Alt is held, in world space, or
## [constant Vector3.INF].
var _vertex_target: Vector3 = Vector3.INF
## What the dragged mesh hides from vertex snap, once that is used.
var _moved_cover: GoBuildVertexSnap.MovedCover = null

## Holds the textures of the dragged faces, if they are locked.
var _texture_lock: TextureLock = null

var _overlay_anchor: Vector2 = Vector2.ZERO
var _overlay_vp_size: Vector2 = Vector2.ZERO

var _editor_plugin: EditorPlugin = null


func setup(editor_plugin: EditorPlugin) -> void:
	_editor_plugin = editor_plugin


func begin(op: GoBuildDragOperation, overlay_only: bool = false) -> void:
	_op = op
	_active = true
	_overlay_only = overlay_only
	_apply_scheduled = false
	_apply_node = null
	_apply_target_param = 0.0
	_shown_param = NAN
	_apply_target_vec = Vector3.ZERO
	_cached_camera = null
	_raw_translate = Vector3.ZERO
	_raw_angle = 0.0
	_raw_scale = 1.0
	_raw_inset = 0.0
	_grab = Vector3.INF
	_mouse = op.press_position
	_vertex_target = Vector3.INF
	_moved_cover = null

	_compute_scale_reach(op)

	if _is_gizmo_mode():
		if op.node != null and is_instance_valid(op.node) and not op.moves_only_pivot:
			op.node.begin_preview()
			op.preview_mode = true
			if op.locks_textures:
				var moving: Array[int] = []
				moving.assign(op.initial_vertex_positions.keys())
				_texture_lock = TextureLock.new(op.node.go_build_mesh, moving)
			for partner: GoBuildDragPartner in op.partners:
				partner.begin(op.locks_textures)

	var radial: bool = op.delta_mode == GoBuildDragOperation.DeltaMode.PARAM_RADIAL \
			or op.delta_mode == GoBuildDragOperation.DeltaMode.INSET
	_tracker.begin(
			Vector2.ZERO,
			Vector2(1280, 720),
			radial,
			op.screen_direction,
			op.units_per_pixel)

	_capture_viewport_info()


func begin_with_initial_apply(op: GoBuildDragOperation) -> void:
	begin(op)
	if op.node != null and is_instance_valid(op.node):
		if op.apply_fn.is_valid():
			op.apply_fn.call(op.param_start)
		op.param = op.param_start
		_shown_param = op.param
		if op.preview_mode:
			op.node.begin_preview()
			op.node.bake_preview()
		else:
			op.node.bake()
		op.node.update_gizmos()
	for partner: GoBuildDragPartner in op.partners:
		partner.begin(false)
		partner.apply_param(op.param_start)
		partner.show()


func update(
		camera: Camera3D,
		pixel_offset: Vector2,
		shift_pressed: bool,
		ctrl_pressed: bool,
) -> void:
	if not _active or _op == null:
		return
	_cached_camera = camera

	if _is_gizmo_mode():
		_update_gizmo_drag(camera, pixel_offset, shift_pressed, ctrl_pressed)
	else:
		_update_param_drag(ctrl_pressed)


func handle_motion_event(mm: InputEventMouseMotion) -> void:
	if not _active or _op == null:
		return
	if not _tracker.is_active():
		return
	_tracker.reset_filter()
	_tracker.feed(mm)
	if _is_gizmo_mode():
		var frame_delta: Vector2 = mm.relative
		var shift_pressed: bool = mm.shift_pressed
		var ctrl_pressed: bool = mm.ctrl_pressed
		if _cached_camera != null:
			_update_gizmo_drag(_cached_camera, frame_delta, shift_pressed, ctrl_pressed)
		if _editor_plugin != null:
			_editor_plugin.update_overlays()
	else:
		_update_param_drag(mm.ctrl_pressed)
		if _editor_plugin != null:
			_editor_plugin.update_overlays()


## Feed a raw pixel delta for non-CAPTURED gizmo drags.
## Uses the tracker for overlay display but takes per-frame delta directly.
func handle_motion_raw(
		frame_delta: Vector2,
		shift_pressed: bool,
		ctrl_pressed: bool,
		camera: Camera3D,
) -> void:
	if not _active or _op == null:
		return
	# With the mouse captured, the rest of the motion arrives without a camera.
	_cached_camera = camera
	if _is_gizmo_mode():
		_update_gizmo_drag(camera, frame_delta, shift_pressed, ctrl_pressed)
	else:
		_update_param_drag(ctrl_pressed)


func commit() -> void:
	if not _active or _op == null:
		return
	var op: GoBuildDragOperation = _op

	if _overlay_only:
		_clear_deferred_state()
		_end()
		return

	if op.commit_fn.is_valid():
		cancel()
		op.commit_fn.call(op.param)
		return

	if op.moves_only_pivot and is_instance_valid(op.node):
		op.node.selection.place_pivot(op.node.selection.pivot)
	elif op.node != null and is_instance_valid(op.node):
		GoBuildDebug.log("[DC] commit: action=%s param=%.4f" % [op.action_name, op.param])
		if not _is_gizmo_mode():
			_flush_param_apply_sync(op.node, op.param)
			if op.finish_fn.is_valid():
				op.finish_fn.call(op.param)
		else:
			GoBuildDebug.log("[GoBuild] DC.commit  gizmo mode  preview=%s" % op.preview_mode)
			_flush_gizmo_apply_sync(op.node)
			if _texture_lock != null:
				_texture_lock.release()

		if op.preview_mode:
			op.node.end_preview()
		if op.node.auto_uv_mode != GoBuildFace.UvMode.NONE:
			op.node._apply_auto_uv()
		op.node.go_build_mesh.rebuild_coincident_groups()
		op.node.bake()
		for partner: GoBuildDragPartner in op.partners:
			partner.finish()

		GoBuildDebug.log("[DC] commit: mesh after bake: verts=%d faces=%d edges=%d" \
				% [op.node.go_build_mesh.vertices.size(),
					op.node.go_build_mesh.faces.size(),
					op.node.go_build_mesh.edges.size()])

		var after_snapshot: Dictionary = op.node.go_build_mesh.take_snapshot()
		op.node.update_gizmos()

		if _editor_plugin != null:
			var ur: EditorUndoRedoManager = _editor_plugin.get_undo_redo()
			ur.create_action(op.action_name)
			ur.add_do_method(op.node, "restore_and_bake", after_snapshot)
			ur.add_undo_method(op.node, "restore_and_bake", op.snapshot)
			for partner: GoBuildDragPartner in op.partners:
				partner.add_undo(ur)
			ur.commit_action(false)
		if not op._gizmo_cumulative_translate.is_zero_approx():
			moved.emit(op.node.global_basis * op._gizmo_cumulative_translate)

	_clear_deferred_state()
	_end()
	# Only now, because it can switch the mode, and that cancels what is still active.
	if is_instance_valid(op.node) and op.post_commit_fn.is_valid():
		op.post_commit_fn.call()


func cancel() -> void:
	if not _active or _op == null:
		return
	var op: GoBuildDragOperation = _op

	GoBuildDebug.log("[GoBuild] DC.cancel  overlay=%s  preview=%s" % [
			_overlay_only, op.preview_mode])
	if not _overlay_only:
		if op.node != null and is_instance_valid(op.node):
			if op.preview_mode:
				op.node.end_preview()
			if _is_gizmo_mode():
				op.node.selection.pivot = op.pivot_before
			if op.moves_only_pivot:
				op.node.update_gizmos()
			else:
				op.node.restore_and_bake(op.snapshot)
		for partner: GoBuildDragPartner in op.partners:
			partner.cancel()

	_clear_deferred_state()
	_end()


func is_active() -> bool:
	return _active


func is_overlay_only() -> bool:
	return _overlay_only


## Where to show the grid during a move, as a point and the normal of the plane.  Empty if
## what is dragged does not end on lines of the grid.
func grid_spot(view: Vector3) -> Array[Vector3]:
	if _op == null or _op.snap_directions.is_empty() or _vertex_target.is_finite() \
			or _op.snap_mode != GoBuildDragOperation.SnapMode.WORLD_GRID \
			or not _op.snap_directions.all(GoBuildTransformHelpers.is_along_grid):
		return []
	var at: Vector3 = _op.snap_start + _op.node.global_transform.basis * _raw_translate
	match _op.snap_directions.size():
		1:
			return [at, GoBuildTransformHelpers.facing_axis(view, _op.snap_directions[0])]
		2:
			return [at, _op.snap_directions[0].cross(_op.snap_directions[1])]
	return [at, GoBuildTransformHelpers.facing_axis(view)]


func get_cached_camera() -> Camera3D:
	if _cached_camera == null and Engine.is_editor_hint():
		var sv: SubViewport = EditorInterface.get_editor_viewport_3d(0)
		if sv != null:
			_cached_camera = sv.get_camera_3d()
	return _cached_camera


func get_operation() -> GoBuildDragOperation:
	return _op


func get_overlay_data() -> Dictionary:
	if not _active or _op == null:
		return {}
	var data: Dictionary = {}
	data["anchor"] = _overlay_anchor
	data["vp_size"] = _overlay_vp_size
	data["indicator_pos"] = _tracker.get_indicator_pos()
	data["virtual_pos"] = _tracker.get_virtual_pos()
	data["delta"] = _tracker.get_delta()
	data["param"] = _op.param
	data["param_start"] = _op.param_start
	data["label"] = _op.overlay_label
	data["param_label"] = _get_param_label()
	if _is_gizmo_mode():
		data["is_gizmo"] = true
		data["cumulative_translate"] = _op._gizmo_cumulative_translate
		data["cumulative_angle"] = _op._gizmo_cumulative_angle
		data["cumulative_scale"] = _op._gizmo_cumulative_scale
	return data


func get_overlay_text() -> String:
	if not _active or _op == null:
		return ""
	if _is_gizmo_mode():
		return _gizmo_value_text()
	var snap_hint: String = ""
	if _op.snap_to_start:
		snap_hint = "  [near %.2f snaps]" % _op.param_start
	return "%s: %.4f%s   LMB=accept   RMB/Esc=cancel" % [
		_op.overlay_label, _op.param, snap_hint]


func get_tracker() -> GoBuildMouseTracker:
	return _tracker


func is_param_mode() -> bool:
	return _active and _op != null and not _is_gizmo_mode()


## Set the current param value from an external source (e.g. SIC driving the
## param preview).  This keeps the overlay text in sync without the controller
## computing param from its own tracker during overlay-only mode.
func set_param(value: float) -> void:
	if _op != null:
		_op.param = value


func get_param() -> float:
	return _op.param if _op != null else 0.0


## Apply the param operation again, after something else than the parameter changed.
func refresh_param() -> void:
	if _op != null and is_instance_valid(_op.node):
		_do_param_apply(_op.node, _op.param)


## Re-anchor the gizmo drag after a cursor warp.  Bakes the current cumulative
## delta into [member GoBuildDragOperation.initial_vertex_positions] so that
## the mesh state is preserved, then resets the cumulative deltas and the
## tracker so subsequent frames build from zero.
func reanchor() -> void:
	if _op == null or _op.node == null or not is_instance_valid(_op.node):
		return
	var gbm: GoBuildMesh = _op.node.go_build_mesh
	if gbm == null:
		return
	for idx: int in _op.initial_vertex_positions:
		if idx < gbm.vertices.size():
			_op.initial_vertex_positions[idx] = gbm.vertices[idx]
	_raw_translate = Vector3.ZERO
	_raw_angle = 0.0
	_raw_scale = 1.0
	_raw_inset = 0.0
	_tracker.begin(
			_overlay_anchor,
			_tracker.get_viewport_size(),
			_tracker._radial,
			_tracker._screen_direction,
			_tracker._sensitivity)


func set_viewport_info(anchor: Vector2, vp_size: Vector2) -> void:
	_overlay_anchor = anchor
	_overlay_vp_size = vp_size
	_tracker.begin(
			anchor,
			vp_size,
			_tracker._radial,
			_tracker._screen_direction,
			_tracker._sensitivity)


# ---------------------------------------------------------------------------
# Internal — mode query
# ---------------------------------------------------------------------------

func _is_gizmo_mode() -> bool:
	if _op == null:
		return false
	return _op.delta_mode == GoBuildDragOperation.DeltaMode.AXIS_PROJECT \
		or _op.delta_mode == GoBuildDragOperation.DeltaMode.PLANE_PROJECT \
		or _op.delta_mode == GoBuildDragOperation.DeltaMode.VIEWPORT_PLANE_PROJECT \
		or _op.delta_mode == GoBuildDragOperation.DeltaMode.ROTATE \
		or _op.delta_mode == GoBuildDragOperation.DeltaMode.SCALE_AXIS \
		or _op.delta_mode == GoBuildDragOperation.DeltaMode.SCALE_UNIFORM \
		or _op.delta_mode == GoBuildDragOperation.DeltaMode.INSET


# ---------------------------------------------------------------------------
# Internal — gizmo drag
# ---------------------------------------------------------------------------

func _update_gizmo_drag(
		camera: Camera3D,
		frame_delta: Vector2,
		shift_pressed: bool,
		ctrl_pressed: bool,
) -> void:
	var op: GoBuildDragOperation = _op
	var node: GoBuildMeshInstance = op.node
	if node == null or not is_instance_valid(node):
		return
	var gbm: GoBuildMesh = node.go_build_mesh
	if gbm == null:
		return

	_mouse += frame_delta
	_vertex_target = Vector3.INF
	if _is_vertex_snapping():
		var moved: Dictionary = {} if op.moves_only_pivot else op.initial_vertex_positions
		if _moved_cover == null:
			_moved_cover = GoBuildVertexSnap.MovedCover.new(node, moved)
		_vertex_target = GoBuildVertexSnap.find(
				camera, _mouse, op.snap_meshes, node, moved, _moved_cover)
	elif _moved_cover != null:
		_moved_cover.target = Vector3.INF
	op.is_shift_taken = op.is_shift_taken and shift_pressed
	var is_precise: bool = shift_pressed and not op.is_shift_taken
	var precision_mult: float = _PRECISION_MULTIPLIER_VAL if is_precise else 1.0
	var snap_enabled: bool = op.snap_to_grid != ctrl_pressed
	var snap_step: float = op.snap_step
	if not _grab.is_finite():
		_grab = _grabbed_offset(op, camera, node.global_transform * op.drag_centroid)
	var world_centroid: Vector3 = node.global_transform * (op.drag_centroid + _raw_translate)
	var node_xform: Transform3D = node.global_transform

	_apply_gizmo_strategy(op, camera, frame_delta, world_centroid, node_xform,
			precision_mult, snap_enabled, snap_step)
	if not _overlay_only:
		_schedule_gizmo_apply(node)


func _apply_gizmo_strategy(
		op: GoBuildDragOperation,
		camera: Camera3D,
		frame_delta: Vector2,
		world_centroid: Vector3,
		node_xform: Transform3D,
		precision_mult: float,
		snap_enabled: bool,
		snap_step: float,
) -> void:
	var result: GoBuildDeltaStrategy.StrategyResult = _compute_frame_result(
			op, camera, frame_delta, world_centroid, node_xform,
			precision_mult, snap_enabled, snap_step)
	if result != null:
		_apply_strategy_result(op, result)


func _compute_frame_result(
		op: GoBuildDragOperation,
		camera: Camera3D,
		frame_delta: Vector2,
		world_centroid: Vector3,
		node_xform: Transform3D,
		precision_mult: float,
		snap_enabled: bool,
		snap_step: float,
) -> GoBuildDeltaStrategy.StrategyResult:
	var world_axis: Vector3 = op.world_axis.normalized()

	# Raw accumulators always grow by the un-snapped per-frame delta.
	# Snap is applied to a copy for display/mutation — never overwriting the
	# raw total — so small deltas can cross grid boundaries over multiple frames.
	var frame_result: GoBuildDeltaStrategy.StrategyResult

	match op.delta_mode:
		GoBuildDragOperation.DeltaMode.AXIS_PROJECT:
			frame_result = GoBuildDeltaStrategy.axis_project_frame(
					frame_delta, camera, world_centroid + _grab,
					world_axis, node_xform, precision_mult)
			_raw_translate += frame_result.vec_value
			var result_val: Vector3 = _raw_translate
			if _vertex_target.is_finite():
				result_val = _move_to_vertex(node_xform, op)
			elif snap_enabled:
				result_val = _snap_translate(result_val, node_xform, op)
			var total_result := GoBuildDeltaStrategy.StrategyResult.new()
			total_result.vec_value = result_val
			return total_result

		GoBuildDragOperation.DeltaMode.PLANE_PROJECT:
			frame_result = GoBuildDeltaStrategy.plane_project_frame(
					frame_delta, camera, world_centroid + _grab,
					world_axis, node_xform, precision_mult)
			_raw_translate += frame_result.vec_value
			var result_val: Vector3 = _raw_translate
			if _vertex_target.is_finite():
				result_val = _move_to_vertex(node_xform, op)
			elif snap_enabled:
				result_val = _snap_translate(result_val, node_xform, op)
			var total_result := GoBuildDeltaStrategy.StrategyResult.new()
			total_result.vec_value = result_val
			return total_result

		GoBuildDragOperation.DeltaMode.VIEWPORT_PLANE_PROJECT:
			frame_result = GoBuildDeltaStrategy.viewport_plane_project_frame(
					frame_delta, camera, world_centroid,
					node_xform, precision_mult)
			_raw_translate += frame_result.vec_value
			var result_val: Vector3 = _raw_translate
			if _vertex_target.is_finite():
				result_val = _move_to_vertex(node_xform, op)
			elif snap_enabled:
				result_val = _snap_translate(result_val, node_xform, op)
			var total_result := GoBuildDeltaStrategy.StrategyResult.new()
			total_result.vec_value = result_val
			return total_result

		GoBuildDragOperation.DeltaMode.ROTATE:
			frame_result = GoBuildDeltaStrategy.rotate_frame(
					frame_delta, camera, world_centroid, world_axis,
					_ring_radius(camera, world_centroid, world_axis),
					precision_mult)
			_raw_angle += frame_result.float_value
			var result_val: float = _raw_angle
			if snap_enabled:
				result_val = snappedf(result_val, deg_to_rad(snap_step))
			var total_result := GoBuildDeltaStrategy.StrategyResult.new()
			total_result.float_value = result_val
			return total_result

		GoBuildDragOperation.DeltaMode.SCALE_AXIS:
			frame_result = GoBuildDeltaStrategy.scale_axis_frame(
					frame_delta, camera, world_centroid + _grab * _raw_scale,
					world_axis, op.scale_reach, precision_mult)
			_raw_scale += frame_result.float_value
			var result_val: float = _raw_scale
			if snap_enabled:
				result_val = snappedf(result_val, snap_step)
			var total_result := GoBuildDeltaStrategy.StrategyResult.new()
			total_result.float_value = result_val
			return total_result

		GoBuildDragOperation.DeltaMode.SCALE_UNIFORM:
			frame_result = GoBuildDeltaStrategy.scale_uniform_frame(
					frame_delta, camera, world_centroid,
					-camera.global_transform.basis.z,
					op.scale_reach, precision_mult)
			_raw_scale += frame_result.float_value
			var result_val: float = _raw_scale
			if snap_enabled:
				result_val = snappedf(result_val, snap_step)
			var total_result := GoBuildDeltaStrategy.StrategyResult.new()
			total_result.float_value = result_val
			return total_result

		GoBuildDragOperation.DeltaMode.INSET:
			_raw_inset = clampf(_raw_inset + frame_delta.x * op.units_per_pixel * precision_mult,
					op.param_min, op.param_max)
			var result_val: float = _raw_inset
			if snap_enabled:
				result_val = minf(snappedf(result_val, snap_step), op.param_max)
			var total_result := GoBuildDeltaStrategy.StrategyResult.new()
			total_result.float_value = result_val
			return total_result

	return null


## See [member _grab].  It is zero if it does not matter or the mouse is not over the handle.
static func _grabbed_offset(
		op: GoBuildDragOperation, camera: Camera3D, centroid: Vector3) -> Vector3:
	if not op.press_position.is_finite():
		return Vector3.ZERO
	match op.delta_mode:
		GoBuildDragOperation.DeltaMode.AXIS_PROJECT, \
		GoBuildDragOperation.DeltaMode.SCALE_AXIS:
			return op.world_axis * _TRANSFORM_HELPERS_SCRIPT.project_to_axis(
					camera, op.press_position, centroid, op.world_axis)
		GoBuildDragOperation.DeltaMode.PLANE_PROJECT, \
		GoBuildDragOperation.DeltaMode.ROTATE:
			var hit: Vector3 = _TRANSFORM_HELPERS_SCRIPT.project_to_plane(
					camera, op.press_position, centroid, op.world_axis)
			if hit.is_finite():
				return hit - centroid
	return Vector3.ZERO


## From the centroid to the point of the rotation ring that follows the mouse.
func _ring_radius(camera: Camera3D, centroid: Vector3, axis: Vector3) -> Vector3:
	var to_camera: Vector3 = camera.global_position - centroid \
			if camera.projection == Camera3D.PROJECTION_PERSPECTIVE \
			else camera.global_transform.basis.z
	var facing: float = absf(to_camera.normalized().dot(axis))
	# Around a ring seen from the front, the grabbed point can be followed all the way.
	if facing > 0.5 and not _grab.is_zero_approx():
		return _grab.rotated(axis, _raw_angle)
	# Seen from the side it would turn back at the end, so it follows the nearest point.
	var nearest: Vector3 = (to_camera - axis * to_camera.dot(axis)).normalized()
	if nearest.is_zero_approx():
		nearest = camera.global_transform.basis.x
	return nearest * GoBuildHandles.RING_RADIUS * GoBuildHandles.scale_at(camera, centroid)


## Snap a translate delta, in mesh space, to the grid.  See
## [method GoBuildTransformHelpers.snap_move].
##
## [code]WORLD_GRID[/code] (default) ends on the grid lines of the world.
##
## [code]DELTA_GRID[/code] moves by whole grid steps from wherever the drag began.
static func _snap_translate(
		raw_delta: Vector3, node_xform: Transform3D, op: GoBuildDragOperation) -> Vector3:
	var start: Vector3 = op.snap_start \
			if op.snap_mode == GoBuildDragOperation.SnapMode.WORLD_GRID else Vector3.ZERO
	return node_xform.basis.inverse() * GoBuildTransformHelpers.snap_move(
			start, node_xform.basis * raw_delta, op.snap_directions, op.snap_step)


## Whether the drag looks for vertices to snap to: a move while Alt is held.
func _is_vertex_snapping() -> bool:
	return _op != null and not _op.snap_directions.is_empty() and _mouse.is_finite() \
			and Input.is_key_pressed(KEY_ALT)


## The move, in mesh space, that takes the handle to [member _vertex_target], or level with it
## if the handle only moves along an axis or a plane.
func _move_to_vertex(node_xform: Transform3D, op: GoBuildDragOperation) -> Vector3:
	var move: Vector3 = _vertex_target - node_xform * op.drag_centroid
	match op.delta_mode:
		GoBuildDragOperation.DeltaMode.AXIS_PROJECT:
			move = move.project(op.world_axis)
		GoBuildDragOperation.DeltaMode.PLANE_PROJECT:
			move = move.slide(op.world_axis)
	return node_xform.basis.inverse() * move


## Show the hidden mouse and the vertex it found, while vertices are looked for.
func draw_vertex_snap(overlay: Control) -> void:
	if not _is_vertex_snapping():
		return
	for arm: Vector2 in [Vector2(6.0, 0.0), Vector2(0.0, 6.0)]:
		overlay.draw_line(_mouse - arm, _mouse + arm, Color.WHITE, 1.5)
	GoBuildVertexSnap.draw_mark(overlay, _cached_camera, _vertex_target)


func _apply_strategy_result(
		op: GoBuildDragOperation,
		result: GoBuildDeltaStrategy.StrategyResult,
) -> void:
	var node: GoBuildMeshInstance = op.node
	var mutate: bool = not _overlay_only
	match op.delta_mode:
		GoBuildDragOperation.DeltaMode.AXIS_PROJECT:
			if mutate:
				_apply_vertex_translate(node, op, result.vec_value)
			op._gizmo_cumulative_translate = result.vec_value
		GoBuildDragOperation.DeltaMode.PLANE_PROJECT:
			if mutate:
				_apply_vertex_translate(node, op, result.vec_value)
			op._gizmo_cumulative_translate = result.vec_value
		GoBuildDragOperation.DeltaMode.VIEWPORT_PLANE_PROJECT:
			if mutate:
				_apply_vertex_translate(node, op, result.vec_value)
			op._gizmo_cumulative_translate = result.vec_value
		GoBuildDragOperation.DeltaMode.ROTATE:
			if mutate:
				_apply_in_world(op, Basis(op.world_axis, result.float_value))
			op._gizmo_cumulative_angle = result.float_value
		GoBuildDragOperation.DeltaMode.SCALE_AXIS:
			if mutate:
				_apply_in_world(op, _stretch(op.world_axis, result.float_value))
			op._gizmo_cumulative_scale = result.float_value
		GoBuildDragOperation.DeltaMode.SCALE_UNIFORM:
			if mutate:
				_apply_in_world(op, Basis() * result.float_value)
			op._gizmo_cumulative_scale = result.float_value
		GoBuildDragOperation.DeltaMode.INSET:
			op.param = result.float_value   # Applied when the drag is shown.


func _apply_vertex_translate(
		node: GoBuildMeshInstance,
		op: GoBuildDragOperation,
		delta_local: Vector3,
) -> void:
	if node.selection.has_pivot():
		node.selection.pivot = op.drag_centroid + delta_local
	if op.moves_only_pivot:
		return
	var gbm: GoBuildMesh = node.go_build_mesh
	for idx: int in op.initial_vertex_positions:
		gbm.vertices[idx] = op.initial_vertex_positions[idx] + delta_local
	for partner: GoBuildDragPartner in op.partners:
		partner.apply(Transform3D(Basis(), node.global_basis * delta_local))


## Turn or scale what is dragged by [param change] around the centroid.  In world space, so that
## a stretched node does not bend it.
func _apply_in_world(op: GoBuildDragOperation, change: Basis) -> void:
	if op.node == null:
		return
	var to_world: Basis = op.node.global_basis
	var in_mesh: Basis = to_world.inverse() * change * to_world
	var gbm: GoBuildMesh = op.node.go_build_mesh
	for idx: int in op.initial_vertex_positions:
		gbm.vertices[idx] = op.drag_centroid \
				+ in_mesh * (op.initial_vertex_positions[idx] - op.drag_centroid)
	var center: Vector3 = op.node.global_transform * op.drag_centroid
	for partner: GoBuildDragPartner in op.partners:
		partner.apply(Transform3D(change, center - change * center))


## Scales by [param ratio] along [param axis] only.
static func _stretch(axis: Vector3, ratio: float) -> Basis:
	var more: Vector3 = axis * (ratio - 1.0)
	return Basis(Vector3.RIGHT + more * axis.x, Vector3.UP + more * axis.y,
			Vector3.BACK + more * axis.z)


## An inset is made anew from the mesh before the drag: its textures and rings depend on how
## wide it is.
func _apply_inset() -> void:
	if _op.delta_mode == GoBuildDragOperation.DeltaMode.INSET:
		_op.node.go_build_mesh.rewind(_op.snapshot)
		_op.apply_fn.call(_op.param)
		for partner: GoBuildDragPartner in _op.partners:
			partner.apply_param(_op.param)


func _schedule_gizmo_apply(node: GoBuildMeshInstance) -> void:
	_apply_node = node
	if not _apply_scheduled:
		_apply_scheduled = true
		call_deferred("_flush_gizmo_apply_deferred")


func _flush_gizmo_apply_deferred() -> void:
	_apply_scheduled = false
	if _apply_node == null or not is_instance_valid(_apply_node) or _op == null:
		_apply_node = null
		return
	var node: GoBuildMeshInstance = _apply_node
	_apply_node = null
	if _op.delta_mode == GoBuildDragOperation.DeltaMode.INSET:
		if _op.param == _shown_param:
			return
		_shown_param = _op.param
	_apply_inset()
	if _op.moves_only_pivot:
		pass
	elif _op.preview_mode:
		if node.auto_uv_mode != GoBuildFace.UvMode.NONE:
			node._apply_auto_uv()
		node.bake_preview()
	elif _op.vertex_update_mode:
		node.bake_vertex_positions()
	else:
		node.bake()
	node.update_gizmos()
	for partner: GoBuildDragPartner in _op.partners:
		partner.show()
	if _editor_plugin != null:
		_editor_plugin.update_overlays()


func _flush_gizmo_apply_sync(node: GoBuildMeshInstance) -> void:
	_apply_scheduled = false
	_apply_node = null
	if _op == null:
		return
	_apply_inset()
	if _op.preview_mode:
		if node.auto_uv_mode != GoBuildFace.UvMode.NONE:
			node._apply_auto_uv()
		node.bake_preview()
	elif _op.vertex_update_mode:
		node.bake_vertex_positions()
	else:
		if node.auto_uv_mode != GoBuildFace.UvMode.NONE:
			node._apply_auto_uv()
		node.bake()


# ---------------------------------------------------------------------------
# Internal — param drag
# ---------------------------------------------------------------------------

func _update_param_drag(ctrl_pressed: bool = false) -> void:
	var op: GoBuildDragOperation = _op
	var tracker_delta: float = _tracker.get_delta()
	var precision_mult: float = _tracker.get_precision_multiplier()
	var precision_offset: float = _tracker.get_precision_offset()

	var raw: float = op.param_start + precision_offset \
			+ tracker_delta * op.units_per_pixel * precision_mult
	var clamped: float = clampf(raw, op.param_min, op.param_max)
	var hit_bound: bool = clamped != raw
	if op.snap_to_grid != ctrl_pressed and op.snap_step > 0.0:
		clamped = clampf(snappedf(clamped, op.snap_step), op.param_min, op.param_max)
	if op.snap_to_start and absf(clamped - op.param_start) < op.snap_threshold:
		clamped = op.param_start

	op.param = clamped
	var denom: float = op.units_per_pixel * precision_mult
	if hit_bound and not is_zero_approx(denom):
		var consumed_delta: float = (clamped - op.param_start - precision_offset) / denom
		_tracker.fold_clamp_excess(consumed_delta)

	if not _overlay_only:
		_schedule_param_apply(op.node, op.param)


func _schedule_param_apply(node: GoBuildMeshInstance, target: float) -> void:
	_apply_node = node
	_apply_target_param = target
	if not _apply_scheduled:
		_apply_scheduled = true
		call_deferred("_flush_param_apply_deferred")


func _flush_param_apply_deferred() -> void:
	_apply_scheduled = false
	var node := _apply_node
	var target := _apply_target_param
	_apply_node = null
	if node == null or not is_instance_valid(node) or _op == null or target == _shown_param:
		return
	_do_param_apply(node, target)


func _do_param_apply(node: GoBuildMeshInstance, target: float) -> void:
	if _op == null:
		return
	_shown_param = target
	node.go_build_mesh.rewind(_op.snapshot)
	_op.apply_fn.call(target)
	if node.auto_uv_mode != GoBuildFace.UvMode.NONE:
		node._apply_auto_uv()
	node.bake_preview()
	for partner: GoBuildDragPartner in _op.partners:
		partner.apply_param(target)
		partner.show(false)
	if _editor_plugin != null:
		_editor_plugin.update_overlays()


func _flush_param_apply_sync(node: GoBuildMeshInstance, target_param: float) -> void:
	_apply_scheduled = false
	_apply_node = null
	if _op == null:
		return
	node.go_build_mesh.rewind(_op.snapshot)
	_op.apply_fn.call(target_param)
	if node.auto_uv_mode != GoBuildFace.UvMode.NONE:
		node._apply_auto_uv()
	for partner: GoBuildDragPartner in _op.partners:
		partner.apply_param(target_param)


# ---------------------------------------------------------------------------
# Internal — helpers
# ---------------------------------------------------------------------------

func _end() -> void:
	_tracker.end()
	_texture_lock = null
	_active = false
	_overlay_only = false
	_op = null
	_apply_scheduled = false
	_apply_node = null
	_apply_target_param = 0.0
	_apply_target_vec = Vector3.ZERO
	_raw_translate = Vector3.ZERO
	_raw_angle = 0.0
	_raw_scale = 1.0
	_raw_inset = 0.0
	_cached_camera = null


func _clear_deferred_state() -> void:
	_apply_scheduled = false
	_apply_node = null
	_apply_target_param = 0.0


## Set [member GoBuildDragOperation.scale_reach].
func _compute_scale_reach(op: GoBuildDragOperation) -> void:
	op.scale_reach = 1.0
	if not is_instance_valid(op.node):
		return
	var basis: Basis = op.node.global_transform.basis
	var offsets: Array[Vector3] = []
	for position: Vector3 in op.initial_vertex_positions.values():
		offsets.append(basis * (position - op.drag_centroid))
	for partner: GoBuildDragPartner in op.partners:
		for start: Vector3 in partner.starts():
			offsets.append(start - op.node.global_transform * op.drag_centroid)
	var reach: float = 0.0
	for from_centroid: Vector3 in offsets:
		reach = maxf(reach, absf(from_centroid.dot(op.world_axis))
				if op.delta_mode == GoBuildDragOperation.DeltaMode.SCALE_AXIS
				else from_centroid.length())
	if reach > 1e-5:
		op.scale_reach = reach


func _capture_viewport_info() -> void:
	if not Engine.is_editor_hint():
		return
	var sv: SubViewport = EditorInterface.get_editor_viewport_3d(0)
	_overlay_vp_size = Vector2(1280, 720)
	if sv != null:
		var vp_parent := sv.get_parent() as Control
		if vp_parent != null:
			_overlay_vp_size = Vector2(vp_parent.size)
		if sv.get_camera_3d() != null:
			_cached_camera = sv.get_camera_3d()
	_overlay_anchor = _overlay_vp_size * 0.5


func _get_param_label() -> String:
	if _op == null:
		return ""
	return _op.overlay_label


func _gizmo_value_text() -> String:
	if _op == null:
		return ""
	if _op.delta_mode == GoBuildDragOperation.DeltaMode.INSET:
		return "inset %.3f m" % _op.param
	if _op.delta_mode == GoBuildDragOperation.DeltaMode.SCALE_AXIS \
			or _op.delta_mode == GoBuildDragOperation.DeltaMode.SCALE_UNIFORM:
		return "%.2fx" % _op._gizmo_cumulative_scale
	if _op.delta_mode == GoBuildDragOperation.DeltaMode.ROTATE:
		return "%.1f°" % rad_to_deg(_op._gizmo_cumulative_angle)
	var t: Vector3 = _op._gizmo_cumulative_translate
	return "Δ %.3f, %.3f, %.3f" % [t.x, t.y, t.z]
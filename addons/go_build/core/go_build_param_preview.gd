## Interactive parameter-preview state for a configurable mesh operation.
##
## Created by [GoBuildPanel] when the user presses an operation button that
## supports live-parameter adjustment (Bevel, Extrude, Loop Cut, etc.).
## Passed to [method plugin.begin_param_preview], which:
##   1. Hands it to a [GoBuildDragOperation], see [method GoBuildDragOperation.take_previews].
##   2. Scales [member units_per_pixel] by the gizmo scale factor unless
##      [member scale_by_gizmo] is [code]false[/code].
##   3. Immediately calls [member apply_fn] with [member param_start] so the
##      default result is visible before the user drags.
##   4. Passes the object to [SelectionInputController] which drives subsequent
##      mouse-motion updates, commit (LMB), and cancel (RMB / Escape).
## With several meshes edited together, the tool makes one for each of them.
##
## Mouse-to-parameter mapping:
##   [code]param = clamp(param_start
##       + dot(accumulated_motion, screen_direction) × units_per_pixel,
##       param_min, param_max)[/code]
## [member screen_direction] defaults to [code]Vector2(1,0)[/code] (horizontal),
## which reproduces the legacy behaviour for all radial / horizontal operations.
@tool
class_name GoBuildParamPreview
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")

## Mesh node being modified.
var node: GoBuildMeshInstance = null

## Callable with signature [code](param: float) -> void[/code].
## Should apply the operation to [member node]'s mesh using [param param].
## Must call [method GoBuildMesh.rebuild_edges] internally if topology changes.
var apply_fn: Callable = Callable()
## Undo/redo action label pushed when the preview is committed (LMB).
var action_name: String = ""
## Short label shown in the viewport overlay (e.g. "Width", "Distance", "Position").
var param_label: String = "Value"

## Parameter value applied immediately when the preview starts.
var param_start: float = 0.0
## Minimum allowed parameter value (clamped before calling apply_fn).
var param_min: float = 0.0
## Maximum allowed parameter value (clamped before calling apply_fn).
var param_max: float = INF

## Baseline units-of-param change per horizontal screen pixel.
## When [member scale_by_gizmo] is [code]true[/code] (default),
## [code]plugin.begin_param_preview[/code] multiplies this by the
## current gizmo scale factor for scene-consistent sensitivity.
## For normalised parameters (e.g. loop-cut position 0–1) set
## [member scale_by_gizmo] to [code]false[/code] and tune this directly.
var units_per_pixel: float = 0.005
## Whether [code]plugin.begin_param_preview[/code] should multiply
## [member units_per_pixel] by the active gizmo scale.
## Set to [code]false[/code] for normalised (0–1) parameters such as
## loop-cut position, where world scale is irrelevant.
var scale_by_gizmo: bool = true

## When [code]true[/code] and the current param is within
## [member snap_threshold] of [member param_start], snap exactly to
## param_start.  Useful for loop-cut midpoint snapping.
var snap_to_start: bool = false
## Distance from [member param_start] within which the snap fires.
var snap_threshold: float = 0.04
## When [code]true[/code] (default), the parameter is driven by Euclidean
## distance from the anchor in any drag direction (radial mode — dragging
## further from centre always increases the value).
## Set [code]false[/code] for signed linear operations such as Loop Cut
## position where left / right direction is semantically meaningful.
var radial: bool = true
## Normalised screen-space drag direction for linear (non-radial) mode.
## The parameter delta equals [code]dot(cursor_offset, screen_direction) × units_per_pixel[/code].
## Defaults to [code]Vector2(1, 0)[/code] (horizontal).
## Set to the normalised screen-space projection of the seed edge so that
## dragging along the edge direction moves the cut in the correct direction
## regardless of whether the edge runs horizontally, vertically, or diagonally.
var screen_direction: Vector2 = Vector2(1.0, 0.0)

## Whether the parameter is a place between two ends, which has to follow the mouse on every
## mesh, and not a distance.  See [method turn_like].
var is_position: bool = false

## Optional callback for a last change to the mesh when the preview is accepted, for one that
## would get in the way of the preview.  Called after [member apply_fn], and part of the same
## undo step.
## Signature: [code](param: float) -> void[/code].
var finish_fn: Callable = Callable()

## Optional callback invoked after a successful commit (LMB accept).
## Signature: [code]() -> void[/code].
## Used to update the selection (e.g. select the new edges after extrude).
var post_commit_fn: Callable = Callable()

## Optional callback that makes the change when the preview is accepted, for one that is more
## than another mesh for each node.  The preview only shows it then, and all is back as it was
## before this is called.  It has to add the undo step itself.
## Signature: [code](param: float) -> void[/code].
var commit_fn: Callable = Callable()

## Optional callback for the mouse wheel, to change a second setting of the operation;
## [member apply_fn] is called again afterwards.
## Signature: [code](direction: int, alt: bool) -> void[/code], with 1 for up and -1 for
## down.
var wheel_fn: Callable = Callable()
## What the wheel does, for the viewport overlay.
var wheel_hint: String = ""

## Snap step for Ctrl+snap during param drag.  When Ctrl is held and this
## value is positive, the parameter snaps to the nearest multiple of this step.
## Set to 0 (default) to disable Ctrl-snap entirely.
## For normalised 0–1 parameters like the slide of an edge, use 0.1.
var snap_step: float = 0.0
## Whether the parameter is a distance that snaps to the size of the grid, as moves do.
## [member snap_step] is not used then.
var snap_to_grid: bool = false

## Whether the ends have traded places, around [member param_start].
var _is_turned: bool = false


## Trade the ends if this is a position that goes the other way on screen than that of
## [param first], so that both follow the mouse.
func turn_like(first: GoBuildParamPreview) -> void:
	if is_position and screen_direction.dot(first.screen_direction) < 0.0:
		_is_turned = true
		var low: float = param_min
		param_min = 2.0 * param_start - param_max
		param_max = 2.0 * param_start - low


## Call [member apply_fn] with [param param], or the nearest value that this preview allows:
## another mesh of the same preview can allow more.
func apply(param: float) -> void:
	apply_fn.call(_own(param))


## Like [method apply], for [member finish_fn].
func finish(param: float) -> void:
	if finish_fn.is_valid():
		finish_fn.call(_own(param))


func _own(param: float) -> float:
	var kept: float = clampf(param, param_min, param_max)
	return 2.0 * param_start - kept if _is_turned else kept

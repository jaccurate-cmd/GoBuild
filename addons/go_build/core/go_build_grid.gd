## The grid that every viewport tool snaps to.  [GoBuildPlugin] shares one with all of them,
## so that they agree on its size and on what Ctrl does.
@tool
class_name GoBuildGrid
extends RefCounted

# Self-preloads — dependency order.
const _HELPERS_SCRIPT := preload("res://addons/go_build/core/go_build_transform_helpers.gd")

## Sizes for the toolbar, in metres.  Each is half of the next, so whatever is on a coarse
## grid is on every finer one too.  The first is the Translate Snap of Godot's own
## Configure Snap dialog.
const SIZES: Array[float] = [
	-1.0, 0.015625, 0.03125, 0.0625, 0.125, 0.25, 0.5, 1.0, 2.0, 4.0]
const DEFAULT_SIZE: float = 0.25

## One of [constant SIZES].
var chosen_size: float = DEFAULT_SIZE

## Whether tools snap.  Ctrl does the opposite while it is held.
var is_on: bool = true


## The size in metres.
func size() -> float:
	return GoBuildTransformHelpers.get_snap_step(chosen_size)


## The step to snap to now, or [code]0[/code] not to snap.
func step(is_ctrl_held: bool) -> float:
	return size() if is_on != is_ctrl_held else 0.0


## For the hints in the viewport.
func hint() -> String:
	if is_on:
		return "Grid: %s ([ ]) | Ctrl: no snap" % format_size(size())
	return "Grid: off | Ctrl: snap to %s ([ ])" % format_size(size())


static func format_size(metres: float) -> String:
	return "%s m" % String.num(metres, 6).trim_suffix(".0")

## Builds the overlay label strings for the interactive shape draw flow.
##
## Two labels are produced:
## - **State label** (bottom-left): describes the current draw step and available
##   modifiers.
## - **Dimensions label** (bottom-right): shows the current shape measurements.
@tool
class_name ShapeDrawOverlay
extends RefCounted

enum DrawState { IDLE, POSITION, BASE, HEIGHT, POLYGON, PLAN }

const _MAPPING_SCRIPT := \
		preload("res://addons/go_build/mesh/generators/shape_param_mapping.gd")
const _CANCEL_HINT := "Right-click: Cancel"


static func state_label(
		shape_name: String,
		state: int,
		_shift_held: bool,
		_ctrl_held: bool,
) -> String:
	if state == DrawState.IDLE:
		return ""
	match state:
		DrawState.POSITION:
			return "Create %s — Click to place | %s" % [shape_name, _CANCEL_HINT]
		DrawState.BASE:
			var shift_hint: String = "Shift: Circle" \
					if _MAPPING_SCRIPT.is_radial(shape_name) else "Shift: Square"
			var parts: Array[String] = ["Click to set Width/Depth", shift_hint, _CANCEL_HINT]
			return "Create %s — %s" % [shape_name, " | ".join(parts)]
		DrawState.HEIGHT:
			var parts2: Array[String] = ["Click to set Height", "Shift: Uniform", _CANCEL_HINT]
			return "Create %s — %s" % [shape_name, " | ".join(parts2)]
		DrawState.POLYGON:
			return "Create %s — Click vertices, close loop or Enter to finish" % shape_name
		DrawState.PLAN:
			return ("Create %s — Click points | Drag: Move Point, Bend Wall | Enter: Build | Space: New Line"
					+ " | Shift+Wheel: Raise"
					+ " | Backspace: Undo Point | Esc: Cancel") % shape_name
	return ""


static func dims_label(
		shape_name: String,
		state: int,
		drawn_width: float,
		drawn_depth: float,
		drawn_height: float,
) -> String:
	if state == DrawState.IDLE or state == DrawState.POSITION:
		return ""
	if state == DrawState.PLAN:
		var labels: Array[String] = []
		if drawn_width > 0.0:
			labels.append("Length: %sm" % _fmt(drawn_width))
		if drawn_height != 0.0:   # Above the floor.
			labels.append("Ground Offset: %sm" % _fmt(drawn_height))
		return "  ".join(labels)
	if state == DrawState.POLYGON:
		if drawn_height < 0.001:
			return ""
		return "H: %sm" % _fmt(drawn_height)
	if drawn_width < 0.001 and drawn_depth < 0.001:
		return ""
	var w: float = drawn_width
	var d: float = drawn_depth
	var h: float = drawn_height
	if _MAPPING_SCRIPT.is_radial(shape_name):
		var r: float = maxf(w, d) / 2.0
		if state == DrawState.BASE:
			return "R: %sm  (W: %sm × D: %sm)" % [_fmt(r), _fmt(w), _fmt(d)]
		return "R: %sm × H: %sm  (W: %sm × D: %sm)" \
				% [_fmt(r), _fmt(h), _fmt(w), _fmt(d)]
	if shape_name == "Plane":
		return "W: %sm × D: %sm" % [_fmt(w), _fmt(d)]
	if state == DrawState.BASE:
		return "W: %sm × D: %sm" % [_fmt(w), _fmt(d)]
	return "W: %sm × D: %sm × H: %sm" % [_fmt(w), _fmt(d), _fmt(h)]


static func _fmt(v: float) -> String:
	if is_zero_approx(v):
		return "0"
	if absf(v) >= 100.0:
		return "%.1f" % v
	# The finer grid sizes have more than two decimals.
	return "%.2f" % v if is_equal_approx(v, snappedf(v, 0.01)) else String.num(v, 4)
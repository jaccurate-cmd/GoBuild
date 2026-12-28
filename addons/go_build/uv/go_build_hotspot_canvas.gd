## Shows a texture sheet with the parts of a [GoBuildHotspotLayout], to draw, select, move
## and resize them with the mouse.
##
## Changes nothing itself: it reports what the user did, and [GoBuildHotspotWindow] makes
## the change as an undo step.
@tool
class_name GoBuildHotspotCanvas
extends GoBuildZoomCanvas

## The selection, or what is shown while dragging, has changed.
signal changed
## The user drew a new part.
signal part_drawn(area: Rect2i)
## The user moved or resized parts.  [param areas] holds the new area of each.
signal parts_dragged(areas: Dictionary)

# Self-preloads — dependency order.
const _ZOOM_SCRIPT   := preload("res://addons/go_build/uv/go_build_zoom_canvas.gd")
const _LAYOUT_SCRIPT := preload("res://addons/go_build/uv/go_build_hotspot_layout.gd")

const _BG_COLOR       := Color(0.12, 0.12, 0.12)
const _SHEET_COLOR    := Color(0.25, 0.25, 0.25)
const _GRID_COLOR     := Color(1.0, 1.0, 1.0, 0.12)
const _SHADE_COLOR    := Color(0.0, 0.0, 0.0, 0.8)
const _PART_COLOR     := Color(0.45, 0.65, 1.0)
const _SELECTED_COLOR := Color(1.0, 0.75, 0.25)
const _BAD_COLOR      := Color(1.0, 0.3, 0.3)

## Pixels the mouse has to move before a click becomes a drag.
const _DRAG_DISTANCE: float = 4.0
## Pixels from an edge within which it can be grabbed.
const _EDGE_DISTANCE: float = 6.0
## Grid lines closer together than this many pixels are not drawn.
const _MIN_GRID_PIXELS: float = 6.0

var layout: GoBuildHotspotLayout = null
var texture: Texture2D = null
var selected: Array[GoBuildHotspotRect] = []
## Units between the grid lines that edges snap to, or 0.
var snap_step: int = 16:
	set(value):
		snap_step = value
		queue_redraw()

var _pressed: bool = false
var _dragging: bool = false
var _press_position := Vector2.ZERO
## The same place on the sheet, which stays put when the view changes during a drag.
var _press_units := Vector2.ZERO
## The part that was pressed, or [code]null[/code] to draw a new one.
var _grabbed: GoBuildHotspotRect = null
## The edges that were pressed: -1 for left or top, 1 for right or bottom.
var _grabbed_sides := Vector2i.ZERO
## Areas of the dragged parts, by part.  The key [code]null[/code] is a new part.
var _dragged: Dictionary = {}


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true


## Show the whole sheet.
func fit_view() -> void:
	var extent: Vector2 = _extent()
	var room: Vector2 = (size - Vector2(24, 24)).max(Vector2.ONE) / extent
	_zoom = clampf(minf(room.x, room.y), _ZOOM_MIN, _ZOOM_MAX)
	_pan = extent * -0.5 * _zoom
	queue_redraw()


## Replace the selection.
func select(parts: Array[GoBuildHotspotRect]) -> void:
	selected = parts
	queue_redraw()
	changed.emit()


## Show changes to the layout, and forget selected parts that it no longer has.
func refresh() -> void:
	if _pressed and _grabbed != null and not layout.parts.has(_grabbed):
		cancel_drag()
	select(selected.filter(func(part: GoBuildHotspotRect) -> bool:
			return layout != null and layout.parts.has(part)))


## The area being drawn or dragged, or else that of the only selected part.  Empty if
## there is no such area.
func active_area() -> Rect2i:
	if _dragging:
		return _dragged.get(_grabbed, Rect2i())
	return selected[0].area if selected.size() == 1 else Rect2i()


## Stop dragging and leave everything as it was.  Returns whether there was a drag.
func cancel_drag() -> bool:
	var was_pressed: bool = _pressed
	_pressed = false
	_dragging = false
	_dragged.clear()
	queue_redraw()
	changed.emit()
	return was_pressed


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), _BG_COLOR)
	if layout == null:
		return
	var sheet: Rect2 = _to_canvas(Rect2i(Vector2i.ZERO, layout.resolution))
	draw_rect(sheet, _SHEET_COLOR)
	if texture != null:
		draw_texture_rect(texture, sheet, false)
	_draw_grid(sheet)

	for part: GoBuildHotspotRect in layout.parts:
		if part != null and not selected.has(part):
			_draw_part(_shown_area(part), _PART_COLOR, 0.08)
	for part: GoBuildHotspotRect in selected:
		_draw_part(_shown_area(part), _SELECTED_COLOR, 0.25)
	if _dragged.has(null):
		_draw_part(_dragged[null], _SELECTED_COLOR, 0.25)


func _draw_part(area: Rect2i, color: Color, fill: float) -> void:
	if not area.has_area() or not Rect2i(Vector2i.ZERO, layout.resolution).encloses(area):
		color = _BAD_COLOR
	var rect: Rect2 = _to_canvas(area)
	draw_rect(rect, Color(color, fill))
	draw_rect(rect, _SHADE_COLOR, false, 3.0)
	draw_rect(rect, color, false, 1.0)


func _draw_grid(sheet: Rect2) -> void:
	if snap_step <= 0:
		return
	for axis: int in 2:
		if snap_step * sheet.size[axis] / layout.resolution[axis] < _MIN_GRID_PIXELS:
			continue
		for at: int in range(snap_step, layout.resolution[axis], snap_step):
			var from: Vector2 = sheet.position
			from[axis] += at * sheet.size[axis] / layout.resolution[axis]
			var to: Vector2 = from
			to[1 - axis] = sheet.end[1 - axis]
			draw_line(from, to, _GRID_COLOR)


# ---------------------------------------------------------------------------
# Mouse
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if layout == null or not event is InputEventMouse:
		return
	accept_event()
	if _handle_view_input(event):
		return
	if event is InputEventMouseMotion:
		if _pressed:
			_drag_to(event.position, event.ctrl_pressed)
		else:
			_show_cursor(event.position)
		return
	var button := event as InputEventMouseButton
	if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		cancel_drag()
	elif button.button_index == MOUSE_BUTTON_LEFT and button.pressed:
		grab_focus()
		_pressed = true
		_press_position = button.position
		_press_units = _to_units(button.position)
		_grab(button.position)
	elif button.button_index == MOUSE_BUTTON_LEFT and _pressed:
		_release(button)


func _release(button: InputEventMouseButton) -> void:
	_drag_to(button.position, button.ctrl_pressed)
	var areas: Dictionary = _dragged.duplicate()
	var was_dragging: bool = _dragging
	cancel_drag()
	if not was_dragging:
		_click(_part_at(button.position), button.shift_pressed or button.ctrl_pressed)
	elif not areas.has(null):
		if areas.keys().any(func(part: GoBuildHotspotRect) -> bool:
				return areas[part] != part.area):
			parts_dragged.emit(areas)
	elif (areas[null] as Rect2i).has_area():
		part_drawn.emit(areas[null])


func _click(part: GoBuildHotspotRect, add: bool) -> void:
	var parts: Array[GoBuildHotspotRect] = []
	if add:
		parts = selected.duplicate()
	if part != null and parts.has(part):
		parts.erase(part)
	elif part != null:
		parts.append(part)
	select(parts)


## Work out what a drag from [param at] would change.
func _grab(at: Vector2) -> void:
	_grabbed = null
	_grabbed_sides = Vector2i.ZERO
	if selected.size() == 1:
		_grabbed_sides = _sides_at(selected[0], at)
		if _grabbed_sides != Vector2i.ZERO:
			_grabbed = selected[0]
			return
	for part: GoBuildHotspotRect in selected:
		if _to_canvas(part.area).has_point(at):
			_grabbed = part
			return
	_grabbed = _part_at(at)
	if _grabbed != null:
		_grabbed_sides = _sides_at(_grabbed, at)


func _show_cursor(at: Vector2) -> void:
	_grab(at)
	var shape: CursorShape = CURSOR_CROSS
	if _grabbed_sides.x != 0 and _grabbed_sides.y != 0:
		shape = CURSOR_FDIAGSIZE if _grabbed_sides.x == _grabbed_sides.y else CURSOR_BDIAGSIZE
	elif _grabbed_sides != Vector2i.ZERO:
		shape = CURSOR_HSIZE if _grabbed_sides.x != 0 else CURSOR_VSIZE
	elif _grabbed != null:
		shape = CURSOR_MOVE
	mouse_default_cursor_shape = shape


func _drag_to(at: Vector2, is_free: bool) -> void:
	if not _dragging:
		if at.distance_to(_press_position) < _DRAG_DISTANCE:
			return
		_dragging = true
		if _grabbed != null and not selected.has(_grabbed):
			selected = [_grabbed]
	_dragged.clear()   # May hold parts that have been removed since.
	var step: int = 0 if is_free else snap_step
	if _grabbed == null:
		_dragged[null] = _drawn_area(at, step)
	else:
		var moved := Vector2i((_to_units(at) - _press_units).round())
		if _grabbed_sides != Vector2i.ZERO:
			_dragged[_grabbed] = _resized_area(moved, step)
		else:
			_move_parts(moved, step)
	queue_redraw()
	changed.emit()


func _drawn_area(at: Vector2, step: int) -> Rect2i:
	var from: Vector2 = _press_units
	var to: Vector2 = _to_units(at)
	var result := Rect2i()
	for axis: int in 2:
		var limit: int = layout.resolution[axis]
		var a: int = _snap(roundi(from[axis]), step, limit, limit)
		var b: int = _snap(roundi(to[axis]), step, limit, limit)
		result.position[axis] = mini(a, b)
		result.size[axis] = absi(a - b)
	return result


func _resized_area(moved: Vector2i, step: int) -> Rect2i:
	var from: Vector2i = _grabbed.area.position
	var to: Vector2i = _grabbed.area.end
	for axis: int in 2:
		var smallest: int = mini(maxi(step, 1), maxi(to[axis] - from[axis], 1))
		var limit: int = layout.resolution[axis]
		if _grabbed_sides[axis] < 0:
			from[axis] = mini(to[axis] - smallest,
					_snap(from[axis] + moved[axis], step, limit, from[axis]))
		elif _grabbed_sides[axis] > 0:
			to[axis] = maxi(from[axis] + smallest,
					_snap(to[axis] + moved[axis], step, limit, to[axis]))
	return Rect2i(from, to - from)


## Move all selected parts, with the grabbed one snapping, as far as the sheet goes.
func _move_parts(moved: Vector2i, step: int) -> void:
	var all: Rect2i = _grabbed.area
	for part: GoBuildHotspotRect in selected:
		all = all.merge(part.area)
	var from: Vector2i = _grabbed.area.position
	for axis: int in 2:
		var limit: int = layout.resolution[axis] - _grabbed.area.size[axis]
		moved[axis] = _snap(from[axis] + moved[axis], step, limit, from[axis]) - from[axis]
		moved[axis] = clampi(moved[axis], mini(-all.position[axis], 0),
				maxi(layout.resolution[axis] - all.end[axis], 0))
	for part: GoBuildHotspotRect in selected:
		_dragged[part] = Rect2i(part.area.position + moved, part.area.size)


## [param value] moved to the closest of the grid, [param limit] and [param start], and kept
## between 0 and [param limit].
static func _snap(value: int, step: int, limit: int, start: int) -> int:
	if step > 0:
		var closest: int = snappedi(value, step)
		for stop: int in [limit, start]:
			if absi(value - stop) < absi(value - closest):
				closest = stop
		value = closest
	return clampi(value, 0, maxi(limit, 0))


# ---------------------------------------------------------------------------
# Finding things
# ---------------------------------------------------------------------------

## The smallest part at [param at], so that parts inside others can be reached.
func _part_at(at: Vector2) -> GoBuildHotspotRect:
	var best: GoBuildHotspotRect = null
	for part: GoBuildHotspotRect in layout.parts:
		if part != null and _to_canvas(part.area).has_point(at) \
				and (best == null or part.area.get_area() < best.area.get_area()):
			best = part
	return best


## Which edges of [param part] are close to [param at], as in [member _grabbed_sides].
func _sides_at(part: GoBuildHotspotRect, at: Vector2) -> Vector2i:
	var rect: Rect2 = _to_canvas(part.area)
	var result := Vector2i.ZERO
	# Only from inside, so that a new part can start right beside this one.
	if not rect.has_point(at):
		return result
	for axis: int in 2:
		# Leaves room in the middle of small parts to move them.
		var reach: float = minf(_EDGE_DISTANCE, rect.size[axis] * 0.25)
		if at[axis] > rect.end[axis] - reach:
			result[axis] = 1
		elif at[axis] < rect.position[axis] + reach:
			result[axis] = -1
	return result


func _shown_area(part: GoBuildHotspotRect) -> Rect2i:
	return _dragged.get(part, part.area)


## Width and height of the sheet in the space of the canvas.  The width is 1.
func _extent() -> Vector2:
	var shape: Vector2 = Vector2.ONE
	if texture != null and texture.get_width() > 0 and texture.get_height() > 0:
		shape = texture.get_size()
	elif layout != null:
		shape = layout.sheet_size
	return Vector2(1.0, shape.y / shape.x)


func _to_canvas(area: Rect2i) -> Rect2:
	var unit: Vector2 = _extent() / Vector2(layout.resolution)
	var from: Vector2 = _uv_to_canvas(Vector2(area.position) * unit)
	return Rect2(from, _uv_to_canvas(Vector2(area.end) * unit) - from)


func _to_units(at: Vector2) -> Vector2:
	return _canvas_to_uv(at) / _extent() * Vector2(layout.resolution)

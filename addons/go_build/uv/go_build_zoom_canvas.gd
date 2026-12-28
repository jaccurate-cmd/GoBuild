## Base for canvases that show something in UV space and can be panned with the middle
## mouse button and zoomed with the wheel.
@tool
class_name GoBuildZoomCanvas
extends Control

const _ZOOM_MIN:     float = 40.0
const _ZOOM_MAX:     float = 8000.0
const _ZOOM_DEFAULT: float = 180.0

## Pixels per UV unit.
var _zoom: float = _ZOOM_DEFAULT
## Pan offset in pixels, relative to the canvas centre.
var _pan: Vector2 = Vector2.ZERO

## True while the user is middle-mouse dragging (pan view).
var _pan_dragging:       bool    = false
var _pan_drag_start:     Vector2 = Vector2.ZERO
var _pan_drag_start_pan: Vector2 = Vector2.ZERO


## Zoom or pan if [param event] asks for it.  Returns whether it did.
func _handle_view_input(event: InputEventMouse) -> bool:
	var button := event as InputEventMouseButton
	if button == null:
		if _pan_dragging:
			_pan = _pan_drag_start_pan + (event.position - _pan_drag_start)
			queue_redraw()
		return _pan_dragging
	if button.button_index == MOUSE_BUTTON_WHEEL_UP and button.pressed:
		_zoom_at(button.position, 1.1)
		return true
	if button.button_index == MOUSE_BUTTON_WHEEL_DOWN and button.pressed:
		_zoom_at(button.position, 1.0 / 1.1)
		return true
	if button.button_index == MOUSE_BUTTON_MIDDLE:
		_pan_dragging = button.pressed
		if _pan_dragging:
			_pan_drag_start = button.position
			_pan_drag_start_pan = _pan
		return true
	return false


## Map UV-space coordinates to canvas pixel coordinates.
##
## UV (0, 0) maps to the centre of the canvas offset by [member _pan].
## [member _zoom] is the pixel size of one UV unit.
func _uv_to_canvas(uv: Vector2) -> Vector2:
	var centre := size * 0.5
	return centre + _pan + uv * _zoom


## Map canvas pixel coordinates back to UV space.
func _canvas_to_uv(px: Vector2) -> Vector2:
	var centre := size * 0.5
	return (px - centre - _pan) / _zoom


## Zoom toward [param cursor_pos] (canvas pixel coordinates).
func _zoom_at(cursor_pos: Vector2, factor: float) -> void:
	var new_zoom := clampf(_zoom * factor, _ZOOM_MIN, _ZOOM_MAX)
	if new_zoom == _zoom:
		return
	var uv_under_cursor := _canvas_to_uv(cursor_pos)
	_pan = cursor_pos - (size * 0.5) - uv_under_cursor * new_zoom
	_zoom = new_zoom
	queue_redraw()

## The controls below a preview: what it shows, and buttons and keys to apply or cancel it.
@tool
class_name GoBuildPreviewBar
extends VBoxContainer

signal applied
signal cancelled

# Widgets — exposed for tests.
var apply_btn: Button = null
var cancel_btn: Button = null

var _label: Label = null
var _row: HBoxContainer = null


func _init(apply_tooltip: String, cancel_tooltip: String) -> void:
	visible = false
	_label = Label.new()
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", 11)
	add_child(_label)
	_row = HBoxContainer.new()
	add_child(_row)
	apply_btn = add_button("Apply", apply_tooltip + " (Enter).", applied.emit)
	cancel_btn = add_button("Cancel", cancel_tooltip + " (Esc).", cancelled.emit)


func add_button(text: String, tooltip: String, on_pressed: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 11)
	button.pressed.connect(on_pressed)
	_row.add_child(button)
	return button


## Show what the preview is about, and whether it can be applied.
func show_state(text: String, can_apply: bool) -> void:
	_label.text = text
	apply_btn.disabled = not can_apply
	visible = true


## Apply or cancel.  Returns whether [param key], a key press, was for that.
func handle_key(key: InputEventKey) -> bool:
	if key.get_modifiers_mask() != 0:
		return false
	match key.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			applied.emit()
		KEY_ESCAPE:
			cancelled.emit()
		_:
			return false
	return true

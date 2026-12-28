## The [GoBuildSelectionOptions] in the GoBuild editor panel.
@tool
class_name GoBuildSelectionDrawer
extends GoBuildDrawer

# Self-preloads — dependency order.
const _DRAWER_SCRIPT_SEL  := preload("res://addons/go_build/core/go_build_drawer.gd")
const _OPTIONS_SCRIPT_SEL := preload("res://addons/go_build/core/go_build_selection_options.gd")

var _options := GoBuildSelectionOptions.new()
var _checks: Dictionary[StringName, CheckBox] = {}
var _angle_spin: SpinBox = null


func _ready() -> void:
	_setup_drawer("Selection", true)
	_add_check(&"tint_faces", "Tint selected faces",
		"Fill selected faces with orange.\n"
		+ "Turn it off to see their texture while you line it up.")
	_add_check(&"select_backfaces", "Select back-faces",
		"When on, faces that point away from you can be selected too.\n"
		+ "When off, clicks and boxes go through them to what is behind,\n"
		+ "and vertices and edges with only such faces are skipped.")
	_add_check(&"whole_only", "Only what is fully inside",
		"Boxes and lassos only select edges and faces that have\n"
		+ "all their corners inside.")

	var row := HBoxContainer.new()
	_content.add_child(row)
	var label := Label.new()
	label.text = "Double-click angle:"
	label.add_theme_font_size_override("font_size", 11)
	row.add_child(label)
	_angle_spin = SpinBox.new()
	_angle_spin.max_value = 180.0
	_angle_spin.suffix = "\u00b0"
	_angle_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_angle_spin.tooltip_text = (
		"A double-click on a face also selects the faces around it,\n"
		+ "over bends of up to this angle.\n"
		+ "0\u00b0: only those that lie flat with it. 30\u00b0: also round a curve.\n"
		+ "180\u00b0: everything connected to it.")
	_angle_spin.value_changed.connect(func(value: float) -> void:
			_options.change(&"double_click_angle", value))
	row.add_child(_angle_spin)
	_add_check(&"double_click_material", "Double-click: same material",
		"A double-click on a face stops where the material changes.")
	set_options(_options)


## Show [param options], and change them from now on.
func set_options(options: GoBuildSelectionOptions) -> void:
	_options = options
	for option: StringName in _checks:
		_checks[option].set_pressed_no_signal(options.get(option))
	_angle_spin.set_value_no_signal(options.double_click_angle)


func _add_check(option: StringName, text: String, tooltip: String) -> void:
	var check := CheckBox.new()
	check.text = text
	check.tooltip_text = tooltip
	check.add_theme_font_size_override("font_size", 11)
	check.toggled.connect(func(is_on: bool) -> void: _options.change(option, is_on))
	_content.add_child(check)
	_checks[option] = check

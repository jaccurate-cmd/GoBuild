## Tests for [GoBuildSelectionOptions] and [GoBuildSelectionDrawer].
@tool
extends GdUnitTestSuite

# Self-preloads
const _OPTIONS_SCRIPT := preload("res://addons/go_build/core/go_build_selection_options.gd")
const _DRAWER_SCRIPT  := preload("res://addons/go_build/core/go_build_selection_drawer.gd")


class Store:
	var kept: Dictionary = {}

	func get_project_metadata(section: String, key: String, default: Variant) -> Variant:
		return kept.get(section + key, default)

	func set_project_metadata(section: String, key: String, value: Variant) -> void:
		kept[section + key] = value


func test_changes_are_kept() -> void:
	var store := Store.new()
	var options := GoBuildSelectionOptions.new(store)
	assert_bool(options.select_backfaces and options.tint_faces).is_true()
	options.change(&"select_backfaces", false)
	options.change(&"double_click_angle", 30.0)
	var again := GoBuildSelectionOptions.new(store)
	assert_bool(again.select_backfaces).is_false()
	assert_bool(again.tint_faces).is_true()
	assert_float(again.double_click_angle).is_equal(30.0)


func test_the_drawer_shows_and_changes_the_options() -> void:
	var drawer: GoBuildSelectionDrawer = auto_free(GoBuildSelectionDrawer.new())
	add_child(drawer)
	var options := GoBuildSelectionOptions.new()
	options.whole_only = true
	options.double_click_angle = 12.0
	drawer.set_options(options)
	assert_float(drawer._angle_spin.value).is_equal(12.0)
	for option: StringName in drawer._checks:
		var check: CheckBox = drawer._checks[option]
		assert_bool(check.button_pressed).is_equal(options.get(option))
		check.button_pressed = not check.button_pressed
		assert_bool(options.get(option)).is_equal(check.button_pressed)
	drawer._angle_spin.value = 45.0
	assert_float(options.double_click_angle).is_equal(45.0)

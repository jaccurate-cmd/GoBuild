## Face texturing drawer for the GoBuild editor panel.
##
## Shows the texture scale and offset of the selected faces, and the buttons that
## align, fit and wrap their textures, and that place them on the parts of a texture
## sheet.  The work itself is in [TextureAxes] and [HotspotMapping].
##
## Everything here needs Face mode with a selection.
@tool
class_name GoBuildTextureDrawer
extends GoBuildDrawer

# Self-preloads — dependency order.
const _SEL_MGR_SCRIPT_T   := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INST_SCRIPT_T := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT_T    := preload("res://addons/go_build/core/go_build_drawer.gd")
const _AXES_SCRIPT        := preload("res://addons/go_build/uv/texture_axes.gd")
const _HOTSPOT_SCRIPT     := preload("res://addons/go_build/uv/hotspot_mapping.gd")
const _WINDOW_SCRIPT      := preload("res://addons/go_build/uv/go_build_hotspot_window.gd")
const _OPTIONS_SCRIPT_T   := preload("res://addons/go_build/core/go_build_selection_options.gd")
const _ASSIGN_SCRIPT_T    := preload(
		"res://addons/go_build/mesh/operations/material_assign_operation.gd")

## Where [method trigger_justify] puts the texture for each button.
const _SIDES: Dictionary = {
	"Left": Vector2(0.0, -1.0), "Right": Vector2(1.0, -1.0),
	"Top": Vector2(-1.0, 0.0), "Bottom": Vector2(-1.0, 1.0), "Center": Vector2(0.5, 0.5)}

var _options := GoBuildSelectionOptions.new()

# Controls — exposed for tests.
var _scale_u_spin:  SpinBox = null
var _scale_v_spin:  SpinBox = null
var _offset_u_spin: SpinBox = null
var _offset_v_spin: SpinBox = null
var _angle_spin:    SpinBox = null
var _repeat_u_spin: SpinBox = null
var _repeat_v_spin: SpinBox = null
var _as_one_check:  CheckBox = null
var _wrap_btn:      Button = null
var _hotspot_btn:   Button = null
## The switches of [GoBuildSelectionOptions] for textures, by option.
var _lock_checks: Dictionary[StringName, CheckBox] = {}
## The switches for [enum HotspotMapping.Option], by option.
var _hotspot_checks: Dictionary = {}
# EditorResourcePicker, which only exists inside the editor.
var _layout_picker: Control = null
var _edit_parts_btn: Button = null
# Made when it is first needed.
var _hotspot_window: GoBuildHotspotWindow = null


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _ready() -> void:
	_setup_drawer("Face Texture", true)

	var values: GridContainer = _add_grid(3)
	_add_label(values, "Scale U/V")
	_scale_u_spin = _add_value_spin(values, "Texture Scale U", TextureAxes.set_scale,
			Vector2.AXIS_X, "Units covered by one repeat of the texture across its width.")
	_scale_v_spin = _add_value_spin(values, "Texture Scale V", TextureAxes.set_scale,
			Vector2.AXIS_Y, "Units covered by one repeat of the texture down its height.")
	for spin: SpinBox in [_scale_u_spin, _scale_v_spin]:
		spin.min_value = 0.001
	_add_label(values, "Offset U/V")
	_offset_u_spin = _add_value_spin(values, "Texture Offset U", TextureAxes.set_offset,
			Vector2.AXIS_X, "Shift along the texture's width. 1 = one whole repeat.")
	_offset_v_spin = _add_value_spin(values, "Texture Offset V", TextureAxes.set_offset,
			Vector2.AXIS_Y, "Shift along the texture's height. 1 = one whole repeat.")
	for spin: SpinBox in [_offset_u_spin, _offset_v_spin]:
		spin.allow_lesser = true

	var align: GridContainer = _add_grid(3)
	_add_button(align, "To Grid", trigger_align_grid,
			"Align the texture to the world axes, so it lines up across faces and objects.\n"
			+ "Resets scale and offset (Ctrl+Shift+T).")
	_add_button(align, "To Face", trigger_align_face,
			"Lay the texture flat on each face, without stretching on slopes.\n"
			+ "Resets scale and offset (Ctrl+Shift+F).")
	_add_button(align, "To View", trigger_align_view,
			"Project the texture from the current camera view.\n"
			+ "Resets scale and offset (V).")
	_add_button(align, "\u21ba", trigger_rotate_texture.bind(-1.0),
			"Turn the texture counter-clockwise by the angle on the right (Alt+Q).")
	_add_button(align, "\u21bb", trigger_rotate_texture.bind(1.0),
			"Turn the texture clockwise by the angle on the right (Alt+S).")
	_angle_spin = _add_spin(align, 1.0, 180.0, 1.0, 90.0, "Angle for the turn buttons.")
	_angle_spin.suffix = "\u00b0"

	var fit: GridContainer = _add_grid(3)
	_add_button(fit, "Fit", trigger_fit.bind(Vector2.ONE),
			"Scale the texture so it covers each selected face exactly\n"
			+ "(Ctrl+number pad period).")
	_add_button(fit, "Fit U", trigger_fit.bind(Vector2.RIGHT),
			"Fit across the texture's width only.")
	_add_button(fit, "Fit V", trigger_fit.bind(Vector2.DOWN),
			"Fit down the texture's height only.")
	_add_label(fit, "Repeat U/V")
	_repeat_u_spin = _add_spin(fit, 1.0, 100.0, 1.0, 1.0, "Repeats across the width when fitting.")
	_repeat_v_spin = _add_spin(fit, 1.0, 100.0, 1.0, 1.0, "Repeats down the height when fitting.")

	var sides: HFlowContainer = HFlowContainer.new()
	_content.add_child(sides)
	for side: String in _SIDES:
		_add_button(sides, side, trigger_justify.bind(_SIDES[side]),
				"Shift the texture to this side of each selected face\n"
				+ "(Ctrl+number pad 4, 6, 8, 2 or 5).")

	_as_one_check = _add_check_box(_content, "Treat selection as one",
			"Fit or shift one texture across all selected faces.  Fit wraps it from the first\n"
			+ "one selected.")

	_wrap_btn = _add_button(_content, "Wrap", _on_wrap_pressed,
			"Continue the texture of the first selected face over the other selected faces,\n"
			+ "unbroken around corners. Select the source face first, then Shift-click the rest.")
	_op_entries.back().condition = _cond_face_multiple

	var locks: GridContainer = _add_grid(2)
	_lock_checks = {
		&"lock_moving": _add_check_box(locks, "Lock moving",
				"Faces take their textures along when you move or rotate them.\n"
				+ "Otherwise they slide through the texture.\n"
				+ "Faces that only move in part are never stretched."),
		&"lock_scaling": _add_check_box(locks, "Lock scaling",
				"Textures grow and shrink with the faces you scale.\n"
				+ "Otherwise they keep their size."),
	}
	for option: StringName in _lock_checks:
		_lock_checks[option].toggled.connect(
				func(is_on: bool) -> void: _options.change(option, is_on))
	_add_hotspot_controls()


## Show the switches for textures in [param options], and change them from now on.
func set_options(options: GoBuildSelectionOptions) -> void:
	_options = options
	for option: StringName in _lock_checks:
		_lock_checks[option].set_pressed_no_signal(options.get(option))


func _add_hotspot_controls() -> void:
	_content.add_child(HSeparator.new())
	_layout_picker = _add_picker("GoBuildHotspotLayout", "Hotspots",
			"Where the parts are on the texture of the first selected face's material.\n"
			+ "Choose a saved layout here to share it between materials.",
			_on_layout_changed)
	_edit_parts_btn = _add_button(_content, "Edit Parts\u2026", _on_edit_parts_pressed,
			"Draw the parts on the texture of the first selected face's material.\n"
			+ "Gives the material a layout if it has none.")
	_op_entries.back().condition = _cond_can_have_layout
	_hotspot_btn = _add_button(_content, "Apply Hotspot  (Alt+T)", trigger_hotspot,
			"Give the selected faces the part of their texture that suits their size best.\n"
			+ "Press again for the next part that suits them equally well.")
	var checks: GridContainer = _add_grid(2)
	_hotspot_checks = {
		HotspotMapping.Option.CONNECT: _add_check_box(checks, "Connect faces",
				"Give faces that are smoothly joined, or lie in one plane, one part together.\n"
				+ "Otherwise each face gets its own."),
		HotspotMapping.Option.TILE: _add_check_box(checks, "Tile",
				"Repeat parts that allow it along the face, instead of stretching them."),
		HotspotMapping.Option.CONFORM: _add_check_box(checks, "Fill corners",
				"Bend the texture on uneven four-sided faces, and along curved rows of them,\n"
				+ "so it fills their corners."),
		HotspotMapping.Option.MIRROR_U: _add_check_box(checks, "Mirror U",
				"Mirror some of the faces, at random, across the texture's width."),
		HotspotMapping.Option.MIRROR_V: _add_check_box(checks, "Mirror V",
				"Mirror some of the faces, at random, down the texture's height."),
	}
	_hotspot_checks[HotspotMapping.Option.CONNECT].button_pressed = true
	_hotspot_checks[HotspotMapping.Option.CONFORM].button_pressed = true


func _add_grid(columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	_content.add_child(grid)
	return grid


func _add_label(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 11)
	parent.add_child(label)


func _add_button(parent: Control, text: String, handler: Callable, tooltip: String) -> Button:
	var button: Button = _op_button(text, tooltip)
	button.pressed.connect(handler)
	parent.add_child(button)
	_register_op(button, _cond_face_any, true)
	return button


func _add_spin(
		parent: Control, low: float, high: float, step: float, value: float, tooltip: String,
) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = low
	spin.max_value = high
	spin.step = step
	spin.value = value
	spin.tooltip_text = tooltip
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(spin)
	return spin


## Add a field that writes one component of the selected faces' texture settings
## through [param setter], [method TextureAxes.set_scale] or
## [method TextureAxes.set_offset].
func _add_value_spin(
		parent: Control, action_name: String, setter: Callable, axis: int, tooltip: String,
) -> SpinBox:
	var spin: SpinBox = _add_spin(parent, 0.0, 100.0, 0.001, 0.0, tooltip)
	spin.allow_greater = true
	spin.custom_arrow_step = 0.1
	spin.editable = false
	spin.value_changed.connect(func(value: float) -> void:
		_run_texture_op(action_name,
				func(mesh: GoBuildMesh, faces: Array[int]) -> void:
					setter.call(mesh, faces, axis, value),
				UndoRedo.MERGE_ENDS))
	return spin


# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

## Also shows the values of the first selected face.
func refresh_buttons() -> void:
	super.refresh_buttons()
	var shown: GoBuildMeshInstance = _first_mesh_where(_cond_face_any)
	var active: bool = shown != null
	for spin: SpinBox in [_scale_u_spin, _scale_v_spin, _offset_u_spin, _offset_v_spin]:
		spin.editable = active
	_show_layout()
	if not active:
		return
	var mesh: GoBuildMesh = shown.go_build_mesh
	var first: int = shown.selection.get_selected_faces()[0]
	if mesh == null or first >= mesh.faces.size():
		return
	var scale_uv: Vector2 = TextureAxes.get_scale(mesh, mesh.faces[first])
	var offset_uv: Vector2 = TextureAxes.get_offset(mesh, mesh.faces[first])
	_scale_u_spin.set_value_no_signal(scale_uv.x)
	_scale_v_spin.set_value_no_signal(scale_uv.y)
	_offset_u_spin.set_value_no_signal(offset_uv.x)
	_offset_v_spin.set_value_no_signal(offset_uv.y)


func _show_layout() -> void:
	if _layout_picker == null:
		return
	_layout_picker.set("editable", _cond_can_have_layout())
	_layout_picker.set("edited_resource", HotspotMapping.layout_of(_first_material()))


func _cond_can_have_layout() -> bool:
	var material: Material = _first_material()
	return material != null and not _is_imported(material)


## The material of the first selected face, or [code]null[/code].
func _first_material() -> Material:
	var node: GoBuildMeshInstance = _first_mesh_where(_cond_face_any)
	if node == null or node.go_build_mesh == null:
		return null
	var first: int = node.selection.get_selected_faces()[0]
	if first >= node.go_build_mesh.faces.size():
		return null
	return MaterialAssignOperation.material_of(node.go_build_mesh, first)


## The main texture of [param material], or [code]null[/code].
static func _texture_of(material: Material) -> Texture2D:
	if material is BaseMaterial3D:
		return (material as BaseMaterial3D).albedo_texture
	var shader_material := material as ShaderMaterial
	if shader_material == null or shader_material.shader == null:
		return null
	# ponytail: the first texture is a guess; let the user choose one if it is often wrong.
	for uniform: Dictionary in shader_material.shader.get_shader_uniform_list():
		var value: Variant = shader_material.get_shader_parameter(uniform.name)
		if value is Texture2D:
			return value
	return null


## Whether [param material] is part of an imported file, which would drop a layout again.
static func _is_imported(material: Material) -> bool:
	return FileAccess.file_exists(material.resource_path.get_slice("::", 0) + ".import")


# ---------------------------------------------------------------------------
# Handlers
# ---------------------------------------------------------------------------

func _on_layout_changed(layout: Resource) -> void:
	var material: Material = _first_material()
	if material == null or _plugin == null:
		return
	var ur: EditorUndoRedoManager = _plugin.get_undo_redo()
	ur.create_action("Set Hotspot Layout", UndoRedo.MERGE_DISABLE, _target)
	ur.add_do_method(material, "set_meta", HotspotMapping.LAYOUT_META, layout)
	ur.add_undo_method(material, "set_meta", HotspotMapping.LAYOUT_META,
			HotspotMapping.layout_of(material))
	ur.commit_action()


func _on_edit_parts_pressed() -> void:
	if _plugin == null or not _cond_can_have_layout():
		return
	var material: Material = _first_material()
	var texture: Texture2D = _texture_of(material)
	var layout: GoBuildHotspotLayout = HotspotMapping.layout_of(material)
	if layout == null:
		layout = GoBuildHotspotLayout.new()
		if texture != null and texture.get_width() > 0 and texture.get_height() > 0:
			layout.resolution = Vector2i(texture.get_size())
			layout.sheet_size.y = layout.sheet_size.x * texture.get_height() / texture.get_width()
		_on_layout_changed(layout)
	if _hotspot_window == null:
		_hotspot_window = GoBuildHotspotWindow.new()
		add_child(_hotspot_window)
		_hotspot_window.setup(_plugin.get_undo_redo())
		# Undo would no longer reach changes made in the window.
		_plugin.scene_changed.connect(_hotspot_window.hide.unbind(1))
	var shown: String = material.resource_name
	if shown.is_empty():
		shown = material.resource_path.get_file()
	_hotspot_window.edit(material, texture, shown if not shown.is_empty() else "Material")


## Place the selected faces on the parts of their textures that suit them.
func trigger_hotspot() -> void:
	if _spread(trigger_hotspot):
		return
	if not _cond_face_any() or _target.go_build_mesh == null:
		return
	var faces: Array[int] = _target.selection.get_selected_faces()
	var skipped: int = faces.size() \
			- HotspotMapping.faces_with_layout(_target.go_build_mesh, faces).size()
	if skipped > 0 and Engine.is_editor_hint():
		EditorInterface.get_editor_toaster().push_toast(
				"%d of %d faces have a material without hotspots." % [skipped, faces.size()],
				EditorToaster.SEVERITY_WARNING,
				"Mark parts with Edit Parts in the Face Texture drawer.")
	if skipped == faces.size():
		return
	var options: int = 0
	for option: int in _hotspot_checks:
		options |= option if _hotspot_checks[option].button_pressed else 0
	# The seed is chosen here, so that redo leads to the same result.
	_run_texture_op("Apply Hotspot", HotspotMapping.apply.bind(
			_target.global_transform, options, randi()))


## Run [param edit], called with the mesh and the selected faces, as one undo step.
func _run_texture_op(
		action_name: String, edit: Callable,
		merge_mode: UndoRedo.MergeMode = UndoRedo.MERGE_DISABLE) -> void:
	if _spread(_run_texture_op.bind(action_name, edit, merge_mode)) or not _cond_face_any():
		return
	var faces: Array[int] = _target.selection.get_selected_faces()
	_run_op(action_name, func(mesh: GoBuildMesh) -> void: edit.call(mesh, faces),
			false, merge_mode)


## Shift the texture to a side of the selected faces, see [method TextureAxes.justify].
func trigger_justify(at: Vector2) -> void:
	_run_texture_op("Justify Texture",
			TextureAxes.justify.bind(at, _as_one_check.button_pressed))


func trigger_align_grid() -> void:
	if _spread(trigger_align_grid):
		return
	_run_texture_op("Align Texture to Grid", TextureAxes.align_to_grid.bind(
			_target.global_transform, _target.auto_uv_scale))


func trigger_align_face() -> void:
	if _spread(trigger_align_face):
		return
	_run_texture_op("Align Texture to Face", TextureAxes.align_to_face.bind(
			_target.global_transform, _target.auto_uv_scale))


func trigger_align_view() -> void:
	if _spread(trigger_align_view):
		return
	var viewport: SubViewport = EditorInterface.get_editor_viewport_3d(0)
	var camera: Camera3D = viewport.get_camera_3d() if viewport != null else null
	if camera == null:
		return
	_run_texture_op("Align Texture to View", TextureAxes.align_to_view.bind(
			_target.global_transform, camera.global_transform, _target.auto_uv_scale))


func trigger_rotate_texture(direction: float) -> void:
	_run_texture_op("Rotate Texture", TextureAxes.rotate.bind(direction * _angle_spin.value))


## [param axes] is [code]1[/code] for each axis to fit and [code]0[/code] for the others.
func trigger_fit(axes: Vector2) -> void:
	_run_texture_op("Fit Texture", TextureAxes.fit.bind(
			axes * Vector2(_repeat_u_spin.value, _repeat_v_spin.value),
			_as_one_check.button_pressed))


func _on_wrap_pressed() -> void:
	_run_texture_op("Wrap Texture", TextureAxes.wrap_faces)

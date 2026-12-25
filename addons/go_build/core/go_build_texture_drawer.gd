## Face texturing drawer for the GoBuild editor panel.
##
## Shows the texture scale and offset of the selected faces, and the buttons that
## align, fit and wrap their textures.  The work itself is in [TextureAxes].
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
	_add_button(align, "To Grid", _on_align_grid_pressed,
			"Align the texture to the world axes, so it lines up across faces and objects.\n"
			+ "Resets scale and offset.")
	_add_button(align, "To Face", _on_align_face_pressed,
			"Lay the texture flat on each face, without stretching on slopes.\n"
			+ "Resets scale and offset.")
	_add_button(align, "To View", _on_align_view_pressed,
			"Project the texture from the current camera view.\n"
			+ "Resets scale and offset.")
	_add_button(align, "\u21ba", _on_rotate_pressed.bind(-1.0),
			"Turn the texture counter-clockwise by the angle on the right.")
	_add_button(align, "\u21bb", _on_rotate_pressed.bind(1.0),
			"Turn the texture clockwise by the angle on the right.")
	_angle_spin = _add_spin(align, 1.0, 180.0, 1.0, 90.0, "Angle for the turn buttons.")
	_angle_spin.suffix = "\u00b0"

	var fit: GridContainer = _add_grid(3)
	_add_button(fit, "Fit", _on_fit_pressed.bind(Vector2.ONE),
			"Scale the texture so it covers each selected face exactly.")
	_add_button(fit, "Fit U", _on_fit_pressed.bind(Vector2.RIGHT),
			"Fit across the texture's width only.")
	_add_button(fit, "Fit V", _on_fit_pressed.bind(Vector2.DOWN),
			"Fit down the texture's height only.")
	_add_label(fit, "Repeat U/V")
	_repeat_u_spin = _add_spin(fit, 1.0, 100.0, 1.0, 1.0, "Repeats across the width when fitting.")
	_repeat_v_spin = _add_spin(fit, 1.0, 100.0, 1.0, 1.0, "Repeats down the height when fitting.")

	_as_one_check = CheckBox.new()
	_as_one_check.text = "Treat selection as one"
	_as_one_check.add_theme_font_size_override("font_size", 11)
	_as_one_check.tooltip_text = (
			"Fit one texture across all selected faces, wrapped from the first one selected.")
	_content.add_child(_as_one_check)

	_wrap_btn = _add_button(_content, "Wrap", _on_wrap_pressed,
			"Continue the texture of the first selected face over the other selected faces,\n"
			+ "unbroken around corners. Select the source face first, then Shift-click the rest.")
	_op_entries.back().condition = _cond_face_multiple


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
	_register_op(button, _cond_face_any)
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
	var active: bool = _cond_face_any()
	for spin: SpinBox in [_scale_u_spin, _scale_v_spin, _offset_u_spin, _offset_v_spin]:
		spin.editable = active
	if not active:
		return
	var mesh: GoBuildMesh = _target.go_build_mesh
	var first: int = _target.selection.get_selected_faces()[0]
	if mesh == null or first >= mesh.faces.size():
		return
	var scale_uv: Vector2 = TextureAxes.get_scale(mesh, mesh.faces[first])
	var offset_uv: Vector2 = TextureAxes.get_offset(mesh, mesh.faces[first])
	_scale_u_spin.set_value_no_signal(scale_uv.x)
	_scale_v_spin.set_value_no_signal(scale_uv.y)
	_offset_u_spin.set_value_no_signal(offset_uv.x)
	_offset_v_spin.set_value_no_signal(offset_uv.y)


# ---------------------------------------------------------------------------
# Handlers
# ---------------------------------------------------------------------------

## Run [param edit], called with the mesh and the selected faces, as one undo step.
func _run_texture_op(
		action_name: String, edit: Callable,
		merge_mode: UndoRedo.MergeMode = UndoRedo.MERGE_DISABLE) -> void:
	if _plugin == null or not _cond_face_any():
		return
	var node: GoBuildMeshInstance = _target
	var faces: Array[int] = node.selection.get_selected_faces()
	node.apply_operation(action_name,
			func() -> void: edit.call(node.go_build_mesh, faces),
			_plugin.get_undo_redo(), merge_mode)


func _on_align_grid_pressed() -> void:
	_run_texture_op("Align Texture to Grid", TextureAxes.align_to_grid.bind(
			_target.global_transform, _target.auto_uv_scale))


func _on_align_face_pressed() -> void:
	_run_texture_op("Align Texture to Face", TextureAxes.align_to_face.bind(
			_target.global_transform, _target.auto_uv_scale))


func _on_align_view_pressed() -> void:
	var viewport: SubViewport = EditorInterface.get_editor_viewport_3d(0)
	var camera: Camera3D = viewport.get_camera_3d() if viewport != null else null
	if camera == null:
		return
	_run_texture_op("Align Texture to View", TextureAxes.align_to_view.bind(
			_target.global_transform, camera.global_transform, _target.auto_uv_scale))


func _on_rotate_pressed(direction: float) -> void:
	_run_texture_op("Rotate Texture", TextureAxes.rotate.bind(direction * _angle_spin.value))


## [param axes] is [code]1[/code] for each axis to fit and [code]0[/code] for the others.
func _on_fit_pressed(axes: Vector2) -> void:
	_run_texture_op("Fit Texture", TextureAxes.fit.bind(
			axes * Vector2(_repeat_u_spin.value, _repeat_v_spin.value),
			_as_one_check.button_pressed))


func _on_wrap_pressed() -> void:
	_run_texture_op("Wrap Texture", TextureAxes.wrap_faces)

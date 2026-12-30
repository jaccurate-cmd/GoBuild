## Sculpts displaced faces in the 3D view, with the settings of [GoBuildDisplaceDrawer].
## What it does to the mesh is in [SculptOperation].
@tool
class_name GoBuildSculptBrush
extends GoBuildBrush

# Self-preloads — dependency order.
const _BRUSH_SCRIPT := preload("res://addons/go_build/core/go_build_brush.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _DISPLACED_SCRIPT := preload("res://addons/go_build/mesh/go_build_displaced_faces.gd")
const _SCULPT_SCRIPT := preload("res://addons/go_build/mesh/operations/sculpt_operation.gd")

## How far apart the dabs of a stroke are, as a part of the radius.
const _SPACING: float = 0.15
## The most dabs at once, to keep up with a fast mouse.  They are further apart then.
const _MAX_DABS: int = 24
const _MAX_DOTS: int = 600

const _COLORS: Dictionary = {
	SculptOperation.Mode.RAISE: Color(0.4, 1.0, 0.45),
	SculptOperation.Mode.LOWER: Color(1.0, 0.4, 0.35),
	SculptOperation.Mode.SMOOTH: Color(0.35, 0.9, 1.0),
	SculptOperation.Mode.FLATTEN: Color(1.0, 0.95, 0.35),
	SculptOperation.Mode.FILL: Color(1.0, 0.95, 0.35),
	SculptOperation.Mode.SCRAPE: Color(1.0, 0.95, 0.35),
	SculptOperation.Mode.PINCH: Color(0.8, 0.5, 1.0),
	SculptOperation.Mode.SPREAD: Color(0.8, 0.5, 1.0),
	SculptOperation.Mode.MOVE: Color(1.0, 0.65, 0.25),
}
## What a mode becomes while Ctrl is held.
const _INVERTED: Dictionary = {
	SculptOperation.Mode.RAISE: SculptOperation.Mode.LOWER,
	SculptOperation.Mode.LOWER: SculptOperation.Mode.RAISE,
	SculptOperation.Mode.FILL: SculptOperation.Mode.SCRAPE,
	SculptOperation.Mode.SCRAPE: SculptOperation.Mode.FILL,
	SculptOperation.Mode.PINCH: SculptOperation.Mode.SPREAD,
	SculptOperation.Mode.SPREAD: SculptOperation.Mode.PINCH,
}

var _drawer: GoBuildDisplaceDrawer = null
## The mesh as it was when the stroke began.  The mouse stays on that surface, or raising it would
## bring it closer and closer to the camera.
var _start_mesh: GoBuildMesh = null
var _limit: Dictionary = {}   # The faces that the stroke may change, or empty for all.
var _last: Vector3 = Vector3.INF   # Where the last dab was, in mesh space.
var _start_point: Vector3   # Where the first one was.
var _start_normal: Vector3   # Of the surface there.
var _start_facing := Vector3.ZERO   # The normal of the flat face there.
var _shown_mode: SculptOperation.Mode = SculptOperation.Mode.RAISE   # For the color.


func setup(plugin: EditorPlugin, drawer: GoBuildDisplaceDrawer) -> void:
	_drawer = drawer
	_setup_brush(plugin, drawer, "Sculpt")


func is_on() -> bool:
	return _drawer != null and _drawer.is_sculpting()


func _begin(node: GoBuildMeshInstance) -> void:
	_start_mesh = node.go_build_mesh.copy()
	_last = Vector3.INF
	_limit = {}
	if _drawer.is_limited_to_selection() \
			and node.selection.get_mode() == SelectionManager.Mode.FACE:
		for fi: int in node.selection.get_selected_faces():
			_limit[fi] = true


func _forget_stroke() -> void:
	super()
	_start_mesh = null


func _get_picked_mesh(node: GoBuildMeshInstance) -> GoBuildMesh:
	return _start_mesh if _active else node.go_build_mesh


func _handle_motion(
		camera: Camera3D, event: InputEventMouseMotion, node: GoBuildMeshInstance) -> int:
	if not _active:
		_shown_mode = _mode_of(event)
	return super(camera, event, node)


func _stroke_to(
		camera: Camera3D, event: InputEventMouse, node: GoBuildMeshInstance, hit: Dictionary,
) -> void:
	var mesh: GoBuildMesh = node.go_build_mesh
	var dab := SculptOperation.Dab.new()
	dab.mode = _mode_of(event)
	dab.radius = local_radius(node, _drawer.get_brush_radius())
	dab.strength = _drawer.get_brush_strength()
	dab.hardness = _drawer.get_brush_hardness()
	dab.limit = _limit
	var is_first: bool = _last == Vector3.INF
	if is_first:
		if hit["face"] < 0:
			return
		_shown_mode = dab.mode
		_start_facing = mesh.compute_face_normal(mesh.faces[hit["face"]])
		_last = hit["point"]
		_start_point = _last
		dab.center = _last
		_start_normal = SculptOperation.normal_at(mesh, dab)
	elif _shown_mode == SculptOperation.Mode.MOVE:
		dab.mode = SculptOperation.Mode.MOVE   # To the end, whatever keys are held.
	_shown_mode = dab.mode
	dab.direction = _drawer.get_direction(node, _start_normal)
	dab.plane = Plane(_start_normal if dab.direction.is_zero_approx() else dab.direction,
			_start_point)

	if dab.mode == SculptOperation.Mode.MOVE:
		if not is_first:
			_move_to(camera, event, node, dab)
		return
	if hit["face"] < 0:
		return
	dab.facing = Vector3.ZERO if _drawer.changes_back_faces() \
			else mesh.compute_face_normal(mesh.faces[hit["face"]])
	var way: Vector3 = hit["point"] - _last
	var step: float = maxf(dab.radius * _SPACING, 1e-4)
	# What is left of the way is for the next time.
	var count: int = 1 if is_first else int(way.length() / step)
	if count > _MAX_DABS:
		count = _MAX_DABS
		step = way.length() / count
	var from: Vector3 = _last
	var is_changed: bool = false
	for i: int in count:
		if not is_first:
			_last = from + way.normalized() * step * (i + 1)
		dab.center = _last
		is_changed = SculptOperation.apply(mesh, dab) or is_changed
	if is_changed:
		_has_changed = true
		node.show_changes()


## Move what was under the brush when the stroke began along with the mouse.
func _move_to(
		camera: Camera3D, event: InputEventMouse, node: GoBuildMeshInstance,
		dab: SculptOperation.Dab) -> void:
	var to_local: Transform3D = node.global_transform.affine_inverse()
	var from: Vector3 = to_local * camera.project_ray_origin(event.position)
	var ray: Vector3 = to_local.basis * camera.project_ray_normal(event.position)
	var view: Vector3 = to_local.basis * camera.global_basis.z
	# Facing the camera, and with a direction to move in, also along that.
	var across: Vector3 = view
	if not dab.direction.is_zero_approx():
		across = view.slide(dab.direction)
	if across.length_squared() < 1e-6:
		return   # Looking along the direction.
	var at: Variant = Plane(across.normalized(), _start_point).intersects_ray(from, ray)
	if at == null:
		return
	dab.center = _start_point
	dab.move = (at as Vector3) - _start_point
	if not dab.direction.is_zero_approx():
		dab.move = dab.move.project(dab.direction)
	dab.facing = Vector3.ZERO if _drawer.changes_back_faces() else _start_facing
	# From the start each time, so that going back undoes it.
	var mesh: GoBuildMesh = node.go_build_mesh
	for fi: int in mesh.faces.size():
		mesh.faces[fi].displacement_offsets = _start_mesh.faces[fi].displacement_offsets
	_has_changed = SculptOperation.apply(mesh, dab)
	node.show_changes()


func _mode_of(event: InputEventWithModifiers) -> SculptOperation.Mode:
	if event.shift_pressed:
		return SculptOperation.Mode.SMOOTH
	var mode: SculptOperation.Mode = _drawer.get_mode()
	return _INVERTED.get(mode, mode) if event.is_command_or_control_pressed() else mode


func _get_color() -> Color:
	return _COLORS[_shown_mode]


func _get_info() -> PackedStringArray:
	var line: String = "Sculpt | %s | %s" % [
			SculptOperation.Mode.find_key(_shown_mode).capitalize(), _settings_text()]
	if _drawer.is_limited_to_selection():
		line += _limit_text()
	return [line, "Shift=Smooth  Ctrl=Invert  Alt+S=Size  Alt+D=Strength"]


## Show the points that the brush would move.
func _draw_below(overlay: Control, camera: Camera3D, node: GoBuildMeshInstance) -> void:
	var center: Vector3 = node.to_local(_cursor_world_pos)
	var radius: float = local_radius(node, _drawer.get_brush_radius())
	var displaced: GoBuildDisplacedFaces = node.go_build_mesh.get_displaced()
	var left: int = _MAX_DOTS
	for fi: int in displaced.indices():
		var of: GoBuildDisplacedFaces.Surface = displaced.surface(fi)
		if node.go_build_mesh.faces[fi].hidden or not of.bounds.grow(radius).has_point(center):
			continue
		for i: int in of.points.size():
			if of.pinned.has(i) or of.points[i].distance_to(center) > radius:
				continue
			var at: Vector3 = node.to_global(of.points[i])
			if camera.is_position_behind(at):
				continue
			overlay.draw_circle(camera.unproject_position(at), 1.5, Color(_get_color(), 0.6))
			left -= 1
			if left == 0:
				return

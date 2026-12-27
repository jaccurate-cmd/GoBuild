## Interactive shape draw controller — 3-click primitive insertion.
##
## Manages the [DrawState] finite state machine (IDLE → POSITION → BASE/POLYGON
## → HEIGHT → commit), raycasts against the scene to find placement surfaces,
## spawns a wireframe ghost that updates in real-time, applies grid snap, and
## finally commits the shape via the canonical [code]insert_shape()[/code] path
## on [GoBuildCreateDrawer].
##
## Each step follows the mouse, with no button held, until the next left click.  A right
## click cancels.
##
## For polygon shapes, the flow is IDLE → POSITION → POLYGON → HEIGHT → commit.
## During POLYGON state, each left-click adds a vertex; clicking near the first
## vertex or pressing Enter closes the polygon and advances to HEIGHT.
##
## For walls it is IDLE → POSITION → PLAN → commit.  Clicks add points to a
## [GoBuildWallPlan], with the finished walls shown all the while; Enter commits.  Dragging
## moves a point, or bends a wall by its middle.  Points can be above or below the first one.
##
## Owned by [GoBuildPlugin]; activated when the user clicks a shape button or
## uses the "Add Shape" context menu.
@tool
class_name GoBuildShapeDrawController
extends RefCounted

## A parameter was changed in the viewport, and not in the panel.
signal number_changed(key: String, value: float)

enum DrawState { IDLE, POSITION, BASE, HEIGHT, POLYGON, PLAN }

enum ParentMode { CHILD, SIBLING, ROOT }

# Self-preloads — dependency order.
const _MESH_SCRIPT := \
		preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MESH_INSTANCE_SCRIPT := \
		preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _SHAPE_PLACEMENT_SCRIPT := \
		preload("res://addons/go_build/core/shape_placement.gd")
const _CATALOG_SCRIPT := \
		preload("res://addons/go_build/mesh/generators/shape_creation_catalog.gd")
const _MAPPING_SCRIPT := \
		preload("res://addons/go_build/mesh/generators/shape_param_mapping.gd")
const _OVERLAY_SCRIPT := \
		preload("res://addons/go_build/core/go_build_shape_draw_overlay.gd")
const _TRANSFORM_HELPERS_SCRIPT := \
		preload("res://addons/go_build/core/go_build_transform_helpers.gd")

const _PLAN_SCRIPT := \
		preload("res://addons/go_build/core/go_build_wall_plan.gd")

const _GRID_SCRIPT := preload("res://addons/go_build/core/go_build_grid.gd")

const _POINT_PICK_PIXELS: float = 12.0
const _DRAG_START_PIXELS: float = 4.0
const _NO_WALL := Vector2i(-1, -1)
const _MARKER_GROWTH: float = 0.3   # Per metre from the camera.
const _RAY_LENGTH: float = 4000.0
const _MIN_DIM: float = 0.01
const _CROSSHAIR_SIZE: float = 0.15
const _DIM_SNAP: float = 0.001

## What everything that is drawn snaps to.
var grid := GoBuildGrid.new()

var _state: int = DrawState.IDLE
var _shape_name: String = ""
var _extra_params: Dictionary = {}
var _align_to_surface: bool = true
var _parent_mode: int = ParentMode.CHILD
var _plugin: EditorPlugin = null
var _scene_root: Node = null
var _edited_node: GoBuildMeshInstance = null

var _ghost: GoBuildMeshInstance = null
var _ghost_edges: MeshInstance3D = null
var _ghost_aabb: MeshInstance3D = null
var _crosshair: MeshInstance3D = null
var _polygon_vertex_markers: Array[MeshInstance3D] = []
var _ghost_material: StandardMaterial3D = null
var _ghost_edge_material: StandardMaterial3D = null
var _crosshair_material: StandardMaterial3D = null
var _ghost_aabb_material: StandardMaterial3D = null
var _first_vertex_material: StandardMaterial3D = null
var _bend_material: StandardMaterial3D = null
var _vertex_material: StandardMaterial3D = null

var _ghost_dirty: bool = false
var _last_drawn_key: String = ""
var _last_topology_key: String = ""
var _last_edge_count: int = -1
var _ghost_base_mesh: GoBuildMesh = null

var _anchor_world: Vector3 = Vector3.ZERO
var _hit_normal: Vector3 = Vector3.UP
var _hit_parent: GoBuildMeshInstance = null
var _hit_did_hit: bool = false
var _surface_basis: Basis = Basis.IDENTITY

var _drawn_width: float = 0.0
var _drawn_depth: float = 0.0
var _drawn_height: float = 0.0
# The point on the surface that the cursor was over when the height step began.
var _height_origin: Vector3 = Vector3.ZERO
var _drag_dir_x: float = 1.0
var _drag_dir_z: float = 1.0

var _polygon_points: Array[Vector3] = []
var _polygon_close_threshold: float = 0.3
var _plan := GoBuildWallPlan.new()
# The height of the floor that the plan was begun on.
var _floor_y: float = 0.0
# The point of the plan that the mouse is held down on.
var _held_places: Array[Vector2i] = []
# The wall of the plan whose middle the mouse is held down on.
var _held_wall: Vector2i = _NO_WALL
var _held_from: Vector2 = Vector2.ZERO
# From the mouse to the held point, which leaves it when it is raised.
var _held_offset: Vector2 = Vector2.ZERO
# Whether what is held is being dragged.
var _is_dragging: bool = false
# The middles of the walls, which have a marker after those of the points.
var _bend_spots: Array[Vector3] = []

# Where the cursor is on the surface under it.
var _cursor: Vector3 = Vector3.INF
var _cursor_normal: Vector3 = Vector3.UP

var _last_camera: Camera3D = null
var _last_screen_pos: Vector2 = Vector2.ZERO


func _ensure_scene_root() -> Node:
	var root: Node = EditorInterface.get_edited_scene_root()
	if root != null:
		return root
	root = Node3D.new()
	root.name = "Node3D"
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.add_child(root)
	root.owner = root
	EditorInterface.edit_node(root)
	return root


func is_active() -> bool:
	return _state != DrawState.IDLE


func get_state() -> int:
	return _state


func get_shape_name() -> String:
	return _shape_name


func get_drawn_width() -> float:
	return _drawn_width


func get_drawn_depth() -> float:
	return _drawn_depth


func get_drawn_height() -> float:
	return _drawn_height


func get_extra_params() -> Dictionary:
	return _extra_params


func set_extra_param(key: String, value: Variant) -> void:
	_extra_params[key] = value
	if is_active():
		_ghost_dirty = true


func set_align_to_surface(value: bool) -> void:
	if _align_to_surface == value:
		return
	_align_to_surface = value
	if is_active() and _last_camera != null:
		_update_placement(_last_camera, _last_screen_pos)
		_ghost_dirty = true


func set_parent_mode(mode: int) -> void:
	_parent_mode = mode


func start(
		shape_name: String,
		plugin: EditorPlugin,
		align_to_surface: bool,
		_camera: Camera3D = null,
		_screen_pos: Vector2 = Vector2.ZERO,
		edited_node: GoBuildMeshInstance = null,
) -> void:
	cancel()
	_shape_name = shape_name
	_plugin = plugin
	_align_to_surface = align_to_surface
	_scene_root = _ensure_scene_root()
	_edited_node = edited_node
	_extra_params = _CATALOG_SCRIPT.default_non_drawable_params(shape_name)
	_drawn_width = 0.0
	_drawn_depth = 0.0
	_drawn_height = 0.0
	_drag_dir_x = 1.0
	_drag_dir_z = 1.0
	_state = DrawState.POSITION
	_last_drawn_key = ""
	_last_topology_key = ""
	_last_edge_count = -1
	_ghost_base_mesh = null
	_ensure_ghost_material()


func start_at_position(
		shape_name: String,
		plugin: EditorPlugin,
		align_to_surface: bool,
		camera: Camera3D,
		screen_pos: Vector2,
		edited_node: GoBuildMeshInstance = null,
) -> void:
	cancel()
	_shape_name = shape_name
	_plugin = plugin
	_align_to_surface = align_to_surface
	_scene_root = _ensure_scene_root()
	_edited_node = edited_node
	_extra_params = _CATALOG_SCRIPT.default_non_drawable_params(shape_name)
	_drawn_width = 0.0
	_drawn_depth = 0.0
	_drawn_height = 0.0
	_drag_dir_x = 1.0
	_drag_dir_z = 1.0
	_state = DrawState.POSITION
	_last_drawn_key = ""
	_last_topology_key = ""
	_last_edge_count = -1
	_ghost_base_mesh = null
	_ensure_ghost_material()
	_last_camera = camera
	_last_screen_pos = screen_pos
	_update_placement(camera, screen_pos)
	_ghost_dirty = true


func cancel() -> void:
	_remove_ghost()
	_clear_polygon_vertex_markers()
	_state = DrawState.IDLE
	_shape_name = ""
	_extra_params = {}
	_drawn_width = 0.0
	_drawn_depth = 0.0
	_drawn_height = 0.0
	_drag_dir_x = 1.0
	_drag_dir_z = 1.0
	_polygon_points.clear()
	_bend_spots.clear()
	_plan = GoBuildWallPlan.new()
	_let_go()
	_anchor_world = Vector3.ZERO
	_hit_normal = Vector3.UP
	_hit_parent = null
	_hit_did_hit = false
	_surface_basis = Basis.IDENTITY
	_last_camera = null
	_cursor = Vector3.INF
	_last_screen_pos = Vector2.ZERO
	_last_drawn_key = ""
	_last_topology_key = ""
	_last_edge_count = -1
	_ghost_base_mesh = null


func handle_input(camera: Camera3D, event: InputEvent) -> int:
	if _state == DrawState.IDLE:
		return 0
	if event is InputEventKey:
		return 1 if handle_key(event as InputEventKey) else 0
	if _MAPPING_SCRIPT.needs_plan_step(_shape_name):
		if _raises_points(event):
			_raise_points(camera, event as InputEventMouseButton)
			return 1
		if _moves_camera(event):
			return 0
	_last_camera = camera
	if event is InputEventMouseMotion:
		_handle_mouse_motion(camera, event as InputEventMouseMotion)
		return 1
	if event is InputEventMouseButton:
		var result := _handle_mouse_button(camera, event as InputEventMouseButton)
		if result:
			return 1
		return 0
	return 0


## Whether it was one of the keys of the current step.
func handle_key(key: InputEventKey) -> bool:
	if _state == DrawState.IDLE or not key.pressed or key.echo:
		return false
	var pressed: Key = key.get_keycode_with_modifiers()
	if pressed == KEY_ESCAPE:
		if _is_dragging:
			_plan.undo()
			_let_go()
			_on_plan_changed()
		else:
			cancel()
		return true
	var is_enter: bool = pressed == KEY_ENTER or pressed == KEY_KP_ENTER
	if _state == DrawState.POLYGON and is_enter and _polygon_points.size() >= 3:
		_close_polygon_and_advance()
		return true
	return _state == DrawState.PLAN and _handle_plan_key(pressed, is_enter)


func _handle_plan_key(pressed: Key, is_enter: bool) -> bool:
	if _is_holding():
		return true
	if is_enter:
		if _plan.has_walls():
			_commit_shape()
		return true
	match pressed:
		KEY_SPACE:
			_plan.end_line()
		KEY_BACKSPACE, KEY_DELETE:
			_plan.remove_point()
		KEY_MASK_CTRL | KEY_Z, KEY_MASK_META | KEY_Z:
			_plan.undo()
		_:
			return false
	_on_plan_changed()
	return true


func _on_plan_changed() -> void:
	_ghost_dirty = true
	if _plan.lines.is_empty():
		_state = DrawState.POSITION
		_hide_ghost()
	else:
		_anchor_world = _plan.lines[0][0]


## A floor plan can be larger than the view, so looking around has to work meanwhile.
static func _moves_camera(event: InputEvent) -> bool:
	const BUTTONS: int = MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE
	if event is InputEventMouseButton:
		return (event as InputEventMouseButton).button_index != MOUSE_BUTTON_LEFT
	return event is InputEventMouse and (event as InputEventMouse).button_mask & BUTTONS != 0


## Shift with the middle button, as in s&box, moves the view in Godot.
static func _raises_points(event: InputEvent) -> bool:
	return event is InputEventMouseButton and event.shift_pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]


## Raise or lower the held point, or else the points that follow, by one step of the grid.
func _raise_points(camera: Camera3D, event: InputEventMouseButton) -> void:
	if not event.pressed:
		return
	var step: float = grid.size()
	var steps: int = 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1
	if not _held_places.is_empty():
		if not _is_dragging:
			_begin_plan_drag()
		var point: Vector3 = _plan.lines[_held_places[0].x][_held_places[0].y]
		point.y = _floor_y + snappedf(point.y - _floor_y + steps * step, step)
		_plan.move_point(_held_places, point)
		_held_offset = camera.unproject_position(point) - event.position
		_on_plan_changed()
		return
	var offset: float = snappedf(_ground_offset() + steps * step, step)
	set_extra_param("ground_offset", offset)
	number_changed.emit("ground_offset", offset)


func _ground_offset() -> float:
	return float(_extra_params.get("ground_offset", 0.0))


## Where to show the grid, as a point and the normal of the plane, or empty.
func grid_spot(view: Vector3) -> Array[Vector3]:
	match _state:
		DrawState.POSITION, DrawState.POLYGON, DrawState.PLAN:
			if _cursor.is_finite():
				return [_cursor, _cursor_normal]
		DrawState.BASE:
			return [_anchor_world, _hit_normal]
		DrawState.HEIGHT:
			var up: Vector3 = _surface_basis.y if _align_to_surface else Vector3.UP
			if _TRANSFORM_HELPERS_SCRIPT.is_along_grid(up):
				return [_anchor_world, _TRANSFORM_HELPERS_SCRIPT.facing_axis(view, up)]
			return [_anchor_world, _hit_normal]
	return []


func build_state_label(shift_held: bool, ctrl_held: bool) -> String:
	return "%s | %s" % [
			_OVERLAY_SCRIPT.state_label(_shape_name, _state, shift_held, ctrl_held), grid.hint()]


func build_dims_label() -> String:
	return _OVERLAY_SCRIPT.dims_label(
		_shape_name, _state, _drawn_width, _drawn_depth, _drawn_height)


# ---------------------------------------------------------------------------
# Input handlers
# ---------------------------------------------------------------------------

func _handle_mouse_motion(camera: Camera3D, event: InputEventMouseMotion) -> void:
	var screen_pos: Vector2 = event.position
	_last_screen_pos = screen_pos
	_last_camera = camera
	match _state:
		DrawState.POSITION:
			_update_placement(camera, screen_pos)
			_update_crosshair()
			_ghost_dirty = true
		DrawState.BASE:
			_update_base(camera, screen_pos, Input.is_key_pressed(KEY_SHIFT),
					Input.is_key_pressed(KEY_CTRL))
			_ghost_dirty = true
		DrawState.HEIGHT:
			_update_height(camera, screen_pos, Input.is_key_pressed(KEY_SHIFT),
					Input.is_key_pressed(KEY_CTRL))
			_ghost_dirty = true
		DrawState.POLYGON:
			_ghost_dirty = true
		DrawState.PLAN:
			_ghost_dirty = true
			if _is_holding():
				_drag_plan(camera, event)


func _handle_mouse_button(camera: Camera3D, event: InputEventMouseButton) -> bool:
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		cancel()
		return true
	if event.button_index != MOUSE_BUTTON_LEFT:
		return false
	if _MAPPING_SCRIPT.needs_plan_step(_shape_name):
		if event.pressed:
			_press_plan(camera, event.position)
		elif _is_holding():
			var was_moved: bool = _is_dragging
			_let_go()
			if not was_moved:
				_add_plan_point(camera, event.position)
	elif event.pressed:
		_click(camera, event.position)
	return true


## End the current step.  A step that has no size yet goes on, so a double click is harmless.
func _click(camera: Camera3D, screen_pos: Vector2) -> void:
	match _state:
		DrawState.POSITION:
			_anchor_world = _current_hit_pos(camera, screen_pos)
			_update_placement(camera, screen_pos)
			_drawn_height = 0.0
			_hide_ghost()
			if _MAPPING_SCRIPT.needs_polygon_step(_shape_name):
				_state = DrawState.POLYGON
				_polygon_points.clear()
				_polygon_points.append(_anchor_world)
			else:
				_state = DrawState.BASE
				_drawn_width = 0.0
				_drawn_depth = 0.0
				_drag_dir_x = 1.0
				_drag_dir_z = 1.0
		DrawState.BASE:
			if _drawn_width == 0.0:
				return
			if not _MAPPING_SCRIPT.needs_height_step(_shape_name):
				_commit_shape()
				return
			_begin_height(camera, screen_pos)
		DrawState.POLYGON:
			var hit: Vector3 = _current_hit_pos(camera, screen_pos)
			if _polygon_points.size() >= 3:
				var screen_dist: float = camera.unproject_position(hit).distance_to(
					camera.unproject_position(_polygon_points[0]))
				if screen_dist < _polygon_close_threshold * 80.0:
					_close_polygon_and_advance()
					return
			_polygon_points.append(hit)
			_ghost_dirty = true
		DrawState.HEIGHT:
			if _drawn_height > 0.0:
				_commit_shape()


## Add a point, or take hold of the point or the middle of a wall that is there.  Whether
## that is a click or a drag shows later.
func _press_plan(camera: Camera3D, screen_pos: Vector2) -> void:
	# The click does not reach the viewport, so a field of the panel would keep the keys.
	if _plugin != null and _plugin.is_inside_tree():
		_plugin.get_viewport().gui_release_focus()
	if _state == DrawState.PLAN:
		_held_places = _plan.find_point(_plan_point(camera, screen_pos))
		if _held_places.is_empty():
			_held_wall = _wall_at(camera, screen_pos)
		_held_from = screen_pos
	if not _is_holding():
		_add_plan_point(camera, screen_pos)


func _drag_plan(camera: Camera3D, event: InputEventMouseMotion) -> void:
	if event.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
		_let_go()   # The button was released outside of the viewport.
		return
	if not _is_dragging:
		if event.position.distance_to(_held_from) < _DRAG_START_PIXELS:
			return
		_begin_plan_drag()
	if _held_wall == _NO_WALL:
		_plan.move_point(_held_places, _plan_point(camera, event.position + _held_offset))
	else:
		_bend_wall(camera, event.position)
	_on_plan_changed()


func _begin_plan_drag() -> void:
	_is_dragging = true
	_plan.begin_move()


## Bend the held wall to the mouse, or make it straight close to where its middle was.
func _bend_wall(camera: Camera3D, screen_pos: Vector2) -> void:
	var middle: Vector3 = _plan.middle(_held_wall)
	if _is_under(camera, screen_pos, middle):
		_plan.set_bend(_held_wall, Vector3.ZERO)
		return
	var spot: Vector3 = _floor_point(camera, screen_pos, middle.y)
	if spot.is_finite():
		_plan.set_bend(_held_wall, spot - middle)


## The wall with its middle at [param screen_pos], or [constant _NO_WALL].
func _wall_at(camera: Camera3D, screen_pos: Vector2) -> Vector2i:
	for wall: Vector2i in _plan.walls():
		if _is_under(camera, screen_pos, _plan.middle(wall) + _plan.bend(wall)):
			return wall
	return _NO_WALL


static func _is_under(camera: Camera3D, screen_pos: Vector2, point: Vector3) -> bool:
	return not camera.is_position_behind(point) and camera.unproject_position(point) \
			.distance_to(screen_pos) < _POINT_PICK_PIXELS


func _is_holding() -> bool:
	return _held_wall != _NO_WALL or not _held_places.is_empty()


func _let_go() -> void:
	_held_places = []
	_held_wall = _NO_WALL
	_held_offset = Vector2.ZERO
	_is_dragging = false


func _add_plan_point(camera: Camera3D, screen_pos: Vector2) -> void:
	var point: Vector3 = _plan_point(camera, screen_pos)
	if _state == DrawState.POSITION:
		_floor_y = point.y - _ground_offset()
		_update_placement(camera, screen_pos)
		_surface_basis = Basis.IDENTITY
		_anchor_world = point
		_hide_ghost()
		_state = DrawState.PLAN
	_plan.add_point(point)
	_on_plan_changed()


## The point of the floor plan at [param screen_pos]: one that is there already, or a new one
## on the grid, above the floor by the ground offset.  A point that is being moved does not
## count, and keeps its height.
func _plan_point(camera: Camera3D, screen_pos: Vector2) -> Vector3:
	for point: Vector3 in _plan.points(_held_places) if _is_dragging \
			else _plan.points():
		if _is_under(camera, screen_pos, point):
			return point
	if _state == DrawState.PLAN:
		var is_moving: bool = _is_dragging and not _held_places.is_empty()
		var held: Vector3 = _plan.last_point()
		if is_moving:
			held = _plan.lines[_held_places[0].x][_held_places[0].y]
		var spot: Vector3 = _floor_point(camera, screen_pos,
				held.y if is_moving else _floor_y + _ground_offset())
		return spot if spot.is_finite() else held
	var placement := _SHAPE_PLACEMENT_SCRIPT.find_placement(
			camera, screen_pos, _edited_node, _ghost)
	if placement == null:
		return Vector3.ZERO
	_cursor_normal = Vector3.UP
	_cursor = _snapped_to_plane(placement.world_pos, _cursor_normal)
	if _ground_offset() == 0.0:
		return _cursor
	var raised: Vector3 = _cursor + Vector3.UP * _ground_offset()
	var level_spot: Vector3 = _floor_point(camera, screen_pos, raised.y)
	return level_spot if level_spot.is_finite() else raised


## The point on the grid at [param screen_pos] and the height [param level], or
## [constant Vector3.INF] above the horizon, where there is no floor.
func _floor_point(camera: Camera3D, screen_pos: Vector2, level: float) -> Vector3:
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var hit: Variant = Plane(Vector3.UP, level).intersects_ray(
			origin, camera.project_ray_normal(screen_pos))
	if hit == null or origin.distance_to(hit) > _RAY_LENGTH:
		return Vector3.INF
	_cursor_normal = Vector3.UP
	_cursor = _snapped_to_plane(hit, _cursor_normal)
	_cursor.y = level   # Exactly, so that level walls are.
	return _cursor


func _snapped_to_plane(point: Vector3, normal: Vector3) -> Vector3:
	var step: float = grid.step(Input.is_key_pressed(KEY_CTRL))
	if step == 0.0:
		return point
	return _TRANSFORM_HELPERS_SCRIPT.snap_to_plane_grid(point, Plane(normal, point), step)


func _close_polygon_and_advance() -> void:
	if _polygon_points.size() < 3:
		return
	# Set anchor to the centroid of the polygon for height projection.
	var centroid: Vector3 = Vector3.ZERO
	for p: Vector3 in _polygon_points:
		centroid += p
	centroid /= float(_polygon_points.size())
	_anchor_world = centroid
	_begin_height(_last_camera, _last_screen_pos)


func _begin_height(camera: Camera3D, screen_pos: Vector2) -> void:
	_state = DrawState.HEIGHT
	_height_origin = _project_to_surface_plane(camera, screen_pos)
	_drawn_height = 0.0
	_last_drawn_key = ""
	_last_topology_key = ""
	_last_edge_count = -1


# ---------------------------------------------------------------------------
# Placement / raycast
# ---------------------------------------------------------------------------

func _update_placement(camera: Camera3D, screen_pos: Vector2) -> void:
	var edited: GoBuildMeshInstance = _edited_node
	var placement := _SHAPE_PLACEMENT_SCRIPT.find_placement(
			camera, screen_pos, edited, _ghost)
	if placement != null and placement.did_hit:
		_hit_did_hit = true
		_hit_parent = placement.parent
		_hit_normal = placement.hit_normal
	else:
		_hit_did_hit = false
		_hit_parent = null
		_hit_normal = Vector3.UP
	if _align_to_surface:
		_surface_basis = _SHAPE_PLACEMENT_SCRIPT._align_y_to_normal(_hit_normal)
	else:
		_surface_basis = Basis.IDENTITY


func _current_hit_pos(camera: Camera3D, screen_pos: Vector2) -> Vector3:
	var edited: GoBuildMeshInstance = _edited_node
	var placement := _SHAPE_PLACEMENT_SCRIPT.find_placement(
			camera, screen_pos, edited, _ghost)
	if placement == null:
		return Vector3.ZERO
	_cursor_normal = placement.hit_normal
	_cursor = _snapped_to_plane(placement.world_pos, _cursor_normal)
	return _cursor


func _project_to_surface_plane(camera: Camera3D, screen_pos: Vector2) -> Vector3:
	var ray_origin: Vector3 = camera.project_ray_origin(screen_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(screen_pos)
	var plane := Plane(_hit_normal, _anchor_world)
	var hit := plane.intersects_ray(ray_origin, ray_dir)
	if hit != null:
		return hit
	return _anchor_world


## How far above [member _height_origin] the cursor is, so that the point under it follows it.
func _project_height(camera: Camera3D, screen_pos: Vector2) -> float:
	var normal_dir: Vector3 = _surface_basis.y if _align_to_surface else Vector3.UP
	# Facing the camera, but upright, or the height would not keep up with the cursor.
	var plane_normal: Vector3 = camera.global_basis.z.slide(normal_dir)
	if plane_normal.length() < 0.05:
		plane_normal = camera.global_basis.x
	var plane := Plane(plane_normal.normalized(), _height_origin)
	var ray_origin: Vector3 = camera.project_ray_origin(screen_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(screen_pos)
	var hit := plane.intersects_ray(ray_origin, ray_dir)
	if hit == null:
		return _drawn_height
	var diff: Vector3 = (hit as Vector3) - _height_origin
	var h: float = diff.dot(normal_dir)
	if h < _MIN_DIM:
		h = _MIN_DIM
	return h


# ---------------------------------------------------------------------------
# Base and height computation
# ---------------------------------------------------------------------------

func _update_base(
		camera: Camera3D,
		screen_pos: Vector2,
		shift_held: bool,
		ctrl_held: bool,
) -> void:
	var target: Vector3 = _project_to_surface_plane(camera, screen_pos)
	var diff: Vector3 = target - _anchor_world
	if diff.is_zero_approx():
		return
	var right: Vector3 = _surface_basis.x if _align_to_surface else Vector3.RIGHT
	var fwd: Vector3 = -_surface_basis.z if _align_to_surface else Vector3.FORWARD
	var signed_w: float = diff.dot(right)
	var signed_d: float = diff.dot(fwd)
	var w: float = absf(signed_w)
	var d: float = absf(signed_d)
	if w < _MIN_DIM and d < _MIN_DIM:
		return
	if shift_held:
		var m: float = maxf(w, d)
		w = m
		d = m
	_drag_dir_x = signf(signed_w) if not is_zero_approx(signed_w) else 1.0
	_drag_dir_z = signf(signed_d) if not is_zero_approx(signed_d) else 1.0
	var step: float = grid.step(ctrl_held)
	_drawn_width = _snapped_length(right * _drag_dir_x, w, step)
	_drawn_depth = _snapped_length(fwd * _drag_dir_z, d, step)


## [param length], measured from the anchor, or as near to it as the grid allows.  Never zero.
func _snapped_length(direction: Vector3, length: float, step: float) -> float:
	if step == 0.0:
		return maxf(length, _MIN_DIM)
	var snapped_length: float = _TRANSFORM_HELPERS_SCRIPT.snap_move(
			_anchor_world, direction * length, [direction], step).dot(direction)
	return snapped_length if snapped_length > _MIN_DIM else snapped_length + step


func _update_height(
		camera: Camera3D,
		screen_pos: Vector2,
		shift_held: bool,
		ctrl_held: bool,
) -> void:
	var h: float = _project_height(camera, screen_pos)
	if not _MAPPING_SCRIPT.needs_polygon_step(_shape_name) and shift_held:
		var m: float = maxf(_drawn_width, _drawn_depth)
		h = m
	_drawn_height = _snapped_length(
			_surface_basis.y if _align_to_surface else Vector3.UP, h, grid.step(ctrl_held))


# ---------------------------------------------------------------------------
# Flush offset — positions shape so it sits on the surface
# ---------------------------------------------------------------------------

## Compute the offset from the anchor point to the shape origin so the
## shape sits flush on the surface (bottom face touching the surface).
##
## In our convention, [member _surface_basis].y points outward from the surface.
## The shape's local -Y face should touch the surface, so we push the origin
## along the outward normal by the distance from origin to the -Y face.
func _compute_draw_offset(aabb: AABB) -> Vector3:
	var bottom_dist: float = maxf(0.0, -aabb.position.y)
	if _align_to_surface:
		return _surface_basis.y * bottom_dist
	return Vector3.UP * bottom_dist


## Compute the offset that positions the mesh so the AABB edge on the anchor
## side aligns with the anchor point.  This accounts for shapes whose local
## origin is not at the AABB center (e.g. arch, which is centered horizontally
## but offset vertically).
##
## Uses the ghost's basis to transform local AABB offsets to world space.
## The drag direction determines which edge of the AABB aligns with the anchor:
## positive drag → the min edge aligns (shape extends in the positive direction).
## For Z, the drag direction uses "fwd" (toward camera = -Z), so a positive
## _drag_dir_z means the user dragged toward the camera (-Z world), and the
## shape should extend in that direction. Since local +Z maps to world +Z
## (opposite to fwd on flat ground), the Z condition is inverted relative
## to X.
func _compute_center_offset(aabb: AABB) -> Vector3:
	var basis: Basis = _surface_basis if _align_to_surface else Basis.IDENTITY
	var neg_x_local: float
	if _drag_dir_x >= 0.0:
		neg_x_local = -aabb.position.x
	else:
		neg_x_local = -(aabb.position.x + aabb.size.x)
	var neg_z_local: float
	if _drag_dir_z < 0.0:
		neg_z_local = -aabb.position.z
	else:
		neg_z_local = -(aabb.position.z + aabb.size.z)
	return basis * Vector3(neg_x_local, 0.0, neg_z_local)


# ---------------------------------------------------------------------------
# Ghost management
# ---------------------------------------------------------------------------

func _ensure_ghost_material() -> void:
	if _ghost_material != null:
		return
	_ghost_material = StandardMaterial3D.new()
	_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_material.albedo_color = Color(0.4, 0.85, 1.0, 0.15)
	_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_material.no_depth_test = true
	_ghost_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ghost_edge_material = StandardMaterial3D.new()
	_ghost_edge_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_edge_material.albedo_color = Color(0.55, 0.92, 1.0, 0.85)
	_ghost_edge_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_edge_material.no_depth_test = true
	_crosshair_material = StandardMaterial3D.new()
	_crosshair_material.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	_crosshair_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_crosshair_material.no_depth_test = true
	_ghost_aabb_material = StandardMaterial3D.new()
	_ghost_aabb_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_aabb_material.albedo_color = Color(1.0, 0.84, 0.0, 0.6)
	_ghost_aabb_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_aabb_material.no_depth_test = true
	_first_vertex_material = StandardMaterial3D.new()
	_first_vertex_material.albedo_color = Color(0.2, 1.0, 0.4, 1.0)
	_first_vertex_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_first_vertex_material.no_depth_test = true
	_vertex_material = StandardMaterial3D.new()
	_vertex_material.albedo_color = Color(0.55, 0.92, 1.0, 1.0)
	_vertex_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_vertex_material.no_depth_test = true
	# Drawn with the walls, but after them.
	for material: StandardMaterial3D in [_first_vertex_material, _vertex_material]:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.render_priority = 1
	_bend_material = _vertex_material.duplicate()
	_bend_material.albedo_color = Color(1.0, 0.65, 0.2, 1.0)


## Call from the plugin's _process to flush pending ghost updates.
## Coalesces multiple mouse-motion events per frame into a single rebuild.
func tick() -> void:
	if not _ghost_dirty:
		return
	_ghost_dirty = false
	_refresh_ghost()
	_update_crosshair()


func _update_crosshair() -> void:
	if _crosshair == null or not is_instance_valid(_crosshair):
		if _state == DrawState.POSITION:
			_ensure_crosshair()
		else:
			return
		if _crosshair == null or not is_instance_valid(_crosshair):
			return
	if _state != DrawState.POSITION:
		_crosshair.visible = false
		return
	var pos: Vector3 = _get_current_ghost_pos()
	_crosshair.global_position = pos
	if _align_to_surface and not _surface_basis.is_equal_approx(Basis.IDENTITY):
		_crosshair.global_basis = _surface_basis
	else:
		_crosshair.global_basis = Basis.IDENTITY
	_crosshair.visible = true


func _ensure_crosshair() -> void:
	if _crosshair != null and is_instance_valid(_crosshair):
		return
	if _scene_root == null:
		return
	_ensure_ghost_material()
	var s: float = _CROSSHAIR_SIZE
	var positions := PackedVector3Array([
		Vector3(-s, 0.0, 0.0), Vector3(s, 0.0, 0.0),
		Vector3(0.0, -s, 0.0), Vector3(0.0, s, 0.0),
		Vector3(0.0, 0.0, -s), Vector3(0.0, 0.0, s),
	])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	var line_mesh := ArrayMesh.new()
	line_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_crosshair = MeshInstance3D.new()
	_crosshair.name = "DrawCrosshair"
	_crosshair.mesh = line_mesh
	_crosshair.material_override = _crosshair_material
	_crosshair.owner = null
	_crosshair.visible = false
	_scene_root.add_child(_crosshair, true)


func _refresh_ghost() -> void:
	if _shape_name.is_empty():
		return
	if _state == DrawState.POSITION:
		_update_crosshair()
		return
	if _state == DrawState.POLYGON:
		_refresh_polygon_ghost()
		return
	if _state == DrawState.PLAN:
		_refresh_plan_ghost()
		return
	if _MAPPING_SCRIPT.needs_polygon_step(_shape_name) and _state == DrawState.HEIGHT:
		_refresh_polygon_height_ghost()
		return
	if _state == DrawState.BASE and _drawn_width < _MIN_DIM and _drawn_depth < _MIN_DIM:
		_hide_ghost()
		return
	var params: Dictionary = _MAPPING_SCRIPT.build_params(
		_shape_name, _drawn_width, _drawn_depth, _drawn_height, _extra_params)
	var ellipsoid_scale: Vector3 = Vector3.ONE
	if _MAPPING_SCRIPT.needs_ellipsoid_scale(_shape_name):
		ellipsoid_scale = _MAPPING_SCRIPT.ellipsoid_scale(params)
		params = _MAPPING_SCRIPT.clean_drawn_params(params)
	var full_key: String = _shape_name + "|" + str(_extra_params.hash()) + "|" \
			+ str(snappedf(_drawn_width, _DIM_SNAP)) + "|" \
			+ str(snappedf(_drawn_depth, _DIM_SNAP)) + "|" \
			+ str(snappedf(_drawn_height, _DIM_SNAP)) + "|" \
			+ str(ellipsoid_scale)
	var topology_key: String = _shape_name + "|" + str(_extra_params.hash())
	var scale: Vector3 = _compute_ghost_scale(ellipsoid_scale)
	var scaled_aabb: AABB = _compute_scaled_aabb(scale)
	if full_key == _last_drawn_key and _ghost != null and is_instance_valid(_ghost):
		if _ghost_base_mesh != null:
			_position_ghost_from_aabb(scaled_aabb)
			_ghost.scale = scale
			if _ghost_edges != null and is_instance_valid(_ghost_edges):
				_ghost_edges.global_transform = _ghost.global_transform
			_show_ghost_aabb()
		else:
			_position_ghost(ellipsoid_scale)
		return
	_last_drawn_key = full_key
	var mesh: GoBuildMesh = _CATALOG_SCRIPT.build_mesh(_shape_name, params)
	if mesh == null:
		return
	_ghost_base_mesh = mesh
	_ensure_ghost()
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.go_build_mesh = mesh
	_ghost.bake_in_place()
	var topology_changed: bool = (topology_key != _last_topology_key)
	if topology_changed:
		_refresh_ghost_edges(mesh)
		_last_topology_key = topology_key
	else:
		_refresh_ghost_edge_positions(mesh)
	_position_ghost(ellipsoid_scale)


func _compute_ghost_scale(ellipsoid_scale: Vector3) -> Vector3:
	if _MAPPING_SCRIPT.needs_ellipsoid_scale(_shape_name):
		return ellipsoid_scale
	if _ghost_base_mesh == null:
		return Vector3.ONE
	var base_aabb: AABB = _ghost_base_mesh.compute_aabb()
	var sx: float = _drawn_width / maxf(base_aabb.size.x, _MIN_DIM)
	var sy: float = _drawn_height / maxf(base_aabb.size.y, _MIN_DIM)
	var sz: float = _drawn_depth / maxf(base_aabb.size.z, _MIN_DIM)
	if _MAPPING_SCRIPT.is_radial(_shape_name):
		var m: float = maxf(sx, sz)
		sx = m
		sz = m
	return Vector3(sx, sy, sz)


func _compute_scaled_aabb(scale: Vector3) -> AABB:
	if _ghost_base_mesh == null:
		return AABB()
	var base_aabb: AABB = _ghost_base_mesh.compute_aabb()
	return AABB(base_aabb.position * scale, base_aabb.size * scale)


func _show_ghost_aabb() -> void:
	if _ghost == null or not is_instance_valid(_ghost):
		return
	if _ghost_aabb == null or not is_instance_valid(_ghost_aabb):
		return
	_ghost_aabb.global_position = _ghost.global_position
	_ghost_aabb.global_basis = _ghost.global_basis.orthonormalized()
	_ghost_aabb.visible = true


func _ensure_ghost() -> void:
	if _ghost != null and is_instance_valid(_ghost):
		return
	if _scene_root == null:
		return
	_ghost = GoBuildMeshInstance.new()
	_ghost.use_collision = false
	_ghost.name = _CATALOG_SCRIPT.node_name(_shape_name) + "DrawGhost"
	_ghost.material_override = _ghost_material
	_ghost.owner = null
	_ghost.visible = false
	_scene_root.add_child(_ghost, true)
	_ghost_edges = MeshInstance3D.new()
	_ghost_edges.name = "DrawGhostEdges"
	_ghost_edges.material_override = _ghost_edge_material
	_ghost_edges.owner = null
	_ghost_edges.visible = false
	_scene_root.add_child(_ghost_edges, true)
	_ghost_aabb = MeshInstance3D.new()
	_ghost_aabb.name = "DrawGhostAABB"
	_ghost_aabb.material_override = _ghost_aabb_material
	_ghost_aabb.owner = null
	_ghost_aabb.visible = false
	_scene_root.add_child(_ghost_aabb, true)


func _refresh_ghost_aabb(scaled_aabb: AABB) -> void:
	if _ghost_aabb == null or not is_instance_valid(_ghost_aabb):
		return
	var p: Vector3 = scaled_aabb.position
	var s: Vector3 = scaled_aabb.size
	var positions := PackedVector3Array([
		p, Vector3(p.x + s.x, p.y, p.z),
		Vector3(p.x + s.x, p.y, p.z), Vector3(p.x + s.x, p.y, p.z + s.z),
		Vector3(p.x + s.x, p.y, p.z + s.z), Vector3(p.x, p.y, p.z + s.z),
		Vector3(p.x, p.y, p.z + s.z), p,
		p, Vector3(p.x, p.y + s.y, p.z),
		Vector3(p.x, p.y + s.y, p.z), Vector3(p.x + s.x, p.y + s.y, p.z),
		Vector3(p.x + s.x, p.y + s.y, p.z), Vector3(p.x + s.x, p.y, p.z),
		Vector3(p.x, p.y + s.y, p.z), Vector3(p.x, p.y + s.y, p.z + s.z),
		Vector3(p.x, p.y + s.y, p.z + s.z), Vector3(p.x, p.y, p.z + s.z),
		Vector3(p.x, p.y + s.y, p.z + s.z), Vector3(p.x + s.x, p.y + s.y, p.z + s.z),
		Vector3(p.x + s.x, p.y + s.y, p.z + s.z), Vector3(p.x + s.x, p.y + s.y, p.z),
		Vector3(p.x + s.x, p.y + s.y, p.z), Vector3(p.x + s.x, p.y, p.z),
		Vector3(p.x, p.y, p.z + s.z), Vector3(p.x, p.y + s.y, p.z + s.z),
		Vector3(p.x + s.x, p.y, p.z + s.z), Vector3(p.x + s.x, p.y + s.y, p.z + s.z),
	])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	var aabb_mesh := ArrayMesh.new()
	aabb_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_ghost_aabb.mesh = aabb_mesh
	_ghost_aabb.scale = Vector3.ONE


func _refresh_ghost_edges(mesh: GoBuildMesh) -> void:
	if _ghost_edges == null or not is_instance_valid(_ghost_edges):
		return
	var positions: PackedVector3Array = []
	var count: int = mesh.edges.size()
	positions.resize(count * 2)
	var i: int = 0
	for edge: GoBuildEdge in mesh.edges:
		positions[i] = mesh.vertices[edge.vertex_a]
		positions[i + 1] = mesh.vertices[edge.vertex_b]
		i += 2
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	var edge_mesh := ArrayMesh.new()
	edge_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_ghost_edges.mesh = edge_mesh
	_last_edge_count = count


func _refresh_ghost_edge_positions(mesh: GoBuildMesh) -> void:
	if _ghost_edges == null or not is_instance_valid(_ghost_edges):
		return
	var am := _ghost_edges.mesh as ArrayMesh
	if am == null or am.get_surface_count() == 0:
		_refresh_ghost_edges(mesh)
		return
	var count: int = mesh.edges.size()
	if count != _last_edge_count:
		_refresh_ghost_edges(mesh)
		return
	var positions: PackedVector3Array = []
	positions.resize(count * 2)
	var i: int = 0
	for edge: GoBuildEdge in mesh.edges:
		positions[i] = mesh.vertices[edge.vertex_a]
		positions[i + 1] = mesh.vertices[edge.vertex_b]
		i += 2
	am.surface_update_vertex_region(0, 0, positions.to_byte_array())


func _position_ghost(ellipsoid_scale: Vector3) -> void:
	if _ghost == null or not is_instance_valid(_ghost):
		return
	if not _ghost.is_inside_tree():
		return
	var aabb: AABB = _ghost.go_build_mesh.compute_aabb() if _ghost.go_build_mesh != null \
			else AABB()
	var scaled_aabb: AABB = AABB(
		aabb.position * ellipsoid_scale,
		aabb.size * ellipsoid_scale)
	_position_ghost_from_aabb(scaled_aabb)
	_ghost.scale = ellipsoid_scale
	_ghost.visible = true
	if _ghost_edges != null and is_instance_valid(_ghost_edges):
		_ghost_edges.global_transform = _ghost.global_transform
		_ghost_edges.visible = true
	_refresh_ghost_aabb(scaled_aabb)
	_ghost_aabb.global_position = _ghost.global_position
	_ghost_aabb.global_basis = _ghost.global_basis.orthonormalized()
	_ghost_aabb.visible = true


func _position_ghost_from_aabb(scaled_aabb: AABB) -> void:
	var draw_offset: Vector3 = _compute_draw_offset(scaled_aabb)
	var anchor: Vector3 = _anchor_world
	var center_offset: Vector3 = _compute_center_offset(scaled_aabb)
	_ghost.global_position = anchor + draw_offset + center_offset
	if not _surface_basis.is_equal_approx(Basis.IDENTITY):
		_ghost.global_basis = _surface_basis
	else:
		_ghost.global_basis = Basis.IDENTITY


func _get_current_ghost_pos() -> Vector3:
	if _last_camera == null:
		return Vector3.ZERO
	if _MAPPING_SCRIPT.needs_plan_step(_shape_name):
		return _plan_point(_last_camera, _last_screen_pos)
	return _current_hit_pos(_last_camera, _last_screen_pos)


func _remove_ghost() -> void:
	if _ghost != null and is_instance_valid(_ghost):
		var parent := _ghost.get_parent()
		if parent != null:
			parent.remove_child(_ghost)
		_ghost.queue_free()
	_ghost = null
	if _ghost_edges != null and is_instance_valid(_ghost_edges):
		var parent := _ghost_edges.get_parent()
		if parent != null:
			parent.remove_child(_ghost_edges)
		_ghost_edges.queue_free()
	_ghost_edges = null
	_last_edge_count = -1
	if _ghost_aabb != null and is_instance_valid(_ghost_aabb):
		var parent := _ghost_aabb.get_parent()
		if parent != null:
			parent.remove_child(_ghost_aabb)
		_ghost_aabb.queue_free()
	_ghost_aabb = null
	if _crosshair != null and is_instance_valid(_crosshair):
		var parent := _crosshair.get_parent()
		if parent != null:
			parent.remove_child(_crosshair)
		_crosshair.queue_free()
	_crosshair = null
	_clear_polygon_vertex_markers()


func _hide_ghost() -> void:
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.visible = false
	if _ghost_edges != null and is_instance_valid(_ghost_edges):
		_ghost_edges.visible = false
	if _ghost_aabb != null and is_instance_valid(_ghost_aabb):
		_ghost_aabb.visible = false
	if _crosshair != null and is_instance_valid(_crosshair):
		_crosshair.visible = false
	for marker: MeshInstance3D in _polygon_vertex_markers:
		if is_instance_valid(marker):
			marker.visible = false


# ---------------------------------------------------------------------------
# Polygon ghost preview
# ---------------------------------------------------------------------------

func _refresh_polygon_ghost() -> void:
	if _polygon_points.size() < 1:
		_hide_ghost()
		_clear_polygon_vertex_markers()
		return
	_ensure_ghost()
	if _ghost == null or not is_instance_valid(_ghost):
		return
	# Build edge lines: placed edges + preview edge to cursor + closing preview
	var line_positions: PackedVector3Array = []
	if _polygon_points.size() >= 2:
		for i: int in _polygon_points.size() - 1:
			line_positions.append(_polygon_points[i])
			line_positions.append(_polygon_points[i + 1])
		line_positions.append(_polygon_points[_polygon_points.size() - 1])
		line_positions.append(_polygon_points[0])
	# Preview: line from last vertex to cursor position
	if _polygon_points.size() >= 1 and _last_camera != null:
		var cursor_pos: Vector3 = _current_hit_pos(_last_camera, _last_screen_pos)
		line_positions.append(_polygon_points[_polygon_points.size() - 1])
		line_positions.append(cursor_pos)
		# Preview closing line from cursor to first vertex (when ≥ 2 points placed)
		if _polygon_points.size() >= 2:
			line_positions.append(cursor_pos)
			line_positions.append(_polygon_points[0])
	if line_positions.size() > 0:
		var line_arrays: Array = []
		line_arrays.resize(Mesh.ARRAY_MAX)
		line_arrays[Mesh.ARRAY_VERTEX] = line_positions
		var line_mesh := ArrayMesh.new()
		line_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, line_arrays)
		if _ghost_edges == null or not is_instance_valid(_ghost_edges):
			_ghost_edges = MeshInstance3D.new()
			_ghost_edges.name = "DrawGhostEdges"
			_ghost_edges.material_override = _ghost_edge_material
			_ghost_edges.owner = null
			_ghost_edges.visible = false
			_scene_root.add_child(_ghost_edges, true)
		_ghost_edges.mesh = line_mesh
		_ghost_edges.global_position = Vector3.ZERO
		_ghost_edges.visible = true
	# Show vertex markers
	_update_polygon_vertex_markers()
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.visible = false
	if _ghost_aabb != null and is_instance_valid(_ghost_aabb):
		_ghost_aabb.visible = false


func _update_polygon_vertex_markers() -> void:
	_ensure_ghost_material()
	# Remove excess markers
	var spots: Array[Vector3] = _polygon_points + _bend_spots
	while _polygon_vertex_markers.size() > spots.size():
		var marker: MeshInstance3D = _polygon_vertex_markers.pop_back()
		if is_instance_valid(marker):
			marker.get_parent().remove_child(marker)
			marker.queue_free()
	# Create or update markers
	var s: float = 0.04
	var first_s: float = 0.06
	for i: int in spots.size():
		var is_first: bool = (i == 0)
		var material: Material = _first_vertex_material if is_first \
				else _vertex_material if i < _polygon_points.size() else _bend_material
		var size: float = first_s if is_first else s
		if i >= _polygon_vertex_markers.size():
			var box_mesh := ArrayMesh.new()
			var positions := PackedVector3Array([
				Vector3(-size, -size, -size), Vector3(size, -size, -size),
				Vector3(size, size, -size), Vector3(-size, size, -size),
				Vector3(-size, -size, size), Vector3(size, -size, size),
				Vector3(size, size, size), Vector3(-size, size, size),
			])
			var indices := PackedInt32Array([
				0,1,2, 0,2,3, 4,6,5, 4,7,6,
				0,4,5, 0,5,1, 1,5,6, 1,6,2,
				3,2,6, 3,6,7, 0,3,7, 0,7,4,
			])
			var arrays: Array = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = positions
			arrays[Mesh.ARRAY_INDEX] = indices
			box_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var marker := MeshInstance3D.new()
			marker.name = "PolygonVertex%d" % i
			marker.mesh = box_mesh
			marker.material_override = material
			marker.owner = null
			_scene_root.add_child(marker, true)
			marker.global_position = spots[i]
			_polygon_vertex_markers.append(marker)
		else:
			var marker: MeshInstance3D = _polygon_vertex_markers[i]
			if is_instance_valid(marker):
				marker.material_override = material
				marker.global_position = spots[i]
				marker.visible = true
		if _last_camera != null and is_instance_valid(_polygon_vertex_markers[i]):
			# Far away they would be too small to see.
			_polygon_vertex_markers[i].scale = Vector3.ONE * maxf(1.0, _MARKER_GROWTH
					* _last_camera.global_position.distance_to(spots[i]))


func _clear_polygon_vertex_markers() -> void:
	for marker: MeshInstance3D in _polygon_vertex_markers:
		if is_instance_valid(marker):
			marker.get_parent().remove_child(marker)
			marker.queue_free()
	_polygon_vertex_markers.clear()


func get_polygon_points() -> Array[Vector3]:
	return _polygon_points


func _refresh_polygon_height_ghost() -> void:
	if _polygon_points.size() < 3 or _drawn_height < _MIN_DIM:
		_hide_ghost()
		return
	_ensure_ghost()
	if _ghost == null or not is_instance_valid(_ghost):
		return
	var params: Dictionary = {
		"polygon_points": _polygon_points.duplicate(),
		"height": _drawn_height,
		"cap_bottom": _extra_params.get("cap_bottom", true),
		"cap_top": _extra_params.get("cap_top", true),
	}
	params = _CATALOG_SCRIPT.normalise_params(_shape_name, params)
	# Pass the surface normal so the extrusion goes away from the surface,
	# not into it (critical for polygons drawn on slopes).
	# For open-space placement, fall back to Vector3.UP.
	var poly_normal: Vector3 = Vector3.UP
	if _align_to_surface and not _surface_basis.is_equal_approx(Basis.IDENTITY):
		poly_normal = _surface_basis.y
	params["override_normal"] = poly_normal
	var mesh: GoBuildMesh = _CATALOG_SCRIPT.build_mesh(_shape_name, params)
	if mesh == null:
		_hide_ghost()
		return
	_show_ghost_at_anchor(mesh)
	# Hide polygon vertex markers during height drag
	for marker: MeshInstance3D in _polygon_vertex_markers:
		if is_instance_valid(marker):
			marker.visible = true


func _show_ghost_at_anchor(mesh: GoBuildMesh) -> void:
	_ghost.go_build_mesh = mesh
	_ghost.bake_in_place()
	_ghost.global_position = _anchor_world
	_ghost.global_basis = Basis.IDENTITY
	_ghost.visible = true
	_refresh_ghost_edges(mesh)
	if _ghost_edges != null and is_instance_valid(_ghost_edges):
		_ghost_edges.global_transform = _ghost.global_transform
		_ghost_edges.visible = true
	if _ghost_aabb != null and is_instance_valid(_ghost_aabb):
		_ghost_aabb.visible = false


# ---------------------------------------------------------------------------
# Floor plan preview
# ---------------------------------------------------------------------------

func _refresh_plan_ghost() -> void:
	var cursor: Vector3 = _plan.last_point()
	if _last_camera != null:
		cursor = _plan_point(_last_camera, _last_screen_pos + _held_offset)
	var goes_on: bool = _plan.is_drawing() and not _is_dragging
	_drawn_width = _plan.last_point().distance_to(cursor) if goes_on else 0.0
	_drawn_height = snappedf(cursor.y - _floor_y, 0.0001)
	_ensure_ghost()
	if _ghost == null or not is_instance_valid(_ghost):
		return
	var mesh: GoBuildMesh = _build_plan(_plan.preview(cursor) if goes_on else _plan.lines)
	if mesh.faces.is_empty():
		_hide_ghost()
	else:
		_show_ghost_at_anchor(mesh)
	_polygon_points.assign(_plan.points())
	_polygon_points.append(cursor)
	_bend_spots.assign(_plan.walls().map(func(wall: Vector2i) -> Vector3:
			return _plan.middle(wall) + _plan.bend(wall)))
	_update_polygon_vertex_markers()


## The walls along [param lines], relative to the anchor.
func _build_plan(lines: Array[PackedVector3Array]) -> GoBuildMesh:
	var params: Dictionary = _MAPPING_SCRIPT.build_params(
			_shape_name, 0.0, 0.0, 0.0, _extra_params)
	var to_anchor := Transform3D(Basis.IDENTITY, -_anchor_world)
	var curved: Array[PackedVector3Array] = _plan.with_curves(
			lines, int(params["curve_segments"]))
	params["lines"] = curved.map(func(line: PackedVector3Array) -> PackedVector3Array:
			return to_anchor * line)
	return _CATALOG_SCRIPT.build_mesh(_shape_name, params)


# ---------------------------------------------------------------------------
# Commit
# ---------------------------------------------------------------------------

func _commit_shape() -> void:
	if _shape_name.is_empty() or _plugin == null:
		cancel()
		return
	var params: Dictionary
	var is_polygon: bool = _MAPPING_SCRIPT.needs_polygon_step(_shape_name)
	var is_plan: bool = _MAPPING_SCRIPT.needs_plan_step(_shape_name)
	if is_plan:
		pass   # Built from its lines below.
	elif is_polygon:
		if _polygon_points.size() < 3:
			cancel()
			return
		params = _MAPPING_SCRIPT.build_params(
			_shape_name, 0.0, 0.0, _drawn_height, _extra_params)
		params["polygon_points"] = _polygon_points.duplicate()
		# Pass the surface normal so the extrusion goes away from the surface.
		# For open-space placement, fall back to Vector3.UP.
		var poly_normal: Vector3 = Vector3.UP
		if _align_to_surface and not _surface_basis.is_equal_approx(Basis.IDENTITY):
			poly_normal = _surface_basis.y
		params["override_normal"] = poly_normal
	else:
		if _drawn_width < _MIN_DIM and _drawn_depth < _MIN_DIM \
				and _drawn_height < _MIN_DIM and _MAPPING_SCRIPT.needs_height_step(_shape_name):
			cancel()
			return
		params = _MAPPING_SCRIPT.build_params(
			_shape_name, _drawn_width, _drawn_depth, _drawn_height, _extra_params)
	var ellipsoid_scale: Vector3 = Vector3.ONE
	if not is_polygon and not is_plan and _MAPPING_SCRIPT.needs_ellipsoid_scale(_shape_name):
		ellipsoid_scale = _MAPPING_SCRIPT.ellipsoid_scale(params)
		params = _MAPPING_SCRIPT.clean_drawn_params(params)
	var node_name: String = _CATALOG_SCRIPT.node_name(_shape_name)
	var node := GoBuildMeshInstance.new()
	node.name = node_name
	node.go_build_mesh = _build_plan(_plan.lines) if is_plan \
			else _CATALOG_SCRIPT.build_mesh(_shape_name, params)
	var scene_root: Node = _ensure_scene_root()
	if scene_root == null:
		cancel()
		return
	var world_pos: Vector3
	var world_basis: Basis = _surface_basis
	if is_polygon or is_plan:
		# Polygon mesh is centered at origin; position the node at the
		# centroid of the drawn points (already computed in the mesh AABB).
		# Walls are relative to their first point.
		world_pos = _anchor_world
		world_basis = Basis.IDENTITY
	else:
		var aabb: AABB = node.go_build_mesh.compute_aabb()
		var scaled_aabb: AABB = AABB(
			aabb.position * ellipsoid_scale,
			aabb.size * ellipsoid_scale)
		var draw_offset: Vector3 = _compute_draw_offset(scaled_aabb)
		var anchor: Vector3 = _anchor_world
		var center_offset: Vector3 = _compute_center_offset(scaled_aabb)
		world_pos = anchor + draw_offset + center_offset
	var parent: Node = scene_root
	var local_pos: Vector3 = world_pos
	var local_basis: Basis = world_basis
	match _parent_mode:
		ParentMode.CHILD:
			if _hit_did_hit and _hit_parent != null and is_instance_valid(_hit_parent):
				parent = _hit_parent
				var inv: Transform3D = _hit_parent.global_transform.affine_inverse()
				local_pos = inv * world_pos
				local_basis = inv.basis * world_basis
		ParentMode.SIBLING:
			if _hit_did_hit and _hit_parent != null and is_instance_valid(_hit_parent):
				var sibling_parent: Node = _hit_parent.get_parent()
				if sibling_parent != null:
					parent = sibling_parent
					var inv: Transform3D = sibling_parent.global_transform.affine_inverse()
					local_pos = inv * world_pos
					local_basis = inv.basis * world_basis
		ParentMode.ROOT:
			pass
	if not ellipsoid_scale.is_equal_approx(Vector3.ONE):
		local_basis = local_basis * Basis.from_scale(ellipsoid_scale)
	var default_mat: Material = load("res://addons/go_build/go_build_material.tres")
	if default_mat != null and node.go_build_mesh != null:
		node.go_build_mesh.material_slots = [default_mat]
	if parent == scene_root:
		node.global_position = local_pos
	else:
		node.position = local_pos
	if not local_basis.is_equal_approx(Basis.IDENTITY):
		node.basis = local_basis
	var ur: EditorUndoRedoManager = _plugin.get_undo_redo()
	ur.create_action("Insert " + node_name)
	ur.add_do_method(parent, "add_child", node, true)
	ur.add_do_method(node, "set_owner", scene_root)
	ur.add_undo_method(parent, "remove_child", node)
	ur.add_do_reference(node)
	ur.commit_action()
	var es: EditorSelection = EditorInterface.get_selection()
	es.clear()
	es.add_node(node)
	cancel()
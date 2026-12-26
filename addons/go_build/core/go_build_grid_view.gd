## Draws a [GoBuildGrid] on a plane in the 3D viewports.
##
## It is not in the scene tree, so it is never saved or listed.
## ponytail: all viewports show the same plane; give each its own if that is a problem.
@tool
class_name GoBuildGridView
extends RefCounted

const _SHADER := preload("res://addons/go_build/core/go_build_grid_view.gdshader")

## The layer of Godot's own grid, which camera previews leave out.
const _LAYER: int = 1 << 25
const _RADIUS_IN_STEPS: float = 16.0
const _MIN_RADIUS: float = 3.0

var _mesh := PlaneMesh.new()
var _material := ShaderMaterial.new()
var _instance: RID


func _init() -> void:
	_mesh.size = Vector2.ONE * 2.0
	_material.shader = _SHADER
	_mesh.material = _material


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _instance.is_valid():
		RenderingServer.free_rid(_instance)


func is_shown() -> bool:
	return _instance.is_valid()


## Show the grid around [param center] on the plane through it.  [param min_radius] is how far
## it has to reach at least.
func show(
		world: World3D, center: Vector3, normal: Vector3, step: float,
		min_radius: float = _MIN_RADIUS) -> void:
	if not _instance.is_valid():
		_instance = RenderingServer.instance_create()
		RenderingServer.instance_set_base(_instance, _mesh.get_rid())
		RenderingServer.instance_set_layer_mask(_instance, _LAYER)
		RenderingServer.instance_geometry_set_cast_shadows_setting(
				_instance, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	var radius: float = maxf(step * _RADIUS_IN_STEPS, maxf(min_radius, _MIN_RADIUS))
	RenderingServer.instance_set_scenario(_instance, world.scenario)
	RenderingServer.instance_set_transform(_instance, Transform3D(
			Basis(Quaternion(Vector3.UP, normal)).scaled(Vector3.ONE * radius), center))
	_material.set_shader_parameter("center", center)
	_material.set_shader_parameter("plane_normal", normal)
	_material.set_shader_parameter("radius", radius)
	_material.set_shader_parameter("grid_size", step)


func hide() -> void:
	if _instance.is_valid():
		RenderingServer.free_rid(_instance)
		_instance = RID()

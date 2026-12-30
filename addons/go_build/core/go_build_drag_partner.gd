## The part of a drag that moves what is selected on another mesh along.
##
## The drag itself is about the mesh that leads, see [GoBuildPartners].  This applies the same
## change, in world space, to one of the others.
@tool
class_name GoBuildDragPartner
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _HELPERS_SCRIPT       := preload("res://addons/go_build/core/go_build_transform_helpers.gd")
const _TEXTURE_LOCK_SCRIPT  := preload("res://addons/go_build/uv/texture_lock.gd")

var node: GoBuildMeshInstance

var _snapshot: Dictionary
## By the index of a vertex that moves: where it started, in world space.
var _starts: Dictionary = {}
var _texture_lock: TextureLock = null


## Those for everything selected on the partners of [param leader].
static func of(leader: GoBuildMeshInstance) -> Array[GoBuildDragPartner]:
	var result: Array[GoBuildDragPartner] = []
	for partner: GoBuildMeshInstance in leader.partners.list():
		var moving: Array[int] = GoBuildTransformHelpers.get_affected_vertex_indices(partner)
		if not moving.is_empty():
			result.append(GoBuildDragPartner.new(partner, moving))
	return result


func _init(partner: GoBuildMeshInstance, moving: Array[int]) -> void:
	node = partner
	for index: int in moving:
		_starts[index] = node.global_transform * node.go_build_mesh.vertices[index]


## Where the vertices that move started, in world space.
func starts() -> Array:
	return _starts.values()


func begin(locks_textures: bool) -> void:
	_snapshot = node.begin_edit()
	node.begin_preview()
	if locks_textures:
		var moving: Array[int] = []
		moving.assign(_starts.keys())
		_texture_lock = TextureLock.new(node.go_build_mesh, moving)


## Put everything where [param change], in world space, takes it from its start.
func apply(change: Transform3D) -> void:
	if not is_instance_valid(node):
		return
	var to_mesh: Transform3D = node.global_transform.affine_inverse() * change
	for index: int in _starts:
		node.go_build_mesh.vertices[index] = to_mesh * _starts[index]


func show() -> void:
	if not is_instance_valid(node):
		return
	if node.auto_uv_mode != GoBuildFace.UvMode.NONE:
		node._apply_auto_uv()
	node.bake_preview()
	node.update_gizmos()


func finish() -> void:
	if not is_instance_valid(node):
		return
	if _texture_lock != null:
		_texture_lock.release()
	node.end_preview()
	if node.auto_uv_mode != GoBuildFace.UvMode.NONE:
		node._apply_auto_uv()
	node.go_build_mesh.rebuild_coincident_groups()
	node.bake()
	node.update_gizmos()


## Add the finished change to the current action of [param ur].
func add_undo(ur: Object) -> void:
	if is_instance_valid(node):
		ur.add_do_method(node, "restore_and_bake", node.go_build_mesh.take_snapshot())
		ur.add_undo_method(node, "restore_and_bake", _snapshot)


func cancel() -> void:
	if is_instance_valid(node):
		node.end_preview()
		node.restore_and_bake(_snapshot)

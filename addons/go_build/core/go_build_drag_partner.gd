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
const _EXTRUDE_SCRIPT       := preload(
		"res://addons/go_build/mesh/operations/extrude_operation.gd")
const _EDGE_EXTRUDE_SCRIPT  := preload(
		"res://addons/go_build/mesh/operations/edge_extrude_operation.gd")
const _TEXTURE_LOCK_SCRIPT  := preload("res://addons/go_build/uv/texture_lock.gd")

var node: GoBuildMeshInstance

var _snapshot: Dictionary
## By the index of a vertex that moves: where it started, in world space.
var _starts: Dictionary = {}
var _texture_lock: TextureLock = null
## The edges that an extrusion made, to select once the drag ends.
var _new_edges: Array[int] = []


## Those for everything selected on the partners of [param leader].  With [param extrudes],
## their selected faces or edges are extruded first, see [method extrude_in_place].
static func of(
		leader: GoBuildMeshInstance, extrudes: bool = false) -> Array[GoBuildDragPartner]:
	var result: Array[GoBuildDragPartner] = []
	for partner: GoBuildMeshInstance in leader.partners.list():
		if partner.selection.is_empty():
			continue
		var before: Dictionary = partner.begin_edit()
		var new_edges: Array[int] = []
		var moving: Array[int] = extrude_in_place(partner, new_edges) if extrudes \
				else GoBuildTransformHelpers.get_affected_vertex_indices(partner)
		if not moving.is_empty():
			result.append(GoBuildDragPartner.new(partner, moving, before, new_edges))
	return result


## Extrude the selected faces or edges of [param extruded] by nothing, and return the vertices
## to move them with.  Puts the edges that this makes for selected edges into
## [param new_edges].
static func extrude_in_place(
		extruded: GoBuildMeshInstance, new_edges: Array[int]) -> Array[int]:
	var mesh: GoBuildMesh = extruded.go_build_mesh
	var mode: SelectionManager.Mode = extruded.selection.get_mode()
	var moved: Array[int] = extruded.selection.get_selected_elements()
	if moved.is_empty():
		return []
	if mode == SelectionManager.Mode.FACE:
		ExtrudeOperation.apply(mesh, moved, 0.0)
	else:
		moved = EdgeExtrudeOperation.apply(mesh, moved)
		new_edges.assign(moved)
	extruded.bake()
	return GoBuildTransformHelpers.vertices_of(mesh, mode, moved)


## [param before] is the snapshot that undo goes back to.
func _init(
		partner: GoBuildMeshInstance, moving: Array[int], before: Dictionary,
		new_edges: Array[int]) -> void:
	node = partner
	_snapshot = before
	_new_edges = new_edges
	for index: int in moving:
		_starts[index] = node.global_transform * node.go_build_mesh.vertices[index]


## Where the vertices that move started, in world space.
func starts() -> Array:
	return _starts.values()


func begin(locks_textures: bool) -> void:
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


## Change the mesh by the parameter of a preview.  Only [GoBuildPreviewPartner] has one.
func apply_param(_param: float) -> void:
	pass


## With [param redraws_selection], what is selected is drawn where it is now.
func show(redraws_selection: bool = true) -> void:
	if not is_instance_valid(node):
		return
	if node.auto_uv_mode != GoBuildFace.UvMode.NONE:
		node._apply_auto_uv()
	node.bake_preview()
	if redraws_selection:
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
	if not _new_edges.is_empty():
		node.selection.set_selected_edges(_new_edges)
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

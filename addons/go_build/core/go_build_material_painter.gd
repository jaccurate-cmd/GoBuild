## Paints a material onto the faces the cursor passes over, on any of the given meshes.
## A whole stroke, from [method begin] to [method finish], is one undo step.
@tool
class_name GoBuildMaterialPainter
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INST_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _ASSIGN_SCRIPT    := preload(
		"res://addons/go_build/mesh/operations/material_assign_operation.gd")
const _PICKING_SCRIPT   := preload("res://addons/go_build/core/picking_helper.gd")

var _material: Material = null
var _nodes: Array[GoBuildMeshInstance] = []
## The snapshot from before the stroke of each node painted so far.
var _snapshots: Dictionary = {}


## Start a stroke with [param material] that can paint on [param nodes].
func begin(material: Material, nodes: Array[GoBuildMeshInstance]) -> void:
	_material = material
	_nodes = nodes
	_snapshots = {}


func is_active() -> bool:
	return _material != null


## Paint the face seen at [param at].
# ponytail: only looks at the cursor's own positions, so a very fast stroke can skip small
# faces; step along the line between two positions if that gets in the way.
func paint_at(camera: Camera3D, at: Vector2) -> void:
	var hit: Dictionary = PickingHelper.find_visible_face(camera, at, _nodes)
	if hit.is_empty():
		return
	var node: GoBuildMeshInstance = hit["node"]
	var face: int = hit["face"]
	if MaterialAssignOperation.is_same_material(
			MaterialAssignOperation.material_of(node.go_build_mesh, face), _material):
		return
	if not _snapshots.has(node):
		_snapshots[node] = node.begin_edit()
	MaterialAssignOperation.apply_material(node.go_build_mesh, [face], _material)
	node.bake_in_place()


## End the stroke and add it to [param ur], an [EditorUndoRedoManager], if it changed
## anything.
func finish(ur: Object) -> void:
	_material = null
	_nodes = []
	if _snapshots.is_empty():
		return
	ur.create_action("Paint Material")
	for node: GoBuildMeshInstance in _snapshots:
		ur.add_do_method(node, "restore_and_bake", node.go_build_mesh.take_snapshot())
		ur.add_undo_method(node, "restore_and_bake", _snapshots[node])
	ur.commit_action()
	_snapshots = {}

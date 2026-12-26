## Shows what [method GoBuildObjectTools.combine] would do to two nodes, without
## changing them.
##
## The result is drawn on the node that would stay and the other one is drawn empty.
## Both keep their mesh data, so saving meanwhile is safe.
@tool
class_name GoBuildBooleanPreview
extends RefCounted

# Self-preloads — dependency order.
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _BOOLEAN_SCRIPT       := preload(
		"res://addons/go_build/mesh/operations/boolean_operation.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _TOOLS_SCRIPT         := preload("res://addons/go_build/core/go_build_object_tools.gd")

var first: GoBuildMeshInstance = null
var second: GoBuildMeshInstance = null
var mode := BooleanOperation.Mode.UNION

## What is shown, in the mesh space of the node that would stay.
var result: GoBuildMesh = null

## [code]true[/code] when nothing would be left, so there is nothing to apply.
var is_empty: bool = false

var _placement := Transform3D.IDENTITY
var _is_outdated: bool = false


func start(
		first_node: GoBuildMeshInstance, second_node: GoBuildMeshInstance,
		new_mode: BooleanOperation.Mode) -> void:
	stop()
	first = first_node
	second = second_node
	mode = new_mode
	for node: GoBuildMeshInstance in [first, second]:
		node.mesh_changed.connect(_on_mesh_changed)
		node.tree_exiting.connect(stop)
	_show()


## Draw both nodes as they are again.  Safe to call at any time.
func stop() -> void:
	for node: Variant in [first, second]:
		if not is_instance_valid(node):
			continue
		node.mesh_changed.disconnect(_on_mesh_changed)
		node.tree_exiting.disconnect(stop)
		node.end_preview()
		node.bake_silently()
	first = null
	second = null
	result = null
	is_empty = false
	_is_outdated = false


func is_active() -> bool:
	return first != null


func swap() -> void:
	start(second, first, mode)


## Whether [param nodes] are the two that are being previewed, in any order.
func is_for(nodes: Array[GoBuildMeshInstance]) -> bool:
	return is_active() and nodes.size() == 2 and first in nodes and second in nodes


## Call every frame.  Shows the result again if a node was moved or its mesh changed,
## and returns whether it did.
func update() -> bool:
	if not is_active():
		return false
	if not _is_outdated and _placement.is_equal_approx(
			GoBuildObjectTools.placement(second, first)):
		return false
	_show()
	return true


func _show() -> void:
	_is_outdated = false
	_placement = GoBuildObjectTools.placement(second, first)
	var kept: GoBuildMeshInstance = GoBuildObjectTools.node_to_keep([first, second])
	result = GoBuildObjectTools.combined_mesh(first, second, mode)
	is_empty = result.faces.is_empty()
	if kept.auto_uv_mode != GoBuildFace.UvMode.NONE:
		kept.apply_auto_uv_to(result)
	for node: GoBuildMeshInstance in [first, second]:
		node.end_preview()  # The node may have been baked over the last one.
		node.show_preview(result if node == kept else GoBuildMesh.new())


func _on_mesh_changed() -> void:
	_is_outdated = true

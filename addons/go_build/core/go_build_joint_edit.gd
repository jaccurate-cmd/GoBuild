## Collects changes of several meshes, each made at once, into one undo step.
@tool
class_name GoBuildJointEdit
extends RefCounted

const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")

var _title: String = ""
var _merge_mode: UndoRedo.MergeMode = UndoRedo.MERGE_DISABLE
## Each a node, its snapshot from before, and the operation.
var _edits: Array[Array] = []


## Like [method GoBuildMeshInstance.apply_operation], but undo only knows it after
## [method commit], under the title of the last one.
func run(
		node: GoBuildMeshInstance, title: String, operation: Callable,
		merge_mode: UndoRedo.MergeMode = UndoRedo.MERGE_DISABLE) -> void:
	_title = title
	_merge_mode = merge_mode
	_edits.append([node, node.begin_edit(), operation])
	node._do_operation(operation)


## Add the undo step to [param ur], an [code]EditorUndoRedoManager[/code], if anything was run.
func commit(ur: Object) -> void:
	if _edits.is_empty():
		return
	ur.create_action(_title, _merge_mode)
	for edit: Array in _edits:
		ur.add_do_method(edit[0], "_do_operation", edit[2])
		ur.add_undo_method(edit[0], "restore_and_bake", edit[1])
	ur.commit_action(false)
	_edits.clear()

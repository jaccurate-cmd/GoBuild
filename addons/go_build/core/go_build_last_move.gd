## Remembers how far something was moved last, to move the selection that far again: vertices,
## edges, faces, or in Object mode the node, also with the editor's own handles.
@tool
class_name GoBuildLastMove
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _SEL_MGR_SCRIPT       := preload("res://addons/go_build/core/selection_manager.gd")
const _NUDGE_SCRIPT         := preload("res://addons/go_build/core/go_build_nudge.gd")

## The last move in world space.  Zero if there was none yet.
var move := Vector3.ZERO

## The [EditorUndoRedoManager].  Untyped for the tests, which cannot make one.
var _undo_redo: Object
var _node: GoBuildMeshInstance = null
## Where the node was after the last action, and the bounds of its mesh in its own space.
var _place := Transform3D.IDENTITY
var _bounds := AABB()


func _init(undo_redo: Object) -> void:
	_undo_redo = undo_redo
	undo_redo.history_changed.connect(_on_action_added)
	undo_redo.version_changed.connect(_note)


## Follow [param node], which is being edited now, or none.
func watch(node: GoBuildMeshInstance) -> void:
	_node = node
	_note()


## Move the selection of the node, or in Object mode the node, once more.  With
## [param locks_textures], faces take their textures along; see [TextureLock].
func repeat(locks_textures: bool) -> void:
	GoBuildNudge.move(_node, move, false, _undo_redo, locks_textures, "Repeat Move")


func _note() -> void:
	if is_instance_valid(_node) and _node.is_inside_tree():
		_place = _node.global_transform
		_bounds = _node.get_aabb()


func _on_action_added() -> void:
	var from: Transform3D = _place
	var bounds: AABB = _bounds
	_note()
	# A resize or another origin also changes the position, but not only that.
	if is_instance_valid(_node) and _node.selection.get_mode() == SelectionManager.Mode.OBJECT \
			and _place.basis.is_equal_approx(from.basis) and _bounds.is_equal_approx(bounds) \
			and not _place.origin.is_equal_approx(from.origin):
		move = _place.origin - from.origin

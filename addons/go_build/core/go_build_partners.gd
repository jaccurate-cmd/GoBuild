## Other meshes whose parts are edited along with those of a [GoBuildMeshInstance].
##
## That node leads: it is the one that the editor and the panel know.  Its partners follow its
## mode, and each keeps a selection of its own.  A change of theirs is reported by the leader's
## [signal SelectionManager.selection_changed], so nothing else has to watch them.
@tool
class_name GoBuildPartners
extends RefCounted

const _SEL_MGR_SCRIPT := preload("res://addons/go_build/core/selection_manager.gd")

## Whether the node of this is a partner itself.
var is_led: bool = false

# Untyped, as the script of the node loads this one.
var _leader
var _partners: Array = []

## See [method switch_mode].
var _reach: SelectionHelpers.Reach = SelectionHelpers.Reach.WHOLE


func _init(leader) -> void:
	_leader = leader


## The partners that can be edited now.  One that was deleted comes back with undo.
func list() -> Array:
	return _partners.filter(func(node: Variant) -> bool:
			return is_instance_valid(node) and node.is_inside_tree() \
					and node.go_build_mesh != null)


## The leader and its partners.
func all() -> Array:
	return [_leader] + list()


func has_any() -> bool:
	return not list().is_empty()


func has(node: Node) -> bool:
	return _partners.has(node)


## Edit [param node] too, in the same mode and with nothing selected yet.
func add(node: Node) -> void:
	if node == _leader or _partners.has(node):
		return
	if _partners.is_empty():
		_leader.selection.mode_changed.connect(_follow_mode)
	_partners.append(node)
	node.partners.is_led = true
	node.selection.set_mode(_leader.selection.get_mode())
	node.selection.selection_changed.connect(_report)
	node.update_gizmos()


## Edit the leader alone again.
func clear() -> void:
	for node: Variant in _partners.duplicate():
		_remove(node)


func _remove(node: Variant) -> void:
	_partners.erase(node)
	if _partners.is_empty():
		_leader.selection.mode_changed.disconnect(_follow_mode)
	if not is_instance_valid(node):
		return
	node.selection.selection_changed.disconnect(_report)
	node.partners.is_led = false
	node.selection.set_mode(SelectionManager.Mode.OBJECT)
	node.update_gizmos()


## Whether anything is selected on any of the meshes.
func has_selection() -> bool:
	return all().any(func(node: Node) -> bool: return not node.selection.is_empty())


## How many elements are selected on all meshes together.
func count_selected() -> int:
	return all().reduce(func(sum: int, node: Node) -> int:
			return sum + node.selection.get_selected_elements().size(), 0)


## The mesh on which something was selected last, or [code]null[/code] if nothing is selected.
func last_selected() -> Node:
	var last: Node = null
	for node: Node in all():
		if not node.selection.is_empty() \
				and (last == null or node.selection.added_at > last.selection.added_at):
			last = node
	return last


## The meshes that a tool works on: those with something selected, or all if there are none or
## the tool is for [param whole] meshes.  In Object mode it is the leader alone.
func to_change(whole: bool = false) -> Array:
	if _leader.selection.get_mode() == SelectionManager.Mode.OBJECT:
		return [_leader]
	if whole or not has_selection():
		return all()
	return all().filter(func(node: Node) -> bool: return not node.selection.is_empty())


func clear_selection() -> void:
	for node: Node in all():
		node.selection.clear()


func update_gizmos() -> void:
	for node: Node in all():
		node.update_gizmos()


## Switch all to [param mode], like [method GoBuildMeshInstance.switch_mode].
func switch_mode(mode: SelectionManager.Mode, reach: SelectionHelpers.Reach) -> void:
	_reach = reach
	_leader.switch_mode(mode, reach)
	_reach = SelectionHelpers.Reach.WHOLE


## What is selected on all meshes, for [method restore].
func get_state() -> Dictionary:
	var state: Dictionary = _leader.selection.get_state()
	var others: Dictionary = {}
	for node: Node in list():
		others[node.get_instance_id()] = node.selection.get_state()
	state["partners"] = others
	# With only one it does not matter, and would make equal states differ.
	if all().filter(func(node: Node) -> bool: return not node.selection.is_empty()).size() > 1:
		state["last"] = last_selected().get_instance_id()
	return state


## Go back to what [method get_state] returned, also to the partners of that time.
func restore(state: Dictionary) -> void:
	var others: Dictionary = state["partners"]
	for node: Variant in _partners.duplicate():
		if not is_instance_valid(node) or not others.has(node.get_instance_id()):
			_remove(node)
	for id: int in others:
		if is_instance_id_valid(id):
			var node: Object = instance_from_id(id)
			add(node)
			node.selection.restore(others[id])
	# Last, because a change of a partner takes away the pivot.
	_leader.selection.restore(state)
	if state.has("last") and is_instance_id_valid(state["last"]):
		(instance_from_id(state["last"]) as Node).selection.mark_added()


func _follow_mode(mode: SelectionManager.Mode) -> void:
	for node: Node in list():
		node.switch_mode(mode, _reach)
		node.update_gizmos()


func _report() -> void:
	_leader.selection.pivot = Vector3.INF
	_leader.selection.selection_changed.emit()

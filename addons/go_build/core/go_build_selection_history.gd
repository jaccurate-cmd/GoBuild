## Makes selecting vertices, edges and faces undoable, and placing their pivot.
##
## Remembers what was selected at each version of the undo history.  Undo and redo bring that
## back, also for operations, which change the selection along with the mesh.  A selection that
## changes without an operation gets an action of its own.  What is selected on the partners of
## the edited node counts too, see [GoBuildPartners].
@tool
class_name GoBuildSelectionHistory
extends RefCounted

## Undo or redo changed the selection of a node that is not being edited.
signal node_wanted(node: GoBuildMeshInstance)

const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")

const _ELEMENTS: Array[String] = ["vertices", "edges", "faces"]

## The [EditorUndoRedoManager].  Untyped for the tests, which cannot make one.
var _undo_redo: Object

## Tells whether a drag or preview goes on, whose changes only count once it ends.
var _is_busy: Callable

var _node: GoBuildMeshInstance = null

## The selection when nothing was going on last, and the version of the history at that time.
var _settled: Dictionary = {}
var _settled_version: int = 0
var _is_scheduled: bool = false

## A selection for a node from [signal node_wanted], as soon as it is edited.
var _wanted: Dictionary = {}

## By the id of a history: its [code]version[/code], the [code]states[/code] of each version by
## node, and the [code]owners[/code], which are the nodes of actions that only select.
var _histories: Dictionary = {}


func _init(undo_redo: Object, is_busy: Callable) -> void:
	_undo_redo = undo_redo
	_is_busy = is_busy
	undo_redo.history_changed.connect(_on_action_added)
	undo_redo.version_changed.connect(_on_undo_or_redo)


## Follow the selection of [param node], which is being edited now, or of none.
func watch(node: GoBuildMeshInstance) -> void:
	_settle()
	forget()
	if node == null:
		return
	_node = node
	_node.selection.selection_changed.connect(_schedule)
	_settled_version = _history()["version"]
	if _wanted.has(node.get_instance_id()):
		_node.partners.restore(_wanted[node.get_instance_id()])
	_wanted = {}
	_settled = _node.partners.get_state()


## Stop following without keeping the last change, for when the node goes away.
func forget() -> void:
	if is_instance_valid(_node) and _node.selection.selection_changed.is_connected(_schedule):
		_node.selection.selection_changed.disconnect(_schedule)
	_node = null


func _history() -> Dictionary:
	var id: int = _undo_redo.get_object_history_id(_node)
	if not _histories.has(id):
		_histories[id] = {
			"version": _undo_redo.get_history_undo_redo(id).get_version(),
			"states": {},
			"owners": {},
		}
	return _histories[id]


## A box can select thousands of elements one by one, so wait until it is done.
func _schedule() -> void:
	if not _is_scheduled:
		_is_scheduled = true
		_settle.call_deferred()


func _settle() -> void:
	_is_scheduled = false
	if not is_instance_valid(_node) or not _node.is_inside_tree() \
			or _undo_redo.is_committing_action():
		return
	if _is_busy.call():
		_is_scheduled = true
		var next_frame: Signal = _node.get_tree().process_frame
		if not next_frame.is_connected(_settle):
			next_frame.connect(_settle, CONNECT_ONE_SHOT)
		return
	var history: Dictionary = _history()
	var state: Dictionary = _node.partners.get_state()
	_keep(history, _settled_version, _settled)
	if history["version"] == _settled_version and state != _settled \
			and _selects(state) + _selects(_settled) > 0:
		_add_action(state)
	_keep(history, history["version"], state)
	_settled = state
	_settled_version = history["version"]


func _keep(history: Dictionary, version: int, state: Dictionary) -> void:
	history["states"].get_or_add(version, {})[_node.get_instance_id()] = state


## The states of the node and of its partners in [param state].
static func _parts(state: Dictionary) -> Array:
	return [state] + state["partners"].values()


static func _selects(state: Dictionary) -> int:
	var sum: int = 0
	for part: Dictionary in _parts(state):
		for element: String in _ELEMENTS:
			sum += part[element].size()
	return sum


func _add_action(state: Dictionary) -> void:
	var title: String = "Clear Selection"
	for part: Dictionary in _parts(state):
		for element: String in _ELEMENTS:
			if not part[element].is_empty():
				title = "Select " + element.capitalize()
	if state["partners"] == _settled["partners"] and _ELEMENTS.all(
			func(element: String) -> bool: return state[element] == _settled[element]):
		title = "Move Pivot"
	var arguments: Array = [title, UndoRedo.MERGE_DISABLE, _node, false, false]
	# Since Godot 4.5 the last one keeps the scene from counting as changed.
	arguments.resize(mini(arguments.size(), _undo_redo.get_method_argument_count("create_action")))
	_undo_redo.callv("create_action", arguments)
	_undo_redo.commit_action()
	var history: Dictionary = _history()
	history["owners"][history["version"]] = _node.get_instance_id()


## An action takes the place of those that were undone, so forget their versions.
func _on_action_added() -> void:
	for history: Dictionary in _moved_histories():
		for by_version: Dictionary in [history["states"], history["owners"]]:
			for version: int in by_version.keys():
				if version >= history["version"]:
					by_version.erase(version)
	_schedule()


func _on_undo_or_redo() -> void:
	for history: Dictionary in _moved_histories():
		var version: int = history["version"]
		var states: Dictionary = history["states"].get(version, {})
		var is_edited: bool = is_instance_valid(_node) and is_same(history, _history())
		if is_edited and states.has(_node.get_instance_id()):
			_node.partners.restore(states[_node.get_instance_id()])
			_settled = _node.partners.get_state()
			_settled_version = version
		var owner: int = history["owners"].get(maxi(version, history["previous"]), 0)
		if owner != 0 and states.has(owner) and is_instance_id_valid(owner) \
				and instance_from_id(owner) != _node:
			_wanted = {owner: states[owner]}
			node_wanted.emit(instance_from_id(owner))
	_schedule()


## Those with another version than before, after bringing them up to date.
func _moved_histories() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: int in _histories.keys():
		var undo_redo: Object = _undo_redo.get_history_undo_redo(id)
		if undo_redo == null:   # The scene was closed.
			_histories.erase(id)
		elif undo_redo.get_version() != _histories[id]["version"]:
			_histories[id]["previous"] = _histories[id]["version"]
			_histories[id]["version"] = undo_redo.get_version()
			result.append(_histories[id])
	return result

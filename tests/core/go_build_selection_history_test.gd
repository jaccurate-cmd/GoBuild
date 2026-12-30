## Tests for [GoBuildSelectionHistory], with a plain [UndoRedo] in place of the editor's.
@tool
extends GdUnitTestSuite


class Manager:
	extends RefCounted

	signal history_changed
	signal version_changed

	var undo_redo := UndoRedo.new()

	func get_object_history_id(_object: Object) -> int:
		return 1

	func get_history_undo_redo(_id: int) -> UndoRedo:
		return undo_redo

	func is_committing_action() -> bool:
		return undo_redo.is_committing_action()

	func create_action(title: String, merge: int, _context: Object, _back: bool, _mark: bool) -> void:
		undo_redo.create_action(title, merge)

	func commit_action() -> void:
		undo_redo.commit_action()
		history_changed.emit()

	func undo() -> void:
		undo_redo.undo()
		version_changed.emit()

	func redo() -> void:
		undo_redo.redo()
		version_changed.emit()


var _manager: Manager
var _history: GoBuildSelectionHistory
var _node: GoBuildMeshInstance
var _busy := false


func before_test() -> void:
	_busy = false
	_manager = Manager.new()
	_history = GoBuildSelectionHistory.new(_manager, func() -> bool: return _busy)
	_node = _add_node()
	_history.watch(_node)


func after_test() -> void:
	_history.forget()
	_manager.undo_redo.free()


func _add_node() -> GoBuildMeshInstance:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	add_child(node)
	node.go_build_mesh = CubeGenerator.generate(1.0, 1.0, 1.0)
	node.selection.set_mode(SelectionManager.Mode.FACE)
	return node


func _select(faces: Array[int]) -> void:
	_node.selection.set_selected_faces(faces)
	_history._settle()


## What an operation does: change the mesh in an action, and then the selection.
func _operate(faces: Array[int]) -> void:
	_manager.create_action("Extrude", 0, null, false, false)
	_manager.commit_action()
	_select(faces)


func _faces() -> Array[int]:
	return _node.selection.get_selected_faces()


func test_each_change_is_undone_and_redone() -> void:
	_select([1])
	_select([1, 2])
	_select([])
	assert_int(_manager.undo_redo.get_history_count()).is_equal(3)
	for expected: Array in [[1, 2], [1], []]:
		_manager.undo()
		_history._settle()
		assert_array(_faces()).contains_exactly(expected)
	for expected: Array in [[1], [1, 2], []]:
		_manager.redo()
		_history._settle()
		assert_array(_faces()).contains_exactly(expected)
	assert_int(_manager.undo_redo.get_history_count()).is_equal(3)


func test_nothing_new_or_only_another_mode_is_not_a_step() -> void:
	_select([])
	_node.selection.set_mode(SelectionManager.Mode.EDGE)
	_history._settle()
	assert_int(_manager.undo_redo.get_history_count()).is_equal(0)


func test_leaving_a_mode_with_a_selection_can_be_undone() -> void:
	_select([3])
	_node.selection.set_mode(SelectionManager.Mode.EDGE)
	_history._settle()
	_manager.undo()
	assert_int(_node.selection.get_mode()).is_equal(SelectionManager.Mode.FACE)
	assert_array(_faces()).contains_exactly([3])


func test_an_operation_takes_its_selection_along_without_another_step() -> void:
	_select([1])
	_operate([4, 5])
	assert_int(_manager.undo_redo.get_history_count()).is_equal(2)
	_manager.undo()
	assert_array(_faces()).contains_exactly([1])
	_manager.redo()
	assert_array(_faces()).contains_exactly([4, 5])


func test_a_drag_is_one_step_once_it_ends() -> void:
	_busy = true
	_select([1])
	_select([1, 2])
	assert_int(_manager.undo_redo.get_history_count()).is_equal(0)
	_busy = false
	_history._settle()
	assert_int(_manager.undo_redo.get_history_count()).is_equal(1)
	_manager.undo()
	assert_array(_faces()).is_empty()


func test_a_new_action_replaces_what_was_undone() -> void:
	_select([1])
	_select([2])
	_manager.undo()
	_manager.undo()
	_history.watch(null)
	_operate([])   # Of something else, so that it says nothing about this selection.
	_history.watch(_node)
	_manager.undo()
	_history._settle()
	_node.selection.clear()
	_manager.redo()
	assert_array(_faces()).is_empty()


func test_undoing_a_selection_goes_back_to_its_node() -> void:
	_select([1])
	_select([2])
	var wanted: Array[Node] = []
	_history.node_wanted.connect(func(node: Node) -> void: wanted.append(node))
	_history.watch(_add_node())
	_manager.undo()
	assert_array(wanted).contains_exactly([_node])
	_node.selection.clear()
	_history.watch(_node)
	assert_array(_faces()).contains_exactly([1])


func test_switching_modes_keeps_the_selection_in_one_step() -> void:
	_select([3])
	_node.switch_mode(SelectionManager.Mode.EDGE)
	_history._settle()
	assert_int(_node.selection.get_selected_edges().size()).is_equal(4)
	assert_int(_manager.undo_redo.get_history_count()).is_equal(2)
	_manager.undo()
	assert_int(_node.selection.get_mode()).is_equal(SelectionManager.Mode.FACE)
	assert_array(_faces()).contains_exactly([3])
	_manager.redo()
	assert_int(_node.selection.get_selected_edges().size()).is_equal(4)


func test_the_selection_comes_back_after_object_mode_unless_the_faces_changed() -> void:
	_select([3])
	_node.switch_mode(SelectionManager.Mode.OBJECT)
	assert_bool(_node.selection.is_empty()).is_true()
	_node.go_build_mesh.vertices[0] += Vector3.UP
	_node.switch_mode(SelectionManager.Mode.FACE)
	assert_array(_faces()).contains_exactly([3])
	_node.switch_mode(SelectionManager.Mode.OBJECT)
	_node.go_build_mesh.faces.remove_at(0)
	_node.go_build_mesh.rebuild_edges()
	_node.switch_mode(SelectionManager.Mode.FACE)
	assert_bool(_node.selection.is_empty()).is_true()


func test_partners_come_and_go_with_the_selection() -> void:
	_select([1])
	var partner: GoBuildMeshInstance = _add_node()
	_node.partners.add(partner)
	partner.selection.select_face(3)
	_history._settle()
	partner.selection.select_face(4)
	_history._settle()
	assert_int(_manager.undo_redo.get_history_count()).is_equal(3)
	_manager.undo()
	assert_array(partner.selection.get_selected_faces()).contains_exactly([3])
	_manager.undo()
	_history._settle()
	assert_bool(_node.partners.has_any()).is_false()
	assert_array(_faces()).contains_exactly([1])
	_manager.redo()
	_manager.redo()
	assert_array(_node.partners.list()).contains_exactly([partner])
	assert_array(partner.selection.get_selected_faces()).contains_exactly([3, 4])
	assert_array(_faces()).contains_exactly([1])
	assert_int(_manager.undo_redo.get_history_count()).is_equal(3)

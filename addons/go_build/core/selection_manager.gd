## Tracks the active edit mode and the currently selected mesh elements.
##
## Lives on [GoBuildMeshInstance] and is shared with the gizmo and panel so
## every component observes the same selection state.
##
## All index values refer to the corresponding arrays in the owning mesh's
## [GoBuildMesh]: [member GoBuildMesh.vertices], [member GoBuildMesh.edges],
## [member GoBuildMesh.faces].
class_name SelectionManager
extends RefCounted

## Emitted when [method set_mode] changes the active mode.
signal mode_changed(new_mode: Mode)

## Emitted after any mutation to the selected-element sets.
signal selection_changed()

## Available editing modes.
enum Mode {
	OBJECT = 0, ## Whole-object selection; no sub-element picking.
	VERTEX = 1, ## Individual vertex selection.
	EDGE   = 2, ## Individual edge selection.
	FACE   = 3, ## Individual face selection.
}

static var _last_added_at: int = 0

## The active editing mode. Change via [method set_mode].
var mode: Mode = Mode.OBJECT:
	get:
		return _mode

## Asked before an element is selected, with its [enum Mode] and index.  When not set,
## everything can be.  [GoBuildMeshInstance] uses it to keep hidden elements out.
var can_select: Callable = Callable()

## The point that the selection is rotated and scaled around, in mesh space, or
## [constant Vector3.INF] for the middle.  Goes back to that when other elements are selected.
## Set with [method place_pivot], except while it is dragged.
var pivot: Vector3 = Vector3.INF

## Grows when an element is added to the selection.  The largest of several meshes belongs to
## the one where that happened last.
var added_at: int = 0

var _mode: Mode = Mode.OBJECT

var _selected_vertices: Array[int] = []
var _selected_edges:    Array[int] = []
var _selected_faces:    Array[int] = []
var _vertex_set: Dictionary = {}
var _edge_set: Dictionary = {}
var _face_set: Dictionary = {}


# ---------------------------------------------------------------------------
# Mode
# ---------------------------------------------------------------------------

## Switch to [param new_mode] and clear the selection.
## No-op if already in the requested mode.  [method GoBuildMeshInstance.switch_mode] keeps it.
func set_mode(new_mode: Mode) -> void:
	GoBuildDebug.log("[GoBuild] SEL.set_mode  old=%d  new=%d  noop=%s" \
			% [_mode, new_mode, str(_mode == new_mode)])
	if _mode == new_mode:
		return
	_mode = new_mode
	_selected_vertices.clear()
	_selected_edges.clear()
	_selected_faces.clear()
	_vertex_set.clear()
	_edge_set.clear()
	_face_set.clear()
	pivot = Vector3.INF
	mode_changed.emit(_mode)
	selection_changed.emit()


## Returns the active [enum Mode].
func get_mode() -> Mode:
	return _mode


# ---------------------------------------------------------------------------
# Vertex selection
# ---------------------------------------------------------------------------

## Add [param index] to the vertex selection. No-op if already selected.
func select_vertex(index: int) -> void:
	if _vertex_set.has(index) or not _allows(Mode.VERTEX, index):
		return
	_vertex_set[index] = true
	mark_added()
	_selected_vertices.append(index)
	_on_elements_changed()


## Remove [param index] from the vertex selection. No-op if not selected.
func deselect_vertex(index: int) -> void:
	if not _vertex_set.has(index):
		return
	_vertex_set.erase(index)
	_selected_vertices.remove_at(_selected_vertices.find(index))
	_on_elements_changed()


## Toggle the vertex at [param index] in / out of the selection.
func toggle_vertex(index: int) -> void:
	if _vertex_set.has(index):
		deselect_vertex(index)
	else:
		select_vertex(index)


## Returns [code]true[/code] if vertex [param index] is currently selected.
func is_vertex_selected(index: int) -> bool:
	return _vertex_set.has(index)


## Returns a copy of the selected vertex indices.
func get_selected_vertices() -> Array[int]:
	var out: Array[int] = []
	out.assign(_selected_vertices)
	return out


# ---------------------------------------------------------------------------
# Edge selection
# ---------------------------------------------------------------------------

## Add [param index] to the edge selection. No-op if already selected.
func select_edge(index: int) -> void:
	if _edge_set.has(index) or not _allows(Mode.EDGE, index):
		return
	_edge_set[index] = true
	mark_added()
	_selected_edges.append(index)
	_on_elements_changed()


## Remove [param index] from the edge selection. No-op if not selected.
func deselect_edge(index: int) -> void:
	if not _edge_set.has(index):
		return
	_edge_set.erase(index)
	_selected_edges.remove_at(_selected_edges.find(index))
	_on_elements_changed()


## Toggle the edge at [param index] in / out of the selection.
func toggle_edge(index: int) -> void:
	if _edge_set.has(index):
		deselect_edge(index)
	else:
		select_edge(index)


## Returns [code]true[/code] if edge [param index] is currently selected.
func is_edge_selected(index: int) -> bool:
	return _edge_set.has(index)


## Returns a copy of the selected edge indices.
func get_selected_edges() -> Array[int]:
	var out: Array[int] = []
	out.assign(_selected_edges)
	return out


# ---------------------------------------------------------------------------
# Face selection
# ---------------------------------------------------------------------------

## Add [param index] to the face selection. No-op if already selected.
func select_face(index: int) -> void:
	if _face_set.has(index) or not _allows(Mode.FACE, index):
		return
	_face_set[index] = true
	mark_added()
	_selected_faces.append(index)
	_on_elements_changed()


## Remove [param index] from the face selection. No-op if not selected.
func deselect_face(index: int) -> void:
	if not _face_set.has(index):
		return
	_face_set.erase(index)
	_selected_faces.remove_at(_selected_faces.find(index))
	_on_elements_changed()


## Toggle the face at [param index] in / out of the selection.
func toggle_face(index: int) -> void:
	if _face_set.has(index):
		deselect_face(index)
	else:
		select_face(index)


## Returns [code]true[/code] if face [param index] is currently selected.
func is_face_selected(index: int) -> bool:
	return _face_set.has(index)


## Returns a copy of the selected face indices.
func get_selected_faces() -> Array[int]:
	var out: Array[int] = []
	out.assign(_selected_faces)
	return out


# ---------------------------------------------------------------------------
# Bulk helpers
# ---------------------------------------------------------------------------

## Whether element [param index] of the active mode is selected.
func is_selected(index: int) -> bool:
	match _mode:
		Mode.VERTEX: return is_vertex_selected(index)
		Mode.EDGE:   return is_edge_selected(index)
		Mode.FACE:   return is_face_selected(index)
	return false


## Select or deselect element [param index] of the active mode.
func set_selected(index: int, selected: bool) -> void:
	match _mode:
		Mode.VERTEX when selected: select_vertex(index)
		Mode.VERTEX:               deselect_vertex(index)
		Mode.EDGE when selected:   select_edge(index)
		Mode.EDGE:                 deselect_edge(index)
		Mode.FACE when selected:   select_face(index)
		Mode.FACE:                 deselect_face(index)


## Select or deselect all of [param indices] in the active mode, and report it only once.
func set_all_selected(indices: Array[int], selected: bool) -> void:
	var changing: Dictionary = {}
	for index: int in indices:
		if is_selected(index) != selected:
			changing[index] = true
	if changing.is_empty():
		return
	var now: Array[int] = get_selected_elements()
	if selected:
		now.append_array(changing.keys())
	else:
		now = now.filter(func(index: int) -> bool: return not changing.has(index))
	set_selected_elements(now)


## Clear all selected elements (without changing mode).
func clear() -> void:
	_selected_vertices.clear()
	_selected_edges.clear()
	_selected_faces.clear()
	_vertex_set.clear()
	_edge_set.clear()
	_face_set.clear()
	_on_elements_changed()


## Returns [code]true[/code] if nothing is selected in any element set.
func is_empty() -> bool:
	return (
		_selected_vertices.is_empty()
		and _selected_edges.is_empty()
		and _selected_faces.is_empty()
	)


## Replace the current vertex selection with [param indices] (bulk assign).
func set_selected_vertices(indices: Array[int]) -> void:
	var allowed: Array[int] = _allowed(Mode.VERTEX, indices)
	if allowed != _selected_vertices:
		pivot = Vector3.INF
	if not allowed.is_empty() and not _vertex_set.has(allowed[-1]):
		mark_added()
	_selected_vertices = allowed
	_vertex_set.clear()
	for vi: int in _selected_vertices:
		_vertex_set[vi] = true
	selection_changed.emit()


## Replace the current edge selection with [param indices] (bulk assign).
func set_selected_edges(indices: Array[int]) -> void:
	var allowed: Array[int] = _allowed(Mode.EDGE, indices)
	if allowed != _selected_edges:
		pivot = Vector3.INF
	if not allowed.is_empty() and not _edge_set.has(allowed[-1]):
		mark_added()
	_selected_edges = allowed
	_edge_set.clear()
	for ei: int in _selected_edges:
		_edge_set[ei] = true
	selection_changed.emit()


## Replace the current face selection with [param indices] (bulk assign).
func set_selected_faces(indices: Array[int]) -> void:
	var allowed: Array[int] = _allowed(Mode.FACE, indices)
	if allowed != _selected_faces:
		pivot = Vector3.INF
	if not allowed.is_empty() and not _face_set.has(allowed[-1]):
		mark_added()
	_selected_faces = allowed
	_face_set.clear()
	for fi: int in _selected_faces:
		_face_set[fi] = true
	selection_changed.emit()


## Put the pivot at [param point], in mesh space, or back with [constant Vector3.INF].
func place_pivot(point: Vector3) -> void:
	pivot = point
	selection_changed.emit()


## Returns a copy of the selected indices of the active mode.
func get_selected_elements() -> Array[int]:
	match _mode:
		Mode.VERTEX: return get_selected_vertices()
		Mode.EDGE:   return get_selected_edges()
		Mode.FACE:   return get_selected_faces()
	return []


## Select the elements at [param indices] instead, whatever the mode.
func set_selected_elements(indices: Array[int]) -> void:
	match _mode:
		Mode.VERTEX: set_selected_vertices(indices)
		Mode.EDGE:   set_selected_edges(indices)
		Mode.FACE:   set_selected_faces(indices)


## Make this the selection that was added to last.  See [member added_at].
func mark_added() -> void:
	_last_added_at += 1
	added_at = _last_added_at


func has_pivot() -> bool:
	return pivot.is_finite()


## The mode, everything selected and the pivot, for [method restore].
func get_state() -> Dictionary:
	return {
		"mode": _mode,
		"vertices": get_selected_vertices(),
		"edges": get_selected_edges(),
		"faces": get_selected_faces(),
		"pivot": pivot,
	}


## Go back to what [method get_state] returned.
func restore(state: Dictionary) -> void:
	set_mode(state["mode"])
	set_selected_vertices(state["vertices"])
	set_selected_edges(state["edges"])
	set_selected_faces(state["faces"])
	place_pivot(state["pivot"])


## Deselect elements that can no longer be selected, such as faces that were hidden.
func drop_unselectable() -> void:
	if _allowed(Mode.VERTEX, _selected_vertices).size() < _selected_vertices.size():
		set_selected_vertices(_selected_vertices)
	if _allowed(Mode.EDGE, _selected_edges).size() < _selected_edges.size():
		set_selected_edges(_selected_edges)
	if _allowed(Mode.FACE, _selected_faces).size() < _selected_faces.size():
		set_selected_faces(_selected_faces)


func _on_elements_changed() -> void:
	pivot = Vector3.INF
	selection_changed.emit()


func _allows(element: Mode, index: int) -> bool:
	return not can_select.is_valid() or can_select.call(element, index)


## A copy of [param indices] without those that cannot be selected.
func _allowed(element: Mode, indices: Array[int]) -> Array[int]:
	return indices.filter(func(index: int) -> bool: return _allows(element, index))

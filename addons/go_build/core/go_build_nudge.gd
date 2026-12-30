## Moves, extrudes and rotates the selection one step at a time with the arrow keys.
## Modelled on the nudge in s&box's Hammer.
##
## Arrows go along the axis that points most that way in the view.  A move is always one
## whole step long, so what is off the grid stays off it by the same amount.
@tool
class_name GoBuildNudge
extends RefCounted

# Self-preloads — dependency order.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _SEL_MGR_SCRIPT       := preload("res://addons/go_build/core/selection_manager.gd")
const _HELPERS_SCRIPT       := preload("res://addons/go_build/core/go_build_transform_helpers.gd")
const _JOINT_EDIT_SCRIPT    := preload("res://addons/go_build/core/go_build_joint_edit.gd")
const _EXTRUDE_SCRIPT       := preload(
		"res://addons/go_build/mesh/operations/extrude_operation.gd")
const _EDGE_EXTRUDE_SCRIPT  := preload(
		"res://addons/go_build/mesh/operations/edge_extrude_operation.gd")
const _TEXTURE_LOCK_SCRIPT  := preload("res://addons/go_build/uv/texture_lock.gd")

## The way each arrow points in the view, as steps to the right and upwards.
const ARROWS: Dictionary = {
	KEY_LEFT: Vector2i(-1, 0), KEY_RIGHT: Vector2i(1, 0),
	KEY_UP: Vector2i(0, 1), KEY_DOWN: Vector2i(0, -1)}


## Which of the [param axes], a basis, points most to the right and which most upwards in a
## view with the basis [param view], as [code][right, up][/code].
static func view_axes(axes: Basis, view: Basis) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for wanted: Vector3 in [view.x, view.y]:
		var best: Vector3 = Vector3.ZERO
		for i: int in 3:
			var axis: Vector3 = axes[i].normalized()
			axis *= signf(axis.dot(wanted))
			# Never one axis for both.
			if (result.is_empty() or absf(axis.dot(result[0])) < 0.9) \
					and axis.dot(wanted) > best.dot(wanted):
				best = axis
		result.append(best)
	return result


## Move the selection of [param node] and its partners, or in Object mode the node, by
## [param move] in world space.  With [param extrudes], the selected faces or edges are
## extruded that way instead, and in Object mode the caller has to copy the node, see
## [method GoBuildObjectTools.copy_nodes].
## With [param locks_textures], faces take their textures along; see [TextureLock].
## Undo calls a move [param title].
static func move(
		node: GoBuildMeshInstance, move: Vector3, extrudes: bool, ur: Object,
		locks_textures: bool = false, title: String = "Nudge") -> void:
	var mode: SelectionManager.Mode = node.selection.get_mode()
	if mode == SelectionManager.Mode.OBJECT:
		if not extrudes:
			_transform_node(node, node.global_transform.translated(move), title, ur)
		return
	var by: Vector3 = node.global_basis.inverse() * move
	if extrudes and mode != SelectionManager.Mode.VERTEX:
		var joint := GoBuildJointEdit.new()
		for each: GoBuildMeshInstance in node.partners.all():
			_extrude(each, each.global_basis.inverse() * move, joint, locks_textures)
		joint.commit(ur)
	else:
		GoBuildTransformHelpers.place_selections(node, title, ur,
				func(each: GoBuildMeshInstance) -> Callable:
					var step: Vector3 = each.global_basis.inverse() * move
					return func(vertex: Vector3) -> Vector3: return vertex + step,
				locks_textures)
	if node.selection.has_pivot():
		node.selection.pivot += by
		node.update_gizmos()


## Rotate the selection of [param node] and its partners around its pivot, or in Object mode the
## node around its origin, by [param angle] around [param axis] in world space.  With
## [param locks_textures], faces take their textures along; see [TextureLock].
static func rotate(
		node: GoBuildMeshInstance, axis: Vector3, angle: float, ur: Object,
		locks_textures: bool = false) -> void:
	var from: Transform3D = node.global_transform
	if node.selection.get_mode() == SelectionManager.Mode.OBJECT:
		_transform_node(node, Transform3D(from.basis.rotated(axis, angle), from.origin),
				"Nudge Rotation", ur)
		return
	var center: Vector3 = GoBuildTransformHelpers.selection_center(node)
	if not center.is_finite():
		return
	var world_center: Vector3 = from * center
	# In world space, so that a stretched node does not bend what is rotated.
	GoBuildTransformHelpers.place_selections(node, "Nudge Rotation", ur,
			func(each: GoBuildMeshInstance) -> Callable:
				var basis: Basis = each.global_basis
				var turn: Basis = basis.inverse() * Basis(axis, angle) * basis
				var around: Vector3 = each.global_transform.affine_inverse() * world_center
				return func(vertex: Vector3) -> Vector3: return around + turn * (vertex - around),
			locks_textures)


static func _transform_node(
		node: GoBuildMeshInstance, to: Transform3D, title: String, ur: Object) -> void:
	if node.has_meta("_edit_lock_"):
		return
	ur.create_action(title)
	ur.add_do_property(node, "global_transform", to)
	ur.add_undo_property(node, "global_transform", node.global_transform)
	ur.commit_action()


## Extrude the selected faces or edges by [param by], in mesh space.
static func _extrude(
		node: GoBuildMeshInstance, by: Vector3, joint: GoBuildJointEdit,
		locks_textures: bool) -> void:
	if node.selection.is_empty():
		return
	var mode: SelectionManager.Mode = node.selection.get_mode()
	var is_face: bool = mode == SelectionManager.Mode.FACE
	var elements: Array[int] = node.selection.get_selected_faces() if is_face \
			else node.selection.get_selected_edges()
	# The new edges, to select them afterwards.  A selected face stays the same.
	var ends: Array[int] = []
	joint.run(node, "Extrude Face" if is_face else "Extrude Edge", func() -> void:
			var mesh: GoBuildMesh = node.go_build_mesh
			var moved: Array[int] = elements
			if is_face:
				ExtrudeOperation.apply(mesh, elements, 0.0)
			else:
				moved = EdgeExtrudeOperation.apply(mesh, elements)
				ends.assign(moved)
			var moving: Array[int] = GoBuildTransformHelpers.vertices_of(mesh, mode, moved)
			var lock := TextureLock.new(mesh, moving) if locks_textures else null
			for index: int in moving:
				mesh.vertices[index] += by
			if lock != null:
				lock.release()
			mesh.rebuild_coincident_groups())
	if not ends.is_empty():
		node.selection.set_selected_edges(ends)

## Undoable edits to whole [GoBuildMeshInstance] nodes: merge, combine, separate, move
## the origin, bake the scale and replace a material.
##
## Modelled on the Object mode operations in s&box's Hammer.  Every function adds one
## action to [param ur], an [EditorUndoRedoManager], or none when there is nothing to
## do.  The nodes must be in the tree and have a mesh.
##
## Children are never disturbed: they stay where they are in the world.  Textures stay
## in place too when the origin or scale changes.
@tool
class_name GoBuildObjectTools
extends RefCounted

# Self-preloads — dependency order.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MERGE_SCRIPT         := preload(
		"res://addons/go_build/mesh/operations/merge_meshes_operation.gd")
const _BOOLEAN_SCRIPT       := preload(
		"res://addons/go_build/mesh/operations/boolean_operation.gd")
const _SEPARATE_SCRIPT      := preload(
		"res://addons/go_build/mesh/operations/separate_operation.gd")
const _TRANSFORM_SCRIPT     := preload(
		"res://addons/go_build/mesh/operations/transform_operation.gd")
const _FLIP_SCRIPT          := preload(
		"res://addons/go_build/mesh/operations/flip_normals_operation.gd")
const _MATERIAL_SCRIPT      := preload(
		"res://addons/go_build/mesh/operations/material_assign_operation.gd")
const _WELD_SCRIPT          := preload(
		"res://addons/go_build/mesh/operations/weld_operation.gd")
const _HELPERS_SCRIPT       := preload(
		"res://addons/go_build/core/go_build_transform_helpers.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")


# ---------------------------------------------------------------------------
# Origin and scale
# ---------------------------------------------------------------------------

## Move each node's origin to the middle of its mesh's bounding box.
static func center_origins(nodes: Array[GoBuildMeshInstance], ur: Object) -> void:
	_change_frames("Center Origin", nodes, ur,
			func(node: GoBuildMeshInstance, _transform: Transform3D) -> Transform3D:
				return _shift(-node.go_build_mesh.compute_aabb().get_center()))


## Move [param node]'s origin to [param point], in its mesh space.
static func move_origin(node: GoBuildMeshInstance, point: Vector3, ur: Object) -> void:
	_change_frames("Move Origin", [node], ur,
			func(_node: GoBuildMeshInstance, _transform: Transform3D) -> Transform3D:
				return _shift(-point))


## Put each node's own scale into its mesh, leaving the node with a scale of 1.
static func bake_scales(nodes: Array[GoBuildMeshInstance], ur: Object) -> void:
	_change_frames("Bake Scale", nodes, ur,
			func(_node: GoBuildMeshInstance, transform: Transform3D) -> Transform3D:
				if transform.basis.determinant() == 0.0:
					return Transform3D.IDENTITY  # Flattened; cannot be undone in the mesh.
				var rotation := Basis(transform.basis.get_rotation_quaternion())
				return Transform3D(rotation.inverse() * transform.basis, Vector3.ZERO))


## Put each node's own rotation into its mesh, leaving the node unrotated.
static func bake_rotations(nodes: Array[GoBuildMeshInstance], ur: Object) -> void:
	_change_frames("Bake Rotation", nodes, ur,
			func(_node: GoBuildMeshInstance, transform: Transform3D) -> Transform3D:
				if transform.basis.determinant() == 0.0:
					return Transform3D.IDENTITY  # Flattened; cannot be undone in the mesh.
				var rotation := Basis(transform.basis.get_rotation_quaternion())
				var stretch: Basis = rotation.inverse() * transform.basis
				return Transform3D(stretch.inverse() * transform.basis, Vector3.ZERO))


static func _shift(offset: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, offset)


## Give nodes another transform while everything looks the same.
## [param change_of] is called as [code]change_of(node, transform)[/code] and returns
## what to apply to the node's mesh; the node's transform and those of its children
## make up for it.
static func _change_frames(
		action: String, nodes: Array[GoBuildMeshInstance], ur: Object,
		change_of: Callable) -> void:
	# Parents first, because they adjust the transforms of their children.
	var transforms: Dictionary = {}
	var changes: Dictionary = {}
	for node: GoBuildMeshInstance in _parents_first(nodes):
		var transform: Transform3D = transforms.get(node, node.transform)
		var change: Transform3D = change_of.call(node, transform)
		if change.is_equal_approx(Transform3D.IDENTITY):
			continue
		changes[node] = change
		transforms[node] = transform * change.affine_inverse()
		for child: Node in _own_children(node):
			if child is Node3D and not child.top_level:
				transforms[child] = change * transforms.get(child, child.transform)
	if changes.is_empty():
		return

	ur.create_action(action)
	# World-space UVs depend on the transforms, so those go first both ways.
	for node: Node3D in transforms:
		ur.add_do_property(node, "transform", transforms[node])
		ur.add_undo_property(node, "transform", node.transform)
	for node: GoBuildMeshInstance in changes:
		var change: Transform3D = changes[node]
		ur.add_do_property(node, "auto_uv_frame", node.auto_uv_frame * change.affine_inverse())
		ur.add_undo_property(node, "auto_uv_frame", node.auto_uv_frame)
		_edit_mesh(ur, node, TransformOperation.apply.bind(change))
	ur.commit_action()
	# Undo brings the old one back, with the selection.
	for node: GoBuildMeshInstance in changes:
		if node.selection.has_pivot():
			node.selection.pivot = changes[node] * node.selection.pivot


# ---------------------------------------------------------------------------
# Flip and copy
# ---------------------------------------------------------------------------

## Mirror [param nodes] in place along [param axis], an axis of the world: a single one around
## its origin, several around the middle of all.  The nodes keep their rotation and scale.
static func flip(nodes: Array[GoBuildMeshInstance], axis: Vector3, ur: Object) -> void:
	nodes = _parents_first(nodes).filter(func(node: GoBuildMeshInstance) -> bool:
			return node.global_basis.determinant() != 0.0)
	if nodes.is_empty():
		return
	var center: Vector3 = nodes[0].global_position
	if nodes.size() > 1:
		var bounds: AABB = nodes[0].global_transform * nodes[0].go_build_mesh.compute_aabb()
		for node: GoBuildMeshInstance in nodes:
			bounds = bounds.merge(node.global_transform * node.go_build_mesh.compute_aabb())
		center = bounds.get_center()
	var mirror := Basis.from_scale(Vector3.ONE - 2.0 * axis.abs())

	ur.create_action("Flip")
	var moves: Dictionary = {}
	for node: GoBuildMeshInstance in nodes:
		moves[node] = -2.0 * axis * axis.dot(node.global_position - center)
		var move: Vector3 = moves[node]
		if node.get_parent() is Node3D and not node.top_level:
			# The node goes along with the nearest one above it that moves.
			var above: Node = node.get_parent()
			while above != null and not moves.has(above):
				above = above.get_parent()
			move = node.get_parent().global_basis.inverse() * (move - moves.get(above, Vector3.ZERO))
		ur.add_do_property(node, "position", node.position + move)
		ur.add_undo_property(node, "position", node.position)
		_edit_mesh(ur, node, TransformOperation.apply.bind(Transform3D(
				node.global_basis.inverse() * mirror * node.global_basis, Vector3.ZERO)))
	ur.commit_action()


## Turn the meshes of [param nodes] inside out.
static func flip_normals(nodes: Array[GoBuildMeshInstance], ur: Object) -> void:
	ur.create_action("Flip Mesh Normals")
	for node: GoBuildMeshInstance in nodes:
		_edit_mesh(ur, node, func(mesh: GoBuildMesh) -> void:
				var faces: Array[int] = []
				faces.assign(range(mesh.faces.size()))
				FlipNormalsOperation.apply(mesh, faces))
	ur.commit_action()


## Copy each of [param nodes] [param count] times.  [param next] is called with the global
## transform of the node, or of the copy before, and returns that of the next copy.  Returns the
## copies.
static func copy_nodes(
		nodes: Array[GoBuildMeshInstance], count: int, next: Callable,
		ur: Object) -> Array[GoBuildMeshInstance]:
	var copies: Array[GoBuildMeshInstance] = []
	ur.create_action("Copy Nodes")
	for node: GoBuildMeshInstance in nodes:
		var global: Transform3D = node.global_transform
		for i: int in count:
			global = next.call(global)
			copies.append(node.add_copy(ur, node.go_build_mesh.copy(), global))
	ur.commit_action()
	return copies


## Those of [param candidates] whose faces are connected like those of one of [param nodes].
static func built_alike(
		nodes: Array[GoBuildMeshInstance],
		candidates: Array[GoBuildMeshInstance]) -> Array[GoBuildMeshInstance]:
	var wanted: Array = nodes.map(
			func(node: GoBuildMeshInstance) -> int: return node.hash_faces())
	return candidates.filter(
			func(node: GoBuildMeshInstance) -> bool: return node.hash_faces() in wanted)


# ---------------------------------------------------------------------------
# Materials
# ---------------------------------------------------------------------------

## Replace the material [param find] by [param replacement] on all faces of
## [param nodes] that have it.  With [code]null[/code], find faces without a material.
static func replace_material(
		nodes: Array[GoBuildMeshInstance], find: Material, replacement: Material,
		ur: Object) -> void:
	var matching: Array[GoBuildMeshInstance] = nodes.filter(
			func(node: GoBuildMeshInstance) -> bool:
				return not MaterialAssignOperation.faces_with(node.go_build_mesh, find).is_empty())
	if matching.is_empty():
		return
	ur.create_action("Replace Material")
	for node: GoBuildMeshInstance in matching:
		_edit_mesh(ur, node, MaterialAssignOperation.replace.bind(find, replacement))
	ur.commit_action()


# ---------------------------------------------------------------------------
# Merge and boolean
# ---------------------------------------------------------------------------

## Merge [param nodes] into one of them, which is returned: the first, or a node above
## it if that is being merged too.  The others are removed, and their children move to
## the one that stays.
static func merge(nodes: Array[GoBuildMeshInstance], ur: Object) -> GoBuildMeshInstance:
	var target: GoBuildMeshInstance = node_to_keep(nodes)
	if nodes.size() < 2:
		return target
	var parts: Array[Array] = []
	for source: GoBuildMeshInstance in _deepest_first(nodes, target):
		parts.append([mesh_for_merge(source, target), placement(source, target)])
	replace("Merge Meshes", nodes, target, ur, func(mesh: GoBuildMesh) -> void:
		for part: Array in parts:
			MergeMeshesOperation.apply(mesh, part[0], part[1]))
	return target


## Join the selected vertices of [param nodes] in one, halfway between all of them, and the
## nodes in [param target].  Returns that vertex, or none if no face uses it any more.
static func merge_vertices(
		nodes: Array[GoBuildMeshInstance], target: GoBuildMeshInstance,
		ur: Object) -> Array[int]:
	var parts: Array[Array] = []
	var joined: Array[int] = []
	var places: Array[Vector3] = []
	var first: int = 0
	for node: GoBuildMeshInstance in [target] + _deepest_first(nodes, target):
		var to_target: Transform3D = placement(node, target)
		if node != target:
			parts.append([mesh_for_merge(node, target), to_target])
		for vi: int in node.selection.get_selected_vertices():
			places.append(to_target * node.go_build_mesh.vertices[vi])
		# With the ones in the same place, as a click selects only one of them.
		for vi: int in GoBuildTransformHelpers.get_affected_vertex_indices(node):
			joined.append(vi + first)
		first += node.go_build_mesh.vertices.size()
	var middle: Vector3 = places.reduce(func(a: Vector3, b: Vector3) -> Vector3:
			return a + b) / places.size()

	replace("Merge Vertices", nodes, target, ur, func(mesh: GoBuildMesh) -> void:
		for part: Array in parts:
			MergeMeshesOperation.append(mesh, part[0], part[1])
		for vi: int in joined:
			mesh.vertices[vi] = middle
		WeldOperation.apply_merge(mesh, joined))
	var found: Array[int] = []
	for vi: int in target.go_build_mesh.vertices.size():
		if found.is_empty() and target.go_build_mesh.vertices[vi].is_equal_approx(middle):
			found.append(vi)
	return found


## Combine two solids with [BooleanOperation]; with SUBTRACT, [param second] is cut out
## of [param first].  The result goes where [method merge] would put it, and that node is
## returned.  Returns [code]null[/code], changing nothing, if nothing would be left.
## Pass what [method combined_mesh] returned as [param result] to save doing it again.
static func combine(
		first: GoBuildMeshInstance, second: GoBuildMeshInstance,
		mode: BooleanOperation.Mode, ur: Object,
		result: GoBuildMesh = null) -> GoBuildMeshInstance:
	var nodes: Array[GoBuildMeshInstance] = [first, second]
	var target: GoBuildMeshInstance = node_to_keep(nodes)
	if result == null:
		result = combined_mesh(first, second, mode)
	if result.faces.is_empty():
		return null
	var action: String = "Boolean " + BooleanOperation.Mode.find_key(mode).capitalize()
	replace(action, nodes, target, ur, func(mesh: GoBuildMesh) -> void:
		mesh.restore_snapshot(result.take_snapshot()))
	return target


## The mesh [method combine] makes, in the mesh space of the node that stays.
static func combined_mesh(
		first: GoBuildMeshInstance, second: GoBuildMeshInstance,
		mode: BooleanOperation.Mode) -> GoBuildMesh:
	var target: GoBuildMeshInstance = node_to_keep([first, second])
	var result: GoBuildMesh = mesh_for_merge(first, target)
	if first != target:
		TransformOperation.apply(result, placement(first, target))
	var cutter: GoBuildMesh = second.go_build_mesh if _is_textured_alike(second, target) \
			else mesh_for_merge(second, target)
	BooleanOperation.apply(result, cutter, placement(second, target), mode)
	return result


## The first of [param nodes], or a node above it if that is one of them too.
static func node_to_keep(nodes: Array[GoBuildMeshInstance]) -> GoBuildMeshInstance:
	var target: GoBuildMeshInstance = nodes[0]
	for node: GoBuildMeshInstance in nodes:
		if node.is_ancestor_of(target):
			target = node
	return target


## Where [param source]'s mesh is in [param target]'s mesh space.
static func placement(
		source: GoBuildMeshInstance, target: GoBuildMeshInstance) -> Transform3D:
	return target.global_transform.affine_inverse() * source.global_transform


## Edit [param target]'s mesh with [param edit], which is given it, and remove the rest of
## [param nodes], in one action.
static func replace(
		action: String, nodes: Array[GoBuildMeshInstance], target: GoBuildMeshInstance,
		ur: Object, edit: Callable) -> void:
	# So that nothing is removed along with its parent.
	var sources: Array[GoBuildMeshInstance] = _deepest_first(nodes, target)

	ur.create_action(action)
	for source: GoBuildMeshInstance in sources:
		for child: Node in _children_to_keep(source, sources):
			ur.add_do_method(child, "reparent", target)
		ur.add_do_method(source.get_parent(), "remove_child", source)
		ur.add_undo_reference(source)
	_edit_mesh(ur, target, edit)

	sources.reverse()
	for source: GoBuildMeshInstance in sources:
		ur.add_undo_method(source.get_parent(), "add_child", source, true)
		ur.add_undo_method(source, "set_owner", source.owner)
		for child: Node in _children_to_keep(source, sources):
			ur.add_undo_method(child, "reparent", source)
			ur.add_undo_property(child, "name", child.name)
			if child is Node3D:
				ur.add_undo_property(child, "transform", child.transform)
	# Only once everything is back can it be put in its old order.
	var parents: Dictionary = {}
	for source: GoBuildMeshInstance in sources:
		parents[source.get_parent()] = true
		parents[source] = true
	for parent: Node in parents:
		var children: Array[Node] = _own_children(parent)
		for i: int in children.size():
			ur.add_undo_method(parent, "move_child", children[i], i)
	ur.commit_action()
	target.selection.clear()


## [param nodes] without [param target].
static func _deepest_first(
		nodes: Array[GoBuildMeshInstance],
		target: GoBuildMeshInstance) -> Array[GoBuildMeshInstance]:
	var sources: Array[GoBuildMeshInstance] = _parents_first(nodes)
	sources.erase(target)
	sources.reverse()
	return sources


## A copy of [param source]'s mesh whose faces remember how it was textured, if
## [param target] would texture them another way.
static func mesh_for_merge(
		source: GoBuildMeshInstance, target: GoBuildMeshInstance) -> GoBuildMesh:
	var mesh: GoBuildMesh = source.go_build_mesh.copy()
	if _is_textured_alike(source, target):
		return mesh
	for face: GoBuildFace in mesh.faces:
		if face.uv_projection_mode != GoBuildFace.UvMode.NONE:
			continue
		face.uv_projection_mode = source.auto_uv_mode
		if source.auto_uv_mode == GoBuildFace.UvMode.NONE:
			face.uv_projection_mode = GoBuildFace.UvMode.CUSTOM
		face.uv_scale = source.auto_uv_scale
		face.uv_offset = source.auto_uv_offset
		face.uv_seam_rotation = source.auto_uv_seam_rotation
	return mesh


static func _is_textured_alike(a: GoBuildMeshInstance, b: GoBuildMeshInstance) -> bool:
	return a.auto_uv_mode == b.auto_uv_mode \
			and a.auto_uv_scale == b.auto_uv_scale \
			and a.auto_uv_offset == b.auto_uv_offset \
			and a.auto_uv_seam_rotation == b.auto_uv_seam_rotation


## The children of [param source] that outlive it.  Those that belong to it as an
## instanced scene do not.
static func _children_to_keep(
		source: GoBuildMeshInstance, sources: Array[GoBuildMeshInstance]) -> Array[Node]:
	return _own_children(source).filter(func(child: Node) -> bool:
		return child.owner != source \
				and not (child is GoBuildMeshInstance and child in sources))


# ---------------------------------------------------------------------------
# Separate
# ---------------------------------------------------------------------------

## Split the loose parts of each node's mesh into nodes of their own.  Returns all the
## nodes the parts are in now.  The first part stays in the original node; the others
## get their origin in the middle.
static func separate(
		nodes: Array[GoBuildMeshInstance], ur: Object) -> Array[GoBuildMeshInstance]:
	var parts: Dictionary = {}
	for node: GoBuildMeshInstance in nodes:
		parts[node] = SeparateOperation.find_parts(node.go_build_mesh)
	return _split(parts, ur)


## Move the faces at [param face_indices] of [param node] into a node of their own.
static func separate_faces(
		node: GoBuildMeshInstance, face_indices: Array[int],
		ur: Object) -> Array[GoBuildMeshInstance]:
	var rest: Array[int] = []
	for fi: int in node.go_build_mesh.faces.size():
		if not fi in face_indices:
			rest.append(fi)
	return _split({node: [face_indices] if rest.is_empty() else [rest, face_indices]}, ur)


## [param parts] maps each node to the lists of faces to split it into.
static func _split(parts: Dictionary, ur: Object) -> Array[GoBuildMeshInstance]:
	var result: Array[GoBuildMeshInstance] = []
	result.assign(parts.keys())
	if parts.values().all(func(lists: Array) -> bool: return lists.size() < 2):
		return result
	ur.create_action("Separate Mesh")
	for node: GoBuildMeshInstance in parts:
		var lists: Array = parts[node]
		if lists.size() < 2:
			continue
		for i: int in range(1, lists.size()):
			var part: GoBuildMesh = node.go_build_mesh.copy()
			SeparateOperation.keep_only(part, lists[i])
			var center: Vector3 = part.compute_aabb().get_center()
			TransformOperation.apply(part, _shift(-center))
			var copy: GoBuildMeshInstance = node.add_copy(
					ur, part, node.global_transform * _shift(center))
			copy.auto_uv_frame = node.auto_uv_frame * _shift(center)
			result.append(copy)
		_edit_mesh(ur, node, SeparateOperation.keep_only.bind(lists[0]))
	ur.commit_action()
	for node: GoBuildMeshInstance in parts:
		node.selection.clear()
	return result


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Add [param edit], called with the mesh, to the current action.
static func _edit_mesh(ur: Object, node: GoBuildMeshInstance, edit: Callable) -> void:
	ur.add_do_method(node, "_do_operation", func() -> void: edit.call(node.go_build_mesh))
	ur.add_undo_method(node, "restore_and_bake", node.go_build_mesh.take_snapshot())


## The children of [param node] that are part of the scene.  Those without an owner are
## made by scripts, like the collision body of a mesh node, and are not saved.
static func _own_children(node: Node) -> Array[Node]:
	return node.get_children().filter(func(child: Node) -> bool: return child.owner != null)


static func _parents_first(nodes: Array[GoBuildMeshInstance]) -> Array[GoBuildMeshInstance]:
	var sorted: Array[GoBuildMeshInstance] = nodes.duplicate()
	sorted.sort_custom(func(a: Node, b: Node) -> bool:
		return a.get_path().get_name_count() < b.get_path().get_name_count())
	return sorted


## The nodes with a mesh in the scene of [param root] that are saved with that scene.
## Leaves out what is inside other scenes placed in it, unless those have editable
## children.
static func meshes_in_scene(root: Node) -> Array[GoBuildMeshInstance]:
	var result: Array[GoBuildMeshInstance] = []
	var candidates: Array[Node] = [root]
	candidates.append_array(root.find_children("*", "MeshInstance3D"))
	for node: Node in candidates:
		if node is GoBuildMeshInstance and node.go_build_mesh != null \
				and (node == root or node.owner == root
				or root.is_editable_instance(node.owner)):
			result.append(node)
	return result


## Add a straight [Path3D] next to [param node], from [param from] to [param to] in world
## space, for the user to shape.
static func add_path(
		node: GoBuildMeshInstance, from: Vector3, to: Vector3, ur: Object) -> Path3D:
	var path := Path3D.new()
	path.name = "Path"
	path.curve = Curve3D.new()
	path.curve.add_point(Vector3.ZERO)
	path.curve.add_point(to - from)
	# The scene root cannot have a sibling.
	var parent: Node = node if node.owner == null else node.get_parent()
	path.transform = Transform3D(Basis.IDENTITY, from)
	if parent is Node3D:
		path.transform = parent.global_transform.affine_inverse() * path.transform
	ur.create_action("Add Path")
	ur.add_do_method(parent, "add_child", path, true)
	ur.add_do_method(path, "set_owner", node if node.owner == null else node.owner)
	ur.add_do_reference(path)
	ur.add_undo_method(parent, "remove_child", path)
	ur.commit_action()
	return path

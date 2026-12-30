## A [MeshInstance3D] that owns a [GoBuildMesh] resource.
##
## Assign a [GoBuildMesh] to [member go_build_mesh] and the node automatically
## bakes it into a rendered [ArrayMesh]. All modelling operations should call
## [method bake] after mutating the resource to keep the visual mesh in sync.
##
## This is the scene-tree node the GoBuild EditorPlugin edits. Add one via
## [b]Add Node → GoBuildMeshInstance[/b].
@tool
class_name GoBuildMeshInstance
extends MeshInstance3D

## Emitted after every [method bake] (including undo/redo restores).
## The panel subscribes to this to keep the stats label in sync.
signal mesh_changed

## Emitted after [member mesh] was filled or its materials were set, also by previews.
signal look_changed

enum CollisionType { CONCAVE, CONVEX }

# Self-preload: Godot's startup script scan processes core/ files alphabetically,
# reaching this file before selection_manager.gd.  The explicit preload forces
# SelectionManager to be registered before this script is compiled.
const _SEL_MGR_SCRIPT          := preload("res://addons/go_build/core/selection_manager.gd")
const _SEL_HELPERS_SCRIPT      := preload("res://addons/go_build/core/selection_helpers.gd")
const _PARTNERS_SCRIPT         := preload("res://addons/go_build/core/go_build_partners.gd")
const _PLANAR_UV_SCRIPT        := preload("res://addons/go_build/uv/planar_projection.gd")
const _BOX_UV_SCRIPT           := preload("res://addons/go_build/uv/box_projection.gd")
const _CYLINDRICAL_UV_SCRIPT   := preload("res://addons/go_build/uv/cylindrical_projection.gd")
const _SPHERICAL_UV_SCRIPT     := preload("res://addons/go_build/uv/spherical_projection.gd")
const _TEXTURE_AXES_SCRIPT     := preload("res://addons/go_build/uv/texture_axes.gd")
const _VC_OP_SCRIPT            := \
		preload("res://addons/go_build/mesh/operations/vertex_color_operation.gd")
const _DRAWN_FACES_SCRIPT      := \
		preload("res://addons/go_build/mesh/go_build_drawn_faces.gd")
const _MESH_SCRIPT             := preload("res://addons/go_build/mesh/go_build_mesh.gd")
## Marks the materials of [method set_view_material].
const _VIEW_META := &"go_build_view"

const _FACE_SCRIPT             := preload("res://addons/go_build/mesh/go_build_face.gd")

# ---------------------------------------------------------------------------
# Mesh (ungrouped)
# ---------------------------------------------------------------------------

## The editable mesh resource. Assigning a new resource immediately bakes it.
@export var go_build_mesh: GoBuildMesh:
	set(value):
		if go_build_mesh != null:
			go_build_mesh.users.erase(get_instance_id())
		go_build_mesh = value
		# A mesh that was saved or that a node uses already carries its UVs.  While a
		# scene loads or a node is duplicated this also runs before auto_uv_mode is
		# set, so projecting here would overwrite them.
		if go_build_mesh != null:
			var is_new: bool = go_build_mesh.resource_path.is_empty() \
					and go_build_mesh.users.is_empty()
			go_build_mesh.users[get_instance_id()] = true
			if is_new and auto_uv_mode != GoBuildFace.UvMode.NONE:
				_apply_auto_uv()
		bake()

# ---------------------------------------------------------------------------
# Collision
# ---------------------------------------------------------------------------

@export_group("Collision")

@export var use_collision: bool = true:
	set(value):
		use_collision = value
		_update_collision()

@export var collision_type: GoBuildMeshInstance.CollisionType = CollisionType.CONCAVE:
	set(value):
		collision_type = value
		_update_collision()

@export var collision_layer: int = 1:
	set(value):
		collision_layer = value
		if _collision_body != null and is_instance_valid(_collision_body):
			_collision_body.collision_layer = value

@export var collision_mask: int = 1:
	set(value):
		collision_mask = value
		if _collision_body != null and is_instance_valid(_collision_body):
			_collision_body.collision_mask = value

@export var collision_disable_mode: StaticBody3D.DisableMode = StaticBody3D.DISABLE_MODE_REMOVE:
	set(value):
		collision_disable_mode = value
		if _collision_body != null and is_instance_valid(_collision_body):
			_collision_body.disable_mode = value

@export var collision_input_ray_pickable: bool = false:
	set(value):
		collision_input_ray_pickable = value
		if _collision_body != null and is_instance_valid(_collision_body):
			_collision_body.input_ray_pickable = value

# ---------------------------------------------------------------------------
# Auto UV
# ---------------------------------------------------------------------------

@export_group("Auto UV")

## Global auto-UV mode applied after every modelling operation.
##
## [constant GoBuildFace.UvMode.NONE] disables automatic re-projection.
## Any other value projects all faces whose [member GoBuildFace.uv_projection_mode]
## is [constant GoBuildFace.UvMode.NONE] (i.e. not explicitly set by the user)
## using the chosen algorithm.  Faces with an explicit per-face mode are left
## unchanged; they keep the projection that was last manually applied.
@export var auto_uv_mode: GoBuildFace.UvMode = GoBuildFace.UvMode.PLANAR

## Scale multiplier for auto-UV projection.  Higher values tile the UVs smaller.
@export var auto_uv_scale: float = 1.0

## UV offset applied during auto-UV projection.
@export var auto_uv_offset: Vector2 = Vector2.ZERO

## Seam rotation in radians for cylindrical / spherical auto-UV projection.
@export var auto_uv_seam_rotation: float = 0.0

## Maps the mesh into the space that Planar UVs are projected in.  It makes up for
## changes to the node's origin and scale, so that textures stay where they are; see
## [GoBuildObjectTools].  Saved, but not shown in the inspector.
@export var auto_uv_frame: Transform3D = Transform3D.IDENTITY

## Per-instance selection state: which mode is active and which elements are
## selected. The gizmo and panel both hold a reference to this object.
var selection: SelectionManager = SelectionManager.new()

## Other nodes whose parts are edited along with those of this one.
var partners := GoBuildPartners.new(self)

## The channel of the mesh that is shown as its vertex colours.  Only changes how this node
## looks, from the next bake on; [member go_build_mesh] keeps its own colours.
var shown_channel: VertexColorOperation.TargetChannel = VertexColorOperation.TargetChannel.COLOR

var _collision_body: StaticBody3D = null
var _collision_shape: CollisionShape3D = null

## When true, [method bake] applies double-sided (cull-disabled) surface
## override materials so back-faces are visible in the editor viewport.
## Enabled by the plugin while this node is being edited; never exported.
var _edit_cull_override: bool = false

## [member shown_channel] during [method hide_edit_view].
var _hidden_channel: VertexColorOperation.TargetChannel = VertexColorOperation.TargetChannel.COLOR

## Persistent ArrayMesh used during parameter-preview so [member mesh] is never
## reassigned (which would trigger Godot's inspector property notification).
## Null when no preview is active.
var _preview_mesh: ArrayMesh = null
## What [method show_changes] drew last, or null.
var _drawn_faces: GoBuildDrawnFaces = null

## What was selected before object mode: its [code]mode[/code] and [code]indices[/code], and the
## [code]faces[/code] of the mesh, without which the indices mean nothing.
var _before_object_mode: Dictionary = {}


func _init() -> void:
	selection.can_select = _can_select


func _ready() -> void:
	# After a scene reload the mesh data (vertices, faces, material_slots) is
	# restored by Godot's serialiser, but the derived caches (edges,
	# coincident_groups) are never stored — they are plain vars with no @export.
	# Rebuild them so the gizmo and drag system have consistent data on the
	# very first frame.
	if go_build_mesh != null:
		go_build_mesh.rebuild_edges()
	bake()
	if use_collision:
		_ensure_collision_nodes()
		_update_collision_shape()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		hide_edit_view()
	elif what == NOTIFICATION_EDITOR_POST_SAVE:
		show_edit_view()
	if what == NOTIFICATION_PREDELETE and go_build_mesh != null:
		go_build_mesh.users.erase(get_instance_id())


func _validate_property(property: Dictionary) -> void:
	if not use_collision:
		var hidden := ["collision_type", "collision_layer", "collision_mask",
				"collision_disable_mode", "collision_input_ray_pickable"]
		if property.name in hidden:
			property.usage = property.usage & ~PROPERTY_USAGE_EDITOR
	if property.name == "auto_uv_frame":
		property.usage = property.usage & ~PROPERTY_USAGE_EDITOR
	if property.name == "auto_uv_mode":
		# These describe a single face; they are not something to project a mesh with.
		property.hint_string = property.hint_string.replace(",Custom:5", "").replace(",Axes:6", "")
	if property.name == "collision_layer" or property.name == "collision_mask":
		property.hint = PROPERTY_HINT_LAYERS_3D_PHYSICS


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Give this node a mesh of its own if other nodes use the same one, as duplicated nodes
## do.  Call this before changing the mesh; [method apply_operation] does so itself.
## It looks the same afterwards, so there is nothing to undo.
func own_mesh() -> void:
	if go_build_mesh == null or go_build_mesh.users.size() < 2:
		return
	var copy: GoBuildMesh = go_build_mesh.copy()
	copy.users[get_instance_id()] = true  # Not new, so its UVs are kept.
	go_build_mesh = copy


## Call before changing the mesh outside [method apply_operation], such as for a preview.
## Returns the snapshot to go back to.  Get [member go_build_mesh] after this, because
## [method own_mesh] can replace it.
func begin_edit() -> Dictionary:
	own_mesh()
	return go_build_mesh.take_snapshot()


## Rebuild the [ArrayMesh] from [member go_build_mesh] and apply it to this node.
## Call this after any mutation to the GoBuildMesh data.
func bake() -> void:
	_bake_internal(true)
	_update_collision_shape()


## Same as [method bake] but does not emit [signal mesh_changed].
## Use when the caller needs to modify the mesh and then do additional work
## before external observers should react — avoids disconnect/reconnect dances.
func bake_silently() -> void:
	_bake_internal(false)
	_update_collision_shape()


## The colours of [member shown_channel], one per vertex, or none if the mesh has no colours.
func shown_colors(source: GoBuildMesh = go_build_mesh) -> Array[Color]:
	var colors: Array[Color] = _VC_OP_SCRIPT._get_channel(source, shown_channel)
	if shown_channel == VertexColorOperation.TargetChannel.COLOR \
			or colors.size() == source.vertices.size():
		return colors
	var blank: Array[Color] = []
	blank.resize(source.vertices.size())
	blank.fill(Color(0.0, 0.0, 0.0, 0.0))
	return blank


func _bake_shown_into(
		target: ArrayMesh, source: GoBuildMesh = go_build_mesh,
		drawn: GoBuildDrawnFaces = null) -> void:
	var own_colors: Array[Color] = source.vertex_colors
	source.vertex_colors = shown_colors(source)
	source.bake_into(target, drawn)
	source.vertex_colors = own_colors


func _bake_internal(emit_changed: bool) -> void:
	if go_build_mesh == null:
		mesh = null
		if emit_changed:
			mesh_changed.emit()
		return
	var baked := ArrayMesh.new()
	_bake_shown_into(baked)
	mesh = baked
	_ensure_vertex_alpha_materials()
	if _edit_cull_override:
		_apply_cull_overrides()
	look_changed.emit()
	if emit_changed:
		mesh_changed.emit()


## Rebuild the mesh in-place when possible, avoiding [member mesh] reassignment.
##
## This is ideal for high-frequency editor updates (e.g. object-mode world-space
## UV refresh) because it reuses the same [ArrayMesh] object reference.
##
## Only for changes to UVs and materials: collision is slow to build and is left as it is.
## Use [method bake] once the shape has changed.
func bake_in_place() -> void:
	if go_build_mesh == null:
		mesh = null
		return
	var target: ArrayMesh = mesh as ArrayMesh
	if target == null:
		target = ArrayMesh.new()
		mesh = target
	_bake_shown_into(target)
	if _edit_cull_override:
		_apply_cull_overrides()
	look_changed.emit()
	mesh_changed.emit()


## Begin preview mode: allocate a persistent [ArrayMesh] and assign it to
## [member mesh] once.  Subsequent [method bake_preview] calls repopulate it
## in-place without reassigning [member mesh], so no inspector notification fires.
## Call [method end_preview] on commit or cancel to restore normal operation.
func begin_preview() -> void:
	if _preview_mesh != null:
		return  # Already in preview mode.
	_preview_mesh = ArrayMesh.new()
	mesh = _preview_mesh


func is_previewing() -> bool:
	return _preview_mesh != null


## End preview mode: clear the persistent preview mesh reference.
## The caller must follow with [method bake] or [method restore_and_bake] to
## reassign [member mesh] properly (with cull overrides and [signal mesh_changed]).
func end_preview() -> void:
	_preview_mesh = null
	_drawn_faces = null
	if go_build_mesh != null:
		go_build_mesh.end_rewinding()


## Preview-only bake: repopulates [member _preview_mesh] in-place without
## reassigning [member mesh], emitting [signal mesh_changed], or applying
## cull overrides.  The inspector does not see a property change.
##
## Requires [method begin_preview] to have been called first.
## Falls back to a regular [method bake] if preview mode is not active.
func bake_preview() -> void:
	if go_build_mesh == null:
		mesh = null
		return
	if _preview_mesh == null:
		# Preview mode not initialised — fall back gracefully.
		bake()
		return
	_bake_shown_into(_preview_mesh)
	look_changed.emit()


## Project the UVs and show the mesh as it is now, working out only the faces that changed since
## the last call.  Otherwise like [method bake_preview] after [method _apply_auto_uv].
func show_changes() -> void:
	if go_build_mesh == null or _preview_mesh == null:
		if auto_uv_mode != GoBuildFace.UvMode.NONE:
			_apply_auto_uv()
		bake_preview()
		return
	if _drawn_faces == null:
		_drawn_faces = GoBuildDrawnFaces.new()
	_drawn_faces.update(go_build_mesh, [auto_uv_mode, auto_uv_scale, auto_uv_offset,
			auto_uv_seam_rotation, auto_uv_frame, _get_uv_projection_transform()])
	if auto_uv_mode != GoBuildFace.UvMode.NONE:
		apply_auto_uv_to(go_build_mesh, _drawn_faces)
	_bake_shown_into(_preview_mesh, go_build_mesh, _drawn_faces)
	look_changed.emit()


## Show [param source] on this node in place of [member go_build_mesh], which is left
## alone, so saving meanwhile keeps the real mesh.  Call [method end_preview] and then
## [method bake] or [method bake_silently] to go back.
func show_preview(source: GoBuildMesh) -> void:
	begin_preview()
	_bake_shown_into(_preview_mesh, source)
	look_changed.emit()


## Create a node with the same settings, transform and groups as this one that owns
## [param copy_mesh].  Children are not copied, and it is not added to the scene.
func copy_with_mesh(copy_mesh: GoBuildMesh) -> GoBuildMeshInstance:
	var copy := GoBuildMeshInstance.new()
	var skipped: Array[String] = ["script", "mesh", "go_build_mesh", "unique_name_in_owner"]
	for property: Dictionary in get_property_list():
		if property.usage & PROPERTY_USAGE_STORAGE and not property.name in skipped \
				and not property.name.begins_with("surface_material_override"):
			copy.set(property.name, get(property.name))
	for group: StringName in get_groups():
		if not group.begins_with("_"):
			copy.add_to_group(group, true)
	copy.name = name
	copy.go_build_mesh = copy_mesh
	return copy


## Add a node made with [method copy_with_mesh] to the current action of [param ur], an
## [EditorUndoRedoManager], placed at [param global] beside this one.
func add_copy(ur: Object, copy_mesh: GoBuildMesh, global: Transform3D) -> GoBuildMeshInstance:
	var copy: GoBuildMeshInstance = copy_with_mesh(copy_mesh)
	var parent: Node = get_parent()
	if owner == null:  # The scene root cannot have a sibling.
		parent = self
	copy.transform = global
	if parent is Node3D and not copy.top_level:
		copy.transform = parent.global_transform.affine_inverse() * global
	ur.add_do_method(parent, "add_child", copy, true)
	ur.add_do_method(copy, "set_owner", self if owner == null else owner)
	# World-space Auto UV needs the node to be in the tree.
	ur.add_do_method(copy, "_do_operation", func() -> void: pass)
	ur.add_do_reference(copy)
	ur.add_undo_method(parent, "remove_child", copy)
	return copy


## Fast alternative to [method bake] for use during a vertex-position-only drag.
##
## Calls [method GoBuildMesh.build_vertex_position_buffers] to rebuild only the
## packed vertex positions (same triangle-fan order as [method GoBuildMesh.bake])
## and applies each buffer to the existing [ArrayMesh] surface via
## [method ArrayMesh.surface_update_vertex_region].  Normals, UVs, and surface
## count are left unchanged — they remain from the last full [method bake] call.
##
## Falls back to a full [method bake] if [member mesh] is not an [ArrayMesh],
## or if the surface count has changed (topology mismatch).
##
## Always call [method bake] on drag commit to restore correct normals.
func bake_vertex_positions() -> void:
	if go_build_mesh == null:
		mesh = null
		return
	if not (mesh is ArrayMesh):
		bake()
		return
	var am := mesh as ArrayMesh
	var buffers: Array[PackedByteArray] = go_build_mesh.build_vertex_position_buffers()
	if buffers.size() != am.get_surface_count():
		# Surface count mismatch — topology must have changed; full rebuild needed.
		bake()
		return
	for si: int in buffers.size():
		am.surface_update_vertex_region(si, 0, buffers[si])
	mesh_changed.emit()


## Apply [param operation] (a [Callable] that mutates [member go_build_mesh]),
## push an undo/redo action via [param ur], and rebake.
##
## [param ur] is an [code]EditorUndoRedoManager[/code].  It is not typed as one
## because that class only exists in the editor and this script ships in games.
##
## Pass [constant UndoRedo.MERGE_ENDS] as [param merge_mode] when a control fires
## repeatedly, so one adjustment makes one undo step.
##
## [b]Usage:[/b]
## [codeblock]
## node.apply_operation("Extrude Face",
##     func(): ExtrudeOperation.apply(node.go_build_mesh, faces, 0.5),
##     get_undo_redo())
## [/codeblock]
func apply_operation(
		action_name: String,
		operation: Callable,
		ur: Object,
		merge_mode: UndoRedo.MergeMode = UndoRedo.MERGE_DISABLE,
) -> void:
	var snapshot: Dictionary = begin_edit()
	ur.create_action(action_name, merge_mode)
	ur.add_do_method(self, "_do_operation", operation)
	ur.add_undo_method(self, "restore_and_bake", snapshot)
	ur.commit_action()


## Execute [param operation] and rebake. Called by the undo/redo system.
func _do_operation(operation: Callable) -> void:
	own_mesh()
	if go_build_mesh != null:
		go_build_mesh.settle_displacements()   # Dragging moves corners without telling.
	operation.call()
	if auto_uv_mode != GoBuildFace.UvMode.NONE:
		_apply_auto_uv()
	bake()
	selection.drop_unselectable()
	update_gizmos()


## Switch to [param mode] and keep what is selected, as [method SelectionHelpers.convert_elements]
## tells.  Object mode selects no elements, but they come back in the mode after it.
func switch_mode(
		mode: SelectionManager.Mode,
		reach: SelectionHelpers.Reach = SelectionHelpers.Reach.WHOLE) -> void:
	var from: SelectionManager.Mode = selection.get_mode()
	if mode == from:
		return
	var indices: Array[int] = selection.get_selected_elements()
	selection.set_mode(mode)   # Also ends a drag, which can bring back another mesh.
	if go_build_mesh == null:
		return
	if mode == SelectionManager.Mode.OBJECT:
		_before_object_mode = {"mode": from, "indices": indices, "faces": hash_faces()}
		return
	if from == SelectionManager.Mode.OBJECT:
		if _before_object_mode.get("faces") != hash_faces():
			return
		from = _before_object_mode["mode"]
		indices = _before_object_mode["indices"]
	if not indices.is_empty():
		selection.set_selected_elements(
				SelectionHelpers.convert_elements(
						go_build_mesh, from, mode, indices, reach))


## Changes when faces are added, removed or connected differently, but not when they move.
func hash_faces() -> int:
	return hash(go_build_mesh.faces.map(func(face: GoBuildFace) -> Array[int]:
			return face.vertex_indices))


func _can_select(element: SelectionManager.Mode, index: int) -> bool:
	if go_build_mesh == null:
		return true
	match element:
		SelectionManager.Mode.VERTEX:
			return index < go_build_mesh.vertices.size() \
					and not go_build_mesh.is_vertex_hidden(index)
		SelectionManager.Mode.EDGE:
			return index < go_build_mesh.edges.size() \
					and not go_build_mesh.is_edge_hidden(index)
	return index < go_build_mesh.faces.size() and not go_build_mesh.is_face_hidden(index)


## Apply the global auto-UV mode to every face that has not been explicitly
## projected.  Faces whose [member GoBuildFace.uv_projection_mode] is not
## [constant GoBuildFace.UvMode.NONE] are re-projected individually using their
## stored per-face params ([member GoBuildFace.uv_scale], [member GoBuildFace.uv_offset],
## [member GoBuildFace.uv_seam_rotation]).
##
## Called automatically after operations when [member auto_uv_mode] is not NONE.
func _apply_auto_uv() -> void:
	if go_build_mesh != null:
		apply_auto_uv_to(go_build_mesh)


## Project the UVs of [param target_mesh] as if it were this node's mesh.  Those that are known
## from [param drawn], if there is one, are taken from there.
func apply_auto_uv_to(target_mesh: GoBuildMesh, drawn: GoBuildDrawnFaces = null) -> void:
	var projection_xform: Transform3D = _get_uv_projection_transform()
	var mode: GoBuildFace.UvMode = auto_uv_mode
	var scale: float = auto_uv_scale
	var offset: Vector2 = auto_uv_offset
	var seam_rot: float = auto_uv_seam_rotation
	var auto_faces: Array[int] = []
	for i: int in target_mesh.faces.size():
		var face: GoBuildFace = target_mesh.faces[i]
		if face.uv_projection_mode == GoBuildFace.UvMode.NONE:
			if drawn == null or not drawn.reuse_uvs(i, face):
				auto_faces.append(i)
		else:
			_apply_face_projection(target_mesh, i, face, projection_xform)
	if auto_faces.is_empty() or mode == GoBuildFace.UvMode.NONE:
		return
	match mode:
		GoBuildFace.UvMode.PLANAR:
			PlanarProjection.apply(target_mesh, auto_faces, scale, offset, auto_uv_frame)
		GoBuildFace.UvMode.BOX:
			BoxProjection.apply(target_mesh, auto_faces, scale, projection_xform, offset)
		GoBuildFace.UvMode.CYLINDRICAL:
			CylindricalProjection.apply(target_mesh, auto_faces, scale, projection_xform, offset, seam_rot)
		GoBuildFace.UvMode.SPHERICAL:
			SphericalProjection.apply(target_mesh, auto_faces, scale, projection_xform, offset, seam_rot)
	if drawn != null:
		for i: int in auto_faces:
			drawn.keep_uvs(i, target_mesh.faces[i])


## Re-project a single face using its stored per-face projection params.
## Only call this when [member GoBuildFace.uv_projection_mode] is not NONE.
func _apply_face_projection(
		target_mesh: GoBuildMesh,
		face_idx: int,
		face: GoBuildFace,
		projection_xform: Transform3D = Transform3D.IDENTITY,
) -> void:
	var indices: Array[int] = [face_idx]
	match face.uv_projection_mode:
		GoBuildFace.UvMode.PLANAR:
			PlanarProjection.apply(
				target_mesh, indices, face.uv_scale, face.uv_offset, auto_uv_frame)
		GoBuildFace.UvMode.BOX:
			BoxProjection.apply(target_mesh, indices, face.uv_scale, projection_xform, face.uv_offset)
		GoBuildFace.UvMode.CYLINDRICAL:
			CylindricalProjection.apply(
				target_mesh, indices,
				face.uv_scale, projection_xform,
				face.uv_offset, face.uv_seam_rotation,
			)
		GoBuildFace.UvMode.SPHERICAL:
			SphericalProjection.apply(
				target_mesh, indices,
				face.uv_scale, projection_xform,
				face.uv_offset, face.uv_seam_rotation,
			)
		GoBuildFace.UvMode.AXES:
			TextureAxes.apply(target_mesh, indices)


func _get_uv_projection_transform() -> Transform3D:
	# Node3D.global_transform warns when the node is not inside the scene tree.
	# In that case use the local transform, which matches world transform while detached.
	return global_transform if is_inside_tree() else transform


## Returns [code]true[/code] when the current UV setup depends on world-space
## projection and therefore must be refreshed as the node transform changes.
func needs_world_space_uv_refresh() -> bool:
	if go_build_mesh == null:
		return false
	if auto_uv_mode == GoBuildFace.UvMode.NONE:
		return false
	if auto_uv_mode == GoBuildFace.UvMode.BOX \
			or auto_uv_mode == GoBuildFace.UvMode.CYLINDRICAL \
			or auto_uv_mode == GoBuildFace.UvMode.SPHERICAL:
		return true
	# Global mode is planar: still refresh if any face has a world-space manual override.
	for face: GoBuildFace in go_build_mesh.faces:
		if face.uv_projection_mode == GoBuildFace.UvMode.BOX \
				or face.uv_projection_mode == GoBuildFace.UvMode.CYLINDRICAL \
				or face.uv_projection_mode == GoBuildFace.UvMode.SPHERICAL:
			return true
	return false


## Restore the mesh from [param snapshot] and rebake.
## Called by the undo/redo system; also callable directly for programmatic revert.
##
## Calls [method Node3D.update_gizmos] so the selection-highlight gizmo overlay
## is refreshed to match the restored vertex positions.
func restore_and_bake(snapshot: Dictionary) -> void:
	own_mesh()
	go_build_mesh.restore_snapshot(snapshot)
	bake()
	selection.drop_unselectable()
	update_gizmos()


# ---------------------------------------------------------------------------
# In-editor double-sided override
# ---------------------------------------------------------------------------

## Enable or disable the in-editor back-face-visible material override.
##
## When [param enabled] is [code]true[/code], [method bake] applies a surface
## override material with [constant BaseMaterial3D.CULL_DISABLED] for each
## mesh surface so both sides of every face are visible in the editor viewport.
## Clears the overrides immediately when set to [code]false[/code].
##
## Has no effect at runtime — only the plugin calls this during _edit / _make_visible.
func set_edit_cull_override(enabled: bool) -> void:
	_edit_cull_override = enabled
	if enabled:
		_apply_cull_overrides()
	else:
		_clear_cull_overrides()
	look_changed.emit()


## Put [param material] over a surface only for editing.  It is not saved or exported, nor
## taken for a material that the user dropped on the node.
func set_view_material(surface: int, material: Material) -> void:
	material.set_meta(_VIEW_META, true)
	set_surface_override_material(surface, material)


static func is_view_material(material: Material) -> bool:
	return material != null and material.has_meta(_VIEW_META)


## Look as outside the editor, for saving or exporting: without [member shown_channel] and
## the materials of [method set_view_material].  Then call [method show_edit_view].
func hide_edit_view() -> void:
	if shown_channel != VertexColorOperation.TargetChannel.COLOR:
		_hidden_channel = shown_channel
		shown_channel = VertexColorOperation.TargetChannel.COLOR
		refresh_look()
	for i: int in get_surface_override_material_count():
		if is_view_material(get_surface_override_material(i)):
			set_surface_override_material(i, null)


func show_edit_view() -> void:
	if _hidden_channel != VertexColorOperation.TargetChannel.COLOR:
		shown_channel = _hidden_channel
		_hidden_channel = VertexColorOperation.TargetChannel.COLOR
		refresh_look()
		return
	if _edit_cull_override:
		_apply_cull_overrides()
	look_changed.emit()


## Bake again after a change of [member shown_channel], also during a preview.
func refresh_look() -> void:
	if is_previewing():
		bake_preview()
	else:
		bake_silently()


## Apply [constant BaseMaterial3D.CULL_DISABLED] surface override materials.
##
## For each surface:
##   - If the surface has a [BaseMaterial3D], duplicate it and set cull_mode.
##   - If the surface has no material, create a plain [StandardMaterial3D] with
##     cull_mode disabled so back-faces are visible with the default look.
##   - [ShaderMaterial] surfaces are left untouched (cull mode is shader-defined).
func _apply_cull_overrides() -> void:
	var am := mesh as ArrayMesh
	if am == null:
		return
	var has_alpha: bool = go_build_mesh != null \
		and go_build_mesh.vertex_colors.size() == go_build_mesh.vertices.size() \
		and go_build_mesh.has_alpha_below_one()
	for i: int in am.get_surface_count():
		var orig: Material = am.surface_get_material(i)
		if orig is BaseMaterial3D:
			var dup: BaseMaterial3D = (orig as BaseMaterial3D).duplicate()
			dup.cull_mode = BaseMaterial3D.CULL_DISABLED
			dup.vertex_color_use_as_albedo = true
			if has_alpha:
				dup.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			set_view_material(i, dup)
		else:
			var mat := StandardMaterial3D.new()
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(0.7, 0.85, 1.0, 0.6)
			mat.vertex_color_use_as_albedo = true
			set_view_material(i, mat)


## Clear all surface override materials set by [method _apply_cull_overrides].
func _clear_cull_overrides() -> void:
	var am := mesh as ArrayMesh
	if am == null:
		return
	for i: int in am.get_surface_count():
		set_surface_override_material(i, null)


## Ensure material slots have vertex colour and transparency settings
## consistent with whether [member GoBuildMesh.vertex_colors] has any alpha < 1.0.
## When alpha is present, all [BaseMaterial3D] slots get transparency enabled.
func _ensure_vertex_alpha_materials() -> void:
	if go_build_mesh == null:
		return
	var has_colors: bool = go_build_mesh.vertex_colors.size() == go_build_mesh.vertices.size()
	if not has_colors:
		return
	var has_alpha: bool = go_build_mesh.has_alpha_below_one()
	for mat: Material in go_build_mesh.material_slots:
		if mat is BaseMaterial3D:
			var bmat: BaseMaterial3D = mat as BaseMaterial3D
			bmat.vertex_color_use_as_albedo = true
			if has_alpha:
				bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA


# ---------------------------------------------------------------------------
# Collision
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Export support
# ---------------------------------------------------------------------------

## Children that exist only to serve physics, and so must never be written into an
## exported file: the generated collision body.  [GlbExporter] detaches these for the
## duration of an export, because [GLTFDocument] walks every child it is given.
func get_non_exportable_children() -> Array[Node]:
	var result: Array[Node] = []
	if _collision_body != null and is_instance_valid(_collision_body) \
			and _collision_body.get_parent() == self:
		result.append(_collision_body)
	return result


func _update_collision() -> void:
	if use_collision:
		if not is_inside_tree():
			call_deferred("_ensure_collision_nodes")
			call_deferred("_update_collision_shape")
			return
		_ensure_collision_nodes()
		_update_collision_shape()
		notify_property_list_changed()
	else:
		_remove_collision_nodes()
		notify_property_list_changed()


func _ensure_collision_nodes() -> void:
	if _collision_body != null and is_instance_valid(_collision_body):
		return
	if not is_inside_tree():
		return
	_collision_body = StaticBody3D.new()
	_collision_body.name = "StaticBody3D"
	_collision_body.collision_layer = collision_layer
	_collision_body.collision_mask = collision_mask
	_collision_body.disable_mode = collision_disable_mode
	_collision_body.input_ray_pickable = collision_input_ray_pickable
	_collision_shape = CollisionShape3D.new()
	_collision_shape.name = "CollisionShape3D"
	_collision_body.add_child(_collision_shape, true)
	# No owner — don't pollute scene saves.  It also keeps the editor from drawing the
	# shape, which would flicker because it is exactly on the mesh.
	# Internal, so that it is not duplicated and stays out of the order of the children.
	add_child(_collision_body, true, INTERNAL_MODE_BACK)


func _remove_collision_nodes() -> void:
	if _collision_body != null and is_instance_valid(_collision_body):
		var parent := _collision_body.get_parent()
		if parent != null:
			parent.remove_child(_collision_body)
		_collision_body.queue_free()
	_collision_body = null
	_collision_shape = null


func _update_collision_shape() -> void:
	if not use_collision:
		return
	if _collision_shape == null or not is_instance_valid(_collision_shape):
		return
	var baked_mesh: Mesh = mesh
	if baked_mesh == null:
		_collision_shape.shape = null
		return
	var new_shape: Shape3D = null
	if collision_type == CollisionType.CONCAVE:
		new_shape = baked_mesh.create_trimesh_shape()
	elif collision_type == CollisionType.CONVEX:
		new_shape = baked_mesh.create_convex_shape()
	_collision_shape.shape = new_shape


func _property_can_revert(property: StringName) -> bool:
	match property:
		&"use_collision":
			return true
		&"collision_type":
			return true
		&"collision_layer":
			return true
		&"collision_mask":
			return true
		&"collision_disable_mode":
			return true
		&"collision_input_ray_pickable":
			return true
	return false


func _property_get_revert(property: StringName) -> Variant:
	match property:
		&"use_collision":
			return true
		&"collision_type":
			return CollisionType.CONCAVE
		&"collision_layer":
			return 1
		&"collision_mask":
			return 1
		&"collision_disable_mode":
			return StaticBody3D.DISABLE_MODE_REMOVE
		&"collision_input_ray_pickable":
			return false
	return false

## Faces that were copied, to be added to the same mesh or to another one, also in another
## scene.  They keep their materials, textures and size.
@tool
class_name GoBuildFaceClipboard
extends RefCounted

# Self-preloads — dependency order.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _SEPARATE_SCRIPT      := preload(
		"res://addons/go_build/mesh/operations/separate_operation.gd")
const _TRANSFORM_SCRIPT     := preload(
		"res://addons/go_build/mesh/operations/transform_operation.gd")
const _MERGE_SCRIPT         := preload(
		"res://addons/go_build/mesh/operations/merge_meshes_operation.gd")
const _DETACH_SCRIPT        := preload(
		"res://addons/go_build/mesh/operations/detach_faces_operation.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _TOOLS_SCRIPT         := preload("res://addons/go_build/core/go_build_object_tools.gd")

## Not in any scene.  Has only the copied faces, and how the node they are from textures them.
var _node: GoBuildMeshInstance = null
var _scale := Vector3.ONE


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_node):
		_node.free()


func is_empty() -> bool:
	return _node == null


## Copy the faces at [param face_indices] of [param node], in place of what was copied before.
func copy(node: GoBuildMeshInstance, face_indices: Array[int]) -> void:
	var mesh: GoBuildMesh = node.go_build_mesh.copy()
	SeparateOperation.keep_only(mesh, face_indices)
	if _node != null:
		_node.free()
	_node = node.copy_with_mesh(mesh)
	_scale = _scale_of(node)


## A mesh with the copied faces, for [method add_to] the mesh of [param target].  They are where
## they were in the node they are from, but keep their size if the two are scaled differently.
func faces_for(target: GoBuildMeshInstance) -> GoBuildMesh:
	var mesh: GoBuildMesh = GoBuildObjectTools.mesh_for_merge(_node, target)
	var scale: Vector3 = _scale / _scale_of(target)
	if not scale.is_equal_approx(Vector3.ONE):
		TransformOperation.apply(mesh, Transform3D(Basis.from_scale(scale), Vector3.ZERO))
	return mesh


## Add [param faces] to [param mesh], loose from the rest.  Returns their indices.
static func add_to(mesh: GoBuildMesh, faces: GoBuildMesh) -> Array[int]:
	var added: Array[int] = []
	added.assign(range(mesh.faces.size(), mesh.faces.size() + faces.faces.size()))
	MergeMeshesOperation.append(mesh, faces, Transform3D.IDENTITY)
	DetachFacesOperation.apply(mesh, added)
	return added


static func _scale_of(node: GoBuildMeshInstance) -> Vector3:
	var scale: Vector3 = node.global_basis.get_scale().abs()
	return Vector3.ONE if is_zero_approx(scale.x * scale.y * scale.z) else scale

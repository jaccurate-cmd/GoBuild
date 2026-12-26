## Shows what extruding faces of a node along a [Path3D] would do, without changing the
## node's mesh data, so saving meanwhile is safe.
@tool
class_name GoBuildPathPreview
extends RefCounted

# Self-preloads — dependency order.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FACE_SCRIPT          := preload("res://addons/go_build/mesh/go_build_face.gd")
const _PATH_EXTRUDE_SCRIPT  := preload(
		"res://addons/go_build/mesh/operations/path_extrude_operation.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")

var node: GoBuildMeshInstance = null
var faces: Array[int] = []
var path: Path3D = null

## The path as it is shown, in world space.
var points := PackedVector3Array()

## The global transform of [member node] as it is shown.
var transform := Transform3D.IDENTITY

## Why there is nothing to apply, or an empty string.  See
## [method PathExtrudeOperation.find_problem].
var problem: String = ""

var _face_count: int = 0
var _is_outdated: bool = false


func start(
		new_node: GoBuildMeshInstance, new_faces: Array[int], new_path: Path3D) -> void:
	stop()
	node = new_node
	faces = new_faces
	path = new_path
	_face_count = node.go_build_mesh.faces.size()
	node.mesh_changed.connect(_on_mesh_changed)
	node.tree_exiting.connect(stop)
	path.tree_exiting.connect(stop)
	_show()


## Draw the node as it is again.  Safe to call at any time.
func stop() -> void:
	if is_instance_valid(path):
		path.tree_exiting.disconnect(stop)
	if is_instance_valid(node):
		node.mesh_changed.disconnect(_on_mesh_changed)
		node.tree_exiting.disconnect(stop)
		node.end_preview()
		node.bake_silently()
	node = null
	path = null
	faces = []


func is_active() -> bool:
	return node != null


## Call every frame.  Shows the result again if the path or the node was changed, and
## returns whether it did.
func update() -> bool:
	if not is_active():
		return false
	if not _is_outdated and transform == node.global_transform and points == _points_of(path):
		return false
	if node.go_build_mesh == null or node.go_build_mesh.faces.size() != _face_count:
		stop()   # An undo, for example; the faces are no longer the same ones.
		return true
	_show()
	return true


func _show() -> void:
	_is_outdated = false
	points = _points_of(path)
	transform = node.global_transform
	problem = PathExtrudeOperation.find_problem(node.go_build_mesh, faces, points, transform)
	var result: GoBuildMesh = node.go_build_mesh.copy()
	PathExtrudeOperation.apply(result, faces, points, transform)
	if node.auto_uv_mode != GoBuildFace.UvMode.NONE:
		node.apply_auto_uv_to(result)
	node.end_preview()  # The node may have been baked over the last one.
	node.show_preview(result)


func _on_mesh_changed() -> void:
	_is_outdated = true


static func _points_of(from: Path3D) -> PackedVector3Array:
	if from.curve == null:
		return PackedVector3Array()
	return from.global_transform * from.curve.tessellate()

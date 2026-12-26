## Export [GoBuildMesh] geometry to GLB (binary GLTF 2.0).
##
## Uses Godot's built-in [GLTFDocument] for full fidelity: vertex positions,
## normals, UVs, vertex colours, and materials are preserved.
##
## [b]Collision.[/b]  glTF 2.0 has no collision primitive, so a
## [CollisionShape3D] cannot travel inside the file.  Godot's scene importer
## instead reads a suffix on the mesh node's name and regenerates the shape on
## import, which is what [method collision_name_suffix] supplies.  See
## [method export_file]'s [param include_collision].
##
## Usage:
##   [codeblock]
##   var err := GlbExporter.export_file(mesh_instance, "res://output.glb")
##   [/codeblock]
@tool
class_name GlbExporter
extends RefCounted


const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")

## Name suffix that makes Godot's scene importer build a trimesh
## ([ConcavePolygonShape3D]) static body for the mesh node.
const COLLISION_SUFFIX_CONCAVE := "-col"

## Name suffix that makes Godot's scene importer build a
## [ConvexPolygonShape3D] static body for the mesh node.
const COLLISION_SUFFIX_CONVEX := "-convcol"


## Return the Godot scene-importer name suffix that regenerates
## [param mesh_instance]'s collision on import, or an empty [String] when it has
## no collision enabled.
##
## [constant COLLISION_SUFFIX_CONCAVE] for
## [constant GoBuildMeshInstance.CollisionType.CONCAVE],
## [constant COLLISION_SUFFIX_CONVEX] for
## [constant GoBuildMeshInstance.CollisionType.CONVEX].
##
## [b]This is a Godot convention.[/b]  Other glTF consumers — Blender, Unity,
## three.js — treat the suffix as an ordinary part of the node name and ignore it.
static func collision_name_suffix(mesh_instance: GoBuildMeshInstance) -> String:
	if mesh_instance == null or not mesh_instance.use_collision:
		return ""
	if mesh_instance.collision_type == GoBuildMeshInstance.CollisionType.CONVEX:
		return COLLISION_SUFFIX_CONVEX
	return COLLISION_SUFFIX_CONCAVE


## Export the baked mesh from [param mesh_instance] as a GLB file to [param path].
##
## [param path] should be a [code]res://[/code] or absolute path with a [code].glb[/code]
## extension. The file is written to disk immediately.
##
## When [param include_collision] is [code]true[/code] (the default) and the node
## has collision enabled, the exported mesh node carries the suffix from
## [method collision_name_suffix] so re-importing the GLB into Godot rebuilds the
## [StaticBody3D] and its shape.  Pass [code]false[/code] to export the plain
## node name instead, for pipelines where the suffix would be noise.
##
## Returns [code]OK[/code] on success, or an error code.
static func export_file(
		mesh_instance: GoBuildMeshInstance,
		path: String,
		include_collision: bool = true,
) -> Error:
	if mesh_instance == null:
		push_warning("GlbExporter: mesh_instance is null")
		return ERR_INVALID_PARAMETER
	if not mesh_instance.is_inside_tree():
		push_warning("GlbExporter: mesh_instance must be in the scene tree to export")
		return ERR_INVALID_PARAMETER
	var baked_mesh: Mesh = mesh_instance.mesh
	if baked_mesh == null:
		push_warning("GlbExporter: mesh_instance has no baked mesh")
		return ERR_INVALID_PARAMETER
	if path.is_empty():
		push_warning("GlbExporter: path is empty")
		return ERR_INVALID_PARAMETER
	if not path.to_lower().ends_with(".glb"):
		push_warning("GlbExporter: path must end with .glb, got %s" % path)
		return ERR_INVALID_PARAMETER

	# Hiding faces is for editing only; the file gets the whole mesh.
	var hidden: Array[GoBuildFace] = []
	if mesh_instance.go_build_mesh != null:
		hidden = mesh_instance.go_build_mesh.faces.filter(
				func(face: GoBuildFace) -> bool: return face.hidden)
	_set_hidden(mesh_instance, hidden, false)

	# GLTFDocument traverses every child, so the physics body and the editor-only
	# collision debug overlay have to come out first — the overlay is a
	# MeshInstance3D and would otherwise be exported as a second visible mesh.
	var detached: Array[Node] = mesh_instance.get_non_exportable_children()
	for node: Node in detached:
		mesh_instance.remove_child(node)

	# Collision rides along as an importer name hint, since glTF cannot carry the
	# shape itself.
	var orig_name: String = mesh_instance.name
	if include_collision:
		var suffix: String = collision_name_suffix(mesh_instance)
		if not suffix.is_empty() and not orig_name.ends_with(suffix):
			mesh_instance.name = orig_name + suffix

	# Temporarily zero the transform so the exported mesh is centered at origin.
	var orig_transform: Transform3D = mesh_instance.global_transform
	mesh_instance.global_transform = Transform3D.IDENTITY

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_scene(mesh_instance, state)

	mesh_instance.global_transform = orig_transform
	mesh_instance.name = orig_name
	for node: Node in detached:
		mesh_instance.add_child(node, true)
	_set_hidden(mesh_instance, hidden, true)

	if err != OK:
		push_warning("GlbExporter: GLTFDocument.append_from_scene failed with error %d" % err)
		return err

	var dir_path: String = path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir_path):
		var da := DirAccess.open("res://")
		if da != null:
			da.make_dir_recursive(dir_path.replace("res://", ""))

	err = doc.write_to_filesystem(state, path)
	if err != OK:
		push_warning("GlbExporter: write_to_filesystem failed with error %d" % err)
	return err


static func _set_hidden(
		mesh_instance: GoBuildMeshInstance, faces: Array[GoBuildFace], hidden: bool) -> void:
	if faces.is_empty():
		return
	for face: GoBuildFace in faces:
		face.hidden = hidden
	mesh_instance.bake_silently()

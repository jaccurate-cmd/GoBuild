## Resize operation for [GoBuildMesh]: stretch the mesh from one box into another.
@tool
class_name ResizeOperation
extends RefCounted

# Self-preload — dependency order.
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")


## Move every vertex from where it is in [param from] to the same relative place in
## [param to].  Along an axis where [param from] is flat, vertices only shift.
##
## The boxes need positive sizes otherwise.  Topology is unchanged, so edges are not
## rebuilt.
static func apply(mesh: GoBuildMesh, from: AABB, to: AABB) -> void:
	if mesh == null:
		return
	var scale := Vector3.ONE
	for axis: int in 3:
		if not is_zero_approx(from.size[axis]):
			scale[axis] = to.size[axis] / from.size[axis]
	for vi: int in mesh.vertices.size():
		mesh.vertices[vi] = to.position + (mesh.vertices[vi] - from.position) * scale

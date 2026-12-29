## Interactive mirror tool — draw a line to mirror the mesh with [MirrorOperation].
##
## Modelled on the Mirror tool in s&box's Hammer.  The line is drawn, moved and applied
## just like in the clip tool; only the result differs:
## - [constant GoBuildClipController.Keep.BOTH] leaves the mesh alone and makes a
##   mirrored copy of it.  This is what s&box does, and the default.
## - [constant GoBuildClipController.Keep.FRONT] and
##   [constant GoBuildClipController.Keep.BACK] cut the mesh at the line and replace the
##   other side with a reflection, in one mesh.
##
## Armed by the Mirror button in [GoBuildGeneralDrawer] or Shift+M.
@tool
class_name GoBuildMirrorController
extends GoBuildClipController

# Self-preload — dependency order.
const _MIRROR_OP_SCRIPT := preload(
		"res://addons/go_build/mesh/operations/mirror_operation.gd")


func _init() -> void:
	_keep = Keep.BOTH
	_keep_count = Keep.JOINED
	_takes_faces = false


func _change_preview(preview: GoBuildMesh, plane: Plane) -> bool:
	if _keep != Keep.BOTH:
		return MirrorOperation.apply(preview, plane, _node.global_transform)
	MirrorOperation.append_reflection(preview, plane, _node.global_transform)
	return true


func hint_text() -> String:
	if not _has_line:
		return "Mirror — Drag a line to mirror across | %s | Esc: exit" % grid.hint()
	return ("Mirror — %s (Shift+X) | %s"
			+ " | F/G: turn | Enter: apply | Space: apply and continue | Esc: cancel") % [
			["Join: front", "Join: back", "New copy"][_keep], grid.hint()]

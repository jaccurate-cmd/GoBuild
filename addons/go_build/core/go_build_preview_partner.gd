## The part of a parameter preview on another mesh than the one the preview is about.
##
## The same mouse movement drives it, but it has a [GoBuildParamPreview] of its own, made by
## the same tool for that mesh.
@tool
class_name GoBuildPreviewPartner
extends GoBuildDragPartner

const _PARAM_PREVIEW_SCRIPT := preload("res://addons/go_build/core/go_build_param_preview.gd")

var _preview: GoBuildParamPreview
var _param: float = 0.0


func _init(preview: GoBuildParamPreview) -> void:
	super(preview.node, [], preview.node.begin_edit(), [])
	_preview = preview


func apply_param(param: float) -> void:
	_param = param
	if is_instance_valid(node):
		node.go_build_mesh.restore_snapshot(_snapshot)
		_preview.apply(param)


func finish() -> void:
	if is_instance_valid(node):
		_preview.finish(_param)
	super()

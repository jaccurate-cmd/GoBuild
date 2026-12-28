## How elements are selected, shown and moved in the viewport.  Remembered for the project.
@tool
class_name GoBuildSelectionOptions
extends RefCounted

signal changed

const _SECTION := "go_build_view"
const _NAMES: Array[StringName] = [
	&"select_backfaces", &"whole_only", &"tint_faces", &"double_click_angle",
	&"double_click_material", &"lock_moving", &"lock_scaling"]

## When false, faces that are turned away from the camera cannot be selected, nor can vertices
## and edges that only have such faces.  Independent of X-ray mode.
var select_backfaces: bool = true

## Whether boxes and lassos only select edges and faces that have all their corners inside.
var whole_only: bool = false

## Whether selected faces are filled with a colour.
var tint_faces: bool = true

## A double-click on a face goes on over bends of up to this many degrees.  0 is flat only.
var double_click_angle: float = 0.0

## Whether a double-click on a face stops where the material changes.
var double_click_material: bool = false

## Whether faces that are moved or turned take their textures along; see [TextureLock].
var lock_moving: bool = false

## Whether the textures of faces that are scaled are scaled with them.
var lock_scaling: bool = false

var _store: Object = null


## [param store] is where the options are kept, which is the [EditorSettings].
func _init(store: Object = null) -> void:
	_store = store
	if store != null:
		for option: StringName in _NAMES:
			set(option, store.get_project_metadata(_SECTION, option, get(option)))


## Set one of the options by its name, and remember it.
func change(option: StringName, value: Variant) -> void:
	set(option, value)
	if _store != null:
		_store.set_project_metadata(_SECTION, option, value)
	changed.emit()

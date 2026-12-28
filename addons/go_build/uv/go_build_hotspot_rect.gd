## One part of a texture sheet, such as a plank or a panel, in a [GoBuildHotspotLayout].
@tool
class_name GoBuildHotspotRect
extends Resource

## Where the part is on the sheet, from the top left, in the units of
## [member GoBuildHotspotLayout.resolution].
@export var area: Rect2i = Rect2i():
	set(value):
		area = value
		emit_changed()

## The part may be turned a quarter to fit a face better.
@export var can_rotate: bool = false

## The part may repeat along a face.  Only works for parts that span the whole width or
## the whole height of the sheet.
@export var can_tile: bool = false

## Where the parts of a texture sheet are, so that [HotspotMapping] can give each face the
## part that suits its size.
##
## Belongs to a material, see [method HotspotMapping.layout_of].  Save it as a file to share
## it between materials whose textures are laid out alike.
@tool
class_name GoBuildHotspotLayout
extends Resource

# Self-preloads — dependency order.
const _RECT_SCRIPT := preload("res://addons/go_build/uv/go_build_hotspot_rect.gd")

## Fits that differ by less than this share count as equally good.
const _TIE: float = 0.01
## How far UVs may be from a part and still count as showing it.
const _SAME_UV: float = 0.0005

## Size of the whole sheet in the world, in metres.
@export var sheet_size: Vector2 = Vector2(2.0, 2.0):
	set(value):
		sheet_size = value.max(Vector2(0.001, 0.001))

## Units across and down the sheet that the parts are measured in.  The size of the texture
## in pixels is a good choice.
@export var resolution: Vector2i = Vector2i(1024, 1024):
	set(value):
		resolution = value.max(Vector2i.ONE)

@export var parts: Array[GoBuildHotspotRect] = []

@export_group("Grid")
## Columns and rows for [b]Fill From Grid[/b].
@export var grid: Vector2i = Vector2i(4, 4):
	set(value):
		grid = value.clamp(Vector2i.ONE, Vector2i(64, 64))
@export_tool_button("Fill From Grid") var _fill_button: Callable = _on_fill_pressed


## One part for each of [param cells], a grid of columns and rows over the whole sheet.
func grid_parts(cells: Vector2i = grid) -> Array[GoBuildHotspotRect]:
	var result: Array[GoBuildHotspotRect] = []
	for y: int in cells.y:
		for x: int in cells.x:
			var cell := Vector2i(x, y)
			var from: Vector2i = cell * resolution / cells
			var part := GoBuildHotspotRect.new()
			part.area = Rect2i(from, (cell + Vector2i.ONE) * resolution / cells - from)
			if part.area.has_area():
				result.append(part)
	return result


## The part that suits a flat shape of [param size] metres best: the closest in size, and
## among those the closest in proportions.  Of equally good ones it is the one after the
## part that [param shown], the UV area shown now, lies on.
##
## Returns [code]uv[/code], the part as [Rect2] in UV space; [code]turned[/code], whether
## the shape has to be turned a quarter; and [code]tile_axis[/code], the axis along which
## the part repeats, or -1.  Empty if there is no usable part.
func find_part(size: Vector2, shown: Rect2, tile: bool) -> Dictionary:
	var found: Array[Dictionary] = []
	for part: GoBuildHotspotRect in parts:
		if part == null or not part.area.has_area() \
				or not Rect2i(Vector2i.ZERO, resolution).encloses(part.area):
			continue
		var uv := Rect2(
				Vector2(part.area.position) / Vector2(resolution),
				Vector2(part.area.size) / Vector2(resolution))
		var tile_axis: int = -1
		if tile and part.can_tile:
			tile_axis = 0 if part.area.size.x == resolution.x else \
					(1 if part.area.size.y == resolution.y else -1)
		var fit: Vector2 = _fit(size, uv.size * sheet_size, tile_axis)
		var turned: bool = false
		if part.can_rotate:
			var turned_fit: Vector2 = _fit(
					Vector2(size.y, size.x), uv.size * sheet_size, tile_axis)
			if tile_axis != -1:
				# A part repeats along the longer side.
				turned = size[tile_axis] < size[1 - tile_axis] * (1.0 - _TIE)
			else:
				turned = _is_better(turned_fit.x, fit.x) \
						or not _is_better(fit.x, turned_fit.x) \
						and _is_better(turned_fit.y, fit.y)
			fit = turned_fit if turned else fit
		found.append({uv = uv, turned = turned, tile_axis = tile_axis, fit = fit})

	for axis: int in 2:
		var best: float = 0.0
		for option: Dictionary in found:
			best = maxf(best, option.fit[axis])
		found = found.filter(func(option: Dictionary) -> bool:
				return not _is_better(best, option.fit[axis]))
	if found.is_empty():
		return {}
	# Repeating parts go last, because a part inside one also looks like it.
	var repeats := func(option: Dictionary) -> bool: return option.tile_axis != -1
	var others := func(option: Dictionary) -> bool: return option.tile_axis == -1
	found = found.filter(others) + found.filter(repeats)
	var next: int = found.find_custom(_is_shown.bind(shown)) + 1
	for step: int in found.size():
		var option: Dictionary = found[(next + step) % found.size()]
		if not _is_shown(option, shown):
			return option
	return found[next % found.size()]


static func _is_better(fit: float, other: float) -> bool:
	return fit * (1.0 - _TIE) > other


## How alike [param size] and [param part_size] are in scale and in proportions, both up to 1.
## The length along [param tile_axis] does not matter, as the part repeats there.
static func _fit(size: Vector2, part_size: Vector2, tile_axis: int) -> Vector2:
	var ratio: Vector2 = size / part_size
	var alike: Vector2 = ratio.min(Vector2.ONE / ratio)
	if tile_axis != -1:
		return Vector2(alike[1 - tile_axis], 1.0)
	return Vector2(minf(alike.x, alike.y),
			minf(ratio.x / ratio.y, ratio.y / ratio.x))


## Whether [param shown] covers the part in [param option], in any repeat of the texture.
static func _is_shown(option: Dictionary, shown: Rect2) -> bool:
	for axis: int in 2:
		if axis == option.tile_axis:
			continue
		for off: float in [shown.position[axis] - option.uv.position[axis],
				shown.end[axis] - option.uv.end[axis]]:
			if absf(off - roundf(off)) > _SAME_UV:
				return false
	return true


func _on_fill_pressed() -> void:
	# Not named directly, because it does not exist in an exported game.
	var undo_redo: Object = Engine.get_singleton("EditorInterface").get_editor_undo_redo()
	undo_redo.create_action("Fill Hotspots From Grid")
	undo_redo.add_do_property(self, "parts", grid_parts())
	undo_redo.add_undo_property(self, "parts", parts)
	undo_redo.commit_action()
	notify_property_list_changed()

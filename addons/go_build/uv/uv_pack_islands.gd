## Re-arranges all UV islands into the 0-1 tile using shelf-based bin-packing.
##
## For each [GoBuildMesh] the algorithm:
## 1. Builds the UV islands (see [UvTopology]).
## 2. Computes per-island bounding rects in UV space.
## 3. Packs islands using a next-fit shelf algorithm (tall-to-short ordering),
##    shrinking all of them uniformly until every island fits the tile.
##
## Call [method apply] then [code]bake_in_place()[/code] on the owning
## [GoBuildMeshInstance].
@tool
class_name UvPackIslands
extends RefCounted

const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _ISLAND_SCRIPT := preload("res://addons/go_build/uv/uv_island_select.gd")

## How much smaller each new attempt is when the islands do not fit.
const _SHRINK: float = 0.95


## Pack all UV islands of [param mesh] into the 0-1 tile with a [param margin]
## border around each island.  Islands are never enlarged, and the margin shrinks
## along with them.  Returns the number of islands packed.
static func apply(mesh: GoBuildMesh, margin: float = 0.02) -> int:
	var islands: Array[Array] = UvIslandSelect.build_all_islands(mesh)
	if islands.is_empty():
		return 0

	var bounds: Array[Rect2] = []
	for island: Array[int] in islands:
		bounds.append(_island_bounds(mesh, island))

	var scale: float = 1.0
	var positions: Array[Vector2] = _shelf_positions(bounds, scale, margin)
	while positions.is_empty():
		scale *= _SHRINK
		positions = _shelf_positions(bounds, scale, margin * scale)

	for i: int in islands.size():
		for fi: int in islands[i]:
			var face: GoBuildFace = mesh.faces[fi]
			face.uv_projection_mode = GoBuildFace.UvMode.CUSTOM
			for j: int in face.uvs.size():
				face.uvs[j] = (face.uvs[j] - bounds[i].position) * scale + positions[i]
	return islands.size()


static func _island_bounds(mesh: GoBuildMesh, island: Array[int]) -> Rect2:
	var bounds := Rect2()
	var first := true
	for fi: int in island:
		for uv: Vector2 in mesh.faces[fi].uvs:
			bounds = Rect2(uv, Vector2.ZERO) if first else bounds.expand(uv)
			first = false
	return bounds


## Lay the islands out on shelves, tallest first, at [param scale].
## Returns each island's corner position, or nothing when they do not all fit.
static func _shelf_positions(
		bounds: Array[Rect2], scale: float, margin: float) -> Array[Vector2]:
	var order: Array = range(bounds.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return bounds[a].size.y > bounds[b].size.y)

	var positions: Array[Vector2] = []
	positions.resize(bounds.size())
	var limit: float = 1.0 - margin
	var cursor := Vector2(margin, margin)
	var shelf_height: float = 0.0
	for i: int in order:
		var size: Vector2 = bounds[i].size * scale
		if cursor.x > margin and cursor.x + size.x > limit:
			cursor = Vector2(margin, cursor.y + shelf_height + margin)
			shelf_height = 0.0
		if cursor.x + size.x > limit or cursor.y + size.y > limit:
			return []
		positions[i] = cursor
		cursor.x += size.x + margin
		shelf_height = maxf(shelf_height, size.y)
	return positions

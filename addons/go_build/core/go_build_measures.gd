## Shows lengths in the 3D view: of each selected edge, and of the box around the mesh.
## Modelled on DimensionDisplay in s&box's Hammer.
@tool
class_name GoBuildMeasures
extends RefCounted

# Self-preloads — dependency order.
const _MESH_SCRIPT          := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _SEL_MGR_SCRIPT       := preload("res://addons/go_build/core/selection_manager.gd")
const _DIMS_SCRIPT          := preload("res://addons/go_build/core/selection_dims_helper.gd")

## More labels than this at once cannot be read, and would be slow.
const MAX_LABELS: int = 100
## ponytail: of a larger selection only the first edges are measured, to keep the view smooth.
const MAX_EDGES: int = 1000

const _AXIS_NAMES: Array[String] = ["W", "H", "D"]
const _AXIS_COLORS: Array[Color] = [
	Color(1.0, 0.45, 0.45), Color(0.55, 0.95, 0.4), Color(0.5, 0.7, 1.0)]
const _FONT_SIZE: int = 14
const _OUTLINE_SIZE: int = 4
## Between a line and its label, in pixels.
const _GAP: float = 8.0
## Between the mesh and the lines of its box, which would hide what is selected there.
const _BOX_GAP: float = 6.0


## What to show for [param node], as [code]{"from", "to", "text", "color", "is_box"}[/code]
## with the ends in world space.  [param eye] is where the camera is.
static func find(node: GoBuildMeshInstance, eye: Vector3) -> Array[Dictionary]:
	if node.go_build_mesh == null:
		return []
	var lines: Array[Dictionary] = []
	# First, as their labels go before those of the box.
	if node.selection.get_mode() == SelectionManager.Mode.EDGE:
		lines = _edge_lines(node)
	lines.append_array(_box_lines(
			node.go_build_mesh.compute_aabb(), node.global_transform, eye))
	return lines


static func _edge_lines(node: GoBuildMeshInstance) -> Array[Dictionary]:
	var mesh: GoBuildMesh = node.go_build_mesh
	var lines: Array[Dictionary] = []
	for index: int in node.selection.get_selected_edges().slice(0, MAX_EDGES):
		if index >= mesh.edges.size():
			continue
		var from: Vector3 = node.global_transform * mesh.vertices[mesh.edges[index].vertex_a]
		var to: Vector3 = node.global_transform * mesh.vertices[mesh.edges[index].vertex_b]
		lines.append({
			"from": from, "to": to, "text": SelectionDimsHelper.fmt_m(from.distance_to(to)),
			"color": Color.WHITE, "is_box": false,
		})
	return lines


## One line for each axis of [param box], along the edge that is on the side of the camera.
## The box turns with the node, so that a turned mesh has the size it was made with.
static func _box_lines(box: AABB, transform: Transform3D, eye: Vector3) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	for axis: int in 3:
		var from: Vector3 = box.position
		for side: int in 3:
			if side != axis and (eye - transform * box.get_center()).dot(
					transform.basis[side]) > 0.0:
				from[side] = box.end[side]
		var to: Vector3 = from
		to[axis] = box.end[axis]
		var length: float = (transform * from).distance_to(transform * to)
		if length > SelectionDimsHelper.FLAT_THRESHOLD:
			lines.append({
				"from": transform * from, "to": transform * to,
				"text": "%s: %s" % [_AXIS_NAMES[axis], SelectionDimsHelper.fmt_m(length)],
				"color": _AXIS_COLORS[axis], "is_box": true,
			})
	return lines


## The part of a line that [param camera] sees, as its two ends in the view, or empty.
static func visible_part(camera: Camera3D, from: Vector3, to: Vector3) -> PackedVector2Array:
	for plane: Plane in camera.get_frustum():
		var is_from_out: bool = plane.is_point_over(from)
		if is_from_out and plane.is_point_over(to):
			return []
		var cut: Variant = plane.intersects_segment(from, to)
		if cut == null:
			continue
		if is_from_out:
			from = cut
		else:
			to = cut
	return [camera.unproject_position(from), camera.unproject_position(to)]


## Draw the lengths for [param node].  A label that would cover another one is left out.
static func draw(overlay: Control, node: GoBuildMeshInstance) -> void:
	var camera: Camera3D = _camera_of(overlay)
	if camera == null:
		return
	var center: Vector2 = camera.unproject_position(
			node.global_transform * node.get_aabb().get_center())
	var font: Font = ThemeDB.fallback_font
	var taken: Array[Rect2] = []
	for line: Dictionary in find(node, camera.global_position):
		var ends: PackedVector2Array = visible_part(camera, line["from"], line["to"])
		if ends.is_empty():
			continue
		var away: Vector2 = direction_away(ends[0], ends[1], center)
		if line["is_box"]:
			ends[0] += away * _BOX_GAP
			ends[1] += away * _BOX_GAP
			overlay.draw_line(ends[0], ends[1], line["color"], 2.0, true)
		var size: Vector2 = font.get_string_size(
				line["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, _FONT_SIZE)
		var area: Rect2 = label_area(ends[0], ends[1], size, away)
		# Seen from its end, a line has no length to show.
		if ends[0].distance_to(ends[1]) < 2.0 or taken.any(area.intersects) \
				or (taken.size() >= MAX_LABELS and not line["is_box"]):
			continue
		taken.append(area)
		var at: Vector2 = area.position + Vector2(0.0, font.get_ascent(_FONT_SIZE))
		overlay.draw_string_outline(font, at, line["text"], HORIZONTAL_ALIGNMENT_LEFT, -1,
				_FONT_SIZE, _OUTLINE_SIZE, Color(0.0, 0.0, 0.0, 0.8))
		overlay.draw_string(font, at, line["text"], HORIZONTAL_ALIGNMENT_LEFT, -1,
				_FONT_SIZE, line["color"])


## The direction across a line that leads away from [param center], the middle of the mesh,
## where the handles are.
static func direction_away(from: Vector2, to: Vector2, center: Vector2) -> Vector2:
	var normal: Vector2 = from.direction_to(to).orthogonal()
	return -normal if normal.dot(center - from) > 0.0 else normal


## Where a label of [param size] goes: beside the middle of the line, in the direction
## [param away].
static func label_area(from: Vector2, to: Vector2, size: Vector2, away: Vector2) -> Rect2:
	var distance: float = _GAP + away.abs().dot(size) * 0.5
	return Rect2(from.lerp(to, 0.5) + away * distance - size * 0.5, size)


## The camera of the view that [param overlay] lies on.  There can be up to four.
static func _camera_of(overlay: Control) -> Camera3D:
	for i: int in 4:
		var view: SubViewport = EditorInterface.get_editor_viewport_3d(i)
		if view != null and overlay.get_parent().is_ancestor_of(view):
			return view.get_camera_3d()
	return null


## Changes whenever the lengths and the marks have to be drawn again though the mesh did not
## change.
static func view_state(node: GoBuildMeshInstance) -> Array:
	var state: Array = [node.global_transform, node.is_visible_in_tree()]
	for i: int in 4:
		var view: SubViewport = EditorInterface.get_editor_viewport_3d(i)
		var camera: Camera3D = view.get_camera_3d() if view != null else null
		if camera != null:
			state.append_array([
					camera.global_transform, camera.fov, camera.size, camera.projection])
	return state

## Drops nodes, or the selected vertices of one, straight down onto whatever is below them, and
## turns nodes to lie flat on a surface.
##
## Goes by what is drawn, not by collision: meshes, CSG shapes and Terrain3D.
@tool
class_name GoBuildDrop
extends RefCounted

# Self-preloads — dependency order.
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _HELPERS_SCRIPT       := preload("res://addons/go_build/core/go_build_transform_helpers.gd")

## What is this close counts as touching, in metres.  Also how far beside corners and edges to
## look, so that what stands right next to a wall does not land on top of it.
const _TOUCHING: float = 0.001
## ponytail: compares every edge with every edge.  Above this many pairs, which takes about a
## second, only corners count.  Sort the edges into cells if that is ever too few.
const _MAX_EDGE_PAIRS: int = 2_000_000
## How far [method lay_flat] looks for a surface to the side, in metres.
const _REACH: float = 100.0


## A side of a triangle, seen from above.
class EdgeSide:
	extends RefCounted

	## Without its very ends, and moved a little into what it is a side of.
	var from: Vector2
	var to: Vector2
	var from_height: float
	var to_height: float
	var inwards: Vector2
	var direction: Vector2
	var is_underside: bool


## Triangles in the world, clockwise from outside.
class Shape:
	extends RefCounted

	var corners: PackedVector3Array
	## Of each triangle, away from what is solid.
	var normals := PackedVector3Array()
	## From each of [member corners], a little into what is solid, seen from above.
	var inwards := PackedVector3Array()
	## Untyped because Godot 4.4 has no methods for it.  See [method GoBuildDrop.can_drop].
	var _triangles = TriangleMesh.new()

	func _init(triangles: PackedVector3Array) -> void:
		for i: int in range(0, triangles.size(), 3):
			var normal: Vector3 = (triangles[i + 2] - triangles[i]).cross(
					triangles[i + 1] - triangles[i]).normalized()
			if normal != Vector3.ZERO:
				corners.append_array(triangles.slice(i, i + 3))
				normals.append(normal)
		if not corners.is_empty():
			_triangles.create_from_faces(corners)
		_find_inwards()

	func _find_inwards() -> void:
		# Away from all sides that meet at a corner, each counted once.
		var normals_at: Dictionary = {}
		for i: int in corners.size():
			var normal: Vector3 = normals[i / 3]
			normals_at.get_or_add(corners[i].snappedf(_TOUCHING), {})[normal.snappedf(0.01)] = true
		for i: int in corners.size():
			var way := Vector3.ZERO
			for normal: Vector3 in normals_at[corners[i].snappedf(_TOUCHING)]:
				way -= normal
			way.y = 0.0
			if way.length() < 0.01:
				var first: int = i - i % 3
				way = (corners[first] + corners[first + 1] + corners[first + 2]) / 3.0 - corners[i]
				way.y = 0.0
			inwards.append(way.normalized() * _TOUCHING)

	## The height of the first triangle straight up or down from [param from], and how much it
	## faces upwards.  The height is infinite if there is none.  Looks beside [param from], by
	## [param beside].
	func height(from: Vector3, beside: Vector3, direction: Vector3) -> Vector2:
		var hit: Dictionary = {}
		if not corners.is_empty():
			hit = _triangles.intersect_ray(from + beside, direction)
		if hit.is_empty():
			return Vector2(INF, 0.0)
		var normal: Vector3 = normals[hit["face_index"]]
		# So steep that a little beside it is somewhere else altogether.
		if absf(normal.y) < 0.01:
			return Vector2(hit["position"].y, 0.0)
		var to_corner: Vector3 = corners[hit["face_index"] * 3] - from
		return Vector2(from.y + to_corner.dot(normal) / normal.y, normal.y)

	## The end of what is solid at [param from], straight up or down, also where several solids
	## lie on or in each other.  Infinite if nothing is solid there.
	func end_of_solid(from: Vector3, beside: Vector3, direction: Vector3) -> float:
		var end: float = INF
		var hit: Vector2 = height(from, beside, direction)
		# From inside, the first thing is a triangle that faces away.
		while hit.y * direction.y > 0.0:
			end = hit.x
			from.y = direction.y * (maxf(from.y * direction.y, end * direction.y) + _TOUCHING)
			hit = height(from, beside, direction)
		return end

	## The sides of the triangles, except those inside a flat face, whose outline is enough.
	## With [param only_tops], just of triangles that something can lie on.
	func sides(only_tops: bool) -> Array[EdgeSide]:
		var result: Array[EdgeSide] = []
		var counts: Dictionary = {}
		for i: int in corners.size():
			var key: Array = _side_key(i)
			counts[key] = counts.get(key, 0) + 1
		for i: int in corners.size():
			var normal: Vector3 = normals[i / 3]
			if (only_tops and normal.y <= 0.0) or counts[_side_key(i)] > 1:
				continue
			var first: int = i - i % 3
			var from: Vector3 = corners[i]
			var to: Vector3 = corners[first + (i + 1) % 3]
			var along := Vector2(to.x - from.x, to.z - from.z)
			var length: float = along.length()
			if length <= _TOUCHING * 4.0:
				continue
			var third: Vector3 = corners[first + (i + 2) % 3] - from
			var side := EdgeSide.new()
			side.direction = along / length
			side.inwards = side.direction.orthogonal()
			if absf(normal.y) < 0.01:
				side.inwards = Vector2(-normal.x, -normal.z)
			elif side.inwards.dot(Vector2(third.x, third.z)) < 0.0:
				side.inwards = -side.inwards
			side.inwards *= _TOUCHING
			var end: Vector3 = (to - from) * (_TOUCHING / length)
			side.from = Vector2(from.x + end.x, from.z + end.z) + side.inwards
			side.to = Vector2(to.x - end.x, to.z - end.z) + side.inwards
			side.from_height = from.y + end.y
			side.to_height = to.y - end.y
			side.is_underside = normal.y < 0.0
			result.append(side)
		return result

	## The same for sides in the same place of triangles that face the same way.
	func _side_key(corner: int) -> Array:
		var from: Vector3 = corners[corner].snappedf(_TOUCHING)
		var to: Vector3 = corners[corner - 2 if corner % 3 == 2 else corner + 1].snappedf(_TOUCHING)
		return [from if from < to else to, to if from < to else from,
				normals[corner / 3].snappedf(0.0001)]


## Godot can do this since 4.5.
static func can_drop() -> bool:
	return ClassDB.class_has_method("TriangleMesh", "intersect_ray")


## Drop each of [param nodes], with its children, until it lies on something in the scene of
## [param root].  What is partly sunk into the ground is raised onto it.
static func drop_nodes(nodes: Array[GoBuildMeshInstance], root: Node, ur: Object) -> void:
	var waiting: Array[GoBuildMeshInstance] = _movable(nodes)
	var bottoms: Dictionary = {}
	var before: Dictionary = {}
	for node: GoBuildMeshInstance in waiting:
		bottoms[node] = _bounds(triangles_in(node, AABB(), Callable())).position.y
		before[node] = node.global_transform
	# From the bottom up, so that what is stacked stays stacked.
	waiting.sort_custom(func(a: Node, b: Node) -> bool: return bottoms[a] < bottoms[b])
	var after: Dictionary = {}
	while not waiting.is_empty():
		var node: GoBuildMeshInstance = waiting[0]
		var shape := Shape.new(triangles_in(node, AABB(), Callable()))
		var ground := Shape.new(triangles_in(root, _bounds(shape.corners),
				func(other: Node) -> bool: return waiting.any(func(above: Node) -> bool:
						return above == other or above.is_ancestor_of(other))))
		var fall: float = fall_of(shape, ground)
		if is_finite(fall) and not is_zero_approx(fall):
			# Already now, for those that land on it.
			node.global_position.y -= fall
			after[node] = node.global_transform
		waiting.remove_at(0)
	_move("Drop to Surface", before, after, ur)


## Turn each of [param nodes], with its children, so that its underside lies flat on the nearest
## thing in the scene of [param root] in the direction of the underside, such as a slope or a
## wall, or else on what is below it.  [param nodes] do not lie on each other.
static func lay_flat(nodes: Array[GoBuildMeshInstance], root: Node, ur: Object) -> void:
	var before: Dictionary = {}
	var after: Dictionary = {}
	var is_left_out := func(other: Node) -> bool:
		return nodes.any(func(node: Node) -> bool:
				return node == other or node.is_ancestor_of(other))
	for node: GoBuildMeshInstance in _movable(nodes):
		var corners: PackedVector3Array = triangles_in(node, AABB(), Callable())
		var middle: Vector3 = _bounds(corners).get_center()
		var up: Vector3 = node.global_basis.y.normalized()
		var surface: Plane = _surface_towards(root, middle, -up, is_left_out)
		if surface.normal == Vector3.ZERO:
			surface = _surface_towards(root, middle, Vector3.DOWN, is_left_out)
		if corners.is_empty() or surface.normal == Vector3.ZERO:
			continue
		var axis: Vector3 = up.cross(surface.normal)
		# Any axis will do to turn it over.
		if axis.length() < 1e-5:
			axis = up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.UP)
		var turn := Transform3D(
				Basis(axis.normalized(), up.angle_to(surface.normal)), Vector3.ZERO)
		turn = turn.translated_local(-middle).translated(middle)
		var lowest: float = INF
		for corner: Vector3 in turn * corners:
			lowest = minf(lowest, surface.distance_to(corner))
		var place: Transform3D = (turn * node.global_transform).translated(
				-surface.normal * lowest)
		if not place.is_equal_approx(node.global_transform):
			before[node] = node.global_transform
			after[node] = place
	_move("Lay Flat", before, after, ur)


## The first thing straight ahead of [param from], facing it.  Without a normal if there is none.
static func _surface_towards(
		root: Node, from: Vector3, direction: Vector3, is_left_out: Callable) -> Plane:
	var box := AABB(from, Vector3.ZERO).expand(from + direction * _REACH)
	var ground := Shape.new(triangles_in(root, box, is_left_out))
	var hit: Dictionary = {}
	if not ground.corners.is_empty():
		hit = ground._triangles.intersect_ray(from, direction)
	if hit.is_empty():
		return Plane()
	var normal: Vector3 = ground.normals[hit["face_index"]]
	return Plane(-normal if normal.dot(direction) > 0.0 else normal, hit["position"])


## [param nodes] without those that are locked or move along with another one of them.
static func _movable(nodes: Array[GoBuildMeshInstance]) -> Array[GoBuildMeshInstance]:
	return nodes.filter(func(node: GoBuildMeshInstance) -> bool:
			return not node.has_meta("_edit_lock_") and not nodes.any(
					func(above: Node) -> bool: return above.is_ancestor_of(node) \
							and not above.has_meta("_edit_lock_")))


## Move nodes from the transforms in [param before] to those in [param after], in one undo step.
static func _move(title: String, before: Dictionary, after: Dictionary, ur: Object) -> void:
	if after.is_empty():
		return
	ur.create_action(title)
	for node: GoBuildMeshInstance in after:
		node.global_transform = before[node]
		ur.add_do_property(node, "global_transform", after[node])
		ur.add_undo_property(node, "global_transform", before[node])
	ur.commit_action()


## Drop each selected vertex of [param node] by itself onto what is below it in the scene of
## [param root], so that the selection takes on the shape of the ground.
static func drop_selection(node: GoBuildMeshInstance, root: Node, ur: Object) -> void:
	GoBuildTransformHelpers.place_selections_and_pivot(node, "Drop to Surface", ur,
			func(each: GoBuildMeshInstance) -> Callable: return _dropping(each, root))


## Where [method drop_selection] puts the vertices of [param node].
static func _dropping(node: GoBuildMeshInstance, root: Node) -> Callable:
	var to_world: Transform3D = node.global_transform
	if to_world.basis.determinant() == 0.0 or node.selection.is_empty():
		return Callable()
	var points := PackedVector3Array()
	for index: int in GoBuildTransformHelpers.get_affected_vertex_indices(node):
		points.append(to_world * node.go_build_mesh.vertices[index])
	var ground := Shape.new(triangles_in(root, _bounds(points),
			func(other: Node) -> bool: return other == node))
	var box: AABB = to_world * node.go_build_mesh.compute_aabb()
	var to_mesh: Transform3D = to_world.affine_inverse()
	return func(vertex: Vector3) -> Vector3:
			var point: Vector3 = to_world * vertex
			var beside: Vector3 = (box.get_center() - point) * Vector3(1, 0, 1)
			var fall: float = _fall_at(
					ground, point, beside.normalized() * _TOUCHING, box.end.y, false)
			return to_mesh * (point + Vector3.DOWN * fall) if is_finite(fall) else vertex


## How far [param shape] falls until it lies on [param ground].  Negative if it has to rise,
## infinite if nothing is below it.
static func fall_of(shape: Shape, ground: Shape) -> float:
	var fall: float = INF
	var highest: float = _bounds(shape.corners).end.y
	# It can land with a corner, on a corner, or with an edge across an edge.
	for i: int in shape.corners.size():
		fall = minf(fall, _fall_at(ground, shape.corners[i], shape.inwards[i], highest,
				shape.normals[i / 3].y < 0.0))
	for i: int in ground.corners.size():
		if ground.normals[i / 3].y > 0.0:
			fall = minf(fall, _fall_onto(shape, ground.corners[i], ground.inwards[i]))
	var sides: Array[EdgeSide] = shape.sides(false)
	var ground_sides: Array[EdgeSide] = ground.sides(true)
	if sides.size() * ground_sides.size() <= _MAX_EDGE_PAIRS:
		for side: EdgeSide in sides:
			for ground_side: EdgeSide in ground_sides:
				fall = minf(fall, _fall_across(shape, side, ground_side))
	return fall


## How far [param point] falls onto [param ground].  Negative if it is in the ground, unless
## that goes up above [param highest].  At an underside, what counts is what is above it.
static func _fall_at(
		ground: Shape, point: Vector3, beside: Vector3, highest: float,
		is_underside: bool) -> float:
	var touching: Vector3 = Vector3.UP * _TOUCHING
	var top: float = ground.end_of_solid(
			point + touching if is_underside else point - touching, beside, Vector3.UP)
	if top <= highest + _TOUCHING:
		return point.y - top
	var below: Vector2 = ground.height(point + touching, beside, Vector3.DOWN)
	return point.y - below.x if below.y > 0.0 else INF


## How far [param shape] falls onto [param point] of the ground.  Negative if that is inside it.
static func _fall_onto(shape: Shape, point: Vector3, beside: Vector3) -> float:
	var from: Vector3 = point + Vector3.DOWN * _TOUCHING
	var above: Vector2 = shape.height(from, beside, Vector3.UP)
	if above.y > 0.0:
		var bottom: float = shape.end_of_solid(from, beside, Vector3.DOWN)
		if is_finite(bottom):
			return bottom - point.y
	return above.x - point.y


## How far [param side] of [param shape] falls onto [param ground_side], if they cross when
## seen from above.
static func _fall_across(shape: Shape, side: EdgeSide, ground_side: EdgeSide) -> float:
	# Rounding can make sides on the same line seem to cross.
	if absf(side.direction.cross(ground_side.direction)) < 1e-4:
		return INF
	var crossing: Variant = Geometry2D.segment_intersects_segment(
			side.from, side.to, ground_side.from, ground_side.to)
	if crossing == null:
		return INF
	var ground_height: float = lerpf(ground_side.from_height, ground_side.to_height,
			ground_side.from.distance_to(crossing) / ground_side.from.distance_to(ground_side.to))
	var fall: float = lerpf(side.from_height, side.to_height,
			side.from.distance_to(crossing) / side.from.distance_to(side.to)) - ground_height
	if fall >= -_TOUCHING:
		return fall
	if not side.is_underside:
		return INF
	# Only if the ground really is in the shape there, and not in a room of it.
	fall = _fall_onto(shape, Vector3(crossing.x, ground_height, crossing.y),
			Vector3(side.inwards.x, 0.0, side.inwards.y))
	return fall if fall < 0.0 else INF


## The triangles of everything visible in [param root] and below it, in the world, except where
## [param is_left_out] says so.  With a [param box], only those that something in it can land on.
static func triangles_in(root: Node, box: AABB, is_left_out: Callable) -> PackedVector3Array:
	var result := PackedVector3Array()
	var is_all: bool = not is_left_out.is_valid()
	var nodes: Array[Node] = [root]
	nodes.append_array(root.find_children("*", "Node3D", true, false))
	for node: Node in nodes:
		if not (node is Node3D and node.is_visible_in_tree()) \
				or (not is_all and is_left_out.call(node)):
			continue
		var transform: Transform3D = node.global_transform
		var found := PackedVector3Array()
		if node is MeshInstance3D and node.mesh != null:
			if is_all or _is_over(box, transform * node.get_aabb()):
				found = transform * node.mesh.get_faces()
		elif node is CSGShape3D and node.is_root_shape():
			var meshes: Array = node.get_meshes()
			if meshes.size() == 2:
				found = transform * meshes[0] * meshes[1].get_faces()
		elif node.is_class("Terrain3D") and not is_all:
			# In the world already.
			found = node.generate_nav_mesh_source_geometry(
					AABB(Vector3(box.position.x, -1e5, box.position.z),
					Vector3(box.size.x, 2e5, box.size.z)).grow(2.0), false)
		# Mirrored, so what was clockwise no longer is.
		if transform.basis.determinant() < 0.0:
			found.reverse()
		if is_all:
			result.append_array(found)
			continue
		for i: int in range(0, found.size(), 3):
			if _is_over(box, _bounds(found.slice(i, i + 3))):
				result.append_array(found.slice(i, i + 3))
	return result


## Whether something in [param box] can land on something in [param ground].
static func _is_over(box: AABB, ground: AABB) -> bool:
	return box.end.y + _TOUCHING >= ground.position.y \
			and box.position.x - _TOUCHING <= ground.end.x \
			and box.end.x + _TOUCHING >= ground.position.x \
			and box.position.z - _TOUCHING <= ground.end.z \
			and box.end.z + _TOUCHING >= ground.position.z


static func _bounds(points: PackedVector3Array) -> AABB:
	var box := AABB(points[0] if not points.is_empty() else Vector3.ZERO, Vector3.ZERO)
	for point: Vector3 in points:
		box = box.expand(point)
	return box

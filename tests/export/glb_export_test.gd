## GLB export tests — GdUnit4
##
## Tests for [GlbExporter] covering:
##   collision_name_suffix        — the importer hint that carries collision
##                                  through a format that has no collision.
##   get_non_exportable_children  — the physics helper children that must
##                                  be detached before GLTFDocument walks the node.
##   export_file                  — argument validation.
##
## The round-trip through [GLTFDocument] itself is deliberately not exercised
## here: it writes to disk and behaves differently headless, so it is covered by
## manual verification rather than CI.
@tool
extends GdUnitTestSuite

# Self-preloads — dependency order.
const _MESH_SCRIPT := preload("res://addons/go_build/mesh/go_build_mesh.gd")
const _FACE_SCRIPT := preload("res://addons/go_build/mesh/go_build_face.gd")
const _MESH_INSTANCE_SCRIPT := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _GLB_EXPORTER_SCRIPT := preload("res://addons/go_build/export/glb_exporter.gd")
const _CUBE_SCRIPT := preload("res://addons/go_build/mesh/generators/cube_generator.gd")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## A GoBuildMeshInstance holding a baked cube, parented into the test tree so
## the collision nodes can actually be created.
func _make_node() -> GoBuildMeshInstance:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	node.name = "Blockout"
	add_child(node)
	node.go_build_mesh = CubeGenerator.generate()
	return node


# ---------------------------------------------------------------------------
# collision_name_suffix
# ---------------------------------------------------------------------------

func test_suffix_is_empty_for_a_null_instance() -> void:
	assert_str(GlbExporter.collision_name_suffix(null)).is_equal("")


func test_suffix_is_empty_when_collision_is_off() -> void:
	var node := _make_node()
	node.use_collision = false
	assert_str(GlbExporter.collision_name_suffix(node)).is_equal("")


func test_concave_collision_uses_the_trimesh_suffix() -> void:
	var node := _make_node()
	node.collision_type = GoBuildMeshInstance.CollisionType.CONCAVE
	node.use_collision = true
	assert_str(GlbExporter.collision_name_suffix(node)).is_equal("-col")


func test_convex_collision_uses_the_convex_suffix() -> void:
	var node := _make_node()
	node.collision_type = GoBuildMeshInstance.CollisionType.CONVEX
	node.use_collision = true
	assert_str(GlbExporter.collision_name_suffix(node)).is_equal("-convcol")


func test_suffix_constants_match_godots_import_hints() -> void:
	assert_str(GlbExporter.COLLISION_SUFFIX_CONCAVE).is_equal("-col")
	assert_str(GlbExporter.COLLISION_SUFFIX_CONVEX).is_equal("-convcol")


# ---------------------------------------------------------------------------
# get_non_exportable_children
# ---------------------------------------------------------------------------

func test_collision_is_on_by_default_and_draws_nothing() -> void:
	var node := _make_node()
	assert_int(node.find_children("*", "CollisionShape3D", true, false).size()).is_equal(1)
	assert_array(node.find_children("*", "VisualInstance3D", true, false)).is_empty()


func test_collision_survives_leaving_the_tree() -> void:
	var node := _make_node()
	remove_child(node)
	add_child(node)
	assert_int(node.find_children("*", "CollisionShape3D", true, false).size()).is_equal(1)


func test_collision_is_rebuilt_when_an_edit_ends_and_not_before() -> void:
	var node := _make_node()
	var shape: Shape3D = node._collision_shape.shape
	node.bake_in_place()
	node.begin_preview()
	node.go_build_mesh.vertices[0] += Vector3.UP
	node.bake_preview()
	assert_object(node._collision_shape.shape).is_same(shape)
	node.end_preview()
	node.bake()
	assert_object(node._collision_shape.shape).is_not_same(shape)
	assert_bool(node._collision_shape.shape.get_faces().has(node.go_build_mesh.vertices[0])) \
			.is_true()


func test_a_duplicate_has_one_collision_body() -> void:
	var copy: Node = auto_free(_make_node().duplicate())
	add_child(copy)
	assert_int(copy.find_children("*", "CollisionShape3D", true, false).size()).is_equal(1)


func test_nothing_to_detach_when_collision_is_off() -> void:
	var node := _make_node()
	node.use_collision = false
	assert_array(node.get_non_exportable_children()).is_empty()


func test_collision_body_is_detachable_when_collision_is_on() -> void:
	var node := _make_node()
	node.use_collision = true
	assert_int(node.get_non_exportable_children().size()).is_greater(0)


## The collision body is a child of the mesh node, so GLTFDocument would walk
## into it; every entry reported must really be one of our children.
func test_reported_children_are_children_of_the_node() -> void:
	var node := _make_node()
	node.use_collision = true
	for child: Node in node.get_non_exportable_children():
		assert_object(child.get_parent()).is_same(node)


func test_no_reported_child_is_the_mesh_node_itself() -> void:
	var node := _make_node()
	node.use_collision = true
	for child: Node in node.get_non_exportable_children():
		assert_object(child).is_not_same(node)


func test_detaching_and_reattaching_restores_the_child_count() -> void:
	var node := _make_node()
	node.use_collision = true
	var before: int = node.get_child_count(true)
	var detached: Array[Node] = node.get_non_exportable_children()
	for child: Node in detached:
		node.remove_child(child)
	assert_int(node.get_child_count()).is_equal(0)
	assert_int(before).is_equal(detached.size())
	for child: Node in detached:
		node.add_child(child, true, Node.INTERNAL_MODE_BACK)
	assert_int(node.get_child_count(true)).is_equal(before)


# ---------------------------------------------------------------------------
# export_file validation
# ---------------------------------------------------------------------------

func test_export_rejects_a_null_instance() -> void:
	assert_int(GlbExporter.export_file(null, "user://x.glb")).is_equal(ERR_INVALID_PARAMETER)


func test_export_rejects_a_node_outside_the_tree() -> void:
	var node: GoBuildMeshInstance = auto_free(GoBuildMeshInstance.new())
	node.go_build_mesh = CubeGenerator.generate()
	assert_int(GlbExporter.export_file(node, "user://x.glb")).is_equal(ERR_INVALID_PARAMETER)


func test_export_rejects_an_empty_path() -> void:
	assert_int(GlbExporter.export_file(_make_node(), "")).is_equal(ERR_INVALID_PARAMETER)


func test_export_rejects_a_non_glb_extension() -> void:
	assert_int(GlbExporter.export_file(_make_node(), "user://x.obj")) \
			.is_equal(ERR_INVALID_PARAMETER)


## Validation must run before any of the temporary mutations, so a rejected
## export cannot leave the node renamed or missing its collision children.
func test_a_rejected_export_leaves_the_node_untouched() -> void:
	var node := _make_node()
	node.use_collision = true
	var before_name: String = node.name
	var before_children: int = node.get_child_count(true)
	GlbExporter.export_file(node, "user://x.obj")
	assert_str(node.name).is_equal(before_name)
	assert_int(node.get_child_count(true)).is_equal(before_children)

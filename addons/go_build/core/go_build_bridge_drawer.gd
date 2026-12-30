## A drawer with tools that go from one part of a mesh to another, or to another mesh, which
## makes the two one node.
@tool
class_name GoBuildBridgeDrawer
extends GoBuildDrawer

# Self-preloads — dependency order.
const _SEL_MGR_SCRIPT_B    := preload("res://addons/go_build/core/selection_manager.gd")
const _MESH_INST_SCRIPT_B  := preload("res://addons/go_build/core/go_build_mesh_instance.gd")
const _DRAWER_SCRIPT_B     := preload("res://addons/go_build/core/go_build_drawer.gd")
const _PREVIEW_SCRIPT_B    := preload("res://addons/go_build/core/go_build_param_preview.gd")
const _PAIR_SCRIPT_B       := preload("res://addons/go_build/core/go_build_mesh_pair.gd")
const _TOOLS_SCRIPT_B      := preload("res://addons/go_build/core/go_build_object_tools.gd")

var _bridge_steps_spin: SpinBox = null
var _bridge_twist_spin: SpinBox = null


func _add_bridge_controls(grid: GridContainer) -> void:
	_bridge_steps_spin = _add_spin_box(grid, "Bridge steps:", 1, 128, 1,
			"Faces from one side of a bridge with steps to the other.")
	_bridge_steps_spin.value = 4
	_bridge_twist_spin = _add_spin_box(grid, "Bridge twist:", -100, 100, 1,
			"Turns a bridge between two loops, by this many edges.")
	_bridge_twist_spin.value = 0


## The two meshes that a tool goes between, or none.  See [method GoBuildMeshPair.find].
func _pair(count: Callable) -> Array[GoBuildMeshInstance]:
	if _target == null or _plugin == null:
		return []
	return GoBuildMeshPair.find(_target, count)


## [param nodes] as a pair, or [code]null[/code] with a warning if they cannot be bridged.
func _bridgeable(nodes: Array[GoBuildMeshInstance]) -> GoBuildMeshPair:
	var pair := GoBuildMeshPair.new(nodes)
	var problem: String = pair.find_problem()
	if problem != "":
		push_warning("GoBuild: cannot bridge. " + problem)
		return null
	return pair


## Bridge from one mesh to the other, which makes them one node.
func _bridge_pair(
		pair: GoBuildMeshPair, title: String, steps: int, curve: float, twist: int) -> void:
	_unite(pair, title, func(mesh: GoBuildMesh) -> Array[int]:
			return pair.bridge(mesh, steps, curve, twist))


## Make [param pair] one node.  [param join] changes its mesh and returns what to select.
func _unite(pair: GoBuildMeshPair, title: String, join: Callable) -> void:
	var leader: GoBuildMeshInstance = _target
	var mode: SelectionManager.Mode = leader.selection.get_mode()
	var joined: Array[int] = []
	GoBuildObjectTools.replace(title, [pair.base, pair.other], pair.base,
			_plugin.get_undo_redo(), func(mesh: GoBuildMesh) -> void:
				joined.assign(join.call(mesh)))
	_select_in_merged(leader, pair.base, mode, joined)


## A preview whose parameter is the curve of the bridge.
func _new_bridge_preview(title: String) -> GoBuildParamPreview:
	var preview := GoBuildParamPreview.new()
	preview.action_name     = title
	preview.param_label     = "Curve"
	preview.param_start     = 1.0
	preview.param_max       = 5.0
	preview.scale_by_gizmo  = false
	preview.radial          = false
	preview.snap_step       = 0.1
	preview.wheel_fn        = func(direction: int, alt: bool) -> void:
		(_bridge_twist_spin if alt else _bridge_steps_spin).value += direction
	preview.wheel_hint      = "Wheel: steps   Alt+Wheel: twist"
	return preview


## Preview a bridge from one mesh to the other, after asking to make them one node.
func _preview_bridge_between(nodes: Array[GoBuildMeshInstance], title: String) -> void:
	var pair: GoBuildMeshPair = _bridgeable(nodes)
	if pair == null:
		return
	var preview: GoBuildParamPreview = _new_bridge_preview(title)
	preview.node = pair.base
	preview.apply_fn = func(curve: float) -> void:
		pair.bridge(pair.base.go_build_mesh,
				int(_bridge_steps_spin.value), curve, int(_bridge_twist_spin.value))
	preview.commit_fn = func(curve: float) -> void:
		_bridge_pair(pair, title,
				int(_bridge_steps_spin.value), curve, int(_bridge_twist_spin.value))
	# The first shows both meshes, so the other shows none.
	var emptied := GoBuildParamPreview.new()
	emptied.node = pair.other
	emptied.param_max = preview.param_max
	emptied.apply_fn = func(_curve: float) -> void:
		pair.other.go_build_mesh.faces = []
		pair.other.go_build_mesh.rebuild_edges()
	_confirm_merge(nodes, pair.base, func() -> void:
			_plugin.call("begin_param_preview",
					[preview, emptied] as Array[GoBuildParamPreview]))

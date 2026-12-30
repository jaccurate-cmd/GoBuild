# GoBuild — Feature Registry

**Single source of truth for all features.** Update this file whenever a feature is added, changed, or planned.

Status legend: ✅ Complete · 🔧 In Progress · 📋 Planned · ❌ Removed / Deferred

---

## Stage 0 — Foundation

| Feature | Status | Notes |
|---|---|---|
| EditorPlugin scaffold (`plugin.gd`) | ✅ Complete | Entry point, toolbar registration, GoBuildPanel dock; "Reset Panel Layout" tool menu item restores dock positions |
| `GoBuildMesh` internal data model | ✅ Complete | Vertex / edge / face lists, normals, UVs, material slots; `translate_vertices`, `compute_centroid`, `take_snapshot`/`restore_snapshot`; `coincident_groups` + `rebuild_coincident_groups` / `get_coincident_vertices` for shared-corner drag correctness |
| `ArrayMesh` bake pipeline | ✅ Complete | Fan or ear-clip triangulation (concave faces fill correctly), flat/smooth-group normals, tangents from UV0, UV0+UV1 |
| MeshInstance3D edit-mode integration | ✅ Complete | `GoBuildMeshInstance` — auto-bakes on resource assign |
| Undo/Redo via `EditorUndoRedoManager` | ✅ Complete | `apply_operation()` + `restore_and_bake()` pattern; previews start with `begin_edit()`; both give duplicated nodes their own mesh first (`own_mesh()`) |
| GdUnit4 test suite (`tests/`) | ✅ Complete | Covers bake, normals, edges, snapshot/restore, translate, centroid, gizmo plugin helpers, GoBuildPanel UX |
| GitHub Actions CI pipeline | ✅ Complete | `ci.yml` — GdUnit4 headless on push/PR |
| GitHub Actions release pipeline | ✅ Complete | `release.yml` — plugin zip on `v*` tag |

---

## Stage 1 — Primitive Shapes

| Feature | Status | Notes |
|---|---|---|
| Cube | ✅ Complete | Width/height/depth, subdivisions |
| Plane | ✅ Complete | Width/depth, XZ subdivisions |
| Cylinder | ✅ Complete | Radius, height, sides, optional end caps |
| Sphere (UV) | ✅ Complete | Radius, lat rings, lon segments |
| Cone | ✅ Complete | Radius, height, sides, optional base cap |
| Torus | ✅ Complete | Major/minor radius, ring + tube segments |
| Staircase | ✅ Complete | Steps, rise/run/width; closed solid |
| Arch | ✅ Complete | Outer radius, thickness, angle, segments, depth |
| Doorway | ✅ Complete | `DoorwayGenerator`; wall section with a door, window (sill) or arched opening through its thinner side; closed solid |
| Shape insert toolbar | ✅ Complete | One-click creation in GoBuildPanel; full undo/redo |
| Generator parameter preview (pre-commit) | ✅ Complete | Panel-native live preview + Accept/Cancel for Cylinder/Cone/Sphere/Staircase/Torus/Arch with configurable counts (sides/segments/steps/rings) and size params; defaults/schema/build dispatch moved into `ShapeCreationCatalog`; final commit inserts a normal node via undo/redo |
| Shape placement at cursor | ✅ Complete | Right-click context menu "Add Shape" submenu in all modes; raycasts against GoBuild meshes for child placement with bottom-offset; Y-plane fallback for miss case; Create drawer places at viewport centre; preview shapes start positioned at cursor |
| Interactive shape draw (3-click insertion) | ✅ Complete | 3-click viewport drawing: POSITION → BASE (width/depth follow the mouse) → HEIGHT (follows along normal), each ended by a click; right-click cancels; wireframe ghost; live dimension labels; Shift constrains to uniform; Ctrl snaps to grid; non-drawable structural params shown in compact panel strip; ellipsoid support for Sphere; bake_in_place for responsive preview |
| Wall tool | ✅ Complete | "Wall" in the Create drawer; click points of a floor plan (`GoBuildWallPlan`) with the walls shown live, drag points to move them and the middle of a wall to bend it into a curve of "Curve Segments" parts, `Enter` builds; `WallGraph` divides walls where they meet, cross or overlap; `WallGenerator.generate(lines, height, thickness, alignment, cap_top, cap_bottom)` makes one closed mesh with mitred corners and junctions, and smooth shading and a continuous texture along curves; "Ground Offset" (`Shift`+wheel) puts points above or below the floor for ramps, and walls that pass at different heights are not joined |
| Polygon draw tool | ✅ Complete | Draw arbitrary convex/concave polygon outlines in the viewport; click to place vertices, close loop on first vertex or Enter; then move and click for the height to extrude into a prism; first vertex highlighted green, rest cyan; inherits existing create-shape pipeline; `PolygonGenerator` creates prism from arbitrary vertex list; ear-clip triangulation for concave caps; `Triangulate` utility with `fan()` and `ear_clip()` extracted as reusable helpers; node positioned at centroid of drawn points |

---

## Stage 2 — Element Selection & Transform

| Feature | Status | Notes |
|---|---|---|
| `SelectionManager` — mode + element selection state | ✅ Complete | `core/selection_manager.gd`; 28 unit tests |
| Edit-mode toolbar (Object / Vertex / Edge / Face) | ✅ Complete | Radio buttons in GoBuildPanel; synced via `mode_changed` signal; `GoBuildMeshInstance.switch_mode` keeps the selection with `SelectionHelpers.convert_elements`, also past Object mode |
| Keyboard shortcuts 1/2/3/4 (mode switch) | ✅ Complete | `GoBuildShortcuts`, from the global `_input` — intercepts before Godot's orthographic view shortcuts |
| Viewport gizmos (`EditorNode3DGizmoPlugin`) | ✅ Complete | `GoBuildGizmoPlugin` + `GoBuildGizmo`; vertex/edge/face overlays with selected/unselected colour coding |
| Click-picking (select element on click) | ✅ Complete | `PickingHelper` — screen-space vertex/edge + Möller–Trumbore face; Shift=add, Ctrl=toggle; also through a handle that is not dragged; vertex/edge occlusion when X-ray off; back faces are left out with **Select back-faces** off (`GoBuildSelectionOptions`); 13 unit tests |
| Several meshes at once | 🔧 In Progress | `GoBuildPartners` on the node that leads, `GoBuildDragPartner`, `GoBuildPartFinder`; selecting, handles, `Shift`+drag to extrude, arrow keys, undo, and most tools (`GoBuildDrawer._spread`, `GoBuildJointEdit`), also with a preview (`GoBuildPreviewPartner`); Cut, Clip, Mirror, Along Path, copy, paste, To New Node and Add Texture work on the leading mesh only; 20 unit tests |
| Snap, bridge and merge between meshes | ✅ Complete | `GoBuildObjectTools.merge_vertices` joins the selected vertices of any number of meshes in one; `GoBuildMeshPair` puts two meshes in one for `BridgeOperation`, `EdgeMergeOperation.snap_targets` and `SnapCornerOperation.targets`; a bridge or merged edges make them one node (`GoBuildObjectTools.replace`) after `GoBuildDrawer._confirm_merge` asks, snapping keeps both; needs one line or loop, or one edge, on each of two meshes; `GoBuildPartners.last_selected()` tells what was selected last; 10 unit tests |
| Drag select | ✅ Complete | A left-drag that starts on the mesh selects what the mouse passes over (`SelectionInputController._drag_select_at`), in edge mode from anywhere on the surface; Shift=additive, Ctrl=deselect; Alt draws a box instead |
| Multi-select (box, Shift, Ctrl) | ✅ Complete | Left-drag from empty space → rubber-band box select; Shift=additive, Ctrl=toggle; `_forward_3d_draw_over_viewport` fills + outlines rect; `PickingHelper.find_*_in_rect` |
| Grow / Shrink selection | ✅ Complete | `SelectionHelpers.grow_*` / `shrink_*` — one topological ring outward/inward; keyboard Ctrl+=/Ctrl+- and context menu; works in Vertex, Edge, Face modes |
| Loop / Ring select | ✅ Complete | `SelectionHelpers.edge_loop` / `edge_ring` / `face_loop` / `face_ring` — quad-topology walk; Alt+LMB (loop), Ctrl+Alt+LMB (ring); context menu Select Loop/Ring; terminates at boundaries, poles, n-gons; Shift adds to selection |
| Select Similar | ✅ Complete | Context menu submenu per mode; Face: material, side count, normal, coplanar, area; Edge: length, face count, dihedral; Vertex: valence; `SelectionHelpers.similar_faces/edges/vertices` static methods; GdUnit4 tests |
| Adjacency cache on GoBuildMesh | ✅ Complete | O(1) lookup dicts rebuilt in `rebuild_edges()`: `_vertex_to_faces`, `_vertex_to_edges`, `_face_to_edges`, `_edge_lookup`; replaces O(n) scans in `faces_of_vertex`, `find_edge`, etc. |
| Open-edge (boundary) rendering | ✅ Complete | Pink for edges with one adjacent face, yellow for those that touch another one without being joined (`GoBuildMesh.find_unjoined_edges`); only while an edge or face is selected; legend in the viewport; of edges in the same place, `PickingHelper.find_nearest_edge` picks the one whose face is under the cursor |
| Edge hover highlight | ✅ Complete | `EdgeHover.draw`, from `SelectionInputController`; shows the edge a click would pick in green, with marks on the side of its face if it is open |
| Half-edge topology layer | ✅ Complete | `GoBuildHalfEdgeGraph` on `GoBuildMesh.topology`, built on first use after `rebuild_edges()`; one `GoBuildHalfEdge` (`origin`/`twin`/`next`/`prev`/`face`/`edge`) per face corner, cyclic face loops, synthesised boundary half-edges so twins are total and holes walkable; `half_edge_of()` entry point; mesh API `half_edge_between`, `half_edges_of_face`, `outgoing_half_edges`, `half_edge_destination`, `face_across_edge`, `is_manifold`, `is_closed`, `non_manifold_edges`, `boundary_vertex_loops`; non-manifold edges recorded and degraded to boundaries rather than aborting the build; 41 unit tests |
| Move handle (translate axis drag) | ✅ Complete | `GoBuildHandles`: shapes and hit test, the same size in every view; live vertex translate with undo/redo; coincident-vertex expansion ensures all split copies of a shared corner move together |
| Planar translate handles | ✅ Complete | Three semi-transparent squares (XY/YZ/XZ) drawn at centroid offset; `GoBuildDeltaStrategy.plane_project_frame`; Ctrl-snap |
| Viewport-plane handle | ✅ Complete | Small square at centroid that faces the camera; `GoBuildDeltaStrategy.viewport_plane_project_frame`; Ctrl-snap |
| Rotate handle  | ✅ Complete | Ring gizmo per axis (YZ/XZ/XY plane), grabbed anywhere along it; turns in world space, so a stretched node does not bend the mesh; full undo/redo |
| Scale handle | ✅ Complete | Axis shafts + solid cube tips; scales along the axis of the handle in world space; full undo/redo |
| Transform mode switch (W / E / R) | ✅ Complete | W=Translate, E=Rotate, R=Scale; intercepted in `_forward_3d_gui_input`; `GoBuildGizmoPlugin.transform_mode` drives gizmo drawing; stays in SELECT mode to suppress Godot's own widget |
| Grid snap | ✅ Complete | One `GoBuildGrid` shared by drags, shapes, walls, clip, mirror and resize; on by default, `Ctrl` does the opposite; sizes halve from 4 m to 1.6 cm (`[` / `]`), or Godot's Translate Snap on "Editor"; remembered per project; moves only snap along the dragged directions (`GoBuildTransformHelpers.snap_move`) |
| Visible snap grid | ✅ Complete | `GoBuildGridView` draws the grid with a shader on one plane, without a node; `grid_spot()` of the active tool says where, otherwise under the edited mesh; all viewports share the plane |
| Vertex snap | ✅ Complete | `Alt` held during a translate or pivot drag; `GoBuildVertexSnap.find` picks the vertex under the mouse on any visible GoBuild mesh, leaving out those behind faces (Godot 4.5+), `GoBuildDragController._move_to_vertex` moves the handle to it, or level with it on an axis or plane |
| Unified drag pipeline | ✅ Complete | `GoBuildMesh.rewind()` goes back to the start of a preview without deriving its edges again; `GoBuildMeshInstance.show_changes()` only works out the faces that differ from `GoBuildDrawnFaces`; `GoBuildDragController` + `GoBuildDragOperation`: single pipeline for all drag types (gizmo translate/rotate/scale, param-preview extrude/inset/bevel/loop-cut/edge-extrude); precision mode (Shift), snap (Ctrl), vertex snap (Alt); offset-folding for clamp bounds; `post_commit_fn` callback hook; GoBuildDragHandler retired |
| Infinite scroll (param-preview) | ✅ Complete | MOUSE_MODE_CAPTURED provides infinite relative deltas; events captured globally via EditorPlugin._input(); context menu uses call_deferred to avoid cursor jump |
| Infinite scroll (gizmo drags) | ✅ Complete | All gizmo drags use MOUSE_MODE_CAPTURED with per-frame pixel delta accumulation matching param-preview responsiveness |
| Accumulated-delta gizmo strategies | ✅ Complete | Axis project, plane project, viewport plane project, rotate, scale axis, scale uniform, inset — all use GoBuildDeltaStrategy per-frame pixel deltas instead of ray-cast/project |
| Precision-mode indicator | ✅ Complete | Overlay anchor dot, directional colour line (green/red), and live parameter text during param-preview drags; seamless precision toggle mid-drag via anchor re-capture |
| Auto UV parameter controls | ✅ Complete | Scale, U/V Offset, Seam Rotation spinboxes in General drawer; active when Auto UV mode != None; Seam Rotation hidden for Planar/Box; changes trigger immediate re-projection; @export properties persist in scenes |
| UV projection instant preview | ✅ Complete | Planar/Box/Cylinder/Sphere buttons show the projection result immediately on click; no need to nudge a spinbox |
| Show back-faces toggle | ✅ Complete | Opt-in checkbox in panel; works on all material types (BaseMaterial3D duplicated with CULL_DISABLED; ShaderMaterial and null surfaces get semi-transparent blue override); clears on deselect |
| Debug logging gate | ✅ Complete | All diagnostic prints route through GoBuildDebug.log(), gated by GoBuildDebug.enabled (panel checkbox); no ungated prints remain |

---

## Stage 3 — Core Modelling Operations

| Feature | Status | Notes |
|---|---|---|
| Extrude face(s) | ✅ Complete | `ExtrudeOperation.apply(mesh, face_indices, distance)`; selected faces sharing an edge move as one region with walls only around its outline; faces touching at a corner stay separate; CCW winding maintained; panel button (0.5u default) + full undo/redo via `apply_operation`; 17 unit tests |
| Extrude edge(s) | ✅ Complete | `EdgeExtrudeOperation.apply`; boundary and interior edges; new quad face `[vb, va, na, nb]` — walks the shared edge opposite to the adjacent face so both stay consistently oriented; two edges that meet share the new vertex, so their new faces are joined; panel button + `Shift+drag` in Edge mode; 22 unit tests; undo/redo via `apply_operation` |
| Inset face(s) | ✅ Complete | `InsetOperation.apply(mesh, face_indices, width, extra_rings, transform, separate)`; border of even width in world units around connected faces, or each face with `separate`, divided into rings; `max_width` finds where corners would meet; textures stay still |
| Bevel edge(s) | ✅ Complete | `BevelOperation.apply(mesh, edge_indices, width, segments, roundness, soft, across)`; any combination of edges, with corners capped so closed meshes stay closed; steps and roundness by wheel in the preview or in the Edge drawer, soft shading, width measured per face or across; width limited to what fits; panel button (0.1 u default) + full undo/redo via `apply_operation`; boundary-edge guard (no bevel face for single-face edges); 12 unit tests |
| Bevel vertices | ✅ Complete | `BevelOperation.apply_to_vertices(mesh, vertex_indices, width)` returns the new vertices; same steps as the edge bevel, without selected edges; cuts that meet at the widest share their vertices; `B`, Vertex drawer, context menu; live preview |
| Subdivide faces | ✅ Complete | `SubdivideOperation.apply(mesh, face_indices)`; inserts centroid + shared edge midpoints; splits each N-gon into N quads; adjacent co-selected faces share midpoints (no T-junctions within selection); panel button in Face section + full undo/redo via `apply_operation`; 15 unit tests |
| Bridge / Fill | ✅ Complete | `BridgeOperation.apply(mesh, edge_indices, steps, curve, twist)`; two lines or loops of open edges → faces between them, in one or more steps along a curve; a single closed loop → `FillOperation`; the texture runs on; `find_problem` says why edges cannot be bridged; Edge drawer, context menu, `F` for a plain bridge or fill, and `Alt+B` for steps with a preview: drag sets the curve, wheel the steps, `Alt`+wheel the twist |
| Bridge faces | ✅ Complete | `BridgeOperation.apply_to_faces(mesh, face_indices, steps, curve, twist)`; takes out the two groups if other faces are all around them and bridges the hole; else begins at their open edges; `find_face_problem` says why not; two meshes through `GoBuildMeshPair`; `GoBuildBridgeDrawer` shares the preview between the Edge and Face drawers; `Alt+B` |
| Fill (standalone) | ✅ Complete | `FillOperation.apply(mesh, edge_indices)`; fills a single closed boundary loop with an N-gon face; extracted from BridgeOperation; context menu "Bridge/Fill" auto-detects topology; 9 unit tests |
| Loop cut | ✅ Complete | `LoopCutOperation.apply(mesh, edge_indices, t)`; walks the quad ring in both directions from each seed edge; splits each ring face into two quads at position `t` (default 0.5); shared cut vertices reused across adjacent faces (no T-junctions); ring walk goes through faces with four or five corners and stops at others, which get the end point of the cut, and at mesh boundaries; hard edges stay hard; panel button in Edge section + full undo/redo via `apply_operation`; 14 unit tests |
| Cut (knife) | ✅ Complete | `K` or Cut in the Edge drawer; `GoBuildCutController` places points on corners, edges and inside faces, `KnifeOperation` (`begin`, `trace`, `advance`) goes in a straight line on the screen from each to the next, across all faces on the way, and cuts them on a mesh of its own; the node only changes on `Enter` / `Space`, as one undo step; grid snap, `Shift` lines up with the last point along the world axes or square to the edge or line it is on, and follows that plane over the faces; `Backspace` / `Ctrl+Z` takes back a point; UVs, colours and hard edges carry over; open seams stay matched; loops that lie wholly inside one face are not possible. `CutOperation` holds the edge and face splitting, and `apply` for a single cut from edge to edge |
| Edge slide | ✅ Complete | `SlideOperation.find_rails(mesh, edge_indices)` works out where each vertex can go to both sides, `apply(mesh, rails, amount)` moves them from -1 to 1; `join` merges them with the edges they have reached once the slide is accepted; lines and loops, also several, but none that branch; corners within a face move inwards; textures stay still; Edge drawer, context menu and `G`; one mesh at a time |
| Edge arch | ✅ Complete | `EdgeArchOperation.apply(mesh, edge_indices, steps, height, offset)`; bends edges into Bézier arches in the plane of one of their faces, and cuts the other face, such as the underside of a doorway, into strips that follow; textures run on; Edge drawer, context menu and `Y`; drag sets the height, wheel the steps, `Alt`+wheel the offset |
| Connect | ✅ Complete | `C`; `ConnectOperation.connect_vertices/connect_edges`; new edges across shared faces, never outside a concave one |
| Slice | ✅ Complete | `Alt`+`D`; `QuadSliceOperation.apply(mesh, faces, pieces)`; quads only, neighbours get the new corners so the mesh stays closed |
| Collapse | ✅ Complete | `Shift`+`O`; `WeldOperation.apply_collapse(mesh, parts)`; one point per connected group |
| Weld UVs / Justify | ✅ Complete | `Shift`+`U`, `Ctrl`+number pad; `UvWeldVertices`, `TextureAxes.justify` |
| Sections by mode | ✅ Complete | `GoBuildPanel._show_drawers_for`: one table of drawers and their modes |
| Flip / Copies / Select Alike / Bake Rotation | ✅ Complete | Object drawer; `GoBuildObjectTools.flip`, `copy_nodes`, `built_alike`, `bake_rotations` |
| Clip | ✅ Complete | `ClipOperation.apply(mesh, plane, cap, transform, faces)`; slices the whole mesh, or only the faces selected in Face mode, along a plane, concave faces included; optional caps textured upright to the grid; `GoBuildClipController` draws the line with live preview; `Shift+X`; keeps front, back, both as two nodes, or both as one mesh (`ClipOperation.cut`); one mesh at a time; ring-shaped openings are not capped |
| Mirror | ✅ Complete | `MirrorOperation`; `GoBuildMirrorController` reuses the clip tool's line drawing and live preview; `Shift+M`; a mirrored copy as a new node (positive scale), or cut at the line and join a reflection of one side; one mesh at a time, children are not copied |
| Resize handles | ✅ Complete | A handle on each side of the bounding box in Object mode; `GoBuildResizeDrag` + `ResizeOperation.apply(mesh, from, to)`; the opposite side and the node stay put; snaps to the world grid (`Ctrl`: off); one mesh at a time |
| Merge / Separate meshes | ✅ Complete | Object drawer; `GoBuildObjectTools` handles the nodes and undo, `MergeMeshesOperation.apply(mesh, source, transform)` and `SeparateOperation.find_parts/keep_only` the meshes; works on all selected nodes; stitches open edges that meet; merges material slots, per-vertex data and hard edges; Separate takes the selected faces in Face mode |
| Union / Subtract / Intersect | ✅ Complete | Object drawer, with two meshes selected; `GoBuildObjectTools.combine` handles the nodes and undo, `BooleanOperation.apply(mesh, other, transform, mode)` the meshes, cutting with `ClipOperation.split_face`; the result replaces the first node, or the parent if one is above the other; refuses when nothing would be left; both meshes should be closed; `GoBuildBooleanPreview` shows the result live until it is applied, with Swap (`X`) / Apply (`Enter`) / Cancel (`Esc`) |
| Invert selection | ✅ Complete | `SelectionHelpers.unselected_elements`; `Ctrl`+`I` |
| Snap to grid / Line up | ✅ Complete | `GoBuildAlign`; `Ctrl`+`B`, `Ctrl`+arrows |
| Project Mesh | ✅ Complete | `GoBuildProjection` with `GoBuildProjectionDrawer`; casts each selected vertex onto what is drawn, with a preview and one undo step for several nodes. Needs Godot 4.5+ |
| Drop to surface | ✅ Complete | `GoBuildDrop`; `Page Down`. By what is drawn: meshes, CSG, Terrain3D. Needs Godot 4.5+ |
| Lay flat | ✅ Complete | `GoBuildDrop.lay_flat`; `Shift+Page Down` in Object mode. Turns nodes so that their underside lies on the surface it faces within 100 m, or else on what is below |
| Double-click face select | ✅ Complete | `SelectionHelpers.flat_area`: connected faces in the same plane, or over bends up to an angle, optionally of one material; `Shift` adds |
| Selection options | ✅ Complete | Selection drawer; `GoBuildSelectionOptions`, remembered for the project: tint, back faces, only what is fully inside, double-click angle and material |
| Double-click edge select | ✅ Complete | `SelectionHelpers.edge_line` / `whole_edge_loop`; double-click for the line, `Ctrl` for the loop, `Shift` adds |
| Repeat last move | ✅ Complete | `GoBuildLastMove`; `Ctrl`+`R`; remembers drags of the move handles, arrow keys and moves of the node in Object mode, in world space |
| Arrow-key nudge | ✅ Complete | `GoBuildNudge`: arrows move, `Shift` extrudes, `Alt` rotates, by one step each |
| Lengths in the 3D view | ✅ Complete | `GoBuildMeasures`: length of each selected edge, and the width, height and depth of the selected mesh; **Lengths** in the toolbar hides them |
| Movable pivot | ✅ Complete | `T`; `GoBuildPivot` places it, `SelectionManager.pivot` holds it in mesh space, so `GoBuildSelectionHistory` makes it undoable; `GoBuildTransformHelpers.selection_center` tells where the handles are |
| Center Origin / Origin Here / Bake Scale | ✅ Complete | Object drawer, Origin Here in the General drawer; `GoBuildObjectTools` + `TransformOperation.apply(mesh, transform)`; all selected nodes in one undo step; children and textures stay where they are in the world (`GoBuildMeshInstance.auto_uv_frame`) |
| Delete geometry | ✅ Complete | `DeleteOperation.apply_faces/edges/vertices(mesh, indices)`; orphaned-vertex compaction + index remapping; panel button; `Delete`/`X` keyboard shortcut; right-click context menu (all sub-element modes); full undo/redo via `apply_operation` |
| Directional extrude | ✅ Complete | New faces created by Extrude Face / Extrude Edge orient their outward normal toward the camera; negative extrude (drag inward) supported |
| Post-commit auto-select | ✅ Complete | `GoBuildDrawer._make_select_*_fn` factory helpers; auto-select new edges after Extrude Edge commit; extensible to other operations |
| Context menu (edit mode) | ✅ Complete | Right-click context menu per mode (Select All, Extrude, Flip Normals, etc.); suppresses stray viewport orbit events while open; deferred popup display avoids cursor jump |
| Modifier-aware toolbar | ✅ Complete | Viewport overlay (`_build_overlay_hint` in `plugin.gd`): mode + op + available-shortcut hints drawn bottom-left of viewport; panel context label (`_context_label` in `go_build_panel.gd`, driven by `_build_panel_context` + `_refresh_panel_context` in `plugin.gd`): shows active op name (Move / ■ Extrude / ■ Extrude Edge / ■ Inset / ■ Snap / ■ Vertex Snap) below the mode buttons; updates on Shift/Ctrl/Alt/V key events, transform mode change, and mode switch |
| Shift+drag → Extrude | ✅ Complete | `_should_extrude_drag` + `_begin_extrude_drag` in `selection_input_controller.gd`; extrudes at distance=0 then translates; undo restores pre-extrude state in one step |
| Shift+drag → Inset | ✅ Complete | `_should_inset_drag` + `_begin_inset_drag` in `selection_input_controller.gd`; uses the preview of the Inset button (`prepare_inset`), applied anew from the snapshot while dragging; undo restores pre-inset state in one step |
| Right-click context menu | ✅ Complete | `PopupMenu` in `selection_input_controller.gd`; per-mode items (Select All, Extrude, Flip Normals); Add Shape submenu in all modes; Object mode context menu enabled; Add Texture in Face mode |
| Rip | ✅ Complete | Split shared vertices or edges apart by duplicating them and leaving an open seam; Vertex and Edge mode; `V` key; `RipOperation.apply_vertices` and `RipOperation.apply_edges`; context menu entry; panel button; 14 unit tests |
| Merge faces | ✅ Complete | `MergeFacesOperation.apply(mesh, face_indices)`; merges adjacent selected faces into single N-gon by dissolving interior edges; BFS groups faces by adjacency; boundary ring walk with Newell-normal winding correction (reverses ring if normal is inward); inherits material, smooth group, and UVs from first face; panel button in Face section (requires 2+ selected faces) |
| Weld by distance | ✅ Complete | `WeldOperation.apply_merge_by_distance(mesh, distance, vertex_indices, to_world)`; groups are what lies around their first vertex, so rows do not collapse; distance measured in the scene; "Weld" button and Weld distance in the Vertex drawer; selected vertices, or all if none are |
| Weld mesh topology | ✅ Complete | `EdgeMergeOperation.weld_topology(mesh, epsilon)`; merges vertices sharing a position and drops faces duplicating another face's vertex set so every interior edge has exactly two faces; returns a report dict (`vertices_merged`, `faces_removed`, `is_manifold`, `boundary_loops`); "Weld Mesh" button in the General drawer; aimed at `MeshImport` output, which arrives as loose per-triangle faces |
| Clean up | ✅ Complete | `CleanupOperation.apply(mesh)`; removes faces without area or whose outline crosses itself, and unused vertices; "Clean Up" button in the General drawer tells how many |
| Snap edges | ✅ Complete | `EdgeMergeOperation.snap_targets(mesh, from, to)`; the first selected edge moves onto the second, both stay selected and unjoined; refused if a face between them would collapse; Edge drawer button, `I` + context menu ID 79 |
| Snap edges to corner | ✅ Complete | `SnapCornerOperation`; the sides of both faces are followed as straight lines to where they cross, or halfway if parallel; joined unless the faces look to opposite sides; Edge drawer button, `Alt+L` + context menu ID 80 |
| Merge edges | ✅ Complete | `EdgeMergeOperation.merge_edges(mesh, edge_indices)`; pairs the two selected edges' endpoints by whichever pairing is closer (selection order irrelevant), moves each pair to its midpoint, or with `weight` 1 onto the edge selected last ("Merge to Last", `Alt+M`), and welds, closing a seam without adding geometry; coincident partners move with their group; of edges that share a corner only the other ends are joined; refuses edges of the same face, with a warning; of more than two edges every touching pair is joined in one step; Edge drawer button, `M` + context menu ID 28 |
| Merge collinear edges | ✅ Complete | `EdgeMergeOperation.merge_collinear(mesh, edge_indices, max_angle_deg)`; removes the vertex between two collinear edges to join them into one, undoing a subdivision or tidying after a cut; requires valence 2 within the angle tolerance; corners and triangle vertices skipped; "Merge Line" button + context menu ID 29; 33 unit tests shared with the other two merge entry points |
| Dissolve (vertex/edge/face) | ✅ Complete | `DissolveOperation.dissolve_vertices/dissolve_edges`; merges surrounding faces into one, removing the element without leaving holes; vertex dissolve walks face-to-face boundary ring with Newell-normal winding check; edge dissolve merges two adjacent faces into one; face dissolve delegates to `MergeFacesOperation`; panel buttons in Vertex, Edge, Face sections; context menu entries (IDs 14, 27, 38); full undo/redo; winding verification ensures correct CCW output |
| Triangulate faces | ✅ Complete | `TriangulateOperation.apply(mesh, face_indices)`; converts selected N-gon faces into triangles using the same triangles the bake uses; preserves material, smooth group, UV projection settings; panel "Triangulate" button in Face section; context menu ID 39; full undo/redo |
| Copy / Cut / Paste faces | ✅ Complete | `GoBuildFaceClipboard`, owned by the Face drawer; pasted faces are loose and selected; `Ctrl`+`C` / `X` / `V` |
| Detach / Duplicate faces | ✅ Complete | `DetachFacesOperation.apply/duplicate_faces(mesh, face_indices)`; the faces get their own `GoBuildFace.part`, so they move freely while still in the same place; `D` / `Shift+D` |
| Extrude along path | ✅ Complete | `PathExtrudeOperation.apply(mesh, face_indices, path, transform)`; follows a `Path3D`, mitred at corners; loose faces are turned to face along it, become solid, and can follow a closed path; `GoBuildPathPreview` shows the result while the path is shaped; `Alt+X` |
| Thicken | ✅ Complete | `ThickenOperation.apply(mesh, face_indices, thickness, transform)`; gives open sheets a back and sides, with a dragged thickness; `G` |
| Hide faces | ✅ Complete | `GoBuildFace.hidden`; hidden faces are not drawn, picked or selected; never saved, and exported anyway; `H`, `Shift+H` others, `Alt+H` unhide all |
| Consolidate material slots | ✅ Complete | `ConsolidateSlotsOperation.apply(mesh)`; merges duplicate material slots (same resource or both null) into one; removes empty slots; reindexes all face material_index values; panel button "Consolidate Slots" in Materials drawer |
| Multi-mode operations (UV + smooth groups) | ✅ Complete | UV projection buttons (Planar, Box, Cyl, Sphere) and smooth group buttons (Flat, Smooth, Assign) now work in Object mode, applying to all faces; Face mode still requires selection |

---

## Stage 4 — UV Editing & Materials

| Feature | Status | Notes |
|---|---|---|
| Auto UV — Planar | ✅ Complete | `PlanarProjection.apply(mesh, face_indices, units_per_tile)`; dominant-axis projection measured from the mesh origin (or where it was before the object tools moved it), so neighbouring faces line up; defaults to 1 unit per texture repeat so checker or metre textures tile with mesh size; panel button in Face section + face context menu; 5 unit tests |
| Auto UV — Box | ✅ Complete | `BoxProjection.apply(mesh, face_indices, units_per_tile, transform)`; world-space triplanar mapping; seamless tiling across adjacent axis-aligned faces; panel button; 8 unit tests |
| Auto UV — Cylindrical | ✅ Complete | `CylindricalProjection.apply(mesh, face_indices, units_per_tile, transform)`; wraps U around Y axis (atan2); V runs down the height, so textures are upright; seam correction for faces straddling the discontinuity; panel button ("Cyl UV"); 15 unit tests |
| Auto UV — Spherical | ✅ Complete | `SphericalProjection.apply(mesh, face_indices, units_per_tile, transform)`; equirectangular (lat/lon) mapping; U = longitude (atan2/TAU), V = latitude (acos/PI); seam correction for faces straddling the ±X seam; pole guard for degenerate vertices at origin; panel button ("Sphere UV") in Face UV section; 10 unit tests |
| UV projection parameters (scale, offset, seam rotation) | ✅ Complete | `uv_scale`, `uv_offset`, `uv_seam_rotation` stored per-face; exposed via `GoBuildUvParamBox` live-preview for all four projection buttons; per-face params re-applied by `_apply_face_projection` on auto-UV refresh. Auto UV also has instance-level `auto_uv_scale`, `auto_uv_offset`, `auto_uv_seam_rotation` exposed as spinboxes in the General drawer. |
| Per-face texture axes | ✅ Complete | `GoBuildFace.UvMode.AXES` with `uv_axis_u` / `uv_axis_v` / `uv_offset` in mesh space; re-applied by Auto UV after every edit; Scale and Offset fields in the Face Texture drawer; `TextureAxes` takes axes from existing UVs when a face has none; 21 unit tests |
| Texture lock | ✅ Complete | `TextureLock` holds the UVs of faces that move with all their corners, then gives them texture axes for their new place; `lock_moving` and `lock_scaling` in `GoBuildSelectionOptions`; used by handle drags and arrow keys, not by inset, resizing, line up, snap to grid or drop to surface |
| Texture align / rotate | ✅ Complete | `TextureAxes.align_to_grid`, `align_to_face`, `align_to_view`, `rotate`; textures are placed upright; world-sized, so scaled nodes keep the right density |
| Texture fit | ✅ Complete | `TextureAxes.fit(mesh, faces, repeats, as_one)`; whole texture or one axis, with repeats; "Treat selection as one" fits across all selected faces |
| Texture wrap | ✅ Complete | `TextureAxes.wrap_faces(mesh, faces)`; continues the first selected face's texture over the others, around corners |
| Hotspots | ✅ Complete | `HotspotMapping.apply(mesh, faces, transform, options, seed)` places each face on the best fitting part of its texture sheet; `GoBuildHotspotLayout.find_part` chooses it by size, then proportions; the layout is metadata of the material; with `Option.CONNECT`, smoothly joined and coplanar faces are laid flat together by `FaceFlattener` and share one part; parts are drawn in `GoBuildHotspotWindow` (Edit Parts), on a `GoBuildHotspotCanvas` |
| UV editor panel | ✅ Complete | `GoBuildUvCanvas` (pan/zoom, face wireframe + selection fill, click-select synced with 3D viewport, Shift/Ctrl add/toggle, rubber-band box select); `GoBuildUvPanel` dock at `DOCK_SLOT_LEFT_UL`; island drag (Move/Rotate/Scale via G/R/S keys or toolbar buttons); per-island pivot; full undo/redo with `take_snapshot`/`restore_and_bake`; Escape cancels drag |
| UV background display | ✅ Complete | `GoBuildUvCanvas` draws checkerboard or texture background in the 0-1 UV tile; cycles via BG button (Checker / Texture / Off); Texture mode reads albedo_texture from first material slot |
| UV pack islands | ✅ Complete | `UvPackIslands.apply(mesh, margin)` — flood-fill island detection, shrinks islands until they fit, shelf-based bin-packing into 0-1 tile; panel Pack button; full undo/redo |
| UV stitch islands | ✅ Complete | `UvStitchIslands.apply(mesh, selected_faces)` — merges UV islands along shared topology edges; snaps UVs on shared vertices; panel Stitch button; full undo/redo |
| UV vertex mode | ✅ Complete | `UvSelectMode.VERTEX` — per-UV-vertex selection and drag in the UV canvas; coincident UV verts move together; Face/Vertex toggle button + Tab shortcut; box-select verts; full undo/redo with Escape cancel |
| UV texture visibility dropdown | ✅ Complete | Dropdown replacing BG cycle button; shows per-material texture backgrounds from material_slots; auto-switches on face selection; manual override persists |
| UV face isolation toggle | ✅ Complete | Toggle to show only selected faces in UV canvas, hiding all others; eliminates visual noise during UV alignment |
| UV Select Island (double-click) | ✅ Complete | Double-click a face in UV canvas to flood-fill select all UV-connected faces in its island; Shift+double-click adds island, Ctrl+double-click toggles |
| Prepare for Texturing | ✅ Complete | One-click "Prep Tex" button in UV panel Operations drawer: applies Box UV projection to all faces then packs islands into 0-1 tile; full undo/redo as single action |
| UV wireframe export (PNG) | ✅ Complete | "Export UV" button in UV panel Operations drawer; renders UV wireframe to PNG at configurable resolution; white lines on transparent background by default; uses Bresenham line drawing with configurable width and colours |
| Add Tex button (UV editor) | ✅ Complete | File picker in UV panel to assign a texture to selected faces; creates or reuses a StandardMaterial3D with the chosen albedo_texture; full undo/redo |
| Drag-and-drop material/texture to UV canvas | ✅ Complete | Drop a Texture2D or Material from the FileSystem dock onto the UV canvas to assign it to selected faces; reuses existing material slots or creates a new StandardMaterial3D; full undo/redo |
| UV settings drawer | ✅ Complete | Collapsible settings drawer in UV panel: dim alpha for unselected faces (isolate toggle), auto-switch texture toggle, pixel snap (UV snap grid size SpinBox), grid subdivision (tile repeat) |
| Lightmap UV (UV2) generation | 📋 Planned | Non-overlapping second channel |
| Per-face material assignment | ✅ Complete | `MaterialAssignOperation.apply(mesh, faces, slot, material=null)`; assigns `face.material_index`; optionally writes material to `material_slots[slot]`; grows slots array as needed; Use button per palette slot in both Face mode (selected faces) and Object mode (all faces); full undo/redo; 10 unit tests |
| Pick & replace material | ✅ Complete | `GoBuildMaterialToolsDrawer`; `Shift`+right-click picks a material off any mesh (`PickingHelper.find_visible_face`), Apply assigns it; replaces a material in the scene or the selected meshes with `GoBuildObjectTools.replace_material` |
| Displacement (sculpting) | ✅ Complete | `GoBuildFace.displacement_level` and `displacement_offsets` hold a grid per face, in directions that turn with it; `GoBuildDisplacement` numbers the grid and carries shapes over to new faces (`hold`, `settle`), `GoBuildDisplacedFaces` works out the drawn surface, closed along shared edges, only around what changed; `DisplaceOperation` (set_level, flatten, make_real), `SculptOperation` (brush dabs); `GoBuildDisplaceDrawer` and `GoBuildSculptBrush`, which shares `GoBuildBrush` with vertex painting. Edges beside plain faces stay in place; hollow faces cannot be displaced, and become triangles if an edit makes them so; vertex colours are per corner of the face, not per grid point |
| Paint material | ✅ Complete | `GoBuildMaterialPainter`; `Ctrl`+right-drag paints the picked material onto the faces under the cursor, on any mesh; one undo step per stroke |
| Material palette panel | ✅ Complete | Auto-discovered palettes from filesystem (`GoBuildProjectSettings.discover_palettes`); palette dropdown + [+ New] / [🗑 Delete] buttons; per-palette material list with [Use] + [×] per slot; [EditorResourcePicker] for adding materials; `filesystem_changed` signal refreshes dropdown live |
| Prototype blockout materials | ✅ Complete | `GoBuildMaterials`: lazily cached `StandardMaterial3D` presets — checker (256×256 procedural B&W grid, 8×8 cells, NEAREST filter), white, grey; shipped in Default palette at `res://addons/go_build/default_palette.tres` alongside metre checker material |
| GoBuild material palette resource | ✅ Complete | `GoBuildMaterialPalette` Resource (palette_name + materials array); auto-discovered from project filesystem; deprecated `GoBuildProjectSettings.palettes` array migrated to disk on load; in-panel creation/deletion; `ResourceSaver` persists changes on add/remove |

---

## Stage 5 — Surface Detail

| Feature | Status | Notes |
|---|---|---|
| Smooth groups | ✅ Complete | `SmoothGroupOperation.apply(mesh, faces, group_id)`; group 0 = flat-shaded, non-zero IDs average normals at shared vertices; panel Surface section with Group SpinBox (0-31) + Assign, Flat, Smooth buttons; 9 unit tests |
| Hard/soft edge toggle | ✅ Complete | `HardEdgeOperation.apply(mesh, edges, hard)`; `GoBuildEdge.is_hard` (derived); `GoBuildMesh.hard_edge_pairs @export`; `GoBuildSmoothNormals` averages within regions between hard edges, and only updates what turned; panel Hard/Soft buttons in Edge section; 11 unit tests incl. bake seam |
| Vertex color paint | ✅ Complete | `VertexColorOperation`: fill_faces, fill_all, set_vertices with blend modes (Mix/Add/Subtract/Multiply) and channel masking (R/G/B/A); 4 custom float channels (CUSTOM0–3) for per-vertex data beyond colour; `GoBuildVertexPainter` separate dock panel with colour picker, greyscale slider, target channel dropdown (Color/Custom 0–3), channel mask toggles, blend mode, brush radius/strength/hardness, Only selected and Paint back faces toggles, Fill Selected/Fill All buttons, Paint mode toggle; `GoBuildVertexPaintBrush` stroke controller: click-drag to paint vertices within brush radius, Alt+S=resize, Alt+D=strength, Shift+A=cycle blend, Alt+Click=eyedropper, undo/redo per stroke; brush cursor overlay with radius circle and info label; Isolate View: shader overlay visualises R/G/B/A channels with greyscale toggle, bakes the custom channel as the shown colours (`GoBuildMeshInstance.shown_channel`) and leaves the mesh alone; `vertices_in_brush` (falloff, selection limit), `paint_vertices` (one stroke changes a vertex by at most the strength) and `selected_vertices` static helpers for testable brush logic; `begin_preview`/`bake_preview`/`end_preview` for performant in-stroke updates; auto-transparency when vertex alpha < 1.0; vertex_colors and custom channels preserved through all mesh operations; `GoBuildMesh.has_alpha_below_one()` extracted as reusable query; `GoBuildMeshInstance.bake_silently()` for signal-safe bakes |
| Normal visualiser overlay | ✅ Complete | Face normals as cyan lines from face centroids; vertex normals as lavender lines from vertices (area-weighted average of adjacent face normals); toggled via "Normals" / "Vtx N" checkboxes in General drawer or N key shortcut; `_draw_face_normals` and `_draw_vertex_normals` in `GoBuildGizmo._redraw()` |

---

## Stage 6 — Boolean & Advanced Operations

| Feature | Status | Notes |
|---|---|---|
| Boolean Union | ✅ Complete | See Union / Subtract / Intersect above |
| Boolean Subtract | ✅ Complete | See Union / Subtract / Intersect above |
| Boolean Intersect | ✅ Complete | See Union / Subtract / Intersect above |
| Mirror tool | 📋 Planned | X/Y/Z axis |
| Array / duplicate along path | 📋 Planned | |
| Surface snap | 📋 Planned | Snap to other mesh surfaces |
| Mesh split / separate | 📋 Planned | Extract selected faces into a new GoBuildMeshInstance; original loses those faces; full undo/redo |
| Mesh cut / seam split | 📋 Planned | Split mesh at seam edges so disconnected geometry becomes separate objects |

---

## Stage 7 — Export & Integration

| Feature | Status | Notes |
|---|---|---|
| OBJ export | 📋 Planned | |
| GLB export | 🔧 In Progress | Binary GLTF 2.0 via Godot GLTFDocument; inspector button on GoBuildMeshInstance |
| GLB export (collision) | ✅ Complete | glTF has no collision primitive, so `GlbExporter.collision_name_suffix` appends Godot's scene-importer hint to the mesh node name on export (`-col` concave / `-convcol` convex); re-importing the GLB rebuilds `StaticBody3D` + shape. `include_collision: bool = true` parameter opts out. Physics and editor-only children are detached during export via `GoBuildMeshInstance.get_non_exportable_children()` so the collision debug overlay is never written as geometry; 14 unit tests |
| Collision generation | ✅ Complete | On by default (`use_collision`); creates child StaticBody3D + CollisionShape3D; concave (default) or convex; stays in sync on bake; not drawn in the editor, where it would flicker on the mesh; proxy collision properties (layer, mask, disable mode, ray pickable) on GoBuildMeshInstance; hidden when use_collision=false; Inspector groups: Collision, Auto UV |
| LOD generation | 📋 Planned | Simplified meshes at configurable ratios |
| Batch export | 📋 Planned | All GoBuild meshes in scene |

---

## Stage 8 — Polish & UX

| Feature | Status | Notes |
|---|---|---|
| Keyboard shortcut map | 📋 Planned | Configurable; Blender-compatible defaults |
| Cheatsheet popup | ✅ Complete | `GoBuildCheatsheetPopup`; "Help" button in panel header; balanced 2-column layout; Escape to dismiss |
| Contextual tooltips | 📋 Planned | Status bar hints |
| Right-click context menu | ✅ Complete | Quick-actions for selection; per-mode items; Add Shape submenu |
| Bug report recorder / replay system | 📋 Planned | `GoBuildReplayLogger` records operations (type, parameters, mesh snapshot hash) to JSON; `GoBuildReplayPlayer` replays them for bug reports; design needed before implementation |
| Preferences panel | 📋 Planned | Snap, display, shortcut overrides |
| In-editor documentation panel | 📋 Planned | Links to online docs |
| Theme support | 📋 Planned | Respects dark/light editor theme |
| Sphere / Circle brush select | 📋 Planned | Viewport brush tool; drag circle to paint-select vertices/edges/faces; low priority (grow/loop/ring cover most needs) |

---

## Infrastructure & Tooling

| Feature | Status | Notes |
|---|---|---|
| Semantic versioning + CHANGELOG | ✅ Complete | `CHANGELOG.md` per Keep a Changelog; version in `plugin.cfg` |
| GitHub Actions CI | ✅ Complete | `ci.yml` — GdUnit4 headless on push/PR |
| GitHub Actions release workflow | ✅ Complete | `release.yml` — tag `vX.Y.Z` → draft GitHub Release |
| Code deduplication pass 1 | ✅ Complete | `_compact_vertices` extracted to `GoBuildMesh.compact_vertices()` (was duplicated in weld, delete, bevel, rip operations); `compute_ring_normal` added to `GoBuildMesh` (was duplicated in `MergeFacesOperation`); both return remap dict for callers that need it |
| Code deduplication pass 2 | ✅ Complete | `UVProjectionUtils` (project_to_dominant_axis, correct_seam) extracted from planar/box/cylindrical/spherical projections; `UvTopology.build_islands` shared by uv_island_select, uv_pack_islands and uv_stitch_islands; `GoBuildConstants` centralises gizmo/picking constants; `SelectionManager` O(1) Dictionary membership; `GoBuildMesh.finalize()` convenience wrapper; `Triangulate` utility with `fan()` and `ear_clip()` extracted from bake pipeline and polygon generator |
| Code deduplication pass 3 | ✅ Complete | `GoBuildMesh.has_alpha_below_one()` extracted from `GoBuildMeshInstance._any_alpha_below_one`; `GoBuildMeshInstance.bake_silently()` replaces disconnect-bake-reconnect pattern |
| Godot Asset Library listing | 📋 Planned | Submitted at v1.0 |
| Documentation site | 📋 Planned | GitHub Pages or similar |
| Mesh import (ArrayMesh → GoBuildMesh) | ✅ Complete | `MeshImport.from_array_mesh`: reads vertex positions, UVs, UV2s, vertex colours from each surface; per-triangle faces; material slots; `reverse_winding` for ordinary (CW) Godot meshes; imported UVs marked Custom so Auto UV keeps them; indexed and non-indexed meshes; edges rebuilt on import |

---

## Post-v1.0 / Future

| Feature | Status | Notes |
|---|---|---|
| PolyBrush-style sculpting | ✅ Complete | See "Displacement (sculpting)" above |
| Shape draw tool | ✅ Complete | Moved to Stage 1 — see "Interactive shape draw" above |
| Parametric (re-editable) shapes | 📋 Planned | Post-v1.0 |
| SpriteMesh (geometry from sprite outline) | 📋 Planned | Post-v1.0 |


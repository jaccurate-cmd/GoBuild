# GoBuild — Architecture

> **Who this is for:** contributors and anyone curious about how the plugin is structured internally.
> For *using* GoBuild, see [GUIDE.md](../GUIDE.md).

---

## Layer map

| Layer | Path | Description |
|---|---|---|
| Plugin entry point | `addons/go_build/plugin.gd` | `EditorPlugin` root. Registers toolbar, panel dock, gizmo plugin; owns all viewport input routing. |
| Core / UI | `addons/go_build/core/` | Editor panel, gizmo plugin & gizmo instances, picking logic, selection manager, mesh instance node. |
| Mesh data model | `addons/go_build/mesh/` | `GoBuildMesh` resource, face/edge types, shape generators, modelling operations. |
| UV algorithms | `addons/go_build/uv/` | Planar, box, cylindrical and spherical projection; per-face texture axes with align, fit and wrap (`texture_axes.gd`); keeping textures on moved faces (`texture_lock.gd`); parts of texture sheets (`hotspot_mapping.gd`); laying connected faces flat (`face_flattener.gd`); island tools. |
| Export writers | `addons/go_build/export/` | OBJ, GLB, collision builder, LOD generator *(Stage 7, not yet implemented)*. |
| Tests | `tests/` | GdUnit4 suites mirroring the addon structure. |

---

## Key scripts

### `plugin.gd` — EditorPlugin entry point

Owns:
- Viewport input routing (`_forward_3d_gui_input`)
- Box-select tracking state
- Handle-drag lifecycle (begin / update / commit / cancel)
- Hover highlight tracking
- `EditorUndoRedoManager` integration

### `core/go_build_shortcuts.gd` — keyboard shortcuts

- `GoBuildShortcuts` decides which key does what. `plugin.gd` passes it the keys: from `_input`
  to `handle_global`, ahead of the editor's own shortcuts, and from `_forward_3d_gui_input` to
  `handle_in_view`
- `panel_takes_keys` tells whether keys are meant for GoBuild, by what has the keyboard focus
- The keys of vertex painting, and those of a tool in use, stay with these

### `core/go_build_gizmo_plugin.gd` — GizmoPlugin

Owns:
- Shared materials for all gizmo elements
- The mesh and the two materials of each transform handle, by handle ID (built once in `setup()`)
- Gizmo-redraw throttling

### `core/go_build_handles.gd` — transform handles

- `GoBuildHandles` has their shapes, `scale_at` for the size of a unit in a view, and `find` for
  the one under the mouse. What is drawn and what can be clicked come from the same numbers
- Handles are drawn with `BaseMaterial3D.fixed_size`, so they need no redraw to keep their size.
  `factor` and `depth_at` follow what its shader does

### `core/go_build_pivot.gd` — where to rotate and scale around

- `SelectionManager.pivot` holds the pivot in mesh space, or `Vector3.INF` for the middle.
  Every change of what is selected resets it
- `GoBuildPivot` puts it in set places, and handles the mouse while the pivot tool is on
- `GoBuildTransformHelpers.selection_center` returns the pivot or the middle. The gizmo, the
  hit tests of its handles and the drags all use that point

### `core/go_build_nudge.gd` — arrow keys

- `GoBuildNudge.view_axes` tells which axes are right and up in the view; `move` and `rotate`
  change the selection, or the node in Object mode, as one undo step each
- `GoBuildShortcuts` claims the arrows only while a 3D view has the focus

### `core/go_build_align.gd` and `core/go_build_drop.gd` — lining up and dropping

- Both work out where vertices go and hand that to `GoBuildTransformHelpers.place_selection`,
  which makes the undo step
- `GoBuildDrop.fall_of` compares two `Shape`s, triangles in the world: corners on faces both
  ways, and edges across edges. It needs `TriangleMesh.intersect_ray` (Godot 4.5)

### `core/go_build_measures.gd` — lengths in the 3D view

- `GoBuildMeasures.find` tells which lines get a length: the selected edges, and one
  side of the mesh's box per axis. `draw` puts them on the overlay of any of the four views
- `plugin.gd` compares `view_state` each frame, to draw again when the camera or node moves.
  The gizmo is redrawn too, for large meshes only once the view rests

### `core/go_build_vertex_snap.gd` — vertex under the mouse

- `GoBuildVertexSnap.find` looks through all given meshes. Used by `GoBuildDragController`
  while `Alt` is held, with the meshes in `GoBuildDragOperation.snap_meshes`, and by `GoBuildPivot`

### `core/go_build_gizmo.gd` — per-node gizmo

Owns:
- `_redraw()`: draws vertex cubes, edge lines/ribbons, face overlays, transform handles.
  Cubes and ribbons are laid out in world space, each sized for its own distance
- Open-edge styling: edges with one adjacent face are pink, or yellow where they lie on
  another one (`GoBuildMesh.find_unjoined_edges`), drawn a little into their own face. Gated by
  `_should_style_open_edges` on an actual edge or face selection. Selection wins over the
  colours; `plugin.gd` draws the legend from `shows_open_edges` and `shows_unjoined_edges`
- `_add_ribbon_mesh(verts, mat)`: the single batching point for every ribbon pass, so
  each material costs exactly one `add_mesh` call per redraw
- Reads `GoBuildGizmoPlugin.transform_mode` and `_hovered_handle_id` via `Object.get()`

### `core/picking_helper.gd` — element picking

Static utilities:
- `find_nearest_vertex / find_nearest_edge / find_nearest_face` — single-click pick
- `find_vertices/edges/faces_in_area` — box and lasso select pick
- `ray_triangle_intersect` (Möller–Trumbore), `point_to_segment_dist`

### `core/selection_manager.gd` — selection state

- Stores mode (Object / Vertex / Edge / Face) and selected index sets
- Emits `mode_changed` and `selection_changed` signals consumed by plugin.gd, panel, and gizmo

### `mesh/go_build_mesh.gd` — internal mesh model

Central data structure:

```
vertices:          Array[Vector3]
faces:             Array[GoBuildFace]   (vertex indices, UVs, material, smooth group)
edges:             Array[GoBuildEdge]   (derived; rebuilt via rebuild_edges)
topology:          GoBuildHalfEdgeGraph (derived; authoritative connectivity)
coincident_groups: Array[int]           (group map for shared-corner drag)
material_slots:    Array[Material]
```

#### Topology: `vertices` + `faces` author it, `topology` answers it

`vertices` and `GoBuildFace.vertex_indices` are the **serialised authoring form** —
they are what `@export` writes to `.tres`, and what operations mutate. Every
*adjacency* question is answered by `topology`, the half-edge graph rebuilt from
them on each `rebuild_edges()` call.

Reach for `topology` whenever the flat edge list cannot express the query:

| Question | Call |
|---|---|
| What face is across this edge? | `mesh.face_across_edge(fi, ei)` |
| Which half-edge runs a → b? | `mesh.half_edge_between(a, b)` (direction matters) |
| Walk this face's sides in order | `mesh.half_edges_of_face(fi)` |
| Fan around a vertex | `mesh.outgoing_half_edges(vi)` |
| Where are the holes? | `mesh.boundary_vertex_loops()` |
| Is this mesh sane? | `mesh.is_manifold()` / `mesh.is_closed()` |

> **Rebuild, don't mutate.** The graph is rebuilt wholesale, never patched
> incrementally. Operations change faces and vertices, then call `rebuild_edges()`.

> **Non-manifold input degrades, it does not abort.** An edge used by 3+ faces — or
> by two faces wound the same way — cannot be a half-edge pair. Those edges land in
> `non_manifold_edges()` and their surplus half-edges become boundaries, so a broken
> mesh stays editable instead of crashing the editor.

Key methods:
- `bake() → ArrayMesh` — triangulates all faces into a Godot mesh, with normals and tangents
- `compute_face_normal(face)` — Newell's method; always use this, never derive manually
- `rebuild_edges()` — rebuilds edges + coincident_groups from faces
- `take_snapshot() / restore_snapshot()` — deep copy for undo/redo
- `translate_vertices(indices, delta)` — move vertices; does not rebuild edges

### `mesh/operations/` — modelling operations

Each operation is a **static class** (`extends RefCounted`) with a single `apply(mesh, …)` entry point.
Operations mutate the mesh in-place and call `rebuild_edges()` when topology changes.
The panel or plugin wraps each call in `GoBuildMeshInstance.apply_operation()` to get undo/redo for free.

| File | Operation |
|---|---|
| `extrude_operation.gd` | Extrude face(s) along their normal |
| `edge_merge_operation.gd` | Weld whole-mesh topology; merge two edges; merge collinear edges |

### `mesh/generators/` — primitive shape generators

Each generator is a **static class** with a `generate(…) → GoBuildMesh` entry point.
All use `MeshGeneratorUtils.add_quad_grid` for planar quad grids.

---

## Language policy

**All plugin code is GDScript.** No C#, no GDExtension — this ensures the plugin works in every Godot 4 project regardless of whether the user has .NET installed. GDExtension is a last resort only if profiling proves a specific operation cannot meet the <16 ms target in GDScript.

---

## Coordinate system

| Axis | Direction | Godot constant |
|---|---|---|
| X | Right | `Vector3.RIGHT = (1, 0, 0)` |
| Y | Up | `Vector3.UP = (0, 1, 0)` |
| +Z | Toward viewer | `Vector3.BACK = (0, 0, 1)` |
| −Z | Camera-forward | `Vector3.FORWARD = (0, 0, -1)` |

> **Gotcha:** `Vector3.FORWARD` is **−Z**. `Vector3.BACK` is **+Z**.

---

## Face winding invariant

| Layer | Winding | Purpose |
|---|---|---|
| `face.vertex_indices` | CCW from outside | Correct Newell outward normal |
| `_build_surface` output | CW from outside | Front-facing in Godot 4 Vulkan |

All generators and operations **must** store CCW-from-outside winding. The reversal for the GPU happens once in `GoBuildMesh._build_surface()`.

---

## Undo/Redo pattern

```gdscript
# Preferred: use apply_operation for any mesh mutation.
node.apply_operation(
    "Extrude Face",
    func(): ExtrudeOperation.apply(node.go_build_mesh, selected_faces, distance),
    get_undo_redo(),
)
# apply_operation takes a before-snapshot, runs the operation, and registers
# add_do_method(_do_operation) / add_undo_method(restore_and_bake) automatically.
```

Duplicated nodes share one mesh until one of them is edited. `apply_operation()` gives the node its own mesh first. Code that changes a mesh in any other way, such as a live preview, must start with `begin_edit()` (or `own_mesh()`), and read `go_build_mesh` after that call.

---

## Self-preload rule

Godot scans scripts alphabetically. If script A uses class `B` as a type annotation but `B`'s script file hasn't been compiled yet, the class name resolves to `null` and the script is cached with an error.

**Rule:** every script that uses another GoBuild class name at **compile time** (typed vars, parameters, return types) must `preload` that script explicitly at the top of the file, in dependency order.

Runtime-only uses (`is`, `as` casts) do **not** require preloads.

---

## Testing

Framework: **GdUnit4** (install from AssetLib).

Tests mirror the source path under `tests/`:

```
tests/
  mesh/
    go_build_mesh_test.gd
    shape_generator_test.gd
    operations/
      extrude_test.gd
  core/
    selection_manager_test.gd
    picking_helper_test.gd
    ...
  export/
    obj_export_test.gd
  uv/
    planar_projection_test.gd
```

Run locally: open the GdUnit4 panel in Godot → **Run all tests**.
Run in CI: `MikeSchulze/gdUnit4-action` on every push/PR via `.github/workflows/ci.yml`.


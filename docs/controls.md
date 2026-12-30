# GoBuild — Control Scheme

Design reference for every keyboard shortcut, mouse modifier, and UX interaction in GoBuild.
This document covers **implemented** controls and **planned** controls so the full scheme can be
evaluated as a whole before implementation.

Status legend: ✅ Implemented · 📋 Planned

---

## Design Philosophy

| Principle | Decision |
|---|---|
| **Modifier + drag = operation** | The primary way to trigger mesh operations is to hold a modifier and drag in the viewport. No need to click a panel button first. |
| **QWER = gizmo tool** | Matches Godot's own 3D editor and Unity/ProBuilder muscle-memory. |
| **1234 = edit mode** | Consistent, fast mode switching without leaving the home row. |
| **Blender-inspired operation keys** | Where a Blender shortcut doesn't conflict with QWER/1234, prefer it. |
| **Panel buttons = discoverability** | Panel operations are always available for users who haven't memorised shortcuts. |
| **Right-click = context menu** | Common operations surfaced at the cursor without hunting for panel buttons. |
| **Modifier toolbar feedback** | The panel/overlay updates in real-time to show what the held modifier will do — teaching the shortcut while you use it. |

---

## Edit Mode Selection

Always available whenever a `GoBuildMeshInstance` is selected.

| Key | Mode | Status |
|---|---|---|
| `1` | Object mode | ✅ |
| `2` | Vertex mode | ✅ |
| `3` | Edge mode | ✅ |
| `4` | Face mode | ✅ |
| `Shift` + mode key | Also select what the selection touches | ✅ |
| `Alt` + mode key | From Face mode, select only the outline of the faces | ✅ |

---

## Gizmo / Transform Tool

Switches the active gizmo drawn on the selected mesh. These follow Godot's own editor convention.

| Key | Gizmo | Status |
|---|---|---|
| `W` | Translate (Move) | ✅ |
| `E` | Rotate | ✅ |
| `R` | Scale | ✅ |
| `T` | Pivot: the point that the selection is rotated and scaled around | ✅ |

> **Note:** `Q` is Godot's built-in "select" gizmo suppressor. GoBuild relies on this — we set
> the gizmo tool to SELECT to hide Godot's default Move/Rotate/Scale handles and draw our own.

---

## Selection

| Input | Effect | Status |
|---|---|---|
| Left-click (on element) | Select single element | ✅ |
| `Shift` + Left-click | Additive select | ✅ |
| `Ctrl` + Left-click | Toggle element in/out of selection | ✅ |
| `Shift` + Left-click (on another mesh) | Edit that mesh too; a plain click or `Escape` ends it | ✅ |
| `2`, `3` or `4` with several meshes selected | Edit all of them together. Most tools then change each mesh with a selection | ✅ |
| Left-drag (on the mesh) | Select what the cursor passes over; `Shift` adds, `Ctrl` deselects | ✅ |
| Left-drag (empty space), `Alt` + left-drag (anywhere) | Box / rubber-band select | ✅ |
| `Alt+Shift` / `Alt+Ctrl` + left-drag | Lasso: draw around elements to add them / deselect them | ✅ |
| `Ctrl+A` | Select all elements in current mode | ✅ |
| `Escape` | Deselect all | ✅ |
| `L` / `Shift+L` | Select loop / ring | ✅ |
| `Ctrl+G` (edge) | Select the ribs: edges that lead away from the selected ones | ✅ |
| `Shift+A` | Point the camera at the selection | ✅ |
| Double-click (face) | Select the connected faces in the same plane, or up to the angle and material set in the Selection drawer; `Shift` adds | ✅ |
| Double-click (edge) | Select the edges in a straight line; `Shift` adds | ✅ |
| `Ctrl` + double-click (edge) | Select the edge loop; `Shift` adds | ✅ |
| `Alt` + Left-click (edge) | Select the loop, again for the path from the last edge | ✅ |
| `Alt` + Left-click (face) | Select the path from the last face | ✅ |
| `Ctrl+Alt` + Left-click | Select the ring | ✅ |

---

## Drag Modifiers

Modifiers change what happens when you drag in the viewport. The gizmo tool (W/E/R) determines
the base operation; the modifier overlays a context-specific action on top.

Everything snaps while **Snap** in the toolbar is on, which it is by default. Hold `Ctrl` for the
opposite. `[` and `]` make the grid finer and coarser, from 1.6 cm to 4 m. The grid shows in blue where
you work, and hides while nothing snaps.

| Modifier + Drag | Translate (W) | Scale (R) | Rotate (E) |
|---|---|---|---|
| Plain drag on handle | Snapped move | Snapped scale | Snapped rotate |
| `Ctrl` + drag | Free move | Free scale | Free rotate |
| `Alt` + drag | Move to the vertex under the mouse, on any mesh | — | — |
| `Shift` + drag (Face mode) | **Extrude face** along normal | **Inset face** inward | — |
| `Shift` + drag (Edge mode) | **Extrude edge** → new quad | — | — |
| `Shift+Ctrl` + drag | Extrude / Inset without snap | — | — |

Status: plain drag/Ctrl/Alt on Translate = ✅; all Shift+drag variants = ✅.

> **Why Scale → Inset?** Inset shrinks a face inward to make room for a border — this maps naturally onto
> the Scale gesture. Holding `Shift` while scaling signals "operate on this face's boundary"
> rather than the whole selection's bounding box.

> **Shift+drag vs panel button:** Both trigger the same operation. The panel button uses
> the default distance/amount. Shift+drag lets you set it interactively by drag delta, shown
> live in the viewport status overlay.

---

## Keyboard Operation Shortcuts

For fast one-key access to common operations. These fire on the current selection without
needing to click a panel button.

| Key | Context | Action | Status |
|---|---|---|---|
| `Delete` or `X` | Any sub-element mode | Delete selected elements | ✅ |
| `F` | Edge mode | Bridge two lines or loops of open edges, or fill a single loop. Lines on two meshes make them one node; it asks first | ✅ |
| `Alt+B` | Edge mode | Bridge in steps along a curve. Drag curve, wheel steps, `Alt`+wheel twist | ✅ |
| `Alt+B` | Face mode | Bridge two groups of selected faces, with the same preview. Faces of two meshes make them one node; it asks first | ✅ |
| `Alt+M` | Edge mode | Merge two edges where the one selected last is | ✅ |
| `M` | Vertex mode | Merge the selected vertices into one. Those of several meshes make them one node; it asks first | ✅ |
| `M` | Edge mode | Merge the two selected edges, or every touching pair of more. Edges of two meshes make them one node; it asks first | ✅ |
| `I` | Edge mode | Snap the edge selected first onto the one selected second, without joining them; also between two meshes | ✅ |
| `Alt+L` | Edge mode | Extend or shorten two open edges until they meet in a corner, and join them | ✅ |
| `B` | Vertex / Edge mode | Bevel the selected corners or edges | ✅ |
| `K` | Any | Cut (knife) — click points to divide the faces between them. In the tool: `Enter` apply, `Space` apply and continue, `Backspace` / `Ctrl+Z` take back a point, `Esc` cancel, `Ctrl` no snap, `Shift` line up with the last point | ✅ |
| `Shift+X` | Any | Clip — slice the mesh, or only the faces selected in Face mode, along a drawn line. In the tool: `Shift+X` front / back / both as two meshes / both as one mesh, `C` cap, `Enter` apply, `Space` apply and continue, `Esc` cancel, `Ctrl` no snap | ✅ |
| `Shift+M` | Any | Mirror — mirror the mesh across a drawn line. In the tool: `Shift+X` new copy / join front / join back; other keys as in Clip | ✅ |
| `Enter` / `Esc` / `Space` | Any mode, during a Project Mesh preview | Apply / cancel / project again from the present view | ✅ |
| `Enter` / `Esc` / `X` | Object, during a boolean preview | Apply / cancel / swap the two meshes | ✅ |
| Drag a side handle | Object | Resize the mesh; `Ctrl` no snap, `Esc` / right-click cancel | ✅ |
| `[` / `]` | Any | Finer / coarser grid | ✅ |
| `D` / `Shift+D` | Face mode | Detach selected faces from the mesh / duplicate them in place | ✅ |
| `Ctrl+C` / `Ctrl+X` / `Ctrl+V` | Face mode | Copy / cut / paste faces, also into another mesh or scene | ✅ |
| Click, `Space`, `Backspace`, `Enter` | While drawing walls | Add a point, begin a new line, take back a point, build. Drag a point to move it, or the middle of a wall to bend it into a curve, `Shift`+wheel raises or lowers the next points, or a point that is held with the left button, `Ctrl+Z` undoes a step, `Ctrl` no snap, `Esc` cancel | ✅ |
| `G` | Edge mode | Slide selected edges along the faces beside them, and merge them with the edges at the end of the way; `Ctrl` snaps to tenths of the way | ✅ |
| `Y` | Edge mode | Bend selected edges into an arch. Drag height, wheel steps, `Alt`+wheel offset | ✅ |
| `Alt+X` | Face mode | Extrude the selected faces along a `Path3D` | ✅ |
| `Enter` / `Esc` | During a path extrude preview | Apply / cancel | ✅ |
| `G` | Face mode | Thicken a sheet of faces; drag sets the thickness | ✅ |
| `H` / `Shift+H` | Face mode | Hide the selected faces / all others | ✅ |
| `Alt+H` | Face mode | Unhide all | ✅ |
| `Alt+T` | Face mode | Place the selected faces on the hotspots of their textures; again for the next equally good ones | ✅ |
| `[` / `]`, `F`, `Delete`, `Ctrl+A`, `Esc` | Hotspot window | Snap grid, show the whole texture, delete the selected parts, select all, cancel or select none; `Ctrl` while dragging ignores the grid | ✅ |
| `Shift` + right-click | Any | Pick the material of the face under the cursor, on any mesh | ✅ |
| Drag, `Shift`+drag, `Ctrl`+drag | While **Sculpt** is on in the Displacement section | Sculpt displaced faces / smooth them / do the opposite of the brush. Hold `Alt+S` or `Alt+D` and move the mouse for the size or strength | ✅ |
| `Ctrl` + right-drag | Any | Paint the picked material onto faces, on any mesh | ✅ |
| Arrows | Any | Move by one grid step along the axis nearest to that direction in the view | ✅ |
| `Ctrl+R` | Any | Move the selection, or in Object mode the node, as far as the last move | ✅ |
| `Shift` + arrows | Face or Edge mode | Extrude by one grid step | ✅ |
| `Alt` + arrows | Any | Rotate by the Rot step around the pivot; in Object mode around the node's origin | ✅ |
| `Ctrl` + arrows | Vertex, Edge or Face mode | Line up the selection with its furthest vertex in that direction of the view | ✅ |
| `Ctrl` + `B` | Vertex, Edge or Face mode | Snap the selected vertices to the grid | ✅ |
| `Ctrl` + `I` | Vertex, Edge or Face mode | Invert the selection | ✅ |
| `Page Down` | Any | Drop the selected vertices, or in Object mode the node, onto what is below | ✅ |
| `Shift+Page Down` | Object mode | Turn the selected nodes so that their underside lies flat on what it faces | ✅ |
| `Space` + click, `Shift`+wheel | Pivot tool (`T`) | Put the pivot on a vertex or surface; go through the corners of the selection | ✅ |
| `Home` / `Ctrl+Home` / `Ctrl+End` | Any sub-element mode | Reset the pivot / center it / put it at the world origin | ✅ |
| `N` | Any | Show face normals | ✅ |
| `C` | Vertex / Edge mode | Connect vertices, or the middles of edges | ✅ |
| `I` | Vertex mode | Move the selected vertices of all meshes onto the last one selected | ✅ |
| `Backspace` | Vertex, Edge or Face mode | Dissolve | ✅ |
| `Shift+O` | Edge / Face mode | Collapse to a point | ✅ |
| `Shift+U` | Vertex, Edge or Face mode | Weld UVs | ✅ |
| `H` / `J` | Edge mode | Hard / soft edge | ✅ |
| `Shift+I` | Face mode | Inset | ✅ |
| `Alt+D` | Face mode | Slice quads into a grid | ✅ |
| `Shift+N` | Object / Face mode | Flip normals | ✅ |
| `Alt+N` | Object / Face mode | Separate loose parts / the selected faces into nodes | ✅ |
| `Ctrl+Shift+T` / `Ctrl+Shift+F` / `V` | Face mode | Align the texture to the grid / the face / the view | ✅ |
| `Alt+Q` / `Alt+S` | Face mode | Rotate the texture | ✅ |
| `Ctrl` + number pad `.` | Face mode | Fit the texture | ✅ |
| `Ctrl` + number pad `4` `6` `8` `2` `5` | Face mode | Shift the texture to the left, right, top, bottom, center | ✅ |
| `Shift+T` / `Shift+R` | Object / Face mode | Apply the picked material / open Pick & Replace | ✅ |
| `Shift+B` | Object | Draw the last shape again | ✅ |
| `Shift` + arrows, `Alt+Shift` + arrows | Object | Move / rotate a copy | ✅ |
| `Shift+L` / `Shift+I` | Object | Flip sideways / upside down, as seen in the view | ✅ |
| `Shift+O` | Object | Select the meshes built alike | ✅ |
| `M` | Object, several meshes | Merge them; it asks first | ✅ |
| `End` | Object | Center the origin | ✅ |
| `Alt+G` / `/` | Any | Snap / lengths on and off | ✅ |
| `F` / `G` | Clip and Mirror tools | Turn the plane around the line | ✅ |

> **Left to Godot:** `F` in Object mode (focus), `Ctrl+D` (duplicate the node), `Ctrl+L` (lock) and
> `Ctrl+1`–`4` (view layout) keep their meaning in the editor.

> **Why no `E` for extrude?** `E` is already claimed by the Rotate gizmo (QWER convention).
> Extrude is triggered by `Shift+drag` (interactive) or the panel button (default distance).
> If a numeric-input extrude workflow is added later (Blender-style: press `E`, type distance,
> Enter), a different key will be chosen to avoid conflicts.

---

## Modifier-Aware Toolbar

The GoBuildPanel and viewport status overlay update in real-time based on held modifier keys.
This teaches shortcuts while you work — you see what the modifier will do before you drag.

### Behaviour

| State | Panel label | Highlighted button | Overlay hint |
|---|---|---|---|
| No modifier, translate tool | "Move" | — | "Drag handle to move" |
| `Shift` held (face, translate) | **"Extrude"** | Extrude button | "Shift+drag to extrude face" |
| `Shift` held (edge, translate) | **"Extrude Edge"** | — | "Shift+drag to extrude edge" |
| `Shift` held (face, scale) | **"Inset"** | Inset button | "Shift+drag to inset face" |
| `Ctrl` held | "No Snap", or "Snap" if Snap is off | — | "Ctrl+drag: no snap" |
| `Alt` held | "Alt Vertex Snap" | — | "Alt: Vertex Snap" |

### Implementation notes

- `plugin.gd` tracks modifier state in `_forward_3d_gui_input` (key press/release events).
- Emits a `modifier_changed(modifier_flags)` signal.
- `GoBuildPanel` connects to this signal and updates the context label + button highlight state.
- A viewport overlay label (drawn in `_forward_3d_draw_over_viewport`) shows the hint text
  near the cursor.

---

## Right-Click Context Menu

Right-clicking on a selection opens a `PopupMenu` at the cursor with context-sensitive operations.

### Per-mode contents

| Mode | Menu items |
|---|---|
| **Object** | Select All, Deselect All, Reset Transform, Enter Edit Mode |
| **Vertex** | Merge, Connect, Snap to Last, Weld UVs, Bevel, Delete, Duplicate, Select Loop, Select All |
| **Edge** | Bevel, Loop Cut, Bridge, Bridge Steps, Slide, Arch, Extrude Edge, Rip, Dissolve, Merge Edges, Merge to Last, Snap First to Second, Snap to Corner, Merge Line, Hard/Soft Edge, Connect, Collapse, Weld UVs, Delete, Select Loop, Select Ring, Select Ribs, Select All |
| **Face** | Extrude, Inset, Bridge, Flip Normals, Delete, Subdivide, Slice, Collapse, To New Node, Auto UV (Planar), Assign Material, Select All |

### Implementation

```gdscript
# In plugin.gd _forward_3d_gui_input:
if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT \
        and event.pressed and _editing_node != null:
    _show_context_menu(event.position)
    return EditorPlugin.AFTER_GUI_INPUT_STOP

func _show_context_menu(at: Vector2) -> void:
    var popup := PopupMenu.new()
    EditorInterface.get_base_control().add_child(popup)
    # populate based on mode + selection...
    popup.popup(Rect2i(Vector2i(at), Vector2i.ZERO))
    popup.id_pressed.connect(_on_context_menu_item.bind(popup))
    popup.popup_hide.connect(popup.queue_free)
```

---

## Numeric Input for Operations (Future)

Blender lets you type a number after triggering an operation to set it precisely:
press `G`, type `2.5`, `Enter` → move 2.5 units. This is a Stage 8+ UX refinement.

For GoBuild, a simpler first version would be:
- After `Shift+drag` extrude, show a small input field in the viewport or status bar.
- The user can type an exact distance and press `Enter` to finalize.
- `Escape` reverts to the drag result.

This keeps keyboard+drag fast and still allows precision without a panel popup.

---

## Summary Table — Current Implementation State

| Category | Done | Planned |
|---|---|---|
| Mode switching (1/2/3/4) | ✅ 4/4 | — |
| Gizmo tools (W/E/R) | ✅ 3/3 | — |
| Selection | ✅ | — |
| Drag modifiers | ✅ | — |
| Operation keyboard shortcuts | ✅ | — |
| Modifier-aware toolbar | ✅ | — |
| Right-click context menu | ✅ | — |
| Numeric input for operations | — | Post-Stage 8 |


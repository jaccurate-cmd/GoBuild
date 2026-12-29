# GoBuild — How-To Guide

> Everything you need to start building geometry inside Godot with GoBuild.

---

## Table of Contents

1. [The big idea](#the-big-idea)
2. [Installation](#installation)
3. [The GoBuild Panel](#the-gobuild-panel)
4. [Creating a shape](#creating-a-shape)
5. [Edit modes](#edit-modes)
6. [Selecting elements](#selecting-elements)
7. [Moving selected elements](#moving-selected-elements)
8. [Rotating selected elements](#rotating-selected-elements)
9. [Undo and Redo](#undo-and-redo)
10. [Keyboard shortcuts](#keyboard-shortcuts)
11. [Shape reference](#shape-reference)

---

## The big idea

Think of your mesh like a solid block of clay.

- **Faces** are the flat surfaces on the outside.
- **Edges** are where two faces meet — the lines between them.
- **Vertices** are the corners where edges meet.

GoBuild lets you grab any of these pieces — one at a time, or many at once — and move or rotate them to reshape your geometry directly in the Godot editor.

---

## Installation

1. Copy the `addons/go_build/` folder into your project's `addons/` folder.
2. Open **Project → Project Settings → Plugins**.
3. Find **GoBuild** and set it to **Enabled**.
4. A **GoBuild** panel appears in the bottom-left dock.

---

## The GoBuild Panel

The GoBuild panel lives in your dock (usually bottom-left). At the top are the mode buttons and the status. The sections below change with the mode:

| Mode | Sections |
|---|---|
| **Object** | **Create Shape** and **Object** |
| **Vertex**, **Edge** | The one for that mode, and **Selection** |
| **Face** | **Face**, **Face Texture** and **Selection** |
| **Object** and **Face** | **Face UV**, **Surface**, **Materials** and **Pick & Replace Material** |
| Always | **General** and **Project Mesh** |

Click the title of a section to open or close it. It stays that way when you switch modes.

If the panel says *"No mesh selected."*, you haven't clicked a GoBuildMeshInstance in the scene tree yet.

---

## Creating a shape

1. Make sure you have a scene open (File → New Scene, or an existing one).
2. In the GoBuild panel, find the **Create Shape** section.
3. Click any shape button — **Cube**, **Plane**, **Sphere**, etc.
4. A new `GoBuildMeshInstance` node appears at the origin of your scene, already selected.

That's it. You now have a mesh you can edit.

> **Tip:** Every shape creation is undoable with **Ctrl+Z**.

---

## Edit modes

GoBuild has four modes. You switch between them using the buttons in the panel or the keyboard shortcuts **1 / 2 / 3 / 4**.

| Key | Mode | What you can select |
|---|---|---|
| **1** | Object | The mesh as a whole (Godot handles this — gizmos are hidden). |
| **2** | Vertex | Individual corner points. |
| **3** | Edge | Lines between corners. |
| **4** | Face | Flat surfaces. |

**How to use them:**

1. Click your `GoBuildMeshInstance` in the scene tree to select it.
2. Press **2**, **3**, or **4** to enter a sub-element mode.
3. The 3D viewport now shows coloured dots (vertices), lines (edges), or teal dots at face centres — these are the elements you can interact with.
4. Press **1** to go back to Object mode and hand control back to Godot's normal transform gizmo.

**Switching modes keeps your selection.** Selected faces become their edges or corners, and edges become their two ends. The other way round, an edge is selected if both its ends were, and a face if all its corners or edges were. So a single corner selects no face; **Ctrl + Z** brings it back. Object mode selects no elements, but your selection returns when you leave it, unless the mesh got other faces in the meantime.

Hold **Shift** with the mode key to select everything that the selection touches instead, such as all faces around a corner. In Face mode, hold **Alt** to select only the outline of the faces.

> **Tip:** If you press 2/3/4 but nothing appears in the viewport, make sure you actually have a `GoBuildMeshInstance` selected in the scene tree first.

> **Linux / NumLock tip:** If your 1–4 keys are also triggering Godot camera views (ortho front/top etc.), your system may be reporting regular number keys as numpad events. The fix is to rebind the mode shortcuts to keys that don't conflict — see the **Rebinding mode keys** section below.

---

## Selecting elements

Once you're in Vertex, Edge, or Face mode, click anything in the 3D viewport to select it. Selected elements turn **orange**. This also works through the coloured handles, as long as you click them without dragging.

| Action | How to do it |
|---|---|
| **Select one** | Left-click on a vertex / edge / face. |
| **Add to selection** | Hold **Shift** and left-click. |
| **Toggle in/out** | Hold **Ctrl** and left-click. |
| **Select a flat area** | **Double-click** a face. Add **Shift** to keep what is selected. In the **Selection** drawer, set an angle to go on around curves, or stop where the material changes. |
| **Select edges in a line** | **Double-click** an edge. |
| **Select an edge loop** | **Ctrl + double-click** an edge. On a box, it selects the outline of the face you click on. Add **Shift** to either to keep what is selected. |
| **Select everything** | **Ctrl + A**. |
| **Invert the selection** | **Ctrl + I** selects everything that is not selected. |
| **Clear selection** | **Esc**, or left-click on empty space (no modifier). |
| **Loop**, **ring** | **L**, **Shift + L**. In Edge mode, **Ctrl + G** selects the edges that lead away from the selected ones. |
| **Look at the selection** | **Shift + A** points the camera at it. |
| **Drag select** | Left-click on the mesh and **drag** over elements. Everything the cursor passes over is selected. |
| **Drag select additive** | Hold **Shift** while dragging. |
| **Drag deselect** | Hold **Ctrl** while dragging. If you start on an element that is not selected, it selects instead. |
| **Box select** | Left-click **beside the mesh** and drag to draw a selection rectangle. Hold **Alt** to draw it from anywhere. |
| **Box select additive** | Hold **Shift** while dragging. |
| **Box select toggle** | Hold **Ctrl** while dragging. |
| **Lasso select** | Hold **Alt + Shift** and drag a line around elements to add them to the selection. |
| **Lasso deselect** | Hold **Alt + Ctrl** and drag a line around elements to deselect them. |

**Box select in detail:**

1. Hold the left mouse button beside the mesh, or hold **Alt**, and drag — a blue rectangle appears.
2. Keep dragging until it covers the elements you want.
3. Release — everything inside the rectangle is selected.

> **Edges:** an edge is included if either of its two endpoints falls inside the box or lasso.
> **Faces:** a face is included if the box or lasso covers any part of it. With X-ray off, that part has to be visible.
> **X-ray off:** what is hidden behind this mesh or other GoBuild meshes is left out.
> **Only what is fully inside** (**Selection** drawer): edges and faces need all their corners inside the box or lasso.
> **Select back-faces off** (**Selection** drawer): clicks, boxes and lassos skip faces that point away from you, and vertices and edges that only belong to such faces. Turn it off to work inside a room through its walls. It works with X-ray on or off.
>
> The **Selection** drawer also has **Tint selected faces**. Turn it off to see the texture of selected faces while you line it up. All its options are remembered for the project.

---

## Moving selected elements

When at least one element is selected, three **coloured arrow handles** appear at the selection's centre:

| Handle colour | Axis |
|---|---|
| 🔴 Red arrow | X (left / right) |
| 🟢 Green arrow | Y (up / down) |
| 🔵 Blue arrow | Z (forward / back) |

**To move:**

1. Select one or more vertices, edges, or faces.
2. Click and drag the **tip** of the arrow for the axis you want.
3. Move your mouse — the selected elements follow along that axis.
4. Release to confirm. The mesh is updated and the action is added to the undo history.
5. Press **Ctrl+Z** to undo if needed.

**To snap to a vertex**, hold **Alt** while you drag, and move the mouse over a vertex of any GoBuild mesh. Vertices behind faces do not count. The handle goes to it, or level with it if you drag an arrow. To line up a corner of what you move, first put the pivot on that corner (see below).

> The move is always constrained to a single axis. To move freely on all axes, you currently need to drag each axis separately.

---

### Bevelling corners and edges

In **Vertex** mode, select one or more corners and press **B**, or **Bevel** in the **Vertex** drawer. Move the mouse to set how far to cut along each edge, then click. Right-click cancels. Each corner is replaced by a flat face, and the new vertices stay selected.

The cut stops where it meets the next corner, or the cut of a neighbouring corner. At that point the vertices are joined.

In **Edge** mode, **B** bevels the selected edges. In the preview, the mouse wheel changes the number of steps, and **Alt + wheel** how round they are. The edges of the new faces stay selected.

The **Edge** drawer has the same two settings, and two more to choose before you start:

- **Soft bevel** shades the new faces as one smooth surface, with a crease around them.
- **Width across** measures the width from one side of the bevel to the other. Otherwise it is how far each face moves back. The difference shows where edges with different angles are bevelled together.

---

### Merging vertices

In **Vertex** mode, **Merge** (**M**) turns the selected vertices into one, in the middle between them.

**Weld** merges only vertices that are close to each other. Set how close with **Weld distance** in the **Vertex** drawer; at 0 they have to be in the same place. It works on the selected vertices, or on the whole mesh if none are selected. If the distance is larger than small details, those details collapse, so select only what you want to join.

---

### Repeating a move

Press **Ctrl + R** to move the selection once more, as far and in the same direction as the last move. You can select something else first, also in another mesh. For evenly spaced copies, press **Shift + D** in Face mode, move the copy, and then press **Shift + D** and **Ctrl + R** as often as you like. In Object mode it works the same with **Ctrl + D**, for whole nodes.

After an extrusion by dragging, it moves the new faces further and does not extrude again.

### Moving with the arrow keys

Click in the 3D view, then press an arrow key to move the selection by one grid step. It goes along the axis closest to that direction in your view. Hold **Shift** to extrude faces or edges by one step instead, or **Alt** to rotate by the **Rot** step in the toolbar. In Object mode the arrows move and rotate the whole mesh, and with **Shift** held as well, a copy of it.

### Cutting faces with the knife

Press **K**, or **Cut** in the **Edge** drawer, and click points on the mesh. Start on an edge or a corner. Between two points the cut goes in a straight line across every face on the way. Points can also lie inside a face, so the cut can turn there.

- Points go onto corners and edges near the mouse, and snap to the grid. Hold **Ctrl** for no snap.
- Hold **Shift** to line the next point up with the last one: along the world axes, or square to the edge or the line that the last point is on. The cut then also goes straight around corners, such as level around a building.
- Press **Enter** to apply the cut, or **Space** to apply it and start another.
- Press **Backspace** or **Ctrl+Z** to take back a point, and **Esc** to cancel.
- The line turns red where the cut cannot go, such as around to the back of the mesh.
- A cut inside a face has to end on an edge. Points after the last edge are left out.

### Cutting straight through the mesh

Press **Shift+X**, or **Clip** in the **General** drawer, and drag a line over the mesh. **Shift+X** then switches between keeping the front, the back, both as two meshes, or both as one mesh. The last one only cuts the faces along the line and leaves the mesh whole. With faces selected in Face mode, only those are cut or removed, and they stay selected; the other faces are left as they are. The tool remembers your choice until you close the editor.

With a line drawn, **F** and **G** turn the plane around the line by a quarter. This also works in the Mirror tool.

### Dividing and joining

- **Connect** (**C**) in Vertex mode joins the selected corners of a face with a new edge. In Edge mode it joins the middles of the selected edges. A new edge that would run outside its face is left out.
- **Slice** (**Alt + D**) in Face mode divides four-sided faces into a grid. Set the number of pieces both ways in the **Face** drawer.
- **Collapse** (**Shift + O**) shrinks edges or faces to a point. Connected ones share the point.
- **Snap to Last** (**I**) in Vertex mode moves the selected vertices onto the one you selected last. Press **M** after it to join them.

### Bridging openings

In **Edge** mode, select the open edges around two openings and press **Alt+B**, or **Bridge Steps** in the **Edge** drawer, to connect them with a tunnel. Drag to bend it, use the wheel for the number of steps and **Alt**+wheel to twist it, then click. Lines of open edges, such as the edges of a floor and a wall, work too. **F** connects them without a curve, and closes a single opening with a face.

### Insetting faces

In **Face** mode, select faces and press **Shift + I**, or **Inset** in the **Face** drawer, or hold **Shift** and drag a handle of the Scale gizmo, to put a border around them, such as the frame of a window. The border has the same width all around, in metres. Faces that share an edge get one border together, also around a corner. The texture stays where it is.

- **Inset rings** in the drawer, or the wheel while you set the width with the button, divides the border into more rings.
- **Separate borders** in the drawer gives every selected face its own border, such as for a row of panels or windows. Turn it on before you start.
- The width snaps to the grid. Hold **Ctrl** for any width.
- The border stops growing where corners would meet. On faces divided into small ones that is after one of those, so dissolve them first for a wide border.

### Sliding edges

In **Edge** mode, select edges that form a line or a loop and press **G**, or **Slide** in the **Edge** drawer. Move the mouse and the edges slide along the faces beside them, such as a loop cut along a wall. Slide them all the way and they merge with the edges there, which is a quick way to remove a loop cut. The texture stays where it is.

- Hold **Ctrl** to snap to tenths of the way, or **Shift** to go slower.
- Click to accept, or press **Esc** or right-click to cancel.
- Edges can go as far as the next edge. There they lie on top of each other and move together from then on; stop a little earlier to keep them apart.
- At most two of the selected edges may meet in one place.

### Keeping textures on faces

When you move a face, it normally slides through its texture, and when you scale it, the texture keeps its size. To change that, use the switches in the **Face Texture** drawer. They are remembered for the project.

- **Lock moving**: faces take their textures along when you move, rotate or extrude them with the handles or the arrow keys.
- **Lock scaling**: textures grow and shrink with the faces you scale.

This works for faces that move with all their corners. Faces that only move in part, such as the walls below a roof that you raise, keep the size of their texture instead of stretching it. A locked face no longer follows **Auto UV**; use **To Grid** or **To Face** to lay its texture out anew. Inset, **Line Up**, **Snap to Grid**, **Drop to Surface** and resizing a whole mesh do not use the lock.

### Aligning textures

The **Face Texture** drawer aligns the texture to the grid (**Ctrl + Shift + T**), the face (**Ctrl + Shift + F**) or the view (**V**), rotates it (**Alt + Q**, **Alt + S**), and fits it to the face (**Ctrl + number pad .**). To shift it to the left, right, top, bottom or center of the face, hold **Ctrl** and press **4**, **6**, **8**, **2** or **5** on the number pad. If a texture jumps between faces, **Weld UVs** (**Shift + U**) closes the seams at the selection.

### Texturing with hotspots

A hotspot material has one texture with many parts on it, such as planks, panels and trims. Mark the parts once, and GoBuild picks a fitting one for each face.

1. Give some faces the material, and select one of them in **Face** mode.
2. In the **Face Texture** drawer, press **Edit Parts…**. A window opens with the texture.
3. Set **Sheet size** to the size in metres that the whole texture should have in the world.
4. Drag on the texture to draw a part. Drag a part to move it, or its edges to resize it. For evenly divided textures, set the columns and rows and press **Fill From Grid**, which replaces all parts.
5. Select faces and press **Alt + T**, or **Apply Hotspot** in the drawer. Press it again to go through other parts that fit equally well.

- In the window, edges snap to a grid. Press **[** and **]** to change it, or hold **Ctrl** to ignore it. **Shift**-click selects several parts, **Delete** removes them, and **F** shows the whole texture. **Ctrl + Z** works as usual.
- Tick **Can rotate** for parts that may be turned a quarter. A part with **Can tile** that spans the whole sheet repeats along the face while **Tile** is ticked in the drawer.
- With **Connect faces** ticked, selected faces that are smoothly joined, or lie in one plane, share one part, so the texture runs on across a pipe or a curved wall. Faces join smoothly after **Auto Smooth**; a hard edge separates them. Shapes that cannot be laid flat, such as a ball, are split into their flat areas; a bent pipe can still share one part while **Fill corners** is ticked.
- **Fill corners** bends the texture on uneven four-sided faces, and along curved rows of them, so it fills their corners.
- The texture stays attached to the corners, so it stretches when you resize a face. Press **Alt + T** again afterwards.
- The layout belongs to the material and is saved with the scene. To use it for other materials too, save it as a file and choose it in the box beside **Hotspots**. Materials inside imported models have to be saved as their own file first.

### Painting vertex colours

Colours are painted onto vertices and blend across the faces between them, so a mesh needs enough vertices for fine detail.

1. To paint only a part of the mesh, select vertices, edges or faces first, and tick **Only selected** in the **Vertex Paint** panel. With nothing selected, the brush paints the whole mesh.
2. Press **Paint**, choose a colour, and drag over the mesh with the left mouse button.

- **Strength** is how far one stroke goes towards the colour, however often it passes over the same place. Paint again to go further.
- **Hardness** is how much of the brush paints at full strength, shown by the inner circle. From there it fades out to the edge.
- The brush leaves out faces turned 90° or more away from the one under the cursor, so it does not reach the other side of a thin wall, nor the floor beside it. Tick **Paint back faces** to paint everything within the brush.
- **Alt + S** and **Alt + D** with the mouse change the size and strength. **Alt**-click picks up a colour.
- Faces that share corners share their colours too, so painting a selected face also tints the edges of the faces joined to it.

### Snapping edges together

In **Edge** mode, click the edge that should move, **Shift + click** the edge it should go to, and press **I**, or **Snap** in the **Edge** drawer. The first edge moves exactly onto the second one, which stays where it is. Both stay selected, so **M** joins them right away. Edges with a face between them cannot be snapped, as that face would collapse.

### Closing a corner between two walls

In **Edge** mode, select the open edge at the end of each wall and press **Alt + L**, or **Snap to Corner** in the **Edge** drawer. Both walls are extended, or shortened if they cross, along their own direction until they meet, and are joined there. Walls that run parallel meet halfway. For walls with a thickness, whose end faces are deleted, do the outer pair of edges first and then the inner pair.

### Copying faces

In **Face** mode, **Ctrl + C** copies the selected faces, **Ctrl + X** cuts them out, and **Ctrl + V** adds them to the mesh you are editing. The buttons are in the **Face** drawer. To paste into another mesh, also in another scene, select it and stay in or switch to **Face** mode.

Pasted faces are selected and not joined to anything, so you can move them right away. They go where they were in the mesh they came from, seen from its origin: a window copied from one wall lands in the same spot of the other wall. They keep their materials, textures and size.

In the other modes, these keys copy whole nodes, as usual in Godot. For a copy in the same mesh, **Shift + D** does it in one step.

### Lining things up

These work on the selected vertices, edges or faces. The buttons are in the **General** drawer.

- **Snap to grid** (**Ctrl + B**) moves each selected vertex to the nearest corner of the grid, using the grid size in the toolbar. Vertices closer together than one grid step can end up in the same place.
- **Line up** (**Ctrl + arrow** in the 3D view) flattens the selection against its furthest vertex in that direction, for example to make an uneven edge straight.
- **Drop** (**Page Down**) drops each selected vertex straight down onto what is below it. Use it to fit the bottom of a wall to uneven ground. Vertices with nothing below them stay where they are.

In **Object mode**, **Page Down** drops the whole mesh with its children until it lies on something. If it is partly sunk into the ground, it is raised. This also works with several meshes selected, and there is a **Drop to Surface** button in the **Object** drawer.

Dropping goes by what you see, not by collision, and works on meshes, CSG shapes and Terrain3D. It needs Godot 4.5 or later.

### Working with whole meshes

In **Object mode**, with one or several meshes selected, the **Object** drawer has:

- **Flip ↔** (**Shift + L**) and **Flip ↕** (**Shift + I**), which mirror them in place as you see them.
- **Make Copies**, a row of copies, each moved and turned a bit further. Nodes below the meshes are not copied.
- **Select Alike** (**Shift + O**), which finds all meshes built the same way, such as copies, also if they were bent.
- **Merge** (**M**), **Separate** (**Alt + N**), **Center Origin** (**End**), **Bake Rotation**, **Bake Scale** and **Flip Normals** (**Shift + N**).

To split selected faces off into a node of their own, use **To New Node** (**Alt + N**) in Face mode. **Shift + B** draws the shape you drew last once more.

### Project Mesh

Use this to lay a mesh over something, such as a road over hills or a patch of moss over rocks. Give the mesh enough vertices first, for example with **Subdivide**, because only vertices move.

1. Select vertices, edges or faces, or in **Object mode** one or more whole meshes.
2. Open the **Project Mesh** drawer and press **Project**. Each vertex moves onto the first surface it meets. You see the result before anything changes.
3. Change the options until it looks right, then press **Enter** to apply or **Esc** to cancel.

| Option | What it does |
|---|---|
| **Direction** | **View**: the way you look; turn the view and press **Space** to project again. **Surface normal**: inwards, against the direction the faces point in. **World down** or **Object down**. |
| **Start offset** | Starts this far behind the vertices, to find surfaces that already stick through the mesh. |
| **Max distance** | How far to look. Vertices that find nothing stay where they are. |
| **Surface offset** | Stops this far before the surface. |
| **Normal offset** | Lifts the vertices straight off the surface. A small value such as 0.02 m keeps a road from flickering into the ground. |
| **Hit back-faces** | Also stops at the backs of faces, which vertices otherwise go through. |

It goes by what you see, like dropping, and never projects a mesh onto itself or onto the others that you project with it. The options are remembered for the project.

### Reading lengths

Each selected edge shows its length beside it. The selected mesh shows its width (**W**), height (**H**) and depth (**D**) along the sides of its box. The lengths are in world units and follow while you drag. Untick **Lengths** in the toolbar to hide them.

---

## Rotating selected elements

Alongside the move arrows, three **coloured rings** appear around the selection centre:

| Ring colour | Rotation axis | Ring plane |
|---|---|---|
| 🔴 Red ring | X | Rotates in the YZ plane |
| 🟢 Green ring | Y | Rotates in the XZ plane |
| 🔵 Blue ring | Z | Rotates in the XY plane |

**To rotate:**

1. Select one or more vertices, edges, or faces.
2. Click and drag a ring, anywhere along it.
3. Move your mouse — the selected elements rotate around the selection centre along that axis.
4. Release to confirm. Undo works here too.

> Rotation and scaling happen around the **centroid** (average centre point) of the selected elements, unless you place a pivot.

### Placing the pivot

Place the pivot to turn a door around its hinge, or to scale from one side:

1. Select what you want to rotate or scale, and press **T**. Yellow rings mark the pivot.
2. Drag its handles, or hold **Space** and click a corner or a point on any GoBuild mesh. **Shift + wheel** goes through the corners of the selection.
3. Press **E** to rotate or **R** to scale around it.

The pivot follows when you move the selection, and goes back to the middle when you select something else or press **Home**. The same actions are buttons in the **General** drawer. **Origin Here** beside them moves the node's origin to the pivot. To rotate the whole object around it in Object mode, first press **Origin to Sel.** in the **Object** drawer.

---

## Undo and Redo

All GoBuild operations are fully undoable through Godot's standard undo stack.

| Action | Shortcut |
|---|---|
| Undo | **Ctrl+Z** |
| Redo | **Ctrl+Shift+Z** |

This includes: inserting shapes, moving elements, rotating elements, and selecting or deselecting
vertices, edges and faces. Undoing an edit also brings back what was selected before it.

---

## Keyboard shortcuts

| Key | Action |
|---|---|
| **1** | Switch to Object mode |
| **2** | Switch to Vertex mode |
| **3** | Switch to Edge mode |
| **4** | Switch to Face mode |
| **Shift + 1–4**, **Alt + 1–4** | Also select what is touched, select the outline of faces |
| **Esc** | Deselect everything |
| **T** | Move the pivot |
| **Alt + G**, **/** | Snap on or off, lengths on or off |
| **Arrows** | Move by one grid step |
| **Ctrl + R** | Repeat the last move |
| **Shift + arrows** | Extrude faces or edges by one grid step |
| **Alt + arrows** | Rotate by the Rot step |
| **Ctrl + arrows** | Line up with the furthest vertex |
| **Ctrl + B** | Snap the selection to the grid |
| **Ctrl + I** | Invert the selection |
| **Page Down** | Drop onto what is below |
| **Double-click** a face | Select the flat area around it |
| **Double-click**, **Ctrl + double-click** an edge | Select the edges in a line, select the loop |
| **Alt + drag** a move handle | Snap to a vertex you can see, on any mesh |
| **Alt + T** | Give faces the fitting parts of their texture (hotspots) |
| **K** | Knife: click points to cut faces |
| **Shift + X** | Clip: cut straight through the mesh |
| **Home**, **Ctrl + Home**, **Ctrl + End** | Reset the pivot, center it, put it at the world origin |
| **Shift + click** | Add element to selection |
| **Ctrl + click** | Toggle element in/out of selection |
| **Left-drag** on the mesh | Select what the cursor passes over |
| **Left-drag** beside the mesh, or **Alt + left-drag** | Box select |
| **Alt + Shift + left-drag**, **Alt + Ctrl + left-drag** | Lasso select, lasso deselect |
| **Ctrl+Z** | Undo |
| **Ctrl+Shift+Z** | Redo |

These are the most used ones. The overview in the editor lists all of them.

### Rebinding mode keys

The 1/2/3/4 shortcuts are stored in the Godot Editor Settings and can be changed at any time:

1. Open **Editor → Editor Settings**.
2. In the search box type **gobuild**.
3. You will see four entries under **gobuild → shortcuts** — one for each mode.
4. Click the shortcut entry and press your preferred key.

> **Linux / NumLock note:** If pressing 1–4 on your keyboard also triggers Godot's camera ortho views, your system may be mapping regular number keys to numpad keycodes. The fix is to rebind the GoBuild shortcuts to any key that doesn't conflict — a letter key like `Q/W/E/R` works well.

---

## Shape reference

All shapes are inserted at the world origin and can be repositioned with Godot's normal move tool (Object mode) or by editing sub-elements (Vertex/Edge/Face modes).

| Shape | Description |
|---|---|
| **Cube** | A standard six-faced box. Good starting point for most solid objects. |
| **Plane** | A flat horizontal surface. Useful for floors, platforms, and terrain patches. |
| **Cylinder** | A round tube with optional end caps. Great for pillars, pipes, and barrels. |
| **Sphere** | A UV sphere. Good for round objects and organic starting shapes. |
| **Cone** | A cylinder that tapers to a point. Useful for spires, rooftops, and spikes. |
| **Torus** | A donut shape. Useful for rings, tyres, and looping tracks. |
| **Staircase** | A multi-step staircase solid with a configurable number of steps. |
| **Arch** | A curved arch with configurable outer radius, thickness, and segment count. |
| **Doorway** | A piece of wall with an opening in the middle. Draw the wall; the opening goes through its thinner side. **Sill Height** turns it into a window, and **Arch Height** rounds the top: half the opening's width makes a half circle. |

---

## What's coming

GoBuild is in active development. Planned features include:

- Scale handle
- Extrude, bevel, loop cut, and other mesh operations
- UV editing and material assignment
- Boolean operations and mirror tool
- OBJ / GLB export

Follow the project on GitHub for updates.






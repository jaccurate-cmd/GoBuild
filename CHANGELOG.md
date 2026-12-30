# Changelog

All notable changes to GoBuild are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versioning follows [Semantic Versioning](https://semver.org/).

---

## [0.8.1] — 2026-06-30

### Fixed
- Shape draw: interactive shapes now grow upward from the base during the HEIGHT
  phase; previously the base was treated as the top of the AABB and height extended
  downward (fix in `_align_y_to_normal` — outward normal convention)
- Drag-and-drop on UV canvas: fixed `_can_drop_data` and `_drop_data` signatures
  to use `Variant` instead of `Dictionary` (Godot 4 API requirement)

---

## [Unreleased]

### Added
- **Displacement**: a new section in Face and Object mode gives faces a fine grid that can be
  sculpted while the mesh itself stays as it is, as in s&box. **Detail** sets how fine and can be
  changed later, **Flatten** and **Remove** take the sculpting back, and **Make Real** turns it
  into ordinary faces. **Sculpt** has the brushes Raise, Lower, Smooth, Flatten, Fill, Scrape,
  Pinch, Spread and Move; `Shift` smooths and `Ctrl` does the opposite. Joined faces stay closed,
  also with different detail, and cutting, joining, moving and mirroring faces keeps their shape
- **Bridge faces**: `Alt+B` in Face mode connects two groups of selected faces, such as with a
  tunnel through a wall or a beam between two blocks. The faces make way for it; loose sheets
  stay. With the same preview as Bridge Steps, and also between two meshes, which makes them one
  node after asking
- **Merge to Last**: `Alt+M` in Edge mode merges two edges where the one selected last is, instead
  of halfway. Also with edges of two meshes
- **Clean Up** in the General section removes faces without any area or whose outline crosses
  itself, and vertices without a face, and tells how many there were
- **Lay Flat**: `Shift+Page Down` in Object mode turns the selected nodes so that their underside
  lies flat on the surface it faces, such as a slope or a wall
- **Edit parts of several meshes at once**: `Shift`+click a part of another mesh to add that mesh,
  or select several meshes and press `2`, `3` or `4`. One set of handles and the arrow keys then
  move, rotate and scale all that is selected, in one undo step, and `Shift`+drag extrudes it. Box and lasso select work on the
  added meshes only. A plain click ends it. Most
  tools do the same to each mesh in one undo step, also those with a preview, such as inset and
  bevel. Cut, Clip, Mirror, extruding along a path, and copy and paste
  change only the first
- **Snap, bridge and merge between two meshes**: with edges of two meshes selected, **Bridge** and
  **Bridge Steps** connect them, and **Merge** joins them; both make them one node. In Vertex mode
  **Merge** joins the selected vertices of all meshes in one point, not those of each mesh. **Snap**, **Snap to Corner** and
  **Snap to Last** move parts of one mesh onto the other and keep both nodes.
- **Merging meshes asks first**: **Merge Meshes**, bridging or merging edges of two
  meshes, and merging vertices of several.
- **Edge bevel options**: the wheel sets the steps in the preview and `Alt`+wheel the roundness.
  **Soft bevel** shades the new faces smoothly, and **Width across** measures from side to side
- **The panel shows only the sections for the current mode**: Create Shape and Object in Object
  mode, and Vertex, Edge or Face in theirs. Open and closed sections stay as you left them
- **Connect** (`C`) joins selected vertices, or the middles of selected edges, across their faces
- **Collapse** (`Shift+O`) shrinks connected edges or faces to a point
- **Slice** (`Alt+D`) divides four-sided faces into a grid
- **Snap to Last** (`I` in Vertex mode) moves vertices onto the one selected last
- **To New Node** (`Alt+N` in Face mode), **Weld UVs** (`Shift+U`), **Select Ribs** (`Ctrl+G`),
  and **Frame Selection** (`Shift+A`)
- **Shift the texture to a side** or the center of each face (`Ctrl` + number pad)
- In Object mode: **Flip** sideways or upside down, **Flip Normals**, **Bake Rotation**,
  **Select Alike**, and **Make Copies** with a step and a turn. `Shift`+arrows moves a copy and
  `Alt+Shift`+arrows rotates one
- `Shift` with a mode key also selects what the selection touches, `Alt` the outline of faces
- `F` / `G` turn the plane of the Clip and Mirror tools around the drawn line
- Keys for what only had buttons, such as `Esc` deselect, `L` loop, `Backspace` dissolve,
  `Shift+I` inset, `H` / `J` hard and soft edges, `Alt+G` snap and `/` lengths. All are in the
  shortcut overview
- **Bevel** for vertices: cuts off the selected corners, with a live preview. `B` in Vertex mode,
  and now also in Edge mode for the edge bevel
- **Repeat the last move** with `Ctrl+R`, on the same selection, another one, or a copy. Works
  on vertices, edges and faces, and on whole nodes in Object mode
- **Snap to Corner** (`Alt+L` in Edge mode): extends or shortens the faces of two open edges,
  such as the ends of two walls, until they meet in a corner, and joins them
- **Snap** edges (`I` in Edge mode): moves the edge you selected first exactly onto the one
  you selected second. Press `M` afterwards to join them
- **Copy**, **Cut** and **Paste** faces (`Ctrl+C`, `Ctrl+X`, `Ctrl+V` in Face mode), within a
  mesh, into another one, or into another scene. They keep their materials, textures and size
- **Project Mesh** drawer: moves the selected vertices, or whole meshes, onto the surface of
  what else is in the scene, along the view, their normals or straight down. With offsets and a
  live preview. Needs Godot 4.5 or later
- Switching modes keeps the selection: faces become their edges or corners, edges their ends,
  and the other way round what is selected completely. After Object mode it comes back
- A click on a handle, without dragging it, selects what is under it
- **Doorway** shape: a wall section with an opening for a door, or a window with
  **Sill Height**, and a round top with **Arch Height**
- **Selection** drawer, with options that are remembered for the project:
  - **Tint selected faces** — turn it off to see their texture
  - **Only what is fully inside** — boxes and lassos need all corners of an edge or face
  - **Double-click angle** and **same material** — a double-click on a face goes on around
    curves, or stops at another material
- **Texture lock** — **Lock moving** and **Lock scaling** in the Face Texture drawer. Faces take
  their textures along when they are moved, rotated or scaled with the handles or the arrow
  keys. Off by default; textures then keep their place and size, as before
- **Weld distance** — in the Vertex drawer. Weld merges vertices up to this far apart, measured
  in the scene. A row of close vertices does not collapse into one. Weld now keeps to the
  selected vertices, if there are any. At 0, the default, it merges those in the same place
- **Soft vertex paint brush** — **Hardness** sets how much of the brush paints at full
  strength before it fades out to the edge. The inner circle of the cursor shows it. 0.5 by
  default; 1 is a hard edge, as before
- **Only selected** in the Vertex Paint panel keeps the brush to selected vertices, edges or
  faces. Turning on Paint no longer drops the selection
- The paint brush leaves out faces turned away from the one under the cursor, such as the other
  side of a thin wall. **Paint back faces** in the Vertex Paint panel paints them too, as before
- `Ctrl+A` selects all vertices, edges or faces
- **Select back-faces** in the Selection drawer. With it off, faces that point away from the
  camera cannot be selected, nor can vertices and edges that only have such faces, so that
  clicks go through the near wall of a room to its inside. On by default, also with X-ray off,
  where back faces could not be selected before. Of two faces in the same place, a click takes
  the one that is turned to the camera
- **Clip tool** — `ClipOperation.apply(mesh, plane, cap, transform, faces)` slices the
  whole mesh, or only the faces selected in Face mode, along a plane and keeps the part in front of it. In the viewport (`Shift+X`, or
  Clip in the General drawer) drag a line over the mesh, adjust its ends with a live
  preview, and apply with `Enter`, or `Space` to go on clipping. `Shift+X` switches
  between the front, the back, both as two meshes, and both as one mesh, which only cuts the
  faces along the line; `C` closes the cut with a face.
  Works on one mesh at a time. Ring-shaped openings, such as a cut through a pipe, stay
  open
- **Mirror tool** — `Shift+M` (or Mirror in the General drawer), then drag a line as in
  the clip tool to mirror the mesh across it. Makes a mirrored copy as a new node;
  `Shift+X` switches to cutting the mesh at the line and joining a reflection of the
  front or back to it, in one mesh. `MirrorOperation.apply(mesh, plane, transform)`
- **Wall tool** — Wall in the Create Shape drawer draws a floor plan as walls. Click points
  on the grid; corners are mitred, and walls that meet or cross are joined. Click the first
  point to close a room, `Space` begins another line, `Backspace` takes back a point, and
  `Enter` builds it all as one mesh. Points can be dragged until then, and `Ctrl+Z` undoes
  one step. Height, thickness, and whether the lines are the
  middle, inside or outside of the walls are set in the drawer
- **Curved walls** — while drawing walls, drag the orange handle in the middle of one to bend
  it into a curve; drag it back to make it straight. Curve Segments in the drawer sets how
  fine it is. Curves are shaded smooth, and textures run on along them
- **Bridge Steps** — `Alt+B` in Edge mode connects two lines or loops of open edges along a
  curve, for example a bent tunnel between two openings. Drag sets the curve, from straight to
  a round bend and further; the wheel sets the number of steps and `Alt`+wheel the twist. The
  texture runs on from the first opening
- **Slide edges** — `G` in Edge mode moves the selected edges along the faces beside them, for
  example to shift a loop cut along a wall. The edges follow the mouse, `Ctrl` snaps to
  tenths of the way, and textures stay still. Works on lines and loops, also several at once.
  Edges that go all the way merge with the ones there, and the faces in between are removed
- **Invert selection** — `Ctrl`+`I` selects the vertices, edges or faces that are not selected
- **Snap to grid** — `Ctrl`+`B` moves each selected vertex to the nearest corner of the grid
- **Drop to surface** — `Page Down` drops the selected vertices onto what is below them, or in
  Object mode the whole mesh, also with several selected. Works on everything that is drawn:
  meshes, CSG shapes and Terrain3D. Needs Godot 4.5 or later
- **Line up** — `Ctrl`+arrow flattens the selection against its furthest vertex in that
  direction of the view
- **Double-click selects flat areas** — double-click a face to select all connected faces that
  lie flat with it, also across edges that only touch. `Shift` adds to the selection
- **Double-click selects edges** — double-click an edge to select all edges in a straight line
  with it, or `Ctrl`+double-click for its loop: around an opening, through the quads, or on a
  box around the face that is clicked. `Shift` adds to the selection
- **Arrow keys** — move the selection by one grid step, extrude it with `Shift`, or rotate it
  around the pivot with `Alt`, by the Rot step. Arrows follow the view, along the axes of
  the node or the world. In Object mode they move and rotate the node
- **Lengths in the 3D view** — each selected edge shows its length, and the selected
  mesh its width, height and depth along the sides of its box. They follow
  while dragging. The box turns with the node. A label that would cover another is left out.
  Lengths in the toolbar turns them off
- **Vertex snap** — hold `Alt` while dragging a move handle or the pivot, and it goes to the
  vertex under the mouse, on any visible GoBuild mesh. Vertices behind faces do not count
  (from Godot 4.5 on). An arrow or a square goes level with
  it. This had stopped working when the drags were unified, though the hints still showed it.
  The mark shows the vertex, and the cross the hidden mouse
- **Movable pivot** — `T` (or Pivot in the General drawer) shows a handle that moves the point
  the selection is rotated and scaled around. Hold `Space` and click to put it on a vertex or
  a surface of any GoBuild mesh. `Shift`+wheel goes through the corners of the selection,
  `Ctrl+Home` centers it, `Ctrl+End` puts it at the world origin and `Home` resets it. It
  follows when the selection is moved, resets when something else is selected, and can be
  undone. Origin to Sel. moves the node's origin to it
- **Undo for selecting** — selecting and deselecting vertices, edges and faces can be undone and
  redone, one step per click or drag. Undoing an edit also brings back what was selected
- **Lasso select** — `Alt+Shift`+drag draws a line around vertices, edges or faces to add them
  to the selection, and `Alt+Ctrl`+drag to deselect them
- **Box and lasso select touched faces** — a face is selected if any part of it is covered, and
  no longer only if its centre is. With X-ray off, vertices, edges and faces hidden
  behind this mesh or another GoBuild mesh are left out
- **Walls on slopes** — Ground Offset, in the drawer or with `Shift`+wheel while drawing walls,
  raises or lowers the points that follow. A wall between points of different heights is a
  ramp; the same place clicked at two heights makes a step. Hold a placed point with the left
  button and use `Shift`+wheel to change its height
- **Resize handles** — in Object mode the selected mesh has a handle on each side of its
  bounding box. Drag one to resize the mesh; the opposite side and the node stay put.
  Sides snap to the world grid; hold `Ctrl` to turn that off
- **Object drawer** — operations on whole meshes, for all selected nodes at once:
  - **Merge Meshes** joins the selected meshes into the first one, stitching open edges
    that meet. Children of the merged nodes move to it
  - **Separate** splits loose parts into nodes of their own, or, in Face mode, the
    selected faces
  - **Union**, **Subtract** and **Intersect** combine two selected solids: join them, cut
    the second one out of the first, or keep what they have in common. Pieces keep their
    textures and materials; only faces that meet the other mesh are divided. The result
    is shown first, with buttons to swap the two meshes (`X`), apply (`Enter`) or
    cancel (`Esc`)
  - **Center Origin** and **Origin to Sel.** move a node's origin to the middle of its
    mesh or of the selected elements, without moving anything else
  - **Bake Scale** puts the node's scale into the mesh
  - Textures stay in place when the origin or scale changes, in every Auto UV mode
- **Face tools** — in the Face drawer, the right-click menu and on keys, in Face mode:
  - **Detach** (`D`) cuts the selected faces loose from the rest of the mesh, and
    **Duplicate** (`Shift+D`) copies them. Either way they can be moved freely
  - **Thicken** (`G`) gives a sheet of faces a back and sides; drag sets the thickness
  - **Hide** (`H`), **Hide Others** (`Shift+H`) and **Unhide All** (`Alt+H`) get faces out
    of the way while editing. Hidden faces are not saved as hidden, and always exported
- **Arch** (`Y`, in Edge mode) bends the selected edges into arches, such as the top of
  a doorway; for one through a thick wall, select the edge on both sides. Drag sets the
  height, the wheel the number of steps, and `Alt`+wheel how wide the arch bulges. Half
  the length of the edge as height makes a round arch
- **Extrude Along Path** (`Alt+X`, in Face mode) extrudes the selected faces along a
  `Path3D` of the scene, with mitred corners. **New Path from Here** adds one that starts
  at the faces. The result is shown while you shape the path, until you apply (`Enter`)
  or cancel (`Esc`). Loose faces are turned to face along the path and become solid; on a
  closed path they make a frame
- **Pick & Replace Material** — a drawer that holds one material, to use again:
  - **Pick** it off any face with `Shift`+right-click or the right-click menu, and
    **Apply** it to the selected faces or the whole mesh
  - **Paint** it onto faces with `Ctrl`+right-drag, across meshes; one stroke is one
    undo step
  - **Find** another material, or faces without one, in the whole scene or the selected
    meshes; then **Replace** it with the picked one or **Select** where it is used
- **`[` / `]`** step the grid size in the 3D viewport
- **Open edges have clear colors.** Pink is an open edge, and yellow an open edge that touches
  another one without being joined to it; a label in the viewport says so. The dashes are gone,
  as they looked solid on short edges and where two edges overlapped
- **Touching open edges can be selected one by one**: click on the side of the face whose edge
  you want, and `Shift`+click on the other side to add that one. They are drawn beside each
  other, and Merge joins them
- **Dragging over the mesh selects** what the mouse passes over. `Shift` adds and `Ctrl`
  deselects. A drag that starts beside the mesh still draws a box, and with `Alt` any drag does
- **Transform handles keep up with the mouse.** Moves along axes that point towards the camera
  were two to three times too slow, scaling two times or more, and rotation depended on the
  distance. `Shift`+drag to extrude ran at a tenth of the speed for as long as `Shift` was
  held, and every drag lost its first five pixels
- **Extruding edges that meet keeps the new faces joined**, instead of leaving a seam between
  them
- **The edge under the mouse is highlighted** in Edge mode, so you see what a click would
  select. Marks show which face an open edge belongs to
- **Merge** also joins two edges that share a corner already, which it refused without a word.
  `M` is its key in Edge mode. With more than two edges selected it joins every pair that
  touches, so a whole seam closes at once
- **Collision is on by default.** Meshes saved with it off get it when their scene is opened,
  because Godot does not save a setting that is at its default; switch it off again there
- Moving a mesh with Auto UV, dragging UVs and painting materials no longer rebuild collision
  over and over; they do not change the shape
- The editor no longer draws collision over a mesh, which flickered. Collision also comes back
  with a mesh that leaves the scene tree and returns, such as after undo and redo
- **Shapes are drawn click by click**, without holding the mouse button: click to place, move
  and click for the width and depth, move and click for the height. Right-click or `Esc`
  cancels. The cursor stays visible, and the height starts at zero where the base was
  clicked, instead of jumping
- **The snap grid shows in the viewport**, at its current size, on the surface a shape, wall or
  clip line is drawn on, along a dragged selection, and otherwise under the selected mesh. It
  hides while snapping is off, or with View Grid in the viewport's menu
- **Finer grid sizes**, down to 1.6 cm. Each is half of the next, so what is on a coarse grid
  is on every finer one; this replaces 0.1 m. The default is 0.25 m instead of Godot's 1 m,
  and the size is remembered. Rotation has a 1 degree step and scale 0.01, 0.05 and 0.25
- **Half-edge topology layer** — `GoBuildHalfEdgeGraph` is now the authoritative
  connectivity structure, rebuilt alongside the edge list by `rebuild_edges()`.
  Each face corner becomes a directed `GoBuildHalfEdge` (`origin`/`twin`/`next`/
  `prev`/`face`/`edge`) linked into a cyclic face loop, and every edge with only one
  adjacent face gains a synthesised boundary half-edge, so twins are total and holes
  are walkable. `GoBuildHalfEdgeGraph.half_edge_of()` is the entry point from an edge selection.
  New mesh API: `half_edge_between`, `half_edges_of_face`, `outgoing_half_edges`,
  `half_edge_destination`, `face_across_edge`, `is_manifold`, `is_closed`,
  `non_manifold_edges`, `boundary_vertex_loops`. Non-manifold input (an edge used by
  3+ faces, or by two faces wound the same way) is recorded rather than fatal: the
  surplus half-edges degrade to boundaries so a broken mesh stays editable
- **Weld Mesh** — `EdgeMergeOperation.weld_topology(mesh, epsilon)` merges vertices
  sharing a position and drops faces duplicating another face's vertex set, so every
  interior edge ends up shared by exactly two faces. Returns a report dictionary
  (vertices merged, faces removed, manifold, boundary loop count). Button in the
  General drawer; aimed at imported geometry, which arrives as loose triangles
- **Merge Edges** — `EdgeMergeOperation.merge_edges(mesh, edge_indices)` merges two
  selected edges into one: endpoints are paired by whichever pairing is closer (so
  selection order does not matter), pulled to their midpoint, and welded, closing a
  seam without adding geometry. Coincident partners move with their group. Refuses
  edges that share a vertex or a face. Edge drawer button + context menu (ID 28)
- **Merge Line** — `EdgeMergeOperation.merge_collinear(mesh, edge_indices, angle)`
  joins collinear edges by removing the vertex between them, undoing a subdivision or
  tidying up after a cut. A vertex qualifies at valence 2 within the angle tolerance;
  corners and triangle vertices are left alone. Edge drawer button + context menu (ID 29)

- **Cut tool** — a knife: click points on the mesh and press `Enter` to divide the faces
  between them. Starts on an edge or a corner, goes straight across several faces, and can
  turn inside one. Points go onto corners and edges near the mouse and snap to the grid;
  `Backspace` takes one back. `Shift` lines the next point up with the last one, and the cut
  then goes straight around corners. The line turns red where the cut cannot go. Neighbouring faces
  get the new points too, so the surface stays watertight. `K`, or Cut in the Edge drawer
- **Hotspots** — mark the parts of a texture sheet, such as planks or panels, once in a
  `GoBuildHotspotLayout` on its material. Edit Parts in the Face Texture drawer opens a
  window to draw, move and resize them on the texture, or to fill in a grid. Apply Hotspot
  in the Face Texture drawer (`Alt+T`) then places each selected face on the part closest to
  its size; pressing it again moves on to the next equally good one. Faces that are smoothly
  joined, such as those of a pipe or a curved wall, share one part. Parts can be turned,
  repeated along a face and mirrored at random. `HotspotMapping.apply(mesh, faces,
  transform, options, seed)`
- **Face Texture drawer** — each face can now keep its own texture axes, scale and offset,
  which stay in place as the mesh is edited. In Face mode:
  - **Align** to the world grid, to the face or to the current view, and turn by any angle
  - **Fit** the texture to a face, or one axis of it, with repeats; "Treat selection as one"
    spreads it across every selected face
  - **Wrap** the first selected face's texture over the others, unbroken around corners
- **Bevel segments** — the Edge drawer sets how many quads round off each bevelled edge
- **Tangents** in baked meshes, so normal maps light correctly on every face
- **`Custom` UV mode** — set automatically on faces whose UVs were edited by hand, packed
  or imported. Auto UV leaves these faces alone; projecting a face again clears it

### Changed
- **Previews and drags on large meshes are several times faster**, also with several meshes. Only
  the faces that changed are drawn again, except on painted meshes. While snapping,
  the mesh is only made again when the value changes. `GoBuildMesh.topology` is now built when it is
  first used, which makes all other changes to a mesh faster too. `GoBuildEdge.half_edge` is now
  `GoBuildHalfEdgeGraph.half_edge_of()`, and `GoBuildMesh.keeps_topology` is gone
- Selected edges and vertices show through walls, the others no longer do: **X-Ray** is now off by
  default. The tint of selected faces never shows through, so both sides of a mesh do not mix
- **Origin to Sel.** is now **Origin Here** in the General section, next to the pivot buttons, and
  splitting off selected faces moved from **Separate** to **To New Node** in the Face section
- **Inset makes an even border**, with a width in metres that snaps to the grid. It used to
  shrink each face by a percentage, so long faces got uneven borders. Selected faces that share
  an edge get one border together, or each its own with **Separate borders**. **Inset rings**
  (or the wheel) divides it, and textures stay where they are. It stops before faces fold
  over, so it no longer shrinks a face to a point.
  `InsetOperation.apply` takes the width, the extra rings, the node's transform
  and whether to inset faces separately
- **Planar UVs are measured from the mesh origin** instead of restarting on each face, so
  textures run on across neighbouring faces. Planar faces that are re-projected can shift
- **Planar and Box UVs place textures upright** and match "To Grid" in the Face Texture
  drawer. They used to be flipped on floors and front walls and upside down on side walls,
  so textures on existing meshes turn the next time the mesh is edited
- **Box UVs on unevenly scaled nodes** choose the texture direction of slanted faces by
  where they really face. Such faces can turn the next time the mesh is edited
- **Cylindrical UVs place textures upright** too. Existing ones flip vertically the next
  time the mesh is edited
- **Pack Islands shrinks islands until they all fit**. Ones that did not fit used to stay
  piled up in the corner, and shrunken ones could overlap
- `WeldOperation._apply_remap_and_clean` is now public as `apply_remap_and_clean`,
  shared with `EdgeMergeOperation` rather than duplicated

### Fixed
- With X-Ray off, clicks missed visible vertices and edges at the far side of a large face
- Removing a node a second time, after undo brought it back, ended the editing of another one
- **Bevel** and **Loop Cut** in Edge mode select the edges they make. They left an edge selected that
  happened to have the number of the old one
- Materials drawer: shader materials in a palette show a preview instead of a grey square, and
  each material shows its name
- The UV editor no longer freezes when Shift or Ctrl adds or removes thousands of faces, and it
  draws large meshes with far fewer calls
- Dragging UV corners no longer fails when some were left selected from another mesh
- **Vertex paint Strength** blends towards the colour. Below 1 it painted a darker colour
  instead, and painting again made no difference. One stroke now changes a vertex by no more
  than the strength, in every blend mode, and the next stroke goes on from there
- Joining corners averages their vertex colours. It made them brighter, and new shapes began
  with colours above white. Subdividing no longer makes half-transparent colours more opaque
- A paint stroke that misses the mesh, or changes no colour, no longer adds an undo step
- Vertex colours stay visible during and after a stroke on meshes without a material
- **Isolate view** no longer changes the mesh. Undo, saving, or selecting another mesh while a
  custom channel was shown could replace the vertex colours with that channel
- Paint materials stay on all surfaces while painting, and with back faces shown. They are no
  longer saved with the scene, exported, or applied to selected faces after dragging something
- Painting while the settings of a UV projection are open no longer loses the paint
- Releasing the mouse with `Alt` held ends a paint stroke. The brush went on painting without a
  button down
- The paint brush is no longer three times too large on mirrored nodes
- Delete, `X`, `V`, `M` and `F` end a drag of the handles first. Pressed during one, they put its
  unfinished state into their undo step
- Double-clicks, boxes and lassos that select thousands of elements no longer freeze the editor
- **Transform handles have the right size and shape.** They kept their old size when the view
  moved, while clicks went by the new one, so they had to be clicked beside where they were
  drawn. They now keep the same size in every 3D view, are never stretched with a scaled mesh,
  and show through the mesh. Vertex and edge marks follow the view too, and are as large on
  far parts of a mesh as on near ones
- **Rotating and scaling a stretched mesh no longer bends it**, and scaling with World axes
  goes along the axis of the handle
- A rotation ring is grabbed where it is drawn, also when seen from the side
- In front, side and top views the middle move handle can be grabbed; the arrow pointing at
  the viewer took the click and nothing moved
- Vertex colours show through the mesh with X-ray on, not with it off
- **Bridge connects all edges of two loops.** It left one side open and turned another one
  inside out, and got confused by corners where each face has its own vertex. It now says
  why when edges cannot be bridged, and continues the texture instead of stretching it
- **Loop cut** failed on some faces with five corners, left gaps where it ended at a face it
  cannot cut, jumped to the side at the selected edge when it was not in the middle, and
  made hard edges soft
- **Filling an opening** could make a face that looks inwards
- **Merging vertices** left faces with the same corner twice, or folded flat
- **Slide and Arch in the right-click menu** did nothing
- **Snapping works the same in every tool.** It is on by default and `Ctrl` turns it off while
  held; before, `Ctrl` turned it on in some tools and off in others. The Snap box in the
  toolbar switches it off, and `Ctrl` then snaps
- Snapped drags along an axis or in a plane also jumped in the other directions, whenever
  the selection was not on the grid there
- Snapped drags put the middle of the selection on the grid, so its corners could end up
  between grid lines. Now its corner lands on the grid
- New shapes could begin off the grid, or inside a wall they were drawn on. Extrude and Rip
  from the panel ignored the grid size, and scaling evenly used it as a scale step
- Grid snap set to "Editor" was always 1 m, because it read an editor setting that does
  not exist. It now follows Translate Snap in Godot's Configure Snap dialog
- Shape draw ignored the grid size picked in the toolbar unless it was changed mid-draw
- Cutting through a hard edge made both parts of it soft
- `Enter` did not finish a polygon unless a GoBuild mesh was selected
- Undoing an operation that had selected its new edges, such as Extrude Edge, printed an
  error, because edges that were gone stayed selected
- The hint at the bottom of the viewport always showed 0 while dragging a value, such as
  the width of a bevel
- Inserting a shape or importing a mesh could delete the node from the scene when the
  editor cleared its undo history, and leaked it when the insert was undone for good
- **Rip along edges opens the selected edges**. It used to leave them joined and tear the
  faces around them instead, or do nothing when no other faces were attached
- **Staircase underside** faced inwards, so it was invisible from below. Existing
  staircases keep it until they are recreated or the bottom faces are flipped
- **UV islands** are found by shared edges. Faces that only covered the same UVs, like the
  sides of a new cube, counted as one island for Select Island, Pack, Stitch and Prep Tex
- **Duplicated nodes** shared one mesh, so editing one also changed the others, at the
  latest when they were next edited or the scene was reloaded. A node now gets its own
  mesh when it is edited. `GoBuildMeshInstance.own_mesh()` does this for scripts that
  change a mesh directly
- Duplicating a node could change the textures of the original, if its Auto UV settings
  were not the default ones and the scene had not been saved yet
- **Redo changed the wrong mesh** if another one had been selected since the undo. It now
  always acts on the mesh that was edited
- Redoing a vertex paint stroke did nothing
- **Isolate view** no longer leaves the isolated channel behind as the vertex colours of a
  mesh that had none
- **Collision was missing from exported GLB files** — two separate faults in the same
  path. glTF 2.0 has no collision primitive, so the generated `StaticBody3D` /
  `CollisionShape3D` children were silently dropped by `GLTFDocument`; the exported mesh
  node now carries Godot's scene-importer name hint (`-col` for concave, `-convcol` for
  convex) so re-importing the GLB rebuilds the body and its shape. Opt out with
  `GlbExporter.export_file(mi, path, false)`. Note the suffix is a Godot convention —
  Blender, Unity and three.js read it as part of the node name
- **The collision debug overlay was exported as real geometry** — `_collision_debug_mesh`
  is a `MeshInstance3D` created only when `Engine.is_editor_hint()` is true, which is
  exactly when an export runs, so `GLTFDocument.append_from_scene` walked into it and
  wrote the translucent collision hull into every GLB as a second mesh — stranded at the
  pre-export transform, since only the mesh node was zeroed. `GlbExporter` now detaches
  the physics and editor-only children (`GoBuildMeshInstance.get_non_exportable_children`)
  for the duration of the export and restores them afterwards
- **Edge extrude created inverted normals** — the new quad walked its shared edge in the
  same direction as the face it grew from, which is the winding rule for two faces that
  disagree about which side is outward. It now walks it in the opposite direction, so the
  extruded face keeps the source face's orientation
- **`Delete` in a sub-element mode also opened the editor's "Delete Node(s)" prompt** —
  returning `AFTER_GUI_INPUT_STOP` from `_forward_3d_gui_input` stops further viewport
  handling but never accepts the event, so it went on to the Scene dock shortcut. `Delete`
  is now claimed in the global `_input` handler while the 3D viewport holds focus
- **Extruding neighbouring faces left walls inside the mesh** — they now move as one region
- **Bevelling edges that meet left holes, and `segments` was ignored** — corners are now
  capped and the mesh stays closed; the width is limited to what fits
- **Concave faces were filled wrongly** in the bake, picking, area and Triangulate
- **UVs were lost** — hand edits by the next operation, saved UVs on scene load, and
  original UVs by Subdivide and Loop Cut
- **Undoing then redoing a UV canvas drag did not restore the drag**
- **Hard edges jumped to other edges** when an operation removed unused vertices
- **Imported Godot meshes were inside out**, and meshes without UVs raised errors
- **Very small faces reported an upward normal** whatever way they faced
- **Edits slowed sharply on larger meshes** — rebuilding connectivity at 2,400 faces takes
  about a third of the time

---

## [0.10.0] — 2026-08-15

### Added
- **Vertex color painting** — paint per-vertex RGBA directly in the 3D viewport with a
  brush; Alt+Click to eyedrop colour from a vertex; Alt+S/Alt+D to resize brush radius
  and strength; Shift+A to cycle blend mode; full undo/redo per stroke
- **Vertex paint dock panel** — dedicated GoBuildVertexPainter dock (upper-right) with
  colour picker, greyscale value slider, target channel dropdown (Color / Custom 0–3),
  R/G/B/A channel mask toggles, blend mode (Mix/Add/Subtract/Multiply), brush
  radius and strength sliders, Fill Selected / Fill All batch buttons, Paint mode toggle
- **Custom vertex channels** — four per-vertex float channels (CUSTOM0–3) stored
  alongside vertex colours; paint and isolate any channel independently; data survives
  all mesh operations (extrude, bevel, weld, delete, dissolve, rip, subdivide)
- **Isolate View** — shader overlay that visualises a single channel (R, G, B, or A)
  of the target channel; greyscale toggle for value preview; Alt+T to toggle, Alt+Q/W/E/R
  for channel masks, Alt+1–5 for target channel; auto-disables when paint mode is off
- **Mesh import** — convert any ArrayMesh resource to a GoBuildMesh via "Import Mesh"
  button in the Create drawer; reads vertex positions, UVs, UV2s, vertex colours, and
  materials per surface
- **Polygon draw tool** — draw arbitrary convex/concave polygon outlines in the viewport;
  click to place vertices, close loop or press Enter to finish; drag height to extrude
  into a prism; ear-clip triangulation for concave caps
- **Dissolve operation** — dissolve vertices, edges, or faces; merges surrounding faces
  into one, removing the element without leaving holes; vertex dissolve walks the
  face-to-face boundary ring with Newell-normal winding check
- **Triangulate operation** — convert selected N-gon faces into triangles using ear-clip
  for concave polygons with fan fallback for non-planar faces
- **Brush cursor overlay** — radius circle and info label (blend mode, radius, strength,
  hotkey hints) drawn in the 3D viewport when paint mode is active
- **Auto-transparency** — surfaces with vertex alpha < 1.0 automatically get
  `TRANSPARENCY_ALPHA` material override; `GoBuildMesh.has_alpha_below_one()` query
- **`GoBuildMeshInstance.bake_silently()`** — no-signal variant of bake(); replaces
  disconnect-bake-reconnect pattern in isolate view and custom channel management
- **`VertexColorOperation` isolate helpers** — `swap_channel_to_vertex_colors`,
  `restore_vertex_colors`, `sync_channel_to_vertex_colors` as pure static methods;
  testable without scene tree
- **Hotkeys** — Alt+Q/W/E/R (channel masks), Alt+T (isolate), Alt+1–5 (target channel),
  Alt+Click (eyedropper), Alt+S (resize radius), Alt+D (resize strength), Shift+A
  (cycle blend)

### Changed
- Vertex paint dock moved from bottom-right to upper-right (same position as Scene/Import)
- `GoBuildMesh.compact_vertices()` now preserves `custom_channel_0/1/2/3` alongside
  `vertex_colors`; previously custom channels were silently dropped during compaction
- All mesh operations that create new vertices (extrude, bevel, subdivide, loop cut,
  inset, edge extrude, rip) use `append_vertex_from`/`append_vertex_lerp` which correctly
  copy/lerp all custom channels
- `WeldOperation.apply_merge` now averages custom channel values across merged groups
- `GoBuildMesh.has_alpha_below_one()` extracted from `GoBuildMeshInstance._any_alpha_below_one`;
  pure data query, reusable without scene tree
- Overlay eyedropper hint corrected: "Alt+Click=Eyedropper" instead of "Alt=Eyedrop"
- Isolate view greyscale mode uses BT.709 luminance weighting instead of raw channel sum,
  preventing HDR blowout on bright values

### Fixed
- Custom channels (`custom_channel_0/1/2/3`) are now correctly preserved through
  `compact_vertices()` (delete, dissolve, rip, bevel, weld operations)
- Isolate view channel switch no longer corrupts vertex colours when switching between
  custom channel targets
- Paint mode disable now properly restores original vertex colours and nulls the
  isolate material
- `restore_vertex_colors()` called as statement instead of assignment (void return type)

### Tests
- 10 new brush tests for custom channel targets (CUSTOM0–3, blend modes, masks, strength,
  painted dictionary tracking)
- 12 new unit tests for isolate channel helpers (`swap_channel_to_vertex_colors`,
  `restore_vertex_colors`, `sync_channel_to_vertex_colors`, round-trip, null safety,
  stash clearing)
- 4 new `compact_vertices` tests (preserves vertex_colors, preserves custom channels,
  clears empty custom channels)
- 3 new `has_alpha_below_one` tests (true, false, empty mesh)
- DissolveOperation and Triangulate operation tests

---

## [0.9.0] — 2026-07-23

### Added
- UV Select Island — double-click a face in the UV canvas to flood-fill select all
  UV-connected faces in its island; Shift+double-click adds the island to the current
  selection, Ctrl+double-click toggles it
- Prepare for Texturing — one-click "Prep Tex" button in the UV panel Operations
  drawer: applies Box UV projection to all faces, then packs islands into the 0-1
  tile; full undo/redo as a single action
- UV wireframe export (PNG) — "Export UV" button in the UV panel Operations drawer;
  renders UV wireframe to PNG at configurable resolution; white lines on transparent
  background by default; uses Bresenham line drawing with configurable width and colours
- Drag-and-drop texture to UV canvas — drop a Texture2D or Material from the
  FileSystem dock onto the UV canvas to assign it to selected faces; reuses existing
  material slots or creates a new StandardMaterial3D; full undo/redo
- Drag-and-drop material to 3D viewport — drag a Material or Texture2D from the
  FileSystem onto a GoBuild mesh to preview per-face assignment; raycast targets the
  face under the cursor; Ctrl hint overlay; Escape cancels; full undo/redo
- Rip operation (V key) — split shared vertices or edges apart, creating an open
  seam; works in Vertex mode and Edge mode; `RipOperation.apply_vertices` and
  `RipOperation.apply_edges`; panel buttons, context menu entries, and V shortcut;
  13 unit tests
- Normal visualiser overlay — face normals (cyan lines from face centroids) and
  vertex normals (lavender lines, area-weighted average of adjacent face normals);
  "Normals" and "Vtx N" checkboxes in General drawer; N key shortcut toggles face normals
- X-ray off mode — backface culling and depth occlusion for vertex, edge, and face
  picking; elements behind the mesh surface are not selectable when X-ray is off;
  box select also respects occlusion; gizmo elements behind the mesh are hidden by
  depth-tested materials
- Occlusion-aware mesh switching — clicking on another GoBuild mesh now only switches
  to it if no closer geometry blocks the click; parametric ray distance comparison
  replaces centroid-based approximation; prevents accidental hops to meshes behind the
  current one even in X-ray mode
- Camera-facing prism edge gizmos — edges are drawn as 3-face prisms (0°/60°/120°
  cross-section) instead of single flat ribbons, giving a consistent spherical
  appearance from every viewing angle; double-sided materials ensure visibility
- Consolidate material slots — "Consolidate Slots" button in Materials drawer merges
  duplicate material slots (same resource or both null) and removes empty slots,
  preventing slot proliferation from repeated face assignments
- Merge faces — "Merge Faces" button in Face drawer dissolves interior edges of
  adjacent selected faces, creating a single N-gon; works on any connected group;
  also available in right-click context menu (requires 2+ selected faces);
  winding-corrected: ring normal is checked against the average face normal and
  reversed if inward, preventing flipped normals
- Multi-mode operations — UV projection and smooth group buttons now work in
  Object mode, applying to all faces; UV projections in Object mode are immediate
  commits (no param preview) since fine-tuning all-face projections is rare

### Changed
- UV and Surface drawers now auto-open in Object mode (alongside Create Shape),
  making Object mode operations discoverable without manual drawer expansion;
  both drawers also default to open on initial panel load
- Edge gizmo thickness reduced (selected ratio 0.6, unselected 0.4, down from 0.8/0.7)
- Context edge colour (vertex/face mode) changed from grey (0.4) to dark grey (0.2)
  for a subtler wireframe look closer to Blender
- Vertex handles always drawn on top (no depth test) in vertex mode regardless of
  X-ray setting, preventing edges from drawing over vertex cubes
- Edge ribbon materials use double-sided rendering (CULL_DISABLED) so prism quads
  are visible from both sides

### Fixed
- Inset drag (Shift + Scale gizmo) was broken since the unified drag pipeline
  refactor — `GoBuildDragOperation.create_for_gizmo_handle` classified inset
  drags as SCALE_AXIS because the handle-ID check came before the inset-centroids
  check; moved inset-centroids check to the top of the elif chain
- Merge faces could produce inward-facing normals when the boundary ring walk
  happened to traverse the ring clockwise; now computes the Newell normal of the
  ring and compares it to the average outward normal of the original faces, reversing
  the ring if they disagree

## [0.8.0] — 2026-06-29

---

### Added
- Interactive shape draw (3-click insertion) — click in the viewport to position a
  shape, drag to set width/depth, then drag to set height; live wireframe ghost and
  dimension labels update in real time; Shift constrains to uniform aspect ratio;
  Ctrl snaps to grid; parent mode selector (Child/Sibling/Root); non-drawable params
  (sides, rings, caps, etc.) shown in a compact panel strip during draw
- ShapeParamMapping — maps AABB dimensions from the drawn box to generator-specific
  parameters for all 8 shapes (Cube, Plane, Cylinder, Sphere, Cone, Torus,
  Staircase, Arch); handles axis swapping for Plane (XZ) vs. other shapes (XYZ)
- A* pathfinding for face_path and edge_path — replaces BFS/Dijkstra with
  Euclidean distance heuristic for direct, geodesic-shortest paths instead of
  hop-count or normal-deviation-weighted routes; geometric distance cost ensures
  paths follow diagonals on curved surfaces instead of hugging coplanar strips
- Boundary edge loop fallback — when Alt+Click on a single boundary edge (1 face)
  produces no topology loop (corners, T-junctions, non-quad meshes), the loop
  automatically falls back to walking connected boundary edges in both directions;
  works on staircases, house shapes, and any mesh with boundary edges at 90° corners
- Edge loop cycling — repeated Alt+Click on the same edge cycles through loop types:
  topology loop → boundary loop (if available) → ring; lets users select edges
  around 90° corners and shapes where the default loop result isn't what they want
- Boundary loop face-sharing preference — at junction vertices where multiple boundary
  edges meet, the loop prefers edges that share a face with the current edge,
  keeping the loop walking along the same face boundary rather than jumping to
  an unrelated face
- Edge path (Alt+Click with 2+ edges selected) — finds the shortest geometric path
  between the last two selected edges; A* with edge-midpoint heuristic; vertex-only
  connection penalty discourages corner-cutting through non-face-sharing edges
- Face path (Alt+Click in Face mode with a face already selected) — finds the
  shortest geometric path between the last selected face and the clicked face;
  A* with face-center heuristic; symmetric results in both directions
- Adjacency caches on `GoBuildMesh` — O(1) lookup dicts (`_vertex_to_faces`,
  `_vertex_to_edges`, `_face_to_edges`, `_edge_lookup`) rebuilt in `rebuild_edges()`;
  replaces O(n) scans in `faces_of_vertex`, `find_edge`, etc.
- Selection helpers — `SelectionHelpers` with `grow_vertices/edges/faces`,
  `shrink_vertices/edges/faces`; wired to Ctrl+=/Ctrl+- keyboard shortcuts and
  context menu in all sub-element modes
- Loop/Ring select — `edge_loop` (with momentum disambiguation at multi-candidate
  vertices and boundary loop fallback), `edge_ring`, `face_loop`, `face_ring`;
  Alt+LMB (loop), Ctrl+Alt+LMB (ring); context menu "Select Loop/Ring"; Shift adds
  to selection
- Select Similar — context menu submenu per mode; Face: material, side count,
  normal, coplanar, area; Edge: length, face count, dihedral; Vertex: valence;
  dot-product comparison for normals, relative tolerance for area/length,
  absolute tolerance for dihedral angles
- UV texture visibility dropdown — per-material texture backgrounds in the UV
  canvas; auto-switches on face selection
- UV face isolation toggle — show only selected faces in UV canvas, hiding all
  others to reduce visual noise during alignment
- UV vertex drag and snap — per-UV-vertex selection and drag in the UV canvas;
  grid snap during UV editing
- Add Texture button in UV panel and via face context menu — file picker assigns
  a texture to selected faces, creating or reusing a `StandardMaterial3D`
- UV drawer-based panel layout — collapsible drawers for UV controls that fit
  narrow dock widths
- Cheatsheet popup — `GoBuildCheatsheetPopup` with balanced 2-column layout;
  accessible via "Help" button in panel header; Escape to dismiss
- Ctrl+Click toggle select — clicking with Ctrl held toggles element selection
  (add if absent, remove if present); overlay hints show the modifier
- Shape placement at cursor — right-click "Add Shape" submenu in all modes;
  raycasts against GoBuild meshes for child placement with bottom-offset; Y-plane
  fallback for miss case; align-to-surface toggle
- World-grid snap mode for gizmo drags — Ctrl+drag on any translate/rotate/scale
  handle now snaps to the editor grid step; axis-aware flush offset and normal
  clamping for placement operations

### Changed
- Mode-switch keys (1-4) now handled in global `_input` callback to take priority
  over Godot's built-in viewport orthographic shortcuts
- Selected-edge ribbons now face the camera for consistent visual thickness from
  every viewing angle (no more paper-thin appearance when viewed edge-on)
- Edge loop disambiguation at multi-candidate vertices now uses momentum (sum of
  walk direction + previous walk direction) for reliable continuation
- Overlay hints updated: Face mode shows "Alt+Click: Path" and "Ctrl+Alt+Click:
  Ring"; Edge mode shows "Alt+Click: Loop (cycle)" and "Ctrl+Alt+Click: Ring";
  all modes show "Ctrl+Click: Toggle" and "Ctrl+Drag: Snap"
- F1 hotkey removed from cheatsheet (conflicts with Godot's add-child-node)
- Face path and edge path cost functions now use pure geometric distance (face-center
  to face-center, edge-midpoint to edge-midpoint) instead of flat hop cost plus
  normal-deviation penalty; this matches Blender's "shortest path" behavior where
  paths follow the geodesic shortest route rather than detouring through coplanar
  surfaces
- Pathfinding tie-breaking in A* prefers nodes closer to the goal (lower heuristic
  score) when f-scores are equal, reducing directional asymmetry in path results
- Default Torus segments reduced from 24 rings / 12 tube segments to 16 / 8,
  reducing face count from 288 to 128 for better interactive draw performance

### Fixed
- Keys 1-4 for GoBuild mode switching no longer conflict with Godot's orthographic
  view shortcuts (Top/Front/Side etc.)
- Vertex and edge pick radii now computed per-element through the node's global
  transform, correctly handling perspective foreshortening and non-uniform scale;
  circumscribe multipliers increased for comfortable click targets that are
  visibly larger than the drawn elements; minimum pick radius floor raised to 10 px
- `close_requested` signal on cheatsheet popup now uses a lambda instead of
  `unbind()` which was invalid in GDScript
- Select Similar: Normal and Coplanar criteria now use dot-product comparison
  (0.999 threshold ≈ 2.5°) instead of quantised string matching; Area and Length
  use relative tolerance (0.1%); Dihedral uses absolute angle tolerance (3°)
- UV general controls split into two rows for narrow panels; tile texture repeat
  extends symmetrically into negative UV space; repeat value of 0 now valid
  (single tile, no surrounding ring)
- Shape placement offset, parenting, and preview positioning bugs fixed
- Staircase generator: side walls decomposed into grid cells for correct fan
  triangulation; bottom and back faces subdivided into per-step strips to eliminate
  T-junction duplicate edges; all edges are now manifold (exactly 2 faces per edge)
- Edge loop cycling now works when clicking any edge in the current loop selection,
  not just the last-selected edge; previously clicking a different edge in the loop
  would compute an unwanted edge_path instead of cycling to the next loop type
- Stale coincident groups after gizmo drags: vertex-move operations (translate,
  rotate, scale) no longer leave coincident groups in a stale state, which caused
  subsequent scale drags to include vertices that should have been separated
  (e.g. after extrude+translate, scaling the top face would also move the base)
- Shape draw ghost uses full-resolution mesh; segment count capping removed.
  Topology changes trigger full bake + edge wireframe rebuild. Dimension-only
  changes use bake_in_place() and surface_update_vertex_region() for fast
  in-place updates without allocating new ArrayMesh objects each frame
- Removed unused GoBuildShapePreview class (replaced by interactive shape draw)

### Tests
- Adjacency cache unit tests added
- 11 failing assertions across 6 test suites fixed
- Face path symmetry tests (grid, cube, staircase — A→B same length as B→A)
- Edge path symmetry tests (grid, cube)
- Face path diagonal preference test (grid)
- Edge path straight-line preference test (grid)
- Boundary edge loop tests (grid, cube, staircase)
- Interior edge loop test (grid — topology walk still works)

---

## [0.7.1] — 2026-06-12

---

### Added
- World/Local transform space toggle — "Space: Local/World" dropdown in the
  toolbar switches gizmo handles between object-aligned (Local) and
  world-aligned (World) orientation; all drag modes (translate, rotate,
  scale, plane, viewport-plane) respect the selected space
- Transform helpers unit tests — 18 pure-math tests covering
  `get_local_axis`, `ray_plane_intersect`, basis transform orthogonality,
  and double-transform regression guard

### Fixed
- Gizmo drags on rotated child meshes now move along the displayed gizmo
  axes instead of world-space axes — removed double-basis-transform bug in
  `GoBuildDragController._compute_frame_result()` where `op.world_axis`
  (already in world space) was re-transformed through the node's basis
- `_compute_initial_world_size` for scale handles now uses the local-space
  axis instead of the world-space axis for projecting local vertex
  positions, fixing incorrect scale sensitivity on rotated meshes

---

## [0.6.0] — 2026-05-15

### Added
- Infinite scroll for param-preview operations (Extrude, Inset, Bevel, Loop Cut,
  Edge Extrude) — MOUSE_MODE_CAPTURED provides infinite relative deltas; events
  are captured globally via EditorPlugin._input() to bypass the editor viewport
  routing bug that broke context-menu param previews.
- Infinite scroll for gizmo drags (Translate, Rotate, Scale, Plane, Viewport-plane)
  — all gizmo drags now use MOUSE_MODE_CAPTURED with per-frame pixel delta
  accumulation, matching the precision and responsiveness of param previews.
- Unified drag pipeline — GoBuildDragController + GoBuildDragOperation replace the
  legacy GoBuildDragHandler for all interactive drags. Single code path for delta
  accumulation, precision mode, snap, commit, and cancel.
- Raw accumulator snap fix — replaced the old `snappedf()` approach that overwrote
  the per-frame accumulator with separate raw accumulators that always grow and
  derive snapped display/mutation values, so small deltas can cross grid boundaries
  over multiple frames.
- Per-frame pixel delta strategies for gizmo drags — axis project, plane project,
  viewport plane project, rotate, scale axis, scale uniform, and inset all use
  accumulated screen-space deltas instead of ray-cast/project approaches.
- 10x rotation sensitivity — rotate handles now produce usable angles per pixel
  of mouse travel, matching the feel of Blender's rotation gizmo.
- Precision-scaled overlay indicator with anchor dot, directional colour line,
  and live parameter text. Precision mode (Shift) scales sensitivity to 10%
  and seamlessly toggles mid-drag via anchor re-capture.
- Clamp folding — when a drag parameter hits min/max bounds, excess delta is
  folded back so reversing direction responds instantly with no dead zone.
- Directional extrude — new shapes created by Extrude Face or Extrude Edge
  orient their outward normal toward the camera, matching modeller expectation.
- Negative extrude support — drag left/down from the anchor to extrude inward.
- Inset and bevel preview — Shift+drag on scale handles starts an inset preview;
  the inset amount responds to mouse movement in real time.
- Fill/Bridge operation — fills a closed boundary loop with a new face, or bridges
  two open boundary chains. Single "Bridge/Fill" button auto-detects topology.
- Auto-select after Extrude Edge — newly created edges are automatically selected
  when the extrude commits, ready for further modelling.
- Post-commit selection callbacks on DragOperation and ParamPreview, with reusable
  `_make_select_edges_fn`, `_make_select_faces_fn`, `_make_select_vertices_fn`
  helpers in GoBuildDrawer.
- Auto UV parameter controls — Scale, U/V Offset, and Seam Rotation are now
  editable spinboxes in the General drawer when Auto UV is active.
  Seam Rotation only appears for Cylinder and Sphere modes. Adjustments are
  live-previewed and committed as a single undo step (add_do_property/add_undo_property)
  when the user releases the spin-drag or presses Enter. Undo/redo correctly
  restores the auto_uv_scale, auto_uv_offset, and auto_uv_seam_rotation properties
  and syncs the sidebar spinboxes.
- GoBuildUndoSpinBox — new SpinBox subclass that emits spin_committed on
  mouse-up after a drag and on Enter in the LineEdit, enabling proper undo
  commit timing for parameter editing.
- UV projection buttons (Planar, Box, Cylinder, Sphere) now show the projection
  result immediately on click — no need to nudge a spinbox first.
- UV rotation display in the UV editor now folds cumulative angles into ±360°
  so the readout wraps instead of growing without bound.
- UV view now centres on the 0-1 tile by default instead of showing the origin
  in the top-left corner.
- UV panel toolbar now scrolls horizontally when the dock is narrow, while the
  canvas continues to fill available space.
- GoBuild panel (side dock) no longer enforces a minimum width — the dock is
  freely resizable, with a horizontal scrollbar appearing when content overflows.
- Show Backfaces toggle now works on all material types — ShaderMaterial and
  other non-BaseMaterial3D surfaces get a semi-transparent blue double-sided
  override instead of being silently skipped.
- Materials drawer overhauled: quickset buttons removed, replaced by
  auto-discovered palettes with in-panel CRUD, per-slot [Use] and [x],
  and Object-mode [Use] that assigns to all faces. Palette migration from
  deprecated array to disk on first load.

### Changed
- Retired GoBuildDragHandler — deleted entirely. GizmoPlugin, SIC, and plugin.gd
  no longer delegate to it. All drag state and lifecycle is owned by
  GoBuildDragController.
- Removed legacy param-preview fallback paths — SIC's _commit_param_preview and
  cancel_param_preview are replaced by direct DragController commit/cancel calls.
  Dead deferred-apply methods (_schedule_preview_apply, _flush_preview_apply)
  and variables removed.
- All diagnostic prints now route through GoBuildDebug.log() — 4 bare print()
  calls in GoBuildGizmoPlugin converted. No ungated debug output remains.
- _apply_auto_uv now reads auto_uv_scale, auto_uv_offset, and
  auto_uv_seam_rotation from the instance instead of hardcoded 1.0/0/0.
- Refactored GoBuildGizmoPlugin to persist Godot's native transform mode
  (Move/Rotate/Scale) across Object/Edit mode switches instead of saving and
  restoring it independently.
- Extracted GoBuildDrawer._make_select_*_fn static helpers from inline lambdas
  in GoBuildFaceDrawer and GoBuildEdgeDrawer. All post-commit selection callbacks
  now flow through these reusable factories.
- Right-click context menu now consumes the mouse event so Godot's editor does
  not also start a camera orbit. Object mode right-click still passes through
  for native editor behaviour.

### Fixed
- Context menu no longer causes cursor jump or viewport pan when opened in
  edit mode — deferred popup display lets Godot's camera finish its orbit-release
  cursor restoration before the menu appears.
- Gizmo handle picking uses the selection centroid for scale instead of the
  node origin, eliminating the desync between drawn and clickable handles when
  selection is far from origin.
- Precision inset range — inset drags with Shift held can now reach the full
  0–1 range instead of being limited by the old snap-overwrite bug.
- Dock panel no longer forces a minimum width — users can freely resize the
  GoBuild and UV docks, with horizontal scrollbars appearing when content
  overflows.

---

## [0.5.0] — 2026-04-30

### Added
- Auto UV — Cylindrical projection (`CylindricalProjection`): wraps U around
  the Y axis (0-1 using atan2), V scales with height / units_per_tile.
  Seam correction prevents cross-seam smear on faces that straddle the atan2
  discontinuity.  World-space transform support (same pattern as Box UV).
  Panel button "Cyl UV" in Face section; full undo/redo; 11 unit tests.
- Auto UV — Spherical projection (`SphericalProjection`): equirectangular
  lat/lon mapping with seam correction and world-space transform support;
  panel button "Sphere UV"; 10 unit tests.
- Selection dimensions overlay in the 3D viewport: live edge length, face
  width/height, mixed-selection bounding extents, and vertex world-position/
  delta readouts.

### Changed
- Shape creation flow: expanded panel-native pre-commit parameter preview to
  Cylinder, Cone, Sphere, Staircase, Torus, and Arch. These shapes open a live
  preview with configurable parameters (including sides/segments/steps/rings)
  and explicit Accept/Cancel actions before final insertion.
- Refactor: moved shape preview defaults, parameter schemas, sanitisation, and
  mesh-build dispatch into `ShapeCreationCatalog` so generator-specific creation
  logic is no longer embedded in `GoBuildPanel`.
- Panel UX refresh: collapsible operation sections fixed and normalized,
  GoBuild/UV panel flow tightened, material slots show swatches or thumbnails,
  and new shapes seed slot 0 with the default metre-grid material.
- Edit flow consistency: switching between GoBuild meshes now preserves active
  edit mode instead of dropping back to Object mode.

### Fixed
- Dock title regression: GoBuild panel tab now keeps the name `GoBuild` when
  wrapped in a `ScrollContainer` (instead of showing generated names like
  `@ScrollContainer@...`).
- Selection correctness: face picking now respects front-mesh occlusion, which
  prevents selecting faces through geometry behind the clicked mesh.
- Gizmo cleanup: stale selection overlays no longer remain on a previously
  edited mesh when switching to a different target.
- Material-slot tooltip formatting crash fixed (GDScript `%` precedence bug).
- Panel tests: restored compatibility shims for legacy panel helper methods and
  moved settings selection flow to a headless-safe button path.

---

## [0.5.0-dev2] — 2026-04-26

### Changed
- Further modify the dev release pipeline Update readme

## [0.5.0-dev1] — 2026-04-25

---

## [0.4.1] — 2026-04-23

### Fixed
- Scene reload crash — `GoBuildMesh`, `GoBuildFace`, and `GoBuildEdge` were
  missing `@tool` annotations, causing Godot to return placeholder `Resource`
  instances in editor context and crash with "Attempt to call a method on a
  placeholder instance" on every reload
- Mesh data not persisted — `GoBuildFace` extended `RefCounted` (not
  serialisable by Godot) and none of the data fields had `@export`; after a
  save/reload cycle all vertex positions, faces, and UVs were silently lost;
  fixed by changing `GoBuildFace` to extend `Resource` and exporting
  `vertices`, `faces`, and `material_slots` on `GoBuildMesh`
- Derived caches stale after reload — `GoBuildMeshInstance._ready()` now calls
  `rebuild_edges()` before `bake()` so the edge list and coincident-vertex
  groups are always warm on the first frame after a scene reload

### Tests
- 20 new persistence round-trip tests (`go_build_mesh_persistence_test.gd`)
  covering vertex positions, face topology, UV0/UV1, edge rebuild, coincident
  groups, bake integrity, and a regression guard that catches the
  `@tool`/`@export`-missing failure mode directly

---

## [0.4.0] — 2026-04-21

### Added

**UV Editing & Materials (Stage 4, started)**
- Auto UV planar projection — `PlanarProjection.apply(mesh, face_indices, units_per_tile)` projects each selected face onto the plane implied by its dominant normal axis; defaults to 1 unit per texture repeat so checker or metre textures tile according to mesh size; exposed via the Face section of GoBuildPanel and the face right-click context menu; now supports default auto-application after mesh edits (including drag-based editing), live UV updates during deferred preview, and an `Auto UV` panel toggle; 5 unit tests covering dominant-axis projection, tiling span, selection scoping, and no-op guards

---

## [0.2.0] — 2026-04-15

### Added

**Mesh Operations (Stage 3, continued)**
- Delete geometry — `DeleteOperation` with three entry points: `apply_faces`, `apply_edges`, `apply_vertices`; orphaned-vertex compaction with full index remapping after deletion; coincident-group expansion in vertex mode so all split copies of a shared corner are removed together; panel button (enabled in any sub-element mode with a non-empty selection); `Delete` and `X` keyboard shortcuts (pass-through in Object mode so Godot can still delete nodes); right-click context menu items in all three sub-element modes; full undo/redo via `apply_operation`; 24 unit tests
- Merge vertices — `MergeOperation`: collapses all selected vertices (and their coincident partners) to their collective centroid; panel button in Vertex section; right-click context menu; full undo/redo
- Weld vertices — `WeldOperation`: snaps all vertices within a configurable distance threshold together; `apply_weld_by_threshold` performs a full coincident-group compaction pass; panel button; useful for closing seams on imported or subdivided geometry; full undo/redo
- Edge extrude — `EdgeExtrudeOperation`: extrudes any selected edge (boundary or interior) at distance 0, adding a new quad face [va, vb, nb, na] with CCW winding matching the side-face convention of `ExtrudeOperation`; Shift+drag on an axis handle in Edge mode immediately transitions to a translate drag restricted to the two new vertices; works on closed meshes (e.g. a cube) where all edges are interior; 16 unit tests

**Editor UX**
- Show back-faces toggle — opt-in checkbox in the panel (alongside Debug logging) that disables back-face culling on the active mesh while editing; useful for diagnosing flipped normals and inside-out geometry; implemented as surface override materials (`BaseMaterial3D.CULL_DISABLED`) so the exported mesh is never affected; clears automatically when the mesh is deselected or the plugin is disabled
- Panel operation categories — Vertex / Edge / Face / General labelled sections in the operations panel for easier navigation; each section is only populated with buttons relevant to the active sub-element mode
- `mesh_changed` signal on `GoBuildMeshInstance` — emitted after every bake so the panel (and any external listeners) receive up-to-date vertex/edge/face counts without polling

### Fixed
- Weld primitives on generation — `WeldOperation.apply_weld_by_threshold` now calls `rebuild_edges()` even when no vertices are remapped, fixing the 0-edge state that occurred on freshly generated planes
- Vertex snap on viewport-plane handle — snapping with V while dragging the viewport-plane handle now lands at the correct 3D world position (was slightly offset due to a stale centroid)

---

## [0.1.0] — 2026-04-06

First public release. Covers the full foundation, all primitive shape generators, complete sub-element selection and transform, and the first set of mesh operations.

### Added

**Foundation (Stage 0)**
- `EditorPlugin` scaffold with toolbar registration and GoBuildPanel dock
- `GoBuildMesh` internal data model: vertex, edge, and face lists; normals, UVs, material slots; `translate_vertices`, `compute_centroid`, `take_snapshot`/`restore_snapshot`; coincident-vertex groups for correct shared-corner drag behaviour
- `ArrayMesh` bake pipeline: fan triangulation, flat and smooth-group normals, UV0 and UV1
- `GoBuildMeshInstance` — auto-bakes on resource assign
- Undo/redo via `EditorUndoRedoManager`: `apply_operation()` + `restore_and_bake()` pattern
- GdUnit4 test suite covering bake, normals, edges, snapshot/restore, translate, centroid, gizmo helpers, and panel UX
- GitHub Actions CI pipeline (`ci.yml`) — GdUnit4 headless on push/PR
- GitHub Actions release pipeline (`release.yml`) — plugin zip on `v*` tag

**Primitive Shapes (Stage 1)**
- Cube — width, height, depth, subdivisions
- Plane — width, depth, independent XZ subdivisions
- Cylinder — radius, height, sides, optional end caps
- Sphere (UV) — radius, latitude rings, longitude segments
- Cone — radius, height, sides, optional base cap
- Torus — major/minor radius, ring and tube segments
- Staircase — steps, rise/run/width; closed solid
- Arch — outer radius, thickness, angle, segments, depth
- Shape insert toolbar — one-click creation in GoBuildPanel with full undo/redo

**Selection and Transform (Stage 2)**
- `SelectionManager`: mode and element selection state; 28 unit tests
- Edit-mode toolbar (Object / Vertex / Edge / Face) with radio buttons; synced via `mode_changed` signal
- Keyboard shortcuts: 1/2/3/4 for mode switch; W/E/R for Translate/Rotate/Scale
- Viewport gizmos (`GoBuildGizmoPlugin` + `GoBuildGizmo`) — vertex, edge, and face overlays with selected/unselected colour coding
- Click-picking via `PickingHelper`: screen-space vertex/edge picking and Moller-Trumbore face picking; Shift=add, Ctrl=toggle; 11 unit tests
- Box multi-select: left-drag rubber-band rect; Shift=additive, Ctrl=toggle
- Axis translate handles with coincident-vertex expansion
- Planar translate handles (XY/YZ/XZ planes)
- Viewport-plane translate handle
- Rotate handles (ring gizmo per axis)
- Scale handles (axis shafts + solid cube tips)
- Grid snap (Ctrl) using `editors/3d/grid_step` from EditorSettings
- Vertex snap (V) — snaps selection centroid to nearest non-dragged mesh vertex in screen space

**Mesh Operations (Stage 3, initial)**
- Extrude face(s) — `ExtrudeOperation`: per-face-normal extrude, side quads, CCW winding; panel button; 17 unit tests
- Inset face(s) — `InsetOperation`: shrinks selected faces inward with new boundary geometry; full undo/redo
- Flip normals — `FlipNormalsOperation`: reverses winding and UV arrays; panel button, right-click context menu; 15 unit tests
- Shift+drag extrude in Face mode — extrudes at distance 0 then translates; single-step undo
- Right-click context menu — per-mode items (Select All, Extrude, Flip Normals)

---

<!-- New releases are prepended above this line in the format:

## [X.Y.Z] — YYYY-MM-DD
### Added
- ...
### Fixed
- ...
### Changed
- ...
### Removed
- ...

-->


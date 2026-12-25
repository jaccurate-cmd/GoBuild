## Shared visual constants for GoBuild gizmos and picking.
##
## Centralises values that must stay in sync between [GoBuildGizmo],
## [GoBuildGizmoPlugin], and [PickingHelper].  Any change here
## automatically propagates to all consumers.
class_name GoBuildConstants
extends RefCounted

## Scale factor for perspective cameras.
## Calibrated so that base sizes look correct at roughly 5 units from the
## gizmo centroid with the default 75° FOV.
const GIZMO_SCREEN_FACTOR: float = 0.25

## Scale factor for orthographic cameras (fraction of camera.size).
const GIZMO_ORTHO_SCALE: float = 0.10

## Half-size of the vertex cube widget in local mesh space.
const VERTEX_CUBE_HALF: float = 0.03

## Half-width ratio for selected-edge ribbons (relative to VERTEX_CUBE_HALF).
const EDGE_SELECTED_RIBBON_RATIO: float = 0.3

## Half-width ratio for unselected-edge ribbons (relative to VERTEX_CUBE_HALF).
## Used by picking to compute a pick radius; intentionally wider than the
## visual ribbon so edge picking is forgiving.
const EDGE_PICK_RIBBON_RATIO: float = 0.6

## Dash length used when drawing open (boundary) edges, in local mesh space
## before gizmo scaling.  Scaled by the gizmo scale at draw time so the dash
## pattern holds a constant size on screen.
const EDGE_BOUNDARY_DASH_LEN: float = 0.06

## Gap between dashes when drawing open (boundary) edges, in local mesh space
## before gizmo scaling.
const EDGE_BOUNDARY_GAP_LEN: float = 0.04

## Ceiling on the number of dashes drawn for a single open edge.
## The dash size scales down with the camera, so without a cap a long edge
## viewed close up would emit tens of thousands of prisms.  Past this count
## the period is stretched to fit instead, coarsening the pattern.
const EDGE_BOUNDARY_MAX_DASHES: int = 32

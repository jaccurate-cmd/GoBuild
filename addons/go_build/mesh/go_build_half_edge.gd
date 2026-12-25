## A single directed half-edge in a [GoBuildHalfEdgeGraph].
##
## Every interior half-edge runs along one side of one [GoBuildFace], from
## [member origin] to the origin of [member next].  The two half-edges that
## share a geometric edge point in opposite directions and reference each other
## through [member twin].
##
## Boundary half-edges ([member face] == [code]-1[/code]) are synthesised for
## edges with only one adjacent face so that every half-edge has a twin and
## boundary loops can be walked with the same [member next] / [member prev]
## traversal as face loops.
##
## Do not modify this data directly; it is owned by [GoBuildHalfEdgeGraph] and
## rebuilt wholesale by [method GoBuildMesh.rebuild_edges].
@tool
class_name GoBuildHalfEdge
extends RefCounted

## Index into [member GoBuildMesh.vertices] that this half-edge points away from.
var origin: int = -1

## Index into [member GoBuildMesh.faces], or [code]-1[/code] when this is a
## boundary half-edge that borders a hole rather than a face.
var face: int = -1

## Index into [member GoBuildMesh.edges] of the undirected edge this half-edge
## is one side of.  Both twins share the same value.
var edge: int = -1

## Index of the opposing half-edge in [member GoBuildHalfEdgeGraph.half_edges].
## Always set after a successful build; [code]-1[/code] only on the non-manifold
## half-edges recorded in [member GoBuildHalfEdgeGraph.non_manifold_edges].
var twin: int = -1

## Index of the next half-edge travelling around this face (or boundary loop)
## in winding order.
var next: int = -1

## Index of the previous half-edge travelling around this face (or boundary
## loop) in winding order.
var prev: int = -1


## Returns [code]true[/code] when this half-edge borders a hole instead of a
## face, i.e. it is one of the synthesised boundary half-edges.
func is_boundary() -> bool:
	return face == -1

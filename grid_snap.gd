class_name GridSnap
extends RefCounted
## Editor-only helper: snaps a node so that a footprint of `size_tiles` tiles lands exactly on the tile grid.
##
## An odd number of tiles across means the node's centre sits on a tile centre; an even number means it sits
## on a tile corner (same rules the Lever, PressurePlate, ArrowTarget and LevelGoal already follow).
##   1x1 -> tile centre in x and y   (ArrowShooter, closed Door is 1x3 -> tile centre in x and y)
##   1x2 -> tile centre in x, corner in y   (Torch)


# The snapped position for a node whose footprint is `size_tiles` tiles
static func snap(pos: Vector2, size_tiles: Vector2i, grid: float) -> Vector2:
	var half := grid * 0.5
	var x := snappedf(pos.x - half, grid) + half if size_tiles.x % 2 == 1 else snappedf(pos.x, grid)
	var y := snappedf(pos.y - half, grid) + half if size_tiles.y % 2 == 1 else snappedf(pos.y, grid)
	return Vector2(x, y)


# Moves `node` onto the grid. Does nothing for the root of the scene being edited: when an object's own scene is
# open its root has to stay at the origin (every instance would otherwise be offset by it).
static func apply(node: Node2D, size_tiles: Vector2i, grid: float) -> void:
	if not node.is_inside_tree() or node.get_tree().edited_scene_root == node:
		return
	var snapped_pos := snap(node.position, size_tiles, grid)
	if not node.position.is_equal_approx(snapped_pos):
		node.position = snapped_pos

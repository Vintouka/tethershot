@tool
class_name PhysicsPlatform
extends PhysicsTileBody
## A stone or wooden platform that is a physics object (a RigidBody2D), sized in whole tiles.
##
## It is NOT a TileMapLayer: tiles can't be physics bodies, so the tileset art is drawn straight from the sheet, one 32 px
## cell at a time, and the collision is one rectangle covering the whole platform.
##
## Rotation is NOT locked (unlike PushableBlock): the platform tips, tumbles and settles under physics, and the art, the
## collision rectangle, ropes tied to it and arrows stuck in it all turn with it. A little angular damping (set in the
## scenes) stops it from spinning forever.
##
## Resizing: `size_tiles` is a whole number of tiles, so it always lands on the grid. The smallest size depends on the art:
##   WOOD  2x1  (a one tile tall beam: the 4x1 strip in the middle of woodplatform.png, with end caps)
##   STONE 2x2  (platform.png has no one tile thick piece)
##
## Sheet layout (both images are 6x3 cells of 32 px; cell = column, row):
##   Frame     corners (0,0) (5,0) (0,2) (5,2), top edge (1..4,0), bottom edge (1..4,2), sides (0,1) (5,1).
##             The edge pieces repeat along the platform. Taller platforms repeat the middle row (row 1).
##   Wood beam (1,1) left end, (2,1) (3,1) middle, (4,1) right end. Used when the platform is one tile tall.
##   Stone     the middle of the sheet, (1..4,1), is empty, so the inside of a platform more than 2 tiles tall is filled with
##             the bricks of TileSetInner.png (the same brick size) drawn underneath.

const STONE_SHEET := preload("res://image_assets/platform.png")
const WOOD_SHEET := preload("res://image_assets/woodplatform.png")
const STONE_FILL := preload("res://image_assets/TileSetInner.png")   # 4x4 cells of 32 px
const SHEET_CELL := 32.0   # size of one cell in the images (the art is always drawn at one cell per tile)
const STONE_MIN := Vector2i(2, 2)
const WOOD_MIN := Vector2i(2, 1)
const MAX_TILES := 64

## Width and height in tiles (never below the minimum for the substance: 2x1 for wood, 2x2 for stone).
@export var size_tiles := Vector2i(4, 2):
	set(value):
		size_tiles = value
		_refresh()


# The size that is actually used: size_tiles, kept between the minimum and MAX_TILES
func _footprint_tiles() -> Vector2i:
	var minimum := STONE_MIN if substance == Substance.STONE else WOOD_MIN
	return size_tiles.clamp(minimum, Vector2i(MAX_TILES, MAX_TILES))


func _ready() -> void:
	super()
	_normalize()


func _refresh() -> void:
	if is_node_ready() and _normalize():
		return   # the setter has run again with the corrected size and refreshed everything
	super()


# Writes the size that is really in use back to size_tiles (e.g. a wooden 4x1 becomes 4x2 when switched to stone).
# Returns true if it had to change it.
func _normalize() -> bool:
	var effective := _footprint_tiles()
	if size_tiles == effective:
		return false
	size_tiles = effective
	return true


func _draw() -> void:
	var tiles := _footprint_tiles()
	var stone := substance == Substance.STONE
	var sheet := STONE_SHEET if stone else WOOD_SHEET
	var origin := -Vector2(tiles) * grid_size * 0.5
	var cell := Vector2(grid_size, grid_size)
	for y in tiles.y:
		for x in tiles.x:
			var dst := Rect2(origin + Vector2(x, y) * grid_size, cell)
			# The stone sheet is empty in the middle of its middle row: bricks go underneath the interior cells
			if stone and x > 0 and x < tiles.x - 1 and y > 0 and y < tiles.y - 1:
				var n := posmod(hash(Vector2i(x, y)), 16)
				var fill_src := Rect2(Vector2(n % 4, n >> 2) * SHEET_CELL, Vector2(SHEET_CELL, SHEET_CELL))
				draw_texture_rect_region(STONE_FILL, dst, fill_src)
			var atlas := _atlas_cell(x, y, tiles)
			draw_texture_rect_region(sheet, dst, Rect2(Vector2(atlas) * SHEET_CELL, Vector2(SHEET_CELL, SHEET_CELL)))


# Which cell of the sheet goes at tile (x, y) of a platform that is `tiles` big
func _atlas_cell(x: int, y: int, tiles: Vector2i) -> Vector2i:
	var last_x := tiles.x - 1
	if tiles.y == 1:
		# One tile tall wooden beam: end caps and the two middle cells, alternating
		if x == 0:
			return Vector2i(1, 1)
		if x == last_x:
			return Vector2i(4, 1)
		return Vector2i(2 + (x - 1) % 2, 1)
	var col := 0
	if x == last_x:
		col = 5
	elif x > 0:
		col = 1 + (x - 1) % 4
	var row := 1
	if y == 0:
		row = 0
	elif y == tiles.y - 1:
		row = 2
	return Vector2i(col, row)

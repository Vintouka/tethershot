class_name MenuScrollBackground
extends Node2D
## Endless right-to-left scrolling backdrop for the main menu: ceiling, wall tiles, wall torches and a floor
## (no characters or objects). Everything slides to the left, so it reads as the camera drifting right.
##
## It is built at runtime from the same tileset / torch scene / terrain script the levels use, and every
## part of it repeats every PERIOD_TILES columns, so the loop has no visible seam.

const TILE := 32
## The pattern repeats every this many tile columns (a multiple of 4 for the floor/ceiling edge rows, and of TORCH_SPACING_TILES).
const PERIOD_TILES := 32
## Extra columns kept on each side of the screen, so the darkening at the ends of the strip never shows.
const PAD_TILES := 4
const TORCH_SPACING_TILES := 16
const TORCH_FIRST_COL := 6
const FLOOR_DEPTH := 7
## Rows of ceiling fill drawn above the screen, so the darkening isn't cut off at the top edge.
const CEILING_OVERSCAN := 4

const WORLD_TILESET: TileSet = preload("res://tilesets/world_tileset.tres")
const TORCH_SCENE: PackedScene = preload("res://objects/torch.tscn")
const TERRAIN_SCRIPT: Script = preload("res://levels/terrain.gd")

## How fast the world scrolls to the left, in pixels per second (negative scrolls the other way).
@export_range(-600.0, 600.0, 1.0, "suffix:px/s") var scroll_speed := 60.0
## Row (counted in 32px tiles from the top of the screen) where the floor's surface sits.
@export var floor_top_row := 19
## How many tile rows tall the ceiling is on screen (0 = no ceiling).
@export_range(0, 8) var ceiling_rows := 4
## How many tiles above the floor the torches hang (their centre).
@export var torch_height_above_floor := 6
## Tint on the wall tiles; darker keeps the menu text easy to read. Use white for the plain level look.
@export var wall_tint := Color(0.65, 0.65, 0.72)
## Seed for the wall's tile variation (1337 matches the levels).
@export var random_seed := 1337

var _strip: Node2D
var _offset := 0.0

## Scroll position shared by every instance, so the backdrop carries on from where the previous
## screen left off instead of restarting when the menu changes.
static var _shared_offset := 0.0


func _ready() -> void:
	_offset = _shared_offset
	# Wide enough for any window shape the stretch settings could show
	var view_width := maxf(get_viewport().get_visible_rect().size.x, 1920.0)
	var cols := PERIOD_TILES + ceili(view_width / TILE) + 1 + PAD_TILES * 2

	_strip = Node2D.new()
	_strip.name = "Strip"
	add_child(_strip)

	# Draw order inside the strip (all on the same z level): wall, then torches, then floor and ceiling
	_build_wall(cols)
	_build_torches(cols)
	_build_floor(cols)
	if ceiling_rows > 0:
		_build_ceiling(cols)
	_apply_offset()


func _process(delta: float) -> void:
	_offset = fposmod(_offset + scroll_speed * delta, float(PERIOD_TILES * TILE))
	_shared_offset = _offset
	_apply_offset()


func _apply_offset() -> void:
	# The visible window starts PAD_TILES columns in and slides along one period, then jumps back
	# to where it started: the strip looks identical there, so the jump can't be seen.
	_strip.position.x = -(PAD_TILES * TILE + _offset)


func _new_layer(layer_name: String) -> TileMapLayer:
	var layer := TileMapLayer.new()
	layer.name = layer_name
	layer.tile_set = WORLD_TILESET
	layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layer.collision_enabled = false   # purely visual
	return layer


# Gives a layer the levels' depth-darkening (tiles further from an open edge get darker) and adds it
func _add_terrain(layer: TileMapLayer) -> void:
	layer.set_script(TERRAIN_SCRIPT)
	layer.set("max_depth", 3)
	layer.set("darkest", 0.2)
	_strip.add_child(layer)   # (its _ready works out the darkness, now that the tiles are placed)


# Dark brick wall: the same random 4x4 block of tiles the levels' Background layer uses
func _build_wall(cols: int) -> void:
	var wall := _new_layer("Wall")
	wall.modulate = wall_tint
	for x in cols:
		var column := posmod(x, PERIOD_TILES)   # repeat the variation every period
		for y in floor_top_row + 1:
			var pick := posmod(hash(Vector3i(column, y, random_seed)), 16)
			wall.set_cell(Vector2i(x, y), 0, Vector2i(2 + (pick & 3), 2 + (pick >> 2)))
	_strip.add_child(wall)


func _build_torches(cols: int) -> void:
	var torches := Node2D.new()
	torches.name = "Torches"
	_strip.add_child(torches)

	var y := (floor_top_row - torch_height_above_floor) * TILE
	var index := 0
	var col := TORCH_FIRST_COL
	while col < cols:
		var torch := TORCH_SCENE.instantiate() as Torch
		torch.position = Vector2((col + 0.5) * TILE, y)
		torch.z_index = 0               # the scene's own -1 would sink it behind the menu's backdrop
		torch.cuts_ropes = false        # there are no ropes in the menu
		torch.start_frame = index % 2   # neighbours flicker out of step
		torches.add_child(torch)
		index += 1
		col += TORCH_SPACING_TILES


# Floor: top-edge row (cycling through its 4 tiles) over the stone fill, darkening with depth like the levels
func _build_floor(cols: int) -> void:
	var floor_layer := _new_layer("Floor")
	for x in cols:
		floor_layer.set_cell(Vector2i(x, floor_top_row), 0, Vector2i(2 + posmod(x, 4), 1))
		for y in range(floor_top_row + 1, floor_top_row + FLOOR_DEPTH):
			floor_layer.set_cell(Vector2i(x, y), 1, Vector2i(1, 1))
	_add_terrain(floor_layer)


# Ceiling: the floor turned upside down. Its bottom-edge row (the tileset's row 6) hangs over the stone fill,
# which darkens the further it is from that edge.
func _build_ceiling(cols: int) -> void:
	var ceiling_layer := _new_layer("Ceiling")
	var edge_row := ceiling_rows - 1
	for x in cols:
		ceiling_layer.set_cell(Vector2i(x, edge_row), 0, Vector2i(2 + posmod(x, 4), 6))
		for y in range(-CEILING_OVERSCAN, edge_row):
			ceiling_layer.set_cell(Vector2i(x, y), 1, Vector2i(1, 1))
	_add_terrain(ceiling_layer)

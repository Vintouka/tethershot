@tool
class_name SpikeStrip
extends Node2D
## A strip of up-pointing spikes you can stretch sideways. It looks and behaves like painted spike tiles (SpikeLayer):
## the strip is `length_tiles` tiles wide and 1 tile tall, every tile of it is deadly to the player, and arrows and ropes
## pass straight through it.
##
## Unlike a SpikeLayer it is an ordinary node, so it can be moved, rotated, put in its own scene, or ridden along on a
## moving platform (see Attach). The deadly area follows the node's transform, so rotate it 180 degrees for ceiling spikes
## or 90 / -90 for wall spikes.
##
## The art is the up-pointing spike tile of SpikesUp.png (cell 1,0 of the sheet; the four up tiles are identical).
## The node's origin is the centre of the strip, so an odd number of tiles puts it on a tile centre and an even number
## on a tile corner (see GridSnap).

const SHEET := preload("res://image_assets/SpikesUp.png")
const SHEET_CELL := 32.0                # size of one cell in the image (always drawn at one cell per tile)
const UP_CELL := Vector2(1.0, 0.0)      # which cell of the sheet is the up-pointing spike
const MAX_TILES := 128

## How many tiles wide the strip is.
@export_range(1, 128, 1, "or_greater", "suffix:tiles") var length_tiles := 3:
	set(value):
		length_tiles = clampi(value, 1, MAX_TILES)
		_refresh()

## Shrinks each spike tile's deadly area by this many pixels on every side (same as SpikeLayer.hit_inset).
@export_range(0.0, 15.0, 0.5, "suffix:px") var hit_inset := 0.0

@export_group("Editor")
## Editor only: dragging the node snaps it to the tile grid.
@export var snap_to_grid := true:
	set(value):
		snap_to_grid = value
		_snap()
@export var grid_size := 32.0:
	set(value):
		grid_size = maxf(value, 1.0)
		_refresh()

var _cell_shape := RectangleShape2D.new()


func _ready() -> void:
	queue_redraw()
	if Engine.is_editor_hint():
		set_notify_transform(true)
		set_physics_process(false)
		_snap()
		return
	process_physics_priority = 50   # after the player has moved this frame (the player runs at 0), like SpikeLayer


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint():
		_snap()


func _refresh() -> void:
	if not is_node_ready():
		return
	_snap()
	queue_redraw()


# The footprint in tiles, turned on its side when the strip is rotated a quarter turn (so wall spikes snap properly)
func _footprint() -> Vector2i:
	var quarter_turns := roundi(rotation / (PI * 0.5))
	return Vector2i(1, length_tiles) if quarter_turns % 2 != 0 else Vector2i(length_tiles, 1)


func _snap() -> void:
	if Engine.is_editor_hint() and snap_to_grid and is_inside_tree():
		GridSnap.apply(self, _footprint(), grid_size)


func _draw() -> void:
	var origin := Vector2(-length_tiles * grid_size * 0.5, -grid_size * 0.5)
	var src := Rect2(UP_CELL * SHEET_CELL, Vector2(SHEET_CELL, SHEET_CELL))
	for i in length_tiles:
		draw_texture_rect_region(SHEET, Rect2(origin + Vector2(i * grid_size, 0.0), Vector2(grid_size, grid_size)), src)


func _physics_process(_delta: float) -> void:
	_cell_shape.size = Vector2.ONE * grid_size - Vector2.ONE * hit_inset * 2.0
	for node in get_tree().get_nodes_in_group(&"player"):
		var body := node as CharacterBody2D
		if body != null and not body.is_queued_for_deletion() and _touches_spikes(body):
			_kill(body)


# True if any of the body's collision shapes overlaps one of the strip's spike tiles
func _touches_spikes(body: CharacterBody2D) -> bool:
	var strip_xf := global_transform
	var origin_x := -length_tiles * grid_size * 0.5
	for child in body.get_children():
		var col := child as CollisionShape2D
		if col == null or col.disabled or col.shape == null:
			continue
		var xf := col.global_transform
		# The shape's bounding box in the strip's own space: only the tiles under it need checking
		var bounds := (strip_xf.affine_inverse() * xf) * col.shape.get_rect()
		if bounds.end.y < -grid_size * 0.5 or bounds.position.y > grid_size * 0.5:
			continue
		var first := clampi(floori((bounds.position.x - origin_x) / grid_size), 0, length_tiles - 1)
		var last := clampi(floori((bounds.end.x - origin_x) / grid_size), 0, length_tiles - 1)
		for i in range(first, last + 1):
			var cell_xf := strip_xf * Transform2D(0.0, Vector2(origin_x + (i + 0.5) * grid_size, 0.0))
			if col.shape.collide(xf, _cell_shape, cell_xf):
				return true
	return false


func _kill(body: CharacterBody2D) -> void:
	if body.has_method(&"die"):
		body.die()
	elif body.has_method(&"hit_by_projectile"):
		body.hit_by_projectile(self)

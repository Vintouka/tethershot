class_name SpikeLayer
extends TileMapLayer
## A tile layer of spikes. Paint spikes on it from the SpikesUp tileset source (source 5 of world_tileset.tres):
## any tile of that source on this layer kills the player when touched, which restarts the level.
##
## The spike tiles have no collision (the player walks into them, not onto them), so this layer checks the
## player's own collision shape against every spike tile it overlaps. Standing on top of a spike tile's
## neighbour, or brushing past its edge, is safe: the shapes have to overlap.
##
## Only the player is hurt. Arrows and ropes pass through spikes.

## The tileset source that counts as spikes (SpikesUp.png is source 5 in world_tileset.tres).
@export var spike_source_id := 5
## Shrinks each spike tile's deadly area by this many pixels on every side (0 = the whole tile is deadly).
@export_range(0.0, 15.0, 0.5, "suffix:px") var hit_inset := 0.0

var _cell_shape := RectangleShape2D.new()


func _ready() -> void:
	process_physics_priority = 50   # after the player has moved this frame (the player runs at 0)


func _physics_process(_delta: float) -> void:
	if tile_set == null:
		return
	_cell_shape.size = Vector2(tile_set.tile_size) - Vector2.ONE * hit_inset * 2.0
	for node in get_tree().get_nodes_in_group(&"player"):
		var body := node as CharacterBody2D
		if body != null and not body.is_queued_for_deletion() and _touches_spikes(body):
			_kill(body)


# True if any of the body's collision shapes overlaps a spike tile
func _touches_spikes(body: CharacterBody2D) -> bool:
	for child in body.get_children():
		var col := child as CollisionShape2D
		if col == null or col.disabled or col.shape == null:
			continue
		var xf := col.global_transform
		var bounds := xf * col.shape.get_rect()   # the shape's bounding box in the world: only the tiles under it need checking
		var first := local_to_map(to_local(bounds.position))
		var last := local_to_map(to_local(bounds.end))
		for x in range(mini(first.x, last.x), maxi(first.x, last.x) + 1):
			for y in range(mini(first.y, last.y), maxi(first.y, last.y) + 1):
				var cell := Vector2i(x, y)
				if get_cell_source_id(cell) != spike_source_id:
					continue
				var cell_xf := global_transform * Transform2D(0.0, map_to_local(cell))
				if col.shape.collide(xf, _cell_shape, cell_xf):
					return true
	return false


func _kill(body: CharacterBody2D) -> void:
	if body.has_method(&"die"):
		body.die()
	elif body.has_method(&"hit_by_projectile"):
		body.hit_by_projectile(self)

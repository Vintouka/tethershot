@tool
class_name PushableBlock
extends PhysicsTileBody
## A 2x2 tile block the player can push. Stone or wood (`substance`).
##
## It is a RigidBody2D, so it falls, slides, rests on other objects, presses pressure plates and arrows stick into it
## and ride along with it. Its rotation is NOT locked: it can tip and tumble under physics, and ropes tied to it turn it.
## Art: 2x2stoneblock.png / 2x2woodblock.png (64x64, drawn at exactly 2x2 tiles).

const STONE_TEXTURE := preload("res://image_assets/2x2stoneblock.png")
const WOOD_TEXTURE := preload("res://image_assets/2x2woodblock.png")
const TILES := Vector2i(2, 2)


func _footprint_tiles() -> Vector2i:
	return TILES


func _draw() -> void:
	var texture := STONE_TEXTURE if substance == Substance.STONE else WOOD_TEXTURE
	var size := Vector2(TILES) * grid_size
	draw_texture_rect(texture, Rect2(-size * 0.5, size), false)

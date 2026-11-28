@tool
class_name Lever
extends StaticBody2D
## A floor-mounted lever that flips left/right, any number of times.
## Footprint: 3x2 tiles (96x64 px) centered on the node. The art is mounted on the floor, so the floor is
## 32 px below the node center (put the node on a tile center in x and on a tile corner in y).
##
## It is a trigger, like ArrowTarget: it has `trigger_changed(active)` and `active`, so it can go in
## LevelGoal.triggers (or any other mechanism that watches triggers). `active` is true while the lever is
## on `active_side`.
##
## What flips it:
##   - The player, with the interact key, while standing next to it (it toggles).
##   - Arrows push it AWAY from where they came from: shoot from the left and it goes right (or stays right).
##     To bring it back left you have to shoot from the right. Arrows always bounce off it, never stick.
##   - Code can call toggle() / set_side().
##
## Its hitbox (for arrows) is only the outer quarter of the tile it is flipped towards: 8x48 px, on the floor.
##
## Physics: the lever lives on its own physics layer (LEVER_LAYER) and scans nothing, so pushable blocks, platforms and the
## player (which all use layer 1) pass straight through it. Arrows hit it with a ray, and Arrow.hit_mask includes this layer.

enum LeverSide { LEFT, RIGHT }

signal trigger_changed(active: bool)
signal flipped(side: LeverSide)

const SHEET_LR := preload("res://image_assets/LeverLR.png")   # left rest -> right rest, 9 frames
const SHEET_RL := preload("res://image_assets/LeverRL.png")   # right rest -> left rest, 9 frames
const FRAME_SIZE := Vector2(96, 64)
const FRAME_COUNT := 9
const FLIP_FPS := 20.0
const MIN_PUSH_SPEED := 10.0     # an arrow flying (almost) straight up/down has no left/right to push with
const HITBOX_CENTER_X := 12.0    # the hitbox is the outer quarter of the tile the lever is flipped towards (x from 8 to 16)
const HITBOX_CENTER_Y := 12.0     # center of a 48 px hitbox standing on the floor (32 px below the node)
const LEVER_LAYER := 2            # physics layer 2: only arrows (rays) look at it, nothing physical collides with it

## Which way the lever points when the level starts.
@export var start_side: LeverSide = LeverSide.LEFT:
	set(value):
		start_side = value
		if is_node_ready() and _side < 0:
			_show_pose(value)

## Which side counts as "on" for whatever is watching this lever.
@export var active_side: LeverSide = LeverSide.RIGHT

## Input action that flips the lever while the player is next to it.
@export var interact_action: StringName = &"interact"

## What an arrow leaves with after hitting the lever: sideways speed (away from the lever) and upward speed, px/s.
## It loses nearly all of its speed, so it lands only a tile or two away.
@export var bounce_speed := Vector2(130.0, 140.0)

## Editor only: dragging the node snaps it to the tile grid (x lands on a tile center, y on a tile corner,
## because the footprint is 3 tiles wide and 2 tall).
@export var snap_to_grid := true
@export var grid_size := 32.0

var _side: int = -1             # -1 until _ready, so that start_side is used before then (LevelGoal may read `active` first)
var _player_inside := false

# The side the lever is on now
var current_side: LeverSide:
	get:
		return (start_side if _side < 0 else _side) as LeverSide

# True while the lever is on `active_side` (this is what LevelGoal reads)
var active: bool:
	get:
		return current_side == active_side


func _ready() -> void:
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite != null and sprite.sprite_frames == null:
		sprite.sprite_frames = _build_frames()

	if Engine.is_editor_hint():
		set_notify_transform(true)
		_show_pose(start_side)
		return

	# Enforced here as well as in lever.tscn, so a level that overrides the layers still can't make it block things
	collision_layer = LEVER_LAYER
	collision_mask = 0

	_side = start_side
	_show_pose(start_side)
	add_to_group(&"lever")   # the player checks this group, so that interacting with a lever beats picking up an arrow

	var zone := get_node_or_null("PlayerZone") as Area2D
	if zone != null:
		zone.body_entered.connect(_on_zone_body_entered)
		zone.body_exited.connect(_on_zone_body_exited)

	# The hitbox is only there for arrows: the player walks straight through it
	_ignore_player_collision.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and snap_to_grid:
		var half := grid_size * 0.5
		var snapped_pos := Vector2(snappedf(position.x - half, grid_size) + half, snappedf(position.y, grid_size))
		if not position.is_equal_approx(snapped_pos):
			position = snapped_pos


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not _player_inside or not InputMap.has_action(interact_action):
		return
	if event.is_action_pressed(interact_action):
		get_viewport().set_input_as_handled()
		toggle()


# --- Flipping ----------------------------------------------------------------

# True if pressing the interact key right now would flip the lever (the player checks this before picking up arrows)
func can_interact() -> bool:
	return _player_inside


# Puts the lever on `new_side`. Does nothing if it is already there.
func set_side(new_side: LeverSide, animate := true) -> void:
	if new_side == current_side:
		return
	_side = new_side
	_apply_hitbox(new_side)
	Sfx.play(&"lever", global_position)
	if animate:
		_play_flip(new_side)
	else:
		_show_pose(new_side)
	flipped.emit(new_side)
	trigger_changed.emit(active)


func toggle() -> void:
	set_side(LeverSide.LEFT if current_side == LeverSide.RIGHT else LeverSide.RIGHT)


# --- Arrows -------------------------------------------------------------------

# Arrow.gd calls this on whatever it hits. The lever goes the way the arrow was travelling.
func hit_by_projectile(projectile) -> void:
	var arrow_velocity = projectile.get(&"velocity")
	if not (arrow_velocity is Vector2):
		return
	# LEFT/RIGHT are in the lever's own space, so a rotated/flipped lever (e.g. upside-down) has them swapped
	# in world space. Convert the arrow's world velocity into local space before picking a side.
	var local_velocity: Vector2 = global_transform.basis_xform_inv(arrow_velocity)
	if absf(local_velocity.x) < MIN_PUSH_SPEED:
		return
	set_side(LeverSide.RIGHT if local_velocity.x > 0.0 else LeverSide.LEFT)


# Arrow.gd asks for this instead of sticking, if the thing it hit has it: the velocity the arrow bounces off with.
# `normal` is the surface it hit. It is thrown away from the lever, and hops up a little.
func bounce_velocity(incoming: Vector2, normal: Vector2) -> Vector2:
	var away := signf(normal.x)
	if absf(normal.x) < 0.1:   # hit the top: carry on the way it was going
		away = signf(incoming.x) if incoming.x != 0.0 else 1.0
	return Vector2(away * bounce_speed.x, -bounce_speed.y)


# --- Player ---------------------------------------------------------------------

func _on_zone_body_entered(body: Node2D) -> void:
	if body.is_in_group(&"player"):
		_player_inside = true


func _on_zone_body_exited(body: Node2D) -> void:
	if body.is_in_group(&"player"):
		_player_inside = false


func _ignore_player_collision() -> void:
	for node in get_tree().get_nodes_in_group(&"player"):
		if node is PhysicsBody2D:
			node.add_collision_exception_with(self)


# --- Art and hitbox -------------------------------------------------------------

# Shows the resting pose for `side` with no animation
func _show_pose(side: LeverSide) -> void:
	_apply_hitbox(side)
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null:
		return
	sprite.stop()
	sprite.animation = &"right" if side == LeverSide.RIGHT else &"left"
	sprite.frame = 0


# Plays the flip animation towards `side` (it stays on its last frame, which is the new resting pose)
func _play_flip(side: LeverSide) -> void:
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite != null:
		sprite.play(&"to_right" if side == LeverSide.RIGHT else &"to_left")


# Moves the arrow hitbox to the outer quarter of the tile the lever is flipped towards
func _apply_hitbox(side: LeverSide) -> void:
	var shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape != null:
		shape.position = Vector2(HITBOX_CENTER_X if side == LeverSide.RIGHT else -HITBOX_CENTER_X, HITBOX_CENTER_Y)


func _build_frames() -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	_add_animation(frames, &"to_right", SHEET_LR, FRAME_COUNT)   # left rest -> right rest
	_add_animation(frames, &"to_left", SHEET_RL, FRAME_COUNT)    # right rest -> left rest
	_add_animation(frames, &"left", SHEET_LR, 1)                 # LR frame 0 is the left rest pose
	_add_animation(frames, &"right", SHEET_RL, 1)                # RL frame 0 is the right rest pose
	return frames


func _add_animation(frames: SpriteFrames, anim: StringName, sheet: Texture2D, count: int) -> void:
	frames.add_animation(anim)
	frames.set_animation_loop(anim, false)
	frames.set_animation_speed(anim, FLIP_FPS)
	for i in count:
		var tex := AtlasTexture.new()
		tex.atlas = sheet
		tex.region = Rect2(FRAME_SIZE.x * i, 0, FRAME_SIZE.x, FRAME_SIZE.y)
		frames.add_frame(anim, tex)

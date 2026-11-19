@tool
class_name ArrowTarget
extends StaticBody2D
## A trigger that turns on when an arrow hits it (Arrow calls hit_by_projectile on what it hits).
## Footprint: 2x2 tiles (64x64 px) centred on the node. The hitbox (7.68 x 28.8 px) is flush with the
## mounting side, so put the node centre 32 px away from the wall it is mounted on.

signal trigger_changed(active: bool)

enum MountSide { RIGHT, LEFT, FLOOR, CEILING }

## The surface the target is mounted on. Flips/rotates the art and the hitbox together.
@export var side: MountSide = MountSide.RIGHT:
	set(value):
		side = value
		_apply_side()

## 0 = stays on forever once hit. Otherwise it switches itself off again after this many seconds.
@export var reset_time := 0.0

## How fast the hit animation plays (1 = the speed it was drawn at, 2 = twice as fast).
@export var hit_animation_speed := 2.0

## Editor only: dragging the node snaps it to the tile grid.
@export var snap_to_grid := true
@export var grid_size := 32.0

const HITBOX_OFFSET := 28.16   # hitbox centre, from the node centre towards the mounting wall: 32 - 7.68 / 2, so its back edge is flush with the wall (the hitbox itself is 7.68 x 28.8 px, set in arrow_target.tscn)

var active := false:
	set(value):
		if value == active:
			return
		active = value
		trigger_changed.emit(active)

const ANIMATION := &"gif"   # the target's art: frame 0 is the resting pose, the rest is the "hit" animation

var _hit_count := 0
var _arrows: Array = []   # the arrows currently stuck in this target; it untriggers once they are all gone


func _ready() -> void:
	_apply_side()
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite != null and sprite.sprite_frames != null and sprite.sprite_frames.has_animation(ANIMATION) \
			and not Engine.is_editor_hint():
		sprite.sprite_frames.set_animation_loop(ANIMATION, false)   # play once, then hold the last frame
	_show_rest_pose()
	if Engine.is_editor_hint():
		set_notify_transform(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and snap_to_grid:
		var snapped_pos := position.snapped(Vector2(grid_size, grid_size))
		if not position.is_equal_approx(snapped_pos):
			position = snapped_pos


# The art is drawn with the target on the right. The sprite is flipped/rotated for the other sides, and the
# hitbox is moved/rotated to match. Nothing is ever given a negative scale, which physics shapes don't like.
func _apply_side() -> void:
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	var shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if sprite == null or shape == null:
		return
	match side:
		MountSide.RIGHT:
			sprite.flip_h = false
			sprite.rotation_degrees = 0.0
			shape.position = Vector2(HITBOX_OFFSET, 0)
			shape.rotation_degrees = 0.0
		MountSide.LEFT:
			sprite.flip_h = true          # mirrored, so the art stays upright
			sprite.rotation_degrees = 0.0
			shape.position = Vector2(-HITBOX_OFFSET, 0)
			shape.rotation_degrees = 0.0
		MountSide.FLOOR:
			sprite.flip_h = false
			sprite.rotation_degrees = 90.0    # right -> down
			shape.position = Vector2(0, HITBOX_OFFSET)
			shape.rotation_degrees = 90.0
		MountSide.CEILING:
			sprite.flip_h = false
			sprite.rotation_degrees = -90.0   # right -> up
			shape.position = Vector2(0, -HITBOX_OFFSET)
			shape.rotation_degrees = 90.0


func hit_by_projectile(arrow) -> void:
	_track_arrow(arrow)
	if not active:
		active = true
		Sfx.play(&"target_hit", global_position)
		_play_hit_animation()
	if reset_time > 0.0:
		_hit_count += 1
		var this_hit := _hit_count
		await get_tree().create_timer(reset_time).timeout
		if this_hit == _hit_count:   # not hit again in the meantime
			_deactivate()


# Remembers an arrow that stuck into the target. Arrows that stick ride along as children of what they hit, and
# picking one up frees it, so the target just waits for each of them to leave the scene.
func _track_arrow(arrow) -> void:
	if not (arrow is Node) or _arrows.has(arrow):
		return
	_arrows.append(arrow)
	arrow.tree_exited.connect(_on_arrow_removed, CONNECT_ONE_SHOT)


# An arrow left the scene (picked up, or expired). Once none are left in the target, it untriggers.
func _on_arrow_removed() -> void:
	if not is_inside_tree():
		return   # the whole level is being torn down
	_arrows = _arrows.filter(func(a): return is_instance_valid(a) and a.is_inside_tree())
	if _arrows.is_empty():
		_deactivate()


func _deactivate() -> void:
	_arrows.clear()
	if not active:
		return
	active = false
	_play_untrigger_animation()


# Plays the hit animation backwards, back to the resting pose (frame 0), where it stays
func _play_untrigger_animation() -> void:
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(ANIMATION):
		return
	var last := sprite.sprite_frames.get_frame_count(ANIMATION) - 1
	if last <= 0 or sprite.frame == 0:
		_show_rest_pose()
		return
	sprite.animation = ANIMATION
	sprite.speed_scale = hit_animation_speed
	sprite.play(ANIMATION, -1.0)
	# The last frame is held for a full second in the art, so don't wait on it: start from the frame before it
	# (or from wherever the forward animation had got to, if it was cut short)
	sprite.frame = mini(sprite.frame, last - 1)


# Plays the art once from the start; it stays on its last frame afterwards
func _play_hit_animation() -> void:
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(ANIMATION):
		return
	sprite.animation = ANIMATION
	sprite.speed_scale = hit_animation_speed
	sprite.play(ANIMATION, 1.0)
	# Frame 0 is the resting pose, which the target is already showing, and the art holds it for 0.3 s before
	# the next frame. Start on frame 1 so the reaction is immediate. (If it was still reversing, it just turns
	# around from the frame it was on.)
	if sprite.sprite_frames.get_frame_count(ANIMATION) > 1 and sprite.frame == 0:
		sprite.frame = 1


# The un-shot look: the first frame, not animating
func _show_rest_pose() -> void:
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(ANIMATION):
		return
	sprite.stop()
	sprite.animation = ANIMATION
	sprite.frame = 0

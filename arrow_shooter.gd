@tool
class_name ArrowShooter
extends StaticBody2D
## A wall-mounted arrow shooter. Footprint: 1x1 tile (32x32 px), centred on the node (tile centre in x and y).
## It is solid (the player can't walk through it, arrows stick in it) and it only ever shoots normal arrows.
##
## The art (ARROWSHOOTER.png) is a plus shape: the centre cell is unused and each of the four neighbouring cells
## is the shooter facing that way, so `direction` just picks the cell.
##
## Shooting:
##   - interval > 0: shoots a normal arrow every `interval` seconds while it is enabled.
##   - interval = 0: no timer. It shoots exactly once each time its triggers activate (and `start_enabled`
##     is ignored). Turn on `shoot_on_deactivate` to also shoot when they deactivate again.
##
## Triggers (levers, pressure plates, arrow targets, LogicTriggers...). All listed triggers must be active
## ("AND"); use a LogicTrigger in front of the shooter for OR / XOR / NOT.
##   start_enabled = true  : shoots from the start; ACTIVE triggers switch it OFF.
##   start_enabled = false : silent from the start;  ACTIVE triggers switch it ON.
## (With no triggers it simply stays in its start state.)
##
## Shooter arrows are real arrows: they stick into walls, doors and the player (which restarts the level), the
## player can pick up the ones stuck in walls, and rope-cutting and levers work on them like any other arrow.

enum Direction { UP, RIGHT, DOWN, LEFT }

const SHEET := preload("res://image_assets/ARROWSHOOTER.png")
const DIRECTION_VECTORS: Array[Vector2] = [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
# Which of the 3x3 cells of the sheet shows the shooter facing each Direction (centre cell is unused)
const DIRECTION_CELLS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 1), Vector2i(1, 2), Vector2i(0, 1)]

## The way the arrows leave the shooter.
@export var direction: Direction = Direction.RIGHT:
	set(value):
		direction = value
		_update_sprite()

@export_group("Shooting")
## The arrow that is shot. Keep it a normal arrow: shooters never shoot rope arrows.
@export var arrow_scene: PackedScene = preload("res://arrow/arrow.tscn")
## Seconds between shots while enabled. 0 = no timer: shoots once each time it is triggered.
@export_range(0.0, 60.0, 0.05, "or_greater", "suffix:s") var interval := 0.0
## Seconds before the first shot after the shooter becomes enabled (also at the start of the level).
@export_range(0.0, 60.0, 0.05, "or_greater", "suffix:s") var initial_delay := 0.0
## How fast the arrow leaves the shooter.
@export_range(50.0, 4000.0, 10.0, "or_greater", "suffix:px/s") var arrow_speed := 900.0
## Gravity on the shot arrow (1.5 = same as the player's arrows, 0 = flies dead straight).
@export_range(0.0, 3.0, 0.05) var arrow_gravity_scale := 1.5
## Seconds a stuck arrow stays in the wall before it disappears. 0 = forever.
@export_range(0.0, 600.0, 1.0, "or_greater", "suffix:s") var stuck_arrow_lifetime := 0.0
## How loud this shooter's arrows are compared to the player's (0.25 = quarter as loud). Applies to both the shoot sound
## and the hit sound when the arrow sticks. The SFX volume setting scales both the same way.
@export_range(0.0, 1.0, 0.05) var shoot_volume := 0.35

@export_group("Triggers")
## Shooting from the start (active triggers turn it off) or silent from the start (active triggers turn it on).
## Ignored when interval is 0.
@export var start_enabled := true
## Levers, plates, targets, LogicTriggers... All of them must be active for the triggers to count as active.
@export var triggers: Array[Node] = []
## Only used when interval is 0: also shoot when the triggers go inactive again (not just when they activate).
@export var shoot_on_deactivate := false

@export_group("Editor")
## Editor only: dragging the node snaps it to the tile grid.
@export var snap_to_grid := true
@export var grid_size := 32.0

var _triggers_were_active := false
var _was_enabled := false
var _time_left := 0.0


# True while the shooter is shooting on its interval (start state flipped by the triggers)
var enabled: bool:
	get:
		return start_enabled != TriggerUtil.all_active(triggers)


func _ready() -> void:
	_update_sprite()
	if Engine.is_editor_hint():
		set_notify_transform(true)
		set_physics_process(false)
		return

	for t in triggers:
		TriggerUtil.watch(t, _on_trigger_changed, self)
	_triggers_were_active = TriggerUtil.all_active(triggers)
	_was_enabled = enabled
	_time_left = initial_delay


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and snap_to_grid:
		GridSnap.apply(self, Vector2i(1, 1), grid_size)


func _physics_process(delta: float) -> void:
	if interval <= 0.0 or not enabled:
		return
	_time_left -= delta
	if _time_left <= 0.0:
		shoot()
		_time_left = maxf(_time_left + interval, 0.0)


# Shoots one arrow in `direction`. Also callable from code.
func shoot() -> void:
	if arrow_scene == null or not is_inside_tree():
		return
	var arrow := arrow_scene.instantiate() as Arrow
	if arrow == null:
		push_warning("ArrowShooter '%s': arrow_scene must be a normal arrow (an Arrow scene)." % name)
		return
	arrow.gravity_scale = arrow_gravity_scale
	arrow.stuck_lifetime = stuck_arrow_lifetime
	arrow.shoot_volume = shoot_volume   # (before launch(), which plays the sound)
	get_tree().current_scene.add_child(arrow)
	var dir := DIRECTION_VECTORS[direction].rotated(global_rotation)   # (rotated: a shooter on a tipping platform turns with it)
	# The arrow's origin is its tip: start it at the edge of the shooter's tile, flying outwards
	arrow.launch(global_position + dir * grid_size * 0.5, dir * arrow_speed, self)


func _on_trigger_changed(_active: bool) -> void:
	var now_active := TriggerUtil.all_active(triggers)
	var rising := now_active and not _triggers_were_active
	var falling := not now_active and _triggers_were_active
	_triggers_were_active = now_active

	if interval <= 0.0:
		# One shot per trigger; the start state doesn't matter
		if rising or (falling and shoot_on_deactivate):
			shoot()
		return

	# On a timer: switching on starts the countdown over
	var now_enabled := enabled
	if now_enabled and not _was_enabled:
		_time_left = initial_delay
	_was_enabled = now_enabled


# Shows the cell of the sheet that faces `direction`, scaled so one cell is exactly one tile
func _update_sprite() -> void:
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite == null:
		return
	var cell := float(SHEET.get_width()) / 3.0
	var coords := DIRECTION_CELLS[direction]
	sprite.texture = SHEET
	sprite.region_enabled = true
	sprite.region_rect = Rect2(Vector2(coords) * cell, Vector2(cell, cell))
	sprite.scale = Vector2.ONE * (grid_size / cell)
	sprite.position = Vector2.ZERO

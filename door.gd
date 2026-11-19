@tool
class_name Door
extends StaticBody2D
## A door that triggers can open and close.
##
## Closed (DoorClose.png): a solid slab, 1 tile wide and 3 tiles tall. The node sits on the centre of that
## column (tile centre in x and y), and the slab is centred in it.
## Open (DoorOpen.png): a 2 tile wide, 3 tile tall doorway: the door's own column plus the neighbouring column on
## `open_side`. It has no collision, so the player and arrows go straight through it.
##
## When the door opens, every arrow stuck in it lets go and falls.
##
## Triggers (levers, pressure plates, arrow targets, LogicTriggers...). All listed triggers must be active
## ("AND"); use a LogicTrigger in front of the door for OR / XOR / NOT.
##   start_open = false : closed from the start; ACTIVE triggers OPEN it.
##   start_open = true  : open from the start;   ACTIVE triggers CLOSE it.
## (With no triggers it simply stays in its start state.)

signal opened
signal closed
signal state_changed(is_open: bool)

enum OpenSide { LEFT, RIGHT }   # (not "Side": that is a built-in Godot enum)

const CLOSED_TEXTURE := preload("res://image_assets/DoorClose.png")
const OPEN_TEXTURE := preload("res://image_assets/DoorOpen.png")
const TILES_TALL := 3
const OPEN_TILES_WIDE := 2
# DoorClose.png is a 48x72 canvas with the slab in its right-most 12 columns, so the slab's centre is 42/48 of the way across
const CLOSED_SLAB_CENTRE := 42.0 / 48.0

## Open from the start (active triggers close it) or closed from the start (active triggers open it).
@export var start_open := false:
	set(value):
		start_open = value
		if not is_node_ready():
			return
		if Engine.is_editor_hint():
			_open = start_open
			_update_art()
@export var triggers: Array[Node] = []
## Which side the doorway extends to when the door is open (the art is flipped for LEFT).
@export var open_side: OpenSide = OpenSide.RIGHT:
	set(value):
		open_side = value
		_update_art()
## How wide the closed slab is for arrows and the player, in pixels (the art is 16 px wide, a tile is 32).
@export_range(4.0, 32.0, 1.0, "suffix:px") var closed_width := 16.0

@export_group("Editor")
## Editor only: dragging the node snaps it to the tile grid.
@export var snap_to_grid := true
@export var grid_size := 32.0

var _open := false


# True while the door is open (no collision)
var is_open: bool:
	get:
		return _open


func _ready() -> void:
	_open = start_open
	if Engine.is_editor_hint():
		set_notify_transform(true)
		_update_art()
		return

	# The slab is exactly closed_width wide and 3 tiles tall. (A new shape, so other doors keep theirs.)
	var shape := RectangleShape2D.new()
	shape.size = Vector2(closed_width, grid_size * TILES_TALL)
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col != null:
		col.shape = shape

	for t in triggers:
		TriggerUtil.watch(t, _on_trigger_changed, self)
	child_entered_tree.connect(_on_child_entered)
	_apply(start_open != TriggerUtil.all_active(triggers), true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and snap_to_grid:
		GridSnap.apply(self, Vector2i(1, TILES_TALL), grid_size)


# Opens or closes the door from code (the triggers will override it the next time one of them changes)
func set_open(value: bool) -> void:
	_apply(value, false)


func open() -> void:
	_apply(true, false)


func close() -> void:
	_apply(false, false)


func _on_trigger_changed(_active: bool) -> void:
	_apply(start_open != TriggerUtil.all_active(triggers), false)


func _apply(value: bool, initial: bool) -> void:
	if value == _open and not initial:
		return
	_open = value
	_update_art()

	# Collision is switched in a deferred call: triggers can fire from inside a physics callback (a pressure plate
	# being stepped on), where shapes can't be changed. The arrows are let go first, in the same order.
	if _open:
		_release_arrows.call_deferred()
	_set_collision.call_deferred(not _open)

	if not initial:
		Sfx.play(&"door_open" if _open else &"door_close", global_position)
		state_changed.emit(_open)
		if _open:
			opened.emit()
		else:
			closed.emit()


func _set_collision(enabled: bool) -> void:
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col != null:
		col.disabled = not enabled


# An arrow that sticks into the door becomes its child (Arrow.gd reparents it to what it hit). When the door opens
# they would be left hanging in mid-air, so they let go instead: they go back to the level, forget what they were
# stuck in, and fall (flying again, they stick into whatever they land on, like any arrow).
func _release_arrows() -> void:
	if not _open or not is_inside_tree():
		return
	var host := get_tree().current_scene
	for child in get_children():
		var arrow := child as Arrow
		if arrow == null or arrow.is_queued_for_deletion() or arrow.is_physics_processing():
			continue   # (an arrow that is still flying isn't stuck in anything)
		for connection in arrow.stuck.get_connections():
			arrow.stuck.disconnect(connection["callable"])   # the stick-reactions of the first landing are done with
		arrow.remove_from_group(&"stuck_arrows")
		arrow.reparent(host)   # keeps its place in the world
		arrow.velocity = Vector2.ZERO
		arrow.set_physics_process(true)


# An arrow that sticks into the door in the instant before the collision goes away must fall too
func _on_child_entered(child: Node) -> void:
	if _open and child is Arrow:
		_release_arrows.call_deferred()


# Shows the closed slab or the open doorway, scaled so the door is exactly 3 tiles tall
func _update_art() -> void:
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite == null:
		return
	var flip: bool = open_side == OpenSide.LEFT
	var toward_open := -1.0 if flip else 1.0   # which way the open side lies (+x or -x)

	if _open:
		# DoorOpen.png is drawn opening toward the LEFT, so it is flipped when the door opens to the RIGHT
		sprite.flip_h = not flip
		sprite.texture = OPEN_TEXTURE
		var s := grid_size * OPEN_TILES_WIDE / float(OPEN_TEXTURE.get_width())
		sprite.scale = Vector2.ONE * s
		# The doorway covers this door's column and the next one on the open side
		sprite.position = Vector2(toward_open * grid_size * 0.5, 0.0)
	else:
		sprite.flip_h = flip   # (the closed slab is drawn at the right of its canvas; flipping keeps it centred on the node)
		sprite.texture = CLOSED_TEXTURE
		var s := grid_size * TILES_TALL / float(CLOSED_TEXTURE.get_height())
		sprite.scale = Vector2.ONE * s
		# The slab sits at the right of its canvas: shift the canvas so the slab is centred on the node
		var slab_offset := (CLOSED_SLAB_CENTRE - 0.5) * float(CLOSED_TEXTURE.get_width()) * s
		sprite.position = Vector2(-toward_open * slab_offset, 0.0)

@tool
class_name PressurePlate
extends Area2D
## A trigger that is on while something (the player or a crate) is standing on it.
## Footprint: 2x1 tiles (64x32 px) centred on the node. The plate sits on the floor, so the floor is 16 px below the
## node centre (put the node on a tile corner in x and on a tile centre in y).
##
## It is a trigger, like ArrowTarget and Lever: it has `trigger_changed(active)` and `active`, so it can go in
## LevelGoal.triggers (or any other mechanism that watches triggers).
##
## Bodies that have `presses_plates` switched off (PhysicsTileBody) are ignored. That also works for such a body that has
## been welded onto another body by Attach: the welded hitbox lives in the host's body, so the plate looks at WHICH SHAPE
## of the body is touching it, and ignores the shapes that belong to a non-pressing welded part.

signal trigger_changed(active: bool)

const WIDTH := 64.0           # the art is scaled so that it is exactly 2 tiles wide, whatever its resolution
const ART_OFFSET_Y := 20.0   # the art is drawn at the top of its image, so it is moved down 20 px (5 art pixels at 4x)

## Art shown while nothing is on the plate.
@export var up_texture: Texture2D = preload("res://image_assets/PressurePlateSteps1.png"):
	set(value):
		up_texture = value
		_update_sprite()

## Art shown while something is on the plate.
@export var down_texture: Texture2D = preload("res://image_assets/PressurePlateSteps2.png")

## Editor only: dragging the node snaps it to the tile grid (x lands on a tile corner, y on a tile centre,
## because the footprint is 2 tiles wide and 1 tall).
@export var snap_to_grid := true
@export var grid_size := 32.0

var active := false:
	set(value):
		if value == active:
			return
		active = value
		_update_sprite()
		# (not in the first moments of a level: a crate resting on the plate from the start would "press" it on frame one)
		if Time.get_ticks_msec() - _ready_msec > SETTLE_MSEC:
			Sfx.play(&"plate_down" if active else &"plate_up", global_position)
		trigger_changed.emit(active)

# Every (body, shape index) pair that is touching the plate AND counts as pressing it
var _pressing_shapes: Dictionary = {}
var _ready_msec := 0
const SETTLE_MSEC := 300


func _ready() -> void:
	_ready_msec = Time.get_ticks_msec()
	_update_sprite()
	if Engine.is_editor_hint():
		set_notify_transform(true)
		return
	body_shape_entered.connect(_on_body_shape_entered)
	body_shape_exited.connect(_on_body_shape_exited)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and snap_to_grid and not _is_edited_scene_root():
		var half := grid_size * 0.5
		var snapped_pos := Vector2(snappedf(position.x, grid_size), snappedf(position.y - half, grid_size) + half)
		if not position.is_equal_approx(snapped_pos):
			position = snapped_pos


# Snapping only applies to a plate placed in a level. When the plate scene itself is open in the editor its root
# must stay at the origin (a transformed scene root gets a warning, and every instance would be offset by it).
func _is_edited_scene_root() -> bool:
	return is_inside_tree() and get_tree().edited_scene_root == self


# Whether the shape `shape_index` of `body` presses the plate
func _shape_presses(body: Node2D, shape_index: int) -> bool:
	# (a plate riding on a crate or platform isn't pressed by the thing carrying it)
	if not (body is CharacterBody2D or body is RigidBody2D) or body.is_ancestor_of(self):
		return false
	# A body that doesn't press plates at all
	if body.get(&"presses_plates") == false:
		return false
	# A body with other bodies welded onto it (see Attach.weld): the touching shape may belong to one that doesn't press
	var parts: Array = body.get_meta(&"welded_parts", [])
	if parts.is_empty():
		return true
	var shape_node: Object = null
	var obj: CollisionObject2D = body as CollisionObject2D
	if obj != null:
		shape_node = obj.shape_owner_get_owner(obj.shape_find_owner(shape_index))
	for part in parts:
		if shape_node != null and is_instance_valid(part.body) and part.shapes.has(shape_node) and part.body.get(&"presses_plates") == false:
			return false
	return true


func _on_body_shape_entered(body_rid: RID, body: Node2D, body_shape_index: int, _local_shape_index: int) -> void:
	if _shape_presses(body, body_shape_index):
		_pressing_shapes[[body_rid, body_shape_index]] = true
		active = not _pressing_shapes.is_empty()


# (decided on entry, so a body that has been freed since, or whose shapes have changed, still lets go correctly)
func _on_body_shape_exited(body_rid: RID, _body: Node2D, body_shape_index: int, _local_shape_index: int) -> void:
	if _pressing_shapes.erase([body_rid, body_shape_index]):
		active = not _pressing_shapes.is_empty()


# Shows the up or down art, scaled to the plate's width and moved down so it sits on the floor
func _update_sprite() -> void:
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite == null:
		return
	var tex := down_texture if active and down_texture != null else up_texture
	sprite.texture = tex
	if tex != null and tex.get_width() > 0:
		sprite.scale = Vector2.ONE * (WIDTH / tex.get_width())
	sprite.position = Vector2(0.0, ART_OFFSET_Y)

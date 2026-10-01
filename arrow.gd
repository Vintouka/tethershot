class_name Arrow
extends Node2D

@export var gravity_scale := 1.5       # 1 = same gravity as the player
@export var max_flight_time := 10.0    # seconds in the air before it vanishes
@export var stick_depth := 4.0         # how far the tip sinks into what it hits
@export var stuck_lifetime := 0.0      # seconds before a stuck arrow disappears (0 = forever)
@export var stick_to_target := true    # ride along with whatever it hits
@export_flags_2d_physics var hit_mask := 1   # which physics layers stop the arrow

@export var length := 28.0
@export var color := Color.WHITE

var velocity := Vector2.ZERO
var shooter: CollisionObject2D = null  # the shooter is ignored, so it can't hit itself
var _age := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")


# Call this AFTER adding the arrow to the scene
func launch(from: Vector2, vel: Vector2, from_shooter: CollisionObject2D = null):
	global_position = from
	velocity = vel
	shooter = from_shooter
	rotation = velocity.angle()


func _physics_process(delta: float):
	_age += delta
	if _age > max_flight_time:
		queue_free()
		return

	velocity.y += _gravity * gravity_scale * delta

	var from := global_position
	var to := from + velocity * delta

	var query := PhysicsRayQueryParameters2D.create(from, to, hit_mask)
	if shooter != null:
		query.exclude = [shooter.get_rid()]
	var result := get_world_2d().direct_space_state.intersect_ray(query)

	if result.is_empty():
		global_position = to
		rotation = velocity.angle()
	else:
		_stick(result)


func _stick(result: Dictionary):
	var target = result.collider
	rotation = velocity.angle()
	global_position = result.position + velocity.normalized() * stick_depth
	set_physics_process(false)

	if stick_to_target and target is Node2D:
		reparent(target)   # keeps its world position

	if stuck_lifetime > 0.0:
		get_tree().create_timer(stuck_lifetime).timeout.connect(queue_free)

	# Anything with this function gets told it was hit
	if target.has_method("hit_by_projectile"):
		target.hit_by_projectile(self)


# Placeholder art: the tip is at the node's origin and the shaft trails behind it.
# Delete this and add a Sprite2D if you like.
func _draw():
	draw_line(Vector2(-length, 0), Vector2.ZERO, color, 2.0)
	draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(-6, -3), Vector2(-6, 3)]), color)

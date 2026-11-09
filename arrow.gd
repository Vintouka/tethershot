class_name Arrow
extends Node2D

# Emitted when the arrow sticks into something (used by rope arrows)
signal stuck(arrow: Arrow, target: Object)

@export var gravity_scale := 1.5        # 1 = same gravity as the player
@export var max_flight_time := 10.0     # seconds in the air before it vanishes
@export var stick_depth := 4.0          # how far the tip sinks into what it hits
@export var stuck_lifetime := 0.0       # seconds before a stuck arrow disappears (0 = forever)
@export var stick_to_target := true     # ride along with whatever it hits
@export_flags_2d_physics var hit_mask := 1 | 2    # which physics layers stop the arrow (1 = solid things, 2 = levers, which only arrows can touch)

var rope_anchor: Marker2D = null    # where ropes tie on: the middle of the arrow's shaft
var velocity := Vector2.ZERO
var shooter: CollisionObject2D = null  # the shooter is ignored, so it can't hit itself
var _age := 0.0
var _bounced_off: Array[RID] = []   # bodies this arrow already bounced off, so it can't hit them again
var _cleared_shooter := false       # true once the whole arrow has been outside whoever shot it
var _gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")


func _ready() -> void:
	# Ropes tie to the middle of the arrow's shaft (the centre of its sprite), both while it
	# flies and once it has stuck. The marker is a child, so it rides along with the arrow.
	rope_anchor = Marker2D.new()
	rope_anchor.name = "RopeAnchor"
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite != null:
		rope_anchor.position = sprite.transform * sprite.get_rect().get_center()
	add_child(rope_anchor)


# What ropes should attach to (the middle of the arrow)
func get_rope_anchor() -> Node2D:
	if is_instance_valid(rope_anchor):
		return rope_anchor
	return self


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

	_move_and_check_collisions(from, to)

func _move_and_check_collisions(from: Vector2, to: Vector2):
	var current_from := from
	
	# Create the exclusion list ONCE per physics frame before the loop
	var current_exclusions: Array[RID] = []
	if shooter != null and _age < 0.1:
		current_exclusions.append(shooter.get_rid())
	current_exclusions.append_array(_bounced_off)

	# The ray below ignores shapes it starts inside (hit_from_inside = false). A moving target such as the
	# player jumping up into a falling arrow ends the frame already overlapping it, so the ray would never
	# see it and the arrow flew straight through. Check for that overlap directly first.
	# (the shooter is deliberately not excluded here: _hit_overlapping_targets handles it itself)
	_hit_overlapping_targets(_bounced_off)
	if is_queued_for_deletion():
		return

	while true:
		var query := PhysicsRayQueryParameters2D.create(current_from, to, hit_mask)
		query.exclude = current_exclusions
		query.hit_from_inside = false # Crucial: ignores shapes if the ray starts inside them

		var result := get_world_2d().direct_space_state.intersect_ray(query)

		if result.is_empty():
			global_position = to
			rotation = velocity.angle()
			break

		if _should_pass_through(result):
			# Safely exclude standalone bodies (like AnimatableBody2D) so we don't hit their internal edges.
			# We check for CollisionObject2D so we don't accidentally exclude an entire TileMap layer.
			if result.collider is CollisionObject2D:
				current_exclusions.append(result.rid)
			
			# Nudge ray origin 1.0 pixel past the collision point along flight trajectory
			current_from = result.position + velocity.normalized() * 1.0
			
			# Stop if nudge pushed origin past current frame's destination
			if (to - current_from).dot(velocity) <= 0:
				global_position = to
				rotation = velocity.angle()
				break
		else:
			# Something that is killed by arrows but lets them fly on (the player) is told about the hit
			# and the arrow carries on through it, instead of sticking and freezing in mid-air.
			if _try_fly_through(result):
				if result.collider is CollisionObject2D:
					current_exclusions.append(result.rid)
				current_from = result.position + velocity.normalized() * 1.0
				if (to - current_from).dot(velocity) <= 0:
					global_position = to
					rotation = velocity.angle()
					break
				continue
			if not _try_bounce(result):
				_stick(result)
			break

# Tells anything that lets arrows through (the player) that it was hit, if the arrow's tip, middle or tail
# is already inside it. Catches targets that move into the arrow, which the flight ray can't see.
func _hit_overlapping_targets(exclusions: Array[RID]) -> void:
	var tip := global_position
	var middle := get_rope_anchor().global_position
	var tail := tip + (middle - tip) * 2.0
	var space := get_world_2d().direct_space_state
	var inside_shooter := false
	for point in [tip, middle, tail]:
		var query := PhysicsPointQueryParameters2D.new()
		query.position = point
		query.collision_mask = hit_mask
		query.exclude = exclusions
		for hit in space.intersect_point(query, 8):
			var target = hit.collider
			if not is_instance_valid(target) or not target.has_method(&"projectile_passes_through"):
				continue
			if not target.projectile_passes_through():
				continue
			# Just fired: the shaft is still partly inside whoever shot it. That doesn't count as a hit
			# until the whole arrow has been clear of the shooter at least once.
			if target == shooter and not _cleared_shooter:
				inside_shooter = true
				continue
			if target.has_method(&"hit_by_projectile"):
				target.hit_by_projectile(self)
	if not inside_shooter:
		_cleared_shooter = true


# True if what the arrow hit has projectile_passes_through() returning true (the player). It is told
# about the hit (hit_by_projectile) and the arrow keeps flying.
func _try_fly_through(result: Dictionary) -> bool:
	var target = result.collider
	if not is_instance_valid(target) or not target.has_method(&"projectile_passes_through"):
		return false
	if not target.projectile_passes_through():
		return false
	if target.has_method(&"hit_by_projectile"):
		target.hit_by_projectile(self)
	return true

func _should_pass_through(result: Dictionary) -> bool:
	var target = result.collider

	# Resolve internal body children back to parent TileMap or TileMapLayer if needed
	if target is StaticBody2D and target.get_parent() is TileMapLayer:
		target = target.get_parent()
	elif target is StaticBody2D and target.get_parent() is TileMap:
		target = target.get_parent()

	var is_one_way := false

	# Step slightly inside the hit collider surface to accurately map tile coordinates
	var sample_pos: Vector2 = result.position - result.normal * 0.1

	# 1. Check TileMapLayer (Godot 4.3+)
	if target is TileMapLayer:
		var local_pos = target.to_local(sample_pos)
		var map_pos = target.local_to_map(local_pos)
		var tile_data = target.get_cell_tile_data(map_pos)
		if tile_data and target.tile_set:
			for i in range(target.tile_set.get_physics_layers_count()):
				for poly_idx in range(tile_data.get_collision_polygons_count(i)):
					if tile_data.is_collision_polygon_one_way(i, poly_idx):
						is_one_way = true
						break
				if is_one_way:
					break

	# 2. Check TileMap (Godot 4.0 - 4.2)
	elif target is TileMap:
		var local_pos = target.to_local(sample_pos)
		var map_pos = target.local_to_map(local_pos)
		for layer in range(target.get_layers_count()):
			var tile_data = target.get_cell_tile_data(layer, map_pos)
			if tile_data and target.tile_set:
				for i in range(target.tile_set.get_physics_layers_count()):
					for poly_idx in range(tile_data.get_collision_polygons_count(i)):
						if tile_data.is_collision_polygon_one_way(i, poly_idx):
							is_one_way = true
							break
					if is_one_way:
						break
			if is_one_way:
				break

	# 3. Check CollisionObject2D (StaticBody2D, AnimatableBody2D, etc.)
	elif target is CollisionObject2D:
		var shape_owner_id = target.shape_find_owner(result.shape)
		if shape_owner_id != -1:
			var owner_node = target.shape_owner_get_owner(shape_owner_id)
			if owner_node is CollisionShape2D and owner_node.one_way_collision:
				is_one_way = true

	# Standard tiles/shapes always block the arrow
	if not is_one_way:
		return false

	# Platform top vector in global coordinates
	var platform_up: Vector2 = -target.global_transform.y.normalized() if target is Node2D else Vector2.UP

	# Pass through ONLY if hitting the underside/back side (normal points away from platform top)
	return result.normal.dot(platform_up) <= 0.1
	
# If what the arrow hit has bounce_velocity(incoming, normal), the arrow bounces off it (after telling it
# about the hit) instead of sticking: it leaves with the velocity the target asks for and flies off in a
# small parabola, still pointing along its flight path (no tumbling).
# Returns false if the target doesn't bounce arrows.
func _try_bounce(result: Dictionary) -> bool:
	var target = result.collider
	if not is_instance_valid(target) or not target.has_method(&"bounce_velocity"):
		return false

	var incoming := velocity
	var normal: Vector2 = result.normal
	if target.has_method(&"hit_by_projectile"):
		target.hit_by_projectile(self)   # told first, while `velocity` is still the arrow's incoming velocity

	velocity = target.bounce_velocity(incoming, normal)
	rotation = velocity.angle()
	# The arrow's origin is its tip, and it now points the other way, so its tail would still be inside the
	# thing it hit. Move it forward by its own length (twice the tip-to-middle distance) so the tail clears the surface.
	var arrow_length: float = 0.0
	if is_instance_valid(rope_anchor):
		arrow_length = rope_anchor.position.length() * 2.0
	global_position = result.position + normal * 2.0 + velocity.normalized() * arrow_length
	_bounced_off.append(result.rid)
	return true


func _stick(result: Dictionary):
	var target = result.collider
	var tip_direction := velocity.normalized()
	rotation = velocity.angle()
	global_position = result.position + tip_direction * stick_depth
	set_physics_process(false)
	add_to_group(&"stuck_arrows")   # the player can pick these up

	if stick_to_target and target is Node2D:
		reparent(target)   # keeps its world position

	if stuck_lifetime > 0.0:
		get_tree().create_timer(stuck_lifetime).timeout.connect(queue_free)

	stuck.emit(self, target)

	# Anything with this function gets told it was hit
	if target.has_method("hit_by_projectile"):
		target.hit_by_projectile(self)

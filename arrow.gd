class_name Arrow
extends Node2D

# Emitted when the arrow sticks into something (used by rope arrows)
signal stuck(arrow: Arrow, target: Object)

@export var gravity_scale := 1.5        # 1 = same gravity as the player
@export var max_flight_time := 10.0     # seconds in the air before it vanishes
@export var stick_depth := 4.0          # how far the tip sinks into what it hits
@export var stuck_lifetime := 0.0       # seconds before a stuck arrow disappears (0 = forever)
@export var stick_to_target := true     # ride along with whatever it hits
@export_flags_2d_physics var hit_mask := 1    # which physics layers stop the arrow

@export var rope_anchor_offset := 2.0   # px off the surface that ropes are tied to

var rope_anchor: Marker2D = null
var velocity := Vector2.ZERO
var shooter: CollisionObject2D = null  # the shooter is ignored, so it can't hit itself
var _age := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")


# What ropes should attach to (a point just outside the surface the arrow hit)
func get_rope_anchor() -> Node2D:
	return rope_anchor if is_instance_valid(rope_anchor) else self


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
			_stick(result)
			break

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
	
func _stick(result: Dictionary):
	var target = result.collider
	rotation = velocity.angle()
	global_position = result.position + velocity.normalized() * stick_depth
	set_physics_process(false)

	if stick_to_target and target is Node2D:
		reparent(target)   # keeps its world position

	# Rope attach point: on the surface, nudged out along its normal
	rope_anchor = Marker2D.new()
	rope_anchor.name = "RopeAnchor"
	add_child(rope_anchor)
	rope_anchor.global_position = result.position + (result.normal as Vector2) * rope_anchor_offset

	if stuck_lifetime > 0.0:
		get_tree().create_timer(stuck_lifetime).timeout.connect(queue_free)

	stuck.emit(self, target)

	# Anything with this function gets told it was hit
	if target.has_method("hit_by_projectile"):
		target.hit_by_projectile(self)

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
@export var stuck_arrow_hit_radius := 3.0   # how close (px) a flying arrow's tip must pass to a stuck arrow's shaft to destroy both
@export_group("Out of Range")
@export var destroy_out_of_bounds := true   # a flying arrow that leaves the level (the camera bounds layer, group "level_bounds") is destroyed
@export var out_of_bounds_margin := 256.0   # how far (px) past the level bounds an arrow may fly before it is destroyed
@export var max_distance_from_launch := 6000.0   # a flying arrow that gets further than this (px) from where it was launched is destroyed (0 = no limit; also covers levels without bounds)

var rope_anchor: Marker2D = null    # where ropes tie on: the middle of the arrow's shaft (see anchor_home)
## The middle of the shaft, in the arrow's local space. A rope may slide `rope_anchor` from here toward the tip while the
## middle of a stuck arrow is buried in terrain (see Rope._tuck_anchor), so use this for the arrow's own shape.
var anchor_home := Vector2.ZERO
var velocity := Vector2.ZERO
var shooter: CollisionObject2D = null  # the shooter is ignored, so it can't hit itself
## Loudness of this arrow's sounds (shoot and hit) as a fraction of the normal arrow sounds (the player's arrows use 1.0).
## It is applied on top of the sounds' own setting, so the SFX volume slider scales every arrow the same way.
var shoot_volume := 1.0
var _age := 0.0
var _launch_position := Vector2.ZERO   # where the arrow started (see max_distance_from_launch)
var _kill_rect := Rect2()              # the area a flying arrow must stay in (the level bounds plus the margin)
var _has_kill_rect := false
var _bounds_looked_up := false
var _bounced_off: Array[RID] = []   # bodies this arrow already bounced off, so it can't hit them again
var _cleared_shooter := false       # true once the whole arrow has been outside whoever shot it
var _gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")


func _ready() -> void:
	_launch_position = global_position
	# Ropes tie to the middle of the arrow's shaft (the centre of its sprite), both while it
	# flies and once it has stuck. The marker is a child, so it rides along with the arrow.
	rope_anchor = Marker2D.new()
	rope_anchor.name = "RopeAnchor"
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite != null:
		rope_anchor.position = sprite.transform * sprite.get_rect().get_center()
	anchor_home = rope_anchor.position
	add_child(rope_anchor)


# What ropes should attach to (the middle of the arrow)
func get_rope_anchor() -> Node2D:
	if is_instance_valid(rope_anchor):
		return rope_anchor
	return self


# Call this AFTER adding the arrow to the scene
func launch(from: Vector2, vel: Vector2, from_shooter: CollisionObject2D = null):
	global_position = from
	_launch_position = from
	velocity = vel
	shooter = from_shooter
	rotation = velocity.angle()
	Sfx.play(&"arrow_shoot", from, linear_to_db(maxf(shoot_volume, 0.0001)))   # the one place every arrow is fired from: player and shooters alike


func _physics_process(delta: float):
	_age += delta
	if _age > max_flight_time or _is_out_of_range():
		destroy()   # (not just freed: destroy() also lets go of any rope this arrow was dragging, see below)
		return

	velocity.y += _gravity * gravity_scale * delta

	var from := global_position
	var to := from + velocity * delta

	_move_and_check_collisions(from, to)

# True once a flying arrow has left the level (past the camera bounds layer plus a margin) or got too far from where it
# was launched. Such an arrow can never land on anything, so it is destroyed instead of flying on forever.
func _is_out_of_range() -> bool:
	if max_distance_from_launch > 0.0 and global_position.distance_to(_launch_position) > max_distance_from_launch:
		return true
	if not destroy_out_of_bounds:
		return false
	if not _bounds_looked_up:
		_bounds_looked_up = true
		_find_kill_rect()
	return _has_kill_rect and not _kill_rect.has_point(global_position)


# The level bounds are the used area of the TileMapLayer in group "level_bounds" (the same layer the camera is limited to)
func _find_kill_rect() -> void:
	var layer := get_tree().get_first_node_in_group(&"level_bounds") as TileMapLayer
	if layer == null or layer.tile_set == null:
		return
	var rect := layer.get_used_rect()
	if rect.size == Vector2i.ZERO:
		return
	var tile := Vector2(layer.tile_set.tile_size)
	var top_left := layer.to_global(Vector2(rect.position) * tile)
	var bottom_right := layer.to_global(Vector2(rect.end) * tile)
	_kill_rect = Rect2(top_left, bottom_right - top_left).abs().grow(out_of_bounds_margin)
	_has_kill_rect = true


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

		# Flying into an arrow that is already stuck somewhere destroys both arrows. Stuck arrows have no
		# collision shape (arrows are rays, not bodies), so the tip's path is checked against each stuck shaft.
		var path_end: Vector2 = to if result.is_empty() else result.position
		var stuck_arrow := _find_stuck_arrow_on_path(current_from, path_end)
		if stuck_arrow != null:
			stuck_arrow.destroy()
			destroy()
			return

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
		# Tiles flagged "arrows_pass_through" (custom data layer, e.g. the stone one-way platforms) never stop an arrow,
		# from any direction. Plain one-way tiles (the wooden bridge) only let arrows through from below.
		if tile_data and target.tile_set and target.tile_set.has_custom_data_layer_by_name(&"arrows_pass_through") \
				and tile_data.get_custom_data(&"arrows_pass_through"):
			return true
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
	add_to_group(&"stuck_arrows")   # a flying arrow that hits one of these destroys both
	Sfx.play(&"arrow_hit", global_position, linear_to_db(maxf(shoot_volume, 0.0001)))   # same modifier as the shoot sound

	if stick_to_target and target is Node2D:
		reparent(target)   # keeps its world position

	if stuck_lifetime > 0.0:
		get_tree().create_timer(stuck_lifetime).timeout.connect(queue_free)

	stuck.emit(self, target)

	# Anything with this function gets told it was hit
	if target.has_method("hit_by_projectile"):
		target.hit_by_projectile(self)


# The stuck arrow (if any) that this arrow's tip touches while moving from `from` to `to`. Stuck arrows have no
# collision shape, so each stuck shaft (tip to tail) is treated as a line segment and the tip's path is
# compared against it. When several are hit, the one closest to `from` wins.
func _find_stuck_arrow_on_path(from: Vector2, to: Vector2) -> Arrow:
	var best: Arrow = null
	var best_dist := INF
	for node in get_tree().get_nodes_in_group(&"stuck_arrows"):
		var other := node as Arrow
		if other == null or other == self or other.is_queued_for_deletion() or other.is_physics_processing():
			continue
		var tip := other.global_position
		var tail := tip + (other.to_global(other.anchor_home) - tip) * 2.0
		var closest := Geometry2D.get_closest_points_between_segments(from, to, tip, tail)
		if closest[0].distance_to(closest[1]) > stuck_arrow_hit_radius:
			continue
		var d := from.distance_to(closest[0])
		if d < best_dist:
			best_dist = d
			best = other
	return best


# Removes this arrow. If it was holding the player (and the rope is still there), the player is untethered and
# rope arrows start over from the first one. If it was one end of a rope between two arrows, that rope is cut
# at this end. Called on both arrows when a flying arrow hits a stuck one.
func destroy() -> void:
	if is_queued_for_deletion():
		return
	var anchor := get_rope_anchor()

	for node in get_tree().get_nodes_in_group(&"player"):
		if node.has_method(&"arrow_removed"):
			node.arrow_removed(self)

	for node in get_tree().get_nodes_in_group(&"ropes"):
		var rope := node as Rope
		if rope == null or rope.is_queued_for_deletion():
			continue
		if rope.trailing:
			# A rope that is only trailing this (flying) arrow just goes away with it: the rope is reset
			if rope.node_a == anchor or rope.node_b == anchor:
				rope.queue_free()
			continue
		if rope.node_a == anchor or rope.node_b == anchor:
			rope.snap(anchor.global_position)   # cut right at this arrow, so the rest hangs from the other end

	queue_free()

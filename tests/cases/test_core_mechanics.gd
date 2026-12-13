extends "res://tests/test_case.gd"
## Unit and integration tests for Tethershot's core mechanic: arrows, ropes and the things that cut ropes.
## Most tests use real physics frames, so they exercise the same code paths as the game.


func suite_name() -> String:
	return "Core mechanics (Arrow, Rope, Torch, ExplosiveBarrel)"


# --- Helpers ----------------------------------------------------------------------------------------------------

func _marker(at: Vector2) -> Node2D:
	var m := Node2D.new()
	m.position = at
	spawn(m)
	return m


# A rope between two fixed points. `length` 0 means "as long as the distance when it starts".
func _rope(a: Node2D, b: Node2D, length := 0.0) -> Rope:
	var rope := Rope.new()
	rope.node_a = a
	rope.node_b = b
	rope.length = length
	spawn(rope)
	return rope


func _arrow(from: Vector2, velocity: Vector2, gravity := 0.0) -> Arrow:
	var arrow := instance("res://arrow/arrow.tscn") as Arrow
	arrow.gravity_scale = gravity
	spawn(arrow)
	arrow.launch(from, velocity)
	return arrow


# Untyped on purpose: a freed object cannot be passed to a parameter typed as Node
func _gone(node: Variant) -> bool:
	return not is_instance_valid(node) or (node as Node).is_queued_for_deletion()


# Counts how many times a signal fires
func _counter(sig: Signal) -> Array:
	var hits: Array = []
	sig.connect(func(_a = null, _b = null) -> void: hits.append(true))
	return hits


# --- Rope: length and tension -----------------------------------------------------------------------------------

func test_rope_length_defaults_to_the_starting_distance() -> void:
	var rope := _rope(_marker(Vector2(0, 0)), _marker(Vector2(100, 0)))
	await wait_physics(2)
	check_near(rope.get_length(), 100.0, 0.5, "a rope is as long as the gap it was created across")


func test_rope_uses_an_explicit_length() -> void:
	var rope := _rope(_marker(Vector2(0, 0)), _marker(Vector2(100, 0)), 160.0)
	await wait_physics(2)
	check_near(rope.get_length(), 160.0, 0.5, "an explicit length is used as given")
	check(not rope.is_taut(), "a rope longer than the gap is slack")


func test_rope_is_taut_when_fully_stretched() -> void:
	var rope := _rope(_marker(Vector2(0, 0)), _marker(Vector2(100, 0)), 100.0)
	await wait_physics(2)
	check(rope.is_taut(), "a rope whose ends are exactly its length apart is taut")


func test_taut_rope_stops_a_body_from_flying_away() -> void:
	# A weightless body shot away from the anchor must be held by the rope instead of leaving
	var anchor := _marker(Vector2(0, 0))
	var body := _free_body(Vector2(100, 0))
	_rope(anchor, body)
	body.linear_velocity = Vector2(600, 0)
	await wait_physics(40)
	var distance := body.global_position.distance_to(anchor.global_position)
	check(distance < 135.0, "the body stays near the end of its 100 px rope (it is %.0f px away; unroped it would be ~500)" % distance)


func test_rope_holds_a_hanging_body_against_gravity() -> void:
	var anchor := _marker(Vector2(0, 0))
	var body := _free_body(Vector2(0, 100))
	body.gravity_scale = 1.0
	_rope(anchor, body)
	await wait_physics(90)
	var distance := body.global_position.distance_to(anchor.global_position)
	check(distance < 135.0, "a body hanging from a rope does not fall past its length (it is %.0f px away)" % distance)


func _free_body(at: Vector2) -> RigidBody2D:
	var body := RigidBody2D.new()
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 10.0
	shape.shape = circle
	body.add_child(shape)
	body.gravity_scale = 0.0
	body.position = at
	spawn(body)
	return body


# --- Rope: cutting and rope arrows ------------------------------------------------------------------------------

func test_snap_cuts_the_rope_and_announces_it() -> void:
	var rope := _rope(_marker(Vector2(0, 0)), _marker(Vector2(100, 0)))
	await wait_physics(2)
	var snaps := _counter(rope.snapped)
	rope.snap()
	rope.snap()     # cutting an already cut rope must do nothing
	check_eq(snaps.size(), 1, "the snapped signal fires exactly once")
	check(rope.is_queued_for_deletion(), "a cut rope removes itself")


func test_trailing_rope_becomes_a_real_rope_with_a_fixed_length() -> void:
	# This is what a rope arrow does when it lands: the rope that trailed it is locked in at its path length
	var a := _marker(Vector2(0, 0))
	var b := _marker(Vector2(0, 0))
	var rope := Rope.create_trailing(a, b, root)
	track(rope)
	b.position = Vector2(200, 0)
	await wait_physics(3)
	check(rope.trailing, "starts as a visual rope that follows the arrow")
	rope.lock_in()
	check(not rope.trailing, "lock_in() turns it into a real rope")
	check_near(rope.get_length(), 200.0, 1.0, "its length is the distance it covered when it landed")


func test_normal_arrow_cuts_a_rope_it_flies_through() -> void:
	var rope := _rope(_marker(Vector2(300, -100)), _marker(Vector2(300, 100)))
	await wait_physics(2)
	var snaps := _counter(rope.snapped)
	_arrow(Vector2(0, 0), Vector2(1500, 0))
	await wait_physics(40)
	check_eq(snaps.size(), 1, "an arrow that crosses a rope cuts it")


func test_arrow_that_misses_leaves_the_rope_alone() -> void:
	var rope := _rope(_marker(Vector2(300, -100)), _marker(Vector2(300, 100)))
	await wait_physics(2)
	var snaps := _counter(rope.snapped)
	_arrow(Vector2(0, 300), Vector2(1500, 0))    # passes 200 px below the rope
	await wait_physics(40)
	check_eq(snaps.size(), 0, "an arrow that does not touch the rope does not cut it")
	check(not rope.is_queued_for_deletion(), "the rope is still there")


func test_torch_cuts_a_rope_that_passes_through_it() -> void:
	var torch := spawn_scene("res://objects/torch.tscn") as Torch
	torch.position = Vector2(300, 0)
	var burnt := _rope(_marker(Vector2(300, -100)), _marker(Vector2(300, 100)))
	var safe := _rope(_marker(Vector2(700, -100)), _marker(Vector2(700, 100)))
	await wait_physics(4)
	check(_gone(burnt), "a rope through the flame burns")
	check(not _gone(safe), "a rope away from the torch is untouched")


func test_torch_segment_clipping() -> void:
	var rect := Rect2(-16, -20, 32, 44)
	check(Torch._segment_entry(Vector2(-100, 0), Vector2(100, 0), rect) != null, "a segment crossing the area hits it")
	check(Torch._segment_entry(Vector2(-100, 100), Vector2(100, 100), rect) == null, "a segment passing below misses it")
	check_eq(Torch._segment_entry(Vector2(0, 0), Vector2(100, 0), rect), Vector2(0, 0), "a segment starting inside reports its start")
	var entry: Vector2 = Torch._segment_entry(Vector2(-100, 0), Vector2(100, 0), rect)
	check_near(entry.x, -16.0, 0.01, "the entry point is on the near edge of the area")


# --- Arrow flight and sticking ----------------------------------------------------------------------------------------

func test_arrow_flies_in_an_arc() -> void:
	var arrow := _arrow(Vector2(0, 0), Vector2(600, 0), 1.5)
	await wait_physics(20)
	check(arrow.global_position.x > 150.0, "it travels forward")
	check(arrow.global_position.y > 10.0, "gravity pulls it down")
	check(arrow.velocity.y > 0.0, "its downward speed has grown")


func test_arrow_sticks_into_a_wall_and_rides_on_it() -> void:
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(40, 400)
	shape.shape = rect
	wall.add_child(shape)
	wall.position = Vector2(400, 0)
	spawn(wall)
	await wait_physics(2)
	var arrow := _arrow(Vector2(0, 0), Vector2(1500, 0))
	var landed := _counter(arrow.stuck)
	await wait_physics(40)
	check_eq(landed.size(), 1, "the stuck signal fires when the arrow lands")
	check(not arrow.is_physics_processing(), "a landed arrow stops flying")
	check(arrow.is_in_group(&"stuck_arrows"), "it is registered as a stuck arrow")
	check(arrow.get_parent() == wall, "it rides along with what it hit")


func test_shooting_a_target_unlocks_the_goal() -> void:
	# The whole puzzle chain from level 1: arrow -> target -> level goal
	var target := spawn_scene("res://objects/arrow_target.tscn") as ArrowTarget
	target.position = Vector2(400, 0)
	var goal := instance("res://objects/level_goal.tscn") as LevelGoal
	var triggers: Array[Node] = [target]
	goal.triggers = triggers
	goal.position = Vector2(0, -2000)
	spawn(goal)
	await wait_physics(2)
	check(not goal.is_active(), "the goal is locked before the target is shot")
	_arrow(Vector2(0, 0), Vector2(1500, 0))
	await wait_physics(40)
	check(target.active, "the arrow triggered the target")
	check(goal.is_active(), "the goal unlocked")


# --- Explosive barrels ------------------------------------------------------------------------------------------------------

func _block(at: Vector2, substance: PhysicsTileBody.Substance) -> PushableBlock:
	var block := instance("res://objects/pushable_block.tscn") as PushableBlock
	block.substance = substance
	block.gravity_scale = 0.0
	block.position = at
	spawn(block)
	return block


func _barrel(at: Vector2) -> ExplosiveBarrel:
	var barrel := instance("res://objects/explosive_barrel.tscn") as ExplosiveBarrel
	barrel.gravity_scale = 0.0
	barrel.position = at
	spawn(barrel)
	return barrel


func test_explosion_destroys_wood_and_ropes_but_spares_stone() -> void:
	var barrel := _barrel(Vector2(0, 0))
	var near_wood := _block(Vector2(100, 0), PhysicsTileBody.Substance.WOOD)
	var near_stone := _block(Vector2(0, 100), PhysicsTileBody.Substance.STONE)
	var far_wood := _block(Vector2(600, 0), PhysicsTileBody.Substance.WOOD)
	var rope := _rope(_marker(Vector2(-90, -250)), _marker(Vector2(-90, 250)))
	await wait_physics(4)
	barrel.explode()
	await wait_physics(2)
	check(_gone(barrel), "the barrel is used up")
	check(_gone(near_wood), "wooden blocks inside the blast radius are destroyed")
	check(not _gone(near_stone), "stone blocks survive the blast")
	check(not _gone(far_wood), "wood outside the blast radius is untouched")
	check(_gone(rope), "a rope running through the blast is cut")


func test_explosions_chain_to_nearby_barrels() -> void:
	var first := _barrel(Vector2(0, 0))
	var second := _barrel(Vector2(100, 0))
	var distant := _barrel(Vector2(900, 0))
	await wait_physics(4)
	first.explode()
	await wait_seconds(0.5)
	check(_gone(second), "a barrel in range goes off a moment later")
	check(not _gone(distant), "a barrel out of range does not")


func test_a_hit_from_an_arrow_sets_a_barrel_off() -> void:
	var barrel := _barrel(Vector2(0, 0))
	await wait_physics(4)
	barrel.hit_by_projectile(null)
	await wait_physics(2)
	check(_gone(barrel), "arrows detonate barrels")


# --- Pushable blocks -----------------------------------------------------------------------------------------------------------

func test_wood_is_lighter_and_easier_to_push_than_stone() -> void:
	var wood := _block(Vector2(0, -500), PhysicsTileBody.Substance.WOOD)
	var stone := _block(Vector2(500, -500), PhysicsTileBody.Substance.STONE)
	await wait_physics(2)
	check(wood.mass < stone.mass, "a wooden block weighs less than a stone one")
	check(wood.wood_push_speed > stone.stone_push_speed, "the player can shove wood faster")


func test_walking_into_a_block_pushes_it() -> void:
	var block := _block(Vector2(0, 0), PhysicsTileBody.Substance.WOOD)
	await wait_physics(2)
	for i in 10:
		block.push(1.0, 1.0 / 60.0)
		await wait_physics(1)
	check(block.linear_velocity.x > 0.0 or block.global_position.x > 1.0, "pushing to the right moves the block right")
	block.pushable = false
	var before := block.linear_velocity
	block.push(1.0, 1.0)
	check_eq(block.linear_velocity, before, "a block marked unpushable ignores pushes")

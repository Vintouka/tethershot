extends "res://tests/test_case.gd"
## Unit tests for the puzzle mechanisms that make up the levels: the level goal, doors, levers, arrow targets and
## pressure plates. Each one is a trigger (or reacts to triggers), so they are tested through their public behaviour:
## state, signals and what happens when triggers change.


func suite_name() -> String:
	return "Puzzle mechanisms (LevelGoal, Door, Lever, ArrowTarget, PressurePlate)"


func _stub(active := false) -> StubTrigger:
	var t := StubTrigger.new()
	t.active = active
	spawn(t)
	return t


func _typed(list: Array) -> Array[Node]:
	var out: Array[Node] = []
	out.assign(list)
	return out


# --- LevelGoal ------------------------------------------------------------------------------------

func _goal(triggers: Array) -> LevelGoal:
	var goal := instance("res://objects/level_goal.tscn") as LevelGoal
	goal.triggers = _typed(triggers)
	goal.open_delay = 0.0
	spawn(goal)
	return goal


func test_goal_without_triggers_starts_unlocked() -> void:
	var goal := _goal([])
	check(goal.is_active(), "a goal with nothing to wait for is usable straight away")


func test_goal_is_locked_until_every_trigger_is_active() -> void:
	var a := _stub()
	var b := _stub()
	var goal := _goal([a, b])
	check(not goal.is_active(), "locked at the start")
	a.set_active(true)
	check(not goal.is_active(), "still locked with one trigger missing")
	b.set_active(true)
	check(goal.is_active(), "unlocked once all triggers are active")
	b.set_active(false)
	check(not goal.is_active(), "locks again when a trigger turns off")


func test_goal_announces_unlock_and_lock() -> void:
	var a := _stub()
	var goal := _goal([a])
	var events: Array = []
	goal.active_changed.connect(func(value: bool) -> void: events.append(value))
	a.set_active(true)
	a.set_active(false)
	check_eq(events, [true, false], "active_changed fires for the unlock and for the re-lock")


func test_goal_trigger_can_be_added_and_removed_from_code() -> void:
	var goal := _goal([])
	var late := _stub()
	goal.add_trigger(late)
	check(not goal.is_active(), "a newly added inactive trigger locks the goal")
	late.set_active(true)
	check(goal.is_active(), "...and activating it unlocks the goal")
	goal.remove_trigger(late)
	check(goal.is_active(), "a goal with no triggers left is unlocked")


func _press_interact() -> InputEventAction:
	var event := InputEventAction.new()
	event.action = &"interact"
	event.pressed = true
	return event


func test_goal_completes_the_level_when_the_player_interacts() -> void:
	var goal := _goal([])
	var player := FakePlayer.new()
	spawn(player)
	var completed: Array = []
	goal.completed.connect(func(_g: LevelGoal) -> void: completed.append(true))
	goal.body_entered.emit(player)
	check(goal.can_interact(), "the prompt is available while the player stands in an unlocked goal")
	goal._unhandled_input(_press_interact())
	check_eq(completed.size(), 1, "pressing interact inside the unlocked goal completes the level")
	check(player.frozen, "the player is frozen in place when the level is completed")


func test_locked_goal_ignores_interact() -> void:
	var goal := _goal([_stub()])
	var player := FakePlayer.new()
	spawn(player)
	var completed: Array = []
	goal.completed.connect(func(_g: LevelGoal) -> void: completed.append(true))
	goal.body_entered.emit(player)
	check(not goal.can_interact(), "no prompt while the goal is locked")
	goal._unhandled_input(_press_interact())
	check_eq(completed.size(), 0, "a locked goal cannot be used")
	check(not player.frozen, "the player is not frozen by a locked goal")


# Stands in for the player: a node in the "player" group that remembers it was frozen
class FakePlayer extends Node2D:
	var frozen := false

	func _ready() -> void:
		add_to_group(&"player")

	func freeze_for_goal() -> void:
		frozen = true


# --- Door -------------------------------------------------------------------------------------------

func _door(triggers: Array, start_open := false) -> Door:
	var door := instance("res://objects/door.tscn") as Door
	door.triggers = _typed(triggers)
	door.start_open = start_open
	spawn(door)
	return door


func test_door_is_closed_without_active_triggers_and_opens_with_them() -> void:
	var t := _stub()
	var door := _door([t])
	check(not door.is_open, "closed at the start")
	t.set_active(true)
	check(door.is_open, "opens when its trigger turns on")
	t.set_active(false)
	check(not door.is_open, "closes when its trigger turns off")


func test_door_with_several_triggers_needs_all_of_them() -> void:
	var a := _stub()
	var b := _stub()
	var door := _door([a, b])
	a.set_active(true)
	check(not door.is_open, "one of two triggers is not enough")
	b.set_active(true)
	check(door.is_open, "both triggers open it")


func test_start_open_door_is_closed_by_active_triggers() -> void:
	var t := _stub()
	var door := _door([t], true)
	check(door.is_open, "starts open")
	t.set_active(true)
	check(not door.is_open, "an active trigger closes a door that starts open")


func test_door_signals() -> void:
	var t := _stub()
	var door := _door([t])
	var events: Array = []
	door.opened.connect(func() -> void: events.append("opened"))
	door.closed.connect(func() -> void: events.append("closed"))
	door.state_changed.connect(func(is_open: bool) -> void: events.append("state:%s" % is_open))
	t.set_active(true)
	t.set_active(true)    # no change: no extra signals
	check_eq(events.count("opened"), 1, "opened fires once when the door opens")
	check_eq(events.count("state:true"), 1, "state_changed(true) fires once when the door opens")
	check_eq(events.count("closed"), 0, "closed does not fire while it opens")
	t.set_active(false)
	check_eq(events.count("closed"), 1, "closed fires once when the door closes")
	check_eq(events.count("state:false"), 1, "state_changed(false) fires once when the door closes")
	check_eq(events.size(), 4, "no other signals are emitted, so repeating the same state does nothing")


func test_open_door_has_no_collision() -> void:
	var t := _stub()
	var door := _door([t])
	await wait_physics(2)
	var shape := door.get_node("CollisionShape2D") as CollisionShape2D
	check(not shape.disabled, "a closed door blocks the player")
	t.set_active(true)
	await wait_physics(2)    # collision is switched in a deferred call
	check(shape.disabled, "an open door lets the player and arrows through")


func test_door_can_be_opened_from_code() -> void:
	var door := _door([])
	door.open()
	check(door.is_open, "open() opens the door")
	door.close()
	check(not door.is_open, "close() closes it")


# --- Lever --------------------------------------------------------------------------------------------

func _lever() -> Lever:
	return spawn_scene("res://objects/lever.tscn") as Lever


func test_lever_starts_inactive_and_toggles() -> void:
	var lever := _lever()
	check(not lever.active, "a lever starts on its left side, which is not the active side")
	lever.toggle()
	check(lever.active, "toggling moves it to the active (right) side")
	lever.toggle()
	check(not lever.active, "toggling again moves it back")


func test_lever_signals_only_when_it_actually_flips() -> void:
	var lever := _lever()
	var changes: Array = []
	lever.trigger_changed.connect(func(value: bool) -> void: changes.append(value))
	lever.set_side(Lever.LeverSide.LEFT)     # already there
	lever.set_side(Lever.LeverSide.RIGHT)
	check_eq(changes, [true], "one trigger_changed for one real flip")


func test_arrow_pushes_lever_away_from_where_it_came_from() -> void:
	var lever := _lever()
	lever.hit_by_projectile(StubProjectile.new(Vector2(600, 0)))     # travelling right
	check_eq(lever.current_side, Lever.LeverSide.RIGHT, "an arrow flying right pushes the lever right")
	lever.hit_by_projectile(StubProjectile.new(Vector2(-600, 0)))    # travelling left
	check_eq(lever.current_side, Lever.LeverSide.LEFT, "an arrow flying left pushes it back left")


func test_arrow_flying_straight_down_does_not_flip_lever() -> void:
	var lever := _lever()
	lever.hit_by_projectile(StubProjectile.new(Vector2(2, 900)))
	check_eq(lever.current_side, Lever.LeverSide.LEFT, "an almost vertical arrow has no side to push towards")


func test_arrows_bounce_off_levers_away_from_the_surface() -> void:
	var lever := _lever()
	var bounce := lever.bounce_velocity(Vector2(500, 0), Vector2.LEFT)
	check(bounce.x < 0.0, "hitting the lever's left face sends the arrow left")
	check(bounce.y < 0.0, "the arrow hops upwards")


# --- ArrowTarget ----------------------------------------------------------------------------------------

func _target() -> ArrowTarget:
	return spawn_scene("res://objects/arrow_target.tscn") as ArrowTarget


func test_target_activates_when_hit() -> void:
	var target := _target()
	var changes: Array = []
	target.trigger_changed.connect(func(value: bool) -> void: changes.append(value))
	check(not target.active, "inactive until shot")
	target.hit_by_projectile(spawn(Node2D.new()))
	check(target.active, "active after an arrow hits it")
	target.hit_by_projectile(spawn(Node2D.new()))
	check_eq(changes, [true], "a second arrow does not announce a second activation")


func test_target_resets_itself_after_reset_time() -> void:
	var target := _target()
	target.reset_time = 0.15
	target.hit_by_projectile(spawn(Node2D.new()))
	check(target.active, "active right after the hit")
	await wait_seconds(0.5)
	check(not target.active, "switches itself off again after reset_time")


func test_target_untriggers_when_its_arrows_are_gone() -> void:
	var target := _target()
	var arrow := Node2D.new()
	target.add_child(arrow)       # a stuck arrow rides along as a child of what it hit
	target.hit_by_projectile(arrow)
	check(target.active, "active while an arrow is stuck in it")
	arrow.free()                  # the arrow is picked up / destroyed
	check(not target.active, "inactive once the last stuck arrow is gone")


# --- PressurePlate -----------------------------------------------------------------------------------------

func _crate(at: Vector2, presses := true) -> PushableBlock:
	var block := instance("res://objects/pushable_block.tscn") as PushableBlock
	block.gravity_scale = 0.0        # hold it in place over the plate
	block.presses_plates = presses
	block.position = at
	spawn(block)
	return block


func test_plate_is_pressed_by_a_crate_and_released_when_it_leaves() -> void:
	var plate := spawn_scene("res://objects/pressure_plate.tscn") as PressurePlate
	await wait_physics(2)
	check(not plate.active, "an empty plate is up")
	var crate := _crate(Vector2(0, 0))
	await wait_physics(4)
	check(plate.active, "a crate on the plate presses it")
	crate.global_position = Vector2(3000, 0)
	await wait_physics(4)
	check(not plate.active, "the plate pops back up when the crate is gone")


func test_plate_ignores_bodies_that_do_not_press_plates() -> void:
	var plate := spawn_scene("res://objects/pressure_plate.tscn") as PressurePlate
	_crate(Vector2(0, 0), false)
	await wait_physics(4)
	check(not plate.active, "a purely visual block (presses_plates = false) does not press the plate")

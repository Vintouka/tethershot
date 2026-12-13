@tool
class_name LevelGoal
extends Area2D
## The exit of a level: 4x4 tiles (128x128 px), centred on the node.
##   Locked   (GoalLocked.png)   - some trigger isn't active yet
##   Unlocked (GoalUnlocked.png) - every trigger is active (or there are none): press the interact key inside it
##   Open     (GoalOpen.png)     - the player used it; the level is cleared right after `open_delay`

signal completed(goal: LevelGoal)       # the player used the goal: BaseLevel ends the level
signal active_changed(active: bool)     # unlocked or locked again (for sounds, hints, cameras...)

enum State { LOCKED, UNLOCKED, OPEN }

# Everything that must be active for this goal to unlock.
@export var triggers: Array[Node] = []
# Input action that completes the level (Project Settings > Input Map, bound to E).
@export var interact_action: StringName = &"interact"
# Seconds the open door is shown before the level is cleared.
@export var open_delay := 0.5

# Editor only: dragging the goal snaps it to the tile grid (it is 4x4 tiles, so its centre sits on a tile corner).
@export var snap_to_grid := true
@export var grid_size := 32.0

@export_group("Textures")
@export var locked_texture: Texture2D = preload("res://image_assets/GoalLocked.png")
@export var unlocked_texture: Texture2D = preload("res://image_assets/GoalUnlocked.png")
@export var open_texture: Texture2D = preload("res://image_assets/GoalOpen.png")

@onready var _sprite := get_node_or_null("Sprite2D") as Sprite2D

var _state := State.LOCKED
var _player_inside := false


func _ready() -> void:
	if Engine.is_editor_hint():
		set_notify_transform(true)
		return
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	add_to_group(&"level_goal")   # the player checks this group to show its "[E] Interact" prompt
	if not InputMap.has_action(interact_action):
		push_warning("LevelGoal: input action '%s' doesn't exist (Project Settings > Input Map)." % interact_action)

	for t in triggers:
		_watch(t)
	_state = State.UNLOCKED if _all_triggers_active() else State.LOCKED
	_update_sprite()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and snap_to_grid:
		var snapped_pos := position.snapped(Vector2(grid_size, grid_size))
		if not position.is_equal_approx(snapped_pos):
			position = snapped_pos


# True while the goal can be used (unlocked and not used yet)
func is_active() -> bool:
	return _state == State.UNLOCKED


# True if pressing the interact key right now would open the goal (the player is inside it)
func can_interact() -> bool:
	return _state == State.UNLOCKED and _player_inside


# For wiring from code (e.g. a level script) instead of the Inspector
func add_trigger(t: Node) -> void:
	if t in triggers:
		return
	triggers.append(t)
	_watch(t)
	_refresh()


func remove_trigger(t: Node) -> void:
	triggers.erase(t)
	if is_instance_valid(t) and t.is_connected(&"trigger_changed", _on_trigger_changed):
		t.disconnect(&"trigger_changed", _on_trigger_changed)
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if _state != State.UNLOCKED or not _player_inside:
		return
	if not InputMap.has_action(interact_action):
		return
	if event.is_action_pressed(interact_action):
		get_viewport().set_input_as_handled()
		_open()


# The player used the goal: freeze the player where it stands, show the goal open, then tell the level it's cleared
func _open() -> void:
	_state = State.OPEN
	_update_sprite()
	Sfx.play(&"goal_enter", global_position)
	# The level is won now: the run's clock stops here, not `open_delay` later when the level is cleared.
	var level_stats := get_node_or_null("/root/LevelStats")
	if level_stats != null:
		level_stats.stop()
	for body in get_tree().get_nodes_in_group(&"player"):
		if body.has_method(&"freeze_for_goal"):
			body.freeze_for_goal()
	if open_delay > 0.0:
		# Connected to a timer (not awaited) so nothing is left dangling if the level goes away first
		get_tree().create_timer(open_delay).timeout.connect(_finish)
	else:
		_finish()


func _finish() -> void:
	completed.emit(self)


func _watch(t: Node) -> void:
	if t == null or not t.has_signal(&"trigger_changed") or not ("active" in t):
		push_warning("LevelGoal '%s': %s is not a trigger (needs a 'trigger_changed' signal and an 'active' property)." % [name, t])
		return
	if not t.is_connected(&"trigger_changed", _on_trigger_changed):
		t.connect(&"trigger_changed", _on_trigger_changed)


func _all_triggers_active() -> bool:
	for t in triggers:
		# An empty slot or a freed trigger can never be satisfied
		if not is_instance_valid(t) or not t.get(&"active"):
			return false
	return true


func _on_trigger_changed(_active: bool) -> void:
	_refresh()


func _refresh() -> void:
	if _state == State.OPEN:
		return   # already used: it stays open
	var new_state := State.UNLOCKED if _all_triggers_active() else State.LOCKED
	if new_state == _state:
		return
	_state = new_state
	_update_sprite()
	if new_state == State.UNLOCKED:
		Sfx.play(&"goal_unlock", global_position)
	active_changed.emit(is_active())


func _update_sprite() -> void:
	if _sprite == null:
		return
	match _state:
		State.LOCKED:
			_sprite.texture = locked_texture
		State.UNLOCKED:
			_sprite.texture = unlocked_texture
		State.OPEN:
			_sprite.texture = open_texture


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		_player_inside = true


func _on_body_exited(body: Node2D) -> void:
	if body.is_in_group("player"):
		_player_inside = false

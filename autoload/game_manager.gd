extends Node
## Autoload "GameManager": moves between the main menu, level select and levels,
## and owns the in-level pause menu (which is how settings are reached mid-game).

## Emitted right before the running scene is replaced or reloaded.
signal scene_changing

const MAIN_MENU_SCENE := "res://ui/main_menu.tscn"
const LEVEL_SELECT_SCENE := "res://ui/level_select.tscn"
const PAUSE_MENU_SCENE := "res://ui/pause_menu.tscn"
const LEVEL_END_MENU_SCENE := "res://ui/level_end_menu.tscn"

## Number of levels planned. Level select builds its pages from this.
const TOTAL_LEVELS := 16
## Level N lives at this path. Levels whose scene doesn't exist yet show as disabled in level select.
const LEVEL_PATH_FORMAT := "res://levels/level_%02d.tscn"

## Last level started from level select, so it can reopen on the right page.
var last_started_level: int = 0

var _level_number_regex := RegEx.new()
var _level_end_menu: Node  # win/lose overlay, see ui/level_end_menu.gd
var _pause_menu: Node      # in-level pause menu, see ui/pause_menu.gd


func _ready() -> void:
	_bind_move_actions_to_ui_navigation()
	_level_number_regex.compile("level_(\\d+)\\.tscn$")
	var pause_scene := load(PAUSE_MENU_SCENE) as PackedScene
	if pause_scene:
		_pause_menu = pause_scene.instantiate()
		add_child(_pause_menu)
	else:
		push_error("GameManager: could not load %s" % PAUSE_MENU_SCENE)
	var end_menu_scene := load(LEVEL_END_MENU_SCENE) as PackedScene
	if end_menu_scene:
		_level_end_menu = end_menu_scene.instantiate()
		add_child(_level_end_menu)
	else:
		push_error("GameManager: could not load %s" % LEVEL_END_MENU_SCENE)


## True while the level complete / failed overlay is showing (the pause menu must not open over it).
func is_level_end_menu_open() -> bool:
	return _level_end_menu != null and _level_end_menu.is_open()


## Opens the in-level pause menu (used by the HUD's hamburger button). Same as pressing Esc.
func open_pause_menu() -> void:
	if _pause_menu == null or not is_in_level() or is_level_end_menu_open():
		return
	if not _pause_menu.is_open():
		_pause_menu.pause()


## Lets the gameplay movement actions drive UI navigation too, so WASD (or whatever move_* is
## bound to) moves the selection through menus, level select and settings exactly like the
## arrow keys. Copies the bindings at startup, so rebinding move_* later carries over.
func _bind_move_actions_to_ui_navigation() -> void:
	var pairs := {
		&"move_left": &"ui_left",
		&"move_right": &"ui_right",
		&"move_up": &"ui_up",
		&"move_down": &"ui_down",
	}
	for move_action: StringName in pairs:
		var ui_action: StringName = pairs[move_action]
		if not InputMap.has_action(move_action) or not InputMap.has_action(ui_action):
			continue
		for event in InputMap.action_get_events(move_action):
			if not InputMap.action_has_event(ui_action, event):
				InputMap.action_add_event(ui_action, event)


func get_level_path(level: int) -> String:
	return LEVEL_PATH_FORMAT % level


func level_exists(level: int) -> bool:
	return ResourceLoader.exists(get_level_path(level))


## Level 1 is always open; every other level opens once the level before it is completed.
func is_level_unlocked(level: int) -> bool:
	if level <= 1:
		return true
	return get_node("/root/SaveData").is_completed(level - 1)


## True while a level (any scene that inherits BaseLevel) is the running scene.
func is_in_level() -> bool:
	return get_tree().current_scene is BaseLevel


## Level number of the running scene, taken from its file name (level_03.tscn -> 3). 0 if it isn't a numbered level.
func get_current_level_number() -> int:
	var scene := get_tree().current_scene
	if scene == null:
		return 0
	var result := _level_number_regex.search(scene.scene_file_path)
	return int(result.get_string(1)) if result else 0


func go_to_main_menu() -> void:
	_change_scene(MAIN_MENU_SCENE)


func go_to_level_select() -> void:
	_change_scene(LEVEL_SELECT_SCENE)


func start_level(level: int) -> void:
	if not level_exists(level):
		push_warning("GameManager: level %d does not exist yet." % level)
		return
	if not is_level_unlocked(level):
		push_warning("GameManager: level %d is locked until level %d is completed." % [level, level - 1])
		return
	last_started_level = level
	_change_scene(get_level_path(level))


func restart_level() -> void:
	scene_changing.emit()
	get_tree().paused = false
	get_tree().reload_current_scene()


## Called by BaseLevel when the player reaches the goal. Records the clear (and how the run went) in SaveData and
## shows the "Level Complete" overlay (Next Level / Retry / Level Select / Main Menu) with the run's stats beside it.
func on_level_completed() -> void:
	var level := get_current_level_number()
	var stats := _stop_level_stats()
	if level > 0:
		# SaveData is an autoload too; looked up by path so this file compiles
		# even before the editor has registered the autoload.
		get_node("/root/SaveData").mark_completed(level, stats)
		last_started_level = level
		if _level_end_menu != null:
			_level_end_menu.show_completed(level, stats)
		else:
			go_to_level_select()
	else:
		# A level opened directly (not as level_NN.tscn) just restarts.
		restart_level()


## Called when the player loses (death, and any future lose condition such as a timer).
## Shows the end-of-level overlay with `title` (Retry / Level Select / Main Menu) instead of
## restarting instantly. Pass a different title for other lose conditions, e.g. fail_level("Time's Up").
func fail_level(title: String = "You Died") -> void:
	if is_level_end_menu_open():
		return  # already showing an outcome; ignore repeat triggers (e.g. dying twice in a frame)
	_stop_level_stats()
	if _level_end_menu != null:
		_level_end_menu.show_failed(title)
	else:
		restart_level()


## Stops the level's clock and counters (LevelStats) and returns the run's numbers, or {} if there is no LevelStats.
func _stop_level_stats() -> Dictionary:
	var level_stats := get_node_or_null("/root/LevelStats")
	if level_stats == null:
		return {}
	level_stats.stop()
	return level_stats.get_stats()


func _change_scene(path: String) -> void:
	scene_changing.emit()
	get_tree().paused = false
	get_tree().change_scene_to_file(path)

extends Node
## Autoload "GameManager": moves between the main menu, level select and levels,
## and owns the in-level pause menu (which is how settings are reached mid-game).

## Emitted right before the running scene is replaced or reloaded.
signal scene_changing

const MAIN_MENU_SCENE := "res://ui/main_menu.tscn"
const LEVEL_SELECT_SCENE := "res://ui/level_select.tscn"
const PAUSE_MENU_SCENE := "res://ui/pause_menu.tscn"

## Number of levels planned. Level select builds its pages from this.
const TOTAL_LEVELS := 20
## Level N lives at this path. Levels whose scene doesn't exist yet show as disabled in level select.
const LEVEL_PATH_FORMAT := "res://levels/level_%02d.tscn"

## Last level started from level select, so it can reopen on the right page.
var last_started_level: int = 0

var _level_number_regex := RegEx.new()


func _ready() -> void:
	_level_number_regex.compile("level_(\\d+)\\.tscn$")
	var pause_scene := load(PAUSE_MENU_SCENE) as PackedScene
	if pause_scene:
		add_child(pause_scene.instantiate())
	else:
		push_error("GameManager: could not load %s" % PAUSE_MENU_SCENE)


func get_level_path(level: int) -> String:
	return LEVEL_PATH_FORMAT % level


func level_exists(level: int) -> bool:
	return ResourceLoader.exists(get_level_path(level))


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
	last_started_level = level
	_change_scene(get_level_path(level))


func restart_level() -> void:
	scene_changing.emit()
	get_tree().paused = false
	get_tree().reload_current_scene()


## Called by BaseLevel when the player reaches the goal.
func on_level_completed() -> void:
	var level := get_current_level_number()
	if level > 0:
		# SaveData is an autoload too; looked up by path so this file compiles
		# even before the editor has registered the autoload.
		get_node("/root/SaveData").mark_completed(level)
		last_started_level = level
		go_to_level_select()
	else:
		# A level opened directly (not as level_NN.tscn) just restarts.
		restart_level()


func _change_scene(path: String) -> void:
	scene_changing.emit()
	get_tree().paused = false
	get_tree().change_scene_to_file(path)

extends "res://tests/test_case.gd"
## Unit tests for progression and persistence: the save file (SaveData), level unlocking and the level list
## (GameManager), the settings (GameSettings), and a data check of every level scene.
##
## The player's real save file and settings are backed up before the suite runs and restored afterwards.

const SAVE_PATH := "user://save_data.json"
const SaveDataScript := preload("res://autoload/save_data.gd")

var _save_backup := ""
var _had_save := false
var _volume := 0.0
var _music := 0.0
var _sfx := 0.0


func suite_name() -> String:
	return "Progress, saving and levels (SaveData, GameManager, GameSettings)"


func suite_setup() -> void:
	_had_save = FileAccess.file_exists(SAVE_PATH)
	if _had_save:
		_save_backup = FileAccess.get_file_as_string(SAVE_PATH)
	_volume = GameSettings.volume
	_music = GameSettings.music_volume
	_sfx = GameSettings.sfx_volume


func suite_teardown() -> void:
	if _had_save:
		var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		file.store_string(_save_backup)
		file.close()
	elif FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	SaveData.load_data()
	GameSettings.set_volume(_volume, false)
	GameSettings.set_music_volume(_music, false)
	GameSettings.set_sfx_volume(_sfx, false)


func setup() -> void:
	SaveData.wipe()


# --- SaveData ---------------------------------------------------------------------------------------------------------

func test_a_fresh_save_has_no_completed_levels() -> void:
	check_eq(SaveData.get_completed_count(), 0, "no levels completed")
	check(not SaveData.is_completed(1), "level 1 is not completed")


func test_completing_a_level_is_recorded() -> void:
	SaveData.mark_completed(3)
	check(SaveData.is_completed(3), "level 3 is completed")
	check(not SaveData.is_completed(2), "level 2 is not")
	check(not SaveData.is_completed(4), "level 4 is not")
	check_eq(SaveData.get_completed_count(), 1, "exactly one level counts as completed")


func test_completing_the_same_level_twice_counts_once() -> void:
	SaveData.mark_completed(2)
	SaveData.mark_completed(2)
	check_eq(SaveData.get_completed_count(), 1, "a level is only counted once")


func test_invalid_level_numbers_are_ignored() -> void:
	SaveData.mark_completed(0)
	SaveData.mark_completed(-4)
	check_eq(SaveData.get_completed_count(), 0, "level 0 and negative levels cannot be completed")


func test_progress_changed_is_announced() -> void:
	var events: Array = []
	var callback := func() -> void: events.append(true)
	SaveData.progress_changed.connect(callback)
	SaveData.mark_completed(1)
	SaveData.progress_changed.disconnect(callback)
	check_eq(events.size(), 1, "the menus are told when progress changes")


func test_progress_is_written_to_disk_and_read_back() -> void:
	SaveData.mark_completed(1)
	SaveData.mark_completed(5)
	var reloaded := SaveDataScript.new()      # a separate instance reads the same file, like a new game session
	reloaded.load_data()
	check(reloaded.is_completed(1), "level 1 survives a restart")
	check(reloaded.is_completed(5), "level 5 survives a restart")
	check(not reloaded.is_completed(2), "levels that were not completed stay that way")
	check_eq(reloaded.get_completed_count(), 2, "the right number of levels is restored")
	reloaded.free()


func test_wiping_progress_clears_it_everywhere() -> void:
	SaveData.mark_completed(1)
	var wiped: Array = []
	var callback := func() -> void: wiped.append(true)
	SaveData.save_wiped.connect(callback)
	SaveData.wipe()
	SaveData.save_wiped.disconnect(callback)
	check_eq(wiped.size(), 1, "save_wiped is announced")
	check_eq(SaveData.get_completed_count(), 0, "nothing is completed after a wipe")
	var reloaded := SaveDataScript.new()
	reloaded.load_data()
	check_eq(reloaded.get_completed_count(), 0, "the wipe was written to disk too")
	reloaded.free()


func test_a_corrupt_save_file_starts_a_new_game_instead_of_crashing() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	file.store_string("this is { not json")
	file.close()
	var loaded := SaveDataScript.new()
	loaded.load_data()
	check_eq(loaded.get_completed_count(), 0, "unreadable progress is treated as empty")
	loaded.free()


# --- GameManager: level list and unlocking --------------------------------------------------------------------------------

func test_level_paths_are_zero_padded() -> void:
	check_eq(GameManager.get_level_path(1), "res://levels/level_01.tscn", "level 1 path")
	check_eq(GameManager.get_level_path(16), "res://levels/level_16.tscn", "level 16 path")


func test_every_planned_level_exists() -> void:
	for level in range(1, GameManager.TOTAL_LEVELS + 1):
		check(GameManager.level_exists(level), "level %d has a scene" % level)
	check(not GameManager.level_exists(GameManager.TOTAL_LEVELS + 1), "there is no level past the last one")
	check(not GameManager.level_exists(0), "there is no level 0")


func test_only_level_one_is_open_on_a_new_save() -> void:
	check(GameManager.is_level_unlocked(1), "level 1 is always open")
	check(not GameManager.is_level_unlocked(2), "level 2 is locked")
	check(not GameManager.is_level_unlocked(16), "level 16 is locked")


func test_completing_a_level_unlocks_the_next_one_only() -> void:
	SaveData.mark_completed(1)
	check(GameManager.is_level_unlocked(2), "level 2 opens after level 1 is cleared")
	check(not GameManager.is_level_unlocked(3), "level 3 stays locked")
	SaveData.mark_completed(5)
	check(GameManager.is_level_unlocked(6), "level 6 opens after level 5 is cleared")
	check(not GameManager.is_level_unlocked(4), "skipping ahead does not unlock the levels in between")


# --- Level data ---------------------------------------------------------------------------------------------------------------

func test_every_level_loads_with_one_player_and_one_goal() -> void:
	var problems: Array[String] = []
	for level in range(1, GameManager.TOTAL_LEVELS + 1):
		var scene := load(GameManager.get_level_path(level)) as PackedScene
		if scene == null:
			problems.append("level %d does not load" % level)
			continue
		var level_root := scene.instantiate()
		var players := 0
		var goals := 0
		var stack: Array[Node] = [level_root]
		while not stack.is_empty():
			var node: Node = stack.pop_back()
			stack.append_array(node.get_children())
			if node is LevelGoal:
				goals += 1
			var script := node.get_script() as Script
			if script != null and script.resource_path == "res://player.gd":
				players += 1
		if players != 1:
			problems.append("level %d has %d players" % [level, players])
		if goals != 1:
			problems.append("level %d has %d goals" % [level, goals])
		if not (level_root is BaseLevel):
			problems.append("level %d is not a BaseLevel" % level)
		level_root.free()
	check(problems.is_empty(), "every level has exactly one player and one goal: " + ", ".join(problems))
	check(true, "all %d levels were inspected" % GameManager.TOTAL_LEVELS)


# --- GameSettings ---------------------------------------------------------------------------------------------------------------

func test_volumes_are_clamped_to_the_valid_range() -> void:
	GameSettings.set_volume(2.5, false)
	check_eq(GameSettings.volume, 1.0, "master volume cannot exceed 1")
	GameSettings.set_volume(-1.0, false)
	check_eq(GameSettings.volume, 0.0, "master volume cannot go below 0")
	GameSettings.set_music_volume(7.0, false)
	check_eq(GameSettings.music_volume, 1.0, "music volume is clamped")
	GameSettings.set_sfx_volume(-3.0, false)
	check_eq(GameSettings.sfx_volume, 0.0, "sound effect volume is clamped")


func test_unsupported_resolutions_are_rejected() -> void:
	var before := GameSettings.resolution
	GameSettings.set_resolution(Vector2i(123, 45))
	check_eq(GameSettings.resolution, before, "a resolution that is not in the list is ignored")
	check(GameSettings.RESOLUTIONS.has(GameSettings.DEFAULT_RESOLUTION), "the default resolution is one of the choices")

extends Node
## Autoload "SaveData": persistent progress (which levels are completed, ...).
## Settings live in GameSettings, so wiping progress never resets them.

signal progress_changed
signal save_wiped

const SAVE_PATH := "user://save_data.json"
const SAVE_VERSION := 1

## "level number as a string" -> {"completed": bool}.
## Add more per-level fields here later (best time, collectibles, ...).
var _levels: Dictionary = {}


func _ready() -> void:
	load_data()


func is_completed(level: int) -> bool:
	var entry: Dictionary = _levels.get(str(level), {})
	return bool(entry.get("completed", false))


func get_completed_count() -> int:
	var count := 0
	for key in _levels:
		var entry: Dictionary = _levels[key]
		if entry.get("completed", false):
			count += 1
	return count


func mark_completed(level: int) -> void:
	if level <= 0:
		return
	var entry: Dictionary = _levels.get(str(level), {})
	entry["completed"] = true
	_levels[str(level)] = entry
	save_data()
	progress_changed.emit()


## Deletes all progress and writes the empty save to disk.
func wipe() -> void:
	_levels.clear()
	save_data()
	save_wiped.emit()
	progress_changed.emit()


func save_data() -> void:
	var data := {"version": SAVE_VERSION, "levels": _levels}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("SaveData: could not write %s (error %d)" % [SAVE_PATH, FileAccess.get_open_error()])
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()


func load_data() -> void:
	_levels = {}
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if parsed is Dictionary:
		var data: Dictionary = parsed
		var levels: Variant = data.get("levels", {})
		if levels is Dictionary:
			_levels = levels
			return
	push_warning("SaveData: save file could not be read, starting with empty progress.")

extends Node
## Autoload "SaveData": persistent progress (which levels are completed, ...).
## Settings live in GameSettings, so wiping progress never resets them.

signal progress_changed
signal save_wiped

const SAVE_PATH := "user://save_data.json"
const SAVE_VERSION := 1

## The four things a run is judged on, as keys of the stats dictionary. Each level keeps the best run at each one.
const CATEGORIES := ["time", "arrows", "rope_arrows", "ropes_cut"]
## Categories where a bigger number is the better record. By default lower is better in all four
## (fastest, fewest arrows, fewest rope arrows, fewest ropes cut); add "ropes_cut" here to make more cuts better.
const HIGHER_IS_BETTER: Array[String] = []

## "level number as a string" -> {"completed": bool, "records": {...}}.
## "records" maps each category to the full stats of the run that is best at it, in the form LevelStats.get_stats()
## gives: {"time": seconds, "arrows": n, "rope_arrows": n, "ropes_cut": n}. A run that sets several records is stored
## once per category. Saves from before categories have a single "stats" (the fastest run) instead; it is read as the
## record for every category and folded into "records" the next time the level is completed.
## Add more per-level fields here later (collectibles, ...).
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


## Marks the level as completed. `stats` (see LevelStats.get_stats()) is the run that just finished. A record is kept
## per category (see CATEGORIES): the run replaces a category's saved record when it beats it there, so one run can
## set several records at once. Ties are settled by the faster time.
func mark_completed(level: int, stats: Dictionary = {}) -> void:
	if level <= 0:
		return
	var entry: Dictionary = _levels.get(str(level), {})
	entry["completed"] = true
	if _is_valid_stats(stats):
		var records := {}
		for category in CATEGORIES:
			var best := get_stats(level, category)   # (falls back to a pre-categories save's single run)
			records[category] = stats.duplicate() if best.is_empty() or _is_better(stats, best, category) else best
		entry["records"] = records
		entry.erase("stats")   # the old single "fastest run": now carried inside the records above
	_levels[str(level)] = entry
	save_data()
	progress_changed.emit()


## The saved record for `category` ("time", "arrows", "rope_arrows" or "ropes_cut"): the full stats of the run that
## was best at it, in the form LevelStats.get_stats() gives. {} when the level has no record.
func get_stats(level: int, category: String = "time") -> Dictionary:
	var entry: Dictionary = _levels.get(str(level), {})
	var records: Variant = entry.get("records", {})
	if records is Dictionary:
		var record: Variant = (records as Dictionary).get(category, {})
		if record is Dictionary and _is_valid_stats(record):
			return (record as Dictionary).duplicate()
	# Saves from before categories hold one run (the fastest): it is the best known at everything.
	var legacy: Variant = entry.get("stats", {})
	if legacy is Dictionary and _is_valid_stats(legacy):
		return (legacy as Dictionary).duplicate()
	return {}


## Is run `a` better than run `b` at `category`?
func _is_better(a: Dictionary, b: Dictionary, category: String) -> bool:
	var value_a := float(a[category])
	var value_b := float(b[category])
	if not is_equal_approx(value_a, value_b):
		return value_a > value_b if category in HIGHER_IS_BETTER else value_a < value_b
	return category != "time" and float(a["time"]) < float(b["time"])


func _is_valid_stats(stats: Dictionary) -> bool:
	for key in ["time", "arrows", "rope_arrows", "ropes_cut"]:
		if not (stats.get(key) is float or stats.get(key) is int):
			return false
	return true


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

class_name LevelButton
extends Button
## One tile in the level select grid. Shows the level number (gold when the level is completed).
## A level can't be started - and looks "locked" - when its scene doesn't exist yet, or when the
## level before it hasn't been completed.
## Locked buttons are NOT disabled: they can still be selected with the keyboard/gamepad (so
## page navigation always has somewhere to land), they just can't be started.
## Visuals come from the "LevelButton", "CompletedLevelButton" and "LockedLevelButton" types in
## res://ui/menu_theme.tres, so swapping to image assets is done there.

signal level_chosen(level: int)

var level: int = 0
## True when the level can be started: its scene exists and the previous level is completed.
var available: bool = false
var completed: bool = false


func _ready() -> void:
	pressed.connect(_on_pressed)


func _on_pressed() -> void:
	if available:
		level_chosen.emit(level)


## Call after adding the button to the tree.
## `scene_exists`: the level scene exists. `is_unlocked`: the previous level has been completed.
func setup(level_number: int, scene_exists: bool, is_completed: bool, is_unlocked: bool = true) -> void:
	level = level_number
	available = scene_exists and is_unlocked
	completed = is_completed and available
	text = str(level_number)
	if not scene_exists:
		tooltip_text = "Coming soon"
	elif not is_unlocked:
		tooltip_text = "Complete level %d to unlock" % (level_number - 1)
	else:
		tooltip_text = ""
	if not available:
		theme_type_variation = &"LockedLevelButton"
	elif completed:
		theme_type_variation = &"CompletedLevelButton"
	else:
		theme_type_variation = &"LevelButton"

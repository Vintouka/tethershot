class_name LevelButton
extends Button
## One tile in the level select grid. Shows the level number, a mark when the level is
## completed, and is disabled when the level scene doesn't exist yet.
## Visuals come from the "LevelButton" type in res://ui/menu_theme.tres, so swapping to
## image assets is done there; the CompletedMark node can be replaced by a TextureRect.

signal level_chosen(level: int)

var level: int = 0

@onready var _completed_mark: Control = $CompletedMark


func _ready() -> void:
	pressed.connect(func() -> void: level_chosen.emit(level))


## Call after adding the button to the tree.
func setup(level_number: int, available: bool, completed: bool) -> void:
	level = level_number
	text = str(level_number)
	disabled = not available
	_completed_mark.visible = completed
	tooltip_text = "" if available else "Coming soon"

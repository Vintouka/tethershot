class_name BaseLevel
extends Node2D
## Every level inherits from base_level.tscn. It listens to the level's LevelGoal and ends the level.

signal level_completed


func _ready() -> void:
	# Children are ready before their parent, so every goal has already joined its group
	for goal in get_tree().get_nodes_in_group(&"level_goal"):
		if is_ancestor_of(goal):
			goal.completed.connect(_on_goal_completed)


func complete_level() -> void:
	level_completed.emit()
	# GameManager records the clear in SaveData and shows the Level Complete overlay.
	# (Autoloads are looked up by path so this script also compiles in an editor session
	# that hasn't picked up the autoload yet.)
	get_node("/root/GameManager").on_level_completed()


func _on_goal_completed(_goal: LevelGoal) -> void:
	complete_level()

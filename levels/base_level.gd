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
	# TODO: load the next level once there is one. Until then, clearing a level just restarts it.
	get_tree().reload_current_scene()


func _on_goal_completed(_goal: LevelGoal) -> void:
	complete_level()

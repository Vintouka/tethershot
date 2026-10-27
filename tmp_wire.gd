@tool
extends Node
## Temporary helper: sets the goal's triggers from the editor. Deleted right after use.

@export var run := false:
	set(value):
		if not value or not is_inside_tree():
			return
		var root := get_tree().edited_scene_root
		var goal := root.get_node("LevelGoal")
		var target := root.get_node("ArrowTarget")
		var list: Array[Node] = [target]
		goal.triggers = list
		print("wired triggers: ", goal.triggers)

class_name Sfx
extends RefCounted
## One-line way to play a sound effect from any script:
##
##     Sfx.play(&"door_open", global_position)     # a sound that happens somewhere in the level
##     Sfx.play(&"player_jump")                    # a sound with no position
##
## It hands the sound to the AudioManager autoload. If there is no AudioManager (inside the editor, where autoloads
## don't run, e.g. from a @tool script) it quietly does nothing, so objects never need an editor check.
## Sound names and their files are listed in res://audio/sfx/README.txt


static func play(sfx_name: StringName, at: Vector2 = Vector2.INF, volume_offset_db: float = 0.0) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var manager := tree.root.get_node_or_null("AudioManager")
	if manager != null:
		manager.play_sfx(sfx_name, at, volume_offset_db)

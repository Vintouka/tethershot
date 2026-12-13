extends Node
## Autoload "LevelStats": what the player has done so far in the level they are playing right now.
##
## BaseLevel calls begin() when a level loads (a retry reloads the level, so every attempt starts from zero).
## The clock and the counters run until stop() is called: when the player uses the exit (LevelGoal), when the
## level is lost, or when the scene changes. Everything that happens after that is not counted.
##
## What is counted, and by whom:
##   arrows_shot / rope_arrows_shot  Player._shoot() - only the player's own arrows (arrow shooters don't count).
##                                   rope_arrows_shot is part of arrows_shot, not in addition to it.
##   ropes_cut                       Rope.snap() - one for every rope that really gets cut: by an arrow, a torch, an
##                                   explosion, a moving platform dragging it apart, or because what it was tied to
##                                   was destroyed. Player.arrow_removed() adds the one rope that doesn't go through
##                                   snap(): the player's tether, when the arrow holding it is destroyed.
##                                   A rope arrow that flies out of the level and is erased takes its (still trailing)
##                                   rope with it without snapping it, so that is not a cut.
##   time                            Seconds of play. The clock stops while the game is paused.
##
## GameManager.on_level_completed() reads get_stats() and hands it to SaveData and the level end menu.

var time := 0.0
var arrows_shot := 0
var rope_arrows_shot := 0
var ropes_cut := 0

var _running := false
var _skip_next_frame := false   # the first frame after begin() also holds the time the level took to load


func _ready() -> void:
	# GameManager is looked up by path so this file compiles in an editor session that hasn't picked up the autoload yet.
	var game_manager := get_node_or_null("/root/GameManager")
	if game_manager != null:
		game_manager.scene_changing.connect(stop)


func _process(delta: float) -> void:
	if not _running:
		return
	if _skip_next_frame:
		_skip_next_frame = false
		return
	time += delta


## Starts a fresh run: everything back to zero, clock running.
func begin() -> void:
	time = 0.0
	arrows_shot = 0
	rope_arrows_shot = 0
	ropes_cut = 0
	_running = true
	_skip_next_frame = true


## Stops the clock and the counters. Safe to call at any time, any number of times.
func stop() -> void:
	_running = false


func is_running() -> bool:
	return _running


func record_arrow_shot(is_rope_arrow: bool) -> void:
	if not _running:
		return
	arrows_shot += 1
	if is_rope_arrow:
		rope_arrows_shot += 1


func record_rope_cut() -> void:
	if _running:
		ropes_cut += 1


## The numbers of this run, in the form SaveData stores and LevelStatsView shows.
func get_stats() -> Dictionary:
	return {
		"time": time,
		"arrows": arrows_shot,
		"rope_arrows": rope_arrows_shot,
		"ropes_cut": ropes_cut,
	}

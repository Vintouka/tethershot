extends CanvasLayer
## End-of-level overlay, instanced once by the GameManager autoload (like the pause menu).
## One menu for every way a level can end; the game is paused while it is open:
##   show_completed(level, stats) - "Level N Complete!" with Next Level (if there is one), Retry, Level Select, Main Menu,
##                                  and a panel beside it with the stats of the run (time, arrows, rope arrows, ropes cut)
##   show_failed(title)           - a lose condition: the title (default "You Died") with Retry, Level Select, Main Menu
## GameManager.on_level_completed() and GameManager.fail_level() are the entry points other scripts use.

const COMPLETE_COLOR := Color(0.96, 0.72, 0.25)  # gold, same as the completed level buttons
const FAILED_COLOR := Color(0.9, 0.3, 0.3)

@onready var _ui: Control = $UI
@onready var _title: Label = $UI/Center/Panel/Margin/Column/Title
@onready var _next_button: Button = $UI/Center/Panel/Margin/Column/NextLevelButton
@onready var _retry_button: Button = $UI/Center/Panel/Margin/Column/RetryButton
@onready var _level_select_button: Button = $UI/Center/Panel/Margin/Column/LevelSelectButton
@onready var _main_menu_button: Button = $UI/Center/Panel/Margin/Column/MainMenuButton
@onready var _stats_panel: Control = $UI/StatsPanel
@onready var _stats_view: LevelStatsView = $UI/StatsPanel/Margin/StatsView

var _game_manager: Node
var _next_level := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keeps running while the tree is paused
	_game_manager = get_node("/root/GameManager")
	_game_manager.scene_changing.connect(_on_scene_changing)
	_ui.hide()
	_next_button.pressed.connect(_on_next_pressed)
	_retry_button.pressed.connect(func() -> void: _game_manager.restart_level())
	_level_select_button.pressed.connect(func() -> void: _game_manager.go_to_level_select())
	_main_menu_button.pressed.connect(func() -> void: _game_manager.go_to_main_menu())


func is_open() -> bool:
	return _ui.visible


## The level was beaten. Offers Next Level when the following level's scene exists, and shows the run's `stats`
## (the dictionary LevelStats.get_stats() gives) in the panel beside the menu. Without stats the panel stays hidden.
func show_completed(level: int, stats: Dictionary = {}) -> void:
	_next_level = level + 1
	Sfx.play(&"level_complete")
	_stats_panel.visible = not stats.is_empty()
	if not stats.is_empty():
		_stats_view.show_stats("", stats)
	_open("Level %d Complete!" % level, COMPLETE_COLOR, _game_manager.level_exists(_next_level))


## The level was lost. `title` says why: "You Died", "Time's Up", ...  (a lost run has no stats panel)
func show_failed(title: String = "You Died") -> void:
	_stats_panel.hide()
	_open(title, FAILED_COLOR, false)


func _open(title: String, color: Color, offer_next_level: bool) -> void:
	_title.text = title
	_title.add_theme_color_override(&"font_color", color)
	_next_button.visible = offer_next_level
	get_tree().paused = true
	_ui.show()
	(_next_button if offer_next_level else _retry_button).grab_focus()


func _on_next_pressed() -> void:
	_game_manager.start_level(_next_level)


func _on_scene_changing() -> void:
	_ui.hide()

extends CanvasLayer
## "Level Complete" overlay, instanced once by the GameManager autoload (like the pause menu).
## GameManager calls show_for_level() when the player reaches the goal. The game is paused while
## it is open. "Next Level" is hidden when there is no next level (e.g. after the last one).

@onready var _ui: Control = $UI
@onready var _title: Label = $UI/Center/Panel/Margin/Column/Title
@onready var _next_button: Button = $UI/Center/Panel/Margin/Column/NextLevelButton
@onready var _level_select_button: Button = $UI/Center/Panel/Margin/Column/LevelSelectButton
@onready var _main_menu_button: Button = $UI/Center/Panel/Margin/Column/MainMenuButton

var _game_manager: Node
var _next_level := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keeps running while the tree is paused
	_game_manager = get_node("/root/GameManager")
	_game_manager.scene_changing.connect(_on_scene_changing)
	_ui.hide()
	_next_button.pressed.connect(_on_next_pressed)
	_level_select_button.pressed.connect(func() -> void: _game_manager.go_to_level_select())
	_main_menu_button.pressed.connect(func() -> void: _game_manager.go_to_main_menu())


func is_open() -> bool:
	return _ui.visible


func show_for_level(level: int) -> void:
	_next_level = level + 1
	var has_next: bool = _game_manager.level_exists(_next_level)
	_title.text = "Level %d Complete!" % level
	_next_button.visible = has_next
	get_tree().paused = true
	_ui.show()
	(_next_button if has_next else _level_select_button).grab_focus()


func _on_next_pressed() -> void:
	_game_manager.start_level(_next_level)


func _on_scene_changing() -> void:
	_ui.hide()

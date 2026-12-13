extends CanvasLayer
## In-level pause menu, instanced once by the GameManager autoload.
## Esc pauses/resumes while a level is running; Settings opens the shared settings overlay
## (without the wipe-save button). It never shows in the main menu or level select.

@onready var _ui: Control = $UI
@onready var _pause_panel: Control = $UI/PausePanel
@onready var _resume_button: Button = $UI/PausePanel/Panel/Margin/Column/ResumeButton
@onready var _restart_button: Button = $UI/PausePanel/Panel/Margin/Column/RestartButton
@onready var _settings_button: Button = $UI/PausePanel/Panel/Margin/Column/SettingsButton
@onready var _level_select_button: Button = $UI/PausePanel/Panel/Margin/Column/LevelSelectButton
@onready var _main_menu_button: Button = $UI/PausePanel/Panel/Margin/Column/MainMenuButton
@onready var _settings_menu: SettingsMenu = $UI/SettingsMenu

var _game_manager: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keeps running while the tree is paused
	_game_manager = get_node("/root/GameManager")
	_game_manager.scene_changing.connect(_on_scene_changing)
	_ui.hide()
	_resume_button.pressed.connect(resume)
	_restart_button.pressed.connect(func() -> void: _game_manager.restart_level())
	_settings_button.pressed.connect(_on_settings_pressed)
	_level_select_button.pressed.connect(func() -> void: _game_manager.go_to_level_select())
	_main_menu_button.pressed.connect(func() -> void: _game_manager.go_to_main_menu())
	_settings_menu.closed.connect(_on_settings_closed)


func is_open() -> bool:
	return _ui.visible


func pause() -> void:
	if not _game_manager.is_in_level():
		return
	get_tree().paused = true
	_pause_panel.show()
	_ui.show()
	_resume_button.grab_focus()


func resume() -> void:
	get_tree().paused = false
	_settings_menu.hide()
	_ui.hide()


func _unhandled_input(event: InputEvent) -> void:
	# P pauses too: in a fullscreen browser, Esc is taken by the browser to leave fullscreen
	var p_pressed: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_P
	if not (p_pressed or event.is_action_pressed(&"ui_cancel")):
		return
	if not _game_manager.is_in_level() or _game_manager.is_level_end_menu_open():
		return
	if _settings_menu.visible:
		return  # the settings menu closes itself on Esc
	if is_open():
		resume()
	else:
		pause()
	get_viewport().set_input_as_handled()


func _on_settings_pressed() -> void:
	_pause_panel.hide()
	_settings_menu.open(false)  # false: wiping save data is only offered from the main menu


func _on_settings_closed() -> void:
	_pause_panel.show()
	_settings_button.grab_focus()


func _on_scene_changing() -> void:
	_settings_menu.hide()
	_ui.hide()

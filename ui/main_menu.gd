extends Control
## Main menu: Play (level select), Settings, Quit Game.
## Settings opened from here include the "wipe save data" button.

@onready var _menu: Control = $Menu
@onready var _play_button: Button = $Menu/Column/PlayButton
@onready var _settings_button: Button = $Menu/Column/SettingsButton
@onready var _quit_button: Button = $Menu/Column/QuitButton
@onready var _settings_menu: SettingsMenu = $SettingsMenu


func _ready() -> void:
	_play_button.pressed.connect(_on_play_pressed)
	_settings_button.pressed.connect(_on_settings_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_settings_menu.closed.connect(_on_settings_closed)
	_play_button.grab_focus()
	if OS.has_feature("web"):
		_quit_button.hide()   # a game can't close its browser tab: quitting would just freeze it


func _on_play_pressed() -> void:
	get_node("/root/GameManager").go_to_level_select()


func _on_settings_pressed() -> void:
	_menu.hide()
	_settings_menu.open(true)  # true: allow wiping save data (main menu only)


func _on_settings_closed() -> void:
	_menu.show()
	_settings_button.grab_focus()


func _on_quit_pressed() -> void:
	get_tree().quit()

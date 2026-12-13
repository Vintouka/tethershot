class_name SettingsMenu
extends Control
## Settings overlay: resolution, display mode, volume (master / music / sound effects), and (main menu only) wiping save data.
## Instanced by the main menu and by the in-level pause menu. Call open() to show it and
## listen for `closed` to know when to put the previous menu back.

signal closed

const WIPE_CONFIRM_SECONDS := 4.0

var _wipe_armed := false
var _wipe_token := 0

@onready var _resolution_option: OptionButton = $Center/Panel/Margin/Content/Options/ResolutionOption
@onready var _window_mode_option: OptionButton = $Center/Panel/Margin/Content/Options/WindowModeOption
@onready var _volume_slider: HSlider = $Center/Panel/Margin/Content/Options/VolumeRow/VolumeSlider
@onready var _volume_value: Label = $Center/Panel/Margin/Content/Options/VolumeRow/VolumeValue
@onready var _music_slider: HSlider = $Center/Panel/Margin/Content/Options/MusicRow/MusicSlider
@onready var _music_value: Label = $Center/Panel/Margin/Content/Options/MusicRow/MusicValue
@onready var _sfx_slider: HSlider = $Center/Panel/Margin/Content/Options/SfxRow/SfxSlider
@onready var _sfx_value: Label = $Center/Panel/Margin/Content/Options/SfxRow/SfxValue
@onready var _wipe_button: Button = $Center/Panel/Margin/Content/WipeButton
@onready var _back_button: Button = $Center/Panel/Margin/Content/BackButton

# Autoloads, looked up by path (works even if the editor hasn't registered them yet).
@onready var _settings: Node = get_node("/root/GameSettings")
@onready var _save: Node = get_node("/root/SaveData")


func _ready() -> void:
	_populate_options()
	if OS.has_feature("web"):
		# The web page decides how big the game is (itch.io has its own fullscreen button)
		for row: String in ["ResolutionLabel", "ResolutionOption", "WindowModeLabel", "WindowModeOption"]:
			($Center/Panel/Margin/Content/Options.get_node(row) as Control).hide()
	_resolution_option.item_selected.connect(_on_resolution_selected)
	_window_mode_option.item_selected.connect(_on_window_mode_selected)
	_volume_slider.value_changed.connect(_on_volume_changed)
	_volume_slider.drag_ended.connect(_on_volume_drag_ended)
	_music_slider.value_changed.connect(_on_music_volume_changed)
	_music_slider.drag_ended.connect(_on_volume_drag_ended)
	_sfx_slider.value_changed.connect(_on_sfx_volume_changed)
	_sfx_slider.drag_ended.connect(_on_sfx_drag_ended)
	_wipe_button.pressed.connect(_on_wipe_pressed)
	_back_button.pressed.connect(close)
	# Shown only when opened with open(); an instance placed in a scene starts hidden.
	if get_parent() != null and get_tree().current_scene == self:
		open(true)  # opened directly (F6) for testing
	else:
		hide()


## Shows the menu. `allow_wipe` is true only from the main menu: the wipe button is hidden otherwise.
func open(allow_wipe: bool = false) -> void:
	_sync_from_settings()
	_wipe_button.visible = allow_wipe
	_disarm_wipe()
	show()
	_back_button.grab_focus()


func close() -> void:
	if not visible:
		return
	_settings.save_settings()
	_disarm_wipe()
	hide()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _populate_options() -> void:
	_resolution_option.clear()
	for res: Vector2i in _settings.RESOLUTIONS:
		_resolution_option.add_item("%d x %d" % [res.x, res.y])
	_window_mode_option.clear()
	# Order matches GameSettings.WindowModeSetting: WINDOWED, BORDERLESS, FULLSCREEN.
	_window_mode_option.add_item("Windowed")
	_window_mode_option.add_item("Borderless")
	_window_mode_option.add_item("Fullscreen")


func _sync_from_settings() -> void:
	_resolution_option.select(_settings.RESOLUTIONS.find(_settings.resolution))
	_window_mode_option.select(_settings.window_mode)
	_volume_slider.set_value_no_signal(roundf(_settings.volume * 100.0))
	_music_slider.set_value_no_signal(roundf(_settings.music_volume * 100.0))
	_sfx_slider.set_value_no_signal(roundf(_settings.sfx_volume * 100.0))
	_update_volume_labels()
	_update_resolution_enabled()


func _update_resolution_enabled() -> void:
	# Exclusive fullscreen runs at the desktop resolution, so the size choice doesn't apply.
	_resolution_option.disabled = _settings.window_mode == _settings.WindowModeSetting.FULLSCREEN


func _update_volume_labels() -> void:
	_volume_value.text = "%d%%" % int(_volume_slider.value)
	_music_value.text = "%d%%" % int(_music_slider.value)
	_sfx_value.text = "%d%%" % int(_sfx_slider.value)


func _on_resolution_selected(index: int) -> void:
	_settings.set_resolution(_settings.RESOLUTIONS[index])


func _on_window_mode_selected(index: int) -> void:
	_settings.set_window_mode(index)
	_update_resolution_enabled()


func _on_volume_changed(value: float) -> void:
	_settings.set_volume(value / 100.0, false)
	_update_volume_labels()


func _on_music_volume_changed(value: float) -> void:
	_settings.set_music_volume(value / 100.0, false)
	_update_volume_labels()


func _on_sfx_volume_changed(value: float) -> void:
	_settings.set_sfx_volume(value / 100.0, false)
	_update_volume_labels()


func _on_volume_drag_ended(_changed: bool) -> void:
	_settings.save_settings()


## Saves, and plays a sound so you can hear the new sound-effect level.
func _on_sfx_drag_ended(_changed: bool) -> void:
	_settings.save_settings()
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call(&"play_sfx", &"ui_click")


## Two-step: the first press arms the button, a second press within a few seconds wipes.
func _on_wipe_pressed() -> void:
	if not _wipe_armed:
		_wipe_armed = true
		_wipe_button.text = "Confirm Reset Data?"
		_wipe_token += 1
		var token := _wipe_token
		await get_tree().create_timer(WIPE_CONFIRM_SECONDS).timeout
		if token == _wipe_token:
			_disarm_wipe()
		return
	_save.wipe()
	_disarm_wipe()
	_wipe_button.text = "Save Data Reset"
	_wipe_token += 1
	var done_token := _wipe_token
	await get_tree().create_timer(1.5).timeout
	if done_token == _wipe_token:
		_disarm_wipe()


func _disarm_wipe() -> void:
	_wipe_armed = false
	_wipe_token += 1
	_wipe_button.text = "Reset Save Data"

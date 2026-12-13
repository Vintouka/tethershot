extends Node
## Autoload "GameSettings": resolution, window mode and volume (master, music, sound effects).
## Loads from and saves to user://settings.cfg, and applies the values to the window / audio.

signal settings_changed

enum WindowModeSetting { WINDOWED, BORDERLESS, FULLSCREEN }

const SETTINGS_PATH := "user://settings.cfg"
const AUDIO_BUS := &"Master"
const MUSIC_BUS := &"Music"
const SFX_BUS := &"SFX"

## Resolutions offered in the settings menu.
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1366, 768),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3840, 2160),
]
const DEFAULT_RESOLUTION := Vector2i(1280, 720)
const DEFAULT_VOLUME := 0.5
const DEFAULT_MUSIC_VOLUME := 0.25
const DEFAULT_SFX_VOLUME := 0.5

var resolution: Vector2i = DEFAULT_RESOLUTION
## One of WindowModeSetting. Windowed and Borderless use `resolution` as the window size
## (borderless at your screen's size looks like borderless fullscreen).
## Fullscreen is exclusive fullscreen and ignores `resolution`.
var window_mode: int = WindowModeSetting.WINDOWED
## Linear, 0.0 (silent) to 1.0 (full). Drives the Master bus, which scales everything.
var volume: float = DEFAULT_VOLUME
## Linear, 0.0 to 1.0. Drives the Music bus (sits under Master).
var music_volume: float = DEFAULT_MUSIC_VOLUME
## Linear, 0.0 to 1.0. Drives the SFX bus (sits under Master).
var sfx_volume: float = DEFAULT_SFX_VOLUME


func _ready() -> void:
	load_settings()
	apply_all()


func apply_all() -> void:
	apply_volume()
	apply_window()


func set_resolution(value: Vector2i) -> void:
	if not RESOLUTIONS.has(value):
		return
	resolution = value
	apply_window()
	save_settings()
	settings_changed.emit()


func set_window_mode(value: int) -> void:
	window_mode = clampi(value, WindowModeSetting.WINDOWED, WindowModeSetting.FULLSCREEN)
	apply_window()
	save_settings()
	settings_changed.emit()


## Pass persist = false while a slider is being dragged and call save_settings() when it ends.
func set_volume(value: float, persist: bool = true) -> void:
	volume = clampf(value, 0.0, 1.0)
	apply_volume()
	if persist:
		save_settings()
	settings_changed.emit()


func set_music_volume(value: float, persist: bool = true) -> void:
	music_volume = clampf(value, 0.0, 1.0)
	apply_volume()
	if persist:
		save_settings()
	settings_changed.emit()


func set_sfx_volume(value: float, persist: bool = true) -> void:
	sfx_volume = clampf(value, 0.0, 1.0)
	apply_volume()
	if persist:
		save_settings()
	settings_changed.emit()


## Applies master, music and sound-effect volume to their buses.
func apply_volume() -> void:
	_apply_bus_volume(AUDIO_BUS, volume)
	_apply_bus_volume(MUSIC_BUS, music_volume)
	_apply_bus_volume(SFX_BUS, sfx_volume)


func _apply_bus_volume(bus_name: StringName, linear: float) -> void:
	var bus := _ensure_bus(bus_name)
	if bus < 0:
		return
	AudioServer.set_bus_mute(bus, linear <= 0.001)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(linear, 0.001)))


# The Music / SFX buses are normally created by AudioManager, but autoload order isn't guaranteed, so make sure they exist.
func _ensure_bus(bus_name: StringName) -> int:
	var index := AudioServer.get_bus_index(bus_name)
	if index != -1 or bus_name == AUDIO_BUS:
		return index
	AudioServer.add_bus()
	index = AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, AUDIO_BUS)
	return index


func apply_window() -> void:
	if OS.has_feature("web"):
		return   # the browser owns the canvas: there is no window to size or move
	var window := get_window()
	if window_mode == WindowModeSetting.FULLSCREEN:
		window.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
		return
	var was_fullscreen := window.mode != Window.MODE_WINDOWED
	window.mode = Window.MODE_WINDOWED
	window.borderless = window_mode == WindowModeSetting.BORDERLESS
	if was_fullscreen:
		# Some platforms ignore a resize in the same frame the fullscreen mode is left.
		await get_tree().process_frame
	window.size = _fit_to_screen(resolution)
	window.move_to_center()


func save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("display", "resolution", resolution)
	config.set_value("display", "window_mode", window_mode)
	config.set_value("audio", "volume", volume)
	config.set_value("audio", "music_volume", music_volume)
	config.set_value("audio", "sfx_volume", sfx_volume)
	var err := config.save(SETTINGS_PATH)
	if err != OK:
		push_error("GameSettings: could not write %s (error %d)" % [SETTINGS_PATH, err])


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	var saved_resolution: Variant = config.get_value("display", "resolution", DEFAULT_RESOLUTION)
	if saved_resolution is Vector2i and RESOLUTIONS.has(saved_resolution):
		resolution = saved_resolution
	var saved_mode := int(config.get_value("display", "window_mode", WindowModeSetting.WINDOWED))
	window_mode = clampi(saved_mode, WindowModeSetting.WINDOWED, WindowModeSetting.FULLSCREEN)
	volume = clampf(float(config.get_value("audio", "volume", DEFAULT_VOLUME)), 0.0, 1.0)
	music_volume = clampf(float(config.get_value("audio", "music_volume", DEFAULT_MUSIC_VOLUME)), 0.0, 1.0)
	sfx_volume = clampf(float(config.get_value("audio", "sfx_volume", DEFAULT_SFX_VOLUME)), 0.0, 1.0)


## Keeps a window that is bigger than the screen from hanging off it.
func _fit_to_screen(size: Vector2i) -> Vector2i:
	var screen := get_window().current_screen
	var limit := DisplayServer.screen_get_size(screen)
	if window_mode == WindowModeSetting.WINDOWED:
		limit = DisplayServer.screen_get_usable_rect(screen).size
	return Vector2i(mini(size.x, limit.x), mini(size.y, limit.y))

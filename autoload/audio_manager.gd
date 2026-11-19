extends Node
## Autoload "AudioManager": background music and sound effects for the whole game.
##
## NOTHING needs to be placed in a level. Add your audio files to the project using the names below and they
## are picked up automatically (a sound with no file is simply silent, so you can add them one at a time).
##
## MUSIC  (res://audio/music/)
##   menu.ogg   plays in the main menu and level select
##   level.ogg  plays in every level (any scene that inherits BaseLevel)
##   Music keeps playing across scene changes, and crossfades when the track changes.
##
## SOUND EFFECTS  (res://audio/sfx/)  -  one file per name in SFX_SETTINGS below, e.g. res://audio/sfx/door_open.ogg
##   The objects play their own sounds, e.g. Door calls  AudioManager.play_sfx(&"door_open", global_position)
##
## File types tried for every name: .ogg, .wav, .mp3 (see EXTENSIONS). .ogg is recommended (loops cleanly, small).
## Volume: GameSettings drives the Master bus, so the settings-menu slider affects everything here too.
## Music and sound effects each have their own bus (Music / SFX, created automatically) for future sliders.

const MUSIC_DIR := "res://audio/music/"
const SFX_DIR := "res://audio/sfx/"
const EXTENSIONS: Array[String] = ["ogg", "wav", "mp3"]

const MUSIC_BUS := &"Music"
const SFX_BUS := &"SFX"

# --- Music ---------------------------------------------------------------------------------------------------------

## Scenes that play the menu track. Any scene that inherits BaseLevel plays the level track.
const MENU_SCENES: Array[String] = ["res://ui/main_menu.tscn", "res://ui/level_select.tscn"]
const MENU_TRACK := &"menu"
const LEVEL_TRACK := &"level"
## How loud the music is (dB, 0 = the file's own volume). Lower this if the music drowns out the effects.
const MUSIC_VOLUME_DB := -6.0
## Seconds the old track takes to fade out while the new one fades in.
const MUSIC_FADE_TIME := 0.8

# --- Sound effects ---------------------------------------------------------------------------------------------------

## Every sound effect the game plays. Tune a sound here without touching the objects:
##   volume           - this sound's own volume as a fraction of the file: 1.0 = 100%, 0.1 = 10%. The SFX slider scales it
##                      on top (a 0.1 sound with the slider at 50% plays at 5% of the file's volume)
##   pitch_variation  - random pitch change per play, e.g. 0.08 = up to 8% higher or lower (stops repeats sounding robotic)
const SFX_SETTINGS := {
	&"arrow_shoot": {"volume": 0.6, "pitch_variation": 0.05},     # every arrow leaving the player or an arrow shooter
	&"arrow_hit": {"volume": 0.6, "pitch_variation": 0.10},       # an arrow sticking into something
	&"barrel_explode": {"volume": 1.0, "pitch_variation": 0.05},
	&"door_open": {"volume": 1.0, "pitch_variation": 0.0},
	&"door_close": {"volume": 0.7, "pitch_variation": 0.0},
	&"goal_unlock": {"volume": 1.0, "pitch_variation": 0.0},       # the level exit becoming usable
	&"goal_enter": {"volume": 1.0, "pitch_variation": 0.0},        # the player using the exit
	&"lever": {"volume": 0.8, "pitch_variation": 0.0},
	&"plate_down": {"volume": 0.7, "pitch_variation": 0.0},       # pressure plate pressed
	&"plate_up": {"volume": 0.7, "pitch_variation": 0.0},         # pressure plate released
	&"target_hit": {"volume": 0.8, "pitch_variation": 0.0},       # arrow target triggered
	&"gem_on": {"volume": 0.8, "pitch_variation": 0.0},           # a gem lighting up
	&"rope_cut": {"volume": 0.8, "pitch_variation": 0.05},
	&"player_jump": {"volume": 0.5, "pitch_variation": 0.05},
	&"player_land": {"volume": 0.5, "pitch_variation": 0.05},
	&"player_death": {"volume": 0.3, "pitch_variation": 0.0},
	&"level_complete": {"volume": 1.0, "pitch_variation": 0.0},    # jingle when the level-complete menu appears
	&"ui_click": {"volume": 0.6, "pitch_variation": 0.0},         # any button press, in every menu (automatic)
}
## Name of the sound every button plays when pressed. Set to &"" to turn button sounds off.
const UI_CLICK_SOUND := &"ui_click"

## Sounds that happen somewhere in the level fade out with distance from the camera and pan left/right.
## Beyond this many pixels they are silent.
const SFX_MAX_DISTANCE := 2400.0
const SFX_PANNING := 0.6
## How many sounds can play at once (more than this and the oldest is cut off).
const SFX_VOICES := 12
const SFX_VOICES_POSITIONAL := 16
## Pass as `at` (the default) to play a sound with no position, at full volume.
const NO_POSITION := Vector2.INF

## Turn on to print a line (once per sound) when a sound has no file yet. Handy to check you named a file right.
const REPORT_MISSING := false

const SILENT_DB := -80.0

var _music_players: Array[AudioStreamPlayer] = []
var _music_active := 0
var _music_has_stream := false
var _music_tween: Tween
var _current_track: StringName = &""
var _last_scene_id := 0

var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_players_2d: Array[AudioStreamPlayer2D] = []
var _sfx_cursor := 0
var _sfx_cursor_2d := 0

var _stream_cache := {}   # path prefix + name -> AudioStream (null if there is no file)
var _reported := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # music and sounds keep going while the game is paused (pause menu, level end)
	_ensure_bus(MUSIC_BUS)
	_ensure_bus(SFX_BUS)

	for i in 2:   # two music players so tracks can crossfade
		var player := AudioStreamPlayer.new()
		player.bus = MUSIC_BUS
		player.volume_db = SILENT_DB
		player.finished.connect(_on_music_finished.bind(player))
		add_child(player)
		_music_players.append(player)

	for i in SFX_VOICES:
		var player := AudioStreamPlayer.new()
		player.bus = SFX_BUS
		add_child(player)
		_sfx_players.append(player)

	for i in SFX_VOICES_POSITIONAL:
		var player := AudioStreamPlayer2D.new()
		player.bus = SFX_BUS
		player.max_distance = SFX_MAX_DISTANCE
		player.panning_strength = SFX_PANNING
		add_child(player)
		_sfx_players_2d.append(player)

	# Every button in the game gets a click sound without being edited
	if UI_CLICK_SOUND != &"":
		get_tree().node_added.connect(_on_node_added)
		_hook_buttons(get_tree().root)


# Picks the music from whichever scene is running, so no menu or level has to ask for it
func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.get_instance_id() == _last_scene_id:
		return
	_last_scene_id = scene.get_instance_id()
	var track := _track_for_scene(scene)
	if track != &"":
		play_music(track)


func _track_for_scene(scene: Node) -> StringName:
	if scene is BaseLevel:
		return LEVEL_TRACK
	if MENU_SCENES.has(scene.scene_file_path):
		return MENU_TRACK
	return &""   # some other scene: leave whatever is playing alone


# --- Music -----------------------------------------------------------------------------------------------------------

## Crossfades to res://audio/music/<track>.ogg (or .wav / .mp3). Does nothing if that track is already playing.
## An empty name, or a track with no file, fades the music out to silence.
func play_music(track: StringName) -> void:
	if track == _current_track:
		return
	_current_track = track

	var stream := _load_stream(MUSIC_DIR, track)
	var outgoing := _music_players[_music_active]
	if stream == null and not outgoing.playing:
		_music_has_stream = false
		return

	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = create_tween().set_parallel(true)

	if outgoing.playing:
		_music_tween.tween_property(outgoing, "volume_db", SILENT_DB, MUSIC_FADE_TIME)

	_music_has_stream = stream != null
	if stream != null:
		_enable_loop(stream)
		_music_active = 1 - _music_active
		var incoming := _music_players[_music_active]
		incoming.stream = stream
		incoming.volume_db = SILENT_DB
		incoming.play()
		_music_tween.tween_property(incoming, "volume_db", MUSIC_VOLUME_DB, MUSIC_FADE_TIME)

	if outgoing.playing:
		_music_tween.chain().tween_callback(outgoing.stop)


## Fades the music out.
func stop_music() -> void:
	play_music(&"")


# Music loops: ogg / mp3 do it themselves; anything else (wav) is simply restarted when it ends
func _enable_loop(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true


func _on_music_finished(player: AudioStreamPlayer) -> void:
	if _music_has_stream and player == _music_players[_music_active]:
		player.play()


# --- Sound effects ---------------------------------------------------------------------------------------------------

## Plays res://audio/sfx/<sfx_name>.ogg (or .wav / .mp3). Does nothing if there is no such file.
## `at`: where in the level it happens (e.g. global_position). It gets quieter and pans with distance from the camera.
##       Leave it out for a sound with no position (UI, the player's own sounds...).
## `volume_offset_db`: extra volume for just this one play, on top of SFX_SETTINGS.
func play_sfx(sfx_name: StringName, at: Vector2 = NO_POSITION, volume_offset_db: float = 0.0) -> void:
	var stream := _load_stream(SFX_DIR, sfx_name)
	if stream == null:
		return
	var settings: Dictionary = SFX_SETTINGS.get(sfx_name, {})
	var volume := linear_to_db(maxf(float(settings.get("volume", 1.0)), 0.0001)) + volume_offset_db
	var variation := float(settings.get("pitch_variation", 0.0))
	var pitch := 1.0 + randf_range(-variation, variation)

	if at.is_finite():
		_sfx_cursor_2d = _next_voice(_sfx_players_2d, _sfx_cursor_2d)
		var player := _sfx_players_2d[_sfx_cursor_2d]
		_sfx_cursor_2d = (_sfx_cursor_2d + 1) % _sfx_players_2d.size()
		player.global_position = at
		player.stream = stream
		player.volume_db = volume
		player.pitch_scale = pitch
		player.play()
	else:
		_sfx_cursor = _next_voice(_sfx_players, _sfx_cursor)
		var player := _sfx_players[_sfx_cursor]
		_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
		player.stream = stream
		player.volume_db = volume
		player.pitch_scale = pitch
		player.play()


## True if there is a file for this sound effect.
func has_sfx(sfx_name: StringName) -> bool:
	return _load_stream(SFX_DIR, sfx_name) != null


# The first voice that is free, starting from the cursor (if all are busy, the cursor's voice is cut off)
func _next_voice(players: Array, cursor: int) -> int:
	for i in players.size():
		var index := (cursor + i) % players.size()
		if not players[index].playing:
			return index
	return cursor


# --- Buttons ---------------------------------------------------------------------------------------------------------

func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		_hook_button(node as BaseButton)


func _hook_buttons(node: Node) -> void:
	if node is BaseButton:
		_hook_button(node as BaseButton)
	for child in node.get_children():
		_hook_buttons(child)


func _hook_button(button: BaseButton) -> void:
	if not button.pressed.is_connected(_on_button_pressed):
		button.pressed.connect(_on_button_pressed)


func _on_button_pressed() -> void:
	play_sfx(UI_CLICK_SOUND)


# --- Loading ---------------------------------------------------------------------------------------------------------

# Finds <dir><name>.ogg / .wav / .mp3. Cached, including when there is no file.
func _load_stream(dir: String, sound_name: StringName) -> AudioStream:
	if sound_name == &"":
		return null
	var key := dir + sound_name
	if _stream_cache.has(key):
		return _stream_cache[key]
	var stream: AudioStream = null
	for extension in EXTENSIONS:
		var path := "%s%s.%s" % [dir, sound_name, extension]
		if ResourceLoader.exists(path):
			stream = load(path) as AudioStream
			if stream != null:
				break
	_stream_cache[key] = stream
	if stream == null and REPORT_MISSING and not _reported.has(key):
		_reported[key] = true
		print("AudioManager: no file for '%s' (looked for %s%s.ogg / .wav / .mp3)" % [sound_name, dir, sound_name])
	return stream


func _ensure_bus(bus_name: StringName) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, &"Master")

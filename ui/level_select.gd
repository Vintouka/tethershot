extends Control
## Level select: pages of 2 rows x 4 level buttons. The page arrows only show when there is a
## page to go to, and changing page slides the whole strip of buttons off/on screen.
## Keyboard/gamepad: moving past the edge column flips to the neighbouring page and lands on
## the closest button in the same row. Settings are intentionally NOT reachable from here.

const COLUMNS := 4
const ROWS := 2
const PER_PAGE := COLUMNS * ROWS
const SLIDE_TIME := 0.28
const BUTTON_GAP := 28
const BUTTON_SIZE := Vector2(160, 140)  # matches level_button.tscn; only used for empty filler cells
const LEVEL_BUTTON_SCENE := preload("res://ui/level_button.tscn")

## [key in the stats dictionary, name shown on the button and in the strip's heading]. Each category keeps its own record:
## the run that was best at it (see SaveData). The stats strip shows that run's four numbers.
const CATEGORIES := [
	["time", "Best Time"],
	["arrows", "Fewest Arrows"],
	["rope_arrows", "Fewest Rope Arrows"],
	["ropes_cut", "Fewest Ropes Cut"],
]
const CATEGORY_COLUMNS := 4   # 4 = one row of buttons; 2 = a 2x2 block
const CATEGORY_BUTTON_FONT_SIZE := 13
const CATEGORY_BUTTON_WIDTH := 150.0
const CATEGORY_BUTTON_HEIGHT := 28.0
const CATEGORY_FRAME_SCALE := 0.5   # the button frame art at half size, for these buttons only
const CATEGORY_SELECTED_COLOR := Color(0.96, 0.72, 0.25)  # the gold of the menu titles

## The category last chosen, kept while the game runs so coming back to level select doesn't reset it.
static var _remembered_category := "time"

@onready var _page_clip: Control = $PageClip
@onready var _pages_strip: Control = $PageClip/Pages
@onready var _left_arrow: Button = $LeftArrow
@onready var _right_arrow: Button = $RightArrow
@onready var _page_label: Label = $PageLabel
@onready var _back_button: Button = $BackButton
@onready var _stats_view: LevelStatsView = $StatsView

var _game_manager: Node
var _save: Node
var _page_count := 1
var _current_page := 0
var _page_size := Vector2.ZERO
var _pages: Array[Control] = []
var _page_buttons: Array = []  # Array of Array[LevelButton], one list per page
var _tween: Tween
var _displayed_level := 0  # the last level hovered or focused; its stats stay up until another level takes over (0 = none yet)


func _ready() -> void:
	_game_manager = get_node("/root/GameManager")
	_save = get_node("/root/SaveData")
	_page_size = Vector2(
		_page_clip.offset_right - _page_clip.offset_left,
		_page_clip.offset_bottom - _page_clip.offset_top)
	var total: int = _game_manager.TOTAL_LEVELS
	_page_count = maxi(1, ceili(total / float(PER_PAGE)))
	_build_pages(total)

	_left_arrow.pressed.connect(func() -> void: _go_to_page(_current_page - 1, -1, -1, false))
	_right_arrow.pressed.connect(func() -> void: _go_to_page(_current_page + 1, -1, -1, false))
	_back_button.pressed.connect(_on_back_pressed)
	_build_category_buttons()

	# Reopen on the page of the level that was just played.
	var last: int = _game_manager.last_started_level
	_current_page = clampi(floori((last - 1) / float(PER_PAGE)), 0, _page_count - 1) if last > 0 else 0
	_show_only_current_page()
	_pages_strip.position.x = -_current_page * _page_size.x
	_update_arrows()
	var start_slot := 0
	if last > 0:
		start_slot = (last - 1) % PER_PAGE
	_focus_in_page(_current_page, start_slot / COLUMNS, start_slot % COLUMNS)
	_refresh_stats()


func _build_pages(total: int) -> void:
	_pages_strip.size = Vector2(_page_size.x * _page_count, _page_size.y)
	for page_index in _page_count:
		var page := Control.new()
		page.name = "Page%d" % (page_index + 1)
		page.mouse_filter = Control.MOUSE_FILTER_IGNORE
		page.position = Vector2(page_index * _page_size.x, 0)
		page.size = _page_size
		_pages_strip.add_child(page)
		_pages.append(page)

		var center := CenterContainer.new()
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		page.add_child(center)

		var grid := GridContainer.new()
		grid.columns = COLUMNS
		grid.add_theme_constant_override(&"h_separation", BUTTON_GAP)
		grid.add_theme_constant_override(&"v_separation", BUTTON_GAP)
		center.add_child(grid)

		var buttons: Array[LevelButton] = []
		for slot in PER_PAGE:
			var level := page_index * PER_PAGE + slot + 1
			if level > total:
				# Keep the last page's grid the same size as the others.
				var filler := Control.new()
				filler.custom_minimum_size = BUTTON_SIZE
				filler.mouse_filter = Control.MOUSE_FILTER_IGNORE
				grid.add_child(filler)
				continue
			var button := LEVEL_BUTTON_SCENE.instantiate() as LevelButton
			grid.add_child(button)
			button.setup(level, _game_manager.level_exists(level), _save.is_completed(level),
					_game_manager.is_level_unlocked(level))
			button.level_chosen.connect(_on_level_chosen)
			# Which level's stats are showing follows the keyboard/gamepad focus and the mouse
			button.focus_entered.connect(_on_level_focused.bind(level))
			button.focus_exited.connect(_on_level_unfocused.bind(level))
			button.mouse_entered.connect(_on_level_hovered.bind(level))
			button.mouse_exited.connect(_on_level_unhovered.bind(level))
			buttons.append(button)
		_page_buttons.append(buttons)


func _on_level_chosen(level: int) -> void:
	_game_manager.start_level(level)


# --- Stats strip under the title ----------------------------------------------------------------------------------------
# It shows the last level the mouse hovered or the keyboard/gamepad focused. Leaving a button does not clear it, so
# the strip never falls back to a placeholder; whichever level was touched most recently stays displayed.

func _on_level_focused(level: int) -> void:
	_show_stats_for(level)


func _on_level_unfocused(_level: int) -> void:
	pass  # the last level shown stays up (e.g. when the page slides away or the mouse takes over)


func _on_level_hovered(level: int) -> void:
	_show_stats_for(level)


func _on_level_unhovered(_level: int) -> void:
	pass  # the last level shown stays up until another level is hovered or focused


func _show_stats_for(level: int) -> void:
	if level <= 0:
		return
	_displayed_level = level
	_refresh_stats()


func _refresh_stats() -> void:
	var level := _displayed_level
	if level <= 0:
		_stats_view.visible = false  # nothing has been hovered or focused yet: no placeholder
		return
	_stats_view.visible = true
	var stats: Dictionary = _save.get_stats(level, _remembered_category)
	if not stats.is_empty():
		_stats_view.show_stats("Level %d" % level, stats, _remembered_category)
	else:
		_stats_view.show_message("Level %d" % level, "No record")


# --- Category buttons -------------------------------------------------------------------------------------------------
# Four small toggle buttons in a row, between the "Level N" heading and the numbers, choose which record the strip shows: the best run at
# time, at arrows shot, at rope arrows shot or at ropes cut. Purely a level select view; nothing in-game uses it.

func _build_category_buttons() -> void:
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grid := GridContainer.new()
	grid.columns = CATEGORY_COLUMNS
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override(&"h_separation", 12)
	grid.add_theme_constant_override(&"v_separation", 12)
	center.add_child(grid)
	# Layered down the middle: title, "Level N", these buttons, then the numbers.
	_stats_view.insert_below_heading(center)

	var group := ButtonGroup.new()
	for category in CATEGORIES:
		var key: String = category[0]
		var button := Button.new()
		button.text = category[1]
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = key == _remembered_category
		button.custom_minimum_size = Vector2(CATEGORY_BUTTON_WIDTH, CATEGORY_BUTTON_HEIGHT)
		button.add_theme_font_size_override(&"font_size", CATEGORY_BUTTON_FONT_SIZE)
		# The chosen one reads in gold, like the menu titles.
		for color_name in [&"font_pressed_color", &"font_hover_pressed_color"]:
			button.add_theme_color_override(color_name, CATEGORY_SELECTED_COLOR)
		button.pressed.connect(_on_category_pressed.bind(key))
		grid.add_child(button)
		_shrink_button_theme(button)


## Gives `button` (already in the tree, so the menu theme resolves) small versions of its theme's styles: the frame art
## at CATEGORY_FRAME_SCALE with tighter margins, and a thinner focus outline. Only this button is changed, not the theme.
func _shrink_button_theme(button: Button) -> void:
	for style_name in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		var style := _small_style(button.get_theme_stylebox(style_name))
		button.add_theme_stylebox_override(style_name, style)
		if style_name == &"pressed":
			# A toggled button under the mouse would otherwise fall back to Godot's default grey style.
			button.add_theme_stylebox_override(&"hover_pressed", style)


func _small_style(source: StyleBox) -> StyleBox:
	var style: StyleBox = source.duplicate()
	if style is FilledFrameStyleBox:
		style.frame_scale = CATEGORY_FRAME_SCALE
		style.content_margin_left = 8.0
		style.content_margin_right = 8.0
		style.content_margin_top = 2.0
		style.content_margin_bottom = 2.0
	elif style is StyleBoxFlat:   # the focus outline
		style.set_border_width_all(2)
		style.set_expand_margin_all(1.0)
	return style


func _on_category_pressed(key: String) -> void:
	_remembered_category = key
	_refresh_stats()


func _on_back_pressed() -> void:
	_game_manager.go_to_main_menu()


## Slides to `page`. When a level button currently has focus (keyboard/gamepad navigation),
## focus moves to the closest button on the new page: the one at (`focus_row`, `focus_col`), or
## - when those are -1 - the one in the same row/column as the focused button. Pass
## `carry_focus = false` for mouse-driven page changes (the arrows) so selection isn't moved.
func _go_to_page(page: int, focus_row: int = -1, focus_col: int = -1, carry_focus: bool = true) -> void:
	page = clampi(page, 0, _page_count - 1)
	if page == _current_page or (_tween != null and _tween.is_running()):
		return
	var move_focus := false
	var focus := get_viewport().gui_get_focus_owner()
	if carry_focus and focus is LevelButton:
		var slot: int = _page_buttons[_current_page].find(focus)
		if slot >= 0:
			move_focus = true
			if focus_row < 0:
				focus_row = slot / COLUMNS
				focus_col = slot % COLUMNS
	_current_page = page
	_update_arrows()
	# Both the old and the new page must be visible while the strip slides.
	for p in _pages:
		p.visible = true
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_pages_strip, "position:x", -_current_page * _page_size.x, SLIDE_TIME)
	_tween.finished.connect(_on_slide_finished)
	if move_focus:
		_focus_in_page(page, focus_row, focus_col)


func _on_slide_finished() -> void:
	# Hide off-page buttons so they can't take focus or clicks.
	_show_only_current_page()


func _show_only_current_page() -> void:
	for i in _pages.size():
		_pages[i].visible = i == _current_page


func _update_arrows() -> void:
	_left_arrow.visible = _current_page > 0
	_right_arrow.visible = _current_page < _page_count - 1
	_page_label.visible = _page_count > 1
	_page_label.text = "%d / %d" % [_current_page + 1, _page_count]


## Focuses the button on `page` closest to (`row`, `col`): same row first, then nearest column;
## falls back to the nearest row if that row has no buttons. Locked levels are focusable too.
func _focus_in_page(page: int, row: int, col: int) -> void:
	var buttons: Array = _page_buttons[page]
	var target: LevelButton = null
	var best := INF
	for i in buttons.size():
		var button_row: int = i / COLUMNS
		var button_col: int = i % COLUMNS
		var distance := absf(button_row - row) * 100.0 + absf(button_col - col)
		if distance < best:
			best = distance
			target = buttons[i]
	if target != null:
		target.grab_focus()
	else:
		_back_button.grab_focus()


func _input(event: InputEvent) -> void:
	if _tween != null and _tween.is_running():
		return
	if event.is_action_pressed(&"ui_page_down"):
		_go_to_page(_current_page + 1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"ui_page_up"):
		_go_to_page(_current_page - 1)
		get_viewport().set_input_as_handled()
		return
	# Moving focus past the edge column flips to the neighbouring page, staying in the same row.
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LevelButton:
		var slot: int = _page_buttons[_current_page].find(focus)
		if slot < 0:
			return
		var row: int = slot / COLUMNS
		var col: int = slot % COLUMNS
		if event.is_action_pressed(&"ui_right") and col == COLUMNS - 1 \
				and _current_page < _page_count - 1:
			_go_to_page(_current_page + 1, row, 0)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"ui_left") and col == 0 and _current_page > 0:
			_go_to_page(_current_page - 1, row, COLUMNS - 1)
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_on_back_pressed()
		get_viewport().set_input_as_handled()

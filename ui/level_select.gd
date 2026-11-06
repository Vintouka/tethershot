extends Control
## Level select: pages of 2 rows x 5 level buttons. The page arrows only show when there is a
## page to go to, and changing page slides the whole strip of buttons off/on screen.
## Settings are intentionally NOT reachable from here.

const COLUMNS := 5
const ROWS := 2
const PER_PAGE := COLUMNS * ROWS
const SLIDE_TIME := 0.28
const BUTTON_GAP := 28
const BUTTON_SIZE := Vector2(160, 140)  # matches level_button.tscn; only used for empty filler cells
const LEVEL_BUTTON_SCENE := preload("res://ui/level_button.tscn")

@onready var _page_clip: Control = $PageClip
@onready var _pages_strip: Control = $PageClip/Pages
@onready var _left_arrow: Button = $LeftArrow
@onready var _right_arrow: Button = $RightArrow
@onready var _page_label: Label = $PageLabel
@onready var _back_button: Button = $BackButton

var _game_manager: Node
var _save: Node
var _page_count := 1
var _current_page := 0
var _page_size := Vector2.ZERO
var _pages: Array[Control] = []
var _page_buttons: Array = []  # Array of Array[LevelButton], one list per page
var _tween: Tween


func _ready() -> void:
	_game_manager = get_node("/root/GameManager")
	_save = get_node("/root/SaveData")
	_page_size = Vector2(
		_page_clip.offset_right - _page_clip.offset_left,
		_page_clip.offset_bottom - _page_clip.offset_top)
	var total: int = _game_manager.TOTAL_LEVELS
	_page_count = maxi(1, ceili(total / float(PER_PAGE)))
	_build_pages(total)

	_left_arrow.pressed.connect(func() -> void: _go_to_page(_current_page - 1))
	_right_arrow.pressed.connect(func() -> void: _go_to_page(_current_page + 1))
	_back_button.pressed.connect(_on_back_pressed)

	# Reopen on the page of the level that was just played.
	var last: int = _game_manager.last_started_level
	_current_page = clampi((last - 1) / PER_PAGE, 0, _page_count - 1) if last > 0 else 0
	_show_only_current_page()
	_pages_strip.position.x = -_current_page * _page_size.x
	_update_arrows()
	_focus_in_page(_current_page, 0, last)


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
			button.setup(level, _game_manager.level_exists(level), _save.is_completed(level))
			button.level_chosen.connect(_on_level_chosen)
			buttons.append(button)
		_page_buttons.append(buttons)


func _on_level_chosen(level: int) -> void:
	_game_manager.start_level(level)


func _on_back_pressed() -> void:
	_game_manager.go_to_main_menu()


func _go_to_page(page: int, focus_slot: int = -1) -> void:
	page = clampi(page, 0, _page_count - 1)
	if page == _current_page or (_tween != null and _tween.is_running()):
		return
	var came_from_keyboard := focus_slot >= 0 or get_viewport().gui_get_focus_owner() != null
	_current_page = page
	_update_arrows()
	# Both the old and the new page must be visible while the strip slides.
	for p in _pages:
		p.visible = true
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_pages_strip, "position:x", -_current_page * _page_size.x, SLIDE_TIME)
	_tween.finished.connect(_on_slide_finished)
	if came_from_keyboard:
		_focus_in_page(page, maxi(focus_slot, 0))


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


## Focuses an enabled button on `page`, preferring the slot at `preferred_slot`
## (or the button for `preferred_level` when given), else the first enabled one.
func _focus_in_page(page: int, preferred_slot: int, preferred_level: int = 0) -> void:
	var buttons: Array = _page_buttons[page]
	var target: LevelButton = null
	for b: LevelButton in buttons:
		if b.disabled:
			continue
		if b.level == preferred_level:
			target = b
			break
	if target == null and preferred_slot >= 0 and preferred_slot < buttons.size():
		var candidate: LevelButton = buttons[preferred_slot]
		if not candidate.disabled:
			target = candidate
	if target == null:
		for b: LevelButton in buttons:
			if not b.disabled:
				target = b
				break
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
	# Moving focus past the edge column flips to the neighbouring page.
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LevelButton:
		var slot: int = _page_buttons[_current_page].find(focus)
		if slot < 0:
			return
		if event.is_action_pressed(&"ui_right") and slot % COLUMNS == COLUMNS - 1 \
				and _current_page < _page_count - 1:
			_go_to_page(_current_page + 1, slot - (COLUMNS - 1))
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"ui_left") and slot % COLUMNS == 0 and _current_page > 0:
			_go_to_page(_current_page - 1, slot + (COLUMNS - 1))
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_on_back_pressed()
		get_viewport().set_input_as_handled()

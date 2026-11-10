extends CanvasLayer
## In-level HUD (lives in base_level.tscn, so every level has it).
## Top left: a box showing the equipped arrow type, with its name underneath. Clicking the box
## switches arrows exactly like the switch_arrow keybind. Top right: a hamburger button that
## opens the pause menu (same as Esc).

@export var arrow_icon: Texture2D = preload("res://image_assets/ARROW.png")
@export var rope_arrow_icon: Texture2D = preload("res://image_assets/ARROWROPE.png")
@export var arrow_name := "Arrow"
@export var rope_arrow_name := "Rope Arrow"

@onready var _arrow_button: Button = $Root/ArrowSlot/ArrowButton
@onready var _arrow_icon_rect: TextureRect = $Root/ArrowSlot/ArrowButton/Icon
@onready var _arrow_label: Label = $Root/ArrowSlot/ArrowLabel
@onready var _menu_button: Button = $Root/MenuButton

var _player: Node


func _ready() -> void:
	# The arrow art points up; the HUD shows it pointing right (rotated 90 degrees clockwise about its centre)
	_arrow_icon_rect.rotation = PI / 2.0
	_arrow_icon_rect.resized.connect(_center_icon_pivot)
	_center_icon_pivot()
	_arrow_button.pressed.connect(_on_arrow_button_pressed)
	_menu_button.pressed.connect(_on_menu_button_pressed)
	# The player may not be in its group yet while the level is still being built
	_find_player.call_deferred()
	_refresh(false)


func _center_icon_pivot() -> void:
	_arrow_icon_rect.pivot_offset = _arrow_icon_rect.size * 0.5


func _find_player() -> void:
	_player = get_tree().get_first_node_in_group(&"player")
	if _player == null:
		return
	if _player.has_signal(&"arrow_type_changed"):
		_player.arrow_type_changed.connect(_refresh)
	_refresh(_player.is_using_rope_arrows())


func _refresh(use_rope: bool) -> void:
	_arrow_icon_rect.texture = rope_arrow_icon if use_rope else arrow_icon
	_arrow_label.text = rope_arrow_name if use_rope else arrow_name


func _on_arrow_button_pressed() -> void:
	if is_instance_valid(_player):
		_player.toggle_arrow_type()


func _on_menu_button_pressed() -> void:
	get_node("/root/GameManager").open_pause_menu()

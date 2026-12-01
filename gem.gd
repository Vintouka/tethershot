@tool
class_name Gem
extends Node2D
## A gem that lights up when its triggers are active. Footprint: 1x1 tile (32x32 px), centred on the node
## (tile centre in x and y).
##
## One object, three shapes (GemDiamond / GemSquare / GemTriangle.png) and a set of colours that are easy to tell
## apart. The art is grey; gem.gdshader recolours it.
##   Not activated: slightly darkened, no glow.
##   Activated:     fully bright, with a small soft glow around it.
##
## Triggers (levers, pressure plates, arrow targets, LogicTriggers...). All listed triggers must be active
## ("AND"); use a LogicTrigger in front of the gem for OR / XOR / NOT. With no triggers the gem simply stays dark
## (until you call set_lit() from code).
##
## It has no collision: arrows and the player pass straight through it.

signal lit_changed(is_lit: bool)

enum GemShape { DIAMOND, SQUARE, TRIANGLE }
enum GemColor { RED, ORANGE, YELLOW, GREEN, CYAN, BLUE, PURPLE, PINK }

const SHADER := preload("res://gem.gdshader")
# Indexed by GemShape. Every texture is a 32x32 canvas, so at scale 1 it is exactly one tile.
const TEXTURES := [
	preload("res://image_assets/GemDiamond.png"),
	preload("res://image_assets/GemSquare.png"),
	preload("res://image_assets/GemTriangle.png"),
]
# Indexed by GemColor. Saturated and well spread around the colour wheel so they stay distinct even when darkened.
const PALETTE := [
	Color(1.00, 0.23, 0.23),   # RED
	Color(1.00, 0.60, 0.12),   # ORANGE
	Color(1.00, 0.90, 0.20),   # YELLOW
	Color(0.23, 0.89, 0.35),   # GREEN
	Color(0.20, 0.88, 1.00),   # CYAN
	Color(0.23, 0.42, 1.00),   # BLUE
	Color(0.65, 0.30, 1.00),   # PURPLE
	Color(1.00, 0.42, 0.82),   # PINK
]
const GLOW_TEXTURE_SIZE := 128
## Layer (absolute z-index) of a gem that hangs free in the level: above the background (-2), beneath everything else.
const FREE_Z := -1

@export var shape: GemShape = GemShape.DIAMOND:
	set(value):
		shape = value
		_refresh()
@export var gem_color: GemColor = GemColor.RED:
	set(value):
		gem_color = value
		_refresh()
@export var triggers: Array[Node] = []
## How bright the gem is while it is switched off (1 = no darkening).
@export_range(0.0, 1.0, 0.01) var unlit_brightness := 0.65:
	set(value):
		unlit_brightness = value
		_refresh()
## How long the gem takes to fade between dark and lit.
@export_range(0.0, 1.0, 0.01, "suffix:s") var fade_time := 0.2

@export_group("Glow")
## A small soft glow around the gem while it is lit (drawn with additive light, so it works without any lighting setup).
@export var glow := true:
	set(value):
		glow = value
		_refresh()
## Radius of the glow in pixels (a tile is 32 px across, so the default only just spills over the tile).
@export_range(16.0, 200.0, 1.0, "suffix:px") var glow_radius := 44.0:
	set(value):
		glow_radius = value
		_refresh()
## How bright the glow is at its centre (0 = invisible, 1 = full).
@export_range(0.0, 1.0, 0.01) var glow_strength := 0.4:
	set(value):
		glow_strength = value
		_refresh()
## How much the glow gently breathes while lit (0 = steady).
@export_range(0.0, 0.5, 0.01) var glow_pulse := 0.1

@export_group("Editor")
## Editor only: shows the gem as lit so you can see how it will look. In the running game the triggers decide.
@export var preview_lit := false:
	set(value):
		preview_lit = value
		if Engine.is_editor_hint():
			_amount = 1.0 if value else 0.0
			_refresh()
## Editor only: dragging the node snaps it to the tile grid.
@export var snap_to_grid := true
@export var grid_size := 32.0:
	set(value):
		grid_size = value
		_refresh()

static var _glow_texture: GradientTexture2D

var _lit := false
var _amount := 0.0   # 0 = dark, 1 = lit (eases between the two)
var _time := 0.0
var _sprite: Sprite2D
var _glow_sprite: Sprite2D
var _material: ShaderMaterial


# True while the gem is lit
var is_lit: bool:
	get:
		return _lit


func _ready() -> void:
	_update_layer()
	_build_nodes()
	if Engine.is_editor_hint():
		set_notify_transform(true)
		set_process(false)
		_amount = 1.0 if preview_lit else 0.0
		_refresh()
		return

	for t in triggers:
		TriggerUtil.watch(t, _on_trigger_changed, self)
	_lit = TriggerUtil.all_active(triggers)
	_amount = 1.0 if _lit else 0.0
	_time = fposmod(global_position.x * 0.013 + global_position.y * 0.007, TAU)   # neighbours breathe out of step
	_refresh()
	set_process(_lit)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and snap_to_grid:
		GridSnap.apply(self, Vector2i(1, 1), grid_size)
	elif what == NOTIFICATION_PARENTED:
		_update_layer()   # (reparenting a gem in the editor changes the layer it is drawn on)


# Which layer the gem is drawn on depends on what it is parented to:
#   - a TileMapLayer (the terrain): just above that layer, so a gem on a solid tile shows on top of the terrain.
#   - a physics object (a platform, crate...): just above that object, so it rides on it and is hidden with it
#     when the object slides behind terrain.
#   - anything else (the level itself): right at the back, above the background but beneath everything else, so
#     platforms, doors, arrows, terrain and the player all cover it.
func _update_layer() -> void:
	if _layer_holder() != null:
		z_as_relative = true
		z_index = 1
	else:
		z_as_relative = false
		z_index = FREE_Z


# The closest TileMapLayer or physics body above the gem, or null if it hangs free in the level
func _layer_holder() -> Node:
	var n := get_parent()
	while n != null:
		if n is TileMapLayer or n is PhysicsBody2D:
			return n
		n = n.get_parent()
	return null


# Lights the gem or darkens it from code (the triggers override it the next time one of them changes)
func set_lit(value: bool) -> void:
	if value == _lit:
		return
	_lit = value
	set_process(true)
	if _lit:
		Sfx.play(&"gem_on", global_position)
	lit_changed.emit(_lit)


func _on_trigger_changed(_active: bool) -> void:
	set_lit(TriggerUtil.all_active(triggers))


func _process(delta: float) -> void:
	var target := 1.0 if _lit else 0.0
	_amount = target if fade_time <= 0.0 else move_toward(_amount, target, delta / fade_time)
	_time += delta
	_apply_light()
	# Nothing left to animate: dark and settled, or fully lit with a steady glow
	if is_equal_approx(_amount, target) and (not _lit or glow_pulse <= 0.0 or not glow):
		set_process(false)


# Creates the sprite and the glow in code (not owned by the scene, so they are rebuilt every time the gem loads and
# never saved into a level)
func _build_nodes() -> void:
	if is_instance_valid(_sprite):
		return

	if _glow_texture == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
		gradient.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.3), Color(1, 1, 1, 0)])
		_glow_texture = GradientTexture2D.new()
		_glow_texture.gradient = gradient
		_glow_texture.fill = GradientTexture2D.FILL_RADIAL
		_glow_texture.fill_from = Vector2(0.5, 0.5)
		_glow_texture.fill_to = Vector2(1.0, 0.5)
		_glow_texture.width = GLOW_TEXTURE_SIZE
		_glow_texture.height = GLOW_TEXTURE_SIZE

	# The glow is added first so it is drawn behind the gem and only the halo shows
	var glow_material := CanvasItemMaterial.new()
	glow_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow_sprite = Sprite2D.new()
	_glow_sprite.name = "Glow"
	_glow_sprite.texture = _glow_texture
	_glow_sprite.material = glow_material
	add_child(_glow_sprite)

	# Each gem needs its own material: tint and lit amount differ per gem
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite2D"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST   # crisp pixel art
	_sprite.material = _material
	add_child(_sprite)


# Applies shape, colour, size and the current lit amount
func _refresh() -> void:
	if not is_node_ready() or not is_instance_valid(_sprite):
		return
	var texture: Texture2D = TEXTURES[shape]
	_sprite.texture = texture
	_sprite.scale = Vector2.ONE * (grid_size / float(texture.get_width()))   # exactly 1 tile
	_material.set_shader_parameter(&"tint", PALETTE[gem_color])
	_material.set_shader_parameter(&"unlit_brightness", unlit_brightness)
	_glow_sprite.scale = Vector2.ONE * (glow_radius * 2.0 / GLOW_TEXTURE_SIZE)
	_apply_light()


func _apply_light() -> void:
	_material.set_shader_parameter(&"lit", _amount)
	var c: Color = PALETTE[gem_color]
	var breathe := 1.0 + sin(_time * 3.0) * glow_pulse if _lit else 1.0
	c.a = clampf(glow_strength * _amount * breathe, 0.0, 1.0)
	_glow_sprite.modulate = c
	_glow_sprite.visible = glow and c.a > 0.001

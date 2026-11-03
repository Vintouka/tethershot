@tool
class_name Torch
extends Node2D
## A torch. Footprint: 1x2 tiles (32x64 px), centred on the node (tile centre in x, tile corner in y).
## Torch.png is a 2 frame sheet; the flame flickers between the frames.
##
## It is an object placed directly in the level (not a tile). Any rope that crosses it is cut right there:
## the rope snaps at the torch and the two halves fall, exactly as if an arrow had cut it. Arrows and the player
## pass straight through a torch (it has no collision).

const SHEET := preload("res://image_assets/Torch.png")
const FRAME_COUNT := 2

## The flame flickers between the two frames.
@export var flicker := true
@export_range(0.05, 2.0, 0.01, "suffix:s") var flicker_interval := 0.25
## Which frame it starts on (0 = left frame, 1 = right frame). Give neighbouring torches different values so they don't flicker in step.
@export_range(0, 1) var start_frame := 0:
	set(value):
		start_frame = value
		_frame = value
		_update_sprite()

@export_group("Glow")
## A soft glow around the flame that slightly flickers (drawn with additive light, so it also works without any lighting setup).
@export var glow := true:
	set(value):
		glow = value
		if is_node_ready():
			_build_glow()
@export var glow_color := Color(1.0, 0.62, 0.25):
	set(value):
		glow_color = value
		_apply_glow(1.0)
## Radius of the glow in pixels.
@export_range(16.0, 400.0, 1.0, "suffix:px") var glow_radius := 96.0:
	set(value):
		glow_radius = value
		_apply_glow(1.0)
## How bright the glow is at its centre (0 = invisible, 1 = full).
@export_range(0.0, 1.0, 0.01) var glow_strength := 0.55:
	set(value):
		glow_strength = value
		_apply_glow(1.0)
## How much the glow's brightness and size waver (0 = steady).
@export_range(0.0, 1.0, 0.01) var glow_flicker := 0.15
## Where the glow is centred, relative to the node (the flame is near the top of the sprite).
@export var glow_offset := Vector2(0, -12):
	set(value):
		glow_offset = value
		if is_instance_valid(_glow):
			_glow.position = value

@export_group("Rope cutting")
## Ropes crossing the torch are cut.
@export var cuts_ropes := true
## The area that cuts ropes, relative to the node. The default is the visible part of the sprite (the art leaves 12 px empty above and 8 px below).
@export var cut_rect := Rect2(-16, -20, 32, 44)

@export_group("Editor")
## Editor only: dragging the node snaps it to the tile grid.
@export var snap_to_grid := true
@export var grid_size := 32.0

const GLOW_TEXTURE_SIZE := 128

static var _glow_texture: GradientTexture2D

var _frame := 0
var _timer := 0.0
var _glow: Sprite2D
var _glow_time := 0.0
var _glow_phase := 0.0


func _ready() -> void:
	_frame = start_frame
	_update_sprite()
	_build_glow()
	if Engine.is_editor_hint():
		set_notify_transform(true)
		set_process(false)
		set_physics_process(false)
		return
	# After the ropes have moved this frame (Rope runs at 100), so their drawn path is up to date
	process_physics_priority = 150
	_timer = flicker_interval


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint() and snap_to_grid:
		GridSnap.apply(self, Vector2i(1, 2), grid_size)


func _process(delta: float) -> void:
	_update_glow(delta)
	if not flicker:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer += flicker_interval
		_frame = (_frame + 1) % FRAME_COUNT
		_update_sprite()


func _physics_process(_delta: float) -> void:
	if cuts_ropes:
		_cut_ropes()


# The torch's cutting area in world space
func get_cut_area() -> Rect2:
	return Rect2(global_position + cut_rect.position, cut_rect.size)


func _cut_ropes() -> void:
	var area := get_cut_area()
	for node in get_tree().get_nodes_in_group(&"ropes"):
		var rope := node as Rope
		# (ropes trailing a flying arrow count too: cutting one means it never becomes a real rope)
		if rope == null or rope.is_queued_for_deletion():
			continue

		var points := rope._visual   # the rope as drawn, same as RopeCutter uses
		if points.size() < 2:
			if not is_instance_valid(rope.node_a) or not is_instance_valid(rope.node_b):
				continue
			points = PackedVector2Array([rope.node_a.to_global(rope.offset_a), rope.node_b.to_global(rope.offset_b)])

		for i in points.size() - 1:
			var hit: Variant = _segment_entry(points[i], points[i + 1], area)
			if hit != null:
				rope.snap(hit)   # cut where the rope runs into the torch
				break


# Where the segment a-b first touches `rect` (Liang-Barsky clipping), or null if it never does
static func _segment_entry(a: Vector2, b: Vector2, rect: Rect2) -> Variant:
	if rect.has_point(a):
		return a
	var d := b - a
	var t_enter := 0.0
	var t_leave := 1.0
	var p := [-d.x, d.x, -d.y, d.y]
	var q := [a.x - rect.position.x, rect.end.x - a.x, a.y - rect.position.y, rect.end.y - a.y]
	for i in 4:
		if is_zero_approx(p[i]):
			if q[i] < 0.0:
				return null   # parallel to this edge and outside it
		else:
			var t: float = q[i] / p[i]
			if p[i] < 0.0:
				t_enter = maxf(t_enter, t)
			else:
				t_leave = minf(t_leave, t)
	if t_enter > t_leave:
		return null
	return a + d * t_enter


# --- Glow ------------------------------------------------------------------------

# Creates (or removes) the glow sprite: a radial fade drawn additively over whatever is behind the torch
func _build_glow() -> void:
	if is_instance_valid(_glow):
		_glow.queue_free()
		_glow = null
	if not glow:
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

	var glow_material := CanvasItemMaterial.new()
	glow_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	_glow = Sprite2D.new()
	_glow.name = "Glow"
	_glow.texture = _glow_texture
	_glow.material = glow_material
	_glow.position = glow_offset
	add_child(_glow)   # (not owned by the scene: it is rebuilt every time the torch loads)
	_glow_phase = fposmod(global_position.x * 0.013 + global_position.y * 0.007, TAU)   # neighbours flicker out of step
	_apply_glow(1.0)


# `level` is the flicker multiplier: 1 = normal brightness and size
func _apply_glow(level: float) -> void:
	if not is_instance_valid(_glow):
		return
	var c := glow_color
	c.a = clampf(glow_strength * level, 0.0, 1.0)
	_glow.modulate = c
	_glow.scale = Vector2.ONE * (glow_radius * 2.0 / GLOW_TEXTURE_SIZE) * (1.0 + (level - 1.0) * 0.5)


# A few sine waves of different speeds add up to an irregular, gentle waver
func _update_glow(delta: float) -> void:
	if not is_instance_valid(_glow) or glow_flicker <= 0.0:
		return
	_glow_time += delta
	var t := _glow_time + _glow_phase
	var wave := 0.5 * sin(t * 7.0) + 0.3 * sin(t * 13.3 + 1.7) + 0.2 * sin(t * 23.1 + 0.6)
	_apply_glow(1.0 + wave * glow_flicker)


# Shows the current frame, scaled so the frame is exactly 1x2 tiles
func _update_sprite() -> void:
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite == null:
		return
	var frame_width := float(SHEET.get_width()) / FRAME_COUNT
	sprite.texture = SHEET
	sprite.region_enabled = true
	sprite.region_rect = Rect2(frame_width * _frame, 0.0, frame_width, SHEET.get_height())
	sprite.scale = Vector2.ONE * (grid_size / frame_width)
	sprite.position = Vector2.ZERO

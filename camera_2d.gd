extends Camera2D

# --- Horizontal lead ---
# The lead scales with horizontal speed: near-zero below min_speed (a gentle rope sway barely
# moves the camera), ramping up smoothly, and reaching the full look_ahead at full_speed.
@export var look_ahead := 60.0          # most the camera leads (pixels), reached at full_speed
@export var min_speed := 40.0           # below this speed there is no lead at all (dead zone)
@export var full_speed := 300.0         # at this speed (normal run speed) the lead is the full look_ahead
@export var ease_speed := 4.0           # how fast the lead grows when it needs to increase
@export var return_speed := 1.5         # how fast the lead shrinks / re-centers (lower = slower)

# --- Vertical easing ---
@export var vertical_speed := 4.0       # how fast the camera catches up vertically
@export var vertical_max_lag := 80.0    # most the camera may trail the player (pixels)

var _bounds := Rect2()
var _has_bounds := false
var _lead_x := 0.0                      # the eased horizontal lead
var _cam_y := 0.0                       # the eased world-space camera height
var _y_ready := false


func _ready():
	position_smoothing_enabled = false
	drag_horizontal_enabled = false
	drag_vertical_enabled = false
	# Deferred so the level's nodes have all finished their own _ready first
	_find_bounds.call_deferred()


func _find_bounds():
	var layer := get_tree().get_first_node_in_group("level_bounds") as TileMapLayer
	if layer == null:
		push_warning("Camera: no TileMapLayer in group 'level_bounds'")
		return

	var rect := layer.get_used_rect()
	if rect.size == Vector2i.ZERO:
		push_warning("Camera: CameraBounds layer is empty, so no limits are applied")
		return
	var tile := Vector2(layer.tile_set.tile_size)
	var top_left := layer.to_global(Vector2(rect.position) * tile)
	var bottom_right := layer.to_global(Vector2(rect.end) * tile)

	_bounds = Rect2(top_left, bottom_right - top_left)
	_has_bounds = true


# Pushes a camera center position inside the level bounds
func _clamp_center(center: Vector2) -> Vector2:
	if not _has_bounds:
		return center

	var half := get_viewport_rect().size / zoom / 2.0
	var left := _bounds.position.x + half.x
	var right := _bounds.end.x - half.x
	var top := _bounds.position.y + half.y
	var bottom := _bounds.end.y - half.y

	# Horizontal: if the level is narrower than the view, just center on it
	if left > right:
		center.x = (_bounds.position.x + _bounds.end.x) / 2.0
	else:
		center.x = clampf(center.x, left, right)

	# Vertical: stay inside the bounds, but the bottom edge always wins.
	# If the level is shorter than the view, the camera may show above the top.
	center.y = maxf(center.y, top)
	center.y = minf(center.y, bottom)

	return center


func _physics_process(delta):
	var body := get_parent() as CharacterBody2D
	if body == null:
		return

	var anchor := global_position

	# --- Horizontal lead, scaled by speed ---
	# 0 below min_speed, 1 at full_speed, with a smooth S-curve in between so small speeds
	# (like a slow rope swing) give almost no lead.
	var vx := body.velocity.x
	var t := clampf((absf(vx) - min_speed) / maxf(full_speed - min_speed, 0.001), 0.0, 1.0)
	var lead_target := signf(vx) * look_ahead * smoothstep(0.0, 1.0, t)

	# Ease toward the lead the camera can actually reach near an edge
	var goal_x := _clamp_center(anchor + Vector2(lead_target, 0.0)).x - anchor.x

	# Grow the lead at ease_speed; shrink or reverse it at the slower return_speed, so a quick
	# direction flip (a swing turning around) never whips the camera across.
	var growing := absf(goal_x) > absf(_lead_x) and signf(goal_x) == signf(_lead_x)
	var speed := ease_speed if (growing or is_zero_approx(_lead_x)) else return_speed
	_lead_x = lerpf(_lead_x, goal_x, 1.0 - exp(-speed * delta))

	# --- Vertical easing ---
	if not _y_ready:
		_cam_y = anchor.y
		_y_ready = true

	var goal_y := _clamp_center(anchor).y
	_cam_y = lerpf(_cam_y, goal_y, 1.0 - exp(-vertical_speed * delta))
	# Never let the camera trail so far that the player leaves the screen
	_cam_y = clampf(_cam_y, anchor.y - vertical_max_lag, anchor.y + vertical_max_lag)

	# --- Final position, hard-clamped to the level bounds ---
	var center := _clamp_center(Vector2(anchor.x + _lead_x, _cam_y))
	offset = center - anchor

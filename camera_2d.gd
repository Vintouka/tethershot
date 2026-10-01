extends Camera2D

# --- Horizontal lead ---
@export var look_ahead := 60.0          # how far ahead (pixels) the camera leads
@export var ease_speed := 4.0           # how fast the lead eases in while moving
@export var min_speed := 10.0           # below this speed you count as "standing still"
@export var return_speed := 1.2         # how fast it re-centers when you stop (lower = slower)
@export var return_delay := 0.25        # seconds standing still before it starts re-centering

# --- Vertical easing ---
@export var vertical_speed := 4.0       # how fast the camera catches up vertically
@export var vertical_max_lag := 80.0    # most the camera may trail the player (pixels)

var _bounds := Rect2()
var _has_bounds := false
var _lead_x := 0.0                      # the eased horizontal lead
var _still_time := 0.0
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

	# --- Horizontal lead ---
	var moving := absf(body.velocity.x) > min_speed
	var lead_target := 0.0
	var speed := ease_speed

	if moving:
		_still_time = 0.0
		lead_target = signf(body.velocity.x) * look_ahead
	else:
		_still_time += delta
		speed = return_speed
		if _still_time < return_delay:
			lead_target = signf(_lead_x) * look_ahead   # hold the current lead briefly

	# Ease toward the lead the camera can actually reach near an edge
	var goal_x := _clamp_center(anchor + Vector2(lead_target, 0.0)).x - anchor.x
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

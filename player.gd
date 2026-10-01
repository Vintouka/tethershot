extends CharacterBody2D

signal died

const SPEED = 300.0
const JUMP_VELOCITY = -500.0

@export var aim_dash := 6.0         # dash length in pixels
@export var aim_gap := 6.0          # gap length in pixels
@export var aim_alpha := 0.5        # 0 = invisible, 1 = solid
@export var arrow_scene: PackedScene
@export var arrow_speed := 2000.0
@export var preview_time := 1.0     # seconds of flight shown by the aim line

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")

@onready var aim_line: Line2D = $AimLine

var _aiming := false
var _dead := false
var _arrow_gravity_scale := 1.0
var _arrow_hit_mask := 1

func _ready():
	add_to_group("player")

	aim_line = get_node_or_null("AimLine") as Line2D
	if aim_line == null:
		aim_line = Line2D.new()
		aim_line.name = "AimLine"
		add_child(aim_line)
	_style_aim_line()
	aim_line.clear_points()

	if arrow_scene == null:
		push_warning("Player: assign arrow_scene in the Inspector")
		return

	# Read the arrow's own settings so the preview always matches the real flight
	var template := arrow_scene.instantiate() as Arrow
	_arrow_gravity_scale = template.gravity_scale
	_arrow_hit_mask = template.hit_mask
	template.free()

# Builds a one-row dash/gap texture and tiles it along the line
func _style_aim_line():
	var dash := maxi(1, int(aim_dash))
	var gap := maxi(1, int(aim_gap))

	var img := Image.create(dash + gap, 1, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))               # transparent gap
	for x in dash:
		img.set_pixel(x, 0, Color.WHITE)      # solid dash

	aim_line.texture = ImageTexture.create_from_image(img)
	aim_line.texture_mode = Line2D.LINE_TEXTURE_TILE
	aim_line.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	aim_line.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST   # crisp dash edges
	aim_line.width = 2.0
	aim_line.default_color = Color(1, 1, 1, aim_alpha)

func _physics_process(delta):
	if not is_on_floor():
		velocity.y += gravity * delta

	if not _dead:
		if Input.is_action_just_pressed("move_up") and is_on_floor():
			velocity.y = JUMP_VELOCITY
		_handle_aiming()

	var direction := 0.0 if _dead else Input.get_axis("move_left", "move_right")
	velocity.x = direction * SPEED

	move_and_slide()


func _handle_aiming():
	if arrow_scene == null:
		return

	if Input.is_action_just_pressed("shoot"):
		_aiming = true

	if not _aiming:
		return

	if Input.is_action_just_released("shoot"):
		_shoot()
		_aiming = false
		aim_line.clear_points()
	else:
		_update_aim_line()


func _aim_direction() -> Vector2:
	return (get_global_mouse_position() - global_position).normalized()


func _shoot():
	var arrow := arrow_scene.instantiate() as Arrow
	get_tree().current_scene.add_child(arrow)
	arrow.launch(global_position, _aim_direction() * arrow_speed, self)


# Simulates the arrow step by step, exactly as the Arrow script does
func _update_aim_line():
	var dt := 1.0 / Engine.physics_ticks_per_second
	var space := get_world_2d().direct_space_state
	var pos := global_position
	var vel := _aim_direction() * arrow_speed
	var points := PackedVector2Array([Vector2.ZERO])

	for i in int(preview_time / dt):
		vel.y += gravity * _arrow_gravity_scale * dt
		var next := pos + vel * dt

		var query := PhysicsRayQueryParameters2D.create(pos, next, _arrow_hit_mask)
		query.exclude = [get_rid()]
		var result := space.intersect_ray(query)

		if result.is_empty():
			points.append(to_local(next))
			pos = next
		else:
			points.append(to_local(result.position))
			break

	aim_line.points = points


# Called by any projectile that hits the player
func hit_by_projectile(_projectile):
	if _dead:
		return
	_dead = true
	_aiming = false
	aim_line.clear_points()
	died.emit()

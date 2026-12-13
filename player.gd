extends CharacterBody2D

signal died
## Emitted whenever the equipped arrow type changes (keybind or HUD click). true = rope arrow.
signal arrow_type_changed(use_rope: bool)

const SPEED = 300.0
const JUMP_VELOCITY = -500.0
const DROP_PROBE_DISTANCE := 4.0    # how far below the feet to look for a one-way platform (px)
const DROP_CLEAR_MARGIN := 6.0      # collision comes back once the player is this far clear of the platform (px)
const SQUEEZE_MARGIN := 0.25        # a loose object this close to the player on one side, with a wall this close on the other, is a squeeze (px)
const SQUEEZE_CLEARANCE := 0.3      # extra room (px) a squeezing object is shoved back beyond touching the player
const SQUEEZE_MAX_SHOVE := 2.0      # the most (px) a squeezing object is moved in one physics step
const SQUISH_REACH := 0.25          # how close (px) something must be to the player to count as touching it when checking for a squish
const SQUISH_MIN_DEPTH := 0.6       # a pinned player is crushed once the two things pinning it overlap it by this much in total (px)
const SQUISH_NEARBY := 64.0         # loose / moving objects this close (px) to the player have their speed remembered (see _track_crushers)
const SQUISH_MEMORY_FRAMES := 6     # how many physics steps a fast fall is remembered for (the object has stopped by the time it lands)
const SQUISH_MIN_CLOSING_SPEED := 10.0   # a moving platform must be closing in on the player at least this fast (px/s) to crush it

@export var aim_dash := 6.0         # dash length in pixels
@export var aim_gap := 6.0          # gap length in pixels
@export var aim_alpha := 0.5        # 0 = invisible, 1 = solid
@export var arrow_scene: PackedScene
@export var arrow_speed := 2000.0           # max speed (reached at full_speed_distance or further)
@export var min_arrow_speed := 300.0        # speed when clicking right next to the player
@export var full_speed_distance := 500.0    # click this far (px) from the player for max speed
@export var preview_time := 1.0     # seconds of flight shown by the aim line

@export_group("Animation")
@export var land_min_air_time := 0.12
@export var arms_land_bounce := 6.0         # how far (px) the arms dip down during the landing animation
@export_range(0.05, 0.95) var arms_land_bounce_peak := 0.35   # point in the landing animation (0-1) where the arms are lowest
@export_group("Aiming")
@export var arrow_origin_offset := Vector2(0, 10)   # where arrows leave the player, relative to its centre (+y = lower)

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var _arms_pivot: Node2D = $ArmsPivot
@onready var _arms: Sprite2D = $ArmsPivot/Arms
var _was_on_floor := true
var _air_time := 0.0
var _landing := false
var _arms_rest_position := Vector2.ZERO
var _arms_bounce := 0.0

@export_group("Rope")
@export var rope_arrow_scene: PackedScene
@export var tether_slack := 0.0     # extra rope (px) when the first rope arrow lands
@export var rope_mass := 1.0        # how heavy the player is in a rope tug-of-war (read by Rope)
@export var swing_accel := 700.0    # how hard left/right pushes while hanging on a taut rope (pumping the swing)
@export var swing_drag := 0.25      # fraction of sideways speed lost per second while swinging (0 = never slows)

@export_group("Interact Prompt")
@export var interact_prompt_text := "[E] Interact"
@export var interact_prompt_offset := Vector2(0.0, -48.0)   # where the prompt sits, relative to the player's centre (negative y = above the head)
@export var interact_prompt_font_size := 14

@export_group("Drop Through")
@export var drop_through_delay := 0.25   # holding down: seconds after landing on a one-way platform before dropping through it

@export_group("Squish")
## Being crushed kills: a moving platform (on a track, etc.) closing in on the player while something solid is on the other side, or a heavy loose object that has fallen fast onto a player standing on something.
@export var squish_kills := true
## A loose physics object (crate, platform) must have been falling at least this fast (px/s) to kill a player it lands on. The player must be pinned against the floor or another object: a fast hit on a player in mid-air does nothing.
@export var squish_fall_speed := 350.0
## Loose objects lighter than this never crush the player.
@export var squish_min_mass := 2.0

@export_group("Death Poof")
@export_file("*.png") var death_poof_sheet_path := "res://image_assets/CHAR_poof-Sheet.png"   # the sprite sheet to play from
@export var death_poof_frames := 7      # only the last this-many frames of the sheet are played
@export var death_poof_fps := 40.0      # playback speed (7 frames at 40 fps is about 0.18 seconds)
@export var death_poof_frame_size := Vector2.ZERO   # size of one frame in px; (0, 0) = square frames the height of the sheet
@export var death_poof_grow := 2.0      # the poof's size at the end of the animation, as a multiple of its starting size
@export var death_poof_fade := true     # fade from fully visible to transparent over the animation

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")

@onready var aim_line: Line2D = $AimLine

var _aiming := false
var _dead := false
var _frozen := false                 # true once the player has used the level exit: no movement, no input, can't die
## Read by Rope: while true the rope treats the player as a fixed anchor, so it can never drag a frozen player along.
var rope_pinned := false
var _interact_prompt: Label = null   # the "[E] Interact" text above the player's head
var _arrow_gravity_scale := 1.0
var _arrow_hit_mask := 1
var _use_rope_arrows := false
var _anchor_arrow: Arrow = null     # the first rope arrow, waiting for a second one
var _player_rope: Rope = null       # the rope currently tying the player to that arrow
var _flying_arrow: Arrow = null     # the 1st rope arrow while it is still in the air
var _flying_trail: Rope = null      # the visual rope from the player to that flying arrow
var _rope_taut_frame := -1000
var _floor_time := 0.0              # seconds spent on the floor since the last landing
var _drop_rids: Array[RID] = []     # one-way platforms we are currently dropping through
var _drop_airborne := false         # true once we have actually left the floor after starting a drop
var _ride_bodies: Array[RigidBody2D] = []   # physics platforms we stand on and are not colliding with for this physics step (see _update_ride_exceptions)
var _crusher_memory := {}           # instance id -> {pos, vel, fall, age} for loose / moving physics objects near us (see _track_crushers)

func _ready():
	add_to_group("player")
	_arms_rest_position = _arms_pivot.position

	# The player moves by script, not by friction, but the physics engine still treats a standing player as a
	# stationary surface and applies friction against whatever it stands on. On a physics platform that dragged
	# the platform back (it stuck, then lurched). With no contact friction, the player just rides along.
	PhysicsServer2D.body_set_param(get_rid(), PhysicsServer2D.BODY_PARAM_FRICTION, 0.0)

	aim_line = get_node_or_null("AimLine") as Line2D
	if aim_line == null:
		aim_line = Line2D.new()
		aim_line.name = "AimLine"
		add_child(aim_line)
	_style_aim_line()
	aim_line.clear_points()
	_create_interact_prompt()

	if arrow_scene == null:
		push_warning("Player: assign arrow_scene in the Inspector")
		return

	_read_arrow_stats()

# Builds a one-row dash/gap texture and tiles it along the line
func _style_aim_line():
	var dash := maxi(1, int(aim_dash))
	var gap := maxi(1, int(aim_gap))

	var img := Image.create(dash + gap, 1, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	for x in dash:
		img.set_pixel(x, 0, Color.WHITE)

	aim_line.texture = ImageTexture.create_from_image(img)
	aim_line.texture_mode = Line2D.LINE_TEXTURE_TILE
	aim_line.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	aim_line.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST 
	aim_line.width = 2.0
	aim_line.default_color = Color(1, 1, 1, aim_alpha)

func _physics_process(delta):
	if _frozen:
		# Stopped in place at the level exit: no gravity, no input, no movement (see freeze_for_goal)
		velocity = Vector2.ZERO
		return

	_release_ride_exceptions()   # collide with the platform we stood on normally while we move (see below)
	_update_drop_through()
	_track_crushers(delta)       # remember how fast nearby objects are moving, before the physics step can stop them
	_relieve_squeeze()

	if not is_on_floor():
		velocity.y += gravity * delta
		_floor_time = 0.0
	else:
		_floor_time += delta

	if not _dead:
		if is_on_floor() and Input.is_action_pressed("move_down"):
			if Input.is_action_just_pressed("move_down") or _floor_time >= drop_through_delay:
				_drop_through_one_way()
		if Input.is_action_just_pressed("move_up") and is_on_floor():
			velocity.y = JUMP_VELOCITY
			Sfx.play(&"player_jump")
		if Input.is_action_just_pressed("switch_arrow"):
			_toggle_arrow_type()
		_handle_aiming()

	var direction := 0.0 if _dead else Input.get_axis("move_left", "move_right")
	if is_on_floor() or not is_rope_taut():
		velocity.x = direction * SPEED
	else:
		if direction != 0.0 and velocity.x * direction < SPEED:
			velocity.x = move_toward(velocity.x, direction * SPEED, swing_accel * delta)
		velocity.x *= maxf(1.0 - swing_drag * delta, 0.0)

	move_and_slide()
	_check_squish()   # (before _update_ride_exceptions: the platform we stand on must still collide for this)
	_update_ride_exceptions()
	_update_animation(direction, delta)
	_push_bodies(direction, delta)

func _process(delta: float) -> void:
	_update_arms(delta)
	_update_interact_prompt()


# --- Being squeezed between a pushable object and a wall --------------------------

# Pull a loose block (wood especially) up against yourself with a rope, walk back into a wall, and the block ends
# up touching you with you touching the wall. The physics solver lets the block sink a hair into the player, so the
# gap left is a fraction of a pixel narrower than the player. move_and_slide() then finds itself overlapping BOTH
# surfaces, every slide is blocked straight away (zero travel), so the player never reaches the floor again:
# it stays in the falling state (gravity just keeps building), can't walk, can't jump, and so can't push the
# block either. A kinematic body can't win that, so the loose object gives way: it is shoved back just far
# enough to leave the player room, before the player moves.
func _relieve_squeeze() -> void:
	var loose: RigidBody2D = null
	var loose_side := 0.0                 # which side of us it is on: -1 left, 1 right
	var loose_depth := 0.0
	var solid_depth := {-1.0: -1.0, 1.0: -1.0}   # per side: how far the deepest other thing there overlaps us (-1 = nothing)

	for hit in _side_contacts():
		var depth: float = hit.depth
		if hit.body is RigidBody2D and not (hit.body as RigidBody2D).freeze and hit.body.has_method(&"push"):
			loose = hit.body
			loose_side = hit.side
			loose_depth = depth
		else:
			solid_depth[hit.side] = maxf(solid_depth[hit.side], depth)

	# A squeeze needs something solid on the OTHER side of us from the loose object
	if loose == null or solid_depth[-loose_side] < 0.0:
		return

	# Shove the loose object away from the player, far enough that it clears the player AND the player,
	# once it stops being held, can back out of the wall it was pressed into.
	var shove: float = loose_depth + float(solid_depth[-loose_side]) + SQUEEZE_CLEARANCE
	loose.global_position.x += loose_side * clampf(shove, SQUEEZE_CLEARANCE, SQUEEZE_MAX_SHOVE)
	if loose.linear_velocity.x * loose_side < 0.0:
		loose.linear_velocity.x = 0.0   # (still heading into the player)
	loose.sleeping = false


# Everything pressing on the player sideways (touching, or already overlapping it): an array of
# {body, side (-1 = on our left, 1 = on our right), depth (px of overlap)}.
# A test motion only reports the deepest overlap, so each thing found is excluded and the test repeated: a wall
# we are pressed 1 px into would otherwise hide the block that is pressing us into it. The overlap itself does not
# depend on which way the test motion points, so each side's test is only needed for things that are merely
# within SQUEEZE_MARGIN, not yet overlapping.
func _side_contacts() -> Array[Dictionary]:
	var contacts: Array[Dictionary] = []
	var exclude: Array[RID] = []
	for dir in [-1.0, 1.0]:
		for i in 6:
			var params := PhysicsTestMotionParameters2D.new()
			params.from = global_transform
			params.motion = Vector2(dir * SQUEEZE_MARGIN, 0.0)
			params.margin = 0.0
			params.recovery_as_collision = true
			params.exclude_bodies = exclude
			var result := PhysicsTestMotionResult2D.new()
			if not PhysicsServer2D.body_test_motion(get_rid(), params, result):
				break
			exclude.append(result.get_collider_rid())
			var normal_x := result.get_collision_normal().x
			if absf(normal_x) < 0.7:
				continue   # the floor, a ceiling or a slope: not a sideways squeeze
			contacts.append({
				"body": result.get_collider(),
				"side": -signf(normal_x),   # the normal points from that thing toward us
				"depth": maxf(result.get_collision_depth(), 0.0),
			})
		exclude.clear()   # (a thing found for one direction can show up again for the other: that is fine)
	return contacts


# --- Being crushed -----------------------------------------------------------------

# Remembers, for every loose or moving physics object near the player, how fast it is going. Called at the START of the
# physics step, before the engine moves anything: a crate that falls onto the player stops dead in that very step, so by
# the time _check_squish() runs its own velocity is already ~0 and only this memory still knows it came down fast.
#   vel   how the object moves: a loose RigidBody2D reports its velocity; anything moved by code (a platform on a Track,
#         which is a frozen kinematic body whose velocity the engine doesn't report) is measured from how far it moved.
#   fall  the fastest downward speed seen in the last SQUISH_MEMORY_FRAMES steps.
func _track_crushers(delta: float) -> void:
	if not squish_kills:
		_crusher_memory.clear()
		return
	var seen := {}
	var me := get_rid()
	var space := get_world_2d().direct_space_state
	for i in PhysicsServer2D.body_get_shape_count(me):
		var query := PhysicsShapeQueryParameters2D.new()
		query.shape_rid = PhysicsServer2D.body_get_shape(me, i)
		query.transform = global_transform * PhysicsServer2D.body_get_shape_transform(me, i)
		query.margin = SQUISH_NEARBY
		query.collision_mask = collision_mask
		query.exclude = [me]
		for hit in space.intersect_shape(query, 64):
			var body := hit.collider as Node2D
			if body == null or not (body is RigidBody2D or body is AnimatableBody2D):
				continue
			var id := body.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			var m: Dictionary = _crusher_memory.get(id, {})
			var pos := body.global_position
			var vel := Vector2.ZERO
			if body is RigidBody2D and not (body as RigidBody2D).freeze:
				vel = (body as RigidBody2D).linear_velocity
			elif m.has("pos"):
				vel = (pos - (m["pos"] as Vector2)) / maxf(delta, 0.0001)
			var fall: float = m.get("fall", 0.0)
			var age: int = m.get("age", 0)
			if vel.y >= fall or age >= SQUISH_MEMORY_FRAMES:
				fall = vel.y
				age = 0
			else:
				age += 1
			_crusher_memory[id] = {"pos": pos, "vel": vel, "fall": fall, "age": age}
	for id in _crusher_memory.keys():
		if not seen.has(id):
			_crusher_memory.erase(id)


# Kills the player if it is pinned between something that is crushing it and something solid on the other side.
# A crusher is either
#   - a platform or other body moved by code (a Track's platform) that is closing in on the player, from ANY direction,
#     or
#   - a heavy loose object (crate, platform) that is on top of the player and has just come down fast.
# Either way the player must be held by something on the opposite side (the floor, a wall, another object): being
# hit hard in mid-air, or hit by something that simply pushes the player along, is not a squish.
func _check_squish() -> void:
	if not squish_kills or _dead or _frozen or _crusher_memory.is_empty():
		return
	var contacts := _squish_contacts()
	for crusher in contacts:
		var body = crusher.body
		if not is_instance_valid(body):
			continue
		var m: Dictionary = _crusher_memory.get(body.get_instance_id(), {})
		if m.is_empty():
			continue
		var n: Vector2 = crusher.normal   # points from the crusher toward the player
		var loose: bool = body is RigidBody2D and not (body as RigidBody2D).freeze
		var pins := false
		if loose:
			pins = n.y >= 0.7 and (body as RigidBody2D).mass >= squish_min_mass and float(m["fall"]) >= squish_fall_speed
		else:
			pins = (m["vel"] as Vector2).dot(n) >= SQUISH_MIN_CLOSING_SPEED
		if not pins:
			continue
		for other in contacts:
			if other.rid == crusher.rid or (other.normal as Vector2).dot(n) > -0.6:
				continue   # not on the opposite side of the player
			# A loose crate coming down only needs to land on a player that has something under it. A platform that is
			# driven into the player has to actually overlap it, since it doesn't stop when it touches.
			if loose or float(crusher.depth) + float(other.depth) >= SQUISH_MIN_DEPTH:
				die()
				return


# Everything touching or overlapping the player, from any side: an array of {body, rid, normal (from that thing toward
# the player), depth (px of overlap)}. A test motion only reports the deepest thing it finds, so each one found is
# excluded and the test repeated (see _side_contacts).
func _squish_contacts() -> Array[Dictionary]:
	var found := {}   # collider rid -> contact
	for dir in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var exclude: Array[RID] = []
		for i in 6:
			var params := PhysicsTestMotionParameters2D.new()
			params.from = global_transform
			params.motion = dir * SQUISH_REACH
			params.margin = 0.0
			params.recovery_as_collision = true
			params.exclude_bodies = exclude
			var result := PhysicsTestMotionResult2D.new()
			if not PhysicsServer2D.body_test_motion(get_rid(), params, result):
				break
			var rid := result.get_collider_rid()
			exclude.append(rid)
			var depth := maxf(result.get_collision_depth(), 0.0)
			if found.has(rid) and float(found[rid].depth) >= depth:
				continue
			found[rid] = {
				"body": result.get_collider(),
				"rid": rid,
				"normal": result.get_collision_normal(),
				"depth": depth,
			}
	var contacts: Array[Dictionary] = []
	for c in found.values():
		contacts.append(c)
	return contacts


# --- Riding physics platforms ---------------------------------------------------

# The player is a kinematic body, which the physics engine treats as immovable. A loose physics platform (a RigidBody2D)
# lifted by a rope could therefore never rise into a player standing on it: the player only follows once the platform
# is already moving, and the platform can't move because the player blocks it. So the player has no say over a platform
# it stands on: right after moving, the player stops colliding with it for the physics step (the platform lifts freely,
# and the player adds no weight), and at the start of the next frame the collision is back so the player can stand on
# it, ride it and walk into it normally.
func _update_ride_exceptions() -> void:
	if not is_on_floor():
		return
	var me := get_rid()
	var min_dot := cos(floor_max_angle) - 0.001
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var body := hit.get_collider() as RigidBody2D
		if body == null or body.freeze or _ride_bodies.has(body):
			continue
		if hit.get_normal().dot(up_direction) < min_dot:
			continue   # a side hit, not something we are standing on
		_ride_bodies.append(body)
		PhysicsServer2D.body_add_collision_exception(me, body.get_rid())


func _release_ride_exceptions() -> void:
	if _ride_bodies.is_empty():
		return
	var me := get_rid()
	for body in _ride_bodies:
		if is_instance_valid(body):
			PhysicsServer2D.body_remove_collision_exception(me, body.get_rid())
	_ride_bodies.clear()


# --- Interact prompt ----------------------------------------------------------

# Builds the "[E] Interact" label that floats above the player's head while something can be interacted with.
# It is a plain child of the player (the sprite is flipped with flip_h, not by scaling, so the text never mirrors).
func _create_interact_prompt() -> void:
	_interact_prompt = Label.new()
	_interact_prompt.name = "InteractPrompt"
	_interact_prompt.text = interact_prompt_text
	_interact_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_interact_prompt.add_theme_font_size_override(&"font_size", interact_prompt_font_size)
	_interact_prompt.add_theme_color_override(&"font_color", Color.WHITE)
	_interact_prompt.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_interact_prompt.add_theme_constant_override(&"outline_size", 4)
	_interact_prompt.z_index = 100
	_interact_prompt.visible = false
	add_child(_interact_prompt)
	# Centre the label on the offset point (its size is known once it has its text and font)
	_interact_prompt.size = _interact_prompt.get_minimum_size()
	_interact_prompt.position = interact_prompt_offset - _interact_prompt.size * 0.5


# True while pressing the interact key would do something: standing at a lever, or inside an unlocked exit
func _can_interact() -> bool:
	if _dead or _frozen:
		return false
	for group in [&"level_goal", &"lever"]:
		for node in get_tree().get_nodes_in_group(group):
			if node.has_method(&"can_interact") and node.can_interact():
				return true
	return false


func _update_interact_prompt() -> void:
	if _interact_prompt != null:
		_interact_prompt.visible = _can_interact()

# Arms point where the body faces, and only swing toward the mouse while the bow is drawn.
# Facing left mirrors the whole pivot (scale.y = -1) instead of flipping the sprite, so any
# vertical offset on ArmsPivot/Arms is mirrored with it and the arms stay right-side up.
func _update_arms(delta: float) -> void:
	var facing_left := _sprite.flip_h
	var angle := PI if facing_left else 0.0
	if _aiming:
		var to_mouse := get_global_mouse_position() - to_global(_arms_rest_position)
		if to_mouse.length_squared() > 1.0:
			angle = to_mouse.angle()
			facing_left = to_mouse.x < 0.0
	_arms_pivot.rotation = angle
	_arms_pivot.scale = Vector2(1.0, -1.0 if facing_left else 1.0)

	# Landing bounce: the arms dip with the landing animation. It is read from the animation's own
	# progress, so it follows that animation's FPS (and the sprite's speed_scale) automatically.
	if _landing and _sprite.animation == &"land":
		var frame_count := _sprite.sprite_frames.get_frame_count(&"land")
		var t := clampf((_sprite.frame + _sprite.frame_progress) / float(maxi(frame_count, 1)), 0.0, 1.0)
		var peak := clampf(arms_land_bounce_peak, 0.05, 0.95)
		var dip := sin(t / peak * PI * 0.5) if t < peak else cos((t - peak) / (1.0 - peak) * PI * 0.5)
		_arms_bounce = arms_land_bounce * dip
	else:
		# Landing was cut short (the player started moving): ease back up instead of snapping
		_arms_bounce = lerpf(_arms_bounce, 0.0, 1.0 - exp(-20.0 * delta))
	_arms_pivot.position = _arms_rest_position + Vector2(0.0, _arms_bounce)

func _update_animation(direction: float, delta: float) -> void:
	var on_floor := is_on_floor()
	var aim_x := get_global_mouse_position().x - global_position.x
	if _aiming and absf(aim_x) > 1.0:
		_sprite.flip_h = aim_x < 0.0
	elif direction != 0.0:
		_sprite.flip_h = direction < 0.0
	if not on_floor:
		_air_time += delta
		_landing = false
		if _sprite.animation != &"jump":
			_sprite.play(&"jump")
	else:
		if not _was_on_floor and _air_time >= land_min_air_time:
			_landing = true
			_sprite.play(&"land")
			Sfx.play(&"player_land")
			aim_line.clear_points()   # bow is lowered from the very first landing frame
		_air_time = 0.0
		if _landing and not _sprite.is_playing():
			_landing = false
		if not _landing:
			var wanted := &"run" if direction != 0.0 else &"idle"
			if _sprite.animation != wanted or not _sprite.is_playing():
				_sprite.play(wanted)
	_was_on_floor = on_floor

# Pushing: walking sideways into a physics object (PushableBlock, PhysicsPlatform...) shoves it. CharacterBody2D never moves
# a RigidBody2D by itself, so every object the player slid into this frame is asked to push() (its own script decides how
# fast, by what it is made of). Only side hits count, so standing on top of an object pushes nothing.
func _push_bodies(direction: float, delta: float) -> void:
	if _dead or is_zero_approx(direction):
		return
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var body := hit.get_collider() as Node
		if body == null or not body.has_method(&"push"):
			continue
		var normal := hit.get_normal()
		if absf(normal.x) > 0.7 and signf(-normal.x) == signf(direction):
			body.push(direction, delta)


func _handle_aiming():
	if arrow_scene == null:
		return

	if Input.is_action_just_pressed("shoot"):
		# Clicking a HUD button (arrow switcher, menu) must not also start drawing the bow
		if get_viewport().gui_get_hovered_control() == null:
			_aiming = true

	if not _aiming:
		return

	# Recovering from a landing: the bow can't be used. The aim line is hidden and releasing the
	# button does not shoot. If the button is still held when the landing ends, aiming picks up again.
	if _landing:
		aim_line.clear_points()
		if Input.is_action_just_released("shoot"):
			_aiming = false
		return

	if Input.is_action_just_released("shoot"):
		_shoot()
		_aiming = false
		aim_line.clear_points()
	else:
		_update_aim_line()


func _arrow_origin() -> Vector2:
	var off := arrow_origin_offset
	if _sprite.flip_h:
		off.x = -off.x   # a sideways offset follows the way the body faces
	return global_position + off


func _aim_direction() -> Vector2:
	return (get_global_mouse_position() - _arrow_origin()).normalized()


# Arrow speed grows with how far the mouse is from the player, up to arrow_speed
func _current_arrow_speed() -> float:
	var dist := get_global_mouse_position().distance_to(_arrow_origin())
	var t := clampf(dist / maxf(full_speed_distance, 0.001), 0.0, 1.0)
	return lerpf(min_arrow_speed, arrow_speed, t)


func _shoot():
	var arrow := _current_arrow_scene().instantiate() as Arrow
	get_tree().current_scene.add_child(arrow)
	arrow.launch(_arrow_origin(), _aim_direction() * _current_arrow_speed(), self)
	var level_stats := get_node_or_null("/root/LevelStats")   # the level's stats count every arrow the player shoots
	if level_stats != null:
		level_stats.record_arrow_shot(_use_rope_arrows)
	if _use_rope_arrows:
		if _has_tether():
			# 2nd rope arrow: let go of the 1st arrow right now. A visual rope runs from the
			# 1st arrow to this one while it flies; when this arrow lands, that rope becomes real.
			var anchor := _anchor_arrow
			release_tether()
			var trail := Rope.create_trailing(anchor.get_rope_anchor(), arrow.get_rope_anchor())
			arrow.stuck.connect(_on_second_arrow_stuck.bind(anchor, trail))
		elif _first_arrow_in_flight():
			# 2nd rope arrow shot before the 1st one landed: nobody gets tethered. The player's
			# own visual rope goes away and a visual rope links the two flying arrows instead.
			# It becomes a real rope once both arrows have landed.
			var first := _flying_arrow
			if is_instance_valid(_flying_trail):
				_flying_trail.queue_free()
			_flying_arrow = null
			_flying_trail = null
			var link := Rope.create_trailing(first.get_rope_anchor(), arrow.get_rope_anchor())
			first.stuck.connect(_on_linked_arrow_stuck.bind(link, true))
			arrow.stuck.connect(_on_linked_arrow_stuck.bind(link, false))
		else:
			# 1st rope arrow: a visual rope runs from the player to the arrow while it flies
			var trail := Rope.create_trailing(self, arrow.get_rope_anchor())
			_flying_arrow = arrow
			_flying_trail = trail
			arrow.stuck.connect(_on_rope_arrow_stuck.bind(trail))
			trail.snapped.connect(_on_flying_trail_cut.bind(arrow))

# Simulates the arrow step by step, exactly as the Arrow script does
func _update_aim_line():
	var dt := 1.0 / Engine.physics_ticks_per_second
	var space := get_world_2d().direct_space_state
	var pos := _arrow_origin()
	var vel := _aim_direction() * _current_arrow_speed()
	var points := PackedVector2Array([to_local(pos)])

	for i in int(preview_time / dt):
		vel.y += gravity * _arrow_gravity_scale * dt
		var next := pos + vel * dt
		
		var current_from := pos
		var hit_solid := false
		
		# MATCH THE ARROW'S GRACE PERIOD EXCLUSION
		var current_exclusions: Array[RID] = []
		var simulated_age := i * dt
		if simulated_age < 0.1:
			current_exclusions.append(get_rid())
		
		while true:
			var query := PhysicsRayQueryParameters2D.create(current_from, next, _arrow_hit_mask)
			query.exclude = current_exclusions
			query.hit_from_inside = false
				
			var result := space.intersect_ray(query)

			if result.is_empty():
				points.append(to_local(next))
				pos = next
				break
				
			# Check if the collision is a one-way platform being hit from below
			if _should_pass_through(result):
				if result.collider is CollisionObject2D:
					current_exclusions.append(result.rid)
					
				# Nudge ray origin 1.0 pixel past the collision point along flight trajectory
				current_from = result.position + vel.normalized() * 1.0
				
				# Stop if nudge pushed origin past current frame's destination
				if (next - current_from).dot(vel) <= 0:
					points.append(to_local(next))
					pos = next
					break
			else:
				points.append(to_local(result.position))
				hit_solid = true
				break
				
		if hit_solid:
			break

	aim_line.points = points

func _should_pass_through(result: Dictionary) -> bool:
	var target = _resolve_collider(result.collider)

	# Tiles flagged "arrows_pass_through" never stop an arrow, from any direction (same rule as Arrow.gd)
	if _is_arrow_pass_through_tile(target, result.position, result.normal):
		return true

	# Standard tiles/shapes always block the arrow
	if not _is_one_way_hit(target, result.position, result.normal, result.shape):
		return false

	# Platform top vector in global coordinates
	var platform_up: Vector2 = -target.global_transform.y.normalized() if target is Node2D else Vector2.UP

	# Pass through ONLY if hitting the underside/back side (normal points away from platform top)
	return result.normal.dot(platform_up) <= 0.1


# True if the tile hit at `position` has the "arrows_pass_through" custom data set (e.g. the stone one-way platforms)
func _is_arrow_pass_through_tile(target, position: Vector2, normal: Vector2) -> bool:
	if not (target is TileMapLayer) or target.tile_set == null:
		return false
	if not target.tile_set.has_custom_data_layer_by_name(&"arrows_pass_through"):
		return false
	var map_pos: Vector2i = target.local_to_map(target.to_local(position - normal * 0.1))
	var tile_data: TileData = target.get_cell_tile_data(map_pos)
	return tile_data != null and tile_data.get_custom_data(&"arrows_pass_through")


# Resolve internal body children back to parent TileMap or TileMapLayer if needed
func _resolve_collider(collider):
	if collider is StaticBody2D and collider.get_parent() is TileMapLayer:
		return collider.get_parent()
	elif collider is StaticBody2D and collider.get_parent() is TileMap:
		return collider.get_parent()
	return collider


# True if the surface hit at `position` (facing `normal`) belongs to a one-way platform.
# `target` must already have been through _resolve_collider().
func _is_one_way_hit(target, position: Vector2, normal: Vector2, shape_index: int) -> bool:
	var is_one_way := false

	# Step slightly inside the hit collider surface to accurately map tile coordinates
	var sample_pos: Vector2 = position - normal * 0.1

	# 1. Check TileMapLayer (Godot 4.3+)
	if target is TileMapLayer:
		var local_pos = target.to_local(sample_pos)
		var map_pos = target.local_to_map(local_pos)
		var tile_data = target.get_cell_tile_data(map_pos)
		if tile_data and target.tile_set:
			for i in range(target.tile_set.get_physics_layers_count()):
				for poly_idx in range(tile_data.get_collision_polygons_count(i)):
					if tile_data.is_collision_polygon_one_way(i, poly_idx):
						is_one_way = true
						break
				if is_one_way:
					break

	# 2. Check TileMap (Godot 4.0 - 4.2)
	elif target is TileMap:
		var local_pos = target.to_local(sample_pos)
		var map_pos = target.local_to_map(local_pos)
		for layer in range(target.get_layers_count()):
			var tile_data = target.get_cell_tile_data(layer, map_pos)
			if tile_data and target.tile_set:
				for i in range(target.tile_set.get_physics_layers_count()):
					for poly_idx in range(tile_data.get_collision_polygons_count(i)):
						if tile_data.is_collision_polygon_one_way(i, poly_idx):
							is_one_way = true
							break
					if is_one_way:
						break
			if is_one_way:
				break

	# 3. Check CollisionObject2D (StaticBody2D, AnimatableBody2D, etc.)
	elif target is CollisionObject2D:
		var shape_owner_id = target.shape_find_owner(shape_index)
		if shape_owner_id != -1:
			var owner_node = target.shape_owner_get_owner(shape_owner_id)
			if owner_node is CollisionShape2D and owner_node.one_way_collision:
				is_one_way = true

	return is_one_way


# --- Dropping through one-way platforms --------------------------------------

# Finds the one-way platform(s) under the player's feet and stops colliding with them until
# the player has fallen clear. Does nothing if any solid surface is also holding the player up.
func _drop_through_one_way():
	var me := get_rid()
	var found: Array[RID] = []

	# A wide platform can be several physics bodies (e.g. tile chunks), so keep probing
	# downward, ignoring the ones already found, until nothing (or something solid) is left.
	for i in 8:
		var params := PhysicsTestMotionParameters2D.new()
		params.from = global_transform
		params.motion = Vector2(0, DROP_PROBE_DISTANCE)
		params.margin = safe_margin
		params.exclude_bodies = found
		var result := PhysicsTestMotionResult2D.new()
		if not PhysicsServer2D.body_test_motion(me, params, result):
			break

		var target = _resolve_collider(result.get_collider())
		if target == null:
			return
		if not _is_one_way_hit(target, result.get_collision_point(), result.get_collision_normal(), result.get_collider_shape()):
			return   # solid ground underfoot: nothing is changed, so no platform is left "open"

		found.append(result.get_collider_rid())

	if found.is_empty():
		return

	# Only now, with nothing solid underneath, commit to dropping
	for rid in found:
		if not _drop_rids.has(rid):
			_drop_rids.append(rid)
			PhysicsServer2D.body_add_collision_exception(me, rid)
	_drop_airborne = false


# Gives collision back with the platforms we dropped through. That happens when we land on
# something (even if we're still overlapping the old platform, e.g. a lower platform that
# sits close below it), or once we are clear of them.
func _update_drop_through():
	if _drop_rids.is_empty():
		return

	if not is_on_floor():
		_drop_airborne = true
	elif _drop_airborne:
		_release_drop_through()
		return

	var me := get_rid()
	var space := get_world_2d().direct_space_state
	for i in PhysicsServer2D.body_get_shape_count(me):
		var query := PhysicsShapeQueryParameters2D.new()
		query.shape_rid = PhysicsServer2D.body_get_shape(me, i)
		query.transform = global_transform * PhysicsServer2D.body_get_shape_transform(me, i)
		query.margin = DROP_CLEAR_MARGIN
		query.collision_mask = collision_mask
		query.exclude = [me]
		for hit in space.intersect_shape(query, 32):
			if _drop_rids.has(hit.rid):
				return   # still touching a platform we're dropping through

	_release_drop_through()


func _release_drop_through():
	for rid in _drop_rids:
		PhysicsServer2D.body_remove_collision_exception(get_rid(), rid)
	_drop_rids.clear()
	_drop_airborne = false


# Called by any projectile that hits the player
func hit_by_projectile(_projectile):
	die()


# Arrows kill the player but carry on flying through them (they don't stick), so nothing freezes
# in mid-air while the death poof plays. Everything freezes together when the level end menu pauses the game.
func projectile_passes_through() -> bool:
	return true


# Called by the LevelGoal the moment the player uses it. The player stops dead where it stands: no movement, no
# jumping, no aiming or shooting, no arrow switching, and nothing can kill it any more (die() does nothing).
# A taut rope can't drag it either (rope_pinned). There is no way back: the level is over.
func freeze_for_goal() -> void:
	if _frozen or _dead:
		return
	_frozen = true
	rope_pinned = true
	_aiming = false
	velocity = Vector2.ZERO
	aim_line.clear_points()
	_landing = false
	if is_on_floor():
		_sprite.play(&"idle")   # don't freeze in the middle of a run cycle
	else:
		_sprite.pause()         # frozen in the air: keep the jump pose


# Kills the player and shows the "You Died" menu (Retry / Level Select / Main Menu).
# Arrows, spikes and any other hazard end up here.
func die() -> void:
	if _dead or _frozen:
		return   # a player standing in the opened exit can't be killed
	_dead = true
	_aiming = false
	aim_line.clear_points()
	_arms_pivot.hide()   # the arms vanish on the same frame the poof starts
	Sfx.play(&"player_death")
	died.emit()

	# Poof first (instantly, and fast), then the level end menu
	await _play_death_poof()
	if not is_inside_tree():
		return   # the level was restarted or left while the poof played

	var game_manager := get_node_or_null("/root/GameManager")
	if game_manager != null:
		game_manager.fail_level("You Died")
	else:
		get_tree().reload_current_scene()


# Swaps the player's sprite for the last `death_poof_frames` frames of CHAR_poof-Sheet and plays
# them once, growing and fading out as it goes, then returns. Built here from the sheet so no
# SpriteFrames needs setting up by hand. Assumes the sheet is one row of equal frames; set
# death_poof_frame_size if they aren't square.
func _play_death_poof() -> void:
	if not ResourceLoader.exists(death_poof_sheet_path):
		push_warning("Player: death poof sheet not found at %s" % death_poof_sheet_path)
		return
	var sheet := load(death_poof_sheet_path) as Texture2D
	if sheet == null:
		return

	var frame_size := Vector2i(death_poof_frame_size)
	if frame_size.x <= 0 or frame_size.y <= 0:
		frame_size = Vector2i(sheet.get_height(), sheet.get_height())   # square frames, one row
	var columns := maxi(sheet.get_width() / frame_size.x, 1)
	var first := maxi(columns - death_poof_frames, 0)   # skip everything but the last N frames

	var frames := SpriteFrames.new()
	frames.add_animation(&"poof")
	frames.set_animation_loop(&"poof", false)
	frames.set_animation_speed(&"poof", death_poof_fps)
	for i in range(first, columns):
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet
		atlas.region = Rect2(i * frame_size.x, 0, frame_size.x, frame_size.y)
		atlas.filter_clip = true
		frames.add_frame(&"poof", atlas)

	# The player keeps being simulated while the poof plays (it still falls and rides moving platforms),
	# so nothing in the level freezes until the level end menu pauses the whole game.
	var poof := AnimatedSprite2D.new()
	poof.sprite_frames = frames
	poof.scale = _sprite.scale
	poof.position = _sprite.position
	poof.offset = _sprite.offset
	poof.centered = _sprite.centered
	poof.flip_h = _sprite.flip_h
	poof.texture_filter = _sprite.texture_filter
	poof.z_index = _sprite.z_index + 1
	add_child(poof)
	_sprite.hide()

	# Grow and fade over exactly as long as the animation takes
	var duration := frames.get_frame_count(&"poof") / maxf(death_poof_fps, 0.001)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(poof, "scale", _sprite.scale * death_poof_grow, duration)
	if death_poof_fade:
		tween.tween_property(poof, "modulate:a", 0.0, duration)

	poof.play(&"poof")
	await poof.animation_finished
	if tween.is_valid():
		tween.kill()
	poof.hide()


# --- Arrows being destroyed ----------------------------------------------------

# Called by Arrow.destroy() on the player when a stuck arrow is destroyed (a flying arrow hit it). If it was
# the arrow holding the player (and the rope is still there), the player is untethered and rope arrows start
# over from the first one. Arrows can no longer be picked up.
func arrow_removed(arrow: Arrow) -> void:
	if arrow == _anchor_arrow:
		if _has_tether():
			# The tether goes away without Rope.snap() being called (release_tether just frees it), but losing the arrow
			# that holds it is a cut rope all the same. (A tether that was already cut is not _has_tether(): counted once.)
			var level_stats := get_node_or_null("/root/LevelStats")
			if level_stats != null:
				level_stats.record_rope_cut()
		release_tether()   # frees the rope to the player (if it still exists) and forgets the arrow


# --- Arrow types ------------------------------------------------------------

func _current_arrow_scene() -> PackedScene:
	if _use_rope_arrows and rope_arrow_scene != null:
		return rope_arrow_scene
	return arrow_scene


func _toggle_arrow_type():
	toggle_arrow_type()


## Switches between normal and rope arrows. Used by the switch_arrow keybind and the HUD arrow button.
func toggle_arrow_type() -> void:
	if rope_arrow_scene == null or _dead or _frozen:
		return
	_use_rope_arrows = not _use_rope_arrows
	_read_arrow_stats()
	arrow_type_changed.emit(_use_rope_arrows)


func is_using_rope_arrows() -> bool:
	return _use_rope_arrows


# Read the arrow's own settings so the preview always matches the real flight
func _read_arrow_stats():
	var scene := _current_arrow_scene()
	if scene == null:
		return
	var template := scene.instantiate() as Arrow
	_arrow_gravity_scale = template.gravity_scale
	_arrow_hit_mask = template.hit_mask
	template.free()


# --- Rope arrows ------------------------------------------------------------

# Called by a Rope while it is pulling on the player
func notify_rope_taut():
	_rope_taut_frame = Engine.get_physics_frames()


func is_rope_taut() -> bool:
	return Engine.get_physics_frames() - _rope_taut_frame <= 8


func _has_tether() -> bool:
	return (
		is_instance_valid(_player_rope)
		and not _player_rope.is_queued_for_deletion()
		and is_instance_valid(_anchor_arrow)
	)


# Untether the player (also callable from other scripts, e.g. a "cut rope" button)
func release_tether():
	if is_instance_valid(_player_rope):
		_player_rope.set_physics_process(false)   # no more pulling on us this frame
		_player_rope.queue_free()
	_player_rope = null
	_anchor_arrow = null
	_rope_taut_frame = -1000                      # normal movement control straight away


func _first_arrow_in_flight() -> bool:
	return is_instance_valid(_flying_arrow) and _flying_arrow.is_physics_processing()


# (bound arguments can be freed by the time the signal fires, and a freed object can't be
# passed to a typed parameter, so `trail`, `link` and `anchor` are untyped on purpose)
func _on_rope_arrow_stuck(arrow: Arrow, _target, trail = null):
	if arrow != _flying_arrow:
		return   # a 2nd arrow was shot before this one landed: see _on_linked_arrow_stuck
	_flying_arrow = null
	_flying_trail = null

	# 1st rope arrow: tether the player to where it landed
	release_tether()
	if not is_instance_valid(trail) or trail.is_queued_for_deletion():
		return   # the rope was cut in flight (see _on_flying_trail_cut): nothing to tether to
	_anchor_arrow = arrow
	# Keep the rope that was trailing the arrow: it already knows the way around corners
	trail.node_b = arrow.get_rope_anchor()
	trail.lock_in(tether_slack)
	_player_rope = trail


# The rope between the player and a flying rope arrow was cut (by a torch or another arrow). That
# arrow no longer drags a rope: it lands as an ordinary arrow, and the next rope arrow is a first one again.
func _on_flying_trail_cut(arrow) -> void:
	if arrow == _flying_arrow:
		_flying_arrow = null
		_flying_trail = null


# One of two arrows that were in the air together has landed. The visual rope between them
# switches that end to the landing spot, and turns real once both have landed.
func _on_linked_arrow_stuck(arrow: Arrow, _target, link, is_first: bool):
	if not is_instance_valid(link) or link.is_queued_for_deletion():
		return   # one of the arrows never landed, or the rope was cut in flight
	if is_first:
		link.node_a = arrow.get_rope_anchor()
	else:
		link.node_b = arrow.get_rope_anchor()
	if not _is_flying_arrow(link.node_a) and not _is_flying_arrow(link.node_b):
		link.lock_in()


func _is_flying_arrow(n) -> bool:
	# A rope end is an arrow's rope anchor (a child of the arrow); the arrow is flying until it sticks
	if not is_instance_valid(n):
		return false
	var a = n if n is Arrow else n.get_parent()
	return a is Arrow and a.is_physics_processing()


# The 2nd rope arrow landed: the rope trailing it becomes real, tied to the 1st arrow
func _on_second_arrow_stuck(arrow: Arrow, _target, anchor, trail):
	if not is_instance_valid(anchor):
		if is_instance_valid(trail):
			trail.queue_free()
		return   # the 1st arrow is gone, so there's nothing to tie to
	if is_instance_valid(trail) and not trail.is_queued_for_deletion():
		trail.node_b = arrow.get_rope_anchor()
		trail.lock_in()
	# else: the rope was cut while this arrow was in the air, so it lands without one

@tool
class_name Rope
extends Node2D
## A maximum-length rope between two things.
##
## Each end can be tied to ANY Node2D:
##   - a RigidBody2D (it gets dragged / hangs / swings),
##   - the Player (CharacterBody2D) (it gets stopped / tugged),
##   - a StaticBody2D, TileMapLayer, Marker2D, ... (fixed anchor).
## If the node you pick is a CHILD of a physics body (e.g. a Marker2D under a crate),
## the rope is tied to that body, at that node's position.
##
## The rope only pulls when it's taut, so it can go slack and sag.
## It can only be snapped by a moving fixed object (e.g. a platform on a track) that
## drags the ends too far apart. Players and crates can never break it.

signal snapped

@export_group("Ends")
## What end A is tied to. Tip: add a Marker2D where you want the rope to attach.
@export var node_a: Node2D:
	set(value):
		node_a = value
		_config_changed()
## Extra attach offset (pixels) in node A's local space. Usually leave at 0 if A is a Marker2D.
@export var offset_a := Vector2.ZERO:
	set(value):
		offset_a = value
		_config_changed()
@export var node_b: Node2D:
	set(value):
		node_b = value
		_config_changed()
@export var offset_b := Vector2.ZERO:
	set(value):
		offset_b = value
		_config_changed()

@export_group("Rope")
## Max distance between the two ends. 0 = use the distance between them when the level starts.
@export_range(0.0, 4000.0, 1.0, "or_greater", "suffix:px") var length := 0.0:
	set(value):
		length = value
		_config_changed()
## Only used when Length is 0: extra rope added on top of the starting distance.
@export_range(0.0, 400.0, 1.0, "or_greater", "suffix:px") var auto_length_slack := 0.0:
	set(value):
		auto_length_slack = value
		_config_changed()
## Slack rope hangs down in a curve instead of a straight line.
@export var sag := true
@export_range(1.0, 20.0, 0.5) var width := 3.0
@export var color := Color(0.64, 0.46, 0.27)

@export_group("Constraint")
## How hard a taut rope pulls a RigidBody2D back each frame (0.1 = soft, 1 = rigid).
@export_range(0.05, 1.0, 0.01) var stiffness := 0.3

@export_group("Snapping")
@export var breakable := true
## Snaps if a MOVING fixed object (platform on a track, etc.) drags the ends further apart than this...
@export_range(1.0, 1000.0, 1.0, "or_greater", "suffix:px") var max_stretch := 48.0
## ...for at least this long (seconds). 0 = snaps instantly.
@export_range(0.0, 2.0, 0.01, "or_greater", "suffix:s") var snap_delay := 0.1

var _end_a := End.new()
var _end_b := End.new()
var _length := 0.0
var _started := false
var _taut := false
var _stretch_time := 0.0


# Creates a rope from code (used by rope arrows). Call from anywhere in the scene.
static func create(a: Node2D, b: Node2D, slack := 0.0, parent: Node = null) -> Rope:
	var rope := Rope.new()
	rope.node_a = a
	rope.node_b = b
	rope.auto_length_slack = slack
	var host: Node = parent if parent != null else a.get_tree().current_scene
	host.add_child(rope)
	return rope


func _ready() -> void:
	if Engine.is_editor_hint():
		set_physics_process(false)
		return
	# Run after the player and other bodies have moved this frame
	process_physics_priority = 100


func _process(_delta: float) -> void:
	queue_redraw()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if node_a == null:
		warnings.append("Node A is empty - pick what this end is tied to.")
	if node_b == null:
		warnings.append("Node B is empty - pick what this end is tied to.")
	if node_a != null and node_a == node_b:
		warnings.append("Both ends are the same node.")
	return warnings


func _config_changed() -> void:
	if is_inside_tree():
		queue_redraw()
		update_configuration_warnings()


# ---------------------------------------------------------------------------
# Public helpers
# ---------------------------------------------------------------------------

func get_length() -> float:
	return _length


func set_length(new_length: float) -> void:
	_length = maxf(new_length, 0.0)


func is_taut() -> bool:
	return _taut


func snap() -> void:
	snapped.emit()
	queue_free()


# ---------------------------------------------------------------------------
# Solver
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	var ok := _end_a.setup(node_a, offset_a)
	ok = _end_b.setup(node_b, offset_b) and ok
	if not ok:
		if _started:
			snap()  # one of the ends was destroyed
		else:
			push_warning("Rope '%s' has an empty or invalid end, so it is disabled." % name)
			set_physics_process(false)
		return

	var a := _end_a
	var b := _end_b
	var diff := b.point - a.point
	var dist := diff.length()

	if not _started:
		_started = true
		_length = length if length > 0.0 else dist + auto_length_slack

	var excess := dist - _length
	_taut = excess >= -0.5

	if excess <= 0.0:
		_stretch_time = 0.0
		return

	for e in [a, b]:
		if e.body != null and e.body.has_method("notify_rope_taut"):
			e.body.notify_rope_taut()

	var inv_sum := a.inv_mass + b.inv_mass
	var n := diff / dist if dist > 0.001 else Vector2.DOWN

	if inv_sum > 0.0:
		# 1) Position: characters are pulled back right away (sliding along walls/floors).
		#    Each end takes a share of the correction based on how light it is.
		a.shift(n * excess * (a.inv_mass / inv_sum))
		b.shift(-n * excess * (b.inv_mass / inv_sum))

	# Stretch the rope is STILL under after being given every chance to pull things back
	var remaining := maxf((b.point - a.point).length() - _length, 0.0)

	# --- Snapping: only a moving fixed object (platform on a track, etc.) can break a rope.
	#     Players and crates can never snap it, no matter how hard they pull.
	var driven_by_mover: bool = a.moving or b.moving
	if breakable and driven_by_mover and remaining > max_stretch:
		_stretch_time += delta
		if _stretch_time >= snap_delay:
			snap()
			return
	else:
		_stretch_time = 0.0

	if inv_sum <= 0.0:
		return  # both ends fixed: nothing can move, it just stays stretched

	# 2) Velocity: cancel any movement that would stretch the rope further.
	#    RigidBody2D ends also get a little extra pull to fix leftover stretch.
	var bias := 0.0
	if a.kind == End.RIGID or b.kind == End.RIGID:
		bias = remaining * stiffness / delta
	var rel := (b.velocity() - a.velocity()).dot(n)
	var j := minf((-bias - rel) / inv_sum, 0.0)  # only ever pulls the ends together
	a.push(-n * j * a.inv_mass)
	b.push(n * j * b.inv_mass)


# ---------------------------------------------------------------------------
# Drawing (also runs in the editor so you can see the rope while designing)
# ---------------------------------------------------------------------------

func _draw() -> void:
	if not is_instance_valid(node_a) or not is_instance_valid(node_b):
		return
	if not node_a.is_inside_tree() or not node_b.is_inside_tree():
		return

	var pa := node_a.to_global(offset_a)
	var pb := node_b.to_global(offset_b)
	var span := pa.distance_to(pb)

	var rope_len := span + auto_length_slack
	if _started:
		rope_len = _length
	elif length > 0.0:
		rope_len = length

	var sag_h := 0.0
	var slack := rope_len - span
	if sag and not _taut and slack > 0.5:
		# Parabola approximation: arc length ~ span + 8h^2 / (3 span)
		sag_h = minf(sqrt(3.0 * maxf(span, 1.0) * slack / 8.0), rope_len * 0.5)

	const SEGMENTS := 16
	var points := PackedVector2Array()
	for i in SEGMENTS + 1:
		var t := float(i) / SEGMENTS
		var p := pa.lerp(pb, t) + Vector2.DOWN * sag_h * 4.0 * t * (1.0 - t)
		points.append(to_local(p))

	draw_polyline(points, color, width, true)
	draw_circle(points[0], width * 1.3, color)
	draw_circle(points[SEGMENTS], width * 1.3, color)


# ---------------------------------------------------------------------------
# One end of the rope
# ---------------------------------------------------------------------------

class End:
	const FIXED := 0       # static / anchor: never moves because of the rope
	const RIGID := 1       # RigidBody2D: gets impulses
	const CHARACTER := 2   # CharacterBody2D (player): moved + velocity edited

	var node: Node2D
	var offset := Vector2.ZERO
	var body: PhysicsBody2D = null
	var kind := FIXED
	var inv_mass := 0.0
	var point := Vector2.ZERO   # world position of the attach point
	var moving := false         # true if this end is FIXED but currently moving (a platform)
	var _has_prev := false

	# Returns false if the node is missing or has been freed
	func setup(n: Node2D, off: Vector2) -> bool:
		if n == null or not is_instance_valid(n) or not n.is_inside_tree():
			return false
		node = n
		offset = off
		body = _find_body(n)
		kind = FIXED
		inv_mass = 0.0

		if body is RigidBody2D and not (body as RigidBody2D).freeze:
			kind = RIGID
			inv_mass = 1.0 / maxf((body as RigidBody2D).mass, 0.001)
		elif body is CharacterBody2D:
			kind = CHARACTER
			# A script can declare `var rope_mass` to say how heavy it is (default 1)
			var m = body.get("rope_mass")
			inv_mass = 1.0 / maxf(float(m) if m != null else 1.0, 0.001)

		var new_point := node.to_global(offset)
		moving = kind == FIXED and _has_prev and new_point.distance_to(point) > 0.01
		_has_prev = true
		point = new_point
		return true

	static func _find_body(n: Node) -> PhysicsBody2D:
		while n != null:
			if n is PhysicsBody2D:
				return n as PhysicsBody2D
			n = n.get_parent()
		return null

	func velocity() -> Vector2:
		if kind == RIGID:
			return (body as RigidBody2D).linear_velocity
		if kind == CHARACTER:
			return (body as CharacterBody2D).velocity
		return Vector2.ZERO

	# Change velocity by dv
	func push(dv: Vector2) -> void:
		if kind == RIGID:
			var rb := body as RigidBody2D
			rb.apply_central_impulse(dv * rb.mass)
		elif kind == CHARACTER:
			(body as CharacterBody2D).velocity += dv

	# Directly move the body (characters only), respecting collisions
	func shift(by: Vector2) -> void:
		if kind == CHARACTER:
			var cb := body as CharacterBody2D
			var hit := cb.move_and_collide(by)
			if hit:
				# Slide along the surface instead of stopping dead
				cb.move_and_collide(hit.get_remainder().slide(hit.get_normal()))
			point = node.to_global(offset)

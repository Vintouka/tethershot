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
## It is snapped by a moving fixed object (e.g. a platform on a track) that drags the ends too far apart, and also by
## any physics object (a track platform, a crate...) that pushes into the rope and stretches it by shoving a corner of
## it out of line. Players and crates pulling on an END of the rope can never break it.

signal snapped

## How far (px) a corner may sit from the straight path of the rope, with nothing blocking that path, before the rope lets go of it.
const UNWRAP_DISTANCE := 3.0
## How far (px) a tucked arrow tie point stays short of the surface it would otherwise be inside (see _tuck_anchor).
const TUCK_MARGIN := 2.0
## How fast (px/s) a tucked tie point slides back out once there is room. Going in is instant.
const UNTUCK_SPEED := 120.0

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
## Slack rope is simulated as a chain of pieces that hang, swing and settle. Off = always a straight line.
@export var sag := true
@export_range(1.0, 20.0, 0.5) var width := 3.0
@export var color := Color(0.64, 0.46, 0.27)

@export_group("Rope Physics")
## Length of each rope piece in the simulation (smaller = smoother but costs more).
@export_range(4.0, 40.0, 1.0, "suffix:px") var piece_length := 12.0
## Gravity on slack rope, as a multiple of the project's gravity.
@export_range(0.0, 3.0, 0.05) var rope_gravity := 1.0
## How quickly swinging dies out (1 = never stops, lower = settles faster).
@export_range(0.8, 1.0, 0.001) var damping := 0.985
## 1 = pieces refuse to stretch. Lower = stretchier and springier.
@export_range(0.1, 1.0, 0.05) var stretch_stiffness := 0.8
## How much rope that touches something grips it (0 = slides like ice, 1 = sticks).
@export_range(0.0, 1.0, 0.05) var ground_friction := 0.3
## More iterations = stiffer, more accurate rope (costs more).
@export_range(4, 30) var solver_iterations := 14

@export_group("Constraint")
## How hard a taut rope pulls a RigidBody2D back each frame (0.1 = soft, 1 = rigid).
@export_range(0.05, 1.0, 0.01) var stiffness := 0.3
## Fastest a taut rope may yank a RigidBody2D to take up stretch (px/s). Without a limit, a body held back by
## friction lets the stretch build up and is then launched all at once (a platform that sticks, then snaps forward
## and flings whatever stands on it).
@export_range(20.0, 2000.0, 10.0, "or_greater", "suffix:px/s") var max_correction_speed := 150.0

@export_group("Terrain")
## The rope bends around corners it touches (like a grappling hook) and slack rope rests
## on surfaces. Its length counts the whole path along the rope.
@export var wrap_terrain := true
## Physics layers the rope collides with. Defaults to all layers. Static terrain, crates
## (RigidBody2D) and moving platforms all count. Characters and one-way platforms are
## always ignored.
@export_flags_2d_physics var terrain_mask := 0xFFFFFFFF
## Terrain this close to a real end of the rope is ignored. This stops a rope from
## wrapping around the ground its own arrow is stuck in.
@export_range(0.0, 30.0, 0.5, "suffix:px") var end_skin := 8.0
## Safety limit on how many times one rope can bend.
@export_range(1, 32) var max_pivots := 8
## Draws the corners the rope is bent around (red) and its straight path (green).
@export var debug_draw := false

@export_group("Snapping")
@export var breakable := true
## Snaps if a MOVING fixed object (platform on a track, etc.) drags the ends further apart than this, or if a physics
## body (platform, crate...) pushes into the rope and stretches it by this much...
@export_range(1.0, 1000.0, 1.0, "or_greater", "suffix:px") var max_stretch := 48.0
## ...for at least this long (seconds). 0 = snaps instantly.
@export_range(0.0, 2.0, 0.01, "or_greater", "suffix:s") var snap_delay := 0.1
## When a rope snaps, the two cut halves hang from their ends, drop, and fade away over this long.
@export_range(0.1, 5.0, 0.05, "or_greater", "suffix:s") var remnant_fade_time := 1.0

var _end_a := End.new()
var _end_b := End.new()
var _length := 0.0
var _give := 0.0            # extra length lent while a tucked arrow tie point would otherwise stretch the rope
var _started := false
var _taut := false
var _was_pulling := false   # true if the rope pulled on something last frame (see _wake_rigid_ends)
var _stretch_time := 0.0
var _piv_pos := PackedVector2Array()    # world positions of the corners the rope is bent around (from A to B)
var _piv_sign := PackedFloat32Array()   # which way the rope bends at each corner (used to unwrap)
var _piv_holder := PackedInt64Array()   # object id of the moving body a corner sits on (0 = fixed in the world)
var _piv_local := PackedVector2Array()  # corner position in its holder's local space
var _visual := PackedVector2Array()     # the rope as drawn (world space), built in the physics step
var _dead := false
## True while this is only a visual rope trailing a flying arrow. It follows its ends and
## bends around terrain, its length simply tracks the distance, and it pulls on nothing.
## Call lock_in() when the arrow lands to turn it into a real rope with a fixed length.
var trailing := false

# Rope simulation (visual only): a chain of particles pinned to both ends and every corner
var _sim_pos := PackedVector2Array()
var _sim_prev := PackedVector2Array()
var _sim_safe := PackedVector2Array()     # last position known to be outside terrain
var _sim_rest := PackedFloat32Array()     # rest length of each link
var _sim_pins := PackedInt32Array()       # particle index of end A, each corner, end B
var _sim_pinned := PackedByteArray()
var _sim_corner_count := -1
var _sim_length := 0.0
var _exclude: Array[RID] = []


# How far a Track has carried `n` (or the thing `n` is part of) since it last jumped from one end of a teleport loop to the
# other. A rope adds this to the position of anything it is tied to, so a rope tied to a platform on a teleport loop does
# not follow the jump but carries on in the direction the platform was moving, as if the platform had gone on forever.
# Looks at `n` and every node above it, because the rope may be tied to something the platform carries (a stuck arrow, a
# Marker2D, an attached object). `previous` gives the value one physics step ago, which is what goes with a body's
# transform as the physics engine reports it (see _body_xform).
static func ghost_of(n: Node, previous := false) -> Vector2:
	var holder := ghost_holder(n)
	if holder == null:
		return Vector2.ZERO
	return holder.get_meta(&"track_ghost_prev" if previous else &"track_ghost")


# The node (`n` or the closest one above it) that a Track has put a ghost offset on, or null.
static func ghost_holder(n: Node) -> Node:
	while n != null:
		if n.has_meta(&"track_ghost"):
			return n
		n = n.get_parent()
	return null


# Creates a rope from code (used by rope arrows). Call from anywhere in the scene.
static func create(a: Node2D, b: Node2D, slack := 0.0, parent: Node = null) -> Rope:
	var rope := Rope.new()
	rope.node_a = a
	rope.node_b = b
	rope.auto_length_slack = slack
	var host: Node = parent if parent != null else a.get_tree().current_scene
	host.add_child(rope)
	return rope


# A visual-only rope for an arrow that is still flying (see `trailing` / lock_in)
static func create_trailing(a: Node2D, b: Node2D, parent: Node = null) -> Rope:
	var rope := Rope.new()
	rope.trailing = true
	rope.node_a = a
	rope.node_b = b
	var host: Node = parent if parent != null else a.get_tree().current_scene
	host.add_child(rope)
	return rope


func _ready() -> void:
	add_to_group(&"ropes")   # so the player can find the rope an arrow is tied to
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


# Wakes any RigidBody2D tied to this rope so gravity and contacts act on it again. Needed whenever the rope
# stops holding a body: a body held still by a rope goes to sleep, and a sleeping body stays exactly where it is.
func _wake_rigid_ends() -> void:
	for e in [_end_a, _end_b]:
		# (is_instance_valid BEFORE the cast: casting an already-freed body, e.g. a platform an explosion just
		# destroyed, is a script error that halts the game)
		if not is_instance_valid(e.body):
			continue
		var rb := e.body as RigidBody2D
		if rb != null and not rb.freeze:
			rb.sleeping = false


func _exit_tree() -> void:
	# However the rope goes away (snapped, picked up, tether released, level change), let go of what it held
	if _started and not trailing:
		_release_rigid_ends()


# Gives a rope-tied RigidBody2D its ability to sleep back (unless another rope still holds it) and wakes it
# so it settles under gravity.
func _release_rigid_ends() -> void:
	var tree := get_tree()
	for e in [_end_a, _end_b]:
		# (is_instance_valid BEFORE the cast: this runs from _exit_tree, and the body may already be freed, e.g. a
		# platform destroyed by an explosion. Casting a freed object is a script error that halts the game.)
		if not is_instance_valid(e.body):
			continue
		var rb := e.body as RigidBody2D
		if rb == null or not rb.has_meta(&"_rope_restore_sleep"):
			continue
		var held_elsewhere := false
		if tree != null:
			for other in tree.get_nodes_in_group(&"ropes"):
				var r := other as Rope
				if r == null or r == self or r._dead or r.is_queued_for_deletion() or not r._started:
					continue
				if r._end_a.body == rb or r._end_b.body == rb:
					held_elsewhere = true
					break
		if held_elsewhere:
			continue
		rb.remove_meta(&"_rope_restore_sleep")
		rb.can_sleep = true
		rb.sleeping = false


func set_length(new_length: float) -> void:
	_length = maxf(new_length, 0.0)


func is_taut() -> bool:
	return _taut


# Turns a trailing rope into a real one. Its length is fixed at the path it has mapped out
# (plus `slack`), and it keeps every corner it had bent around. Point node_b at wherever
# the arrow landed BEFORE calling this.
func lock_in(slack := 0.0) -> void:
	if not trailing:
		return
	if not (is_instance_valid(node_a) and is_instance_valid(node_b)
			and _end_a.setup(node_a, offset_a) and _end_b.setup(node_b, offset_b)):
		queue_free()
		return
	# The arrow has only just landed: tuck its tie point now, so the length is measured from where it will really be
	_tuck_anchor(node_a, 0.0)
	_tuck_anchor(node_b, 0.0)
	_end_a.setup(node_a, offset_a)
	_end_b.setup(node_b, offset_b)
	if wrap_terrain:
		_update_wraps(8)   # settle any corner at the landing spot
	_started = true
	# (+ how far either end is tucked, so the rope is still long enough when the tie point slides back out)
	_length = _path_length(_chain()) + slack + _tuck_distance(node_a) + _tuck_distance(node_b)
	_stretch_time = 0.0
	_sim_pos = PackedVector2Array()   # rebuild the rope's look from the mapped-out path
	trailing = false


# `split_point` (optional, world space): where the rope was cut. Without it the rope splits in the middle.
func snap(split_point = null) -> void:
	if _dead:
		return
	_dead = true
	_wake_rigid_ends()
	if not Engine.is_editor_hint():
		Sfx.play(&"rope_cut", _cut_sound_position(split_point))
		_spawn_remnants(split_point)
		_count_cut()
	snapped.emit()
	queue_free()


# Every rope that is really cut (an arrow, a torch, an explosion, a moving platform, a destroyed anchor...) comes through
# snap() exactly once (_dead guards it), so this is where the level's "ropes cut" stat is counted. A rope that is merely
# removed - a rope arrow erased for flying out of the level, the player's tether being replaced by the next rope
# arrow - is freed without snapping and so is not counted.
func _count_cut() -> void:
	if not is_inside_tree():
		return
	var level_stats := get_node_or_null("/root/LevelStats")
	if level_stats != null:
		level_stats.record_rope_cut()


# Where the cut is heard from: the cut point if there is one, else where the rope is tied (the Rope node itself sits at the origin)
func _cut_sound_position(split_point) -> Vector2:
	if split_point is Vector2:
		return split_point
	if is_instance_valid(node_a):
		return node_a.to_global(offset_a)
	return Vector2.INF   # no position known: plays at full volume


# Two cosmetic rope halves: each hangs from its end, the cut end drops, and they fade out
func _spawn_remnants(split_point) -> void:
	var host := get_parent()
	if host == null:
		return

	var pts := _visual
	if not _started or pts.size() < 2:
		if not is_instance_valid(node_a) or not is_instance_valid(node_b):
			return
		pts = PackedVector2Array([node_a.to_global(offset_a), node_b.to_global(offset_b)])

	# Find where along the drawn rope it splits
	var seg := 0
	var split := pts[0]
	if split_point is Vector2:
		var best := INF
		for i in pts.size() - 1:
			var cp := Geometry2D.get_closest_point_to_segment(split_point, pts[i], pts[i + 1])
			var d := cp.distance_squared_to(split_point)
			if d < best:
				best = d
				seg = i
				split = cp
	else:
		var half_len := _path_length(pts) * 0.5
		var walked := 0.0
		for i in pts.size() - 1:
			var l := pts[i].distance_to(pts[i + 1])
			if walked + l >= half_len or i == pts.size() - 2:
				seg = i
				split = pts[i].lerp(pts[i + 1], clampf((half_len - walked) / maxf(l, 0.0001), 0.0, 1.0))
				break
			walked += l

	# Each half is listed from its connected end to the cut end
	var half_a := PackedVector2Array()
	for i in seg + 1:
		half_a.append(pts[i])
	half_a.append(split)

	var half_b := PackedVector2Array()
	for i in range(pts.size() - 1, seg, -1):
		half_b.append(pts[i])
	half_b.append(split)

	_add_remnant(host, half_a, node_a if is_instance_valid(node_a) else null, offset_a, _end_a)
	_add_remnant(host, half_b, node_b if is_instance_valid(node_b) else null, offset_b, _end_b)


func _add_remnant(host: Node, poly: PackedVector2Array, follow: Node2D, follow_offset: Vector2, end: End) -> void:
	var count := maxi(2, roundi(_path_length(poly) / maxf(piece_length, 1.0)) + 1)
	var r := RopeRemnant.new()
	r.pos = _resample(poly, count)
	r.prev = r.pos.duplicate()
	r.rest = _path_length(r.pos) / float(count - 1)
	r.follow = follow if is_instance_valid(follow) else null
	r.follow_offset = follow_offset
	r.ghost_base = end._ghost_base if end._ghost_holder != null else Rope.ghost_of(follow)
	r.line_color = color
	r.line_width = width
	r.fade_time = remnant_fade_time
	r.gravity_scale = rope_gravity
	r.damping = damping
	r.iterations = solver_iterations
	r.z_index = z_index
	r.z_as_relative = z_as_relative
	host.add_child(r)


# ---------------------------------------------------------------------------
# Solver
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_solve(delta)
	if not _dead and _started:
		_update_visual(delta)


func _solve(delta: float) -> void:
	# Before reading the ends: move an arrow's tie point out of any terrain it is buried in
	if is_instance_valid(node_a):
		_tuck_anchor(node_a, delta)
	if is_instance_valid(node_b):
		_tuck_anchor(node_b, delta)

	# (is_instance_valid first: passing an already-freed node to setup() would be a script error)
	var ok := is_instance_valid(node_a) and _end_a.setup(node_a, offset_a)
	ok = is_instance_valid(node_b) and _end_b.setup(node_b, offset_b) and ok
	if not ok:
		if trailing:
			queue_free()   # the arrow it was following is gone: just drop the visual rope
			return
		if _started:
			snap()  # one of the ends was destroyed
		else:
			push_warning("Rope '%s' has an empty or invalid end, so it is disabled." % name)
			set_physics_process(false)
		return

	var a := _end_a
	var b := _end_b

	# Bend the rope around / unbend it from terrain corners (extra passes on the first frame
	# so ropes placed in the editor around obstacles settle straight away)
	if wrap_terrain:
		_update_wraps(2 if _started else 8)

	var chain := _chain()
	var total := _path_length(chain)

	if trailing:
		# Paying out behind a flying arrow: the rope is exactly as long as the path it
		# has mapped out, so it never goes taut, never pulls and can't snap.
		_started = true
		_length = total
		_taut = true
		_stretch_time = 0.0
		return

	if not _started:
		_started = true
		_length = length if length > 0.0 else total + auto_length_slack

	_give = _tuck_give(a, chain[1]) + _tuck_give(b, chain[chain.size() - 2])
	var excess := total - _length - _give
	_taut = excess >= -0.5

	if excess <= 0.0:
		_stretch_time = 0.0
		if _was_pulling:
			# The rope was holding something up and has just gone slack (the thing pushing it moved away).
			# A body the rope was holding still can fall asleep in mid-air, and a sleeping body ignores
			# gravity, so without this it would stay hanging there (e.g. one end of a platform floating).
			_was_pulling = false
			_wake_rigid_ends()
		return
	_was_pulling = true

	for e in [a, b]:
		if e.body != null and e.body.has_method("notify_rope_taut"):
			e.body.notify_rope_taut()

	var inv_sum := a.inv_mass + b.inv_mass

	# Each end is pulled toward the next point along the rope (a corner, or the other end)
	var n_a := _dir(chain[0], chain[1])
	var n_b := _dir(chain[chain.size() - 1], chain[chain.size() - 2])

	if inv_sum > 0.0:
		# 1) Position: characters are pulled back right away (sliding along walls/floors).
		#    Each end takes a share of the correction based on how light it is.
		a.shift(n_a * excess * (a.inv_mass / inv_sum))
		b.shift(n_b * excess * (b.inv_mass / inv_sum))

	# Stretch the rope is STILL under after being given every chance to pull things back
	chain = _chain()
	var remaining := maxf(_path_length(chain) - _length - _give, 0.0)

	# --- Snapping: a moving fixed object (platform on a track, etc.) dragging an end, or a physics body (platform,
	#     crate...) pushing into the rope and shoving a corner of it out of line, can break the rope. Players and
	#     crates pulling on an END can never snap it, no matter how hard they pull.
	var driven_by_mover: bool = a.moving or b.moving or _corner_held_by_body()
	if breakable and driven_by_mover and remaining > max_stretch:
		_stretch_time += delta
		if _stretch_time >= snap_delay:
			snap()
			return
	else:
		_stretch_time = 0.0

	if inv_sum <= 0.0:
		return  # both ends fixed: nothing can move, it just stays stretched

	# 2) Velocity: cancel any movement that would make the rope longer.
	#    RigidBody2D ends also get a little extra pull to fix leftover stretch. The pull acts at
	#    the attach point, so a body tied off-centre (an arrow stuck in a corner) is turned by it
	#    and ends up hanging from that point.
	n_a = _dir(chain[0], chain[1])
	n_b = _dir(chain[chain.size() - 1], chain[chain.size() - 2])
	var bias := 0.0
	if a.kind == End.RIGID or b.kind == End.RIGID:
		bias = minf(remaining * stiffness / delta, max_correction_speed)
	var rate := -(a.point_velocity().dot(n_a) + b.point_velocity().dot(n_b))   # how fast the rope is lengthening
	var resp := a.response(n_a) + b.response(n_b)
	var impulse := maxf((rate + bias) / maxf(resp, 0.0001), 0.0)               # only ever pulls the ends in
	a.pull(n_a, impulse)
	b.pull(n_b, impulse)


# ---------------------------------------------------------------------------
# Arrow tie points
# ---------------------------------------------------------------------------

# A rope ties to the middle of an arrow's shaft. When the thing a stuck arrow is in gets pressed against a wall or floor,
# that middle ends up inside the terrain and the rope glitches. So the tie point slides along the shaft toward the tip
# (into the object the arrow is stuck in) until it is in the open, and slides back out when there is room again.
# `delta` <= 0 moves it straight to where it belongs.
func _tuck_anchor(node: Node2D, delta: float) -> void:
	var arrow := node.get_parent() as Arrow
	if arrow == null or node != arrow.rope_anchor or arrow.is_physics_processing():
		return   # not an arrow, or it is still flying
	var home := arrow.to_global(arrow.anchor_home)
	var tip := arrow.global_position
	var full := tip.distance_to(home)
	if full < 0.01:
		return
	var dir := (home - tip) / full   # from the tip toward the tail

	var host := End._find_body(arrow)
	_exclude.clear()
	var start := tip
	if host != null:
		_exclude.append(host.get_rid())   # the object the arrow is in never counts
	else:
		# Stuck straight into the level (tiles): the tip is inside it, so look from just outside the surface
		start = tip + dir * minf(arrow.stick_depth + 0.5, full)

	var reach := full
	if host != null and _point_in_terrain(tip):
		reach = 0.0   # pressed in so far that even the tip is buried
	else:
		var hit := _cast_ray(start, home + dir * TUCK_MARGIN)
		if not hit.is_empty():
			reach = clampf(tip.distance_to(hit.position) - TUCK_MARGIN, 0.0, full)

	var current := arrow.rope_anchor.position.length() / maxf(arrow.anchor_home.length(), 0.001) * full
	if delta > 0.0 and reach > current:
		reach = move_toward(current, reach, UNTUCK_SPEED * delta)
	arrow.rope_anchor.position = arrow.anchor_home * (reach / full)


# How far (px) an arrow's tie point is currently tucked from the middle of its shaft (0 for anything else)
func _tuck_distance(node: Node2D) -> float:
	var arrow := node.get_parent() as Arrow
	if arrow == null or node != arrow.rope_anchor:
		return 0.0
	return node.position.distance_to(arrow.anchor_home)


# Extra length to lend an end: how much longer the rope's path is because the tie point is tucked. When tucking makes the
# path shorter this is 0 and the rope is simply a little slack.
func _tuck_give(end: End, next: Vector2) -> float:
	var arrow := end.node.get_parent() as Arrow
	if arrow == null or end.node != arrow.rope_anchor or _tuck_distance(end.node) < 0.01:
		return 0.0
	var home := arrow.to_global(arrow.anchor_home) + (end.point - end.node.to_global(end.offset))
	return maxf(end.point.distance_to(next) - home.distance_to(next), 0.0)


func _chain() -> PackedVector2Array:
	var c := PackedVector2Array()
	c.append(_end_a.point)
	c.append_array(_piv_pos)
	c.append(_end_b.point)
	return c


# True while the rope is bent around a corner that sits on a physics body (a platform on a track, a crate...). Such a
# body stretches the rope by pushing that corner out of line, which the ends can't do anything about, so like a moving
# end it is allowed to snap the rope.
func _corner_held_by_body() -> bool:
	for id in _piv_holder:
		if id != 0:
			return true
	return false


static func _path_length(c: PackedVector2Array) -> float:
	var t := 0.0
	for i in c.size() - 1:
		t += c[i].distance_to(c[i + 1])
	return t


static func _dir(from: Vector2, to: Vector2) -> Vector2:
	var d := to - from
	var l := d.length()
	return d / l if l > 0.001 else Vector2.DOWN


# ---------------------------------------------------------------------------
# Terrain wrapping
# ---------------------------------------------------------------------------

func _update_wraps(add_budget: int) -> void:
	_exclude.clear()
	for e in [_end_a, _end_b]:
		if e.body != null:
			_exclude.append(e.body.get_rid())

	# 0) Corners that sit on moving bodies (crates, platforms) follow them
	var j := _piv_pos.size() - 1
	while j >= 0:
		if _piv_holder[j] != 0:
			var holder := instance_from_id(_piv_holder[j]) as Node2D
			if holder == null or not holder.is_inside_tree():
				_remove_pivot(j)
			else:
				# Use the body's transform as the physics engine has it (a kinematic body that
				# something moves by code only gets its collision shape moved during the physics
				# step, so it trails its node by a frame). Rays are tested against that shape.
				# (+ the holder's ghost as of that same step, so a corner on a platform that jumped round a teleport loop
				# carries on with the rope instead of jumping with the platform)
				_piv_pos[j] = _body_xform(holder) * _piv_local[j] + Rope.ghost_of(holder, true)
		j -= 1

	# 1) Unwrap: a corner is dropped once the rope can run straight past it again
	var i := _piv_pos.size() - 1
	while i >= 0:
		var c := _chain()
		var prev := c[i]
		var p := c[i + 1]
		var next := c[i + 2]
		var bend := signf((p - prev).cross(next - p))
		var skin_prev := _skin_at(i, c.size())
		var skin_next := _skin_at(i + 2, c.size())
		if bend != _piv_sign[i]:
			if _segment_hit(prev, next, skin_prev, skin_next).is_empty():
				_remove_pivot(i)
		elif Geometry2D.get_closest_point_to_segment(p, prev, next).distance_to(p) > UNWRAP_DISTANCE \
				and not _corner_is_hooked(p, prev, next):
			# The corner is still on the same side, but well away from the straight path and nothing is in the way of
			# that path any more. The corner is only let go if it is not hooked on anything either (see
			# _corner_is_hooked): a rope draped over a thin beam or pulley with both ends hanging below it also has a
			# clear straight path, but it still has terrain between the corner and that path and must stay wrapped.
			# What is left is a corner left behind by something that has since moved away (a platform that pushed the
			# rope down onto a ledge, say). Without this the rope stays hooked on it forever.
			if _segment_hit(prev, next, skin_prev, skin_next).is_empty():
				_remove_pivot(i)
		i -= 1

	# 2) Wrap: if something gets between an end and its neighbouring point, bend around it
	for k in add_budget:
		if _piv_pos.size() >= max_pivots:
			return
		var c := _chain()
		var hit := _segment_hit(c[0], c[1], _skin_at(0, c.size()), _skin_at(1, c.size()))
		if hit.is_empty():
			break
		var p := _make_pivot(hit, c[0], c[1])
		if p.distance_to(c[0]) < 2.0 or p.distance_to(c[1]) < 2.0:
			break   # that's just the terrain the end is stuck in, not a real corner
		_add_pivot(true, p, signf((p - c[0]).cross(c[1] - p)), _holder_for(hit))

	for k in add_budget:
		if _piv_pos.size() >= max_pivots:
			return
		var c := _chain()
		var last := c.size() - 1
		var hit := _segment_hit(c[last - 1], c[last], _skin_at(last - 1, c.size()), _skin_at(last, c.size()))
		if hit.is_empty():
			break
		var p := _make_pivot(hit, c[last - 1], c[last])
		if p.distance_to(c[last]) < 2.0 or p.distance_to(c[last - 1]) < 2.0:
			break
		_add_pivot(false, p, signf((p - c[last - 1]).cross(c[last] - p)), _holder_for(hit))


func _add_pivot(at_front: bool, world: Vector2, bend: float, holder: Node2D) -> void:
	var id := holder.get_instance_id() if holder != null else 0
	var local: Vector2 = _body_xform(holder).affine_inverse() * (world - Rope.ghost_of(holder, true)) if holder != null else world
	if at_front:
		_piv_pos.insert(0, world)
		_piv_sign.insert(0, bend)
		_piv_holder.insert(0, id)
		_piv_local.insert(0, local)
	else:
		_piv_pos.append(world)
		_piv_sign.append(bend)
		_piv_holder.append(id)
		_piv_local.append(local)


func _remove_pivot(i: int) -> void:
	_piv_pos.remove_at(i)
	_piv_sign.remove_at(i)
	_piv_holder.remove_at(i)
	_piv_local.remove_at(i)


# The transform of a body as the physics engine currently has it. For a kinematic body that
# is moved by code (a platform on a track) this is where its collision shape really is right
# now, which trails the node's own transform by one frame. All corner maths uses this, so
# corners always agree with what the rope's rays hit.
func _body_xform(n: Node2D) -> Transform2D:
	if n is PhysicsBody2D:
		var state = PhysicsServer2D.body_get_state((n as PhysicsBody2D).get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM)
		if state is Transform2D:
			return state
	return n.global_transform


# True if a straight rope from `from` to `to` isn't blocked by `collider` itself
func _clear_of(from: Vector2, to: Vector2, collider: Object) -> bool:
	var h := _cast_ray(from, to)
	return h.is_empty() or h.collider != collider


# True if the corner `p` is still hooked on something: there is terrain between the corner and the straight path
# between its neighbours. A rope draped over a thin beam, pulley or ledge with both ends hanging below it has a
# straight end-to-end path that passes UNDER the obstacle without touching it, yet the rope can't take that path
# without going through the obstacle, so the corner has to stay. A corner that was only left behind (the thing that
# pushed the rope onto a ledge has gone) has open space between it and the straight path, so it is let go.
func _corner_is_hooked(p: Vector2, prev: Vector2, next: Vector2) -> bool:
	var target := Geometry2D.get_closest_point_to_segment(p, prev, next)
	return not _cast_ray(p, target).is_empty()


# Corners on crates and platforms must move with them
func _holder_for(hit: Dictionary) -> Node2D:
	var col = hit.collider
	if col is PhysicsBody2D and not (col is StaticBody2D):
		return col as Node2D
	return null


# Real ends of the rope ignore terrain right next to them; corners don't
func _skin_at(idx: int, count: int) -> float:
	return end_skin if idx == 0 or idx == count - 1 else 0.0


# First thing hit along a segment (shortened by the skins at each end), or {}
func _segment_hit(from: Vector2, to: Vector2, skin_from: float, skin_to: float) -> Dictionary:
	var d := to - from
	var l := d.length()
	if l <= skin_from + skin_to + 0.5:
		return {}
	d /= l
	return _cast_ray(from + d * skin_from, to - d * skin_to)


func _cast_ray(origin: Vector2, target: Vector2) -> Dictionary:
	var d := target - origin
	var l := d.length()
	if l < 0.01:
		return {}
	d /= l
	var space := get_world_2d().direct_space_state

	for i in 8:
		var query := PhysicsRayQueryParameters2D.create(origin, target, terrain_mask)
		query.exclude = _exclude
		query.hit_from_inside = false
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return {}
		if not _ignored_by_rope(hit):
			return hit
		# Step past things the rope doesn't collide with and keep looking
		origin = hit.position + d * 1.0
		if (target - origin).dot(d) <= 0.0:
			return {}
	return {}


# Characters and one-way platforms never touch the rope
func _ignored_by_rope(hit: Dictionary) -> bool:
	if hit.collider is CharacterBody2D:
		return true
	return _is_one_way(hit)


func _is_one_way(hit: Dictionary) -> bool:
	var target = hit.collider
	if target is StaticBody2D and target.get_parent() is TileMapLayer:
		target = target.get_parent()

	if target is TileMapLayer:
		var layer := target as TileMapLayer
		if layer.tile_set == null:
			return false
		var cell := layer.local_to_map(layer.to_local(hit.position - hit.normal * 0.1))
		var tile_data := layer.get_cell_tile_data(cell)
		if tile_data == null:
			return false
		for i in layer.tile_set.get_physics_layers_count():
			for k in tile_data.get_collision_polygons_count(i):
				if tile_data.is_collision_polygon_one_way(i, k):
					return true
		return false

	if target is CollisionObject2D:
		var owner_id: int = target.shape_find_owner(hit.shape)
		if owner_id != -1:
			var shape_node = target.shape_owner_get_owner(owner_id)
			return shape_node is CollisionShape2D and shape_node.one_way_collision
	return false


# Where to hang the rope when `from -> to` is blocked by `hit`: the real corner the rope
# would be pulled tight around (not just the spot it happened to touch)
func _make_pivot(hit: Dictionary, from: Vector2, to: Vector2) -> Vector2:
	var pos: Vector2 = hit.position
	var nrm: Vector2 = hit.normal
	var target = hit.collider
	if target is StaticBody2D and target.get_parent() is TileMapLayer:
		target = target.get_parent()

	if target is TileMapLayer and (target as TileMapLayer).tile_set != null:
		var p := _tile_pivot(target as TileMapLayer, hit, from, to)
		if p != Vector2.INF:
			return p
	else:
		var corners := _shape_corners(hit)
		if corners.size() > 0:
			var centroid := Vector2.ZERO
			for v in corners:
				centroid += v
			centroid /= corners.size()
			var best := Vector2.INF
			var best_len := INF
			# First only corners the rope can actually reach in a straight line (a corner on the
			# far side of the body would mean a rope running straight through it). Only if there
			# is none, fall back to any corner.
			for reachable_only in [true, false]:
				for v in corners:
					var candidate: Vector2 = v + (v - centroid).normalized() * 1.0
					if candidate.distance_to(from) < 2.0 or candidate.distance_to(to) < 2.0:
						continue   # already bent around this corner
					if reachable_only and not _clear_of(from, candidate, hit.collider):
						continue
					var path := from.distance_to(candidate) + candidate.distance_to(to)
					if path < best_len and not _point_in_terrain(candidate):
						best_len = path
						best = candidate
				if best != Vector2.INF:
					break
			if best != Vector2.INF:
				return best

	return pos + nrm * 1.0


# Walk along the wall face that was hit, in both directions, to where it ends in a corner.
# Of those corners, pick the one that gives the shorter rope path.
func _tile_pivot(layer: TileMapLayer, hit: Dictionary, from: Vector2, to: Vector2) -> Vector2:
	var pos: Vector2 = hit.position
	var nrm_local := layer.global_transform.basis_xform_inv(hit.normal)
	var cell := layer.local_to_map(layer.to_local(pos - (hit.normal as Vector2) * 0.1))

	var outward := Vector2i.ZERO
	var along := Vector2i.ZERO
	if absf(nrm_local.x) > absf(nrm_local.y):
		outward = Vector2i(int(signf(nrm_local.x)), 0)
		along = Vector2i(0, 1)
	else:
		outward = Vector2i(0, int(signf(nrm_local.y)))
		along = Vector2i(1, 0)

	var half := Vector2(layer.tile_set.tile_size) * 0.5
	var best := Vector2.INF
	var best_len := INF

	for dir in [-1, 1]:
		var c := cell
		var found := false
		for step in 64:
			var nxt: Vector2i = c + along * dir
			if not _solid_cell(layer, nxt):
				found = true    # the face ends here in a convex corner
				break
			if _solid_cell(layer, nxt + outward):
				break           # the wall turns into another wall: nothing to wrap
			c = nxt
		if not found or _solid_cell(layer, c + outward):
			continue

		var corner_dir := Vector2(along.x * dir + outward.x, along.y * dir + outward.y)
		var corner_local := layer.map_to_local(c) + Vector2(corner_dir.x * half.x, corner_dir.y * half.y)
		var candidate := layer.to_global(corner_local + corner_dir.normalized() * 1.0)
		# A corner the rope already sits on (or ends at) can't be the next bend, even though
		# it looks like the shortest path: skip it so the rope moves on to the corner after it
		if candidate.distance_to(from) < 2.0 or candidate.distance_to(to) < 2.0:
			continue
		var path := from.distance_to(candidate) + candidate.distance_to(to)
		if path < best_len and not _point_in_terrain(candidate):
			best_len = path
			best = candidate
	return best


func _solid_cell(layer: TileMapLayer, c: Vector2i) -> bool:
	var tile_data := layer.get_cell_tile_data(c)
	if tile_data == null:
		return false
	for i in layer.tile_set.get_physics_layers_count():
		for k in tile_data.get_collision_polygons_count(i):
			if not tile_data.is_collision_polygon_one_way(i, k):
				return true   # one-way platforms don't count as solid
	return false


# World-space corners of the collision shape that was hit (crates, platforms, polygons)
func _shape_corners(hit: Dictionary) -> PackedVector2Array:
	var world := PackedVector2Array()
	var col = hit.collider
	if not (col is CollisionObject2D):
		return world
	var owner_id: int = col.shape_find_owner(hit.shape)
	if owner_id == -1:
		return world
	var node = col.shape_owner_get_owner(owner_id)

	var local := PackedVector2Array()
	var xf := Transform2D.IDENTITY
	if node is CollisionPolygon2D:
		local = (node as CollisionPolygon2D).polygon
		xf = (node as CollisionPolygon2D).global_transform
	elif node is CollisionShape2D and (node as CollisionShape2D).shape != null:
		xf = (node as CollisionShape2D).global_transform
		var shape: Shape2D = (node as CollisionShape2D).shape
		if shape is RectangleShape2D:
			var h := (shape as RectangleShape2D).size * 0.5
			local = PackedVector2Array([Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)])
		elif shape is ConvexPolygonShape2D:
			local = (shape as ConvexPolygonShape2D).points
		elif shape is ConcavePolygonShape2D:
			local = (shape as ConcavePolygonShape2D).segments

	for v in local:
		world.append(xf * v)

	# Express the corners where the physics engine has the body (see _body_xform)
	if col is Node2D:
		var adjust := _body_xform(col as Node2D) * (col as Node2D).global_transform.affine_inverse()
		for k in world.size():
			world[k] = adjust * world[k]
	return world


func _point_in_terrain(p: Vector2) -> bool:
	var query := PhysicsPointQueryParameters2D.new()
	query.position = p
	query.collision_mask = terrain_mask
	query.exclude = _exclude
	for result in get_world_2d().direct_space_state.intersect_point(query, 8):
		if result.collider is CharacterBody2D:
			continue
		# One-way platforms don't exist as far as the rope is concerned
		var as_hit := {"collider": result.collider, "shape": result.shape, "position": p, "normal": Vector2.ZERO}
		if _is_one_way(as_hit):
			continue
		return true
	return false


# ---------------------------------------------------------------------------
# Drawing (also runs in the editor so you can see the rope while designing)
# ---------------------------------------------------------------------------

func _draw() -> void:
	if not is_instance_valid(node_a) or not is_instance_valid(node_b):
		return
	if not node_a.is_inside_tree() or not node_b.is_inside_tree():
		return

	var world := PackedVector2Array()
	if _started and not Engine.is_editor_hint() and _visual.size() >= 2:
		world = _visual    # built during the physics step, so it can rest on terrain
	else:
		var chain := PackedVector2Array([node_a.to_global(offset_a), node_b.to_global(offset_b)])
		var rope_len := chain[0].distance_to(chain[1]) + auto_length_slack
		if length > 0.0:
			rope_len = length
		world = _build_points(chain, rope_len)

	var points := PackedVector2Array()
	for p in world:
		points.append(to_local(p))

	draw_polyline(points, color, width, true)
	draw_circle(points[0], width * 1.3, color)
	draw_circle(points[points.size() - 1], width * 1.3, color)

	if debug_draw and _started:
		var path := _chain()
		for i in path.size() - 1:
			draw_line(to_local(path[i]), to_local(path[i + 1]), Color(0.2, 1.0, 0.3, 0.8), 1.0)
		for p in _piv_pos:
			draw_circle(to_local(p), 4.0, Color(1.0, 0.2, 0.2))


# A starting / editor shape for the rope: straight when taut, hanging when slack.
# `chain` = end A, any corners, end B.
func _build_points(chain: PackedVector2Array, rope_len: float) -> PackedVector2Array:
	var total := _path_length(chain)
	var slack := rope_len - total
	if not (sag and not _taut and slack > 0.5):
		return chain

	# Share the slack out between the pieces of rope, in proportion to their length
	var points := PackedVector2Array()
	for i in chain.size() - 1:
		var seg := chain[i].distance_to(chain[i + 1])
		var part := _hanging_points(chain[i], chain[i + 1], seg + slack * seg / maxf(total, 0.001))
		for k in part.size():
			if i > 0 and k == 0:
				continue
			points.append(part[k])

	return points


# ---------------------------------------------------------------------------
# Rope simulation (what you see). Gameplay uses the corner chain above; this just
# makes the rope look and move like a real one.
# ---------------------------------------------------------------------------

func _update_visual(delta: float) -> void:
	var chain := _chain()
	if trailing:
		_visual = chain
		return
	if not sag or _length <= 0.01:
		_visual = chain
		return

	var total := _path_length(chain)
	var rope_len := _length + _give
	if _sim_pos.size() < 2 or _piv_pos.size() != _sim_corner_count or absf(rope_len - _sim_length) > 1.0:
		_rebuild_sim(chain, total)

	# How tight the rope is: 1 = straight (follows the rope path exactly), 0 = fully simulated.
	# Blending between the two avoids a pop when the rope goes taut.
	var slack := rope_len - total
	var tight := 1.0
	if slack > 0.0:
		tight = 1.0 - clampf(slack / maxf(rope_len * 0.05, 6.0), 0.0, 1.0)
		tight = tight * tight * (3.0 - 2.0 * tight)

	if tight < 1.0:
		_sim_step(delta, chain)
	else:
		_sim_pin_to(chain)   # a taut rope isn't simulated, but its ends and corners must still follow
	if tight > 0.0:
		_sim_blend_shape(chain, tight, total)

	_visual = _sim_pos.duplicate()


func _sim_step(delta: float, chain: PackedVector2Array) -> void:
	var n := _sim_pos.size()
	var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")
	var accel := Vector2.DOWN * gravity * rope_gravity * delta * delta
	var damp := pow(damping, delta * 60.0)

	# Verlet integration: each piece keeps its momentum, then gravity pulls it down
	for i in n:
		if _sim_pinned[i] == 1:
			continue
		var cur := _sim_pos[i]
		var vel := (cur - _sim_prev[i]) * damp
		_sim_prev[i] = cur
		_sim_pos[i] = cur + vel + accel

	_sim_pin_to(chain)

	# Keep neighbouring pieces at their rest distance (resists stretching strongly,
	# squashing only weakly so slack rope can bunch up and curl)
	for it in solver_iterations:
		for i in n - 1:
			var d := _sim_pos[i + 1] - _sim_pos[i]
			var dist := d.length()
			if dist < 0.0001:
				continue
			var diff := dist - _sim_rest[i]
			var stiff := stretch_stiffness if diff > 0.0 else stretch_stiffness * 0.3
			var corr := d / dist * diff * stiff
			var wa := 0.0 if _sim_pinned[i] == 1 else 1.0
			var wb := 0.0 if _sim_pinned[i + 1] == 1 else 1.0
			var wsum := wa + wb
			if wsum == 0.0:
				continue
			_sim_pos[i] += corr * (wa / wsum)
			_sim_pos[i + 1] -= corr * (wb / wsum)
		_sim_pin_to(chain)

	if wrap_terrain:
		_sim_collide()


func _sim_pin_to(chain: PackedVector2Array) -> void:
	for k in chain.size():
		var idx := _sim_pins[k]
		_sim_pos[idx] = chain[k]
		_sim_prev[idx] = chain[k]


# Nearly-taut rope: the simulated chain is a bit stretchy, so pull every piece toward the shape
# a real, non-stretching rope of this length would hang in (a catenary, which is a straight
# line when there's no slack). Blending toward this avoids a pop when the rope goes taut.
#
# Two things keep this from fighting the simulation (that fight is what made a rope hanging
# just above the ground bounce up and down like a wave):
#  - Pieces whose target spot is inside terrain are left alone, so the part of the rope that
#    should rest on the ground can rest there instead of being lifted off it every frame.
#  - Pieces above their target are not pulled down; they fall there under gravity. The blend
#    only holds pieces up once they have dropped to (or below) the hanging shape.
#  - The blend also scales the piece's velocity down. Otherwise gravity keeps building up
#    speed that the blend then yanks back, which makes the rope oscillate.
func _sim_blend_shape(chain: PackedVector2Array, tight: float, total: float) -> void:
	var slack := maxf(_length + _give - total, 0.0)
	for s in chain.size() - 1:
		var p0 := _sim_pins[s]
		var p1 := _sim_pins[s + 1]
		var count := p1 - p0 + 1
		var seg := chain[s].distance_to(chain[s + 1])

		# Where each piece of this section would be on a real hanging rope
		var shape := PackedVector2Array()
		if slack > 0.05 and seg > 0.001:
			var hang_len := seg + slack * seg / maxf(total, 0.001)
			shape = _resample(_hanging_points(chain[s], chain[s + 1], hang_len), count)

		for p in range(p0 + 1, p1):   # the ends of a section are pinned already
			var goal: Vector2
			if shape.size() == count:
				goal = shape[p - p0]
			else:
				goal = chain[s].lerp(chain[s + 1], float(p - p0) / float(maxi(count - 1, 1)))

			var old := _sim_pos[p]

			# These two rules only apply while the simulation is stepping (tight < 1). A fully
			# taut rope isn't simulated, so every piece has to be placed by the blend.
			if tight < 1.0:
				# Rope resting on terrain stays on it (rest height is ~1.5px, see _sim_collide)
				if wrap_terrain and _point_in_terrain(goal + Vector2.DOWN * 1.5):
					continue
				# A piece still above where the rope would hang is just falling toward it: let
				# gravity do that (otherwise a rope that goes slack would jump to its sag).
				# It still follows the target sideways.
				if old.y < goal.y - 0.5:
					var side := lerpf(old.x, goal.x, tight)
					_sim_prev[p].x += side - old.x
					_sim_pos[p].x = side
					continue

			var vel := old - _sim_prev[p]
			var moved := old.lerp(goal, tight)
			_sim_pos[p] = moved
			_sim_prev[p] = moved - vel * (1.0 - tight)
			_sim_safe[p] = moved


# Rope pieces can't pass through terrain: they stop on it, slide along it, and rub against it
func _sim_collide() -> void:
	for i in _sim_pos.size():
		if _sim_pinned[i] == 1:
			_sim_safe[i] = _sim_pos[i]
			continue
		var from := _sim_safe[i]
		var to := _sim_pos[i]
		var hit := _cast_ray(from, to)
		if not hit.is_empty():
			var nrm: Vector2 = hit.normal
			var vel := to - _sim_prev[i]
			var into := vel.dot(nrm)
			if into < 0.0:
				vel -= nrm * into
			vel *= 1.0 - ground_friction
			var p: Vector2 = hit.position + nrm * 1.5
			_sim_pos[i] = p
			_sim_prev[i] = p - vel
		elif _point_in_terrain(to):
			# Squeezed into something (e.g. a crate landed on it): move out, or back
			var out := _lift_out(to)
			if _point_in_terrain(out):
				out = from
			_sim_pos[i] = out
			_sim_prev[i] = out
		_sim_safe[i] = _sim_pos[i]


# The shortest way out of whatever the point is inside. A moving platform can land on a rope
# piece from any side, so this tries all four directions and picks the nearest surface (with
# a slight preference for "up", so rope under a crate or in the ground still ends up on top).
# Only the body the point is actually inside counts: casting from far above would otherwise
# run into a ceiling and throw the piece through it.
func _lift_out(p: Vector2) -> Vector2:
	const REACH := 96.0
	var holders: Array = []
	var pq := PhysicsPointQueryParameters2D.new()
	pq.position = p
	pq.collision_mask = terrain_mask
	pq.exclude = _exclude
	for result in get_world_2d().direct_space_state.intersect_point(pq, 8):
		if not (result.collider is CharacterBody2D):
			holders.append(result.rid)

	var best := Vector2.INF
	var best_score := INF
	var dirs: Array[Vector2] = [Vector2.UP, Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]
	for dir: Vector2 in dirs:
		var hit: Dictionary = _cast_ray(p + dir * REACH, p)
		if hit.is_empty() or not holders.has(hit.rid):
			continue
		var hit_pos: Vector2 = hit.position
		var hit_nrm: Vector2 = hit.normal
		var exit_pt: Vector2 = hit_pos + hit_nrm * 1.5
		var score: float = hit_pos.distance_to(p)
		if dir == Vector2.UP:
			score *= 0.75
		if score < best_score and not _point_in_terrain(exit_pt):
			best_score = score
			best = exit_pt
	return best if best != Vector2.INF else p


func _rebuild_sim(chain: PackedVector2Array, total: float) -> void:
	_sim_corner_count = _piv_pos.size()
	var full_length := _length + _give
	_sim_length = full_length

	# Start from the old rope's shape if there was one, otherwise a natural hanging curve
	var source := _sim_pos if _sim_pos.size() >= 2 else _build_points(chain, full_length)
	source = source.duplicate()

	var spacing := maxf(piece_length, full_length / 100.0)
	var length_scale := full_length / maxf(total, 0.001)

	_sim_pins = PackedInt32Array([0])
	var rest_lengths := PackedFloat32Array()
	for s in chain.size() - 1:
		var rope_len := chain[s].distance_to(chain[s + 1]) * length_scale
		var links := maxi(1, roundi(rope_len / spacing))
		for l in links:
			rest_lengths.append(rope_len / links)
		_sim_pins.append(_sim_pins[s] + links)
	_sim_rest = rest_lengths

	var count := _sim_pins[_sim_pins.size() - 1] + 1
	_sim_pos = _resample(source, count)
	_sim_prev = _sim_pos.duplicate()
	_sim_safe = _sim_pos.duplicate()
	_sim_pinned = PackedByteArray()
	_sim_pinned.resize(count)
	for idx in _sim_pins:
		_sim_pinned[idx] = 1
	_sim_pin_to(chain)

	# Make sure nothing starts inside terrain
	if wrap_terrain:
		for i in count:
			if _sim_pinned[i] == 0 and _point_in_terrain(_sim_pos[i]):
				_sim_pos[i] = _lift_out(_sim_pos[i])

	_sim_prev = _sim_pos.duplicate()
	_sim_safe = _sim_pos.duplicate()


# Re-space a polyline into `count` points evenly along its length
static func _resample(poly: PackedVector2Array, count: int) -> PackedVector2Array:
	var cum := PackedFloat32Array([0.0])
	for i in poly.size() - 1:
		cum.append(cum[i] + poly[i].distance_to(poly[i + 1]))
	var total_len := cum[cum.size() - 1]

	var out := PackedVector2Array()
	var j := 0
	for k in count:
		var target := total_len * float(k) / float(maxi(count - 1, 1))
		while j < poly.size() - 2 and cum[j + 1] < target:
			j += 1
		var seg := cum[j + 1] - cum[j]
		var t := 0.0 if seg < 0.0001 else (target - cum[j]) / seg
		out.append(poly[j].lerp(poly[j + 1], clampf(t, 0.0, 1.0)))
	return out


# A real hanging rope (catenary) of the given length between two world points.
# Unlike a simple parabola, it keeps its full length: when the ends are close
# together (or one is right above the other) the rope hangs down to about
# half its length instead of shrinking.
static func _hanging_points(p1: Vector2, p2: Vector2, rope_len: float) -> PackedVector2Array:
	const SEGMENTS := 24
	var swapped := p2.x < p1.x
	if swapped:
		var tmp := p1
		p1 = p2
		p2 = tmp

	var dx_real := p2.x - p1.x
	var dx := maxf(dx_real, 4.0)     # avoid a zero-width solve when ends are stacked
	var dy := p2.y - p1.y            # +y is down
	var s := sqrt(maxf(rope_len * rope_len - dy * dy, 0.0))

	var pts := PackedVector2Array()
	if s <= dx + 0.001:
		pts.append(p1)
		pts.append(p2)
		if swapped:
			pts.reverse()
		return pts

	# Solve 2a*sinh(dx / 2a) = s for the curve parameter a (bisection, log scale)
	var lo := dx / 200.0
	var hi := 1.0e6
	for i in 50:
		var mid := sqrt(lo * hi)
		if 2.0 * mid * sinh(dx / (2.0 * mid)) > s:
			lo = mid
		else:
			hi = mid
	var a := sqrt(lo * hi)

	var x0 := p1.x + dx * 0.5 + a * asinh(dy / s)   # x of the lowest point
	var u1 := (p1.x - x0) / a
	var u2 := (p1.x + dx - x0) / a
	var c := p1.y + a * cosh(u1)
	var sigma1 := a * sinh(u1)
	var sigma2 := a * sinh(u2)
	var x_scale := dx_real / dx

	# Sample evenly along the rope's length so steep sections stay smooth
	for i in SEGMENTS + 1:
		var sigma := lerpf(sigma1, sigma2, float(i) / SEGMENTS)
		var u := asinh(sigma / a)
		pts.append(Vector2(p1.x + (x0 + a * u - p1.x) * x_scale, c - a * cosh(u)))
	pts[0] = p1
	pts[SEGMENTS] = p2
	if swapped:
		pts.reverse()
	return pts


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
	var inv_inertia := 0.0      # RIGID only: 1 / moment of inertia (0 = can't spin)
	var lever := Vector2.ZERO   # RIGID only: from the body's centre of mass to the attach point (world axes)
	var point := Vector2.ZERO   # world position of the attach point
	var moving := false         # true if this end is FIXED but currently moving (a platform)
	var _has_prev := false
	var _ghost_holder: Node = null          # the thing (a platform on a teleport loop) whose ghost offset applies to this end
	var _ghost_base := Vector2.ZERO         # that ghost offset when this end first attached to it

	# How far the thing this end is tied to has been carried round a teleport loop SINCE this end attached to it.
	# (An arrow shot into a platform that has already looped many times starts with no offset: it is where it landed.)
	func ghost() -> Vector2:
		var holder := Rope.ghost_holder(node)
		if holder != _ghost_holder:
			_ghost_holder = holder
			_ghost_base = holder.get_meta(&"track_ghost") if holder != null else Vector2.ZERO
		if holder == null:
			return Vector2.ZERO
		return (holder.get_meta(&"track_ghost") as Vector2) - _ghost_base

	# Returns false if the node is missing or has been freed
	func setup(n: Node2D, off: Vector2) -> bool:
		if n == null or not is_instance_valid(n) or not n.is_inside_tree():
			return false
		node = n
		offset = off
		body = _find_body(n)
		kind = FIXED
		inv_mass = 0.0
		inv_inertia = 0.0
		lever = Vector2.ZERO

		if body is RigidBody2D and not (body as RigidBody2D).freeze:
			kind = RIGID
			var rb := body as RigidBody2D
			# A body the rope is holding still would fall asleep, and the rope's small tugs don't keep a
			# sleeping body awake, so it would hang in the air (a tilted platform) and ignore gravity and
			# the rope. While a rope is tied to it the body stays awake; Rope gives sleep back when it lets go.
			if rb.can_sleep:
				rb.set_meta(&"_rope_restore_sleep", true)
				rb.can_sleep = false
				rb.sleeping = false
			inv_mass = 1.0 / maxf(rb.mass, 0.001)
			if not rb.lock_rotation:
				var shape_info := _shape_info(rb)   # [centre of the shapes (local), moment of inertia]
				inv_inertia = 1.0 / maxf(shape_info[1], 0.001)
				var com_local: Vector2 = rb.center_of_mass if rb.center_of_mass_mode == RigidBody2D.CENTER_OF_MASS_MODE_CUSTOM else shape_info[0]
				lever = node.to_global(offset) - rb.to_global(com_local)
		elif body is CharacterBody2D and not bool(body.get("rope_pinned")):
			# (a character that says `rope_pinned` is held still, e.g. the player at the level exit: it counts as a
			# fixed anchor, so the rope can never pull it along)
			kind = CHARACTER
			# A script can declare `var rope_mass` to say how heavy it is (default 1)
			var m = body.get("rope_mass")
			inv_mass = 1.0 / maxf(float(m) if m != null else 1.0, 0.001)

		var new_point := node.to_global(offset) + ghost()   # (+ the ghost: a platform that teleported along its track does not drag the rope with it)
		moving = kind == FIXED and _has_prev and new_point.distance_to(point) > 0.01
		_has_prev = true
		point = new_point
		return true

	# Where a rigid body's mass is centred and how hard it is to spin, estimated from its collision
	# shapes (rectangles' bounding boxes): the physics engine's own value can't be read from outside.
	static func _shape_info(rb: RigidBody2D) -> Array:
		var rect := Rect2()
		var found := false
		for c in rb.get_children():
			if c is CollisionShape2D and (c as CollisionShape2D).shape != null and not (c as CollisionShape2D).disabled:
				var cs := c as CollisionShape2D
				var r: Rect2 = cs.shape.get_rect()
				r.position += cs.position
				rect = r if not found else rect.merge(r)
				found = true
		if not found:
			return [Vector2.ZERO, rb.mass * 1000.0]
		var inertia: float = rb.inertia
		if inertia <= 0.0:
			inertia = rb.mass * (rect.size.x * rect.size.x + rect.size.y * rect.size.y) / 12.0
		return [rect.get_center(), inertia]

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

	# Velocity of the attach point itself (a spinning body's rope end moves faster than its centre)
	func point_velocity() -> Vector2:
		if kind == RIGID:
			var rb := body as RigidBody2D
			return rb.linear_velocity + rb.angular_velocity * Vector2(-lever.y, lever.x)
		return velocity()

	# How much one unit of impulse along `dir` changes the attach point's speed along `dir`.
	# For a rigid body this includes the spin it causes, so pulling off-centre counts for less.
	func response(dir: Vector2) -> float:
		if kind == RIGID:
			var arm := lever.cross(dir)
			return inv_mass + inv_inertia * arm * arm
		return inv_mass

	# Apply an impulse of `magnitude` along `dir` at the attach point
	func pull(dir: Vector2, magnitude: float) -> void:
		if kind == RIGID:
			# (position is measured from the body's origin, in world axes)
			(body as RigidBody2D).apply_impulse(dir * magnitude, node.to_global(offset) - body.global_position)
		elif kind == CHARACTER:
			(body as CharacterBody2D).velocity += dir * magnitude * inv_mass

	# Directly move the body (characters only), respecting collisions
	func shift(by: Vector2) -> void:
		if kind == CHARACTER:
			var cb := body as CharacterBody2D
			var hit := cb.move_and_collide(by)
			if hit:
				# Slide along the surface instead of stopping dead
				cb.move_and_collide(hit.get_remainder().slide(hit.get_normal()))
			point = node.to_global(offset) + ghost()


# ---------------------------------------------------------------------------
# One cut half of a snapped rope (cosmetic only)
# ---------------------------------------------------------------------------

class RopeRemnant extends Node2D:
	var pos := PackedVector2Array()     # world positions; index 0 is the connected end
	var prev := PackedVector2Array()
	var rest := 10.0                    # rest length of each link
	var follow: Node2D = null           # what the connected end hangs from (null = fixed in place)
	var follow_offset := Vector2.ZERO
	var ghost_base := Vector2.ZERO      # the follow target's ghost offset (see Rope.ghost_of) when the rope was tied to it
	var line_color := Color.WHITE
	var line_width := 3.0
	var fade_time := 1.0
	var gravity_scale := 1.0
	var damping := 0.985
	var iterations := 14
	var _age := 0.0
	var _gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")

	func _ready() -> void:
		top_level = true                # positions are in world space
		global_position = Vector2.ZERO
		process_physics_priority = 101  # after the player and the rope have moved
		queue_redraw()

	func _process(_delta: float) -> void:
		queue_redraw()

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= fade_time or pos.size() < 2:
			queue_free()
			return

		# The connected end stays attached to whatever it was tied to
		if is_instance_valid(follow) and follow.is_inside_tree():
			pos[0] = follow.to_global(follow_offset) + Rope.ghost_of(follow) - ghost_base
			prev[0] = pos[0]
		var pin := pos[0]

		# Verlet integration: gravity pulls every piece except the connected end
		var accel := Vector2.DOWN * _gravity * gravity_scale * delta * delta
		var damp := pow(damping, delta * 60.0)
		for i in range(1, pos.size()):
			var cur := pos[i]
			pos[i] = cur + (cur - prev[i]) * damp + accel
			prev[i] = cur

		# Keep neighbouring pieces at their rest distance
		for it in iterations:
			pos[0] = pin
			for i in pos.size() - 1:
				var d := pos[i + 1] - pos[i]
				var dist := d.length()
				if dist < 0.0001:
					continue
				var corr := d / dist * (dist - rest)
				if i == 0:
					pos[i + 1] -= corr
				else:
					pos[i] += corr * 0.5
					pos[i + 1] -= corr * 0.5
		pos[0] = pin

	func _draw() -> void:
		if pos.size() < 2:
			return
		var c := line_color
		c.a *= 1.0 - clampf(_age / maxf(fade_time, 0.001), 0.0, 1.0)
		draw_polyline(pos, c, line_width, true)
		draw_circle(pos[0], line_width * 1.3, c)

@tool
class_name Track
extends Path2D
## A track that carries one or more physics objects (typically PhysicsPlatforms) along a path.
##
## Draw the path with Godot's normal curve editor (select the Track, then use the toolbar above the 2D view:
## Add Point, Select Point, drag the round handles for curves, Close Curve). A Track is one single line, so it can
## have bends, corners and curves, and it can be a closed loop, but it can never fork.
##
## Closed loop: the track is a closed loop when its last point sits on its first point. The toolbar's "Close Curve"
## button does that, and so do the "Close Loop" / "Open Loop" buttons in the inspector. Objects simply go round.
##
## Teleport loop (`teleport_loop`): works on an ordinary two-ended track. An object that reaches one end jumps to the
## other end and keeps going, forever. Nothing is ever "at an end", so nothing stops. See "Teleporting" below.
##
## Objects: put everything that should move in `platforms`. In the editor, dragging an object snaps it to the closest
## point on the track (no grid needed). Moving the track, or editing its curve, carries the objects along with it.
## When the game runs each object is frozen (as a kinematic body) and driven along the track, so it carries the player,
## crates, arrows stuck in it and so on, and a level can still use it like any other platform.
##
## All the objects on a track move together, at the same speed, and keep their spacing. On a track with two ends they
## also STOP together: as soon as one of them reaches an end (and so can't go any further), all of them stop. In SHUTTLE
## mode that is also the moment they all turn round.
##
## "Active" means every node in `triggers` is active (levers, pressure plates, arrow targets, LogicTriggers...), the
## same rule Door uses. Use a LogicTrigger in front of the track for OR / XOR / NOT. `always_active` skips the triggers.
##
## Modes:
##   SHUTTLE        Moves only while active. At an end of the track it waits `end_pause` seconds, then goes back the other
##                  way. On a loop there are no ends, so it just keeps going round the same way while active.
##   ACTIVE_FORWARD Active: moves toward the end of the track, constantly. Inactive: moves back toward the start,
##                  constantly. At either end it simply stops (it never turns round by itself). On a loop it keeps going
##                  round whichever way it is being pushed.
##   DUAL_TRIGGER   Two sets of triggers. `triggers` moves it toward the end while active, `reverse_triggers` moves it
##                  toward the start while active. It stops when both are active or when neither is.
##   `reversed` flips every direction above (which way SHUTTLE starts, which way ACTIVE_FORWARD goes when active, and
##   which trigger set goes which way).
##
## Teleporting (teleport_loop):
##   Each object jumps to the other end of the track on its own, the moment it passes an end, carrying any overshoot
##   over so the spacing between objects never changes. Only the objects in `platforms` jump, together with whatever is
##   attached to them through an Attach node (those are children of the object while the game runs). Riders, meaning
##   whatever merely stands on or touches an object (the player, crates), are NOT moved: the object leaves from under
##   them. The jump also leaves the object with no leftover motion (so a rider can't be dragged along by the jump), and
##   it resets physics interpolation, so with physics running slower than rendering there is never a smeared frame
##   between the two ends. Movement itself only ever happens in _physics_process.
##
## Ropes and teleporting: a rope tied to an object on a teleporting track (directly, or through an arrow stuck in it, or
##   anything attached to it) does NOT follow the jump. The object leaves a "ghost offset" behind (a `track_ghost` meta on
##   the object, see Rope.ghost_of) and the rope keeps measuring from where the object WOULD be had the track carried on
##   in the same direction forever, so the rope end simply keeps moving the way it was moving. (If the other end can't
##   keep up, the rope goes taut and pulls, or snaps, exactly as if a real platform were driving away.)
##
## Even spacing (even_spacing): spreads the objects out so the gap between neighbours is the same everywhere, INCLUDING the
##   seam. Each object gets a slot of track_length / object_count; the first starts half a slot from the start, so the
##   space left over at the two ends adds up to one full slot. On a teleport loop (or a closed loop) the gap is therefore
##   kept all the way round, even where an object leaves one end and appears at the other. The objects keep the order they
##   have along the track. It is applied live in the editor and again when the game starts.
##
## Rotation (the objects never need to be children of the track):
##   fixed_rotation   Each object keeps the rotation it had, however the track bends. Wins over align_to_track.
##   align_to_track   Each object stays parallel to the track: it turns with every bend (plus align_offset_degrees).
##   Neither          The track leaves the rotation alone.

enum Mode { SHUTTLE, ACTIVE_FORWARD, DUAL_TRIGGER }

## Everything that rides this track (PhysicsPlatforms, pushable blocks, any RigidBody2D / AnimatableBody2D...). They move
## together and stop together.
@export var platforms: Array[Node2D] = []:
	set(value):
		platforms = value
		_dirty = true
		update_configuration_warnings()
## Old single-object slot, kept only so levels saved before `platforms` existed still load: whatever is found here is
## moved into `platforms`. It never holds a value of its own, so the next save drops it.
@export var platform: Node2D:
	set(value):
		if value != null and not platforms.has(value):
			platforms.append(value)
			_dirty = true
			update_configuration_warnings()
	get:
		return null
## How the track decides when and which way to move. See the top of track.gd.
@export var mode: Mode = Mode.SHUTTLE:
	set(value):
		mode = value
		notify_property_list_changed()
		queue_redraw()
## How fast the objects travel along the track.
@export_range(0.0, 1000.0, 1.0, "or_greater", "suffix:px/s") var speed := 120.0
## Flips every direction: which way SHUTTLE starts, which way ACTIVE_FORWARD goes when active, and which set of
## triggers moves it which way in DUAL_TRIGGER.
@export var reversed := false:
	set(value):
		reversed = value
		queue_redraw()

@export_group("Triggers")
## Everything in this list must be active for the track to count as active (forward trigger in DUAL_TRIGGER).
@export var triggers: Array[Node] = []
## DUAL_TRIGGER only: while all of these are active the objects move toward the start of the track.
@export var reverse_triggers: Array[Node] = []
## SHUTTLE and ACTIVE_FORWARD only: act as if the triggers were always active.
@export var always_active := false

@export_group("Shuttle")
## SHUTTLE only: how long it waits at each end before turning round (seconds).
@export_range(0.0, 30.0, 0.1, "or_greater", "suffix:s") var end_pause := 1.0

@export_group("Rotation")
## The objects keep the rotation they have, even when the track bends.
@export var fixed_rotation := true:
	set(value):
		fixed_rotation = value
		_dirty = true
## The objects stay parallel to the track (their own x axis points along the track). Ignored while fixed_rotation is on.
@export var align_to_track := false:
	set(value):
		align_to_track = value
		_dirty = true
## Extra turn applied on top of align_to_track (for example 180 to put the art the other way up on a track that runs left).
@export_range(-180.0, 180.0, 1.0, "suffix:deg") var align_offset_degrees := 0.0:
	set(value):
		align_offset_degrees = value
		_dirty = true

@export_group("Appearance")
## Draws the track as a visible rail (in the editor and in the game).
@export var show_path := true:
	set(value):
		show_path = value
		queue_redraw()
## Total thickness of the rail in pixels (4 tile pixels x 4 = 16).
@export_range(2.0, 64.0, 1.0, "suffix:px") var path_width := 16.0:
	set(value):
		path_width = value
		queue_redraw()
## Colour of the outer edge of the rail.
@export var path_edge_color := Color(0.25, 0.25, 0.25):
	set(value):
		path_edge_color = value
		queue_redraw()
## Colour of the inner part of the rail (the middle half of its thickness).
@export var path_core_color := Color(0.0, 0.0, 0.0):
	set(value):
		path_core_color = value
		queue_redraw()

@export_group("Spacing")
## Spreads the objects out evenly along the track, keeping the order they have now. Every gap between neighbours is the
## same, and the two end margins add up to one gap too, so on a teleport loop (or closed loop) the spacing stays equal all
## the way round, even across the jump from one end to the other. Applied live in the editor and when the level starts.
@export var even_spacing := false:
	set(value):
		even_spacing = value
		_dirty = true
## Spaces the objects evenly once, without turning `even_spacing` on (you can still place them by hand afterwards).
@export_tool_button("Space Evenly Now") var _space_evenly_button := space_evenly_now

@export_group("Loop")
## Instead of stopping or turning round at the ends, each object jumps to the other end and keeps going forever. Only the
## objects (and anything attached to them with an Attach node) jump; riders are left behind. Has no effect on a closed
## loop, which has no ends.
@export var teleport_loop := false:
	set(value):
		teleport_loop = value
		queue_redraw()
## Joins the end of the track back onto its start (the same as the Close Curve button in the 2D toolbar).
@export_tool_button("Close Loop") var _close_loop_button := close_loop
## Removes the closing point again, so the track has two ends.
@export_tool_button("Open Loop") var _open_loop_button := open_loop

# --- Runtime ---------------------------------------------------------------------
var _items: Array = []         # the objects being driven (in step with _offsets and _angles)
var _offsets: Array[float] = []   # distance travelled along the curve by each object (px)
var _angles: Array[float] = []    # align_to_track: the rotation being applied to each, kept continuous (no jump at +-180 degrees)
var _laps: Array[int] = []        # teleport_loop: how many times each object has jumped round (+1 per jump forward, -1 per jump back)
var _heading := 1.0        # SHUTTLE: the way it is currently going (+1 toward the end, -1 toward the start)
var _pause_left := 0.0     # SHUTTLE: time left waiting at an end

# --- Editor ----------------------------------------------------------------------
var _dirty := false
var _known: Dictionary = {}   # object -> {"offset": distance along the track, "position": where the editor last put it}
var _watched_curve: Curve2D
var _last_transform := Transform2D()
var _respace_once := false    # the "Space Evenly Now" button was pressed: space the objects at the next editor frame


# --- Public helpers --------------------------------------------------------------

## Length of the whole track in pixels.
func track_length() -> float:
	return curve.get_baked_length() if curve != null else 0.0


## True when the last point of the curve sits on the first one (a closed loop).
func is_loop() -> bool:
	if curve == null or curve.point_count < 3:
		return false
	return curve.get_point_position(0).distance_to(curve.get_point_position(curve.point_count - 1)) < 1.0


## Where the track is at `offset` px along it, in world coordinates. (Closed loops wrap round, open tracks clamp to their ends.)
func point_at(offset: float) -> Vector2:
	return to_global(curve.sample_baked(_wrap(offset), true))


## The direction the track runs at `offset`, as a world rotation in radians.
func angle_at(offset: float) -> float:
	var o := _wrap(offset)
	var ahead := curve.sample_baked(_wrap(o + 1.0), true)
	var behind := curve.sample_baked(_wrap(o - 1.0), true)
	var d := global_transform.basis_xform(ahead - behind)
	return d.angle() if d.length_squared() > 0.000001 else global_rotation


## Distance along the track of the point closest to a world position.
func offset_of(world_position: Vector2) -> float:
	return curve.get_closest_offset(to_local(world_position))


## Where the first object currently is along the track (px). See get_offsets() for all of them.
func get_offset() -> float:
	return _offsets[0] if not _offsets.is_empty() else 0.0


## Where every object currently is along the track (px), in the order they appear in `platforms` (objects that have been
## freed are dropped from the list).
func get_offsets() -> Array:
	return _offsets.duplicate()


## Where every object sits when `count` objects are spread evenly along the track (px, in slot order). Each object gets a
## slot of track_length / count and sits in the middle of it, so the gap between neighbours is one slot everywhere and the
## two end margins (half a slot each) add up to one slot too: across the jump of a teleport loop (or the joint of a closed
## loop) the gap is the same as everywhere else.
func even_offsets(count: int) -> Array[float]:
	var result: Array[float] = []
	var length := track_length()
	if count <= 0 or length <= 0.0:
		return result
	var gap := length / float(count)
	for k in count:
		result.append((float(k) + 0.5) * gap)
	return result


## Spaces the objects evenly once (the "Space Evenly Now" button). Takes effect on the next editor frame.
func space_evenly_now() -> void:
	_respace_once = true


## Joins the end of the track onto its start.
func close_loop() -> void:
	if curve == null or curve.point_count < 2 or is_loop():
		return
	curve.add_point(curve.get_point_position(0), curve.get_point_in(0), curve.get_point_out(0))
	_mark_scene_modified()


## Removes the closing point so the track has two ends again.
func open_loop() -> void:
	if not is_loop():
		return
	curve.remove_point(curve.point_count - 1)
	_mark_scene_modified()


# --- Lifecycle -------------------------------------------------------------------

func _ready() -> void:
	set_physics_process(false)
	if Engine.is_editor_hint():
		set_process(true)
		queue_redraw()
		return
	set_process(false)
	_start.call_deferred()   # (the platforms run their own _ready first, and the physics may not be touched mid-setup)


# Game start: freeze the objects, find where along the track each was placed and begin driving them.
func _start() -> void:
	var found := _valid_platforms()
	if found.is_empty() or curve == null or track_length() <= 0.0:
		push_warning("%s: needs a curve with at least two points and a platform to run." % name)
		return
	_items.clear()
	_offsets.clear()
	_angles.clear()
	_laps.clear()
	for item in found:
		var body := item as RigidBody2D
		if body != null:
			body.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC   # moved by code, but still shoves and carries what it touches
			body.freeze = true
			body.linear_velocity = Vector2.ZERO
			body.angular_velocity = 0.0
		_items.append(item)
		_offsets.append(offset_of(item.global_position))
		_angles.append(item.global_rotation)
		_laps.append(0)
	if even_spacing:
		_offsets = _assign_even(_offsets)   # each object takes its evenly spaced slot, keeping the order it was placed in
	_heading = -1.0 if reversed else 1.0
	_pause_left = 0.0
	for i in _items.size():
		_place(i, _offsets[i])
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	_drop_freed_items()
	if _items.is_empty():
		return
	match mode:
		Mode.SHUTTLE:
			_step_shuttle(delta)
		Mode.ACTIVE_FORWARD:
			var direction := 1.0 if _is_active() else -1.0
			_move(-direction if reversed else direction, delta)
		Mode.DUAL_TRIGGER:
			var forward := TriggerUtil.all_active(triggers)
			var backward := TriggerUtil.all_active(reverse_triggers)
			var direction := (1.0 if forward else 0.0) - (1.0 if backward else 0.0)
			if direction != 0.0:   # both or neither: it stops
				_move(-direction if reversed else direction, delta)


func _is_active() -> bool:
	return always_active or TriggerUtil.all_active(triggers)


func _step_shuttle(delta: float) -> void:
	if _pause_left > 0.0:
		_pause_left -= delta   # the wait at an end runs whether or not the track is still active
		return
	if not _is_active():
		return
	if _move(_heading, delta):   # one of them reached an end, so they all did
		_heading = -_heading
		_pause_left = end_pause


# Moves every object along the track. Returns true if this step ran into an end of an open track.
func _move(direction: float, delta: float) -> bool:
	var length := track_length()
	var step := speed * delta
	if length <= 0.0 or step <= 0.0 or _items.is_empty():
		return false

	# Closed loop: round and round, no ends and no jump
	if is_loop():
		for i in _items.size():
			_offsets[i] = fposmod(_offsets[i] + direction * step, length)
			_place(i, _offsets[i])
		return false

	# Teleport loop: each object that passes an end lands on the other end (carrying its overshoot), and never stops.
	# Every jump is counted in _laps, which is what ropes use to carry on as if the object had kept going (see _update_ghost)
	if teleport_loop:
		for i in _items.size():
			var target: float = _offsets[i] + direction * step
			var wrapped := target < 0.0 or target >= length
			if wrapped:
				_laps[i] += int(floorf(target / length))   # +1 when it ran off the end, -1 when it ran off the start
			_offsets[i] = fposmod(target, length) if wrapped else target
			_place(i, _offsets[i], wrapped)
		return false

	# Open track: they travel as one group, so the one closest to the end it is heading for decides how far they all go
	var room := INF
	for offset in _offsets:
		room = minf(room, (length - offset) if direction > 0.0 else offset)
	var travel := minf(step, maxf(room, 0.0))
	for i in _items.size():
		_offsets[i] = clampf(_offsets[i] + direction * travel, 0.0, length)
		_place(i, _offsets[i])
	return room <= step


# Puts object `i` on the track at `offset` and sets its rotation as configured. With `teleport` the object has JUMPED
# there (the loop wrapped round): it gets no motion from the jump, and is not blended from where it was last frame.
func _place(i: int, offset: float, teleport := false) -> void:
	var item := _items[i] as Node2D
	if item == null or not is_instance_valid(item) or curve == null or track_length() <= 0.0:
		return
	if teleport:
		_clear_kinematic_motion(item)
	item.global_position = point_at(offset)
	if _rotates():
		var wanted := _wanted_angle(offset)
		if teleport:
			_angles[i] = wanted   # a jump may land facing another way: no spinning round on the way
		else:
			_angles[i] += angle_difference(_angles[i], wanted)   # the nearest equivalent angle, so it never spins the long way round
		item.global_rotation = _angles[i]
	if teleport:
		item.reset_physics_interpolation()   # the object and everything attached to it: no blended frame between the two ends
	_update_ghost(i, item)


# Rope support for teleport loops. Each time an object jumps from one end of the track to the other, the jump is added to
# the object's "ghost offset": how far it has been carried since the first jump, as if the track had simply carried on
# (the track repeated end to end). It is published as the `track_ghost` meta on the object (and `track_ghost_prev`, what it
# was one physics step ago, for things that read the physics engine's one-step-old body transform). A Rope adds it to the
# position of anything tied to the object (or to anything it carries), so the rope does not follow the jump: its end
# carries on moving in the direction it was already going.
func _update_ghost(i: int, item: Node2D) -> void:
	var ghost := Vector2.ZERO
	if _laps[i] != 0:
		ghost = float(_laps[i]) * (point_at(track_length()) - point_at(0.0))   # one lap = the vector from the start to the end
	item.set_meta(&"track_ghost_prev", item.get_meta(&"track_ghost", Vector2.ZERO))
	item.set_meta(&"track_ghost", ghost)


# A frozen kinematic body is moved by setting its transform, and the physics engine works out its velocity from how far it
# moved in that step. A jump from one end of the track to the other would therefore be reported as a huge velocity for one
# step, and a CharacterBody2D that was standing on it (move_and_slide adds the platform's velocity) would be carried
# across the level with it. Putting each kinematic body briefly in static mode and straight back makes the engine take
# the next transform it is given as a fresh start instead, so the jump has no velocity at all and riders stay where they are.
func _clear_kinematic_motion(item: Node) -> void:
	if item is PhysicsBody2D:
		var rid := (item as PhysicsBody2D).get_rid()
		if PhysicsServer2D.body_get_mode(rid) == PhysicsServer2D.BODY_MODE_KINEMATIC:
			PhysicsServer2D.body_set_mode(rid, PhysicsServer2D.BODY_MODE_STATIC)
			PhysicsServer2D.body_set_mode(rid, PhysicsServer2D.BODY_MODE_KINEMATIC)
	for child in item.get_children():   # attached objects ride inside it: any kinematic ones need the same treatment
		_clear_kinematic_motion(child)


# Forgets objects that have been freed (a destroyed crate, say) so the rest carry on.
func _drop_freed_items() -> void:
	for i in range(_items.size() - 1, -1, -1):
		if not is_instance_valid(_items[i]):
			_items.remove_at(i)
			_offsets.remove_at(i)
			_angles.remove_at(i)
			_laps.remove_at(i)


# Whether the objects are turned to follow the track.
func _rotates() -> bool:
	return align_to_track and not fixed_rotation


func _wanted_angle(offset: float) -> float:
	return angle_at(offset) + deg_to_rad(align_offset_degrees)


# The nodes in `platforms` that can be used: set, alive, in the tree, and each only once.
func _valid_platforms() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for i in platforms.size():
		var entry: Variant = platforms[i]
		if entry == null or not is_instance_valid(entry):
			continue
		var item := entry as Node2D
		if item != null and item != self and item.is_inside_tree() and not result.has(item):
			result.append(item)
	return result


func _wrap(offset: float) -> float:
	var length := track_length()
	if length <= 0.0:
		return 0.0
	return fposmod(offset, length) if is_loop() else clampf(offset, 0.0, length)


# Gives every object its evenly spaced slot (see even_offsets). `offsets` holds where each object is now; the objects keep the
# order they have along the track, so the one furthest along gets the last slot, and so on. Returns the new offsets in the
# same order as `offsets`.
func _assign_even(offsets: Array[float]) -> Array[float]:
	var order: Array = range(offsets.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		if offsets[a] != offsets[b]:
			return offsets[a] < offsets[b]
		return a < b)   # (objects on the very same spot keep their list order)
	var slots := even_offsets(offsets.size())
	var result: Array[float] = []
	result.resize(offsets.size())
	for rank in order.size():
		result[order[rank]] = slots[rank]
	return result


# --- Editor: snapping the objects to the track and drawing the markers ---------------

func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	_watch_curve()
	var riders := _valid_platforms()
	if riders.is_empty() or curve == null or track_length() <= 0.0:
		_known.clear()
		return

	for old in _known.keys():
		if not is_instance_valid(old) or not riders.has(old):
			_known.erase(old)

	var length := track_length()
	var track_changed := _dirty or global_transform != _last_transform
	var respace := _respace_once or (even_spacing and track_changed)
	for item in riders:
		if not _known.has(item):
			# A new object was attached: free it from the grid (the track decides where it goes) and snap it on
			if "snap_to_grid" in item:
				item.set("snap_to_grid", false)
			_known[item] = {"offset": offset_of(item.global_position), "position": Vector2.INF}
			_snap_in_editor(item)
			respace = respace or even_spacing
		else:
			var state: Dictionary = _known[item]
			if item.global_position.distance_to(state["position"]) > 0.01:
				# The object was dragged: it goes to the closest point on the track
				state["offset"] = offset_of(item.global_position)
				_snap_in_editor(item)
				respace = respace or even_spacing
			elif track_changed:
				# The track was moved, reshaped or reconfigured: the object stays at its distance along the track
				state["offset"] = clampf(state["offset"], 0.0, length)
				_snap_in_editor(item)
	if respace:
		_space_evenly_in_editor(riders)
	_respace_once = false
	_last_transform = global_transform
	_dirty = false


# Editor: puts every object on its evenly spaced slot (see even_offsets), keeping the order they are in along the track.
func _space_evenly_in_editor(riders: Array[Node2D]) -> void:
	var current: Array[float] = []
	for item in riders:
		current.append(_known[item]["offset"])
	var spaced := _assign_even(current)
	for i in riders.size():
		_known[riders[i]]["offset"] = spaced[i]
		_snap_in_editor(riders[i])
	_mark_scene_modified()


func _snap_in_editor(item: Node2D) -> void:
	var state: Dictionary = _known[item]
	var offset: float = state["offset"]
	item.global_position = point_at(offset)
	if _rotates():
		item.global_rotation = _wanted_angle(offset)
	state["position"] = item.global_position
	queue_redraw()


func _watch_curve() -> void:
	if curve == _watched_curve:
		return
	if _watched_curve != null and _watched_curve.changed.is_connected(_on_curve_changed):
		_watched_curve.changed.disconnect(_on_curve_changed)
	_watched_curve = curve
	if curve != null:
		curve.changed.connect(_on_curve_changed)
	_on_curve_changed()


func _on_curve_changed() -> void:
	_dirty = true
	queue_redraw()


func _mark_scene_modified() -> void:
	if Engine.is_editor_hint() and Engine.has_singleton(&"EditorInterface"):
		Engine.get_singleton(&"EditorInterface").call(&"mark_scene_as_unsaved")


func _validate_property(property: Dictionary) -> void:
	var hidden := false
	match property.name:
		"platform":
			hidden = true   # old single-object slot: see `platforms`
		"reverse_triggers":
			hidden = mode != Mode.DUAL_TRIGGER
		"always_active":
			hidden = mode == Mode.DUAL_TRIGGER
		"end_pause":
			hidden = mode != Mode.SHUTTLE
	if hidden:
		property.usage &= ~PROPERTY_USAGE_EDITOR   # hidden in the inspector, still saved


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if curve == null or curve.point_count < 2:
		warnings.append("Draw the track: select this node and use Add Point in the 2D toolbar (at least two points).")
	var any := false
	for i in platforms.size():
		if platforms[i] != null:
			any = true
			break
	if not any:
		warnings.append("Add the objects that ride the track to 'platforms'.")
	return warnings


func _draw() -> void:
	if curve == null or track_length() <= 0.0:
		return

	# The rail itself (shown in the game too): a dark grey band with a black core half as wide,
	# with round caps on the ends and round joints on every corner
	if show_path:
		var points := curve.get_baked_points()
		if points.size() >= 2:
			var joints := PackedVector2Array()
			for i in curve.point_count:
				joints.append(curve.get_point_position(i))
			var layers := [[path_edge_color, path_width], [path_core_color, path_width * 0.5]]
			for layer in layers:   # edge first, then the core on top of it
				draw_polyline(points, layer[0], layer[1], false)
				for joint in joints:
					draw_circle(joint, layer[1] * 0.5, layer[0])

	if not Engine.is_editor_hint():
		return
	var length := track_length()
	var colour := Color(1.0, 0.75, 0.25)
	var loop := is_loop()
	var jumps := teleport_loop and not loop

	# Little arrows along the track show which way "toward the end" is (and which way the first trigger drives it)
	var spacing := 64.0
	var count := maxi(int(length / spacing), 1)
	for i in count:
		var o := (float(i) + 0.5) * length / float(count)
		var p := curve.sample_baked(o, true)
		var d := (curve.sample_baked(minf(o + 2.0, length), true) - curve.sample_baked(maxf(o - 2.0, 0.0), true)).normalized()
		if d == Vector2.ZERO:
			continue
		var n := d.orthogonal()
		draw_polyline(PackedVector2Array([p - d * 5.0 + n * 5.0, p + d * 3.0, p - d * 5.0 - n * 5.0]), Color(colour, 0.9), 2.0)

	# Start (green) and end (red) markers. A loop has only one joint, marked in blue.
	var first := curve.get_point_position(0)
	var last := curve.get_point_position(curve.point_count - 1)
	if loop:
		draw_circle(first, 6.0, Color(0.35, 0.85, 1.0))
	else:
		draw_circle(first, 6.0, Color(0.4, 1.0, 0.45))
		draw_circle(last, 6.0, Color(1.0, 0.4, 0.4))
	if jumps:
		draw_dashed_line(last, first, Color(0.35, 0.85, 1.0, 0.7), 2.0, 8.0)   # the jump from the end back to the start

	var mode_names: Array[String] = ["SHUTTLE", "ACTIVE FORWARD", "DUAL TRIGGER"]
	var label: String = mode_names[mode] + (" (LOOP)" if loop else "") + (" (TELEPORT LOOP)" if jumps else "") + (" (REVERSED)" if reversed else "")
	var font := ThemeDB.fallback_font
	draw_string(font, first + Vector2(-label.length() * 3.2, -14.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, colour)

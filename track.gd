@tool
class_name Track
extends Path2D
## A track that carries a physics object (typically a PhysicsPlatform) along a path.
##
## Draw the path with Godot's normal curve editor (select the Track, then use the toolbar above the 2D view:
## Add Point, Select Point, drag the round handles for curves, Close Curve). A Track is one single line, so it can
## have bends, corners and curves, and it can be a closed loop, but it can never fork.
##
## Looping: the track is a loop when its last point sits on its first point. The toolbar's "Close Curve" button does
## that, and so do the "Close Loop" / "Open Loop" buttons in the inspector.
##
## Attaching: put the object you want to move in `platform`. In the editor, dragging that object snaps it to the closest
## point on the track (no grid needed). Moving the track, or editing its curve, carries the object along with it.
## When the game runs the object is frozen (as a kinematic body) and driven along the track, so it carries the player,
## crates, arrows stuck in it and so on, and a level can still use it like any other platform.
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
## Rotation (the platform never needs to be a child of the track):
##   fixed_rotation   The object keeps the rotation it had, however the track bends. Wins over align_to_track.
##   align_to_track   The object stays parallel to the track: it turns with every bend (plus align_offset_degrees).
##   Neither          The track leaves the rotation alone.

enum Mode { SHUTTLE, ACTIVE_FORWARD, DUAL_TRIGGER }

## The object that rides this track (a PhysicsPlatform, a pushable block, any RigidBody2D / AnimatableBody2D...).
@export var platform: Node2D:
	set(value):
		platform = value
		_dirty = true
## How the track decides when and which way to move. See the top of track.gd.
@export var mode: Mode = Mode.SHUTTLE:
	set(value):
		mode = value
		notify_property_list_changed()
		queue_redraw()
## How fast the object travels along the track.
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
## DUAL_TRIGGER only: while all of these are active the object moves toward the start of the track.
@export var reverse_triggers: Array[Node] = []
## SHUTTLE and ACTIVE_FORWARD only: act as if the triggers were always active.
@export var always_active := false

@export_group("Shuttle")
## SHUTTLE only: how long it waits at each end before turning round (seconds).
@export_range(0.0, 30.0, 0.1, "or_greater", "suffix:s") var end_pause := 1.0

@export_group("Rotation")
## The object keeps the rotation it has, even when the track bends.
@export var fixed_rotation := true:
	set(value):
		fixed_rotation = value
		_dirty = true
## The object stays parallel to the track (its own x axis points along the track). Ignored while fixed_rotation is on.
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

@export_group("Loop")
## Joins the end of the track back onto its start (the same as the Close Curve button in the 2D toolbar).
@export_tool_button("Close Loop") var _close_loop_button := close_loop
## Removes the closing point again, so the track has two ends.
@export_tool_button("Open Loop") var _open_loop_button := open_loop

# --- Runtime ---------------------------------------------------------------------
var _offset := 0.0         # distance travelled along the curve (px)
var _heading := 1.0        # SHUTTLE: the way it is currently going (+1 toward the end, -1 toward the start)
var _pause_left := 0.0     # SHUTTLE: time left waiting at an end
var _angle := 0.0          # align_to_track: the rotation being applied, kept continuous (no jump at +-180 degrees)

# --- Editor ----------------------------------------------------------------------
var _dirty := false
var _known_platform: Node2D
var _watched_curve: Curve2D
var _last_platform_pos := Vector2.INF
var _last_transform := Transform2D()
var _editor_offset := 0.0


# --- Public helpers --------------------------------------------------------------

## Length of the whole track in pixels.
func track_length() -> float:
	return curve.get_baked_length() if curve != null else 0.0


## True when the last point of the curve sits on the first one (a closed loop).
func is_loop() -> bool:
	if curve == null or curve.point_count < 3:
		return false
	return curve.get_point_position(0).distance_to(curve.get_point_position(curve.point_count - 1)) < 1.0


## Where the track is at `offset` px along it, in world coordinates. (Loops wrap round, open tracks clamp to their ends.)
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


## Where the object currently is along the track (px).
func get_offset() -> float:
	return _offset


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
	_start.call_deferred()   # (the platform runs its own _ready first, and the physics may not be touched mid-setup)


# Game start: freeze the object, find where along the track it was placed and begin driving it.
func _start() -> void:
	if platform == null or not is_instance_valid(platform) or curve == null or track_length() <= 0.0:
		push_warning("%s: needs a curve with at least two points and a platform to run." % name)
		return
	var body := platform as RigidBody2D
	if body != null:
		body.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC   # moved by code, but still shoves and carries what it touches
		body.freeze = true
		body.linear_velocity = Vector2.ZERO
		body.angular_velocity = 0.0
	_angle = platform.global_rotation
	_offset = offset_of(platform.global_position)
	_heading = -1.0 if reversed else 1.0
	_pause_left = 0.0
	_place(_offset, true)
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	if platform == null or not is_instance_valid(platform):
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
	if _move(_heading, delta):   # reached an end
		_heading = -_heading
		_pause_left = end_pause


# Moves along the track. Returns true if this step ran into an end of an open track.
func _move(direction: float, delta: float) -> bool:
	var length := track_length()
	if length <= 0.0:
		return false
	var target := _offset + direction * speed * delta
	var hit_end := false
	if is_loop():
		_offset = fposmod(target, length)
	else:
		_offset = clampf(target, 0.0, length)
		hit_end = (direction > 0.0 and target >= length) or (direction < 0.0 and target <= 0.0)
	_place(_offset, true)
	return hit_end


# Puts the object on the track at `offset` and sets its rotation as configured.
func _place(offset: float, running: bool) -> void:
	if platform == null or not is_instance_valid(platform) or curve == null or track_length() <= 0.0:
		return
	platform.global_position = point_at(offset)
	if fixed_rotation or not align_to_track:
		return
	var wanted := angle_at(offset) + deg_to_rad(align_offset_degrees)
	if running:
		_angle += angle_difference(_angle, wanted)   # the nearest equivalent angle, so it never spins the long way round
		platform.global_rotation = _angle
	else:
		platform.global_rotation = wanted


func _wrap(offset: float) -> float:
	var length := track_length()
	if length <= 0.0:
		return 0.0
	return fposmod(offset, length) if is_loop() else clampf(offset, 0.0, length)


# --- Editor: snapping the object to the track and drawing the markers ----------------

func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	_watch_curve()
	if platform == null or not is_instance_valid(platform) or curve == null or track_length() <= 0.0:
		_known_platform = null
		return

	if platform != _known_platform:
		# A new object was attached: free it from the grid (the track decides where it goes) and snap it on
		_known_platform = platform
		if "snap_to_grid" in platform:
			platform.set("snap_to_grid", false)
		_editor_offset = offset_of(platform.global_position)
		_snap_in_editor()
	elif platform.global_position.distance_to(_last_platform_pos) > 0.01:
		# The object was dragged: it goes to the closest point on the track
		_editor_offset = offset_of(platform.global_position)
		_snap_in_editor()
	elif _dirty or global_transform != _last_transform:
		# The track was moved, reshaped or reconfigured: the object stays at its distance along the track
		_dirty = false
		_editor_offset = clampf(_editor_offset, 0.0, track_length())
		_snap_in_editor()


func _snap_in_editor() -> void:
	_place(_editor_offset, false)
	_last_platform_pos = platform.global_position
	_last_transform = global_transform
	_dirty = false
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
	if platform == null:
		warnings.append("Assign the object that rides the track to 'platform'.")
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
	if loop:
		draw_circle(first, 6.0, Color(0.35, 0.85, 1.0))
	else:
		draw_circle(first, 6.0, Color(0.4, 1.0, 0.45))
		draw_circle(curve.get_point_position(curve.point_count - 1), 6.0, Color(1.0, 0.4, 0.4))

	var mode_names: Array[String] = ["SHUTTLE", "ACTIVE FORWARD", "DUAL TRIGGER"]
	var label: String = mode_names[mode] + (" (LOOP)" if loop else "") + (" (REVERSED)" if reversed else "")
	var font := ThemeDB.fallback_font
	draw_string(font, first + Vector2(-label.length() * 3.2, -14.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, colour)

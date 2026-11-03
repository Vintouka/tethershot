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
## Snaps if a MOVING fixed object (platform on a track, etc.) drags the ends further apart than this...
@export_range(1.0, 1000.0, 1.0, "or_greater", "suffix:px") var max_stretch := 48.0
## ...for at least this long (seconds). 0 = snaps instantly.
@export_range(0.0, 2.0, 0.01, "or_greater", "suffix:s") var snap_delay := 0.1
## When a rope snaps, the two cut halves hang from their ends, drop, and fade away over this long.
@export_range(0.1, 5.0, 0.05, "or_greater", "suffix:s") var remnant_fade_time := 1.0

var _end_a := End.new()
var _end_b := End.new()
var _length := 0.0
var _started := false
var _taut := false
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
	if wrap_terrain:
		_update_wraps(8)   # settle any corner at the landing spot
	_started = true
	_length = _path_length(_chain()) + slack
	_stretch_time = 0.0
	_sim_pos = PackedVector2Array()   # rebuild the rope's look from the mapped-out path
	trailing = false


# `split_point` (optional, world space): where the rope was cut. Without it the rope splits in the middle.
func snap(split_point = null) -> void:
	if _dead:
		return
	_dead = true
	if not Engine.is_editor_hint():
		_spawn_remnants(split_point)
	snapped.emit()
	queue_free()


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

	_add_remnant(host, half_a, node_a if is_instance_valid(node_a) else null, offset_a)
	_add_remnant(host, half_b, node_b if is_instance_valid(node_b) else null, offset_b)


func _add_remnant(host: Node, poly: PackedVector2Array, follow: Node2D, follow_offset: Vector2) -> void:
	var count := maxi(2, roundi(_path_length(poly) / maxf(piece_length, 1.0)) + 1)
	var r := RopeRemnant.new()
	r.pos = _resample(poly, count)
	r.prev = r.pos.duplicate()
	r.rest = _path_length(r.pos) / float(count - 1)
	r.follow = follow if is_instance_valid(follow) else null
	r.follow_offset = follow_offset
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

	var excess := total - _length
	_taut = excess >= -0.5

	if excess <= 0.0:
		_stretch_time = 0.0
		return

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
	var remaining := maxf(_path_length(chain) - _length, 0.0)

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

	# 2) Velocity: cancel any movement that would make the rope longer.
	#    RigidBody2D ends also get a little extra pull to fix leftover stretch.
	n_a = _dir(chain[0], chain[1])
	n_b = _dir(chain[chain.size() - 1], chain[chain.size() - 2])
	var bias := 0.0
	if a.kind == End.RIGID or b.kind == End.RIGID:
		bias = remaining * stiffness / delta
	var rate := -(a.velocity().dot(n_a) + b.velocity().dot(n_b))   # how fast the rope is lengthening
	var pull := maxf((rate + bias) / inv_sum, 0.0)                  # only ever pulls the ends in
	a.push(n_a * pull * a.inv_mass)
	b.push(n_b * pull * b.inv_mass)


func _chain() -> PackedVector2Array:
	var c := PackedVector2Array()
	c.append(_end_a.point)
	c.append_array(_piv_pos)
	c.append(_end_b.point)
	return c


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
				_piv_pos[j] = holder.to_global(_piv_local[j])
		j -= 1

	# 1) Unwrap: a corner is dropped once the rope can run straight past it again
	var i := _piv_pos.size() - 1
	while i >= 0:
		var c := _chain()
		var prev := c[i]
		var p := c[i + 1]
		var next := c[i + 2]
		var bend := signf((p - prev).cross(next - p))
		if bend != _piv_sign[i]:
			var hit := _segment_hit(prev, next, _skin_at(i, c.size()), _skin_at(i + 2, c.size()))
			if hit.is_empty():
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
	var local := holder.to_local(world) if holder != null else world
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
			for v in corners:
				var candidate: Vector2 = v + (v - centroid).normalized() * 1.0
				if candidate.distance_to(from) < 2.0 or candidate.distance_to(to) < 2.0:
					continue   # already bent around this corner
				var path := from.distance_to(candidate) + candidate.distance_to(to)
				if path < best_len and not _point_in_terrain(candidate):
					best_len = path
					best = candidate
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
	if _sim_pos.size() < 2 or _piv_pos.size() != _sim_corner_count or absf(_length - _sim_length) > 1.0:
		_rebuild_sim(chain, total)

	# How tight the rope is: 1 = straight (follows the rope path exactly), 0 = fully simulated.
	# Blending between the two avoids a pop when the rope goes taut.
	var slack := _length - total
	var tight := 1.0
	if slack > 0.0:
		tight = 1.0 - clampf(slack / maxf(_length * 0.05, 6.0), 0.0, 1.0)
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
	var slack := maxf(_length - total, 0.0)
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


# Straight up out of whatever the point is inside, onto its top surface
func _lift_out(p: Vector2) -> Vector2:
	var hit := _cast_ray(p + Vector2.UP * 320.0, p)
	if hit.is_empty():
		return p
	return Vector2(p.x, (hit.position as Vector2).y - 1.5)


func _rebuild_sim(chain: PackedVector2Array, total: float) -> void:
	_sim_corner_count = _piv_pos.size()
	_sim_length = _length

	# Start from the old rope's shape if there was one, otherwise a natural hanging curve
	var source := _sim_pos if _sim_pos.size() >= 2 else _build_points(chain, _length)
	source = source.duplicate()

	var spacing := maxf(piece_length, _length / 100.0)
	var length_scale := _length / maxf(total, 0.001)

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


# ---------------------------------------------------------------------------
# One cut half of a snapped rope (cosmetic only)
# ---------------------------------------------------------------------------

class RopeRemnant extends Node2D:
	var pos := PackedVector2Array()     # world positions; index 0 is the connected end
	var prev := PackedVector2Array()
	var rest := 10.0                    # rest length of each link
	var follow: Node2D = null           # what the connected end hangs from (null = fixed in place)
	var follow_offset := Vector2.ZERO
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
			pos[0] = follow.to_global(follow_offset)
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
